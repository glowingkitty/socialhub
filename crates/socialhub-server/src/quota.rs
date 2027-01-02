//! Monthly and daily posting quotas per plan, and the launch promo (docs/specs/subscriptions.md).
//!
//! The numbers live in `Limits::quotas` (`SOCIALHUB_LIMITS`, `limits.rs`). A post or upload is
//! charged inside its own transaction, after the account row is locked, so concurrent requests
//! cannot both take the last unit and a failed request leaves nothing counted. Periods follow
//! `AppState::now` (the development clock shifts them in tests).
use crate::{
    error::{ApiError, Result},
    limits::{Allowance, ChatFiles, Metric, Plan},
    security::current,
    state::{Account, AppState},
};
use axum::{extract::State, http::HeaderMap, routing::get, Json, Router};
use chrono::{DateTime, Datelike, Duration, NaiveDate, Utc};
use serde_json::{json, Value};
use sqlx::PgConnection;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/me/quota", get(mine))
        .route("/me/limits", get(my_limits))
}

/// The current quota month and UTC day, and when each ends. The month is the UTC calendar
/// month, or with a paid subscription the monthly anniversary of its billing anchor
/// (docs/specs/subscriptions.md "Billing months"; also for yearly plans).
struct Periods {
    month: NaiveDate,
    month_end: DateTime<Utc>,
    day: NaiveDate,
    day_end: DateTime<Utc>,
}
/// When the UTC calendar month of `now` ends.
pub fn calendar_month_end(now: DateTime<Utc>) -> DateTime<Utc> {
    periods(now, None).month_end
}
fn periods(now: DateTime<Utc>, anchor: Option<DateTime<Utc>>) -> Periods {
    let day = now.date_naive();
    if let Some(anchor) = anchor {
        let (start, end) = crate::billing::machine::anniversary_month(anchor, now);
        let midnight = day.and_hms_opt(0, 0, 0).unwrap_or_default().and_utc();
        return Periods {
            month: start.date_naive(),
            month_end: end,
            day,
            day_end: midnight + Duration::days(1),
        };
    }
    let month = day.with_day(1).unwrap_or(day);
    let next_month = if month.month() == 12 {
        NaiveDate::from_ymd_opt(month.year() + 1, 1, 1)
    } else {
        NaiveDate::from_ymd_opt(month.year(), month.month() + 1, 1)
    }
    .unwrap_or(month);
    let midnight = |d: NaiveDate| d.and_hms_opt(0, 0, 0).unwrap_or_default().and_utc();
    Periods {
        month,
        month_end: midnight(next_month),
        day,
        day_end: midnight(day + Duration::days(1)),
    }
}

/// What this person may send in chats; `None` while that doesn't follow the plan.
pub async fn chat_files(
    c: &mut PgConnection,
    s: &AppState,
    a: &Account,
) -> Result<Option<ChatFiles>> {
    let Some(files) = s.settings.limits.chat_files_by_plan else {
        return Ok(None);
    };
    let free = effective_plan(c, s, a).await?.0 == Plan::Free;
    Ok(Some(if free { files.guest } else { files.paid }))
}

/// Encrypted bytes this person sent since midnight UTC, files deleted meanwhile included.
pub async fn uploaded_today(c: &mut PgConnection, account: &str) -> Result<i64> {
    let day = Utc::now()
        .date_naive()
        .and_time(chrono::NaiveTime::MIN)
        .and_utc();
    Ok(sqlx::query_scalar("SELECT ((SELECT coalesce(sum(size),0) FROM attachments WHERE owner_id=$1 AND created_at>=$2 AND purpose NOT IN ('contact','sticker')) + (SELECT coalesce(sum(size),0) FROM media_objects WHERE owner_id=$1 AND created_at>=$2))::bigint")
        .bind(account)
        .bind(day)
        .fetch_one(&mut *c)
        .await?)
}

/// Refuses a file that would go over the plan's day (429 `daily_files_limit`).
pub fn check_chat_files_day(files: Option<ChatFiles>, sent: i64, adding: i64) -> Result<()> {
    match files.and_then(|f| f.day_bytes) {
        Some(day) if (sent + adding) as u64 > day => Err(ApiError::new(429, "daily_files_limit")
            .with(json!({"limit": day, "left": day.saturating_sub(sent as u64)}))),
        _ => Ok(()),
    }
}

