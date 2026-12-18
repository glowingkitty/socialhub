//! Owner-encrypted records (contacts, private profile, device state) and their multi-device
//! sync feed. The server stores ciphertext plus minimal sync metadata only: a per-owner change
//! sequence, revision, tombstone flag, the last client write id and opaque object references.
//! Merging happens in the client core; see docs/specs/contact-sync.md.
use crate::{
    api::{ApiJson, ApiQuery as Query},
    error::{ApiError, Result},
    security::{current, envelope, opaque_id},
    state::AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, put},
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::Row;

const PURPOSES: [&str; 15] = [
    "contact",
    "contact_invite",
    "private_profile",
    "device_state",
    "close_friends",
    // Manual chat reminders: which chat, when, and the random id of its server wake-up.
    "chat_reminders",
    // The private sticker library (docs/specs/stickers.md): one record per pack and one per
    // sticker, whose `object_refs` are the owner's `sticker` objects (artwork, first frame,
    // converted animation).
    "sticker_pack",
    "sticker",
    // Private account settings synced across devices (e.g. hiding posts with AI media):
    // one encrypted record the server cannot read.
    "preferences",
    // The own birthday, its audience and the reminder switch (docs/specs/birthdays.md).
    "birthday",
    // Voice message transcripts the receiver made on their own device (docs/specs/chat-files.md):
    // one record per voice message, readable only by this account.
    "transcript",
    // Media sync between this account's own devices (docs/specs/media-sync.md): a device asks
    // for files it lacks (`media_request`); another answers with fresh encrypted copies
    // (`media_refill`). Both are sealed with the account key; the server sees opaque envelopes.
    "media_request",
    "media_refill",
    // Unfinished posts synced between the account's devices (docs/specs/posting.md "Drafts"):
    // one record per draft. Its `object_refs` are the owner's own `post` media objects (every
    // variant), which stay stored while a live draft references them.
    POST_DRAFT,
    // The own home address and who sees it (close friends or everyone met), padded to one
    // size; connections get it only in their end-to-end encrypted peer cards
    // (docs/specs/private-profile.md, "Home address and who sees it").
    "home_address",
];
pub const POST_DRAFT: &str = "post_draft";
const MAX_OBJECT_REFS: usize = 4;
/// A draft references every object of its media: up to 20 items with their preview, feed size,
/// poster, document and 8 keyframes each, plus a voice clip.
const MAX_DRAFT_OBJECT_REFS: usize = 300;
/// Drafts per account.
pub const MAX_POST_DRAFTS: i64 = 50;
fn max_refs(purpose: &str) -> usize {
    if purpose == POST_DRAFT {
        MAX_DRAFT_OBJECT_REFS
    } else {
        MAX_OBJECT_REFS
    }
}
const MAX_BATCH: usize = 100;
/// Tombstones are kept this long so offline devices learn about deletions.
pub const TOMBSTONE_RETENTION_DAYS: i64 = 180;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/records", get(records))
        .route("/records/changes", get(changes))
        .route("/records/batch", axum::routing::post(batch))
        .route("/records/{id}", put(write).delete(delete))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct RecordWrite {
    purpose: String,
    expected_revision: i32,
    envelope: Value,
    #[serde(default)]
    write_id: Option<String>,
    #[serde(default)]
    object_refs: Vec<String>,
}
#[derive(Deserialize)]
struct RecordQuery {
    #[serde(default = "contact")]
    purpose: String,
}
#[derive(Deserialize)]
struct ChangesQuery {
    #[serde(default = "contact")]
    purpose: String,
    #[serde(default)]
    after: i64,
    #[serde(default = "page")]
    limit: i64,
}
#[derive(Deserialize)]
struct DeleteQuery {
    #[serde(default)]
    write_id: Option<String>,
}
fn contact() -> String {
    "contact".into()
}
fn page() -> i64 {
    200
}
fn purpose(p: &str) -> Result<()> {
    if PURPOSES.contains(&p) {
        Ok(())
    } else {
        Err(ApiError::invalid("invalid_purpose"))
    }
}

/// Live records only; tombstones are visible through the change feed.
async fn records(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<RecordQuery>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    purpose(&q.purpose)?;
    let rows:Vec<Value>=sqlx::query_scalar("SELECT json_build_object('id',id,'purpose',purpose,'revision',revision,'envelope',envelope) FROM encrypted_records WHERE owner_id=$1 AND purpose=$2 AND NOT deleted ORDER BY seq").bind(a.id).bind(q.purpose).fetch_all(&s.pool).await?;
    Ok(Json(json!({"records":rows})))
}

