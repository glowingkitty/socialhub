//! Web Push (RFC 8030) with message encryption (RFC 8291, `aes128gcm`) and VAPID (RFC 8292).
//!
//! The payload is encrypted for the browser, so the push service (Google, Mozilla, Apple,
//! Microsoft) only sees ciphertext. SocialHub's payloads hold no names or text anyway: only
//! random ids the device maps to its own data (see `reminders.rs`).
use anyhow::{anyhow, ensure, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD as B64, Engine};
use hmac::{Hmac, Mac};
use openssl::{
    bn::{BigNum, BigNumContext},
    derive::Deriver,
    ec::{EcGroup, EcKey, EcPoint, PointConversionForm},
    ecdsa::EcdsaSig,
    nid::Nid,
    pkey::{PKey, Private, Public},
    symm::{decrypt_aead, encrypt_aead, Cipher},
};
use sha2::{Digest, Sha256};

const RECORD_SIZE: u32 = 4096;

fn group() -> Result<EcGroup> {
    Ok(EcGroup::from_curve_name(Nid::X9_62_PRIME256V1)?)
}
fn hmac(key: &[u8], data: &[&[u8]]) -> Vec<u8> {
    let mut mac = Hmac::<Sha256>::new_from_slice(key).expect("HMAC takes any key length");
    for part in data {
        mac.update(part);
    }
    mac.finalize().into_bytes().to_vec()
}
fn public_bytes(key: &EcKey<Private>) -> Result<Vec<u8>> {
    let mut ctx = BigNumContext::new()?;
    let group = group()?;
    Ok(key
        .public_key()
        .to_bytes(&group, PointConversionForm::UNCOMPRESSED, &mut ctx)?)
}
fn public_key(bytes: &[u8]) -> Result<EcKey<Public>> {
    ensure!(bytes.len() == 65 && bytes[0] == 4, "invalid_p256dh");
    let group = group()?;
    let mut ctx = BigNumContext::new()?;
    let point = EcPoint::from_bytes(&group, bytes, &mut ctx)?;
    let key = EcKey::from_public_key(&group, &point)?;
    key.check_key()?;
    Ok(key)
}
fn shared_secret(private: &EcKey<Private>, peer: &EcKey<Public>) -> Result<Vec<u8>> {
    let private = PKey::from_ec_key(private.clone())?;
    let peer = PKey::from_ec_key(peer.clone())?;
    let mut deriver = Deriver::new(&private)?;
    deriver.set_peer(&peer)?;
    Ok(deriver.derive_to_vec()?)
}

/// Checks a browser subscription's keys (`p256dh`: 65-byte point, `auth`: 16 bytes).
pub fn check_keys(p256dh: &str, auth: &str) -> Result<()> {
    public_key(&B64.decode(p256dh.trim_end_matches('='))?)?;
    ensure!(
        B64.decode(auth.trim_end_matches('='))?.len() == 16,
        "invalid_auth"
    );
    Ok(())
}

fn keys(
    shared: &[u8],
    auth: &[u8],
    ua_public: &[u8],
    as_public: &[u8],
    salt: &[u8],
) -> ([u8; 16], [u8; 12]) {
    let prk_key = hmac(auth, &[shared]);
    let ikm = hmac(&prk_key, &[b"WebPush: info\0", ua_public, as_public, &[1]]);
    let prk = hmac(salt, &[&ikm]);
    let cek = hmac(&prk, &[b"Content-Encoding: aes128gcm\0", &[1]]);
    let nonce = hmac(&prk, &[b"Content-Encoding: nonce\0", &[1]]);
    (
        cek[..16].try_into().expect("16 bytes"),
        nonce[..12].try_into().expect("12 bytes"),
    )
}

/// Encrypts `plaintext` for one subscription as a single `aes128gcm` record.
pub fn encrypt(p256dh: &str, auth: &str, plaintext: &[u8]) -> Result<Vec<u8>> {
    ensure!(
        plaintext.len() < RECORD_SIZE as usize - 103,
        "payload_too_large"
    );
    let ua_public = B64.decode(p256dh.trim_end_matches('='))?;
    let auth = B64.decode(auth.trim_end_matches('='))?;
    let local = EcKey::generate(group()?.as_ref())?;
    encrypt_with(&local, &rand::random(), &ua_public, &auth, plaintext)
}
fn encrypt_with(
    local: &EcKey<Private>,
    salt: &[u8; 16],
    ua_public: &[u8],
    auth: &[u8],
    plaintext: &[u8],
) -> Result<Vec<u8>> {
    let peer = public_key(ua_public)?;
    let as_public = public_bytes(local)?;
    let shared = shared_secret(local, &peer)?;
    let (cek, nonce) = keys(&shared, auth, ua_public, &as_public, salt);
    let mut padded = plaintext.to_vec();
    padded.push(2); // last (and only) record
    let mut tag = [0u8; 16];
    let ciphertext = encrypt_aead(
        Cipher::aes_128_gcm(),
        &cek,
        Some(&nonce),
        &[],
        &padded,
        &mut tag,
    )?;
    let mut body = Vec::with_capacity(86 + ciphertext.len() + 16);
    body.extend_from_slice(salt);
    body.extend_from_slice(&RECORD_SIZE.to_be_bytes());
    body.push(as_public.len() as u8);
    body.extend_from_slice(&as_public);
    body.extend_from_slice(&ciphertext);
    body.extend_from_slice(&tag);
    Ok(body)
}

