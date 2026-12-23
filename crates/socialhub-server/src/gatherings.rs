//! Events and projects (docs/specs/events-projects.md).
//!
//! Both are typed root posts (`posts.kind`), so they reuse everything posts have: the signed
//! header, met/close-friends audience keys with one content key per item, encrypted media,
//! the public moderation pipeline (text, media, AI labels, nudity, CSAM), reports and strikes.
//! What is new here:
//!
//! - validation of the plaintext payload of PUBLIC events and projects;
//! - a third private audience for events: specifically invited connections, each with the
//!   content key sealed (HPKE) to their receiving key (`post_invites`);
//! - edits (`PUT /items/{id}`): a new signed revision; a public edit is checked again, and a
//!   blocked edit restores the previous version (a rejected attempt, strikes.rs) instead of deleting it;
//! - a plain index of public events (time, place, interests) for the list, map and filters;
//! - RSVPs with plain counts, the reader's own connections who are going, and the attendee
//!   list for the host only;
//! - in-app notices (invited, changed, cancelled, signup, accepted, declined);
//! - the address choice of public events: everyone, or only people who signed up (the signed
//!   payload then carries only a digest of the place, the exact place is stored apart and shown
//!   to the host and accepted attendees, everyone else gets a randomly offset area circle);
//! - sign-ups that need the host's approval, and a sign-up form whose answers are sealed to the
//!   host on the attendee's device.
//!
//! External events carry the link the user pasted. The server never fetches it, and neither
//! does any client (no previews, no scraping).
use crate::{
    api::{ApiJson, ApiQuery as Query},
    error::{ApiError, Result},
    limits::ClientIp,
    security::*,
    social::{self, Page, Post},
    state::AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, post, put},
    Json, Router,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use chrono::{DateTime, Duration, Utc};
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use sqlx::{PgConnection, Row};
use std::collections::{HashMap, HashSet};

pub const KINDS: [&str; 2] = ["event", "project"];
const MAX_TITLE: usize = 200;
const MAX_TEXT: usize = 4000;
const MAX_ADDRESS: usize = 300;
const MAX_URL: usize = 2000;
const MAX_INTERESTS: usize = 5;
const MAX_LINKS: usize = 5;
const MAX_INVITES: usize = 200;
/// An event lasts at most this long (festivals, camps).
const MAX_EVENT_DAYS: i64 = 31;
/// Events start at most this far ahead.
const MAX_AHEAD_DAYS: i64 = 2 * 366;
pub const RSVP: [&str; 3] = ["going", "interested", "not_going"];
/// Radius of the area circle shown instead of the address of a public event whose host shows
/// the address only to people who signed up. 500 m: a few blocks in a city, enough to plan the
/// trip, not enough to find a front door.
pub const AREA_RADIUS_M: i32 = 500;
/// The sign-up form: at most this many custom text questions, each at most this long.
const MAX_QUESTIONS: usize = 10;
const MAX_QUESTION: usize = 200;
/// The sealed answers of one sign-up (canonical JSON).
const MAX_ANSWERS_BYTES: usize = 64 * 1024;
/// Sign-up answers are deleted this long after the event ends.
pub const ANSWERS_DAYS_AFTER_END: i64 = 30;
pub const APPROVAL: [&str; 2] = ["accepted", "declined"];

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/events", get(events))
        .route("/public/events", get(public_events))
        .route("/events/similar", get(similar_events))
        .route("/public/events/similar", get(public_similar_events))
        .route("/public/projects", get(public_projects))
        .route("/projects", get(projects_feed))
        .route("/events/{id}", get(event_get))
        .route("/events/{id}/attendees", get(attendees))
        .route("/events/{id}/attendees/{account}", put(attendee_decide))
        .route("/events/{id}/rsvp", put(rsvp_put).delete(rsvp_delete))
        .route("/people/{id}/events", get(author_events))
        .route("/people/{id}/projects", get(author_projects))
        .route("/items/{id}", put(item_update))
        .route("/items/notices", get(notices))
        .route("/items/notices/seen", post(notices_seen))
}

/// One invited connection's copy of a private event's content key.
#[derive(Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Invite {
    pub recipient_id: String,
    /// `grant_wrap` of the content key to the recipient's receiving key.
    pub packet: Value,
    /// The host's signature over `invite_message`.
    pub signature: String,
}

/// What the host signs for one invite.
pub fn invite_message(post_id: &str, recipient_id: &str, packet: &Value) -> Value {
    json!({"v":1,"purpose":"item-invite","post_id":post_id,"recipient_id":recipient_id,"packet_digest":digest(packet)})
}

/// `post` for a header without `kind`, else the item kind (`event`, `project`).
pub(crate) fn header_kind(h: &Value) -> Result<&'static str> {
    match h.get("kind") {
        None => Ok("post"),
        Some(k) => KINDS
            .iter()
            .find(|x| k == **x)
            .copied()
            .ok_or_else(|| ApiError::invalid("invalid_header")),
    }
}

/// The signed header has exactly `keys`, plus on a private header the optional
/// `key_commitment` (docs/specs/report-evidence.md): HMAC-SHA256 under the post's content key,
/// 32 bytes in base64. Posts sealed before the commitment existed have none and stay valid.
pub(crate) fn header_exact(h: &Value, keys: &[&str]) -> bool {
    let Some(o) = h.as_object() else {
        return false;
    };
    let committed = o.contains_key("key_commitment");
    if committed
        && !(h["visibility"] == "private"
            && h["key_commitment"]
                .as_str()
                .and_then(|c| STANDARD.decode(c).ok())
                .is_some_and(|c| c.len() == 32))
    {
        return false;
    }
    o.len() == keys.len() + usize::from(committed) && keys.iter().all(|k| o.contains_key(*k))
}

pub(crate) fn header_keys(kind: &str) -> Vec<&'static str> {
    let mut keys = vec![
        "v",
        "post_id",
        "author_id",
        "parent_id",
        "root_id",
        "visibility",
        "epoch_id",
        "payload_digest",
        "key_digest",
    ];
    if kind != "post" {
        keys.extend(["kind", "revision"]);
    }
    keys
}

fn bad() -> ApiError {
    ApiError::invalid("invalid_item")
}

fn text_field(v: &Value, key: &str, min: usize, max: usize) -> Result<String> {
    let t = v[key].as_str().ok_or_else(bad)?;
    let n = t.trim().chars().count();
    if n < min || t.chars().count() > max {
        return Err(bad());
    }
    Ok(t.to_owned())
}

/// An `https://` link without spaces or control characters.
pub fn valid_url(v: &Value) -> bool {
    v.as_str().is_some_and(|u| {
        u.len() <= MAX_URL
            && u.starts_with("https://")
            && u.len() > "https://".len() + 2
            && !u.chars().any(|c| c.is_whitespace() || c.is_control())
    })
}

/// Mention snapshots in a public project: the limits of the core's `mentions.rs`.
const MENTION_COUNT: usize = 10;
const MENTION_ID: usize = 128;
const MENTION_NAME: usize = 120;
const MENTION_DETAIL: usize = 80;

/// A non-empty string of at most `max` characters.
fn short(v: &Value, max: usize) -> bool {
    v.as_str()
        .is_some_and(|s| !s.trim().is_empty() && s.chars().count() <= max)
}

fn only(v: &Value, allowed: &[&str]) -> bool {
    v.as_object()
        .is_some_and(|o| o.keys().all(|k| allowed.contains(&k.as_str())))
}

fn coordinate(v: &Value, key: &str, limit: i64) -> Result<Option<i64>> {
    match v.get(key) {
        None => Ok(None),
        Some(x) => x
            .as_i64()
            .filter(|x| (-limit..=limit).contains(x))
            .map(Some)
            .ok_or_else(bad),
    }
}

/// Curated interest ids: at most five, unique, known in the shared catalog and not retired
/// (`interests::valid_place_ids`, the same check as for spaces).
pub(crate) fn interests(v: &Value) -> Result<Vec<String>> {
    let Some(list) = v.get("interests") else {
        return Ok(vec![]);
    };
    let list = list.as_array().ok_or_else(bad)?;
    let mut out = vec![];
    for i in list {
        let id = i.as_str().ok_or_else(bad)?;
        if id.is_empty()
            || id.len() > 40
            || !id
                .chars()
                .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-' || c == '_')
            || out.contains(&id.to_owned())
        {
            return Err(ApiError::invalid("invalid_interest"));
        }
        out.push(id.to_owned());
    }
    if out.len() > MAX_INTERESTS {
        return Err(ApiError::invalid("invalid_interest"));
    }
    crate::interests::valid_place_ids(&out)?;
    Ok(out)
}

/// The parsed time and place of an event payload.
pub struct When {
    pub starts_at: DateTime<Utc>,
    pub ends_at: DateTime<Utc>,
    pub online: bool,
    pub lat_e6: Option<i64>,
    pub lon_e6: Option<i64>,
}

/// An exact place: an address (3 to 300 characters), an optional label and an optional map
/// point (both coordinates or none). `extra` keys are allowed besides (`visibility`, `nonce`).
fn check_place(p: &Value, extra: &[&str]) -> Result<(bool, Option<i64>, Option<i64>)> {
    let mut keys = vec!["address", "label", "lat_e6", "lon_e6", "space_id", "osm_id"];
    keys.extend_from_slice(extra);
    if !only(p, &keys)
        || p.get("label")
            .is_some_and(|l| l.as_str().is_none_or(|l| l.chars().count() > 120))
    {
        return Err(ApiError::invalid("invalid_event_place"));
    }
    if p.get("space_id")
        .is_some_and(|id| id.as_str().is_none_or(|id| opaque_id(id).is_err()))
        || p.get("osm_id").is_some_and(|id| {
            id.as_str().is_none_or(|id| {
                let Some((kind, number)) = id.split_once('/') else {
                    return true;
                };
                !matches!(kind, "node" | "way" | "relation")
                    || number.starts_with('0')
                    || number.parse::<u64>().is_err()
                    || !number.bytes().all(|b| b.is_ascii_digit())
            })
        })
    {
        return Err(ApiError::invalid("invalid_event_place"));
    }
    text_field(p, "address", 3, MAX_ADDRESS).map_err(|_| ApiError::invalid("address_required"))?;
    let lat = coordinate(p, "lat_e6", 90_000_000)?;
    let lon = coordinate(p, "lon_e6", 180_000_000)?;
    if lat.is_some() != lon.is_some() {
        return Err(ApiError::invalid("invalid_event_place"));
    }
    Ok((false, lat, lon))
}

/// The sign-up rules of an event payload: `{approval?: bool, questions?: [{id, text,
/// required}]}`. Returns (approval needed, a required question exists).
pub fn signup_rules(payload: &Value) -> Result<(bool, bool)> {
    let Some(s) = payload.get("signup") else {
        return Ok((false, false));
    };
    let invalid = || ApiError::invalid("invalid_signup");
    if !only(s, &["approval", "questions"]) || s.get("approval").is_some_and(|a| !a.is_boolean()) {
        return Err(invalid());
    }
    let none = vec![];
    let questions = match s.get("questions") {
        None => &none,
        Some(q) => q.as_array().ok_or_else(invalid)?,
    };
    if questions.len() > MAX_QUESTIONS {
        return Err(invalid());
    }
    let mut ids = HashSet::new();
    let mut required = false;
    for q in questions {
        let id = q["id"].as_str().unwrap_or("");
        if !exact(q, &["id", "text", "required"])
            || id.is_empty()
            || id.len() > 16
            || !id.chars().all(|c| c.is_ascii_alphanumeric())
            || !ids.insert(id)
            || !q["required"].is_boolean()
        {
            return Err(invalid());
        }
        text_field(q, "text", 1, MAX_QUESTION).map_err(|_| invalid())?;
        required |= q["required"] == true;
    }
    Ok((s["approval"] == true, required))
}

