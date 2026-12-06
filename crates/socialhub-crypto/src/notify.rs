//! Sealed notification previews (docs/specs/push-notifications.md "Content notifications").
//!
//! The sender's device seals a short JSON preview to each recipient device's notification key;
//! the server only passes it on inside the push, and the recipient device opens it (Apple:
//! Notification Service Extension, web: service worker). HPKE (RFC 9180) Base mode with
//! DHKEM(X25519, HKDF-SHA256), HKDF-SHA256 and AES-128-GCM, `info` =
//! `socialhub-notification-v1`, empty AAD. Wire: `b64url(enc (32 bytes) ‖ ciphertext)`.
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use hpke::{
    aead::AesGcm128, kdf::HkdfSha256, kem::X25519HkdfSha256, Deserializable, Kem, OpModeR, OpModeS,
    Serializable,
};
use rand09::{CryptoRng, RngCore, TryRngCore};
use zeroize::Zeroizing;

/// HPKE `info` of every sealed preview.
pub const INFO: &[u8] = b"socialhub-notification-v1";
/// Largest preview plaintext (JSON bytes) before sealing.
pub const MAX_PLAINTEXT: usize = 512;
/// Length of the encapsulated key at the start of the wire format.
pub const ENC_LENGTH: usize = 32;

fn decode(text: &str) -> Result<Vec<u8>> {
    URL_SAFE_NO_PAD
        .decode(text.trim_end_matches('='))
        .context("invalid_base64url")
}

/// A fresh notification key pair: `(private, public)`, both b64url (32 bytes each).
pub fn keypair() -> (Zeroizing<String>, String) {
    let (secret, public) = X25519HkdfSha256::gen_keypair(&mut rand09::rngs::OsRng.unwrap_err());
    (
        Zeroizing::new(URL_SAFE_NO_PAD.encode(secret.to_bytes())),
        URL_SAFE_NO_PAD.encode(public.to_bytes()),
    )
}

/// The key pair derived from `ikm` (RFC 9180 `DeriveKeyPair`), for test vectors only.
pub fn derive_keypair(ikm: &[u8]) -> (Zeroizing<String>, String) {
    let (secret, public) = X25519HkdfSha256::derive_keypair(ikm);
    (
        Zeroizing::new(URL_SAFE_NO_PAD.encode(secret.to_bytes())),
        URL_SAFE_NO_PAD.encode(public.to_bytes()),
    )
}

/// Checks a b64url X25519 public key (32 bytes) as devices register it.
pub fn valid_public_key(public_key: &str) -> bool {
    public_key.len() <= 64
        && decode(public_key).is_ok_and(|raw| {
            raw.len() == 32 && <X25519HkdfSha256 as Kem>::PublicKey::from_bytes(&raw).is_ok()
        })
}

/// Seals `plaintext` (at most [`MAX_PLAINTEXT`] bytes) to the b64url `public_key`.
pub fn seal(public_key: &str, plaintext: &[u8]) -> Result<String> {
    seal_with_rng(public_key, plaintext, &mut rand09::rngs::OsRng.unwrap_err())
}

/// [`seal`] with a caller's random source (deterministic test vectors).
pub fn seal_with_rng<R: CryptoRng + RngCore>(
    public_key: &str,
    plaintext: &[u8],
    rng: &mut R,
) -> Result<String> {
    ensure!(plaintext.len() <= MAX_PLAINTEXT, "preview_too_large");
    let raw = decode(public_key)?;
    ensure!(raw.len() == 32, "invalid_key");
    let public = <X25519HkdfSha256 as Kem>::PublicKey::from_bytes(&raw)
        .map_err(|_| anyhow::anyhow!("invalid_key"))?;
    let (enc, ciphertext) = hpke::single_shot_seal::<AesGcm128, HkdfSha256, X25519HkdfSha256, _>(
        &OpModeS::Base,
        &public,
        INFO,
        plaintext,
        b"",
        rng,
    )
    .map_err(|_| anyhow::anyhow!("encryption_failed"))?;
    let mut wire = enc.to_bytes().to_vec();
    wire.extend_from_slice(&ciphertext);
    Ok(URL_SAFE_NO_PAD.encode(wire))
}

/// Longest `text` in a preview, in characters (longer text ends in `…`).
pub const MAX_TEXT_CHARS: usize = 140;

/// Cuts `text` to `max` characters, the last one `…` when anything was cut.
pub fn cut(text: &str, max: usize) -> String {
    let text = text.trim();
    if text.chars().count() <= max {
        return text.to_owned();
    }
    let mut out: String = text.chars().take(max.saturating_sub(1)).collect();
    out = out.trim_end().to_owned();
    out.push('…');
    out
}

