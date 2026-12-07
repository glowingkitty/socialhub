//! Test accounts on shared servers (docs/specs/test-accounts.md, owner rule 5 Dec 2026).
//!
//! Accounts made by test runs and scripts are flagged `synthetic` when they are created: an
//! example.test/.org/.com address, or the `X-SocialHub-Test-Account: <secret>` header that test
//! clients send (`1` only on development servers). Real people never see them, the
//! runs erase them when they finish, and the worker erases any left over after a day. The
//! permanent test accounts in `permanent-test-accounts.txt` are always hidden and never erased.
use crate::{error::Result, AppState};
use axum::http::HeaderMap;
use serde_json::{json, Value};

pub const TEST_ACCOUNT_HEADER: &str = "x-socialhub-test-account";
/// Test accounts older than this are erased by the worker.
pub const SWEEP_AFTER_HOURS: i64 = 24;

/// The permanent test accounts' addresses, lower-case.
pub fn permanent_addresses() -> Vec<String> {
    include_str!("../permanent-test-accounts.txt")
        .lines()
        .map(|line| line.split('#').next().unwrap_or("").trim().to_lowercase())
        .filter(|line| !line.is_empty())
        .collect()
}

pub fn is_permanent(email: &str) -> bool {
    permanent_addresses().contains(&email.trim().to_lowercase())
}

/// Whether the request that creates an account is a test run's, honoured (owner, 6 Dec 2026):
/// the header must carry the server's secret (`SOCIALHUB_TEST_ACCOUNT_SECRET`, compared in
/// constant time). Development and E2B servers also take `1`. Anything else is ignored, so
/// nobody can mint hidden accounts that erase themselves a day later.
pub fn requested(s: &AppState, headers: &HeaderMap) -> bool {
    use subtle::ConstantTimeEq;
    let Some(value) = headers
        .get(TEST_ACCOUNT_HEADER)
        .and_then(|v| v.to_str().ok())
        .map(str::trim)
    else {
        return false;
    };
    if s.settings.development && value == "1" {
        return true;
    }
    s.settings
        .test_account_secret
        .as_deref()
        .is_some_and(|secret| bool::from(secret.as_bytes().ct_eq(value.as_bytes())))
}

/// Whether a new account is a test account: the honoured header, a permanent test account, or
/// (outside development) an example.test/.org/.com address, which can never receive a code.
/// Other test-looking addresses (`socialhub-check-…`) at real domains need the header: an
/// address alone must not make a self-erasing account.
pub fn at_creation(s: &AppState, headers: &HeaderMap, email: Option<&str>) -> bool {
    requested(s, headers)
        || email.is_some_and(|e| {
            is_permanent(e) || (!s.settings.development && unreachable_test_address(e))
        })
}

/// example.test/.org/.com: reserved domains that receive no mail.
fn unreachable_test_address(email: &str) -> bool {
    email
        .trim()
        .to_ascii_lowercase()
        .rsplit_once('@')
        .is_some_and(|(_, d)| matches!(d, "example.test" | "example.org" | "example.com"))
}

/// Keep the permanent test accounts flagged, so they stay hidden.
pub async fn flag_permanent(s: &AppState) -> Result<u64> {
    Ok(sqlx::query(
        "UPDATE accounts SET synthetic=true WHERE NOT synthetic AND lower(email) = ANY($1)",
    )
    .bind(permanent_addresses())
    .execute(&s.pool)
    .await?
    .rows_affected())
}

/// Test accounts older than `hours`, except the permanent ones (at most `limit`).
pub async fn stale(s: &AppState, hours: i64, limit: i64) -> Result<Vec<(String, Option<String>)>> {
    Ok(sqlx::query_as(
        "SELECT id, email FROM accounts
          WHERE synthetic AND created_at < now() - make_interval(hours => $1::int)
            AND expires_at IS NULL
            AND (email IS NULL OR NOT lower(email) = ANY($2))
          ORDER BY created_at LIMIT $3",
    )
    .bind(hours)
    .bind(permanent_addresses())
    .bind(limit)
    .fetch_all(&s.pool)
    .await?)
}

/// Erase test accounts older than `hours` with the full account erasure ("Delete account":
/// profile, pictures, posts, media, chats, connections, requests, keys).
/// Demo accounts with an expiry (the TestFlight review accounts, 21 days after creation;
/// `staging_review_fixture`) are fully erased once it has passed, permanent list or not.
pub async fn expire_demo_accounts(s: &AppState, limit: i64) -> Result<Vec<String>> {
    let ids: Vec<String> = sqlx::query_scalar(
        "SELECT id FROM accounts WHERE expires_at IS NOT NULL AND expires_at < now()
          ORDER BY expires_at LIMIT $1",
    )
    .bind(limit)
    .fetch_all(&s.pool)
    .await?;
    for id in &ids {
        crate::privacy::erase(s, id).await?;
    }
    Ok(ids)
}

pub async fn sweep(s: &AppState, hours: i64, limit: i64, dry_run: bool) -> Result<Vec<Value>> {
    flag_permanent(s).await?;
    let mut out = Vec::new();
    for (id, email) in stale(s, hours, limit).await? {
        if dry_run {
            out.push(json!({"id": id, "email": email, "would_erase": true}));
        } else {
            let report = crate::privacy::erase(s, &id).await?;
            out.push(json!({"id": id, "email": email, "kind": report["kind"]}));
        }
    }
    Ok(out)
}
