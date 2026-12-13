//! Community opt-in and transient moderation. The review endpoint never writes a submission.
use crate::{
    api::ApiJson,
    community,
    error::{ApiError, Result},
    moderation::{self, Image, Outcome},
    security, AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{post, put},
    Json, Router,
};
use base64::{
    engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD},
    Engine,
};
use chrono::{DateTime, Datelike, NaiveDate, Timelike, Utc};
use hmac::{Hmac, Mac};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::Sha256;
use sqlx::{FromRow, PgConnection};

const MINUTE_CAP: i64 = 10;
const DAILY_CAP: i64 = 100;
const MONTHLY_CAP: i64 = 250;
const IMAGE_BYTES: usize = 2 * 1024 * 1024;

#[derive(Default, FromRow)]
struct Policy {
    enabled: bool,
    cloud_scope: Option<String>,
    cloud_rules: String,
    review_version: i64,
}

async fn policy(conn: &mut PgConnection, id: &str, lock: bool) -> Result<Policy> {
    let sql = if lock {
        "SELECT enabled,cloud_scope,cloud_rules,review_version FROM community_moderation_policies WHERE community_id=$1 FOR SHARE"
    } else {
        "SELECT enabled,cloud_scope,cloud_rules,review_version FROM community_moderation_policies WHERE community_id=$1"
    };
    Ok(sqlx::query_as(sql)
        .bind(id)
        .fetch_optional(conn)
        .await?
        .unwrap_or_else(|| Policy {
            enabled: true,
            ..Default::default()
        }))
}

fn available(s: &AppState) -> bool {
    let m = &s.settings.moderation;
    s.settings.community_cloud_review
        && (s.settings.development || s.settings.identifier_key.is_some())
        && ((s.settings.development && m.provider == "mock")
            || (m.provider == "jev"
                && m.images
                && m.typesafe_api_key.is_some()
                && (s.settings.development
                    || m.typesafe_url == "https://api.typesafe.ai/v1/systemone")))
}

pub(crate) async fn policy_view(
    conn: &mut PgConnection,
    s: &AppState,
    id: &str,
    viewer: Option<&str>,
) -> Result<Value> {
    let p = policy(conn, id, false).await?;
    let acknowledged = if let (Some(a), Some(_)) = (viewer, &p.cloud_scope) {
        accepted(conn, id, a, p.review_version).await?
    } else {
        false
    };
    Ok(json!({
        "tier": if p.cloud_scope.is_some() { "cloud_review" } else if p.enabled { "on_device_only" } else { "off" },
        "scope": p.cloud_scope, "rules": p.cloud_rules, "version": p.review_version,
        "acknowledged": acknowledged, "cloud_available": available(s), "provider": "TypeSafe Jev"
    }))
}

