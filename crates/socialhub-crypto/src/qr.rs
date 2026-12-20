//! The offline in-person QR (docs/specs/offline-qr.md).
//!
//! Every device has a QR signing key (Ed25519) made on the device. Its public key and a tag
//! secret derived from it are registered with the server once, under an opaque key id. The QR
//! payload is then computed locally for every 25-second slot, without the network:
//!
//! ```text
//! v2.<slot>.<base64url(tag ‖ nonce ‖ commitment ‖ signature)>
//! ```
//!
//! - `tag` (16 bytes) = HMAC(tag secret, slot): the server finds the key with it; to anyone
//!   else it changes every slot, so two codes of the same device can't be linked.
//! - `nonce` (16 bytes): random per displayed code; the server counts uses per nonce.
//! - `commitment` (16 bytes) = SHA-256(slot, nonce, identity fingerprint): the scanner checks the
//!   identity the server returns against it (the QR's protection against a lying server) without
//!   the QR carrying the stable fingerprint in clear.
//! - `signature` (64 bytes): Ed25519 over the purpose, key id, slot, nonce and commitment.
//!
//! The same code runs on every client (web through WASM, Apple, CLI) and on the server.
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use ed25519_dalek::{Signer, SigningKey, VerifyingKey};
use hkdf::Hkdf;
use hmac::{Hmac, Mac};
use rand::{rngs::OsRng, RngCore};
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;

/// Length of one QR slot.
pub const SLOT_SECONDS: i64 = 25;
/// What the signature is for; part of every signed message.
pub const PURPOSE: &str = "in-person connect";
/// Token prefix of this format.
pub const PREFIX: &str = "v2.";
const TAG: usize = 16;
const NONCE: usize = 16;
const COMMIT: usize = 16;
const SIG: usize = 64;
const BLOB: usize = TAG + NONCE + COMMIT + SIG;
/// Longest token accepted (slot digits for the next few thousand years included).
pub const MAX_TOKEN: usize = 3 + 12 + 1 + 150;

/// The slot a Unix time (seconds) falls in.
pub fn slot_at(unix_seconds: i64) -> i64 {
    unix_seconds.div_euclid(SLOT_SECONDS)
}

/// When `slot` ends (Unix seconds).
pub fn slot_end(slot: i64) -> i64 {
    (slot + 1) * SLOT_SECONDS
}

/// A new QR signing key: `(private, public, tag_secret)`, the private key as 32 bytes.
pub fn new_key() -> (Zeroizing<[u8; 32]>, [u8; 32], Zeroizing<[u8; 32]>) {
    let mut seed = Zeroizing::new([0u8; 32]);
    OsRng.fill_bytes(seed.as_mut());
    let public = SigningKey::from_bytes(&seed).verifying_key().to_bytes();
    let tag = tag_secret(&seed);
    (seed, public, tag)
}

/// A key id the device picks when it makes a key offline: a random v4 UUID, as opaque as the
/// ones the server picks.
pub fn new_key_id() -> String {
    let mut b = [0u8; 16];
    OsRng.fill_bytes(&mut b);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    let h: String = b.iter().map(|x| format!("{x:02x}")).collect();
    format!(
        "{}-{}-{}-{}-{}",
        &h[0..8],
        &h[8..12],
        &h[12..16],
        &h[16..20],
        &h[20..32]
    )
}

/// The public key of a private QR key.
pub fn public_key(private: &[u8; 32]) -> [u8; 32] {
    SigningKey::from_bytes(private).verifying_key().to_bytes()
}

/// The tag secret, derived from the private key (the device stores one secret only). The
/// server learns it; it can't sign with it.
pub fn tag_secret(private: &[u8; 32]) -> Zeroizing<[u8; 32]> {
    let mut out = Zeroizing::new([0u8; 32]);
    Hkdf::<Sha256>::new(None, private)
        .expand(b"socialhub/qr-tag/v2", out.as_mut())
        .expect("32 bytes is a valid HKDF output length");
    out
}