/// What the server keeps about an event besides its payload (`event_settings`).
#[derive(Clone, Default)]
pub struct Settings {
    pub approval: bool,
    pub answers_required: bool,
    /// A public event's exact place when only attendees see it.
    pub place: Option<Value>,
}

/// The sign-up policy a client declares for a PRIVATE event (the server cannot read its
/// payload): whether sign-ups need approval and whether answers are required.
#[derive(Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct SignupPolicy {
    #[serde(default)]
    pub approval: bool,
    #[serde(default)]
    pub answers_required: bool,
}

/// The settings of a new revision. Public events: derived from the payload, and the exact
/// place (`hidden_place`) must match the digest the signed payload carries. Private events:
/// the declared policy; their place stays inside the ciphertext.
pub(crate) fn settings_of(
    kind: &str,
    public: bool,
    payload: &Value,
    hidden_place: Option<&Value>,
    signup: Option<&SignupPolicy>,
) -> Result<Settings> {
    if kind != "event" {
        if hidden_place.is_some() || signup.is_some() {
            return Err(ApiError::invalid("invalid_request"));
        }
        return Ok(Settings::default());
    }
    if !public {
        if hidden_place.is_some() {
            return Err(ApiError::invalid("invalid_hidden_place"));
        }
        let s = signup.cloned().unwrap_or(SignupPolicy {
            approval: false,
            answers_required: false,
        });
        return Ok(Settings {
            approval: s.approval,
            answers_required: s.answers_required,
            place: None,
        });
    }
    if signup.is_some() {
        return Err(ApiError::invalid("invalid_request"));
    }
    let (approval, answers_required) = signup_rules(payload)?;
    let wanted = (payload["place"]["visibility"] == "attendees")
        .then(|| payload["place"]["digest"].as_str())
        .flatten();
    let place = match (wanted, hidden_place) {
        (None, None) => None,
        (Some(d), Some(h)) => {
            check_place(h, &["nonce"])?;
            if h["nonce"]
                .as_str()
                .is_none_or(|n| n.len() < 16 || n.len() > 64)
                || digest(h) != d
            {
                return Err(ApiError::invalid("invalid_hidden_place"));
            }
            // Even an address kept for attendees belongs to an existing space.
            if h.get("space_id").and_then(Value::as_str).is_none() {
                return Err(ApiError::invalid("space_required"));
            }
            Some(h.clone())
        }
        _ => return Err(ApiError::invalid("invalid_hidden_place")),
    };
    Ok(Settings {
        approval,
        answers_required,
        place,
    })
}

/// A point offset at random from `(lat, lon)`, uniformly within `radius` metres: the centre of
/// the area circle, which then always contains the real point.
pub fn area_centre(lat: i64, lon: i64, radius: f64) -> (i64, i64) {
    use rand::Rng;
    let mut rng = rand::thread_rng();
    let r = radius * rng.gen::<f64>().sqrt();
    let theta = rng.gen::<f64>() * std::f64::consts::TAU;
    let dlat = r * theta.cos() / 111_320.0;
    let cos = (lat as f64 / 1e6).to_radians().cos().max(0.01);
    let dlon = r * theta.sin() / (111_320.0 * cos);
    let lat = (lat + (dlat * 1e6).round() as i64).clamp(-90_000_000, 90_000_000);
    let mut lon = lon + (dlon * 1e6).round() as i64;
    if lon > 180_000_000 {
        lon -= 360_000_000;
    } else if lon < -180_000_000 {
        lon += 360_000_000;
    }
    (lat, lon)
}

/// Store an event's settings after a create or edit. The area circle's offset is drawn once
/// and kept while the point stays the same, so asking again never reveals more; a new point
/// gets a new offset. The public index then holds the circle's centre, not the real point.
pub(crate) async fn store_settings(tx: &mut PgConnection, p: &Post, s: &Settings) -> Result<()> {
    if p.kind != "event" {
        return Ok(());
    }
    let old: Option<(Option<Value>, Option<i32>, Option<i32>)> = sqlx::query_as(
        "SELECT place::jsonb,area_lat_e6,area_lon_e6 FROM event_settings WHERE post_id=$1",
    )
    .bind(&p.id)
    .fetch_optional(&mut *tx)
    .await?;
    if !s.approval && !s.answers_required && s.place.is_none() {
        sqlx::query("DELETE FROM event_settings WHERE post_id=$1")
            .bind(&p.id)
            .execute(&mut *tx)
            .await?;
        return Ok(());
    }
    let point = s
        .place
        .as_ref()
        .and_then(|h| Some((h["lat_e6"].as_i64()?, h["lon_e6"].as_i64()?)));
    let area = point.map(|(lat, lon)| match &old {
        Some((Some(was), Some(a), Some(b)))
            if was["lat_e6"].as_i64() == Some(lat) && was["lon_e6"].as_i64() == Some(lon) =>
        {
            (*a as i64, *b as i64)
        }
        _ => area_centre(lat, lon, AREA_RADIUS_M as f64),
    });
    sqlx::query("INSERT INTO event_settings(post_id,approval,answers_required,place,area_lat_e6,area_lon_e6,area_radius_m)VALUES($1,$2,$3,$4,$5,$6,$7) ON CONFLICT(post_id) DO UPDATE SET approval=excluded.approval,answers_required=excluded.answers_required,place=excluded.place,area_lat_e6=excluded.area_lat_e6,area_lon_e6=excluded.area_lon_e6,area_radius_m=excluded.area_radius_m")
        .bind(&p.id)
        .bind(s.approval)
        .bind(s.answers_required)
        .bind(s.place.as_ref())
        .bind(area.map(|a| a.0 as i32))
        .bind(area.map(|a| a.1 as i32))
        .bind(area.map(|_| AREA_RADIUS_M))
        .execute(&mut *tx)
        .await?;
    if let Some((lat, lon)) = area {
        sqlx::query("UPDATE event_index SET lat_e6=$2,lon_e6=$3 WHERE post_id=$1")
            .bind(&p.id)
            .bind(lat as i32)
            .bind(lon as i32)
            .execute(&mut *tx)
            .await?;
    }
    Ok(())
}

/// The stored settings row, as kept in `posts.previous` while an edit is checked.
async fn settings_snapshot(c: &mut PgConnection, id: &str) -> Result<Value> {
    let row: Option<Value> =
        sqlx::query_scalar("SELECT row_to_json(s)::jsonb FROM event_settings s WHERE post_id=$1")
            .bind(id)
            .fetch_optional(&mut *c)
            .await?;
    Ok(row.unwrap_or(Value::Null))
}

/// Put back the settings of a restored revision exactly (the same circle).
async fn restore_settings(tx: &mut PgConnection, id: &str, snap: &Value) -> Result<()> {
    sqlx::query("DELETE FROM event_settings WHERE post_id=$1")
        .bind(id)
        .execute(&mut *tx)
        .await?;
    if snap.is_object() {
        sqlx::query("INSERT INTO event_settings SELECT * FROM jsonb_populate_record(NULL::event_settings,$1::jsonb)")
            .bind(snap)
            .execute(&mut *tx)
            .await?;
        if let (Some(lat), Some(lon)) = (snap["area_lat_e6"].as_i64(), snap["area_lon_e6"].as_i64())
        {
            sqlx::query("UPDATE event_index SET lat_e6=$2,lon_e6=$3 WHERE post_id=$1")
                .bind(id)
                .bind(lat as i32)
                .bind(lon as i32)
                .execute(&mut *tx)
                .await?;
        }
    }
    Ok(())
}

/// (approval needed, answers required) of an event.
async fn signup_policy(c: &mut PgConnection, id: &str) -> Result<(bool, bool)> {
    let row: Option<(bool, bool)> =
        sqlx::query_as("SELECT approval,answers_required FROM event_settings WHERE post_id=$1")
            .bind(id)
            .fetch_optional(&mut *c)
            .await?;
    Ok(row.unwrap_or((false, false)))
}

/// Whether `reader` may see the exact place: the host, and people who signed up ("going")
/// without needing approval or whose sign-up the host accepted.
pub(crate) async fn sees_place(c: &mut PgConnection, p: &Post, reader: &str) -> Result<bool> {
    if p.author_id == reader {
        return Ok(true);
    }
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM event_rsvps WHERE post_id=$1 AND account_id=$2 AND status='going' AND approval IN('none','accepted'))",
    )
    .bind(&p.id)
    .bind(reader)
    .fetch_one(c)
    .await?)
}

/// The area circles of public events (`{lat_e6, lon_e6, radius_m}` by id).
pub(crate) async fn areas(c: &mut PgConnection, ids: &[String]) -> Result<HashMap<String, Value>> {
    let rows: Vec<(String, i32, i32, i32)> = sqlx::query_as("SELECT post_id,area_lat_e6,area_lon_e6,area_radius_m FROM event_settings WHERE post_id=ANY($1) AND area_lat_e6 IS NOT NULL")
        .bind(ids)
        .fetch_all(&mut *c)
        .await?;
    Ok(rows
        .into_iter()
        .map(|(id, lat, lon, r)| (id, json!({"lat_e6":lat,"lon_e6":lon,"radius_m":r})))
        .collect())
}

/// approval, answers required, exact place, area centre and radius
type SettingsRow = (
    bool,
    bool,
    Option<Value>,
    Option<i32>,
    Option<i32>,
    Option<i32>,
);

/// An event view as `projection` builds it: everyone gets the area circle and the sign-up
/// policy; the exact place only goes to the host and accepted attendees (`place`, checked by
/// the client against the digest in the signed payload).
pub(crate) async fn extend_view(
    c: &mut PgConnection,
    p: &Post,
    reader: &str,
    view: &mut Value,
) -> Result<()> {
    if p.kind != "event" {
        return Ok(());
    }
    let linked: Option<(String, Value)> =
        sqlx::query_as("SELECT space_id,space_photo_list(space_id,1) FROM event_index WHERE post_id=$1 AND space_id IS NOT NULL")
            .bind(&p.id)
            .fetch_optional(&mut *c)
            .await?;
    if let Some((space_id, photos)) = linked {
        view["space_id"] = json!(space_id);
        view["space_photos"] = photos;
    }
    let row: Option<SettingsRow> = sqlx::query_as(
        "SELECT approval,answers_required,place::jsonb,area_lat_e6,area_lon_e6,area_radius_m FROM event_settings WHERE post_id=$1",
    )
    .bind(&p.id)
    .fetch_optional(&mut *c)
    .await?;
    let Some((approval, required, place, lat, lon, radius)) = row else {
        return Ok(());
    };
    view["signup_policy"] = json!({"approval":approval,"answers_required":required});
    if let (Some(lat), Some(lon), Some(r)) = (lat, lon, radius) {
        view["area"] = json!({"lat_e6":lat,"lon_e6":lon,"radius_m":r});
    }
    if place.is_some() && sees_place(c, p, reader).await? {
        view["place"] = place.unwrap_or(Value::Null);
    }
    Ok(())
}

/// The payload with a hidden exact place merged back in, for the text check (Jev sees the
/// real address, also when only attendees will see it).
pub async fn with_place(c: &mut PgConnection, id: &str, payload: &Value) -> Result<Value> {
    let place: Option<Value> = sqlx::query_scalar(
        "SELECT place::jsonb FROM event_settings WHERE post_id=$1 AND place IS NOT NULL",
    )
    .bind(id)
    .fetch_optional(&mut *c)
    .await?;
    let mut out = payload.clone();
    if let Some(place) = place {
        out["place"] = place;
    }
    Ok(out)
}

