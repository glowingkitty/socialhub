//! Client-side primitives. Never send user secrets to this library on the server.
pub mod calls;
pub mod contact_buckets;
pub mod contact_discovery;
mod mls;
pub mod notify;
pub mod pq;
pub mod qr;
#[cfg(feature = "tls")]
pub mod tls;
use anyhow::{bail, ensure, Context, Result};
use argon2::{Algorithm, Argon2, Params, Version};
use base64::{engine::general_purpose::STANDARD, Engine};
use chacha20poly1305::{
    aead::{Aead, KeyInit, Payload},
    XChaCha20Poly1305, XNonce,
};
use ed25519_dalek::{Signer, SigningKey, VerifyingKey};
use hkdf::Hkdf;
use hmac::{Hmac, Mac};
use hpke::{kem::X25519HkdfSha256, Deserializable, Kem, Serializable};
use rand::{rngs::OsRng, RngCore};
use rand09::TryRngCore;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;

pub(crate) fn b64(bytes: impl AsRef<[u8]>) -> String {
    STANDARD.encode(bytes)
}
pub(crate) fn bytes(value: &Value, name: &str) -> Result<Vec<u8>> {
    let text = string(value, name)?;
    ensure!(text.len() <= 8 * 1024 * 1024, "input_too_large");
    STANDARD.decode(text).context("invalid_base64")
}
pub(crate) fn string<'a>(value: &'a Value, name: &str) -> Result<&'a str> {
    value
        .get(name)
        .and_then(Value::as_str)
        .context("invalid_request")
}
fn key32(value: &Value, name: &str) -> Result<Zeroizing<[u8; 32]>> {
    let data = Zeroizing::new(bytes(value, name)?);
    Ok(Zeroizing::new(
        data.as_slice()
            .try_into()
            .map_err(|_| anyhow::anyhow!("invalid_key"))?,
    ))
}
/// The key commitment ("seal") of an end-to-end encrypted post (docs/specs/report-evidence.md):
/// HMAC-SHA256 keyed with the post's content key over a domain label and the post id. The author's
/// client puts it in the signed header, so the server can later check that a content key a
/// reporter discloses is the key the author sealed the post with, before it opens the stored
/// ciphertext. XChaCha20-Poly1305 alone is not key-committing; this makes the evidence unique.
/// It reveals nothing about the content: the content key is random and never leaves a device
/// except in a report.
pub fn post_key_commitment(key: &[u8], post_id: &str) -> String {
    b64(commitment_mac(key, post_id).finalize().into_bytes())
}
/// Constant-time check of a disclosed post content key against its stored commitment.
pub fn verify_post_key_commitment(key: &[u8], post_id: &str, commitment: &str) -> bool {
    let Ok(tag) = STANDARD.decode(commitment) else {
        return false;
    };
    key.len() == 32 && commitment_mac(key, post_id).verify_slice(&tag).is_ok()
}
fn commitment_mac(key: &[u8], post_id: &str) -> Hmac<Sha256> {
    let mut mac = <Hmac<Sha256> as Mac>::new_from_slice(key).expect("HMAC takes any key length");
    mac.update(b"socialhub/post-key-commitment/v1\0");
    mac.update(post_id.as_bytes());
    mac
}
/// Message franking (docs/specs/report-evidence.md "Chats"): the sender's commitment to one
/// message. `key` is 32 random bytes that travel inside the encryption, `scope` the chat (or the
/// message request) and `body` the message without the key. It reveals nothing without the key.
pub fn message_commitment(key: &[u8], scope: &str, sender: &str, body: &Value) -> Result<String> {
    Ok(b64(message_mac(key, scope, sender, body)?
        .finalize()
        .into_bytes()))
}
/// Constant-time check of a disclosed message against the sender's commitment.
pub fn verify_message_commitment(
    key: &[u8],
    scope: &str,
    sender: &str,
    body: &Value,
    commitment: &str,
) -> bool {
    let Ok(tag) = STANDARD.decode(commitment) else {
        return false;
    };
    key.len() == 32
        && message_mac(key, scope, sender, body).is_ok_and(|mac| mac.verify_slice(&tag).is_ok())
}
fn message_mac(key: &[u8], scope: &str, sender: &str, body: &Value) -> Result<Hmac<Sha256>> {
    let mut mac = <Hmac<Sha256> as Mac>::new_from_slice(key).expect("HMAC takes any key length");
    mac.update(b"socialhub/message-franking/v1\0");
    // Ids never contain a zero byte, so the parts can't run into each other.
    for part in [scope, sender] {
        mac.update(part.as_bytes());
        mac.update(&[0]);
    }
    mac.update(&canonical(body)?);
    Ok(mac)
}
/// Check a registration nonce against a domain-separated SHA-256 work target.
pub fn registration_work(challenge_id: &str, nonce: &str, counter: u64, bits: u8) -> bool {
    let mut work = Sha256::new();
    work.update(b"socialhub/device-registration/v1\0");
    work.update(challenge_id.as_bytes());
    work.update(nonce.as_bytes());
    work.update(counter.to_be_bytes());
    let mut remaining = u32::from(bits);
    for byte in work.finalize() {
        let required = remaining.min(8);
        if byte.leading_zeros() < required {
            return false;
        }
        remaining -= required;
        if remaining == 0 {
            return true;
        }
    }
    false
}

