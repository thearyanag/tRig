use super::{
    amounts, providers,
    service::{url, ChainSet, Service},
    types::*,
};
use crate::chain_registry;
use reqwest::Method;
use serde_json::Value;

pub const SOLANA_CHAIN: &str = "1151111081099710";

pub fn chains(response: &Value) -> Result<ChainSet> {
    let available = response["chains"].as_array().ok_or_else(bad)?;
    let chains = chain_registry::catalog()
        .chains
        .iter()
        .filter_map(|entry| {
            let mut chain = entry.relay_chain();
            if chain.id == "solana" {
                chain.provider_id = SOLANA_CHAIN.into();
            }
            let found = available.iter().any(|item| {
                item["id"]
                    .as_u64()
                    .is_some_and(|id| id.to_string() == chain.provider_id)
                    && item["disabled"] != true
            });
            found.then_some(chain)
        })
        .collect();
    Ok(ChainSet {
        chains,
        source: "LI.FI chain catalog".into(),
        at: crate::now(),
        warning: None,
    })
}

fn bad() -> Error {
    Error::inconsistent(Provider::Lifi)
}

fn matches_token(value: &Value, chain: &Chain, address: &str) -> bool {
    value["address"]
        .as_str()
        .is_some_and(|v| amounts::same_address(&chain.vm, v, address))
        && value["chainId"]
            .as_u64()
            .is_some_and(|id| id.to_string() == chain.provider_id)
}

pub async fn token(service: &Service, chain: &Chain, address: &str) -> Result<Token> {
    if let Some(native) = &chain.native_token {
        if amounts::same_address(&chain.vm, address, &native.address) {
            return Ok(native.clone());
        }
    }
    let mut endpoint = url("https://li.quest/v1/token");
    endpoint
        .query_pairs_mut()
        .append_pair("chain", &chain.provider_id)
        .append_pair("token", address);
    let value = service
        .request(Provider::Lifi, Method::GET, endpoint, None, false)
        .await?;
    if !matches_token(&value, chain, address) {
        return Err(bad());
    }
    Ok(Token {
        chain: chain.id.clone(),
        address: address.into(),
        symbol: value["symbol"]
            .as_str()
            .filter(|s| !s.is_empty())
            .ok_or_else(bad)?
            .chars()
            .take(40)
            .collect(),
        decimals: Some(
            value["decimals"]
                .as_u64()
                .and_then(|n| u8::try_from(n).ok())
                .ok_or_else(bad)?,
        ),
    })
}

pub fn recipient<'a>(r: &'a QuoteRequest, from: &Chain, to: &Chain) -> Result<(&'a str, &'a str)> {
    let sender = r
        .context
        .sender
        .as_deref()
        .filter(|s| amounts::address(&from.vm, s))
        .ok_or_else(|| Error::invalid("Enter a funding address on the source network."))?;
    let recipient = r
        .context
        .recipient
        .as_deref()
        .or_else(|| (from.id == to.id).then_some(sender))
        .filter(|s| amounts::address(&to.vm, s))
        .ok_or_else(|| Error::invalid("Enter a destination address on the receiving network."))?;
    Ok((sender, recipient))
}

pub async fn fetch(
    service: &Service,
    r: &QuoteRequest,
    from: &Chain,
    to: &Chain,
    input: &Token,
) -> Result<Value> {
    let (sender, recipient) = recipient(r, from, to)?;
    let atomic = amounts::atomic(&r.amount, input.precision(Provider::Lifi)?)?;
    let slippage = (bigdecimal::BigDecimal::from(r.slippage_bps)
        / bigdecimal::BigDecimal::from(10_000u32))
    .normalized()
    .to_string();
    let mut endpoint = url("https://li.quest/v1/quote");
    endpoint
        .query_pairs_mut()
        .append_pair("fromChain", &from.provider_id)
        .append_pair("toChain", &to.provider_id)
        .append_pair("fromToken", &r.input.address)
        .append_pair("toToken", &r.output.address)
        .append_pair("fromAmount", &atomic)
        .append_pair("fromAddress", sender)
        .append_pair("toAddress", recipient)
        .append_pair("slippage", &slippage);
    service
        .request(Provider::Lifi, Method::GET, endpoint, None, false)
        .await
}

pub fn normalize(
    value: &Value,
    r: &QuoteRequest,
    from: &Chain,
    to: &Chain,
    input: Token,
    output: Token,
    at: u64,
) -> Result<Quote> {
    let (sender, recipient) = recipient(r, from, to)?;
    let action = &value["action"];
    let estimate = &value["estimate"];
    let input_atomic = amounts::atomic(&r.amount, input.precision(Provider::Lifi)?)?;
    if !matches_token(&action["fromToken"], from, &input.address)
        || !matches_token(&action["toToken"], to, &output.address)
        || action["fromAmount"] != input_atomic
        || estimate["fromAmount"] != input_atomic
        || !action["fromAddress"]
            .as_str()
            .is_some_and(|a| amounts::same_address(&from.vm, a, sender))
        || !action["toAddress"]
            .as_str()
            .is_some_and(|a| amounts::same_address(&to.vm, a, recipient))
    {
        return Err(bad());
    }
    let to_amount = estimate["toAmount"].as_str().ok_or_else(bad)?;
    let to_min = estimate["toAmountMin"].as_str().ok_or_else(bad)?;
    let max = to_amount
        .parse::<bigdecimal::num_bigint::BigUint>()
        .map_err(|_| bad())?;
    let min = to_min
        .parse::<bigdecimal::num_bigint::BigUint>()
        .map_err(|_| bad())?;
    if min == 0u8.into() || min > max {
        return Err(bad());
    }
    let decimals = output.precision(Provider::Lifi)?;
    let mut quote = providers::base(r, Provider::Lifi, input, output, at);
    quote.provider_quote_id = Some(
        value["id"]
            .as_str()
            .filter(|id| !id.is_empty() && id.len() <= 128)
            .ok_or_else(bad)?
            .into(),
    );
    quote.pay_amount = r.amount.clone();
    quote.receive_amount = amounts::units(to_amount, decimals).ok_or_else(bad)?;
    quote.minimum_receive = Some(amounts::units(to_min, decimals).ok_or_else(bad)?);
    quote.routes = value["toolDetails"]["name"]
        .as_str()
        .map(|s| s.chars().take(48).collect())
        .into_iter()
        .collect();
    for (field, name) in [("feeCosts", "Route fee"), ("gasCosts", "Estimated gas")] {
        for fee in estimate[field].as_array().into_iter().flatten().take(8) {
            if let Some(amount_usd) = amounts::nonnegative(&fee["amountUSD"]) {
                quote.fees.push(Fee {
                    kind: name.into(),
                    amount_usd: Some(amount_usd),
                    amount: None,
                    token: None,
                    rate_bps: None,
                    included_in_quote: fee["included"] == true,
                });
            }
        }
    }
    Ok(quote)
}
