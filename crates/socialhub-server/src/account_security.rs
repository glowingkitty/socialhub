//! Account security (docs/specs/account-security.md): signed-in devices and remote sign-out,
//! the device gate, re-authentication for credential changes, and security alerts.
//!
//! A device names itself on every request with `X-SocialHub-Device: <mls device id>.<secret>`
//! and `X-SocialHub-Platform`. The server keeps the secret's SHA-256, a platform label and
//! first/last-seen times; no IP address, location or user agent string.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::{self, hash, opaque_id},
    state::{Account, AppState},
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::{PgConnection, Row};

/// How long a re-authentication (or a strong sign-in) counts as recent.
pub const REAUTH_MINUTES: i64 = 10;
/// Same-kind alerts notify at most once in this many minutes; later ones are only recorded.
const ALERT_WINDOW_MINUTES: i64 = 10;
/// Notified alerts per account and day.
const ALERTS_PER_DAY: i64 = 20;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/me/devices", get(devices))
        .route("/me/devices/sign-out-others", post(sign_out_others))
        .route("/me/devices/use-only", post(use_only))
        .route("/me/devices/{id}/sign-out", post(sign_out_one))
        .route("/me/security/reauth/options", post(reauth_options))
        .route("/me/security/reauth/email-code", post(reauth_email_code))
        .route("/me/security/reauth", post(reauth))
        .route("/me/security/recovery-prompt", post(claim_recovery_prompt))
}

/// Claim the in-chat recommendation once across the account's devices. Only count
/// retained application messages, without opening their E2E ciphertext.
async fn claim_recovery_prompt(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    if a.anonymous() {
        return Ok(Json(json!({"show":false})));
    }
    let updated = sqlx::query(
        "UPDATE accounts SET recovery_prompt_shown=true
         WHERE id=$1 AND NOT recovery_prompt_shown AND bundle->>'recovery_wrapper' IS NULL
           AND 3 = (SELECT count(*) FROM (
               SELECT 1 FROM chat_messages
               WHERE sender_id=$1 AND kind='application' AND expires_at>now() LIMIT 3
           ) AS recent)",
    )
    .bind(&a.id)
    .execute(&s.pool)
    .await?;
    let show = updated.rows_affected() == 1;
    Ok(Json(
        json!({"show": show, "email": if show { a.email } else { None }}),
    ))
}

// ---- device header ---------------------------------------------------------------------------

/// The requesting device as it names itself.
pub struct DeviceHeader {
    pub mls_id: Option<String>,
    pub secret_hash: String,
    pub platform: String,
}

/// The platform label a request claims: `iphone`, `ipad`, `mac`, `watch`, `cli`, `tui`, or
/// `web/<os family>` for browsers (the OS family from the user agent, as in the key-release
/// log). Anything else is `unknown`.
pub fn platform(h: &HeaderMap) -> String {
    let claimed = h
        .get("x-socialhub-platform")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    match claimed {
        "iphone" | "ipad" | "mac" | "watch" | "cli" | "tui" => claimed.into(),
        "web" => {
            let ua = h
                .get("user-agent")
                .and_then(|v| v.to_str().ok())
                .unwrap_or("");
            format!("web/{}", crate::key_release::platform(ua))
        }
        _ => "unknown".into(),
    }
}

/// What people see for a platform label ("iPhone", "Browser on Mac").
/// The device's name in `lang` (product names stay as they are).
pub fn label(lang: &str, platform: &str) -> String {
    let key = match platform {
        "iphone" => return "iPhone".into(),
        "ipad" => return "iPad".into(),
        "mac" => return "Mac".into(),
        "watch" => return "Apple Watch".into(),
        "cli" => "server.deviceCli",
        "tui" => "server.deviceTui",
        p => match p.strip_prefix("web/") {
            Some("ios") => "server.deviceBrowserIos",
            Some("macos") => "server.deviceBrowserMac",
            Some("android") => "server.deviceBrowserAndroid",
            Some("windows") => "server.deviceBrowserWindows",
            Some("linux") => "server.deviceBrowserLinux",
            Some(_) => "server.deviceBrowser",
            None => "server.deviceUnknown",
        },
    };
    crate::i18n::t(lang, key, &[])
}

pub fn device_header(h: &HeaderMap) -> Option<DeviceHeader> {
    let raw = h.get("x-socialhub-device")?.to_str().ok()?;
    if raw.len() > 160 {
        return None;
    }
    let (mls, secret) = match raw.split_once('.') {
        Some((m, s)) => (Some(m), s),
        None => (None, raw),
    };
    if !(32..=88).contains(&secret.len())
        || !secret
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
    {
        return None;
    }
    let mls_id = mls.filter(|m| opaque_id(m).is_ok()).map(str::to_owned);
    Some(DeviceHeader {
        mls_id,
        secret_hash: hash(format!("socialhub-device-secret:{secret}").as_bytes()),
        platform: platform(h),
    })
}

// ---- sessions --------------------------------------------------------------------------------

/// How a session was earned.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Login<'a> {
    /// The signup that created the account (a verified email code).
    Signup,
    /// An email code, authenticator code, passkey or device link (`method`).
    Strong(&'a str),
    /// A new session using the password alone, without a second factor.
    Password,
    /// A daily renewal signed with the account's keys only.
    Renew,
}