pub fn canonical(value: &Value) -> Result<Vec<u8>> {
    fn validate(v: &Value, needs_sort: &mut bool) -> Result<()> {
        match v {
            Value::Number(n) => ensure!(n.is_i64() || n.is_u64(), "invalid_metadata"),
            Value::Array(a) => {
                for v in a {
                    validate(v, needs_sort)?;
                }
            }
            Value::Object(m) => {
                *needs_sort |= !m.keys().is_sorted();
                for v in m.values() {
                    validate(v, needs_sort)?;
                }
            }
            _ => (),
        }
        Ok(())
    }
    let mut needs_sort = false;
    validate(value, &mut needs_sort)?;
    // serde_json can use insertion-ordered maps when another dependency enables preserve_order.
    // The existing wire format requires sorted keys regardless of how this binary was built.
    if needs_sort {
        let mut sorted = value.clone();
        sorted.sort_all_objects();
        return Ok(serde_json::to_vec(&sorted)?);
    }
    Ok(serde_json::to_vec(value)?)
}
fn working_key(key: &[u8], context: &Value) -> Result<Zeroizing<[u8; 32]>> {
    ensure!(key.len() == 32, "invalid_key");
    let mut output = Zeroizing::new([0; 32]);
    let info = [b"socialhub/aead/v1/".as_slice(), &canonical(context)?].concat();
    Hkdf::<Sha256>::new(None, key)
        .expand(&info, output.as_mut())
        .map_err(|_| anyhow::anyhow!("invalid_context"))?;
    Ok(output)
}
fn seal(key: &[u8], plaintext: &[u8], context: &Value) -> Result<Value> {
    let derived = working_key(key, context)?;
    let mut nonce = [0; 24];
    OsRng.fill_bytes(&mut nonce);
    let cipher = XChaCha20Poly1305::new_from_slice(derived.as_ref())
        .map_err(|_| anyhow::anyhow!("invalid_key"))?;
    let encrypted = cipher
        .encrypt(
            XNonce::from_slice(&nonce),
            Payload {
                msg: plaintext,
                aad: &canonical(context)?,
            },
        )
        .map_err(|_| anyhow::anyhow!("encryption_failed"))?;
    Ok(json!({"v":1,"nonce":b64(nonce),"ciphertext":b64(encrypted)}))
}
fn open(key: &[u8], envelope: &Value, context: &Value) -> Result<Zeroizing<Vec<u8>>> {
    ensure!(envelope["v"] == 1, "unsupported_format");
    let nonce = bytes(envelope, "nonce")?;
    ensure!(nonce.len() == 24, "invalid_nonce");
    let derived = working_key(key, context)?;
    let cipher = XChaCha20Poly1305::new_from_slice(derived.as_ref())
        .map_err(|_| anyhow::anyhow!("invalid_key"))?;
    let encrypted = bytes(envelope, "ciphertext")?;
    Ok(Zeroizing::new(
        cipher
            .decrypt(
                XNonce::from_slice(&nonce),
                Payload {
                    msg: &encrypted,
                    aad: &canonical(context)?,
                },
            )
            .map_err(|_| anyhow::anyhow!("decryption_failed"))?,
    ))
}
/// A separate 256-bit key for one named use of a 32-byte root key (HKDF-SHA256), so a root
/// key never serves two purposes directly (for example a backup key and its media subkey).
pub fn subkey(key: &[u8], label: &str) -> Result<Zeroizing<[u8; 32]>> {
    ensure!(key.len() == 32, "invalid_key");
    ensure!(!label.is_empty(), "invalid_context");
    let mut output = Zeroizing::new([0; 32]);
    Hkdf::<Sha256>::new(Some(b"socialhub/subkey/v1".as_slice()), key)
        .expand(label.as_bytes(), output.as_mut())
        .map_err(|_| anyhow::anyhow!("invalid_context"))?;
    Ok(output)
}
/// Seal raw bytes into the standard v1 envelope without the JSON/base64 request API (and its
/// 8 MiB input guard). Used for large local data such as the encrypted device journal.
pub fn seal_bytes(key: &[u8], plaintext: &[u8], context: &Value) -> Result<Value> {
    seal(key, plaintext, context)
}
/// Open a v1 envelope of up to `LARGE_LIMIT` bytes.
pub fn open_bytes(key: &[u8], envelope: &Value, context: &Value) -> Result<Zeroizing<Vec<u8>>> {
    ensure!(envelope["v"] == 1, "unsupported_format");
    let nonce = STANDARD
        .decode(string(envelope, "nonce")?)
        .context("invalid_base64")?;
    ensure!(nonce.len() == 24, "invalid_nonce");
    let encoded = string(envelope, "ciphertext")?;
    ensure!(encoded.len() <= LARGE_LIMIT / 3 * 4 + 4, "input_too_large");
    let encrypted = STANDARD.decode(encoded).context("invalid_base64")?;
    let derived = working_key(key, context)?;
    let cipher = XChaCha20Poly1305::new_from_slice(derived.as_ref())
        .map_err(|_| anyhow::anyhow!("invalid_key"))?;
    Ok(Zeroizing::new(
        cipher
            .decrypt(
                XNonce::from_slice(&nonce),
                Payload {
                    msg: &encrypted,
                    aad: &canonical(context)?,
                },
            )
            .map_err(|_| anyhow::anyhow!("decryption_failed"))?,
    ))
}
pub const LARGE_LIMIT: usize = 96 * 1024 * 1024;
fn password_key(password: &str, salt: &[u8]) -> Result<Zeroizing<[u8; 32]>> {
    ensure!(
        (12..=1024).contains(&password.len()),
        "invalid_password_length"
    );
    ensure!(salt.len() == 16, "invalid_salt");
    let params = Params::new(65536, 3, 4, Some(32))?;
    let mut key = Zeroizing::new([0; 32]);
    Argon2::new(Algorithm::Argon2id, Version::V0x13, params).hash_password_into(
        password.as_bytes(),
        salt,
        key.as_mut(),
    )?;
    Ok(key)
}
/// A device-local app-lock PIN check value (docs/specs/account-security.md): Argon2id
/// (19 MiB, t=2, p=1) over the PIN with a 16-byte salt. It only guards a UI lock; it never
/// protects key material.
pub fn pin_hash(pin: &str, salt: &[u8]) -> Result<[u8; 32]> {
    ensure!(salt.len() == 16, "invalid_salt");
    let params = Params::new(19456, 2, 1, Some(32))?;
    let mut out = [0; 32];
    Argon2::new(Algorithm::Argon2id, Version::V0x13, params).hash_password_into(
        pin.as_bytes(),
        salt,
        &mut out,
    )?;
    Ok(out)
}
fn wrap_password(key: &[u8], password: &str, context: &Value) -> Result<Value> {
    Ok(wrap_password_with_proof(key, password, context)?.0)
}
/// A new password wrapper and its login proof from one Argon2id run.
fn wrap_password_with_proof(
    key: &[u8],
    password: &str,
    context: &Value,
) -> Result<(Value, String)> {
    let mut salt = [0; 16];
    OsRng.fill_bytes(&mut salt);
    let derived = password_key(password, &salt)?;
    Ok((
        json!({"kind":"password","v":1,"salt":b64(salt),"kdf":{"name":"argon2id","memory_kib":65536,"iterations":3,"parallelism":4},"envelope":seal(derived.as_ref(),key,context)?}),
        login_proof(&derived)?,
    ))
}
fn login_proof(key: &[u8; 32]) -> Result<String> {
    let mut proof = Zeroizing::new([0; 32]);
    Hkdf::<Sha256>::new(Some(b"socialhub login proof"), key)
        .expand(b"socialhub password login proof v1", proof.as_mut())
        .map_err(|_| anyhow::anyhow!("kdf_failed"))?;
    Ok(b64(proof.as_ref()))
}
fn unwrap_password(wrapper: &Value, password: &str, context: &Value) -> Result<Zeroizing<Vec<u8>>> {
    ensure!(
        wrapper["kind"] == "password" && wrapper["v"] == 1,
        "unsupported_format"
    );
    ensure!(
        wrapper["kdf"]
            == json!({"name":"argon2id","memory_kib":65536,"iterations":3,"parallelism":4}),
        "unsupported_kdf"
    );
    let key = password_key(password, &bytes(wrapper, "salt")?)?;
    open(key.as_ref(), &wrapper["envelope"], context)
}
/// The login proof for the password (docs/specs/login.md): one HKDF step away from the
/// Argon2id key that wraps the master key, so the server can check a password without ever
/// seeing it or anything that unwraps the master. The server stores SHA-256 of the proof.
/// Also returns the derived wrapping key, so the client runs Argon2id only once per login.
fn password_login_proof(password: &str, salt: &[u8]) -> Result<Value> {
    let key = password_key(password, salt)?;
    Ok(json!({"proof":login_proof(&key)?,"key":b64(key.as_ref())}))
}
fn prf_key(prf: &[u8], salt: &[u8]) -> Result<Zeroizing<[u8; 32]>> {
    ensure!(prf.len() == 32 && salt.len() == 16, "invalid_prf");
    let mut out = Zeroizing::new([0; 32]);
    Hkdf::<Sha256>::new(Some(salt), prf)
        .expand(b"socialhub/passkey-prf/v1", out.as_mut())
        .map_err(|_| anyhow::anyhow!("invalid_prf"))?;
    Ok(out)
}
pub fn request(value: &Value) -> Result<Value> {
    match string(value, "op")? {
        "random_key" => {
            let mut k = Zeroizing::new([0; 32]);
            OsRng.fill_bytes(k.as_mut());
            Ok(json!({"key":b64(k.as_ref())}))
        }
        "seal" => seal(
            key32(value, "key")?.as_ref(),
            &bytes(value, "plaintext")?,
            &value["context"],
        ),
        "open" => Ok(
            json!({"plaintext":b64(open(key32(value,"key")?.as_ref(),&value["envelope"],&value["context"])?)}),
        ),
        "post_key_commitment" => Ok(
            json!({"commitment":post_key_commitment(key32(value,"key")?.as_ref(),string(value,"post_id")?)}),
        ),
        "password_wrap" => wrap_password(
            &bytes(value, "key")?,
            string(value, "password")?,
            &value["context"],
        ),
        "password_unwrap" => match value.get("derived_key") {
            // A wrapping key already derived by `password_login_proof` (same salt).
            Some(_) => Ok(
                json!({"key":b64(open(key32(value,"derived_key")?.as_ref(),&value["wrapper"]["envelope"],&value["context"])?)}),
            ),
            None => Ok(
                json!({"key":b64(unwrap_password(&value["wrapper"],string(value,"password")?,&value["context"])?)}),
            ),
        },
        "password_wrap_with_proof" => {
            let (wrapper, proof) = wrap_password_with_proof(
                &bytes(value, "key")?,
                string(value, "password")?,
                &value["context"],
            )?;
            Ok(json!({"wrapper":wrapper,"proof":proof}))
        }
        "password_login_proof" => {
            password_login_proof(string(value, "password")?, &bytes(value, "salt")?)
        }
        "prf_wrap" => {
            let mut salt = [0; 16];
            OsRng.fill_bytes(&mut salt);
            let prf = Zeroizing::new(bytes(value, "prf")?);
            let key = prf_key(&prf, &salt)?;
            Ok(
                json!({"v":1,"kind":"prf","salt":b64(salt),"envelope":seal(key.as_ref(),&bytes(value,"key")?,&value["context"])?}),
            )
        }
        "prf_unwrap" => {
            let w = &value["wrapper"];
            ensure!(w["v"] == 1 && w["kind"] == "prf", "unsupported_format");
            let prf = Zeroizing::new(bytes(value, "prf")?);
            let key = prf_key(&prf, &bytes(w, "salt")?)?;
            Ok(json!({"key":b64(open(key.as_ref(),&w["envelope"],&value["context"])?)}))
        }
        "signing_keypair" => {
            let secret = SigningKey::generate(&mut OsRng);
            Ok(
                json!({"private_key":b64(secret.to_bytes()),"public_key":b64(secret.verifying_key().to_bytes())}),
            )
        }
        "sign" => {
            let key = key32(value, "private_key")?;
            let signer = SigningKey::from_bytes(&key);
            Ok(json!({"signature":b64(signer.sign(&canonical(&value["message"])?).to_bytes())}))
        }
        "verify" => {
            let public: [u8; 32] = bytes(value, "public_key")?
                .try_into()
                .map_err(|_| anyhow::anyhow!("invalid_key"))?;
            let key = VerifyingKey::from_bytes(&public)?;
            let signature = ed25519_dalek::Signature::from_slice(&bytes(value, "signature")?)?;
            key.verify_strict(&canonical(&value["message"])?, &signature)
                .map_err(|_| anyhow::anyhow!("invalid_signature"))?;
            Ok(json!({"valid":true}))
        }
        "receiving_keypair" if value["kem"] == pq::GRANT_KEM => {
            let (secret, public) = pq::xwing_keypair()?;
            Ok(
                json!({"kem":pq::GRANT_KEM,"private_key":b64(secret.as_slice()),"public_key":b64(public)}),
            )
        }
        "receiving_keypair" => {
            ensure!(
                value["kem"].is_null() || value["kem"] == "x25519",
                "invalid_request"
            );
            let (secret, public) =
                X25519HkdfSha256::gen_keypair(&mut rand09::rngs::OsRng.unwrap_err());
            Ok(json!({"private_key":b64(secret.to_bytes()),"public_key":b64(public.to_bytes())}))
        }
        // The grant format follows the recipient key: an X-Wing key (1,216 bytes) gets a hybrid
        // v2 grant, a legacy X25519 key (32 bytes) a v1 grant. `require_pq` refuses v1, so a
        // caller that knows the recipient has a PQ key can never be talked into a classical grant.
        "grant_wrap" => {
            let raw = bytes(value, "public_key")?;
            let context = canonical(&value["context"])?;
            if raw.len() == pq::XWING_PUBLIC {
                return pq::grant_seal(&raw, &bytes(value, "key")?, &context);
            }
            ensure!(value["require_pq"] != true, "pq_required");
            let public = <X25519HkdfSha256 as Kem>::PublicKey::from_bytes(&raw)?;
            let (enc, mut sender) = hpke::setup_sender::<
                hpke::aead::ChaCha20Poly1305,
                hpke::kdf::HkdfSha256,
                X25519HkdfSha256,
                _,
            >(
                &hpke::OpModeS::Base,
                &public,
                b"socialhub/recipient-grant/v1",
                &mut rand09::rngs::OsRng.unwrap_err(),
            )?;
            Ok(
                json!({"v":1,"enc":b64(enc.to_bytes()),"ciphertext":b64(sender.seal(&bytes(value,"key")?,&context)?)}),
            )
        }
        // v2 grants open with `pq_private_key` (X-Wing seed), v1 grants with `private_key`
        // (X25519). A caller passes both; each format only ever uses its own key.
        "grant_open" => {
            let g = &value["grant"];
            if g["v"] == 2 {
                let secret = Zeroizing::new(bytes(value, "pq_private_key")?);
                let key = pq::grant_open(&secret, g, &canonical(&value["context"])?)?;
                return Ok(json!({"key":b64(key.as_slice()),"v":2}));
            }
            ensure!(g["v"] == 1, "unsupported_format");
            ensure!(value["require_pq"] != true, "pq_required");
            let secret_bytes = Zeroizing::new(bytes(value, "private_key")?);
            let secret = <X25519HkdfSha256 as Kem>::PrivateKey::from_bytes(&secret_bytes)?;
            let enc = <X25519HkdfSha256 as Kem>::EncappedKey::from_bytes(&bytes(g, "enc")?)?;
            let mut receiver = hpke::setup_receiver::<
                hpke::aead::ChaCha20Poly1305,
                hpke::kdf::HkdfSha256,
                X25519HkdfSha256,
            >(
                &hpke::OpModeR::Base,
                &secret,
                &enc,
                b"socialhub/recipient-grant/v1",
            )?;
            Ok(
                json!({"key":b64(receiver.open(&bytes(g,"ciphertext")?,&canonical(&value["context"] )?)?),"v":1}),
            )
        }
        "pq_signing_keypair" => {
            let (secret, public) = pq::mldsa_keypair()?;
            Ok(json!({"private_key":b64(secret.as_slice()),"public_key":b64(public)}))
        }
        "pq_sign" => {
            let secret = Zeroizing::new(bytes(value, "private_key")?);
            Ok(json!({"signature":b64(pq::mldsa_sign(&secret, &value["message"])?)}))
        }
        // A person's PQ identity (`person.pq`) against their account id and classical keys.
        "pq_verify_identity" => {
            pq::verify_identity(
                &value["person"]["id"],
                &value["person"],
                &value["person"]["pq"],
            )?;
            Ok(json!({"valid":true}))
        }
        "pq_verify" => {
            pq::mldsa_verify(
                &bytes(value, "public_key")?,
                &value["message"],
                &bytes(value, "signature")?,
            )
            .map_err(|_| anyhow::anyhow!("invalid_signature"))?;
            Ok(json!({"valid":true}))
        }
        "digest" => Ok(json!({"digest":b64(Sha256::digest(canonical(&value["message"])?))})),
        "mls" => mls::request(value),
        op @ ("call_keys" | "call_frame_seal" | "call_frame_open") => calls::request(op, value),
        _ => bail!("unknown_operation"),
    }
}
pub fn dispatch(input: &str) -> Result<String, String> {
    if input.len() > 8 * 1024 * 1024 {
        return Err("input_too_large".into());
    }
    let result = serde_json::from_str(input)
        .map_err(|_| anyhow::anyhow!("invalid_request"))
        .and_then(|v| request(&v));
    result
        .and_then(|v| Ok(serde_json::to_string(&v)?))
        .map_err(|e| {
            let message = e.to_string();
            match message.as_str() {
                "decryption_failed"
                | "invalid_signature"
                | "unsupported_format"
                | "unsupported_kdf"
                | "invalid_password_length"
                | "input_too_large"
                | "missing_group"
                | "pq_required"
                | "mls_rejected" => message,
                _ => "invalid_request".into(),
            }
        })
}
#[cfg(target_arch = "wasm32")]
#[wasm_bindgen::prelude::wasm_bindgen]
pub fn crypto_request(input: &str) -> Result<String, wasm_bindgen::JsValue> {
    dispatch(input).map_err(|e| wasm_bindgen::JsValue::from_str(&e))
}
/// Browser byte API for media chunks (no base64/JSON on the hot path).
#[cfg(target_arch = "wasm32")]
#[wasm_bindgen::prelude::wasm_bindgen]
pub fn media_chunk(
    seal: bool,
    key: &[u8],
    prefix: &[u8],
    context_json: &str,
    index: u64,
    last: bool,
    data: &[u8],
) -> Result<Vec<u8>, wasm_bindgen::JsValue> {
    let fail = |e: anyhow::Error| wasm_bindgen::JsValue::from_str(&e.to_string());
    let context: Value = serde_json::from_str(context_json)
        .map_err(|_| wasm_bindgen::JsValue::from_str("invalid_context"))?;
    let k = stream::StreamKey::new(key, prefix, &context).map_err(fail)?;
    if seal {
        k.seal(index, last, data).map_err(fail)
    } else {
        k.open(index, last, data).map(|p| p.to_vec()).map_err(fail)
    }
}