/// `GET /me/limits`: what this person can do with the plan in force, guests included, for the
/// apps' notes at a real limit. Names only what follows the plan (nothing while Guest and Plus is off).
async fn my_limits(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = crate::security::current_device(&s, &h).await?;
    let limits = &s.settings.limits;
    if limits.group_members_by_plan.is_none() && limits.chat_files_by_plan.is_none() {
        return Ok(Json(json!({})));
    }
    let mut c = s.pool.acquire().await?;
    let free = effective_plan(&mut c, &s, &a).await?.0 == Plan::Free;
    let mut out = json!({"free": free, "plus": {}});
    if let Some(sizes) = limits.group_members_by_plan {
        out["group_members"] = json!(if free { sizes.guest } else { sizes.paid });
        out["plus"]["group_members"] = json!(sizes.paid);
    }
    if let Some(files) = limits.chat_files_by_plan {
        let own = if free { files.guest } else { files.paid };
        out["file_bytes"] = json!(own.file_bytes);
        out["plus"]["file_bytes"] = json!(files.paid.file_bytes);
        if let Some(day) = own.day_bytes {
            let sent = uploaded_today(&mut c, &a.id).await? as u64;
            out["files_day_bytes"] = json!(day);
            out["files_left_today"] = json!(day.saturating_sub(sent));
        }
    }
    Ok(Json(out))
}

/// Most members of a group started by `starter`. A plan that ends removes nobody: a larger group
/// stays as it is and only can't grow.
pub async fn group_capacity(c: &mut PgConnection, s: &AppState, starter: &str) -> Result<usize> {
    let limits = &s.settings.limits;
    let Some(sizes) = limits.group_members_by_plan else {
        return Ok(limits.group_members);
    };
    let account: Option<Account> = sqlx::query_as("SELECT * FROM accounts WHERE id=$1")
        .bind(starter)
        .fetch_optional(&mut *c)
        .await?;
    Ok(match account {
        Some(a) if effective_plan(c, s, &a).await?.0 != Plan::Free => sizes.paid,
        Some(_) => sizes.guest,
        // Its account is gone: the size every group had before.
        None => limits.group_members,
    })
}

/// The plan that decides an account's quotas: its own, or an active promo grant if higher. The
/// second value is when that promo ends.
pub async fn effective_plan(
    c: &mut PgConnection,
    s: &AppState,
    a: &Account,
) -> Result<(Plan, Option<DateTime<Utc>>)> {
    let own = Plan::from_column(&a.plan);
    let promo: Option<DateTime<Utc>> = sqlx::query_scalar(
        "SELECT expires_at FROM promo_grants WHERE account_id=$1 AND expires_at>$2",
    )
    .bind(&a.id)
    .bind(s.now())
    .fetch_optional(&mut *c)
    .await?;
    let gift = s.settings.limits.promo.plan;
    Ok(match promo {
        Some(until) if gift > own => (gift, Some(until)),
        _ => (own, None),
    })
}

/// Count `amount` of each metric for the account. Over a cap (when quotas are enforced) the
/// request fails with 429 `quota_<metric>`, `Retry-After` and `{limit, left, period,
/// resets_at}`; the caller's transaction then rolls every count back.
pub async fn charge(
    c: &mut PgConnection,
    s: &AppState,
    a: &Account,
    items: &[(Metric, u64)],
) -> Result<()> {
    charge_at(c, s, a, items, None).await.map(|_| ())
}

/// One count taken from one period: what a scheduled post gives back when it moves or goes.
pub struct Charged {
    pub metric: Metric,
    pub period: &'static str,
    pub start: NaiveDate,
    pub amount: u64,
}

