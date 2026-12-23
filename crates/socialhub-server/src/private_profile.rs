//! End-to-end encrypted private profiles (docs/specs/private-profile.md). The owner publishes
//! one signed packet holding two opaque envelopes: the shared fields sealed with the profile
//! key (which travels only in the QR code and in peer cards) and that key sealed with the
//! owner's master key (for the owner's other devices). The server checks signature, shape,
//! size and version, and hands the profile envelope to people holding a valid connection code
//! or a connection/pending request with the owner. It can decrypt neither envelope.
use crate::{
    api::{ApiJson, ApiQuery as Query},
    error::{ApiError, Result},
    limits::{self, ClientIp},
    security::{canonical, current_device, envelope, exact, opaque_id, verify},
    social::{SignedPacket, ACTIVE_CONNECTION, PRIVATE_RELATION},
    state::Account,
    AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::get,
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/profile/private", get(by_code).put(publish))
        .route("/profile/private/own", get(own))
        .route("/profile/private/{owner_id}", get(by_peer))
}

fn missing() -> ApiError {
    ApiError::new(404, "private_profile_missing")
}

/// The shape of a publish: exact fields, a positive version above `previous`, two envelopes.
fn validate(m: &Value, owner: &str) -> Result<i64> {
    let version = m["version"].as_i64().filter(|v| *v >= 1);
    let previous = m["previous"].as_i64().filter(|p| *p >= 0);
    let (Some(version), Some(previous)) = (version, previous) else {
        return Err(ApiError::invalid("invalid_private_profile"));
    };
    if !exact(
        m,
        &[
            "v",
            "purpose",
            "owner_id",
            "version",
            "previous",
            "envelope",
            "owner_key",
        ],
    ) || m["v"] != 1
        || m["purpose"] != "private-profile"
        || m["owner_id"] != owner
        || previous >= version
    {
        return Err(ApiError::invalid("invalid_private_profile"));
    }
    envelope(&m["envelope"], false)?;
    envelope(&m["owner_key"], false)?;
    Ok(version)
}

/// Publish a new version. `previous` must be the stored version (0 for the first), so two
/// devices of one account cannot silently overwrite each other's key; resending the stored
/// packet is idempotent.
async fn publish(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<SignedPacket>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    d.validate()?;
    if canonical(&d.value()).len() > s.settings.limits.private_profile_bytes {
        return Err(ApiError::new(413, "private_profile_too_large"));
    }
    let version = validate(&d.message, &a.id)?;
    verify(&a.signing_public_key, &d.message, &d.signature)?;
    limits::check(
        &s,
        &[limits::Subject {
            scope: "profile-update",
            who: &a.id,
            window: &s.settings.limits.tier(&a).profile_updates,
        }],
        "profile_rate_limited",
    )
    .await?;
    let mut tx = s.pool.begin().await?;
    let stored: Option<(i64, Value)> =
        sqlx::query_as("SELECT version,packet FROM private_profiles WHERE owner_id=$1 FOR UPDATE")
            .bind(&a.id)
            .fetch_optional(&mut *tx)
            .await?;
    let previous = d.message["previous"].as_i64().unwrap_or(-1);
    match &stored {
        Some((_, packet)) if *packet == d.value() => {
            return Ok(Json(json!({"version":version})));
        }
        Some((v, _)) if version <= *v => {
            return Err(ApiError::new(409, "private_profile_version_regression"))
        }
        Some((v, _)) if previous != *v => {
            return Err(ApiError::new(409, "private_profile_conflict"))
        }
        None if previous != 0 => return Err(ApiError::new(409, "private_profile_conflict")),
        _ => {}
    }
    sqlx::query(
        "INSERT INTO private_profiles(owner_id,version,packet) VALUES($1,$2,$3)
         ON CONFLICT (owner_id) DO UPDATE SET version=excluded.version,packet=excluded.packet,updated_at=now()",
    )
    .bind(&a.id)
    .bind(version)
    .bind(d.value())
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(Json(json!({"version":version})))
}

pub(crate) async fn stored(s: &AppState, owner: &str) -> Result<(i64, Value)> {
    sqlx::query_as("SELECT version,packet FROM private_profiles WHERE owner_id=$1")
        .bind(owner)
        .fetch_optional(&s.pool)
        .await?
        .ok_or_else(missing)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Own {
    /// The version the device already has: only `{version}` comes back when it is current.
    known: Option<i64>,
}
/// The owner's own packet, for the owner's other devices.
async fn own(State(s): State<AppState>, h: HeaderMap, Query(q): Query<Own>) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let (version, packet) = stored(&s, &a.id).await?;
    if q.known == Some(version) {
        return Ok(Json(json!({"version":version})));
    }
    Ok(Json(json!({"version":version,"packet":packet})))
}

/// What a reader gets: the profile envelope only (never the owner's key envelope).
pub(crate) fn reader_view(owner: &str, version: i64, packet: &Value) -> Value {
    json!({"owner_id":owner,"version":version,"envelope":packet["message"]["envelope"]})
}

async fn charge_fetch(s: &AppState, a: &Account, ip: &ClientIp) -> Result<()> {
    limits::check_actor(
        s,
        a,
        ip,
        "profile-fetch",
        &s.settings.limits.tier(a).profile_fetches,
        &s.settings.limits.per_ip.guest_profile_fetches,
        "profile_rate_limited",
    )
    .await
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Code {
    code: String,
}
/// The issuer's profile envelope for someone holding a valid connection code. The code is
/// checked exactly like a scan (signature, expiry, uses left for this scanner) but not used.
async fn by_code(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    Query(q): Query<Code>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    // PA-4: holding a code (or a photo of one) never opens the private profile; it opens once
    // both sides confirmed, with the key from the issuer's peer card.
    if s.settings.privacy_qr_strict {
        return Err(ApiError::new(403, "private_profile_after_confirm"));
    }
    charge_fetch(&s, &a, &ip).await?;
    let owner = crate::connection_codes::check_without_use(&s, &a, &q.code).await?;
    let (version, packet) = stored(&s, &owner).await?;
    Ok(Json(reader_view(&owner, version, &packet)))
}

/// The latest envelope for a connection or someone with a pending request (either way).
async fn by_peer(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    Path(owner): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&owner)?;
    charge_fetch(&s, &a, &ip).await?;
    let relation = if s.settings.privacy_qr_strict {
        ACTIVE_CONNECTION
    } else {
        PRIVATE_RELATION
    };
    let allowed: bool = sqlx::query_scalar(&format!("SELECT {relation}"))
        .bind(&a.id)
        .bind(&owner)
        .fetch_one(&s.pool)
        .await?;
    if !allowed || owner == a.id {
        return Err(ApiError::new(403, "private_profile_not_allowed"));
    }
    let (version, packet) = stored(&s, &owner).await?;
    Ok(Json(reader_view(&owner, version, &packet)))
}
