//! Apple pushes (APNs token auth): VoIP pushes for incoming calls and visible alerts for
//! requests, group join requests and the "Send test notification" check
//! (docs/specs/push-notifications.md).
//!
//! Every send is logged with its result (`push: apns …`), each token keeps a failure count, and
//! the admin is alerted when a token keeps failing or when the server has no APNs key while
//! Apple devices wait for pushes, so a broken push path never stays silent again.
use crate::state::AppState;
use anyhow::{Context, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD as B64, Engine};
use openssl::{ec::EcKey, ecdsa::EcdsaSig, pkey::Private};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use sqlx::Row;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Mutex,
};

static TOKEN: Mutex<Option<(i64, String)>> = Mutex::new(None);
/// The "APNs is not configured" admin alert goes out once per server process.
static UNCONFIGURED_ALERTED: AtomicBool = AtomicBool::new(false);

/// After this many failed sends in a row a token is reported to the admin (once, until it
/// delivers again).
pub const FAILURE_ALERT: i32 = 3;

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

/// The `.p8` key as PEM. Deployments pass it either as PEM or base64-encoded PEM (one line,
/// so it survives env files and the staging secret checks).
pub fn key_pem(raw: &str) -> String {
    let raw = raw.trim();
    if raw.contains("-----BEGIN") {
        return raw.replace("\\n", "\n").trim().to_owned();
    }
    base64::engine::general_purpose::STANDARD
        .decode(raw.split_whitespace().collect::<String>())
        .ok()
        .and_then(|b| String::from_utf8(b).ok())
        .filter(|p| p.contains("-----BEGIN"))
        .map(|p| p.trim().to_owned())
        .unwrap_or_else(|| raw.to_owned())
}

/// Whether the server can send Apple pushes at all (key, key id and team id are set).
pub fn configured(s: &AppState) -> bool {
    credentials(s).is_some()
}
fn credentials(s: &AppState) -> Option<(&str, &str, &str)> {
    Some((
        s.settings.apns_key.as_deref().filter(|v| !v.is_empty())?,
        s.settings
            .apns_key_id
            .as_deref()
            .filter(|v| !v.is_empty())?,
        s.settings
            .apns_team_id
            .as_deref()
            .filter(|v| !v.is_empty())?,
    ))
}

/// One line for the server log at startup.
pub fn startup_line(s: &AppState) -> String {
    if configured(s) {
        format!(
            "push: apns configured (topic {}, key {})",
            alert_topic(s),
            s.settings.apns_key_id.as_deref().unwrap_or("?")
        )
    } else {
        "push: WARNING apns not configured (SOCIALHUB_APNS_KEY, _KEY_ID, _TEAM_ID): Apple devices get no pushes".into()
    }
}

/// The app's bundle id (the VoIP topic without `.voip`).
pub fn alert_topic(s: &AppState) -> &str {
    s.settings.calls.apns_topic.trim_end_matches(".voip")
}

/// Which token table a send belongs to.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Table {
    Alert,
    Voip,
}
impl Table {
    fn name(self) -> &'static str {
        match self {
            Table::Alert => "alert_tokens",
            Table::Voip => "voip_tokens",
        }
    }
}

/// What APNs answered for one device.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Outcome {
    pub ok: bool,
    /// The HTTP status, or none when the request never got an answer.
    pub status: Option<u16>,
    /// APNs' `reason` (`BadDeviceToken`, `TopicDisallowed`, …) or the transport error.
    pub reason: Option<String>,
    /// The token was dropped because APNs says it is no longer valid.
    pub removed: bool,
}
impl Outcome {
    pub fn json(&self) -> Value {
        json!({"ok": self.ok, "status": self.status, "reason": self.reason, "removed": self.removed})
    }
}

/// A short, non-reversible label for a device token or push endpoint in logs.
pub fn short(token: &str) -> String {
    hex::encode(&Sha256::digest(token.as_bytes())[..4])
}
fn short_account(account: &str) -> &str {
    &account[..account.len().min(8)]
}

