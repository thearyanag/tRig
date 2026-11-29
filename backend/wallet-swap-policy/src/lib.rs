use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Serialize};
pub use solana_transaction::versioned::VersionedTransaction;

pub mod trigger;
use std::time::{SystemTime, UNIX_EPOCH};

pub type Result<T> = std::result::Result<T, &'static str>;

pub const SOL: &str = "So11111111111111111111111111111111111111112";
pub const SYSTEM: &str = "11111111111111111111111111111111";
pub const TOKEN: &str = "TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA";
pub const TOKEN_2022: &str = "TokenzQdBNbLqP5VEhdkAS6EPFLC1PHnBqCXEpPxuEb";
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Terms {
    pub wallet: String,
    pub input_mint: String,
    pub output_mint: String,
    pub in_amount: String,
    pub minimum_out: String,
    pub slippage_bps: u16,
    pub max_network_cost: String,
    pub expires_at: u64,
}

pub fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

pub fn decode(encoded: &str) -> Result<VersionedTransaction> {
    if encoded.len() > 1644 {
        return Err("The Solana transaction exceeds its wire size.");
    }
    let bytes = STANDARD
        .decode(encoded)
        .map_err(|_| "Invalid transaction encoding.")?;
    if bytes.len() > 1232 {
        return Err("The Solana transaction exceeds its wire size.");
    }
    let transaction: VersionedTransaction =
        bincode::deserialize(&bytes).map_err(|_| "The Solana transaction format is unsupported.")?;
    transaction
        .sanitize()
        .map_err(|_| "The Solana transaction could not be decoded.")?;
    if bincode::serialize(&transaction).map_err(|_| "Could not encode transaction.")? != bytes {
        return Err("Transaction encoding is not canonical.");
    }
    Ok(transaction)
}

pub fn encode(transaction: &VersionedTransaction) -> Result<String> {
    bincode::serialize(transaction)
        .map(|bytes| STANDARD.encode(bytes))
        .map_err(|_| "Could not encode transaction.")
}
