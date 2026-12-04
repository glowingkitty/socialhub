//! Apple PushKit VoIP pushes for incoming calls (docs/specs/calls.md).
//!
//! Token-based APNs authentication (ES256 JWT, refreshed every 40 minutes) over HTTP/2. The
//! payload carries only the call and chat ids; the app reports a CallKit call at once and
//! fetches and decrypts the call's signals itself. Disabled unless `SOCIALHUB_APNS_KEY` (the
//! `.p8` key, PEM), `SOCIALHUB_APNS_KEY_ID` and `SOCIALHUB_APNS_TEAM_ID` are set.
use crate::state::AppState;
use anyhow::{Context, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD as B64, Engine};
use openssl::{ec::EcKey, ecdsa::EcdsaSig, pkey::Private};
use serde_json::json;
use sha2::{Digest, Sha256};
use sqlx::Row;
use std::sync::Mutex;

static TOKEN: Mutex<Option<(i64, String)>> = Mutex::new(None);

/// The provider token (JWT) for APNs, cached for 40 minutes (Apple refuses refreshes more
/// often than every 20 minutes and tokens older than an hour).
pub fn provider_token(key_pem: &str, key_id: &str, team_id: &str, now: i64) -> Result<String> {
    if let Some((at, token)) = TOKEN.lock().ok().and_then(|t| t.clone()) {
        if now - at < 40 * 60 {
            return Ok(token);
        }
    }
    let key: EcKey<Private> = openssl::pkey::PKey::private_key_from_pem(key_pem.as_bytes())
        .context("invalid APNs key")?
        .ec_key()?;
    let header = B64.encode(serde_json::to_vec(&json!({"alg": "ES256", "kid": key_id}))?);
    let claims = B64.encode(serde_json::to_vec(&json!({"iss": team_id, "iat": now}))?);
    let input = format!("{header}.{claims}");
    let signature = EcdsaSig::sign(&Sha256::digest(input.as_bytes()), &key)?;
    let mut raw = signature.r().to_vec_padded(32)?;
    raw.extend(signature.s().to_vec_padded(32)?);
    let token = format!("{input}.{}", B64.encode(raw));
    if let Ok(mut t) = TOKEN.lock() {
        *t = Some((now, token.clone()));
    }
    Ok(token)
}

pub async fn voip_pushes(s: &AppState, account: &str, call: &str, chat: &str) -> Result<()> {
    let (Some(key), Some(key_id), Some(team)) = (
        s.settings.apns_key.as_deref(),
        s.settings.apns_key_id.as_deref(),
        s.settings.apns_team_id.as_deref(),
    ) else {
        return Ok(());
    };
    let tokens = sqlx::query("SELECT token, environment FROM voip_tokens WHERE account_id=$1")
        .bind(account)
        .fetch_all(&s.pool)
        .await?;
    if tokens.is_empty() {
        return Ok(());
    }
    let jwt = provider_token(key, key_id, team, s.now().timestamp())?;
    let client = reqwest::Client::builder()
        .http2_prior_knowledge()
        .timeout(std::time::Duration::from_secs(10))
        .build()?;
    let body = json!({"c": call, "k": chat});
    for row in tokens {
        let token: String = row.get("token");
        let host = if row.get::<String, _>("environment") == "sandbox" {
            "api.sandbox.push.apple.com"
        } else {
            "api.push.apple.com"
        };
        let response = client
            .post(format!("https://{host}/3/device/{token}"))
            .header("authorization", format!("bearer {jwt}"))
            .header("apns-topic", &s.settings.calls.apns_topic)
            .header("apns-push-type", "voip")
            .header("apns-priority", "10")
            .header("apns-expiration", "0")
            .header("content-type", "application/json")
            .body(serde_json::to_vec(&body)?)
            .send()
            .await;
        match response {
            Ok(r) if r.status().is_success() => {}
            // The token is no longer valid for this app: forget it.
            Ok(r) if matches!(r.status().as_u16(), 400 | 410) => {
                let text = r.text().await.unwrap_or_default();
                if text.contains("BadDeviceToken")
                    || text.contains("Unregistered")
                    || text.contains("DeviceTokenNotForTopic")
                {
                    sqlx::query("DELETE FROM voip_tokens WHERE token=$1")
                        .bind(&token)
                        .execute(&s.pool)
                        .await?;
                } else {
                    eprintln!("apns: refused: {text}");
                }
            }
            Ok(r) => eprintln!("apns: answered {}", r.status()),
            Err(e) => eprintln!("apns: delivery failed: {e:#}"),
        }
    }
    Ok(())
}