/// The browser side of `encrypt` (tests and the mock push service decrypt with it).
pub fn decrypt(private: &EcKey<Private>, auth: &[u8], body: &[u8]) -> Result<Vec<u8>> {
    ensure!(body.len() > 86 + 16, "short_body");
    let salt = &body[..16];
    let id_len = body[20] as usize;
    let as_public = &body[21..21 + id_len];
    let rest = &body[21 + id_len..];
    let (ciphertext, tag) = rest.split_at(rest.len() - 16);
    let ua_public = public_bytes(private)?;
    let shared = shared_secret(private, &public_key(as_public)?)?;
    let (cek, nonce) = keys(&shared, auth, &ua_public, as_public, salt);
    let mut plain = decrypt_aead(
        Cipher::aes_128_gcm(),
        &cek,
        Some(&nonce),
        &[],
        ciphertext,
        tag,
    )?;
    ensure!(plain.pop() == Some(2), "invalid_padding");
    Ok(plain)
}

/// A browser-side key pair, as `pushManager.subscribe` would make (tests).
pub fn browser_keys() -> Result<(EcKey<Private>, String, Vec<u8>, String)> {
    let key = EcKey::generate(group()?.as_ref())?;
    let auth: [u8; 16] = rand::random();
    let p256dh = B64.encode(public_bytes(&key)?);
    Ok((key, p256dh, auth.to_vec(), B64.encode(auth)))
}

/// The server's VAPID key (application server key, RFC 8292).
pub struct Vapid {
    key: EcKey<Private>,
}
impl Vapid {
    pub fn generate() -> Result<String> {
        let key = EcKey::generate(group()?.as_ref())?;
        Ok(B64.encode(key.private_key().to_vec_padded(32)?))
    }
    pub fn from_private(encoded: &str) -> Result<Self> {
        let group = group()?;
        let d = BigNum::from_slice(&B64.decode(encoded.trim().trim_end_matches('='))?)?;
        let mut ctx = BigNumContext::new()?;
        let mut point = EcPoint::new(&group)?;
        point.mul_generator2(&group, &d, &mut ctx)?;
        let key = EcKey::from_private_components(&group, &d, &point)?;
        key.check_key()?;
        Ok(Self { key })
    }
    /// The public key browsers pass to `pushManager.subscribe` (`applicationServerKey`).
    pub fn public_key(&self) -> Result<String> {
        Ok(B64.encode(public_bytes(&self.key)?))
    }
    /// `Authorization: vapid t=…, k=…` for a push service origin.
    pub fn authorization(&self, endpoint: &url::Url, subject: &str, now: i64) -> Result<String> {
        let audience = endpoint.origin().ascii_serialization();
        let header = B64.encode(br#"{"typ":"JWT","alg":"ES256"}"#);
        let claims = B64.encode(serde_json::to_vec(
            &serde_json::json!({"aud": audience, "exp": now + 12 * 3600, "sub": subject}),
        )?);
        let input = format!("{header}.{claims}");
        let signature = EcdsaSig::sign(&Sha256::digest(input.as_bytes()), &self.key)?;
        let mut raw = signature.r().to_vec_padded(32)?;
        raw.extend(signature.s().to_vec_padded(32)?);
        Ok(format!(
            "vapid t={input}.{}, k={}",
            B64.encode(raw),
            self.public_key()?
        ))
    }
}

/// Push service hosts SocialHub sends to (the browsers' own services). Anything else is
/// refused, so a subscription can't make the server call arbitrary addresses.
pub const PUSH_HOSTS: &[&str] = &[
    "fcm.googleapis.com",
    "push.services.mozilla.com",
    "notify.windows.com",
    "push.apple.com",
];

/// Checks a subscription endpoint: HTTPS on a known push service (development also allows a
/// local mock push service over HTTP).
pub fn check_endpoint(endpoint: &str, development: bool) -> Result<url::Url> {
    let url = url::Url::parse(endpoint)?;
    ensure!(endpoint.len() <= 1024, "endpoint_too_long");
    let host = url.host_str().ok_or_else(|| anyhow!("invalid_endpoint"))?;
    let local = matches!(host, "127.0.0.1" | "localhost");
    if development && local {
        return Ok(url);
    }
    ensure!(url.scheme() == "https", "invalid_endpoint");
    ensure!(
        PUSH_HOSTS
            .iter()
            .any(|known| host == *known || host.ends_with(&format!(".{known}"))),
        "unknown_push_service"
    );
    Ok(url)
}

#[cfg(test)]
mod tests {
    use super::*;
    use openssl::{ecdsa::EcdsaSig, pkey::PKey};

