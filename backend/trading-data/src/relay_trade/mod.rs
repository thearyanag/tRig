use crate::{
    chain_registry,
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
    pub(crate) destination_chain: Option<String>,
    pub(crate) transaction_id: String,
    pub(crate) last_valid_block_height: Option<u64>,
}

pub(crate) async fn status(
    State(state): State<AppState>,
    Query(request): Query<StatusRequest>,
) -> Result<Json<Value>> {
    let source = chain_for(&request.chain)?;
    let destination = request
        .destination_chain
        .as_deref()
        .map(chain_for)
        .transpose()?;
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
        .await;
    if let Ok(report) = report {
        return Ok(Json(settlement(
            &report,
            &source,
            destination.as_ref(),
            &request.transaction_id,
        )));
    }
    Ok(Json(bridge_status(
        "pending",
        "originConfirmed",
        &source,
        &request.transaction_id,
        None,
    )))
}

fn settlement(report: &Value, source: &Chain, destination: Option<&Chain>, hash: &str) -> Value {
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
    if !source_matches
        || destination.is_some_and(|chain| {
            report["destinationChainId"]
                .as_u64()
                .map(|id| id.to_string())
                .as_deref()
                != Some(chain.provider_id.as_str())
        })
    {
        return bridge_status("pending", "originConfirmed", source, hash, None);
    }
    let relay_status = report["status"].as_str();
    let outgoing_chain = if relay_status == Some("refund") {
        Some(source)
    } else {
        destination
    };
    let outgoing = report["txHashes"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .find(|tx| {
            !tx.is_empty() && outgoing_chain.is_none_or(|chain| wallet::valid_id(chain, tx))
        });
    let (status, stage) = match relay_status {
        Some("success") if outgoing.is_some() => ("confirmed", "received"),
        Some("refund") => ("refunded", "refunded"),
        Some("failure") if report["refundFailReason"].is_string() => ("failed", "needsAttention"),
        Some("failure") => ("pending", "fillDelayed"),
        Some("submitted" | "success") => ("pending", "destinationSubmitted"),
        Some("pending") => ("pending", "bridging"),
        _ => ("pending", "originConfirmed"),
    };
    let outgoing_url = if matches!(stage, "received" | "refunded" | "destinationSubmitted") {
        outgoing_chain
            .zip(outgoing)
            .and_then(|(chain, tx)| explorer_url(chain, tx))
    } else {
        None
    };
    bridge_status(status, stage, source, hash, outgoing_url)
}

fn bridge_status(
    status: &str,
    stage: &str,
    source: &Chain,
    hash: &str,
    outgoing_url: Option<String>,
) -> Value {
    json!({
        "status": status,
        "progress": {
            "stage": stage,
            "originURL": explorer_url(source, hash),
            "outgoingURL": outgoing_url
        }
    })
}

fn explorer_url(chain: &Chain, hash: &str) -> Option<String> {
    if !wallet::valid_id(chain, hash) {
        return None;
    }
    let base = chain_registry::get(&chain.id)?.explorer_url.as_deref()?;
    let mut url = reqwest::Url::parse(base).ok()?;
    if url.scheme() != "https" {
        return None;
    }
    url.path_segments_mut()
        .ok()?
        .pop_if_empty()
        .extend(["tx", hash]);
    Some(url.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bridge_progress_requires_matching_receipts_and_tracks_settlement() {
        let source = chain_for("solana").unwrap();
        let destination = chain_for("eip155:8453").unwrap();
        let origin_tx = bs58::encode([7; 64]).into_string();
        let fill_tx = format!("0x{}", "a".repeat(64));
        let mut report = json!({
            "originChainId": 792703809u64,
            "destinationChainId": 8453,
            "inTxHashes": [&origin_tx],
            "txHashes": [&fill_tx],
            "status": "submitted"
        });

        let submitted = settlement(&report, &source, Some(&destination), &origin_tx);
        assert_eq!(submitted["status"], "pending");
        assert_eq!(submitted["progress"]["stage"], "destinationSubmitted");
        assert_eq!(
            submitted["progress"]["outgoingURL"],
            format!("https://basescan.org/tx/{fill_tx}")
        );

        report["status"] = json!("success");
        assert_eq!(
            settlement(&report, &source, Some(&destination), &origin_tx)["status"],
            "confirmed"
        );
        report["destinationChainId"] = json!(1);
        assert_eq!(
            settlement(&report, &source, Some(&destination), &origin_tx)["status"],
            "pending"
        );
        report["destinationChainId"] = json!(8453);

        report["status"] = json!("failure");
        assert_eq!(
            settlement(&report, &source, Some(&destination), &origin_tx)["progress"]["stage"],
            "fillDelayed"
        );
        assert_eq!(
            settlement(&report, &source, Some(&destination), &origin_tx)["status"],
            "pending"
        );

        report["status"] = json!("refund");
        let refund_tx = bs58::encode([9; 64]).into_string();
        report["txHashes"] = json!([&refund_tx]);
        let refunded = settlement(&report, &source, Some(&destination), &origin_tx);
        assert_eq!(refunded["status"], "refunded");
        assert_eq!(
            refunded["progress"]["outgoingURL"],
            format!("https://solscan.io/tx/{refund_tx}")
        );
    }
}
