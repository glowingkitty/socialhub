//! Password replacement with an email code and a saved backup code.
//! The backup code is verified independently of the master key. The client also
//! proves it decrypted the existing vault by signing the replacement.
use crate::{
    account_security::{self, Alert, Login},
    api::ApiJson,
    error::{ApiError, Result},
    key_release::{self, EmailPurpose},
    limits::ClientIp,
    security::{self, binary, envelope, hash, validate_bundle, verify},
    state::{public, Account, AppState},
};
use axum::{
    extract::State,
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sqlx::{PgConnection, Row};
use subtle::ConstantTimeEq;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/me/security/backup-codes", get(count).put(replace))
        .route("/auth/recovery/backup", post(start_backup))
        .route("/auth/recovery/passkey/options", post(passkey_options))
        .route("/auth/recovery/passkey/finish", post(passkey_finish))
        .route(
            "/me/security/recover-authenticator",
            post(start_authenticator),
        )
        .route("/auth/recovery/complete", post(complete))
}

const BATCH_SIZE: usize = 5;
const RESET_PURPOSE: &str = "password-reset";

fn denied() -> ApiError {
    ApiError::new(403, "invalid_backup_code")
}

fn backup_id(id: &str) -> bool {
    id.len() == 32 && id.bytes().all(|c| c.is_ascii_hexdigit())
}

