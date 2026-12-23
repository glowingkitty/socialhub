//! A minimal Stripe REST client (form-encoded requests, JSON answers) and the webhook signature
//! check. Only the calls billing needs; no SDK.
use hmac::{Hmac, Mac};
use serde_json::Value;
use sha2::Sha256;

/// The API version every request and the webhook endpoint use (Managed Payments became
/// generally available in it; the subscription period lives on the items since 2025-03-31).
pub const API_VERSION: &str = "2026-04-22.dahlia";

/// Stripe's default tolerance for a webhook's timestamp.
pub const SIGNATURE_TOLERANCE_SECONDS: i64 = 300;

#[derive(Clone)]
pub struct Stripe {
    http: reqwest::Client,
    base: String,
    key: String,
}

#[derive(Debug)]
pub struct StripeError {
    pub status: u16,
    /// Stripe's `error.code` or `error.type`, never the message (it may echo input).
    pub code: String,
    /// Stripe's `error.param`: the name of the form field at fault (a name, not a value).
    pub param: Option<String>,
}
impl std::fmt::Display for StripeError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "stripe {}: {}", self.status, self.code)?;
        match &self.param {
            Some(p) => write!(f, " ({p})"),
            None => Ok(()),
        }
    }
}
impl std::error::Error for StripeError {}

pub type Form = Vec<(String, String)>;
/// `form![("a", x), ("b[c]", y)]` as owned pairs.
macro_rules! form {
    ($(($k:expr, $v:expr)),* $(,)?) => { vec![$(($k.to_string(), $v.to_string())),*] };
}
pub(crate) use form;

impl Stripe {
    pub fn new(base: &str, key: &str) -> Self {
        Self {
            http: reqwest::Client::builder()
                .timeout(std::time::Duration::from_secs(20))
                .build()
                .unwrap_or_default(),
            base: base.trim_end_matches('/').to_owned(),
            key: key.to_owned(),
        }
    }

    async fn send(&self, request: reqwest::RequestBuilder) -> Result<Value, StripeError> {
        let response = request
            .bearer_auth(&self.key)
            .header("Stripe-Version", API_VERSION)
            .send()
            .await
            .map_err(|_| StripeError {
                status: 0,
                code: "unreachable".into(),
                param: None,
            })?;
        let status = response.status().as_u16();
        let body: Value = response.json().await.map_err(|_| StripeError {
            status,
            code: "invalid_response".into(),
            param: None,
        })?;
        if (200..300).contains(&status) {
            Ok(body)
        } else {
            let e = &body["error"];
            Err(StripeError {
                status,
                code: e["code"]
                    .as_str()
                    .or_else(|| e["type"].as_str())
                    .unwrap_or("error")
                    .to_owned(),
                // Field names are `[a-z_\[\]0-9]`; anything else is dropped, never echoed.
                param: e["param"]
                    .as_str()
                    .filter(|p| {
                        p.len() <= 120
                            && p.bytes()
                                .all(|b| b.is_ascii_alphanumeric() || b"_[].".contains(&b))
                    })
                    .map(str::to_owned),
            })
        }
    }
    pub async fn get(&self, path: &str, query: &Form) -> Result<Value, StripeError> {
        self.send(self.http.get(format!("{}{path}", self.base)).query(query))
            .await
    }
    /// A POST; `idempotency` makes a retried request return the first answer.
    pub async fn post(
        &self,
        path: &str,
        form: &Form,
        idempotency: Option<&str>,
    ) -> Result<Value, StripeError> {
        let mut request = self.http.post(format!("{}{path}", self.base)).form(form);
        if let Some(key) = idempotency {
            request = request.header("Idempotency-Key", key);
        }
        self.send(request).await
    }
    pub async fn delete(&self, path: &str) -> Result<Value, StripeError> {
        self.send(self.http.delete(format!("{}{path}", self.base)))
            .await
    }
}

/// Stripe's two strictly separate modes. Test (sandbox) is the default everywhere; live is
/// named explicitly, and only production's compose file names it.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Deserialize, serde::Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Mode {
    #[default]
    Test,
    Live,
}
impl Mode {
    pub fn name(self) -> &'static str {
        match self {
            Mode::Test => "test",
            Mode::Live => "live",
        }
    }
}

/// The mode a secret, restricted or publishable key belongs to, from its prefix.
pub fn key_mode(key: &str) -> Option<Mode> {
    let (_, rest) = ["sk_", "rk_", "pk_"]
        .iter()
        .find_map(|p| key.strip_prefix(p).map(|r| (p, r)))?;
    if rest.starts_with("live_") {
        Some(Mode::Live)
    } else if rest.starts_with("test_") {
        Some(Mode::Test)
    } else {
        None
    }
}

/// Whether a key is a live-mode key.
pub fn is_live_key(key: &str) -> bool {
    key_mode(key) == Some(Mode::Live)
}

/// A credential (Stripe key, webhook signing secret). Reads as `&str`; `Debug` and `Display`
/// never show it.
#[derive(Clone, PartialEq, Eq, serde::Deserialize)]
#[serde(transparent)]
pub struct Secret(String);
impl std::ops::Deref for Secret {
    type Target = str;
    fn deref(&self) -> &str {
        &self.0
    }
}
impl From<String> for Secret {
    fn from(v: String) -> Self {
        Self(v)
    }
}
impl From<&str> for Secret {
    fn from(v: &str) -> Self {
        Self(v.to_owned())
    }
}
impl std::fmt::Debug for Secret {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("<redacted>")
    }
}
impl std::fmt::Display for Secret {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("<redacted>")
    }
}

