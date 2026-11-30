use crate::{
    execution::types::Provider,
    quotes,
    wallet::{chain_for, Rpc},
    ApiError, AppState,
};
use axum::{
    extract::{Query, State},
    http::StatusCode,
    Json,
};
use reqwest::{Method, Url};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashMap;
use tokio::sync::Mutex;
use trig_wallet_swap_policy::{self as policy, Terms};

#[derive(Default)]
pub struct Plans(Mutex<HashMap<String, Prepared>>);

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Prepare {
    wallet: String,
    input_mint: String,
    output_mint: String,
    in_amount: String,
    slippage_bps: u16,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct Prepared {
    terms: Terms,
    transaction: String,
    request_id: String,
    last_valid_block_height: u64,
    out_amount: String,
    fee_bps: u64,
    #[serde(skip)]
    submitted: bool,
}

fn reject(message: &str) -> ApiError {
    ApiError(StatusCode::UNPROCESSABLE_ENTITY, message.into())
}

fn malformed() -> ApiError {
    reject("Jupiter returned an inconsistent trade. Review a new quote.")
}

fn quantity(v: &Value) -> Option<u64> {
    v.as_u64().or_else(|| v.as_str()?.parse().ok())
}

fn pubkey(value: &str) -> bool {
    value.len() <= 44
        && bs58::decode(value)
            .into_vec()
            .is_ok_and(|bytes| bytes.len() == 32)
}

fn order_quantity(value: &Value, key: &str) -> Result<u64, ApiError> {
    quantity(&value[key]).ok_or_else(malformed)
}

fn provider_error(error: crate::execution::types::Error) -> ApiError {
    ApiError(error.status, error.message)
}

fn from_order(order: &Value, input: &Prepare, amount: u64) -> Result<Prepared, ApiError> {
    if order["taker"] != input.wallet
        || order["inputMint"] != input.input_mint
        || order["outputMint"] != input.output_mint
        || order["swapMode"] != "ExactIn"
        || order_quantity(order, "inAmount")? != amount
    {
        return Err(malformed());
    }
    let request_id = order["requestId"]
        .as_str()
        .filter(|id| {
            !id.is_empty()
                && id.len() <= 128
                && id
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b"-_".contains(&b))
        })
        .ok_or_else(malformed)?;
    let min = order_quantity(order, "otherAmountThreshold")?;
    let out = order_quantity(order, "outAmount")?;
    if min == 0
        || min > out
        || !quotes::order_slippage_matches(
            order["router"].as_str(),
            order_quantity(order, "slippageBps")?,
            input.slippage_bps,
            min,
            out,
        )
    {
        return Err(malformed());
    }
    let fee_bps = order_quantity(order, "feeBps")?;
    let block_height = order_quantity(order, "lastValidBlockHeight")?;
    let fee = order_quantity(order, "signatureFeeLamports")?
        .checked_add(order_quantity(order, "prioritizationFeeLamports")?)
        .and_then(|sum| sum.checked_add(quantity(&order["rentFeeLamports"])?))
        .ok_or_else(malformed)?;
    let transaction = order["transaction"]
        .as_str()
        .filter(|s| !s.is_empty() && s.len() <= 1644)
        .ok_or_else(|| {
            reject(
                "Jupiter could not build a swap for this wallet. Check the balance and try again.",
            )
        })?;
    Ok(Prepared {
        terms: Terms {
            wallet: input.wallet.clone(),
            input_mint: input.input_mint.clone(),
            output_mint: input.output_mint.clone(),
            in_amount: amount.to_string(),
            minimum_out: min.to_string(),
            max_network_cost: fee.to_string(),
            slippage_bps: input.slippage_bps,
            expires_at: policy::now() + 45,
        },
        last_valid_block_height: block_height,
        transaction: transaction.into(),
        request_id: request_id.into(),
        out_amount: out.to_string(),
        fee_bps,
        submitted: false,
    })
}

