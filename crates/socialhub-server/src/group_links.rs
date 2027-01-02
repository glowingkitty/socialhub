//! Group invite links (docs/specs/group-invite-links.md).
//!
//! - One link per group: `<web>/g/<token>#k=<secret>`. The token is random and the server keeps
//!   only its SHA-256 hash. The secret never reaches the server: it is in the URL fragment and in
//!   the group's sealed name/photo record (members only).
//! - The preview (name and a small photo) is sealed with a key derived from the secret, so the
//!   server stores ciphertext and anyone with the link sees the group before joining.
//! - Joining needs no account. A device sends a signed join request with a proof made with the
//!   secret; the server checks the link (expiry, joins, size, rate limits) but cannot check the
//!   proof. A member's device checks it, then adds the joiner in one MLS commit with a fresh
//!   archive epoch (the usual add), so the server never adds anyone itself and the joiner reads
//!   nothing sent before.
//! - Admins reset (new token and secret: pending requests of the old link are dropped at once),
//!   change the expiry or the most joins, or revoke the link.
use crate::{
    api::ApiJson,
    chat::{active_member, admin, member},
    error::{ApiError, Result},
    invite_links::token_hash,
    limits::{self, ClientIp, Subject},
    security::{canonical, current_device, envelope, exact, opaque_id, string, verify},
    state::{public, Account, AppState},
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use chrono::{DateTime, Duration, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::{PgConnection, Row};

/// Largest sealed preview (canonical JSON characters): a 60-character name and a ≤48 KiB photo.
pub const PREVIEW_CHARS: usize = 80 * 1024;
/// Join requests and refusals are kept this long at most.
pub const REQUEST_DAYS: i64 = 7;
/// How long one member device may work on a join request before another may take it over.
const LEASE_SECONDS: i64 = 45;

pub fn router() -> Router<AppState> {
    Router::new()
        .route(
            "/chats/{conversation_id}/invite-link",
            get(link_get).put(link_put).delete(link_delete),
        )
        .route(
            "/chats/{conversation_id}/join-requests/{request_id}/lease",
            post(lease),
        )
        .route(
            "/chats/{conversation_id}/join-requests/{request_id}/refuse",
            post(refuse),
        )
        .route(
            "/chats/{conversation_id}/join-requests/{request_id}/approve",
            post(approve),
        )
        .route("/group-links/inspect", post(inspect))
        .route("/group-links/join", post(join))
        .route("/group-links/requests/{request_id}", get(request_state))
}

fn valid_token(token: &str) -> bool {
    token.len() == 43
        && token
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}
fn valid_hash(hash: &str) -> bool {
    hash.len() == 64 && hash.bytes().all(|b| b.is_ascii_hexdigit())
}

/// The link of a group as members see it (no token, no secret: those are in the sealed record).
pub(crate) async fn link_view(
    conn: &mut PgConnection,
    chat: &str,
    now: DateTime<Utc>,
) -> Result<Value> {
    let row = sqlx::query(
        "SELECT version, expires_at, max_joins, joins, approval, created_at FROM group_invite_links WHERE conversation_id=$1",
    )
    .bind(chat)
    .fetch_optional(conn)
    .await?;
    Ok(match row {
        Some(r) => {
            let expires: Option<DateTime<Utc>> = r.get("expires_at");
            let max: Option<i32> = r.get("max_joins");
            let joins: i32 = r.get("joins");
            json!({
                "version": r.get::<i32, _>("version"),
                "expires_at": expires.map(|t| t.to_rfc3339()),
                "max_joins": max,
                "joins": joins,
                "approval": r.get::<bool, _>("approval"),
                "active": expires.is_none_or(|t| t > now) && max.is_none_or(|m| joins < m),
            })
        }
        None => Value::Null,
    })
}

/// Open join requests of a group (signed packets and the joiners' public identities), for its
/// members' devices. Only requests of the current link version count.
pub(crate) async fn pending_requests(conn: &mut PgConnection, chat: &str) -> Result<Vec<Value>> {
    let rows = sqlx::query(
        "SELECT r.id AS request_id, r.packet AS request_packet, r.created_at AS requested_at, r.approved AS request_approved, a.* FROM group_join_requests r
           JOIN group_invite_links l ON l.conversation_id=r.conversation_id AND l.version=r.link_version
           JOIN accounts a ON a.id=r.account_id
          WHERE r.conversation_id=$1 AND r.state='pending' AND r.created_at > now() - make_interval(days => $2)
          ORDER BY r.created_at LIMIT 50",
    )
    .bind(chat)
    .bind(REQUEST_DAYS as i32)
    .fetch_all(&mut *conn)
    .await?;
    let mut out = vec![];
    for r in rows {
        let account: Account = sqlx::FromRow::from_row(&r)?;
        out.push(json!({
            "id": r.get::<String, _>("request_id"),
            "packet": r.get::<Value, _>("request_packet"),
            "created_at": r.get::<DateTime<Utc>, _>("requested_at").to_rfc3339(),
            "approved": r.get::<bool, _>("request_approved"),
            "account": public(&account),
        }));
    }
    Ok(out)
}

/// Pending join requests per group the account is in (for the chat list, so an online member
/// device knows to add them).
pub(crate) async fn pending_counts(
    conn: &mut PgConnection,
    account: &str,
) -> Result<std::collections::HashMap<String, i64>> {
    let rows: Vec<(String, i64)> = sqlx::query_as(
        "SELECT r.conversation_id, count(*) FROM group_join_requests r
           JOIN group_invite_links l ON l.conversation_id=r.conversation_id AND l.version=r.link_version
           JOIN conversation_members m ON m.conversation_id=r.conversation_id AND m.account_id=$1 AND m.active
          WHERE r.state='pending' AND r.created_at > now() - make_interval(days => $2)
          GROUP BY r.conversation_id",
    )
    .bind(account)
    .bind(REQUEST_DAYS as i32)
    .fetch_all(conn)
    .await?;
    Ok(rows.into_iter().collect())
}

/// A community channel admits through the community (its capacity, approval and bans), never by
/// an invite link of the channel itself.
async fn community_channel_refused(conn: &mut PgConnection, chat: &str) -> Result<()> {
    let community: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM conversations WHERE id=$1 AND community_id IS NOT NULL)",
    )
    .bind(chat)
    .fetch_one(conn)
    .await?;
    if community {
        return Err(ApiError::new(409, "community_channel_link"));
    }
    Ok(())
}