/// Text with every Stripe credential replaced by `<redacted>`: secret, restricted and
/// publishable keys of both modes, webhook signing secrets and client secrets. Every billing
/// log line and command output passes through it.
pub fn redact(text: &str) -> String {
    const MARKERS: [&str; 7] = [
        "sk_live_", "sk_test_", "rk_live_", "rk_test_", "pk_live_", "pk_test_", "whsec_",
    ];
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    'outer: while !rest.is_empty() {
        for (i, _) in rest.char_indices() {
            let tail = &rest[i..];
            let found = MARKERS.iter().find(|m| tail.starts_with(**m)).or_else(|| {
                // `cs_…_secret_…`, `pi_…_secret_…` and similar client secrets.
                tail.starts_with("_secret_").then_some(&"_secret_")
            });
            if let Some(marker) = found {
                let end = tail[marker.len()..]
                    .find(|c: char| !c.is_ascii_alphanumeric())
                    .map_or(tail.len(), |e| e + marker.len());
                out.push_str(&rest[..i]);
                out.push_str("<redacted>");
                rest = &tail[end..];
                continue 'outer;
            }
        }
        out.push_str(rest);
        break;
    }
    out
}

/// Check `Stripe-Signature: t=…,v1=…[,v1=…]` over `"{t}.{body}"` (HMAC-SHA256 with the
/// endpoint secret), in constant time against every `v1`, with a timestamp tolerance.
pub fn verify_signature(header: &str, body: &[u8], secret: &str, now: i64) -> bool {
    let mut timestamp = None;
    let mut signatures = vec![];
    for part in header.split(',') {
        match part.trim().split_once('=') {
            Some(("t", v)) => timestamp = v.parse::<i64>().ok(),
            Some(("v1", v)) => {
                if let Ok(bytes) = hex::decode(v) {
                    signatures.push(bytes)
                }
            }
            _ => {}
        }
    }
    let Some(t) = timestamp else { return false };
    if (now - t).abs() > SIGNATURE_TOLERANCE_SECONDS || signatures.is_empty() {
        return false;
    }
    signatures.iter().any(|signature| {
        let Ok(mut mac) = Hmac::<Sha256>::new_from_slice(secret.as_bytes()) else {
            return false;
        };
        mac.update(t.to_string().as_bytes());
        mac.update(b".");
        mac.update(body);
        mac.verify_slice(signature).is_ok()
    })
}

/// A `Stripe-Signature` header for `body` (tests and the local Stripe stand-in).
pub fn sign(body: &[u8], secret: &str, t: i64) -> String {
    let mut mac = Hmac::<Sha256>::new_from_slice(secret.as_bytes()).expect("any key length");
    mac.update(t.to_string().as_bytes());
    mac.update(b".");
    mac.update(body);
    format!("t={t},v1={}", hex::encode(mac.finalize().into_bytes()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn signatures_are_checked_in_time_and_against_every_v1() {
        let body = br#"{"id":"evt_1"}"#;
        let header = sign(body, "whsec_test", 1_000);
        assert!(verify_signature(&header, body, "whsec_test", 1_000));
        assert!(verify_signature(&header, body, "whsec_test", 1_300));
        assert!(
            !verify_signature(&header, body, "whsec_test", 1_301),
            "too old"
        );
        assert!(
            !verify_signature(&header, body, "whsec_test", 699),
            "from the future"
        );
        assert!(
            !verify_signature(&header, body, "whsec_other", 1_000),
            "other secret"
        );
        assert!(
            !verify_signature(&header, br#"{"id":"evt_2"}"#, "whsec_test", 1_000),
            "other body"
        );
        // A rolled secret: two v1 values, order and extra fields don't matter.
        let rolled = format!(
            "v0=00,v1=deadbeef,{},secret=x",
            header.replace("t=1000,", "")
        );
        assert!(verify_signature(
            &format!("{rolled},t=1000"),
            body,
            "whsec_test",
            1_000
        ));
        assert!(
            !verify_signature("v1=00", body, "whsec_test", 1_000),
            "no timestamp"
        );
        assert!(
            !verify_signature("t=1000", body, "whsec_test", 1_000),
            "no signature"
        );
        assert!(!verify_signature("", body, "whsec_test", 1_000));
    }

    #[test]
    fn live_keys_are_recognised() {
        assert!(is_live_key("sk_live_123"));
        assert!(is_live_key("rk_live_123"));
        assert!(is_live_key("pk_live_123"));
        assert!(!is_live_key("sk_test_123"));
        assert_eq!(key_mode("rk_test_1"), Some(Mode::Test));
        assert_eq!(key_mode("whsec_1"), None);
        assert_eq!(key_mode("sk_1"), None);
    }

    #[test]
    fn credentials_are_redacted_in_text_and_debug() {
        let key = "rk_live_51AbCdEfGh0123456789";
        let text = format!(
            "stripe said: bad key {key}, secret whsec_QwErTy123, pk_test_9z and cs_test_a1_secret_Zx9; ok"
        );
        let out = redact(&text);
        for leaked in [key, "whsec_QwErTy123", "pk_test_9z", "secret_Zx9"] {
            assert!(!out.contains(leaked), "{leaked} leaked in {out}");
        }
        assert_eq!(
            out,
            "stripe said: bad key <redacted>, secret <redacted>, <redacted> and cs_test_a1<redacted>; ok"
        );
        assert_eq!(
            redact("no secrets here: évent ✓"),
            "no secrets here: évent ✓"
        );
        let secret = Secret::from(key);
        assert_eq!(format!("{secret:?} {secret}"), "<redacted> <redacted>");
        assert_eq!(&*secret, key);
        let error = StripeError {
            status: 401,
            code: "api_key_expired".into(),
            param: Some("items[0][price]".into()),
        };
        assert!(!error.to_string().contains("rk_"));
        assert_eq!(
            error.to_string(),
            "stripe 401: api_key_expired (items[0][price])"
        );
    }
}
