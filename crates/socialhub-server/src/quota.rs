//! Monthly and daily posting quotas per plan, and the launch promo (docs/specs/subscriptions.md).
//!
//! The numbers live in `Limits::quotas` (`SOCIALHUB_LIMITS`, `limits.rs`). A post or upload is
//! charged inside its own transaction, after the account row is locked, so concurrent requests
//! cannot both take the last unit and a failed request leaves nothing counted. Periods follow
//! `AppState::now` (the development clock shifts them in tests).
use crate::{
    error::{ApiError, Result},
    limits::{Allowance, Metric, Plan},
    security::current,
    state::{Account, AppState},
};
use axum::{extract::State, http::HeaderMap, routing::get, Json, Router};
use chrono::{DateTime, Datelike, Duration, NaiveDate, Utc};
use serde_json::{json, Value};
use sqlx::PgConnection;

pub fn router() -> Router<AppState> {
    Router::new().route("/me/quota", get(mine))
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
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let q = &s.settings.limits.quotas;
    let (plan, _) = effective_plan(c, s, a).await?;
    let quota = q.plan(plan);
    let now = s.now();
    let p = periods(now, crate::billing::month_anchor(c, &a.id).await?);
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
                let before = (used as u64).saturating_sub(amount);
                return Err(ApiError::new(429, metric.code())
                    .retry_after((end - now).num_seconds().max(1) as u64)
                    .with(json!({
                        "plan": plan.name(), "period": period, "limit": limit,
                        "left": limit.saturating_sub(before), "resets_at": end.to_rfc3339(),
                    })));
            }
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
    Ok(json!({
        "plan": plan.name(),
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
