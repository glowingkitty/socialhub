//! Chat reminders without content (docs/specs/chat-reminders.md).
//!
//! * **Reply reminders**: a chat where someone else wrote and this account has not written
//!   since is "waiting". After the account's delay (default 2 days, or off) the account's
//!   browsers get one push. The server uses only metadata it already holds for delivery: who
//!   sent a message in which chat and when. It never reads, and cannot read, message content.
//! * **Manual reminders** (swipe → Remind): the device stores a random id and a due time here;
//!   which chat it is for lives in the account's end-to-end encrypted `chat_reminders` record.
//!
//! Pushes carry only `{"v":1,"reply":[chat ids],"remind":[reminder ids]}`, encrypted for the
//! browser (RFC 8291). The service worker turns the ids into "Christopher is waiting for your
//! reply" from data on that device, or a generic text. Apple devices schedule local
//! notifications from the same data instead (no push to Apple devices).
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::{current, opaque_id},
    state::AppState,
    webpush,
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
use std::collections::BTreeMap;

/// The default reply reminder delay (2 days) for accounts without a choice.
pub const DEFAULT_DELAY_MINUTES: i32 = 2 * 24 * 60;
/// Allowed delays: 1 hour to 4 weeks.
const DELAY_RANGE: std::ops::RangeInclusive<i32> = 60..=4 * 7 * 24 * 60;
const MAX_SUBSCRIPTIONS: i64 = 10;
const MAX_WAKES: i64 = 500;
/// Ids per push (a push payload stays far below the 4 KB limit).
const MAX_IDS: usize = 20;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/push/key", get(push_key))
        .route(
            "/push/subscriptions/{id}",
            put(subscribe).delete(unsubscribe),
        )
        .route("/reply-reminders", get(settings).put(settings_write))
        .route(
            "/reply-reminders/holds/{conversation_id}",
            put(hold).delete(release),
        )
        .route("/reminder-wakes/{id}", put(wake).delete(wake_delete))
}

/// The VAPID key: `SOCIALHUB_VAPID_PRIVATE_KEY` when configured, else one generated on first
/// use and kept in the database.
pub async fn vapid(s: &AppState) -> Result<webpush::Vapid> {
    let configured = std::env::var("SOCIALHUB_VAPID_PRIVATE_KEY")
        .ok()
        .filter(|k| !k.trim().is_empty());
    let encoded = match configured {
        Some(key) => key,
        None => {
            let fresh = webpush::Vapid::generate().map_err(internal)?;
            sqlx::query("INSERT INTO push_server_key(id,private_key) VALUES(1,$1) ON CONFLICT (id) DO NOTHING")
                .bind(&fresh)
                .execute(&s.pool)
                .await?;
            sqlx::query_scalar("SELECT private_key FROM push_server_key WHERE id=1")
                .fetch_one(&s.pool)
                .await?
        }
    };
    webpush::Vapid::from_private(&encoded).map_err(internal)
}
fn internal(e: anyhow::Error) -> ApiError {
    eprintln!("push: {e:#}");
    ApiError::new(500, "push_unavailable")
}

