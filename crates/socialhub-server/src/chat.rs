//! Durable encrypted messaging, archive grants and attachments (events: `gatherings.rs`).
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
use std::collections::{BTreeMap, HashSet};

pub(crate) mod scheduling;

pub fn router() -> Router<AppState> {
    Router::new()
        .merge(scheduling::router())
        .route("/devices/{device_id}/key-package", put(package_write))
        .route("/people/{account_id}/key-packages", get(packages))
        .route(
            "/chats/{conversation_id}/key-packages/{account_id}/claim",
            post(package_claim),
        )
        .route("/chats", post(chat_create).get(chats))
        .route(
            "/chats/{conversation_id}/community-moderation",
            get(community_policy_get).put(community_policy_write),
        )
        .route("/chats/{conversation_id}", get(chat_get))
        .route(
            "/chats/{conversation_id}/adapter",
            put(chat_adapter_upgrade),
        )
        // Group chats (docs/specs/group-chats.md).
        .route("/chats/group-name/check", post(group_name_check))
        .route("/chats/{conversation_id}/info", put(group_info_write))
        .route("/chats/{conversation_id}/leave", post(group_leave))
        // Deleting a chat for all the account's devices (migration 0047).
        .route("/chats/{conversation_id}/deletion", put(chat_delete))
        .route(
            "/chats/{conversation_id}/members/{account_id}/role",
            put(group_role),
        )
        .route(
            "/chats/{conversation_id}/messages",
            post(chat_send).get(chat_messages),
        )
        .route(
            "/chats/{conversation_id}/archive-grants",
            get(archive_grants),
        )
        // Delivered and read receipts (docs/specs/chat-receipts.md, migration 0051).
        .route("/chats/{conversation_id}/receipt", put(receipt_write))
        .route("/attachments", post(attachment_create))
        .route(
            "/attachments/{object_id}/bytes",
            put(attachment_upload).get(attachment_download),
        )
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
    if !matches!(v, "openmls" | "openmls-pq" | "mls-rs") {
        return Err(ApiError::invalid("invalid_adapter"));
    }
    Ok(())
}
/// Move an existing chat to the hybrid post-quantum MLS suite (docs/reports/post-quantum.md
/// §4.5). Only the owner may, only from `openmls` to `openmls-pq` (never back), and only right
/// before the owner re-establishes the group (`recover_chat`), which then claims hybrid key
/// packages. Idempotent.
async fn chat_adapter_upgrade(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Value>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&id)?;
    if !exact(&d, &["adapter"]) || d["adapter"] != "openmls-pq" {
        return Err(ApiError::invalid("invalid_adapter"));
    }
    let row: Option<(String, String)> =
        sqlx::query_as("SELECT owner_id, adapter FROM conversations WHERE id=$1")
            .bind(&id)
            .fetch_optional(&s.pool)
            .await?;
    let (owner, current) = row.ok_or_else(ApiError::unavailable)?;
    if owner != a.id {
        return Err(ApiError::unavailable());
    }
    if current == "openmls" {
        sqlx::query(
            "UPDATE conversations SET adapter='openmls-pq' WHERE id=$1 AND adapter='openmls'",
        )
        .bind(&id)
        .execute(&s.pool)
        .await?;
    } else if current != "openmls-pq" {
        return Err(ApiError::new(409, "adapter_not_upgradable"));
    }
    Ok(Json(json!({"adapter":"openmls-pq"})))
}

