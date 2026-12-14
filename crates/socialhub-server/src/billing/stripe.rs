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
}
impl std::fmt::Display for StripeError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "stripe {}: {}", self.status, self.code)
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
            })?;
        let status = response.status().as_u16();
        let body: Value = response.json().await.map_err(|_| StripeError {
            status,
            code: "invalid_response".into(),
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

/// Whether a key is a live-mode key. Staging and every test take only sandbox keys.
pub fn is_live_key(key: &str) -> bool {
    key.starts_with("sk_live_") || key.starts_with("rk_live_") || key.starts_with("pk_live_")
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
        assert!(!is_live_key("sk_test_123"));
    }
}
