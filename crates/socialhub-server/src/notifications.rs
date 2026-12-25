//! Content notifications (docs/specs/push-notifications.md "Content notifications"): pushes for
//! new messages, calls, likes and comments.
//!
//! The server never sees what they say. The sender's device seals a short preview to each
//! recipient device's notification key (HPKE, `socialhub_crypto::notify`) and sends the
//! previews with the request (`"previews": {device_id: sealed}`); the server passes each device
//! its own preview inside the push and keeps none of them, except the latest liker's previews of
//! a grouped like until that push goes out. A device without a preview shows a generic text.
//!
//! Nobody is pushed about their own actions, blocked pairs get nothing, and each account's
//! switches (`/settings/notifications`) and chat mutes (`/chats/{id}/mute`) apply. Every send
//! goes through the logged senders (`apns::push_each`, `reminders::send_with`), which log the
//! kind and status only.
use crate::{
    api::{ApiJson, ApiQuery as Query},
    apns,
    error::{ApiError, Result},
    security::{current_device, opaque_id},
    state::AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, put},
    Json, Router,
};
use chrono::{DateTime, Duration, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::{PgConnection, Row};
use std::collections::{BTreeMap, HashMap};

/// Sealed previews by recipient device id.
pub type Previews = BTreeMap<String, String>;
/// Most previews on one request.
pub const MAX_PREVIEWS: usize = 100;
/// Longest sealed preview (base64url characters).
pub const MAX_SEALED: usize = 1024;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/push/notification-key", put(key_put))
        .route("/push/recipient-keys", get(recipient_keys))
        .route("/settings/notifications", get(settings).put(settings_write))
        .route("/chats/{conversation_id}/mute", put(mute))
}

/// Checks the optional `previews` of a request: at most [`MAX_PREVIEWS`] device ids with a
/// base64url string of at most [`MAX_SEALED`] characters each. Nothing else is checked: only the
/// recipient device can open them.
pub fn check_previews(previews: Option<&Previews>) -> Result<()> {
    let Some(p) = previews else {
        return Ok(());
    };
    if p.len() > MAX_PREVIEWS {
        return Err(ApiError::invalid("too_many_previews"));
    }
    for (device, sealed) in p {
        opaque_id(device).map_err(|_| ApiError::invalid("invalid_previews"))?;
        if sealed.is_empty()
            || sealed.len() > MAX_SEALED
            || !sealed
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_' || b == b'=')
        {
            return Err(ApiError::invalid("invalid_previews"));
        }
    }
    Ok(())
}

/// The preview sealed to `device`, if the sender made one for it.
pub fn sealed_for<'a>(previews: &'a Previews, device: Option<&str>) -> Option<&'a str> {
    device.and_then(|d| previews.get(d)).map(String::as_str)
}

/// A device id a device sends when it registers a token, subscription or key.
pub fn device_label(device: Option<&str>) -> Result<Option<String>> {
    match device.filter(|d| !d.is_empty()) {
        Some(d) => Ok(Some(opaque_id(d)?.to_owned())),
        None => Ok(None),
    }
}

