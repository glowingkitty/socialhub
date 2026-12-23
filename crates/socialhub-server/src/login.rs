//! Email + password login with an optional second step on a new device (docs/specs/login.md).
//!
//! 1. `POST /auth/login/start {email}` → `{salt, kdf}`: the salt of the account's password
//!    wrapper, or for an unknown address a keyed decoy salt (stable per address). Same status,
//!    shape and timing either way, so it doesn't say whether the address has an account.
//! 2. The client runs Argon2id over the password with that salt and sends only the login proof
//!    (one HKDF step from the wrapping key): `POST /auth/login/password {email, proof}`. Unknown
//!    address or wrong password → the same `401 invalid_credentials`. Only a correct password
//!    learns the account's second step:
//!    - `off` → the key material and a login challenge right away (`step:"done"`),
//!    - `email` (default) → a code is emailed, `{step:"email_code", ticket}`,
//!    - `authenticator` → `{step:"authenticator", ticket}`.
//! 3. `POST /auth/login/second-factor {ticket, code}` → key material and a login challenge.
//!
//! The password itself never leaves the device; the server stores SHA-256 of the proof.
//! Every step is throttled with doubling lockouts (`key_release::{check,fail}`), and the two
//! unauthenticated steps take at least `FLOOR` so database work doesn't show in the timing.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    key_release::{self, EmailPurpose},
    security::{current, hash, random_token},
    state::{public, Account, AppState},
};
use axum::{
    extract::State,
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use subtle::ConstantTimeEq;
use tokio::time::{sleep_until, Duration, Instant};

/// Minimum time for the unauthenticated login steps.
pub const FLOOR: Duration = Duration::from_millis(350);
const KDF: &str = r#"{"name":"argon2id","memory_kib":65536,"iterations":3,"parallelism":4}"#;
pub const METHODS: [&str; 3] = ["email", "authenticator", "off"];

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/auth/login/start", post(start))
        .route("/auth/login/password", post(password))
        .route("/auth/login/second-factor", post(second_factor))
        .route("/auth/login/migration", post(start_migration))
        .route("/auth/login/migration/verify", post(finish_migration))
        .route("/auth/login/email-code", post(resend))
        .route("/auth/recovery/email-code", post(recovery_code))
        .route("/me/second-factor", get(status).put(set))
        .route("/me/password-verifier", post(backfill))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Email {
    email: String,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Password {
    email: String,
    proof: String,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Migration {
    email: String,
    method: String,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Factor {
    ticket: String,
    code: String,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Ticket {
    ticket: String,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SetFactor {
    method: String,
    #[serde(default)]
    password_proof: Option<String>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Proof {
    proof: String,
}

fn normalized(email: &str) -> Result<String> {
    let email = email.trim().to_lowercase();
    if !(3..=254).contains(&email.chars().count()) || !email.contains('@') {
        return Err(ApiError::invalid("invalid_request"));
    }
    Ok(email)
}

fn invalid() -> ApiError {
    ApiError::new(401, "invalid_credentials")
}

/// SHA-256 of a 32-byte login proof (what the server stores).
pub fn verifier(proof: &str) -> Result<Vec<u8>> {
    let bytes = STANDARD
        .decode(proof)
        .map_err(|_| ApiError::invalid("invalid_request"))?;
    if bytes.len() != 32 {
        return Err(ApiError::invalid("invalid_request"));
    }
    Ok(Sha256::digest(bytes).to_vec())
}

/// The decoy salt for an address without an account: keyed with the server's identifier key,
/// so it is stable per address and can't be told apart from a real random salt.
fn decoy_salt(email: &str) -> String {
    let keyed = crate::security::keyed("login-decoy-salt", email);
    let bytes = hex::decode(&keyed[..32]).unwrap_or_default();
    STANDARD.encode(bytes)
}

/// The account behind a login address, if it can log in with a password.
async fn account(s: &AppState, email: &str) -> Result<Option<Account>> {
    Ok(
        sqlx::query_as::<_, Account>("SELECT * FROM accounts WHERE email=$1")
            .bind(email)
            .fetch_optional(&s.pool)
            .await?
            .filter(|a| {
                a.bundle
                    .as_ref()
                    .is_some_and(|b| crate::security::password_salt(b).is_string())
            }),
    )
}

fn throttle(email: &str) -> String {
    format!("password:{}", crate::security::email_key(email))
}

async fn floored<T>(started: Instant, result: Result<T>) -> Result<T> {
    sleep_until(started + FLOOR).await;
    result
}

async fn start(State(s): State<AppState>, ApiJson(d): ApiJson<Email>) -> Result<Json<Value>> {
    let started = Instant::now();
    let result = async {
        let email = normalized(&d.email)?;
        crate::security::rate(
            &s,
            &format!("login-start:{}", crate::security::email_key(&email)),
            20,
        )
        .await?;
        let salt = match account(&s, &email).await? {
            Some(a) => a
                .bundle
                .as_ref()
                .map(|b| crate::security::password_salt(b).clone()),
            None => None,
        }
        .unwrap_or_else(|| json!(decoy_salt(&email)));
        let kdf: Value = serde_json::from_str(KDF).expect("static KDF");
        Ok(Json(json!({"salt":salt,"kdf":kdf})))
    }
    .await;
    floored(started, result).await
}

async fn password(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Password>,
) -> Result<Json<Value>> {
    let started = Instant::now();
    let result = password_step(&s, &h, &d).await;
    floored(started, result).await.map(Json)
}

async fn password_step(s: &AppState, h: &HeaderMap, d: &Password) -> Result<Value> {
    let email = normalized(&d.email)?;
    let proof = verifier(&d.proof)?;
    let limit = throttle(&email);
    key_release::check(s, &limit).await?;
    let account = account(s, &email).await?;
    let stored: Option<Vec<u8>> = match &account {
        Some(a) => {
            sqlx::query_scalar("SELECT password_verifier FROM accounts WHERE id=$1")
                .bind(&a.id)
                .fetch_one(&s.pool)
                .await?
        }
        None => None,
    };
    // Same comparison work whether or not the address has an account.
    let expected = stored.clone().unwrap_or_else(|| vec![0; 32]);
    let matches = bool::from(proof.ct_eq(&expected));
    let Some(a) = account else {
        key_release::fail(s, &limit).await?;
        return Err(invalid());
    };
    if stored.is_none() || !matches {
        key_release::fail(s, &limit).await?;
        return Err(invalid());
    }
    key_release::succeed(s, &limit).await?;
    let method: String = sqlx::query_scalar("SELECT second_factor FROM accounts WHERE id=$1")
        .bind(&a.id)
        .fetch_one(&s.pool)
        .await?;
    let method = match method.as_str() {
        "authenticator" => {
            let mut conn = s.pool.acquire().await?;
            if crate::authenticator::enrolled(&mut conn, &a.id).await? {
                "authenticator"
            } else {
                "email"
            }
        }
        "off" => "off",
        _ => "email",
    };
    if method == "off" {
        return release(s, h, &a, "password").await;
    }
    let ticket = random_token();
    let verification_id = if method == "email" {
        Some(crate::api::issue_email_code(s, &email, EmailPurpose::Login).await?)
    } else {
        None
    };
    insert_ticket(s, &a, method, &ticket, verification_id, false).await?;
    let step = if method == "email" {
        "email_code"
    } else {
        "authenticator"
    };
    Ok(json!({"step":step,"ticket":ticket}))
}

async fn insert_ticket(
    s: &AppState,
    a: &Account,
    method: &str,
    ticket: &str,
    verification_id: Option<String>,
    migration: bool,
) -> Result<()> {
    sqlx::query("DELETE FROM login_tickets WHERE account_id=$1 AND expires_at<now()")
        .bind(&a.id)
        .execute(&s.pool)
        .await?;
    sqlx::query(
        "INSERT INTO login_tickets(id_hash,account_id,method,verification_id,migration,expires_at)
         VALUES($1,$2,$3,$4,$5,now()+interval '10 minutes')",
    )
    .bind(hash(ticket.as_bytes()))
    .bind(&a.id)
    .bind(method)
    .bind(verification_id)
    .bind(migration)
    .execute(&s.pool)
    .await?;
    Ok(())
}

/// Accounts created before password proofs use their existing factor once. An address or
/// factor that cannot migrate gets the same random ticket and response as one that can.
async fn start_migration(
    State(s): State<AppState>,
    ApiJson(d): ApiJson<Migration>,
) -> Result<Json<Value>> {
    let started = Instant::now();
    let result = async {
        let email = normalized(&d.email)?;
        if !matches!(d.method.as_str(), "email" | "authenticator") {
            return Err(ApiError::invalid("invalid_request"));
        }
        crate::security::rate_strict(
            &s,
            &format!("login-migration:{}", crate::security::email_key(&email)),
            5,
        )
        .await?;
        let ticket = random_token();
        let a = account(&s, &email).await?;
        let eligible: Option<bool> = sqlx::query_scalar(
            "SELECT password_verifier IS NULL
                AND (second_factor = 'authenticator') = ($2 = 'authenticator')
             FROM accounts WHERE id=$1",
        )
        .bind(a.as_ref().map(|a| a.id.as_str()))
        .bind(&d.method)
        .fetch_optional(&s.pool)
        .await?;
        let account = a.filter(|_| eligible == Some(true));
        let verification = if d.method == "email" {
            // Reserve a code for every address so shared email rate limits also match.
            Some(
                crate::api::reserve_email_code(
                    &s,
                    &email,
                    EmailPurpose::LegacyLogin,
                    account.is_some(),
                )
                .await?,
            )
        } else {
            None
        };
        if let Some(a) = account {
            insert_ticket(&s, &a, &d.method, &ticket, verification, true).await?;
        }
        Ok(Json(json!({"ticket":ticket})))
    }
    .await;
    sleep_until(started + EMAIL_FLOOR).await;
    result
}

async fn finish_migration(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Factor>,
) -> Result<Json<Value>> {
    let started = Instant::now();
    let result = verify_factor(&s, &h, d, true)
        .await
        .map_err(|_| ApiError::new(403, "invalid_migration_code"));
    floored(started, result).await
}

/// Hand the key material and a login challenge to the device, record and announce it.
async fn release(s: &AppState, h: &HeaderMap, a: &Account, method: &str) -> Result<Value> {
    let mut tx = s.pool.begin().await?;
    let challenge = key_release::login_challenge(&mut tx, a, Some(method)).await?;
    key_release::audit(&mut tx, &a.id, method, "released", h).await?;
    let has_verifier: bool =
        sqlx::query_scalar("SELECT password_verifier IS NOT NULL FROM accounts WHERE id=$1")
            .bind(&a.id)
            .fetch_one(&mut *tx)
            .await?;
    tx.commit().await?;
    crate::account_security::alert(
        s,
        &a.id,
        crate::account_security::Alert::KeyRelease,
        &crate::account_security::platform(h),
        Some(method),
    )
    .await;
    Ok(
        json!({"step":"done","challenge":challenge,"bundle":a.bundle,"revision":a.revision,
        "account":public(a),"password_verifier":has_verifier}),
    )
}

async fn ticket(
    s: &AppState,
    ticket: &str,
    migration: bool,
) -> Result<(Account, String, Option<String>)> {
    if ticket.len() > 64 {
        return Err(ApiError::invalid("invalid_request"));
    }
    let row: Option<(String, String, Option<String>, i32)> = sqlx::query_as(
        "SELECT account_id,method,verification_id,attempts FROM login_tickets
         WHERE id_hash=$1 AND migration=$2 AND expires_at>now()",
    )
    .bind(hash(ticket.as_bytes()))
    .bind(migration)
    .fetch_optional(&s.pool)
    .await?;
    let Some((account_id, method, verification, attempts)) = row else {
        return Err(ApiError::new(403, "login_expired"));
    };
    if attempts >= 5 {
        return Err(ApiError::new(403, "login_expired"));
    }
    let a = sqlx::query_as::<_, Account>("SELECT * FROM accounts WHERE id=$1")
        .bind(account_id)
        .fetch_one(&s.pool)
        .await?;
    Ok((a, method, verification))
}

async fn second_factor(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Factor>,
) -> Result<Json<Value>> {
    verify_factor(&s, &h, d, false).await
}

async fn verify_factor(
    s: &AppState,
    h: &HeaderMap,
    d: Factor,
    migration: bool,
) -> Result<Json<Value>> {
    let (a, method, verification) = ticket(s, &d.ticket, migration).await?;
    let limit = if migration {
        let eligible: bool = sqlx::query_scalar(
            "SELECT password_verifier IS NULL
                AND (second_factor = 'authenticator') = ($2 = 'authenticator')
             FROM accounts WHERE id=$1",
        )
        .bind(&a.id)
        .bind(&method)
        .fetch_one(&s.pool)
        .await?;
        if !eligible {
            return Err(ApiError::new(403, "invalid_migration_code"));
        }
        format!("migration-factor:{}", a.id)
    } else {
        format!("second-factor:{}", a.id)
    };
    key_release::check(s, &limit).await?;
    sqlx::query("UPDATE login_tickets SET attempts=attempts+1 WHERE id_hash=$1")
        .bind(hash(d.ticket.as_bytes()))
        .execute(&s.pool)
        .await?;
    let email = a.email.clone().ok_or_else(ApiError::unavailable)?;
    let ok = match method.as_str() {
        "email" => {
            let id = verification.unwrap_or_default();
            let code = d.code.trim();
            let verified = if migration {
                key_release::verify_code_with_limit(
                    s,
                    &id,
                    &email,
                    code,
                    &[EmailPurpose::LegacyLogin],
                    &format!("migration-code:{}", a.id),
                )
                .await
            } else {
                key_release::verify_code(s, &id, &email, code, &[EmailPurpose::Login]).await
            };
            match verified {
                Ok(_) => {
                    key_release::consume(&mut *s.pool.acquire().await?, &id).await?;
                    true
                }
                Err(e) if e.status.as_u16() == 429 => return Err(e),
                Err(_) => false,
            }
        }
        _ => crate::authenticator::verify(s, &a.id, d.code.trim())
            .await
            .is_ok(),
    };
    let audited = if method == "email" {
        "email_code"
    } else {
        "authenticator"
    };
    if !ok {
        key_release::audit(&mut *s.pool.acquire().await?, &a.id, audited, "denied", h).await?;
        key_release::fail(s, &limit).await?;
        return Err(ApiError::new(
            403,
            if method == "email" {
                "invalid_verification"
            } else {
                "invalid_authenticator_code"
            },
        ));
    }
    key_release::succeed(s, &limit).await?;
    sqlx::query("DELETE FROM login_tickets WHERE id_hash=$1")
        .bind(hash(d.ticket.as_bytes()))
        .execute(&s.pool)
        .await?;
    Ok(Json(release(s, h, &a, audited).await?))
}

/// A new email code for a login that is waiting for one (same limits as every email code).
async fn resend(State(s): State<AppState>, ApiJson(d): ApiJson<Ticket>) -> Result<Json<Value>> {
    let (a, method, _) = ticket(&s, &d.ticket, false).await?;
    if method != "email" {
        return Err(ApiError::invalid("invalid_request"));
    }
    let email = a.email.clone().ok_or_else(ApiError::unavailable)?;
    let id = crate::api::issue_email_code(&s, &email, EmailPurpose::Login).await?;
    sqlx::query("UPDATE login_tickets SET verification_id=$2 WHERE id_hash=$1")
        .bind(hash(d.ticket.as_bytes()))
        .bind(id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"sent":true})))
}

async fn state_of(s: &AppState, a: &Account) -> Result<Value> {
    let (method, verifier, passkeys): (String, bool, i64) = sqlx::query_as(
        "SELECT second_factor, password_verifier IS NOT NULL,
                (SELECT count(*) FROM passkeys WHERE account_id=$1 AND verified AND wrapper IS NOT NULL)
         FROM accounts WHERE id=$1",
    )
    .bind(&a.id)
    .fetch_one(&s.pool)
    .await?;
    let mut conn = s.pool.acquire().await?;
    let enrolled = crate::authenticator::enrolled(&mut conn, &a.id).await?;
    // For the "protect your account" card: something to lose (a connection) or a week old.
    let connected: bool =
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM connections WHERE owner_id=$1)")
            .bind(&a.id)
            .fetch_one(&mut *conn)
            .await?;
    Ok(
        json!({"method":method,"authenticator_enrolled":enrolled,"password_verifier":verifier,
        "created_at":a.created_at,"has_connections":connected,"passkeys":passkeys}),
    )
}

async fn status(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    Ok(Json(state_of(&s, &a).await?))
}

/// Choose the second step for password logins on a new device. Turning it off needs a recent
/// re-authentication (passkey, email code or authenticator) and a password verifier, so only
/// the right password gets in; turning it on or switching between email and authenticator
/// is always allowed.
async fn set(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<SetFactor>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    if !METHODS.contains(&d.method.as_str()) {
        return Err(ApiError::invalid("invalid_method"));
    }
    let before = state_of(&s, &a).await?;
    if d.method == "authenticator" && before["authenticator_enrolled"] != true {
        return Err(ApiError::new(409, "authenticator_not_enrolled"));
    }
    if d.method == "off" {
        crate::account_security::require_recent(&s, &h).await?;
        if let Some(proof) = &d.password_proof {
            sqlx::query("UPDATE accounts SET password_verifier=$2 WHERE id=$1")
                .bind(&a.id)
                .bind(verifier(proof)?)
                .execute(&s.pool)
                .await?;
        } else if before["password_verifier"] != true {
            return Err(ApiError::new(409, "password_required"));
        }
    }
    sqlx::query("UPDATE accounts SET second_factor=$2 WHERE id=$1")
        .bind(&a.id)
        .bind(&d.method)
        .execute(&s.pool)
        .await?;
    if before["method"] != json!(d.method) {
        let alert = if d.method == "off" {
            crate::account_security::Alert::SecondFactorOff
        } else {
            crate::account_security::Alert::SecondFactorChanged
        };
        let platform = crate::account_security::platform(&h);
        crate::account_security::alert(&s, &a.id, alert, &platform, None).await;
    }
    Ok(Json(state_of(&s, &a).await?))
}

/// An account from before login proofs gets its verifier after a password login on a device
/// that unlocked the wrapper with the password. Only fills an empty verifier.
async fn backfill(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Proof>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let done = sqlx::query(
        "UPDATE accounts SET password_verifier=$2 WHERE id=$1 AND password_verifier IS NULL",
    )
    .bind(&a.id)
    .bind(verifier(&d.proof)?)
    .execute(&s.pool)
    .await?;
    Ok(Json(json!({"stored":done.rows_affected() == 1})))
}

/// A code for a recovery-key login. Reserve the same row for every address and
/// deliver only when the address belongs to an account.
async fn recovery_code(
    State(s): State<AppState>,
    ip: crate::limits::ClientIp,
    ApiJson(d): ApiJson<Email>,
) -> Result<Json<Value>> {
    let started = Instant::now();
    let result = async {
        let email = normalized(&d.email)?;
        crate::security::rate_strict(
            &s,
            &format!("recovery:{}", crate::security::email_key(&email)),
            5,
        )
        .await?;
        crate::security::rate_strict(&s, &format!("recovery-ip:{}", ip.key()), 20).await?;
        let eligible: bool =
            sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE email=$1)")
                .bind(&email)
                .fetch_one(&s.pool)
                .await?;
        let id =
            crate::api::reserve_email_code(&s, &email, EmailPurpose::Recovery, eligible).await?;
        Ok(Json(json!({"verification_id":id})))
    }
    .await;
    sleep_until(started + EMAIL_FLOOR).await;
    result
}

/// Covers sending an email, so the recovery code request takes the same time either way.
const EMAIL_FLOOR: Duration = Duration::from_millis(2500);
