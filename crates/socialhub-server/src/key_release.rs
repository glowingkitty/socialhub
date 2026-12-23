//! Releasing the password-wrapped key material to a new device (docs/specs/account-recovery.md).
//!
//! `POST /auth/challenge` only returns the account's public keys. The full bundle (password,
//! passkey and recovery wrappers, encrypted vault) goes to a new device only after one of:
//!
//! - an email code (`POST /auth/key-material`),
//! - a passkey assertion (`POST /passkeys/login/finish`),
//! - an approval from an already signed-in device (pairing; the bundle travels encrypted from
//!   that device and the server never sees it in the clear).
//!
//! Someone who only knows the email address therefore cannot download the password wrapper
//! and guess passwords offline. Failed code and login attempts are throttled with backoff
//! (`auth_throttle`), and every release or refusal is recorded (`key_material_audit`, visible
//! to the account at `GET /me/key-releases`).
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::{current, random_token, uid},
    state::{public, Account, AppState},
};
use axum::{extract::State, http::HeaderMap, routing::get, routing::post, Json, Router};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::Row;

/// Failures allowed before the first lockout; each further failure doubles the lockout,
/// starting at one minute and capped at a day. Counters reset a day after the last failure.
pub const FREE_FAILURES: i32 = 5;
const MAX_LOCK_MINUTES: i64 = 24 * 60;

#[derive(Clone, Copy)]
pub(crate) enum EmailPurpose {
    Signup,
    Login,
    LegacyLogin,
    Recovery,
    Reauth,
    Delete,
}

impl EmailPurpose {
    pub(crate) fn as_str(self) -> &'static str {
        match self {
            Self::Signup => "signup",
            Self::Login => "login",
            Self::LegacyLogin => "legacy_login",
            Self::Recovery => "recovery",
            Self::Reauth => "reauth",
            Self::Delete => "delete",
        }
    }

    pub(crate) fn verifier(self, id: &str, code: &str) -> String {
        crate::security::keyed("email-code-v1", &format!("{}:{id}:{code}", self.as_str()))
    }
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/auth/key-material", post(key_material))
        .route("/me/key-releases", get(releases))
}

/// The bundle without anything that unlocks the master: enough to check a known identity and
/// sign a login challenge, nothing to guess a password against.
pub fn public_bundle(bundle: &Value) -> Value {
    let mut public = json!({"v":bundle["v"],"account_id":bundle["account_id"],"auth_public_key":bundle["auth_public_key"],"signing_public_key":bundle["signing_public_key"],"receiving_public_key":bundle["receiving_public_key"]});
    if bundle["pq"].is_object() {
        public["pq"] = bundle["pq"].clone();
    }
    public
}

pub fn email_key(email: &str) -> String {
    format!("code:{}", crate::security::email_key(email))
}
pub fn login_key(account_id: &str) -> String {
    format!("login:{account_id}")
}
/// Refuse while `key` is locked out.
pub async fn check(s: &AppState, key: &str) -> Result<()> {
    let locked: Option<i64> = sqlx::query_scalar(
        "SELECT ceil(extract(epoch from locked_until-now()))::bigint FROM auth_throttle WHERE key=$1 AND locked_until>now()",
    )
    .bind(key)
    .fetch_optional(&s.pool)
    .await?;
    match locked {
        Some(seconds) => Err(ApiError::new(
            429,
            format!("too_many_attempts_retry_in_{seconds}s"),
        )),
        None => Ok(()),
    }
}
/// Count a failure; past `FREE_FAILURES` the key is locked with exponential backoff.
pub async fn fail(s: &AppState, key: &str) -> Result<()> {
    sqlx::query(
        "INSERT INTO auth_throttle(key,failures,updated_at)VALUES($1,1,now()) ON CONFLICT(key) DO UPDATE SET failures=CASE WHEN auth_throttle.updated_at<now()-interval '1 day' THEN 1 ELSE auth_throttle.failures+1 END,updated_at=now()",
    )
    .bind(key)
    .execute(&s.pool)
    .await?;
    sqlx::query(&format!(
        "UPDATE auth_throttle SET locked_until=now()+make_interval(mins=>least({MAX_LOCK_MINUTES},power(2,least(failures-{FREE_FAILURES}-1,11))::bigint)::int) WHERE key=$1 AND failures>{FREE_FAILURES}"
    ))
    .bind(key)
    .execute(&s.pool)
    .await?;
    Ok(())
}
pub async fn succeed(s: &AppState, key: &str) -> Result<()> {
    sqlx::query("DELETE FROM auth_throttle WHERE key=$1")
        .bind(key)
        .execute(&s.pool)
        .await?;
    Ok(())
}
/// Record a key-material release or refusal for the account.
pub async fn audit(
    conn: &mut sqlx::PgConnection,
    account_id: &str,
    method: &str,
    outcome: &str,
    headers: &HeaderMap,
) -> Result<()> {
    // A coarse platform label only (data minimisation), never the full user agent.
    let client: Option<String> = headers
        .get("user-agent")
        .and_then(|v| v.to_str().ok())
        .map(|v| platform(v).to_owned());
    sqlx::query(
        "INSERT INTO key_material_audit(account_id,method,outcome,client)VALUES($1,$2,$3,$4)",
    )
    .bind(account_id)
    .bind(method)
    .bind(outcome)
    .bind(client)
    .execute(conn)
    .await?;
    Ok(())
}