#[derive(FromRow, Serialize)]
pub(crate) struct Conversation {
    id: String,
    adapter: String,
    pub(crate) sequence: i32,
    owner_id: String,
    epoch_id: Option<String>,
    /// `direct` or `group`.
    pub(crate) kind: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    community_id: Option<String>,
    #[sqlx(default)]
    #[serde(skip_serializing_if = "Option::is_none")]
    community_title: Option<String>,
    /// Groups: the name and photo, sealed with the current epoch's archive key (never plaintext).
    info: Option<Value>,
    info_version: i32,
    messages_per_minute: Option<i16>,
}
impl Conversation {
    fn group(&self) -> bool {
        self.kind == "group"
    }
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
        "SELECT c.*, s.title AS community_title FROM conversations c LEFT JOIN communities s ON s.id=c.community_id WHERE c.id=$1"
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
pub(crate) async fn active_member(
    conn: &mut PgConnection,
    chat: &str,
    account: &str,
) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND account_id=$2 AND active)",
    )
    .bind(chat)
    .bind(account)
    .fetch_one(conn)
    .await?)
}
/// Group admins (the creator and whoever an admin promoted). Direct chats: their creator.
pub(crate) async fn admin(conn: &mut PgConnection, chat: &str, account: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND account_id=$2 AND active AND role='admin')",
    )
    .bind(chat)
    .bind(account)
    .fetch_one(conn)
    .await?)
}
async fn pending_removals(conn: &mut PgConnection, chat: &str) -> Result<Vec<String>> {
    Ok(sqlx::query_scalar(
        "SELECT account_id FROM conversation_members WHERE conversation_id=$1 AND NOT active AND pending_removal ORDER BY account_id",
    )
    .bind(chat)
    .fetch_all(conn)
    .await?)
}
/// After a member leaves or is deleted: a group without an active admin gets one (the member
/// who joined first), so it can still be managed.
pub(crate) async fn ensure_admin(conn: &mut PgConnection, chat: &str) -> Result<()> {
    sqlx::query(
        "UPDATE conversation_members SET role='admin' WHERE conversation_id=$1 AND account_id=(
           SELECT account_id FROM conversation_members WHERE conversation_id=$1 AND active
            ORDER BY joined_at, account_id LIMIT 1)
         AND NOT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND active AND role='admin')",
    )
    .bind(chat)
    .execute(conn)
    .await?;
    Ok(())
}
/// Account deletion: group chats with other members stay open. The member who joined first
/// (an admin if there is one) becomes the creator; the deleted account's row goes with it.
pub(crate) async fn hand_over_groups(conn: &mut PgConnection, account: &str) -> Result<()> {
    let groups: Vec<String> =
        sqlx::query_scalar("SELECT id FROM conversations WHERE owner_id=$1 AND kind='group'")
            .bind(account)
            .fetch_all(&mut *conn)
            .await?;
    for chat in groups {
        let next: Option<String> = sqlx::query_scalar(
            "SELECT account_id FROM conversation_members WHERE conversation_id=$1 AND active AND account_id<>$2
              ORDER BY (role='admin') DESC, joined_at, account_id LIMIT 1",
        )
        .bind(&chat)
        .bind(account)
        .fetch_optional(&mut *conn)
        .await?;
        let Some(next) = next else { continue };
        sqlx::query("UPDATE conversations SET owner_id=$1 WHERE id=$2")
            .bind(&next)
            .bind(&chat)
            .execute(&mut *conn)
            .await?;
        sqlx::query("UPDATE conversation_members SET role='admin' WHERE conversation_id=$1 AND account_id=$2")
            .bind(&chat)
            .bind(&next)
            .execute(&mut *conn)
            .await?;
    }
    Ok(())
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
    // Hybrid devices also publish classical packages, only for chats from before the hybrid
    // suite. Those are rarely claimed, so keep at most two per device: they must not fill the
    // pool and block the hybrid packages new chats need.
    if d.adapter == "openmls" {
        let spare: i64 = sqlx::query_scalar(
            "SELECT count(*) FROM device_packages WHERE account_id=$1 AND device_id=$2 AND adapter='openmls' AND claimed_by IS NULL AND id<>$3",
        )
        .bind(&a.id)
        .bind(&device)
        .bind(string(m, "package_id")?)
        .fetch_one(&mut *tx)
        .await?;
        if spare >= 2 {
            return Ok(Json(json!({"stored":false})));
        }
    }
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
    // A device may always list its own account's packages (to keep spares for profile links).
    if viewer.id != id
        && !crate::api::peer_visible(&mut conn, &viewer.id, &id).await?
        && !crate::group_links::asked_to_join_with(&mut conn, &viewer.id, &id).await?
        && !crate::community::waits_in_channel_of(&mut conn, &viewer.id, &id).await?
        && !crate::profile_links::linked_pair(&mut conn, &viewer.id, &id).await?
    {
        paid(&s.settings, &viewer)?;
        paid(&s.settings, &a).map_err(|_| ApiError::unavailable())?;
    }
    let rows:Vec<(String,Value)>=sqlx::query_as("SELECT device_id,package FROM device_packages WHERE account_id=$1 AND adapter=$2 AND claimed_by IS NULL AND device_id NOT IN (SELECT mls_device_id FROM account_devices WHERE account_id=$1 AND paused_at IS NOT NULL AND mls_device_id IS NOT NULL)").bind(id).bind(q.adapter).fetch_all(&mut *conn).await?;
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
    // Admins add people; any member may add another device of someone already in the chat
    // (their own new phone, say), so multi-device does not wait for an admin.
    // Someone asking to join through the group's invite link (docs/specs/group-invite-links.md):
    // any member's device may add them, after checking the request's proof on the device.
    // Someone admitted to the channel's community: any member's device adds them.
    let via_link = crate::group_links::has_open_request(&mut tx, &chat, &id).await?
        || crate::community::pending_add(&mut tx, &chat, &id).await?;
    if !admin(&mut tx, &chat, &a.id).await?
        && !active_member(&mut tx, &chat, &id).await?
        && !via_link
    {
        return Err(ApiError::new(403, "admin_required"));
    }
    let peer = person(&mut tx, &id).await?;
    if (paid(&s.settings, &a).is_err() || paid(&s.settings, &peer).is_err())
        && !via_link
        && !active_member(&mut tx, &chat, &peer.id).await?
        && !crate::social::connected(&mut tx, &a.id, &peer.id).await?
        && !crate::profile_links::linked_pair(&mut tx, &a.id, &peer.id).await?
    {
        return Err(ApiError::new(403, "in_person_connection_required"));
    }
    let device = q.device_id.filter(|v| !v.is_empty());
    if let Some(v) = &device {
        opaque_id(v)?;
    }
    let row:Option<(String,Value)>=sqlx::query_as("SELECT id,package FROM device_packages WHERE account_id=$1 AND adapter=$2 AND claimed_by IS NULL AND device_id NOT IN (SELECT mls_device_id FROM account_devices WHERE account_id=$1 AND paused_at IS NOT NULL AND mls_device_id IS NOT NULL) AND ($3::text IS NULL OR device_id=$3) LIMIT 1 FOR UPDATE SKIP LOCKED").bind(id).bind(c.adapter).bind(device).fetch_optional(&mut *tx).await?;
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
    group: bool,
    via_link: bool,
) -> Result<()> {
    let ids: Vec<&str> = members.iter().map(String::as_str).collect();
    let actors: Vec<Account> = sqlx::query_as("SELECT * FROM accounts WHERE id=ANY($1)")
        .bind(&ids)
        .fetch_all(&mut *conn)
        .await?;
    if actors.len() != members.len() {
        return Err(ApiError::unavailable());
    }
    // The size (`quota::group_capacity`) is checked by the callers.
    let edges: HashSet<(String, String)> = sqlx::query_as(
        "SELECT owner_id,peer_id FROM connections WHERE owner_id=ANY($1) AND peer_id=ANY($1) AND active",
    )
    .bind(&ids)
    .fetch_all(&mut *conn)
    .await?
    .into_iter()
    .collect();
    // An accepted message request allows the pair's chat without an in-person connection
    // (docs/specs/message-requests.md); it never makes them connected.
    let requested: HashSet<(String, String)> = sqlx::query_as(
        "SELECT sender_id,recipient_id FROM message_requests WHERE state='accepted' AND sender_id=ANY($1) AND recipient_id=ANY($1)",
    )
    .bind(&ids)
    .fetch_all(&mut *conn)
    .await?
    .into_iter()
    .flat_map(|(a, b): (String, String)| [(a.clone(), b.clone()), (b, a)])
    .collect();
    // A profile link chat (docs/specs/profile-links.md) allows the pair's 1:1 chat, guests
    // included; it never makes them connected.
    let linked: HashSet<(String, String)> = if group {
        HashSet::new()
    } else {
        sqlx::query_as(
            "SELECT sender_id,owner_id FROM link_chats WHERE sender_id=ANY($1) AND owner_id=ANY($1)",
        )
        .bind(&ids)
        .fetch_all(&mut *conn)
        .await?
        .into_iter()
        .flat_map(|(a, b): (String, String)| [(a.clone(), b.clone()), (b, a)])
        .collect()
    };
    // A one-to-one chat with a guest: being in the same group right now vouches for the pair,
    // as the admin who added them (or the invite link) did for the group (owner, 6 Dec 2026;
    // docs/specs/group-chats.md "Profiles from a group").
    let shared: HashSet<(String, String)> = if group {
        HashSet::new()
    } else {
        sqlx::query_as(
            "SELECT DISTINCT x.account_id, y.account_id FROM conversation_members x
               JOIN conversation_members y ON y.conversation_id=x.conversation_id AND y.account_id<>x.account_id AND y.active
               JOIN conversations c ON c.id=x.conversation_id AND c.kind='group'
              WHERE x.active AND x.account_id=ANY($1) AND y.account_id=ANY($1)",
        )
        .bind(&ids)
        .fetch_all(&mut *conn)
        .await?
        .into_iter()
        .collect()
    };
    for (i, a) in actors.iter().enumerate() {
        for b in &actors[i + 1..] {
            if added.is_some_and(|id| a.id != id && b.id != id) {
                continue;
            }
            // Joining through the invite link: the link (made by an admin) vouches for them.
            if via_link || linked.contains(&(a.id.clone(), b.id.clone())) {
                continue;
            }
            // Groups: the admin who adds someone vouches for them, so only that pair needs the
            // in-person connection (guests) or the adder's entitlement; members need not all
            // know each other (docs/specs/group-chats.md).
            if group && a.id != owner && b.id != owner {
                continue;
            }
            let owner_pair = a.id == owner || b.id == owner;
            let unentitled = paid(settings, a).is_err() || paid(settings, b).is_err();
            let vouched =
                (a.anonymous() || b.anonymous()) && shared.contains(&(a.id.clone(), b.id.clone()));
            if (a.anonymous() || b.anonymous() || (owner_pair && unentitled))
                && !vouched
                && !edges.contains(&(a.id.clone(), b.id.clone()))
                && (a.anonymous()
                    || b.anonymous()
                    || !requested.contains(&(a.id.clone(), b.id.clone())))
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
    /// `group` for a group chat; omitted or `direct` otherwise.
    #[serde(default)]
    kind: Option<String>,
    community_id: Option<String>,
}
async fn chat_create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<ChatCreate>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&d.id)?;
    adapter(&d.adapter)?;
    let kind = d.kind.as_deref().unwrap_or("direct");
    if !matches!(kind, "direct" | "group") {
        return Err(ApiError::invalid("invalid_chat_kind"));
    }
    let group = kind == "group";
    if let Some(community_id) = &d.community_id {
        opaque_id(community_id)?;
        if !group {
            return Err(ApiError::invalid("community_channel_requires_group"));
        }
    }
    // A community channel holds up to the community's capacity (500 by default).
    let cap = if d.community_id.is_some() {
        crate::community::channel_capacity(&s)
    } else {
        let mut conn = s.pool.acquire().await?;
        crate::quota::group_capacity(&mut conn, &s, &a.id).await?
    };
    // A group can start with only its creator (people join later by link; owner, 5 Dec 2026).
    if (d.members.is_empty() && !group) || d.members.len() > cap {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut ids: HashSet<String> = d.members.into_iter().collect();
    ids.insert(a.id.clone());
    if ids.len() > cap {
        return Err(ApiError::new(409, "group_full"));
    }
    // Creating groups is for signed-up accounts; guests join the ones they are added to. With sizes
    // by plan they start small ones too, never community channels.
    if group
        && a.anonymous()
        && (s.settings.limits.group_members_by_plan.is_none() || d.community_id.is_some())
    {
        return Err(ApiError::new(403, "account_required"));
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
        if c.owner_id != a.id
            || c.adapter != d.adapter
            || c.kind != kind
            || c.community_id != d.community_id
        {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
        return Ok(Json(json!({"id":d.id,"sequence":c.sequence})));
    }
    if let Some(community_id) = &d.community_id {
        if !crate::community::can_create_channel(&mut tx, community_id, &a.id).await? {
            return Err(ApiError::unavailable());
        }
        // Only the community's members can be in its channels; membership is what vouches.
        let members: i64 = sqlx::query_scalar(
            "SELECT count(*) FROM community_members WHERE community_id=$1 AND account_id=ANY($2) AND state='active'",
        )
        .bind(community_id)
        .bind(ids.iter().cloned().collect::<Vec<_>>())
        .fetch_one(&mut *tx)
        .await?;
        if members != ids.len() as i64 {
            return Err(ApiError::new(403, "community_membership_required"));
        }
    }
    check_new_members(
        &mut tx,
        &s.settings,
        &a.id,
        &ids,
        None,
        group,
        d.community_id.is_some(),
    )
    .await?;
    if group {
        crate::limits::check(
            &s,
            &[crate::limits::Subject {
                scope: "group-create",
                who: &a.id,
                window: &s.settings.limits.tier(&a).groups,
            }],
            "group_rate_limited",
        )
        .await?;
    }
    sqlx::query(
        "INSERT INTO conversations (id,owner_id,adapter,sequence,kind,community_id) VALUES ($1,$2,$3,0,$4,$5)",
    )
    .bind(&d.id)
    .bind(&a.id)
    .bind(d.adapter)
    .bind(kind)
    .bind(&d.community_id)
    .execute(&mut *tx)
    .await?;
    for id in ids {
        let role = if id == a.id { "admin" } else { "member" };
        sqlx::query("INSERT INTO conversation_members (conversation_id,account_id,active,role) VALUES ($1,$2,true,$3)").bind(&d.id).bind(&id).bind(role).execute(&mut *tx).await?;
    }
    if let Some(community_id) = &d.community_id {
        crate::community::channel_created(&mut tx, community_id, &d.id).await?;
    }
    tx.commit().await?;
    Ok(Json(json!({"id":d.id,"sequence":0})))
}
#[derive(Deserialize, Serialize, FromRow)]
#[serde(deny_unknown_fields)]
struct CommunityPolicy {
    enabled: bool,
    moderators_only: bool,
    messages_per_minute: i32,
}

const COMMUNITY_MESSAGES_PER_MINUTE: i32 = 20;

async fn community_policy_get(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<CommunityPolicy>> {
    let a = security::current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let chat = member(&mut conn, &id, &a.id, false).await?;
    let community = chat.community_id.ok_or_else(ApiError::unavailable)?;
    let policy = sqlx::query_as("SELECT enabled, moderators_only, messages_per_minute FROM community_moderation_policies WHERE community_id=$1")
        .bind(community)
        .fetch_optional(&mut *conn)
        .await?;
    Ok(Json(policy.unwrap_or(CommunityPolicy {
        enabled: true,
        moderators_only: false,
        messages_per_minute: COMMUNITY_MESSAGES_PER_MINUTE,
    })))
}

async fn community_policy_write(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(policy): ApiJson<CommunityPolicy>,
) -> Result<Json<CommunityPolicy>> {
    let a = security::current_device(&s, &h).await?;
    if !(1..=60).contains(&policy.messages_per_minute) {
        return Err(ApiError::invalid("invalid_community_message_limit"));
    }
    let mut tx = s.pool.begin().await?;
    let chat = member(&mut tx, &id, &a.id, true).await?;
    let community = chat.community_id.ok_or_else(ApiError::unavailable)?;
    let saved = sqlx::query(
        "INSERT INTO community_moderation_policies (community_id,enabled,moderators_only,messages_per_minute)
         SELECT id,$3,$4,$5 FROM communities WHERE id=$1 AND owner_id=$2
         ON CONFLICT (community_id) DO UPDATE SET enabled=excluded.enabled,
            moderators_only=excluded.moderators_only,messages_per_minute=excluded.messages_per_minute",
    )
    .bind(community)
    .bind(a.id)
    .bind(policy.enabled)
    .bind(policy.moderators_only)
    .bind(policy.messages_per_minute)
    .execute(&mut *tx)
    .await?;
    if saved.rows_affected() != 1 {
        return Err(ApiError::new(403, "admin_required"));
    }
    tx.commit().await?;
    Ok(Json(policy))
}

#[derive(Deserialize, Default)]
#[serde(deny_unknown_fields)]
struct ChatsQuery {
    /// Also each chat's members and admins (what `GET /chats/{id}` returns for display), so a
    /// device builds its whole chat list in one request instead of one per chat.
    #[serde(default)]
    details: bool,
}
async fn chats(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<ChatsQuery>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    // Deleted chats stay out until another member writes (migration 0047).
    // A 1:1 chat that someone the viewer blocked opened after the block stays out of the list
    // (docs/specs/message-requests.md "Block"); its messages are hidden anyway.
    let rows:Vec<Conversation>=sqlx::query_as("SELECT c.*, s.title AS community_title FROM conversations c JOIN conversation_members m ON m.conversation_id=c.id LEFT JOIN communities s ON s.id=c.community_id WHERE m.account_id=$1 AND m.active
      AND NOT (c.kind='direct' AND c.owner_id<>$1 AND EXISTS (SELECT 1 FROM account_blocks b WHERE b.blocker_id=$1 AND b.blocked_id=c.owner_id AND b.created_at<=m.joined_at))
      AND NOT EXISTS (SELECT 1 FROM chat_deletions d WHERE d.account_id=m.account_id AND d.conversation_id=c.id AND NOT EXISTS (SELECT 1 FROM chat_send_log x WHERE x.conversation_id=c.id AND x.kind='application' AND x.sender_id<>m.account_id AND x.sequence>d.through_sequence AND x.expires_at>now() AND NOT EXISTS (SELECT 1 FROM chat_clears k WHERE k.conversation_id=c.id AND (k.clear_sequence=x.sequence OR x.sequence<=k.through_sequence))))").bind(&a.id).fetch_all(&mut *conn).await?;
    // Chats deleted earlier and back because someone wrote since: devices show only the
    // messages after this sequence.
    let deleted: BTreeMap<String, i32> = sqlx::query_as::<_, (String, i32)>(
        "SELECT conversation_id, through_sequence FROM chat_deletions WHERE account_id=$1",
    )
    .bind(&a.id)
    .fetch_all(&mut *conn)
    .await?
    .into_iter()
    .collect();
    // Since when others' messages wait for this account's reply (reply reminders, unanswered
    // highlight); null when the account wrote last. Metadata the server already has.
    let waiting = crate::reminders::waiting(&mut conn, &a.id).await?;
    // When one of this account's devices last wrote its sealed receipt: the others then read
    // the chat again and pick up how far it was read.
    let own_receipts: BTreeMap<String, DateTime<Utc>> = sqlx::query_as::<_, (String, DateTime<Utc>)>(
        "SELECT conversation_id, max(updated_at) FROM chat_receipts WHERE account_id=$1 GROUP BY conversation_id",
    )
    .bind(&a.id)
    .fetch_all(&mut *conn)
    .await?
    .into_iter()
    .collect();
    // 1:1 chats started through a profile link (docs/specs/profile-links.md): "received" when
    // the other member opened this account's link, "sent" when this account opened theirs.
    let linked: BTreeMap<String, String> = sqlx::query_as::<_, (String, String)>(
        "SELECT m.conversation_id, CASE WHEN l.owner_id=$1 THEN 'received' ELSE 'sent' END
         FROM conversation_members m
         JOIN conversations c ON c.id=m.conversation_id AND c.kind='direct'
         JOIN conversation_members o ON o.conversation_id=m.conversation_id AND o.account_id<>$1
         JOIN link_chats l ON (l.owner_id=$1 AND l.sender_id=o.account_id) OR (l.sender_id=$1 AND l.owner_id=o.account_id)
         WHERE m.account_id=$1 AND m.active",
    )
    .bind(&a.id)
    .fetch_all(&mut *conn)
    .await?
    .into_iter()
    .collect();
    // 1:1 chats: whether the other person is marked as met (an active connection). Only then
    // can they call each other (docs/specs/calls.md "Who can call whom"); the apps disable the
    // call button otherwise.
    let met: BTreeMap<String, bool> = sqlx::query_as::<_, (String, bool)>(
        "SELECT m.conversation_id, EXISTS(SELECT 1 FROM connections x
            WHERE x.owner_id=$1 AND x.peer_id=o.account_id AND x.active)
         FROM conversation_members m
         JOIN conversations c ON c.id=m.conversation_id AND c.kind='direct'
         JOIN conversation_members o ON o.conversation_id=m.conversation_id AND o.account_id<>$1
         WHERE m.account_id=$1 AND m.active",
    )
    .bind(&a.id)
    .fetch_all(&mut *conn)
    .await?
    .into_iter()
    .collect();
    // 1:1 chats with someone met in person (`calls::met_in_person`; docs/specs/last-seen.md).
    let met_in_person: BTreeMap<String, bool> = sqlx::query_as::<_, (String, bool)>(
        "SELECT m.conversation_id, EXISTS(SELECT 1 FROM connections x
            JOIN connection_requests r ON r.id=x.request_id
            WHERE x.owner_id=$1 AND x.peer_id=o.account_id AND x.active
              AND (r.code_expires_at IS NOT NULL OR r.via='chat'))
         FROM conversation_members m
         JOIN conversations c ON c.id=m.conversation_id AND c.kind='direct'
         JOIN conversation_members o ON o.conversation_id=m.conversation_id AND o.account_id<>$1
         WHERE m.account_id=$1 AND m.active",
    )
    .bind(&a.id)
    .fetch_all(&mut *conn)
    .await?
    .into_iter()
    .collect();
    // When each chat last had activity this account can see (docs/specs/chat-list.md "Order"):
    // the newest delivered application message (sent or received; scheduled ones count once
    // delivered, expired ones and those before a deletion don't), else when the account joined.
    // Server time, so every device sorts the list the same way, newest first.
    let activity: BTreeMap<String, DateTime<Utc>> = sqlx::query_as::<_, (String, DateTime<Utc>)>(
        "SELECT m.conversation_id, coalesce((SELECT max(l.created_at) FROM chat_send_log l
            WHERE l.conversation_id=m.conversation_id AND l.kind='application'
              AND (l.expires_at IS NULL OR l.expires_at>now())
              AND (l.destination_id IS NULL OR l.destination_id=$1)
              AND l.sequence>coalesce((SELECT d.through_sequence FROM chat_deletions d
                    WHERE d.account_id=$1 AND d.conversation_id=m.conversation_id), -1)),
            m.joined_at)
         FROM conversation_members m WHERE m.account_id=$1 AND m.active",
    )
    .bind(&a.id)
    .fetch_all(&mut *conn)
    .await?
    .into_iter()
    .collect();
    let mut rows = rows;
    rows.sort_by(|x, y| {
        activity
            .get(&y.id)
            .cmp(&activity.get(&x.id))
            .then_with(|| x.id.cmp(&y.id))
    });
    // Open invite-link join requests, so an online member device adds the joiners.
    let joins = crate::group_links::pending_counts(&mut conn, &a.id).await?;
    // Muted chats (docs/specs/push-notifications.md): the same on every device.
    let mutes = crate::notifications::mutes(&mut conn, &a.id, s.now()).await?;
    // `details`: the active members (public identities, in join order) and the admins of every
    // listed chat, in two queries. The same metadata `chat_get` returns to a member.
    let mut members: BTreeMap<String, Vec<Value>> = BTreeMap::new();
    let mut admins: BTreeMap<String, Vec<String>> = BTreeMap::new();
    if q.details && !rows.is_empty() {
        let ids: Vec<String> = rows.iter().map(|c| c.id.clone()).collect();
        let listed = sqlx::query("SELECT m.conversation_id, m.role, a.* FROM accounts a JOIN conversation_members m ON m.account_id=a.id WHERE m.conversation_id=ANY($1) AND m.active ORDER BY m.conversation_id, m.joined_at, a.id")
            .bind(&ids)
            .fetch_all(&mut *conn)
            .await?;
        for row in &listed {
            let chat: String = row.try_get("conversation_id")?;
            let account = Account::from_row(row)?;
            if row.try_get::<String, _>("role")? == "admin" {
                admins
                    .entry(chat.clone())
                    .or_default()
                    .push(account.id.clone());
            }
            members.entry(chat).or_default().push(public(&account));
        }
    }
    let mut review_policies = BTreeMap::new();
    for id in rows
        .iter()
        .filter_map(|row| row.community_id.as_deref())
        .collect::<HashSet<_>>()
    {
        review_policies.insert(
            id,
            crate::community_review::policy_view(&mut conn, &s, id, Some(&a.id)).await?,
        );
    }
    // How many people each group holds, where that follows a plan (`quota::group_capacity`).
    let mut capacities: BTreeMap<String, usize> = BTreeMap::new();
    if s.settings.limits.group_members_by_plan.is_some() {
        for c in rows
            .iter()
            .filter(|c| c.group() && c.community_id.is_none())
        {
            if !capacities.contains_key(&c.owner_id) {
                let size = crate::quota::group_capacity(&mut conn, &s, &c.owner_id).await?;
                capacities.insert(c.owner_id.clone(), size);
            }
        }
    }
    let chats: Vec<Value> = rows
        .iter()
        .map(|c| {
            let mut v = serde_json::to_value(c).expect("conversation JSON");
            if let Some(review) = c
                .community_id
                .as_deref()
                .and_then(|id| review_policies.get(id))
            {
                v["community_moderation"] = review.clone();
            }
            v["waiting_since"] = json!(waiting.get(&c.id).map(|t| t.to_rfc3339()));
            v["last_activity_at"] = json!(activity.get(&c.id).map(|t| t.to_rfc3339()));
            v["muted_until"] = mutes.get(&c.id).cloned().unwrap_or(Value::Null);
            v["own_receipt_at"] = json!(own_receipts.get(&c.id).map(|t| t.to_rfc3339()));
            if c.group() && c.community_id.is_none() {
                if let Some(size) = capacities.get(&c.owner_id) {
                    v["capacity"] = json!(size);
                }
            }
            if let Some(through) = deleted.get(&c.id) {
                v["deleted_through"] = json!(through);
            }
            if let Some(n) = joins.get(&c.id) {
                v["join_requests"] = json!(n);
            }
            if let Some(link) = linked.get(&c.id) {
                v["link"] = json!(link);
            }
            if let Some(met) = met.get(&c.id) {
                v["met"] = json!(met);
            }
            if let Some(met) = met_in_person.get(&c.id) {
                v["met_in_person"] = json!(met);
            }
            if q.details {
                v["members"] = json!(members.get(&c.id).cloned().unwrap_or_default());
                v["admins"] = json!(admins.get(&c.id).cloned().unwrap_or_default());
            }
            v
        })
        .collect();
    Ok(Json(json!({"chats":chats})))
}
/// Deletes a chat for all of this account's devices: it leaves `/chats` until another member
/// writes again, and reply reminders ignore everything up to now. The other members keep it.
async fn chat_delete(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let c = member(&mut conn, &id, &a.id, false).await?;
    let through: i32 = sqlx::query_scalar(
        "INSERT INTO chat_deletions(account_id,conversation_id,through_sequence) VALUES($1,$2,$3) ON CONFLICT (account_id,conversation_id) DO UPDATE SET through_sequence=greatest(chat_deletions.through_sequence,excluded.through_sequence), deleted_at=now() RETURNING through_sequence",
    )
    .bind(&a.id)
    .bind(&id)
    .bind(c.sequence)
    .fetch_one(&mut *conn)
    .await?;
    Ok(Json(json!({"deleted": true, "through": through})))
}
async fn chat_get(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let c = member(&mut conn, &id, &a.id, false).await?;
    let c_group = c.group();
    let people:Vec<Account>=sqlx::query_as("SELECT a.* FROM accounts a JOIN conversation_members m ON m.account_id=a.id WHERE m.conversation_id=$1 AND m.active ORDER BY m.joined_at, a.id").bind(&id).fetch_all(&mut *conn).await?;
    let admins: Vec<String> = sqlx::query_scalar(
        "SELECT account_id FROM conversation_members WHERE conversation_id=$1 AND active AND role='admin' ORDER BY joined_at, account_id",
    )
    .bind(&id)
    .fetch_all(&mut *conn)
    .await?;
    let pending = pending_removals(&mut conn, &id).await?;
    let community = c.community_id.is_some();
    // When this account (last) joined: a device holding older MLS state learns it was removed
    // and added again.
    let joined: Option<DateTime<Utc>> = sqlx::query_scalar(
        "SELECT joined_at FROM conversation_members WHERE conversation_id=$1 AND account_id=$2",
    )
    .bind(&id)
    .bind(&a.id)
    .fetch_optional(&mut *conn)
    .await?;
    let mut v = serde_json::to_value(&c).expect("conversation JSON");
    if c_group && !community && s.settings.limits.group_members_by_plan.is_some() {
        v["capacity"] = json!(crate::quota::group_capacity(&mut conn, &s, &c.owner_id).await?);
    }
    if let Some(id) = &c.community_id {
        v["community_moderation"] =
            crate::community_review::policy_view(&mut conn, &s, id, Some(&a.id)).await?;
    }
    if let Some(joined) = joined {
        v["joined_at"] = json!(joined.to_rfc3339());
    }
    if community {
        let extra = crate::community::channel_view(&mut conn, &id).await?;
        v["community_adds"] = extra["community_adds"].clone();
        v["epoch_cutover"] = extra["epoch_cutover"].clone();
    }
    v["members"] = json!(people.iter().map(public).collect::<Vec<_>>());
    v["admins"] = json!(admins);
    v["pending_removals"] = json!(pending);
    if c_group {
        v["invite_link"] = crate::group_links::link_view(&mut conn, &id, s.now()).await?;
        v["join_requests"] = json!(crate::group_links::pending_requests(&mut conn, &id).await?);
    } else if let Some(other) = people.iter().find(|p| p.id != a.id) {
        let mine: Option<String> = sqlx::query_scalar(
            "SELECT CASE WHEN owner_id=$1 THEN 'received' ELSE 'sent' END FROM link_chats
             WHERE (owner_id=$1 AND sender_id=$2) OR (sender_id=$1 AND owner_id=$2) LIMIT 1",
        )
        .bind(&a.id)
        .bind(&other.id)
        .fetch_optional(&mut *conn)
        .await?;
        if let Some(link) = mine {
            v["link"] = json!(link);
        }
        v["met"] = json!(crate::social::connected(&mut conn, &a.id, &other.id).await?);
        // Met in person (a QR/NFC connection or a confirmed "We've met in person"): what the
        // server already knows from how the connection was made. Rough last seen goes only to
        // these people (docs/specs/last-seen.md).
        v["met_in_person"] = json!(crate::calls::met_in_person(&mut conn, &a.id, &other.id).await?);
    }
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
    /// Groups: the open join request (invite link) that lets any member add `add_member`.
    #[serde(default)]
    join_request: Option<String>,
    /// Groups: the name/photo record re-sealed with the new epoch's archive key. Required with
    /// every new epoch of a group that has one, so a removed member cannot read later renames.
    #[serde(default)]
    info: Option<Value>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    media_retirement: Option<crate::chat_media_retirement::Retirement>,
    /// "Clear chat" for everyone (docs/specs/chat-clear.md): the encrypted message is the
    /// clear line; this hint lets the server delete the ciphertext and media it still holds.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    clear: Option<ClearHint>,
    /// Application messages that should notify: the preview sealed to each recipient device
    /// (docs/specs/push-notifications.md). Outside the signature and the idempotency hash (a
    /// retry may seal again); never stored. Without it the message pushes nothing (edits,
    /// reactions, call records, group events).
    #[serde(default, skip_serializing)]
    previews: Option<crate::notifications::Previews>,
    /// Disappearing messages (docs/specs/disappearing-messages.md): the message's timer in
    /// seconds (application messages only). The row is kept `min(expires_in, 30 days)` instead
    /// of the 30-day default. Part of the idempotency hash.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    expires_in: Option<i64>,
    #[serde(default, skip_serializing)]
    community_review_receipt: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    community_media_items: Option<i32>,
}
/// Longest timer a disappearing message or attachment hint may carry (30 days).
pub const MAX_EXPIRES_IN: i64 = 2_592_000;

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct ClearHint {
    through: i32,
    /// The media and file objects of the cleared messages, as the clearing device knows them.
    #[serde(default)]
    objects: Vec<String>,
}