/// The preview plaintext: `{"v":1,"from","group","text","post"}` as JSON of at most
/// [`MAX_PLAINTEXT`] bytes. `text` is cut to [`MAX_TEXT_CHARS`]; when the whole is still too
/// long (many multi-byte characters) the text, then the group name, then the name get shorter.
pub fn preview(from: &str, group: Option<&str>, text: Option<&str>, post: Option<&str>) -> Vec<u8> {
    let build = |from: &str, group: Option<&str>, text: Option<&str>, post: Option<&str>| {
        serde_json::to_vec(&serde_json::json!({
            "v": 1, "from": from, "group": group, "text": text, "post": post,
        }))
        .unwrap_or_default()
    };
    let mut from = cut(from, 64);
    let mut group = group.map(|g| cut(g, 64));
    let mut text = text.map(|t| cut(t, MAX_TEXT_CHARS));
    let mut post = post.map(|p| cut(p, 80));
    loop {
        let out = build(&from, group.as_deref(), text.as_deref(), post.as_deref());
        if out.len() <= MAX_PLAINTEXT {
            return out;
        }
        let shorten = |v: &str| cut(v, v.chars().count().saturating_sub(4).max(1));
        if let Some(t) = text.as_deref().filter(|t| t.chars().count() > 1) {
            text = Some(shorten(t));
        } else if let Some(p) = post.as_deref().filter(|p| p.chars().count() > 1) {
            post = Some(shorten(p));
        } else if let Some(g) = group.as_deref().filter(|g| g.chars().count() > 1) {
            group = Some(shorten(g));
        } else if from.chars().count() > 1 {
            from = shorten(&from);
        } else {
            return out;
        }
    }
}

/// Opens a sealed preview with the device's b64url private key.
pub fn open(private_key: &str, sealed: &str) -> Result<Zeroizing<Vec<u8>>> {
    let secret_raw = Zeroizing::new(decode(private_key)?);
    let secret = <X25519HkdfSha256 as Kem>::PrivateKey::from_bytes(&secret_raw)
        .map_err(|_| anyhow::anyhow!("invalid_key"))?;
    let wire = decode(sealed)?;
    ensure!(wire.len() > ENC_LENGTH + 16, "invalid_sealed");
    let enc = <X25519HkdfSha256 as Kem>::EncappedKey::from_bytes(&wire[..ENC_LENGTH])
        .map_err(|_| anyhow::anyhow!("invalid_sealed"))?;
    let plain = hpke::single_shot_open::<AesGcm128, HkdfSha256, X25519HkdfSha256>(
        &OpModeR::Base,
        &secret,
        &enc,
        INFO,
        &wire[ENC_LENGTH..],
        b"",
    )
    .map_err(|_| anyhow::anyhow!("decryption_failed"))?;
    Ok(Zeroizing::new(plain))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn seal_and_open_round_trip_and_reject_other_keys() {
        let (private, public) = keypair();
        let (other, _) = keypair();
        let plain = br#"{"v":1,"from":"Anna","group":null,"text":"See you at 7?","post":null}"#;
        let sealed = seal(&public, plain).unwrap();
        assert!(!sealed.contains('=') && !sealed.contains('+') && !sealed.contains('/'));
        assert_eq!(
            decode(&sealed).unwrap().len(),
            ENC_LENGTH + plain.len() + 16
        );
        assert_eq!(open(&private, &sealed).unwrap().as_slice(), plain);
        assert!(open(&other, &sealed).is_err());
        assert!(seal(&public, &[b'x'; MAX_PLAINTEXT + 1]).is_err());
        assert!(valid_public_key(&public));
        assert!(!valid_public_key("AAAA"));
        // Fresh randomness per seal.
        assert_ne!(seal(&public, plain).unwrap(), sealed);
    }

    #[test]
    fn previews_are_cut_and_fit() {
        assert_eq!(cut("short", 140), "short");
        let long = "a".repeat(200);
        let cutted = cut(&long, MAX_TEXT_CHARS);
        assert_eq!(cutted.chars().count(), 140);
        assert!(cutted.ends_with('…'));
        let p: serde_json::Value =
            serde_json::from_slice(&preview("Anna", Some("Climbing crew"), Some(&long), None))
                .unwrap();
        assert_eq!(p["v"], 1);
        assert_eq!(p["group"], "Climbing crew");
        assert_eq!(p["text"].as_str().unwrap().chars().count(), 140);
        assert!(p["post"].is_null());
        // 140 four-byte characters plus long names still fit in 512 bytes.
        let emoji = "😀".repeat(300);
        let big = preview(
            &"N".repeat(100),
            Some(&"G".repeat(100)),
            Some(&emoji),
            Some(&emoji),
        );
        assert!(big.len() <= MAX_PLAINTEXT, "{}", big.len());
        let v: serde_json::Value = serde_json::from_slice(&big).unwrap();
        assert!(v["text"].as_str().unwrap().ends_with('…'));
    }
}
