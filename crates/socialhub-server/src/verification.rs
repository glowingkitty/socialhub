//! Optional profile verification (docs/specs/profile-verification.md).
//!
//! The owner's device runs a liveness check (random head-movement prompts) and compares the live
//! face with the owner's current private profile image, entirely on the device. The server only
//! ever receives a signed result: the account, the SHA-256 of the private image (large variant)
//! it was verified against, when, the method name and how many prompts were completed. The
//! request shape is exact, so no frames, landmarks, embeddings or scores can be sent along.
//!
//! A verification counts while (1) the private image is still the one it names (the row is also
//! deleted when the private image changes or is removed) and (2) it is younger than 12 months.
//! The owner and active connections see it (`GET /people/{id}/profile-image/meta`); the public
//! profile never shows it, because the public image may be anything and was not verified.
//!
//! What this does not prove: the check runs on a device the owner controls, so a modified client
//! could sign a result without a real check. The badge means "this person's app confirmed a live
//! face matching their private photo", not an identity check.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::{current_device, exact, verify},
    social::SignedPacket,
    state::AppState,
};
use axum::{extract::State, http::HeaderMap, routing::get, Json, Router};
use chrono::{DateTime, Duration, TimeZone, Utc};
use serde_json::{json, Value};

/// How long a verification counts.
pub const VALID_DAYS: i64 = 365;
/// A result must be submitted within this many minutes of the check (device clock skew allowed).
pub const SUBMIT_MINUTES: i64 = 10;
/// The prompts a liveness check must have completed (the clients ask for 4).
pub const MIN_CHALLENGES: i64 = 3;
pub const MAX_CHALLENGES: i64 = 8;

pub fn router() -> Router<AppState> {
    Router::new().route("/me/verification", get(own).put(submit).delete(remove))
}

fn sha_ok(v: &str) -> bool {
    v.len() == 64
        && v.bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}
fn method_ok(v: &str) -> bool {
    !v.is_empty()
        && v.len() <= 64
        && v.bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"-.+_".contains(&b))
}

/// The exact shape of a signed result; returns (image hash, verified at, method).
fn validate(m: &Value, account: &str) -> Result<(String, DateTime<Utc>, String)> {
    let bad = || ApiError::invalid("invalid_verification");
    if !exact(
        m,
        &[
            "v",
            "purpose",
            "account_id",
            "image_sha256",
            "verified_at",
            "method",
            "challenges",
        ],
    ) || m["v"] != 1
        || m["purpose"] != "profile-verification"
        || m["account_id"] != account
    {
        return Err(bad());
    }
    let sha = m["image_sha256"]
        .as_str()
        .filter(|s| sha_ok(s))
        .ok_or_else(bad)?;
    let method = m["method"]
        .as_str()
        .filter(|s| method_ok(s))
        .ok_or_else(bad)?;
    let challenges = m["challenges"].as_i64().ok_or_else(bad)?;
    if !(MIN_CHALLENGES..=MAX_CHALLENGES).contains(&challenges) {
        return Err(bad());
    }
    let at = m["verified_at"]
        .as_i64()
        .and_then(|ms| Utc.timestamp_millis_opt(ms).single())
        .ok_or_else(bad)?;
    Ok((sha.to_owned(), at, method.to_owned()))
}

/// The current private image: (check id, SHA-256 of each variant).
async fn private_image(s: &AppState, account: &str) -> Result<Option<(String, Vec<String>)>> {
    Ok(sqlx::query_as(
        "SELECT p.check_id, c.sha256s FROM profile_images p JOIN image_checks c ON c.id=p.check_id
         WHERE p.account_id=$1 AND p.kind='private' AND c.ok",
    )
    .bind(account)
    .fetch_optional(&s.pool)
    .await?)
}

/// image_sha256, check_id, method, verified_at, expires_at
type StoredVerification = (String, String, String, DateTime<Utc>, DateTime<Utc>);

/// The verification that currently counts for `account`, if any:
/// `{"verified_at","expires_at","image_sha256","method"}` (times in milliseconds).
pub(crate) async fn current(s: &AppState, account: &str) -> Result<Option<Value>> {
    let row: Option<StoredVerification> = sqlx::query_as(
        "SELECT v.image_sha256, v.check_id, v.method, v.verified_at, v.expires_at
         FROM profile_verifications v WHERE v.account_id=$1",
    )
    .bind(account)
    .fetch_optional(&s.pool)
    .await?;
    let Some((sha, check, method, at, expires)) = row else {
        return Ok(None);
    };
    if expires <= s.now() {
        return Ok(None);
    }
    // Belt and braces: the row is deleted on every private image change, but only count it while
    // it still names the current private image.
    match private_image(s, account).await? {
        Some((id, hashes)) if id == check && hashes.last() == Some(&sha) => {}
        _ => return Ok(None),
    }
    Ok(Some(json!({
        "verified_at": at.timestamp_millis(),
        "expires_at": expires.timestamp_millis(),
        "image_sha256": sha,
        "method": method,
    })))
}

