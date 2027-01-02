//! Chunked, end-to-end encrypted media for chats and private posts.
//!
//! Clients encrypt every 1 MiB plaintext chunk separately (`socialhub_crypto::stream`) and upload
//! the ciphertext chunks one by one, in any order, with retries: a chunk that already arrived
//! with the same digest is acknowledged again, a different one is rejected. `complete` checks
//! that every chunk is present. Readers fetch single chunks, so playback can seek and downloads
//! can resume. The server never sees keys, nonces, MIME types, file names or plaintext digests.
//!
//! Retention: chat media is relayed until every device has it, 30 days at most (media_sync.rs); private-post media
//! lives as long as the post, unfinished uploads and post media never attached to a post expire
//! after one day. See docs/specs/media.md.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::{current_device, opaque_id},
    state::AppState,
};
use axum::{
    body::Body,
    extract::{Path, State},
    http::{header, HeaderMap, StatusCode},
    response::Response,
    routing::{get, post, put},
    Json, Router,
};
use chrono::{DateTime, Duration, Utc};
use futures_util::StreamExt;
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use socialhub_crypto::stream::{CHUNK_SIZE, TAG};
use sqlx::{FromRow, PgConnection};

/// Largest encrypted object: 2 GiB of plaintext plus chunk tags. Daily upload allowances
/// (1/4/10 GiB for free/basic/creator) still apply on top.
pub const MAX_PLAINTEXT: i64 = 2 * 1024 * 1024 * 1024;
/// Longest a chat object waits for devices that never fetch it (docs/specs/media-sync.md); it is
/// deleted sooner once every counting device acknowledged it (`media_sync`).
pub const CHAT_RETENTION_DAYS: i64 = 30;
/// Disappearing messages: time added to an attachment's `expires_in` hint, because the object
/// is created (and uploaded) before its message is sent and the message's timer starts then.
pub const DISAPPEARING_UPLOAD_GRACE_SECS: i64 = 3600;

/// Expiry of a chat attachment created now: the 30-day chat retention, or sooner with a
/// disappearing-messages hint (`expires_in` seconds plus the upload grace). `invalid_expiry`
/// for a hint outside 1..=30 days.
/// `days`: the sender's plan may keep it for a shorter time (`quota::chat_files`).
pub fn chat_expiry(
    now: DateTime<Utc>,
    expires_in: Option<i64>,
    days: Option<i64>,
) -> Result<DateTime<Utc>> {
    let days = days.map_or(CHAT_RETENTION_DAYS, |d| d.clamp(1, CHAT_RETENTION_DAYS));
    let retention = Duration::days(days);
    Ok(match expires_in {
        None => now + retention,
        Some(v) if (1..=crate::chat::MAX_EXPIRES_IN).contains(&v) => {
            now + retention.min(Duration::seconds(v + DISAPPEARING_UPLOAD_GRACE_SECS))
        }
        Some(_) => return Err(ApiError::invalid("invalid_expiry")),
    })
}
const MAX_CHUNK: usize = CHUNK_SIZE + TAG;
const MAX_POST_MEDIA: usize = 20;

