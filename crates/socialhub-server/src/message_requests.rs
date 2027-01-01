//! Message requests from people one hasn't met, and server-side blocks
//! (docs/specs/message-requests.md).
//!
//! - Only accounts with a plan send them, a gift month included (owner, 1 Jan 2027): `402
//!   plan_required` otherwise, and guests get `403 signup_required`. Requests already sent or
//!   accepted, and their chats, stay.
//! - The first message is sealed on the sender's device to the recipient's receiving key
//!   (`message`) and to the sender's own (`sender_copy`). The server stores the ciphertext and
//!   routing data only.
//! - It can carry the sender's private name and picture as they are at that moment (`intro`),
//!   sealed to the recipient and of one fixed size. Only the recipient can fetch it, not after a
//!   decline, and a declined one is deleted after 30 days (`privacy::retention`).
//! - One request per sender and recipient, ever: sending again returns the same request, also
//!   after a silent decline (the sender keeps seeing `pending`). A pending request the other way
//!   gives `409 message_request_waiting`.
//! - Recipients who turned requests off, who blocked the sender or were blocked by them, and
//!   suspended recipients all answer the same `403 message_requests_off`.
//! - They arrive quietly: no push, no email and no in-app banner (owner, 6 Dec 2026).
//! - Accepting does not connect the two; it allows their 1:1 chat ([`accepted_pair`]).
//! - Blocking ends a connection between the two (like a disconnect, with key rotation),
//!   silently declines pending requests either way, keeps the blocked person's 1:1 messages and
//!   calls from the blocker without telling them, and refuses the blocker's own (`403 blocked`).
//!   Unblocking only removes the block.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits::{self, ClientIp},
    security::{current, current_device, opaque_id},
    state::AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{delete, get, post, put},
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::PgConnection;

/// Largest sealed message (base64 characters): 500 characters of text, padded, fit easily.
pub const MESSAGE_CHARS: usize = 4096;
/// The sealed private name and picture: always 128 KiB of plaintext (client core
/// `request_intro`), so its size says nothing.
const INTRO_BYTES: usize = 128 * 1024;
/// Base64 of it plus the 16-byte seal.
const INTRO_CHARS: usize = (INTRO_BYTES + 16).div_ceil(3) * 4;
fn valid_intro(v: &Value) -> bool {
    crate::invite_links::valid_sealed(v, INTRO_CHARS)
        && v["ciphertext"]
            .as_str()
            .is_some_and(|c| c.len() >= (INTRO_BYTES + 16) * 4 / 3)
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/message-requests", get(list).post(send))
        .route("/message-requests/{id}/accept", post(accept))
        .route("/message-requests/{id}/intro", get(intro))
        .route("/message-requests/{id}/decline", post(decline))
        .route("/message-requests/{id}/restore", post(restore))
        .route("/message-requests/{id}/chat", put(chat))
        .route("/blocks", get(blocks).post(block))
        .route("/blocks/{id}", delete(unblock))
}

