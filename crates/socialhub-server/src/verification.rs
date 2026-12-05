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
//! Changing a verified picture: before uploading the new private picture, the owner's device
//! compares it with the verified one using the same on-device models. Only when it is clearly
//! the same person does the upload carry a signed "same person" result (`rebind`); the badge then
//! moves to the new picture. Otherwise the badge is removed and the verified picture is kept for
//! [`PREVIOUS_DAYS`] days (`previous_private_images`), so "Restore previous picture" can bring it
//! back with its badge.
//!
//! What this does not prove: the check runs on a device the owner controls, so a modified client
//! could sign a result without a real check. The badge means "this person's app confirmed a live
//! face matching their private photo", not an identity check.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::{current_device, exact, verify},
    social::SignedPacket,
    state::{Account, AppState},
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
/// How long a replaced verified picture is kept for "Restore previous picture".
pub const PREVIOUS_DAYS: i64 = 30;
/// The `profile_images` kind holding the kept picture's encrypted objects.
pub const PREVIOUS_KIND: &str = "private_previous";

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

/// The exact shape of a signed "same person" result for a replaced picture; returns
/// (verified picture's hash, new picture's hash, when it was compared).
fn validate_rebind(m: &Value, account: &str) -> Result<(String, String, DateTime<Utc>)> {
    let bad = || ApiError::invalid("invalid_verification");
    if !exact(
        m,
        &[
            "v",
            "purpose",
            "account_id",
            "from_image_sha256",
            "to_image_sha256",
            "compared_at",
            "method",
        ],
    ) || m["v"] != 1
        || m["purpose"] != "profile-verification-rebind"
        || m["account_id"] != account
        || !m["method"].as_str().is_some_and(method_ok)
    {
        return Err(bad());
    }
    let sha = |k: &str| {
        m[k].as_str()
            .filter(|s| sha_ok(s))
            .map(str::to_owned)
            .ok_or_else(bad)
    };
    let at = m["compared_at"]
        .as_i64()
        .and_then(|ms| Utc.timestamp_millis_opt(ms).single())
        .ok_or_else(bad)?;
    Ok((sha("from_image_sha256")?, sha("to_image_sha256")?, at))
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

/// The private picture was replaced (`old`: the replaced picture's check id, objects and variant
/// hashes). Decides what happens to the verification:
///
/// - `kept`: the new picture is the same file (a legacy picture re-registered in three sizes);
/// - `moved`: a valid signed "same person" result names the verified and the new picture;
/// - `removed`: anything else. If the replaced picture was the verified one, it is kept for
///   [`PREVIOUS_DAYS`] days with its verification (`previous: true`);
/// - `none`: there was no verification.
pub(crate) async fn picture_replaced(
    s: &AppState,
    a: &Account,
    old: Option<(String, Vec<String>, Vec<String>)>,
    new_check: &str,
    new_hashes: &[String],
    rebind: Option<&SignedPacket>,
) -> Result<Value> {
    type Row = (String, String, String, DateTime<Utc>, DateTime<Utc>, Value);
    let row: Option<Row> = sqlx::query_as(
        "SELECT image_sha256, check_id, method, verified_at, expires_at, packet FROM profile_verifications WHERE account_id=$1",
    )
    .bind(&a.id)
    .fetch_optional(&s.pool)
    .await?;
    let Some((sha, check, method, at, expires, packet)) = row else {
        return Ok(json!({"verification":"none","previous":false}));
    };
    let new_large = new_hashes.last();
    let now = s.now();
    if new_large == Some(&sha) {
        sqlx::query("UPDATE profile_verifications SET check_id=$2 WHERE account_id=$1")
            .bind(&a.id)
            .bind(new_check)
            .execute(&s.pool)
            .await?;
        return Ok(json!({"verification":"kept","previous":false}));
    }
    let counts = expires > now;
    if let (Some(p), true) = (rebind, counts) {
        p.validate()?;
        let (from, to, compared) = validate_rebind(&p.message, &a.id)?;
        verify(&a.signing_public_key, &p.message, &p.signature)?;
        let fresh = compared >= now - Duration::minutes(SUBMIT_MINUTES)
            && compared <= now + Duration::minutes(2);
        if fresh && from == sha && Some(&to) == new_large {
            sqlx::query(
                "UPDATE profile_verifications SET image_sha256=$2, check_id=$3 WHERE account_id=$1",
            )
            .bind(&a.id)
            .bind(&to)
            .bind(new_check)
            .execute(&s.pool)
            .await?;
            return Ok(json!({"verification":"moved","previous":false}));
        }
    }
    let mut previous = false;
    if let Some((old_check, objects, old_hashes)) = old {
        if counts && old_check == check && old_hashes.last() == Some(&sha) {
            let snapshot = json!({
                "image_sha256": sha, "check_id": check, "method": method,
                "verified_at": at.timestamp_millis(), "expires_at": expires.timestamp_millis(),
                "packet": packet,
            });
            let mut tx = s.pool.begin().await?;
            // A newer kept picture replaces an older one; the older one's objects expire.
            sqlx::query("DELETE FROM profile_images WHERE account_id=$1 AND kind=$2")
                .bind(&a.id)
                .bind(PREVIOUS_KIND)
                .execute(&mut *tx)
                .await?;
            sqlx::query("INSERT INTO profile_images(account_id,kind,check_id,objects,updated_at)VALUES($1,$2,$3,$4,$5)")
                .bind(&a.id)
                .bind(PREVIOUS_KIND)
                .bind(&old_check)
                .bind(&objects)
                .bind(now)
                .execute(&mut *tx)
                .await?;
            sqlx::query(
                "INSERT INTO previous_private_images(account_id,image_sha256,verification,saved_at,expires_at)
                 VALUES($1,$2,$3,$4,$5) ON CONFLICT(account_id) DO UPDATE SET image_sha256=excluded.image_sha256,
                 verification=excluded.verification,saved_at=excluded.saved_at,expires_at=excluded.expires_at",
            )
            .bind(&a.id)
            .bind(&sha)
            .bind(&snapshot)
            .bind(now)
            .bind(now + Duration::days(PREVIOUS_DAYS))
            .execute(&mut *tx)
            .await?;
            tx.commit().await?;
            previous = true;
        }
    }
    invalidate(s, &a.id).await?;
    Ok(json!({"verification":"removed","previous":previous}))
}

/// The kept previous picture, while it may be restored: `{"until", "verified"}` (ms).
pub(crate) async fn previous(s: &AppState, account: &str) -> Result<Option<Value>> {
    let row: Option<(Option<Value>, DateTime<Utc>)> = sqlx::query_as(
        "SELECT p.verification, p.expires_at FROM previous_private_images p
         JOIN profile_images i ON i.account_id=p.account_id AND i.kind=$2
         WHERE p.account_id=$1 AND p.expires_at > $3",
    )
    .bind(account)
    .bind(PREVIOUS_KIND)
    .bind(s.now())
    .fetch_optional(&s.pool)
    .await?;
    Ok(row.map(|(v, until)| {
        let verified = v
            .as_ref()
            .and_then(|v| v["expires_at"].as_i64())
            .is_some_and(|e| e > s.now().timestamp_millis());
        json!({"until": until.timestamp_millis(), "verified": verified})
    }))
}

/// Bring the kept picture back as the private picture, with its verification if that still
/// counts. Returns `{"version", "verified"}`; 404 `previous_image_gone` when there is none.
pub(crate) async fn restore_previous(s: &AppState, account: &str) -> Result<Value> {
    let now = s.now();
    let mut tx = s.pool.begin().await?;
    let kept: Option<(Option<Value>, String, Vec<String>)> = sqlx::query_as(
        "SELECT p.verification, i.check_id, i.objects FROM previous_private_images p
         JOIN profile_images i ON i.account_id=p.account_id AND i.kind=$2
         WHERE p.account_id=$1 AND p.expires_at > $3 FOR UPDATE OF p",
    )
    .bind(account)
    .bind(PREVIOUS_KIND)
    .bind(now)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((snapshot, check, objects)) = kept else {
        return Err(ApiError::new(404, "previous_image_gone"));
    };
    let v: (i64,) = sqlx::query_as("INSERT INTO profile_images(account_id,kind,check_id,objects,updated_at)VALUES($1,'private',$2,$3,$4) ON CONFLICT(account_id,kind) DO UPDATE SET check_id=excluded.check_id,objects=excluded.objects,version=profile_images.version+1,updated_at=excluded.updated_at RETURNING version")
        .bind(account).bind(&check).bind(&objects).bind(now)
        .fetch_one(&mut *tx).await?;
    sqlx::query("DELETE FROM profile_images WHERE account_id=$1 AND kind=$2")
        .bind(account)
        .bind(PREVIOUS_KIND)
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM previous_private_images WHERE account_id=$1")
        .bind(account)
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM profile_verifications WHERE account_id=$1")
        .bind(account)
        .execute(&mut *tx)
        .await?;
    let mut verified = false;
    if let Some(sv) = snapshot {
        let ms = |k: &str| {
            sv[k]
                .as_i64()
                .and_then(|ms| Utc.timestamp_millis_opt(ms).single())
        };
        if let (Some(at), Some(expires), Some(sha), Some(method)) = (
            ms("verified_at"),
            ms("expires_at"),
            sv["image_sha256"].as_str(),
            sv["method"].as_str(),
        ) {
            if expires > now && sv["check_id"] == check {
                sqlx::query(
                    "INSERT INTO profile_verifications(account_id,image_sha256,check_id,method,verified_at,expires_at,packet)
                     VALUES($1,$2,$3,$4,$5,$6,$7)",
                )
                .bind(account)
                .bind(sha)
                .bind(&check)
                .bind(method)
                .bind(at)
                .bind(expires)
                .bind(&sv["packet"])
                .execute(&mut *tx)
                .await?;
                verified = true;
            }
        }
    }
    tx.commit().await?;
    Ok(json!({"version": v.0, "verified": verified}))
}

/// Drop the kept previous picture (the private picture was removed).
pub(crate) async fn forget_previous(s: &AppState, account: &str) -> Result<()> {
    sqlx::query("DELETE FROM profile_images WHERE account_id=$1 AND kind=$2")
        .bind(account)
        .bind(PREVIOUS_KIND)
        .execute(&s.pool)
        .await?;
    sqlx::query("DELETE FROM previous_private_images WHERE account_id=$1")
        .bind(account)
        .execute(&s.pool)
        .await?;
    Ok(())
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
    let previous = previous(&s, &a.id).await?;
    let mut out = if let Some(v) = current(&s, &a.id).await? {
        let mut out = v;
        out["state"] = json!("verified");
        out
    } else {
        let expired: Option<DateTime<Utc>> =
            sqlx::query_scalar("SELECT expires_at FROM profile_verifications WHERE account_id=$1")
                .bind(&a.id)
                .fetch_optional(&s.pool)
                .await?;
        match expired {
            Some(at) => json!({"state":"expired","expires_at":at.timestamp_millis()}),
            None => json!({"state":"none"}),
        }
    };
    // A replaced verified picture that "Restore previous picture" can bring back.
    out["previous"] = previous.unwrap_or(Value::Null);
    Ok(Json(out))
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
    fn only_the_exact_rebind_shape_is_accepted() {
        let m = json!({"v":1,"purpose":"profile-verification-rebind","account_id":"a",
            "from_image_sha256":"ab".repeat(32),"to_image_sha256":"cd".repeat(32),
            "compared_at":1_700_000_000_000i64,"method":"web-yunet-sface-v2"});
        let (from, to, _) = validate_rebind(&m, "a").unwrap();
        assert_eq!(
            (from.as_str(), to.as_str()),
            ("ab".repeat(32).as_str(), "cd".repeat(32).as_str())
        );
        assert!(validate_rebind(&m, "b").is_err());
        let mut wrong = m.clone();
        wrong["purpose"] = json!("profile-verification");
        assert!(validate_rebind(&wrong, "a").is_err());
        let mut extra = m.clone();
        extra["score"] = json!(0.9);
        assert!(
            validate_rebind(&extra, "a").is_err(),
            "no score travels with it"
        );
        // A liveness result is not a rebind and the other way round.
        assert!(validate(&m, "a").is_err());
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