/// Encrypted bytes an account may upload per UTC day, by its own plan (1/4/10 GiB; `basic` is
/// Plus and `creator` Pro).
pub fn daily_upload_allowance(a: &crate::state::Account) -> i64 {
    use crate::limits::Plan;
    let gib = match Plan::from_column(&a.plan) {
        Plan::Free => 1,
        Plan::Plus => 4,
        Plan::Pro | Plan::Max => 10,
    };
    gib * 1024_i64.pow(3)
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/media", post(create))
        .route("/media/ai-check", post(ai_check))
        .route(
            "/media/devices",
            post(crate::media_sync::seen).get(crate::media_sync::devices),
        )
        .route("/media/acks", post(crate::media_sync::acks))
        .route("/media/{id}", get(status).delete(discard))
        .route("/media/{id}/complete", post(complete))
        .route("/media/{id}/chunks/{index}", put(upload).get(download))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct MediaCreate {
    id: String,
    purpose: String,
    #[serde(default)]
    conversation_id: Option<String>,
    size: i64,
    chunk_count: i32,
    /// Chat media of a disappearing message: its timer in seconds (see `chat_expiry`).
    #[serde(default)]
    expires_in: Option<i64>,
    /// The uploading device (`media_sync`): it keeps the original, so it counts as acknowledged.
    #[serde(default)]
    device_id: Option<String>,
    /// An own-device copy (refill or transfer) for this one device of the owner.
    #[serde(default)]
    for_device: Option<String>,
}
#[derive(FromRow)]
pub(crate) struct Media {
    pub(crate) id: String,
    pub(crate) owner_id: String,
    pub(crate) purpose: String,
    pub(crate) conversation_id: Option<String>,
    pub(crate) size: i64,
    pub(crate) chunk_count: i32,
    pub(crate) status: String,
    pub(crate) expires_at: Option<DateTime<Utc>>,
}
fn chunk_storage_key(id: &str, index: i32) -> String {
    format!("media-{id}-{index:06}")
}
fn expected_chunks(size: i64) -> Option<i32> {
    // size = plaintext + chunks * TAG with every chunk but the last exactly CHUNK_SIZE.
    let per = MAX_CHUNK as i64;
    let full = size / per;
    let rest = size % per;
    let count = if rest == 0 { full } else { full + 1 };
    if size < TAG as i64 || (rest != 0 && rest < TAG as i64) {
        return None;
    }
    i32::try_from(count.max(1)).ok()
}
pub(crate) async fn media(conn: &mut PgConnection, id: &str, lock: bool) -> Result<Media> {
    opaque_id(id)?;
    let sql = if lock {
        "SELECT * FROM media_objects WHERE id=$1 FOR UPDATE"
    } else {
        "SELECT * FROM media_objects WHERE id=$1"
    };
    sqlx::query_as(sql)
        .bind(id)
        .fetch_optional(conn)
        .await?
        .ok_or_else(ApiError::unavailable)
}
/// Who may read: the owner, current chat members, or readers of a published private post that
/// references the object (the post's own audience rule).
pub(crate) async fn readable(
    conn: &mut PgConnection,
    m: &Media,
    viewer: &crate::state::Account,
) -> Result<()> {
    // Guests read what is shared with them like accounts do: chat media, the private picture and
    // background of their connections (a QR scan in person) and posts they hold a key for (Marco,
    // 6 Dec 2026: a guest scanner saw the generated placeholder instead of the private picture).
    // The checks below apply to everyone; guests still cannot upload.
    let reader = viewer.id.as_str();
    if m.owner_id == reader {
        if m.purpose == "chat" {
            crate::chat_media_retirement::check_read(conn, &m.id, reader).await?;
        }
        return Ok(());
    }
    match m.purpose.as_str() {
        // A group photo (docs/specs/group-chats.md): the group's current members.
        "chat" | "chat_file" | "group" => {
            let chat = m
                .conversation_id
                .as_deref()
                .ok_or_else(ApiError::unavailable)?;
            crate::chat::member(conn, chat, reader, false).await?;
            if m.purpose == "chat" {
                crate::chat_media_retirement::check_read(conn, &m.id, reader).await?;
            }
            Ok(())
        }
        "post" => {
            let posts: Vec<String> =
                sqlx::query_scalar("SELECT post_id FROM post_media WHERE object_id=$1")
                    .bind(&m.id)
                    .fetch_all(&mut *conn)
                    .await?;
            for id in posts {
                if let Some(p) = crate::social::fetch_post(conn, &id).await? {
                    if crate::social::published(&p) && crate::social::body(conn, &p, reader).await?
                    {
                        return Ok(());
                    }
                }
            }
            Err(ApiError::unavailable())
        }
        // A private profile image: the owner's active connections (the key is in their card).
        "profile" => {
            if crate::social::connected(conn, &m.owner_id, reader).await?
                && !crate::profile_pictures::hidden_media(conn, &m.id, reader, &m.owner_id).await?
            {
                Ok(())
            } else {
                Err(ApiError::unavailable())
            }
        }
        _ => Err(ApiError::unavailable()),
    }
}
fn live(m: &Media) -> Result<()> {
    if m.status == "expired" || m.expires_at.is_some_and(|e| e <= Utc::now()) {
        return Err(ApiError::new(410, "expired"));
    }
    Ok(())
}

/// Hook for a future check of private media before it becomes readable (e.g. AI-origin or
/// safety analysis). Deliberately a no-op: the policy, processor disclosure and outcomes are an
/// open decision (docs/specs/media.md, "Analysis hook"). Private media is never scanned today.
async fn before_media_ready(_conn: &mut PgConnection, _m: &Media) -> Result<()> {
    Ok(())
}

async fn create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<MediaCreate>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let chat_file = matches!(d.purpose.as_str(), "chat" | "chat_file");
    // Guests send files in chats only where the plans allow it (docs/specs/chat-files.md).
    if a.anonymous() && !(chat_file && s.settings.limits.chat_files_by_plan.is_some()) {
        return Err(ApiError::new(403, "account_required"));
    }
    opaque_id(&d.id)?;
    let max = MAX_PLAINTEXT + (MAX_PLAINTEXT / CHUNK_SIZE as i64 + 1) * TAG as i64;
    if !matches!(
        d.purpose.as_str(),
        "chat" | "chat_file" | "post" | "profile" | "group"
    ) || !(TAG as i64..=max).contains(&d.size)
        || expected_chunks(d.size) != Some(d.chunk_count)
    {
        return Err(ApiError::invalid("invalid_request"));
    }
    // Files and voice messages in chats: at most `chat_file_bytes` of plaintext (the encrypted
    // size adds one tag per chunk).
    if d.purpose == "chat_file" {
        let limit = s.settings.limits.chat_file_bytes as i64;
        if d.size - d.chunk_count as i64 * TAG as i64 > limit {
            return Err(ApiError::new(413, "file_too_large"));
        }
    }
    if d.expires_in.is_some() && !matches!(d.purpose.as_str(), "chat" | "chat_file") {
        return Err(ApiError::invalid("invalid_expiry"));
    }
    for device in [&d.device_id, &d.for_device].into_iter().flatten() {
        opaque_id(device)?;
    }
    if d.for_device.is_some() && !matches!(d.purpose.as_str(), "chat" | "chat_file") {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut tx = s.pool.begin().await?;
    let files = if chat_file {
        crate::quota::chat_files(&mut tx, &s, &a).await?
    } else {
        None
    };
    if let Some(files) = files {
        let plain = (d.size - d.chunk_count as i64 * TAG as i64).max(0) as u64;
        if plain > files.file_bytes {
            return Err(ApiError::new(413, "file_too_large")
                .with(json!({"limit": files.file_bytes, "size": plain})));
        }
    }
    let expiry = match d.purpose.as_str() {
        "chat" | "chat_file" => {
            let chat = d
                .conversation_id
                .as_deref()
                .ok_or_else(|| ApiError::invalid("conversation_required"))?;
            crate::chat::member(&mut tx, chat, &a.id, false).await?;
            Some(chat_expiry(
                Utc::now(),
                d.expires_in,
                files.map(|f| f.days),
            )?)
        }
        // A group photo stays while the group's sealed record references it.
        "group" => {
            let chat = d
                .conversation_id
                .as_deref()
                .ok_or_else(|| ApiError::invalid("conversation_required"))?;
            crate::chat::member(&mut tx, chat, &a.id, false).await?;
            None
        }
        _ => {
            if d.conversation_id.is_some() {
                return Err(ApiError::invalid("invalid_request"));
            }
            None
        }
    };
    if let Some(old) = sqlx::query_as::<_, Media>("SELECT * FROM media_objects WHERE id=$1")
        .bind(&d.id)
        .fetch_optional(&mut *tx)
        .await?
    {
        // Idempotent create: a retried request returns the same object.
        if (
            old.owner_id.as_str(),
            old.purpose.as_str(),
            old.size,
            old.conversation_id.as_deref(),
        ) != (
            a.id.as_str(),
            d.purpose.as_str(),
            d.size,
            d.conversation_id.as_deref(),
        ) {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
        return Ok(Json(
            json!({"id":old.id,"status":old.status,"expires_at":old.expires_at.map(|v|v.to_rfc3339())}),
        ));
    }
    sqlx::query("SELECT id FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    // The existing daily allowance counts encrypted bytes across attachments and media.
    let day = Utc::now()
        .date_naive()
        .and_hms_opt(0, 0, 0)
        .unwrap()
        .and_utc();
    let used: i64 = sqlx::query_scalar("SELECT ((SELECT coalesce(sum(size),0) FROM attachments WHERE owner_id=$1 AND created_at>=$2 AND purpose NOT IN ('contact','sticker')) + (SELECT coalesce(sum(size),0) FROM media_objects WHERE owner_id=$1 AND created_at>=$2))::bigint")
        .bind(&a.id)
        .bind(day)
        .fetch_one(&mut *tx)
        .await?;
    if used + d.size > daily_upload_allowance(&a) {
        return Err(ApiError::new(429, "daily_upload_limit"));
    }
    crate::quota::check_chat_files_day(files, used, d.size)?;
    // The plan's storage cap and monthly upload quota (docs/specs/subscriptions.md), on top of
    // the daily cap.
    crate::quota::check_storage(&mut tx, &s, &a, d.size as u64).await?;
    crate::quota::charge(
        &mut tx,
        &s,
        &a,
        &[(crate::limits::Metric::UploadBytes, d.size as u64)],
    )
    .await?;
    sqlx::query("INSERT INTO media_objects(id,owner_id,purpose,conversation_id,size,chunk_count,expires_at,owner_device,for_device)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9)")
        .bind(&d.id).bind(&a.id).bind(&d.purpose).bind(&d.conversation_id).bind(d.size).bind(d.chunk_count).bind(expiry).bind(&d.device_id).bind(&d.for_device)
        .execute(&mut *tx).await?;
    tx.commit().await?;
    Ok(Json(
        json!({"id":d.id,"status":"uploading","expires_at":expiry.map(|v|v.to_rfc3339())}),
    ))
}

/// The owner discards an upload no post references (a removed attachment or discarded draft).
async fn discard(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let m = media(&mut conn, &id, false).await?;
    if m.owner_id != a.id {
        return Err(ApiError::unavailable());
    }
    // Media a post, a rejected post or a synced draft still references stays (another device's
    // draft may share it: docs/specs/posting.md "Drafts").
    if attached(&mut conn, &m.id).await? || in_draft(&mut conn, &m.id, &m.owner_id).await? {
        return Err(ApiError::new(409, "media_in_use"));
    }
    for index in 0..m.chunk_count {
        let _ = s.objects.delete(&chunk_storage_key(&m.id, index)).await;
    }
    sqlx::query("DELETE FROM media_chunks WHERE object_id=$1")
        .bind(&m.id)
        .execute(&mut *conn)
        .await?;
    sqlx::query("UPDATE media_objects SET status='expired',expires_at=now() WHERE id=$1")
        .bind(&m.id)
        .execute(&mut *conn)
        .await?;
    Ok(Json(json!({"id":m.id,"discarded":true})))
}
/// Whether a post (or a rejected post kept for its appeal) references the object.
async fn attached(conn: &mut PgConnection, id: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM post_media WHERE object_id=$1) OR EXISTS(SELECT 1 FROM rejected_posts WHERE $1=ANY(object_refs))",
    )
    .bind(id)
    .fetch_one(&mut *conn)
    .await?)
}
/// Whether one of the owner's live drafts references the object.
async fn in_draft(conn: &mut PgConnection, id: &str, owner: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM encrypted_records WHERE owner_id=$2 AND purpose='post_draft' AND NOT deleted AND $1=ANY(object_refs))",
    )
    .bind(id)
    .bind(owner)
    .fetch_one(&mut *conn)
    .await?)
}
async fn status(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let m = media(&mut conn, &id, false).await?;
    readable(&mut conn, &m, &a).await?;
    let owner = m.owner_id == a.id;
    let received: Vec<i32> = if owner {
        sqlx::query_scalar(
            "SELECT chunk_index FROM media_chunks WHERE object_id=$1 ORDER BY chunk_index",
        )
        .bind(&m.id)
        .fetch_all(&mut *conn)
        .await?
    } else {
        vec![]
    };
    let mut out = json!({
        "id": m.id, "status": m.status, "purpose": m.purpose, "size": m.size,
        "chunk_count": m.chunk_count, "received": received,
        "expires_at": m.expires_at.map(|v| v.to_rfc3339()),
    });
    // The owner learns whether a post already uses its post media: a draft that shares it then
    // posts a copy under fresh keys (docs/specs/posting.md "Drafts").
    if owner && m.purpose == "post" {
        out["attached"] = json!(attached(&mut conn, &m.id).await?);
    }
    Ok(Json(out))
}

