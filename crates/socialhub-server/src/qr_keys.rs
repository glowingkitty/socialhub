//! QR signing keys of devices (docs/specs/offline-qr.md): registered once while online, used
//! to check the codes a device makes offline, revoked with the device.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits,
    security::{binary, current_device, opaque_id},
    AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{delete, post},
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use socialhub_crypto::qr;
use sqlx::PgConnection;
use std::collections::HashMap;
use std::sync::Mutex;

/// How long a registered key is accepted. Devices register a new one after [`ROTATE_DAYS`],
/// so a device that stays offline for weeks keeps working.
pub const KEY_DAYS: i64 = 90;
pub const ROTATE_DAYS: i64 = 30;
/// Active keys kept per device; registering one more revokes the oldest.
const KEYS_PER_DEVICE: i64 = 3;
/// Codes whose slot is up to this far from the server's are verified and answered with
/// `qr_clock_skew`; farther ones are simply expired.
pub const SKEW_SLOTS: i64 = 240;
const REGISTRATIONS: limits::Window = limits::Window::new(Some(5), Some(20), Some(50));

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/connections/qr-keys", post(register))
        .route("/connections/qr-keys/{id}", delete(revoke))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Register {
    public_key: String,
    tag_secret: String,
    /// A random v4 UUID the device chose when it made the key offline (it showed codes under
    /// it before registering). Without one the server picks it.
    #[serde(default)]
    key_id: Option<String>,
}

async fn register(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(input): ApiJson<Register>,
) -> Result<Json<Value>> {
    let actor = current_device(&s, &h).await?;
    binary(&json!(input.public_key), Some(32))?;
    let secret = binary(&json!(input.tag_secret), Some(32))?;
    limits::check(
        &s,
        &[limits::Subject {
            scope: "qr-key",
            who: &actor.id,
            window: &REGISTRATIONS,
        }],
        "rate_limited",
    )
    .await?;
    let device = crate::account_security::session_device(&s, &h).await?;
    let key_id = match &input.key_id {
        Some(id) => match uuid::Uuid::parse_str(id) {
            Ok(u) if u.get_version_num() == 4 && u.hyphenated().to_string() == *id => id.clone(),
            _ => return Err(ApiError::invalid("invalid_request")),
        },
        None => uuid::Uuid::new_v4().to_string(),
    };
    let now = s.now();
    let expires = now + chrono::Duration::days(KEY_DAYS);
    // A retry after a lost answer finds its own row: the same key again is a success.
    let existing: Option<(String, String, chrono::DateTime<chrono::Utc>, chrono::DateTime<chrono::Utc>)> =
        sqlx::query_as(
            "SELECT account_id, public_key, created_at, expires_at FROM qr_signing_keys WHERE key_id=$1",
        )
        .bind(&key_id)
        .fetch_optional(&s.pool)
        .await?;
    if let Some((account, public, created, expires)) = existing {
        if account != actor.id || public != input.public_key {
            return Err(ApiError::new(409, "qr_key_conflict"));
        }
        return Ok(Json(json!({
            "key_id": key_id,
            "expires_at": expires.timestamp(),
            "rotate_after": (created + chrono::Duration::days(ROTATE_DAYS)).timestamp(),
            "server_time_ms": now.timestamp_millis(),
        })));
    }
    let mut tx = s.pool.begin().await?;
    sqlx::query(
        "INSERT INTO qr_signing_keys(key_id,account_id,device_id,public_key,tag_secret,created_at,expires_at)
         VALUES($1,$2,$3,$4,$5,$6,$7)",
    )
    .bind(&key_id)
    .bind(&actor.id)
    .bind(&device)
    .bind(&input.public_key)
    .bind(&secret)
    .bind(now)
    .bind(expires)
    .execute(&mut *tx)
    .await?;
    sqlx::query(
        "UPDATE qr_signing_keys SET revoked_at=now() WHERE key_id IN (
           SELECT key_id FROM qr_signing_keys
            WHERE account_id=$1 AND device_id IS NOT DISTINCT FROM $2 AND revoked_at IS NULL
            ORDER BY created_at DESC OFFSET $3)",
    )
    .bind(&actor.id)
    .bind(&device)
    .bind(KEYS_PER_DEVICE)
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(Json(json!({
        "key_id": key_id,
        "expires_at": expires.timestamp(),
        "rotate_after": (now + chrono::Duration::days(ROTATE_DAYS)).timestamp(),
        "server_time_ms": now.timestamp_millis(),
    })))
}

async fn revoke(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let actor = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let n = sqlx::query(
        "UPDATE qr_signing_keys SET revoked_at=now() WHERE key_id=$1 AND account_id=$2 AND revoked_at IS NULL",
    )
    .bind(&id)
    .bind(&actor.id)
    .execute(&s.pool)
    .await?
    .rows_affected();
    Ok(Json(json!({"revoked": n})))
}

/// Revoke every key of a device (sign-out, device removal).
pub(crate) async fn revoke_device(conn: &mut PgConnection, device: &str) -> Result<()> {
    sqlx::query(
        "UPDATE qr_signing_keys SET revoked_at=now() WHERE device_id=$1 AND revoked_at IS NULL",
    )
    .bind(device)
    .execute(conn)
    .await?;
    Ok(())
}