/// Chunked, seekable media encryption (STREAM construction over XChaCha20-Poly1305).
///
/// A random per-file key is expanded with HKDF over the canonical object context (object id,
/// purpose, sizes), so a key or chunk can never be reused for another object. Chunk `i` uses the
/// nonce `prefix(15) ‖ i (u64 BE) ‖ last(1)`: chunks cannot be reordered, dropped from the end or
/// moved between files, and each one decrypts on its own for seeking. Byte API, no base64/JSON.
pub mod stream {
    use super::*;
    pub use zeroize::Zeroizing;
    pub const CHUNK_SIZE: usize = 1024 * 1024;
    pub const TAG: usize = 16;
    pub const PREFIX: usize = 15;

    pub struct StreamKey {
        key: Zeroizing<[u8; 32]>,
        prefix: [u8; PREFIX],
        aad: Vec<u8>,
    }
    impl StreamKey {
        pub fn new(file_key: &[u8], prefix: &[u8], context: &Value) -> Result<Self> {
            ensure!(file_key.len() == 32, "invalid_key");
            ensure!(prefix.len() == PREFIX, "invalid_nonce");
            let aad = canonical(context)?;
            let mut key = Zeroizing::new([0; 32]);
            Hkdf::<Sha256>::new(None, file_key)
                .expand(
                    &[b"socialhub/media/v1/".as_slice(), &aad].concat(),
                    key.as_mut(),
                )
                .map_err(|_| anyhow::anyhow!("invalid_context"))?;
            Ok(Self {
                key,
                prefix: prefix.try_into().unwrap(),
                aad,
            })
        }
        fn nonce(&self, index: u64, last: bool) -> [u8; 24] {
            let mut n = [0; 24];
            n[..PREFIX].copy_from_slice(&self.prefix);
            n[PREFIX..23].copy_from_slice(&index.to_be_bytes());
            n[23] = last as u8;
            n
        }
        fn cipher(&self) -> XChaCha20Poly1305 {
            XChaCha20Poly1305::new_from_slice(self.key.as_ref()).expect("32-byte key")
        }
        pub fn seal(&self, index: u64, last: bool, plaintext: &[u8]) -> Result<Vec<u8>> {
            ensure!(plaintext.len() <= CHUNK_SIZE, "chunk_too_large");
            self.cipher()
                .encrypt(
                    XNonce::from_slice(&self.nonce(index, last)),
                    Payload {
                        msg: plaintext,
                        aad: &self.aad,
                    },
                )
                .map_err(|_| anyhow::anyhow!("encryption_failed"))
        }
        pub fn open(
            &self,
            index: u64,
            last: bool,
            ciphertext: &[u8],
        ) -> Result<Zeroizing<Vec<u8>>> {
            ensure!(
                ciphertext.len() >= TAG && ciphertext.len() <= CHUNK_SIZE + TAG,
                "invalid_chunk"
            );
            Ok(Zeroizing::new(
                self.cipher()
                    .decrypt(
                        XNonce::from_slice(&self.nonce(index, last)),
                        Payload {
                            msg: ciphertext,
                            aad: &self.aad,
                        },
                    )
                    .map_err(|_| anyhow::anyhow!("chunk_integrity_failed"))?,
            ))
        }
    }
    pub fn random_bytes<const N: usize>() -> [u8; N] {
        let mut b = [0; N];
        OsRng.fill_bytes(&mut b);
        b
    }
    /// Plaintext chunk count for a file of `size` bytes (an empty file has one empty chunk).
    pub fn chunk_count(size: u64) -> u64 {
        size.div_ceil(CHUNK_SIZE as u64).max(1)
    }
    /// Total ciphertext bytes for a file of `size` bytes.
    pub fn ciphertext_size(size: u64) -> u64 {
        size + chunk_count(size) * TAG as u64
    }

