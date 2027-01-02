//! How many guest profiles this server holds (docs/specs/guest-limit-and-numbers.md).
//!
//! The limit is the `guests` row of `server_limits`; only the server's own CLI changes it, and
//! each change is audited. Every guest profile is made by `POST /auth/device/register`, which
//! takes the row's lock and counts before it inserts: parallel registrations come one after the
//! other, so the limit is exact. Guests that are deleted or sign up free their place because the
//! count looks at the accounts themselves; there is no counter that could drift. Existing guests
//! never pass through here, so they go on working above the limit.
use crate::{
    audit::{self, Operator},
    error::{ApiError, Result},
    AppState,
};
use serde_json::{json, Value};
use sqlx::PgConnection;

/// The refusal: `403` with this code and nothing else (never how many guests there are).
///
/// Apps look for [`FULL`]. The rest of the code is for versions from before the limit: they look
/// for codes they know inside it, so they say "The beta is full for now" (`signup_full`) or "Too
/// many new devices right now" (`registration_rate_limited`) instead of a bare error.
pub const FULL: &str = "guest_signup_full";
pub const FULL_CODE: &str = "guest_signup_full_registration_rate_limited";

/// The guests that take a place: no email, and not made by our own test runs.
pub const GUESTS: &str = "email IS NULL AND NOT synthetic";

pub async fn limit(c: &mut PgConnection) -> Result<i64> {
    Ok(
        sqlx::query_scalar("SELECT value FROM server_limits WHERE name='guests'")
            .fetch_one(c)
            .await?,
    )
}

pub async fn count(c: &mut PgConnection) -> Result<i64> {
    Ok(
        sqlx::query_scalar(&format!("SELECT count(*) FROM accounts WHERE {GUESTS}"))
            .fetch_one(c)
            .await?,
    )
}

async fn exists(c: &mut PgConnection, id: &str) -> Result<bool> {
    Ok(
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE id=$1)")
            .bind(id)
            .fetch_one(c)
            .await?,
    )
}

fn room(guests: i64, limit: i64) -> Result<()> {
    if guests >= limit {
        return Err(ApiError::new(403, FULL_CODE));
    }
    Ok(())
}

/// Before the proof-of-work: a full server says so at once. Not binding, [`claim`] decides. An
/// identity that exists already passes (a device repeating a registration whose answer it lost).
pub(crate) async fn check(s: &AppState, id: &str) -> Result<()> {
    let mut c = s.pool.acquire().await?;
    let (guests, limit) = (count(&mut c).await?, limit(&mut c).await?);
    if guests >= limit && !exists(&mut c, id).await? {
        return room(guests, limit);
    }
    Ok(())
}

/// Registrations wait here, one at a time per process, before they take a database connection: a
/// rush waiting for [`claim`]'s lock would otherwise hold every connection of the server.
pub(crate) async fn turn() -> tokio::sync::MutexGuard<'static, ()> {
    static TURN: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());
    TURN.lock().await
}

/// Take a place for a new guest in the registration's transaction. The lock lasts until that
/// transaction ends, so the next registration counts this guest too.
pub(crate) async fn claim(c: &mut PgConnection, id: &str) -> Result<()> {
    let limit: i64 =
        sqlx::query_scalar("SELECT value FROM server_limits WHERE name='guests' FOR UPDATE")
            .fetch_one(&mut *c)
            .await?;
    // A statement of its own: it must see what was committed while this one waited for the lock.
    let guests = count(&mut *c).await?;
    if guests >= limit && !exists(c, id).await? {
        return room(guests, limit);
    }
    Ok(())
}

/// `{limit, guests, free}` for the operator.
pub async fn show(s: &AppState) -> Result<Value> {
    let mut c = s.pool.acquire().await?;
    let (guests, limit) = (count(&mut c).await?, limit(&mut c).await?);
    Ok(json!({"limit":limit,"guests":guests,"free":(limit - guests).max(0)}))
}

/// Change the limit at once, without a restart. Lowering it below the guests that exist deletes
/// nobody; it only stops new ones.
pub async fn set(s: &AppState, op: &Operator, value: u32, reason: &str) -> anyhow::Result<Value> {
    let reason = audit::reason(reason)?;
    let mut tx = s.pool.begin().await?;
    let old: i64 =
        sqlx::query_scalar("SELECT value FROM server_limits WHERE name='guests' FOR UPDATE")
            .fetch_one(&mut *tx)
            .await?;
    sqlx::query("UPDATE server_limits SET value=$1, updated_at=now() WHERE name='guests'")
        .bind(i64::from(value))
        .execute(&mut *tx)
        .await?;
    audit::record(
        &mut tx,
        op,
        audit::Entry {
            action: "guest_limit_set",
            target_kind: "setting",
            target_id: "guests",
            account_id: None,
            reason,
            detail: json!({"from":old,"to":value}),
        },
    )
    .await?;
    tx.commit().await?;
    Ok(show(s).await?)
}