async fn push_key(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    current(&s, &h).await?;
    let key = vapid(&s).await?.public_key().map_err(internal)?;
    Ok(Json(json!({"public_key": key})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Subscription {
    endpoint: String,
    p256dh: String,
    auth: String,
    /// The subscribing device (picks its sealed previews, docs/specs/push-notifications.md).
    #[serde(default)]
    device_id: Option<String>,
}
async fn subscribe(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Subscription>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    webpush::check_endpoint(&d.endpoint, s.settings.development)
        .map_err(|_| ApiError::invalid("invalid_endpoint"))?;
    webpush::check_keys(&d.p256dh, &d.auth).map_err(|_| ApiError::invalid("invalid_keys"))?;
    let device = crate::notifications::device_label(d.device_id.as_deref())?;
    let mut tx = s.pool.begin().await?;
    // A browser that subscribed again (new keys, or now for another account) replaces its row.
    sqlx::query("DELETE FROM push_subscriptions WHERE (endpoint=$1 OR id=$2)")
        .bind(&d.endpoint)
        .bind(&id)
        .execute(&mut *tx)
        .await?;
    sqlx::query(
        "INSERT INTO push_subscriptions(id,account_id,endpoint,p256dh,auth,device_id) VALUES($1,$2,$3,$4,$5,$6)",
    )
    .bind(&id)
    .bind(&a.id)
    .bind(&d.endpoint)
    .bind(&d.p256dh)
    .bind(&d.auth)
    .bind(device)
    .execute(&mut *tx)
    .await?;
    // Keep the newest few browsers per account.
    sqlx::query("DELETE FROM push_subscriptions WHERE account_id=$1 AND id NOT IN (SELECT id FROM push_subscriptions WHERE account_id=$1 ORDER BY created_at DESC, id LIMIT $2)")
        .bind(&a.id)
        .bind(MAX_SUBSCRIPTIONS)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"id": id})))
}
async fn unsubscribe(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    sqlx::query("DELETE FROM push_subscriptions WHERE id=$1 AND account_id=$2")
        .bind(&id)
        .bind(&a.id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"deleted": true})))
}

/// `{"delay_minutes": 2880}`; `null` means reply reminders are off.
pub async fn delay(conn: &mut PgConnection, account: &str) -> Result<Option<i32>> {
    let row: Option<Option<i32>> =
        sqlx::query_scalar("SELECT delay_minutes FROM reply_reminder_settings WHERE account_id=$1")
            .bind(account)
            .fetch_optional(&mut *conn)
            .await?;
    Ok(row.unwrap_or(Some(DEFAULT_DELAY_MINUTES)))
}
async fn settings(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    Ok(Json(
        json!({"delay_minutes": delay(&mut conn, &a.id).await?}),
    ))
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SettingsWrite {
    delay_minutes: Option<i32>,
}
async fn settings_write(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<SettingsWrite>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if d.delay_minutes.is_some_and(|m| !DELAY_RANGE.contains(&m)) {
        return Err(ApiError::invalid("invalid_delay"));
    }
    sqlx::query("INSERT INTO reply_reminder_settings(account_id,delay_minutes) VALUES($1,$2) ON CONFLICT (account_id) DO UPDATE SET delay_minutes=excluded.delay_minutes, updated_at=now()")
        .bind(&a.id)
        .bind(d.delay_minutes)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"delay_minutes": d.delay_minutes})))
}