/// One device row to push to.
pub struct Device {
    pub token: String,
    pub platform: String,
    pub environment: String,
    /// The device that registered the token (picks its sealed preview); none for tokens
    /// registered before notification keys existed.
    pub device_id: Option<String>,
}

async fn devices(s: &AppState, table: Table, account: &str) -> Result<Vec<Device>> {
    Ok(sqlx::query(&format!(
        "SELECT token, platform, environment, device_id FROM {} WHERE account_id=$1 ORDER BY created_at DESC",
        table.name()
    ))
    .bind(account)
    .fetch_all(&s.pool)
    .await?
    .into_iter()
    .map(|r| Device {
        token: r.get("token"),
        platform: r.get("platform"),
        environment: r.get("environment"),
        device_id: r.get("device_id"),
    })
    .collect())
}

fn host(s: &AppState, environment: &str) -> String {
    apns_host(s.settings.apns_url.as_deref(), environment)
}

/// APNs' host for a token's environment: TestFlight and App Store builds register `production`
/// tokens, which only the production host accepts (Xcode debug builds: `sandbox`).
pub fn apns_host(override_url: Option<&str>, environment: &str) -> String {
    if let Some(url) = override_url.filter(|u| !u.is_empty()) {
        return url.trim_end_matches('/').to_owned();
    }
    if environment == "sandbox" {
        "https://api.sandbox.push.apple.com".into()
    } else {
        "https://api.push.apple.com".into()
    }
}

fn client(s: &AppState) -> Result<reqwest::Client> {
    let builder = crate::http::builder().timeout(std::time::Duration::from_secs(10));
    // Apple's endpoints speak HTTP/2 only; a test stand-in (`SOCIALHUB_APNS_URL=http://…`)
    // answers plain HTTP/1.1.
    let builder = if s
        .settings
        .apns_url
        .as_deref()
        .is_some_and(|u| u.starts_with("http://"))
    {
        builder
    } else {
        builder.http2_prior_knowledge()
    };
    Ok(builder.build()?)
}

/// What one push carries besides the device.
pub struct Push<'a> {
    /// For logs and the failure alert: `call`, `connection_request`, `group_join_request`, …
    pub kind: &'a str,
    /// `alert` or `voip`.
    pub push_type: &'a str,
    pub topic: &'a str,
    pub payload: &'a Value,
    /// `apns-expiration`: `0` means "now or never" (calls).
    pub expiration: Option<&'a str>,
    /// `apns-collapse-id`: a newer push with the same id replaces the older one on screen.
    pub collapse: Option<&'a str>,
}