/// The per-slot lookup tag of a key.
pub fn slot_tag(tag_secret: &[u8], slot: i64) -> [u8; TAG] {
    let mut mac = Hmac::<Sha256>::new_from_slice(tag_secret).expect("HMAC accepts any key size");
    mac.update(b"socialhub/qr-slot/v2\0");
    mac.update(&slot.to_be_bytes());
    let full = mac.finalize().into_bytes();
    let mut tag = [0u8; TAG];
    tag.copy_from_slice(&full[..TAG]);
    tag
}

/// The commitment to an identity fingerprint (lowercase hex SHA-256 of the identity fields).
pub fn commitment(slot: i64, nonce: &[u8; NONCE], fingerprint: &str) -> [u8; COMMIT] {
    let mut h = Sha256::new();
    h.update(b"socialhub/qr-commit/v2\0");
    h.update(slot.to_be_bytes());
    h.update(nonce);
    h.update(fingerprint.as_bytes());
    let full = h.finalize();
    let mut c = [0u8; COMMIT];
    c.copy_from_slice(&full[..COMMIT]);
    c
}

fn message(key_id: &str, slot: i64, nonce: &[u8], commit: &[u8]) -> Vec<u8> {
    let mut m = Vec::with_capacity(96);
    m.extend_from_slice(b"socialhub/qr/v2\0");
    m.extend_from_slice(PURPOSE.as_bytes());
    m.push(0);
    m.extend_from_slice(key_id.as_bytes());
    m.push(0);
    m.extend_from_slice(&slot.to_be_bytes());
    m.extend_from_slice(nonce);
    m.extend_from_slice(commit);
    m
}

/// The QR token for `slot`, signed with the device's QR key (no network). A fresh random
/// nonce unless one is given (tests).
pub fn payload(
    private: &[u8; 32],
    key_id: &str,
    fingerprint: &str,
    slot: i64,
    nonce: Option<[u8; NONCE]>,
) -> String {
    let nonce = nonce.unwrap_or_else(|| {
        let mut n = [0u8; NONCE];
        OsRng.fill_bytes(&mut n);
        n
    });
    let tag = slot_tag(tag_secret(private).as_ref(), slot);
    let commit = commitment(slot, &nonce, fingerprint);
    let signature = SigningKey::from_bytes(private).sign(&message(key_id, slot, &nonce, &commit));
    let mut blob = Vec::with_capacity(BLOB);
    blob.extend_from_slice(&tag);
    blob.extend_from_slice(&nonce);
    blob.extend_from_slice(&commit);
    blob.extend_from_slice(&signature.to_bytes());
    format!("{PREFIX}{slot}.{}", URL_SAFE_NO_PAD.encode(blob))
}

/// A parsed v2 token. Parsing checks only the shape; [`Parsed::verify`] checks the signature.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Parsed {
    pub slot: i64,
    pub tag: [u8; TAG],
    pub nonce: [u8; NONCE],
    pub commit: [u8; COMMIT],
    pub signature: [u8; SIG],
}

/// Is this a v2 token (by its prefix)?
pub fn is_v2(token: &str) -> bool {
    token.starts_with(PREFIX)
}

pub fn parse(token: &str) -> Result<Parsed> {
    ensure!(token.len() <= MAX_TOKEN, "invalid_connection_code");
    let rest = token
        .strip_prefix(PREFIX)
        .context("invalid_connection_code")?;
    let (slot_text, blob) = rest.split_once('.').context("invalid_connection_code")?;
    let slot: i64 = slot_text.parse().context("invalid_connection_code")?;
    ensure!(
        slot >= 0 && slot.to_string() == slot_text,
        "invalid_connection_code"
    );
    let blob = URL_SAFE_NO_PAD
        .decode(blob)
        .ok()
        .filter(|b| b.len() == BLOB)
        .context("invalid_connection_code")?;
    let mut p = Parsed {
        slot,
        tag: [0; TAG],
        nonce: [0; NONCE],
        commit: [0; COMMIT],
        signature: [0; SIG],
    };
    p.tag.copy_from_slice(&blob[..TAG]);
    p.nonce.copy_from_slice(&blob[TAG..TAG + NONCE]);
    p.commit
        .copy_from_slice(&blob[TAG + NONCE..TAG + NONCE + COMMIT]);
    p.signature.copy_from_slice(&blob[TAG + NONCE + COMMIT..]);
    Ok(p)
}