/// The plan's planning horizon (owner decision, 14 Dec 2026: Plus 3 months, Pro and Max 12):
/// a public event may not start later than that. 402 `plan_horizon` names the days allowed.
/// Private events are encrypted, so their apps enforce it.
pub fn within_horizon(s: &AppState, plan: crate::limits::Plan, payload: &Value) -> Result<()> {
    let q = &s.settings.limits.quotas;
    let Some(days) = q.plan(plan).event_days.filter(|_| q.enabled) else {
        return Ok(());
    };
    let starts = payload["starts_at"]
        .as_str()
        .and_then(|t| DateTime::parse_from_rfc3339(t).ok())
        .map(|t| t.with_timezone(&Utc));
    if starts.is_some_and(|t| t > s.now() + Duration::days(days as i64)) {
        return Err(ApiError::new(402, "plan_horizon").with(json!({"days": days})));
    }
    Ok(())
}

/// Check an event's time and place (`now` for "not over yet").
/// `now: None` skips the "not over, not too far ahead" rule (re-indexing a stored revision).
pub fn event_when(payload: &Value, now: Option<DateTime<Utc>>) -> Result<When> {
    let time = |k: &str| {
        payload[k]
            .as_str()
            .and_then(|t| DateTime::parse_from_rfc3339(t).ok())
            .map(|t| t.with_timezone(&Utc))
            .ok_or_else(|| ApiError::invalid("invalid_event_time"))
    };
    let (starts_at, ends_at) = (time("starts_at")?, time("ends_at")?);
    let tz = payload["timezone"].as_str().unwrap_or("");
    if ends_at <= starts_at
        || ends_at - starts_at > Duration::days(MAX_EVENT_DAYS)
        || now.is_some_and(|now| ends_at <= now || starts_at > now + Duration::days(MAX_AHEAD_DAYS))
        || tz.is_empty()
        || tz.len() > 64
        || !tz
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || "_/+-".contains(c))
    {
        return Err(ApiError::invalid("invalid_event_time"));
    }
    // A physical address is the default and required; online events need a link instead.
    let (place, online) = (payload.get("place"), payload.get("online"));
    let (online, lat_e6, lon_e6) = match (place, online) {
        (Some(p), None) if p["visibility"] == "attendees" => {
            // Only people who signed up see the address: the payload carries its digest.
            if !exact(p, &["visibility", "digest"])
                || p["digest"]
                    .as_str()
                    .is_none_or(|d| d.is_empty() || d.len() > 128)
            {
                return Err(ApiError::invalid("invalid_event_place"));
            }
            (false, None, None)
        }
        (Some(p), None) => {
            if p.get("visibility").is_some_and(|v| v != "everyone") {
                return Err(ApiError::invalid("invalid_event_place"));
            }
            check_place(p, &["visibility"])?
        }
        (None, Some(o)) => {
            if !exact(o, &["url"]) || !valid_url(&o["url"]) {
                return Err(ApiError::invalid("online_link_required"));
            }
            (true, None, None)
        }
        (None, None) => return Err(ApiError::invalid("address_required")),
        _ => return Err(ApiError::invalid("invalid_event_place")),
    };
    Ok(When {
        starts_at,
        ends_at,
        online,
        lat_e6,
        lon_e6,
    })
}

/// Tags for events and projects. Custom tags share the profile tag format.
fn content_tags(payload: &Value) -> Result<Vec<String>> {
    let Some(value) = payload.get("interests") else {
        return Ok(Vec::new());
    };
    let invalid = || ApiError::invalid("invalid_interest");
    let values = value
        .as_array()
        .filter(|tags| tags.len() <= MAX_INTERESTS)
        .ok_or_else(invalid)?;
    let mut keys = HashSet::new();
    let mut ids = Vec::new();
    let mut tags = Vec::new();
    for value in values {
        let tag = value.as_str().ok_or_else(invalid)?;
        let key = if let Some(raw) = tag.strip_prefix("custom:") {
            if crate::interests::normalize_tag(raw).as_deref() != Some(raw) {
                return Err(invalid());
            }
            format!("custom:{}", crate::interests::fold(raw))
        } else {
            ids.push(tag.to_owned());
            tag.to_owned()
        };
        if !keys.insert(key) {
            return Err(invalid());
        }
        tags.push(tag.to_owned());
    }
    crate::interests::valid_place_ids(&ids)?;
    Ok(tags)
}

/// The plaintext body of a PUBLIC event or project, as the client writes it.
pub(crate) fn valid_public(kind: &str, payload: &Value, refs: &[String]) -> Result<()> {
    valid_public_at(kind, payload, refs, Some(Utc::now()))
}

pub(crate) fn valid_public_at(
    kind: &str,
    payload: &Value,
    refs: &[String],
    now: Option<DateTime<Utc>>,
) -> Result<()> {
    // Events: one cover photo or video. Projects: up to ten photos and videos, mixed.
    let media_ok = |max: usize| {
        payload
            .get("media")
            .is_none_or(|m| crate::moderation_flow::valid_public_media_with(m, refs, max, max > 1))
            && (payload.get("media").is_some() || refs.is_empty())
    };
    text_field(payload, "title", 1, MAX_TITLE)?;
    text_field(payload, "text", 0, MAX_TEXT)?;
    content_tags(payload)?;
    match kind {
        "event" => {
            if !only(
                payload,
                &[
                    "title",
                    "text",
                    "starts_at",
                    "ends_at",
                    "timezone",
                    "place",
                    "online",
                    "external",
                    "media",
                    "interests",
                    "signup",
                    "parent_event_id",
                    "ticket_required",
                ],
            ) || !media_ok(1)
                || payload
                    .get("ticket_required")
                    .is_some_and(|t| !t.is_boolean())
            {
                return Err(bad());
            }
            if let Some(x) = payload.get("external") {
                if !exact(x, &["url"]) || !valid_url(&x["url"]) {
                    return Err(ApiError::invalid("invalid_external_link"));
                }
            }
            if let Some(parent) = payload.get("parent_event_id") {
                if parent
                    .as_str()
                    .and_then(|id| uuid::Uuid::parse_str(id).ok())
                    .is_none()
                {
                    return Err(ApiError::invalid("invalid_parent_event"));
                }
            }
            event_when(payload, now)?;
            signup_rules(payload)?;
        }
        "project" => {
            if !only(
                payload,
                &[
                    "title",
                    "text",
                    "media",
                    "links",
                    "interests",
                    "starts_at",
                    "location",
                    "space",
                    "event",
                    "mentions",
                ],
            ) || !media_ok(10)
                || (payload.get("space").is_some() && payload.get("event").is_some())
            {
                return Err(bad());
            }
            // The linked space and "@" mentions of a public project: public by the author's
            // choice (PA-34). Same shape as the core's `validate_item`.
            for space in ["space", "event"].iter().filter_map(|k| payload.get(*k)) {
                if !only(space, &["id", "name"])
                    || !short(&space["id"], MENTION_ID)
                    || space.get("name").is_some_and(|n| !short(n, MENTION_NAME))
                {
                    return Err(bad());
                }
            }
            if let Some(list) = payload.get("mentions") {
                let list = list.as_array().ok_or_else(bad)?;
                if list.len() > MENTION_COUNT
                    || list.iter().any(|m| {
                        !only(m, &["kind", "id", "name", "area", "starts_at"])
                            || !["space", "event", "project"]
                                .contains(&m["kind"].as_str().unwrap_or(""))
                            || !short(&m["id"], MENTION_ID)
                            || !short(&m["name"], MENTION_NAME)
                            || m.get("area").is_some_and(|a| !short(a, MENTION_DETAIL))
                            || m.get("starts_at").is_some_and(|t| !short(t, 64))
                    })
                {
                    return Err(bad());
                }
            }
            if let Some(start) = payload.get("starts_at") {
                if start
                    .as_str()
                    // A day ("2026-12-27") or a day with its time: a time only if added.
                    .filter(|value| {
                        DateTime::parse_from_rfc3339(value).is_ok()
                            || chrono::NaiveDate::parse_from_str(value, "%Y-%m-%d")
                                .is_ok_and(|_| value.len() == 10)
                    })
                    .is_none()
                {
                    return Err(ApiError::invalid("invalid_event_time"));
                }
            }
            if payload.get("location").is_some() {
                text_field(payload, "location", 1, 300)?;
            }
            if let Some(links) = payload.get("links") {
                let links = links.as_array().ok_or_else(bad)?;
                if links.len() > MAX_LINKS
                    || links.iter().any(|l| {
                        !only(l, &["url", "label"])
                            || !valid_url(&l["url"])
                            || l.get("label")
                                .is_some_and(|x| x.as_str().is_none_or(|x| x.chars().count() > 80))
                    })
                {
                    return Err(ApiError::invalid("invalid_link"));
                }
            }
        }
        _ => return Err(bad()),
    }
    Ok(())
}

/// Everything a person wrote into a public item, for the text check: title, description,
/// address (an address only attendees see is merged in first, `with_place`), sign-up
/// questions and links (an external link is checked as text; it is never opened).
pub fn moderation_text(payload: &Value) -> String {
    let mut parts: Vec<&str> = vec![];
    for k in ["title", "text", "location"] {
        if let Some(t) = payload[k].as_str() {
            parts.push(t);
        }
    }
    for t in [
        &payload["place"]["address"],
        &payload["place"]["label"],
        &payload["online"]["url"],
        &payload["external"]["url"],
    ] {
        if let Some(t) = t.as_str() {
            parts.push(t);
        }
    }
    for q in payload["signup"]["questions"]
        .as_array()
        .into_iter()
        .flatten()
    {
        if let Some(t) = q["text"].as_str() {
            parts.push(t);
        }
    }
    for question in payload["poll"]["questions"]
        .as_array()
        .into_iter()
        .flatten()
    {
        if let Some(prompt) = question["prompt"].as_str() {
            parts.push(prompt);
        }
        parts.extend(
            question["options"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(Value::as_str),
        );
    }
    for l in payload["links"].as_array().into_iter().flatten() {
        for k in ["label", "url"] {
            if let Some(t) = l[k].as_str() {
                parts.push(t);
            }
        }
    }
    parts.join("\n")
}

pub(crate) async fn invited(c: &mut PgConnection, post: &str, reader: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM post_invites WHERE post_id=$1 AND recipient_id=$2)",
    )
    .bind(post)
    .bind(reader)
    .fetch_one(c)
    .await?)
}

/// The reader's invite packet of a private event for invited connections, if any.
pub(crate) async fn invite_packet(c: &mut PgConnection, post: &str, reader: &str) -> Result<Value> {
    let row: Option<(Value, String)> = sqlx::query_as(
        "SELECT packet,signature FROM post_invites WHERE post_id=$1 AND recipient_id=$2",
    )
    .bind(post)
    .bind(reader)
    .fetch_optional(c)
    .await?;
    Ok(row
        .map(|(packet, signature)| json!({"packet":packet,"signature":signature}))
        .unwrap_or(Value::Null))
}

/// Invites go only to the host's active connections, once each, signed by the host.
pub(crate) async fn check_invites(
    tx: &mut PgConnection,
    a: &crate::state::Account,
    post_id: &str,
    invites: &[Invite],
) -> Result<()> {
    if invites.is_empty() || invites.len() > MAX_INVITES {
        return Err(ApiError::invalid("invites_required"));
    }
    let mut seen = HashSet::new();
    for i in invites {
        opaque_id(&i.recipient_id)?;
        if i.recipient_id == a.id || !seen.insert(i.recipient_id.as_str()) {
            return Err(ApiError::invalid("invalid_invite"));
        }
        envelope(&i.packet, true)?;
        if i.signature.len() > 128 {
            return Err(ApiError::invalid("invalid_invite"));
        }
        verify(
            &a.signing_public_key,
            &invite_message(post_id, &i.recipient_id, &i.packet),
            &i.signature,
        )?;
    }
    let ids: Vec<&str> = seen.into_iter().collect();
    let connected: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM connections WHERE owner_id=$1 AND peer_id=ANY($2) AND active",
    )
    .bind(&a.id)
    .bind(&ids)
    .fetch_one(&mut *tx)
    .await?;
    if connected != ids.len() as i64 {
        return Err(ApiError::new(403, "invite_not_connected"));
    }
    Ok(())
}