pub async fn prepare(
    State(state): State<AppState>,
    Json(input): Json<Prepare>,
) -> Result<Json<Value>, ApiError> {
    let amount = input
        .in_amount
        .parse::<u64>()
        .ok()
        .filter(|n| *n > 0)
        .ok_or_else(|| reject("Enter a positive swap amount."))?;
    if ![&input.wallet, &input.input_mint, &input.output_mint]
        .into_iter()
        .all(|p| pubkey(p))
        || input.input_mint == input.output_mint
        || input.input_mint != quotes::USDC && input.output_mint != quotes::USDC
        || !(1..=500).contains(&input.slippage_bps)
    {
        return Err(reject(
            "Select a Solana wallet and a supported pair against USDC.",
        ));
    }
    let mut url = Url::parse("https://api.jup.ag/swap/v2/order").unwrap();
    url.query_pairs_mut()
        .append_pair("inputMint", &input.input_mint)
        .append_pair("outputMint", &input.output_mint)
        .append_pair("amount", &input.in_amount)
        .append_pair("slippageBps", &input.slippage_bps.to_string())
        .append_pair("taker", &input.wallet)
        .append_pair("excludeRouters", "jupiterz,dflow,okx");
    let order = state
        .execution
        .request(Provider::Jupiter, Method::GET, url, None, true)
        .await
        .map_err(provider_error)?;
    let plan = from_order(&order, &input, amount)?;
    let mut plans = state.jupiter_swaps.0.lock().await;
    let now = policy::now();
    plans.retain(|_, entry| entry.terms.expires_at > now);
    if plans.len() >= 32 || plans.contains_key(&plan.request_id) {
        return Err(reject("Refresh the trade review in a moment."));
    }
    let response = serde_json::to_value(&plan).map_err(|_| malformed())?;
    plans.insert(plan.request_id.clone(), plan);
    Ok(Json(response))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Submit {
    request_id: String,
    signed: String,
    transaction_id: String,
}

pub async fn submit(
    State(state): State<AppState>,
    Json(input): Json<Submit>,
) -> Result<Json<Value>, ApiError> {
    let plan = {
        let mut plans = state.jupiter_swaps.0.lock().await;
        let plan = plans
            .get_mut(&input.request_id)
            .filter(|plan| !plan.submitted && plan.terms.expires_at > policy::now())
            .ok_or_else(|| reject("The trade was already submitted or its review expired."))?;
        plan.submitted = true;
        plan.clone()
    };
    // The signed transaction can be submitted only once; the wallet journal recovers
    // the outcome directly from Solana if Jupiter's response is lost or ambiguous.
    let result = state
        .execution
        .request(
            Provider::Jupiter,
            Method::POST,
            Url::parse("https://api.jup.ag/swap/v2/execute").unwrap(),
            Some(json!({
                "signedTransaction": input.signed, "requestId": input.request_id,
                "lastValidBlockHeight": plan.last_valid_block_height.to_string(),
            })),
            true,
        )
        .await
        .map_err(provider_error)?;
    let confirmed = result["signature"] == input.transaction_id
        && result["status"] == "Success"
        && result["code"] == 0;
    Ok(Json(
        json!({"status": if confirmed { "confirmed" } else { "pending" }}),
    ))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Status {
    chain: String,
    #[serde(rename = "requestId")]
    _request_id: String,
    transaction_id: String,
    last_valid_block_height: Option<u64>,
}

pub async fn status(Query(input): Query<Status>) -> Result<Json<Value>, ApiError> {
    if input.chain != "solana"
        || input.transaction_id.len() > 88
        || bs58::decode(&input.transaction_id)
            .into_vec()
            .map_or(true, |b| b.len() != 64)
    {
        return Err(reject("Invalid Solana transaction."));
    }
    let rpc = Rpc::for_chain(&chain_for("solana")?).await?;
    let signatures = rpc
        .call(
            "getSignatureStatuses",
            json!([[input.transaction_id], {"searchTransactionHistory":true}]),
        )
        .await?;
    let value = signatures["value"].get(0).ok_or_else(malformed)?;
    let mut status = match value["confirmationStatus"].as_str() {
        Some("confirmed" | "finalized") if value["err"].is_null() => "confirmed",
        Some("confirmed" | "finalized") => "failed",
        _ => "pending",
    };
    if value.is_null() {
        if let Some(last) = input.last_valid_block_height {
            let height = rpc
                .call("getBlockHeight", json!([{"commitment":"finalized"}]))
                .await?;
            if height
                .as_u64()
                .is_some_and(|height| height > last.saturating_add(20))
            {
                status = "expired";
            }
        }
    }
    Ok(Json(json!({"status":status})))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn uses_provider_transaction_without_route_specific_parsing() {
        let request = Prepare {
            wallet: "11111111111111111111111111111111".into(),
            input_mint: "So11111111111111111111111111111111111111112".into(),
            output_mint: quotes::USDC.into(),
            in_amount: "1000000000".into(),
            slippage_bps: 50,
        };
        let mut value = json!({"taker": request.wallet, "inputMint": request.input_mint,
            "outputMint": request.output_mint, "swapMode":"ExactIn", "inAmount": request.in_amount,
            "slippageBps":50,"router":"new-jupiter-router", "requestId":"new-route",
            "otherAmountThreshold":"9000000","outAmount":"10000000","feeBps":120,
            "lastValidBlockHeight":200000,"signatureFeeLamports":5000,
            "prioritizationFeeLamports":60000000,"rentFeeLamports":0,"transaction":"AQ=="});
        let plan = from_order(&value, &request, 1000000000).unwrap();
        assert_eq!(plan.transaction, "AQ==");
        assert_eq!(plan.terms.max_network_cost, "60005000");
        value["router"] = json!("jupiterz");
        value["slippageBps"] = json!(0);
        assert!(from_order(&value, &request, 1000000000).is_err());
        value["otherAmountThreshold"] = value["outAmount"].clone();
        let fixed_price = from_order(&value, &request, 1000000000).unwrap();
        assert_eq!(fixed_price.terms.minimum_out, fixed_price.out_amount);
    }
}
