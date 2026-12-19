//! Check-ins: "I'm here" at events, and the notification of a space check-in
//! (docs/specs/check-ins.md).
//!
//! - **Event check-in**: one row per account (`event_checkins`), written only when the person taps
//!   "I'm here", valid from 15 minutes before the event's start until its end, then dropped. A
//!   sub-event checks in to its parent. The list of who is here goes only to accounts checked in to
//!   the same event, and holds only public (listed) profiles with their public directory fields:
//!   never a position.
//! - **Space check-in**: the server never stores one and never learns which spaces anyone saved.
//!   The check-in travels in the sender's sealed peer cards. When the sender opts in to notify, its
//!   device seals a preview to each audience device and the server passes it on as a background
//!   push; the recipient's app decides on the device whether to show it (only when that space is
//!   saved there).
use crate::{
    api::{ApiJson, ApiQuery as Query},
    apns,
    error::{ApiError, Result},
    limits::{ClientIp, Window},
    notifications::{check_previews, device_label, sealed_for, Previews, MAX_PREVIEWS},
    security::{current, current_device, opaque_id},
    state::AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, post, put},
    Json, Router,
};
use chrono::{DateTime, Duration, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::PgConnection;
use std::collections::HashSet;

/// Check-in opens this long before the start.
pub const EARLY_MINUTES: i64 = 15;
/// An event window the client sends ends at most this far ahead (like an event's length).
pub const MAX_CLIENT_DAYS: i64 = 31;
/// At most this many people in one "here now" list.
pub const MAX_LISTED: i64 = 200;
/// At most this many people get one space check-in notification.
pub const MAX_NOTIFY_PEOPLE: usize = 200;
/// Space check-in notifications per account: 3 an hour, 12 a day.
const NOTIFY_WINDOW: Window = Window::new(None, Some(3), Some(12));
/// Event check-ins per account: 30 an hour.
const CHECKIN_WINDOW: Window = Window::new(None, Some(30), None);
const MAX_EVENT_ID: usize = 80;

pub fn router() -> Router<AppState> {
    Router::new()
        .route(
            "/events/{id}/checkin",
            put(checkin_put).delete(checkin_delete),
        )
        .route("/events/{id}/checkins", get(checkins_list))
        .route("/me/checkin", get(own))
        .route("/push/recipient-keys/people", get(people_keys))
        .route("/checkins/notify", post(notify))
}

/// An event id: an account event or community listing (UUID), or an event bundled in the apps
/// (`40c3`, `40c3-<session>`): lower-case letters, digits and dashes.
pub fn valid_event_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= MAX_EVENT_ID
        && id
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
}