/// Deletes what the server still holds of a chat's messages up to `through`: their ciphertext
/// rows (commits and welcomes stay, devices need them to follow the group) and their media
/// and file blobs (listed by the clearing device, and anything older than ten minutes before
/// the last cleared message, which the device may not have had).
async fn clear_through(
    tx: &mut PgConnection,
    conversation: &str,
    hint: &ClearHint,
    clear_sequence: i32,
) -> Result<()> {
    if hint.through < 1 || hint.through >= clear_sequence || hint.objects.len() > 5000 {
        return Err(ApiError::invalid("invalid_clear"));
    }
    for object in &hint.objects {
        opaque_id(object)?;
    }
    let last: Option<DateTime<Utc>> = sqlx::query_scalar(
        "SELECT max(created_at) FROM chat_send_log WHERE conversation_id=$1 AND sequence<=$2",
    )
    .bind(conversation)
    .bind(hint.through)
    .fetch_one(&mut *tx)
    .await?;
    let cutoff = last.map(|at| at - Duration::minutes(10));
    sqlx::query("DELETE FROM chat_messages WHERE conversation_id=$1 AND kind='application' AND sequence<=$2")
        .bind(conversation)
        .bind(hint.through)
        .execute(&mut *tx)
        .await?;
    sqlx::query("UPDATE media_objects SET expires_at=now() WHERE conversation_id=$1 AND purpose IN ('chat','chat_file') AND status<>'expired' AND (id=ANY($2) OR created_at<=$3)")
        .bind(conversation)
        .bind(&hint.objects)
        .bind(cutoff)
        .execute(&mut *tx)
        .await?;
    sqlx::query("UPDATE attachments SET expires_at=now() WHERE conversation_id=$1 AND purpose NOT IN ('contact','sticker') AND status<>'expired' AND (id=ANY($2) OR created_at<=$3)")
        .bind(conversation)
        .bind(&hint.objects)
        .bind(cutoff)
        .execute(&mut *tx)
        .await?;
    sqlx::query("INSERT INTO chat_clears(conversation_id,through_sequence,clear_sequence) VALUES($1,$2,$3) ON CONFLICT (conversation_id) DO UPDATE SET through_sequence=greatest(chat_clears.through_sequence,EXCLUDED.through_sequence),clear_sequence=EXCLUDED.clear_sequence,cleared_at=now()")
        .bind(conversation)
        .bind(hint.through)
        .bind(clear_sequence)
        .execute(&mut *tx)
        .await?;
    Ok(())
}