/// [`charge`] for the day and month that contain `at` (a scheduled post's posting time; owner,
/// 23 Dec 2026), or now. Returns what was counted. A full future day fails with 429
/// `scheduled_day_full` and `{day, limit, left, period}`, since waiting doesn't help there:
/// another day does.
pub async fn charge_at(
    c: &mut PgConnection,
    s: &AppState,
    a: &Account,
    items: &[(Metric, u64)],
    at: Option<DateTime<Utc>>,
) -> Result<Vec<Charged>> {
    if a.anonymous() {
        // A guest's files have their own day (`check_chat_files_day`); nothing else is a guest's to use up.
        if s.settings.limits.chat_files_by_plan.is_some()
            && at.is_none()
            && items.iter().all(|(m, _)| *m == Metric::UploadBytes)
        {
            return Ok(vec![]);
        }
        return Err(ApiError::new(403, "account_required"));
    }
    let q = &s.settings.limits.quotas;
    let (plan, _) = effective_plan(c, s, a).await?;
    let quota = q.plan(plan);
    let now = s.now();
    let when = at.unwrap_or(now);
    let p = periods(when, crate::billing::month_anchor(c, &a.id).await?);
    let mut charged = Vec::new();
    for &(metric, amount) in items {
        if amount == 0 {
            continue;
        }
        let allowance = quota.get(metric);
        for (period, start, limit, end) in [
            ("month", p.month, allowance.month, p.month_end),
            ("day", p.day, allowance.day, p.day_end),
        ] {
            let used: i64 = sqlx::query_scalar(
                "INSERT INTO quota_usage(account_id,metric,period,period_start,used) VALUES($1,$2,$3,$4,$5)
                 ON CONFLICT (account_id,metric,period,period_start) DO UPDATE SET used=quota_usage.used+EXCLUDED.used
                 RETURNING used",
            )
            .bind(&a.id)
            .bind(metric.name())
            .bind(&period[..1])
            .bind(start)
            .bind(amount as i64)
            .fetch_one(&mut *c)
            .await?;
            if let Some(limit) = limit.filter(|l| q.enabled && used as u64 > *l) {
                if limit == 0 && !plan.publishes() {
                    // Free has none of this at all (photos, videos): the upgrade sheet, not a
                    // "come back tomorrow".
                    return Err(plan_required(metric.name()));
                }
                let before = (used as u64).saturating_sub(amount);
                let left = limit.saturating_sub(before);
                if at.is_some() {
                    return Err(ApiError::new(429, "scheduled_day_full").with(json!({
                        "plan": plan.name(), "quota": metric.name(), "period": period,
                        "day": p.day.to_string(), "month_start": p.month.to_string(),
                        "limit": limit, "left": left, "resets_at": end.to_rfc3339(),
                    })));
                }
                return Err(ApiError::new(429, metric.code())
                    .retry_after((end - now).num_seconds().max(1) as u64)
                    .with(json!({
                        "plan": plan.name(), "period": period, "limit": limit,
                        "left": left, "resets_at": end.to_rfc3339(),
                    })));
            }
            charged.push(Charged {
                metric,
                period: &period[..1],
                start,
                amount,
            });
        }
    }
    Ok(charged)
}

/// Remember what a scheduled post took, replacing what it had.
pub async fn keep_scheduled_charges(
    c: &mut PgConnection,
    post: &str,
    account: &str,
    charged: &[Charged],
) -> Result<()> {
    sqlx::query("DELETE FROM scheduled_post_charges WHERE post_id=$1")
        .bind(post)
        .execute(&mut *c)
        .await?;
    for item in charged {
        sqlx::query(
            "INSERT INTO scheduled_post_charges(post_id,account_id,metric,period,period_start,amount)
             VALUES($1,$2,$3,$4,$5,$6)",
        )
        .bind(post)
        .bind(account)
        .bind(item.metric.name())
        .bind(item.period)
        .bind(item.start)
        .bind(item.amount as i64)
        .execute(&mut *c)
        .await?;
    }
    Ok(())
}

/// Give back what a scheduled post took from its day and month (moved, deleted, or posted now
/// instead), and return what that was. Posts scheduled before this was kept give back nothing:
/// they were counted when they were made.
pub async fn refund_scheduled(c: &mut PgConnection, post: &str) -> Result<Vec<(Metric, u64)>> {
    let rows: Vec<(String, String, String, NaiveDate, i64)> = sqlx::query_as(
        "DELETE FROM scheduled_post_charges WHERE post_id=$1
         RETURNING account_id,metric,period,period_start,amount",
    )
    .bind(post)
    .fetch_all(&mut *c)
    .await?;
    let mut items: Vec<(Metric, u64)> = Vec::new();
    for (account, metric, period, start, amount) in rows {
        sqlx::query(
            "UPDATE quota_usage SET used=GREATEST(used-$5,0)
              WHERE account_id=$1 AND metric=$2 AND period=$3 AND period_start=$4",
        )
        .bind(&account)
        .bind(&metric)
        .bind(&period)
        .bind(start)
        .bind(amount)
        .execute(&mut *c)
        .await?;
        if period == "d" {
            if let Some(m) = Metric::ALL.into_iter().find(|m| m.name() == metric) {
                items.push((m, amount.max(0) as u64));
            }
        }
    }
    Ok(items)
}

/// 402 `plan_required`: publishing needs Plus or higher (docs/specs/subscriptions.md, owner
/// decisions 14 Dec 2026). The clients open the upgrade sheet for it.
pub fn plan_required(what: &str) -> ApiError {
    ApiError::new(402, "plan_required").with(json!({"needs": "plus", "for": what}))
}

