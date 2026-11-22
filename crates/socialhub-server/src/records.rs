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

const PURPOSES: [&str; 3] = ["contact", "private_profile", "device_state"];
const MAX_OBJECT_REFS: usize = 4;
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
    let r = apply_put(&mut tx, &a.id, &id, &d).await?;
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
async fn apply_put(
    tx: &mut sqlx::PgConnection,
    owner: &str,
    id: &str,
    d: &RecordWrite,
) -> Result<Value> {
    opaque_id(id)?;
    purpose(&d.purpose).map_err(|_| ApiError::invalid("invalid_request"))?;
    if d.expected_revision < 0 || d.object_refs.len() > MAX_OBJECT_REFS {
        return Err(ApiError::invalid("invalid_request"));
    }
    if let Some(w) = &d.write_id {
        opaque_id(w)?;
    }
    for r in &d.object_refs {
        opaque_id(r)?;
    }
    envelope(&d.envelope, false)?;
    let r = sqlx::query(
        "SELECT revision,purpose,deleted,write_id FROM encrypted_records WHERE owner_id=$1 AND id=$2",
    )
    .bind(owner)
    .bind(id)
    .fetch_optional(&mut *tx)
    .await?;
    if let Some(r) = &r {
        if r.get::<String, _>("purpose") != d.purpose {
            return Err(ApiError::new(409, "wrong_purpose"));
        }
        let revision: i32 = r.get("revision");
        // A retried request whose first response was lost: report the committed result.
        if d.write_id.is_some()
            && r.get::<Option<String>, _>("write_id") == d.write_id
            && revision == d.expected_revision + 1
        {
            return Ok(json!({"revision":revision,"replayed":true}));
        }
        if r.get::<bool, _>("deleted") {
            return Err(ApiError::new(410, "record_deleted"));
        }
    }
    if r.as_ref().map(|r| r.get::<i32, _>("revision")).unwrap_or(0) != d.expected_revision {
        return Err(ApiError::new(409, "stale_revision"));
    }
    if !d.object_refs.is_empty() {
        // Records may reference only the owner's own, not yet expired, contact objects.
        let owned: i64 = sqlx::query_scalar("SELECT count(*) FROM attachments WHERE id=ANY($1) AND owner_id=$2 AND purpose='contact' AND status<>'expired'").bind(&d.object_refs).bind(owner).fetch_one(&mut *tx).await?;
        let mut unique = d.object_refs.clone();
        unique.sort();
        unique.dedup();
        if owned != unique.len() as i64 {
            return Err(ApiError::invalid("invalid_object_ref"));
        }
    }
    let seq = next_seq(tx, owner).await?;
    sqlx::query("INSERT INTO encrypted_records(owner_id,id,purpose,revision,envelope,updated_at,seq,deleted,write_id,object_refs)VALUES($1,$2,$3,$4,$5,now(),$6,false,$7,$8) ON CONFLICT(owner_id,id) DO UPDATE SET revision=excluded.revision,envelope=excluded.envelope,updated_at=now(),seq=excluded.seq,write_id=excluded.write_id,object_refs=excluded.object_refs").bind(owner).bind(id).bind(&d.purpose).bind(d.expected_revision+1).bind(&d.envelope).bind(seq).bind(&d.write_id).bind(&d.object_refs).execute(&mut *tx).await?;
    Ok(json!({"revision":d.expected_revision+1,"seq":seq}))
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
    let mut results = Vec::with_capacity(b.writes.len());
    for item in b.writes {
        let id = item["id"].as_str().unwrap_or("").to_owned();
        let result = match item["op"].as_str() {
            Some("put") => {
                let mut body = item.clone();
                let o = body
                    .as_object_mut()
                    .ok_or_else(|| ApiError::invalid("invalid_batch"))?;
                o.remove("op");
                o.remove("id");
                match serde_json::from_value::<RecordWrite>(body) {
                    Ok(d) if d.purpose == b.purpose => apply_put(&mut tx, &a.id, &id, &d).await,
                    _ => Err(ApiError::invalid("invalid_request")),
                }
            }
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
        sqlx::query("SELECT revision,deleted FROM encrypted_records WHERE owner_id=$1 AND id=$2")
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
    Ok(json!({"deleted":true,"revision":revision+1,"seq":seq}))
}