fn validate_chat_write(d: &ChatWrite) -> Result<()> {
    d.packet.validate()?;
    if d.expected_sequence < 0 || d.grants.len() > 100 {
        return Err(ApiError::invalid("invalid_request"));
    }
    for g in &d.grants {
        g.validate()?;
    }
    crate::notifications::check_previews(d.previews.as_ref())?;
    if d.expires_in
        .is_some_and(|v| !(1..=MAX_EXPIRES_IN).contains(&v))
    {
        return Err(ApiError::invalid("invalid_expiry"));
    }
    Ok(())
}

fn validate_chat_packet<'a>(
    s: &AppState,
    a: &Account,
    chat: &str,
    d: &'a ChatWrite,
) -> Result<&'a str> {
    let m = &d.packet.message;
    // The sender's commitment to what both encrypted copies say (franking.rs), signed with the
    // packet; none from older apps.
    let commitment = m.get("commitment");
    let mut fields = vec![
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
    ];
    if commitment.is_some() {
        fields.push("commitment");
    }
    if !exact(m, &fields)
        || m["v"] != 1
        || m["purpose"] != "chat-message"
        || m["conversation_id"] != chat
        || m["sender_id"] != a.id
        || !matches!(
            m["kind"].as_str(),
            Some("application" | "commit" | "welcome" | "reset")
        )
    {
        return Err(ApiError::invalid("invalid_message"));
    }
    if d.expires_in.is_some() && m["kind"] != "application" {
        return Err(ApiError::invalid("invalid_expiry"));
    }
    if commitment.is_some_and(|c| {
        m["kind"] != "application" || !c.as_str().is_some_and(crate::franking::valid_commitment)
    }) {
        return Err(ApiError::invalid("invalid_commitment"));
    }
    let message_id = opaque_id(string(m, "message_id")?)?;
    opaque_id(string(m, "sender_device_id")?)?;
    verify(&a.signing_public_key, m, &d.packet.signature)?;
    // Guests get a small cap so files cannot travel inline (they cannot upload attachments).
    if binary(&m["mls_message"], None)?.len() > s.settings.limits.message_bytes(a) {
        return Err(ApiError::new(413, "message_too_large"));
    }
    Ok(message_id)
}

