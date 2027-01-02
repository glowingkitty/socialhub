//! Device-owned chat history (docs/specs/chat-history.md). The server relays packets instead of
//! keeping history:
//!
//! - Deliveries: when a packet is accepted, the devices that should store it are snapshotted
//!   (`snapshot`); each device acknowledges a packet only after it stored it durably
//!   (`POST /chats/deliveries/ack`, bound to the session's pinned MLS device). With
//!   `chat_relay_early_delete` on, the worker ends the server's copy once every eligible device
//!   acknowledged and every recipient has a native copy or a backup (`early_delete`).
//! - Chunked encrypted blobs (`/me/chat-blobs`): resumable, digest-checked uploads used by cloud
//!   backups and new-device transfers. The server only sees ciphertext sizes and digests.
//! - Cloud backup (`/me/chat-backup`): one current pointer per account, published only after
//!   the complete ciphertext is stored; the previous backup is retired afterwards.
//! - History transfer (`/me/history-transfers`): a new device asks with a signed request carrying
//!   its ephemeral public key; a specific signed-in device approves with a signed offer; only the
//!   requesting device can download, and the blob is deleted once the import is durable.
use crate::api::ApiJson;
use crate::{
    error::{ApiError, Result},
    security::{self, binary, exact, hash, opaque_id, string, verify},
    state::{Account, AppState},
};
use axum::{
    body::Body,
    extract::{Path, State},
    http::{header, HeaderMap},
    response::Response,
    routing::{get, post, put},
    Json, Router,
};
use chrono::{DateTime, Duration, Utc};
use futures_util::StreamExt;
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use sqlx::{PgConnection, Row};

// Row shapes of single-row queries below (clippy::type_complexity).
type BlobUploadRow = (String, i64, i32, Vec<String>, String, DateTime<Utc>);
type BlobReadRow = (String, String, String, Vec<String>, DateTime<Utc>);
type ChatBackupRow = (String, DateTime<Utc>, DateTime<Utc>, Vec<String>);
type HistoryTransferRow = (String, Value, String, DateTime<Utc>, Option<Value>);

/// Most message ids in one acknowledgement.
const MAX_ACKS: usize = 500;
/// Devices not seen for this long neither receive a snapshot nor hold back a deletion.
pub(crate) const DEVICE_ACTIVE_DAYS: i64 = 30;
/// A packet is never ended early before this (a device may still be registering).
const ACK_GRACE_MINUTES: i64 = 10;
const MIN_CHUNK: i64 = 64 * 1024;
const MAX_CHUNK: i64 = 8 * 1024 * 1024;
const MAX_CHUNKS: usize = 1024;
/// Unpublished backups and unfinished transfers are collected after this.
const PENDING_HOURS: i64 = 24;
/// Open transfer requests per account.
const MAX_OPEN_TRANSFERS: i64 = 3;
/// Bytes of an X-Wing public key (ML-KEM-768 + X25519), base64 in the request.
const TRANSFER_PUBLIC_KEY: usize = 1216;

/// Fetching history also works for a paused device (`security::session`): it brings its chats up to
/// date before it takes over. Giving it away or approving a transfer needs the device in use.
pub fn router() -> Router<AppState> {
    Router::new()
        .route("/chats/deliveries/ack", post(ack))
        .route("/me/history-floors", get(floors))
        .route("/me/chat-blobs", post(blob_create))
        .route(
            "/me/chat-blobs/{blob_id}/chunks/{chunk}",
            put(chunk_upload).get(chunk_download),
        )
        .route("/me/chat-blobs/{blob_id}", get(blob_get))
        .route(
            "/me/chat-backup",
            get(backup_get).put(backup_publish).delete(backup_delete),
        )
        .route("/me/chat-backup/local", post(backup_local))
        .route("/me/chat-backup/media", get(backup_media))
        .route(
            "/me/history-transfers",
            post(transfer_request).get(transfers),
        )
        .route("/me/history-transfers/{transfer_id}", get(transfer_get))
        .route(
            "/me/history-transfers/{transfer_id}/offer",
            put(transfer_offer),
        )
        .route(
            "/me/history-transfers/{transfer_id}/decline",
            put(transfer_decline),
        )
        .route(
            "/me/history-transfers/{transfer_id}/complete",
            post(transfer_complete),
        )
}

/// The MLS device id and platform class this session is pinned to: an account's device record
/// (`account_devices.mls_device_id`), or for a guest its own account id. `None` for sessions of
/// clients from before device records.
pub(crate) async fn session_device(
    s: &AppState,
    h: &HeaderMap,
    a: &Account,
) -> Result<Option<(String, &'static str)>> {
    if a.anonymous() {
        return Ok(Some((a.id.clone(), "browser")));
    }
    let Some(token) = h
        .get("authorization")
        .and_then(|h| h.to_str().ok())
        .and_then(|h| h.strip_prefix("Bearer "))
    else {
        return Ok(None);
    };
    let row: Option<(Option<String>, String)> = sqlx::query_as(
        "SELECT d.mls_device_id, d.platform FROM login_sessions l JOIN account_devices d ON d.id=l.device_id
         WHERE l.token_hash=$1 AND l.account_id=$2 AND d.signed_out_at IS NULL",
    )
    .bind(hash(token.as_bytes()))
    .bind(&a.id)
    .fetch_optional(&s.pool)
    .await?;
    Ok(row.and_then(|(device, platform)| Some((device?, durable_class(&platform)))))
}

