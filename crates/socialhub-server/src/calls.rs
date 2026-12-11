//! Voice and video calls (docs/specs/calls.md): who may call whom, the relay of sealed signals,
//! short-lived TURN credentials and content-free pushes.
//!
//! The server never sees SDP, ICE candidates, IP addresses from candidates or call keys: the
//! devices seal every signal with a key derived from the chat's MLS archive key, which the
//! server does not have. It keeps the call's opaque ids and times (30 days) and each sealed
//! signal for two minutes.
use crate::{
    api::{ApiJson, ApiQuery as Query},
    error::{ApiError, Result},
    limits::{self, ClientIp, Window},
    security::{current_device, opaque_id},
    state::{Account, AppState},
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, post, put},
    Json, Router,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use chrono::{DateTime, Duration, Utc};
use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sqlx::{PgConnection, Row};
use std::sync::LazyLock;

/// Wakes waiting long polls when a signal or call change arrives (one server process; other
/// processes notice within the poll's one-second re-check).
static WAKE: LazyLock<tokio::sync::Notify> = LazyLock::new(tokio::sync::Notify::new);

/// Relay and push settings (`SOCIALHUB_CALLS` as JSON; secrets separately).
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct CallSettings {
    /// TURN URLs handed to devices, e.g. `turn:turn.example.org:3478?transport=udp`,
    /// `turns:turn.example.org:5349?transport=tcp`. The secret is `SOCIALHUB_TURN_SECRET`.
    pub turn_urls: Vec<String>,
    /// STUN URLs (normally the same coturn host). Empty: devices use host candidates and TURN.
    pub stun_urls: Vec<String>,
    /// Lifetime of TURN credentials.
    pub credential_seconds: i64,
    /// APNs host for VoIP pushes (`api.push.apple.com`; sandbox builds use
    /// `api.sandbox.push.apple.com`, chosen per token).
    pub apns_topic: String,
    /// How group calls carry media: `mesh` (every device sends to every other device; the server
    /// only relays sealed signals). **SFU switch point** (docs/specs/calls.md "Server-routed
    /// mode"): a later `sfu` value would make `POST /calls` and `/join` hand out a media-server
    /// token next to (or instead of) the mesh fields, for group calls and, if Marco decides so,
    /// one-to-one calls too, with mesh kept as a privacy preference. The apps pick their media
    /// engine from the `transport` the server returns.
    pub group_transport: String,
}
impl Default for CallSettings {
    fn default() -> Self {
        Self {
            turn_urls: vec![],
            stun_urls: vec![],
            credential_seconds: 600,
            apns_topic: "dev.socialhub.app.voip".into(),
            group_transport: "mesh".into(),
        }
    }
}

/// Call limits (docs/specs/rate-limits.md, docs/specs/calls.md).
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct CallLimits {
    /// Calls started (`POST /calls`).
    pub account: Window,
    pub guest: Window,
    /// Calls started by guests from one client address.
    pub guest_ip: Window,
    /// Signals one sender posts in one call (offer, answer, candidates, …).
    pub signals: Window,
    /// Largest sealed signal (base64 characters).
    pub signal_bytes: usize,
    /// How long a call rings before it counts as missed.
    pub ring_seconds: i64,
    /// How long sealed signals stay on the server.
    pub signal_seconds: i64,
    /// Group calls (mesh, Marco 6 Dec 2026): most people sending video (each device then sends
    /// two video streams), and most people in the call (audio only beyond the video seats).
    pub group_video: usize,
    pub group_audio: usize,
    /// Signals one sender posts in one group call (a mesh negotiates with every other device).
    pub group_signals: Window,
    /// A group call participant whose device has not checked in for this long is out of the call.
    pub participant_seconds: i64,
}
impl Default for CallLimits {
    fn default() -> Self {
        Self {
            account: Window::new(Some(6), Some(60), Some(200)),
            guest: Window::new(Some(3), Some(20), Some(60)),
            guest_ip: Window::new(Some(20), Some(120), Some(300)),
            signals: Window::new(Some(240), None, None),
            signal_bytes: 32 * 1024,
            ring_seconds: 45,
            signal_seconds: 120,
            group_video: 3,
            group_audio: 6,
            group_signals: Window::new(Some(600), None, None),
            participant_seconds: 40,
        }
    }
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/calls", post(start))
        .route("/calls/signals", get(signals))
        .route("/calls/{call_id}", get(call_get))
        .route("/calls/{call_id}/signals", post(signal))
        .route("/calls/{call_id}/state", post(state))
        .route("/calls/{call_id}/turn", get(turn))
        .route("/calls/{call_id}/join", post(join))
        .route("/calls/{call_id}/leave", post(leave))
        .route(
            "/devices/voip-token",
            put(voip_token).delete(voip_token_delete),
        )
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Start {
    id: String,
    conversation_id: String,
    media: String,
    /// The caller's preview sealed to each of the callee's devices
    /// (docs/specs/push-notifications.md); kept on the call only while it rings.
    #[serde(default)]
    previews: Option<crate::notifications::Previews>,
    /// Group calls: the chat epoch the call keys come from, and the caller device's participant
    /// id (`account id:join id`).
    #[serde(default)]
    epoch_id: Option<String>,
    #[serde(default)]
    participant: Option<String>,
}

/// The other active members of a chat, and its kind.
async fn chat_members(c: &mut PgConnection, chat: &str, me: &str) -> Result<(String, Vec<String>)> {
    let kind: Option<String> = sqlx::query_scalar("SELECT kind FROM conversations WHERE id=$1")
        .bind(chat)
        .fetch_optional(&mut *c)
        .await?;
    let kind = kind.ok_or_else(ApiError::unavailable)?;
    let members: Vec<String> = sqlx::query_scalar(
        "SELECT account_id FROM conversation_members WHERE conversation_id=$1 AND active ORDER BY account_id",
    )
    .bind(chat)
    .fetch_all(&mut *c)
    .await?;
    if !members.iter().any(|m| m == me) {
        return Err(ApiError::unavailable());
    }
    Ok((kind, members.into_iter().filter(|m| m != me).collect()))
}
/// Whether `a` met `b` in person: their connection came from a QR or NFC code (a request with
/// a code expiry) or from "We've met in person" in a chat that started through a profile link
/// (`via = 'chat'`, confirmed by the other person), not from a remote request. Calls with
/// connections not met in person are always relayed.
pub(crate) async fn met_in_person(c: &mut PgConnection, a: &str, b: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM connections x JOIN connection_requests r ON r.id=x.request_id
          WHERE x.owner_id=$1 AND x.peer_id=$2 AND x.active
            AND (r.code_expires_at IS NOT NULL OR r.via='chat'))",
    )
    .bind(a)
    .bind(b)
    .fetch_one(c)
    .await?)
}
/// TURN REST credentials (coturn `use-auth-secret`): `username = expiry:random`,
/// `credential = base64(HMAC-SHA1(secret, username))`. No account id is in them.
pub fn turn_credentials(secret: &str, now: i64, lifetime: i64) -> (String, String) {
    let nonce = uuid::Uuid::new_v4().simple().to_string();
    let username = format!("{}:{}", now + lifetime, &nonce[..16]);
    let mut mac = Hmac::<sha1::Sha1>::new_from_slice(secret.as_bytes()).expect("any key length");
    mac.update(username.as_bytes());
    (username, STANDARD.encode(mac.finalize().into_bytes()))
}
fn ice_servers(s: &AppState) -> Value {
    let c = &s.settings.calls;
    let mut out = vec![];
    if !c.stun_urls.is_empty() {
        out.push(json!({"urls": c.stun_urls}));
    }
    if let (Some(secret), false) = (&s.settings.turn_secret, c.turn_urls.is_empty()) {
        let (username, credential) =
            turn_credentials(secret, s.now().timestamp(), c.credential_seconds);
        out.push(json!({"urls": c.turn_urls, "username": username, "credential": credential}));
    }
    json!(out)
}
fn relay_available(s: &AppState) -> bool {
    s.settings.turn_secret.is_some() && !s.settings.calls.turn_urls.is_empty()
}

