use crate::{
    execution::{
        self,
        amounts::same_address,
        providers::{normalize_relay, relay_body},
        service::url,
        types::{Chain, Provider, QuoteRequest},
    },
    market_trade::Review,
    upstream_trade::{self, invalid},
    wallet::{self, chain_for, Rpc},
    ApiError, AppState,
};
use axum::{
    extract::{Query, State},
    Json,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use reqwest::Method;
use serde::Deserialize;
use serde_json::{json, Value};
use trig_wallet_swap_policy::{self as solana, VersionedTransaction};
use trig_wallet_transfers::upstream::{lookup_table, relay_message};

type Result<T> = std::result::Result<T, ApiError>;

fn quote_error(error: execution::types::Error) -> ApiError {
    ApiError(error.status, error.message)
}

fn step_data(step: &Value) -> impl Iterator<Item = &Value> {
    step["items"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|item| item["status"] != "complete")
        .map(|item| &item["data"])
        .chain(std::iter::once(&step["data"]))
        .filter(|data| data.is_object())
}

fn approval_spender(tx: &Value) -> Option<String> {
    let calldata = tx["data"].as_str()?.strip_prefix("0x")?;
    if calldata.starts_with("095ea7b3") {
        calldata.get(32..72).map(|hex| format!("0x{hex}"))
    } else {
        None
    }
}

pub(crate) async fn prepare(state: &AppState, request: QuoteRequest) -> Result<Review> {
    let source = chain_for(&request.input.chain)?;
    let destination = chain_for(&request.output.chain)?;
    let (input, output) = tokio::try_join!(
        state
            .execution
            .token(Provider::Relay, &source, &request.input.address),
        state
            .execution
            .token(Provider::Relay, &destination, &request.output.address),
    )
    .map_err(quote_error)?;
    let mut body = relay_body(&request, &source, &destination, &input).map_err(quote_error)?;
    body["explicitDeposit"] = json!(true);
    body["forceSolverExecution"] = json!(true);
    body["usePermit"] = json!(false);
    body["useDepositAddress"] = json!(false);
    let raw = state
        .execution
        .request(
            Provider::Relay,
            Method::POST,
            url("https://api.relay.link/quote/v3"),
            Some(body),
            true,
        )
        .await
        .map_err(quote_error)?;
    let quote = normalize_relay(
        &raw,
        &request,
        &source,
        &destination,
        input,
        output,
        crate::now(),
    )
    .map_err(quote_error)?;
    let expires = crate::now() + 45;
    let sender = request
        .context
        .sender
        .as_deref()
        .ok_or_else(|| invalid("Choose a funding wallet."))?;
    let steps = raw["steps"]
        .as_array()
        .ok_or_else(|| invalid("Relay did not return a transaction."))?;

    if source.vm == "evm" {
        for step in steps.iter().filter(|step| step["status"] != "complete") {
            for tx in step_data(step).filter(|data| data["to"].is_string()) {
                let approve = matches!(step["id"].as_str(), Some("approve" | "approval"));
                let spender = approve.then(|| approval_spender(tx)).flatten();
                if let Some(spender) = &spender {
                    // Relay may include an approval step even when it is already satisfied.
                    if let Some(amount) = tx["data"]
                        .as_str()
                        .and_then(|s| s.strip_prefix("0x"))
                        .and_then(|s| s.get(72..136))
                        .and_then(|hex| {
                            bigdecimal::num_bigint::BigUint::parse_bytes(hex.as_bytes(), 16)
                        })
                    {
                        let rpc = Rpc::for_chain(&source).await?;
                        if upstream_trade::ensure_allowance(
                            &rpc,
                            tx["to"].as_str().unwrap_or_default(),
                            sender,
                            spender,
                            &amount,
                        )
                        .await
                        .unwrap_or(false)
                        {
                            continue;
                        }
                    }
                }
                return upstream_trade::evm_review(&source, &quote, tx, approve, spender, expires)
                    .await;
            }
        }
    } else {
        let rpc = Rpc::for_chain(&source).await?;
        for tx in steps
            .iter()
            .filter(|step| step["status"] != "complete")
            .flat_map(step_data)
        {
            if let Some(transaction) = tx["transaction"].as_str() {
                return upstream_trade::solana_review(
                    &rpc,
                    &quote,
                    transaction,
                    tx["lastValidBlockHeight"].as_u64(),
                    expires,
                )
                .await;
            }
            if let Some(instructions) = tx.get("instructions") {
                let instructions = serde_json::from_value(instructions.clone())
                    .map_err(|_| invalid("Relay’s Solana instructions could not be decoded."))?;
                let mut tables = Vec::new();
                for address in tx["addressLookupTableAddresses"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(Value::as_str)
                {
                    let account = rpc
                        .call("getAccountInfo", json!([address, {"encoding":"base64"}]))
                        .await?;
                    let encoded = account["value"]["data"][0]
                        .as_str()
                        .ok_or_else(|| invalid("A Relay address lookup table is unavailable."))?;
                    let data = STANDARD
                        .decode(encoded)
                        .map_err(|_| invalid("A Relay lookup table could not be decoded."))?;
                    tables.push(lookup_table(address, &data).map_err(invalid)?);
                }
                let block = rpc
                    .call("getLatestBlockhash", json!([{"commitment":"confirmed"}]))
                    .await?;
                let blockhash = block["value"]["blockhash"]
                    .as_str()
                    .ok_or_else(|| invalid("The Solana blockhash is unavailable."))?;
                let message =
                    relay_message(sender, blockhash, instructions, &tables).map_err(invalid)?;
                let signatures =
                    vec![Default::default(); usize::from(message.header().num_required_signatures)];
                let encoded = solana::encode(&VersionedTransaction {
                    signatures,
                    message,
                })
                .map_err(invalid)?;
                return upstream_trade::solana_review(
                    &rpc,
                    &quote,
                    &encoded,
                    block["value"]["lastValidBlockHeight"].as_u64(),
                    expires,
                )
                .await;
            }
        }
    }
    Err(invalid(
        "Relay did not return a transaction for the selected network.",
    ))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct StatusRequest {
    pub(crate) request_id: String,
    pub(crate) chain: String,
    pub(crate) transaction_id: String,
    pub(crate) last_valid_block_height: Option<u64>,
}

pub(crate) async fn status(
    State(state): State<AppState>,
    Query(request): Query<StatusRequest>,
) -> Result<Json<Value>> {
    let source = chain_for(&request.chain)?;
    let Json(receipt) = wallet::status(Query(wallet::StatusRequest {
        chain: request.chain,
        transaction_id: request.transaction_id.clone(),
        last_valid_block_height: request.last_valid_block_height,
    }))
    .await?;
    if receipt["status"] != "confirmed" {
        return Ok(Json(receipt));
    }

    let mut status = url("https://api.relay.link/intents/status/v3");
    status
        .query_pairs_mut()
        .append_pair("requestId", &request.request_id);
    let report = state
        .execution
        .request(Provider::Relay, Method::GET, status, None, true)
        .await
        .map_err(quote_error)?;
    Ok(Json(
        json!({"status": settled_status(&report, &source, &request.transaction_id)}),
    ))
}

fn settled_status(report: &Value, source: &Chain, hash: &str) -> &'static str {
    let source_matches = report["originChainId"]
        .as_u64()
        .map(|chain| chain.to_string())
        == Some(source.provider_id.clone())
        && report["inTxHashes"].as_array().is_some_and(|hashes| {
            hashes.iter().any(|entry| {
                entry
                    .as_str()
                    .is_some_and(|entry| same_address(&source.vm, entry, hash))
            })
        });
    if !source_matches {
        return "pending";
    }
    match report["status"].as_str() {
        Some("success")
            if report["txHashes"].as_array().is_some_and(|hashes| {
                hashes
                    .iter()
                    .any(|entry| entry.as_str().is_some_and(|entry| !entry.is_empty()))
            }) =>
        {
            "confirmed"
        }
        Some("refund") => "failed",
        _ => "pending",
    }
}