    #[test]
    fn a_push_decrypts_with_the_browser_key_only() {
        let (key, p256dh, auth, auth_b64) = browser_keys().unwrap();
        let body = encrypt(&p256dh, &auth_b64, br#"{"v":1}"#).unwrap();
        assert_eq!(decrypt(&key, &auth, &body).unwrap(), br#"{"v":1}"#);
        // Header: salt, record size 4096, 65-byte sender key.
        assert_eq!(&body[16..20], &4096u32.to_be_bytes());
        assert_eq!(body[20], 65);
        let (other, _, _, _) = browser_keys().unwrap();
        assert!(decrypt(&other, &auth, &body).is_err());
        assert!(decrypt(&key, &[0; 16], &body).is_err());
    }

    /// RFC 8291 Appendix A.
    #[test]
    fn matches_the_rfc_8291_example() {
        let d = |s: &str| B64.decode(s).unwrap();
        let local = Vapid::from_private("yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw")
            .unwrap()
            .key;
        let salt: [u8; 16] = d("DGv6ra1nlYgDCS1FRnbzlw").try_into().unwrap();
        let body = encrypt_with(
            &local,
            &salt,
            &d("BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4"),
            &d("BTBZMqHH6r4Tts7J_aSIgg"),
            b"When I grow up, I want to be a watermelon",
        )
        .unwrap();
        assert_eq!(
            B64.encode(body),
            "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN"
        );
    }

    #[test]
    fn vapid_tokens_verify_with_the_public_key() {
        let vapid = Vapid::from_private(&Vapid::generate().unwrap()).unwrap();
        let url = url::Url::parse("https://fcm.googleapis.com/fcm/send/abc").unwrap();
        let header = vapid
            .authorization(&url, "https://example.org", 1_000)
            .unwrap();
        let token = header
            .strip_prefix("vapid t=")
            .unwrap()
            .split(", k=")
            .next()
            .unwrap();
        let parts: Vec<_> = token.split('.').collect();
        let claims: serde_json::Value =
            serde_json::from_slice(&B64.decode(parts[1]).unwrap()).unwrap();
        assert_eq!(claims["aud"], "https://fcm.googleapis.com");
        assert_eq!(claims["exp"], 1_000 + 12 * 3600);
        let raw = B64.decode(parts[2]).unwrap();
        let sig = EcdsaSig::from_private_components(
            BigNum::from_slice(&raw[..32]).unwrap(),
            BigNum::from_slice(&raw[32..]).unwrap(),
        )
        .unwrap();
        let public = public_key(&B64.decode(vapid.public_key().unwrap()).unwrap()).unwrap();
        let digest = Sha256::digest(format!("{}.{}", parts[0], parts[1]).as_bytes());
        assert!(sig.verify(&digest, &public).unwrap());
        let _ = PKey::from_ec_key(public).unwrap();
    }

    #[test]
    fn only_known_push_services() {
        assert!(check_endpoint("https://fcm.googleapis.com/fcm/send/x", false).is_ok());
        assert!(check_endpoint(
            "https://updates.push.services.mozilla.com/wpush/v2/x",
            false
        )
        .is_ok());
        assert!(check_endpoint("https://web.push.apple.com/x", false).is_ok());
        assert!(check_endpoint("https://wns2-db5p.notify.windows.com/w/?token=x", false).is_ok());
        assert!(check_endpoint("https://evil-fcm.googleapis.com.example.org/x", false).is_err());
        assert!(check_endpoint("http://fcm.googleapis.com/x", false).is_err());
        assert!(check_endpoint("http://127.0.0.1:9/x", false).is_err());
        assert!(check_endpoint("http://127.0.0.1:9/x", true).is_ok());
    }
}