/// Whether a device keeps history durably: native apps and the CLI do; a browser may be evicted.
fn durable_class(platform: &str) -> &'static str {
    if platform.starts_with("web") || platform == "unknown" || platform == "watch" {
        "browser"
    } else {
        "native"
    }
}

async fn required_device(
    s: &AppState,
    h: &HeaderMap,
    a: &Account,
) -> Result<(String, &'static str)> {
    session_device(s, h, a)
        .await?
        .ok_or_else(|| ApiError::new(403, "device_unknown"))
}

/// Record who should store an accepted packet: every active device of `accounts` (or only
/// `only_device`, for a welcome). An account without such a device gets a placeholder that can
/// never be acknowledged, so its copy can't end early. The sending device already has it.
pub(crate) async fn snapshot(
    tx: &mut PgConnection,
    message: &str,
    accounts: &[String],
    only_device: Option<&str>,
    sender: Option<(&str, &str, &str)>,
) -> Result<()> {
    let (sender_account, sender_device, sender_class) = sender.unwrap_or(("", "", ""));
    sqlx::query(&format!(
        "INSERT INTO chat_deliveries(message_id,account_id,device_id,durable,acked_at)
         SELECT $1, d.account_id, d.mls_device_id,
                CASE WHEN d.account_id=$3 AND d.mls_device_id=$4 THEN $5 END,
                CASE WHEN d.account_id=$3 AND d.mls_device_id=$4 THEN now() END
         FROM account_devices d
         WHERE d.account_id=ANY($2) AND d.mls_device_id IS NOT NULL AND d.signed_out_at IS NULL
           AND d.last_seen_at > now()-interval '{DEVICE_ACTIVE_DAYS} days'
           AND ($6::text IS NULL OR d.mls_device_id=$6)
         ON CONFLICT DO NOTHING"
    ))
    .bind(message)
    .bind(accounts)
    .bind(sender_account)
    .bind(sender_device)
    .bind(sender_class)
    .bind(only_device)
    .execute(&mut *tx)
    .await?;
    // Guests (their device is the account) and accounts without an eligible device.
    sqlx::query(
        "INSERT INTO chat_deliveries(message_id,account_id,device_id,durable,acked_at)
         SELECT $1, a.id, a.id,
                CASE WHEN a.id=$3 AND a.id=$4 THEN 'browser' END,
                CASE WHEN a.id=$3 AND a.id=$4 THEN now() END
         FROM accounts a
         WHERE a.id=ANY($2) AND NOT EXISTS (SELECT 1 FROM chat_deliveries x WHERE x.message_id=$1 AND x.account_id=a.id)
         ON CONFLICT DO NOTHING",
    )
    .bind(message)
    .bind(accounts)
    .bind(sender_account)
    .bind(sender_device)
    .execute(&mut *tx)
    .await?;
    Ok(())
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Ack {
    messages: Vec<String>,
}

/// `POST /chats/deliveries/ack`: this device stored these packets durably. Idempotent; ids of
/// packets that weren't addressed to this device are ignored.
async fn ack(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Ack>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    if d.messages.is_empty() || d.messages.len() > MAX_ACKS {
        return Err(ApiError::invalid("invalid_request"));
    }
    for id in &d.messages {
        opaque_id(id)?;
    }
    let (device, class) = required_device(&s, &h, &a).await?;
    let done = sqlx::query(
        "UPDATE chat_deliveries SET acked_at=coalesce(acked_at, now()), durable=coalesce(durable, $4)
         WHERE account_id=$1 AND device_id=$2 AND message_id=ANY($3)",
    )
    .bind(&a.id)
    .bind(&device)
    .bind(&d.messages)
    .bind(class)
    .execute(&s.pool)
    .await?
    .rows_affected();
    Ok(Json(json!({"acked": done})))
}

/// `GET /me/history-floors`: per chat, the sequence up to which this account deleted it or
/// anyone cleared it for everyone. Restores and transfers apply these before merging.
async fn floors(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let rows: Vec<(String, i32)> = sqlx::query_as(
        "SELECT conversation_id, max(through) FROM (
           SELECT conversation_id, through_sequence AS through FROM chat_deletions WHERE account_id=$1
           UNION ALL
           SELECT k.conversation_id, k.through_sequence FROM chat_clears k
           JOIN conversation_members m ON m.conversation_id=k.conversation_id AND m.account_id=$1
         ) f GROUP BY conversation_id",
    )
    .bind(&a.id)
    .fetch_all(&s.pool)
    .await?;
    let floors: serde_json::Map<String, Value> =
        rows.into_iter().map(|(c, t)| (c, json!(t))).collect();
    Ok(Json(json!({"floors": floors})))
}