async fn upload(
    State(s): State<AppState>,
    h: HeaderMap,
    Path((id, index)): Path<(String, i32)>,
    body: Body,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let m = media(&mut conn, &id, false).await?;
    if m.owner_id != a.id {
        return Err(ApiError::unavailable());
    }
    live(&m)?;
    if !(0..m.chunk_count).contains(&index) {
        return Err(ApiError::invalid("invalid_chunk_index"));
    }
    let expected = if index + 1 < m.chunk_count {
        MAX_CHUNK as i64
    } else {
        m.size - (m.chunk_count as i64 - 1) * MAX_CHUNK as i64
    };
    let mut stream = body.into_data_stream();
    let mut data = Vec::with_capacity(expected as usize);
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(|_| ApiError::invalid("chunk_integrity_failed"))?;
        if data.len() + chunk.len() > expected as usize {
            return Err(ApiError::new(413, "chunk_too_large"));
        }
        data.extend_from_slice(&chunk);
    }
    if data.len() as i64 != expected {
        return Err(ApiError::invalid("chunk_size_mismatch"));
    }
    let hash = hex::encode(Sha256::digest(&data));
    let known: Option<String> =
        sqlx::query_scalar("SELECT digest FROM media_chunks WHERE object_id=$1 AND chunk_index=$2")
            .bind(&id)
            .bind(index)
            .fetch_optional(&mut *conn)
            .await?;
    match known {
        Some(d) if d == hash => {
            return Ok(Json(json!({"index":index,"stored":true,"replayed":true})))
        }
        Some(_) => return Err(ApiError::new(409, "chunk_conflict")),
        None if m.status != "uploading" => return Err(ApiError::new(409, "already_complete")),
        None => {}
    }
    s.objects.put(&chunk_storage_key(&id, index), &data).await?;
    sqlx::query("INSERT INTO media_chunks(object_id,chunk_index,size,digest)VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING")
        .bind(&id).bind(index).bind(data.len() as i32).bind(&hash)
        .execute(&mut *conn).await?;
    Ok(Json(json!({"index":index,"stored":true})))
}