/// A verified v2 code: whose it is and which key made it.
pub(crate) struct Verified {
    pub key_id: String,
    pub issuer: String,
    pub parsed: qr::Parsed,
}

/// Which registered key made `parsed`? `None` when no active key's tag matches.
async fn find(s: &AppState, parsed: &qr::Parsed, current: i64) -> Result<Option<String>> {
    if (parsed.slot - current).abs() > 1 {
        // A skewed clock: one pass over the active keys for that slot, not cached.
        let keys = active_keys(s, None).await?;
        return Ok(keys
            .into_iter()
            .find(|(_, secret)| qr::slot_tag(secret, parsed.slot) == parsed.tag)
            .map(|(id, _)| id));
    }
    if let Some(id) = s.qr_tags.get(parsed.slot, &parsed.tag) {
        return Ok(Some(id));
    }
    // Build the slot's table, or add keys registered since it was built.
    let since = s.qr_tags.built(parsed.slot);
    let started = chrono::Utc::now();
    let keys = active_keys(s, since.map(|t| t - chrono::Duration::seconds(5))).await?;
    let tags: Vec<([u8; 16], String)> = keys
        .into_iter()
        .map(|(id, secret)| (qr::slot_tag(&secret, parsed.slot), id))
        .collect();
    s.qr_tags.merge(parsed.slot, current, started, tags);
    Ok(s.qr_tags.get(parsed.slot, &parsed.tag))
}

async fn active_keys(
    s: &AppState,
    since: Option<chrono::DateTime<chrono::Utc>>,
) -> Result<Vec<(String, Vec<u8>)>> {
    Ok(sqlx::query_as(
        "SELECT key_id, tag_secret FROM qr_signing_keys
          WHERE revoked_at IS NULL AND expires_at > now() AND ($1::timestamptz IS NULL OR created_at >= $1)",
    )
    .bind(since)
    .fetch_all(&s.pool)
    .await?)
}

/// Check a v2 code: shape, key, signature and slot. Wrong or unknown codes are `404
/// unavailable` (nothing is revealed); a signed code from a clock too far off is `409
/// qr_clock_skew` with `skew_seconds` (positive: the showing device is ahead); an old one is
/// `410 connection_code_expired`.
pub(crate) async fn verify(s: &AppState, token: &str) -> Result<Verified> {
    let parsed = qr::parse(token).map_err(|_| ApiError::unavailable())?;
    let current = qr::slot_at(s.now().timestamp());
    let diff = parsed.slot - current;
    if diff.abs() > SKEW_SLOTS {
        return Err(ApiError::new(410, "connection_code_expired"));
    }
    let key_id = find(s, &parsed, current)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    let (issuer, public): (String, String) = sqlx::query_as(
        "SELECT account_id, public_key FROM qr_signing_keys
          WHERE key_id=$1 AND revoked_at IS NULL AND expires_at > now()",
    )
    .bind(&key_id)
    .fetch_optional(&s.pool)
    .await?
    .ok_or_else(ApiError::unavailable)?;
    let public = binary(&json!(public), Some(32))?;
    parsed
        .verify(&public, &key_id)
        .map_err(|_| ApiError::unavailable())?;
    if diff.abs() > 1 {
        return Err(ApiError::new(409, "qr_clock_skew").with(json!({
            "skew_seconds": diff * qr::SLOT_SECONDS,
            "server_time_ms": s.now().timestamp_millis(),
        })));
    }
    Ok(Verified {
        key_id,
        issuer,
        parsed,
    })
}

/// Per-slot lookup tables `tag → key id`, built on demand for the current slot ±1 and
/// dropped when the slot has passed. A cache only: keys are read from the database again
/// before a code is accepted, so a revoked key never passes.
#[derive(Default)]
pub struct TagCache {
    slots: Mutex<HashMap<i64, Slot>>,
}
struct Slot {
    built: chrono::DateTime<chrono::Utc>,
    tags: HashMap<[u8; 16], String>,
}
impl TagCache {
    fn get(&self, slot: i64, tag: &[u8; 16]) -> Option<String> {
        self.slots
            .lock()
            .ok()?
            .get(&slot)
            .and_then(|s| s.tags.get(tag).cloned())
    }
    fn built(&self, slot: i64) -> Option<chrono::DateTime<chrono::Utc>> {
        self.slots.lock().ok()?.get(&slot).map(|s| s.built)
    }
    fn merge(
        &self,
        slot: i64,
        current: i64,
        started: chrono::DateTime<chrono::Utc>,
        tags: Vec<([u8; 16], String)>,
    ) {
        let Ok(mut slots) = self.slots.lock() else {
            return;
        };
        slots.retain(|s, _| (s - current).abs() <= 2);
        let entry = slots.entry(slot).or_insert_with(|| Slot {
            built: started,
            tags: HashMap::new(),
        });
        entry.built = entry.built.max(started);
        entry.tags.extend(tags);
    }
}