// ---- notification keys --------------------------------------------------------------------

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct KeyWrite {
    public_key: String,
    /// The calling device (the client core's device id).
    device_id: String,
}
/// Stores the calling device's public notification key (replacing an earlier one). A device id
/// that belongs to another account is refused.
async fn key_put(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<KeyWrite>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&d.device_id)?;
    if !socialhub_crypto::notify::valid_public_key(&d.public_key) {
        return Err(ApiError::invalid("invalid_public_key"));
    }
    let stored = sqlx::query(
        "INSERT INTO notification_keys(device_id,account_id,public_key) VALUES($1,$2,$3)
         ON CONFLICT (device_id) DO UPDATE SET public_key=excluded.public_key, created_at=now()
         WHERE notification_keys.account_id=excluded.account_id",
    )
    .bind(&d.device_id)
    .bind(&a.id)
    .bind(&d.public_key)
    .execute(&s.pool)
    .await?;
    if stored.rows_affected() == 0 {
        return Err(ApiError::new(409, "device_id_taken"));
    }
    // An account keeps keys for its newest 20 devices.
    sqlx::query("DELETE FROM notification_keys WHERE account_id=$1 AND device_id NOT IN (SELECT device_id FROM notification_keys WHERE account_id=$1 ORDER BY created_at DESC LIMIT 20)")
        .bind(&a.id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"ok": true})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct KeysQuery {
    #[serde(default)]
    chat: Option<String>,
    #[serde(default)]
    post: Option<String>,
    /// The calling device, left out of the answer.
    #[serde(default)]
    device: Option<String>,
}
/// The notification keys a sender seals previews to: `?chat=` every active member's devices
/// (the caller's other devices included), `?post=` the root post's author's devices. Never the
/// calling device. `{"devices": [{device_id, account_id, public_key}]}`.
async fn recipient_keys(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<KeysQuery>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let device = device_label(q.device.as_deref())?.unwrap_or_default();
    let mut c = s.pool.acquire().await?;
    let accounts: Vec<String> = match (q.chat.as_deref(), q.post.as_deref()) {
        (Some(chat), None) => {
            opaque_id(chat)?;
            crate::chat::member(&mut c, chat, &a.id, false).await?;
            sqlx::query_scalar(
                "SELECT account_id FROM conversation_members WHERE conversation_id=$1 AND active",
            )
            .bind(chat)
            .fetch_all(&mut *c)
            .await?
        }
        (None, Some(post)) => vec![root_author(&mut c, post, &a.id).await?],
        _ => return Err(ApiError::invalid("chat_or_post_required")),
    };
    let rows = sqlx::query(
        "SELECT device_id, account_id, public_key FROM notification_keys
          WHERE account_id=ANY($1) AND device_id<>$2
          ORDER BY (account_id=$3), account_id, created_at DESC LIMIT $4",
    )
    .bind(&accounts)
    .bind(&device)
    .bind(&a.id)
    .bind(MAX_PREVIEWS as i64)
    .fetch_all(&mut *c)
    .await?;
    let devices: Vec<Value> = rows
        .iter()
        .map(|r| {
            json!({
                "device_id": r.get::<String, _>("device_id"),
                "account_id": r.get::<String, _>("account_id"),
                "public_key": r.get::<String, _>("public_key"),
            })
        })
        .collect();
    Ok(Json(json!({"devices": devices})))
}
/// The author of `post`'s root post, if `reader` may open `post`; otherwise "unavailable".
async fn root_author(c: &mut PgConnection, post: &str, reader: &str) -> Result<String> {
    opaque_id(post)?;
    let p = crate::social::fetch_post(c, post)
        .await?
        .filter(crate::social::published)
        .ok_or_else(ApiError::unavailable)?;
    if !crate::social::body(c, &p, reader).await? {
        return Err(ApiError::unavailable());
    }
    if p.id == p.root_id {
        return Ok(p.author_id);
    }
    crate::social::fetch_post(c, &p.root_id)
        .await?
        .map(|r| r.author_id)
        .ok_or_else(ApiError::unavailable)
}

// ---- switches and mutes -------------------------------------------------------------------

/// Which switch of `notification_settings` an event belongs to.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Switch {
    Messages,
    Groups,
    Calls,
    Likes,
    Comments,
}
impl Switch {
    fn column(self) -> &'static str {
        match self {
            Switch::Messages => "messages",
            Switch::Groups => "groups",
            Switch::Calls => "calls",
            Switch::Likes => "likes",
            Switch::Comments => "comments",
        }
    }
}
const SWITCHES: [&str; 5] = ["messages", "groups", "calls", "likes", "comments"];