async fn complete(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let m = media(&mut tx, &id, true).await?;
    if m.owner_id != a.id {
        return Err(ApiError::unavailable());
    }
    live(&m)?;
    if m.status == "ready" {
        return Ok(Json(json!({"id":id,"status":"ready"})));
    }
    let (count, bytes): (i64, Option<i64>) =
        sqlx::query_as("SELECT count(*), sum(size)::bigint FROM media_chunks WHERE object_id=$1")
            .bind(&id)
            .fetch_one(&mut *tx)
            .await?;
    if count != m.chunk_count as i64 || bytes != Some(m.size) {
        return Err(ApiError::new(409, "chunks_missing"));
    }
    before_media_ready(&mut tx, &m).await?;
    sqlx::query("UPDATE media_objects SET status='ready',completed_at=now() WHERE id=$1")
        .bind(&id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"id":id,"status":"ready"})))
}

async fn download(
    State(s): State<AppState>,
    h: HeaderMap,
    Path((id, index)): Path<(String, i32)>,
) -> Result<Response> {
    let a = current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let m = media(&mut conn, &id, false).await?;
    readable(&mut conn, &m, &a).await?;
    live(&m)?;
    if m.status != "ready" {
        return Err(ApiError::new(409, "upload_pending"));
    }
    if !(0..m.chunk_count).contains(&index) {
        return Err(ApiError::invalid("invalid_chunk_index"));
    }
    drop(conn);
    let bytes = s.objects.get(&chunk_storage_key(&id, index)).await?;
    Ok(Response::builder()
        .header(header::CONTENT_TYPE, "application/octet-stream")
        // Ciphertext for one object never changes, so private caches may keep it.
        .header("x-chunk-count", m.chunk_count.to_string())
        .body(Body::from(bytes))
        .expect("binary response"))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct AiCheck {
    /// The item's manifest with its key, as a public post would carry it.
    manifest: Value,
}

/// Upload-time checks per account (each costs provider calls; posting reuses the verdict).
const AI_CHECKS: crate::limits::Window = crate::limits::Window::new(Some(20), Some(200), Some(600));

/// `POST /media/ai-check`: the AI-generated check of one uploaded media item of a PUBLIC draft,
/// so the composer can show the label before posting (owner decision, 29 Nov 2026). The client
/// sends the manifest only for media headed for a public post, where the server sees the media
/// anyway; Met and close-friends media never come here. The key is used in memory for this check
/// and not stored; only the verdict is kept (`media_ai_checks`), and posting reuses it.
/// `{ai, ai_generated?, cached?}`, or `{ai: null}` when the provider could not answer.
async fn ai_check(
    State(s): State<AppState>,
    ip: crate::limits::ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<AiCheck>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let mut ids = vec![];
    crate::moderation_flow::manifest_ids(&d.manifest, &mut ids);
    // Audio never goes to the image check or any outside service (audio_moderation.rs).
    if crate::moderation_flow::audio_item(&d.manifest)
        || !crate::moderation_flow::valid_public_media(&json!([d.manifest]), &ids)
    {
        return Err(ApiError::invalid("invalid_media_manifest"));
    }
    let mut conn = s.pool.acquire().await?;
    for id in &ids {
        let m = media(&mut conn, id, false).await?;
        if m.owner_id != a.id || m.purpose != "post" {
            return Err(ApiError::unavailable());
        }
        live(&m)?;
        if m.status != "ready" {
            return Err(ApiError::new(409, "upload_pending"));
        }
    }
    drop(conn);
    crate::limits::check_actor(
        &s,
        &a,
        &ip,
        "ai_check",
        &AI_CHECKS,
        &crate::limits::Window::default(),
        "ai_check_rate_limited",
    )
    .await?;
    // The check costs what checking the item at posting costs: it takes the item from the
    // public quota now (Free has none: 402 plan_required), and posting won't count it again.
    {
        let mut tx = s.pool.begin().await?;
        crate::quota::require_publishing(&mut tx, &s, &a, "post").await?;
        crate::quota::prepay_check(&mut tx, &s, &a, &d.manifest).await?;
        tx.commit().await?;
    }
    let result = crate::moderation_flow::ai_check_item(&s, &a.id, &d.manifest).await?;
    Ok(Json(result.unwrap_or_else(|| json!({"ai": null}))))
}

/// One ciphertext chunk of a media object of a post opened by share link (share_links.rs): only
/// objects the post references; the key is in the post body, which only the link opens.
pub(crate) async fn shared_chunk(
    s: &AppState,
    post_id: &str,
    id: &str,
    index: i32,
) -> Result<Response> {
    let mut conn = s.pool.acquire().await?;
    let m = media(&mut conn, id, false).await?;
    let linked: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM post_media WHERE post_id=$1 AND object_id=$2)",
    )
    .bind(post_id)
    .bind(id)
    .fetch_one(&mut *conn)
    .await?;
    if !linked || m.purpose != "post" {
        return Err(ApiError::unavailable());
    }
    live(&m)?;
    if m.status != "ready" {
        return Err(ApiError::new(409, "upload_pending"));
    }
    if !(0..m.chunk_count).contains(&index) {
        return Err(ApiError::invalid("invalid_chunk_index"));
    }
    drop(conn);
    let bytes = s.objects.get(&chunk_storage_key(id, index)).await?;
    Ok(Response::builder()
        .header(header::CONTENT_TYPE, "application/octet-stream")
        .header("x-chunk-count", m.chunk_count.to_string())
        // Not kept by shared caches: the link can be revoked.
        .header(header::CACHE_CONTROL, "private, no-store")
        .body(Body::from(bytes))
        .expect("binary response"))
}