/// A new session and, when it created a device, that device's platform (for the alert).
pub struct Issued {
    pub token: String,
    pub new_device: Option<String>,
}

/// A login session for an account, tied to the requesting device (see the module docs and the
/// device gate in the spec). Runs in the caller's transaction.
pub async fn issue(
    conn: &mut PgConnection,
    account_id: &str,
    h: &HeaderMap,
    login: Login<'_>,
) -> Result<Issued> {
    let verified_login = login != Login::Renew;
    let recent_factor = matches!(
        login,
        Login::Signup | Login::Strong("email_code" | "authenticator" | "passkey" | "backup_code")
    );
    let gated: bool =
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM account_device_gate WHERE account_id=$1)")
            .bind(account_id)
            .fetch_one(&mut *conn)
            .await?;
    let mut new_device = None;
    let device_id: Option<String> = match device_header(h) {
        Some(d) => {
            let found: Option<(String, Option<chrono::DateTime<chrono::Utc>>)> = sqlx::query_as(
                "SELECT id, signed_out_at FROM account_devices WHERE account_id=$1 AND secret_hash=$2 FOR UPDATE",
            )
            .bind(account_id)
            .bind(&d.secret_hash)
            .fetch_optional(&mut *conn)
            .await?;
            match found {
                Some((_, Some(_))) if !verified_login => {
                    return Err(ApiError::new(403, "device_signed_out"))
                }
                Some((id, signed_out)) => {
                    // A strong sign-in brings a signed-out device back as a new one.
                    if signed_out.is_some() {
                        new_device = Some(d.platform.clone());
                        sqlx::query("UPDATE account_devices SET signed_out_at=NULL, created_at=now() WHERE id=$1")
                            .bind(&id)
                            .execute(&mut *conn)
                            .await?;
                    }
                    sqlx::query("UPDATE account_devices SET last_seen_at=now(), platform=$2, mls_device_id=coalesce($3, mls_device_id) WHERE id=$1")
                        .bind(&id)
                        .bind(&d.platform)
                        .bind(&d.mls_id)
                        .execute(&mut *conn)
                        .await?;
                    Some(id)
                }
                None if gated && !verified_login => {
                    return Err(ApiError::new(403, "device_verification_required"))
                }
                None => {
                    let id = security::uid();
                    sqlx::query("INSERT INTO account_devices(id,account_id,secret_hash,mls_device_id,platform) VALUES($1,$2,$3,$4,$5)")
                        .bind(&id)
                        .bind(account_id)
                        .bind(&d.secret_hash)
                        .bind(&d.mls_id)
                        .bind(&d.platform)
                        .execute(&mut *conn)
                        .await?;
                    if login != Login::Signup {
                        new_device = Some(d.platform.clone());
                    }
                    Some(id)
                }
            }
        }
        // Clients from before devices: allowed until the account's first remote sign-out.
        None if gated && !verified_login => {
            return Err(ApiError::new(403, "device_verification_required"))
        }
        None => None,
    };
    if recent_factor {
        if let Some(id) = &device_id {
            sqlx::query(&format!(
                "UPDATE account_devices SET reauth_until=now()+interval '{REAUTH_MINUTES} minutes' WHERE id=$1"
            ))
            .bind(id)
            .execute(&mut *conn)
            .await?;
        }
    }
    let token = security::random_token();
    sqlx::query(&format!(
        "INSERT INTO login_sessions(token_hash,account_id,expires_at,device_id,reauth_until)VALUES($1,$2,now()+interval '1 day',$3,CASE WHEN $4 THEN now()+interval '{REAUTH_MINUTES} minutes' END)"
    ))
    .bind(hash(token.as_bytes()))
    .bind(account_id)
    .bind(&device_id)
    .bind(recent_factor)
    .execute(&mut *conn)
    .await?;
    Ok(Issued { token, new_device })
}

/// After the session's transaction committed: the new-device alert, if any.
pub async fn issued(s: &AppState, account_id: &str, issued: &Issued) {
    if let Some(platform) = &issued.new_device {
        alert(s, account_id, Alert::NewDevice, platform, None).await;
    }
}

fn bearer(h: &HeaderMap) -> Option<String> {
    h.get("authorization")
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.strip_prefix("Bearer "))
        .map(|t| hash(t.as_bytes()))
}

/// The device of the request's session, if it has one.
pub(crate) async fn session_device(s: &AppState, h: &HeaderMap) -> Result<Option<String>> {
    let Some(token) = bearer(h) else {
        return Ok(None);
    };
    Ok(
        sqlx::query_scalar("SELECT device_id FROM login_sessions WHERE token_hash=$1")
            .bind(token)
            .fetch_optional(&s.pool)
            .await?
            .flatten(),
    )
}

/// Keep the device's last-seen time (at most hourly).
pub async fn touch(s: &AppState, token_hash: &str) -> Result<()> {
    sqlx::query("UPDATE account_devices SET last_seen_at=now() WHERE id=(SELECT device_id FROM login_sessions WHERE token_hash=$1) AND last_seen_at < now() - interval '1 hour'")
        .bind(token_hash)
        .execute(&s.pool)
        .await?;
    Ok(())
}