/// Worker (phase 2 only): end the server's copy of packets every eligible device stored, when
/// each recipient account also has an acknowledged native copy of an application message.
/// Backups don't count: a backup's time says nothing about which messages it holds (it is one
/// device's journal, maybe a browser that missed some, and a newer one replaces it), so only
/// a native acknowledgement of this very packet proves a copy outside an evictable browser. The row is only hidden
/// here (`expires_at`); the regular expiry deletes it, so legal holds apply unchanged.
pub(crate) async fn early_delete(tx: &mut PgConnection) -> Result<u64> {
    let ended = sqlx::query(&format!(
        "UPDATE chat_messages m SET expires_at=now()
         WHERE m.expires_at > now() AND m.created_at < now()-interval '{ACK_GRACE_MINUTES} minutes'
           AND EXISTS (SELECT 1 FROM chat_deliveries d WHERE d.message_id=m.id)
           AND NOT EXISTS (
             SELECT 1 FROM chat_deliveries d
             LEFT JOIN account_devices ad ON ad.account_id=d.account_id AND ad.mls_device_id=d.device_id
             WHERE d.message_id=m.id AND d.acked_at IS NULL
               AND (ad.id IS NULL OR (ad.signed_out_at IS NULL AND ad.last_seen_at > now()-interval '{DEVICE_ACTIVE_DAYS} days')))
           AND (m.kind <> 'application' OR NOT EXISTS (
             SELECT 1 FROM chat_deliveries d WHERE d.message_id=m.id
               AND NOT EXISTS (SELECT 1 FROM chat_deliveries n WHERE n.message_id=m.id AND n.account_id=d.account_id
                               AND n.acked_at IS NOT NULL AND n.durable='native')))"
    ))
    .execute(&mut *tx)
    .await?
    .rows_affected();
    Ok(ended)
}

/// Worker: delete the objects of retired, abandoned and finished blobs (never a current backup)
/// and drop expired transfer requests.
pub(crate) async fn collect(state: &AppState, tx: &mut PgConnection) -> Result<u64> {
    sqlx::query("DELETE FROM history_transfers WHERE expires_at <= now()")
        .execute(&mut *tx)
        .await?;
    let blobs: Vec<(String, i32)> = sqlx::query_as(
        "SELECT b.id, cardinality(b.chunk_digests) FROM chat_blobs b
         WHERE b.expires_at <= now() AND b.status <> 'current'
           AND NOT EXISTS (SELECT 1 FROM chat_backups p WHERE p.blob_id=b.id OR b.id = ANY(p.media_blob_ids))
         ORDER BY b.expires_at LIMIT 100 FOR UPDATE SKIP LOCKED",
    )
    .fetch_all(&mut *tx)
    .await?;
    let mut removed = 0;
    'blobs: for (id, chunks) in blobs {
        for chunk in 0..chunks {
            if state.objects.delete(&object(&id, chunk)).await.is_err() {
                continue 'blobs;
            }
        }
        sqlx::query("DELETE FROM chat_blobs WHERE id=$1")
            .bind(&id)
            .execute(&mut *tx)
            .await?;
        removed += 1;
    }
    Ok(removed)
}

fn object(blob: &str, chunk: i32) -> String {
    format!("history-{blob}-{chunk}")
}

// ---- chunked blobs ---------------------------------------------------------------------------

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct BlobCreate {
    id: String,
    purpose: String,
    size: i64,
    chunk_size: i64,
    digest: String,
    chunk_digests: Vec<String>,
    #[serde(default)]
    with_media: bool,
}

fn hex_digest(v: &str) -> Result<()> {
    if v.len() != 64
        || !v
            .bytes()
            .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
    {
        return Err(ApiError::invalid("invalid_digest"));
    }
    Ok(())
}

