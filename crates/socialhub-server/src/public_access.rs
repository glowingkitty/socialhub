//! Public posting after one meeting (owner, 1 Jan 2027; docs/specs/posting.md "Public posting
//! after one meeting"): besides the plan, public posts, events and projects need one connection
//! made in person by a scanned code. The other person must have, or have had, a plan (a gift
//! month included), so a second free account of one's own does not count. Once earned it stays:
//! `accounts.public_unlocked_at`. Accounts that had already published keep it (migration 0139).
//! Public comments need neither.
use crate::{
    error::{ApiError, Result},
    state::AppState,
};
use sqlx::PgConnection;

/// Whether the account may publish publicly; remembers it the first time it qualifies.
pub async fn unlocked(c: &mut PgConnection, account: &str) -> Result<bool> {
    let known: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM accounts WHERE id=$1 AND public_unlocked_at IS NOT NULL)",
    )
    .bind(account)
    .fetch_one(&mut *c)
    .await?;
    if known {
        return Ok(true);
    }
    // A scanned code: `via='qr'`, or a request with a code expiry from before `via` existed.
    // A chat's "We've met in person" and remote requests do not count.
    let n = sqlx::query(
        "UPDATE accounts SET public_unlocked_at=now() WHERE id=$1 AND EXISTS(
            SELECT 1 FROM connection_requests r
              JOIN accounts p ON p.id = CASE WHEN r.sender_id=$1 THEN r.recipient_id ELSE r.sender_id END
             WHERE (r.sender_id=$1 OR r.recipient_id=$1) AND p.id<>$1 AND r.state='accepted'
               AND (r.via='qr' OR (r.via IS NULL AND r.code_expires_at IS NOT NULL))
               AND p.email IS NOT NULL
               AND (p.plan<>'free'
                    OR EXISTS(SELECT 1 FROM promo_grants g WHERE g.account_id=p.id)
                    OR EXISTS(SELECT 1 FROM billing_subscriptions b WHERE b.account_id=p.id
                               AND b.status NOT IN ('incomplete','incomplete_expired'))))",
    )
    .bind(account)
    .execute(&mut *c)
    .await?
    .rows_affected();
    Ok(n > 0)
}

/// Refuse publishing publicly before the first meeting: `403 public_needs_meeting`.
pub async fn require(c: &mut PgConnection, s: &AppState, account: &str) -> Result<()> {
    if s.settings.limits.public_needs_meeting && !unlocked(c, account).await? {
        return Err(ApiError::new(403, "public_needs_meeting"));
    }
    Ok(())
}
