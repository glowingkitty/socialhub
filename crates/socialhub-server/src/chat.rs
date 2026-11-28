//! Durable encrypted messaging, archive grants, attachments, and public events.
use crate::api::ApiJson;
use crate::api::ApiQuery as Query;
use crate::{
    error::{ApiError, Result},
    limits::ClientIp,
    security::{self, binary, digest, envelope, exact, opaque_id, string, verify},
    state::{paid, public, Account},
    AppState,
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
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use sqlx::{FromRow, PgConnection, Row};
use std::collections::HashSet;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/devices/{device_id}/key-package", put(package_write))
        .route("/people/{account_id}/key-packages", get(packages))
        .route(
            "/chats/{conversation_id}/key-packages/{account_id}/claim",
            post(package_claim),
        )
        .route("/chats", post(chat_create).get(chats))
        .route("/chats/{conversation_id}", get(chat_get))
        .route(
            "/chats/{conversation_id}/messages",
            post(chat_send).get(chat_messages),
        )
        .route(
            "/chats/{conversation_id}/archive-grants",
            get(archive_grants),
        )
        .route("/attachments", post(attachment_create))
        .route(
            "/attachments/{object_id}/bytes",
            put(attachment_upload).get(attachment_download),
        )
        .route("/events", post(event_create).get(events))
        .route("/events/{event_id}/join", post(event_join))
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Packet {
    message: Value,
    signature: String,
}
impl Packet {
    fn validate(&self) -> Result<()> {
        if !self.message.is_object() || self.signature.len() > 128 {
            return Err(ApiError::invalid("invalid_request"));
        }
        Ok(())
    }
    fn value(&self) -> Value {
        json!({"message":self.message,"signature":self.signature})
    }
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct DeviceWrite {
    adapter: String,
    packet: Packet,
}
fn adapter(v: &str) -> Result<()> {
    if !matches!(v, "openmls" | "mls-rs") {
        return Err(ApiError::invalid("invalid_adapter"));
    }
    Ok(())
}
#[derive(FromRow, Serialize)]
pub(crate) struct Conversation {
    id: String,
    adapter: String,
    pub(crate) sequence: i32,
    owner_id: String,
    epoch_id: Option<String>,
}
pub(crate) async fn member(
    conn: &mut PgConnection,
    id: &str,
    account: &str,
    lock: bool,
) -> Result<Conversation> {
    opaque_id(id)?;
    let sql = if lock {
        "SELECT * FROM conversations WHERE id=$1 FOR UPDATE"
    } else {
        "SELECT * FROM conversations WHERE id=$1"
    };
    let conversation = sqlx::query_as(sql)
        .bind(id)
        .fetch_optional(&mut *conn)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    // Check membership after the lock has been acquired. A statement-level
    // snapshot taken before waiting must not authorize a concurrently removed member.
    if !active_member(conn, id, account).await? {
        return Err(ApiError::unavailable());
    }
    Ok(conversation)
}
async fn active_member(conn: &mut PgConnection, chat: &str, account: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND account_id=$2 AND active)",
    )
    .bind(chat)
    .bind(account)
    .fetch_one(conn)
    .await?)
}
async fn person(conn: &mut PgConnection, id: &str) -> Result<Account> {
    opaque_id(id)?;
    sqlx::query_as("SELECT * FROM accounts WHERE id=$1")
        .bind(id)
        .fetch_optional(conn)
        .await?
        .ok_or_else(ApiError::unavailable)
}

