//! Who can join an event, and the rush guard against floods of new guests
//! (docs/specs/events-projects.md "Who can join, and the rush guard").
//!
//! Every join of an event takes the lock on the event's `event_joining` row, so parallel
//! requests count one after the other. Joins by new guests are logged by account and the log
//! outlives leaving, so join/leave/join neither frees a place nor counts twice.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::{current, opaque_id},
    state::{Account, AppState},
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use chrono::{DateTime, Duration, Utc};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sqlx::PgConnection;

pub const WHO: [&str; 2] = ["everyone", "plus"];
/// Requests one "accept all" or "decline all" may name; a host with more repeats it.
pub const MAX_DECISIONS: usize = 5_000;

/// The rush guard's numbers (`limits.event_guard`).
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct EventGuard {
    /// A guest profile younger than this is a new guest.
    pub new_guest_hours: i64,
    /// New guests let into one event per window before the others wait.
    pub new_guests: i32,
    pub window_minutes: i64,
    /// "Accept all" doubles an event's number up to this.
    pub max_new_guests: i32,
    /// The host hears of waiting guests at once, then at most this often per event.
    pub notice_minutes: i64,
}
impl Default for EventGuard {
    fn default() -> Self {
        Self {
            new_guest_hours: 24,
            new_guests: 20,
            window_minutes: 60,
            max_new_guests: 1_000,
            notice_minutes: 60,
        }
    }
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/events/{id}/joining", get(joining).put(joining_put))
        .route("/events/{id}/attendees/decide", post(decide_all))
}

#[derive(sqlx::FromRow, Clone, Default)]
pub(crate) struct Joining {
    pub who: String,
    pub allowance: Option<i32>,
    pub counted_from: Option<DateTime<Utc>>,
    pub rush_until: Option<DateTime<Utc>>,
    pub reopened_at: Option<DateTime<Utc>>,
    pub notified_at: Option<DateTime<Utc>>,
}
impl Joining {
    /// Whether people declined all at once may ask again.
    pub fn reopened(&self, now: DateTime<Utc>) -> bool {
        self.who != "plus" && self.reopened_at.is_none_or(|t| t <= now)
    }
}
const COLUMNS: &str = "who,allowance,counted_from,rush_until,reopened_at,notified_at";

/// The event's row, locked until the transaction ends.
pub(crate) async fn lock(tx: &mut PgConnection, post: &str) -> Result<Joining> {
    sqlx::query("INSERT INTO event_joining(post_id)VALUES($1) ON CONFLICT DO NOTHING")
        .bind(post)
        .execute(&mut *tx)
        .await?;
    Ok(sqlx::query_as(&format!(
        "SELECT {COLUMNS} FROM event_joining WHERE post_id=$1 FOR UPDATE"
    ))
    .bind(post)
    .fetch_one(&mut *tx)
    .await?)
}

async fn read(c: &mut PgConnection, post: &str) -> Result<Joining> {
    Ok(sqlx::query_as(&format!(
        "SELECT {COLUMNS} FROM event_joining WHERE post_id=$1"
    ))
    .bind(post)
    .fetch_optional(&mut *c)
    .await?
    .unwrap_or_else(|| Joining {
        who: WHO[0].into(),
        ..Joining::default()
    }))
}

pub(crate) async fn who(c: &mut PgConnection, post: &str) -> Result<String> {
    Ok(read(c, post).await?.who)
}

/// May `a` join under the event's setting? People with Plus and guests the host has met always.
pub(crate) fn may_join(s: &AppState, a: &Account, met: bool, joining: &Joining) -> Result<()> {
    if joining.who == "plus" && !met && crate::state::paid(&s.settings, a).is_err() {
        return Err(ApiError::new(403, "event_plus_only"));
    }
    Ok(())
}

/// Counts this join and says whether it waits for the host. Only guests the host has not met and
/// whose profile is new are counted. Call with the event locked.
pub(crate) async fn must_wait(
    tx: &mut PgConnection,
    s: &AppState,
    post: &str,
    a: &Account,
    met: bool,
    joining: &Joining,
) -> Result<bool> {
    let guard = &s.settings.limits.event_guard;
    let now = s.now();
    if !a.anonymous() || met || a.created_at <= now - Duration::hours(guard.new_guest_hours) {
        return Ok(false);
    }
    let window = now - Duration::minutes(guard.window_minutes);
    let since = joining.counted_from.map_or(window, |t| t.max(window));
    // Joining again counts again only once the earlier join no longer does.
    let let_in: bool = sqlx::query_scalar(
        "INSERT INTO event_guest_joins AS j(post_id,account_id,joined_at)VALUES($1,$2,$3)
         ON CONFLICT(post_id,account_id) DO UPDATE SET joined_at=CASE WHEN j.joined_at>$4 THEN j.joined_at ELSE excluded.joined_at END
         RETURNING let_in",
    )
    .bind(post)
    .bind(&a.id)
    .bind(now)
    .bind(since)
    .fetch_one(&mut *tx)
    .await?;
    let joins: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM event_guest_joins WHERE post_id=$1 AND joined_at>$2",
    )
    .bind(post)
    .bind(since)
    .fetch_one(&mut *tx)
    .await?;
    let rush = joins > i64::from(joining.allowance.unwrap_or(guard.new_guests));
    if rush {
        sqlx::query("UPDATE event_joining SET rush_until=$2 WHERE post_id=$1")
            .bind(post)
            .bind(now + Duration::minutes(guard.window_minutes))
            .execute(&mut *tx)
            .await?;
    }
    // Someone let in before the rush who left and comes back does not wait.
    if let_in {
        return Ok(false);
    }
    if rush || joining.rush_until.is_some_and(|t| t > now) {
        return Ok(true);
    }
    sqlx::query("UPDATE event_guest_joins SET let_in=true WHERE post_id=$1 AND account_id=$2")
        .bind(post)
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    Ok(false)
}