    #[cfg(test)]
    mod tests {
        use super::*;
        #[test]
        fn chunks_are_bound_to_index_finality_and_context() {
            let key = random_bytes::<32>();
            let prefix = random_bytes::<PREFIX>();
            let ctx = json!({"object_id":"a","chunks":2});
            let s = StreamKey::new(&key, &prefix, &ctx).unwrap();
            let c0 = s.seal(0, false, b"first").unwrap();
            let c1 = s.seal(1, true, b"second").unwrap();
            assert_eq!(&*s.open(0, false, &c0).unwrap(), b"first");
            assert_eq!(&*s.open(1, true, &c1).unwrap(), b"second");
            assert!(s.open(1, true, &c0).is_err(), "reordered chunk");
            assert!(s.open(0, true, &c0).is_err(), "truncated stream");
            let other =
                StreamKey::new(&key, &prefix, &json!({"object_id":"b","chunks":2})).unwrap();
            assert!(
                other.open(0, false, &c0).is_err(),
                "moved to another object"
            );
            // Deterministic for a given key/nonce: resumed uploads re-encrypt identical bytes.
            assert_eq!(s.seal(0, false, b"first").unwrap(), c0);
            assert_eq!(chunk_count(0), 1);
            assert_eq!(chunk_count(CHUNK_SIZE as u64 + 1), 2);
            assert_eq!(ciphertext_size(10), 26);
        }
    }
}