async fn settings_view(s: &AppState, account: &str) -> Result<Value> {
    let row = sqlx::query(
        "SELECT messages, groups, calls, likes, comments FROM notification_settings WHERE account_id=$1",
    )
    .bind(account)
    .fetch_optional(&s.pool)
    .await?;
    let mut out = json!({});
    for key in SWITCHES {
        out[key] = json!(row.as_ref().is_none_or(|r| r.get::<bool, _>(key)));
    }
    Ok(out)
}
async fn settings(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    Ok(Json(settings_view(&s, &a.id).await?))
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SettingsWrite {
    messages: Option<bool>,
    groups: Option<bool>,
    calls: Option<bool>,
    likes: Option<bool>,
    comments: Option<bool>,
}
/// Changes the switches that are given; the others stay. Answers all five.
async fn settings_write(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<SettingsWrite>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    sqlx::query(
        "INSERT INTO notification_settings(account_id,messages,groups,calls,likes,comments)
         VALUES($1,coalesce($2,true),coalesce($3,true),coalesce($4,true),coalesce($5,true),coalesce($6,true))
         ON CONFLICT (account_id) DO UPDATE SET
           messages=coalesce($2,notification_settings.messages), groups=coalesce($3,notification_settings.groups),
           calls=coalesce($4,notification_settings.calls), likes=coalesce($5,notification_settings.likes),
           comments=coalesce($6,notification_settings.comments), updated_at=now()",
    )
    .bind(&a.id)
    .bind(d.messages)
    .bind(d.groups)
    .bind(d.calls)
    .bind(d.likes)
    .bind(d.comments)
    .execute(&s.pool)
    .await?;
    Ok(Json(settings_view(&s, &a.id).await?))
}

/// Whether `account` wants pushes of this kind (no row: all on). A failed lookup sends nothing.
pub async fn switched_on(s: &AppState, account: &str, switch: Switch) -> bool {
    sqlx::query_scalar::<_, bool>(&format!(
        "SELECT coalesce((SELECT {} FROM notification_settings WHERE account_id=$1), true)",
        switch.column()
    ))
    .bind(account)
    .fetch_one(&s.pool)
    .await
    .unwrap_or(false)
}

/// Whether `account` muted `chat` (until a time still ahead, or always).
pub async fn muted(s: &AppState, account: &str, chat: &str) -> bool {
    sqlx::query_scalar::<_, bool>(
        "SELECT EXISTS(SELECT 1 FROM chat_mutes WHERE account_id=$1 AND conversation_id=$2 AND (until IS NULL OR until > $3))",
    )
    .bind(account)
    .bind(chat)
    .bind(s.now())
    .fetch_one(&s.pool)
    .await
    .unwrap_or(true)
}

/// The account's current mutes for the chat list: `"always"` or the end time.
pub async fn mutes(
    conn: &mut PgConnection,
    account: &str,
    now: DateTime<Utc>,
) -> Result<HashMap<String, Value>> {
    let rows: Vec<(String, Option<DateTime<Utc>>)> = sqlx::query_as(
        "SELECT conversation_id, until FROM chat_mutes WHERE account_id=$1 AND (until IS NULL OR until > $2)",
    )
    .bind(account)
    .bind(now)
    .fetch_all(&mut *conn)
    .await?;
    Ok(rows
        .into_iter()
        .map(|(chat, until)| {
            (
                chat,
                until.map_or_else(|| json!("always"), |t| json!(t.to_rfc3339())),
            )
        })
        .collect())
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct MuteWrite {
    /// An ISO 8601 time, `"always"`, or null to unmute.
    until: Option<String>,
}
/// Mutes or unmutes a chat for all the account's devices: `{"muted_until": "always"|ISO|null}`.
async fn mute(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<MuteWrite>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut c = s.pool.acquire().await?;
    crate::chat::member(&mut c, &id, &a.id, false).await?;
    let until = match d.until.as_deref() {
        None => None,
        Some("always") => Some(None),
        Some(t) => {
            let t = DateTime::parse_from_rfc3339(t)
                .map_err(|_| ApiError::invalid("invalid_until"))?
                .with_timezone(&Utc);
            (t > s.now()).then_some(Some(t))
        }
    };
    let Some(until) = until else {
        sqlx::query("DELETE FROM chat_mutes WHERE account_id=$1 AND conversation_id=$2")
            .bind(&a.id)
            .bind(&id)
            .execute(&mut *c)
            .await?;
        return Ok(Json(json!({"muted_until": null})));
    };
    sqlx::query(
        "INSERT INTO chat_mutes(account_id,conversation_id,until) VALUES($1,$2,$3)
         ON CONFLICT (account_id,conversation_id) DO UPDATE SET until=excluded.until",
    )
    .bind(&a.id)
    .bind(&id)
    .bind(until)
    .execute(&mut *c)
    .await?;
    Ok(Json(json!({
        "muted_until": until.map_or_else(|| json!("always"), |t| json!(t.to_rfc3339()))
    })))
}

async fn blocked_pair(s: &AppState, a: &str, b: &str) -> bool {
    sqlx::query_scalar::<_, bool>(
        "SELECT EXISTS(SELECT 1 FROM account_blocks WHERE (blocker_id=$1 AND blocked_id=$2) OR (blocker_id=$2 AND blocked_id=$1))",
    )
    .bind(a)
    .bind(b)
    .fetch_one(&s.pool)
    .await
    .unwrap_or(true)
}

// ---- senders ------------------------------------------------------------------------------

/// Web Push to every browser of `account`: `{"v":1, <flag>: inner}` with the browser's own
/// sealed preview added to `inner` as `sealed`.
async fn web(
    s: &AppState,
    account: &str,
    flag: &str,
    inner: &Value,
    previews: &Previews,
    (ttl, urgency): (u32, &str),
) -> anyhow::Result<()> {
    let subs = sqlx::query(
        "SELECT id, endpoint, p256dh, auth, device_id FROM push_subscriptions WHERE account_id=$1",
    )
    .bind(account)
    .fetch_all(&s.pool)
    .await?;
    if subs.is_empty() {
        return Ok(());
    }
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
        let device: Option<String> = sub.get("device_id");
        let mut body = inner.clone();
        if let Some(sealed) = sealed_for(previews, device.as_deref()) {
            body["sealed"] = json!(sealed);
        }
        let mut payload = json!({"v": 1});
        payload[flag] = body;
        match crate::reminders::send_with(
            s,
            &client,
            &vapid,
            (&endpoint, &p256dh, &auth),
            &payload,
            s.now(),
            ttl,
            urgency,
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
            Err(e) => eprintln!("notifications: web push failed: {e:#}"),
        }
    }
    Ok(())
}

/// A visible Apple alert with content: the generic text (the Notification Service Extension
/// replaces it with the opened preview, hence `mutable-content`), the routing `kind`, opaque ids
/// and the device's own sealed preview.
pub struct Alert<'a> {
    pub kind: &'a str,
    /// The generic text shown when the preview can't be opened: a `server` message key,
    /// written in each recipient's language (docs/i18n.md).
    pub body: &'a str,
    pub extra: Value,
    pub thread: Option<String>,
    pub collapse: Option<String>,
    /// `interruption-level: time-sensitive` (calls on a Mac).
    pub time_sensitive: bool,
    /// Incoming calls: Macs (no CallKit), plus every iPhone or iPad whose VoIP push didn't reach
    /// APNs (no VoIP token, or APNs refused it), listed here by the devices that did ring. `None`:
    /// every Apple device.
    pub except_rung: Option<Vec<String>>,
    pub expiration: Option<String>,
}
/// The payload of [`Alert`] for one device. The generic text is the alert's title, as on the
/// web ("New message", "Someone liked your post"); the extension replaces it when it can open the
/// sealed preview.
pub fn alert_payload(alert: &Alert<'_>, lang: &str, sealed: Option<&str>) -> Value {
    alert_payload_routed(alert, lang, sealed, None)
}
/// [`alert_payload`] for `privacy_push_sealed` (PA-10) when `route` is `Some`: the ids and the
/// thread travel only inside `route` (sealed to the device), so the payload names nothing; with
/// `Some(None)` (a device without a notification key) the push is the generic text alone.
pub fn alert_payload_routed(
    alert: &Alert<'_>,
    lang: &str,
    sealed: Option<&str>,
    route: Option<Option<String>>,
) -> Value {
    let title = crate::i18n::t(lang, alert.body, &[]);
    let mut aps = json!({"alert": {"title": title}, "sound": "default", "mutable-content": 1});
    if route.is_none() {
        if let Some(thread) = &alert.thread {
            aps["thread-id"] = json!(thread);
        }
    }
    // Keep the system actions available even when the device skips its service extension.
    if alert.kind == "message" && alert.extra["message_id"].is_string() {
        aps["category"] = json!("socialhub-message");
    }
    if alert.time_sensitive {
        aps["interruption-level"] = json!("time-sensitive");
    }
    let mut payload = json!({"aps": aps, "kind": alert.kind});
    match route {
        None => {
            if let Some(map) = alert.extra.as_object() {
                for (k, v) in map {
                    payload[k] = v.clone();
                }
            }
        }
        Some(Some(r)) => payload["r"] = json!(r),
        Some(None) => {}
    }
    if let Some(sealed) = sealed {
        payload["sealed"] = json!(sealed);
    }
    payload
}