/// The devices in a group call right now: joined, not left, seen recently and still members of
/// the chat (someone removed from the group drops out at once; the others close their
/// connections to them).
async fn live_participants(c: &mut PgConnection, s: &AppState, call: &str) -> Result<Vec<Value>> {
    let rows = sqlx::query(
        "SELECT p.account_id, p.participant, p.video FROM call_participants p
           JOIN calls k ON k.id=p.call_id
           JOIN conversation_members m ON m.conversation_id=k.conversation_id AND m.account_id=p.account_id AND m.active
          WHERE p.call_id=$1 AND p.left_at IS NULL AND p.seen_at > $2 ORDER BY p.joined_at",
    )
    .bind(call)
    .bind(s.now() - Duration::seconds(s.settings.limits.calls.participant_seconds))
    .fetch_all(c)
    .await?;
    Ok(rows
        .iter()
        .map(|r| {
            json!({
                "account_id": r.get::<String, _>("account_id"),
                "participant": r.get::<String, _>("participant"),
                "video": r.get::<bool, _>("video"),
            })
        })
        .collect())
}
/// The members this account met in person: a mesh connects to them directly (unless the
/// "Always relay" setting is on); everyone else in the call is reached through the relay only,
/// so nobody learns the IP address of someone they haven't met.
async fn direct_peers(c: &mut PgConnection, me: &str, others: &[String]) -> Result<Vec<String>> {
    let mut out = vec![];
    for other in others {
        if met_in_person(c, me, other).await? {
            out.push(other.clone());
        }
    }
    Ok(out)
}
/// A participant id is `account id:join id` and names the account that sends it.
fn participant_ok(participant: &str, account: &str) -> Result<()> {
    let ok = participant.len() <= 128
        && participant
            .strip_prefix(account)
            .and_then(|rest| rest.strip_prefix(':'))
            .is_some_and(|join| {
                !join.is_empty()
                    && join
                        .chars()
                        .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
            });
    if ok {
        Ok(())
    } else {
        Err(ApiError::invalid("invalid_participant"))
    }
}
/// A group call as a member sees it. `state`: `ringing` for the ring time after it started,
/// `running` afterwards while anyone is in it, `ended`.
async fn group_view(
    c: &mut PgConnection,
    s: &AppState,
    row: &sqlx::postgres::PgRow,
    me: &str,
) -> Result<Value> {
    let id: String = row.get("id");
    let chat: String = row.get("conversation_id");
    let (_, others) = chat_members(c, &chat, me).await?;
    let participants = live_participants(c, s, &id).await?;
    let direct = direct_peers(c, me, &others).await?;
    let l = &s.settings.limits.calls;
    let created: DateTime<Utc> = row.get("created_at");
    let ended: Option<DateTime<Utc>> = row.get("ended_at");
    let state = if ended.is_some() || participants.is_empty() {
        "ended"
    } else if s.now() - created <= Duration::seconds(l.ring_seconds) {
        "ringing"
    } else {
        "running"
    };
    let joined = participants.iter().any(|p| p["account_id"] == me);
    Ok(json!({
        "id": id,
        "kind": "group",
        "conversation_id": chat,
        "caller_id": row.get::<String, _>("caller_id"),
        "media": row.get::<String, _>("media"),
        "epoch_id": row.get::<Option<String>, _>("epoch_id"),
        "created_at": created,
        "answered_at": row.get::<Option<DateTime<Utc>>, _>("answered_at"),
        "ended_at": ended,
        "end_reason": row.get::<Option<String>, _>("end_reason"),
        "state": state,
        "joined": joined,
        "participants": participants,
        "direct": direct,
        "relay_required": direct.len() < others.len(),
        "video_allowed": true,
        "video_seats": l.group_video,
        "max_participants": l.group_audio,
        "transport": s.settings.calls.group_transport,
        "ring_seconds": l.ring_seconds,
    }))
}