async fn chat_members(conn: &mut PgConnection, chat: &str) -> Result<HashSet<String>> {
    Ok(sqlx::query_scalar::<_, String>(
        "SELECT account_id FROM conversation_members WHERE conversation_id=$1 AND active",
    )
    .bind(chat)
    .fetch_all(conn)
    .await?
    .into_iter()
    .collect())
}

async fn chat_hidden(
    conn: &mut PgConnection,
    c: &Conversation,
    sender: &str,
    members: &HashSet<String>,
    application: bool,
) -> Result<bool> {
    // Blocks in 1:1 chats (docs/specs/message-requests.md "Block"): the blocker can't message
    // the person they blocked; the blocked person's messages are stored for their own devices
    // only (`destination_id` = sender) and the send looks like any other.
    let mut hidden = false;
    if !c.group() && application {
        for other in members.iter().filter(|id| id.as_str() != sender) {
            if crate::message_requests::blocked_by(&mut *conn, sender, other).await? {
                return Err(ApiError::new(403, "blocked"));
            }
            hidden |= crate::message_requests::blocked_by(&mut *conn, other, sender).await?;
        }
    }
    Ok(hidden)
}

async fn check_daily_message_limit(
    conn: &mut PgConnection,
    a: &Account,
    now: DateTime<Utc>,
) -> Result<()> {
    sqlx::query("SELECT id FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(&a.id)
        .fetch_one(&mut *conn)
        .await?;
    let used:i64=sqlx::query_scalar("SELECT count(*) FROM chat_send_log WHERE sender_id=$1 AND kind='application' AND created_at >= $2").bind(&a.id).bind(now.date_naive().and_hms_opt(0,0,0).unwrap().and_utc()).fetch_one(&mut *conn).await?;
    let allowance = match crate::limits::Plan::from_column(&a.plan) {
        crate::limits::Plan::Free => 50,
        crate::limits::Plan::Plus => 500,
        crate::limits::Plan::Pro | crate::limits::Plan::Max => 1500,
    };
    if used >= allowance {
        return Err(ApiError::new(429, "daily_message_limit"));
    }
    Ok(())
}

struct PacketDelivery<'a> {
    sender: &'a str,
    sender_device: Option<(String, &'static str)>,
    members: HashSet<String>,
    hidden: bool,
    scheduled: bool,
    message_id: &'a str,
    request_hash: String,
    created: DateTime<Utc>,
}

async fn group_message_limited(
    conn: &mut PgConnection,
    c: &Conversation,
    sender: &str,
    now: DateTime<Utc>,
) -> Result<bool> {
    let Some(limit) = c.messages_per_minute.filter(|_| c.group()) else {
        return Ok(false);
    };
    let used: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM chat_send_log WHERE conversation_id=$1 AND sender_id=$2
          AND kind='application' AND created_at>$3",
    )
    .bind(&c.id)
    .bind(sender)
    .bind(now - Duration::minutes(1))
    .fetch_one(conn)
    .await?;
    Ok(used >= i64::from(limit))
}

/// Run after the account lock in `check_daily_message_limit` to serialize sends across channels.
async fn community_message_limited(
    conn: &mut PgConnection,
    c: &Conversation,
    sender: &str,
    now: DateTime<Utc>,
) -> Result<bool> {
    let Some(community) = &c.community_id else {
        return Ok(false);
    };
    // The send log keeps accepted messages after their relay ciphertext is collected.
    Ok(sqlx::query_scalar(
        "SELECT (SELECT count(*) FROM chat_send_log l
            JOIN conversations c ON c.id=l.conversation_id WHERE c.community_id=$1
            AND l.sender_id=$2 AND l.kind='application' AND l.created_at>$3)
         >= coalesce((SELECT messages_per_minute FROM community_moderation_policies WHERE community_id=$1), $4)",
    )
    .bind(community)
    .bind(sender)
    .bind(now - Duration::minutes(1))
    .bind(COMMUNITY_MESSAGES_PER_MINUTE)
    .fetch_one(conn)
    .await?)
}

async fn store_chat_packet(
    conn: &mut PgConnection,
    c: &Conversation,
    d: &ChatWrite,
    delivery: PacketDelivery<'_>,
) -> Result<()> {
    let PacketDelivery {
        sender,
        sender_device,
        members,
        hidden,
        scheduled,
        message_id,
        request_hash,
        created,
    } = delivery;
    let m = &d.packet.message;
    sqlx::query("UPDATE conversations SET sequence=$1,epoch_id=$2,info=$3 WHERE id=$4")
        .bind(c.sequence)
        .bind(&c.epoch_id)
        .bind(&c.info)
        .bind(&c.id)
        .execute(&mut *conn)
        .await?;
    sqlx::query("INSERT INTO chat_messages(id,conversation_id,sequence,sender_id,kind,epoch_id,destination_id,packet,request_hash,created_at,expires_at,scheduled) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)")
        .bind(message_id).bind(&c.id).bind(c.sequence).bind(sender).bind(string(m,"kind")?).bind(m["epoch_id"].as_str()).bind(if hidden { Some(sender) } else { m["destination_id"].as_str() }).bind(d.packet.value()).bind(request_hash).bind(created).bind(created+d.expires_in.map_or(Duration::days(30), Duration::seconds)).bind(scheduled).execute(&mut *conn).await?;
    // Who should store this packet (docs/specs/chat-history.md "Relay"): a welcome goes to one
    // device, a message to someone who blocked the sender only to the sender's own devices.
    let recipients: Vec<String> = if m["kind"] == "welcome" {
        vec![string(m, "destination_id")?.to_owned()]
    } else if hidden {
        vec![sender.to_owned()]
    } else {
        members.iter().cloned().collect()
    };
    crate::relay::snapshot(
        &mut *conn,
        message_id,
        &recipients,
        (m["kind"] == "welcome")
            .then(|| m["destination_device_id"].as_str())
            .flatten(),
        sender_device
            .as_ref()
            .filter(|(device, _)| m["sender_device_id"] == device.as_str())
            .map(|(device, class)| (sender, device.as_str(), *class)),
    )
    .await?;
    sqlx::query("INSERT INTO outbox(topic,object_id) VALUES('chat.message',$1)")
        .bind(message_id)
        .execute(&mut *conn)
        .await?;
    Ok(())
}