/// Ordered change feed (creates, edits and tombstones) after a client cursor.
async fn changes(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<ChangesQuery>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    purpose(&q.purpose)?;
    if q.after < 0 || !(1..=500).contains(&q.limit) {
        return Err(ApiError::invalid("invalid_page"));
    }
    let sync = sqlx::query("SELECT seq,pruned_seq FROM record_sync WHERE owner_id=$1")
        .bind(&a.id)
        .fetch_optional(&s.pool)
        .await?;
    let (head, pruned) = sync
        .map(|r| (r.get::<i64, _>("seq"), r.get::<i64, _>("pruned_seq")))
        .unwrap_or((0, 0));
    // A cursor older than pruned tombstones may have missed a deletion.
    if q.after > 0 && q.after < pruned {
        return Err(ApiError::new(410, "full_resync_required"));
    }
    if q.after > head {
        return Err(ApiError::new(409, "cursor_ahead_of_server"));
    }
    let rows:Vec<Value>=sqlx::query_scalar("SELECT json_build_object('id',id,'revision',revision,'seq',seq,'deleted',deleted,'envelope',envelope,'updated_at',extract(epoch from updated_at)::bigint) FROM encrypted_records WHERE owner_id=$1 AND purpose=$2 AND seq>$3 ORDER BY seq LIMIT $4").bind(&a.id).bind(&q.purpose).bind(q.after).bind(q.limit+1).fetch_all(&s.pool).await?;
    let has_more = rows.len() as i64 > q.limit;
    let rows: Vec<Value> = rows.into_iter().take(q.limit as usize).collect();
    // Other purposes may advance the owner sequence; the cursor can still move to the head.
    let next = if has_more {
        rows.last()
            .and_then(|r| r["seq"].as_i64())
            .unwrap_or(q.after)
    } else {
        head
    };
    Ok(Json(
        json!({"changes":rows,"next_cursor":next,"has_more":has_more}),
    ))
}

async fn next_seq(tx: &mut sqlx::PgConnection, owner: &str) -> Result<i64> {
    Ok(sqlx::query_scalar("INSERT INTO record_sync(owner_id,seq)VALUES($1,1) ON CONFLICT(owner_id) DO UPDATE SET seq=record_sync.seq+1 RETURNING seq").bind(owner).fetch_one(tx).await?)
}