/// `POST /me/chat-blobs`: announce an encrypted blob (sizes and digests of its chunks). Backups
/// are checked against the plan's cap on stored ciphertext before anything is uploaded.
async fn blob_create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<BlobCreate>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    opaque_id(&d.id)?;
    hex_digest(&d.digest)?;
    for c in &d.chunk_digests {
        hex_digest(c)?;
    }
    let chunks = if d.chunk_size > 0 {
        (d.size + d.chunk_size - 1) / d.chunk_size
    } else {
        0
    };
    if d.size < 1
        || !(MIN_CHUNK..=MAX_CHUNK).contains(&d.chunk_size)
        || d.chunk_digests.len() > MAX_CHUNKS
        || chunks != d.chunk_digests.len() as i64
    {
        return Err(ApiError::invalid("invalid_blob"));
    }
    let limits = &s.settings.limits.history;
    let limit = match d.purpose.as_str() {
        "backup" if d.with_media => limits.backup_media_bytes,
        "backup" => limits.backup_bytes,
        // One photo or file of the cloud backup; the total is checked here and at publish.
        "backup-media" => limits.backup_media_bytes,
        "transfer" => limits.transfer_bytes,
        _ => return Err(ApiError::invalid("invalid_blob")),
    };
    if d.size > limit {
        return Err(ApiError::new(413, "history_quota_exceeded"));
    }
    let mut tx = s.pool.begin().await?;
    sqlx::query("SELECT id FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(&a.id)
        .fetch_one(&mut *tx)
        .await?;
    let existing: Option<(String, i64, String, String)> =
        sqlx::query_as("SELECT owner_id,size,digest,purpose FROM chat_blobs WHERE id=$1")
            .bind(&d.id)
            .fetch_optional(&mut *tx)
            .await?;
    if let Some((owner, size, digest, purpose)) = existing {
        // A resumed upload announces the same blob again.
        if owner != a.id || size != d.size || digest != d.digest || purpose != d.purpose {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
        return blob_json(&mut tx, &d.id).await;
    }
    if d.purpose == "backup-media" {
        // Bounded storage: everything not yet collected counts against the media cap.
        let held: i64 = sqlx::query_scalar(
            "SELECT coalesce(sum(size),0)::bigint FROM chat_blobs WHERE owner_id=$1 AND purpose='backup-media' AND status <> 'retired' AND expires_at > now()",
        )
        .bind(&a.id)
        .fetch_one(&mut *tx)
        .await?;
        if held + d.size > limit {
            return Err(ApiError::new(413, "history_quota_exceeded"));
        }
    } else if d.purpose == "backup" {
        // One upload at a time: an earlier unfinished backup is abandoned (never the current).
        sqlx::query(
            "UPDATE chat_blobs SET status='retired', expires_at=now() WHERE owner_id=$1 AND purpose='backup' AND status IN ('pending','ready')",
        )
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    } else {
        let open: i64 = sqlx::query_scalar(
            "SELECT count(*) FROM chat_blobs WHERE owner_id=$1 AND purpose='transfer' AND expires_at > now()",
        )
        .bind(&a.id)
        .fetch_one(&mut *tx)
        .await?;
        if open >= MAX_OPEN_TRANSFERS {
            return Err(ApiError::new(429, "too_many_transfers"));
        }
    }
    sqlx::query(&format!(
        "INSERT INTO chat_blobs(id,owner_id,purpose,size,chunk_size,digest,chunk_digests,with_media,expires_at)
         VALUES($1,$2,$3,$4,$5,$6,$7,$8,now()+interval '{PENDING_HOURS} hours')"
    ))
    .bind(&d.id)
    .bind(&a.id)
    .bind(&d.purpose)
    .bind(d.size)
    .bind(d.chunk_size as i32)
    .bind(&d.digest)
    .bind(&d.chunk_digests)
    .bind(d.with_media)
    .execute(&mut *tx)
    .await?;
    let out = blob_json(&mut tx, &d.id).await?;
    tx.commit().await?;
    Ok(out)
}

async fn blob_json(conn: &mut PgConnection, id: &str) -> Result<Json<Value>> {
    let row = sqlx::query(
        "SELECT b.*, coalesce((SELECT array_agg(c.chunk ORDER BY c.chunk) FROM chat_blob_chunks c WHERE c.blob_id=b.id), '{}') AS received
         FROM chat_blobs b WHERE b.id=$1",
    )
    .bind(id)
    .fetch_one(&mut *conn)
    .await?;
    Ok(Json(json!({
        "id": row.get::<String,_>("id"),
        "purpose": row.get::<String,_>("purpose"),
        "size": row.get::<i64,_>("size"),
        "chunk_size": row.get::<i32,_>("chunk_size"),
        "digest": row.get::<String,_>("digest"),
        "chunk_digests": row.get::<Vec<String>,_>("chunk_digests"),
        "with_media": row.get::<bool,_>("with_media"),
        "status": row.get::<String,_>("status"),
        "received": row.get::<Vec<i32>,_>("received"),
    })))
}

/// `GET /me/chat-blobs/{id}`: the blob and which chunks arrived (to resume an upload).
async fn blob_get(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::session(&s, &h).await?;
    opaque_id(&id)?;
    let mut conn = s.pool.acquire().await?;
    let owner: Option<String> = sqlx::query_scalar("SELECT owner_id FROM chat_blobs WHERE id=$1")
        .bind(&id)
        .fetch_optional(&mut *conn)
        .await?;
    if owner.as_deref() != Some(a.id.as_str()) {
        return Err(ApiError::unavailable());
    }
    blob_json(&mut conn, &id).await
}

/// `PUT /me/chat-blobs/{id}/chunks/{n}`: one chunk; its SHA-256 must match the announcement.
async fn chunk_upload(
    State(s): State<AppState>,
    Path((id, chunk)): Path<(String, i32)>,
    h: HeaderMap,
    body: Body,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let row: Option<BlobUploadRow> = sqlx::query_as(
        "SELECT owner_id,size,chunk_size,chunk_digests,status,expires_at FROM chat_blobs WHERE id=$1 FOR UPDATE",
    )
    .bind(&id)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((owner, size, chunk_size, digests, status, expires)) = row else {
        return Err(ApiError::unavailable());
    };
    if owner != a.id {
        return Err(ApiError::unavailable());
    }
    if status != "pending" || expires <= Utc::now() {
        return Err(ApiError::new(409, "blob_closed"));
    }
    let Some(expected) = usize::try_from(chunk).ok().and_then(|i| digests.get(i)) else {
        return Err(ApiError::invalid("invalid_chunk"));
    };
    let length = (size - chunk as i64 * chunk_size as i64).min(chunk_size as i64) as usize;
    let mut stream = body.into_data_stream();
    let mut data = Vec::with_capacity(length);
    while let Some(part) = stream.next().await {
        let part = part.map_err(|_| ApiError::invalid("object_integrity_failed"))?;
        if data.len() + part.len() > length {
            return Err(ApiError::new(413, "object_too_large"));
        }
        data.extend_from_slice(&part);
    }
    if data.len() != length || hex::encode(Sha256::digest(&data)) != *expected {
        return Err(ApiError::invalid("object_integrity_failed"));
    }
    s.objects.put(&object(&id, chunk), &data).await?;
    sqlx::query("INSERT INTO chat_blob_chunks(blob_id,chunk) VALUES($1,$2) ON CONFLICT DO NOTHING")
        .bind(&id)
        .bind(chunk)
        .execute(&mut *tx)
        .await?;
    let received: i64 =
        sqlx::query_scalar("SELECT count(*) FROM chat_blob_chunks WHERE blob_id=$1")
            .bind(&id)
            .fetch_one(&mut *tx)
            .await?;
    let ready = received as usize == digests.len();
    if ready {
        sqlx::query("UPDATE chat_blobs SET status='ready' WHERE id=$1")
            .bind(&id)
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await?;
    Ok(Json(json!({"received": received, "ready": ready})))
}

/// `GET /me/chat-blobs/{id}/chunks/{n}`: a backup chunk for any device of the account; a
/// transfer chunk only for the device that requested the transfer.
async fn chunk_download(
    State(s): State<AppState>,
    Path((id, chunk)): Path<(String, i32)>,
    h: HeaderMap,
) -> Result<Response> {
    let a = security::session(&s, &h).await?;
    opaque_id(&id)?;
    let mut conn = s.pool.acquire().await?;
    let row: Option<BlobReadRow> = sqlx::query_as(
        "SELECT owner_id,purpose,status,chunk_digests,expires_at FROM chat_blobs WHERE id=$1",
    )
    .bind(&id)
    .fetch_optional(&mut *conn)
    .await?;
    let Some((owner, purpose, status, digests, expires)) = row else {
        return Err(ApiError::unavailable());
    };
    if owner != a.id || status == "pending" || chunk < 0 || chunk as usize >= digests.len() {
        return Err(ApiError::unavailable());
    }
    if status == "retired" || (status != "current" && expires <= Utc::now()) {
        return Err(ApiError::new(410, "expired"));
    }
    if purpose == "transfer" {
        let (device, _) = required_device(&s, &h, &a).await?;
        let allowed: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM history_transfers WHERE blob_id=$1 AND account_id=$2 AND to_device=$3 AND status='approved')",
        )
        .bind(&id)
        .bind(&a.id)
        .bind(&device)
        .fetch_one(&mut *conn)
        .await?;
        if !allowed {
            return Err(ApiError::unavailable());
        }
    }
    let bytes = s.objects.get(&object(&id, chunk)).await?;
    Ok(Response::builder()
        .header(header::CONTENT_TYPE, "application/octet-stream")
        .body(Body::from(bytes))
        .expect("binary response"))
}