/// Refuse publishing (`what`: post, event, project, community) for a plan that cannot publish,
/// when quotas are enforced. Returns the plan in force.
pub async fn require_publishing(
    c: &mut PgConnection,
    s: &AppState,
    a: &Account,
    what: &str,
) -> Result<Plan> {
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let (plan, _) = effective_plan(c, s, a).await?;
    if s.settings.limits.quotas.enabled && !plan.publishes() {
        return Err(plan_required(what));
    }
    Ok(plan)
}

/// Bytes the account stores now: media objects and chat attachments that have not expired.
pub async fn stored_bytes(c: &mut PgConnection, account: &str) -> Result<u64> {
    let used: Option<i64> = sqlx::query_scalar(
        "SELECT ((SELECT COALESCE(SUM(size),0) FROM media_objects WHERE owner_id=$1 AND status<>'expired')
               + (SELECT COALESCE(SUM(size),0) FROM attachments WHERE owner_id=$1 AND status<>'expired'))::BIGINT",
    )
    .bind(account)
    .fetch_one(&mut *c)
    .await?;
    Ok(used.unwrap_or(0).max(0) as u64)
}

/// Refuse an upload of `adding` bytes that would take the account over its plan's storage cap
/// (429 `quota_storage`; nothing is deleted, freeing space or a higher plan lets it through).
pub async fn check_storage(
    c: &mut PgConnection,
    s: &AppState,
    a: &Account,
    adding: u64,
) -> Result<()> {
    let q = &s.settings.limits.quotas;
    let (plan, _) = effective_plan(c, s, a).await?;
    let Some(cap) = q.plan(plan).storage_bytes else {
        return Ok(());
    };
    let used = stored_bytes(c, &a.id).await?;
    if q.enabled && used.saturating_add(adding) > cap {
        return Err(ApiError::new(429, "quota_storage").with(json!({
            "plan": plan.name(), "limit": cap, "used": used, "left": cap.saturating_sub(used),
        })));
    }
    Ok(())
}

/// The upload-time AI check (`POST /media/ai-check`) of a public draft's item costs as much as
/// checking it at posting, so it takes the item's public media units at once (a photo
/// `photo_units`, a video `video_units`) and remembers the object in `quota_prepaid`. Checking the same object again is
/// free. Returns false when it was already counted.
pub async fn prepay_check(
    c: &mut PgConnection,
    s: &AppState,
    a: &Account,
    manifest: &Value,
) -> Result<bool> {
    let Some(object) = manifest["object_id"].as_str() else {
        return Ok(false);
    };
    let video = manifest["mime"]
        .as_str()
        .is_some_and(|t| t.starts_with("video/"));
    let q = &s.settings.limits.quotas;
    let metric = Metric::PublicMedia;
    let amount = if video { q.video_units } else { q.photo_units };
    let fresh = sqlx::query(
        "INSERT INTO quota_prepaid(object_id,account_id,metric,amount) VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING",
    )
    .bind(object)
    .bind(&a.id)
    .bind(metric.name())
    .bind(amount as i64)
    .execute(&mut *c)
    .await?
    .rows_affected()
        == 1;
    if fresh {
        charge(c, s, a, &[(metric, amount)]).await?;
    }
    Ok(fresh)
}

/// At posting: items of the public payload already counted by `prepay_check` are taken off
/// `usage` (and their prepaid rows used up).
pub async fn take_prepaid(
    c: &mut PgConnection,
    account: &str,
    payload: &Value,
    usage: &mut [(Metric, u64)],
) -> Result<()> {
    let ids: Vec<String> = payload["media"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|m| m["object_id"].as_str().map(str::to_owned))
        .collect();
    if ids.is_empty() {
        return Ok(());
    }
    let taken: Vec<(String, i64)> = sqlx::query_as(
        "DELETE FROM quota_prepaid WHERE account_id=$1 AND object_id=ANY($2) RETURNING metric,amount",
    )
    .bind(account)
    .bind(&ids)
    .fetch_all(&mut *c)
    .await?;
    for (metric, amount) in taken {
        if let Some(entry) = usage.iter_mut().find(|(m, _)| m.name() == metric) {
            entry.1 = entry.1.saturating_sub(amount.max(0) as u64);
        }
    }
    Ok(())
}