async fn notify(
    tx: &mut PgConnection,
    accounts: &[String],
    post: &str,
    kind: &str,
    title: Option<&str>,
) -> Result<()> {
    for a in accounts {
        sqlx::query(
            "INSERT INTO item_notices(id,account_id,post_id,kind,title)VALUES($1,$2,$3,$4,$5)",
        )
        .bind(uuid::Uuid::new_v4().to_string())
        .bind(a)
        .bind(post)
        .bind(kind)
        .bind(title)
        .execute(&mut *tx)
        .await?;
    }
    Ok(())
}

async fn answered(tx: &mut PgConnection, post: &str) -> Result<Vec<String>> {
    Ok(sqlx::query_scalar(
        "SELECT account_id FROM event_rsvps WHERE post_id=$1 AND status IN('going','interested')",
    )
    .bind(post)
    .fetch_all(&mut *tx)
    .await?)
}

/// Every in-person event happens at an existing, visible space: the one it names, or the one its
/// place matches. Free-text-only places are refused (`space_required`).
pub(crate) async fn require_space(
    tx: &mut PgConnection,
    place: Option<&Value>,
    by_id: bool,
) -> Result<()> {
    let ok: bool = match place {
        None => false,
        Some(p) if by_id => match p.get("space_id").and_then(Value::as_str) {
            Some(id) => sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM spaces WHERE id=$1 AND hidden_at IS NULL)")
                .bind(id)
                .fetch_one(&mut *tx)
                .await?,
            None => false,
        },
        Some(p) => sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM spaces s WHERE s.id=event_space($1) AND s.hidden_at IS NULL)")
            .bind(p)
            .fetch_one(&mut *tx)
            .await?,
    };
    if ok {
        Ok(())
    } else {
        Err(ApiError::invalid("space_required"))
    }
}

/// After an item was stored (created or edited): the public index, the invites and, for an
/// edit that is visible right away (private items), the "changed" notices.
pub(crate) async fn after_write(
    tx: &mut PgConnection,
    p: &Post,
    invites: &[Invite],
    edit: bool,
) -> Result<()> {
    sqlx::query("DELETE FROM event_index WHERE post_id=$1")
        .bind(&p.id)
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM project_index WHERE post_id=$1")
        .bind(&p.id)
        .execute(&mut *tx)
        .await?;
    if p.visibility == "public" {
        let tags = content_tags(&p.payload)?;
        if p.kind == "event" {
            // Validated already; an edit's index follows the new revision.
            if let Some(parent) = p.payload["parent_event_id"].as_str() {
                let allowed: bool = sqlx::query_scalar(
                    "SELECT EXISTS(SELECT 1 FROM posts
                    WHERE id=$1 AND id<>$2 AND author_id=$3 AND kind='event' AND visibility='public'
                    AND payload->>'parent_event_id' IS NULL)",
                )
                .bind(parent)
                .bind(&p.id)
                .bind(&p.author_id)
                .fetch_one(&mut *tx)
                .await?;
                if !allowed {
                    return Err(ApiError::invalid("invalid_parent_event"));
                }
            }
            let w = event_when(&p.payload, None)?;
            if !w.online && p.payload["place"]["visibility"] != "attendees" {
                require_space(&mut *tx, p.payload.get("place"), false).await?;
            }
            sqlx::query("INSERT INTO event_index(post_id,starts_at,ends_at,online,lat_e6,lon_e6,interests,space_id)VALUES($1,$2,$3,$4,$5,$6,$7,event_space($8))")
                .bind(&p.id).bind(w.starts_at).bind(w.ends_at).bind(w.online)
                .bind(w.lat_e6.map(|x| x as i32)).bind(w.lon_e6.map(|x| x as i32)).bind(&tags)
                .bind(p.payload.get("place"))
                .execute(&mut *tx).await?;
            // Sign-up answers follow the (new) end of the event.
            sqlx::query("UPDATE event_rsvps SET answers_expire_at=$2 WHERE post_id=$1 AND answers IS NOT NULL")
                .bind(&p.id)
                .bind(w.ends_at + Duration::days(ANSWERS_DAYS_AFTER_END))
                .execute(&mut *tx)
                .await?;
        } else {
            // A public project may only name a public event: its link would otherwise tell
            // everyone that a private event exists (PA-34).
            if let Some(event) = p.payload["event"]["id"].as_str() {
                let public: bool = sqlx::query_scalar(
                    "SELECT EXISTS(SELECT 1 FROM posts WHERE id=$1 AND kind='event' AND visibility='public')",
                )
                .bind(event)
                .fetch_one(&mut *tx)
                .await?;
                if !public {
                    return Err(ApiError::invalid("event_not_public"));
                }
            }
            sqlx::query("INSERT INTO project_index(post_id,interests)VALUES($1,$2)")
                .bind(&p.id)
                .bind(&tags)
                .execute(&mut *tx)
                .await?;
        }
    }
    let before: HashSet<String> =
        sqlx::query_scalar("SELECT recipient_id FROM post_invites WHERE post_id=$1")
            .bind(&p.id)
            .fetch_all(&mut *tx)
            .await?
            .into_iter()
            .collect();
    sqlx::query("DELETE FROM post_invites WHERE post_id=$1")
        .bind(&p.id)
        .execute(&mut *tx)
        .await?;
    let mut new = vec![];
    for i in invites {
        sqlx::query(
            "INSERT INTO post_invites(post_id,recipient_id,packet,signature)VALUES($1,$2,$3,$4)",
        )
        .bind(&p.id)
        .bind(&i.recipient_id)
        .bind(&i.packet)
        .bind(&i.signature)
        .execute(&mut *tx)
        .await?;
        if !before.contains(&i.recipient_id) {
            new.push(i.recipient_id.clone());
        }
    }
    if p.kind == "event" {
        // Uninvited people lose their RSVP with their access.
        let kept: Vec<&str> = invites.iter().map(|i| i.recipient_id.as_str()).collect();
        if p.visibility == "private" && p.epoch_id.is_none() {
            sqlx::query("DELETE FROM event_rsvps WHERE post_id=$1 AND account_id<>ALL($2)")
                .bind(&p.id)
                .bind(&kept)
                .execute(&mut *tx)
                .await?;
        }
        notify(tx, &new, &p.id, "invited", None).await?;
        if edit && p.status == "published" {
            let who = answered(tx, &p.id).await?;
            notify(tx, &who, &p.id, "changed", None).await?;
        }
    }
    Ok(())
}

/// A public edit passed its check: drop the kept previous version and tell attendees.
pub(crate) async fn after_check(state: &AppState, id: &str, next: &str) -> Result<()> {
    let mut tx = state.pool.begin().await?;
    let row: Option<(String, bool)> =
        sqlx::query_as("SELECT kind, previous IS NOT NULL FROM posts WHERE id=$1")
            .bind(id)
            .fetch_optional(&mut *tx)
            .await?;
    if let Some((kind, true)) = row {
        if next == "published" || next == "scheduled" {
            sqlx::query("UPDATE posts SET previous=NULL WHERE id=$1")
                .bind(id)
                .execute(&mut *tx)
                .await?;
            if kind == "event" {
                let who = answered(&mut tx, id).await?;
                notify(&mut tx, &who, id, "changed", None).await?;
            }
        }
    }
    tx.commit().await?;
    Ok(())
}