async fn package_write(
    State(s): State<AppState>,
    Path(device): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<DeviceWrite>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&device)?;
    if a.anonymous() && device != a.id {
        return Err(ApiError::new(403, "device_id_mismatch"));
    }
    adapter(&d.adapter)?;
    d.packet.validate()?;
    let m = &d.packet.message;
    if !exact(
        m,
        &[
            "purpose",
            "account_id",
            "device_id",
            "package_id",
            "adapter",
            "key_package",
        ],
    ) || m["purpose"] != "mls-key-package"
        || m["account_id"] != a.id
        || m["device_id"] != device
        || m["adapter"] != d.adapter
    {
        return Err(ApiError::invalid("invalid_package"));
    }
    if binary(&m["key_package"], None)?.len() > 256_000 {
        return Err(ApiError::new(413, "package_too_large"));
    }
    verify(&a.signing_public_key, m, &d.packet.signature)?;
    let id = opaque_id(string(m, "package_id")?)?;
    let mut tx = s.pool.begin().await?;
    let count: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM device_packages WHERE account_id=$1 AND claimed_by IS NULL",
    )
    .bind(&a.id)
    .fetch_one(&mut *tx)
    .await?;
    if count >= 64 {
        return Err(ApiError::new(429, "key_package_pool_full"));
    }
    let old: Option<(String, Value)> =
        sqlx::query_as("SELECT account_id,package FROM device_packages WHERE id=$1")
            .bind(id)
            .fetch_optional(&mut *tx)
            .await?;
    if let Some((owner, packet)) = old {
        if owner != a.id || packet != d.packet.value() {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
    } else {
        sqlx::query("INSERT INTO device_packages (id,account_id,device_id,adapter,package) VALUES ($1,$2,$3,$4,$5)").bind(id).bind(&a.id).bind(device).bind(d.adapter).bind(d.packet.value()).execute(&mut *tx).await?;
    }
    tx.commit().await?;
    Ok(Json(json!({"stored":true})))
}
#[derive(Deserialize)]
struct PackageQuery {
    #[serde(default = "default_adapter")]
    adapter: String,
}
fn default_adapter() -> String {
    "openmls".into()
}
async fn packages(
    State(s): State<AppState>,
    Path(id): Path<String>,
    Query(q): Query<PackageQuery>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let viewer = security::current_device(&s, &h).await?;
    adapter(&q.adapter)?;
    let mut conn = s.pool.acquire().await?;
    let a = person(&mut conn, &id).await?;
    if !crate::api::peer_visible(&mut conn, &viewer.id, &id).await? {
        paid(&s.settings, &viewer)?;
        paid(&s.settings, &a).map_err(|_| ApiError::unavailable())?;
    }
    let rows:Vec<(String,Value)>=sqlx::query_as("SELECT device_id,package FROM device_packages WHERE account_id=$1 AND adapter=$2 AND claimed_by IS NULL").bind(id).bind(q.adapter).fetch_all(&mut *conn).await?;
    Ok(Json(
        json!({"account":public(&a),"packages":rows.into_iter().map(|(device_id,packet)|json!({"device_id":device_id,"packet":packet})).collect::<Vec<_>>()}),
    ))
}
#[derive(Deserialize)]
struct ClaimQuery {
    device_id: Option<String>,
}
async fn package_claim(
    State(s): State<AppState>,
    Path((chat, id)): Path<(String, String)>,
    Query(q): Query<ClaimQuery>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let c = member(&mut tx, &chat, &a.id, true).await?;
    if c.owner_id != a.id {
        return Err(ApiError::new(403, "owner_required"));
    }
    let peer = person(&mut tx, &id).await?;
    if (paid(&s.settings, &a).is_err() || paid(&s.settings, &peer).is_err())
        && !active_member(&mut tx, &chat, &peer.id).await?
        && !crate::social::connected(&mut tx, &a.id, &peer.id).await?
    {
        return Err(ApiError::new(403, "in_person_connection_required"));
    }
    let device = q.device_id.filter(|v| !v.is_empty());
    if let Some(v) = &device {
        opaque_id(v)?;
    }
    let row:Option<(String,Value)>=sqlx::query_as("SELECT id,package FROM device_packages WHERE account_id=$1 AND adapter=$2 AND claimed_by IS NULL AND ($3::text IS NULL OR device_id=$3) LIMIT 1 FOR UPDATE SKIP LOCKED").bind(id).bind(c.adapter).bind(device).fetch_optional(&mut *tx).await?;
    let (package_id, package) =
        row.ok_or_else(|| ApiError::new(409, "peer_key_package_pending"))?;
    sqlx::query("UPDATE device_packages SET claimed_by=$1 WHERE id=$2")
        .bind(chat)
        .bind(&package_id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(
        json!({"account":public(&peer),"package":package,"package_id":package_id}),
    ))
}
async fn check_new_members(
    conn: &mut PgConnection,
    settings: &crate::Settings,
    owner: &str,
    members: &HashSet<String>,
    added: Option<&str>,
) -> Result<()> {
    let ids: Vec<&str> = members.iter().map(String::as_str).collect();
    let actors: Vec<Account> = sqlx::query_as("SELECT * FROM accounts WHERE id=ANY($1)")
        .bind(&ids)
        .fetch_all(&mut *conn)
        .await?;
    if actors.len() != members.len() {
        return Err(ApiError::unavailable());
    }
    if actors.iter().any(Account::anonymous) && members.len() > crate::anonymous::GROUP_LIMIT {
        return Err(ApiError::invalid("anonymous_group_limit"));
    }
    let edges: HashSet<(String, String)> = sqlx::query_as(
        "SELECT owner_id,peer_id FROM connections WHERE owner_id=ANY($1) AND peer_id=ANY($1) AND active",
    )
    .bind(&ids)
    .fetch_all(conn)
    .await?
    .into_iter()
    .collect();
    for (i, a) in actors.iter().enumerate() {
        for b in &actors[i + 1..] {
            if added.is_some_and(|id| a.id != id && b.id != id) {
                continue;
            }
            let owner_pair = a.id == owner || b.id == owner;
            let unentitled = paid(settings, a).is_err() || paid(settings, b).is_err();
            if (a.anonymous() || b.anonymous() || (owner_pair && unentitled))
                && !edges.contains(&(a.id.clone(), b.id.clone()))
            {
                return Err(ApiError::new(403, "in_person_connection_required"));
            }
        }
    }
    Ok(())
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ChatCreate {
    id: String,
    adapter: String,
    members: Vec<String>,
}
async fn chat_create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<ChatCreate>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&d.id)?;
    adapter(&d.adapter)?;
    if d.members.is_empty() || d.members.len() > 100 {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut ids: HashSet<String> = d.members.into_iter().collect();
    ids.insert(a.id.clone());
    if ids.len() > 100 {
        return Err(ApiError::invalid("too_many_members"));
    }
    let mut tx = s.pool.begin().await?;
    for id in &ids {
        opaque_id(id)?;
    }
    let old: Option<Conversation> = sqlx::query_as("SELECT * FROM conversations WHERE id=$1")
        .bind(&d.id)
        .fetch_optional(&mut *tx)
        .await?;
    if let Some(c) = old {
        if c.owner_id != a.id || c.adapter != d.adapter {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
        return Ok(Json(json!({"id":d.id,"sequence":c.sequence})));
    }
    check_new_members(&mut tx, &s.settings, &a.id, &ids, None).await?;
    sqlx::query("INSERT INTO conversations (id,owner_id,adapter,sequence) VALUES ($1,$2,$3,0)")
        .bind(&d.id)
        .bind(a.id)
        .bind(d.adapter)
        .execute(&mut *tx)
        .await?;
    for id in ids {
        sqlx::query("INSERT INTO conversation_members (conversation_id,account_id,active) VALUES ($1,$2,true)").bind(&d.id).bind(id).execute(&mut *tx).await?;
    }
    tx.commit().await?;
    Ok(Json(json!({"id":d.id,"sequence":0})))
}
async fn chats(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let rows:Vec<Conversation>=sqlx::query_as("SELECT c.* FROM conversations c JOIN conversation_members m ON m.conversation_id=c.id WHERE m.account_id=$1 AND m.active").bind(&a.id).fetch_all(&mut *conn).await?;
    // Since when others' messages wait for this account's reply (reply reminders, unanswered
    // highlight); null when the account wrote last. Metadata the server already has.
    let waiting = crate::reminders::waiting(&mut conn, &a.id).await?;
    let chats: Vec<Value> = rows
        .iter()
        .map(|c| {
            let mut v = serde_json::to_value(c).expect("conversation JSON");
            v["waiting_since"] = json!(waiting.get(&c.id).map(|t| t.to_rfc3339()));
            v
        })
        .collect();
    Ok(Json(json!({"chats":chats})))
}
async fn chat_get(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let c = member(&mut conn, &id, &a.id, false).await?;
    let people:Vec<Account>=sqlx::query_as("SELECT a.* FROM accounts a JOIN conversation_members m ON m.account_id=a.id WHERE m.conversation_id=$1 AND m.active").bind(id).fetch_all(&mut *conn).await?;
    let mut v = serde_json::to_value(c).expect("conversation JSON");
    v["members"] = json!(people.iter().map(public).collect::<Vec<_>>());
    Ok(Json(v))
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct ChatWrite {
    expected_sequence: i32,
    packet: Packet,
    #[serde(default)]
    epoch: Option<Value>,
    #[serde(default)]
    grants: Vec<Packet>,
    #[serde(default)]
    add_member: Option<String>,
    #[serde(default)]
    remove_member: Option<String>,
}
async fn chat_send(
    State(s): State<AppState>,
    ip: ClientIp,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<ChatWrite>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    d.packet.validate()?;
    if d.expected_sequence < 0 || d.grants.len() > 100 {
        return Err(ApiError::invalid("invalid_request"));
    }
    for g in &d.grants {
        g.validate()?;
    }
    let mut tx = s.pool.begin().await?;
    let mut c = member(&mut tx, &id, &a.id, true).await?;
    let m = &d.packet.message;
    if !exact(
        m,
        &[
            "v",
            "purpose",
            "message_id",
            "conversation_id",
            "sender_id",
            "sender_device_id",
            "destination_device_id",
            "kind",
            "epoch_id",
            "destination_id",
            "mls_message",
            "archive",
        ],
    ) || m["v"] != 1
        || m["purpose"] != "chat-message"
        || m["conversation_id"] != c.id
        || m["sender_id"] != a.id
        || !matches!(
            m["kind"].as_str(),
            Some("application" | "commit" | "welcome" | "reset")
        )
    {
        return Err(ApiError::invalid("invalid_message"));
    }
    let message_id = opaque_id(string(m, "message_id")?)?;
    opaque_id(string(m, "sender_device_id")?)?;
    verify(&a.signing_public_key, m, &d.packet.signature)?;
    // Guests get a small cap so files cannot travel inline (they cannot upload attachments).
    if binary(&m["mls_message"], None)?.len() > s.settings.limits.message_bytes(&a) {
        return Err(ApiError::new(413, "message_too_large"));
    }
    let request_hash = digest(&serde_json::to_value(&d).expect("message JSON"));
    let old: Option<(String, i32, String, DateTime<Utc>)> =
        sqlx::query_as("SELECT id,sequence,request_hash,created_at FROM chat_messages WHERE id=$1")
            .bind(message_id)
            .fetch_optional(&mut *tx)
            .await?;
    if let Some((id, sequence, hash, created_at)) = old {
        if hash != request_hash {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
        return Ok(Json(
            json!({"id":id,"sequence":sequence,"duplicate":true,"created_at":created_at.to_rfc3339()}),
        ));
    }
    if c.sequence != d.expected_sequence {
        return Err(ApiError::new(409, "stale_chat_sequence"));
    }
    if m["kind"] == "application" {
        let l = &s.settings.limits;
        crate::limits::check_actor(
            &s,
            &a,
            &ip,
            "message",
            &l.tier(&a).messages,
            &l.per_ip.guest_messages,
            "message_rate_limited",
        )
        .await?;
    }
    let mut members: HashSet<String> = sqlx::query_scalar::<_, String>(
        "SELECT account_id FROM conversation_members WHERE conversation_id=$1 AND active",
    )
    .bind(&c.id)
    .fetch_all(&mut *tx)
    .await?
    .into_iter()
    .collect();
    let add = d.add_member.as_deref().filter(|v| !v.is_empty());
    let remove = d.remove_member.as_deref().filter(|v| !v.is_empty());
    if add.is_some() || remove.is_some() {
        if c.owner_id != a.id || m["kind"] != "commit" || add.is_some() == remove.is_some() {
            return Err(ApiError::new(403, "membership_change_not_authorized"));
        }
        if let Some(id) = add {
            opaque_id(id)?;
            if members.contains(id) {
                return Err(ApiError::new(409, "invalid_membership_change"));
            }
            members.insert(id.into());
            if members.len() > 100 {
                return Err(ApiError::invalid("too_many_members"));
            }
            check_new_members(&mut tx, &s.settings, &c.owner_id, &members, Some(id)).await?;
            sqlx::query("INSERT INTO conversation_members (conversation_id,account_id,active) VALUES($1,$2,true) ON CONFLICT(conversation_id,account_id) DO UPDATE SET active=true").bind(&c.id).bind(id).execute(&mut *tx).await?;
        }
        if let Some(id) = remove {
            opaque_id(id)?;
            if !members.contains(id) || id == a.id {
                return Err(ApiError::new(409, "invalid_membership_change"));
            }
            sqlx::query("UPDATE conversation_members SET active=false WHERE conversation_id=$1 AND account_id=$2").bind(&c.id).bind(id).execute(&mut *tx).await?;
            members.remove(id);
        }
        if d.epoch.is_none() {
            return Err(ApiError::invalid("fresh_archive_epoch_required"));
        }
    }
    if let Some(ep) = &d.epoch {
        if !matches!(m["kind"].as_str(), Some("commit" | "reset")) || c.owner_id != a.id {
            return Err(ApiError::new(403, "epoch_change_not_authorized"));
        }
        if !exact(ep, &["id", "previous_epoch_id", "manifest", "signature"])
            || ep["previous_epoch_id"] != json!(c.epoch_id)
        {
            return Err(ApiError::new(409, "stale_archive_epoch"));
        }
        let epoch_id = opaque_id(string(ep, "id")?)?;
        let expected = json!({"purpose":"chat-archive-epoch","conversation_id":c.id,"epoch_id":epoch_id,"previous_epoch_id":c.epoch_id,"author_id":a.id});
        if ep["manifest"] != expected {
            return Err(ApiError::invalid("invalid_epoch_manifest"));
        }
        verify(
            &a.signing_public_key,
            &ep["manifest"],
            string(ep, "signature")?,
        )?;
        sqlx::query("INSERT INTO chat_epochs(id,conversation_id,manifest) VALUES($1,$2,$3)")
            .bind(epoch_id)
            .bind(&c.id)
            .bind(json!({"message":ep["manifest"],"signature":ep["signature"]}))
            .execute(&mut *tx)
            .await?;
        let mut recipients = HashSet::new();
        for packet in &d.grants {
            let g = &packet.message;
            let ctx = &g["context"];
            if !ctx.is_object() {
                return Err(ApiError::invalid("invalid_grant_context"));
            }
            if !exact(g, &["context", "grant"])
                || *ctx
                    != json!({"purpose":"chat-archive-grant","conversation_id":c.id,"epoch_id":epoch_id,"recipient_id":ctx["recipient_id"],"author_id":a.id})
            {
                return Err(ApiError::invalid("invalid_grant_context"));
            }
            let recipient = opaque_id(string(ctx, "recipient_id")?)?;
            if !members.contains(recipient) || !recipients.insert(recipient.to_owned()) {
                return Err(ApiError::new(403, "grant_not_authorized"));
            }
            verify(&a.signing_public_key, g, &packet.signature)?;
            envelope(&g["grant"], true)?;
            sqlx::query(
                "INSERT INTO archive_grants(epoch_id,recipient_id,packet) VALUES($1,$2,$3)",
            )
            .bind(epoch_id)
            .bind(recipient)
            .bind(packet.value())
            .execute(&mut *tx)
            .await?;
        }
        if recipients != members {
            return Err(ApiError::new(409, "incomplete_archive_grants"));
        }
        c.epoch_id = Some(epoch_id.into());
    } else if !d.grants.is_empty() {
        return Err(ApiError::invalid("unexpected_grants"));
    }
    if m["kind"] == "application" {
        sqlx::query("SELECT id FROM accounts WHERE id=$1 FOR UPDATE")
            .bind(&a.id)
            .fetch_one(&mut *tx)
            .await?;
        let used:i64=sqlx::query_scalar("SELECT count(*) FROM chat_messages WHERE sender_id=$1 AND kind='application' AND created_at >= $2").bind(&a.id).bind(Utc::now().date_naive().and_hms_opt(0,0,0).unwrap().and_utc()).fetch_one(&mut *tx).await?;
        let allowance = match crate::limits::Plan::from_column(&a.plan) {
            crate::limits::Plan::Free => 50,
            crate::limits::Plan::Plus => 500,
            crate::limits::Plan::Pro | crate::limits::Plan::Max => 1500,
        };
        if used >= allowance {
            return Err(ApiError::new(429, "daily_message_limit"));
        }
        if m["epoch_id"] != json!(c.epoch_id) || m["archive"].is_null() {
            return Err(ApiError::new(409, "stale_archive_epoch"));
        }
        envelope(&m["archive"], false)?;
        if !m["destination_id"].is_null() {
            return Err(ApiError::invalid("invalid_destination"));
        }
    } else {
        if !m["archive"].is_null() {
            return Err(ApiError::invalid("unexpected_archive"));
        }
        if m["kind"] == "welcome" {
            if c.owner_id != a.id
                || !m["destination_id"]
                    .as_str()
                    .is_some_and(|v| members.contains(v))
            {
                return Err(ApiError::new(403, "invalid_destination"));
            }
            opaque_id(string(m, "destination_device_id")?)?;
        }
    }
    if m["kind"] == "reset" && (c.owner_id != a.id || d.epoch.is_none()) {
        return Err(ApiError::new(403, "owner_recovery_required"));
    }
    c.sequence += 1;
    // PostgreSQL timestamps and the existing Python wire format use microseconds.
    // Keep the initial response identical to a later idempotent retry.
    let created = DateTime::from_timestamp_micros(Utc::now().timestamp_micros())
        .expect("current time fits the PostgreSQL timestamp range");
    sqlx::query("UPDATE conversations SET sequence=$1,epoch_id=$2 WHERE id=$3")
        .bind(c.sequence)
        .bind(&c.epoch_id)
        .bind(&c.id)
        .execute(&mut *tx)
        .await?;
    sqlx::query("INSERT INTO chat_messages(id,conversation_id,sequence,sender_id,kind,epoch_id,destination_id,packet,request_hash,created_at,expires_at) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)")
        .bind(message_id).bind(&c.id).bind(c.sequence).bind(&a.id).bind(string(m,"kind")?).bind(m["epoch_id"].as_str()).bind(m["destination_id"].as_str()).bind(d.packet.value()).bind(request_hash).bind(created).bind(created+Duration::days(30)).execute(&mut *tx).await?;
    sqlx::query("INSERT INTO outbox(topic,object_id) VALUES('chat.message',$1)")
        .bind(message_id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(
        json!({"id":message_id,"sequence":c.sequence,"duplicate":false,"created_at":created.to_rfc3339()}),
    ))
}

#[derive(Deserialize)]
struct Page {
    #[serde(default)]
    after: i32,
    #[serde(default = "page_limit")]
    limit: i64,
}
fn page_limit() -> i64 {
    100
}
async fn chat_messages(
    State(s): State<AppState>,
    Path(id): Path<String>,
    Query(q): Query<Page>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    member(&mut conn, &id, &a.id, false).await?;
    if q.after < 0 || !(1..=200).contains(&q.limit) {
        return Err(ApiError::invalid("invalid_page"));
    }
    let rows=sqlx::query("SELECT * FROM chat_messages WHERE conversation_id=$1 AND sequence>$2 AND expires_at>now() ORDER BY sequence LIMIT $3").bind(id).bind(q.after).bind(q.limit).fetch_all(&mut *conn).await?;
    let cursor = rows
        .last()
        .map(|r| r.get::<i32, _>("sequence"))
        .unwrap_or(q.after);
    let has_more = rows.len() as i64 == q.limit;
    let mut out = vec![];
    for row in rows {
        let kind: String = row.get("kind");
        if kind == "welcome"
            && row.get::<Option<String>, _>("destination_id").as_deref() != Some(&a.id)
        {
            continue;
        }
        if kind == "application" {
            let granted: bool = sqlx::query_scalar(
                "SELECT EXISTS(SELECT 1 FROM archive_grants WHERE epoch_id=$1 AND recipient_id=$2)",
            )
            .bind(row.get::<Option<String>, _>("epoch_id"))
            .bind(&a.id)
            .fetch_one(&mut *conn)
            .await?;
            if !granted {
                continue;
            }
        }
        let sender = person(&mut conn, &row.get::<String, _>("sender_id")).await?;
        out.push(json!({"id":row.get::<String,_>("id"),"sequence":row.get::<i32,_>("sequence"),"created_at":row.get::<DateTime<Utc>,_>("created_at").to_rfc3339(),"packet":row.get::<Value,_>("packet"),"sender":public(&sender)}));
    }
    Ok(Json(
        json!({"messages":out,"next_cursor":cursor,"has_more":has_more}),
    ))
}
async fn archive_grants(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    member(&mut conn, &id, &a.id, false).await?;
    let rows:Vec<(String,Value,Value)>=sqlx::query_as("SELECT g.epoch_id,g.packet,e.manifest FROM archive_grants g JOIN chat_epochs e ON e.id=g.epoch_id WHERE e.conversation_id=$1 AND g.recipient_id=$2").bind(id).bind(a.id).fetch_all(&mut *conn).await?;
    let mut out = vec![];
    for (epoch_id, packet, manifest) in rows {
        let author = person(&mut conn, string(&manifest["message"], "author_id")?).await?;
        out.push(json!({"epoch_id":epoch_id,"packet":packet,"manifest":manifest,"author":public(&author)}));
    }
    Ok(Json(json!({"grants":out})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct AttachmentCreate {
    id: String,
    purpose: String,
    #[serde(default)]
    conversation_id: Option<String>,
    size: i64,
    digest: String,
}
#[derive(FromRow)]
struct Attachment {
    id: String,
    owner_id: String,
    conversation_id: Option<String>,
    purpose: String,
    size: i64,
    digest: String,
    status: String,
    expires_at: Option<DateTime<Utc>>,
}
async fn attachment_create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<AttachmentCreate>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    // Guests receive files but cannot send any (docs/specs/chat-attachments.md).
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    opaque_id(&d.id)?;
    if !matches!(d.purpose.as_str(), "chat" | "contact" | "history_relay")
        || !(40..=20 * 1024 * 1024).contains(&d.size)
        || d.digest.len() != 64
        || !d
            .digest
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut tx = s.pool.begin().await?;
    let expiry = if d.purpose == "contact" {
        if d.conversation_id.is_some() {
            return Err(ApiError::invalid("invalid_contact_attachment"));
        }
        None
    } else {
        let id = d
            .conversation_id
            .as_deref()
            .filter(|v| !v.is_empty())
            .ok_or_else(|| ApiError::invalid("conversation_required"))?;
        member(&mut tx, id, &a.id, false).await?;
        Some(
            Utc::now()
                + if d.purpose == "chat" {
                    Duration::days(7)
                } else {
                    Duration::hours(1)
                },
        )
    };
    let old: Option<Attachment> = sqlx::query_as("SELECT * FROM attachments WHERE id=$1")
        .bind(&d.id)
        .fetch_optional(&mut *tx)
        .await?;
    if let Some(o) = old {
        if (o.owner_id, o.purpose, o.size, o.digest)
            != (a.id.clone(), d.purpose.clone(), d.size, d.digest.clone())
        {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
        return Ok(Json(json!({"id":o.id,"status":o.status})));
    }
    sqlx::query("SELECT id FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(&a.id)
        .fetch_one(&mut *tx)
        .await?;
    if d.purpose == "contact" {
        let used:i64=sqlx::query_scalar("SELECT coalesce(sum(size),0)::bigint FROM attachments WHERE owner_id=$1 AND purpose='contact' AND status!='expired'").bind(&a.id).fetch_one(&mut *tx).await?;
        if used + d.size > 50 * 1024 * 1024 {
            return Err(ApiError::new(429, "contact_storage_limit"));
        }
    } else {
        let used:i64=sqlx::query_scalar("SELECT coalesce(sum(size),0)::bigint FROM attachments WHERE owner_id=$1 AND created_at >= $2 AND purpose!='contact'").bind(&a.id).bind(Utc::now().date_naive().and_hms_opt(0,0,0).unwrap().and_utc()).fetch_one(&mut *tx).await?;
        if used + d.size > crate::media::daily_upload_allowance(&a) {
            return Err(ApiError::new(429, "daily_upload_limit"));
        }
        if d.purpose == "chat" {
            crate::quota::charge(
                &mut tx,
                &s,
                &a,
                &[(crate::limits::Metric::UploadBytes, d.size as u64)],
            )
            .await?;
        }
    }
    sqlx::query("INSERT INTO attachments(id,owner_id,conversation_id,purpose,size,digest,expires_at,status) VALUES($1,$2,$3,$4,$5,$6,$7,'pending')").bind(&d.id).bind(a.id).bind(d.conversation_id).bind(d.purpose).bind(d.size).bind(d.digest).bind(expiry).execute(&mut *tx).await?;
    tx.commit().await?;
    Ok(Json(
        json!({"id":d.id,"status":"pending","expires_at":expiry.map(|v|v.to_rfc3339())}),
    ))
}
async fn attachment_upload(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    body: Body,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let o: Attachment = sqlx::query_as("SELECT * FROM attachments WHERE id=$1 AND owner_id=$2")
        .bind(&id)
        .bind(a.id)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if o.expires_at.is_some_and(|v| v <= Utc::now()) {
        return Err(ApiError::new(410, "expired"));
    }
    let mut stream = body.into_data_stream();
    let mut data = Vec::with_capacity(o.size as usize);
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(|_| ApiError::invalid("object_integrity_failed"))?;
        if data.len() + chunk.len() > o.size as usize {
            return Err(ApiError::new(413, "object_too_large"));
        }
        data.extend_from_slice(&chunk);
    }
    if data.len() as i64 != o.size || hex::encode(Sha256::digest(&data)) != o.digest {
        return Err(ApiError::invalid("object_integrity_failed"));
    }
    s.objects.put(&id, &data).await?;
    sqlx::query("UPDATE attachments SET status='ready' WHERE id=$1")
        .bind(id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"ready":true})))
}
async fn attachment_download(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Response> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut conn = s.pool.acquire().await?;
    let o: Attachment = sqlx::query_as("SELECT * FROM attachments WHERE id=$1")
        .bind(&id)
        .fetch_optional(&mut *conn)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if matches!(o.purpose.as_str(), "contact" | "history_relay") {
        if o.owner_id != a.id {
            return Err(ApiError::unavailable());
        }
    } else {
        member(
            &mut conn,
            o.conversation_id
                .as_deref()
                .ok_or_else(ApiError::unavailable)?,
            &a.id,
            false,
        )
        .await?;
    }
    if o.expires_at.is_some_and(|v| v <= Utc::now()) {
        return Err(ApiError::new(410, "expired"));
    }
    if o.status != "ready" {
        return Err(ApiError::new(409, "upload_pending"));
    }
    let bytes = s.objects.get(&id).await?;
    Ok(Response::builder()
        .header(header::CONTENT_TYPE, "application/octet-stream")
        .body(Body::from(bytes))
        .expect("binary response"))
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct EventCreate {
    id: String,
    title: String,
    #[serde(default)]
    description: String,
    starts_at: DateTime<Utc>,
    ends_at: DateTime<Utc>,
    #[serde(default)]
    external_url: Option<String>,
    /// Curated interest ids (docs/specs/interests.md), at most five.
    #[serde(default)]
    interests: Vec<String>,
}
async fn event_create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<EventCreate>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    paid(&s.settings, &a)?;
    opaque_id(&d.id)?;
    if d.title.is_empty()
        || d.title.chars().count() > 200
        || d.description.chars().count() > 4000
        || d.external_url
            .as_ref()
            .is_some_and(|v| v.chars().count() > 2000)
    {
        return Err(ApiError::invalid("invalid_request"));
    }
    if d.ends_at <= d.starts_at {
        return Err(ApiError::invalid("invalid_event_time"));
    }
    crate::interests::valid_place_ids(&d.interests)?;
    if d.external_url
        .as_ref()
        .is_some_and(|v| !v.is_empty() && !v.starts_with("https://"))
    {
        return Err(ApiError::invalid("https_url_required"));
    }
    let mut tx = s.pool.begin().await?;
    let exists: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM events WHERE id=$1)")
        .bind(&d.id)
        .fetch_one(&mut *tx)
        .await?;
    if exists {
        return Err(ApiError::new(409, "event_exists"));
    }
    sqlx::query("INSERT INTO events(id,owner_id,title,description,starts_at,ends_at,external_url,interests) VALUES($1,$2,$3,$4,$5,$6,$7,$8)").bind(&d.id).bind(a.id).bind(d.title).bind(d.description).bind(d.starts_at).bind(d.ends_at).bind(d.external_url).bind(&d.interests).execute(&mut *tx).await?;
    tx.commit().await?;
    Ok(Json(json!({"id":d.id,"visibility":"public"})))
}
async fn events(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let rows = sqlx::query("SELECT e.*, EXISTS(SELECT 1 FROM event_attendance v WHERE v.event_id=e.id AND v.account_id=$1) AS going FROM events e WHERE ends_at>now() ORDER BY starts_at LIMIT 100")
        .bind(a.id)
        .fetch_all(&s.pool)
        .await?;
    Ok(Json(
        json!({"events":rows.iter().map(|r|json!({"id":r.get::<String,_>("id"),"title":r.get::<String,_>("title"),"description":r.get::<String,_>("description"),"starts_at":r.get::<DateTime<Utc>,_>("starts_at").to_rfc3339(),"ends_at":r.get::<DateTime<Utc>,_>("ends_at").to_rfc3339(),"external_url":r.get::<Option<String>,_>("external_url"),"going":r.get::<bool,_>("going"),"interests":r.get::<Vec<String>,_>("interests"),"visibility":"public"})).collect::<Vec<_>>()}),
    ))
}
async fn event_join(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    paid(&s.settings, &a)?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let exists: bool =
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM events WHERE id=$1 AND ends_at>now())")
            .bind(&id)
            .fetch_one(&mut *tx)
            .await?;
    if !exists {
        return Err(ApiError::unavailable());
    }
    sqlx::query(
        "INSERT INTO event_attendance(event_id,account_id) VALUES($1,$2) ON CONFLICT DO NOTHING",
    )
    .bind(id)
    .bind(a.id)
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(Json(json!({"joined":true})))
}
