//! Personal invite links, silent rejects and request notifications
//! (docs/specs/invite-links.md).
//!
//! - One reusable link per account, valid for [`LINK_DAYS`] days. The token is derived on the
//!   owner's devices (master key + version); the server stores its SHA-256 hash only. A reset
//!   stores the next version's hash, so the old link stops working at once.
//! - Only accounts (not guests, not signed-out visitors) can send a request through a link.
//!   The request carries the requester's private name and photo sealed to the owner's
//!   receiving key (`intro`); the server stores the ciphertext only.
//! - Rejecting is silent: the row becomes `rejected`, the requester keeps seeing `pending`, and
//!   sending again resolves to the same row until the owner restores it.
//! - New requests notify the recipient: a web push and an APNs alert that name no one, and an
//!   email only when the account has no Apple device registered and email is switched on.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits::{self, ClientIp},
    security::{current, current_device, opaque_id, uid},
    social::{account, validate_request, SignedPacket},
    state::{public, AppState},
};
use axum::{
    extract::{Path, Query, State},
    http::HeaderMap,
    routing::{get, post, put},
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use sqlx::Row;

/// How long a link works after it was created or reset.
pub const LINK_DAYS: i64 = 7;
/// Largest sealed introduction (base64 characters of the ciphertext): a 48 KiB photo, the
/// name and padding.
pub const INTRO_CHARS: usize = 96 * 1024;
const MAX_ALERT_TOKENS: i64 = 10;
pub const EMAIL_SUBJECT: &str = "You have a new connection request";

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/invite-link", get(own).post(create))
        .route("/invite-links/inspect", post(inspect))
        .route("/invite-links/request", post(request))
        .route(
            "/contact-invites",
            get(contact_claims).post(create_contact_invite),
        )
        .route("/contact-invites/inspect", post(inspect_contact_invite))
        .route("/contact-invites/redeem", post(redeem_contact_invite))
        .route("/connections/{id}/reject", post(reject))
        .route("/connections/{id}/restore", post(restore))
        .route(
            "/settings/email",
            get(email_settings).put(email_settings_set),
        )
        .route(
            "/push/apns-alert",
            put(alert_token).delete(alert_token_delete),
        )
}