/// A new guest waits because of a rush: tell the host now, or let the worker do it once the
/// time since the last notice has passed. Returns the number to push after the commit.
pub(crate) async fn announce(
    tx: &mut PgConnection,
    s: &AppState,
    post: &str,
    host: &str,
    joining: &Joining,
) -> Result<Option<i64>> {
    let every = Duration::minutes(s.settings.limits.event_guard.notice_minutes);
    if joining.notified_at.is_some_and(|t| t > s.now() - every) {
        sqlx::query("UPDATE event_joining SET notice_due=true WHERE post_id=$1")
            .bind(post)
            .execute(&mut *tx)
            .await?;
        return Ok(None);
    }
    Ok(Some(notice(tx, s, post, host).await?))
}

async fn waiting(c: &mut PgConnection, post: &str) -> Result<i64> {
    Ok(sqlx::query_scalar(
        "SELECT count(*) FROM event_rsvps WHERE post_id=$1 AND status='going' AND approval='pending'",
    )
    .bind(post)
    .fetch_one(&mut *c)
    .await?)
}

/// The host's in-app notice with the number of people waiting (an unseen earlier one goes).
async fn notice(tx: &mut PgConnection, s: &AppState, post: &str, host: &str) -> Result<i64> {
    let count = waiting(tx, post).await?;
    sqlx::query("DELETE FROM item_notices WHERE account_id=$1 AND post_id=$2 AND kind='rush' AND seen_at IS NULL")
        .bind(host)
        .bind(post)
        .execute(&mut *tx)
        .await?;
    if count > 0 {
        sqlx::query(
            "INSERT INTO item_notices(id,account_id,post_id,kind,count)VALUES($1,$2,$3,'rush',$4)",
        )
        .bind(uuid::Uuid::new_v4().to_string())
        .bind(host)
        .bind(post)
        .bind(i32::try_from(count).unwrap_or(i32::MAX))
        .execute(&mut *tx)
        .await?;
    }
    sqlx::query("UPDATE event_joining SET notified_at=$2,notice_due=false WHERE post_id=$1")
        .bind(post)
        .bind(s.now())
        .execute(&mut *tx)
        .await?;
    Ok(count)
}

/// Worker: the notices that are due, and joins nobody counts any more. Returns how many hosts
/// were told.
pub async fn maintain(s: &AppState) -> Result<usize> {
    let guard = &s.settings.limits.event_guard;
    let now = s.now();
    let mut tx = s.pool.begin().await?;
    let due: Vec<(String, String)> = sqlx::query_as(
        "SELECT j.post_id,p.author_id FROM event_joining j JOIN posts p ON p.id=j.post_id
         WHERE j.notice_due AND j.notified_at<=$1 ORDER BY j.notified_at LIMIT 500 FOR UPDATE OF j SKIP LOCKED",
    )
    .bind(now - Duration::minutes(guard.notice_minutes))
    .fetch_all(&mut *tx)
    .await?;
    let mut told = vec![];
    for (post, host) in due {
        let count = notice(&mut tx, s, &post, &host).await?;
        if count > 0 {
            told.push((post, host, count));
        }
    }
    sqlx::query("DELETE FROM event_guest_joins WHERE joined_at<$1")
        .bind(
            now - Duration::hours(guard.new_guest_hours) - Duration::minutes(guard.window_minutes),
        )
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    for (post, host, count) in &told {
        crate::notifications::event_rush(s, post, host, *count);
    }
    Ok(told.len())
}

/// The host's event, or an error for everyone else.
async fn hosted(c: &mut PgConnection, id: &str, account: &str) -> Result<crate::social::Post> {
    let p = crate::gatherings::readable(c, id, account, "event").await?;
    if p.author_id != account {
        return Err(ApiError::new(403, "host_only"));
    }
    Ok(p)
}

fn view(joining: &Joining, waiting: i64, now: DateTime<Utc>) -> Value {
    json!({
        "who": joining.who,
        "waiting": waiting,
        "rush_until": joining.rush_until.filter(|t| *t > now).map(|t| t.to_rfc3339()),
    })
}