/// One call as a participant sees it.
async fn view(
    c: &mut PgConnection,
    s: &AppState,
    row: &sqlx::postgres::PgRow,
    me: &str,
) -> Result<Value> {
    if row.get::<String, _>("kind") == "group" {
        return group_view(c, s, row, me).await;
    }
    let chat: String = row.get("conversation_id");
    let caller: String = row.get("caller_id");
    let (_, others) = chat_members(c, &chat, me).await?;
    let mut relay = false;
    for other in &others {
        if !met_in_person(c, me, other).await? {
            relay = true;
        }
    }
    let ring = s.settings.limits.calls.ring_seconds;
    let created: DateTime<Utc> = row.get("created_at");
    let deadline: Option<DateTime<Utc>> = row.get("guest_deadline");
    let ended: Option<DateTime<Utc>> = row
        .get::<Option<DateTime<Utc>>, _>("ended_at")
        .or(deadline.filter(|end| *end <= s.now()));
    let answered: Option<DateTime<Utc>> = row.get("answered_at");
    let state = if ended.is_some() {
        "ended"
    } else if answered.is_some() {
        "answered"
    } else if s.now() - created > Duration::seconds(ring) {
        "missed"
    } else {
        "ringing"
    };
    Ok(json!({
        "id": row.get::<String, _>("id"),
        "conversation_id": chat,
        "caller_id": caller,
        "media": row.get::<String, _>("media"),
        "created_at": created,
        "answered_at": answered,
        "answered_by": row.get::<Option<String>, _>("answered_by"),
        "ended_at": ended,
        "guest_deadline": deadline,
        "end_reason": row.get::<Option<String>, _>("end_reason"),
        "state": state,
        "relay_required": relay,
        // Same rules for voice, video and screen sharing (owner, 30 Nov 2026): anyone connected,
        // guest or account. Kept for clients that read it.
        "video_allowed": true,
        "ring_seconds": ring,
    }))
}

/// Count answered time, including incoming calls, and prohibit overlapping calls for guests.
async fn guest_seconds_left(c: &mut PgConnection, s: &AppState, id: &str) -> Result<Option<i64>> {
    let actor = crate::social::account(c, id, true).await?;
    if !actor.anonymous() {
        return Ok(None);
    }
    let now = s.now();
    let midnight = now
        .date_naive()
        .and_hms_opt(0, 0, 0)
        .expect("midnight")
        .and_utc();
    let (active, used): (bool, i64) = sqlx::query_as(
        "SELECT coalesce(bool_or(k.ended_at IS NULL AND (k.guest_deadline IS NULL OR k.guest_deadline > $2)),false),
          coalesce(ceil(sum(greatest(0,extract(epoch FROM
            (least(coalesce(k.ended_at,$2),coalesce(k.guest_deadline,$2),$2)
               - greatest(k.answered_at,$3)))))),0)::bigint
         FROM calls k WHERE (k.caller_id=$1 OR k.answered_by=$1) AND k.answered_at IS NOT NULL
          AND coalesce(k.ended_at,k.guest_deadline,$2)>$3",
    ).bind(id).bind(now).bind(midnight).fetch_one(c).await?;
    let remaining = i64::from(s.settings.limits.guest_daily_call_minutes) * 60 - used;
    if remaining <= 0 {
        return Err(ApiError::new(429, "guest_daily_call_limit"));
    }
    if active {
        return Err(ApiError::new(409, "call_in_progress"));
    }
    Ok(Some(remaining))
}

async fn start(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<Start>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&d.id)?;
    opaque_id(&d.conversation_id)?;
    if !matches!(d.media.as_str(), "audio" | "video") {
        return Err(ApiError::invalid("invalid_media"));
    }
    crate::notifications::check_previews(d.previews.as_ref())?;
    crate::strikes::check_not_suspended(&s, &a).await?;
    let mut c = s.pool.acquire().await?;
    let (kind, others) = chat_members(&mut c, &d.conversation_id, &a.id).await?;
    if kind == "group" {
        drop(c);
        return start_group(&s, &ip, &a, d, others).await;
    }
    if kind != "direct" || others.len() != 1 {
        return Err(ApiError::new(400, "group_calls_unavailable"));
    }
    let peer = &others[0];
    // Blocks (docs/specs/message-requests.md "Block"): the blocker can't call the person they
    // blocked; a call from the blocked person looks like one nobody answers and never rings.
    if crate::message_requests::blocked_by(&mut c, &a.id, peer).await? {
        return Err(ApiError::new(403, "blocked"));
    }
    let silent = crate::message_requests::blocked_by(&mut c, peer, &a.id).await?;
    // Calls only between people marked as met (owner, 6 Dec 2026; docs/specs/calls.md "Who can
    // call whom"): an active connection, which only a QR or NFC scan or an accepted "We've met"
    // makes. People who chat through a profile link or an accepted message request can write
    // but not call until one of them taps "We've met in person" and the other confirms.
    if !silent && !crate::social::connected(&mut c, &a.id, peer).await? {
        return Err(ApiError::new(403, "not_met"));
    }
    // Voice, video and screen sharing follow the same rule (owner, 30 Nov 2026): connected
    // people may call each other, guests and accounts alike; blocking ends the connection.
    let l = &s.settings.limits.calls;
    let window = if a.anonymous() { &l.guest } else { &l.account };
    limits::check_actor(
        &s,
        &a,
        &ip,
        "call",
        window,
        &l.guest_ip,
        "call_rate_limited",
    )
    .await?;
    let relay = !met_in_person(&mut c, &a.id, peer).await?;
    if relay && !relay_available(&s) {
        return Err(ApiError::new(503, "relay_unavailable"));
    }
    let mut tx = s.pool.begin().await?;
    guest_seconds_left(&mut tx, &s, &a.id).await?;
    // One ringing call per caller at a time.
    let ringing: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM calls WHERE caller_id=$1 AND ended_at IS NULL AND answered_at IS NULL AND created_at > $2)",
    )
    .bind(&a.id)
    .bind(s.now() - Duration::seconds(l.ring_seconds))
    .fetch_one(&mut *tx)
    .await?;
    if ringing {
        return Err(ApiError::new(409, "call_in_progress"));
    }
    let previews = d.previews.clone().unwrap_or_default();
    let inserted = sqlx::query(
        "INSERT INTO calls(id,conversation_id,caller_id,media,created_at,push_previews) VALUES($1,$2,$3,$4,$5,$6) ON CONFLICT (id) DO NOTHING",
    )
    .bind(&d.id)
    .bind(&d.conversation_id)
    .bind(&a.id)
    .bind(&d.media)
    .bind(s.now())
    .bind((!silent && !previews.is_empty()).then(|| json!(previews)))
    .execute(&mut *tx)
    .await?;
    if inserted.rows_affected() == 0 {
        return Err(ApiError::new(409, "call_exists"));
    }
    tx.commit().await?;
    WAKE.notify_waiters();
    let push = s.clone();
    let (call, chat, media, callee) = (
        d.id.clone(),
        d.conversation_id.clone(),
        d.media.clone(),
        peer.clone(),
    );
    if !silent {
        tokio::spawn(async move {
            notify_devices(&push, &callee, &call, &chat, &media, "ringing", &previews).await;
        });
    }
    Ok(Json(json!({
        "id": d.id,
        "ice_servers": ice_servers(&s),
        "relay_required": relay,
        "video_allowed": true,
        "ring_seconds": l.ring_seconds,
    })))
}