/// The route of an [`Alert`] (its ids plus the thread), for [`crate::apns::seal_route`].
fn route_fields(alert: &Alert<'_>) -> Value {
    let mut fields = alert.extra.clone();
    if !fields.is_object() {
        fields = json!({});
    }
    if let Some(thread) = &alert.thread {
        fields["thread"] = json!(thread);
    }
    fields
}
/// Whether device `d` gets an [`Alert`]: always on a Mac; on an iPhone or iPad unless its VoIP
/// push already rang it (`rung`, by device id).
pub fn fallback_wanted(rung: Option<&[String]>, d: &apns::Device) -> bool {
    let Some(rung) = rung else { return true };
    d.platform == "macos" || !d.device_id.as_ref().is_some_and(|id| rung.contains(id))
}

async fn apple(s: &AppState, account: &str, alert: &Alert<'_>, previews: &Previews) {
    let lang = crate::i18n::account_language(s, account).await;
    let sealed_ids = s.settings.privacy_push_sealed;
    let keys = if sealed_ids {
        apns::notification_keys(s, account)
            .await
            .unwrap_or_default()
    } else {
        Default::default()
    };
    let fields = route_fields(alert);
    let result = apns::push_each(
        s,
        apns::Table::Alert,
        account,
        &apns::Push {
            kind: alert.kind,
            push_type: "alert",
            topic: apns::alert_topic(s),
            payload: &Value::Null,
            expiration: alert.expiration.as_deref(),
            // A collapse id would name the message or chat (PA-10).
            collapse: if sealed_ids {
                None
            } else {
                alert.collapse.as_deref()
            },
        },
        |d| {
            fallback_wanted(alert.except_rung.as_deref(), d).then(|| {
                let sealed = sealed_for(previews, d.device_id.as_deref());
                if !sealed_ids {
                    return alert_payload(alert, lang, sealed);
                }
                let key = d.device_id.as_deref().and_then(|id| keys.get(id));
                alert_payload_routed(alert, lang, sealed, Some(apns::seal_route(&fields, key)))
            })
        },
    )
    .await;
    if let Err(e) = result {
        eprintln!("notifications: apns failed: {e:#}");
    }
}