#[cfg(test)]
mod commitment_tests {
    use super::*;

    #[test]
    fn canonical_metadata_has_the_same_wire_order_with_or_without_insertion_order() {
        let value: Value = serde_json::from_str(r#"{"z":[{"y":2,"a":1}],"a":0}"#).unwrap();
        assert_eq!(
            canonical(&value).unwrap(),
            br#"{"a":0,"z":[{"a":1,"y":2}]}"#
        );
    }

    #[test]
    fn a_post_key_commitment_binds_the_key_and_the_post() {
        let key = [7u8; 32];
        let c = post_key_commitment(&key, "post-a");
        assert!(verify_post_key_commitment(&key, "post-a", &c));
        assert!(
            !verify_post_key_commitment(&[8u8; 32], "post-a", &c),
            "other key"
        );
        assert!(
            !verify_post_key_commitment(&key, "post-b", &c),
            "other post"
        );
        assert!(
            !verify_post_key_commitment(&key[..16], "post-a", &c),
            "short key"
        );
        assert!(
            !verify_post_key_commitment(&key, "post-a", "not base64!"),
            "garbage"
        );
        let via_request =
            request(&json!({"op":"post_key_commitment","key":b64(key),"post_id":"post-a"}))
                .unwrap();
        assert_eq!(via_request["commitment"], c);
    }
}
