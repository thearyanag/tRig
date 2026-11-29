use serde::{Deserialize, Serialize};
use solana_hash::Hash;
use solana_instruction::{AccountMeta, Instruction};
use solana_message::{v0, AddressLookupTableAccount, Message, VersionedMessage};
use solana_pubkey::Pubkey;
use std::str::FromStr;

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct EvmTransaction {
    pub chain_id: u64,
    pub nonce: String,
    pub gas_price: String,
    pub gas_limit: String,
    pub to: String,
    pub value: String,
    pub data: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RelayInstruction {
    program_id: String,
    keys: Vec<RelayAccount>,
    data: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct RelayAccount {
    pubkey: String,
    is_signer: bool,
    is_writable: bool,
}

fn key(value: &str) -> Result<Pubkey, &'static str> {
    Pubkey::from_str(value).map_err(|_| "Invalid Solana account address.")
}

pub fn lookup_table(address: &str, data: &[u8]) -> Result<AddressLookupTableAccount, &'static str> {
    let body = data
        .get(56..)
        .ok_or("The address lookup table could not be decoded.")?;
    if body.len() % 32 != 0 {
        return Err("The address lookup table could not be decoded.");
    }
    Ok(AddressLookupTableAccount {
        key: key(address)?,
        addresses: body
            .chunks_exact(32)
            .map(|bytes| {
                let mut address = [0; 32];
                address.copy_from_slice(bytes);
                Pubkey::new_from_array(address)
            })
            .collect(),
    })
}

pub fn relay_message(
    wallet: &str,
    blockhash: &str,
    instructions: Vec<RelayInstruction>,
    tables: &[AddressLookupTableAccount],
) -> Result<VersionedMessage, &'static str> {
    let wallet = key(wallet)?;
    let blockhash = Hash::from_str(blockhash).map_err(|_| "Invalid Solana blockhash.")?;
    let instructions = instructions
        .into_iter()
        .map(|instruction| {
            Ok(Instruction {
                program_id: key(&instruction.program_id)?,
                accounts: instruction
                    .keys
                    .into_iter()
                    .map(|account| {
                        Ok(AccountMeta {
                            pubkey: key(&account.pubkey)?,
                            is_signer: account.is_signer,
                            is_writable: account.is_writable,
                        })
                    })
                    .collect::<Result<Vec<_>, &'static str>>()?,
                data: hex::decode(instruction.data.trim_start_matches("0x"))
                    .map_err(|_| "Invalid Solana instruction data.")?,
            })
        })
        .collect::<Result<Vec<_>, &'static str>>()?;
    if tables.is_empty() {
        Ok(VersionedMessage::Legacy(Message::new_with_blockhash(
            &instructions,
            Some(&wallet),
            &blockhash,
        )))
    } else {
        v0::Message::try_compile(&wallet, &instructions, tables, blockhash)
            .map(VersionedMessage::V0)
            .map_err(|_| "The Solana transaction could not be assembled.")
    }
}