// ---- events -------------------------------------------------------------------------------

/// A new application message in `chat` from `sender` (called after the commit, only for sends
/// that carried `previews`): every other active member who has not blocked or been blocked by
/// the sender, has not muted the chat and has the `messages` (1:1) or `groups` switch on.
pub fn message(
    s: &AppState,
    chat: &str,
    sender: &str,
    message: &str,
    group: bool,
    previews: Previews,
) {
    let (s, chat, sender, message) = (
        s.clone(),
        chat.to_owned(),
        sender.to_owned(),
        message.to_owned(),
    );
    tokio::spawn(async move {
        let members: Vec<String> = match sqlx::query_scalar(
            "SELECT account_id FROM conversation_members WHERE conversation_id=$1 AND active AND account_id<>$2",
        )
        .bind(&chat)
        .bind(&sender)
        .fetch_all(&s.pool)
        .await
        {
            Ok(m) => m,
            Err(e) => {
                eprintln!("notifications: members failed: {e:#}");
                return;
            }
        };
        let switch = if group {
            Switch::Groups
        } else {
            Switch::Messages
        };
        let inner = json!({"chat": chat, "group": group, "message_id": message});
        let alert = Alert {
            kind: "message",
            body: if group {
                "server.pushNewGroupMessage"
            } else {
                "server.pushNewMessage"
            },
            extra: json!({"chat": chat, "group": group, "person": sender, "message_id": message}),
            thread: Some(chat.clone()),
            collapse: Some(message.clone()),
            time_sensitive: false,
            except_rung: None,
            expiration: None,
        };
        for member in members {
            if blocked_pair(&s, &sender, &member).await
                || muted(&s, &member, &chat).await
                || !switched_on(&s, &member, switch).await
            {
                continue;
            }
            if let Err(e) = web(&s, &member, "message", &inner, &previews, (86400, "high")).await {
                eprintln!("notifications: message web push failed: {e:#}");
            }
            apple(&s, &member, &alert, &previews).await;
        }
    });
}