pub(crate) fn router() -> Router<AppState> {
    Router::new()
        .route("/communities/{id}/moderation", put(update))
        .route(
            "/communities/{id}/moderation/acknowledge",
            post(acknowledge),
        )
        .route("/chats/{id}/community-cloud-check", post(check))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Update {
    tier: String,
    scope: Option<String>,
    #[serde(default)]
    rules: String,
    version: i64,
}

async fn update(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Update>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let c = community::community(&mut tx, &id, true).await?;
    community::require_admin(&mut tx, &c, &a.id).await?;
    let rules = d.rules.trim();
    let (enabled, scope) = match (d.tier.as_str(), d.scope.as_deref()) {
        ("off" | "on_device_only", None) if rules.is_empty() => (d.tier != "off", None),
        ("cloud_review", Some(scope @ ("images" | "images_and_text")))
            if !rules.is_empty() && rules.chars().count() <= 2000 =>
        {
            if !available(&s) {
                return Err(ApiError::new(503, "community_cloud_unavailable"));
            }
            (true, Some(scope))
        }
        _ => return Err(ApiError::invalid("invalid_community_review_policy")),
    };
    let p = policy(&mut tx, &id, false).await?;
    if p.review_version != d.version {
        return Err(ApiError::new(409, "community_review_policy_changed"));
    }
    if p.enabled != enabled || p.cloud_scope.as_deref() != scope || p.cloud_rules != rules {
        sqlx::query("INSERT INTO community_moderation_policies(community_id,enabled,cloud_scope,cloud_rules,review_version)
          VALUES ($1,$2,$3,$4,1) ON CONFLICT(community_id) DO UPDATE SET enabled=excluded.enabled,
          cloud_scope=excluded.cloud_scope,cloud_rules=excluded.cloud_rules,review_version=community_moderation_policies.review_version+1")
            .bind(&id).bind(enabled).bind(scope).bind(rules).execute(&mut *tx).await?;
    }
    let view = policy_view(&mut tx, &s, &id, Some(&a.id)).await?;
    tx.commit().await?;
    Ok(Json(view))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Acknowledgment {
    version: i64,
}

pub(crate) async fn check_join(
    conn: &mut PgConnection,
    id: &str,
    version: Option<i64>,
) -> Result<()> {
    let p = policy(conn, id, true).await?;
    if p.cloud_scope.is_some() && version != Some(p.review_version) {
        return Err(ApiError::new(
            409,
            "community_cloud_acknowledgment_required",
        ));
    }
    Ok(())
}

pub(crate) async fn acknowledge_active(
    conn: &mut PgConnection,
    id: &str,
    account: &str,
    version: i64,
) -> Result<()> {
    let p = policy(conn, id, true).await?;
    if p.cloud_scope.is_none() || p.review_version != version {
        return Err(ApiError::new(409, "community_review_policy_changed"));
    }
    if sqlx::query(
        "UPDATE community_members SET cloud_review_version=$3
        WHERE community_id=$1 AND account_id=$2 AND state='active'",
    )
    .bind(id)
    .bind(account)
    .bind(version)
    .execute(conn)
    .await?
    .rows_affected()
        != 1
    {
        return Err(ApiError::unavailable());
    }
    Ok(())
}

async fn acknowledge(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Acknowledgment>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    acknowledge_active(&mut tx, &id, &a.id, d.version).await?;
    tx.commit().await?;
    Ok(Json(json!({"acknowledged":true})))
}

async fn accepted(conn: &mut PgConnection, id: &str, account: &str, version: i64) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM community_members
        WHERE community_id=$1 AND account_id=$2 AND state='active' AND cloud_review_version=$3)",
    )
    .bind(id)
    .bind(account)
    .bind(version)
    .fetch_one(conn)
    .await?)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Submission {
    version: i64,
    packet_digest: String,
    #[serde(default)]
    images: Vec<String>,
    text: Option<String>,
}

enum Item {
    Image(Image),
    Text(String),
}

impl Item {
    fn kind(&self) -> &'static str {
        match self {
            Self::Image(_) => "image",
            Self::Text(_) => "text",
        }
    }
}

impl Submission {
    fn items(self, scope: &str) -> Result<Vec<Item>> {
        if self.images.len() > 10
            || self.text.as_ref().is_some_and(|t| {
                scope != "images_and_text" || t.trim().is_empty() || t.chars().count() > 8000
            })
        {
            return Err(ApiError::invalid("invalid_community_cloud_submission"));
        }
        let mut items = Vec::new();
        if let Some(text) = self.text {
            items.push(Item::Text(text));
        }
        for raw in self.images {
            let bytes = STANDARD
                .decode(raw)
                .map_err(|_| ApiError::invalid("invalid_community_cloud_image"))?;
            if bytes.len() > IMAGE_BYTES {
                return Err(ApiError::invalid("invalid_community_cloud_image"));
            }
            let image = moderation::community_image(&bytes)
                .ok_or_else(|| ApiError::invalid("invalid_community_cloud_image"))?;
            items.push(Item::Image(image));
        }
        Ok(items)
    }
}

struct Decision {
    outcome: Outcome,
    category: &'static str,
    input_tokens: Option<i64>,
    cost: i64,
}

trait Provider {
    fn model(&self) -> &str;
    async fn review(&self, rules: &str, item: Item) -> Decision;
}