/// A valid open join request of `account` for `chat` (current link version, approved when the
/// link asks for approval), if there is one: what lets any member's device add someone it is not
/// connected with.
pub(crate) async fn open_request(
    conn: &mut PgConnection,
    chat: &str,
    account: &str,
    request: &str,
) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM group_join_requests r
           JOIN group_invite_links l ON l.conversation_id=r.conversation_id AND l.version=r.link_version
          WHERE r.id=$3 AND r.conversation_id=$1 AND r.account_id=$2 AND r.state='pending'
            AND (NOT l.approval OR r.approved)
            AND r.created_at > now() - make_interval(days => $4))",
    )
    .bind(chat)
    .bind(account)
    .bind(request)
    .bind(REQUEST_DAYS as i32)
    .fetch_one(conn)
    .await?)
}
/// Any open request of `account` for `chat` (key package claims by a member device).
pub(crate) async fn has_open_request(
    conn: &mut PgConnection,
    chat: &str,
    account: &str,
) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM group_join_requests r
           JOIN group_invite_links l ON l.conversation_id=r.conversation_id AND l.version=r.link_version
          WHERE r.conversation_id=$1 AND r.account_id=$2 AND r.state='pending'
            AND (NOT l.approval OR r.approved)
            AND r.created_at > now() - make_interval(days => $3))",
    )
    .bind(chat)
    .bind(account)
    .bind(REQUEST_DAYS as i32)
    .fetch_one(conn)
    .await?)
}
/// The joiner is in the group now: the request is done (the worker deletes it after 7 days;
/// until then the joiner's device can see it was added).
pub(crate) async fn complete(conn: &mut PgConnection, request: &str) -> Result<()> {
    sqlx::query("UPDATE group_join_requests SET state='added', packet='{}'::jsonb, lease_device=NULL, lease_until=NULL WHERE id=$1")
        .bind(request)
        .execute(conn)
        .await?;
    Ok(())
}
/// Whether `viewer` shares a group with someone who asked to join it through its link (so the
/// viewer's device may look up their key packages to add them).
pub(crate) async fn asked_to_join_with(
    conn: &mut PgConnection,
    viewer: &str,
    account: &str,
) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM group_join_requests r
           JOIN conversation_members m ON m.conversation_id=r.conversation_id AND m.account_id=$1 AND m.active
          WHERE r.account_id=$2 AND r.state='pending' AND r.created_at > now() - make_interval(days => $3))",
    )
    .bind(viewer)
    .bind(account)
    .bind(REQUEST_DAYS as i32)
    .fetch_one(conn)
    .await?)
}
async fn group_admin(conn: &mut PgConnection, chat: &str, a: &Account) -> Result<()> {
    let c = member(conn, chat, &a.id, true).await?;
    if c.kind != "group" {
        return Err(ApiError::new(409, "not_a_group"));
    }
    if !admin(conn, chat, &a.id).await? {
        return Err(ApiError::new(403, "admin_required"));
    }
    Ok(())
}
async fn write_limit(s: &AppState, a: &Account) -> Result<()> {
    limits::check(
        s,
        &[Subject {
            scope: "group-link-write",
            who: &a.id,
            window: &s.settings.limits.group_links.writes,
        }],
        "group_link_rate_limited",
    )
    .await
}