/// Link a private post to media its encrypted body references. Only the author's own,
/// completed post media can be attached.
pub(crate) async fn attach_to_post(
    conn: &mut PgConnection,
    author: &str,
    post_id: &str,
    refs: &[String],
) -> Result<()> {
    if refs.len() > MAX_POST_MEDIA {
        return Err(ApiError::invalid("too_many_media"));
    }
    for r in refs {
        opaque_id(r)?;
    }
    let mut unique = refs.to_vec();
    unique.sort();
    unique.dedup();
    let owned: i64 = sqlx::query_scalar("SELECT count(*) FROM media_objects WHERE id=ANY($1) AND owner_id=$2 AND purpose='post' AND status='ready'")
        .bind(&unique).bind(author).fetch_one(&mut *conn).await?;
    if owned != unique.len() as i64 {
        return Err(ApiError::invalid("invalid_media_ref"));
    }
    for r in &unique {
        sqlx::query(
            "INSERT INTO post_media(post_id,object_id)VALUES($1,$2) ON CONFLICT DO NOTHING",
        )
        .bind(post_id)
        .bind(r)
        .execute(&mut *conn)
        .await?;
    }
    Ok(())
}

/// Worker step: expire chat media after its retention, unfinished uploads and unattached post
/// media after one day, and delete their chunk objects. Returns the number of expired objects.
pub(crate) async fn expire(state: &AppState, tx: &mut PgConnection) -> Result<usize> {
    crate::chat_media_retirement::expire(tx).await?;
    crate::media_sync::relayed(tx).await?;
    let ids: Vec<(String, i32)> = sqlx::query_as(
        "SELECT m.id, m.chunk_count FROM media_objects m WHERE m.status<>'expired' AND (m.expires_at<=now() OR (m.status='uploading' AND m.created_at<now()-interval '1 day') OR (m.purpose='post' AND m.status='ready' AND m.completed_at<now()-interval '1 day' AND NOT EXISTS (SELECT 1 FROM post_media p WHERE p.object_id=m.id) AND NOT EXISTS (SELECT 1 FROM rejected_posts r WHERE m.id=ANY(r.object_refs)) AND NOT EXISTS (SELECT 1 FROM encrypted_records r WHERE r.owner_id=m.owner_id AND r.purpose='post_draft' AND NOT r.deleted AND m.id=ANY(r.object_refs))) OR (m.purpose='profile' AND m.status='ready' AND m.completed_at<now()-interval '1 day' AND NOT EXISTS (SELECT 1 FROM profile_images i WHERE m.id=ANY(i.objects)) AND NOT EXISTS (SELECT 1 FROM profile_pictures pp WHERE m.id=ANY(pp.objects))) OR (m.purpose='group' AND m.status='ready' AND m.completed_at<now()-interval '1 day' AND NOT EXISTS (SELECT 1 FROM conversations c WHERE m.id=ANY(c.photo_objects)))) FOR UPDATE OF m SKIP LOCKED",
    )
    .fetch_all(&mut *tx)
    .await?;
    let mut expired = 0;
    for (id, count) in ids {
        let mut ok = true;
        for index in 0..count {
            // A chunk that never arrived has no object; storage errors keep the row for a retry.
            if state
                .objects
                .delete(&chunk_storage_key(&id, index))
                .await
                .is_err()
            {
                ok = false;
            }
        }
        if !ok {
            continue;
        }
        sqlx::query("DELETE FROM media_chunks WHERE object_id=$1")
            .bind(&id)
            .execute(&mut *tx)
            .await?;
        sqlx::query("UPDATE media_objects SET status='expired',expires_at=now() WHERE id=$1")
            .bind(&id)
            .execute(&mut *tx)
            .await?;
        expired += 1;
    }
    Ok(expired)
}

