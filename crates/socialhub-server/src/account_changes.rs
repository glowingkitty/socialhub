//! Changing the username and the email address (docs/specs/account-changes.md).
//!
//! Nothing is encrypted or addressed by either: an account is its random id and its keys, so
//! contacts, groups, links, codes and passkeys keep working.
use crate::{
    account_security::{self, Alert},
    api::ApiJson,
    error::{ApiError, Result},
    key_release::{self, EmailPurpose},
    limits::{self, Subject, Window},
    security::{self, email_key},
    state::{public, Account, AppState},
};
use axum::{
    extract::State,
    http::HeaderMap,
    routing::{post, put},
    Json, Router,
};
use chrono::{DateTime, Duration, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::PgConnection;

/// A username can be changed once in this many days.
pub const USERNAME_EVERY_DAYS: i64 = 30;
/// Nobody else can take a username this many days after someone gave it up.
pub const USERNAME_HELD_DAYS: i64 = 90;
/// A device that knows only a former address can renew for this long after its last renewal
/// (idle devices are forgotten after the same time).
pub const FORMER_EMAIL_DAYS: i64 = 90;
/// Codes sent to new addresses, per account: this must not become a way to send strangers mail.
const CODE_WINDOW: Window = Window::new(Some(3), Some(10), None);

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/me/username", put(change_username))
        .route("/me/email/code", post(email_code))
        .route("/me/email", put(change_email))
}

/// Suspended accounts keep their name and address, so a suspension stays tied to them.
async fn not_suspended(c: &mut PgConnection, id: &str) -> Result<()> {
    let suspended: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM account_restrictions WHERE account_id=$1 AND suspended_until>now())",
    )
    .bind(id)
    .fetch_one(c)
    .await?;
    if suspended {
        return Err(ApiError::new(403, "account_suspended"));
    }
    Ok(())
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Username {
    username: String,
}

async fn change_username(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Username>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    if !crate::api::valid_username(&d.username) {
        return Err(ApiError::invalid("invalid_username"));
    }
    let mut tx = s.pool.begin().await?;
    // Connections cache peers by revision: bump the rows that show this account. Same lock
    // order as the other writers of these rows (owner rows by id).
    sqlx::query("SELECT id FROM accounts WHERE id=$1 OR id IN (SELECT owner_id FROM connections WHERE peer_id=$1) ORDER BY id FOR UPDATE")
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    not_suspended(&mut tx, &a.id).await?;
    let (old, changed): (Option<String>, Option<DateTime<Utc>>) =
        sqlx::query_as("SELECT username, username_changed_at FROM accounts WHERE id=$1")
            .bind(&a.id)
            .fetch_one(&mut *tx)
            .await?;
    let old = old.ok_or_else(ApiError::unavailable)?;
    if old == d.username {
        return Ok(Json(
            json!({"account": public(&a), "next_change_at": changed.map(next_change)}),
        ));
    }
    if let Some(next) = changed.map(next_change).filter(|next| *next > Utc::now()) {
        return Err(ApiError::new(
            429,
            format!(
                "username_changed_recently_retry_in_{}s",
                (next - Utc::now()).num_seconds().max(1)
            ),
        ));
    }
    if taken(&mut tx, std::slice::from_ref(&d.username), Some(&a.id))
        .await?
        .contains(&d.username)
    {
        return Err(ApiError::new(409, "username_taken"));
    }
    sqlx::query("DELETE FROM username_holds WHERE username=$1")
        .bind(&d.username)
        .execute(&mut *tx)
        .await?;
    sqlx::query(&format!(
        "INSERT INTO username_holds(username,account_id,held_until) VALUES($1,$2,now()+interval '{USERNAME_HELD_DAYS} days')
         ON CONFLICT (username) DO UPDATE SET account_id=excluded.account_id, held_until=excluded.held_until"
    ))
    .bind(&old)
    .bind(&a.id)
    .execute(&mut *tx)
    .await?;
    let updated = sqlx::query_as::<_, Account>(
        "UPDATE accounts SET username=$2, username_changed_at=now() WHERE id=$1 RETURNING *",
    )
    .bind(&a.id)
    .bind(&d.username)
    .fetch_one(&mut *tx)
    .await
    .map_err(|e| unique(e, "username_taken"))?;
    sqlx::query("UPDATE connections SET revision=revision WHERE peer_id=$1")
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(
        json!({"account": public(&updated), "next_change_at": next_change(Utc::now())}),
    ))
}

fn next_change(changed: DateTime<Utc>) -> DateTime<Utc> {
    changed + Duration::days(USERNAME_EVERY_DAYS)
}

fn unique(e: sqlx::Error, code: &str) -> ApiError {
    match &e {
        sqlx::Error::Database(d) if d.is_unique_violation() => ApiError::new(409, code),
        _ => e.into(),
    }
}

/// Which of `names` can't be taken: used by an account, or given up recently by someone other
/// than `own`. One statement, so a change that commits in between shows either way.
pub(crate) async fn taken(
    c: &mut PgConnection,
    names: &[String],
    own: Option<&str>,
) -> Result<Vec<String>> {
    Ok(sqlx::query_scalar(
        "SELECT username FROM accounts WHERE username=ANY($1)
         UNION SELECT username FROM username_holds
          WHERE username=ANY($1) AND held_until>now() AND account_id IS DISTINCT FROM $2",
    )
    .bind(names)
    .bind(own)
    .fetch_all(c)
    .await?)
}