pub fn token_hash(token: &str) -> String {
    hex::encode(Sha256::digest(token.as_bytes()))
}
fn valid_token(token: &str) -> bool {
    token.len() == 43
        && token
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

async fn own(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let row = sqlx::query("SELECT version, expires_at FROM invite_links WHERE owner_id=$1")
        .bind(&a.id)
        .fetch_optional(&s.pool)
        .await?;
    Ok(Json(match row {
        Some(r) => {
            let expires: chrono::DateTime<chrono::Utc> = r.get("expires_at");
            json!({"link":{"version":r.get::<i32,_>("version"),"expires_at":expires.to_rfc3339(),"active":expires > s.now()}})
        }
        None => json!({"link":null}),
    }))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Create {
    version: i32,
    token_hash: String,
}
/// Store the next link version (a new link, a renewal after expiry, or a reset). `version` must
/// be the stored version plus one, so two devices resetting at once cannot both win.
async fn create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Create>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if d.token_hash.len() != 64 || !d.token_hash.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(ApiError::invalid("invalid_token_hash"));
    }
    limits::check(
        &s,
        &[limits::Subject {
            scope: "invite_link",
            who: &a.id,
            window: &s.settings.limits.invite_link_resets,
        }],
        "invite_link_rate_limited",
    )
    .await?;
    let mut tx = s.pool.begin().await?;
    let current: Option<i32> =
        sqlx::query_scalar("SELECT version FROM invite_links WHERE owner_id=$1 FOR UPDATE")
            .bind(&a.id)
            .fetch_optional(&mut *tx)
            .await?;
    if d.version != current.unwrap_or(0) + 1 {
        return Err(ApiError::new(409, "invite_link_version"));
    }
    let expires = s.now() + chrono::Duration::days(LINK_DAYS);
    sqlx::query(
        "INSERT INTO invite_links(owner_id,version,token_hash,expires_at) VALUES($1,$2,$3,$4)
         ON CONFLICT (owner_id) DO UPDATE SET version=excluded.version, token_hash=excluded.token_hash,
         expires_at=excluded.expires_at, created_at=now()",
    )
    .bind(&a.id)
    .bind(d.version)
    .bind(d.token_hash.to_ascii_lowercase())
    .bind(expires)
    .execute(&mut *tx)
    .await
    .map_err(|_| ApiError::new(409, "invite_link_version"))?;
    tx.commit().await?;
    Ok(Json(
        json!({"link":{"version":d.version,"expires_at":expires.to_rfc3339(),"active":true}}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Inspect {
    token: String,
}
/// The owner of a valid, unexpired link (by hash), or `404 invite_link_unavailable`.
async fn link_owner(s: &AppState, token: &str) -> Result<String> {
    if !valid_token(token) {
        return Err(ApiError::new(404, "invite_link_unavailable"));
    }
    sqlx::query_scalar("SELECT owner_id FROM invite_links WHERE token_hash=$1 AND expires_at>$2")
        .bind(token_hash(token))
        .bind(s.now())
        .fetch_optional(&s.pool)
        .await?
        .ok_or_else(|| ApiError::new(404, "invite_link_unavailable"))
}
/// Guests and devices without an account are asked to sign up first.
async fn requester(s: &AppState, h: &HeaderMap) -> Result<crate::state::Account> {
    let a = current_device(s, h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "signup_required"));
    }
    Ok(a)
}

async fn inspect(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Inspect>,
) -> Result<Json<Value>> {
    let a = requester(&s, &h).await?;
    let owner = link_owner(&s, &d.token).await?;
    if owner == a.id {
        return Err(ApiError::new(409, "own_invite_link"));
    }
    let mut c = s.pool.acquire().await?;
    let peer = account(&mut c, &owner, false).await?;
    let connected = crate::social::connected(&mut c, &a.id, &owner).await?;
    let pending: Option<String> = sqlx::query_scalar(
        "SELECT id FROM connection_requests WHERE sender_id=$1 AND recipient_id=$2 AND state IN ('pending','rejected') ORDER BY created_at DESC LIMIT 1",
    )
    .bind(&a.id)
    .bind(&owner)
    .fetch_optional(&mut *c)
    .await?;
    Ok(Json(
        json!({"peer":public(&peer),"connected":connected,"pending":pending}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct LinkRequest {
    token: String,
    request: SignedPacket,
    intro: Value,
}
/// A sealed introduction: the `grant_wrap` shape (`{v:1, enc, ciphertext}`), size-checked.
pub fn valid_intro(v: &Value) -> bool {
    valid_sealed(v, INTRO_CHARS)
}
/// A `grant_wrap` ciphertext (`{v:1, enc, ciphertext}` or the hybrid `{v:2, kem, enc,
/// ciphertext}`) of at most `max` base64 characters.
pub fn valid_sealed(v: &Value, max: usize) -> bool {
    let Some(o) = v.as_object() else {
        return false;
    };
    let b64 = |s: &str| {
        s.bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'+' | b'/' | b'='))
    };
    // v1: X25519 HPKE (32-byte `enc`); v2: X-Wing HPKE (1,120-byte `enc`, `kem`).
    let (fields, enc) = if v["v"] == 2 {
        (4, 1494..=1496)
    } else {
        (3, 40..=64)
    };
    o.len() == fields
        && (v["v"] == 1 || (v["v"] == 2 && v["kem"] == socialhub_crypto::pq::GRANT_KEM))
        && v["enc"]
            .as_str()
            .is_some_and(|e| enc.contains(&e.len()) && b64(e))
        && v["ciphertext"]
            .as_str()
            .is_some_and(|c| (24..=max).contains(&c.len()) && b64(c))
}

async fn request(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<LinkRequest>,
) -> Result<Json<Value>> {
    let a = requester(&s, &h).await?;
    let owner = link_owner(&s, &d.token).await?;
    if owner == a.id {
        return Err(ApiError::new(409, "own_invite_link"));
    }
    if !valid_intro(&d.intro) {
        return Err(ApiError::invalid("invalid_intro"));
    }
    let mut tx = s.pool.begin().await?;
    let peer = account(&mut tx, &owner, true).await?;
    let id = validate_request(&d.request, &a, &peer)?.to_owned();
    // Already asked (pending, or silently rejected): the same row, always "pending" to them.
    let existing: Option<String> = sqlx::query_scalar(
        "SELECT id FROM connection_requests WHERE sender_id=$1 AND recipient_id=$2 AND state IN ('pending','rejected') ORDER BY created_at DESC LIMIT 1",
    )
    .bind(&a.id)
    .bind(&owner)
    .fetch_optional(&mut *tx)
    .await?;
    if let Some(existing) = existing {
        return Ok(Json(json!({"id":existing,"state":"pending"})));
    }
    if crate::social::connected(&mut tx, &a.id, &owner).await? {
        return Err(ApiError::new(409, "already_connected"));
    }
    limits::check(
        &s,
        &[limits::Subject {
            scope: "invite_requests",
            who: &owner,
            window: &s.settings.limits.invite_link_requests,
        }],
        "invite_link_rate_limited",
    )
    .await?;
    crate::social::charge_request(&s, &a, &ip).await?;
    sqlx::query(
        "INSERT INTO connection_requests(id,sender_id,recipient_id,signed_request,via,intro) VALUES($1,$2,$3,$4,'link',$5)",
    )
    .bind(&id)
    .bind(&a.id)
    .bind(&owner)
    .bind(d.request.value())
    .bind(&d.intro)
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    notify_request(&s, &owner);
    Ok(Json(json!({"id":id,"state":"pending"})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ContactInvite {
    token_hash: String,
}

async fn create_contact_invite(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(input): ApiJson<ContactInvite>,
) -> Result<Json<Value>> {
    let owner = current(&s, &h).await?;
    if input.token_hash.len() != 64 || !input.token_hash.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(ApiError::invalid("invalid_token_hash"));
    }
    limits::check(
        &s,
        &[limits::Subject {
            scope: "contact_invite",
            who: &owner.id,
            window: &s.settings.limits.invite_link_requests,
        }],
        "invite_link_rate_limited",
    )
    .await?;
    let expires = s.now() + chrono::Duration::days(LINK_DAYS);
    sqlx::query("INSERT INTO contact_invites(token_hash,owner_id,expires_at) VALUES($1,$2,$3)")
        .bind(input.token_hash)
        .bind(owner.id)
        .bind(expires)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"expires_at":expires})))
}

async fn inspect_contact_invite(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(input): ApiJson<Inspect>,
) -> Result<Json<Value>> {
    let actor = requester(&s, &h).await?;
    if !valid_token(&input.token) {
        return Err(ApiError::new(404, "invite_link_unavailable"));
    }
    let mut conn = s.pool.acquire().await?;
    let row: Option<(String, Option<String>)> = sqlx::query_as(
        "SELECT i.owner_id,r.sender_id FROM contact_invites i LEFT JOIN connection_requests r ON r.id=i.request_id
         WHERE i.token_hash=$1 AND (i.expires_at>$2 OR r.sender_id=$3)",
    ).bind(token_hash(&input.token)).bind(s.now()).bind(&actor.id).fetch_optional(&mut *conn).await?;
    let (owner, used_by) = row.ok_or_else(|| ApiError::new(404, "invite_link_unavailable"))?;
    if owner == actor.id {
        return Err(ApiError::new(409, "own_invite_link"));
    }
    if used_by.is_some_and(|id| id != actor.id) {
        return Err(ApiError::new(404, "invite_link_unavailable"));
    }
    let peer = account(&mut conn, &owner, false).await?;
    Ok(Json(json!({"peer":public(&peer)})))
}

async fn redeem_contact_invite(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(input): ApiJson<LinkRequest>,
) -> Result<Json<Value>> {
    let actor = requester(&s, &h).await?;
    if !valid_token(&input.token) || !valid_intro(&input.intro) {
        return Err(ApiError::invalid("invalid_intro"));
    }
    let hash = token_hash(&input.token);
    let mut tx = s.pool.begin().await?;
    let row: Option<(String, Option<String>, chrono::DateTime<chrono::Utc>)> = sqlx::query_as(
        "SELECT owner_id,request_id,expires_at FROM contact_invites WHERE token_hash=$1 FOR UPDATE",
    )
    .bind(&hash)
    .fetch_optional(&mut *tx)
    .await?;
    let (owner, request_id, expires) =
        row.ok_or_else(|| ApiError::new(404, "invite_link_unavailable"))?;
    let peer = account(&mut tx, &owner, false).await?;
    let id = validate_request(&input.request, &actor, &peer)?;
    if let Some(request_id) = request_id {
        let own: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM connection_requests WHERE id=$1 AND sender_id=$2)",
        )
        .bind(request_id)
        .bind(&actor.id)
        .fetch_one(&mut *tx)
        .await?;
        if own {
            return Ok(Json(json!({"state":"accepted"})));
        }
        return Err(ApiError::new(404, "invite_link_unavailable"));
    }
    if expires <= s.now() {
        return Err(ApiError::new(404, "invite_link_unavailable"));
    }
    crate::social::charge_request(&s, &actor, &ip).await?;
    crate::strikes::check_not_suspended(&s, &peer).await?;
    let connected = crate::social::connected(&mut tx, &actor.id, &owner).await?;
    sqlx::query(
        "INSERT INTO connection_requests(id,sender_id,recipient_id,state,signed_request,via,intro)
         VALUES($1,$2,$3,'accepted',$4,'contact',$5)",
    )
    .bind(id)
    .bind(&actor.id)
    .bind(&owner)
    .bind(input.request.value())
    .bind(&input.intro)
    .execute(&mut *tx)
    .await?;
    if !connected {
        crate::social::activate_connection(&s, &mut tx, id, &actor.id, &owner, false).await?;
    }
    sqlx::query("UPDATE contact_invites SET request_id=$2 WHERE token_hash=$1")
        .bind(&hash)
        .bind(id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"state":"accepted"})))
}

