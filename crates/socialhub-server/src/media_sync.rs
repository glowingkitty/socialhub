//! Media sync (docs/specs/media-sync.md): the server only relays chat media.
//!
//! Devices register themselves (`POST /media/devices`) and acknowledge each chat object once it
//! is stored on the device (`POST /media/acks`). The worker deletes an object as soon as every
//! *counting* device of every current member has it: native devices (browsers never count) seen in
//! the last 30 days that existed when the object was uploaded. A member account without such a
//! device (web-only) keeps the object for the full `media::CHAT_RETENTION_DAYS`. The uploading
//! device counts as acknowledged; an own-device copy (`for_device`) waits for that device only.
use crate::api::ApiJson;
use crate::{
    error::{ApiError, Result},
    security::{current_device, opaque_id},
    state::AppState,
};
use axum::{extract::State, http::HeaderMap, Json};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::PgConnection;

/// Most object ids per acknowledgement.
const MAX_ACKS: usize = 200;
/// A device that wasn't seen for this long no longer holds back a deletion.
pub const DEVICE_ACTIVE_DAYS: i64 = 30;
/// Objects younger than this are never deleted by acknowledgement (a message may still be on its
/// way to a device that registers late).
const ACK_GRACE_MINUTES: i64 = 10;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Seen {
    device_id: String,
    native: bool,
}

/// `POST /media/devices`: this device exists (and is a native app or a browser). Cheap to repeat;
/// clients send it at most once a day.
pub(crate) async fn seen(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Seen>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&d.device_id)?;
    sqlx::query(
        "INSERT INTO media_devices(account_id,device_id,native) VALUES($1,$2,$3)
         ON CONFLICT (account_id,device_id) DO UPDATE SET last_seen=now(), native=media_devices.native OR EXCLUDED.native",
    )
    .bind(&a.id)
    .bind(&d.device_id)
    .bind(d.native)
    .execute(&s.pool)
    .await?;
    devices_json(&s, &a.id).await
}

/// `GET /media/devices`: whether this account has a native app (the web shows "Get the app to
/// keep it" until it has) and how many devices are active.
pub(crate) async fn devices(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    devices_json(&s, &a.id).await
}

async fn devices_json(s: &AppState, account: &str) -> Result<Json<Value>> {
    let (native, total): (i64, i64) = sqlx::query_as(&format!(
        "SELECT count(*) FILTER (WHERE native), count(*) FROM media_devices WHERE account_id=$1 AND last_seen > now() - interval '{DEVICE_ACTIVE_DAYS} days'"
    ))
    .bind(account)
    .fetch_one(&s.pool)
    .await?;
    Ok(Json(json!({
        "native": native > 0,
        "native_devices": native,
        "devices": total,
        "retention_days": crate::media::CHAT_RETENTION_DAYS,
    })))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Acks {
    device_id: String,
    objects: Vec<String>,
}

/// `POST /media/acks`: these chat objects are stored on this device. Only objects the account may
/// read count; others are skipped without saying why. Idempotent.
pub(crate) async fn acks(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Acks>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&d.device_id)?;
    if d.objects.is_empty() || d.objects.len() > MAX_ACKS {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut conn = s.pool.acquire().await?;
    let mut acked = 0;
    for id in &d.objects {
        opaque_id(id)?;
        let Ok(m) = crate::media::media(&mut conn, id, false).await else {
            continue;
        };
        if !matches!(m.purpose.as_str(), "chat" | "chat_file")
            || crate::media::readable(&mut conn, &m, &a).await.is_err()
        {
            continue;
        }
        acked += sqlx::query(
            "INSERT INTO media_acks(object_id,account_id,device_id) VALUES($1,$2,$3) ON CONFLICT DO NOTHING",
        )
        .bind(id)
        .bind(&a.id)
        .bind(&d.device_id)
        .execute(&mut *conn)
        .await?
        .rows_affected();
    }
    Ok(Json(json!({"acked": acked})))
}

/// Worker step: chat objects every counting device has are due now (the normal expiry pass then
/// deletes their chunks). View-once and timed media keep their own retirement rules.
pub(crate) async fn relayed(tx: &mut PgConnection) -> Result<u64> {
    let counting = format!(
        "d.native AND d.last_seen > now() - interval '{DEVICE_ACTIVE_DAYS} days' AND d.first_seen <= m.completed_at"
    );
    let sql = format!(
        "UPDATE media_objects m SET expires_at=now()
          WHERE m.purpose IN ('chat','chat_file') AND m.status='ready' AND m.expires_at > now()
            AND m.completed_at < now() - interval '{ACK_GRACE_MINUTES} minutes'
            AND NOT EXISTS (SELECT 1 FROM chat_media_retirement_objects o WHERE o.object_id=m.id)
            AND CASE WHEN m.for_device IS NOT NULL THEN
                  EXISTS (SELECT 1 FROM media_acks k WHERE k.object_id=m.id AND k.account_id=m.owner_id AND k.device_id=m.for_device)
                ELSE
                  EXISTS (SELECT 1 FROM conversation_members cm WHERE cm.conversation_id=m.conversation_id AND cm.active)
                  AND NOT EXISTS (
                    SELECT 1 FROM conversation_members cm
                     WHERE cm.conversation_id=m.conversation_id AND cm.active
                       AND NOT EXISTS (SELECT 1 FROM media_devices d WHERE d.account_id=cm.account_id AND {counting}))
                  AND NOT EXISTS (
                    SELECT 1 FROM conversation_members cm JOIN media_devices d ON d.account_id=cm.account_id
                     WHERE cm.conversation_id=m.conversation_id AND cm.active AND {counting}
                       AND NOT (cm.account_id=m.owner_id AND d.device_id IS NOT DISTINCT FROM m.owner_device)
                       AND NOT EXISTS (SELECT 1 FROM media_acks k WHERE k.object_id=m.id AND k.account_id=d.account_id AND k.device_id=d.device_id))
                END"
    );
    Ok(sqlx::query(&sql).execute(&mut *tx).await?.rows_affected())
}
