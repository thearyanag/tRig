use crate::{
    execution::types::{Fee, OrderType, Provider, QuoteRequest},
    lifi_trade, relay_trade, wallet, ApiError, AppState,
};
use axum::{
    extract::{Query, State},
    http::StatusCode,
    Json,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{collections::HashMap, fs::File, io::Read};
use tokio::sync::Mutex;

type Result<T> = std::result::Result<T, ApiError>;

#[derive(Default)]
pub(crate) struct Plans(Mutex<HashMap<String, (String, Review)>>);

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Review {
    pub provider: Provider,
    pub operation: &'static str,
    pub signing_plan: Value,
    pub request_id: String,
    pub approve: bool,
    pub expires_at: u64,
    pub last_valid_block_height: Option<u64>,
    pub amount: String,
    pub receive: String,
    pub minimum_receive: String,
    pub fees: Vec<Fee>,
    pub price_impact_percent: Option<String>,
    pub balance: Option<String>,
    pub fee: String,
    pub fee_symbol: String,
    pub recipient: String,
    pub approval_spender: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Prepare {
    request: QuoteRequest,
    provider: Provider,
    quote_id: Option<String>,
    fetched_at: u64,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Submit {
    plan_id: String,
    signed: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Status {
    provider: Provider,
    chain: String,
    destination_chain: Option<String>,
    request_id: String,
    transaction_id: String,
    last_valid_block_height: Option<u64>,
}

fn expired() -> ApiError {
    ApiError(
        StatusCode::CONFLICT,
        "Get a fresh trade quote and review.".into(),
    )
}

pub async fn prepare(
    State(state): State<AppState>,
    Json(mut input): Json<Prepare>,
) -> Result<Json<Value>> {
    input.request.amount = input.request.amount.trim().into();
    if input.request.order_type != OrderType::Market
        || !matches!(input.provider, Provider::Relay | Provider::Lifi)
    {
        return Err(expired());
    }
    let cached = state
        .execution
        .quotes
        .lock()
        .await
        .get(&input.request)
        .filter(|q| {
            q.quote.provider == input.provider
                && q.quote.fetched_at == input.fetched_at
                && q.quote.provider_quote_id == input.quote_id
                && q.quote.expires_at > crate::now()
        })
        .cloned()
        .ok_or_else(expired)?;
    let review = match input.provider {
        Provider::Relay => relay_trade::prepare(&state, input.request.clone()).await?,
        Provider::Lifi => {
            lifi_trade::prepare(
                &input.request,
                &cached.quote,
                &cached.lifi_response.ok_or_else(expired)?,
            )
            .await?
        }
        _ => return Err(expired()),
    };
    let mut id = [0u8; 16];
    File::open("/dev/urandom")
        .and_then(|mut source| source.read_exact(&mut id))
        .map_err(|_| {
            ApiError(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Couldn’t prepare the trade review.".into(),
            )
        })?;
    let id = hex::encode(id);
    let payload = json!({"id": id, "review": &review});
    let mut plans = state.market_trades.0.lock().await;
    plans.retain(|_, (_, review)| review.expires_at > crate::now());
    if plans.len() >= 64 {
        return Err(ApiError(
            StatusCode::TOO_MANY_REQUESTS,
            "Wait for an earlier review to expire.".into(),
        ));
    }
    plans.insert(id, (input.request.input.chain, review));
    Ok(Json(payload))
}

pub async fn submit(
    State(state): State<AppState>,
    Json(input): Json<Submit>,
) -> Result<Json<Value>> {
    let chain = {
        let mut plans = state.market_trades.0.lock().await;
        plans
            .get(&input.plan_id)
            .filter(|(_, review)| review.expires_at > crate::now())
            .ok_or_else(expired)?;
        plans.remove(&input.plan_id).ok_or_else(expired)?.0
    };
    wallet::broadcast_provider(&chain, &input.signed).await?;
    Ok(Json(json!({"status":"pending"})))
}

pub async fn status(
    State(state): State<AppState>,
    Query(input): Query<Status>,
) -> Result<Json<Value>> {
    match input.provider {
        Provider::Relay => {
            relay_trade::status(
                State(state),
                Query(relay_trade::StatusRequest {
                    request_id: input.request_id,
                    chain: input.chain,
                    destination_chain: input.destination_chain,
                    transaction_id: input.transaction_id,
                    last_valid_block_height: input.last_valid_block_height,
                }),
            )
            .await
        }
        Provider::Lifi => {
            lifi_trade::status(
                &state,
                input.chain,
                input.destination_chain,
                input.transaction_id,
                input.last_valid_block_height,
            )
            .await
        }
        _ => Err(expired()),
    }
}
