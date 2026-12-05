//! Post-quantum hybrid primitives (docs/reports/post-quantum.md §4).
//!
//! - **Grant v2**: HPKE (RFC 9180, Base mode) with the X-Wing KEM (X25519 + ML-KEM-768,
//!   draft-connolly-cfrg-xwing-kem; HPKE KEM id 0x647a in draft-ietf-hpke-pq), HKDF-SHA256 and
//!   ChaCha20-Poly1305, on libcrux (formally verified ML-KEM). A grant stays confidential as long
//!   as *either* X25519 or ML-KEM-768 holds, so it is never weaker than the v1 X25519 grant.
//! - **ML-DSA-65** (FIPS 204) signatures, used next to Ed25519 for the account's PQ identity
//!   binding. Keys are stored as their 32-byte FIPS 204 seed; signing is deterministic with a
//!   fixed context string.
//!
//! Formats carry their version and KEM name, so a later KEM (e.g. an ML-KEM-1024 hybrid) is a new
//! `kem` value, not a redesign. Grant v1 (X25519 only) is still opened for stored data.
use crate::{b64, bytes, canonical};
use anyhow::{ensure, Result};
use hpke_rs::{Hpke, HpkePrivateKey, HpkePublicKey, Mode};
use hpke_rs_crypto::types::{AeadAlgorithm, KdfAlgorithm, KemAlgorithm};
use hpke_rs_libcrux::HpkeLibcrux;
use ml_dsa::signature::Keypair;
use ml_dsa::{EncodedSignature, EncodedVerifyingKey, MlDsa65, Signature, SigningKey, VerifyingKey};
use serde_json::{json, Value};
use zeroize::Zeroizing;

/// X-Wing encapsulation key (ML-KEM-768 key ‖ X25519 key).
pub const XWING_PUBLIC: usize = 1216;
/// X-Wing ciphertext (ML-KEM-768 ciphertext ‖ ephemeral X25519 key).
pub const XWING_ENC: usize = 1120;
/// X-Wing decapsulation key: the 32-byte seed.
pub const XWING_PRIVATE: usize = 32;
pub const MLDSA65_PUBLIC: usize = 1952;
pub const MLDSA65_SIGNATURE: usize = 3309;
/// The KEM name in grant v2 envelopes.
pub const GRANT_KEM: &str = "x-wing";
const GRANT_INFO: &[u8] = b"socialhub/recipient-grant/v2";
const SIGNATURE_CONTEXT: &[u8] = b"socialhub/ml-dsa/v1";

fn hpke() -> Hpke<HpkeLibcrux> {
    Hpke::new(
        Mode::Base,
        KemAlgorithm::XWingDraft06,
        KdfAlgorithm::HkdfSha256,
        AeadAlgorithm::ChaCha20Poly1305,
    )
}

/// A fresh X-Wing key pair: (32-byte private seed, 1,216-byte public key).
pub fn xwing_keypair() -> Result<(Zeroizing<Vec<u8>>, Vec<u8>)> {
    let pair = hpke()
        .generate_key_pair()
        .map_err(|_| anyhow::anyhow!("keygen_failed"))?;
    let (private, public) = pair.into_keys();
    let private = Zeroizing::new(private.as_slice().to_vec());
    ensure!(
        private.len() == XWING_PRIVATE && public.as_slice().len() == XWING_PUBLIC,
        "keygen_failed"
    );
    Ok((private, public.as_slice().to_vec()))
}

/// Seal `key` to an X-Wing public key. `aad` is the canonical grant context.
pub fn grant_seal(public_key: &[u8], key: &[u8], aad: &[u8]) -> Result<Value> {
    ensure!(public_key.len() == XWING_PUBLIC, "invalid_key");
    let (enc, ciphertext) = hpke()
        .seal(
            &HpkePublicKey::new(public_key.to_vec()),
            GRANT_INFO,
            aad,
            key,
            None,
            None,
            None,
        )
        .map_err(|_| anyhow::anyhow!("encryption_failed"))?;
    ensure!(enc.len() == XWING_ENC, "encryption_failed");
    Ok(json!({"v":2,"kem":GRANT_KEM,"enc":b64(enc),"ciphertext":b64(ciphertext)}))
}

/// Open a v2 grant with the recipient's X-Wing private seed.
pub fn grant_open(private_key: &[u8], grant: &Value, aad: &[u8]) -> Result<Zeroizing<Vec<u8>>> {
    ensure!(
        grant["v"] == 2 && grant["kem"] == GRANT_KEM,
        "unsupported_format"
    );
    ensure!(private_key.len() == XWING_PRIVATE, "invalid_key");
    let enc = bytes(grant, "enc")?;
    ensure!(enc.len() == XWING_ENC, "decryption_failed");
    let opened = hpke()
        .open(
            &enc,
            &HpkePrivateKey::new(private_key.to_vec()),
            GRANT_INFO,
            aad,
            &bytes(grant, "ciphertext")?,
            None,
            None,
            None,
        )
        .map_err(|_| anyhow::anyhow!("decryption_failed"))?;
    Ok(Zeroizing::new(opened))
}