// ---- cloud backup ----------------------------------------------------------------------------

async fn backup_json(conn: &mut PgConnection, s: &AppState, account: &str) -> Result<Json<Value>> {
    let current: Option<ChatBackupRow> = sqlx::query_as(
        "SELECT blob_id, covered_through, published_at, media_blob_ids FROM chat_backups WHERE account_id=$1",
    )
    .bind(account)
    .fetch_optional(&mut *conn)
    .await?;
    let local: Option<DateTime<Utc>> =
        sqlx::query_scalar("SELECT covered_through FROM chat_backup_coverage WHERE account_id=$1")
            .bind(account)
            .fetch_optional(&mut *conn)
            .await?;
    let limits = &s.settings.limits.history;
    let backup = match current {
        Some((blob, covered, published, media)) => {
            let Json(mut b) = blob_json(conn, &blob).await?;
            b["covered_through"] = json!(covered.to_rfc3339());
            b["published_at"] = json!(published.to_rfc3339());
            let (count, bytes): (i64, i64) = sqlx::query_as(
                "SELECT count(*), coalesce(sum(size),0)::bigint FROM chat_blobs WHERE id = ANY($1)",
            )
            .bind(&media)
            .fetch_one(&mut *conn)
            .await?;
            b["media"] = json!({"count": count, "bytes": bytes});
            b["total_bytes"] = json!(b["size"].as_i64().unwrap_or(0) + bytes);
            b
        }
        None => Value::Null,
    };
    Ok(Json(json!({
        "backup": backup,
        "local_covered_through": local.map(|t| t.to_rfc3339()),
        "limits": {"messages": limits.backup_bytes, "media": limits.backup_media_bytes},
    })))
}