/// Delete media objects at once (chunks and rows), e.g. after a known-CSAM match: nothing of
/// the content may remain stored.
pub(crate) async fn purge(state: &AppState, ids: &[String]) -> Result<()> {
    for id in ids {
        let count: Option<i32> =
            sqlx::query_scalar("SELECT chunk_count FROM media_objects WHERE id=$1")
                .bind(id)
                .fetch_optional(&state.pool)
                .await?;
        for index in 0..count.unwrap_or(0) {
            let _ = state.objects.delete(&chunk_storage_key(id, index)).await;
        }
        sqlx::query("DELETE FROM media_chunks WHERE object_id=$1")
            .bind(id)
            .execute(&state.pool)
            .await?;
        sqlx::query("UPDATE media_objects SET status='expired',expires_at=now() WHERE id=$1")
            .bind(id)
            .execute(&state.pool)
            .await?;
    }
    Ok(())
}

/// Decrypt a media object whose manifest (with its key) the server legitimately holds: the
/// media of a public post, whose payload is plaintext, or content a reporter disclosed.
/// Only for moderation; at most `max` plaintext bytes. Never used for private posts otherwise.
pub(crate) async fn decrypt_disclosed(
    state: &AppState,
    manifest: &Value,
    max: u64,
) -> Result<Vec<u8>> {
    let mut out = Vec::new();
    write_disclosed(state, manifest, max, &mut out).await?;
    Ok(out)
}

