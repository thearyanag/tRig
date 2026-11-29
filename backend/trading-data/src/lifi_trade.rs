use crate::{
    execution::{
        self, amounts,
        service::url,
        types::{Provider, Quote, QuoteRequest},
    },
    market_trade::Review,
    upstream_trade::{self, invalid},
    wallet::{self, Rpc},
    ApiError, AppState,
};
use axum::extract::Query;
use axum::Json;
use reqwest::Method;
use serde_json::{json, Value};

type Result<T> = std::result::Result<T, ApiError>;

fn bad() -> ApiError {
    invalid("LI.FI did not return the required trade information.")
}
fn rpc_failure(error: execution::types::Error) -> ApiError {
    ApiError(error.status, error.message)
}

fn chain_id(chain: &str) -> Result<u64> {
    if chain == "solana" {
        execution::lifi::SOLANA_CHAIN.parse().map_err(|_| bad())
    } else {
        chain
            .strip_prefix("eip155:")
            .ok_or_else(bad)?
            .parse()
            .map_err(|_| bad())
    }
}

pub async fn prepare(request: &QuoteRequest, quote: &Quote, response: &Value) -> Result<Review> {
    let source = wallet::chain_for(&request.input.chain)?;
    let tx = &response["transactionRequest"];
    if !tx.is_object() {
        return Err(bad());
    }
    let expires_at = crate::now() + 45;
    if source.vm == "svm" {
        let transaction = tx["data"].as_str().ok_or_else(bad)?;
        let rpc = Rpc::for_chain(&source).await?;
        return upstream_trade::solana_review(
            &rpc,
            quote,
            transaction,
            tx["lastValidBlockHeight"].as_u64(),
            expires_at,
        )
        .await;
    }

    let estimate = &response["estimate"];
    let token = &quote.input.address;
    if token != trig_wallet_transfers::relay::NATIVE_EVM_TOKEN && estimate["skipApproval"] != true {
        if let Some(spender) = estimate["approvalAddress"].as_str() {
            let sender = request.context.sender.as_deref().ok_or_else(bad)?;
            let rpc = Rpc::for_chain(&source).await?;
            let decimals = quote.input.precision(Provider::Lifi).map_err(rpc_failure)?;
            let units = amounts::atomic(&request.amount, decimals).map_err(rpc_failure)?;
            let amount = units
                .parse::<bigdecimal::num_bigint::BigUint>()
                .map_err(|_| bad())?;
            if !upstream_trade::ensure_allowance(&rpc, token, sender, spender, &amount)
                .await
                .unwrap_or(false)
            {
                let address: [u8; 20] = hex::decode(spender.trim_start_matches("0x"))
                    .ok()
                    .and_then(|bytes| bytes.try_into().ok())
                    .ok_or_else(bad)?;
                let bytes = amount.to_bytes_be();
                let mut word = [0u8; 32];
                let start = word.len().checked_sub(bytes.len()).ok_or_else(bad)?;
                word[start..].copy_from_slice(&bytes);
                let approval = json!({"to":token,"value":"0x0","data":format!("0x{}",hex::encode(
                    trig_wallet_transfers::relay::approval_data(&address,&word)))});
                return upstream_trade::evm_review(
                    &source,
                    quote,
                    &approval,
                    true,
                    Some(spender.into()),
                    expires_at,
                )
                .await;
            }
        }
    }
    upstream_trade::evm_review(&source, quote, tx, false, None, expires_at).await
}

pub async fn status(
    state: &AppState,
    chain: String,
    destination: Option<String>,
    tx: String,
    height: Option<u64>,
) -> Result<Json<Value>> {
    let Json(receipt) = wallet::status(Query(wallet::StatusRequest {
        chain: chain.clone(),
        transaction_id: tx.clone(),
        last_valid_block_height: height,
    }))
    .await?;
    if receipt["status"] != "confirmed" {
        return Ok(Json(receipt));
    }
    let destination = destination.ok_or_else(bad)?;
    if chain == destination {
        return Ok(Json(receipt));
    }
    let source_id = chain_id(&chain)?;
    let dest_id = chain_id(&destination)?;
    let mut endpoint = url("https://li.quest/v1/status");
    endpoint
        .query_pairs_mut()
        .append_pair("txHash", &tx)
        .append_pair("fromChain", &source_id.to_string())
        .append_pair("toChain", &dest_id.to_string());
    let result = state
        .execution
        .request(Provider::Lifi, Method::GET, endpoint, None, false)
        .await
        .map_err(rpc_failure)?;
    let status = if result["sending"]["chainId"].as_u64() == Some(source_id)
        && result["sending"]["txHash"]
            .as_str()
            .is_some_and(|hash| hash.eq_ignore_ascii_case(&tx))
    {
        match (result["status"].as_str(), result["substatus"].as_str()) {
            (Some("DONE"), Some("COMPLETED"))
                if result["receiving"]["chainId"].as_u64() == Some(dest_id)
                    && result["receiving"]["txHash"]
                        .as_str()
                        .is_some_and(|hash| !hash.is_empty()) =>
            {
                "confirmed"
            }
            (Some("DONE"), Some("REFUNDED")) => "refunded",
            (Some("DONE"), Some("PARTIAL")) => "partial",
            (Some("FAILED"), _) => "failed",
            _ => "pending",
        }
    } else {
        "pending"
    };
    Ok(Json(json!({"status":status})))
}