/// Whether the request's session (or its device) re-authenticated recently.
pub async fn recently_authenticated(s: &AppState, h: &HeaderMap) -> Result<bool> {
    let Some(token) = bearer(h) else {
        return Ok(false);
    };
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM login_sessions l LEFT JOIN account_devices d ON d.id=l.device_id
          WHERE l.token_hash=$1 AND (l.reauth_until>now() OR d.reauth_until>now()))",
    )
    .bind(token)
    .fetch_one(&s.pool)
    .await?)
}

/// `403 reauthentication_required` unless the device re-authenticated recently.
pub async fn require_recent(s: &AppState, h: &HeaderMap) -> Result<()> {
    if recently_authenticated(s, h).await? {
        Ok(())
    } else {
        Err(ApiError::new(403, "reauthentication_required"))
    }
}

/// Sign a device out: its sessions, push registrations, notification keys and unused key
/// packages go; the row stays (signed out) so the device can't renew with its keys alone.
async fn sign_out(conn: &mut PgConnection, account_id: &str, device: &str) -> Result<bool> {
    let mls: Option<Option<String>> = sqlx::query_scalar(
        "UPDATE account_devices SET signed_out_at=now(), reauth_until=NULL WHERE id=$1 AND account_id=$2 AND signed_out_at IS NULL RETURNING mls_device_id",
    )
    .bind(device)
    .bind(account_id)
    .fetch_optional(&mut *conn)
    .await?;
    let Some(mls) = mls else {
        return Ok(false);
    };
    sqlx::query("DELETE FROM login_sessions WHERE device_id=$1")
        .bind(device)
        .execute(&mut *conn)
        .await?;
    // Its QR codes stop working at once (docs/specs/offline-qr.md).
    crate::qr_keys::revoke_device(&mut *conn, device).await?;
    if let Some(mls) = mls {
        for sql in [
            "DELETE FROM push_subscriptions WHERE account_id=$1 AND device_id=$2",
            "DELETE FROM alert_tokens WHERE account_id=$1 AND device_id=$2",
            "DELETE FROM voip_tokens WHERE account_id=$1 AND device_id=$2",
            "DELETE FROM notification_keys WHERE account_id=$1 AND device_id=$2",
            "DELETE FROM device_packages WHERE account_id=$1 AND device_id=$2 AND claimed_by IS NULL",
        ] {
            sqlx::query(sql)
                .bind(account_id)
                .bind(&mls)
                .execute(&mut *conn)
                .await?;
        }
    }
    Ok(true)
}

/// `POST /auth/logout`: the current device is signed out (it leaves the device list).
pub async fn logout(s: &AppState, h: &HeaderMap, account_id: &str) -> Result<()> {
    if let Some(device) = session_device(s, h).await? {
        let mut tx = s.pool.begin().await?;
        sign_out(&mut tx, account_id, &device).await?;
        tx.commit().await?;
    }
    Ok(())
}

/// Whether the session's device is paused.
pub async fn paused(s: &AppState, h: &HeaderMap) -> Result<bool> {
    let Some(token) = bearer(h) else {
        return Ok(false);
    };
    Ok(sqlx::query_scalar::<_, bool>(
        "SELECT d.paused_at IS NOT NULL FROM login_sessions l JOIN account_devices d ON d.id=l.device_id WHERE l.token_hash=$1",
    )
    .bind(token)
    .fetch_optional(&s.pool)
    .await?
    .unwrap_or(false))
}

/// What "One device" means for this device now: `paused`, `choose` (no paid plan, and other devices
/// are still in use) or nothing.
pub async fn device_choice(
    c: &mut PgConnection,
    s: &AppState,
    h: &HeaderMap,
    a: &Account,
) -> Result<Option<&'static str>> {
    if !s.settings.free_one_device || a.anonymous() {
        return Ok(None);
    }
    if paused(s, h).await? {
        return Ok(Some("paused"));
    }
    if crate::quota::effective_plan(&mut *c, s, a).await?.0 != crate::limits::Plan::Free {
        return Ok(None);
    }
    let in_use: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM account_devices WHERE account_id=$1 AND signed_out_at IS NULL AND paused_at IS NULL",
    )
    .bind(&a.id)
    .fetch_one(c)
    .await?;
    Ok((in_use > 1).then_some("choose"))
}

/// A paid plan is in force (again): every device goes on.
pub async fn resume_all(conn: &mut PgConnection, account_id: &str) -> Result<()> {
    sqlx::query(
        "UPDATE account_devices SET paused_at=NULL WHERE account_id=$1 AND paused_at IS NOT NULL",
    )
    .bind(account_id)
    .execute(conn)
    .await?;
    Ok(())
}

