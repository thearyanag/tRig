use crate::{
    execution::{
        amounts,
        types::{Chain, Quote},
    },
    market_trade::Review,
    wallet::{self, Rpc},
    ApiError,
};
use axum::http::StatusCode;
use base64::{engine::general_purpose::STANDARD, Engine};
use bigdecimal::num_bigint::BigUint;
use serde_json::{json, Value};
use trig_wallet_swap_policy as solana;
use trig_wallet_transfers::upstream::EvmTransaction;

type Result<T> = std::result::Result<T, ApiError>;

pub(crate) fn invalid(message: &str) -> ApiError {
    ApiError(StatusCode::UNPROCESSABLE_ENTITY, message.into())
}

fn number(value: &Value) -> Option<BigUint> {
    if let Some(value) = value.as_u64() {
        Some(value.into())
    } else {
        let value = value.as_str()?;
        match value.strip_prefix("0x") {
            Some(hex) => BigUint::parse_bytes(hex.as_bytes(), 16),
            None => BigUint::parse_bytes(value.as_bytes(), 10),
        }
    }
}

pub(crate) async fn evm_transaction(
    chain: &Chain,
    sender: &str,
    tx: &Value,
) -> Result<(EvmTransaction, BigUint)> {
    let rpc = Rpc::for_chain(chain).await?;
    let nonce = match number(&tx["nonce"]) {
        Some(nonce) => nonce,
        None => wallet::rpc_number(
            &rpc.call("eth_getTransactionCount", json!([sender, "pending"]))
                .await?,
        )?,
    };
    let gas_price = match number(&tx["gasPrice"]).or_else(|| number(&tx["maxFeePerGas"])) {
        Some(price) => price,
        None => wallet::rpc_number(&rpc.call("eth_gasPrice", json!([])).await?)?,
    };
    let gas_limit = match number(&tx["gasLimit"]).or_else(|| number(&tx["gas"])) {
        Some(limit) => limit,
        None => {
            let estimate = rpc
                .call(
                    "eth_estimateGas",
                    json!([{
                        "from": sender, "to": tx["to"], "data": tx["data"],
                        "value":tx["value"].as_str().unwrap_or("0x0")
                    }]),
                )
                .await?;
            wallet::rpc_number(&estimate)? * 6u8 / 5u8
        }
    };
    let chain_id = tx["chainId"]
        .as_u64()
        .or_else(|| tx["chainId"].as_str().and_then(|id| id.parse().ok()))
        .or_else(|| chain.provider_id.parse().ok())
        .ok_or_else(|| invalid("The transaction network is unavailable."))?;
    let value = number(&tx["value"]).unwrap_or_default();
    let plan = EvmTransaction {
        chain_id,
        nonce: nonce.to_str_radix(16),
        gas_price: gas_price.to_str_radix(16),
        gas_limit: gas_limit.to_str_radix(16),
        to: tx["to"].as_str().unwrap_or("0x").into(),
        value: value.to_str_radix(16),
        data: tx["data"].as_str().unwrap_or("0x").into(),
    };
    Ok((plan, gas_price * gas_limit))
}

pub(crate) async fn evm_review(
    chain: &Chain,
    quote: &Quote,
    tx: &Value,
    approve: bool,
    approval_spender: Option<String>,
    expires_at: u64,
) -> Result<Review> {
    let sender = quote
        .request
        .context
        .sender
        .as_deref()
        .ok_or_else(|| invalid("Choose a funding wallet."))?;
    let (plan, fee) = evm_transaction(chain, sender, tx).await?;
    let request_id = if approve {
        format!(
            "{}:{}:{}",
            sender.to_ascii_lowercase(),
            quote.input.address.to_ascii_lowercase(),
            plan.nonce
        )
    } else {
        quote
            .provider_quote_id
            .clone()
            .ok_or_else(|| invalid("The trade reference is unavailable."))?
    };
    Ok(Review {
        provider: quote.provider,
        operation: "signUpstreamEVM",
        signing_plan: json!(plan),
        request_id,
        approve,
        expires_at,
        last_valid_block_height: None,
        amount: quote.pay_amount.clone(),
        receive: quote.receive_amount.clone(),
        minimum_receive: quote.minimum_receive.clone().unwrap_or_else(|| "—".into()),
        fees: quote.fees.clone(),
        price_impact_percent: quote.price_impact_percent.clone(),
        balance: None,
        fee: wallet::format_amount(&fee, chain).unwrap_or_else(|_| "—".into()),
        fee_symbol: chain
            .native_token
            .as_ref()
            .map_or_else(String::new, |token| token.symbol.clone()),
        recipient: quote
            .request
            .context
            .recipient
            .clone()
            .unwrap_or_else(|| sender.into()),
        approval_spender,
    })
}

pub(crate) async fn solana_review(
    rpc: &Rpc,
    quote: &Quote,
    transaction: &str,
    height: Option<u64>,
    expires_at: u64,
) -> Result<Review> {
    let decoded = solana::decode(transaction).map_err(invalid)?;
    let fee = rpc
        .call(
            "getFeeForMessage",
            json!([
                STANDARD.encode(decoded.message.serialize()), {"commitment":"confirmed"}
            ]),
        )
        .await
        .ok()
        .and_then(|quote| quote["value"].as_u64())
        .and_then(|lamports| amounts::units(&lamports.to_string(), 9));
    let sender = quote
        .request
        .context
        .sender
        .as_deref()
        .ok_or_else(|| invalid("Choose a funding wallet."))?;
    Ok(Review {
        provider: quote.provider,
        operation: "signUpstreamSolana",
        signing_plan: json!({"transaction":transaction}),
        request_id: quote
            .provider_quote_id
            .clone()
            .ok_or_else(|| invalid("The trade reference is unavailable."))?,
        approve: false,
        expires_at,
        last_valid_block_height: height,
        amount: quote.pay_amount.clone(),
        receive: quote.receive_amount.clone(),
        minimum_receive: quote.minimum_receive.clone().unwrap_or_else(|| "—".into()),
        fees: quote.fees.clone(),
        price_impact_percent: quote.price_impact_percent.clone(),
        balance: None,
        fee: fee.unwrap_or_else(|| "—".into()),
        fee_symbol: "SOL".into(),
        recipient: quote
            .request
            .context
            .recipient
            .clone()
            .unwrap_or_else(|| sender.into()),
        approval_spender: None,
    })
}

pub(crate) async fn ensure_allowance(
    rpc: &Rpc,
    token: &str,
    owner: &str,
    spender: &str,
    amount: &BigUint,
) -> Result<bool> {
    let abi = |value: &str| -> Result<String> {
        let bytes = hex::decode(value.trim_start_matches("0x"))
            .map_err(|_| invalid("An ERC-20 account could not be decoded."))?;
        if bytes.len() != 20 {
            return Err(invalid("An ERC-20 account could not be decoded."));
        }
        Ok(format!("000000000000000000000000{}", hex::encode(bytes)))
    };
    let data = format!("0xdd62ed3e{}{}", abi(owner)?, abi(spender)?);
    let allowance = rpc
        .call("eth_call", json!([{"to": token,"data":data},"latest"]))
        .await?;
    Ok(&wallet::rpc_number(&allowance)? >= amount)
}