async fn write(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<RecordWrite>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    lock_owner(&mut tx, &a.id).await?;
    let r = apply_put(&mut tx, &s.settings.limits, &a.id, &id, &d).await?;
    tx.commit().await?;
    Ok(Json(r))
}
// The owner lock serializes writes so the change sequence commits in order.
async fn lock_owner(tx: &mut sqlx::PgConnection, owner: &str) -> Result<()> {
    sqlx::query("SELECT id FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(owner)
        .execute(tx)
        .await?;
    Ok(())
}
/// The stored sync metadata of one record.
struct Stored {
    revision: i32,
    purpose: String,
    deleted: bool,
    write_id: Option<String>,
}
enum Put {
    /// A retried write that already committed: report it, change nothing.
    Replayed(i32),
    /// Store the record at this revision.
    Store(i32),
}
/// Shape checks that need no database.
fn validate_put(id: &str, d: &RecordWrite) -> Result<()> {
    opaque_id(id)?;
    purpose(&d.purpose).map_err(|_| ApiError::invalid("invalid_request"))?;
    if d.expected_revision < 0 || d.object_refs.len() > max_refs(&d.purpose) {
        return Err(ApiError::invalid("invalid_request"));
    }
    if let Some(w) = &d.write_id {
        opaque_id(w)?;
    }
    for r in &d.object_refs {
        opaque_id(r)?;
    }
    envelope(&d.envelope, false)
}
/// Decide a put against the stored row and the owner's usable contact objects.
fn decide_put(
    stored: Option<&Stored>,
    d: &RecordWrite,
    owned: &std::collections::HashSet<String>,
) -> Result<Put> {
    if let Some(r) = stored {
        if r.purpose != d.purpose {
            return Err(ApiError::new(409, "wrong_purpose"));
        }
        // A retried request whose first response was lost: report the committed result.
        if d.write_id.is_some() && r.write_id == d.write_id && r.revision == d.expected_revision + 1
        {
            return Ok(Put::Replayed(r.revision));
        }
        if r.deleted {
            return Err(ApiError::new(410, "record_deleted"));
        }
    }
    if stored.map(|r| r.revision).unwrap_or(0) != d.expected_revision {
        return Err(ApiError::new(409, "stale_revision"));
    }
    // Records may reference only the owner's own, not yet expired, contact or sticker objects
    // (a draft: the owner's own post media).
    if d.object_refs.iter().any(|r| !owned.contains(r)) {
        return Err(ApiError::invalid("invalid_object_ref"));
    }
    Ok(Put::Store(d.expected_revision + 1))
}
async fn stored(
    tx: &mut sqlx::PgConnection,
    owner: &str,
    ids: &[String],
) -> Result<std::collections::HashMap<String, Stored>> {
    let rows = sqlx::query(
        "SELECT id,revision,purpose,deleted,write_id FROM encrypted_records WHERE owner_id=$1 AND id=ANY($2)",
    )
    .bind(owner)
    .bind(ids)
    .fetch_all(&mut *tx)
    .await?;
    Ok(rows
        .into_iter()
        .map(|r| {
            (
                r.get("id"),
                Stored {
                    revision: r.get("revision"),
                    purpose: r.get("purpose"),
                    deleted: r.get("deleted"),
                    write_id: r.get("write_id"),
                },
            )
        })
        .collect())
}
async fn owned_objects(
    tx: &mut sqlx::PgConnection,
    owner: &str,
    refs: &[String],
    record_purpose: &str,
) -> Result<std::collections::HashSet<String>> {
    if refs.is_empty() {
        return Ok(Default::default());
    }
    if record_purpose == POST_DRAFT {
        return Ok(sqlx::query_scalar("SELECT id FROM media_objects WHERE id=ANY($1) AND owner_id=$2 AND purpose='post' AND status<>'expired' AND (expires_at IS NULL OR expires_at>now())").bind(refs).bind(owner).fetch_all(&mut *tx).await?.into_iter().collect());
    }
    Ok(sqlx::query_scalar("SELECT id FROM attachments WHERE id=ANY($1) AND owner_id=$2 AND purpose IN ('contact','sticker') AND status<>'expired' AND (expires_at IS NULL OR expires_at>now())").bind(refs).bind(owner).fetch_all(&mut *tx).await?.into_iter().collect())
}
/// Sticker libraries are capped per account (limits.rs `stickers`): creating `new` records of a
/// library purpose must stay within its count. Other purposes are not counted here.
async fn library_cap(
    tx: &mut sqlx::PgConnection,
    limits: &crate::limits::Limits,
    owner: &str,
    purpose: &str,
    new: i64,
) -> Result<()> {
    let (cap, code) = match purpose {
        "sticker_pack" => (limits.stickers.packs, "sticker_pack_limit"),
        "sticker" => (limits.stickers.stickers, "sticker_limit"),
        "transcript" => (limits.transcripts, "transcript_limit"),
        POST_DRAFT => (MAX_POST_DRAFTS as u32, "post_draft_limit"),
        _ => return Ok(()),
    };
    if new == 0 {
        return Ok(());
    }
    let used: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM encrypted_records WHERE owner_id=$1 AND purpose=$2 AND NOT deleted",
    )
    .bind(owner)
    .bind(purpose)
    .fetch_one(&mut *tx)
    .await?;
    if used + new > cap as i64 {
        return Err(ApiError::new(429, code));
    }
    Ok(())
}
/// Reserve `n` consecutive change sequence numbers; returns the first.
async fn reserve_seq(tx: &mut sqlx::PgConnection, owner: &str, n: i64) -> Result<i64> {
    let last: i64 = sqlx::query_scalar("INSERT INTO record_sync(owner_id,seq)VALUES($1,$2) ON CONFLICT(owner_id) DO UPDATE SET seq=record_sync.seq+excluded.seq RETURNING seq").bind(owner).bind(n).fetch_one(tx).await?;
    Ok(last - n + 1)
}
async fn apply_put(
    tx: &mut sqlx::PgConnection,
    caps: &crate::limits::Limits,
    owner: &str,
    id: &str,
    d: &RecordWrite,
) -> Result<Value> {
    validate_put(id, d)?;
    let rows = stored(tx, owner, &[id.to_owned()]).await?;
    let owned = owned_objects(tx, owner, &d.object_refs, &d.purpose).await?;
    let revision = match decide_put(rows.get(id), d, &owned)? {
        Put::Replayed(revision) => return Ok(json!({"revision":revision,"replayed":true})),
        Put::Store(revision) => revision,
    };
    if !rows.contains_key(id) {
        library_cap(tx, caps, owner, &d.purpose, 1).await?;
    }
    let seq = next_seq(tx, owner).await?;
    sqlx::query("INSERT INTO encrypted_records(owner_id,id,purpose,revision,envelope,updated_at,seq,deleted,write_id,object_refs)VALUES($1,$2,$3,$4,$5,now(),$6,false,$7,$8) ON CONFLICT(owner_id,id) DO UPDATE SET revision=excluded.revision,envelope=excluded.envelope,updated_at=now(),seq=excluded.seq,write_id=excluded.write_id,object_refs=excluded.object_refs").bind(owner).bind(id).bind(&d.purpose).bind(revision).bind(&d.envelope).bind(seq).bind(&d.write_id).bind(&d.object_refs).execute(&mut *tx).await?;
    Ok(json!({"revision":revision,"seq":seq}))
}