#[derive(Deserialize)]
struct UseOnly {
    /// Another signed-in device of the account; missing: the asking one.
    id: Option<String>,
}
/// `POST /me/devices/use-only`: without a paid plan, go on with one device and pause the
/// others. Nothing is deleted or signed out; any of them can be chosen later the same way.
async fn use_only(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<UseOnly>,
) -> Result<Json<Value>> {
    let a = security::current_or_paused(&s, &h).await?;
    if !s.settings.free_one_device {
        return Err(ApiError::unavailable());
    }
    let device = match d.id {
        Some(id) => {
            opaque_id(&id)?;
            id
        }
        None => session_device(&s, &h)
            .await?
            .ok_or_else(|| ApiError::new(409, "device_unknown"))?,
    };
    let mut tx = s.pool.begin().await?;
    // One choice at a time, and never beside a plan that is just being stored.
    sqlx::query("SELECT 1 FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    // The plan may have changed since the session was read.
    let fresh: Account = sqlx::query_as("SELECT * FROM accounts WHERE id=$1")
        .bind(&a.id)
        .fetch_one(&mut *tx)
        .await?;
    if crate::quota::effective_plan(&mut tx, &s, &fresh).await?.0 != crate::limits::Plan::Free {
        return Err(ApiError::new(409, "all_devices_included"));
    }
    // Never pause them all for one that is gone.
    let known: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM account_devices WHERE id=$1 AND account_id=$2 AND signed_out_at IS NULL)",
    )
    .bind(&device)
    .bind(&a.id)
    .fetch_one(&mut *tx)
    .await?;
    if !known {
        return Err(ApiError::unavailable());
    }
    sqlx::query(
        "UPDATE account_devices SET paused_at=CASE WHEN id=$2 THEN NULL ELSE coalesce(paused_at, now()) END
          WHERE account_id=$1 AND signed_out_at IS NULL",
    )
    .bind(&a.id)
    .bind(&device)
    .execute(&mut *tx)
    .await?;
    // Paused devices get no notifications; the apps register again when they go on.
    for table in ["push_subscriptions", "alert_tokens", "voip_tokens"] {
        sqlx::query(&format!(
            "DELETE FROM {table} WHERE account_id=$1 AND device_id IN
               (SELECT mls_device_id FROM account_devices WHERE account_id=$1 AND paused_at IS NOT NULL)"
        ))
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    }
    let paused: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM account_devices WHERE account_id=$1 AND signed_out_at IS NULL AND paused_at IS NOT NULL",
    )
    .bind(&a.id)
    .fetch_one(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(Json(json!({"paused": paused})))
}

async fn gate(conn: &mut PgConnection, account_id: &str) -> Result<()> {
    sqlx::query("INSERT INTO account_device_gate(account_id) VALUES($1) ON CONFLICT DO NOTHING")
        .bind(account_id)
        .execute(conn)
        .await?;
    Ok(())
}

// ---- routes ----------------------------------------------------------------------------------

async fn devices(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current_or_paused(&s, &h).await?;
    let current = session_device(&s, &h).await?;
    let lang = crate::i18n::of(&a);
    let rows = sqlx::query(
        "SELECT id, platform, created_at, last_seen_at FROM account_devices
          WHERE account_id=$1 AND signed_out_at IS NULL ORDER BY last_seen_at DESC, created_at DESC LIMIT 50",
    )
    .bind(&a.id)
    .fetch_all(&s.pool)
    .await?;
    let list: Vec<Value> = rows
        .iter()
        .map(|r| {
            let id: String = r.get("id");
            let platform: String = r.get("platform");
            json!({
                "id": id, "label": label(lang, &platform), "platform": platform,
                "created_at": r.get::<chrono::DateTime<chrono::Utc>, _>("created_at").to_rfc3339(),
                "last_seen_at": r.get::<chrono::DateTime<chrono::Utc>, _>("last_seen_at").to_rfc3339(),
                "current": current.as_deref() == Some(id.as_str()),
            })
        })
        .collect();
    let until: Option<chrono::DateTime<chrono::Utc>> = match bearer(&h) {
        Some(token) => sqlx::query_scalar(
            "SELECT greatest(l.reauth_until, d.reauth_until) FROM login_sessions l LEFT JOIN account_devices d ON d.id=l.device_id WHERE l.token_hash=$1",
        )
        .bind(token)
        .fetch_optional(&s.pool)
        .await?
        .flatten()
        .filter(|t: &chrono::DateTime<chrono::Utc>| *t > chrono::Utc::now()),
        None => None,
    };
    Ok(Json(
        json!({"devices": list, "reauth_until": until.map(|t| t.to_rfc3339())}),
    ))
}

async fn sign_out_one(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    opaque_id(&id)?;
    if session_device(&s, &h).await?.as_deref() == Some(id.as_str()) {
        return Err(ApiError::invalid("current_device"));
    }
    let mut tx = s.pool.begin().await?;
    if !sign_out(&mut tx, &a.id, &id).await? {
        return Err(ApiError::unavailable());
    }
    gate(&mut tx, &a.id).await?;
    tx.commit().await?;
    Ok(Json(json!({"signed_out": 1})))
}

async fn sign_out_others(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let current = session_device(&s, &h).await?;
    let token = bearer(&h).unwrap_or_default();
    let mut tx = s.pool.begin().await?;
    let others: Vec<String> = sqlx::query_scalar(
        "SELECT id FROM account_devices WHERE account_id=$1 AND signed_out_at IS NULL AND id IS DISTINCT FROM $2",
    )
    .bind(&a.id)
    .bind(&current)
    .fetch_all(&mut *tx)
    .await?;
    let mut n = 0;
    for id in &others {
        if sign_out(&mut tx, &a.id, id).await? {
            n += 1;
        }
    }
    // Sessions of clients from before devices: all but this one.
    sqlx::query(
        "DELETE FROM login_sessions WHERE account_id=$1 AND device_id IS NULL AND token_hash<>$2",
    )
    .bind(&a.id)
    .bind(&token)
    .execute(&mut *tx)
    .await?;
    gate(&mut tx, &a.id).await?;
    tx.commit().await?;
    Ok(Json(json!({"signed_out": n})))
}