/// Sends one push to one device, logs the answer, keeps the token's failure count and drops
/// tokens APNs calls invalid.
#[allow(clippy::too_many_arguments)]
async fn send_one(
    s: &AppState,
    client: &reqwest::Client,
    jwt: &str,
    table: Table,
    account: &str,
    device: &Device,
    push: &Push<'_>,
) -> Outcome {
    let mut request = client
        .post(format!(
            "{}/3/device/{}",
            host(s, &device.environment),
            device.token
        ))
        .header("authorization", format!("bearer {jwt}"))
        .header("apns-topic", push.topic)
        .header("apns-push-type", push.push_type)
        .header(
            "apns-priority",
            if push.push_type == "background" {
                "5"
            } else {
                "10"
            },
        )
        .header("content-type", "application/json");
    if let Some(e) = push.expiration {
        request = request.header("apns-expiration", e);
    }
    if let Some(c) = push.collapse {
        request = request.header("apns-collapse-id", c);
    }
    let body = serde_json::to_vec(push.payload).unwrap_or_default();
    let mut outcome = match request.body(body).send().await {
        Ok(r) => {
            let status = r.status().as_u16();
            let text = r.text().await.unwrap_or_default();
            let reason = serde_json::from_str::<Value>(&text)
                .ok()
                .and_then(|v| v["reason"].as_str().map(str::to_owned))
                .or_else(|| (!text.is_empty() && status >= 300).then(|| text.clone()));
            Outcome {
                ok: (200..300).contains(&status),
                status: Some(status),
                reason,
                removed: false,
            }
        }
        Err(e) => Outcome {
            ok: false,
            status: None,
            reason: Some(format!("delivery failed: {e}")),
            removed: false,
        },
    };
    let invalid = outcome.status == Some(410)
        || (outcome.status == Some(400)
            && matches!(
                outcome.reason.as_deref(),
                Some("BadDeviceToken" | "DeviceTokenNotForTopic" | "Unregistered")
            ));
    if invalid {
        outcome.removed = sqlx::query(&format!("DELETE FROM {} WHERE token=$1", table.name()))
            .bind(&device.token)
            .execute(&s.pool)
            .await
            .is_ok();
    }
    eprintln!(
        "push: apns kind={} type={} platform={} env={} device={} account={} -> {} {}{}",
        push.kind,
        push.push_type,
        device.platform,
        device.environment,
        short(&device.token),
        short_account(account),
        outcome
            .status
            .map(|c| c.to_string())
            .unwrap_or_else(|| "-".into()),
        outcome
            .reason
            .as_deref()
            .unwrap_or(if outcome.ok { "ok" } else { "" }),
        if outcome.removed {
            " (token removed)"
        } else {
            ""
        }
    );
    if !outcome.removed {
        record(
            s,
            Health::Apns(table, &device.token),
            account,
            &device.platform,
            outcome.ok,
            outcome.reason.as_deref(),
        )
        .await;
    }
    outcome
}