/// Check an email code (signup or new-device key release) without consuming it: callers mark
/// it used in their own transaction (`consume`). Failures count towards the email's lockout.
pub(crate) async fn verify_code(
    s: &AppState,
    verification_id: &str,
    email: &str,
    code: &str,
    purposes: &[EmailPurpose],
) -> Result<EmailPurpose> {
    verify_code_with_limit(s, verification_id, email, code, purposes, &email_key(email)).await
}

pub(crate) async fn verify_code_with_limit(
    s: &AppState,
    verification_id: &str,
    email: &str,
    code: &str,
    purposes: &[EmailPurpose],
    key: &str,
) -> Result<EmailPurpose> {
    check(s, key).await?;
    if code.len() != 6 || !code.bytes().all(|b| b.is_ascii_digit()) || verification_id.len() > 64 {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut tx = s.pool.begin().await?;
    let Some(row) = sqlx::query("SELECT * FROM email_verifications WHERE id=$1 FOR UPDATE")
        .bind(verification_id)
        .fetch_optional(&mut *tx)
        .await?
    else {
        drop(tx);
        fail(s, key).await?;
        return Err(ApiError::new(403, "invalid_verification"));
    };
    let purpose = row.get::<Option<String>, _>("purpose");
    let usable = !row.get::<bool, _>("used")
        && row.get::<String, _>("email") == email
        && row.get::<chrono::DateTime<chrono::Utc>, _>("expires_at") > chrono::Utc::now()
        && row.get::<i32, _>("attempts") < 5;
    sqlx::query("UPDATE email_verifications SET attempts=attempts+1 WHERE id=$1")
        .bind(verification_id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    use subtle::ConstantTimeEq;
    let verifier = row.get::<String, _>("verifier");
    let matched = purposes.iter().copied().find(|allowed| {
        let expected = allowed.verifier(verification_id, code);
        purpose.as_deref() == Some(allowed.as_str())
            && bool::from(verifier.as_bytes().ct_eq(expected.as_bytes()))
    });
    if let Some(purpose) = matched.filter(|_| usable) {
        return Ok(purpose);
    }
    fail(s, key).await?;
    Err(ApiError::new(403, "invalid_verification"))
}
/// Mark a verified code used; exactly one caller wins.
pub async fn consume(conn: &mut sqlx::PgConnection, verification_id: &str) -> Result<()> {
    let done = sqlx::query(
        "UPDATE email_verifications SET used=true WHERE id=$1 AND NOT used AND expires_at>now()",
    )
    .bind(verification_id)
    .execute(conn)
    .await?;
    if done.rows_affected() != 1 {
        return Err(ApiError::new(403, "invalid_verification"));
    }
    Ok(())
}

/// A new login challenge for the account (single use, two minutes, at most 20 live). `via`
/// names the key release that preceded it (`email_code`, `authenticator`): signing it in is a
/// strong sign-in (docs/specs/account-security.md).
pub async fn login_challenge(
    conn: &mut sqlx::PgConnection,
    a: &Account,
    via: Option<&str>,
) -> Result<Value> {
    let count: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM challenges WHERE account_id=$1 AND NOT used AND expires_at>now()",
    )
    .bind(&a.id)
    .fetch_one(&mut *conn)
    .await?;
    if count >= 20 {
        return Err(ApiError::new(429, "rate_limited"));
    }
    let id = uid();
    let expiry = chrono::Utc::now() + chrono::Duration::minutes(2);
    let mut payload = json!({"v":1,"purpose":"login","account_id":a.id,"challenge_id":id,"nonce":random_token(),"expires_at":expiry.timestamp()});
    if let Some(via) = via {
        payload["via"] = json!(via);
    }
    sqlx::query(
        "INSERT INTO challenges(id,account_id,payload,expires_at,used)VALUES($1,$2,$3,$4,false)",
    )
    .bind(id)
    .bind(&a.id)
    .bind(&payload)
    .bind(expiry)
    .execute(&mut *conn)
    .await?;
    Ok(payload)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct KeyMaterial {
    email: String,
    verification_id: String,
    code: String,
}
/// A new device proves control of the email address and receives the full bundle plus a login
/// challenge. Codes are the same single-use, 10-minute, 5-attempt codes as for signup
/// (`POST /auth/email/request`).
async fn key_material(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<KeyMaterial>,
) -> Result<Json<Value>> {
    // Outside development an email code alone releases only what a recovery key opens
    // (docs/specs/login.md): password logins go through `/auth/login/*`, so a mailbox holder
    // never gets the password or passkey wrappers to guess against.
    let recovery_only = !s.settings.development || !s.settings.allow_development_fixtures;
    if !(3..=254).contains(&d.email.chars().count()) {
        return Err(ApiError::invalid("invalid_request"));
    }
    let email = d.email.trim().to_lowercase();
    let account = sqlx::query_as::<_, Account>("SELECT * FROM accounts WHERE email=$1")
        .bind(&email)
        .fetch_optional(&s.pool)
        .await?;
    let purposes: &[_] = if recovery_only {
        &[EmailPurpose::Recovery]
    } else {
        &[EmailPurpose::Recovery, EmailPurpose::Signup]
    };
    let purpose = match verify_code(&s, &d.verification_id, &email, &d.code, purposes).await {
        Ok(purpose) => purpose,
        Err(e) => {
            if let Some(a) = &account {
                let outcome = if e.status.as_u16() == 429 {
                    "locked"
                } else {
                    "denied"
                };
                audit(
                    &mut *s.pool.acquire().await?,
                    &a.id,
                    "email_code",
                    outcome,
                    &h,
                )
                .await?;
            }
            return Err(e);
        }
    };
    let mut tx = s.pool.begin().await?;
    consume(&mut tx, &d.verification_id).await?;
    // The code proves control of the address, so saying "no account" leaks nothing new.
    let a = account.ok_or_else(|| ApiError::new(404, "account_not_found"))?;
    let mut bundle = a.bundle.clone().unwrap_or(Value::Null);
    if matches!(purpose, EmailPurpose::Recovery) {
        // A recovery key that waits for its confirmation also opens the master (PA-14).
        if bundle["recovery_wrapper"].is_null() && bundle["recovery_pending"].is_null() {
            tx.commit().await?;
            succeed(&s, &email_key(&email)).await?;
            return Err(ApiError::new(404, "no_recovery_key"));
        }
        if let Some(fields) = bundle.as_object_mut() {
            fields.remove("master_wrapper");
            fields.insert("prf_wrappers".into(), json!({}));
        }
    }
    let challenge = login_challenge(&mut tx, &a, Some("email_code")).await?;
    audit(&mut tx, &a.id, "email_code", "released", &h).await?;
    tx.commit().await?;
    succeed(&s, &email_key(&email)).await?;
    crate::account_security::alert(
        &s,
        &a.id,
        crate::account_security::Alert::KeyRelease,
        &crate::account_security::platform(&h),
        Some("email_code"),
    )
    .await;
    Ok(Json(
        json!({"challenge":challenge,"bundle":bundle,"revision":a.revision,"account":public(&a)}),
    ))
}

/// The account's recent key-material releases and refusals (newest first, at most 100).
async fn releases(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let rows = sqlx::query("SELECT method,outcome,client,created_at FROM key_material_audit WHERE account_id=$1 ORDER BY created_at DESC, id DESC LIMIT 100")
        .bind(&a.id)
        .fetch_all(&s.pool)
        .await?;
    Ok(Json(json!({"releases":rows.iter().map(|r| json!({
        "method": r.get::<String,_>("method"),
        "outcome": r.get::<String,_>("outcome"),
        "client": r.get::<Option<String>,_>("client"),
        "at": r.get::<chrono::DateTime<chrono::Utc>,_>("created_at").to_rfc3339(),
    })).collect::<Vec<_>>()})))
}

/// The platform family of a user agent (`ios`, `macos`, `android`, `windows`, `linux`,
/// `socialhub-app` or `other`) for the key-release log.
pub fn platform(user_agent: &str) -> &'static str {
    let ua = user_agent.to_lowercase();
    if ua.contains("iphone") || ua.contains("ipad") {
        "ios"
    } else if ua.contains("macintosh") || ua.contains("mac os") {
        "macos"
    } else if ua.contains("android") {
        "android"
    } else if ua.contains("windows") {
        "windows"
    } else if ua.contains("linux") {
        "linux"
    } else if ua.starts_with("socialhub") {
        "socialhub-app"
    } else {
        "other"
    }
}