async fn reauth_options(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current_or_paused(&s, &h).await?;
    let mut methods = vec![];
    let mut passkey = Value::Null;
    if let Some(options) = crate::passkeys::reauth_options(&s, &a, "account-security").await? {
        methods.push("passkey");
        passkey = options;
    }
    let mut conn = s.pool.acquire().await?;
    if crate::authenticator::enrolled(&mut conn, &a.id).await? {
        methods.push("authenticator");
    }
    methods.push("email");
    Ok(Json(
        json!({"methods": methods, "passkey": passkey, "email": a.email}),
    ))
}

async fn reauth_email_code(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current_or_paused(&s, &h).await?;
    let email = a.email.clone().ok_or_else(ApiError::unavailable)?;
    security::rate(&s, &format!("security-code:{}", a.id), 3).await?;
    let live: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM email_verifications WHERE email=$1 AND expires_at>now() AND NOT used",
    )
    .bind(&email)
    .fetch_one(&s.pool)
    .await?;
    if live >= 5 {
        return Err(ApiError::new(429, "rate_limited"));
    }
    let id = security::uid();
    let code = {
        use rand::Rng;
        format!("{:06}", rand::thread_rng().gen_range(0..1_000_000))
    };
    let purpose = crate::key_release::EmailPurpose::Reauth;
    sqlx::query("INSERT INTO email_verifications(id,email,verifier,expires_at,attempts,used,purpose)VALUES($1,$2,$3,now()+interval '10 minutes',0,false,$4)")
        .bind(&id).bind(&email).bind(purpose.verifier(&id, &code)).bind(purpose.as_str()).execute(&s.pool).await?;
    let lang = crate::i18n::of(&a);
    let message = crate::email::code(
        lang,
        &s.settings.product_name,
        crate::email::Code::Security,
        &code,
    );
    crate::email::deliver(&s, &email, &message, &id, json!({"code": code})).await?;
    Ok(Json(json!({"verification_id": id})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Reauth {
    method: String,
    #[serde(default)]
    code: Option<String>,
    #[serde(default)]
    verification_id: Option<String>,
    #[serde(default)]
    passkey: Option<Value>,
}

async fn reauth(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Reauth>,
) -> Result<Json<Value>> {
    let a = security::current_or_paused(&s, &h).await?;
    verify(&s, &a, &d).await?;
    let token = bearer(&h).unwrap_or_default();
    let until: chrono::DateTime<chrono::Utc> = sqlx::query_scalar(&format!(
        "UPDATE login_sessions SET reauth_until=now()+interval '{REAUTH_MINUTES} minutes' WHERE token_hash=$1 RETURNING reauth_until"
    ))
    .bind(&token)
    .fetch_one(&s.pool)
    .await?;
    sqlx::query("UPDATE account_devices SET reauth_until=$2 WHERE id=(SELECT device_id FROM login_sessions WHERE token_hash=$1)")
        .bind(&token)
        .bind(until)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"reauth_until": until.to_rfc3339()})))
}

/// The same proofs as account deletion: a passkey, the authenticator app or an email code.
async fn verify(s: &AppState, a: &Account, d: &Reauth) -> Result<()> {
    let throttle = format!("account-security:{}", a.id);
    crate::key_release::check(s, &throttle).await?;
    let outcome = match d.method.as_str() {
        "passkey" => {
            let body = d
                .passkey
                .as_ref()
                .ok_or_else(|| ApiError::invalid("passkey_required"))?;
            let mut tx = s.pool.begin().await?;
            match crate::passkeys::reauth_finish(&mut tx, body, "account-security", &s.settings)
                .await
            {
                Ok(owner) if owner == a.id => {
                    tx.commit().await?;
                    Ok(())
                }
                Ok(_) => Err(ApiError::new(403, "wrong_account")),
                Err(e) => Err(e),
            }
        }
        "authenticator" => {
            crate::authenticator::verify(s, &a.id, d.code.as_deref().unwrap_or("")).await
        }
        "email" => {
            let email = a.email.as_deref().ok_or_else(ApiError::unavailable)?;
            let id = d.verification_id.as_deref().unwrap_or("");
            match crate::key_release::verify_code(
                s,
                id,
                email,
                d.code.as_deref().unwrap_or(""),
                &[crate::key_release::EmailPurpose::Reauth],
            )
            .await
            {
                Ok(_) => {
                    let mut conn = s.pool.acquire().await?;
                    crate::key_release::consume(&mut conn, id).await
                }
                Err(e) => Err(e),
            }
        }
        _ => Err(ApiError::invalid("invalid_method")),
    };
    match outcome {
        Ok(()) => crate::key_release::succeed(s, &throttle).await,
        Err(e) => {
            crate::key_release::fail(s, &throttle).await?;
            Err(e)
        }
    }
}

// ---- alerts ----------------------------------------------------------------------------------

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Alert {
    NewDevice,
    KeyRelease,
    PasswordChanged,
    PasskeyAdded,
    PasskeyRemoved,
    BackupCodesChanged,
    BackupCodeUsed,
    RecoveryKeyChanged,
    RecoveryKeyRemoved,
    RecoveryKeyUsed,
    SecondFactorChanged,
    SecondFactorOff,
    EmailChanged,
}

