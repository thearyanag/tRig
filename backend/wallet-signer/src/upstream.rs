use crate::{transfer, EvmKey, Family, Request, Result, SolanaKey};
use ed25519_dalek::Signer;
use serde_json::Value;
use solana_signature::Signature;
use trig_wallet_swap_policy::{decode, encode};
use trig_wallet_transfers::upstream::EvmTransaction;

pub(super) fn solana(transaction: &str, request: &Request) -> Result<transfer::Signed> {
    let mut tx = decode(transaction)?;
    let bytes = transfer::private_key(request, Family::Solana)?;
    let seed = <&[u8; 32]>::try_from(bytes.as_slice()).map_err(|_| "Invalid Solana wallet.")?;
    let key = SolanaKey::from_bytes(seed);
    let pubkey = key.verifying_key().to_bytes();
    let required = usize::from(tx.message.header().num_required_signatures);
    let slot = tx
        .message
        .static_account_keys()
        .get(..required)
        .and_then(|keys| keys.iter().position(|key| key.as_ref() == pubkey))
        .ok_or("This transaction does not request a signature from the selected wallet.")?;
    let signature = Signature::from(key.sign(&tx.message.serialize()).to_bytes());
    *tx.signatures
        .get_mut(slot)
        .ok_or("This transaction has no wallet signature slot.")? = signature;
    let id = tx
        .signatures
        .first()
        .filter(|sig| **sig != Signature::default())
        .unwrap_or(&signature);
    Ok(transfer::Signed {
        signed: encode(&tx)?,
        transaction_id: id.to_string(),
    })
}

pub(super) fn solana_plan(value: &Value, request: &Request) -> Result<transfer::Signed> {
    solana(
        value["transaction"]
            .as_str()
            .ok_or("The Solana transaction is unavailable.")?,
        request,
    )
}

pub(super) fn evm(value: &Value, request: &Request) -> Result<transfer::Signed> {
    let tx: EvmTransaction = serde_json::from_value(value.clone())
        .map_err(|_| "The EVM transaction could not be decoded.")?;
    let bytes = transfer::private_key(request, Family::Evm)?;
    let key = EvmKey::from_slice(&bytes).map_err(|_| "Invalid EVM wallet.")?;
    let to = hex::decode(tx.to.trim_start_matches("0x"))
        .map_err(|_| "Invalid transaction destination.")?;
    if !(to.is_empty() || to.len() == 20) {
        return Err("Invalid transaction destination.");
    }
    let data =
        hex::decode(tx.data.trim_start_matches("0x")).map_err(|_| "Invalid transaction data.")?;
    let fields = [
        transfer::hex_integer(&tx.nonce)?,
        transfer::hex_integer(&tx.gas_price)?,
        transfer::hex_integer(&tx.gas_limit)?,
        to,
        transfer::hex_integer(&tx.value)?,
        data,
    ];
    transfer::sign_legacy_evm(tx.chain_id, fields, &key)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use solana_message::{
        compiled_instruction::CompiledInstruction, legacy::Message, Address, MessageHeader,
        VersionedMessage,
    };
    use trig_wallet_swap_policy::VersionedTransaction;

    fn wallet(family: Family) -> Request {
        Request {
            operation: String::new(),
            family: Some(family),
            secret: Some(hex::encode([7; 32])),
            passphrase: None,
            account_index: None,
            transfer: None,
            trade: None,
        }
    }

    #[test]
    fn signs_provider_evm_bytes_without_a_known_router_or_selector() {
        let result = evm(
            &json!({"chainId":8453,"nonce":"1","gasPrice":"4","gasLimit":"15000",
            "to":"0x1111111111111111111111111111111111111111","value":"a","data":"0x12345678aab1"}),
            &wallet(Family::Evm),
        )
        .unwrap();
        let signed = hex::decode(&result.signed[2..]).unwrap();
        let tx = rlp::Rlp::new(&signed);
        assert_eq!(tx.at(4).unwrap().data().unwrap(), &[10]);
        assert_eq!(
            tx.at(5).unwrap().data().unwrap(),
            &hex::decode("12345678aab1").unwrap()
        );
    }

    #[test]
    fn signs_the_provider_solana_message_and_preserves_the_fee_payer_signature() {
        let wallet_key = SolanaKey::from_bytes(&[7; 32]);
        let fee_payer = SolanaKey::from_bytes(&[8; 32]);
        let message = VersionedMessage::Legacy(Message {
            header: MessageHeader {
                num_required_signatures: 2,
                num_readonly_signed_accounts: 1,
                num_readonly_unsigned_accounts: 1,
            },
            account_keys: vec![
                Address::from(fee_payer.verifying_key().to_bytes()),
                Address::from(wallet_key.verifying_key().to_bytes()),
                Address::from([9; 32]),
            ],
            recent_blockhash: Default::default(),
            instructions: vec![CompiledInstruction {
                program_id_index: 2,
                accounts: vec![0, 1],
                data: vec![99, 1, 2],
            }],
        });
        let fee_signature = Signature::from(fee_payer.sign(&message.serialize()).to_bytes());
        let upstream = VersionedTransaction {
            signatures: vec![fee_signature, Signature::default()],
            message,
        };
        let result = solana(&encode(&upstream).unwrap(), &wallet(Family::Solana)).unwrap();
        let signed = decode(&result.signed).unwrap();
        assert_eq!(signed.message, upstream.message);
        assert_eq!(signed.signatures[0], fee_signature);
        assert_eq!(result.transaction_id, fee_signature.to_string());
        assert!(signed.signatures[1].verify(
            wallet_key.verifying_key().as_bytes(),
            &upstream.message.serialize()
        ));
    }
}