impl Parsed {
    /// Is the signature valid for this registered key?
    pub fn verify(&self, public: &[u8], key_id: &str) -> Result<()> {
        let public: [u8; 32] = public.try_into().ok().context("invalid_key")?;
        let key = VerifyingKey::from_bytes(&public)
            .ok()
            .context("invalid_key")?;
        let signature = ed25519_dalek::Signature::from_bytes(&self.signature);
        key.verify_strict(
            &message(key_id, self.slot, &self.nonce, &self.commit),
            &signature,
        )
        .ok()
        .context("invalid_signature")
    }

    /// Does the code commit to this identity fingerprint?
    pub fn commits_to(&self, fingerprint: &str) -> bool {
        commitment(self.slot, &self.nonce, fingerprint) == self.commit
    }

    /// The nonce as text (storage key on the server).
    pub fn nonce_text(&self) -> String {
        URL_SAFE_NO_PAD.encode(self.nonce)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const FP: &str = "3f1d6c0e8a5b4c2d9e7f6a5b4c3d2e1f0a9b8c7d6e5f4a3b2c1d0e9f8a7b6c5d";

    #[test]
    fn a_payload_verifies_and_commits_to_the_identity() {
        let (private, public, tag) = new_key();
        let token = payload(&private, "key-1", FP, 70_000_000, None);
        assert!(token.len() <= MAX_TOKEN, "{}", token.len());
        let p = parse(&token).unwrap();
        assert_eq!(p.slot, 70_000_000);
        assert_eq!(p.tag, slot_tag(tag.as_ref(), 70_000_000));
        p.verify(&public, "key-1").unwrap();
        assert!(p.commits_to(FP));
        assert!(!p.commits_to(&FP.replace('3', "4")));
    }

    #[test]
    fn signature_covers_key_id_slot_nonce_and_commitment() {
        let (private, public, _) = new_key();
        let token = payload(&private, "key-1", FP, 10, Some([7; 16]));
        let p = parse(&token).unwrap();
        assert!(p.verify(&public, "key-2").is_err());
        let (_, other, _) = new_key();
        assert!(p.verify(&other, "key-1").is_err());
        for change in 0..3 {
            let mut q = p.clone();
            match change {
                0 => q.slot += 1,
                1 => q.nonce[0] ^= 1,
                _ => q.commit[0] ^= 1,
            }
            assert!(q.verify(&public, "key-1").is_err());
        }
    }

    #[test]
    fn codes_of_one_device_share_nothing_visible() {
        let (private, _, _) = new_key();
        let a = parse(&payload(&private, "k", FP, 100, None)).unwrap();
        let b = parse(&payload(&private, "k", FP, 101, None)).unwrap();
        let c = parse(&payload(&private, "k", FP, 101, None)).unwrap();
        assert_ne!(a.tag, b.tag);
        assert_eq!(b.tag, c.tag, "one tag per slot for the server's lookup");
        assert_ne!(b.nonce, c.nonce);
        assert_ne!(a.commit, b.commit);
        assert_ne!(b.commit, c.commit);
    }

    #[test]
    fn parse_refuses_malformed_tokens() {
        let (private, _, _) = new_key();
        let good = payload(&private, "k", FP, 5, None);
        for bad in [
            "".to_string(),
            "v1.x.y".into(),
            "v2.5".into(),
            "v2.-5.AAAA".into(),
            "v2.05.AAAA".into(),
            good.replacen("v2.5.", "v2.5.A", 1),
            format!("{good}AA"),
        ] {
            assert!(parse(&bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn slots_are_25_seconds() {
        assert_eq!(slot_at(0), 0);
        assert_eq!(slot_at(24), 0);
        assert_eq!(slot_at(25), 1);
        assert_eq!(slot_at(-1), -1);
        assert_eq!(slot_end(1), 50);
    }
}