/// A manual reminder was set for this chat: no reply reminder until the next reply. The
/// server learns only that reminders are paused for the chat, not when or why.
async fn hold(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let chat = crate::chat::member(&mut conn, &id, &a.id, false).await?;
    sqlx::query("INSERT INTO reply_reminder_state(account_id,conversation_id,held_sequence) VALUES($1,$2,$3) ON CONFLICT (account_id,conversation_id) DO UPDATE SET held_sequence=excluded.held_sequence")
        .bind(&a.id)
        .bind(&id)
        .bind(chat.sequence)
        .execute(&mut *conn)
        .await?;
    Ok(Json(json!({"held": true})))
}
async fn release(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    crate::chat::member(&mut conn, &id, &a.id, false).await?;
    sqlx::query("UPDATE reply_reminder_state SET held_sequence=0 WHERE account_id=$1 AND conversation_id=$2")
        .bind(&a.id)
        .bind(&id)
        .execute(&mut *conn)
        .await?;
    Ok(Json(json!({"held": false})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Wake {
    due_at: DateTime<Utc>,
}
/// A manual reminder's due time under a random id (set or moved).
async fn wake(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Wake>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    if d.due_at > s.now() + Duration::days(366) {
        return Err(ApiError::invalid("invalid_due_at"));
    }
    let mut tx = s.pool.begin().await?;
    sqlx::query("SELECT id FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    let owner: Option<String> =
        sqlx::query_scalar("SELECT account_id FROM reminder_wakes WHERE id=$1")
            .bind(&id)
            .fetch_optional(&mut *tx)
            .await?;
    match owner {
        Some(owner) if owner != a.id => return Err(ApiError::new(409, "id_taken")),
        Some(_) => {
            sqlx::query("UPDATE reminder_wakes SET due_at=$2, sent_at=NULL WHERE id=$1")
                .bind(&id)
                .bind(d.due_at)
                .execute(&mut *tx)
                .await?;
        }
        None => {
            let count: i64 =
                sqlx::query_scalar("SELECT count(*) FROM reminder_wakes WHERE account_id=$1")
                    .bind(&a.id)
                    .fetch_one(&mut *tx)
                    .await?;
            if count >= MAX_WAKES {
                return Err(ApiError::new(429, "too_many_reminders"));
            }
            sqlx::query("INSERT INTO reminder_wakes(id,account_id,due_at) VALUES($1,$2,$3)")
                .bind(&id)
                .bind(&a.id)
                .bind(d.due_at)
                .execute(&mut *tx)
                .await?;
        }
    }
    tx.commit().await?;
    Ok(Json(json!({"id": id, "due_at": d.due_at.to_rfc3339()})))
}
async fn wake_delete(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    sqlx::query("DELETE FROM reminder_wakes WHERE id=$1 AND account_id=$2")
        .bind(&id)
        .bind(&a.id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"deleted": true})))
}

/// Per chat of `account`: since when someone else's messages wait for this account's reply
/// (`None` when the account wrote last). Only chat messages count, not membership changes, and
/// nothing up to where the account deleted the chat (`chat_deletions`) or anyone cleared it
/// for everyone (`chat_clears`, the clear line included).
pub const WAITING_SQL: &str = "
SELECT m.account_id, m.conversation_id, o.own_sequence,
  (SELECT min(c.created_at) FROM chat_send_log c WHERE c.conversation_id=m.conversation_id AND c.kind='application' AND c.sender_id<>m.account_id AND (c.destination_id IS NULL OR c.destination_id=m.account_id) AND c.sequence>o.own_sequence AND c.expires_at>now()) AS waiting_since,
  (SELECT max(c.sequence) FROM chat_send_log c WHERE c.conversation_id=m.conversation_id AND c.kind='application' AND c.sender_id<>m.account_id AND (c.destination_id IS NULL OR c.destination_id=m.account_id) AND c.sequence>o.own_sequence AND c.expires_at>now()) AS last_incoming
FROM conversation_members m
CROSS JOIN LATERAL (SELECT greatest(coalesce(max(c.sequence),0),(SELECT coalesce(max(d.through_sequence),0) FROM chat_deletions d WHERE d.account_id=m.account_id AND d.conversation_id=m.conversation_id),(SELECT coalesce(max(k.clear_sequence),0) FROM chat_clears k WHERE k.conversation_id=m.conversation_id)) AS own_sequence FROM chat_send_log c WHERE c.conversation_id=m.conversation_id AND c.kind='application' AND c.sender_id=m.account_id) o
WHERE m.active";

/// `conversation id → waiting since` for one account (the `/chats` list shows it).
pub async fn waiting(
    conn: &mut PgConnection,
    account: &str,
) -> Result<BTreeMap<String, DateTime<Utc>>> {
    let rows = sqlx::query(&format!(
        "SELECT conversation_id, waiting_since FROM ({WAITING_SQL} AND m.account_id=$1) w WHERE waiting_since IS NOT NULL"
    ))
    .bind(account)
    .fetch_all(&mut *conn)
    .await?;
    Ok(rows
        .into_iter()
        .map(|r| (r.get("conversation_id"), r.get("waiting_since")))
        .collect())
}

/// What one push says. Only random ids: no names, no text, no times.
pub fn payload(reply: &[String], remind: &[String]) -> Value {
    json!({"v": 1, "reply": reply, "remind": remind})
}

/// Due reminders at `now`: sends one push per browser of each account. Returns counts.
pub async fn deliver(s: &AppState, now: DateTime<Utc>) -> Result<Value> {
    let mut tx = s.pool.begin().await?;
    let mut due: BTreeMap<String, (Vec<String>, Vec<String>)> = BTreeMap::new();
    // Manual reminders. Ones nobody could be told about (no browser) are still marked sent:
    // Apple devices already scheduled their own notification.
    let wakes: Vec<(String, String)> = sqlx::query_as(
        "UPDATE reminder_wakes SET sent_at=$1 WHERE id IN (SELECT id FROM reminder_wakes WHERE sent_at IS NULL AND due_at<=$1 ORDER BY due_at LIMIT 1000 FOR UPDATE SKIP LOCKED) RETURNING id, account_id",
    )
    .bind(now)
    .fetch_all(&mut *tx)
    .await?;
    let manual = wakes.len();
    for (id, account) in wakes {
        due.entry(account).or_default().1.push(id);
    }
    // Reply reminders, for accounts with a browser to tell.
    let replies: Vec<(String, String, i32)> = sqlx::query_as(&format!(
        "SELECT w.account_id, w.conversation_id, w.last_incoming FROM ({WAITING_SQL} AND EXISTS (SELECT 1 FROM push_subscriptions p WHERE p.account_id=m.account_id)) w
         LEFT JOIN reply_reminder_settings rs ON rs.account_id=w.account_id
         LEFT JOIN reply_reminder_state st ON st.account_id=w.account_id AND st.conversation_id=w.conversation_id
         WHERE w.waiting_since IS NOT NULL
           AND (rs.account_id IS NULL OR rs.delay_minutes IS NOT NULL)
           AND w.waiting_since + make_interval(mins => coalesce(rs.delay_minutes, {DEFAULT_DELAY_MINUTES})) <= $1
           AND coalesce(st.notified_sequence,0) <= w.own_sequence
           AND coalesce(st.held_sequence,0) <= w.own_sequence
         ORDER BY w.account_id, w.waiting_since LIMIT 2000"
    ))
    .bind(now)
    .fetch_all(&mut *tx)
    .await?;
    let reply_count = replies.len();
    for (account, conversation, last) in replies {
        sqlx::query("INSERT INTO reply_reminder_state(account_id,conversation_id,notified_sequence) VALUES($1,$2,$3) ON CONFLICT (account_id,conversation_id) DO UPDATE SET notified_sequence=excluded.notified_sequence")
            .bind(&account)
            .bind(&conversation)
            .bind(last)
            .execute(&mut *tx)
            .await?;
        due.entry(account).or_default().0.push(conversation);
    }
    let mut pushes = vec![];
    for (account, (reply, remind)) in &due {
        let subscriptions: Vec<(String, String, String, String)> = sqlx::query_as(
            "SELECT id, endpoint, p256dh, auth FROM push_subscriptions WHERE account_id=$1",
        )
        .bind(account)
        .fetch_all(&mut *tx)
        .await?;
        for chunk in 0..reply.len().max(remind.len()).div_ceil(MAX_IDS) {
            let part = |ids: &[String]| {
                ids.iter()
                    .skip(chunk * MAX_IDS)
                    .take(MAX_IDS)
                    .cloned()
                    .collect::<Vec<_>>()
            };
            let body = payload(&part(reply), &part(remind));
            for subscription in &subscriptions {
                pushes.push((subscription.clone(), body.clone()));
            }
        }
    }
    // Old sent or long-overdue manual reminders hold nothing useful.
    sqlx::query("DELETE FROM reminder_wakes WHERE (sent_at IS NOT NULL AND sent_at < $1 - interval '7 days') OR due_at < $1 - interval '30 days'")
        .bind(now)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;

    let mut sent = 0;
    let mut gone = 0;
    if !pushes.is_empty() {
        let vapid = vapid(s).await?;
        let client = crate::http::builder()
            .timeout(std::time::Duration::from_secs(10))
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(|e| internal(e.into()))?;
        for ((id, endpoint, p256dh, auth), body) in pushes {
            match send(s, &client, &vapid, &endpoint, &p256dh, &auth, &body, now).await {
                Ok(true) => {
                    sent += 1;
                    sqlx::query("UPDATE push_subscriptions SET last_sent_at=$2 WHERE id=$1")
                        .bind(&id)
                        .bind(now)
                        .execute(&s.pool)
                        .await?;
                }
                // The browser unsubscribed or the subscription expired.
                Ok(false) => {
                    gone += 1;
                    sqlx::query("DELETE FROM push_subscriptions WHERE id=$1")
                        .bind(&id)
                        .execute(&s.pool)
                        .await?;
                }
                Err(e) => eprintln!("push: delivery failed: {e:#}"),
            }
        }
    }
    Ok(
        json!({"manual": manual, "reply": reply_count, "pushes_sent": sent, "subscriptions_gone": gone}),
    )
}

#[allow(clippy::too_many_arguments)]
async fn send(
    s: &AppState,
    client: &reqwest::Client,
    vapid: &webpush::Vapid,
    endpoint: &str,
    p256dh: &str,
    auth: &str,
    body: &Value,
    now: DateTime<Utc>,
) -> anyhow::Result<bool> {
    send_with(
        s,
        client,
        vapid,
        (endpoint, p256dh, auth),
        body,
        now,
        86400,
        "normal",
    )
    .await
}
/// One push with its time to live and urgency (calls: short TTL, `high`).
#[allow(clippy::too_many_arguments)]
pub(crate) async fn send_with(
    s: &AppState,
    client: &reqwest::Client,
    vapid: &webpush::Vapid,
    (endpoint, p256dh, auth): (&str, &str, &str),
    body: &Value,
    now: DateTime<Utc>,
    ttl: u32,
    urgency: &str,
) -> anyhow::Result<bool> {
    // Every send is logged with its answer and counted on the subscription
    // (docs/specs/push-notifications.md); the kind is the payload's flag, never its content.
    let kind = body
        .as_object()
        .and_then(|o| o.keys().find(|k| *k != "v").cloned())
        .unwrap_or_else(|| "?".into());
    let service = url::Url::parse(endpoint)
        .ok()
        .and_then(|u| u.host_str().map(str::to_owned))
        .unwrap_or_default();
    let result = async {
        let url = webpush::check_endpoint(endpoint, s.settings.development)?;
        let encrypted = webpush::encrypt(p256dh, auth, &serde_json::to_vec(body)?)?;
        let authorization = vapid.authorization(&url, s.settings.web_url(), now.timestamp())?;
        let response = client
            .post(url)
            .header("TTL", ttl.to_string())
            .header("Urgency", urgency)
            .header("Content-Encoding", "aes128gcm")
            .header("Content-Type", "application/octet-stream")
            .header("Authorization", authorization)
            .body(encrypted)
            .send()
            .await?;
        anyhow::Ok(response.status().as_u16())
    }
    .await;
    let (status, error) = match &result {
        Ok(status) => (Some(*status), None),
        Err(e) => (None, Some(format!("{e:#}"))),
    };
    let gone = matches!(status, Some(404 | 410));
    let ok = matches!(status, Some(200..=299));
    eprintln!(
        "push: web kind={kind} service={service} device={} -> {}{}",
        crate::apns::short(endpoint),
        status.map(|c| c.to_string()).unwrap_or_else(|| "-".into()),
        match (&error, gone) {
            (Some(e), _) => format!(" {e}"),
            (None, true) => " (subscription gone)".into(),
            _ => String::new(),
        }
    );
    if !gone {
        let reason = error
            .clone()
            .or_else(|| (!ok).then(|| format!("push service answered {}", status.unwrap_or(0))));
        crate::apns::record(
            s,
            crate::apns::Health::Web(endpoint),
            "",
            "web",
            ok,
            reason.as_deref(),
        )
        .await;
    }
    match (result, ok, gone) {
        (Err(e), _, _) => Err(e),
        (Ok(_), true, _) => Ok(true),
        (Ok(_), _, true) => Ok(false),
        (Ok(status), _, _) => anyhow::bail!("push service answered {status}"),
    }
}