async fn contact_claims(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let owner = current(&s, &h).await?;
    let rows: Vec<Value> = sqlx::query_scalar(
        "SELECT json_build_object('token_hash',i.token_hash,'peer_id',r.sender_id)
         FROM contact_invites i JOIN connection_requests r ON r.id=i.request_id
         WHERE i.owner_id=$1 ORDER BY r.created_at",
    )
    .bind(owner.id)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(json!({"claims":rows})))
}

/// The recipient's state change of one of their requests: `from` → `to`.
async fn transition(
    s: &AppState,
    h: &HeaderMap,
    id: &str,
    from: &str,
    to: &str,
) -> Result<Json<Value>> {
    let a = current_device(s, h).await?;
    opaque_id(id)?;
    let mut tx = s.pool.begin().await?;
    let row: Option<(String, String)> =
        sqlx::query_as("SELECT recipient_id,state FROM connection_requests WHERE id=$1 FOR UPDATE")
            .bind(id)
            .fetch_optional(&mut *tx)
            .await?;
    let Some((recipient, state)) = row else {
        return Err(ApiError::unavailable());
    };
    if recipient != a.id {
        return Err(ApiError::unavailable());
    }
    if state == to {
        return Ok(Json(json!({"id":id,"state":to})));
    }
    if state != from {
        return Err(ApiError::new(409, "not_pending"));
    }
    sqlx::query("UPDATE connection_requests SET state=$2, decided_at=CASE WHEN $2='rejected' THEN now() ELSE NULL END WHERE id=$1")
        .bind(id)
        .bind(to)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"id":id,"state":to})))
}
/// Silent reject: nothing tells the requester; they keep seeing "pending".
async fn reject(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    transition(&s, &h, &id, "pending", "rejected").await
}
/// Undo a silent reject: the request is pending again.
async fn restore(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    transition(&s, &h, &id, "rejected", "pending").await
}