/// A new comment `comment` under `root` (whose author is `author`) by `commenter`.
pub fn comment(
    s: &AppState,
    root: &str,
    author: &str,
    commenter: &str,
    comment: &str,
    previews: Previews,
) {
    if author == commenter {
        return;
    }
    let (s, root, author, commenter, comment) = (
        s.clone(),
        root.to_owned(),
        author.to_owned(),
        commenter.to_owned(),
        comment.to_owned(),
    );
    tokio::spawn(async move {
        if blocked_pair(&s, &author, &commenter).await
            || !switched_on(&s, &author, Switch::Comments).await
        {
            return;
        }
        let inner = json!({"post": root, "comment": comment});
        if let Err(e) = web(&s, &author, "comment", &inner, &previews, (86400, "normal")).await {
            eprintln!("notifications: comment web push failed: {e:#}");
        }
        let alert = Alert {
            kind: "comment",
            body: "server.pushNewComment",
            extra: inner,
            thread: Some(root.clone()),
            collapse: Some(comment.clone()),
            time_sensitive: false,
            except_rung: None,
            expiration: None,
        };
        apple(&s, &author, &alert, &previews).await;
    });
}

/// A new like on `post` (whose author is `author`) by `liker`: the first like pushes at once;
/// likes within the following window (`limits.like_push_window_seconds`) are counted and pushed
/// together by [`maintain`] when it ends, with the latest liker's previews.
pub fn like(s: &AppState, post: &str, author: &str, liker: &str, previews: Previews) {
    if author == liker {
        return;
    }
    let (s, post, author, liker) = (
        s.clone(),
        post.to_owned(),
        author.to_owned(),
        liker.to_owned(),
    );
    tokio::spawn(async move {
        if blocked_pair(&s, &author, &liker).await || !switched_on(&s, &author, Switch::Likes).await
        {
            return;
        }
        match like_count(&s, &post, &author, &previews).await {
            Ok(true) => like_push(&s, &post, &author, 1, &previews).await,
            Ok(false) => {}
            Err(e) => eprintln!("notifications: like state failed: {e:#}"),
        }
    });
}
/// Records a like for grouping; `true` when it should push now (no push within the window).
async fn like_count(
    s: &AppState,
    post: &str,
    author: &str,
    previews: &Previews,
) -> anyhow::Result<bool> {
    let now = s.now();
    let window = Duration::seconds(s.settings.limits.like_push_window_seconds);
    let mut tx = s.pool.begin().await?;
    sqlx::query("INSERT INTO like_pushes(post_id,author_id,last_push_at,pending) VALUES($1,$2,$3,0) ON CONFLICT (post_id) DO NOTHING")
        .bind(post)
        .bind(author)
        .bind(now - window - Duration::seconds(1))
        .execute(&mut *tx)
        .await?;
    let (last, pending): (DateTime<Utc>, i32) =
        sqlx::query_as("SELECT last_push_at, pending FROM like_pushes WHERE post_id=$1 FOR UPDATE")
            .bind(post)
            .fetch_one(&mut *tx)
            .await?;
    let now_push = pending == 0 && last + window <= now;
    if now_push {
        sqlx::query(
            "UPDATE like_pushes SET last_push_at=$2, pending=0, previews=NULL WHERE post_id=$1",
        )
        .bind(post)
        .bind(now)
        .execute(&mut *tx)
        .await?;
    } else {
        sqlx::query("UPDATE like_pushes SET pending=pending+1, previews=$2 WHERE post_id=$1")
            .bind(post)
            .bind(json!(previews))
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await?;
    Ok(now_push)
}
async fn like_push(s: &AppState, post: &str, author: &str, count: i32, previews: &Previews) {
    let inner = json!({"post": post, "count": count});
    if let Err(e) = web(s, author, "like", &inner, previews, (86400, "normal")).await {
        eprintln!("notifications: like web push failed: {e:#}");
    }
    let alert = Alert {
        kind: "like",
        body: "server.pushLike",
        extra: inner,
        thread: Some(post.to_owned()),
        collapse: Some(format!("like:{post}")),
        time_sensitive: false,
        except_rung: None,
        expiration: None,
    };
    apple(s, author, &alert, previews).await;
}

/// Worker: the grouped like pushes whose window ended, and finished like windows go.
pub async fn maintain(s: &AppState) -> Result<Value> {
    let now = s.now();
    let window = Duration::seconds(s.settings.limits.like_push_window_seconds);
    let mut tx = s.pool.begin().await?;
    let due: Vec<(String, String, i32, Option<Value>)> = sqlx::query_as(
        "SELECT post_id, author_id, pending, previews FROM like_pushes WHERE pending>0 AND last_push_at <= $1
          ORDER BY last_push_at LIMIT 500 FOR UPDATE SKIP LOCKED",
    )
    .bind(now - window)
    .fetch_all(&mut *tx)
    .await?;
    let ids: Vec<&String> = due.iter().map(|d| &d.0).collect();
    sqlx::query(
        "UPDATE like_pushes SET last_push_at=$2, pending=0, previews=NULL WHERE post_id=ANY($1)",
    )
    .bind(&ids)
    .bind(now)
    .execute(&mut *tx)
    .await?;
    sqlx::query("DELETE FROM like_pushes WHERE pending=0 AND last_push_at < $1")
        .bind(now - window)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    let mut sent = 0;
    for (post, author, count, previews) in &due {
        if !switched_on(s, author, Switch::Likes).await {
            continue;
        }
        let previews: Previews = previews
            .clone()
            .and_then(|p| serde_json::from_value(p).ok())
            .unwrap_or_default();
        like_push(s, post, author, *count, &previews).await;
        sent += 1;
    }
    Ok(json!({"grouped_likes": sent}))
}

/// Whether `callee` gets pushes about a call in `chat` (the `calls` switch and the chat's mute).
pub async fn call_wanted(s: &AppState, callee: &str, chat: &str) -> bool {
    switched_on(s, callee, Switch::Calls).await && !muted(s, callee, chat).await
}

/// The call pushes besides the browsers' (`calls.rs` sends those): ringing rings iPhones and
/// iPads through VoIP and shows a time-sensitive alert on Macs (no CallKit there); a call missed
/// or cancelled before anyone answered shows a `missed_call` alert on every Apple device.
pub async fn call_apple(
    s: &AppState,
    callee: &str,
    (call, chat, media, group): (&str, &str, &str, bool),
    ringing: bool,
    previews: &Previews,
) {
    let mut extra = json!({"call": call, "chat": chat, "media": media});
    if group {
        extra["group"] = json!(true);
    }
    if ringing {
        // The devices CallKit rings; every other Apple device gets the alert (owner, 12 Dec 2026:
        // a phone without a VoIP token showed nothing until the app was opened).
        let rung = match apns::voip_pushes(s, callee, (call, chat, media, group), previews).await {
            Ok(rung) => rung,
            Err(e) => {
                eprintln!("calls: voip push failed: {e:#}");
                vec![]
            }
        };
        let ring = s.settings.limits.calls.ring_seconds;
        let alert = Alert {
            kind: "call",
            body: "server.pushIncomingCall",
            extra,
            thread: Some(chat.to_owned()),
            collapse: Some(format!("call:{call}")),
            time_sensitive: true,
            except_rung: Some(rung),
            expiration: Some((s.now().timestamp() + ring).to_string()),
        };
        apple(s, callee, &alert, previews).await;
    } else {
        let alert = Alert {
            kind: "missed_call",
            body: "server.pushMissedCall",
            extra,
            thread: Some(chat.to_owned()),
            collapse: Some(format!("call:{call}")),
            time_sensitive: false,
            except_rung: None,
            expiration: None,
        };
        apple(s, callee, &alert, previews).await;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn previews_are_bounded() {
        let id = uuid::Uuid::new_v4().to_string();
        let ok: Previews = [(id.clone(), "abc-_".to_owned())].into();
        assert!(check_previews(Some(&ok)).is_ok());
        assert!(check_previews(None).is_ok());
        let long: Previews = [(id.clone(), "a".repeat(MAX_SEALED + 1))].into();
        assert!(check_previews(Some(&long)).is_err());
        let bad: Previews = [(id.clone(), "a b".to_owned())].into();
        assert!(check_previews(Some(&bad)).is_err());
        let not_id: Previews = [("device".to_owned(), "abc".to_owned())].into();
        assert!(check_previews(Some(&not_id)).is_err());
        let many: Previews = (0..=MAX_PREVIEWS)
            .map(|_| (uuid::Uuid::new_v4().to_string(), "a".to_owned()))
            .collect();
        assert!(check_previews(Some(&many)).is_err());
        assert_eq!(sealed_for(&ok, Some(&id)), Some("abc-_"));
        assert_eq!(sealed_for(&ok, None), None);
    }

    #[test]
    fn alerts_are_mutable_and_carry_only_the_device_preview() {
        let alert = Alert {
            kind: "message",
            body: "server.pushNewMessage",
            extra: json!({"chat": "c1", "group": false}),
            thread: Some("c1".into()),
            collapse: Some("m1".into()),
            time_sensitive: false,
            except_rung: None,
            expiration: None,
        };
        assert_eq!(
            alert_payload(&alert, "en", Some("SEALED")),
            json!({"aps":{"alert":{"title":"New message"},"sound":"default","mutable-content":1,"thread-id":"c1"},
                   "kind":"message","chat":"c1","group":false,"sealed":"SEALED"})
        );
        assert!(alert_payload(&alert, "en", None).get("sealed").is_none());
        assert_eq!(
            alert_payload(&alert, "de", None)["aps"]["alert"]["title"],
            "Neue Nachricht"
        );
        assert_eq!(
            alert_payload(&alert, "xx", None)["aps"]["alert"]["title"],
            "New message"
        );
    }

    /// Privacy stage a (PA-10): with sealed ids the payload carries no chat, thread or other id,
    /// only the sealed route; a device without a notification key gets the generic text alone.
    #[test]
    fn sealed_ids_leave_only_the_generic_text_and_ciphertext() {
        let alert = Alert {
            kind: "message",
            body: "server.pushNewMessage",
            extra: json!({"chat": "c1", "group": false, "person": "a1", "message_id": "m1"}),
            thread: Some("c1".into()),
            collapse: Some("m1".into()),
            time_sensitive: false,
            except_rung: None,
            expiration: None,
        };
        assert_eq!(
            alert_payload_routed(&alert, "en", Some("SEALED"), Some(Some("ROUTE".into()))),
            json!({"aps":{"alert":{"title":"New message"},"sound":"default","mutable-content":1,"category":"socialhub-message"},
                   "kind":"message","r":"ROUTE","sealed":"SEALED"})
        );
        assert_eq!(
            alert_payload_routed(&alert, "en", None, Some(None)),
            json!({"aps":{"alert":{"title":"New message"},"sound":"default","mutable-content":1,"category":"socialhub-message"},
                   "kind":"message"})
        );
        let fields = route_fields(&alert);
        assert_eq!(fields["thread"], "c1");
        assert_eq!(fields["person"], "a1");
        let (private, public) = socialhub_crypto::notify::keypair();
        let sealed = crate::apns::seal_route(&fields, Some(&public)).unwrap();
        assert!(!sealed.contains("c1") && !sealed.contains("a1"));
        let opened: Value = serde_json::from_slice(
            &socialhub_crypto::notify::open(private.as_ref(), &sealed).unwrap(),
        )
        .unwrap();
        assert_eq!(opened["v"], 2);
        assert_eq!(opened["message_id"], "m1");
        assert!(crate::apns::seal_route(&fields, None).is_none());
    }

    /// VoIP with sealed ids: only `"r"`, and no VoIP push at all without a notification key.
    #[test]
    fn sealed_voip_routing_hides_the_call_id() {
        let (_, public) = socialhub_crypto::notify::keypair();
        let p =
            crate::apns::voip_routing("call1", ("c1", "video", true), Some(&public), true).unwrap();
        assert_eq!(p.as_object().unwrap().keys().collect::<Vec<_>>(), ["r"]);
        assert!(crate::apns::voip_routing("call1", ("c1", "video", true), None, true).is_none());
        let legacy =
            crate::apns::voip_routing("call1", ("c1", "voice", false), None, false).unwrap();
        assert_eq!(legacy["c"], "call1");
    }
}