/// The host's settings: `{who, waiting, rush_until}`.
async fn joining(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    hosted(&mut c, &id, &a.id).await?;
    let j = read(&mut c, &id).await?;
    let n = waiting(&mut c, &id).await?;
    Ok(Json(view(&j, n, s.now())))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Who {
    who: String,
}

/// Change who can join, at any time. Nobody who is in, or already waits, is removed.
async fn joining_put(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<Who>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    hosted(&mut tx, &id, &a.id).await?;
    lock(&mut tx, &id).await?;
    set_who(&mut tx, &id, &d.who, s.now()).await?;
    let j = read(&mut tx, &id).await?;
    let n = waiting(&mut tx, &id).await?;
    tx.commit().await?;
    Ok(Json(view(&j, n, s.now())))
}

/// Opening an event to everyone again also lets people declined all at once ask again.
pub(crate) async fn set_who(
    tx: &mut PgConnection,
    post: &str,
    who: &str,
    now: DateTime<Utc>,
) -> Result<()> {
    if !WHO.contains(&who) {
        return Err(ApiError::invalid("invalid_joining"));
    }
    sqlx::query("INSERT INTO event_joining AS j(post_id,who)VALUES($1,$2) ON CONFLICT(post_id) DO UPDATE SET who=excluded.who,reopened_at=CASE WHEN j.who='plus' AND excluded.who='everyone' THEN $3 ELSE j.reopened_at END")
        .bind(post)
        .bind(who)
        .bind(now)
        .execute(&mut *tx)
        .await?;
    Ok(())
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Decisions {
    /// Exactly the requests the host saw.
    accounts: Vec<String>,
    decision: String,
    /// Change who can join in the same step.
    #[serde(default)]
    who: Option<String>,
}

/// Accept or decline all requests the host saw: `{decided, joining}`. Requests that came
/// meanwhile, were withdrawn or already decided are left alone.
async fn decide_all(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<Decisions>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !crate::gatherings::APPROVAL.contains(&d.decision.as_str()) {
        return Err(ApiError::invalid("invalid_decision"));
    }
    if d.accounts.is_empty() || d.accounts.len() > MAX_DECISIONS {
        return Err(ApiError::invalid("invalid_request"));
    }
    for id in &d.accounts {
        opaque_id(id)?;
    }
    let guard = &s.settings.limits.event_guard;
    let now = s.now();
    let accept = d.decision == "accepted";
    let mut tx = s.pool.begin().await?;
    let p = hosted(&mut tx, &id, &a.id).await?;
    let j = lock(&mut tx, &id).await?;
    let decided: Vec<String> = sqlx::query_scalar("UPDATE event_rsvps SET approval=$3,declined_in_bulk=$4,updated_at=now() WHERE post_id=$1 AND account_id=ANY($2) AND status='going' AND approval='pending' RETURNING account_id")
        .bind(&id)
        .bind(&d.accounts)
        .bind(&d.decision)
        .bind(!accept)
        .fetch_all(&mut *tx)
        .await?;
    if !decided.is_empty() {
        let title = (p.visibility == "public")
            .then(|| p.payload["title"].as_str())
            .flatten();
        sqlx::query("INSERT INTO item_notices(id,account_id,post_id,kind,title) SELECT gen_random_uuid()::text,x,$2,$3,$4 FROM unnest($1::text[]) x")
            .bind(&decided)
            .bind(&id)
            .bind(&d.decision)
            .bind(title)
            .execute(&mut *tx)
            .await?;
        if accept {
            // The host knows about this rush: count anew, and let twice as many in.
            let allowance = j
                .allowance
                .unwrap_or(guard.new_guests)
                .saturating_mul(2)
                .min(guard.max_new_guests.max(guard.new_guests));
            sqlx::query("UPDATE event_joining SET allowance=$2,counted_from=$3,rush_until=NULL WHERE post_id=$1")
                .bind(&id)
                .bind(allowance)
                .bind(now)
                .execute(&mut *tx)
                .await?;
        } else {
            // They may ask again once the rush is over, at the earliest a window from now.
            let window = now + Duration::minutes(guard.window_minutes);
            sqlx::query("UPDATE event_joining SET reopened_at=$2 WHERE post_id=$1")
                .bind(&id)
                .bind(j.rush_until.map_or(window, |t| t.max(window)))
                .execute(&mut *tx)
                .await?;
        }
    }
    if let Some(who) = &d.who {
        set_who(&mut tx, &id, who, now).await?;
    }
    let left = waiting(&mut tx, &id).await?;
    if left == 0 {
        sqlx::query("UPDATE event_joining SET notice_due=false WHERE post_id=$1")
            .bind(&id)
            .execute(&mut *tx)
            .await?;
    }
    let j = read(&mut tx, &id).await?;
    tx.commit().await?;
    Ok(Json(
        json!({"decided":decided,"joining":view(&j, left, now)}),
    ))
}