/// Whether an Apple app of this account is registered for pushes (calls or alerts) and the
/// server can reach it (an APNs key is configured): only then do pushes replace the email.
async fn has_native_app(s: &AppState, account: &str) -> Result<bool> {
    if !crate::apns::configured(s) {
        return Ok(false);
    }
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM voip_tokens WHERE account_id=$1) OR EXISTS(SELECT 1 FROM alert_tokens WHERE account_id=$1)",
    )
    .bind(account)
    .fetch_one(&s.pool)
    .await?)
}
/// One email setting (`connection_requests` or `message_requests`; default on).
async fn email_setting(s: &AppState, account: &str, column: &str) -> Result<bool> {
    let column = match column {
        "message_requests" => "message_requests",
        _ => "connection_requests",
    };
    Ok(sqlx::query_scalar::<_, bool>(&format!(
        "SELECT {column} FROM email_settings WHERE account_id=$1"
    ))
    .bind(account)
    .fetch_optional(&s.pool)
    .await?
    .unwrap_or(true))
}

async fn email_view(s: &AppState, account: &str) -> Result<Value> {
    Ok(json!({
        "connection_requests": email_setting(s, account, "connection_requests").await?,
        "message_requests": email_setting(s, account, "message_requests").await?,
        "native_app": has_native_app(s, account).await?,
    }))
}
async fn email_settings(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    Ok(Json(email_view(&s, &a.id).await?))
}
/// Each setting is optional, so older apps that send only `connection_requests` keep working.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct EmailSettings {
    connection_requests: Option<bool>,
    message_requests: Option<bool>,
}
async fn email_settings_set(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<EmailSettings>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if d.connection_requests.is_none() && d.message_requests.is_none() {
        return Err(ApiError::invalid("invalid_settings"));
    }
    sqlx::query(
        "INSERT INTO email_settings(account_id,connection_requests,message_requests)
         VALUES($1,coalesce($2,true),coalesce($3,true))
         ON CONFLICT (account_id) DO UPDATE SET
           connection_requests=coalesce($2,email_settings.connection_requests),
           message_requests=coalesce($3,email_settings.message_requests), updated_at=now()",
    )
    .bind(&a.id)
    .bind(d.connection_requests)
    .bind(d.message_requests)
    .execute(&s.pool)
    .await?;
    Ok(Json(email_view(&s, &a.id).await?))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct AlertToken {
    token: String,
    platform: String,
    environment: String,
    /// The registering device (picks its sealed previews, docs/specs/push-notifications.md).
    #[serde(default)]
    device_id: Option<String>,
}
async fn alert_token(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<AlertToken>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let token = d.token.to_ascii_lowercase();
    if token.len() < 32 || token.len() > 200 || !token.chars().all(|c| c.is_ascii_hexdigit()) {
        return Err(ApiError::invalid("invalid_token"));
    }
    if !matches!(d.platform.as_str(), "ios" | "macos")
        || !matches!(d.environment.as_str(), "sandbox" | "production")
    {
        return Err(ApiError::invalid("invalid_platform"));
    }
    let device = crate::notifications::device_label(d.device_id.as_deref())?;
    let mut tx = s.pool.begin().await?;
    sqlx::query("DELETE FROM alert_tokens WHERE token=$1")
        .bind(&token)
        .execute(&mut *tx)
        .await?;
    sqlx::query(
        "INSERT INTO alert_tokens(token,account_id,platform,environment,device_id) VALUES($1,$2,$3,$4,$5)",
    )
    .bind(&token)
    .bind(&a.id)
    .bind(&d.platform)
    .bind(&d.environment)
    .bind(device)
    .execute(&mut *tx)
    .await?;
    sqlx::query("DELETE FROM alert_tokens WHERE account_id=$1 AND token NOT IN (SELECT token FROM alert_tokens WHERE account_id=$1 ORDER BY created_at DESC LIMIT $2)")
        .bind(&a.id)
        .bind(MAX_ALERT_TOKENS)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"ok": true})))
}
#[derive(Deserialize)]
struct TokenQuery {
    token: String,
}
async fn alert_token_delete(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<TokenQuery>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    sqlx::query("DELETE FROM alert_tokens WHERE token=$1 AND account_id=$2")
        .bind(q.token.to_ascii_lowercase())
        .bind(&a.id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"ok": true})))
}