/// A blocked edit: the published version comes back (header, body, media and labels), the
/// rejected revision went to the admin-only record.
pub(crate) async fn restore_previous(tx: &mut PgConnection, id: &str, prev: &Value) -> Result<()> {
    // The audience comes back too (a blocked change of a post to public: social.rs `post_audience`).
    let p: Post = sqlx::query_as("UPDATE posts SET header=$2::json,signature=$3,notice_signature=$4,payload=$5::json,wrapped_key=$6::json,labels=$7,moderation=$8,status=$9,revision=$10,previous=NULL,visibility=coalesce($2::json->>'visibility',visibility),epoch_id=$2::json->>'epoch_id',scheduled_at=COALESCE($11::text::timestamptz,scheduled_at) WHERE id=$1 RETURNING *")
        .bind(id)
        .bind(&prev["header"])
        .bind(prev["signature"].as_str().unwrap_or(""))
        .bind(prev["notice_signature"].as_str().unwrap_or(""))
        .bind(&prev["payload"])
        .bind(if prev["wrapped_key"].is_null() { None } else { Some(&prev["wrapped_key"]) })
        .bind(if prev["labels"].is_null() { None } else { Some(&prev["labels"]) })
        .bind(if prev["moderation"].is_null() { None } else { Some(&prev["moderation"]) })
        .bind(prev["status"].as_str().unwrap_or("published"))
        .bind(prev["revision"].as_i64().unwrap_or(0) as i32)
        .bind(prev["scheduled_at"].as_str())
        .fetch_one(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM post_media WHERE post_id=$1")
        .bind(id)
        .execute(&mut *tx)
        .await?;
    for r in prev["media_refs"].as_array().into_iter().flatten() {
        sqlx::query(
            "INSERT INTO post_media(post_id,object_id)VALUES($1,$2) ON CONFLICT DO NOTHING",
        )
        .bind(id)
        .bind(r.as_str().unwrap_or(""))
        .execute(&mut *tx)
        .await?;
    }
    let invites: Vec<(String, Value, String)> =
        sqlx::query_as("SELECT recipient_id,packet,signature FROM post_invites WHERE post_id=$1")
            .bind(id)
            .fetch_all(&mut *tx)
            .await?;
    let invites: Vec<Invite> = invites
        .into_iter()
        .map(|(recipient_id, packet, signature)| Invite {
            recipient_id,
            packet,
            signature,
        })
        .collect();
    after_write(tx, &p, &invites, false).await?;
    if let Some(settings) = prev.get("settings") {
        restore_settings(tx, id, settings).await?;
    }
    Ok(())
}

/// Before an item is deleted: attendees learn it was cancelled (the title only for a public
/// event), RSVPs, invites and the index go.
pub(crate) async fn before_delete(tx: &mut PgConnection, id: &str) -> Result<()> {
    let row: Option<(String, String, Value)> =
        sqlx::query_as("SELECT kind,visibility,payload::jsonb FROM posts WHERE id=$1")
            .bind(id)
            .fetch_optional(&mut *tx)
            .await?;
    let Some((kind, visibility, payload)) = row else {
        return Ok(());
    };
    if kind == "post" {
        return Ok(());
    }
    if kind == "event" {
        let who = answered(tx, id).await?;
        let title = (visibility == "public")
            .then(|| payload["title"].as_str())
            .flatten();
        notify(tx, &who, id, "cancelled", title).await?;
    }
    for sql in [
        "DELETE FROM event_rsvps WHERE post_id=$1",
        "DELETE FROM post_invites WHERE post_id=$1",
        "DELETE FROM event_index WHERE post_id=$1",
        "DELETE FROM project_index WHERE post_id=$1",
        // The exact place and sign-up policy go with the event.
        "DELETE FROM event_settings WHERE post_id=$1",
    ] {
        sqlx::query(sql).bind(id).execute(&mut *tx).await?;
    }
    Ok(())
}

/// The audience-visibility rule of posts (the reader's own items, public ones, invited ones,
/// and met/close-friends ones the reader holds a current grant for).
const VISIBLE: &str = "(p.author_id=$1 OR p.visibility='public' OR p.id IN(SELECT post_id FROM post_invites WHERE recipient_id=$1) OR p.epoch_id IN(SELECT e.id FROM audience_epochs e JOIN audience_grants g ON g.epoch_id=e.id JOIN connections c ON c.owner_id=e.owner_id AND c.peer_id=$1 WHERE g.recipient_id=$1 AND c.active AND((e.kind='met' AND e.version>=c.min_met_version)OR(e.kind='close' AND e.version>=c.min_close_version))))";

#[derive(Deserialize)]
struct EventQuery {
    #[serde(default = "hundred")]
    limit: i64,
    /// Only public events with one of these curated interest ids (comma separated).
    interests: Option<String>,
    space: Option<String>,
}
fn hundred() -> i64 {
    100
}

/// Counts and the reader's answer, per event. Who among a reader's connections is going or
/// interested is not the server's to say: it travels in end-to-end encrypted peer cards, for the
/// audience each person chose (`event_marks.rs`), so `connections_going` stays empty.
async fn rsvp_extras(
    c: &mut PgConnection,
    reader: &str,
    ids: &[String],
) -> Result<HashMap<String, Value>> {
    let mut out: HashMap<String, Value> = ids
        .iter()
        .map(|id| {
            (
                id.clone(),
                json!({"going":0,"interested":0,"pending":0,"mine":null,"approval":null,"connections_going":[]}),
            )
        })
        .collect();
    // "Going" counts people who signed up without needing approval or whom the host accepted;
    // sign-ups waiting for the host are `pending` (shown to the host only, `views`).
    let counts = sqlx::query("SELECT post_id, count(*) FILTER (WHERE status='going' AND approval IN('none','accepted')) AS going, count(*) FILTER (WHERE status='interested') AS interested, count(*) FILTER (WHERE status='going' AND approval='pending') AS pending FROM event_rsvps WHERE post_id=ANY($1) GROUP BY post_id")
        .bind(ids).fetch_all(&mut *c).await?;
    for r in counts {
        let e = out.get_mut(&r.get::<String, _>("post_id")).unwrap();
        e["going"] = json!(r.get::<i64, _>("going"));
        e["interested"] = json!(r.get::<i64, _>("interested"));
        e["pending"] = json!(r.get::<i64, _>("pending"));
    }
    let mine: Vec<(String, String, String)> = sqlx::query_as(
        "SELECT post_id,status,approval FROM event_rsvps WHERE account_id=$1 AND post_id=ANY($2)",
    )
    .bind(reader)
    .bind(ids)
    .fetch_all(&mut *c)
    .await?;
    for (id, status, approval) in mine {
        let e = out.get_mut(&id).unwrap();
        // A declined sign-up reads as "declined", never as going.
        e["mine"] = json!(if approval == "declined" {
            "not_going".to_owned()
        } else {
            status
        });
        e["approval"] = if approval == "none" {
            Value::Null
        } else {
            json!(approval)
        };
    }
    Ok(out)
}

async fn views(c: &mut PgConnection, reader: &str, rows: Vec<Post>) -> Result<Vec<Value>> {
    let ids: Vec<String> = rows
        .iter()
        .filter(|p| p.kind == "event")
        .map(|p| p.id.clone())
        .collect();
    let extras = rsvp_extras(c, reader, &ids).await?;
    let mut out = vec![];
    for p in rows {
        let mut view = social::projection(c, &p, reader, false, false, None).await?;
        if let Some(e) = extras.get(&p.id) {
            view["rsvp"] = e.clone();
            if p.author_id != reader {
                view["rsvp"]["pending"] = json!(0);
            }
        }
        if let Some(id) = &p.epoch_id {
            if let Some(e) = social::epoch(c, id).await? {
                view["audience_kind"] = json!(e.kind);
            }
        } else if p.visibility == "private" {
            view["audience_kind"] = json!("invited");
        }
        out.push(view);
    }
    Ok(out)
}

/// Upcoming events the reader may see: every public event (discoverable, also on the map), and
/// private events of the reader's audiences or invites. Own events in any state but deleted.
async fn events(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<EventQuery>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !(1..=200).contains(&q.limit) {
        return Err(ApiError::invalid("invalid_page"));
    }
    if let Some(space) = &q.space {
        opaque_id(space)?;
    }
    let tags: Option<Vec<String>> = q.interests.as_deref().map(|t| {
        t.split(',')
            .filter(|x| !x.is_empty())
            .map(str::to_owned)
            .collect()
    });
    let mut c = s.pool.acquire().await?;
    let sql = format!(
        "SELECT p.* FROM posts p LEFT JOIN event_index i ON i.post_id=p.id WHERE p.kind='event' AND p.parent_id IS NULL
        AND (p.status IN('published','development_fixture') OR (p.author_id=$1 AND p.status IN('pending_moderation','held','restricted','removed')))
        AND {VISIBLE}
        AND (p.visibility='private' OR i.ends_at>now())
        AND ($4::text IS NULL OR (i.space_id=$4 AND p.status IN('published','development_fixture')
             AND EXISTS (SELECT 1 FROM spaces WHERE id=$4 AND hidden_at IS NULL)))
        AND ($3::text[] IS NULL OR (p.visibility='public' AND i.interests && $3))
        AND NOT EXISTS(SELECT 1 FROM post_hides x WHERE x.account_id=$1 AND x.post_id=p.id)
        ORDER BY i.starts_at NULLS LAST, p.sequence DESC LIMIT $2"
    );
    let rows: Vec<Post> = sqlx::query_as(&sql)
        .bind(&a.id)
        .bind(q.limit)
        .bind(tags.as_deref())
        .bind(&q.space)
        .fetch_all(&mut *c)
        .await?;
    let listings =
        crate::community_catalog::events(&mut c, q.limit, tags.as_deref(), q.space.as_deref())
            .await?;
    Ok(Json(
        json!({"events": views(&mut c, &a.id, rows).await?, "community_events": listings}),
    ))
}

/// Counts for signed-out readers (no pending count).
async fn signed_out_counts(c: &mut PgConnection, ids: &[String]) -> Result<HashMap<String, Value>> {
    let mut counts = rsvp_extras(c, "", ids).await?;
    for v in counts.values_mut() {
        if let Some(o) = v.as_object_mut() {
            o.remove("pending");
        }
    }
    Ok(counts)
}

/// A signed-out visitor receives the published event itself and its aggregate attendance.
async fn public_events(
    State(s): State<AppState>,
    Query(q): Query<EventQuery>,
) -> Result<Json<Value>> {
    if !(1..=200).contains(&q.limit) {
        return Err(ApiError::invalid("invalid_page"));
    }
    if let Some(space) = &q.space {
        opaque_id(space)?;
    }
    let tags = q.interests.as_deref().map(|tags| {
        tags.split(',')
            .filter(|tag| !tag.is_empty())
            .map(str::to_owned)
            .collect::<Vec<_>>()
    });
    let mut conn = s.pool.acquire().await?;
    let rows: Vec<(String, String, String, Value, Option<String>, Value)> = sqlx::query_as(
        "SELECT p.id,p.author_id,a.username,p.payload,i.space_id,space_photo_list(i.space_id,1) FROM posts p
         JOIN event_index i ON i.post_id=p.id JOIN accounts a ON a.id=p.author_id
         WHERE p.kind='event' AND p.parent_id IS NULL AND p.visibility='public' AND p.status='published'
           AND i.ends_at>now() AND a.username IS NOT NULL AND NOT a.synthetic AND ($2::text[] IS NULL OR i.interests && $2)
           AND ($3::text IS NULL OR (i.space_id=$3 AND EXISTS (SELECT 1 FROM spaces WHERE id=$3 AND hidden_at IS NULL)))
         ORDER BY i.starts_at, p.sequence DESC LIMIT $1",
    ).bind(q.limit).bind(tags.as_deref()).bind(&q.space).fetch_all(&mut *conn).await?;
    let ids = rows.iter().map(|row| row.0.clone()).collect::<Vec<_>>();
    let counts = signed_out_counts(&mut conn, &ids).await?;
    let mut areas = areas(&mut conn, &ids).await?;
    let listings =
        crate::community_catalog::events(&mut conn, q.limit, tags.as_deref(), q.space.as_deref())
            .await?;
    Ok(Json(
        json!({"events":rows.into_iter().map(|(id, author_id, author, mut item, space_id, photos)| {
        // Expose only the variant name, never the media manifest or its keys.
        let media = &item["media"][0];
        let image = |manifest: &Value| manifest["mime"].as_str().is_some_and(|mime| mime.starts_with("image/"));
        let card_cover = if image(&media["preview"]) { Some("thumb") }
            else if image(&media["poster"]) { Some("poster") }
            else if image(media) { Some("full") }
            else { None };
        if let Some(fields) = item.as_object_mut() { fields.remove("media"); }
        let rsvp = counts.get(&id);
        // A place only attendees see: the payload holds its digest, the view the area circle.
        let area = areas.remove(&id);
        json!({"id":id,"author_id":author_id,"author":author,"item":item,"rsvp":rsvp,"area":area,
            "body_access":"available","visibility":"public","card_cover":card_cover,"space_id":space_id,"space_photos":photos})
    }).collect::<Vec<_>>(), "community_events": listings}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PlaceProjectsQuery {
    space: Option<String>,
    event: Option<String>,
    #[serde(default = "fifty")]
    limit: i64,
}
fn fifty() -> i64 {
    50
}

/// The PUBLIC projects linked to a space or an event (their pages' Projects section, PA-34). Only
/// public payloads carry a readable link, so the answer is the same for every reader and whatever
/// non-public projects exist; met and close-friends projects are added on the device. No session:
/// the server doesn't learn who looks at which place's projects. A past event keeps its projects.
async fn public_projects(
    State(s): State<AppState>,
    Query(q): Query<PlaceProjectsQuery>,
) -> Result<Json<Value>> {
    if !(1..=100).contains(&q.limit) {
        return Err(ApiError::invalid("invalid_page"));
    }
    let (kind, id) = match (&q.space, &q.event) {
        (Some(id), None) => ("space", id),
        (None, Some(id)) => ("event", id),
        _ => return Err(ApiError::invalid("invalid_query")),
    };
    opaque_id(id)?;
    let mut c = s.pool.acquire().await?;
    // The place itself must be visible: a space not hidden, a published public event.
    let visible = if kind == "space" {
        "EXISTS (SELECT 1 FROM spaces WHERE id=$1 AND hidden_at IS NULL)"
    } else {
        "EXISTS (SELECT 1 FROM posts e WHERE e.id=$1 AND e.kind='event' AND e.visibility='public' AND e.status='published')"
    };
    let rows: Vec<Post> = sqlx::query_as(&format!(
        "SELECT p.* FROM posts p JOIN accounts a ON a.id=p.author_id
         WHERE p.kind='project' AND p.parent_id IS NULL AND p.visibility='public' AND p.status='published'
           AND p.payload->'{kind}'->>'id'=$1 AND a.username IS NOT NULL AND NOT a.synthetic
           AND {visible}
         ORDER BY p.sequence DESC LIMIT $2"
    ))
    .bind(id)
    .bind(q.limit)
    .fetch_all(&mut *c)
    .await?;
    let mut out = vec![];
    for p in rows {
        out.push(social::projection(&mut c, &p, "", false, true, None).await?);
    }
    Ok(Json(json!({"posts": out})))
}

// ---- "Is it one of these?": upcoming public events like the one being created -------------------
// Clients: web EventComposer (gatherings.ts `similarEvents` mirrors these rules for the demo),
// Apple EventComposer (SocialHubKit `SimilarEvents`).

/// At most this many suggestions.
const SIMILAR_MAX: usize = 5;
/// Candidates read before ranking.
const SIMILAR_CANDIDATES: i64 = 50;
/// A suggestion overlaps this window around the chosen start.
const SIMILAR_DAYS: i64 = 1;
/// A suggestion with a map point lies within this distance of the chosen one.
pub const SIMILAR_RADIUS_M: f64 = 10_000.0;
const SIMILAR_MAX_QUERY: usize = 200;
const SIMILAR_MAX_WORDS: usize = 6;
/// Words too common to mean "the same event".
const STOPWORDS: [&str; 24] = [
    "the", "and", "for", "with", "our", "your", "you", "from", "into", "der", "die", "das", "und",
    "mit", "für", "von", "les", "des", "une", "con", "por", "del", "los", "las",
];

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SimilarQuery {
    /// The title as typed (at least 3 characters).
    q: String,
    /// The chosen start (RFC 3339), once the date was set.
    starts_at: Option<String>,
    /// The chosen map point, once the place was found on the map.
    lat_e6: Option<i64>,
    lon_e6: Option<i64>,
}

/// The title words a suggestion shares: lowercase, letters and digits, 3+ characters, no
/// stopwords, at most six, each once.
pub fn similar_words(q: &str) -> Vec<String> {
    let mut out: Vec<String> = vec![];
    for w in q
        .split(|c: char| !c.is_alphanumeric())
        .map(str::to_lowercase)
    {
        if w.chars().count() >= 3 && !STOPWORDS.contains(&w.as_str()) && !out.contains(&w) {
            out.push(w);
        }
        if out.len() == SIMILAR_MAX_WORDS {
            break;
        }
    }
    out
}

/// id, title, start and map point of a candidate.
type SimilarCandidate = (String, String, DateTime<Utc>, Option<i32>, Option<i32>);

/// Great-circle distance in metres between two `e6` points.
fn metres(a: (i64, i64), b: (i64, i64)) -> f64 {
    let rad = |x: i64| (x as f64 / 1e6).to_radians();
    let (la, lb) = (rad(a.0), rad(b.0));
    let (dlat, dlon) = (lb - la, rad(b.1) - rad(a.1));
    let h = (dlat / 2.0).sin().powi(2) + la.cos() * lb.cos() * (dlon / 2.0).sin().powi(2);
    2.0 * 6_371_000.0 * h.sqrt().min(1.0).asin()
}

/// Upcoming published public events whose title shares a word with `q`, around the chosen
/// start and near the chosen point when those are given, best first (most shared words, then
/// the closest start, then the nearest place). Never the reader's own, hidden or private
/// events, and synthetic test accounts' events only for other synthetic accounts.
async fn similar_ids(
    c: &mut PgConnection,
    reader: Option<&crate::state::Account>,
    q: &SimilarQuery,
) -> Result<Vec<String>> {
    if q.q.chars().count() > SIMILAR_MAX_QUERY {
        return Err(ApiError::invalid("invalid_query"));
    }
    let start = match q.starts_at.as_deref() {
        None => None,
        Some(t) => Some(
            DateTime::parse_from_rfc3339(t)
                .map_err(|_| ApiError::invalid("invalid_event_time"))?
                .with_timezone(&Utc),
        ),
    };
    let point = match (q.lat_e6, q.lon_e6) {
        (None, None) => None,
        (Some(lat), Some(lon))
            if (-90_000_000..=90_000_000).contains(&lat)
                && (-180_000_000..=180_000_000).contains(&lon) =>
        {
            Some((lat, lon))
        }
        _ => return Err(ApiError::invalid("invalid_event_place")),
    };
    let words = similar_words(&q.q);
    if q.q.trim().chars().count() < 3 || words.is_empty() {
        return Ok(vec![]);
    }
    let patterns: Vec<String> = words
        .iter()
        .map(|w| {
            let escaped = w
                .replace('\\', "\\\\")
                .replace('%', "\\%")
                .replace('_', "\\_");
            format!("%{escaped}%")
        })
        .collect();
    // A box around the point (the exact distance is checked below).
    let (dlat, dlon) = point.map_or((0, 0), |(lat, _)| {
        let d = SIMILAR_RADIUS_M / 111_320.0 * 1e6;
        let cos = (lat as f64 / 1e6).to_radians().cos().max(0.05);
        (d.ceil() as i64, (d / cos).ceil() as i64)
    });
    let rows: Vec<SimilarCandidate> = sqlx::query_as(
        "SELECT p.id,p.payload->>'title',i.starts_at,i.lat_e6,i.lon_e6 FROM posts p
         JOIN event_index i ON i.post_id=p.id JOIN accounts a ON a.id=p.author_id
         WHERE p.kind='event' AND p.parent_id IS NULL AND p.visibility='public'
           AND (p.status='published' OR ($1::text IS NOT NULL AND p.status='development_fixture'))
           AND i.ends_at>now() AND a.username IS NOT NULL AND (NOT a.synthetic OR $2)
           AND ($1::text IS NULL OR (p.author_id<>$1
                AND NOT EXISTS(SELECT 1 FROM post_hides x WHERE x.account_id=$1 AND x.post_id=p.id)))
           AND p.payload->>'title' ILIKE ANY($3)
           AND ($4::timestamptz IS NULL OR (i.starts_at < $4 + make_interval(days=>$5) AND i.ends_at > $4 - make_interval(days=>$5)))
           AND ($6::bigint IS NULL OR (NOT i.online AND (i.lat_e6 IS NULL
                OR (i.lat_e6 BETWEEN $6-$8 AND $6+$8 AND i.lon_e6 BETWEEN $7-$9 AND $7+$9))))
         ORDER BY i.starts_at LIMIT $10",
    )
    .bind(reader.map(|a| a.id.as_str()))
    .bind(reader.is_some_and(|a| a.synthetic))
    .bind(&patterns)
    .bind(start)
    .bind(SIMILAR_DAYS as i32)
    .bind(point.map(|p| p.0))
    .bind(point.map(|p| p.1))
    .bind(dlat)
    .bind(dlon)
    .bind(SIMILAR_CANDIDATES)
    .fetch_all(&mut *c)
    .await?;
    let mut ranked: Vec<(usize, i64, f64, String)> = rows
        .into_iter()
        .filter_map(|(id, title, starts, lat, lon)| {
            let title = title.to_lowercase();
            let shared = words.iter().filter(|w| title.contains(w.as_str())).count();
            let distance = match (point, lat, lon) {
                (Some(p), Some(lat), Some(lon)) => metres(p, (lat as i64, lon as i64)),
                _ => 0.0,
            };
            if shared == 0 || distance > SIMILAR_RADIUS_M {
                return None;
            }
            let apart = start.map_or(0, |s| (starts - s).num_minutes().abs());
            Some((shared, apart, distance, id))
        })
        .collect();
    ranked.sort_by(|a, b| b.0.cmp(&a.0).then(a.1.cmp(&b.1)).then(a.2.total_cmp(&b.2)));
    Ok(ranked.into_iter().take(SIMILAR_MAX).map(|r| r.3).collect())
}

/// Accounts and guests with a session: the events as `/events` shows them (with the cover
/// manifest and the reader's RSVP state), in suggestion order.
async fn similar_events(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<SimilarQuery>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    let ids = similar_ids(&mut c, Some(&a), &q).await?;
    let mut rows = vec![];
    for id in &ids {
        if let Some(p) = social::fetch_post(&mut c, id).await? {
            rows.push(p);
        }
    }
    Ok(Json(json!({"events": views(&mut c, &a.id, rows).await?})))
}

/// Signed-out visitors: the same suggestions in the `/public/events` shape.
async fn public_similar_events(
    State(s): State<AppState>,
    Query(q): Query<SimilarQuery>,
) -> Result<Json<Value>> {
    let mut c = s.pool.acquire().await?;
    let ids = similar_ids(&mut c, None, &q).await?;
    let rows: Vec<(String, String, String, Value)> = sqlx::query_as(
        "SELECT p.id,p.author_id,a.username,p.payload FROM posts p JOIN accounts a ON a.id=p.author_id
         WHERE p.id=ANY($1)",
    )
    .bind(&ids)
    .fetch_all(&mut *c)
    .await?;
    let counts = signed_out_counts(&mut c, &ids).await?;
    let mut areas = areas(&mut c, &ids).await?;
    let mut by_id: HashMap<String, (String, String, Value)> = rows
        .into_iter()
        .map(|(id, author_id, author, item)| (id, (author_id, author, item)))
        .collect();
    let events: Vec<Value> = ids
        .iter()
        .filter_map(|id| {
            let (author_id, author, mut item) = by_id.remove(id)?;
            if let Some(fields) = item.as_object_mut() {
                fields.remove("media");
            }
            Some(
                json!({"id":id,"author_id":author_id,"author":author,"item":item,
                "rsvp":counts.get(id),"area":areas.remove(id),"body_access":"available","visibility":"public"}),
            )
        })
        .collect();
    Ok(Json(json!({ "events": events })))
}

/// A readable event or project with its RSVP state.
pub(crate) async fn readable(
    c: &mut PgConnection,
    id: &str,
    reader: &str,
    kind: &str,
) -> Result<Post> {
    opaque_id(id)?;
    let p = social::fetch_post(c, id)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    let own = p.author_id == reader && p.status != "deleted";
    if p.kind != kind
        || !(social::published(&p) || own)
        || !social::body(c, &p, reader).await?
        || social::hidden(c, reader, &p.id).await?
    {
        return Err(ApiError::unavailable());
    }
    Ok(p)
}

async fn event_get(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    if crate::community_catalog::is_event_id(&id) {
        return crate::community_catalog::event(&mut c, &id)
            .await?
            .map(Json)
            .ok_or_else(ApiError::unavailable);
    }
    let p = readable(&mut c, &id, &a.id, "event").await?;
    Ok(Json(views(&mut c, &a.id, vec![p]).await?.remove(0)))
}

/// The host's attendee list (going, also pending or declined sign-ups, and interested) with
/// each sign-up's sealed answers, which only the host's device can open. Nobody else gets one.
async fn attendees(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    let p = readable(&mut c, &id, &a.id, "event").await?;
    if p.author_id != a.id {
        return Err(ApiError::new(403, "host_only"));
    }
    let rows: Vec<AttendeeRow> = sqlx::query_as("SELECT a.id,a.username,r.status,r.approval,r.answers::jsonb FROM event_rsvps r JOIN accounts a ON a.id=r.account_id WHERE r.post_id=$1 AND (r.status IN('going','interested') OR r.approval='declined') ORDER BY r.updated_at")
        .bind(&id).fetch_all(&mut *c).await?;
    Ok(Json(
        json!({"attendees":rows.into_iter().map(|(id,username,status,approval,answers)|json!({"id":id,"username":username.unwrap_or_default(),"status":if approval == "declined" {"going".to_owned()} else {status},"approval":approval,"answers":answers})).collect::<Vec<_>>()}),
    ))
}

/// id, username, status, approval, sealed answers
type AttendeeRow = (String, Option<String>, String, String, Option<Value>);

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Decision {
    decision: String,
}

/// The host accepts or declines a sign-up. The person gets a notice; an accepted attendee
/// then sees the address (if only attendees see it) and counts as going.
async fn attendee_decide(
    State(s): State<AppState>,
    h: HeaderMap,
    Path((id, account)): Path<(String, String)>,
    ApiJson(d): ApiJson<Decision>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !APPROVAL.contains(&d.decision.as_str()) {
        return Err(ApiError::invalid("invalid_decision"));
    }
    opaque_id(&account)?;
    let mut c = s.pool.acquire().await?;
    let p = readable(&mut c, &id, &a.id, "event").await?;
    if p.author_id != a.id {
        return Err(ApiError::new(403, "host_only"));
    }
    let n = sqlx::query("UPDATE event_rsvps SET approval=$3,updated_at=now() WHERE post_id=$1 AND account_id=$2 AND status='going' AND approval<>'none'")
        .bind(&id)
        .bind(&account)
        .bind(&d.decision)
        .execute(&mut *c)
        .await?
        .rows_affected();
    if n == 0 {
        return Err(ApiError::new(404, "no_signup"));
    }
    let title = (p.visibility == "public")
        .then(|| p.payload["title"].as_str())
        .flatten();
    notify(
        &mut c,
        std::slice::from_ref(&account),
        &id,
        &d.decision,
        title,
    )
    .await?;
    Ok(Json(json!({"id":account,"approval":d.decision})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct RsvpBody {
    status: String,
    /// The sign-up form's answers, sealed to the host: `{envelope, packet}` (core `event_signup`).
    #[serde(default)]
    answers: Option<Value>,
    /// Private events (the server cannot read their end): when the answers are deleted, as the
    /// attendee's device computed it (30 days after the end). Public events use their index.
    #[serde(default)]
    answers_expire_at: Option<DateTime<Utc>>,
}

/// Sealed answers: an envelope with a content key wrapped (HPKE) to the host.
fn valid_answers(v: &Value) -> Result<()> {
    if !exact(v, &["envelope", "packet"]) || canonical(v).len() > MAX_ANSWERS_BYTES {
        return Err(ApiError::invalid("invalid_answers"));
    }
    envelope(&v["envelope"], false)?;
    envelope(&v["packet"], true)
}

async fn rsvp_gate(s: &AppState, ip: &ClientIp, a: &crate::state::Account, p: &Post) -> Result<()> {
    // Like posting (owner decision 28 Nov 2026): every signed-up account, no guests for
    // public events; private and invited events are among connections.
    if p.visibility == "public" && a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    if !social::published(p) {
        return Err(ApiError::new(409, "event_not_published"));
    }
    let ends: Option<DateTime<Utc>> =
        sqlx::query_scalar("SELECT ends_at FROM event_index WHERE post_id=$1")
            .bind(&p.id)
            .fetch_optional(&s.pool)
            .await?;
    if ends.is_some_and(|e| e <= s.now()) {
        return Err(ApiError::new(409, "event_over"));
    }
    crate::limits::check_actor(
        s,
        a,
        ip,
        "rsvp",
        &s.settings.limits.tier(a).rsvps,
        &crate::limits::Window::default(),
        "rsvp_rate_limited",
    )
    .await
}

async fn rsvp_put(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<RsvpBody>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !RSVP.contains(&d.status.as_str()) {
        return Err(ApiError::invalid("invalid_rsvp"));
    }
    let mut c = s.pool.acquire().await?;
    let p = readable(&mut c, &id, &a.id, "event").await?;
    rsvp_gate(&s, &ip, &a, &p).await?;
    let going = d.status == "going";
    if let Some(x) = &d.answers {
        if !going || p.author_id == a.id {
            return Err(ApiError::invalid("invalid_answers"));
        }
        valid_answers(x)?;
    }
    let (needs_approval, answers_required) = signup_policy(&mut c, &id).await?;
    let was: Option<(String, String, bool)> = sqlx::query_as(
        "SELECT status,approval,answers IS NOT NULL FROM event_rsvps WHERE post_id=$1 AND account_id=$2",
    )
    .bind(&id)
    .bind(&a.id)
    .fetch_optional(&mut *c)
    .await?;
    let was_approval = was.as_ref().map_or("none", |w| w.1.as_str()).to_owned();
    if going && was_approval == "declined" {
        return Err(ApiError::new(403, "signup_declined"));
    }
    let had_answers = was.as_ref().is_some_and(|w| w.0 == "going" && w.2);
    if going && answers_required && p.author_id != a.id && d.answers.is_none() && !had_answers {
        return Err(ApiError::invalid("answers_required"));
    }
    // Approval: the host's own answer and events without approval need none; an accepted or
    // declined decision stays; everyone else waits for the host.
    let approval = if was_approval == "accepted" || was_approval == "declined" {
        was_approval.clone()
    } else if going && needs_approval && p.author_id != a.id {
        "pending".to_owned()
    } else {
        "none".to_owned()
    };
    let expire = match &d.answers {
        None => None,
        Some(_) => {
            let ends: Option<DateTime<Utc>> =
                sqlx::query_scalar("SELECT ends_at FROM event_index WHERE post_id=$1")
                    .bind(&id)
                    .fetch_optional(&mut *c)
                    .await?;
            let now = s.now();
            Some(match ends {
                Some(e) => e + Duration::days(ANSWERS_DAYS_AFTER_END),
                None => d.answers_expire_at.unwrap_or(now).clamp(
                    now + Duration::days(1),
                    now + Duration::days(MAX_AHEAD_DAYS + MAX_EVENT_DAYS + ANSWERS_DAYS_AFTER_END),
                ),
            })
        }
    };
    // Answers live only with a sign-up: another answer drops them.
    sqlx::query("INSERT INTO event_rsvps(post_id,account_id,status,approval,answers,answers_expire_at)VALUES($1,$2,$3,$4,$5,$6) ON CONFLICT(post_id,account_id) DO UPDATE SET status=excluded.status,approval=excluded.approval,answers=CASE WHEN excluded.status<>'going' THEN NULL ELSE coalesce(excluded.answers,event_rsvps.answers) END,answers_expire_at=CASE WHEN excluded.status<>'going' THEN NULL ELSE coalesce(excluded.answers_expire_at,event_rsvps.answers_expire_at) END,updated_at=now()")
        .bind(&id).bind(&a.id).bind(&d.status).bind(&approval).bind(d.answers.as_ref()).bind(expire).execute(&mut *c).await?;
    if approval == "pending" && was_approval != "pending" {
        // The host learns someone asked to join.
        notify(
            &mut c,
            std::slice::from_ref(&p.author_id),
            &id,
            "signup",
            None,
        )
        .await?;
    }
    let extras = rsvp_extras(&mut c, &a.id, std::slice::from_ref(&id)).await?;
    Ok(Json(extras.get(&id).cloned().unwrap_or(Value::Null)))
}

/// Leave: the answer is gone, as if never given.
async fn rsvp_delete(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let mut c = s.pool.acquire().await?;
    // A declined sign-up is remembered (as "not going", without answers), so leaving and
    // signing up again does not ask the host a second time.
    sqlx::query(
        "DELETE FROM event_rsvps WHERE post_id=$1 AND account_id=$2 AND approval<>'declined'",
    )
    .bind(&id)
    .bind(&a.id)
    .execute(&mut *c)
    .await?;
    sqlx::query("UPDATE event_rsvps SET status='not_going',answers=NULL,answers_expire_at=NULL WHERE post_id=$1 AND account_id=$2")
        .bind(&id)
        .bind(&a.id)
        .execute(&mut *c)
        .await?;
    let extras = rsvp_extras(&mut c, &a.id, std::slice::from_ref(&id)).await?;
    Ok(Json(extras.get(&id).cloned().unwrap_or(Value::Null)))
}

async fn author_items(
    s: &AppState,
    h: &HeaderMap,
    id: &str,
    kind: &str,
    q: &Page,
) -> Result<Json<Value>> {
    let a = current(s, h).await?;
    opaque_id(id)?;
    let mut c = s.pool.acquire().await?;
    // The profile tab: everything of that person the reader may see (public items of anyone).
    let mut page = social::roots(&mut c, &a.id, Some(id), kind, q).await?;
    if kind == "event" {
        let ids: Vec<String> = page["posts"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|p| p["id"].as_str().map(str::to_owned))
            .collect();
        let extras = rsvp_extras(&mut c, &a.id, &ids).await?;
        for p in page["posts"].as_array_mut().into_iter().flatten() {
            if let Some(e) = p["id"].as_str().and_then(|id| extras.get(id)) {
                p["rsvp"] = e.clone();
            }
        }
    }
    Ok(Json(page))
}

/// The projects this account may see from its connections and the people it follows (public
/// ones and those sealed for its audiences), newest first. Not per space: the space page filters
/// the opened bodies on the device, so the server never learns which space a reader looks at or
/// which space a non-public project belongs to (PA-34).
async fn projects_feed(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<Page>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    Ok(Json(
        social::roots(&mut c, &a.id, None, "project", &q).await?,
    ))
}

async fn author_events(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    Query(q): Query<Page>,
) -> Result<Json<Value>> {
    author_items(&s, &h, &id, "event", &q).await
}

async fn author_projects(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    Query(q): Query<Page>,
) -> Result<Json<Value>> {
    author_items(&s, &h, &id, "project", &q).await
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct ItemUpdate {
    header: Value,
    signature: String,
    notice_signature: String,
    payload: Value,
    #[serde(default)]
    wrapped_key: Option<Value>,
    #[serde(default)]
    media_refs: Vec<String>,
    #[serde(default)]
    invites: Vec<Invite>,
    /// A public event whose address only attendees see: the exact place (its digest is in the
    /// signed payload).
    #[serde(default)]
    hidden_place: Option<Value>,
    /// Private events: the sign-up policy (the server cannot read the payload).
    #[serde(default)]
    signup: Option<SignupPolicy>,
}

/// Edit an event or project: a new signed revision of the same item (same id, kind and
/// visibility). A public edit is checked like a new post; until it passes, the item is not
/// shown to others, and a blocked edit restores the previous version.
async fn item_update(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<ItemUpdate>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let a = social::account(&mut tx, &a.id, true).await?;
    let old: Post = sqlx::query_as("SELECT * FROM posts WHERE id=$1 FOR UPDATE")
        .bind(&id)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if old.author_id != a.id || old.kind == "post" || old.status == "deleted" {
        return Err(ApiError::unavailable());
    }
    crate::strikes::check_can_post(&s, &a, old.visibility == "public").await?;
    if ["pending_moderation", "removed"].contains(&old.status.as_str()) {
        return Err(ApiError::new(409, "item_not_editable"));
    }
    let hd = &d.header;
    if hd["visibility"] != old.visibility.as_str()
        || (old.visibility == "private" && hd["epoch_id"].is_null() != old.epoch_id.is_none())
    {
        return Err(ApiError::new(409, "audience_change_not_allowed"));
    }
    if header_kind(hd)? != old.kind
        || !header_exact(hd, &header_keys(&old.kind))
        || hd["v"] != 1
        || hd["post_id"] != id.as_str()
        || hd["root_id"] != id.as_str()
        || !hd["parent_id"].is_null()
        || hd["author_id"] != a.id
        || hd["visibility"] != old.visibility.as_str()
        || hd["revision"].as_i64() != Some(old.revision as i64 + 1)
        || !d.payload.is_object()
    {
        return Err(ApiError::invalid("invalid_header"));
    }
    verify(&a.signing_public_key, hd, &d.signature)?;
    verify(
        &a.signing_public_key,
        &social::notice(hd),
        &d.notice_signature,
    )?;
    let wrapped = d.wrapped_key.clone().unwrap_or(Value::Null);
    if hd["payload_digest"] != digest(&d.payload) || hd["key_digest"] != digest(&wrapped) {
        return Err(ApiError::invalid("payload_binding_failed"));
    }
    let public = old.visibility == "public";
    if public {
        if !hd["epoch_id"].is_null() || !wrapped.is_null() || !d.invites.is_empty() {
            return Err(ApiError::invalid("invalid_public_post"));
        }
        valid_public(&old.kind, &d.payload, &d.media_refs)?;
        if old.kind == "event" {
            // An organiser whose plan ended may still fix their events (nothing is taken
            // away), within the Plus horizon.
            let (plan, _) = crate::quota::effective_plan(&mut tx, &s, &a).await?;
            crate::gatherings::within_horizon(&s, plan.max(crate::limits::Plan::Plus), &d.payload)?;
        }
    } else if hd["epoch_id"].is_null() {
        if old.epoch_id.is_some() || old.kind != "event" {
            return Err(ApiError::new(403, "wrong_audience"));
        }
        check_invites(&mut tx, &a, &id, &d.invites).await?;
        envelope(&d.payload, false)?;
        envelope(&wrapped, true)?;
    } else {
        if old.epoch_id.is_none() || !d.invites.is_empty() {
            return Err(ApiError::new(403, "wrong_audience"));
        }
        let eid = string(hd, "epoch_id")?;
        social::check_private_epoch(&mut tx, &a, eid).await?;
        // Staying with the same audience (met or close friends).
        let (new_kind, old_kind) = (
            social::epoch(&mut tx, eid).await?.map(|e| e.kind),
            social::epoch(&mut tx, old.epoch_id.as_deref().unwrap_or(""))
                .await?
                .map(|e| e.kind),
        );
        if new_kind != old_kind {
            return Err(ApiError::new(409, "audience_change_not_allowed"));
        }
        envelope(&d.payload, false)?;
        envelope(&wrapped, false)?;
    }
    let settings = settings_of(
        &old.kind,
        public,
        &d.payload,
        d.hidden_place.as_ref(),
        d.signup.as_ref(),
    )?;
    if let Some(place) = &settings.place {
        require_space(&mut tx, Some(place), true).await?;
    }
    crate::limits::check_actor(
        &s,
        &a,
        &ip,
        "item_edit",
        &s.settings.limits.tier(&a).item_edits,
        &crate::limits::Window::default(),
        "item_edit_rate_limited",
    )
    .await?;
    let old_refs: Vec<String> =
        sqlx::query_scalar("SELECT object_id FROM post_media WHERE post_id=$1")
            .bind(&id)
            .fetch_all(&mut *tx)
            .await?;
    sqlx::query("DELETE FROM post_media WHERE post_id=$1")
        .bind(&id)
        .execute(&mut *tx)
        .await?;
    if !d.media_refs.is_empty() {
        crate::media::attach_to_post(&mut tx, &a.id, &id, &d.media_refs).await?;
    }
    let checked = public
        && !(s.settings.allow_development_fixtures && s.settings.moderation.provider == "none");
    let status = if checked {
        "pending_moderation"
    } else if public {
        "development_fixture"
    } else {
        "published"
    };
    // A public edit keeps the published version until its check passes.
    let previous = (checked && social::published(&old)).then(|| {
        let mut m = Map::new();
        m.insert("header".into(), old.header.clone());
        m.insert("signature".into(), json!(social::signature_of(&old)));
        m.insert(
            "notice_signature".into(),
            json!(social::notice_signature_of(&old)),
        );
        m.insert("payload".into(), old.payload.clone());
        m.insert("wrapped_key".into(), social::wrapped_of(&old));
        m.insert("labels".into(), social::labels_of(&old));
        m.insert(
            "moderation".into(),
            old.moderation.clone().unwrap_or(Value::Null),
        );
        m.insert("status".into(), json!(old.status));
        m.insert("revision".into(), json!(old.revision));
        m.insert("media_refs".into(), json!(old_refs));
        m
    });
    let previous = match previous {
        None => None,
        Some(mut m) => {
            m.insert("settings".into(), settings_snapshot(&mut tx, &id).await?);
            Some(Value::Object(m))
        }
    };
    let p: Post = sqlx::query_as("UPDATE posts SET header=$2,signature=$3,notice_signature=$4,payload=$5,wrapped_key=$6,epoch_id=$7,status=$8,revision=$9,updated_at=now(),previous=$10,labels=NULL,moderation=NULL WHERE id=$1 RETURNING *")
        .bind(&id)
        .bind(hd)
        .bind(&d.signature)
        .bind(&d.notice_signature)
        .bind(&d.payload)
        .bind(d.wrapped_key.as_ref())
        .bind(hd["epoch_id"].as_str())
        .bind(status)
        .bind(old.revision + 1)
        .bind(previous)
        .fetch_one(&mut *tx)
        .await?;
    sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('post.updated',$1)")
        .bind(&id)
        .execute(&mut *tx)
        .await?;
    after_write(&mut tx, &p, &d.invites, true).await?;
    store_settings(&mut tx, &p, &settings).await?;
    tx.commit().await?;
    if p.status == "pending_moderation" {
        let (status, moderation) = crate::moderation_flow::moderate_post(&s, &p.id).await?;
        return Ok(Json(
            json!({"id":p.id,"status":status,"moderation":moderation,"revision":p.revision}),
        ));
    }
    Ok(Json(
        json!({"id":p.id,"status":p.status,"revision":p.revision}),
    ))
}

/// id, post_id, kind, title, created_at, seen
type NoticeRow = (String, String, String, Option<String>, DateTime<Utc>, bool);

/// Recent in-app notices: `{notices:[{id, post_id, kind, title, created_at, seen}]}`.
async fn notices(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let rows: Vec<NoticeRow> = sqlx::query_as("SELECT id,post_id,kind,title,created_at,seen_at IS NOT NULL FROM item_notices WHERE account_id=$1 AND created_at>now()-interval '30 days' ORDER BY created_at DESC LIMIT 50")
        .bind(&a.id).fetch_all(&s.pool).await?;
    Ok(Json(
        json!({"notices":rows.into_iter().map(|(id,post_id,kind,title,at,seen)|json!({"id":id,"post_id":post_id,"kind":kind,"title":title,"created_at":at.to_rfc3339(),"seen":seen})).collect::<Vec<_>>()}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Seen {
    ids: Vec<String>,
}

async fn notices_seen(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Seen>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if d.ids.len() > 100 {
        return Err(ApiError::invalid("invalid_request"));
    }
    for id in &d.ids {
        opaque_id(id)?;
    }
    let n = sqlx::query("UPDATE item_notices SET seen_at=now() WHERE account_id=$1 AND id=ANY($2) AND seen_at IS NULL")
        .bind(&a.id)
        .bind(&d.ids)
        .execute(&s.pool)
        .await?
        .rows_affected();
    Ok(Json(json!({"seen":n})))
}

/// Delete sign-up answers 30 days after their event ended (maintenance).
pub async fn expire_answers(tx: &mut PgConnection) -> Result<u64> {
    Ok(sqlx::query(
        "UPDATE event_rsvps SET answers=NULL,answers_expire_at=NULL WHERE answers_expire_at<now()",
    )
    .execute(tx)
    .await?
    .rows_affected())
}

/// Delete notices older than 30 days (maintenance).
pub async fn expire_notices(tx: &mut PgConnection) -> Result<u64> {
    Ok(
        sqlx::query("DELETE FROM item_notices WHERE created_at<now()-interval '30 days'")
            .execute(tx)
            .await?
            .rows_affected(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn event(extra: Value) -> Value {
        let start = Utc::now() + Duration::days(3);
        let mut e = json!({"title":"Picnic","text":"Bring food","starts_at":start.to_rfc3339(),"ends_at":(start+Duration::hours(3)).to_rfc3339(),"timezone":"Europe/Berlin","place":{"address":"Tempelhofer Feld, Berlin","lat_e6":52_473_000,"lon_e6":13_401_000}});
        for (k, v) in extra.as_object().unwrap() {
            if v.is_null() {
                e.as_object_mut().unwrap().remove(k);
            } else {
                e[k] = v.clone();
            }
        }
        e
    }

    #[test]
    fn an_event_needs_an_address_or_for_online_events_a_link() {
        assert!(valid_public("event", &event(json!({})), &[]).is_ok());
        let no_place = event(json!({"place":null}));
        assert_eq!(
            valid_public("event", &no_place, &[]).unwrap_err().detail,
            "address_required"
        );
        let blank = event(json!({"place":{"address":"  "}}));
        assert_eq!(
            valid_public("event", &blank, &[]).unwrap_err().detail,
            "address_required"
        );
        let online = event(json!({"place":null,"online":{"url":"https://meet.example.org/x"}}));
        assert!(valid_public("event", &online, &[]).is_ok());
        let no_link = event(json!({"place":null,"online":{"url":"http://insecure.example.org"}}));
        assert_eq!(
            valid_public("event", &no_link, &[]).unwrap_err().detail,
            "online_link_required"
        );
        let both = event(json!({"online":{"url":"https://meet.example.org/x"}}));
        assert!(valid_public("event", &both, &[]).is_err());
    }

    #[test]
    fn event_times_must_make_sense() {
        let past = Utc::now() - Duration::days(2);
        let over = event(
            json!({"starts_at":past.to_rfc3339(),"ends_at":(past+Duration::hours(1)).to_rfc3339()}),
        );
        assert!(valid_public("event", &over, &[]).is_err());
        let s = Utc::now() + Duration::days(1);
        let backwards = event(
            json!({"starts_at":s.to_rfc3339(),"ends_at":(s-Duration::hours(1)).to_rfc3339()}),
        );
        assert!(valid_public("event", &backwards, &[]).is_err());
        let no_tz = event(json!({"timezone":null}));
        assert!(valid_public("event", &no_tz, &[]).is_err());
    }

    #[test]
    fn external_links_and_project_links_are_https_only() {
        let ext = event(json!({"external":{"url":"https://lu.ma/abc"}}));
        assert!(valid_public("event", &ext, &[]).is_ok());
        let bad = event(json!({"external":{"url":"javascript:alert(1)"}}));
        assert!(valid_public("event", &bad, &[]).is_err());
        let p = json!({"title":"Garden","text":"Raised beds","links":[{"url":"https://example.org","label":"Site"}],"interests":["gardening"]});
        assert!(valid_public("project", &p, &[]).is_ok());
        let p = json!({"title":"Garden","text":"","links":[{"url":"ftp://example.org"}]});
        assert!(valid_public("project", &p, &[]).is_err());
        let p = json!({"title":"","text":"x"});
        assert!(valid_public("project", &p, &[]).is_err());
    }

    #[test]
    fn the_text_check_sees_everything_the_user_typed() {
        let t = moderation_text(&event(json!({"external":{"url":"https://lu.ma/abc"}})));
        for part in [
            "Picnic",
            "Bring food",
            "Tempelhofer Feld",
            "https://lu.ma/abc",
        ] {
            assert!(t.contains(part), "{part}");
        }
    }
}

#[cfg(test)]
mod header_tests {
    use super::*;

    #[test]
    fn a_key_commitment_is_optional_and_only_on_private_headers() {
        let keys = header_keys("post");
        let mut h = json!({"v":1,"post_id":"p","author_id":"a","parent_id":null,"root_id":"p",
            "visibility":"private","epoch_id":"e","payload_digest":"d","key_digest":"k"});
        assert!(
            header_exact(&h, &keys),
            "legacy header without a commitment"
        );
        h["key_commitment"] = json!(STANDARD.encode([3u8; 32]));
        assert!(header_exact(&h, &keys));
        h["key_commitment"] = json!(STANDARD.encode([3u8; 16]));
        assert!(!header_exact(&h, &keys), "wrong length");
        h["key_commitment"] = json!(7);
        assert!(!header_exact(&h, &keys), "not a string");
        h["key_commitment"] = json!(STANDARD.encode([3u8; 32]));
        h["visibility"] = json!("public");
        assert!(!header_exact(&h, &keys), "public posts have no key");
        h["visibility"] = json!("private");
        h["extra"] = json!(1);
        assert!(!header_exact(&h, &keys), "unknown key");
    }
}