async fn count(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let count: i64 =
        sqlx::query_scalar("SELECT count(*) FROM account_backup_codes WHERE account_id=$1")
            .bind(a.id)
            .fetch_one(&s.pool)
            .await?;
    Ok(Json(json!({"count":count})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct BackupCode {
    id: String,
    verifier: String,
    wrapper: Value,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct BackupBatch {
    codes: Vec<BackupCode>,
}

fn valid_batch(codes: &[BackupCode]) -> Result<()> {
    if codes.len() != BATCH_SIZE {
        return Err(ApiError::invalid("invalid_backup_batch"));
    }
    for (index, code) in codes.iter().enumerate() {
        if !backup_id(&code.id) || codes[..index].iter().any(|other| other.id == code.id) {
            return Err(ApiError::invalid("invalid_backup_batch"));
        }
        binary(&json!(code.verifier), Some(32))?;
        if code.wrapper["v"] != 1 || code.wrapper["kind"] != "recovery" {
            return Err(ApiError::invalid("invalid_backup_batch"));
        }
        envelope(&code.wrapper["envelope"], false)?;
        if binary(&code.wrapper["envelope"]["ciphertext"], None)?.len() != 48 {
            return Err(ApiError::invalid("invalid_backup_batch"));
        }
    }
    Ok(())
}

async fn replace(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(batch): ApiJson<BackupBatch>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    account_security::require_recent(&s, &h).await?;
    valid_batch(&batch.codes)?;
    let mut tx = s.pool.begin().await?;
    lock_account(&mut tx, &a.id).await?;
    sqlx::query("DELETE FROM account_backup_codes WHERE account_id=$1")
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    for code in batch.codes {
        sqlx::query("INSERT INTO account_backup_codes (account_id,id,verifier,wrapper) VALUES ($1,$2,$3,$4)")
            .bind(&a.id).bind(code.id).bind(hash(code.verifier.as_bytes())).bind(code.wrapper)
            .execute(&mut *tx).await?;
    }
    tx.commit().await?;
    account_security::alert(
        &s,
        &a.id,
        Alert::BackupCodesChanged,
        &account_security::platform(&h),
        None,
    )
    .await;
    Ok(Json(json!({"count":BATCH_SIZE})))
}

async fn lock_account(conn: &mut PgConnection, id: &str) -> Result<Account> {
    Ok(
        sqlx::query_as("SELECT * FROM accounts WHERE id=$1 FOR UPDATE")
            .bind(id)
            .fetch_one(conn)
            .await?,
    )
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct StartBackup {
    email: String,
    verification_id: String,
    code: String,
    backup_id: String,
    proof: String,
}

async fn start_backup(
    State(s): State<AppState>,
    ip: ClientIp,
    ApiJson(d): ApiJson<StartBackup>,
) -> Result<Json<Value>> {
    let email = d.email.trim().to_lowercase();
    security::rate_strict(&s, &format!("reset-ip:{}", ip.key()), 20).await?;
    if !backup_id(&d.backup_id)
        || binary(&json!(d.proof), Some(32)).is_err()
        || !(3..=254).contains(&email.len())
    {
        return Err(denied());
    }
    key_release::verify_code(
        &s,
        &d.verification_id,
        &email,
        &d.code,
        &[EmailPurpose::Recovery],
    )
    .await?;
    let mut tx = s.pool.begin().await?;
    let account: Account = sqlx::query_as("SELECT * FROM accounts WHERE email=$1 FOR UPDATE")
        .bind(&email)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(denied)?;
    let backup: Option<(String, Value)> = sqlx::query_as(
        "SELECT verifier, wrapper FROM account_backup_codes WHERE account_id=$1 AND id=$2",
    )
    .bind(&account.id)
    .bind(&d.backup_id)
    .fetch_optional(&mut *tx)
    .await?;
    let verifier = hash(d.proof.as_bytes());
    let Some((_, wrapper)) =
        backup.filter(|(stored, _)| bool::from(stored.as_bytes().ct_eq(verifier.as_bytes())))
    else {
        return Err(denied());
    };
    key_release::consume(&mut tx, &d.verification_id).await?;
    let material = grant(
        &mut tx,
        &account,
        wrapper,
        RecoveryProof::Backup {
            id: d.backup_id,
            verifier,
        },
    )
    .await?;
    tx.commit().await?;
    key_release::succeed(&s, &key_release::email_key(&email)).await?;
    Ok(Json(material))
}

#[derive(Deserialize, Serialize)]
#[serde(tag = "method", rename_all = "snake_case")]
enum RecoveryProof {
    Backup { id: String, verifier: String },
    Passkey { id: String },
    Authenticator,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct EmailProof {
    email: String,
    verification_id: String,
    code: String,
}

async fn passkey_options(
    State(s): State<AppState>,
    ip: ClientIp,
    ApiJson(d): ApiJson<EmailProof>,
) -> Result<Json<Value>> {
    let email = d.email.trim().to_lowercase();
    security::rate_strict(&s, &format!("reset-ip:{}", ip.key()), 20).await?;
    if !(3..=254).contains(&email.len()) {
        return Err(ApiError::invalid("invalid_request"));
    }
    key_release::verify_code(
        &s,
        &d.verification_id,
        &email,
        &d.code,
        &[EmailPurpose::Recovery],
    )
    .await?;
    let a: Account = sqlx::query_as("SELECT * FROM accounts WHERE email=$1")
        .bind(&email)
        .fetch_optional(&s.pool)
        .await?
        .ok_or_else(|| ApiError::new(403, "invalid_verification"))?;
    let options = crate::passkeys::reset_options(&s, &a).await?;
    key_release::consume(&mut *s.pool.acquire().await?, &d.verification_id).await?;
    key_release::succeed(&s, &key_release::email_key(&email)).await?;
    Ok(Json(options))
}

async fn passkey_finish(
    State(s): State<AppState>,
    ip: ClientIp,
    ApiJson(body): ApiJson<Value>,
) -> Result<Json<Value>> {
    security::rate_strict(&s, &format!("reset-ip:{}", ip.key()), 20).await?;
    let mut tx = s.pool.begin().await?;
    let (account, id, wrapper) =
        crate::passkeys::reset_assertion(&mut tx, &body, &s.settings).await?;
    let material = grant(&mut tx, &account, wrapper, RecoveryProof::Passkey { id }).await?;
    tx.commit().await?;
    Ok(Json(material))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct AuthenticatorReset {
    verification_id: String,
    code: String,
    authenticator_code: String,
}

/// A device that already holds the account master (including one recently linked
/// through live device pairing) can use email and TOTP to replace the wrapper.
async fn start_authenticator(
    State(s): State<AppState>,
    h: HeaderMap,
    ip: ClientIp,
    ApiJson(d): ApiJson<AuthenticatorReset>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let email = a.email.as_deref().ok_or_else(ApiError::unavailable)?;
    security::rate_strict(&s, &format!("reset-ip:{}", ip.key()), 20).await?;
    let throttle = format!("reset-authenticator:{}", a.id);
    key_release::check(&s, &throttle).await?;
    key_release::verify_code(
        &s,
        &d.verification_id,
        email,
        &d.code,
        &[EmailPurpose::Recovery],
    )
    .await?;
    let mut tx = s.pool.begin().await?;
    let a = lock_account(&mut tx, &a.id).await?;
    if !crate::authenticator::use_totp(&s, &mut tx, &a.id, &d.authenticator_code).await? {
        drop(tx);
        key_release::fail(&s, &throttle).await?;
        return Err(ApiError::new(403, "invalid_authenticator_code"));
    }
    key_release::consume(&mut tx, &d.verification_id).await?;
    let material = grant(&mut tx, &a, Value::Null, RecoveryProof::Authenticator).await?;
    tx.commit().await?;
    key_release::succeed(&s, &throttle).await?;
    key_release::succeed(&s, &key_release::email_key(email)).await?;
    Ok(Json(material))
}

/// A reset grant cannot be exchanged for a normal session. Completion consumes it
/// together with any single-use backup code and the password replacement.
async fn grant(
    conn: &mut PgConnection,
    account: &Account,
    wrapper: Value,
    proof: RecoveryProof,
) -> Result<Value> {
    let bundle = account.bundle.as_ref().ok_or_else(denied)?;
    let challenge = security::uid();
    let payload = json!({
        "purpose": RESET_PURPOSE, "proof": proof, "revision": account.revision,
    });
    sqlx::query("INSERT INTO challenges(id,account_id,payload,expires_at,used) VALUES($1,$2,$3,now()+interval '5 minutes',false)")
        .bind(&challenge).bind(&account.id).bind(payload).execute(conn).await?;
    let mut filtered = key_release::public_bundle(bundle);
    filtered["encrypted_vault"] = bundle["encrypted_vault"].clone();
    Ok(
        json!({"challenge_id":challenge,"bundle":filtered,"wrapper":wrapper,
        "password_wrap":!security::password_wrap_retired(bundle)}),
    )
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Complete {
    challenge_id: String,
    wrapper: Value,
    password_verifier: String,
    signature: String,
}

fn reset_proof(payload: &Value, revision: i64) -> Result<RecoveryProof> {
    let invalid = || ApiError::new(403, "invalid_reset_challenge");
    if payload["purpose"] != RESET_PURPOSE || payload["revision"] != revision {
        return Err(invalid());
    }
    serde_json::from_value(payload["proof"].clone()).map_err(|_| invalid())
}

async fn complete(
    State(s): State<AppState>,
    h: HeaderMap,
    ip: ClientIp,
    ApiJson(d): ApiJson<Complete>,
) -> Result<Json<Value>> {
    security::rate_strict(&s, &format!("reset-ip:{}", ip.key()), 20).await?;
    let invalid = || ApiError::new(403, "invalid_reset_challenge");
    let mut tx = s.pool.begin().await?;
    let row = sqlx::query("SELECT account_id,payload FROM challenges WHERE id=$1 AND NOT used AND expires_at>now() FOR UPDATE")
        .bind(&d.challenge_id).fetch_optional(&mut *tx).await?.ok_or_else(invalid)?;
    let payload: Value = row.get("payload");
    if payload["purpose"] != RESET_PURPOSE {
        return Err(invalid());
    }
    let account = lock_account(&mut tx, row.get::<&str, _>("account_id")).await?;
    let factor = reset_proof(&payload, account.revision.into())?;
    let proof = json!({"purpose":RESET_PURPOSE,"challenge_id":d.challenge_id,"account_id":account.id,
        "wrapper":d.wrapper,"password_verifier":d.password_verifier});
    verify(&account.auth_public_key, &proof, &d.signature)?;
    let mut bundle = account.bundle.clone().ok_or_else(invalid)?;
    // Without a password wrap (PA-14) the new password gets only its login record.
    let field = if security::password_wrap_retired(&bundle) {
        "password_login"
    } else {
        "master_wrapper"
    };
    bundle[field] = d.wrapper;
    if !bundle[field].is_object() {
        return Err(ApiError::invalid("invalid_wrapper"));
    }
    validate_bundle(&bundle, Some(&account.id))?;
    let verifier = crate::login::verifier(&d.password_verifier)?;
    let (session_method, alert) = match factor {
        RecoveryProof::Backup { id, verifier } => {
            let used = sqlx::query(
                "DELETE FROM account_backup_codes WHERE account_id=$1 AND id=$2 AND verifier=$3",
            )
            .bind(&account.id)
            .bind(id)
            .bind(verifier)
            .execute(&mut *tx)
            .await?;
            if used.rows_affected() != 1 {
                return Err(invalid());
            }
            ("backup_code", Alert::BackupCodeUsed)
        }
        RecoveryProof::Passkey { id } => {
            let still_present: bool = sqlx::query_scalar(
                "SELECT EXISTS(SELECT 1 FROM passkeys WHERE account_id=$1 AND id=$2 AND verified AND wrapper IS NOT NULL)",
            ).bind(&account.id).bind(id).fetch_one(&mut *tx).await?;
            if !still_present {
                return Err(invalid());
            }
            ("passkey", Alert::PasswordChanged)
        }
        RecoveryProof::Authenticator => {
            if !crate::authenticator::enrolled(&mut tx, &account.id).await? {
                return Err(invalid());
            }
            ("authenticator", Alert::PasswordChanged)
        }
    };
    sqlx::query("UPDATE challenges SET used=true WHERE id=$1")
        .bind(&d.challenge_id)
        .execute(&mut *tx)
        .await?;
    sqlx::query(
        "UPDATE accounts SET bundle=$2, password_verifier=$3, revision=revision+1 WHERE id=$1",
    )
    .bind(&account.id)
    .bind(&bundle)
    .bind(verifier)
    .execute(&mut *tx)
    .await?;
    let issued =
        account_security::issue(&mut tx, &account.id, &h, Login::Strong(session_method)).await?;
    tx.commit().await?;
    account_security::alert(
        &s,
        &account.id,
        alert,
        &account_security::platform(&h),
        None,
    )
    .await;
    account_security::issued(&s, &account.id, &issued).await;
    Ok(Json(
        json!({"token":issued.token,"account":public(&account),"revision":account.revision + 1,"bundle":bundle}),
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_verified_recovery_factor_can_be_recorded_in_a_grant() {
        let checked = |proof| {
            reset_proof(
                &json!({"purpose":RESET_PURPOSE,"revision":3,"proof":proof}),
                3,
            )
        };
        assert!(checked(json!({"method":"email"})).is_err());
        assert!(checked(json!({"method":"backup","id":"missing-verifier"})).is_err());
        assert!(checked(json!({"method":"totp"})).is_err());
        assert!(matches!(
            checked(json!({"method":"passkey","id":"credential"})),
            Ok(RecoveryProof::Passkey { .. })
        ));
        assert!(matches!(
            checked(json!({"method":"authenticator"})),
            Ok(RecoveryProof::Authenticator)
        ));

        let grant = |purpose, revision| json!({"purpose":purpose,"revision":revision,"proof":{"method":"passkey","id":"credential"}});
        assert!(reset_proof(&grant("login", 3), 3).is_err());
        assert!(reset_proof(&grant(RESET_PURPOSE, 2), 3).is_err());
    }
}