/// Tell the recipient about a new request, in the background: browsers (web push) and Apple
/// devices (APNs alert) get content-free pushes; an email goes out only when no Apple app is
/// registered and the account has email on. Nothing names the requester.
pub fn notify_request(s: &AppState, recipient: &str) {
    notify(s, recipient, Notice::CONNECTION);
}
/// What a request notification says and which email setting turns its email off.
#[derive(Clone, Copy)]
pub struct Notice {
    /// The push payload's flag (`request` / `message_request`) and the APNs `kind`.
    pub push_flag: &'static str,
    pub apns_kind: &'static str,
    pub subject: &'static str,
    /// The `email_settings` column.
    pub email_column: &'static str,
    pub email_body: fn(&str, &str) -> String,
}
impl Notice {
    pub const CONNECTION: Notice = Notice {
        push_flag: "request",
        apns_kind: "connection_request",
        subject: EMAIL_SUBJECT,
        email_column: "connection_requests",
        email_body,
    };
}
impl Notice {
    /// Someone asked to join a group through its link (docs/specs/group-invite-links.md): every
    /// active admin gets a push naming no one; the payload carries the chat id so a tap opens
    /// that group's requests. No email (the admin sees the request in the group).
    pub const GROUP_JOIN: Notice = Notice {
        push_flag: "group_join_request",
        apns_kind: "group_join_request",
        subject: "Someone asked to join your group",
        email_column: "",
        email_body,
    };
}
pub fn notify(s: &AppState, recipient: &str, notice: Notice) {
    notify_with(s, recipient, notice, Value::Null);
}
/// [`notify`] with opaque ids added to the push payloads (`{"chat": …}`).
pub fn notify_with(s: &AppState, recipient: &str, notice: Notice, extra: Value) {
    let s = s.clone();
    let recipient = recipient.to_owned();
    tokio::spawn(async move {
        if let Err(e) = deliver(&s, &recipient, notice, &extra).await {
            eprintln!("requests: notification failed: {e:#}");
        }
    });
}
async fn deliver(
    s: &AppState,
    recipient: &str,
    notice: Notice,
    extra: &Value,
) -> anyhow::Result<()> {
    let mut body = json!({"v": 1});
    body[notice.push_flag] = json!(true);
    if let Some(map) = extra.as_object() {
        for (k, v) in map {
            body[k] = v.clone();
        }
    }
    let subs = sqlx::query(
        "SELECT id, endpoint, p256dh, auth FROM push_subscriptions WHERE account_id=$1",
    )
    .bind(recipient)
    .fetch_all(&s.pool)
    .await?;
    if !subs.is_empty() {
        let vapid = crate::reminders::vapid(s)
            .await
            .map_err(|e| anyhow::anyhow!("{e}"))?;
        let client = crate::http::builder()
            .timeout(std::time::Duration::from_secs(10))
            .build()?;
        for sub in subs {
            let (id, endpoint, p256dh, auth): (String, String, String, String) = (
                sub.get("id"),
                sub.get("endpoint"),
                sub.get("p256dh"),
                sub.get("auth"),
            );
            match crate::reminders::send_with(
                s,
                &client,
                &vapid,
                (&endpoint, &p256dh, &auth),
                &body,
                s.now(),
                86400,
                "normal",
            )
            .await
            {
                Ok(false) => {
                    sqlx::query("DELETE FROM push_subscriptions WHERE id=$1")
                        .bind(&id)
                        .execute(&s.pool)
                        .await?;
                }
                Ok(true) => {}
                Err(e) => eprintln!("requests: push delivery failed: {e:#}"),
            }
        }
    }
    if let Err(e) =
        crate::apns::alert_pushes(s, recipient, notice.subject, notice.apns_kind, extra).await
    {
        eprintln!("requests: apns failed: {e:#}");
    }
    if notice.email_column.is_empty() {
        return Ok(());
    }
    if has_native_app(s, recipient)
        .await
        .map_err(|e| anyhow::anyhow!("{e:?}"))?
        || !email_setting(s, recipient, notice.email_column)
            .await
            .map_err(|e| anyhow::anyhow!("{e:?}"))?
    {
        return Ok(());
    }
    let email: Option<String> =
        sqlx::query_scalar("SELECT email FROM accounts WHERE id=$1 AND email IS NOT NULL")
            .bind(recipient)
            .fetch_optional(&s.pool)
            .await?;
    let Some(email) = email else {
        return Ok(());
    };
    // At most one request email per hour (more requests are waiting in the app anyway).
    if limits::check(
        s,
        &[limits::Subject {
            scope: "request_email",
            who: recipient,
            window: &limits::Window::new(None, Some(1), Some(10)),
        }],
        "request_email_limited",
    )
    .await
    .is_err()
    {
        return Ok(());
    }
    let product = &s.settings.product_name;
    let body = (notice.email_body)(product, s.settings.web_url());
    let id = uid();
    crate::api::deliver_email(
        s,
        &email,
        notice.subject,
        &body,
        &id,
        json!({"email":email,"kind":notice.apns_kind,"subject":notice.subject,"body":body}),
    )
    .await
    .map_err(|e| anyhow::anyhow!("{e:?}"))?;
    Ok(())
}
/// The request email: no name, no photo, no hint who it is from.
pub fn email_body(product: &str, web_url: &str) -> String {
    format!(
        "Someone sent you a connection request on {product}.\n\nOpen People to see who it is and \
         whether you've met: {web}/#people\n\nYou get this email because no {product} app is \
         installed on your devices. You can turn these emails off in Settings → Email \
         notifications.\n",
        web = web_url.trim_end_matches('/')
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn intros_are_checked_for_shape_and_size() {
        let enc = "a".repeat(43);
        assert!(valid_intro(
            &json!({"v":1,"enc":enc,"ciphertext":"b".repeat(100)})
        ));
        assert!(!valid_intro(
            &json!({"v":2,"enc":enc,"ciphertext":"b".repeat(100)})
        ));
        // Hybrid (X-Wing) intros: 1,120-byte `enc` and the KEM name.
        let pq_enc = "a".repeat(1496);
        assert!(valid_intro(
            &json!({"v":2,"kem":"x-wing","enc":pq_enc,"ciphertext":"b".repeat(100)})
        ));
        assert!(!valid_intro(
            &json!({"v":2,"kem":"x25519","enc":pq_enc,"ciphertext":"b".repeat(100)})
        ));
        assert!(!valid_intro(
            &json!({"v":2,"kem":"x-wing","enc":enc,"ciphertext":"b".repeat(100)})
        ));
        assert!(!valid_intro(
            &json!({"v":1,"kem":"x-wing","enc":pq_enc,"ciphertext":"b".repeat(100)})
        ));
        assert!(!valid_intro(
            &json!({"v":1,"enc":enc,"ciphertext":"b".repeat(INTRO_CHARS + 1)})
        ));
        assert!(!valid_intro(
            &json!({"v":1,"enc":enc,"ciphertext":"b".repeat(100),"name":"Marco"})
        ));
        assert!(!valid_intro(&json!("Marco")));
    }

    #[test]
    fn tokens_are_43_url_safe_characters() {
        assert!(valid_token(&"A".repeat(43)));
        assert!(!valid_token(&"A".repeat(42)));
        assert!(!valid_token(&format!("{}.", "A".repeat(42))));
        assert_eq!(token_hash("abc").len(), 64);
    }

    #[test]
    fn the_email_names_no_one() {
        let body = email_body("SocialHub", "https://app.example.org/");
        assert!(body.contains("https://app.example.org/#people"));
        assert!(!EMAIL_SUBJECT.contains("from"));
    }
}