/// Where a push's health is kept: an APNs token or a Web Push subscription endpoint.
pub enum Health<'a> {
    Apns(Table, &'a str),
    Web(&'a str),
}

/// Keeps the failure count of a token or subscription and alerts the admin when one fails
/// [`FAILURE_ALERT`] times in a row (once; a delivery resets it).
pub async fn record(
    s: &AppState,
    target: Health<'_>,
    account: &str,
    platform: &str,
    ok: bool,
    reason: Option<&str>,
) {
    let (table, column, key) = match target {
        Health::Apns(t, token) => (t.name(), "token", token),
        Health::Web(endpoint) => ("push_subscriptions", "endpoint", endpoint),
    };
    if ok {
        let _ = sqlx::query(&format!(
            "UPDATE {table} SET failures=0, last_error=NULL, last_success_at=now() WHERE {column}=$1"
        ))
        .bind(key)
        .execute(&s.pool)
        .await;
        return;
    }
    let failures: Option<(i32, String)> = sqlx::query_as(&format!(
        "UPDATE {table} SET failures=failures+1, last_error=$2, last_failure_at=now()
         WHERE {column}=$1 RETURNING failures, account_id"
    ))
    .bind(key)
    .bind(reason.unwrap_or("unknown"))
    .fetch_optional(&s.pool)
    .await
    .ok()
    .flatten();
    if let Some((n, owner)) = failures {
        if n == FAILURE_ALERT {
            let owner = if account.is_empty() { &owner } else { account };
            alert(
                s,
                "a device's push keeps failing",
                &format!(
                    "Pushes to one {platform} device ({table}, device {}) of account {owner} failed {n} times in a row.\n\nLast error: {}\n\nThe account can check it with Settings → Notifications → Send test notification. Server log lines start with `push:`.\n",
                    short(key),
                    reason.unwrap_or("unknown")
                ),
            )
            .await;
        }
    }
}

/// A loud log line and an email to the admin (`SOCIALHUB_ADMIN_EMAIL`), if one is set.
/// Operator texts stay English (not in the message catalog; docs/i18n.md).
pub async fn alert(s: &AppState, what: &str, body: &str) {
    eprintln!("ALERT push: {what}: {}", body.lines().next().unwrap_or(""));
    let Some(to) = s.settings.moderation.admin_email.clone() else {
        return;
    };
    let subject = format!("{}: {what}", s.settings.product_name);
    let id = uuid::Uuid::new_v4().to_string();
    if let Err(e) = crate::api::deliver_email(
        s,
        &to,
        &subject,
        body,
        &id,
        json!({"email":to,"subject":subject,"body":body,"kind":"push_alert"}),
    )
    .await
    {
        eprintln!("push: admin alert email failed: {}", e.detail);
    }
}

/// Logs a push that could not go out because the server has no APNs key, and alerts the
/// admin once per process.
async fn unconfigured(s: &AppState, kind: &str, devices: usize) {
    eprintln!("push: apns NOT CONFIGURED, skipped kind={kind} devices={devices}");
    if devices > 0 && !UNCONFIGURED_ALERTED.swap(true, Ordering::Relaxed) {
        alert(
            s,
            "Apple pushes are not configured",
            "The server has no APNs key (SOCIALHUB_APNS_KEY, SOCIALHUB_APNS_KEY_ID, SOCIALHUB_APNS_TEAM_ID), so Apple devices get no pushes: no calls while the app is closed, no request or join-request notifications.\n\nSee docs/specs/push-notifications.md (\"APNs key\").\n",
        )
        .await;
    }
}

/// Sends one push to every device of the account in `table`; returns each device's outcome.
pub async fn push_all(
    s: &AppState,
    table: Table,
    account: &str,
    push: &Push<'_>,
) -> Result<Vec<(Device, Outcome)>> {
    push_each(s, table, account, push, |_| Some(push.payload.clone())).await
}

/// [`push_all`] with a payload per device (each carries its own sealed preview); devices
/// `payload_for` answers `None` for get nothing. `push.payload` is unused.
pub async fn push_each(
    s: &AppState,
    table: Table,
    account: &str,
    push: &Push<'_>,
    payload_for: impl Fn(&Device) -> Option<Value>,
) -> Result<Vec<(Device, Outcome)>> {
    let devices: Vec<(Device, Value)> = devices(s, table, account)
        .await?
        .into_iter()
        .filter_map(|d| payload_for(&d).map(|p| (d, p)))
        .collect();
    if devices.is_empty() {
        return Ok(vec![]);
    }
    let Some((key, key_id, team)) = credentials(s) else {
        unconfigured(s, push.kind, devices.len()).await;
        return Ok(devices
            .into_iter()
            .map(|(d, _)| {
                (
                    d,
                    Outcome {
                        ok: false,
                        status: None,
                        reason: Some("server_not_configured".into()),
                        removed: false,
                    },
                )
            })
            .collect());
    };
    let jwt = match provider_token(&key_pem(key), key_id, team, s.now().timestamp()) {
        Ok(jwt) => jwt,
        Err(e) => {
            alert(
                s,
                "the APNs key is invalid",
                &format!("The server could not sign an APNs token: {e:#}\n"),
            )
            .await;
            return Err(e);
        }
    };
    let client = client(s)?;
    let mut out = Vec::with_capacity(devices.len());
    for (device, payload) in devices {
        let one = Push {
            kind: push.kind,
            push_type: push.push_type,
            topic: push.topic,
            payload: &payload,
            expiration: push.expiration,
            collapse: push.collapse,
        };
        let outcome = send_one(s, &client, &jwt, table, account, &device, &one).await;
        out.push((device, outcome));
    }
    Ok(out)
}

/// The VoIP push that rings an iPhone or iPad (CallKit). Apple sees only the call id and
/// ciphertext: `{"c": call, "r": routing, "s": sealed}`, where `r` is `{"v":1,"k": chat,"m":
/// "voice"|"video","g": 1 for a group call}` sealed by the server to that device's notification key
/// (the same HPKE as previews) and `s` the caller's preview sealed to that device (left out when
/// the caller had none for it). A device without a notification key gets the ids in the clear
/// (`{"c","k","m","g"}`), as before. Macs have no CallKit and get a time-sensitive alert instead
/// (`notifications::call_alert`), so their VoIP tokens are skipped. Returns the device ids APNs
/// accepted a VoIP push for; the others get a visible call alert instead.
pub async fn voip_pushes(
    s: &AppState,
    account: &str,
    (call, chat, media, group): (&str, &str, &str, bool),
    previews: &crate::notifications::Previews,
) -> Result<Vec<String>> {
    let media = if media == "video" { "video" } else { "voice" };
    let keys = notification_keys(s, account).await.unwrap_or_default();
    Ok(push_each(
        s,
        Table::Voip,
        account,
        &Push {
            kind: "call",
            push_type: "voip",
            topic: &s.settings.calls.apns_topic,
            payload: &Value::Null,
            expiration: Some("0"),
            collapse: None,
        },
        |d| {
            if d.platform == "macos" {
                return None;
            }
            let mut payload = voip_routing(
                call,
                (chat, media, group),
                d.device_id.as_deref().and_then(|id| keys.get(id)),
                s.settings.privacy_push_sealed,
            )?;
            if let Some(sealed) = crate::notifications::sealed_for(previews, d.device_id.as_deref())
            {
                payload["s"] = json!(sealed);
            }
            Some(payload)
        },
    )
    .await?
    .into_iter()
    .filter(|(_, outcome)| outcome.ok)
    .filter_map(|(device, _)| device.device_id)
    .collect())
}

/// The account's notification public keys by device id.
pub async fn notification_keys(
    s: &AppState,
    account: &str,
) -> Result<std::collections::HashMap<String, String>> {
    Ok(
        sqlx::query("SELECT device_id, public_key FROM notification_keys WHERE account_id=$1")
            .bind(account)
            .fetch_all(&s.pool)
            .await?
            .into_iter()
            .map(|r| (r.get("device_id"), r.get("public_key")))
            .collect(),
    )
}

/// Every id a push needs, sealed to the device's notification key (`"r"`, version 2): Apple sees
/// only ciphertext (docs/specs/privacy-architecture.md PA-10). `None` without a key.
pub fn seal_route(fields: &Value, key: Option<&String>) -> Option<String> {
    let mut route = json!({"v": 2});
    for (k, v) in fields.as_object()? {
        route[k] = v.clone();
    }
    socialhub_crypto::notify::seal(key?, &serde_json::to_vec(&route).ok()?).ok()
}

/// A VoIP push's ids: the chat, the media and the group flag sealed to the device's notification
/// key (`"r"`), so Apple can't link calls to a chat or tell video from voice; in the clear only
/// when the device has no key (or sealing fails). With `privacy_push_sealed` the call id is sealed
/// too and a device without a key gets no VoIP push (`None`): it rings through the generic alert.
pub fn voip_routing(
    call: &str,
    (chat, media, group): (&str, &str, bool),
    key: Option<&String>,
    sealed_only: bool,
) -> Option<Value> {
    if sealed_only {
        let routing = json!({"v": 1, "c": call, "k": chat, "m": media, "g": u8::from(group)});
        let sealed =
            socialhub_crypto::notify::seal(key?, &serde_json::to_vec(&routing).ok()?).ok()?;
        return Some(json!({"r": sealed}));
    }
    let routing = json!({"v": 1, "k": chat, "m": media, "g": u8::from(group)});
    if let Some(sealed) = key
        .and_then(|k| socialhub_crypto::notify::seal(k, &serde_json::to_vec(&routing).ok()?).ok())
    {
        return Some(json!({"c": call, "r": sealed}));
    }
    let mut payload = json!({"c": call, "k": chat, "m": media});
    if group {
        payload["g"] = json!(1);
    }
    Some(payload)
}

/// A visible alert's payload: fixed text that names no one, the `kind` the app routes a tap
/// with, and optional opaque ids (`chat` for group join requests).
pub fn alert_payload(body: &str, kind: &str, extra: &Value) -> Value {
    let mut payload = json!({"aps": {"alert": {"body": body}, "sound": "default"}, "kind": kind});
    if let Some(map) = extra.as_object() {
        for (k, v) in map {
            payload[k] = v.clone();
        }
    }
    payload
}

/// Visible notifications to the account's Apple devices that registered an alert token
/// (requests, group join requests). The text is fixed and names no one; the app loads what it
/// is about itself. The topic is the app's bundle id (the VoIP topic without `.voip`).
/// `body` is already in the recipient's language (`i18n::t`).
pub async fn alert_pushes(
    s: &AppState,
    account: &str,
    body: &str,
    kind: &str,
    extra: &Value,
) -> Result<Vec<(Device, Outcome)>> {
    if s.settings.privacy_push_sealed {
        // PA-10: the ids go sealed to each device; no collapse id (it would name the chat).
        let keys = notification_keys(s, account).await.unwrap_or_default();
        return push_each(
            s,
            Table::Alert,
            account,
            &Push {
                kind,
                push_type: "alert",
                topic: alert_topic(s),
                payload: &Value::Null,
                expiration: None,
                collapse: None,
            },
            |d| {
                let mut payload = alert_payload(body, kind, &Value::Null);
                if let Some(route) =
                    seal_route(extra, d.device_id.as_deref().and_then(|id| keys.get(id)))
                {
                    payload["r"] = json!(route);
                }
                Some(payload)
            },
        )
        .await;
    }
    let payload = alert_payload(body, kind, extra);
    let collapse = extra["chat"].as_str().map(|c| format!("{kind}:{c}"));
    push_all(
        s,
        Table::Alert,
        account,
        &Push {
            kind,
            push_type: "alert",
            topic: alert_topic(s),
            payload: &payload,
            expiration: None,
            collapse: collapse.as_deref(),
        },
    )
    .await
}

/// [`alert_pushes`] without extra ids (connection and message requests).
pub async fn alert_pushes_kind(s: &AppState, account: &str, body: &str, kind: &str) -> Result<()> {
    alert_pushes(s, account, body, kind, &Value::Null).await?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use openssl::{ec::EcGroup, nid::Nid};

    #[test]
    fn production_tokens_go_to_the_production_host() {
        assert_eq!(apns_host(None, "production"), "https://api.push.apple.com");
        assert_eq!(
            apns_host(None, "sandbox"),
            "https://api.sandbox.push.apple.com"
        );
        assert_eq!(
            apns_host(Some(""), "production"),
            "https://api.push.apple.com"
        );
        assert_eq!(
            apns_host(Some("http://127.0.0.1:9/"), "production"),
            "http://127.0.0.1:9"
        );
    }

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
        assert_eq!(
            provider_token(&pem, "KEY123", "TEAM45", 1_000 + 60).unwrap(),
            jwt
        );
        // The key also works base64-encoded (one line) and with escaped newlines.
        let encoded = base64::engine::general_purpose::STANDARD.encode(&pem);
        assert_eq!(key_pem(&encoded), pem.trim());
        assert_eq!(key_pem(&pem.replace('\n', "\\n")), pem.trim());
    }

    #[test]
    fn alert_payloads_carry_kind_and_opaque_ids_only() {
        assert_eq!(
            alert_payload(
                "Someone asked to join your group",
                "group_join_request",
                &json!({"chat": "c1"})
            ),
            json!({"aps":{"alert":{"body":"Someone asked to join your group"},"sound":"default"},"kind":"group_join_request","chat":"c1"})
        );
        assert_eq!(short("abc").len(), 8);
    }
}