/// `GET /me/chat-backup`: the current cloud backup (or null) and the caps.
async fn backup_get(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::session(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    backup_json(&mut conn, &s, &a.id).await
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Publish {
    blob_id: String,
    covered_through: DateTime<Utc>,
    /// Photos and files included (opt-in). Off: the backup holds messages only.
    #[serde(default)]
    with_media: bool,
    /// The media blobs of this backup; absent with `with_media` keeps the current set (a browser
    /// has no full files to add).
    #[serde(default)]
    media: Option<Vec<String>>,
}

fn coverage(at: DateTime<Utc>) -> Result<DateTime<Utc>> {
    let now = Utc::now();
    if at > now + Duration::minutes(5) || at < now - Duration::days(366) {
        return Err(ApiError::invalid("invalid_coverage"));
    }
    Ok(at.min(now))
}

/// `PUT /me/chat-backup`: make a complete backup blob the current one; the previous backup is
/// retired only now, so a failed upload never leaves the account without one.
async fn backup_publish(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Publish>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&d.blob_id)?;
    let covered = coverage(d.covered_through)?;
    let mut tx = s.pool.begin().await?;
    let blob: Option<(String, String, String)> =
        sqlx::query_as("SELECT owner_id,purpose,status FROM chat_blobs WHERE id=$1 FOR UPDATE")
            .bind(&d.blob_id)
            .fetch_optional(&mut *tx)
            .await?;
    match blob {
        Some((owner, purpose, status)) if owner == a.id && purpose == "backup" => {
            match status.as_str() {
                "ready" | "current" => {}
                "pending" => return Err(ApiError::new(409, "upload_pending")),
                _ => return Err(ApiError::new(410, "expired")),
            }
        }
        _ => return Err(ApiError::unavailable()),
    }
    let previous: Option<(String, Vec<String>)> = sqlx::query_as(
        "SELECT blob_id, media_blob_ids FROM chat_backups WHERE account_id=$1 FOR UPDATE",
    )
    .bind(&a.id)
    .fetch_optional(&mut *tx)
    .await?;
    let (previous, previous_media) = match previous {
        Some((blob, media)) => (Some(blob), media),
        None => (None, vec![]),
    };
    // The media this backup keeps: the ones sent (each a finished blob of this account), or the
    // current set when none were sent; nothing without media.
    let wanted: Vec<String> = match (d.with_media, d.media) {
        (false, _) => vec![],
        (true, None) => previous_media.clone(),
        (true, Some(ids)) => {
            if ids.len() > 100_000 {
                return Err(ApiError::invalid("invalid_blob"));
            }
            for id in &ids {
                opaque_id(id)?;
            }
            ids
        }
    };
    let found: Vec<(String, i64)> = sqlx::query_as(
        "SELECT id, size FROM chat_blobs WHERE id = ANY($1) AND owner_id=$2 AND purpose='backup-media'
           AND (status='current' OR (status='ready' AND expires_at > now()))",
    )
    .bind(&wanted)
    .bind(&a.id)
    .fetch_all(&mut *tx)
    .await?;
    let media: Vec<String> = wanted
        .iter()
        .filter(|id| found.iter().any(|(f, _)| f == *id))
        .cloned()
        .collect();
    let dropped: Vec<&String> = wanted.iter().filter(|id| !media.contains(id)).collect();
    let messages: i64 = sqlx::query_scalar("SELECT size FROM chat_blobs WHERE id=$1")
        .bind(&d.blob_id)
        .fetch_one(&mut *tx)
        .await?;
    let limits = &s.settings.limits.history;
    let total = messages + found.iter().map(|(_, size)| size).sum::<i64>();
    let cap = if d.with_media {
        limits.backup_media_bytes
    } else {
        limits.backup_bytes
    };
    if total > cap {
        return Err(ApiError::new(413, "history_quota_exceeded"));
    }
    sqlx::query(
        "UPDATE chat_blobs SET status='current', expires_at=now()+interval '100 years' WHERE id = ANY($1) AND owner_id=$2",
    )
    .bind(&media)
    .bind(&a.id)
    .execute(&mut *tx)
    .await?;
    sqlx::query(
        "UPDATE chat_blobs SET status='current', expires_at=now()+interval '100 years' WHERE id=$1",
    )
    .bind(&d.blob_id)
    .execute(&mut *tx)
    .await?;
    sqlx::query(
        "INSERT INTO chat_backups(account_id,blob_id,covered_through,published_at,media_blob_ids) VALUES($1,$2,$3,now(),$4)
         ON CONFLICT(account_id) DO UPDATE SET blob_id=EXCLUDED.blob_id, covered_through=EXCLUDED.covered_through,
           published_at=now(), media_blob_ids=EXCLUDED.media_blob_ids",
    )
    .bind(&a.id)
    .bind(&d.blob_id)
    .bind(covered)
    .bind(&media)
    .execute(&mut *tx)
    .await?;
    sqlx::query("UPDATE chat_blobs SET with_media=$2 WHERE id=$1")
        .bind(&d.blob_id)
        .bind(d.with_media)
        .execute(&mut *tx)
        .await?;
    if let Some(old) = previous.filter(|old| *old != d.blob_id) {
        sqlx::query("UPDATE chat_blobs SET status='retired', expires_at=now() WHERE id=$1")
            .bind(old)
            .execute(&mut *tx)
            .await?;
    }
    // Media the new backup no longer uses goes only now, after the new pointer is in place.
    let unused: Vec<&String> = previous_media
        .iter()
        .filter(|id| !media.contains(id))
        .collect();
    sqlx::query(
        "UPDATE chat_blobs SET status='retired', expires_at=now() WHERE id = ANY($1) AND owner_id=$2 AND purpose='backup-media'",
    )
    .bind(&unused)
    .bind(&a.id)
    .execute(&mut *tx)
    .await?;
    let Json(mut out) = backup_json(&mut tx, &s, &a.id).await?;
    out["dropped"] = json!(dropped);
    tx.commit().await?;
    Ok(Json(out))
}

/// `DELETE /me/chat-backup`: turn cloud backup off; the objects are deleted by the worker.
async fn backup_delete(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let blob: Option<String> =
        sqlx::query_scalar("DELETE FROM chat_backups WHERE account_id=$1 RETURNING blob_id")
            .bind(&a.id)
            .fetch_optional(&mut *tx)
            .await?;
    sqlx::query(
        "UPDATE chat_blobs SET status='retired', expires_at=now()
          WHERE owner_id=$1 AND (purpose='backup-media' OR (purpose='backup' AND (id=$2 OR status IN ('pending','ready'))))",
    )
    .bind(&a.id)
    .bind(blob)
    .execute(&mut *tx)
    .await?;
    let out = backup_json(&mut tx, &s, &a.id).await?;
    tx.commit().await?;
    Ok(out)
}

/// `GET /me/chat-backup/media`: the photos and files of the current cloud backup, as blobs to
/// download (sizes and digests; which message each belongs to is sealed inside it).
async fn backup_media(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let rows = sqlx::query(
        "SELECT b.id, b.size, b.digest, b.chunk_digests FROM chat_backups p
           JOIN chat_blobs b ON b.id = ANY(p.media_blob_ids) AND b.owner_id=p.account_id AND b.status='current'
          WHERE p.account_id=$1 ORDER BY b.created_at DESC",
    )
    .bind(&a.id)
    .fetch_all(&mut *conn)
    .await?;
    let items: Vec<Value> = rows
        .iter()
        .map(|row| {
            json!({
                "id": row.get::<String,_>("id"),
                "size": row.get::<i64,_>("size"),
                "digest": row.get::<String,_>("digest"),
                "chunk_digests": row.get::<Vec<String>,_>("chunk_digests"),
            })
        })
        .collect();
    Ok(Json(json!({"media": items})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct LocalBackup {
    covered_through: DateTime<Utc>,
}

/// `POST /me/chat-backup/local`: the user saved an encrypted backup file (and its key) on their
/// own. The server can't see it; the confirmation only lets packets end early for this account.
async fn backup_local(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<LocalBackup>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let covered = coverage(d.covered_through)?;
    sqlx::query(
        "INSERT INTO chat_backup_coverage(account_id,covered_through,updated_at) VALUES($1,$2,now())
         ON CONFLICT(account_id) DO UPDATE SET covered_through=greatest(chat_backup_coverage.covered_through,EXCLUDED.covered_through), updated_at=now()",
    )
    .bind(&a.id)
    .bind(covered)
    .execute(&s.pool)
    .await?;
    let mut conn = s.pool.acquire().await?;
    backup_json(&mut conn, &s, &a.id).await
}

// ---- new-device history transfer ---------------------------------------------------------------

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Signed {
    message: Value,
    signature: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct TransferRequest {
    packet: Signed,
}

/// `POST /me/history-transfers`: a new device asks for history. The request is signed with the
/// account key and names this session's device and its ephemeral public key, so the server can
/// neither redirect it nor substitute a key.
async fn transfer_request(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<TransferRequest>,
) -> Result<Json<Value>> {
    let a = security::session(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let (device, _) = required_device(&s, &h, &a).await?;
    let m = &d.packet.message;
    if !exact(
        m,
        &[
            "purpose",
            "account_id",
            "transfer_id",
            "device_id",
            "platform",
            "public_key",
            "created_at",
        ],
    ) || m["purpose"] != "history-transfer-request"
        || m["account_id"] != a.id
        || m["device_id"] != device
    {
        return Err(ApiError::invalid("invalid_transfer"));
    }
    let id = opaque_id(string(m, "transfer_id")?)?.to_owned();
    binary(&m["public_key"], Some(TRANSFER_PUBLIC_KEY))?;
    let platform = string(m, "platform")?;
    if platform.is_empty() || platform.len() > 24 {
        return Err(ApiError::invalid("invalid_transfer"));
    }
    verify(&a.signing_public_key, m, &d.packet.signature)?;
    let mut tx = s.pool.begin().await?;
    sqlx::query("SELECT id FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(&a.id)
        .fetch_one(&mut *tx)
        .await?;
    let existing: Option<Value> =
        sqlx::query_scalar("SELECT request FROM history_transfers WHERE id=$1")
            .bind(&id)
            .fetch_optional(&mut *tx)
            .await?;
    let packet = json!({"message": m, "signature": d.packet.signature});
    if let Some(old) = existing {
        if old != packet {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
    } else {
        let open: i64 = sqlx::query_scalar(
            "SELECT count(*) FROM history_transfers WHERE account_id=$1 AND status IN ('requested','approved') AND expires_at > now()",
        )
        .bind(&a.id)
        .fetch_one(&mut *tx)
        .await?;
        if open >= MAX_OPEN_TRANSFERS {
            return Err(ApiError::new(429, "too_many_transfers"));
        }
        sqlx::query(&format!(
            "INSERT INTO history_transfers(id,account_id,to_device,platform,request,expires_at)
             VALUES($1,$2,$3,$4,$5,now()+interval '{PENDING_HOURS} hours')"
        ))
        .bind(&id)
        .bind(&a.id)
        .bind(&device)
        .bind(platform)
        .bind(&packet)
        .execute(&mut *tx)
        .await?;
    }
    let out = transfer_json(&mut tx, &a.id, &id, &device).await?;
    tx.commit().await?;
    Ok(Json(out))
}

async fn transfer_json(
    conn: &mut PgConnection,
    account: &str,
    id: &str,
    device: &str,
) -> Result<Value> {
    let row = sqlx::query(
        "SELECT * FROM history_transfers WHERE id=$1 AND account_id=$2 AND expires_at > now()",
    )
    .bind(id)
    .bind(account)
    .fetch_optional(&mut *conn)
    .await?
    .ok_or_else(ApiError::unavailable)?;
    Ok(transfer_value(&row, device))
}

fn transfer_value(row: &sqlx::postgres::PgRow, device: &str) -> Value {
    let to: String = row.get("to_device");
    json!({
        "id": row.get::<String,_>("id"),
        "to_device": to,
        "mine": to == device,
        "platform": row.get::<String,_>("platform"),
        "request": row.get::<Value,_>("request"),
        "from_device": row.get::<Option<String>,_>("from_device"),
        "offer": row.get::<Option<Value>,_>("offer"),
        "status": row.get::<String,_>("status"),
        "created_at": row.get::<DateTime<Utc>,_>("created_at").to_rfc3339(),
        "expires_at": row.get::<DateTime<Utc>,_>("expires_at").to_rfc3339(),
    })
}

/// `GET /me/history-transfers`: this account's open transfers. Other devices show the requests
/// (`mine: false`, `status: requested`) for approval; the requester follows its own.
async fn transfers(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let device = session_device(&s, &h, &a)
        .await?
        .map(|d| d.0)
        .unwrap_or_default();
    let rows = sqlx::query(
        "SELECT * FROM history_transfers WHERE account_id=$1 AND expires_at > now() AND status IN ('requested','approved') ORDER BY created_at",
    )
    .bind(&a.id)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(
        json!({"transfers": rows.iter().map(|r| transfer_value(r, &device)).collect::<Vec<_>>()}),
    ))
}

async fn transfer_get(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::session(&s, &h).await?;
    opaque_id(&id)?;
    let device = session_device(&s, &h, &a)
        .await?
        .map(|d| d.0)
        .unwrap_or_default();
    let mut conn = s.pool.acquire().await?;
    Ok(Json(transfer_json(&mut conn, &a.id, &id, &device).await?))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct TransferOffer {
    packet: Signed,
}

/// `PUT /me/history-transfers/{id}/offer`: the device the user approved the transfer on hands
/// over the complete blob, with the transfer key sealed to the requester's ephemeral key.
async fn transfer_offer(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<TransferOffer>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&id)?;
    let (device, _) = required_device(&s, &h, &a).await?;
    let m = &d.packet.message;
    if !exact(
        m,
        &[
            "purpose",
            "account_id",
            "transfer_id",
            "from_device",
            "to_device",
            "request_digest",
            "blob_id",
            "grant",
            "created_at",
        ],
    ) || m["purpose"] != "history-transfer-offer"
        || m["account_id"] != a.id
        || m["transfer_id"] != id
        || m["from_device"] != device
        || !m["grant"].is_object()
    {
        return Err(ApiError::invalid("invalid_transfer"));
    }
    let blob = opaque_id(string(m, "blob_id")?)?.to_owned();
    verify(&a.signing_public_key, m, &d.packet.signature)?;
    let mut tx = s.pool.begin().await?;
    let row: Option<HistoryTransferRow> = sqlx::query_as(
        "SELECT to_device, request, status, expires_at, offer FROM history_transfers WHERE id=$1 AND account_id=$2 FOR UPDATE",
    )
    .bind(&id)
    .bind(&a.id)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((to, request, status, expires, offer)) = row else {
        return Err(ApiError::unavailable());
    };
    let packet = json!({"message": m, "signature": d.packet.signature});
    if status == "approved" && offer.as_ref() == Some(&packet) {
        let out = transfer_json(&mut tx, &a.id, &id, &device).await?;
        tx.commit().await?;
        return Ok(Json(out));
    }
    if status != "requested" || expires <= Utc::now() {
        return Err(ApiError::new(409, "transfer_closed"));
    }
    if to == device || m["to_device"] != to || m["request_digest"] != security::digest(&request) {
        return Err(ApiError::invalid("invalid_transfer"));
    }
    let ready: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM chat_blobs WHERE id=$1 AND owner_id=$2 AND purpose='transfer' AND status='ready')",
    )
    .bind(&blob)
    .bind(&a.id)
    .fetch_one(&mut *tx)
    .await?;
    if !ready {
        return Err(ApiError::new(409, "upload_pending"));
    }
    sqlx::query(
        "UPDATE history_transfers SET status='approved', from_device=$2, offer=$3, blob_id=$4 WHERE id=$1",
    )
    .bind(&id)
    .bind(&device)
    .bind(&packet)
    .bind(&blob)
    .execute(&mut *tx)
    .await?;
    // The blob lives as long as the request it answers.
    sqlx::query("UPDATE chat_blobs SET expires_at=$2 WHERE id=$1")
        .bind(&blob)
        .bind(expires)
        .execute(&mut *tx)
        .await?;
    let out = transfer_json(&mut tx, &a.id, &id, &device).await?;
    tx.commit().await?;
    Ok(Json(out))
}

/// `PUT /me/history-transfers/{id}/decline`: any device of the account turns a request down
/// (the requester cancels its own the same way).
async fn transfer_decline(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::session(&s, &h).await?;
    opaque_id(&id)?;
    finish(&s, &a, &id, "declined", None).await
}

/// `POST /me/history-transfers/{id}/complete`: the requester imported the history durably; the
/// blob is deleted now instead of at expiry.
async fn transfer_complete(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::session(&s, &h).await?;
    opaque_id(&id)?;
    let (device, _) = required_device(&s, &h, &a).await?;
    finish(&s, &a, &id, "complete", Some(&device)).await
}

async fn finish(
    s: &AppState,
    a: &Account,
    id: &str,
    status: &str,
    device: Option<&str>,
) -> Result<Json<Value>> {
    let mut tx = s.pool.begin().await?;
    let blob: Option<Option<String>> = sqlx::query_scalar(
        "UPDATE history_transfers SET status=$3, expires_at=least(expires_at, now()+interval '1 hour')
         WHERE id=$1 AND account_id=$2 AND ($4::text IS NULL OR to_device=$4) RETURNING blob_id",
    )
    .bind(id)
    .bind(&a.id)
    .bind(status)
    .bind(device)
    .fetch_optional(&mut *tx)
    .await?;
    let Some(blob) = blob else {
        return Err(ApiError::unavailable());
    };
    if let Some(blob) = blob {
        sqlx::query("UPDATE chat_blobs SET status='retired', expires_at=now() WHERE id=$1")
            .bind(blob)
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await?;
    Ok(Json(json!({"status": status})))
}