struct Jev<'a>(&'a moderation::ModerationSettings);

impl Provider for Jev<'_> {
    fn model(&self) -> &str {
        if self.0.provider == "mock" {
            "mock"
        } else {
            &self.0.typesafe_model
        }
    }

    async fn review(&self, rules: &str, item: Item) -> Decision {
        let (text, image) = match item {
            Item::Image(image) => (None, Some(image)),
            Item::Text(text) => (Some(text), None),
        };
        let report = moderation::community_decision(self.0, rules, text, image).await;
        let (outcome, category, tokens) = report.unwrap_or((Outcome::Review, "unavailable", None));
        Decision {
            outcome,
            category,
            input_tokens: tokens,
            cost: if self.0.provider == "mock" {
                0
            } else {
                tokens.unwrap_or(0) * 42_000
            },
        }
    }
}

async fn reserve(conn: &mut PgConnection, id: &str, now: DateTime<Utc>, count: i64) -> Result<()> {
    if count == 0 {
        return Ok(());
    }
    let day = now.date_naive().and_hms_opt(0, 0, 0).unwrap().and_utc();
    let month = day.with_day(1).unwrap();
    let floor = now - chrono::Duration::minutes(1);
    let (minute, daily, monthly): (i64, i64, i64) = sqlx::query_as(
        "SELECT COALESCE(sum(checks) FILTER(WHERE minute>=$2),0),
         COALESCE(sum(checks) FILTER(WHERE minute>=$3),0), COALESCE(sum(checks),0)
         FROM community_cloud_quota WHERE community_id=$1 AND minute>=$4",
    )
    .bind(id)
    .bind(floor.with_second(0).unwrap().with_nanosecond(0).unwrap())
    .bind(day)
    .bind(month)
    .fetch_one(&mut *conn)
    .await?;
    limit(minute, daily, monthly, count)?;
    sqlx::query("INSERT INTO community_cloud_quota(community_id,minute,checks)
        VALUES ($1,date_trunc('minute',$2::timestamptz),$3)
        ON CONFLICT(community_id,minute) DO UPDATE SET checks=community_cloud_quota.checks+excluded.checks")
        .bind(id).bind(now).bind(count as i32).execute(conn).await?;
    Ok(())
}

fn limit(minute: i64, day: i64, month: i64, count: i64) -> Result<()> {
    let detail = if month + count > MONTHLY_CAP {
        "community_cloud_monthly_cap"
    } else if day + count > DAILY_CAP {
        "community_cloud_daily_cap"
    } else if minute + count > MINUTE_CAP {
        "community_cloud_rate_limited"
    } else {
        return Ok(());
    };
    Err(ApiError::new(429, detail))
}

async fn record(
    conn: &mut PgConnection,
    id: &str,
    day: NaiveDate,
    kind: &str,
    model: &str,
    d: &Decision,
) -> Result<()> {
    sqlx::query("INSERT INTO community_cloud_cost
      (community_id,day,kind,model,category,checks,images,input_tokens,unpriced_checks,cost_picodollars)
      VALUES($1,$2,$3,$4,$5,1,$6,$7,$8,$9)
      ON CONFLICT(community_id,day,kind,model,category) DO UPDATE SET
      checks=community_cloud_cost.checks+1,images=community_cloud_cost.images+excluded.images,
      input_tokens=community_cloud_cost.input_tokens+excluded.input_tokens,
      unpriced_checks=community_cloud_cost.unpriced_checks+excluded.unpriced_checks,
      cost_picodollars=community_cloud_cost.cost_picodollars+excluded.cost_picodollars")
        .bind(id).bind(day).bind(kind).bind(model).bind(d.category)
        .bind(i64::from(kind == "image")).bind(d.input_tokens.unwrap_or(0))
        .bind(i64::from(d.input_tokens.is_none())).bind(d.cost).execute(conn).await?;
    Ok(())
}

fn receipt_mac(s: &AppState, subject: &Value) -> Result<Hmac<Sha256>> {
    let key = s
        .settings
        .identifier_key
        .as_deref()
        .or(s.settings.development.then_some("test-cloud-receipt"))
        .ok_or_else(|| ApiError::new(503, "community_cloud_unavailable"))?;
    let mut mac = Hmac::<Sha256>::new_from_slice(key.as_bytes()).expect("HMAC accepts any key");
    mac.update(b"socialhub-community-cloud-receipt-v1");
    mac.update(&serde_json::to_vec(subject).expect("receipt JSON"));
    Ok(mac)
}

async fn check(
    State(s): State<AppState>,
    Path(chat): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Submission>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    security::opaque_id(&chat)?;
    let mut tx = s.pool.begin().await?;
    let id: String = sqlx::query_scalar(
        "SELECT c.community_id FROM conversations c
        JOIN conversation_members m ON m.conversation_id=c.id AND m.account_id=$2 AND m.active
        WHERE c.id=$1 AND c.community_id IS NOT NULL",
    )
    .bind(&chat)
    .bind(&a.id)
    .fetch_optional(&mut *tx)
    .await?
    .ok_or_else(ApiError::unavailable)?;
    community::community(&mut tx, &id, true).await?;
    let p = policy(&mut tx, &id, false).await?;
    let scope = p.cloud_scope.as_deref().ok_or_else(ApiError::unavailable)?;
    if !available(&s) {
        return Err(ApiError::new(503, "community_cloud_unavailable"));
    }
    if d.version != p.review_version || !accepted(&mut tx, &id, &a.id, p.review_version).await? {
        return Err(ApiError::new(
            409,
            "community_cloud_acknowledgment_required",
        ));
    }
    let digest = d.packet_digest.clone();
    if digest.len() != 64 || !digest.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(ApiError::invalid("invalid_community_cloud_submission"));
    }
    let items = d.items(scope)?;
    let now = Utc::now();
    reserve(&mut tx, &id, now, items.len() as i64).await?;
    tx.commit().await?;

    let provider = Jev(&s.settings.moderation);
    for item in items {
        // Keep the disclosed policy current across an external call. A policy change waits
        // for its current request and may then prevent any remaining checks in the message.
        let mut tx = s.pool.begin().await?;
        let current = policy(&mut tx, &id, true).await?;
        if current.cloud_scope != p.cloud_scope
            || current.review_version != p.review_version
            || !accepted(&mut tx, &id, &a.id, p.review_version).await?
        {
            return Err(ApiError::new(409, "community_review_policy_changed"));
        }
        let kind = item.kind();
        let decision = provider.review(&p.cloud_rules, item).await;
        record(
            &mut tx,
            &id,
            now.date_naive(),
            kind,
            provider.model(),
            &decision,
        )
        .await?;
        tx.commit().await?;
        match decision.outcome {
            Outcome::Allow => {}
            Outcome::Block => return Err(ApiError::new(422, "community_cloud_blocked")),
            Outcome::Review => return Err(ApiError::new(422, "community_cloud_not_cleared")),
        }
    }
    let expiration = (Utc::now() + chrono::Duration::minutes(15)).timestamp();
    let mac = receipt_mac(
        &s,
        &json!([chat, a.id, p.review_version, digest, expiration]),
    )?;
    Ok(Json(
        json!({"receipt":format!("{expiration}.{}", URL_SAFE_NO_PAD.encode(mac.finalize().into_bytes()))}),
    ))
}

pub(crate) async fn enforce(
    conn: &mut PgConnection,
    s: &AppState,
    id: &str,
    chat: &str,
    account: &str,
    packet: &Value,
    receipt: Option<&str>,
) -> Result<()> {
    let p = policy(conn, id, true).await?;
    if p.cloud_scope.is_none() {
        return Ok(());
    }
    if !accepted(conn, id, account, p.review_version).await? {
        return Err(ApiError::new(
            409,
            "community_cloud_acknowledgment_required",
        ));
    }
    let invalid = || ApiError::new(409, "community_cloud_receipt_required");
    let (time, signature) = receipt
        .filter(|r| r.len() < 100)
        .and_then(|r| r.split_once('.'))
        .ok_or_else(invalid)?;
    let expiration: i64 = time.parse().map_err(|_| invalid())?;
    if expiration < Utc::now().timestamp() {
        return Err(invalid());
    }
    let signature = URL_SAFE_NO_PAD.decode(signature).map_err(|_| invalid())?;
    receipt_mac(
        s,
        &json!([
            chat,
            account,
            p.review_version,
            security::digest(packet),
            expiration
        ]),
    )?
    .verify_slice(&signature)
    .map_err(|_| invalid())?;
    Ok(())
}

pub(crate) async fn cloud_enabled(conn: &mut PgConnection, id: &str) -> Result<bool> {
    Ok(policy(conn, id, true).await?.cloud_scope.is_some())
}

/// The account send lock is already held, so albums and sends from different devices
/// use the same budget and a rolled-back relay send consumes no media allowance.
pub(crate) async fn reserve_media(
    conn: &mut PgConnection,
    id: &str,
    account: &str,
    count: i32,
    now: DateTime<Utc>,
) -> Result<()> {
    if count == 0 {
        return Ok(());
    }
    if !(1..=10).contains(&count) {
        return Err(ApiError::invalid("invalid_community_media_count"));
    }
    let p = policy(conn, id, true).await?;
    if p.enabled || p.cloud_scope.is_some() {
        let eligible: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM community_members WHERE community_id=$1
            AND account_id=$2 AND state='active' AND (role IN ('owner','admin') OR admitted_at <= $3))",
        ).bind(id).bind(account).bind(now - chrono::Duration::days(1)).fetch_one(&mut *conn).await?;
        if !eligible {
            return Err(ApiError::new(403, "community_media_wait"));
        }
    }
    let (burst, daily): (i64, i64) = sqlx::query_as(
        "SELECT COALESCE(sum(items) FILTER(WHERE sent_at > $3),0),COALESCE(sum(items),0)
         FROM community_media_sends WHERE community_id=$1 AND account_id=$2 AND sent_at >= $4",
    )
    .bind(id)
    .bind(account)
    .bind(now - chrono::Duration::minutes(1))
    .bind(now.date_naive().and_hms_opt(0, 0, 0).unwrap().and_utc())
    .fetch_one(&mut *conn)
    .await?;
    if burst + i64::from(count) > 5 || daily + i64::from(count) > 30 {
        return Err(ApiError::new(429, "community_media_limit"));
    }
    sqlx::query("INSERT INTO community_media_sends(community_id,account_id,sent_at,items) VALUES ($1,$2,$3,$4)")
        .bind(id).bind(account).bind(now).bind(count).execute(conn).await?;
    Ok(())
}

pub async fn cost_report(
    s: &AppState,
    community: Option<&str>,
    since: NaiveDate,
) -> Result<Vec<Value>> {
    Ok(sqlx::query_scalar("SELECT jsonb_build_object('community_id',community_id,'date',day,'check_type',kind,
        'model',model,'verdict_category',category,'checks',checks,'image_count',images,'input_tokens',input_tokens,
        'unpriced_checks',unpriced_checks,'cost_usd',cost_picodollars::numeric/1000000000000)
        FROM community_cloud_cost WHERE day >= $1 AND ($2::text IS NULL OR community_id=$2)
        ORDER BY day,community_id,kind,model,category")
        .bind(since).bind(community).fetch_all(&s.pool).await?)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn caps_include_the_requested_batch() {
        assert!(limit(9, 99, 249, 1).is_ok());
        assert_eq!(
            limit(9, 1, 1, 2).unwrap_err().detail,
            "community_cloud_rate_limited"
        );
        assert_eq!(
            limit(1, 99, 100, 2).unwrap_err().detail,
            "community_cloud_daily_cap"
        );
        assert_eq!(
            limit(1, 2, 249, 2).unwrap_err().detail,
            "community_cloud_monthly_cap"
        );
    }
}