/// Whether `now` is inside the check-in window of an event from `start` to `end`.
pub fn open_at(start: DateTime<Utc>, end: DateTime<Utc>, now: DateTime<Utc>) -> bool {
    now >= start - Duration::minutes(EARLY_MINUTES) && now < end
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CheckinBody {
    /// Only for events whose time the server can't read (private or bundled in the apps).
    #[serde(default)]
    starts_at: Option<DateTime<Utc>>,
    #[serde(default)]
    ends_at: Option<DateTime<Utc>>,
}

/// The event a check-in belongs to (the parent of a sub-event) and its time, when the server
/// knows it. `Err(unavailable)` when the reader can't see the event.
async fn resolve(
    c: &mut PgConnection,
    id: &str,
    reader: &str,
) -> Result<(String, Option<(DateTime<Utc>, DateTime<Utc>)>)> {
    let mut id = id.to_owned();
    // A parent is at most one level up; the loop also covers a listing whose parent is a post.
    for _ in 0..2 {
        if crate::community_catalog::is_event_id(&id) {
            // `parent_id` exists only once conferences are imported; read it through the row.
            let row: Option<(DateTime<Utc>, DateTime<Utc>, Option<String>)> = sqlx::query_as(
                "SELECT e.starts_at, e.ends_at,
                        coalesce(to_jsonb(e)->>'parent_id', e.payload::jsonb->>'parent_event_id')
                   FROM community_events e
                  WHERE e.id=$1 AND e.hidden_at IS NULL",
            )
            .bind(&id)
            .fetch_optional(&mut *c)
            .await?;
            let (start, end, parent) = row.ok_or_else(ApiError::unavailable)?;
            match parent {
                Some(parent) if parent != id => id = parent,
                _ => return Ok((id, Some((start, end)))),
            }
        } else if opaque_id(&id).is_ok() {
            let p = crate::gatherings::readable(c, &id, reader, "event").await?;
            if let Some(parent) = p.payload["parent_event_id"].as_str() {
                if parent != id && valid_event_id(parent) {
                    id = parent.to_owned();
                    continue;
                }
            }
            let window: Option<(DateTime<Utc>, DateTime<Utc>)> =
                sqlx::query_as("SELECT starts_at, ends_at FROM event_index WHERE post_id=$1")
                    .bind(&id)
                    .fetch_optional(&mut *c)
                    .await?;
            return Ok((id, window));
        } else {
            // Bundled in the apps: the client knows the time.
            return Ok((id, None));
        }
    }
    Ok((id, None))
}

/// The account's active event check-in.
async fn active(c: &mut PgConnection, account: &str, now: DateTime<Utc>) -> Result<Option<Value>> {
    let row: Option<(String, DateTime<Utc>)> = sqlx::query_as(
        "SELECT event_id, ends_at FROM event_checkins WHERE account_id=$1 AND ends_at>$2",
    )
    .bind(account)
    .bind(now)
    .fetch_optional(&mut *c)
    .await?;
    Ok(row.map(|(event, ends)| json!({"event_id": event, "ends_at": ends})))
}

/// "I'm here": checks in to the event (its parent for a sub-event) until it ends. One event at a
/// time: an earlier check-in elsewhere ends.
async fn checkin_put(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(body): ApiJson<CheckinBody>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !valid_event_id(&id) {
        return Err(ApiError::invalid("invalid_event"));
    }
    crate::limits::check_actor(
        &s,
        &a,
        &ip,
        "checkin",
        &CHECKIN_WINDOW,
        &Window::default(),
        "checkin_rate_limited",
    )
    .await?;
    let now = s.now();
    let mut c = s.pool.acquire().await?;
    let (event, known) = resolve(&mut c, &id, &a.id).await?;
    let (start, end) = match (known, body.starts_at, body.ends_at) {
        (Some(window), _, _) => window,
        (None, Some(start), Some(end))
            if end > start && end <= now + Duration::days(MAX_CLIENT_DAYS) =>
        {
            (start, end)
        }
        _ => return Err(ApiError::invalid("event_time_required")),
    };
    if !open_at(start, end, now) {
        return Err(ApiError::new(409, "checkin_closed"));
    }
    sqlx::query(
        "INSERT INTO event_checkins(account_id,event_id,checked_in_at,ends_at) VALUES($1,$2,$3,$4)
         ON CONFLICT (account_id) DO UPDATE SET event_id=excluded.event_id,
           checked_in_at=CASE WHEN event_checkins.event_id=excluded.event_id AND event_checkins.ends_at>$3
                              THEN event_checkins.checked_in_at ELSE excluded.checked_in_at END,
           ends_at=excluded.ends_at",
    )
    .bind(&a.id)
    .bind(&event)
    .bind(now)
    .bind(end)
    .execute(&mut *c)
    .await?;
    Ok(Json(json!({"event_id": event, "ends_at": end})))
}

/// "I left": ends the check-in at this event (or at the parent of this sub-event).
async fn checkin_delete(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !valid_event_id(&id) {
        return Err(ApiError::invalid("invalid_event"));
    }
    let mut c = s.pool.acquire().await?;
    let event = match resolve(&mut c, &id, &a.id).await {
        Ok((event, _)) => event,
        // The event may be gone already; the own row still goes.
        Err(_) => id,
    };
    sqlx::query("DELETE FROM event_checkins WHERE account_id=$1 AND event_id=$2")
        .bind(&a.id)
        .bind(&event)
        .execute(&mut *c)
        .await?;
    Ok(Json(json!({"ok": true})))
}

async fn own(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    Ok(Json(
        json!({"checkin": active(&mut c, &a.id, s.now()).await?}),
    ))
}

/// Who else is checked in at the event: only for accounts checked in there themselves, only
/// public (listed) profiles, people the viewer met first. `{"people": [entry + "met"], "count"}`;
/// `count` includes people without a public profile.
async fn checkins_list(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !valid_event_id(&id) {
        return Err(ApiError::invalid("invalid_event"));
    }
    let now = s.now();
    let mut c = s.pool.acquire().await?;
    let event = match resolve(&mut c, &id, &a.id).await {
        Ok((event, _)) => event,
        Err(_) => return Err(ApiError::new(403, "not_checked_in")),
    };
    let mine = active(&mut c, &a.id, now).await?;
    if mine.as_ref().and_then(|m| m["event_id"].as_str()) != Some(event.as_str()) {
        return Err(ApiError::new(403, "not_checked_in"));
    }
    let count: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM event_checkins WHERE event_id=$1 AND ends_at>$2 AND account_id<>$3",
    )
    .bind(&event)
    .bind(now)
    .bind(&a.id)
    .fetch_one(&mut *c)
    .await?;
    drop(c);
    let people = crate::directory::checked_in(&s, &a.id, &event, now, MAX_LISTED).await?;
    Ok(Json(
        json!({"event_id": event, "people": people, "count": count}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PeopleKeysQuery {
    /// Comma-separated account ids.
    people: String,
    /// The calling device, left out of the answer.
    #[serde(default)]
    device: Option<String>,
}

/// The ids among `wanted` that are active connections of `owner`.
async fn connected(c: &mut PgConnection, owner: &str, wanted: &[String]) -> Result<Vec<String>> {
    Ok(sqlx::query_scalar(
        "SELECT peer_id FROM connections WHERE owner_id=$1 AND active AND peer_id=ANY($2)
           AND NOT EXISTS (SELECT 1 FROM account_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=peer_id)
                                                          OR (b.blocker_id=peer_id AND b.blocked_id=$1))",
    )
    .bind(owner)
    .bind(wanted)
    .fetch_all(&mut *c)
    .await?)
}

fn people_list(raw: &str) -> Result<Vec<String>> {
    let ids: Vec<String> = raw
        .split(',')
        .filter(|p| !p.is_empty())
        .map(str::to_owned)
        .collect::<HashSet<_>>()
        .into_iter()
        .collect();
    if ids.is_empty() || ids.len() > MAX_NOTIFY_PEOPLE {
        return Err(ApiError::invalid("invalid_people"));
    }
    for id in &ids {
        opaque_id(id)?;
    }
    Ok(ids)
}

/// The notification keys of the given people's devices, only those who are active connections
/// of the caller (a space check-in's audience). `{"devices": [{device_id, account_id, public_key}]}`.
async fn people_keys(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<PeopleKeysQuery>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let device = device_label(q.device.as_deref())?.unwrap_or_default();
    let wanted = people_list(&q.people)?;
    let mut c = s.pool.acquire().await?;
    let accounts = connected(&mut c, &a.id, &wanted).await?;
    let rows: Vec<(String, String, String)> = sqlx::query_as(
        "SELECT device_id, account_id, public_key FROM notification_keys
          WHERE account_id=ANY($1) AND device_id<>$2 ORDER BY account_id, created_at DESC LIMIT $3",
    )
    .bind(&accounts)
    .bind(&device)
    .bind(MAX_PREVIEWS as i64)
    .fetch_all(&mut *c)
    .await?;
    let devices: Vec<Value> = rows
        .into_iter()
        .map(|(device_id, account_id, public_key)| {
            json!({"device_id": device_id, "account_id": account_id, "public_key": public_key})
        })
        .collect();
    Ok(Json(json!({"devices": devices})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct NotifyBody {
    people: Vec<String>,
    previews: Previews,
}

/// A space check-in notification: each listed connection's Apple devices with a preview get a
/// background push carrying only their sealed preview; the app shows a local notification only
/// when that space is saved on the device. Nothing is stored. Answers `{"sent": n}`.
async fn notify(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<NotifyBody>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    check_previews(Some(&d.previews))?;
    if d.people.is_empty() || d.people.len() > MAX_NOTIFY_PEOPLE {
        return Err(ApiError::invalid("invalid_people"));
    }
    for id in &d.people {
        opaque_id(id)?;
    }
    crate::limits::check_actor(
        &s,
        &a,
        &ip,
        "checkin-notify",
        &NOTIFY_WINDOW,
        &Window::default(),
        "checkin_notify_rate_limited",
    )
    .await?;
    let mut c = s.pool.acquire().await?;
    let accounts = connected(&mut c, &a.id, &d.people).await?;
    drop(c);
    let topic = apns::alert_topic(&s).to_owned();
    let mut sent = 0;
    for account in accounts {
        let push = apns::Push {
            kind: "space_checkin",
            push_type: "background",
            topic: &topic,
            payload: &Value::Null,
            expiration: None,
            collapse: None,
        };
        let outcomes = apns::push_each(&s, apns::Table::Alert, &account, &push, |device| {
            sealed_for(&d.previews, device.device_id.as_deref()).map(|sealed| {
                json!({"aps": {"content-available": 1}, "kind": "space_checkin", "sealed": sealed})
            })
        })
        .await
        // A push that could not go out (no APNs key, a bad token) never fails the check-in.
        .unwrap_or_default();
        sent += outcomes.iter().filter(|(_, o)| o.ok).count();
    }
    Ok(Json(json!({"sent": sent})))
}

/// Drops check-ins of events that ended (the worker's maintenance pass).
pub async fn expire(tx: &mut PgConnection, now: DateTime<Utc>) -> Result<u64> {
    Ok(sqlx::query("DELETE FROM event_checkins WHERE ends_at<=$1")
        .bind(now)
        .execute(tx)
        .await?
        .rows_affected())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn event_ids_are_uuids_or_bundled_slugs() {
        assert!(valid_event_id("40c3"));
        assert!(valid_event_id("40c3-67fc59ed-a487-5e7c-97bf-1a508a460e10"));
        assert!(!valid_event_id(""));
        assert!(!valid_event_id("40C3"));
        assert!(!valid_event_id("a/b"));
        assert!(!valid_event_id(&"a".repeat(81)));
    }

    #[test]
    fn the_window_opens_fifteen_minutes_early_and_closes_at_the_end() {
        let start = DateTime::parse_from_rfc3339("2026-12-27T10:00:00Z")
            .unwrap()
            .with_timezone(&Utc);
        let end = start + Duration::hours(2);
        assert!(!open_at(start, end, start - Duration::minutes(16)));
        assert!(open_at(start, end, start - Duration::minutes(15)));
        assert!(open_at(start, end, start + Duration::hours(1)));
        assert!(!open_at(start, end, end));
    }
}