async fn chat_send(
    State(s): State<AppState>,
    ip: ClientIp,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<ChatWrite>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    validate_chat_write(&d)?;
    let mut tx = s.pool.begin().await?;
    let mut c = member(&mut tx, &id, &a.id, true).await?;
    let message_id = validate_chat_packet(&s, &a, &c.id, &d)?;
    let m = &d.packet.message;
    let request_hash = digest(&serde_json::to_value(&d).expect("message JSON"));
    let old: Option<(String, i32, String, DateTime<Utc>)> =
        sqlx::query_as("SELECT id,sequence,request_hash,created_at FROM chat_send_log WHERE id=$1")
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
        if let Some(community) = &c.community_id {
            crate::community_review::enforce(
                &mut tx,
                &s,
                community,
                &c.id,
                &a.id,
                &d.packet.value(),
                d.community_review_receipt.as_deref(),
            )
            .await?;
        }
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
    let mut members = chat_members(&mut tx, &c.id).await?;
    let hidden = chat_hidden(&mut tx, &c, &a.id, &members, m["kind"] == "application").await?;
    let add = d.add_member.as_deref().filter(|v| !v.is_empty());
    let remove = d.remove_member.as_deref().filter(|v| !v.is_empty());
    let is_admin = admin(&mut tx, &c.id, &a.id).await?;
    let pending = pending_removals(&mut tx, &c.id).await?;
    // Removing someone who left: any remaining member's device may commit it.
    let removes_leaver = remove.is_some_and(|id| pending.iter().any(|p| p == id));
    // Adding someone who asked through the invite link: any member's device may commit it.
    let join_request = d.join_request.as_deref().filter(|v| !v.is_empty());
    let via_link = match (add, join_request) {
        (Some(id), Some(request)) if c.group() => {
            opaque_id(request)?;
            if !crate::group_links::open_request(&mut tx, &c.id, id, request).await? {
                return Err(ApiError::new(409, "join_request_unavailable"));
            }
            true
        }
        (_, Some(_)) => return Err(ApiError::invalid("invalid_request")),
        _ => false,
    };
    // Someone admitted to the channel's community: any member's device may commit the add.
    let via_community = match (add, &c.community_id) {
        (Some(id), Some(_)) => {
            opaque_id(id)?;
            crate::community::pending_add(&mut tx, &c.id, id).await?
        }
        _ => false,
    };
    // History from join date: a fresh epoch starts after an admission before anything is sent.
    if m["kind"] == "application"
        && c.community_id.is_some()
        && crate::community::cutover_pending(&mut tx, &c.id).await?
    {
        return Err(ApiError::new(409, "pending_epoch_cutover"));
    }
    // A community channel with a removal due takes that removal and nothing else: no new epoch
    // (an add, a cutover) is made while the removed account still holds the tree.
    if !pending.is_empty() && !removes_leaver && c.community_id.is_some() {
        return Err(ApiError::new(409, "pending_group_removal"));
    }
    // Nothing new is encrypted to someone who left: their removal is committed first.
    if !pending.is_empty()
        && !removes_leaver
        && (m["kind"] == "application" || add.is_some_and(|id| pending.iter().any(|p| p == id)))
    {
        return Err(ApiError::new(409, "pending_group_removal"));
    }
    if add.is_some() || remove.is_some() {
        if !(is_admin || removes_leaver || via_link || via_community)
            || m["kind"] != "commit"
            || add.is_some() == remove.is_some()
        {
            return Err(ApiError::new(403, "membership_change_not_authorized"));
        }
        if let Some(id) = add {
            opaque_id(id)?;
            if members.contains(id) {
                return Err(ApiError::new(409, "invalid_membership_change"));
            }
            members.insert(id.into());
            let cap = if c.community_id.is_some() {
                crate::community::channel_capacity(&s)
            } else {
                crate::quota::group_capacity(&mut tx, &s, &c.owner_id).await?
            };
            if members.len() > cap {
                return Err(ApiError::new(409, "group_full"));
            }
            // A community channel admits only the community's active members (never someone
            // removed or banned, whoever commits); membership vouches instead of a connection.
            if let Some(community) = &c.community_id {
                let admitted: bool = sqlx::query_scalar(
                    "SELECT EXISTS(SELECT 1 FROM community_members WHERE community_id=$1 AND account_id=$2 AND state='active')",
                )
                .bind(community)
                .bind(id)
                .fetch_one(&mut *tx)
                .await?;
                if !admitted {
                    return Err(ApiError::new(403, "community_membership_required"));
                }
            }
            check_new_members(
                &mut tx,
                &s.settings,
                &a.id,
                &members,
                Some(id),
                c.group(),
                via_link || c.community_id.is_some(),
            )
            .await?;
            sqlx::query("INSERT INTO conversation_members (conversation_id,account_id,active,role,joined_at,pending_removal,removed_by_admin) VALUES($1,$2,true,'member',now(),false,false) ON CONFLICT(conversation_id,account_id) DO UPDATE SET active=true,role='member',joined_at=now(),pending_removal=false,removed_by_admin=false").bind(&c.id).bind(id).execute(&mut *tx).await?;
            if let Some(request) = join_request {
                crate::group_links::complete(&mut tx, request).await?;
            }
        }
        if let Some(id) = remove {
            opaque_id(id)?;
            if removes_leaver {
                sqlx::query("UPDATE conversation_members SET pending_removal=false WHERE conversation_id=$1 AND account_id=$2").bind(&c.id).bind(id).execute(&mut *tx).await?;
            } else {
                if !members.contains(id) || id == a.id || id == c.owner_id {
                    return Err(ApiError::new(409, "invalid_membership_change"));
                }
                sqlx::query("UPDATE conversation_members SET active=false,role='member',removed_by_admin=true WHERE conversation_id=$1 AND account_id=$2").bind(&c.id).bind(id).execute(&mut *tx).await?;
                members.remove(id);
            }
        }
        if d.epoch.is_none() {
            return Err(ApiError::invalid("fresh_archive_epoch_required"));
        }
    }
    if let Some(ep) = &d.epoch {
        // A new epoch: an admin's commit or reset, or any member's commit that adds a device of
        // someone already in the chat or removes someone who left (checked above).
        if !matches!(m["kind"].as_str(), Some("commit" | "reset"))
            || (!is_admin
                && (m["kind"] == "reset" || (add.is_some() && !via_link && !via_community)))
        {
            return Err(ApiError::new(403, "epoch_change_not_authorized"));
        }
        if !exact(ep, &["id", "previous_epoch_id", "manifest", "signature"])
            || ep["previous_epoch_id"] != json!(c.epoch_id)
        {
            return Err(ApiError::new(409, "stale_archive_epoch"));
        }
        let epoch_id = opaque_id(string(ep, "id")?)?;
        let mut expected = json!({"purpose":"chat-archive-epoch","conversation_id":c.id,"epoch_id":epoch_id,"previous_epoch_id":c.epoch_id,"author_id":a.id});
        // The check of the epoch's one key, so no member can be given another (apps from before
        // January 2027 send none).
        if let Some(check) = ep["manifest"].get("key_check") {
            if !check
                .as_str()
                .is_some_and(|k| k.len() == 64 && k.bytes().all(|b| b.is_ascii_hexdigit()))
            {
                return Err(ApiError::invalid("invalid_key_check"));
            }
            expected["key_check"] = check.clone();
        }
        if ep["manifest"] != expected {
            return Err(ApiError::invalid("invalid_epoch_manifest"));
        }
        verify(
            &a.signing_public_key,
            &ep["manifest"],
            string(ep, "signature")?,
        )?;
        sqlx::query("INSERT INTO chat_epochs(id,conversation_id,manifest,created_at) VALUES($1,$2,$3,clock_timestamp())")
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
        if c.group() && (c.info.is_some() || d.info.is_some()) {
            let info = d
                .info
                .as_ref()
                .ok_or_else(|| ApiError::new(409, "group_info_required"))?;
            group_info_check(&c.id, epoch_id, info)?;
            c.info = Some(info.clone());
        }
        c.epoch_id = Some(epoch_id.into());
        if c.community_id.is_some() {
            // The cutover is done; an added member's history handover is queued.
            crate::community::after_epoch(&mut tx, &c.id, add, c.sequence + 1).await?;
        }
    } else if !d.grants.is_empty() || d.info.is_some() {
        return Err(ApiError::invalid("unexpected_grants"));
    }
    if m["kind"] == "application" {
        check_daily_message_limit(&mut tx, &a, Utc::now()).await?;
        if group_message_limited(&mut tx, &c, &a.id, Utc::now()).await? {
            return Err(ApiError::new(429, "message_rate_limited"));
        }
        if community_message_limited(&mut tx, &c, &a.id, Utc::now()).await? {
            return Err(ApiError::new(429, "community_message_limit"));
        }
        if let Some(community) = &c.community_id {
            crate::community_review::reserve_media(
                &mut tx,
                community,
                &a.id,
                d.community_media_items.unwrap_or_default(),
                Utc::now(),
            )
            .await?;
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
            // To someone now in the chat (checked membership); a non-admin only welcomes a
            // device of an existing member (the claim above is limited the same way).
            if !m["destination_id"]
                .as_str()
                .is_some_and(|v| members.contains(v))
            {
                return Err(ApiError::new(403, "invalid_destination"));
            }
            opaque_id(string(m, "destination_device_id")?)?;
        }
    }
    if m["kind"] == "reset" && (!is_admin || d.epoch.is_none()) {
        return Err(ApiError::new(403, "owner_recovery_required"));
    }
    c.sequence += 1;
    // PostgreSQL timestamps and the existing Python wire format use microseconds.
    // Keep the initial response identical to a later idempotent retry.
    let created = DateTime::from_timestamp_micros(Utc::now().timestamp_micros())
        .expect("current time fits the PostgreSQL timestamp range");
    if let Some(retirement) = &d.media_retirement {
        if m["kind"] != "application" {
            return Err(ApiError::invalid("invalid_media_retirement"));
        }
        retirement
            .apply(&mut tx, &c.id, &a.id, a.anonymous(), created)
            .await?;
    }
    if let Some(hint) = &d.clear {
        if m["kind"] != "application" {
            return Err(ApiError::invalid("invalid_clear"));
        }
        // Someone a member blocked writes only to their own devices: nothing else is cleared.
        if !hidden {
            clear_through(&mut tx, &c.id, hint, c.sequence).await?;
        }
    }
    let sender_device = crate::relay::session_device(&s, &h, &a).await?;
    store_chat_packet(
        &mut tx,
        &c,
        &d,
        PacketDelivery {
            sender: &a.id,
            sender_device,
            members,
            hidden,
            scheduled: false,
            message_id,
            request_hash,
            created,
        },
    )
    .await?;
    tx.commit().await?;
    // Content notifications: application messages only, never one a recipient blocked.
    if let (Some(previews), Some("application"), false) =
        (d.previews.clone(), m["kind"].as_str(), hidden)
    {
        crate::notifications::message(&s, &c.id, &a.id, message_id, c.group(), previews);
    }
    Ok(Json(
        json!({"id":message_id,"sequence":c.sequence,"duplicate":false,"created_at":created.to_rfc3339()}),
    ))
}