/// Whether the pair has an accepted message request (either direction): their 1:1 chat is
/// allowed without an in-person connection.
pub async fn accepted_pair(c: &mut PgConnection, a: &str, b: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM message_requests WHERE state='accepted'
                       AND ((sender_id=$1 AND recipient_id=$2) OR (sender_id=$2 AND recipient_id=$1)))",
    )
    .bind(a)
    .bind(b)
    .fetch_one(c)
    .await?)
}
/// Whether either person blocked the other.
pub async fn blocked(c: &mut PgConnection, a: &str, b: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM account_blocks WHERE (blocker_id=$1 AND blocked_id=$2)
                                                       OR (blocker_id=$2 AND blocked_id=$1))",
    )
    .bind(a)
    .bind(b)
    .fetch_one(c)
    .await?)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Send {
    id: String,
    recipient_id: String,
    message: Value,
    sender_copy: Value,
    /// The sender's private name and picture, sealed to the recipient.
    #[serde(default)]
    intro: Option<Value>,
    /// The sender's commitment to the text (franking.rs); none from older apps.
    #[serde(default)]
    commitment: Option<String>,
}
async fn send(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<Send>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "signup_required"));
    }
    opaque_id(&d.id)?;
    opaque_id(&d.recipient_id)?;
    if d.recipient_id == a.id {
        return Err(ApiError::new(409, "own_message_request"));
    }
    if !crate::invite_links::valid_sealed(&d.message, MESSAGE_CHARS)
        || !crate::invite_links::valid_sealed(&d.sender_copy, MESSAGE_CHARS)
        || d.commitment
            .as_deref()
            .is_some_and(|c| !crate::franking::valid_commitment(c))
        || d.intro.as_ref().is_some_and(|i| !valid_intro(i))
    {
        return Err(ApiError::invalid("invalid_message_request"));
    }
    crate::strikes::check_not_suspended(&s, &a).await?;
    let mut tx = s.pool.begin().await?;
    let recipient: Option<(bool, Option<String>)> = sqlx::query_as(
        "SELECT message_requests_open, email FROM accounts WHERE id=$1 AND username IS NOT NULL",
    )
    .bind(&d.recipient_id)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((open, Some(_))) = recipient else {
        return Err(ApiError::unavailable());
    };
    // Already asked: the same request; a silent decline still reads as pending.
    let existing: Option<(String, String, Option<String>)> = sqlx::query_as(
        "SELECT id, state, chat_id FROM message_requests WHERE sender_id=$1 AND recipient_id=$2",
    )
    .bind(&a.id)
    .bind(&d.recipient_id)
    .fetch_optional(&mut *tx)
    .await?;
    if let Some((id, state, chat_id)) = existing {
        let state = if state == "declined" {
            "pending"
        } else {
            &state
        };
        return Ok(Json(json!({"id": id, "state": state, "chat_id": chat_id})));
    }
    let waiting: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM message_requests WHERE sender_id=$1 AND recipient_id=$2 AND state='pending')",
    )
    .bind(&d.recipient_id)
    .bind(&a.id)
    .fetch_one(&mut *tx)
    .await?;
    if waiting {
        return Err(ApiError::new(409, "message_request_waiting"));
    }
    if crate::social::connected(&mut tx, &a.id, &d.recipient_id).await? {
        return Err(ApiError::new(409, "already_connected"));
    }
    let suspended: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM account_restrictions WHERE account_id=$1 AND (review_required OR suspended_until > $2))",
    )
    .bind(&d.recipient_id)
    .bind(s.now())
    .fetch_one(&mut *tx)
    .await?;
    if !open || suspended || blocked(&mut tx, &a.id, &d.recipient_id).await? {
        return Err(ApiError::new(403, "message_requests_off"));
    }
    if s.settings.limits.message_requests_need_plan
        && !crate::quota::effective_plan(&mut tx, &s, &a)
            .await?
            .0
            .publishes()
    {
        return Err(crate::quota::plan_required("message_request"));
    }
    limits::check_actor_strict(
        &s,
        &a,
        &ip,
        "message_request",
        &s.settings.limits.message_requests,
        &s.settings.limits.message_requests,
        "message_request_rate_limited",
    )
    .await?;
    sqlx::query(
        "INSERT INTO message_requests(id,sender_id,recipient_id,message,sender_copy,intro,commitment) VALUES($1,$2,$3,$4,$5,$6,$7)",
    )
    .bind(&d.id)
    .bind(&a.id)
    .bind(&d.recipient_id)
    .bind(&d.message)
    .bind(&d.sender_copy)
    .bind(&d.intro)
    .bind(&d.commitment)
    .execute(&mut *tx)
    .await
    .map_err(|e| match e {
        sqlx::Error::Database(ref db) if db.is_unique_violation() => {
            ApiError::new(409, "message_request_exists")
        }
        e => e.into(),
    })?;
    tx.commit().await?;
    // Requests arrive quietly (owner, 6 Dec 2026): no push, no email, no banner; they wait at
    // the top of People until the recipient accepts or ignores them.
    Ok(Json(json!({"id": d.id, "state": "pending"})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ListQuery {
    #[serde(default)]
    declined: Option<bool>,
}
type ListRow = (
    String,
    String,
    String,
    Value,
    Option<String>,
    chrono::DateTime<chrono::Utc>,
    String,
    String,
    Option<String>,
    Option<i64>,
    String,
    String,
    String,
    Option<Value>,
    bool,
    Option<String>,
);
const PERSON: &str = "p.username,
    coalesce(nullif(left(p.public_profile::jsonb->>'name', 40), ''), p.username) AS name,
    nullif(left(p.public_profile::jsonb->>'city', 80), '') AS city,
    (SELECT version FROM profile_images i WHERE i.account_id=p.id AND i.kind='public') AS photo_version,
    p.receiving_public_key, p.signing_public_key, p.auth_public_key, p.pq_identity";
fn row_view(r: ListRow, incoming: bool) -> Value {
    let (
        id,
        person_id,
        state,
        sealed,
        chat_id,
        created_at,
        username,
        name,
        city,
        photo,
        recv,
        sign,
        auth,
        pq,
        intro,
        commitment,
    ) = r;
    let state = if !incoming && state == "declined" {
        "pending".to_owned()
    } else {
        state
    };
    let mut person = json!({"id": person_id, "username": username, "name": name, "city": city,
        "photo_version": photo, "receiving_public_key": recv, "signing_public_key": sign});
    if let Some(pq) = pq {
        // The PQ binding signs all classical keys, so the auth key travels with it.
        person["auth_public_key"] = json!(auth);
        person["pq"] = pq;
    }
    let mut v = json!({"id": id, "state": state, "chat_id": chat_id, "created_at": created_at,
        "commitment": commitment});
    if incoming {
        v["sender"] = person;
        v["message"] = sealed;
        v["intro"] = json!(intro);
    } else {
        v["recipient"] = person;
        v["sender_copy"] = sealed;
    }
    v
}
/// Incoming (pending and accepted, or only declined with `declined=true`; blocked senders are
/// left out) and outgoing requests (a decline reads as pending).
async fn list(
    State(s): State<AppState>,
    h: HeaderMap,
    crate::api::ApiQuery(q): crate::api::ApiQuery<ListQuery>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let states: &[&str] = if q.declined == Some(true) {
        &["declined"]
    } else {
        &["pending", "accepted"]
    };
    let incoming: Vec<ListRow> = sqlx::query_as(&format!(
        "SELECT r.id, r.sender_id, r.state, r.message::jsonb, r.chat_id, r.created_at, {PERSON}, r.intro IS NOT NULL, r.commitment
         FROM message_requests r JOIN accounts p ON p.id = r.sender_id
         WHERE r.recipient_id=$1 AND r.state = ANY($2)
           AND NOT EXISTS (SELECT 1 FROM account_blocks b WHERE b.blocker_id=$1 AND b.blocked_id=r.sender_id)
         ORDER BY r.created_at, r.id"
    ))
    .bind(&a.id)
    .bind(states)
    .fetch_all(&s.pool)
    .await?;
    let outgoing: Vec<ListRow> = if q.declined == Some(true) {
        vec![]
    } else {
        sqlx::query_as(&format!(
            "SELECT r.id, r.recipient_id, r.state, r.sender_copy::jsonb, r.chat_id, r.created_at, {PERSON}, false, r.commitment
             FROM message_requests r JOIN accounts p ON p.id = r.recipient_id
             WHERE r.sender_id=$1 ORDER BY r.created_at, r.id"
        ))
        .bind(&a.id)
        .fetch_all(&s.pool)
        .await?
    };
    Ok(Json(json!({
        "incoming": incoming.into_iter().map(|r| row_view(r, true)).collect::<Vec<_>>(),
        "outgoing": outgoing.into_iter().map(|r| row_view(r, false)).collect::<Vec<_>>(),
    })))
}

/// The sealed private name and picture of one incoming request, for its recipient only and not
/// after a decline or a block. Fetched per card, so the list stays small.
async fn intro(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let row: Option<(Option<Value>, String, String)> = sqlx::query_as(
        "SELECT r.intro::jsonb, p.id, p.signing_public_key
         FROM message_requests r JOIN accounts p ON p.id = r.sender_id
         WHERE r.id=$1 AND r.recipient_id=$2 AND r.state IN ('pending','accepted')
           AND NOT EXISTS (SELECT 1 FROM account_blocks b WHERE b.blocker_id=$2 AND b.blocked_id=r.sender_id)",
    )
    .bind(&id)
    .bind(&a.id)
    .fetch_optional(&s.pool)
    .await?;
    let (intro, sender, key) = row.ok_or_else(ApiError::unavailable)?;
    Ok(Json(json!({"id": id, "intro": intro,
        "sender": {"id": sender, "signing_public_key": key}})))
}

/// Move the recipient's own request from one state to another.
async fn transition(
    s: &AppState,
    h: &HeaderMap,
    id: &str,
    from: &str,
    to: &str,
) -> Result<Json<Value>> {
    let a = current(s, h).await?;
    opaque_id(id)?;
    let sender: Option<String> = sqlx::query_scalar(
        "UPDATE message_requests SET state=$4, decided_at=now()
         WHERE id=$1 AND recipient_id=$2 AND state=$3 RETURNING sender_id",
    )
    .bind(id)
    .bind(&a.id)
    .bind(from)
    .bind(to)
    .fetch_optional(&s.pool)
    .await?;
    let sender = sender.ok_or_else(ApiError::unavailable)?;
    Ok(Json(json!({"id": id, "state": to, "sender_id": sender})))
}
async fn accept(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    transition(&s, &h, &id, "pending", "accepted").await
}
async fn decline(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    transition(&s, &h, &id, "pending", "declined").await
}
async fn restore(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    transition(&s, &h, &id, "declined", "pending").await
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ChatLink {
    chat_id: String,
}
/// The recipient records the chat that the accepted request opened; both of them have to be
/// in it.
async fn chat(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<ChatLink>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    opaque_id(&d.chat_id)?;
    let updated = sqlx::query(
        "UPDATE message_requests r SET chat_id=$3
         WHERE r.id=$1 AND r.recipient_id=$2 AND r.state='accepted'
           AND (SELECT count(*) FROM conversation_members m WHERE m.conversation_id=$3 AND m.active
                AND m.account_id IN (r.sender_id, r.recipient_id)) = 2",
    )
    .bind(&id)
    .bind(&a.id)
    .bind(&d.chat_id)
    .execute(&s.pool)
    .await?;
    if updated.rows_affected() == 0 {
        return Err(ApiError::unavailable());
    }
    Ok(Json(json!({"id": id, "chat_id": d.chat_id})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Block {
    account_id: String,
}
async fn block(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Block>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&d.account_id)?;
    if d.account_id == a.id {
        return Err(ApiError::invalid("invalid_block"));
    }
    // A guest can block the people who can reach them: connected, or in a chat together.
    if a.anonymous() && !reachable(&s, &a.id, &d.account_id).await? {
        return Err(ApiError::new(403, "account_required"));
    }
    let count: i64 = sqlx::query_scalar("SELECT count(*) FROM account_blocks WHERE blocker_id=$1")
        .bind(&a.id)
        .fetch_one(&s.pool)
        .await?;
    if count >= 2000 {
        return Err(ApiError::new(409, "block_limit"));
    }
    let mut tx = s.pool.begin().await?;
    sqlx::query(
        "INSERT INTO account_blocks(blocker_id,blocked_id)
         SELECT $1, id FROM accounts WHERE id=$2 ON CONFLICT DO NOTHING",
    )
    .bind(&a.id)
    .bind(&d.account_id)
    .execute(&mut *tx)
    .await?;
    // A block ends the connection like a disconnect (both directions, key rotation) ...
    let ended = crate::social::connected(&mut tx, &a.id, &d.account_id).await?
        && crate::social::end_connection(&mut tx, &a.id, &d.account_id).await?;
    // ... and silently declines pending requests either way (the sender keeps seeing pending).
    sqlx::query(
        "UPDATE message_requests SET state='declined', decided_at=now()
         WHERE state='pending' AND ((sender_id=$1 AND recipient_id=$2) OR (sender_id=$2 AND recipient_id=$1))",
    )
    .bind(&a.id)
    .bind(&d.account_id)
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    // Guests have no audience keys, so there is nothing for them to rotate.
    let rotate = ended && !a.anonymous();
    Ok(Json(
        json!({"blocked": d.account_id, "disconnected": ended, "rotation_required": rotate}),
    ))
}
/// Whether the two are connected or share a chat (one-to-one or group, also one since left).
async fn reachable(s: &AppState, a: &str, b: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM connections WHERE owner_id=$1 AND peer_id=$2 AND active)
             OR EXISTS(SELECT 1 FROM conversation_members x
                       JOIN conversation_members y ON y.conversation_id=x.conversation_id
                       WHERE x.account_id=$1 AND y.account_id=$2)",
    )
    .bind(a)
    .bind(b)
    .fetch_one(&s.pool)
    .await?)
}
/// Whether `blocker` blocked `blocked` (one direction): their messages and calls no longer
/// reach the blocker, without the blocked person being told.
pub async fn blocked_by(c: &mut PgConnection, blocker: &str, blocked: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM account_blocks WHERE blocker_id=$1 AND blocked_id=$2)",
    )
    .bind(blocker)
    .bind(blocked)
    .fetch_one(c)
    .await?)
}
async fn unblock(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    sqlx::query("DELETE FROM account_blocks WHERE blocker_id=$1 AND blocked_id=$2")
        .bind(&a.id)
        .bind(&id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"unblocked": id})))
}
async fn blocks(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let ids: Vec<String> = sqlx::query_scalar(
        "SELECT blocked_id FROM account_blocks WHERE blocker_id=$1 ORDER BY created_at",
    )
    .bind(&a.id)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(json!({"blocked": ids})))
}