impl Alert {
    pub fn kind(self) -> &'static str {
        match self {
            Alert::NewDevice => "new_device",
            Alert::KeyRelease => "key_release",
            Alert::PasswordChanged => "password_changed",
            Alert::PasskeyAdded => "passkey_added",
            Alert::PasskeyRemoved => "passkey_removed",
            Alert::BackupCodesChanged => "backup_codes_changed",
            Alert::BackupCodeUsed => "backup_code_used",
            Alert::RecoveryKeyChanged => "recovery_key_changed",
            Alert::RecoveryKeyRemoved => "recovery_key_removed",
            Alert::RecoveryKeyUsed => "recovery_key_used",
            Alert::SecondFactorChanged => "second_factor_changed",
            Alert::SecondFactorOff => "second_factor_off",
            Alert::EmailChanged => "email_changed",
        }
    }
}

/// The alert sentence: "A new device signed in to your account: iPhone, 6 Dec 14:02 UTC. Not
/// you? Open Settings > Security."
pub fn text(
    lang: &str,
    alert: Alert,
    platform: &str,
    method: Option<&str>,
    at: chrono::DateTime<chrono::Utc>,
) -> String {
    let key = match alert {
        Alert::NewDevice => "server.securityNewDevice",
        Alert::KeyRelease => match method {
            Some("email_code") => "server.securityKeyReleaseEmailCode",
            Some("authenticator") => "server.securityKeyReleaseAuthenticator",
            Some("passkey") => "server.securityKeyReleasePasskey",
            Some("pairing") => "server.securityKeyReleasePairing",
            Some("password") => "server.securityKeyReleasePassword",
            _ => "server.securityKeyRelease",
        },
        Alert::PasswordChanged => "server.securityPasswordChanged",
        Alert::PasskeyAdded => "server.securityPasskeyAdded",
        Alert::PasskeyRemoved => "server.securityPasskeyRemoved",
        Alert::BackupCodesChanged => "server.securityBackupCodesChanged",
        Alert::BackupCodeUsed => "server.securityBackupCodeUsed",
        Alert::RecoveryKeyChanged => "server.securityRecoveryKeyChanged",
        Alert::RecoveryKeyRemoved => "server.securityRecoveryKeyRemoved",
        Alert::RecoveryKeyUsed => "server.securityRecoveryKeyUsed",
        Alert::SecondFactorChanged => "server.securitySecondFactorChanged",
        Alert::SecondFactorOff => "server.securitySecondFactorOff",
        Alert::EmailChanged => "server.securityEmailChanged",
    };
    crate::i18n::t(
        lang,
        key,
        &[
            ("device", &label(lang, platform)),
            ("time", &crate::i18n::short_time(lang, at)),
        ],
    )
}

/// The alert email: what happened, on which kind of device and when (UTC; no location), and the
/// way to the devices list.
pub fn alert_email(
    lang: &str,
    s: &crate::state::Settings,
    alert: Alert,
    platform: &str,
    method: Option<&str>,
    at: chrono::DateTime<chrono::Utc>,
) -> crate::email::Email {
    let m = |key: &str| crate::i18n::t(lang, &format!("email.{key}"), &[]);
    let signed_in = matches!(alert, Alert::NewDevice | Alert::KeyRelease);
    let heading = match alert {
        Alert::NewDevice | Alert::KeyRelease => "alertNewDevice",
        Alert::PasswordChanged => "alertPasswordChanged",
        Alert::PasskeyAdded => "alertPasskeyAdded",
        Alert::PasskeyRemoved => "alertPasskeyRemoved",
        Alert::BackupCodesChanged => "alertBackupCodesChanged",
        Alert::BackupCodeUsed => "alertBackupCodeUsed",
        Alert::RecoveryKeyChanged => "alertRecoveryKeyChanged",
        Alert::RecoveryKeyRemoved => "alertRecoveryKeyRemoved",
        Alert::RecoveryKeyUsed => "alertRecoveryKeyUsed",
        Alert::SecondFactorChanged => "alertSecondFactorChanged",
        Alert::SecondFactorOff => "alertSecondFactorOff",
        Alert::EmailChanged => "alertEmailChanged",
    };
    let detail = match (alert, method) {
        (Alert::KeyRelease, Some("email_code")) => Some("alertMethodEmailCode"),
        (Alert::KeyRelease, Some("authenticator")) => Some("alertMethodAuthenticator"),
        (Alert::KeyRelease, Some("passkey")) => Some("alertMethodPasskey"),
        (Alert::KeyRelease, Some("pairing")) => Some("alertMethodPairing"),
        (Alert::KeyRelease, Some("password")) => Some("alertMethodPassword"),
        (Alert::BackupCodeUsed, _) => Some("alertBackupCodeUsedText"),
        (Alert::RecoveryKeyUsed, _) => Some("alertRecoveryKeyUsedText"),
        (Alert::SecondFactorOff, _) => Some("alertSecondFactorOffText"),
        (Alert::EmailChanged, _) => Some("alertEmailChangedText"),
        _ => None,
    };
    let mut place = crate::i18n::t(
        lang,
        "email.alertWhere",
        &[
            ("device", &label(lang, platform)),
            ("time", &crate::i18n::short_time(lang, at)),
        ],
    );
    if let Some(detail) = detail {
        place = format!("{place}\n{}", m(detail));
    }
    let (button, note) = if signed_in {
        ("alertDevicesButton", "alertDevicesNote")
    } else {
        ("alertSettingsButton", "alertSettingsNote")
    };
    crate::email::Email::new(
        lang,
        crate::i18n::t(
            lang,
            "email.securityAlertSubject",
            &[("product", s.product_name.as_str())],
        ),
        m(heading),
        m("securityAlertFooter"),
    )
    .text(place)
    .text(m("alertNothingToDo"))
    .button(
        m(button),
        format!("{}/?settings=security", s.web_url().trim_end_matches('/')),
    )
    .small(m(note))
}