// ---- group chats (docs/specs/group-chats.md) ------------------------------------------------

/// Largest sealed group record: a 60-character name plus the photo's two media manifests.
const GROUP_INFO_BYTES: usize = 32 * 1024;
/// The sealed name/photo record of one epoch: `{epoch_id, envelope}`. Only members hold the
/// epoch's archive key; the server checks the shape and the epoch, never the content.
fn group_info_check(chat: &str, epoch: &str, info: &Value) -> Result<()> {
    let _ = chat;
    if !exact(info, &["epoch_id", "envelope"])
        || info["epoch_id"] != epoch
        || crate::security::canonical(info).len() > GROUP_INFO_BYTES
    {
        return Err(ApiError::invalid("invalid_group_info"));
    }
    envelope(&info["envelope"], false)
}
async fn group_for_admin(conn: &mut PgConnection, id: &str, account: &str) -> Result<Conversation> {
    let c = member(conn, id, account, true).await?;
    if !c.group() {
        return Err(ApiError::new(409, "not_a_group"));
    }
    if !admin(conn, id, account).await? {
        return Err(ApiError::new(403, "admin_required"));
    }
    Ok(c)
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct InfoWrite {
    expected_version: i32,
    info: Value,
    /// The encrypted photo's media objects (`group` purpose, this chat), or none.
    #[serde(default)]
    photo_objects: Vec<String>,
}
/// Rename or change the photo (admins): the new record, sealed with the current epoch's key.
async fn group_info_write(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<InfoWrite>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let c = group_for_admin(&mut tx, &id, &a.id).await?;
    let epoch = c
        .epoch_id
        .as_deref()
        .ok_or_else(|| ApiError::new(409, "stale_archive_epoch"))?;
    if d.expected_version != c.info_version {
        return Err(ApiError::new(409, "stale_group_info"));
    }
    if d.info["epoch_id"] != epoch {
        return Err(ApiError::new(409, "stale_archive_epoch"));
    }
    group_info_check(&c.id, epoch, &d.info)?;
    if d.photo_objects.len() > 2 {
        return Err(ApiError::invalid("invalid_request"));
    }
    for o in &d.photo_objects {
        opaque_id(o)?;
    }
    let owned: i64 = sqlx::query_scalar("SELECT count(*) FROM media_objects WHERE id=ANY($1) AND purpose='group' AND conversation_id=$2 AND status='ready'")
        .bind(&d.photo_objects)
        .bind(&c.id)
        .fetch_one(&mut *tx)
        .await?;
    if owned != d.photo_objects.len() as i64 {
        return Err(ApiError::invalid("invalid_group_photo"));
    }
    sqlx::query(
        "UPDATE conversations SET info=$1,info_version=info_version+1,photo_objects=$2 WHERE id=$3",
    )
    .bind(&d.info)
    .bind(&d.photo_objects)
    .bind(&c.id)
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(Json(json!({"info_version":c.info_version + 1})))
}
/// Leave a group. The server stops delivering to this account at once; the next remaining
/// member's device commits the removal from the encrypted group with a fresh epoch before it
/// sends anything (so later messages are encrypted without this account's keys).
async fn group_leave(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let c = member(&mut tx, &id, &a.id, true).await?;
    if !c.group() {
        return Err(ApiError::new(409, "not_a_group"));
    }
    sqlx::query("UPDATE conversation_members SET active=false,role='member',pending_removal=true WHERE conversation_id=$1 AND account_id=$2")
        .bind(&c.id)
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    ensure_admin(&mut tx, &c.id).await?;
    tx.commit().await?;
    Ok(Json(json!({"left":true})))
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct RoleWrite {
    role: String,
}
/// Make a member an admin, or an admin a member again (admins; the creator stays an admin).
async fn group_role(
    State(s): State<AppState>,
    Path((id, account)): Path<(String, String)>,
    h: HeaderMap,
    ApiJson(d): ApiJson<RoleWrite>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&account)?;
    if !matches!(d.role.as_str(), "admin" | "member") {
        return Err(ApiError::invalid("invalid_role"));
    }
    let mut tx = s.pool.begin().await?;
    let c = group_for_admin(&mut tx, &id, &a.id).await?;
    if !active_member(&mut tx, &c.id, &account).await? {
        return Err(ApiError::unavailable());
    }
    if d.role == "member" && account == c.owner_id {
        return Err(ApiError::new(409, "creator_stays_admin"));
    }
    sqlx::query(
        "UPDATE conversation_members SET role=$1 WHERE conversation_id=$2 AND account_id=$3",
    )
    .bind(&d.role)
    .bind(&c.id)
    .bind(&account)
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(Json(json!({"account_id":account,"role":d.role})))
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct NameCheck {
    name: String,
}
/// The Community Guidelines check of a group name (Jev), before the name is sealed. The name
/// passes through once over TLS and is neither stored nor logged; only a rate-limit counter is.
async fn group_name_check(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<NameCheck>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    // Guests name the small groups they start (Guest and Plus).
    if a.anonymous() && s.settings.limits.group_members_by_plan.is_none() {
        return Err(ApiError::new(403, "account_required"));
    }
    crate::strikes::check_not_suspended(&s, &a).await?;
    let name = d.name.split_whitespace().collect::<Vec<_>>().join(" ");
    let length = name.chars().count();
    if length == 0 || length > GROUP_NAME_CHARS || name.chars().any(char::is_control) {
        return Err(ApiError::invalid("invalid_group_name"));
    }
    crate::limits::check(
        &s,
        &[crate::limits::Subject {
            scope: "group-name-check",
            who: &a.id,
            window: &s.settings.limits.tier(&a).group_checks,
        }],
        "group_check_rate_limited",
    )
    .await?;
    let unavailable = || ApiError::new(503, "group_name_check_unavailable");
    let verdict = crate::moderation_flow::check(&s, "group_name", &name, vec![])
        .await
        .map_err(|_| unavailable())?;
    if verdict.outcome == crate::moderation::Outcome::Review && verdict.provider == "none" {
        return Err(unavailable());
    }
    if verdict.outcome != crate::moderation::Outcome::Allow {
        return Err(ApiError::new(422, "group_name_not_allowed"));
    }
    Ok(Json(json!({"ok":true,"name":name})))
}
/// Longest group name, in characters.
pub const GROUP_NAME_CHARS: usize = 60;

#[derive(Deserialize)]
struct Page {
    /// `index=true`: only `{id, sequence, kind}` of what this device may read (no packets), so a
    /// device can compare its store with the server and fetch what it lacks.
    #[serde(default)]
    index: bool,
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
    let device = crate::relay::session_device(&s, &h, &a).await?.map(|d| d.0);
    let mut conn = s.pool.acquire().await?;
    member(&mut conn, &id, &a.id, false).await?;
    if q.after < 0 || !(1..=200).contains(&q.limit) {
        return Err(ApiError::invalid("invalid_page"));
    }
    let rows=sqlx::query("SELECT * FROM chat_messages WHERE conversation_id=$1 AND sequence>$2 AND expires_at>now() ORDER BY sequence LIMIT $3").bind(&id).bind(q.after).bind(q.limit).fetch_all(&mut *conn).await?;
    let cursor = rows
        .last()
        .map(|r| r.get::<i32, _>("sequence"))
        .unwrap_or(q.after);
    let has_more = rows.len() as i64 == q.limit;
    // Relay-only mode (phase 2, docs/specs/chat-history.md "Relay"): an application packet with a
    // delivery snapshot reaches only the devices in it. A device added later gets older history
    // only from an approved transfer or a backup, never from the server. Rows from before the
    // snapshots (no deliveries) keep the legacy reads until they expire.
    let addressed: std::collections::HashMap<String, bool> = if s.settings.chat_relay_early_delete {
        let ids: Vec<String> = rows.iter().map(|r| r.get::<String, _>("id")).collect();
        sqlx::query_as(
            "SELECT message_id, bool_or(account_id=$2 AND device_id=$3) FROM chat_deliveries
              WHERE message_id = ANY($1) GROUP BY message_id",
        )
        .bind(&ids)
        .bind(&a.id)
        .bind(device.as_deref().unwrap_or(""))
        .fetch_all(&mut *conn)
        .await?
        .into_iter()
        .collect()
    } else {
        Default::default()
    };
    let mut out = vec![];
    for row in rows {
        let kind: String = row.get("kind");
        let destination: Option<String> = row.get("destination_id");
        if kind == "application" && addressed.get(&row.get::<String, _>("id")) == Some(&false) {
            continue;
        }
        // Welcomes go to one account; an application message with a destination was sent by
        // someone the viewer blocked and stays with the sender's own devices.
        if (kind == "welcome" || (kind == "application" && destination.is_some()))
            && destination.as_deref() != Some(&a.id)
        {
            continue;
        }
        // A welcome is addressed to one device of the account.
        let packet: Value = row.get("packet");
        if kind == "welcome"
            && device.as_deref().is_some_and(|d| {
                packet["message"]["destination_device_id"]
                    .as_str()
                    .is_some_and(|to| to != d)
            })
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
        if q.index {
            out.push(json!({"id":row.get::<String,_>("id"),"sequence":row.get::<i32,_>("sequence"),"kind":kind}));
            continue;
        }
        let sender = person(&mut conn, &row.get::<String, _>("sender_id")).await?;
        let tag = packet["message"]["commitment"].as_str().map(|commitment| {
            crate::franking::tag(
                commitment,
                &id,
                &sender.id,
                &row.get::<String, _>("id"),
                row.get("created_at"),
            )
        });
        out.push(json!({"tag":tag,"id":row.get::<String,_>("id"),"sequence":row.get::<i32,_>("sequence"),"created_at":row.get::<DateTime<Utc>,_>("created_at").to_rfc3339(),"packet":packet,"sender":public(&sender),"scheduled":row.get::<bool,_>("scheduled")}));
    }
    // The sealed receipts of the chat's current members (one per device; opened on devices only).
    let receipts: Vec<(String, String, String, Value, DateTime<Utc>)> = sqlx::query_as(
        "SELECT r.account_id, r.device_id, r.epoch_id, r.envelope, r.updated_at FROM chat_receipts r
         JOIN conversation_members m ON m.conversation_id=r.conversation_id AND m.account_id=r.account_id AND m.active
         WHERE r.conversation_id=$1 ORDER BY r.account_id, r.device_id",
    )
    .bind(&id)
    .fetch_all(&mut *conn)
    .await?;
    let receipts: Vec<Value> = receipts
        .into_iter()
        .map(|(account, device, epoch, envelope, at)| {
            json!({"account_id":account,"device_id":device,"epoch_id":epoch,"envelope":envelope,"updated_at":at.to_rfc3339()})
        })
        .collect();
    Ok(Json(
        json!({"messages":out,"next_cursor":cursor,"has_more":has_more,"receipts":receipts}),
    ))
}

/// Largest sealed receipt (a few numbers and a signature, sealed).
const RECEIPT_BYTES: usize = 4096;
/// Devices per account and chat that may keep a receipt.
const RECEIPT_DEVICES: i64 = 20;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ReceiptWrite {
    device_id: String,
    epoch_id: String,
    envelope: Value,
}

/// This device's sealed receipt for a chat, replacing its earlier one. The server cannot read it.
async fn receipt_write(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<ReceiptWrite>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&d.device_id)?;
    opaque_id(&d.epoch_id)?;
    if !d.envelope.is_object()
        || serde_json::to_vec(&d.envelope).map_or(true, |b| b.len() > RECEIPT_BYTES)
    {
        return Err(ApiError::invalid("invalid_receipt"));
    }
    let mut tx = s.pool.begin().await?;
    member(&mut tx, &id, &a.id, false).await?;
    let epoch: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM chat_epochs WHERE id=$1 AND conversation_id=$2)",
    )
    .bind(&d.epoch_id)
    .bind(&id)
    .fetch_one(&mut *tx)
    .await?;
    if !epoch {
        return Err(ApiError::invalid("invalid_receipt"));
    }
    let others: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM chat_receipts WHERE conversation_id=$1 AND account_id=$2 AND device_id<>$3",
    )
    .bind(&id)
    .bind(&a.id)
    .bind(&d.device_id)
    .fetch_one(&mut *tx)
    .await?;
    if others >= RECEIPT_DEVICES {
        return Err(ApiError::new(429, "receipt_devices_limit"));
    }
    sqlx::query(
        "INSERT INTO chat_receipts (conversation_id, account_id, device_id, epoch_id, envelope, updated_at)
         VALUES ($1,$2,$3,$4,$5,now())
         ON CONFLICT (conversation_id, account_id, device_id) DO UPDATE SET epoch_id=EXCLUDED.epoch_id, envelope=EXCLUDED.envelope, updated_at=now()",
    )
    .bind(&id)
    .bind(&a.id)
    .bind(&d.device_id)
    .bind(&d.epoch_id)
    .bind(&d.envelope)
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(Json(json!({"ok":true})))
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
    /// A file of a disappearing message: its timer in seconds (`media::chat_expiry`).
    #[serde(default)]
    expires_in: Option<i64>,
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
    // Guests send files in chats only where the plans allow it (docs/specs/chat-files.md).
    if a.anonymous() && !(d.purpose == "chat" && s.settings.limits.chat_files_by_plan.is_some()) {
        return Err(ApiError::new(403, "account_required"));
    }
    opaque_id(&d.id)?;
    // `contact` (contact photos) and `sticker` (the owner's sticker library artwork) are
    // owner-only objects without a conversation and without expiry.
    let library = matches!(d.purpose.as_str(), "contact" | "sticker");
    if d.expires_in.is_some() && d.purpose != "chat" {
        return Err(ApiError::invalid("invalid_expiry"));
    }
    if !matches!(
        d.purpose.as_str(),
        "chat" | "contact" | "history_relay" | "sticker"
    ) || !(40..=s.settings.limits.chat_file_bytes as i64 + 4096).contains(&d.size)
        || d.digest.len() != 64
        || !d
            .digest
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut tx = s.pool.begin().await?;
    let files = if d.purpose == "chat" {
        crate::quota::chat_files(&mut tx, &s, &a).await?
    } else {
        None
    };
    if let Some(files) = files.filter(|f| d.size as u64 > f.file_bytes + 4096) {
        return Err(ApiError::new(413, "file_too_large")
            .with(json!({"limit": files.file_bytes, "size": d.size})));
    }
    let stickers = &s.settings.limits.stickers;
    if d.purpose == "sticker" && d.size as u64 > stickers.object_bytes {
        return Err(ApiError::new(413, "sticker_too_large"));
    }
    let expiry = if library {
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
        Some(if d.purpose == "chat" {
            crate::media::chat_expiry(Utc::now(), d.expires_in, files.map(|f| f.days))?
        } else {
            Utc::now() + Duration::hours(1)
        })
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
    if d.purpose == "sticker" {
        let used:i64=sqlx::query_scalar("SELECT coalesce(sum(size),0)::bigint FROM attachments WHERE owner_id=$1 AND purpose='sticker' AND status!='expired' AND (expires_at IS NULL OR expires_at>now())").bind(&a.id).fetch_one(&mut *tx).await?;
        if (used + d.size) as u64 > stickers.storage_bytes {
            return Err(ApiError::new(429, "sticker_storage_limit"));
        }
    } else if d.purpose == "contact" {
        let used:i64=sqlx::query_scalar("SELECT coalesce(sum(size),0)::bigint FROM attachments WHERE owner_id=$1 AND purpose='contact' AND status!='expired'").bind(&a.id).fetch_one(&mut *tx).await?;
        if used + d.size > 50 * 1024 * 1024 {
            return Err(ApiError::new(429, "contact_storage_limit"));
        }
    } else {
        let used:i64=sqlx::query_scalar("SELECT coalesce(sum(size),0)::bigint FROM attachments WHERE owner_id=$1 AND created_at >= $2 AND purpose NOT IN ('contact','sticker')").bind(&a.id).bind(Utc::now().date_naive().and_hms_opt(0,0,0).unwrap().and_utc()).fetch_one(&mut *tx).await?;
        if used + d.size > crate::media::daily_upload_allowance(&a) {
            return Err(ApiError::new(429, "daily_upload_limit"));
        }
        if files.is_some_and(|f| f.day_bytes.is_some()) {
            let sent = crate::quota::uploaded_today(&mut tx, &a.id).await?;
            crate::quota::check_chat_files_day(files, sent, d.size)?;
        }
        if d.purpose == "chat" {
            crate::quota::check_storage(&mut tx, &s, &a, d.size as u64).await?;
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
    if matches!(o.purpose.as_str(), "contact" | "history_relay" | "sticker") {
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