fn seed(private_key: &[u8]) -> Result<ml_dsa::B32> {
    ensure!(private_key.len() == 32, "invalid_key");
    ml_dsa::B32::try_from(private_key).map_err(|_| anyhow::anyhow!("invalid_key"))
}

/// A fresh ML-DSA-65 key pair: (32-byte seed, 1,952-byte public key).
pub fn mldsa_keypair() -> Result<(Zeroizing<Vec<u8>>, Vec<u8>)> {
    let seed_bytes = Zeroizing::new(crate::stream::random_bytes::<32>().to_vec());
    let public = mldsa_public(&seed_bytes)?;
    Ok((seed_bytes, public))
}

/// The ML-DSA-65 public key for a seed.
pub fn mldsa_public(private_key: &[u8]) -> Result<Vec<u8>> {
    let key = SigningKey::<MlDsa65>::from_seed(&seed(private_key)?);
    Ok(key.verifying_key().encode().to_vec())
}

/// Deterministic ML-DSA-65 signature over the canonical JSON `message`.
pub fn mldsa_sign(private_key: &[u8], message: &Value) -> Result<Vec<u8>> {
    let key = SigningKey::<MlDsa65>::from_seed(&seed(private_key)?);
    let signature = key
        .expanded_key()
        .sign_deterministic(&canonical(message)?, SIGNATURE_CONTEXT)
        .map_err(|_| anyhow::anyhow!("signing_failed"))?;
    Ok(signature.encode().to_vec())
}

/// Verify an ML-DSA-65 signature over the canonical JSON `message`.
pub fn mldsa_verify(public_key: &[u8], message: &Value, signature: &[u8]) -> Result<()> {
    let public = EncodedVerifyingKey::<MlDsa65>::try_from(public_key)
        .map_err(|_| anyhow::anyhow!("invalid_key"))?;
    let encoded = EncodedSignature::<MlDsa65>::try_from(signature)
        .map_err(|_| anyhow::anyhow!("invalid_signature"))?;
    let signature = Signature::<MlDsa65>::decode(&encoded)
        .ok_or_else(|| anyhow::anyhow!("invalid_signature"))?;
    ensure!(
        VerifyingKey::<MlDsa65>::decode(&public).verify_with_context(
            &canonical(message)?,
            SIGNATURE_CONTEXT,
            &signature
        ),
        "invalid_signature"
    );
    Ok(())
}

/// The message both signatures of a PQ identity cover: the account id, all classical public
/// keys and both PQ public keys, so the binding can't be moved to another account or paired
/// with other classical keys.
pub fn identity_message(account_id: &Value, classical: &Value, pq: &Value) -> Value {
    json!({"purpose":"pq-identity","v":1,"account_id":account_id,
        "auth_public_key":classical["auth_public_key"],
        "signing_public_key":classical["signing_public_key"],
        "receiving_public_key":classical["receiving_public_key"],
        "pq_kem":pq["kem"],"pq_receiving_public_key":pq["receiving_public_key"],
        "pq_sig":pq["sig"],"pq_signing_public_key":pq["signing_public_key"]})
}

/// Field names of a PQ identity object (`bundle.pq`, `person.pq`).
pub const IDENTITY_FIELDS: [&str; 7] = [
    "v",
    "kem",
    "receiving_public_key",
    "sig",
    "signing_public_key",
    "signature",
    "pq_signature",
];

/// Check a PQ identity: exact shape and sizes, the Ed25519 signature by the classical signing
/// key and the ML-DSA-65 signature by the PQ signing key, both over [`identity_message`].
/// `classical` carries `auth_public_key`, `signing_public_key`, `receiving_public_key`.
pub fn verify_identity(account_id: &Value, classical: &Value, pq: &Value) -> Result<()> {
    ensure!(
        pq.as_object()
            .is_some_and(|o| o.len() == IDENTITY_FIELDS.len()
                && IDENTITY_FIELDS.iter().all(|k| o.contains_key(*k))),
        "invalid_pq_identity"
    );
    ensure!(
        pq["v"] == 1 && pq["kem"] == GRANT_KEM && pq["sig"] == "ml-dsa-65",
        "invalid_pq_identity"
    );
    let receiving = bytes(pq, "receiving_public_key")?;
    let signing = bytes(pq, "signing_public_key")?;
    ensure!(
        receiving.len() == XWING_PUBLIC && signing.len() == MLDSA65_PUBLIC,
        "invalid_pq_identity"
    );
    let message = identity_message(account_id, classical, pq);
    crate::request(
        &json!({"op":"verify","public_key":classical["signing_public_key"],
        "message":message,"signature":pq["signature"]}),
    )
    .map_err(|_| anyhow::anyhow!("invalid_pq_identity"))?;
    mldsa_verify(&signing, &message, &bytes(pq, "pq_signature")?)
        .map_err(|_| anyhow::anyhow!("invalid_pq_identity"))
}