/// Visible notifications (new connection requests) to the account's Apple devices that
/// registered an alert token. The text is fixed and names no one; the app loads the request
/// itself. The topic is the app's bundle id (the VoIP topic without `.voip`).
/// `kind` tells the app which list to open (`connection_request`, `message_request`).
pub async fn alert_pushes_kind(s: &AppState, account: &str, body: &str, kind: &str) -> Result<()> {
    let (Some(key), Some(key_id), Some(team)) = (
        s.settings.apns_key.as_deref(),
        s.settings.apns_key_id.as_deref(),
        s.settings.apns_team_id.as_deref(),
    ) else {
        return Ok(());
    };
    let tokens = sqlx::query("SELECT token, environment FROM alert_tokens WHERE account_id=$1")
        .bind(account)
        .fetch_all(&s.pool)
        .await?;
    if tokens.is_empty() {
        return Ok(());
    }
    let jwt = provider_token(key, key_id, team, s.now().timestamp())?;
    let client = reqwest::Client::builder()
        .http2_prior_knowledge()
        .timeout(std::time::Duration::from_secs(10))
        .build()?;
    let topic = s.settings.calls.apns_topic.trim_end_matches(".voip");
    let payload = json!({"aps": {"alert": {"body": body}, "sound": "default"}, "kind": kind});
    for row in tokens {
        let token: String = row.get("token");
        let host = if row.get::<String, _>("environment") == "sandbox" {
            "api.sandbox.push.apple.com"
        } else {
            "api.push.apple.com"
        };
        let response = client
            .post(format!("https://{host}/3/device/{token}"))
            .header("authorization", format!("bearer {jwt}"))
            .header("apns-topic", topic)
            .header("apns-push-type", "alert")
            .header("apns-priority", "10")
            .header("content-type", "application/json")
            .body(serde_json::to_vec(&payload)?)
            .send()
            .await;
        match response {
            Ok(r) if r.status().is_success() => {}
            Ok(r) if matches!(r.status().as_u16(), 400 | 410) => {
                let text = r.text().await.unwrap_or_default();
                if text.contains("BadDeviceToken")
                    || text.contains("Unregistered")
                    || text.contains("DeviceTokenNotForTopic")
                {
                    sqlx::query("DELETE FROM alert_tokens WHERE token=$1")
                        .bind(&token)
                        .execute(&s.pool)
                        .await?;
                } else {
                    eprintln!("apns: refused: {text}");
                }
            }
            Ok(r) => eprintln!("apns: answered {}", r.status()),
            Err(e) => eprintln!("apns: delivery failed: {e:#}"),
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use openssl::{ec::EcGroup, nid::Nid};

    #[test]
    fn provider_token_is_an_es256_jwt_that_verifies() {
        let group = EcGroup::from_curve_name(Nid::X9_62_PRIME256V1).unwrap();
        let key = EcKey::generate(&group).unwrap();
        let pem = String::from_utf8(
            openssl::pkey::PKey::from_ec_key(key.clone())
                .unwrap()
                .private_key_to_pem_pkcs8()
                .unwrap(),
        )
        .unwrap();
        *TOKEN.lock().unwrap() = None;
        let jwt = provider_token(&pem, "KEY123", "TEAM45", 1_000).unwrap();
        let parts: Vec<&str> = jwt.split('.').collect();
        assert_eq!(parts.len(), 3);
        let header: serde_json::Value =
            serde_json::from_slice(&B64.decode(parts[0]).unwrap()).unwrap();
        assert_eq!(header, json!({"alg": "ES256", "kid": "KEY123"}));
        let raw = B64.decode(parts[2]).unwrap();
        let sig = EcdsaSig::from_private_components(
            openssl::bn::BigNum::from_slice(&raw[..32]).unwrap(),
            openssl::bn::BigNum::from_slice(&raw[32..]).unwrap(),
        )
        .unwrap();
        let digest = Sha256::digest(format!("{}.{}", parts[0], parts[1]).as_bytes());
        assert!(sig.verify(&digest, &key).unwrap());
        // Cached within 40 minutes.
        assert_eq!(
            provider_token(&pem, "KEY123", "TEAM45", 1_000 + 60).unwrap(),
            jwt
        );
    }
}