/// Stream verified plaintext into an ephemeral local sink, without buffering a whole video
/// in the server's heap.
pub(crate) async fn write_disclosed(
    state: &AppState,
    manifest: &Value,
    max: u64,
    mut out: impl tokio::io::AsyncWrite + Unpin,
) -> Result<()> {
    use tokio::io::AsyncWriteExt;

    let (id, size, key) = disclosed_key(manifest, max)?;
    let chunks = socialhub_crypto::stream::chunk_count(size);
    let mut written = 0;
    for index in 0..chunks {
        let ciphertext = state
            .objects
            .get(&chunk_storage_key(id, index as i32))
            .await
            .map_err(|_| ApiError::new(409, "media_unavailable"))?;
        let plain = key
            .open(index, index + 1 == chunks, &ciphertext)
            .map_err(|_| ApiError::invalid("media_integrity_failed"))?;
        written += plain.len() as u64;
        if written > size {
            return Err(ApiError::invalid("media_integrity_failed"));
        }
        out.write_all(&plain)
            .await
            .map_err(|_| ApiError::new(503, "media_unavailable"))?;
    }
    if written != size {
        return Err(ApiError::invalid("media_integrity_failed"));
    }
    out.flush()
        .await
        .map_err(|_| ApiError::new(503, "media_unavailable"))?;
    Ok(())
}

fn disclosed_key(
    manifest: &Value,
    max: u64,
) -> Result<(&str, u64, socialhub_crypto::stream::StreamKey)> {
    use base64::{engine::general_purpose::STANDARD, Engine};
    use socialhub_crypto::stream::StreamKey;

    let invalid = || ApiError::invalid("invalid_media_manifest");
    let id = manifest["object_id"].as_str().ok_or_else(invalid)?;
    opaque_id(id)?;
    let size = manifest["size"].as_u64().ok_or_else(invalid)?;
    if size > max || manifest["context"]["object_id"] != manifest["object_id"] {
        return Err(invalid());
    }
    let decode = |v: &Value| {
        v.as_str()
            .and_then(|s| STANDARD.decode(s).ok())
            .ok_or_else(invalid)
    };
    let key = StreamKey::new(
        &decode(&manifest["key"])?,
        &decode(&manifest["prefix"])?,
        &manifest["context"],
    )
    .map_err(|_| invalid())?;
    Ok((id, size, key))
}