fn normalized(email: &str) -> Result<String> {
    crate::signup_access::normalize_email(email).map_err(|_| ApiError::invalid("invalid_email"))
}

/// The rules of a signup for the new address (preview access, suspended addresses).
async fn allowed(s: &AppState, a: &Account, email: &str) -> Result<()> {
    if a.email.as_deref() == Some(email) {
        return Err(ApiError::invalid("same_email"));
    }
    let mut c = s.pool.acquire().await?;
    not_suspended(&mut c, &a.id).await?;
    crate::signup_access::require(s, email).await?;
    if crate::privacy::held(&mut c, email).await? {
        return Err(ApiError::new(403, "account_suspended"));
    }
    Ok(())
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct NewEmail {
    email: String,
}

/// After a fresh login check (`/me/security/reauth`): a code to the new address. An address
/// that already has an account gets the "you already have an account" email instead and the
/// answer is the same, as at signup.
async fn email_code(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<NewEmail>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    account_security::require_recent(&s, &h).await?;
    let email = normalized(&d.email)?;
    limits::check(
        &s,
        &[Subject {
            scope: "email-change",
            who: &a.id,
            window: &CODE_WINDOW,
        }],
        "email_change_rate_limited",
    )
    .await?;
    allowed(&s, &a, &email).await?;
    let used: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE email=$1)")
        .bind(&email)
        .fetch_one(&s.pool)
        .await?;
    let id = if used {
        security::rate_strict(&s, &email_key(&email), 5).await?;
        let id = security::uid();
        let lang = crate::i18n::email_language(&s, &email, None).await;
        crate::email::deliver(
            &s,
            &email,
            &crate::email::existing_account(lang, &s.settings),
            &id,
            json!({"existing":true}),
        )
        .await?;
        id
    } else {
        crate::api::issue_email_code_in(&s, &email, EmailPurpose::EmailChange, crate::i18n::of(&a))
            .await?
    };
    Ok(Json(json!({"verification_id": id})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct EmailChange {
    email: String,
    verification_id: String,
    code: String,
}

async fn change_email(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<EmailChange>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    account_security::require_recent(&s, &h).await?;
    let email = normalized(&d.email)?;
    allowed(&s, &a, &email).await?;
    key_release::verify_code(
        &s,
        &d.verification_id,
        &email,
        &d.code,
        &[EmailPurpose::EmailChange],
    )
    .await?;
    let mut tx = s.pool.begin().await?;
    let old: Option<String> =
        sqlx::query_scalar("SELECT email FROM accounts WHERE id=$1 FOR UPDATE")
            .bind(&a.id)
            .fetch_one(&mut *tx)
            .await?;
    let old = old.ok_or_else(ApiError::unavailable)?;
    // Another change finished after this request was checked: start again.
    if a.email.as_deref() != Some(old.as_str()) {
        return Err(ApiError::new(409, "email_changed"));
    }
    key_release::consume(&mut tx, &d.verification_id).await?;
    sqlx::query("UPDATE accounts SET email=$2 WHERE id=$1")
        .bind(&a.id)
        .bind(&email)
        .execute(&mut *tx)
        .await
        .map_err(|e| unique(e, "account_conflict"))?;
    // Codes already sent to the old address stop working.
    sqlx::query("DELETE FROM email_verifications WHERE email=$1")
        .bind(&old)
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM signup_allowed WHERE email_key=$1 AND NOT $2")
        .bind(email_key(&old))
        .bind(crate::test_accounts::is_permanent(&old))
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM former_emails WHERE account_id=$1 AND email_key=$2")
        .bind(&a.id)
        .bind(email_key(&email))
        .execute(&mut *tx)
        .await?;
    sqlx::query("INSERT INTO former_emails(account_id,email_key) VALUES($1,$2) ON CONFLICT (account_id,email_key) DO UPDATE SET last_used_at=now()")
        .bind(&a.id)
        .bind(email_key(&old))
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    key_release::succeed(&s, &key_release::email_key(&email)).await?;
    // The note goes to the old address: whoever owns it must learn about a change they
    // didn't make.
    let platform = account_security::platform(&h);
    account_security::alert_to(&s, &a.id, Alert::EmailChanged, &platform, &old).await;
    Ok(Json(json!({"email": email})))
}

/// The account a device means when it renews with a former address and the account's own key.
pub(crate) async fn by_former_email(
    s: &AppState,
    email: &str,
    auth_public_key: &str,
) -> Result<Option<Account>> {
    Ok(sqlx::query_as(
        "WITH used AS (UPDATE former_emails f SET last_used_at=now() FROM accounts a
            WHERE f.email_key=$1 AND a.id=f.account_id AND a.auth_public_key=$2 RETURNING a.id)
         SELECT a.* FROM accounts a JOIN used u ON u.id=a.id",
    )
    .bind(email_key(email))
    .bind(auth_public_key)
    .fetch_optional(&s.pool)
    .await?)
}