/// Record a security event and, within the rate limits, email the account and push to its
/// devices. Delivery problems are logged; they never fail the caller.
pub async fn alert(
    s: &AppState,
    account_id: &str,
    alert: Alert,
    platform: &str,
    method: Option<&str>,
) {
    if let Err(e) = deliver(s, account_id, alert, platform, method, None).await {
        eprintln!("security alert {}: {}", alert.kind(), e.detail);
    }
}

/// As [`alert`], but the email goes to `to` (a former address) and is always sent.
pub async fn alert_to(s: &AppState, account_id: &str, alert: Alert, platform: &str, to: &str) {
    if let Err(e) = deliver(s, account_id, alert, platform, None, Some(to)).await {
        eprintln!("security alert {}: {}", alert.kind(), e.detail);
    }
}

async fn deliver(
    s: &AppState,
    account_id: &str,
    alert: Alert,
    platform: &str,
    method: Option<&str>,
    to: Option<&str>,
) -> Result<()> {
    let mut tx = s.pool.begin().await?;
    // One writer per account at a time, so two parallel events can't both pass the limit.
    let email: Option<Option<String>> =
        sqlx::query_scalar("SELECT email FROM accounts WHERE id=$1 FOR UPDATE")
            .bind(account_id)
            .fetch_optional(&mut *tx)
            .await?;
    let Some(Some(email)) = email else {
        return Ok(());
    };
    let email = to.map_or(email, str::to_owned);
    let kinds: Vec<&str> = if alert == Alert::NewDevice {
        vec!["new_device", "key_release"]
    } else {
        vec![alert.kind()]
    };
    let recent: bool = sqlx::query_scalar(&format!(
        "SELECT EXISTS(SELECT 1 FROM security_events WHERE account_id=$1 AND notified AND kind=ANY($2) AND created_at>now()-interval '{ALERT_WINDOW_MINUTES} minutes')"
    ))
    .bind(account_id)
    .bind(&kinds)
    .fetch_one(&mut *tx)
    .await?;
    let today: i64 = sqlx::query_scalar("SELECT count(*) FROM security_events WHERE account_id=$1 AND notified AND created_at>now()-interval '1 day'")
        .bind(account_id)
        .fetch_one(&mut *tx)
        .await?;
    let notify = to.is_some() || (!recent && today < ALERTS_PER_DAY);
    let (id, at): (i64, chrono::DateTime<chrono::Utc>) = sqlx::query_as(
        "INSERT INTO security_events(account_id,kind,platform,method,notified) VALUES($1,$2,$3,$4,$5) RETURNING id, created_at",
    )
    .bind(account_id)
    .bind(alert.kind())
    .bind(platform)
    .bind(method)
    .bind(notify)
    .fetch_one(&mut *tx)
    .await?;
    tx.commit().await?;
    if !notify {
        return Ok(());
    }
    let lang = crate::i18n::account_language(s, account_id).await;
    let sentence = text(lang, alert, platform, method, at);
    let message = alert_email(lang, &s.settings, alert, platform, method, at);
    if let Err(e) = crate::email::deliver(
        s,
        &email,
        &message,
        // Unique across test schemas too (event ids restart in each one).
        &format!("security-{account_id}-{id}"),
        json!({"kind": "security_alert", "alert": alert.kind()}),
    )
    .await
    {
        eprintln!("security alert email: {}", e.detail);
    }
    push(s, account_id, &sentence).await;
    Ok(())
}

/// The alert to every browser (web push `{"v":1,"security":{"text"}}`) and Apple device
/// (`kind: "security"`). The text names no one and carries no content.
async fn push(s: &AppState, account_id: &str, sentence: &str) {
    if let Err(e) = crate::apns::alert_pushes_kind(s, account_id, sentence, "security").await {
        eprintln!("security alert apns: {e:#}");
    }
    let subs: Vec<(String, String, String, String)> = match sqlx::query_as(
        "SELECT id,endpoint,p256dh,auth FROM push_subscriptions WHERE account_id=$1",
    )
    .bind(account_id)
    .fetch_all(&s.pool)
    .await
    {
        Ok(rows) => rows,
        Err(_) => return,
    };
    if subs.is_empty() {
        return;
    }
    let Ok(vapid) = crate::reminders::vapid(s).await else {
        return;
    };
    let Ok(client) = crate::http::builder()
        .timeout(std::time::Duration::from_secs(10))
        .redirect(reqwest::redirect::Policy::none())
        .build()
    else {
        return;
    };
    let body = json!({"v":1,"security":{"text": sentence}});
    for (id, endpoint, p256dh, auth) in subs {
        match crate::reminders::send_with(
            s,
            &client,
            &vapid,
            (&endpoint, &p256dh, &auth),
            &body,
            s.now(),
            86400,
            "high",
        )
        .await
        {
            Ok(false) => {
                let _ = sqlx::query("DELETE FROM push_subscriptions WHERE id=$1")
                    .bind(&id)
                    .execute(&s.pool)
                    .await;
            }
            Ok(true) => {}
            Err(e) => eprintln!("security alert push failed: {e:#}"),
        }
    }
}