/// Forget the verification (called when the private image changes or is removed).
pub(crate) async fn invalidate(s: &AppState, account: &str) -> Result<()> {
    sqlx::query("DELETE FROM profile_verifications WHERE account_id=$1")
        .bind(account)
        .execute(&s.pool)
        .await?;
    Ok(())
}

/// The owner's state: `verified` (counts now), `expired` (older than 12 months) or `none`.
async fn own(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if let Some(v) = current(&s, &a.id).await? {
        let mut out = v;
        out["state"] = json!("verified");
        return Ok(Json(out));
    }
    let expired: Option<DateTime<Utc>> =
        sqlx::query_scalar("SELECT expires_at FROM profile_verifications WHERE account_id=$1")
            .bind(&a.id)
            .fetch_optional(&s.pool)
            .await?;
    Ok(Json(match expired {
        Some(at) => json!({"state":"expired","expires_at":at.timestamp_millis()}),
        None => json!({"state":"none"}),
    }))
}

/// Store a signed on-device result for the current private image.
async fn submit(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<SignedPacket>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    crate::strikes::check_not_suspended(&s, &a).await?;
    d.validate()?;
    let (sha, at, method) = validate(&d.message, &a.id)?;
    verify(&a.signing_public_key, &d.message, &d.signature)?;
    let now = s.now();
    if at < now - Duration::minutes(SUBMIT_MINUTES) || at > now + Duration::minutes(2) {
        return Err(ApiError::new(409, "verification_stale"));
    }
    let Some((check, hashes)) = private_image(&s, &a.id).await? else {
        return Err(ApiError::new(409, "verification_no_private_image"));
    };
    if hashes.last() != Some(&sha) {
        return Err(ApiError::new(409, "verification_picture_changed"));
    }
    let expires = at + Duration::days(VALID_DAYS);
    sqlx::query(
        "INSERT INTO profile_verifications(account_id,image_sha256,check_id,method,verified_at,expires_at,packet)
         VALUES($1,$2,$3,$4,$5,$6,$7)
         ON CONFLICT(account_id) DO UPDATE SET image_sha256=excluded.image_sha256,check_id=excluded.check_id,
         method=excluded.method,verified_at=excluded.verified_at,expires_at=excluded.expires_at,packet=excluded.packet",
    )
    .bind(&a.id)
    .bind(&sha)
    .bind(&check)
    .bind(&method)
    .bind(at)
    .bind(expires)
    .bind(d.value())
    .execute(&s.pool)
    .await?;
    Ok(Json(json!({
        "state": "verified",
        "verified_at": at.timestamp_millis(),
        "expires_at": expires.timestamp_millis(),
        "image_sha256": sha,
        "method": method,
    })))
}

async fn remove(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    invalidate(&s, &a.id).await?;
    Ok(Json(json!({"state":"none"})))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn message() -> Value {
        json!({"v":1,"purpose":"profile-verification","account_id":"a","image_sha256":"ab".repeat(32),
               "verified_at":1_700_000_000_000i64,"method":"on-device-v1","challenges":4})
    }

    #[test]
    fn only_the_exact_result_shape_is_accepted() {
        assert!(validate(&message(), "a").is_ok());
        assert!(validate(&message(), "b").is_err(), "another account");
        for (k, v) in [
            ("challenges", json!(2)),
            ("challenges", json!(9)),
            ("image_sha256", json!("AB".repeat(32))),
            ("image_sha256", json!("ab")),
            ("method", json!("Has Spaces")),
            ("purpose", json!("private-profile")),
            ("verified_at", json!("yesterday")),
        ] {
            let mut m = message();
            m[k] = v;
            assert!(validate(&m, "a").is_err(), "{k}");
        }
        // Nothing else may travel with the result: no embeddings, frames or scores.
        for extra in ["embedding", "frames", "score", "landmarks"] {
            let mut m = message();
            m[extra] = json!([0.1, 0.2]);
            assert!(validate(&m, "a").is_err(), "{extra}");
        }
    }
}