/// Seats for one more device in a group call: everyone up to `group_audio`, video only up to
/// `group_video` senders. A video call that is full for video says whether joining with audio
/// only would still fit (`video_full` with `audio_available`).
fn seat_check(participants: &[Value], me: &str, video: bool, l: &CallLimits) -> Result<()> {
    let others: Vec<&Value> = participants
        .iter()
        .filter(|p| p["account_id"] != me)
        .collect();
    if others.len() + 1 > l.group_audio {
        return Err(ApiError::new(409, "call_full").with(json!({
            "max_participants": l.group_audio,
        })));
    }
    let senders = others.iter().filter(|p| p["video"] == true).count();
    if video && senders + 1 > l.group_video {
        return Err(ApiError::new(409, "video_full").with(json!({
            "video_seats": l.group_video,
            "audio_available": true,
        })));
    }
    Ok(())
}

/// Start a group call: any member may (no "met in person" rule for groups; Marco, 6 Dec 2026).
/// One call runs per group at a time: starting while one runs answers `group_call_running` with
/// its id, and the app joins it instead. The caller is the first participant; the other members'
/// devices ring.
async fn start_group(
    s: &AppState,
    ip: &ClientIp,
    a: &Account,
    d: Start,
    others: Vec<String>,
) -> Result<Json<Value>> {
    let epoch = d
        .epoch_id
        .as_deref()
        .ok_or_else(|| ApiError::invalid("epoch_required"))?;
    opaque_id(epoch)?;
    let participant = d
        .participant
        .as_deref()
        .ok_or_else(|| ApiError::invalid("invalid_participant"))?;
    participant_ok(participant, &a.id)?;
    let l = &s.settings.limits.calls;
    let window = if a.anonymous() { &l.guest } else { &l.account };
    limits::check_actor(s, a, ip, "call", window, &l.guest_ip, "call_rate_limited").await?;
    let mut c = s.pool.acquire().await?;
    let current: Option<String> =
        sqlx::query_scalar("SELECT epoch_id FROM conversations WHERE id=$1")
            .bind(&d.conversation_id)
            .fetch_optional(&mut *c)
            .await?
            .flatten();
    if current.as_deref() != Some(epoch) {
        return Err(ApiError::new(409, "epoch_changed"));
    }
    let direct = direct_peers(&mut c, &a.id, &others).await?;
    if direct.len() < others.len() && !relay_available(s) {
        return Err(ApiError::new(503, "relay_unavailable"));
    }
    guest_seconds_left(&mut c, s, &a.id).await?;
    let mut tx = s.pool.begin().await?;
    // Serialise starts in one chat so two members can't open two calls at once.
    sqlx::query("SELECT pg_advisory_xact_lock(hashtext($1))")
        .bind(&d.conversation_id)
        .execute(&mut *tx)
        .await?;
    let running: Vec<String> = sqlx::query_scalar(
        "SELECT id FROM calls WHERE conversation_id=$1 AND kind='group' AND ended_at IS NULL ORDER BY created_at",
    )
    .bind(&d.conversation_id)
    .fetch_all(&mut *tx)
    .await?;
    for id in running {
        if !live_participants(&mut tx, s, &id).await?.is_empty() {
            return Err(ApiError::new(409, "group_call_running").with(json!({"call_id": id})));
        }
        // Nobody left in it (devices gone): it ends now.
        end_group(&mut tx, s, &id).await?;
    }
    let now = s.now();
    let previews = d.previews.clone().unwrap_or_default();
    let inserted = sqlx::query(
        "INSERT INTO calls(id,conversation_id,caller_id,media,created_at,push_previews,kind,epoch_id) VALUES($1,$2,$3,$4,$5,$6,'group',$7) ON CONFLICT (id) DO NOTHING",
    )
    .bind(&d.id)
    .bind(&d.conversation_id)
    .bind(&a.id)
    .bind(&d.media)
    .bind(now)
    .bind((!previews.is_empty()).then(|| json!(previews)))
    .bind(epoch)
    .execute(&mut *tx)
    .await?;
    if inserted.rows_affected() == 0 {
        return Err(ApiError::new(409, "call_exists"));
    }
    sqlx::query(
        "INSERT INTO call_participants(call_id,account_id,participant,video,joined_at,seen_at) VALUES($1,$2,$3,$4,$5,$5)",
    )
    .bind(&d.id)
    .bind(&a.id)
    .bind(participant)
    .bind(d.media == "video")
    .bind(now)
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    WAKE.notify_waiters();
    let mut callees = vec![];
    for other in &others {
        if !crate::message_requests::blocked_by(&mut c, other, &a.id).await? {
            callees.push(other.clone());
        }
    }
    let push = s.clone();
    let (call, chat, media) = (d.id.clone(), d.conversation_id.clone(), d.media.clone());
    tokio::spawn(async move {
        for callee in callees {
            notify_group(&push, &callee, &call, &chat, &media, "ringing", &previews).await;
        }
    });
    let row = call_row(&mut c, &d.id).await?;
    let mut out = group_view(&mut c, s, &row, &a.id).await?;
    out["ice_servers"] = ice_servers(s);
    Ok(Json(out))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Join {
    participant: String,
    media: String,
}
/// Join a running group call, or (already in it) check in and change whether this device sends
/// video. Answers the call as the member sees it, with fresh relay credentials. Every member
/// may join; the seats decide (`call_full`, `video_full`). Joining from a second device of the
/// same account moves the account's seat to it (the first device sees it is no longer listed).
async fn join(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Join>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    participant_ok(&d.participant, &a.id)?;
    if !matches!(d.media.as_str(), "audio" | "video") {
        return Err(ApiError::invalid("invalid_media"));
    }
    crate::strikes::check_not_suspended(&s, &a).await?;
    let mut c = s.pool.acquire().await?;
    let row = call_row(&mut c, &id).await?;
    if row.get::<String, _>("kind") != "group" {
        return Err(ApiError::invalid("not_a_group_call"));
    }
    let chat: String = row.get("conversation_id");
    chat_members(&mut c, &chat, &a.id).await?;
    let caller: String = row.get("caller_id");
    if caller != a.id && crate::message_requests::blocked_by(&mut c, &a.id, &caller).await? {
        return Err(ApiError::new(403, "blocked"));
    }
    let now = s.now();
    let l = &s.settings.limits.calls;
    let mut tx = s.pool.begin().await?;
    sqlx::query("SELECT id FROM calls WHERE id=$1 FOR UPDATE")
        .bind(&id)
        .execute(&mut *tx)
        .await?;
    let ended: Option<DateTime<Utc>> = sqlx::query_scalar("SELECT ended_at FROM calls WHERE id=$1")
        .bind(&id)
        .fetch_one(&mut *tx)
        .await?;
    let live = live_participants(&mut tx, &s, &id).await?;
    if ended.is_some() || live.is_empty() {
        return Err(ApiError::new(410, "call_ended"));
    }
    let mine = live.iter().find(|p| p["account_id"] == a.id.as_str());
    let video = d.media == "video";
    // Checking in with the same seat needs no new seat; anything else is checked.
    let same = mine.is_some_and(|p| {
        p["participant"] == d.participant.as_str() && (p["video"] == true || !video)
    });
    if !same {
        seat_check(&live, &a.id, video, l)?;
    }
    if mine.is_none() {
        guest_seconds_left(&mut tx, &s, &a.id).await?;
    }
    sqlx::query(
        "INSERT INTO call_participants(call_id,account_id,participant,video,joined_at,seen_at) VALUES($1,$2,$3,$4,$5,$5)
         ON CONFLICT (call_id,account_id) DO UPDATE SET
           joined_at = CASE WHEN call_participants.left_at IS NOT NULL OR call_participants.participant<>excluded.participant THEN $5 ELSE call_participants.joined_at END,
           participant=excluded.participant, video=excluded.video, seen_at=$5, left_at=NULL",
    )
    .bind(&id)
    .bind(&a.id)
    .bind(&d.participant)
    .bind(video)
    .bind(now)
    .execute(&mut *tx)
    .await?;
    // The call is answered once a second person is in it.
    if mine.is_none() && live.iter().any(|p| p["account_id"] != a.id.as_str()) {
        sqlx::query(
            "UPDATE calls SET answered_at=coalesce(answered_at,$2), push_previews=NULL WHERE id=$1",
        )
        .bind(&id)
        .bind(now)
        .execute(&mut *tx)
        .await?;
    }
    tx.commit().await?;
    if mine.is_none() || !same {
        WAKE.notify_waiters();
    }
    let row = call_row(&mut c, &id).await?;
    let mut out = group_view(&mut c, &s, &row, &a.id).await?;
    out["ice_servers"] = ice_servers(&s);
    Ok(Json(out))
}

/// Leave a group call. The last one out ends it: `{ended, seconds}` (how long it ran with at
/// least two people), so that device can write the history line.
async fn leave(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    let row = call_row(&mut c, &id).await?;
    if row.get::<String, _>("kind") != "group" {
        return Err(ApiError::invalid("not_a_group_call"));
    }
    let mut tx = s.pool.begin().await?;
    sqlx::query("SELECT id FROM calls WHERE id=$1 FOR UPDATE")
        .bind(&id)
        .execute(&mut *tx)
        .await?;
    sqlx::query("UPDATE call_participants SET left_at=$3 WHERE call_id=$1 AND account_id=$2 AND left_at IS NULL")
        .bind(&id)
        .bind(&a.id)
        .bind(s.now())
        .execute(&mut *tx)
        .await?;
    let ended: Option<DateTime<Utc>> = sqlx::query_scalar("SELECT ended_at FROM calls WHERE id=$1")
        .bind(&id)
        .fetch_one(&mut *tx)
        .await?;
    let mut last = false;
    if ended.is_none() && live_participants(&mut tx, &s, &id).await?.is_empty() {
        end_group(&mut tx, &s, &id).await?;
        last = true;
    }
    tx.commit().await?;
    WAKE.notify_waiters();
    let row = call_row(&mut c, &id).await?;
    let answered: Option<DateTime<Utc>> = row.get("answered_at");
    let seconds = match (answered, row.get::<Option<DateTime<Utc>>, _>("ended_at")) {
        (Some(from), Some(to)) => (to - from).num_seconds().max(0),
        _ => 0,
    };
    Ok(Json(json!({
        "ended": last,
        "answered": answered.is_some(),
        "seconds": seconds,
        "reason": row.get::<Option<String>, _>("end_reason"),
    })))
}

/// End a group call nobody is in any more: `completed` when two or more people were in it,
/// `missed` otherwise (the members who never joined get the missed-call push).
async fn end_group(c: &mut PgConnection, s: &AppState, id: &str) -> Result<()> {
    let row = sqlx::query(
        "UPDATE calls SET ended_at=$2, end_reason=CASE WHEN answered_at IS NULL THEN 'missed' ELSE 'completed' END, push_previews=NULL
          WHERE id=$1 AND ended_at IS NULL
          RETURNING conversation_id, caller_id, media, answered_at, (SELECT push_previews FROM calls WHERE id=$1) AS previews",
    )
    .bind(id)
    .bind(s.now())
    .fetch_optional(&mut *c)
    .await?;
    sqlx::query("UPDATE call_participants SET left_at=coalesce(left_at,$2) WHERE call_id=$1")
        .bind(id)
        .bind(s.now())
        .execute(&mut *c)
        .await?;
    let Some(row) = row else { return Ok(()) };
    if row.get::<Option<DateTime<Utc>>, _>("answered_at").is_some() {
        return Ok(());
    }
    let chat: String = row.get("conversation_id");
    let caller: String = row.get("caller_id");
    let media: String = row.get("media");
    let previews: crate::notifications::Previews = row
        .try_get::<Option<Value>, _>("previews")
        .ok()
        .flatten()
        .and_then(|v| serde_json::from_value(v).ok())
        .unwrap_or_default();
    let callees: Vec<String> = sqlx::query_scalar(
        "SELECT account_id FROM conversation_members m WHERE conversation_id=$1 AND active AND account_id<>$2
           AND NOT EXISTS (SELECT 1 FROM account_blocks b WHERE b.blocker_id=m.account_id AND b.blocked_id=$2)",
    )
    .bind(&chat)
    .bind(&caller)
    .fetch_all(&mut *c)
    .await?;
    let push = s.clone();
    let call = id.to_owned();
    tokio::spawn(async move {
        for callee in callees {
            notify_group(&push, &callee, &call, &chat, &media, "missed", &previews).await;
        }
    });
    Ok(())
}

async fn call_row(c: &mut PgConnection, id: &str) -> Result<sqlx::postgres::PgRow> {
    opaque_id(id)?;
    sqlx::query("SELECT * FROM calls WHERE id=$1")
        .bind(id)
        .fetch_optional(c)
        .await?
        .ok_or_else(ApiError::unavailable)
}
async fn call_get(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    let row = call_row(&mut c, &id).await?;
    Ok(Json(view(&mut c, &s, &row, &a.id).await?))
}
async fn turn(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    let row = call_row(&mut c, &id).await?;
    let v = view(&mut c, &s, &row, &a.id).await?;
    if v["state"] == "ended" {
        return Err(ApiError::new(410, "call_ended"));
    }
    Ok(Json(
        json!({"ice_servers": ice_servers(&s), "relay_required": v["relay_required"], "video_allowed": v["video_allowed"]}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Signal {
    envelope: String,
    /// Group calls: the one account a signal is for (a mesh's offer, answer and candidates go
    /// to one device). Without it, every member gets the signal (ringing, join, leave, media).
    #[serde(default)]
    to: Option<String>,
}
/// A sealed signal for every member of the call's chat, the sender's own account included (its
/// other devices learn "answered on another device" that way).
async fn signal(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Signal>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let l = &s.settings.limits.calls;
    if d.envelope.is_empty() || d.envelope.len() > l.signal_bytes {
        return Err(ApiError::new(413, "signal_too_large"));
    }
    // Opaque base64 only: nothing readable can be parked on the server through this route.
    if STANDARD.decode(&d.envelope).is_err() {
        return Err(ApiError::invalid("invalid_envelope"));
    }
    let mut c = s.pool.acquire().await?;
    let row = call_row(&mut c, &id).await?;
    let chat: String = row.get("conversation_id");
    let (_, others) = chat_members(&mut c, &chat, &a.id).await?;
    let ended: Option<DateTime<Utc>> = row.get("ended_at");
    if ended.is_some_and(|e| s.now() - e > Duration::seconds(60)) {
        return Err(ApiError::new(410, "call_ended"));
    }
    let group = row.get::<String, _>("kind") == "group";
    let who = format!("{}:{id}", a.id);
    limits::check(
        &s,
        &[limits::Subject {
            scope: "call-signal",
            who: &who,
            window: if group { &l.group_signals } else { &l.signals },
        }],
        "signal_rate_limited",
    )
    .await?;
    let recipients: Vec<&String> = match &d.to {
        Some(to) => {
            if !others.contains(to) {
                return Err(ApiError::invalid("not_a_member"));
            }
            vec![to]
        }
        None => others.iter().chain(std::iter::once(&a.id)).collect(),
    };
    let mut tx = s.pool.begin().await?;
    for recipient in recipients {
        if crate::message_requests::blocked_by(&mut tx, recipient, &a.id).await? {
            continue;
        }
        sqlx::query(
            "INSERT INTO call_signals(call_id,recipient_id,sender_id,envelope,created_at) VALUES($1,$2,$3,$4,$5)",
        )
        .bind(&id)
        .bind(recipient)
        .bind(&a.id)
        .bind(&d.envelope)
        .bind(s.now())
        .execute(&mut *tx)
        .await?;
    }
    tx.commit().await?;
    WAKE.notify_waiters();
    Ok(Json(json!({"ok": true})))
}

#[derive(Deserialize)]
struct Poll {
    #[serde(default)]
    after: i64,
    #[serde(default)]
    wait: u64,
}
/// Sealed signals for this account after `after`, and its calls that are still ringing or
/// running. Waits up to `wait` seconds (at most 25) for something new.
async fn signals(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<Poll>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let wait = q.wait.min(25);
    let deadline = tokio::time::Instant::now() + std::time::Duration::from_secs(wait);
    let l = &s.settings.limits.calls;
    loop {
        let notified = WAKE.notified();
        let mut c = s.pool.acquire().await?;
        let rows = sqlx::query(
            "SELECT g.seq, g.call_id, g.sender_id, g.envelope, g.created_at, k.conversation_id
               FROM call_signals g JOIN calls k ON k.id=g.call_id
              WHERE g.recipient_id=$1 AND g.seq>$2 AND g.created_at > $3 ORDER BY g.seq LIMIT 200",
        )
        .bind(&a.id)
        .bind(q.after)
        .bind(s.now() - Duration::seconds(l.signal_seconds))
        .fetch_all(&mut *c)
        .await?;
        let now = tokio::time::Instant::now();
        if !rows.is_empty() || now >= deadline {
            let cursor = rows.last().map_or(q.after, |r| r.get::<i64, _>("seq"));
            let list: Vec<Value> = rows
                .iter()
                .map(|r| {
                    json!({
                        "seq": r.get::<i64, _>("seq"),
                        "call_id": r.get::<String, _>("call_id"),
                        "conversation_id": r.get::<String, _>("conversation_id"),
                        "sender_id": r.get::<String, _>("sender_id"),
                        "envelope": r.get::<String, _>("envelope"),
                        "created_at": r.get::<DateTime<Utc>, _>("created_at"),
                    })
                })
                .collect();
            let live = sqlx::query(
                "SELECT k.* FROM calls k JOIN conversation_members m ON m.conversation_id=k.conversation_id AND m.account_id=$1 AND m.active
                  WHERE k.ended_at IS NULL AND k.created_at > $2 AND (k.guest_deadline IS NULL OR k.guest_deadline > $3)
                    AND NOT EXISTS (SELECT 1 FROM account_blocks b WHERE b.blocker_id=$1 AND b.blocked_id=k.caller_id)
                  ORDER BY k.created_at",
            )
            .bind(&a.id)
            .bind(s.now() - Duration::hours(6))
            .bind(s.now())
            .fetch_all(&mut *c)
            .await?;
            let mut calls = vec![];
            for row in &live {
                let v = view(&mut c, &s, row, &a.id).await?;
                if v["state"] != "missed" {
                    calls.push(v);
                }
            }
            return Ok(Json(
                json!({"signals": list, "cursor": cursor, "calls": calls}),
            ));
        }
        drop(c);
        let left = deadline - now;
        let _ = tokio::time::timeout(left.min(std::time::Duration::from_secs(1)), notified).await;
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct StateChange {
    state: String,
    #[serde(default)]
    reason: Option<String>,
}
async fn state(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<StateChange>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    let row = call_row(&mut c, &id).await?;
    let chat: String = row.get("conversation_id");
    let caller: String = row.get("caller_id");
    let (_, others) = chat_members(&mut c, &chat, &a.id).await?;
    if row.get::<String, _>("kind") == "group" {
        // Group calls use join and leave.
        return Err(ApiError::invalid("not_a_direct_call"));
    }
    let now = s.now();
    match d.state.as_str() {
        "answered" => {
            if a.id == caller {
                return Err(ApiError::new(403, "caller_cannot_answer"));
            }
            let mut tx = s.pool.begin().await?;
            let mut participants = [&caller, &a.id];
            participants.sort();
            let mut remaining = None;
            for participant in participants {
                if let Some(seconds) = guest_seconds_left(&mut tx, &s, participant).await? {
                    remaining = Some(remaining.map_or(seconds, |n: i64| n.min(seconds)));
                }
            }
            let deadline = remaining.map(|seconds| now + Duration::seconds(seconds));
            let done = sqlx::query(
                "UPDATE calls SET answered_at=$2, answered_by=$3, guest_deadline=$5, push_previews=NULL
                 WHERE id=$1 AND answered_at IS NULL AND ended_at IS NULL AND created_at > $4",
            )
            .bind(&id)
            .bind(now)
            .bind(&a.id)
            .bind(now - Duration::seconds(s.settings.limits.calls.ring_seconds + 15))
            .bind(deadline)
            .execute(&mut *tx)
            .await?;
            if done.rows_affected() == 0 {
                return Err(ApiError::new(409, "call_not_ringing"));
            }
            tx.commit().await?;
        }
        "ended" => {
            let reason = d.reason.as_deref().unwrap_or("completed");
            if !matches!(
                reason,
                "completed" | "declined" | "missed" | "cancelled" | "busy" | "failed"
            ) {
                return Err(ApiError::invalid("invalid_reason"));
            }
            let done = sqlx::query(
                "UPDATE calls SET ended_at=$2, end_reason=$3, push_previews=NULL WHERE id=$1 AND ended_at IS NULL",
            )
            .bind(&id)
            .bind(now)
            .bind(reason)
            .execute(&mut *c)
            .await?;
            let answered: Option<DateTime<Utc>> = row.get("answered_at");
            if done.rows_affected() == 1
                && answered.is_none()
                && a.id == caller
                && matches!(reason, "missed" | "cancelled")
            {
                let push = s.clone();
                let media: String = row.get("media");
                let previews = previews_of(&row);
                let (call, chat) = (id.clone(), chat.clone());
                let mut callees = vec![];
                for callee in others {
                    if !crate::message_requests::blocked_by(&mut c, &callee, &a.id).await? {
                        callees.push(callee);
                    }
                }
                tokio::spawn(async move {
                    for callee in callees {
                        notify_devices(&push, &callee, &call, &chat, &media, "missed", &previews)
                            .await;
                    }
                });
            }
        }
        _ => return Err(ApiError::invalid("invalid_state")),
    }
    WAKE.notify_waiters();
    let row = call_row(&mut c, &id).await?;
    Ok(Json(view(&mut c, &s, &row, &a.id).await?))
}

/// Calls that rang out without anyone ending them (the caller's device went away): mark them
/// missed and tell the callee's browsers. Old signals and call records go.
pub async fn maintain(s: &AppState) -> Result<Value> {
    let l = &s.settings.limits.calls;
    let now = s.now();
    let stale = sqlx::query(
        "UPDATE calls k SET ended_at=$1, end_reason='missed', push_previews=NULL
          FROM (SELECT id, push_previews FROM calls WHERE kind='direct' AND ended_at IS NULL AND answered_at IS NULL AND created_at < $2 FOR UPDATE) old
          WHERE k.id=old.id
          RETURNING k.id, k.conversation_id, k.caller_id, k.media, old.push_previews",
    )
    .bind(now)
    .bind(now - Duration::seconds(l.ring_seconds + 15))
    .fetch_all(&s.pool)
    .await?;
    for row in &stale {
        let chat: String = row.get("conversation_id");
        let caller: String = row.get("caller_id");
        let callees: Vec<String> = sqlx::query_scalar(
            "SELECT account_id FROM conversation_members m WHERE conversation_id=$1 AND active AND account_id<>$2
               AND NOT EXISTS (SELECT 1 FROM account_blocks b WHERE b.blocker_id=m.account_id AND b.blocked_id=$2)",
        )
        .bind(&chat)
        .bind(&caller)
        .fetch_all(&s.pool)
        .await?;
        let previews = previews_of(row);
        for callee in callees {
            notify_devices(
                s,
                &callee,
                &row.get::<String, _>("id"),
                &chat,
                &row.get::<String, _>("media"),
                "missed",
                &previews,
            )
            .await;
        }
    }
    // Group calls whose devices all went away (no check-in for `participant_seconds`) end.
    let groups: Vec<String> =
        sqlx::query_scalar("SELECT id FROM calls WHERE kind='group' AND ended_at IS NULL")
            .fetch_all(&s.pool)
            .await?;
    let mut ended_groups = 0;
    for id in groups {
        let mut c = s.pool.acquire().await?;
        if live_participants(&mut c, s, &id).await?.is_empty() {
            end_group(&mut c, s, &id).await?;
            ended_groups += 1;
        }
    }
    // Answered calls nobody hung up on (both devices gone) end after 12 hours.
    sqlx::query("UPDATE calls SET ended_at=coalesce(guest_deadline,$1), end_reason='completed' WHERE kind='direct' AND ended_at IS NULL AND (answered_at < $2 OR guest_deadline <= $1)")
        .bind(now)
        .bind(now - Duration::hours(12))
        .execute(&s.pool)
        .await?;
    let signals = sqlx::query("DELETE FROM call_signals WHERE created_at < $1")
        .bind(now - Duration::seconds(l.signal_seconds))
        .execute(&s.pool)
        .await?
        .rows_affected();
    let calls = sqlx::query("DELETE FROM calls WHERE created_at < $1")
        .bind(now - Duration::days(30))
        .execute(&s.pool)
        .await?
        .rows_affected();
    Ok(
        json!({"missed": stale.len(), "ended_group_calls": ended_groups, "expired_signals": signals, "expired_calls": calls}),
    )
}

/// A call's sealed previews (`push_previews`), kept while it rings.
fn previews_of(row: &sqlx::postgres::PgRow) -> crate::notifications::Previews {
    row.try_get::<Option<Value>, _>("push_previews")
        .ok()
        .flatten()
        .and_then(|v| serde_json::from_value(v).ok())
        .unwrap_or_default()
}
/// Pushes to an account's browsers and Apple devices: the call id, the chat id, voice or video,
/// ringing or missed, and the caller's preview sealed to that device (docs/specs/push-
/// notifications.md). The devices turn them into "Incoming call from Lena" (from the preview or
/// their own data). Nothing goes out with the `calls` switch off or the chat muted.
async fn notify_devices(
    s: &AppState,
    account: &str,
    call: &str,
    chat: &str,
    media: &str,
    state: &str,
    previews: &crate::notifications::Previews,
) {
    notify(s, account, (call, chat, media, false), state, previews).await;
}
/// The same pushes for a group call (`group: true`: "Lena is calling Climbing crew").
async fn notify_group(
    s: &AppState,
    account: &str,
    call: &str,
    chat: &str,
    media: &str,
    state: &str,
    previews: &crate::notifications::Previews,
) {
    notify(s, account, (call, chat, media, true), state, previews).await;
}
async fn notify(
    s: &AppState,
    account: &str,
    (call, chat, media, group): (&str, &str, &str, bool),
    state: &str,
    previews: &crate::notifications::Previews,
) {
    if !crate::notifications::call_wanted(s, account, chat).await {
        return;
    }
    if let Err(e) = web_pushes(s, account, (call, chat, media, group), state, previews).await {
        eprintln!("calls: web push failed: {e:#}");
    }
    crate::notifications::call_apple(
        s,
        account,
        (call, chat, media, group),
        state == "ringing",
        previews,
    )
    .await;
}
async fn web_pushes(
    s: &AppState,
    account: &str,
    (call, chat, media, group): (&str, &str, &str, bool),
    state: &str,
    previews: &crate::notifications::Previews,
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
    let mut call_body = json!({"id": call, "chat": chat, "media": media, "state": state});
    if group {
        call_body["group"] = json!(true);
    }
    let (ttl, urgency) = if state == "ringing" {
        (60, "high")
    } else {
        (86400, "normal")
    };
    for sub in subs {
        let (id, endpoint, p256dh, auth): (String, String, String, String) = (
            sub.get("id"),
            sub.get("endpoint"),
            sub.get("p256dh"),
            sub.get("auth"),
        );
        let device: Option<String> = sub.get("device_id");
        let mut inner = call_body.clone();
        if let Some(sealed) = crate::notifications::sealed_for(previews, device.as_deref()) {
            inner["sealed"] = json!(sealed);
        }
        let body = json!({"v": 1, "call": inner});
        match crate::reminders::send_with(
            s,
            &client,
            &vapid,
            (&endpoint, &p256dh, &auth),
            &body,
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
            Err(e) => eprintln!("calls: push delivery failed: {e:#}"),
        }
    }
    Ok(())
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct VoipToken {
    token: String,
    platform: String,
    environment: String,
    /// The registering device (picks its sealed call preview).
    #[serde(default)]
    device_id: Option<String>,
}
const MAX_VOIP_TOKENS: i64 = 10;
async fn voip_token(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<VoipToken>,
) -> Result<Json<Value>> {
    let a: Account = current_device(&s, &h).await?;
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
    sqlx::query("DELETE FROM voip_tokens WHERE token=$1")
        .bind(&token)
        .execute(&mut *tx)
        .await?;
    sqlx::query(
        "INSERT INTO voip_tokens(token,account_id,platform,environment,device_id) VALUES($1,$2,$3,$4,$5)",
    )
    .bind(&token)
    .bind(&a.id)
    .bind(&d.platform)
    .bind(&d.environment)
    .bind(device)
    .execute(&mut *tx)
    .await?;
    sqlx::query("DELETE FROM voip_tokens WHERE account_id=$1 AND token NOT IN (SELECT token FROM voip_tokens WHERE account_id=$1 ORDER BY created_at DESC LIMIT $2)")
        .bind(&a.id)
        .bind(MAX_VOIP_TOKENS)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"ok": true})))
}
#[derive(Deserialize)]
struct TokenQuery {
    token: String,
}
async fn voip_token_delete(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<TokenQuery>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    sqlx::query("DELETE FROM voip_tokens WHERE token=$1 AND account_id=$2")
        .bind(q.token.to_ascii_lowercase())
        .bind(&a.id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"ok": true})))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn turn_credentials_follow_the_coturn_rest_scheme() {
        let (user, credential) = turn_credentials("secret", 1000, 600);
        let (expiry, nonce) = user.split_once(':').unwrap();
        assert_eq!(expiry, "1600");
        assert_eq!(nonce.len(), 16);
        let mut mac = Hmac::<sha1::Sha1>::new_from_slice(b"secret").unwrap();
        mac.update(user.as_bytes());
        assert_eq!(credential, STANDARD.encode(mac.finalize().into_bytes()));
        // Fresh per call: two credentials never share a username.
        assert_ne!(turn_credentials("secret", 1000, 600).0, user);
    }
}