/// Which alerts a bundle update raises, from the old and the new bundle.
pub fn bundle_alerts(old: &Value, new: &Value, recovery: bool) -> Vec<Alert> {
    let mut out = vec![];
    if recovery {
        out.push(Alert::RecoveryKeyUsed);
    } else if old["recovery_wrapper"] != new["recovery_wrapper"] {
        out.push(if new["recovery_wrapper"].is_null() {
            Alert::RecoveryKeyRemoved
        } else {
            Alert::RecoveryKeyChanged
        });
    }
    if old["master_wrapper"] != new["master_wrapper"] && !recovery {
        out.push(Alert::PasswordChanged);
    }
    out
}

/// Whether a bundle update only adds the post-quantum identity (the one automatic change).
pub fn only_adds_pq(old: &Value, new: &Value) -> bool {
    let strip = |v: &Value| {
        let mut v = v.clone();
        if let Some(o) = v.as_object_mut() {
            o.remove("pq");
        }
        v
    };
    old["pq"].is_null() && new["pq"].is_object() && strip(old) == strip(new)
}

/// Maintenance: forget signed-out devices after 30 days, idle ones after 90, events after 90. A
/// paused device is kept: a forgotten one could be asked to sign in again and would clear itself.
pub async fn maintain(conn: &mut PgConnection) -> Result<()> {
    sqlx::query("DELETE FROM account_devices WHERE signed_out_at < now() - interval '30 days' OR (last_seen_at < now() - interval '90 days' AND paused_at IS NULL)")
        .execute(&mut *conn)
        .await?;
    sqlx::query("DELETE FROM security_events WHERE created_at < now() - interval '90 days'")
        .execute(&mut *conn)
        .await?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::http::HeaderValue;

    #[test]
    fn alert_text_is_short_and_plain() {
        let at = chrono::DateTime::parse_from_rfc3339("2026-12-06T14:02:00Z")
            .unwrap()
            .with_timezone(&chrono::Utc);
        assert_eq!(
            text("en", Alert::NewDevice, "iphone", None, at),
            "A new device signed in to your account: iPhone, 6 Dec 14:02 UTC. Not you? Open Settings > Security."
        );
        assert_eq!(
            text("en", Alert::KeyRelease, "web/macos", Some("email_code"), at),
            "A new device got access to your account with an email code: Browser on Mac, 6 Dec 14:02 UTC. Not you? Open Settings > Security."
        );
        assert!(text("en", Alert::RecoveryKeyUsed, "cli", None, at)
            .contains("The old key no longer works."));
        assert_eq!(
            text("de", Alert::PasswordChanged, "web/linux", None, at),
            "Dein Passwort wurde geändert: Browser auf Linux, 6. Dez. 14:02 UTC. Warst du das nicht? Öffne Einstellungen > Sicherheit."
        );
    }

    #[test]
    fn device_header_and_platform() {
        let mut h = HeaderMap::new();
        assert!(device_header(&h).is_none());
        let id = security::uid();
        let secret = security::random_token();
        h.insert(
            "x-socialhub-device",
            HeaderValue::from_str(&format!("{id}.{secret}")).unwrap(),
        );
        h.insert("x-socialhub-platform", HeaderValue::from_static("web"));
        h.insert(
            "user-agent",
            HeaderValue::from_static("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"),
        );
        let d = device_header(&h).unwrap();
        assert_eq!(d.mls_id.as_deref(), Some(id.as_str()));
        assert_eq!(d.platform, "web/macos");
        assert_eq!(label("en", &d.platform), "Browser on Mac");
        h.insert("x-socialhub-platform", HeaderValue::from_static("toaster"));
        assert_eq!(platform(&h), "unknown");
        h.insert("x-socialhub-device", HeaderValue::from_static("short"));
        assert!(device_header(&h).is_none());
    }

    #[test]
    fn bundle_change_alerts() {
        let old = json!({"master_wrapper":{"a":1},"recovery_wrapper":null});
        let pw = json!({"master_wrapper":{"a":2},"recovery_wrapper":null});
        assert_eq!(
            bundle_alerts(&old, &pw, false),
            vec![Alert::PasswordChanged]
        );
        let rk = json!({"master_wrapper":{"a":1},"recovery_wrapper":{"r":1}});
        assert_eq!(
            bundle_alerts(&old, &rk, false),
            vec![Alert::RecoveryKeyChanged]
        );
        assert_eq!(
            bundle_alerts(&rk, &old, false),
            vec![Alert::RecoveryKeyRemoved]
        );
        let both = json!({"master_wrapper":{"a":2},"recovery_wrapper":{"r":2}});
        assert_eq!(
            bundle_alerts(&rk, &both, true),
            vec![Alert::RecoveryKeyUsed]
        );
        let with_pq = json!({"master_wrapper":{"a":1},"recovery_wrapper":null,"pq":{"k":1}});
        assert!(only_adds_pq(&old, &with_pq));
        assert!(!only_adds_pq(&old, &pw));
    }
}