/// Send a published post variant with bounded memory. Its key is already public in the
/// stored post body. Callers must select the manifest from a currently published public root.
pub(crate) async fn public_media(
    state: AppState,
    post: &str,
    manifest: &Value,
    range: Option<&header::HeaderValue>,
    attachment: bool,
) -> Result<Response> {
    let mime = if attachment {
        "application/octet-stream"
    } else {
        match manifest["mime"].as_str() {
            Some(
                mime @ ("image/jpeg" | "image/png" | "image/webp" | "image/gif" | "image/avif"
                | "video/mp4" | "video/webm" | "video/quicktime" | "audio/wav"),
            ) => mime,
            _ => return Err(ApiError::unavailable()),
        }
    };
    let max = if attachment {
        socialhub_media_meta::files::MAX_DOCUMENT_BYTES
    } else {
        MAX_PLAINTEXT as u64
    };
    let (id, size, key) = disclosed_key(manifest, max)?;
    if size == 0 {
        return Err(ApiError::unavailable());
    }
    let chunks = socialhub_crypto::stream::chunk_count(size);
    let linked: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM post_media p JOIN media_objects m ON m.id=p.object_id
         WHERE p.post_id=$1 AND m.id=$2 AND m.status='ready' AND m.purpose='post'
           AND (m.expires_at IS NULL OR m.expires_at>now()) AND m.chunk_count=$3 AND m.size=$4)",
    )
    .bind(post)
    .bind(id)
    .bind(chunks as i32)
    .bind((size + chunks as u64 * TAG as u64) as i64)
    .fetch_one(&state.pool)
    .await?;
    if !linked {
        return Err(ApiError::unavailable());
    }
    let (start, end) = if let Some(range) = range {
        let Some(bounds) = range
            .to_str()
            .ok()
            .and_then(|value| public_byte_range(value, size))
        else {
            return Ok(Response::builder()
                .status(StatusCode::RANGE_NOT_SATISFIABLE)
                .header(header::CONTENT_RANGE, format!("bytes */{size}"))
                .body(Body::empty())
                .expect("public media range response"));
        };
        bounds
    } else {
        (0, size - 1)
    };
    let stride = CHUNK_SIZE as u64;
    let first = start / stride;
    let last = end / stride;
    let id = id.to_owned();
    let key = std::sync::Arc::new(key);
    let stream = futures_util::stream::iter(first..=last).then(move |index| {
        let object = chunk_storage_key(&id, index as i32);
        let objects = state.objects.clone();
        let key = key.clone();
        async move {
            let ciphertext = objects.get(&object).await?;
            let plain = key
                .open(index, index + 1 == chunks, &ciphertext)
                .map_err(|_| ApiError::invalid("media_integrity_failed"))?;
            let offset = index * stride;
            let lower = start.saturating_sub(offset) as usize;
            let upper = (end - offset + 1).min(plain.len() as u64) as usize;
            Ok::<_, ApiError>(axum::body::Bytes::copy_from_slice(&plain[lower..upper]))
        }
    });
    let mut response = Response::builder()
        .header(header::CONTENT_TYPE, mime)
        .header(header::CONTENT_LENGTH, end - start + 1)
        .header(header::ACCEPT_RANGES, "bytes")
        .header(header::CACHE_CONTROL, "private, no-store")
        .header("x-content-type-options", "nosniff");
    if attachment {
        let name: String = manifest["filename"]
            .as_str()
            .unwrap_or("document")
            .chars()
            .map(|c| {
                if c.is_ascii_alphanumeric() || [' ', '.', '-', '_'].contains(&c) {
                    c
                } else {
                    '_'
                }
            })
            .collect();
        response = response.header(
            header::CONTENT_DISPOSITION,
            format!("attachment; filename=\"{name}\""),
        );
    }
    if range.is_some() {
        response = response
            .status(StatusCode::PARTIAL_CONTENT)
            .header(header::CONTENT_RANGE, format!("bytes {start}-{end}/{size}"));
    }
    Ok(response
        .body(Body::from_stream(stream))
        .expect("public media response"))
}

fn public_byte_range(value: &str, size: u64) -> Option<(u64, u64)> {
    let end = size.checked_sub(1)?;
    let (left, right) = value.strip_prefix("bytes=")?.split_once('-')?;
    if left.is_empty() {
        let suffix: u64 = right.parse().ok()?;
        return (suffix > 0).then(|| (size.saturating_sub(suffix), end));
    }
    let start: u64 = left.parse().ok()?;
    let end = if right.is_empty() {
        end
    } else {
        end.min(right.parse().ok()?)
    };
    (start <= end).then_some((start, end))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn declared_size_determines_chunk_count() {
        let full = MAX_CHUNK as i64;
        assert_eq!(expected_chunks(TAG as i64), Some(1));
        assert_eq!(expected_chunks(full), Some(1));
        assert_eq!(expected_chunks(full + TAG as i64 + 5), Some(2));
        assert_eq!(expected_chunks(full + 3), None);
        assert_eq!(expected_chunks(3), None);
    }
}