async fn link_get(
    State(s): State<AppState>,
    Path(chat): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    member(&mut conn, &chat, &a.id, false).await?;
    Ok(Json(
        json!({"link": link_view(&mut conn, &chat, s.now()).await?}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct LinkWrite {
    version: i32,
    token_hash: String,
    preview: Value,
    /// Days until the link stops working; 0 = never. Omitted: unchanged (a new link: 30 days).
    #[serde(default)]
    expires_in_days: Option<i64>,
    /// Most people who can join through it; 0 = no limit. Omitted: unchanged (new: no limit).
    #[serde(default)]
    max_joins: Option<i32>,
    /// An admin approves each person who joins (default for a new link), or anyone with the link
    /// can join. Omitted: unchanged.
    #[serde(default)]
    approval: Option<bool>,
}
/// Create, reset (next version) or change (same version and token) the group's link. Admins.
async fn link_put(
    State(s): State<AppState>,
    Path(chat): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<LinkWrite>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let l = &s.settings.limits.group_links;
    if !valid_hash(&d.token_hash) || d.version < 1 {
        return Err(ApiError::invalid("invalid_request"));
    }
    if !exact(&d.preview, &["v", "nonce", "ciphertext"])
        || canonical(&d.preview).len() > PREVIEW_CHARS
    {
        return Err(ApiError::invalid("invalid_preview"));
    }
    envelope(&d.preview, false)?;
    if d.expires_in_days
        .is_some_and(|days| !(0..=l.max_days).contains(&days))
        || d.max_joins
            .is_some_and(|m| !(0..=most_members(&s.settings.limits) as i32).contains(&m))
    {
        return Err(ApiError::invalid("invalid_link_settings"));
    }
    write_limit(&s, &a).await?;
    let mut tx = s.pool.begin().await?;
    group_admin(&mut tx, &chat, &a).await?;
    community_channel_refused(&mut tx, &chat).await?;
    let hash = d.token_hash.to_ascii_lowercase();
    let current: Option<(i32, String)> = sqlx::query_as(
        "SELECT version, token_hash FROM group_invite_links WHERE conversation_id=$1 FOR UPDATE",
    )
    .bind(&chat)
    .fetch_optional(&mut *tx)
    .await?;
    let now = s.now();
    let expiry = |days: i64| (days > 0).then(|| now + Duration::days(days));
    let max = |m: i32| (m > 0).then_some(m);
    match current {
        // Same link: new settings or a fresh preview (a rename or a new photo).
        Some((version, stored)) if version == d.version => {
            if stored != hash {
                return Err(ApiError::new(409, "group_link_version"));
            }
            sqlx::query(
                "UPDATE group_invite_links SET preview=$2,
                   expires_at=CASE WHEN $3 THEN $4 ELSE expires_at END,
                   max_joins=CASE WHEN $5 THEN $6 ELSE max_joins END,
                   approval=COALESCE($7, approval)
                 WHERE conversation_id=$1",
            )
            .bind(&chat)
            .bind(&d.preview)
            .bind(d.expires_in_days.is_some())
            .bind(d.expires_in_days.and_then(expiry))
            .bind(d.max_joins.is_some())
            .bind(d.max_joins.and_then(max))
            .bind(d.approval)
            .execute(&mut *tx)
            .await?;
        }
        // A reset: the old token, secret and pending requests stop working at once.
        Some((version, _)) if version + 1 == d.version => {
            sqlx::query(
                "UPDATE group_invite_links SET version=$2, token_hash=$3, preview=$4, joins=0,
                   expires_at=CASE WHEN $5 THEN $6 ELSE expires_at END,
                   max_joins=CASE WHEN $7 THEN $8 ELSE max_joins END,
                   created_by=$9, created_at=now(), approval=COALESCE($10, approval)
                 WHERE conversation_id=$1",
            )
            .bind(&chat)
            .bind(d.version)
            .bind(&hash)
            .bind(&d.preview)
            .bind(d.expires_in_days.is_some())
            .bind(d.expires_in_days.and_then(expiry))
            .bind(d.max_joins.is_some())
            .bind(d.max_joins.and_then(max))
            .bind(&a.id)
            .bind(d.approval)
            .execute(&mut *tx)
            .await
            .map_err(|_| ApiError::new(409, "group_link_version"))?;
            drop_pending(&mut tx, &chat).await?;
        }
        Some(_) => return Err(ApiError::new(409, "group_link_version")),
        None => {
            sqlx::query(
                "INSERT INTO group_invite_links(conversation_id,version,token_hash,preview,expires_at,max_joins,created_by,approval)
                 VALUES($1,$2,$3,$4,$5,$6,$7,$8)",
            )
            .bind(&chat)
            .bind(d.version)
            .bind(&hash)
            .bind(&d.preview)
            .bind(expiry(d.expires_in_days.unwrap_or(l.default_days)))
            .bind(d.max_joins.and_then(max))
            .bind(&a.id)
            .bind(d.approval.unwrap_or(true))
            .execute(&mut *tx)
            .await
            .map_err(|_| ApiError::new(409, "group_link_version"))?;
            drop_pending(&mut tx, &chat).await?;
        }
    }
    sqlx::query("UPDATE conversations SET invite_links=true WHERE id=$1")
        .bind(&chat)
        .execute(&mut *tx)
        .await?;
    let view = link_view(&mut tx, &chat, now).await?;
    tx.commit().await?;
    Ok(Json(json!({ "link": view })))
}
async fn drop_pending(conn: &mut PgConnection, chat: &str) -> Result<()> {
    sqlx::query("DELETE FROM group_join_requests WHERE conversation_id=$1 AND state='pending'")
        .bind(chat)
        .execute(conn)
        .await?;
    Ok(())
}

/// Revoke: the link stops working at once and its open requests are dropped. Admins.
async fn link_delete(
    State(s): State<AppState>,
    Path(chat): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    write_limit(&s, &a).await?;
    let mut tx = s.pool.begin().await?;
    group_admin(&mut tx, &chat, &a).await?;
    sqlx::query("DELETE FROM group_invite_links WHERE conversation_id=$1")
        .bind(&chat)
        .execute(&mut *tx)
        .await?;
    drop_pending(&mut tx, &chat).await?;
    tx.commit().await?;
    Ok(Json(json!({"link": null})))
}

/// The most members any group may have (the bound of a link's own join limit).
fn most_members(limits: &limits::Limits) -> usize {
    limits
        .group_members_by_plan
        .map_or(limits.group_members, |sizes| sizes.paid)
}
/// Most members of this group (`quota::group_capacity`).
async fn capacity(conn: &mut PgConnection, s: &AppState, chat: &str) -> Result<usize> {
    let starter: String = sqlx::query_scalar("SELECT owner_id FROM conversations WHERE id=$1")
        .bind(chat)
        .fetch_one(&mut *conn)
        .await?;
    crate::quota::group_capacity(conn, s, &starter).await
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Inspect {
    token: String,
}
struct Link {
    chat: String,
    version: i32,
    preview: Value,
    expires_at: Option<DateTime<Utc>>,
    max_joins: Option<i32>,
    joins: i32,
    approval: bool,
}
/// The link behind `token`, or the reason it doesn't work (unknown or revoked, expired, used up).
async fn find(
    conn: &mut PgConnection,
    token: &str,
    now: DateTime<Utc>,
    lock: bool,
) -> Result<Link> {
    if !valid_token(token) {
        return Err(ApiError::new(404, "group_link_unavailable"));
    }
    let sql = if lock {
        "SELECT * FROM group_invite_links WHERE token_hash=$1 FOR UPDATE"
    } else {
        "SELECT * FROM group_invite_links WHERE token_hash=$1"
    };
    let r = sqlx::query(sql)
        .bind(token_hash(token))
        .fetch_optional(conn)
        .await?
        .ok_or_else(|| ApiError::new(404, "group_link_unavailable"))?;
    let link = Link {
        chat: r.get("conversation_id"),
        version: r.get("version"),
        preview: r.get("preview"),
        expires_at: r.get("expires_at"),
        max_joins: r.get("max_joins"),
        joins: r.get("joins"),
        approval: r.get("approval"),
    };
    if link.expires_at.is_some_and(|t| t <= now) {
        return Err(ApiError::new(410, "group_link_expired"));
    }
    if link.max_joins.is_some_and(|m| link.joins >= m) {
        return Err(ApiError::new(409, "group_link_full"));
    }
    Ok(link)
}
async fn member_count(conn: &mut PgConnection, chat: &str) -> Result<i64> {
    Ok(sqlx::query_scalar(
        "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND active",
    )
    .bind(chat)
    .fetch_one(conn)
    .await?)
}

/// What a link shows before joining: the sealed preview and the member count. No session is
/// needed (someone without an identity yet sees the group first); limited per address.
async fn inspect(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<Inspect>,
) -> Result<Json<Value>> {
    let ip_key = ip.key();
    limits::check(
        &s,
        &[Subject {
            scope: "group-link-inspect",
            who: &ip_key,
            window: &s.settings.limits.group_links.inspects,
        }],
        "group_link_rate_limited",
    )
    .await?;
    let viewer = current_device(&s, &h).await.ok();
    let mut conn = s.pool.acquire().await?;
    let link = find(&mut conn, &d.token, s.now(), false).await?;
    let members = member_count(&mut conn, &link.chat).await?;
    let capacity = capacity(&mut conn, &s, &link.chat).await?;
    let is_member = match &viewer {
        Some(v) => active_member(&mut conn, &link.chat, &v.id).await?,
        None => false,
    };
    let pending: Option<String> = match &viewer {
        Some(v) => sqlx::query_scalar(
            "SELECT id FROM group_join_requests WHERE conversation_id=$1 AND account_id=$2 AND state='pending' AND link_version=$3",
        )
        .bind(&link.chat)
        .bind(&v.id)
        .bind(link.version)
        .fetch_optional(&mut *conn)
        .await?,
        None => None,
    };
    Ok(Json(json!({
        "chat_id": link.chat, "version": link.version, "preview": link.preview,
        "members": members, "max_joins": link.max_joins, "joins": link.joins,
        "expires_at": link.expires_at.map(|t| t.to_rfc3339()),
        "member": is_member, "pending": pending,
        "full": (members as usize) >= capacity,
        "capacity": capacity, "approval": link.approval,
    })))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Join {
    token: String,
    request: crate::social::SignedPacket,
}
/// Ask to join through a link (guests and accounts). Returns `{id, state, chat_id}`; `state` is
/// `pending` until a member's device adds this device (then the chat shows up in `/chats`), or
/// `member` if already in the group.
async fn join(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<Join>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let m = &d.request.message;
    const FIELDS: [&str; 7] = [
        "v",
        "purpose",
        "request_id",
        "conversation_id",
        "link_version",
        "account_id",
        "proof",
    ];
    // `intro`: the joiner's name sealed with the link's secret, for admins approving requests.
    let intro = m.get("intro").is_some();
    let with_intro: Vec<&str> = FIELDS.iter().copied().chain(["intro"]).collect();
    if !exact(m, if intro { &with_intro[..] } else { &FIELDS[..] })
        || m["v"] != 1
        || m["purpose"] != "group-link-join"
        || m["account_id"] != a.id.as_str()
        || !m["link_version"].is_i64()
    {
        return Err(ApiError::invalid("invalid_join_request"));
    }
    let request_id = opaque_id(string(m, "request_id")?)?.to_owned();
    if !exact(&m["proof"], &["v", "nonce", "ciphertext"]) {
        return Err(ApiError::invalid("invalid_join_request"));
    }
    envelope(&m["proof"], false)?;
    if intro {
        if !exact(&m["intro"], &["v", "nonce", "ciphertext"]) || canonical(&m["intro"]).len() > 1024
        {
            return Err(ApiError::invalid("invalid_join_request"));
        }
        envelope(&m["intro"], false)?;
    }
    verify(&a.signing_public_key, m, &d.request.signature)?;
    let l = &s.settings.limits;
    let mut tx = s.pool.begin().await?;
    let link = find(&mut tx, &d.token, s.now(), true).await?;
    if m["conversation_id"] != link.chat.as_str() || m["link_version"] != link.version {
        return Err(ApiError::new(409, "group_link_version"));
    }
    community_channel_refused(&mut tx, &link.chat).await?;
    if active_member(&mut tx, &link.chat, &a.id).await? {
        return Ok(Json(
            json!({"id":null,"state":"member","chat_id":link.chat}),
        ));
    }
    let removed: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND account_id=$2 AND NOT active AND removed_by_admin)",
    )
    .bind(&link.chat)
    .bind(&a.id)
    .fetch_one(&mut *tx)
    .await?;
    if removed {
        return Err(ApiError::new(403, "removed_from_group"));
    }
    // Asked before through this link: the same request (idempotent, no extra join counted).
    let existing: Option<(String, String, i32)> = sqlx::query_as(
        "SELECT id, state, link_version FROM group_join_requests WHERE conversation_id=$1 AND account_id=$2 FOR UPDATE",
    )
    .bind(&link.chat)
    .bind(&a.id)
    .fetch_optional(&mut *tx)
    .await?;
    if let Some((id, state, version)) = &existing {
        if state == "pending" && *version == link.version {
            return Ok(Json(json!({"id":id,"state":"pending","chat_id":link.chat})));
        }
    }
    let members = member_count(&mut tx, &link.chat).await?;
    let pending: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM group_join_requests WHERE conversation_id=$1 AND state='pending' AND link_version=$2",
    )
    .bind(&link.chat)
    .bind(link.version)
    .fetch_one(&mut *tx)
    .await?;
    // The link stops admitting at the cap; requests made before wait until there's room.
    if members as usize >= capacity(&mut tx, &s, &link.chat).await? {
        return Err(ApiError::new(409, "group_full"));
    }
    if pending >= l.group_links.pending_per_group {
        return Err(ApiError::new(429, "group_link_busy").retry_after(60));
    }
    let link_key = format!("{}:{}", link.chat, link.version);
    limits::check(
        &s,
        &[Subject {
            scope: "group-link-join",
            who: &link_key,
            window: &l.group_links.joins_per_link,
        }],
        "group_link_rate_limited",
    )
    .await?;
    let (window, ip_window) = if a.anonymous() {
        (
            &l.group_links.guest_joins,
            &l.group_links.guest_joins_per_ip,
        )
    } else {
        (
            &l.group_links.account_joins,
            &l.group_links.guest_joins_per_ip,
        )
    };
    limits::check_actor(
        &s,
        &a,
        &ip,
        "group-join",
        window,
        ip_window,
        "group_join_rate_limited",
    )
    .await?;
    let packet = json!({"message": d.request.message, "signature": d.request.signature});
    sqlx::query(
        "INSERT INTO group_join_requests(id,conversation_id,account_id,link_version,packet,state)
         VALUES($1,$2,$3,$4,$5,'pending')
         ON CONFLICT (conversation_id,account_id) DO UPDATE SET id=excluded.id, link_version=excluded.link_version,
           packet=excluded.packet, state='pending', approved=false, lease_device=NULL, lease_until=NULL, created_at=now()",
    )
    .bind(&request_id)
    .bind(&link.chat)
    .bind(&a.id)
    .bind(link.version)
    .bind(&packet)
    .execute(&mut *tx)
    .await?;
    sqlx::query("UPDATE group_invite_links SET joins=joins+1 WHERE conversation_id=$1")
        .bind(&link.chat)
        .execute(&mut *tx)
        .await?;
    let admins: Vec<String> = sqlx::query_scalar(
        "SELECT account_id FROM conversation_members WHERE conversation_id=$1 AND active AND role='admin' AND account_id<>$2",
    )
    .bind(&link.chat)
    .bind(&a.id)
    .fetch_all(&mut *tx)
    .await?;
    tx.commit().await?;
    // Tell the group's admins (docs/specs/push-notifications.md): a push that names no one,
    // with the chat id so a tap opens this group's requests.
    for admin in admins {
        crate::invite_links::notify_with(
            &s,
            &admin,
            crate::invite_links::Notice::GROUP_JOIN,
            json!({"chat": link.chat}),
        );
    }
    Ok(Json(
        json!({"id":request_id,"state":"pending","chat_id":link.chat}),
    ))
}

/// The joiner's view of their request: `pending`, `refused`, `member` (added) or `gone` (the link
/// was reset or revoked before anyone added them).
async fn request_state(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut conn = s.pool.acquire().await?;
    let row: Option<(String, String, i32)> = sqlx::query_as(
        "SELECT conversation_id, state, link_version FROM group_join_requests WHERE id=$1 AND account_id=$2",
    )
    .bind(&id)
    .bind(&a.id)
    .fetch_optional(&mut *conn)
    .await?;
    let Some((chat, state, version)) = row else {
        return Ok(Json(json!({"state":"gone"})));
    };
    if active_member(&mut conn, &chat, &a.id).await? {
        return Ok(Json(json!({"state":"member","chat_id":chat})));
    }
    let current: Option<i32> =
        sqlx::query_scalar("SELECT version FROM group_invite_links WHERE conversation_id=$1")
            .bind(&chat)
            .fetch_optional(&mut *conn)
            .await?;
    if state == "pending" && current != Some(version) {
        return Ok(Json(json!({"state":"gone"})));
    }
    // What a pending request waits for: an admin's approval, or room in the group.
    let waiting = if state == "pending" {
        let (approval, approved): (bool, bool) = sqlx::query_as(
            "SELECT l.approval, r.approved FROM group_join_requests r JOIN group_invite_links l ON l.conversation_id=r.conversation_id WHERE r.id=$1",
        )
        .bind(&id)
        .fetch_one(&mut *conn)
        .await?;
        if member_count(&mut conn, &chat).await? as usize >= capacity(&mut conn, &s, &chat).await? {
            Some("room")
        } else if approval && !approved {
            Some("approval")
        } else {
            None
        }
    } else {
        None
    };
    Ok(Json(
        json!({"state":state,"chat_id":chat,"waiting":waiting}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Lease {
    device_id: String,
}
/// A member device takes a join request for up to 45 s (so two devices don't both claim the
/// joiner's key packages). `409 join_request_leased` while another device holds it.
async fn lease(
    State(s): State<AppState>,
    Path((chat, id)): Path<(String, String)>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Lease>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    opaque_id(&d.device_id)?;
    let mut tx = s.pool.begin().await?;
    member(&mut tx, &chat, &a.id, true).await?;
    // Approval on: only requests an admin accepted are added. A full group adds no one.
    let waiting: Option<(bool, bool)> = sqlx::query_as(
        "SELECT l.approval, r.approved FROM group_join_requests r JOIN group_invite_links l ON l.conversation_id=r.conversation_id WHERE r.id=$1 AND r.conversation_id=$2",
    )
    .bind(&id)
    .bind(&chat)
    .fetch_optional(&mut *tx)
    .await?;
    if waiting.is_some_and(|(approval, approved)| approval && !approved) {
        return Err(ApiError::new(409, "join_request_not_approved"));
    }
    if member_count(&mut tx, &chat).await? as usize >= capacity(&mut tx, &s, &chat).await? {
        return Err(ApiError::new(409, "group_full"));
    }
    let taken = sqlx::query(
        "UPDATE group_join_requests SET lease_device=$3, lease_until=now() + make_interval(secs => $4)
          WHERE id=$1 AND conversation_id=$2 AND state='pending'
            AND (lease_until IS NULL OR lease_until < now() OR lease_device=$3)",
    )
    .bind(&id)
    .bind(&chat)
    .bind(&d.device_id)
    .bind(LEASE_SECONDS as f64)
    .execute(&mut *tx)
    .await?
    .rows_affected();
    tx.commit().await?;
    if taken == 0 {
        return Err(ApiError::new(409, "join_request_leased"));
    }
    Ok(Json(json!({"id":id,"leased":true})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Refuse {
    reason: String,
}
/// A member device found the request's proof invalid (not made with this link's secret): it is
/// refused, and the joiner sees "This invite link doesn't work anymore".
async fn refuse(
    State(s): State<AppState>,
    Path((chat, id)): Path<(String, String)>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Refuse>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    if !matches!(d.reason.as_str(), "invalid_proof" | "removed" | "declined") {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut tx = s.pool.begin().await?;
    member(&mut tx, &chat, &a.id, true).await?;
    // Declining is an admin's decision; any member device refuses an invalid request.
    let state = if d.reason == "declined" {
        group_admin(&mut tx, &chat, &a).await?;
        "declined"
    } else {
        "refused"
    };
    sqlx::query("UPDATE group_join_requests SET state=$3, packet='{}' WHERE id=$1 AND conversation_id=$2 AND state='pending'")
        .bind(&id)
        .bind(&chat)
        .bind(state)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"id":id,"state":state})))
}

/// An admin accepts a join request (approval on): from then on a member device adds the person
/// (the admin's own device right away). Waits while the group is full.
async fn approve(
    State(s): State<AppState>,
    Path((chat, id)): Path<(String, String)>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    group_admin(&mut tx, &chat, &a).await?;
    let done = sqlx::query("UPDATE group_join_requests SET approved=true WHERE id=$1 AND conversation_id=$2 AND state='pending'")
        .bind(&id)
        .bind(&chat)
        .execute(&mut *tx)
        .await?
        .rows_affected();
    tx.commit().await?;
    if done == 0 {
        return Err(ApiError::new(404, "join_request_gone"));
    }
    Ok(Json(json!({"id":id,"approved":true})))
}
