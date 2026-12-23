//! Safety numbers for contacts added without meeting (privacy stage e, PA-15).
//!
//! Signal's published numeric fingerprint, unchanged (libsignal `fingerprint.rs`, version 0
//! hash, 5200 SHA-512 iterations, 30 digits per side, the lower side first): both people see
//! the same 60 digits and compare them in person or over another channel. No new
//! cryptography: only the identity key differs, the account's Ed25519 `identity_key` (32
//! bytes, the key that also signs its post-quantum identity) instead of Signal's 33-byte
//! Curve25519 key, and the stable identifier is the account id.
//!
//! Contacts (shared contact format, docs/specs/privacy-architecture.md) carry
//! `verified: "qr"|"safety_number"|null`: a QR exchange proves the keys in person and is
//! verified at once; a remote contact starts unverified and shows its safety number; a changed
//! identity key clears the mark.
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use serde_json::{json, Value};
use sha2::{Digest, Sha512};

/// Signal's iteration count for numeric fingerprints.
pub const ITERATIONS: u32 = 5200;
/// Digits in the full number (30 per person).
pub const DIGITS: usize = 60;

/// One person's 30-digit half: Signal's `get_fingerprint` and `get_encoded_string`.
pub fn fingerprint(stable_id: &[u8], identity_key: &[u8]) -> String {
    let mut hash = Sha512::new();
    hash.update([0u8, 0u8]);
    hash.update(identity_key);
    hash.update(stable_id);
    hash.update(identity_key);
    let mut buf = hash.finalize();
    for _ in 1..ITERATIONS {
        let mut hash = Sha512::new();
        hash.update(&buf[..]);
        hash.update(identity_key);
        buf = hash.finalize();
    }
    buf[..30]
        .chunks(5)
        .map(|c| {
            let n = c.iter().fold(0u64, |acc, b| (acc << 8) | *b as u64) % 100_000;
            format!("{n:05}")
        })
        .collect()
}

/// The 60 digits both people see: the two halves, the smaller one first.
pub fn safety_number(
    local_id: &[u8],
    local_key: &[u8],
    remote_id: &[u8],
    remote_key: &[u8],
) -> String {
    let local = fingerprint(local_id, local_key);
    let remote = fingerprint(remote_id, remote_key);
    if local < remote {
        local + &remote
    } else {
        remote + &local
    }
}

/// Twelve groups of five digits, as shown on screen.
pub fn display(number: &str) -> String {
    number
        .as_bytes()
        .chunks(5)
        .map(|c| std::str::from_utf8(c).unwrap_or_default())
        .collect::<Vec<_>>()
        .join(" ")
}

/// Digits only, so a number read aloud or pasted with spaces compares equal.
pub fn normalized(number: &str) -> String {
    number.chars().filter(char::is_ascii_digit).collect()
}

/// How a contact was added.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AddedVia {
    /// In person: a scanned QR code (or NFC tag) carrying the identity fingerprint.
    Qr,
    /// Anything else: directory, message request, link, contact discovery, invite.
    Remote,
}

/// The `verified` value a new contact starts with.
pub fn verified_on_add(via: AddedVia) -> Value {
    match via {
        AddedVia::Qr => json!("qr"),
        AddedVia::Remote => Value::Null,
    }
}

fn key(contact: &Value) -> Result<Vec<u8>> {
    let key = URL_SAFE_NO_PAD
        .decode(
            contact["identity_key"]
                .as_str()
                .context("invalid_contact")?,
        )
        .context("invalid_contact")?;
    ensure!(key.len() == 32, "invalid_contact");
    Ok(key)
}

/// The safety number with a contact in the shared contact format (`peer_id`, `identity_key`).
pub fn for_contact(own_id: &str, own_identity_key: &[u8], contact: &Value) -> Result<String> {
    ensure!(own_identity_key.len() == 32, "invalid_identity_key");
    let peer = contact["peer_id"].as_str().context("invalid_contact")?;
    Ok(safety_number(
        own_id.as_bytes(),
        own_identity_key,
        peer.as_bytes(),
        &key(contact)?,
    ))
}

/// What the contact screen shows: `{safety_number, verified, show}`; `show` is true for a
/// contact that is not verified yet (a remote contact).
pub fn summary(own_id: &str, own_identity_key: &[u8], contact: &Value) -> Result<Value> {
    let number = for_contact(own_id, own_identity_key, contact)?;
    Ok(json!({
        "safety_number": display(&number),
        "verified": contact["verified"],
        "show": contact["verified"].is_null(),
    }))
}

/// The user compared the numbers and they match: mark the contact verified. A number that
/// does not match leaves the contact as it was and fails with `safety_number_mismatch`.
pub fn mark_verified(
    own_id: &str,
    own_identity_key: &[u8],
    contact: &mut Value,
    compared: &str,
) -> Result<()> {
    let number = for_contact(own_id, own_identity_key, contact)?;
    ensure!(normalized(compared) == number, "safety_number_mismatch");
    if contact["verified"] != "qr" {
        contact["verified"] = json!("safety_number");
    }
    Ok(())
}

/// A contact's identity key changed (a new install, or someone in between): store the new key
/// and clear the mark, so the new safety number is shown again. Returns whether it changed.
pub fn identity_changed(contact: &mut Value, new_identity_key: &str) -> bool {
    if contact["identity_key"] == new_identity_key {
        return false;
    }
    contact["identity_key"] = json!(new_identity_key);
    contact["verified"] = Value::Null;
    true
}