/// How much of each quota is left, as the composer shows it.
pub async fn status(c: &mut PgConnection, s: &AppState, a: &Account) -> Result<Value> {
    let q = &s.settings.limits.quotas;
    let (plan, promo_until) = effective_plan(c, s, a).await?;
    let quota = q.plan(plan);
    let p = periods(s.now(), crate::billing::month_anchor(c, &a.id).await?);
    let rows: Vec<(String, String, i64)> = sqlx::query_as(
        "SELECT metric,period,used FROM quota_usage WHERE account_id=$1 AND ((period='m' AND period_start=$2) OR (period='d' AND period_start=$3))",
    )
    .bind(&a.id)
    .bind(p.month)
    .bind(p.day)
    .fetch_all(&mut *c)
    .await?;
    let used = |metric: Metric, period: &str| {
        rows.iter()
            .find(|(m, k, _)| m == metric.name() && k == period)
            .map(|r| r.2.max(0) as u64)
            .unwrap_or(0)
    };
    let mut quotas = serde_json::Map::new();
    for metric in Metric::ALL {
        let Allowance { month, day } = quota.get(metric);
        let entry = |limit: Option<u64>, period: &str, end: DateTime<Utc>| {
            limit.map(|l| {
                let u = used(metric, period);
                json!({"limit": l, "used": u, "left": l.saturating_sub(u), "resets_at": end.to_rfc3339()})
            })
        };
        quotas.insert(
            metric.name().into(),
            json!({"month": entry(month, "m", p.month_end), "day": entry(day, "d", p.day_end)}),
        );
    }
    let stored = stored_bytes(c, &a.id).await?;
    Ok(json!({
        "plan": plan.name(),
        "publishes": plan.publishes(),
        "storage": {"limit": quota.storage_bytes, "used": stored,
                    "left": quota.storage_bytes.map(|l| l.saturating_sub(stored))},
        "event_days": quota.event_days,
        "own_plan": crate::limits::Plan::from_column(&a.plan).name(),
        "promo_until": promo_until.map(|t| t.to_rfc3339()),
        "enforced": q.enabled,
        "units": {"photo": q.photo_units, "video": q.video_units},
        "quotas": quotas,
    }))
}

async fn mine(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    // Guests cannot post, so they have no posting quota.
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let mut c = s.pool.acquire().await?;
    Ok(Json(status(&mut c, &s, &a).await?))
}

/// Inside the signup transaction (an email was just verified): take one launch-promo slot if
/// any is left. The counter row is locked by the `UPDATE`, so concurrent signups cannot both
/// take the last slot; a failed signup rolls its slot back.
pub async fn grant_launch_promo(c: &mut PgConnection, s: &AppState, account: &str) -> Result<bool> {
    let promo = &s.settings.limits.promo;
    if promo.slots == 0 || promo.days == 0 {
        return Ok(false);
    }
    let taken: Option<i32> = sqlx::query_scalar(
        "UPDATE promo_counters SET granted=granted+1 WHERE name='launch' AND granted<$1 RETURNING granted",
    )
    .bind(i32::try_from(promo.slots).unwrap_or(i32::MAX))
    .fetch_optional(&mut *c)
    .await?;
    if taken.is_none() {
        return Ok(false);
    }
    let now = s.now();
    sqlx::query(
        "INSERT INTO promo_grants(account_id,granted_at,expires_at) VALUES($1,$2,$3) ON CONFLICT DO NOTHING",
    )
    .bind(account)
    .bind(now)
    .bind(now + Duration::days(promo.days.into()))
    .execute(&mut *c)
    .await?;
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn periods_are_utc_calendar_months_and_days() {
        let at = |s: &str| DateTime::parse_from_rfc3339(s).unwrap().with_timezone(&Utc);
        let p = periods(at("2026-12-31T23:59:00Z"), None);
        assert_eq!(p.month.to_string(), "2026-12-01");
        assert_eq!(p.month_end, at("2027-01-01T00:00:00Z"));
        assert_eq!(p.day_end, at("2027-01-01T00:00:00Z"));
        let p = periods(at("2026-02-14T08:00:00Z"), None);
        assert_eq!(p.month.to_string(), "2026-02-01");
        assert_eq!(p.month_end, at("2026-03-01T00:00:00Z"));
        assert_eq!(p.day.to_string(), "2026-02-14");
    }

    #[test]
    fn subscribers_count_months_from_their_billing_anchor() {
        let at = |s: &str| DateTime::parse_from_rfc3339(s).unwrap().with_timezone(&Utc);
        let p = periods(at("2027-01-03T09:00:00Z"), Some(at("2026-12-14T10:30:00Z")));
        assert_eq!(p.month.to_string(), "2026-12-14");
        assert_eq!(p.month_end, at("2027-01-14T10:30:00Z"));
        assert_eq!(p.day.to_string(), "2027-01-03");
        assert_eq!(p.day_end, at("2027-01-04T00:00:00Z"));
    }
}
