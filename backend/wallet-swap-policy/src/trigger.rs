use super::Result;
use serde::{Deserialize, Serialize};
use solana_message::Address;
use solana_signature::Signature;
use std::str::FromStr;

const MAX_CHALLENGE_SECONDS: u64 = 305;
const MAX_CONSENT_SECONDS: u64 = 120;

fn address(value: &str) -> Result<Address> {
    if !(32..=44).contains(&value.len()) {
        return Err("Invalid Jupiter Trigger account.");
    }
    value
        .parse()
        .map_err(|_| "Invalid Jupiter Trigger account.")
}

pub fn canonical_order_id(id: &str) -> bool {
    id.len() == 36
        && id.bytes().enumerate().all(|(position, byte)| {
            if matches!(position, 8 | 13 | 18 | 23) {
                byte == b'-'
            } else {
                byte.is_ascii_digit() || matches!(byte, b'a'..=b'f')
            }
        })
}

pub fn challenge_expires_at(wallet: &str, challenge: &str, now: u64) -> Result<u64> {
    address(wallet)?;
    let invalid = "Jupiter returned an invalid or expired wallet login challenge.";
    let prefix = format!(
        "Sign this message to authenticate with Jupiter that you are the owner of {wallet}.\n\n"
    );
    let data = challenge.strip_prefix(&prefix).ok_or(invalid)?;
    let data = data.strip_prefix(' ').unwrap_or(data);
    let (timestamp, nonce) = data
        .strip_prefix("This challenge expires at ")
        .ok_or(invalid)?
        .split_once(" with the nonce of ")
        .ok_or(invalid)?;
    if !timestamp.ends_with('Z')
        || timestamp.len() > 30
        || !canonical_order_id(nonce.strip_suffix('.').ok_or(invalid)?)
    {
        return Err(invalid);
    }
    let expires_at = chrono::DateTime::parse_from_rfc3339(timestamp)
        .ok()
        .and_then(|date| u64::try_from(date.timestamp()).ok())
        .ok_or(invalid)?;
    if expires_at <= now || expires_at > now.saturating_add(MAX_CHALLENGE_SECONDS) {
        return Err(invalid);
    }
    Ok(expires_at)
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct AuthPlan {
    pub wallet: String,
    pub challenge: String,
    pub expires_at: u64,
}

impl AuthPlan {
    pub fn message_at(&self, now: u64) -> Result<&str> {
        let expires_at = challenge_expires_at(&self.wallet, &self.challenge, now)?;
        if self.expires_at <= now || self.expires_at > expires_at {
            return Err("Review a fresh Jupiter login challenge.");
        }
        Ok(&self.challenge)
    }
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct CancelConsent {
    pub wallet: String,
    pub order_id: String,
    pub expires_at: u64,
    pub nonce: String,
}

impl CancelConsent {
    pub fn message_at(&self, now: u64) -> Result<String> {
        address(&self.wallet)?;
        if !canonical_order_id(&self.order_id)
            || !(16..=64).contains(&self.nonce.len())
            || !self
                .nonce
                .bytes()
                .all(|b| b.is_ascii_hexdigit() || b == b'-')
            || !self.nonce.bytes().any(|b| b.is_ascii_hexdigit())
            || self.expires_at <= now
            || self.expires_at > now.saturating_add(MAX_CONSENT_SECONDS)
        {
            return Err("Review a fresh Jupiter order cancellation.");
        }
        Ok(format!(
            "tRig Jupiter Trigger v2 cancellation\nWallet: {}\nOrder: {}\nExpires: {}\nNonce: {}",
            self.wallet, self.order_id, self.expires_at, self.nonce
        ))
    }
}

pub fn verify_message(wallet: &str, message: &[u8], signature: &str) -> Result<()> {
    let wallet = address(wallet)?;
    let sig = Signature::from_str(signature).map_err(|_| "Invalid Jupiter Trigger signature.")?;
    if !sig.verify(wallet.as_ref(), message) {
        return Err("The signature does not belong to this Jupiter Trigger wallet.");
    }
    Ok(())
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum TransferDirection {
    Deposit,
    Withdrawal,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct TransferPlan {
    pub wallet: String,
    pub vault: String,
    pub mint: String,
    pub order_token_account: String,
    pub amount: String,
    pub decimals: u8,
    pub transaction: String,
    pub expires_at: u64,
    pub direction: TransferDirection,
    pub fee_lamports: u64,
    pub rent_lamports: u64,
}
