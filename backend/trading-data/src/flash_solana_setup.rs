use super::{
    intent, rpc_error, solana_accounts, solana_setup_required, token_account, Error, Result, Rpc,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde_json::{json, Value};
use trig_wallet_transfers::{
    flash::{Setup, DELEGATE, WRAPPED_SOL},
    solana_associated_address,
};

pub(super) struct Funding {
    input: Value,
    output: Value,
    amount: u64,
}

#[derive(PartialEq, Eq)]
pub(super) struct Actions {
    pub create_input: bool,
    pub create_output: bool,
    pub delegate: bool,
    pub wrap: bool,
}

impl Actions {
    pub(super) fn needed(&self) -> bool {
        self.create_input || self.create_output || self.delegate
    }
    fn created_accounts(&self) -> u64 {
        u64::from(self.create_input) + u64::from(self.create_output)
    }
    fn from_setup(setup: &Setup) -> Self {
        Self {
            create_input: setup.create_input,
            create_output: setup.create_output,
            delegate: setup.delegate,
            wrap: setup.wrap,
        }
    }
}

impl Funding {
    pub(super) async fn load(
        rpc: &Rpc,
        funder: &str,
        input: &str,
        output: &str,
        programs: [&str; 2],
    ) -> Result<Self> {
        let input_ata =
            solana_associated_address(funder, input, programs[0]).map_err(Error::invalid)?;
        let output_ata =
            solana_associated_address(funder, output, programs[1]).map_err(Error::invalid)?;
        let [input_account, output_account] =
            solana_accounts(rpc, [&input_ata, &output_ata]).await?;
        if !output_account.is_null() {
            token_account(&output_account, funder, output, programs[1])?;
        }
        let amount = if input_account.is_null() {
            0
        } else {
            token_account(&input_account, funder, input, programs[0])?["tokenAmount"]["amount"]
                .as_str()
                .and_then(|value| value.parse().ok())
                .ok_or_else(rpc_error)?
        };
        Ok(Self {
            input: input_account,
            output: output_account,
            amount,
        })
    }

    pub(super) fn amount(&self) -> u64 {
        self.amount
    }

    pub(super) fn needed(&self, input_mint: &str, spend: u64) -> Result<Actions> {
        let account = &self.input["data"]["parsed"]["info"];
        let delegate = &account["delegate"];
        let wrap = input_mint == WRAPPED_SOL && self.amount == 0;
        if self.amount < spend && !wrap {
            return Err(Error::invalid(
                "The wallet’s token balance does not cover this order.",
            ));
        }
        if wrap && !self.input.is_null() {
            let rent = account["rentExemptReserve"]["amount"]
                .as_str()
                .and_then(|v| v.parse::<u64>().ok())
                .ok_or_else(solana_setup_required)?;
            if account["isNative"].as_bool() != Some(true)
                || self.input["lamports"].as_u64() != Some(rent)
            {
                return Err(solana_setup_required());
            }
        }
        // A setup cannot replace an existing authorization, including a smaller Flash delegation.
        let delegate = if delegate.is_null() {
            true
        } else if delegate == DELEGATE
            && !wrap
            && account["delegatedAmount"]["amount"]
                .as_str()
                .and_then(|value| value.parse::<u64>().ok())
                .is_some_and(|amount| amount >= spend)
        {
            false
        } else {
            return Err(Error::invalid(
                "This token already has a delegation that cannot be replaced here.",
            ));
        };
        Ok(Actions {
            create_input: self.input.is_null(),
            create_output: self.output.is_null(),
            delegate,
            wrap,
        })
    }


}

async fn native_balance(rpc: &Rpc, funder: &str) -> Result<u64> {
    rpc.call("getBalance", json!([funder, {"commitment":"confirmed"}]))
        .await
        .map_err(|_| rpc_error())?["value"]
        .as_u64()
        .ok_or_else(rpc_error)
}

async fn cost(rpc: &Rpc, plan: &Setup, message: &[u8]) -> Result<(u64, u64, u64)> {
    let actions = Actions::from_setup(plan);
    let rent = async {
        if actions.created_accounts() == 0 {
            return Ok(0);
        }
        rpc.call(
            "getMinimumBalanceForRentExemption",
            json!([165, {"commitment":"confirmed"}]),
        )
        .await
        .map_err(|_| rpc_error())?
        .as_u64()
        .and_then(|lamports| lamports.checked_mul(actions.created_accounts()))
        .filter(|lamports| *lamports > 0)
        .ok_or_else(rpc_error)
    };
    let fee = async {
        rpc.call(
            "getFeeForMessage",
            json!([STANDARD.encode(message), {"commitment":"confirmed"}]),
        )
        .await
        .map_err(|_| rpc_error())?["value"]
            .as_u64()
            .filter(|lamports| *lamports > 0)
            .ok_or_else(rpc_error)
    };
    let (rent, fee, balance) = tokio::try_join!(rent, fee, native_balance(rpc, &plan.funder))?;
    Ok((rent, fee, balance))
}

pub(super) async fn prepare(
    rpc: &Rpc,
    order: &intent::SolanaPlan,
    actions: Actions,
    decimals: u8,
) -> Result<(intent::SolanaSetupPlan, u64)> {
    let latest = rpc
        .call("getLatestBlockhash", json!([{"commitment":"confirmed"}]))
        .await
        .map_err(|_| rpc_error())?;
    let info = &latest["value"];
    let setup = Setup {
        funder: order.funder.clone(),
        input_mint: order.from_token.clone(),
        output_mint: order.to_token.clone(),
        amount: order.from_amount.clone(),
        decimals,
        blockhash: info["blockhash"].as_str().ok_or_else(rpc_error)?.into(),
        create_input: actions.create_input,
        create_output: actions.create_output,
        delegate: actions.delegate,
        wrap: actions.wrap,
    };
    let message = setup.message().map_err(Error::invalid)?;
    let (rent_lamports, fee_lamports, balance) = cost(rpc, &setup, &message).await?;
    let plan = intent::SolanaSetupPlan {
        plan_id: order.plan_id.clone(),
        setup,
        expires_at: order.expires_at,
        last_valid_block_height: info["lastValidBlockHeight"]
            .as_u64()
            .ok_or_else(rpc_error)?,
        fee_lamports,
        rent_lamports,
    };
    Ok((plan, balance))
}

pub(super) async fn submit(
    rpc: &Rpc,
    signed: &str,
    transaction_id: &str,
) -> Result<()> {
    let result = rpc
        .call(
            "sendTransaction",
            json!([signed, {
                "encoding":"base64","preflightCommitment":"confirmed","maxRetries":0
            }]),
        )
        .await
        .map_err(|_| rpc_error())?;
    if result.as_str() != Some(transaction_id) {
        return Err(rpc_error());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    const SPL_MINT: &str = "EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v";
    const OWNER: &str = "FVen3X669xLzsi6N2V91DoiyzHzg1uAgqiT8jZ9nS96Z";

    #[test]
    fn flash_solana_setup_preserves_existing_delegations() {
        let mut funding = Funding {
            input: json!({"data":{"parsed":{"info":{
                "delegate": DELEGATE, "delegatedAmount": {"amount":"100"}
            }}}}),
            output: Value::Null,
            amount: 1000,
        };
        let funded = funding.needed(SPL_MINT, 100).unwrap();
        assert!(funded.create_output);
        assert!(!funded.delegate);
        assert!(funding.needed(SPL_MINT, 101).is_err());
        funding.input["data"]["parsed"]["info"]["delegate"] = json!(OWNER);
        assert!(funding.needed(SPL_MINT, 1).is_err());
    }
}