/// A batch of puts only, each id once (the common case: an upload of new or edited contacts):
/// one lookup, one object check, one sequence reservation and one bulk upsert, instead of
/// several statements per item.
async fn bulk_put(
    tx: &mut sqlx::PgConnection,
    caps: &crate::limits::Limits,
    owner: &str,
    items: Vec<(String, std::result::Result<RecordWrite, ApiError>)>,
) -> Result<Vec<Value>> {
    let ids: Vec<String> = items.iter().map(|(id, _)| id.clone()).collect();
    let refs: Vec<String> = items
        .iter()
        .filter_map(|(_, d)| d.as_ref().ok())
        .flat_map(|d| d.object_refs.iter().cloned())
        .collect();
    let rows = stored(tx, owner, &ids).await?;
    // A batch has one purpose (`put_body` checks every item against it).
    let batch_purpose = items
        .iter()
        .find_map(|(_, d)| d.as_ref().ok().map(|d| d.purpose.clone()))
        .unwrap_or_default();
    let owned = owned_objects(tx, owner, &refs, &batch_purpose).await?;
    let mut results = Vec::with_capacity(items.len());
    let mut writes = vec![];
    for (id, d) in &items {
        let decision = d
            .as_ref()
            .map_err(Clone::clone)
            .and_then(|d| decide_put(rows.get(id), d, &owned).map(|p| (p, d)));
        results.push(match decision {
            Ok((Put::Replayed(revision), _)) => {
                json!({"id":id,"revision":revision,"replayed":true})
            }
            Ok((Put::Store(revision), d)) => {
                writes.push((results.len(), id, revision, d));
                Value::Null
            }
            Err(e) if e.status.as_u16() < 500 => json!({"id":id,"error":e.detail}),
            Err(e) => return Err(e),
        });
    }
    if writes.is_empty() {
        return Ok(results);
    }
    let created = writes
        .iter()
        .filter(|(_, id, _, _)| !rows.contains_key(*id))
        .count() as i64;
    if let Some((_, _, _, d)) = writes.first() {
        library_cap(tx, caps, owner, &d.purpose, created).await?;
    }
    let first = reserve_seq(tx, owner, writes.len() as i64).await?;
    let mut cols = (vec![], vec![], vec![], vec![], vec![], vec![], vec![]);
    for (n, (slot, id, revision, d)) in writes.iter().enumerate() {
        let seq = first + n as i64;
        results[*slot] = json!({"id":id,"revision":revision,"seq":seq});
        cols.0.push((*id).clone());
        cols.1.push(d.purpose.clone());
        cols.2.push(*revision);
        cols.3.push(d.envelope.to_string());
        cols.4.push(seq);
        cols.5.push(d.write_id.clone());
        cols.6.push(json!(d.object_refs).to_string());
    }
    sqlx::query("INSERT INTO encrypted_records(owner_id,id,purpose,revision,envelope,updated_at,seq,deleted,write_id,object_refs) SELECT $1,i,p,r,e::json,now(),s,false,w,ARRAY(SELECT json_array_elements_text(o::json)) FROM unnest($2::text[],$3::text[],$4::int[],$5::text[],$6::bigint[],$7::text[],$8::text[]) AS t(i,p,r,e,s,w,o) ON CONFLICT(owner_id,id) DO UPDATE SET revision=excluded.revision,envelope=excluded.envelope,updated_at=now(),seq=excluded.seq,write_id=excluded.write_id,object_refs=excluded.object_refs")
        .bind(owner).bind(&cols.0).bind(&cols.1).bind(&cols.2).bind(&cols.3).bind(&cols.4).bind(&cols.5).bind(&cols.6)
        .execute(&mut *tx).await?;
    Ok(results)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Batch {
    purpose: String,
    writes: Vec<Value>,
}
/// Up to 100 writes and deletes in one transaction. Each item succeeds or fails on its own
/// (`{id, error}` for stale, deleted or invalid items), so one conflict never blocks the rest.
async fn batch(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(b): ApiJson<Batch>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    purpose(&b.purpose)?;
    if b.writes.is_empty() || b.writes.len() > MAX_BATCH {
        return Err(ApiError::invalid("invalid_batch"));
    }
    let mut tx = s.pool.begin().await?;
    lock_owner(&mut tx, &a.id).await?;
    let unique: std::collections::HashSet<&str> =
        b.writes.iter().filter_map(|w| w["id"].as_str()).collect();
    if unique.len() == b.writes.len() && b.writes.iter().all(|w| w["op"] == "put") {
        let items = b
            .writes
            .into_iter()
            .map(|item| {
                let id = item["id"].as_str().unwrap_or("").to_owned();
                let d = put_body(&item, &b.purpose).and_then(|d| validate_put(&id, &d).map(|_| d));
                (id, d)
            })
            .collect();
        let results = bulk_put(&mut tx, &s.settings.limits, &a.id, items).await?;
        tx.commit().await?;
        return Ok(Json(json!({"results":results})));
    }
    let mut results = Vec::with_capacity(b.writes.len());
    for item in b.writes {
        let id = item["id"].as_str().unwrap_or("").to_owned();
        let result = match item["op"].as_str() {
            Some("put") => match put_body(&item, &b.purpose) {
                Ok(d) => apply_put(&mut tx, &s.settings.limits, &a.id, &id, &d).await,
                Err(e) => Err(e),
            },
            Some("delete") => apply_delete(&mut tx, &a.id, &id, item["write_id"].as_str()).await,
            _ => Err(ApiError::invalid("invalid_batch")),
        };
        results.push(match result {
            Ok(mut v) => {
                v["id"] = json!(id);
                v
            }
            Err(e) if e.status.as_u16() < 500 => json!({"id":id,"error":e.detail}),
            Err(e) => return Err(e),
        });
    }
    tx.commit().await?;
    Ok(Json(json!({"results":results})))
}

/// The `RecordWrite` inside a batch item (`op`/`id` removed), which must match the batch purpose.
fn put_body(item: &Value, batch_purpose: &str) -> Result<RecordWrite> {
    let mut body = item.clone();
    let o = body
        .as_object_mut()
        .ok_or_else(|| ApiError::invalid("invalid_batch"))?;
    o.remove("op");
    o.remove("id");
    match serde_json::from_value::<RecordWrite>(body) {
        Ok(d) if d.purpose == batch_purpose => Ok(d),
        _ => Err(ApiError::invalid("invalid_request")),
    }
}

/// Deleting leaves a tombstone without ciphertext. Deletion wins over concurrent edits and is
/// idempotent; referenced photo objects become unreferenced and are collected by the worker.
async fn delete(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    Query(q): Query<DeleteQuery>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    lock_owner(&mut tx, &a.id).await?;
    let r = apply_delete(&mut tx, &a.id, &id, q.write_id.as_deref()).await?;
    tx.commit().await?;
    Ok(Json(r))
}
async fn apply_delete(
    tx: &mut sqlx::PgConnection,
    owner: &str,
    id: &str,
    write_id: Option<&str>,
) -> Result<Value> {
    opaque_id(id)?;
    if let Some(w) = write_id {
        opaque_id(w)?;
    }
    let r =
        sqlx::query("SELECT revision,deleted,purpose,object_refs FROM encrypted_records WHERE owner_id=$1 AND id=$2")
            .bind(owner)
            .bind(id)
            .fetch_optional(&mut *tx)
            .await?
            .ok_or_else(ApiError::unavailable)?;
    let revision: i32 = r.get("revision");
    if r.get::<bool, _>("deleted") {
        return Ok(json!({"deleted":true,"revision":revision,"replayed":true}));
    }
    let seq = next_seq(tx, owner).await?;
    sqlx::query("UPDATE encrypted_records SET deleted=true,envelope=NULL,object_refs='{}',revision=revision+1,seq=$3,write_id=$4,updated_at=now() WHERE owner_id=$1 AND id=$2").bind(owner).bind(id).bind(seq).bind(write_id).execute(&mut *tx).await?;
    // A deleted sticker's artwork stops counting at once and is removed by the worker.
    if r.get::<String, _>("purpose") == "sticker" {
        let refs: Vec<String> = r.get("object_refs");
        sqlx::query("UPDATE attachments SET expires_at=now() WHERE owner_id=$1 AND purpose='sticker' AND id=ANY($2)").bind(owner).bind(&refs).execute(&mut *tx).await?;
    }
    Ok(json!({"deleted":true,"revision":revision+1,"seq":seq}))
}
