//! Paid plans through Stripe (docs/specs/subscriptions.md "Payments"). Stripe is the merchant
//! of record (Managed Payments): it collects VAT, handles fraud and disputes, and keeps the
//! buyer's details. This server keeps only the customer and subscription ids, the plan and the
//! billing period, and sets `accounts.plan` from verified webhooks.
//!
//! Routes: `GET /billing/plans` (public), `GET /me/billing`, `POST /billing/checkout`
//! (subscribe, or change plan through the portal's confirm page), `GET
//! /billing/checkout/{session}` (return from Checkout), `POST /billing/portal` and
//! `POST /billing/webhook`.
pub mod apple;
pub mod machine;
pub mod setup;
pub mod stripe;

use crate::{
    error::{ApiError, Result},
    limits::{Allowance, Metric, Plan},
    security::current,
    state::{Account, AppState},
};
use axum::{
    body::Bytes,
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use chrono::{DateTime, Utc};
use machine::{Change, Subscription};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sqlx::PgConnection;
use stripe::{form, Stripe};

/// Catalog and Checkout options (`SOCIALHUB_BILLING` JSON). Keys come separately from Vault.
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct BillingSettings {
    /// Gross prices in cents (VAT included) of the base currency.
    pub prices: Prices,
    /// The base currency; Stripe's Adaptive Pricing shows local currencies in Checkout.
    pub currency: String,
    /// Stripe tax code of the products (required by Managed Payments): SaaS, personal use.
    pub tax_code: String,
    /// Stripe as merchant of record (`managed_payments[enabled]` on Checkout).
    pub managed_payments: bool,
    /// The apps' In-App Purchase products.
    pub apple: apple::AppleSettings,
}
impl Default for BillingSettings {
    fn default() -> Self {
        Self {
            prices: Prices::default(),
            currency: "eur".into(),
            tax_code: "txcd_10103000".into(),
            managed_payments: true,
            apple: apple::AppleSettings::default(),
        }
    }
}
#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct PlanPrice {
    pub month: u64,
    pub year: u64,
}
#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Prices {
    pub plus: PlanPrice,
    pub pro: PlanPrice,
    pub max: PlanPrice,
}
impl Default for Prices {
    /// Owner decision, 14 Dec 2026 (final): €3 / €5 / €10 a month, yearly two months free
    /// (€30 / €50 / €100). The apps sell at Apple's nearest price points (€2.99 …), set in App
    /// Store Connect.
    fn default() -> Self {
        let p = |month| PlanPrice {
            month,
            year: month * 10,
        };
        Self {
            plus: p(300),
            pro: p(500),
            max: p(1000),
        }
    }
}
impl Prices {
    pub fn of(&self, plan: Plan) -> Option<PlanPrice> {
        match plan {
            Plan::Free => None,
            Plan::Plus => Some(self.plus),
            Plan::Pro => Some(self.pro),
            Plan::Max => Some(self.max),
        }
    }
}

pub const PAID: [Plan; 3] = [Plan::Plus, Plan::Pro, Plan::Max];
pub fn lookup_key(plan: Plan, interval: &str) -> String {
    format!("socialhub_{}_{interval}", plan.name())
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/billing/plans", get(plans_route))
        .route("/me/billing", get(mine))
        .route("/billing/checkout", post(checkout))
        .route("/billing/checkout/{session}", get(checkout_return))
        .route("/billing/portal", post(portal))
        .route("/billing/webhook", post(webhook))
        .route("/billing/apple/transactions", post(apple::transaction))
        .route("/billing/apple/notifications", post(apple::notification))
        .route("/me/billing/welcome-seen", post(welcome_seen))
        .route("/development/billing/customer", post(development_customer))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct DevelopmentCustomer {
    customer: String,
}
/// Development only (the sandbox end-to-end run): use a customer the test made at Stripe (with a
/// test clock, to simulate renewals) for this account's next Checkout.
async fn development_customer(
    State(s): State<AppState>,
    h: HeaderMap,
    crate::api::ApiJson(d): crate::api::ApiJson<DevelopmentCustomer>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !(s.settings.development && s.settings.allow_development_fixtures) {
        return Err(ApiError::unavailable());
    }
    if !d.customer.starts_with("cus_") || d.customer.len() > 64 {
        return Err(ApiError::invalid("invalid_customer"));
    }
    let mut c = s.pool.acquire().await?;
    link_customer(&mut c, &a.id, &d.customer).await?;
    Ok(Json(json!({"development_only": true})))
}

/// The Stripe client, when a secret key is configured.
fn client(s: &AppState) -> Option<Stripe> {
    s.settings
        .stripe_secret_key
        .as_deref()
        .map(|key| Stripe::new(&s.settings.stripe_api_base, key))
}
/// Payments can start only with both the API key and the webhook secret (without the webhook
/// a payment would never reach the account).
fn available(s: &AppState) -> bool {
    s.settings.stripe_secret_key.is_some() && s.settings.stripe_webhook_secret.is_some()
}
fn unavailable() -> ApiError {
    ApiError::new(503, "billing_unavailable")
}
fn stripe_failed(e: stripe::StripeError) -> ApiError {
    eprintln!("billing: {e}");
    ApiError::new(502, "billing_provider_error")
}

fn allowance(a: Allowance) -> Value {
    json!({"month": a.month, "day": a.day})
}
/// Every tier with its prices and limits, for the plans page.
pub fn plans(s: &AppState) -> Value {
    let q = &s.settings.limits.quotas;
    let b = &s.settings.billing;
    let tiers: Vec<Value> = [Plan::Free, Plan::Plus, Plan::Pro, Plan::Max]
        .into_iter()
        .map(|plan| {
            let price = b.prices.of(plan).unwrap_or(PlanPrice { month: 0, year: 0 });
            let quota = q.plan(plan);
            let limits: serde_json::Map<String, Value> = Metric::ALL
                .into_iter()
                .map(|m| (m.name().to_owned(), allowance(quota.get(m))))
                .collect();
            json!({
                "id": plan.name(), "price": {"month": price.month, "year": price.year},
                "limits": limits, "publishes": plan.publishes(),
                "storage_bytes": quota.storage_bytes, "event_days": quota.event_days,
            })
        })
        .collect();
    json!({
        "available": available(s),
        "currency": b.currency,
        "vat_included": true,
        "plans": tiers,
    })
}
async fn plans_route(State(s): State<AppState>) -> Json<Value> {
    Json(plans(&s))
}

/// A stored subscription row.
#[derive(sqlx::FromRow)]
struct Row {
    subscription_id: String,
    source: String,
    plan: String,
    billing_interval: String,
    status: String,
    anchor: DateTime<Utc>,
    current_period_end: DateTime<Utc>,
    cancel_at_period_end: bool,
    last_payment: Option<String>,
}
async fn rows(c: &mut PgConnection, account: &str) -> Result<Vec<Row>> {
    Ok(sqlx::query_as(
        "SELECT subscription_id,source,plan,billing_interval,status,anchor,current_period_end,cancel_at_period_end,last_payment
           FROM billing_subscriptions WHERE account_id=$1 ORDER BY current_period_end DESC",
    )
    .bind(account)
    .fetch_all(c)
    .await?)
}
/// The subscription that decides the plan: the highest entitled one.
fn decisive(rows: &[Row]) -> Option<&Row> {
    rows.iter()
        .filter(|r| machine::entitled(&r.status))
        .max_by_key(|r| (Plan::from_column(&r.plan), r.current_period_end))
}

/// The start of an account's quota months when a subscription decides them (quota.rs): its
/// billing anchor. `None`: UTC calendar months (Free, the launch promo).
pub async fn month_anchor(c: &mut PgConnection, account: &str) -> Result<Option<DateTime<Utc>>> {
    let rows = rows(c, account).await?;
    Ok(decisive(&rows).map(|r| r.anchor))
}

/// The account's plan, subscription and offer, as the plans page shows them.
pub async fn status(c: &mut PgConnection, s: &AppState, a: &Account) -> Result<Value> {
    let (plan, promo_until) = crate::quota::effective_plan(c, s, a).await?;
    let rows = rows(c, &a.id).await?;
    let sub = decisive(&rows).or(rows.first());
    let promo: Option<DateTime<Utc>> =
        sqlx::query_scalar("SELECT expires_at FROM promo_grants WHERE account_id=$1")
            .bind(&a.id)
            .fetch_optional(&mut *c)
            .await?;
    let now = s.now();
    let paying = decisive(&rows).is_some();
    // The launch promo ended (owner rule): offer Plus at the normal price. Nothing was ever
    // charged and nothing renews; the account stays Free until it chooses Checkout.
    let offer = match promo {
        Some(end) if end <= now && !paying && Plan::from_column(&a.plan) == Plan::Free => {
            Some(json!({
                "plan": "plus", "reason": "launch_promo_ended", "promo_ended_at": end.to_rfc3339(),
            }))
        }
        _ => None,
    };
    let (_, month_end) = match sub.filter(|r| machine::entitled(&r.status)) {
        Some(r) => machine::anniversary_month(r.anchor, now),
        None => (now, crate::quota::calendar_month_end(now)),
    };
    let grant: Option<(Option<DateTime<Utc>>,)> = sqlx::query_as(
        "SELECT welcomed_at FROM promo_grants WHERE account_id=$1 AND expires_at>$2",
    )
    .bind(&a.id)
    .bind(now)
    .fetch_optional(&mut *c)
    .await?;
    // The one-time welcome note of the launch promo, and the reminder in its last 7 days.
    let welcome = matches!(grant, Some((None,))) && !paying;
    let promo_ending =
        promo_until.is_some_and(|end| end - now <= chrono::Duration::days(7)) && !paying;
    let entitled = decisive(&rows);
    let has_customer: bool =
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM billing_customers WHERE account_id=$1)")
            .bind(&a.id)
            .fetch_one(&mut *c)
            .await?;
    Ok(json!({
        "available": available(s),
        "plan": plan.name(),
        "publishes": plan.publishes(),
        "own_plan": Plan::from_column(&a.plan).name(),
        "promo_until": promo_until.map(|t| t.to_rfc3339()),
        "welcome": welcome,
        "promo_ending": promo_ending,
        // Where the paying subscription was bought: the other side offers no purchase and
        // points to it ("Manage on the web" / "Manage in the App Store").
        "source": entitled.map(|r| r.source.as_str()),
        "apple": {"products": s.settings.billing.apple.products()},
        "subscription": sub.map(|r| json!({
            "source": r.source,
            "plan": r.plan, "interval": r.billing_interval, "status": r.status,
            "entitled": machine::entitled(&r.status),
            "current_period_end": r.current_period_end.to_rfc3339(),
            "cancel_at_period_end": r.cancel_at_period_end,
            "payment_failed": r.last_payment.as_deref() == Some("failed"),
        })),
        "quota_month_ends_at": month_end.to_rfc3339(),
        "manage": has_customer && available(s),
        "offer": offer,
        "catalog": plans(s),
    }))
}
async fn mine(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    Ok(Json(status(&mut c, &s, &a).await?))
}

/// `POST /me/billing/welcome-seen`: the launch promo's welcome note was shown (once, on any
/// device).
async fn welcome_seen(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    sqlx::query(
        "UPDATE promo_grants SET welcomed_at=now() WHERE account_id=$1 AND welcomed_at IS NULL",
    )
    .bind(&a.id)
    .execute(&s.pool)
    .await?;
    Ok(Json(json!({"ok": true})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CheckoutRequest {
    plan: String,
    interval: String,
}

/// The active price for a plan and interval (by lookup key, set by `billing-setup`).
async fn price(stripe: &Stripe, plan: Plan, interval: &str) -> Result<String> {
    let found = stripe
        .get(
            "/v1/prices",
            &form![
                ("lookup_keys[]", lookup_key(plan, interval)),
                ("active", "true"),
                ("limit", 1)
            ],
        )
        .await
        .map_err(stripe_failed)?;
    found["data"][0]["id"]
        .as_str()
        .map(str::to_owned)
        .ok_or_else(|| {
            eprintln!(
                "billing: no price {} (run billing-setup)",
                lookup_key(plan, interval)
            );
            unavailable()
        })
}
fn return_url(s: &AppState, query: &str) -> String {
    format!(
        "{}/?settings=plan&{query}",
        s.settings.web_url().trim_end_matches('/')
    )
}
async fn customer_of(c: &mut PgConnection, account: &str) -> Result<Option<String>> {
    Ok(
        sqlx::query_scalar("SELECT customer_id FROM billing_customers WHERE account_id=$1")
            .bind(account)
            .fetch_optional(c)
            .await?,
    )
}

/// Subscribe (a Checkout Session), or move an existing subscription to another plan or
/// interval (the portal's confirm page, which shows the proration before anything changes).
async fn checkout(
    State(s): State<AppState>,
    h: HeaderMap,
    crate::api::ApiJson(d): crate::api::ApiJson<CheckoutRequest>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let plan = match d.plan.as_str() {
        "plus" => Plan::Plus,
        "pro" => Plan::Pro,
        "max" => Plan::Max,
        _ => return Err(ApiError::invalid("invalid_plan")),
    };
    if !matches!(d.interval.as_str(), "month" | "year") {
        return Err(ApiError::invalid("invalid_interval"));
    }
    let stripe = client(&s)
        .filter(|_| available(&s))
        .ok_or_else(unavailable)?;
    let price_id = price(&stripe, plan, &d.interval).await?;
    let mut c = s.pool.acquire().await?;
    let rows = rows(&mut c, &a.id).await?;
    let customer = customer_of(&mut c, &a.id).await?;
    drop(c);
    if let Some(current) = decisive(&rows) {
        if current.source == "apple" {
            // One subscription per person: it is changed where it was bought (owner decision,
            // 14 Dec 2026). The web shows "Manage in the App Store".
            return Err(ApiError::new(409, "subscribed_in_app"));
        }
        if current.plan == plan.name() && current.billing_interval == d.interval {
            return Err(ApiError::new(409, "already_subscribed"));
        }
        if current.status == "past_due" {
            // Stripe refuses changes until the open invoice is paid: the portal can pay it.
            return Err(ApiError::new(409, "payment_overdue"));
        }
        let customer = customer.ok_or_else(unavailable)?;
        let sub = stripe
            .get(
                &format!("/v1/subscriptions/{}", current.subscription_id),
                &vec![],
            )
            .await
            .map_err(stripe_failed)?;
        let item = sub["items"]["data"]
            .as_array()
            .and_then(|items| {
                items
                    .iter()
                    .find(|i| machine::price_plan(&i["price"]).is_some())
            })
            .and_then(|i| i["id"].as_str())
            .ok_or_else(unavailable)?
            .to_owned();
        let mut f = form![
            ("customer", customer),
            ("return_url", return_url(&s, "portal=return")),
            ("flow_data[type]", "subscription_update_confirm"),
            (
                "flow_data[subscription_update_confirm][subscription]",
                current.subscription_id
            ),
            ("flow_data[subscription_update_confirm][items][0][id]", item),
            (
                "flow_data[subscription_update_confirm][items][0][price]",
                price_id
            ),
            (
                "flow_data[subscription_update_confirm][items][0][quantity]",
                1
            ),
            ("flow_data[after_completion][type]", "redirect"),
            (
                "flow_data[after_completion][redirect][return_url]",
                return_url(&s, "change=done")
            ),
        ];
        if let Some(config) = setup::portal_configuration(&stripe)
            .await
            .map_err(stripe_failed)?
        {
            f.push(("configuration".into(), config));
        }
        let session = stripe
            .post("/v1/billing_portal/sessions", &f, None)
            .await
            .map_err(stripe_failed)?;
        let url = session["url"].as_str().ok_or_else(unavailable)?;
        return Ok(Json(json!({"url": url, "kind": "change"})));
    }
    let mut f = form![
        ("mode", "subscription"),
        ("line_items[0][price]", price_id),
        ("line_items[0][quantity]", 1),
        ("client_reference_id", a.id),
        ("metadata[account_id]", a.id),
        ("subscription_data[metadata][account_id]", a.id),
        (
            "success_url",
            return_url(&s, "checkout=success&session_id={CHECKOUT_SESSION_ID}")
        ),
        ("cancel_url", return_url(&s, "checkout=cancel")),
    ];
    if s.settings.billing.managed_payments {
        f.push(("managed_payments[enabled]".into(), "true".into()));
    }
    if let Some(customer) = customer {
        f.push(("customer".into(), customer));
    }
    let session = stripe
        .post("/v1/checkout/sessions", &f, None)
        .await
        .map_err(stripe_failed)?;
    let url = session["url"].as_str().ok_or_else(unavailable)?;
    Ok(Json(json!({"url": url, "kind": "checkout"})))
}

/// Back from Checkout: read the session and its subscription from Stripe so the plan shows at
/// once, even before the webhook arrives. Only the account that started it may read it.
async fn checkout_return(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(session): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !session.starts_with("cs_")
        || session.len() > 255
        || !session
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_')
    {
        return Err(ApiError::invalid("invalid_session"));
    }
    let stripe = client(&s)
        .filter(|_| available(&s))
        .ok_or_else(unavailable)?;
    let found = stripe
        .get(
            &format!("/v1/checkout/sessions/{session}"),
            &form![("expand[]", "subscription")],
        )
        .await
        .map_err(|e| {
            if e.status == 404 {
                ApiError::unavailable()
            } else {
                stripe_failed(e)
            }
        })?;
    if found["client_reference_id"].as_str() != Some(a.id.as_str()) {
        return Err(ApiError::unavailable());
    }
    let state = found["status"].as_str().unwrap_or("open").to_owned();
    if state == "complete" {
        let mut tx = s.pool.begin().await?;
        if let Some(customer) = found["customer"]
            .as_str()
            .or_else(|| found["customer"]["id"].as_str())
        {
            link_customer(&mut tx, &a.id, customer).await?;
        }
        if let Some(sub) = machine::subscription(&found["subscription"]) {
            // Read-back: keeps the stored event time, so every later webhook still applies.
            store(&mut tx, &s, sub, None).await?;
        }
        tx.commit().await?;
    }
    let a = crate::security::current(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    let mut out = status(&mut c, &s, &a).await?;
    out["checkout"] = json!(state);
    Ok(Json(out))
}

/// Manage the subscription in Stripe's Customer Portal: payment method, invoices, plan change
/// and cancellation (at the period's end).
async fn portal(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let stripe = client(&s)
        .filter(|_| available(&s))
        .ok_or_else(unavailable)?;
    let mut c = s.pool.acquire().await?;
    let customer = customer_of(&mut c, &a.id)
        .await?
        .ok_or_else(|| ApiError::new(409, "no_subscription"))?;
    drop(c);
    let mut f = form![
        ("customer", customer),
        ("return_url", return_url(&s, "portal=return"))
    ];
    if let Some(config) = setup::portal_configuration(&stripe)
        .await
        .map_err(stripe_failed)?
    {
        f.push(("configuration".into(), config));
    }
    let session = stripe
        .post("/v1/billing_portal/sessions", &f, None)
        .await
        .map_err(stripe_failed)?;
    let url = session["url"].as_str().ok_or_else(unavailable)?;
    Ok(Json(json!({"url": url})))
}

async fn link_customer(c: &mut PgConnection, account: &str, customer: &str) -> Result<()> {
    sqlx::query(
        "INSERT INTO billing_customers(account_id,customer_id) SELECT $1,$2 WHERE EXISTS(SELECT 1 FROM accounts WHERE id=$1)
         ON CONFLICT DO NOTHING",
    )
    .bind(account)
    .bind(customer)
    .execute(c)
    .await?;
    Ok(())
}

/// Set `accounts.plan` from the account's subscriptions (Stripe and Apple alike).
pub(crate) async fn recompute(c: &mut PgConnection, account: &str) -> Result<Plan> {
    let rows = rows(c, account).await?;
    let plan = machine::plan_of(
        rows.iter()
            .map(|r| (Plan::from_column(&r.plan), r.status.as_str())),
    );
    sqlx::query("UPDATE accounts SET plan=$2 WHERE id=$1")
        .bind(account)
        .bind(plan.name())
        .execute(c)
        .await?;
    Ok(plan)
}

/// Queue an orphaned subscription (its account was erased) for cancellation at Stripe.
async fn cancel_later(c: &mut PgConnection, subscription: &str) -> Result<()> {
    sqlx::query(
        "INSERT INTO billing_cancellations(subscription_id) VALUES($1) ON CONFLICT DO NOTHING",
    )
    .bind(subscription)
    .execute(c)
    .await?;
    Ok(())
}

/// Store a subscription's state. `event_created`: the event's time (stale events are
/// skipped); `None` for a read-back from the API, which keeps the stored time.
async fn store(
    c: &mut PgConnection,
    _s: &AppState,
    sub: Subscription,
    event_created: Option<i64>,
) -> Result<()> {
    let stored: Option<(String, i64)> = sqlx::query_as(
        "SELECT account_id,event_created FROM billing_subscriptions WHERE subscription_id=$1 FOR UPDATE",
    )
    .bind(&sub.id)
    .fetch_optional(&mut *c)
    .await?;
    if let (Some((_, at)), Some(created)) = (&stored, event_created) {
        if !machine::is_current(created, *at) {
            return Ok(());
        }
    }
    let by_customer: Option<String> =
        sqlx::query_scalar("SELECT account_id FROM billing_customers WHERE customer_id=$1")
            .bind(&sub.customer)
            .fetch_optional(&mut *c)
            .await?;
    let account = match stored
        .as_ref()
        .map(|r| r.0.clone())
        .or(sub.account.clone())
        .or(by_customer)
    {
        Some(account) => account,
        None => return Ok(()),
    };
    let exists: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE id=$1)")
        .bind(&account)
        .fetch_one(&mut *c)
        .await?;
    if !exists {
        // The account was erased while Stripe still bills it: stop that.
        if !matches!(sub.status.as_str(), "canceled" | "incomplete_expired") {
            cancel_later(c, &sub.id).await?;
        }
        return Ok(());
    }
    link_customer(c, &account, &sub.customer).await?;
    sqlx::query(
        "INSERT INTO billing_subscriptions(subscription_id,account_id,customer_id,plan,billing_interval,status,anchor,
            current_period_start,current_period_end,cancel_at_period_end,event_created,updated_at)
         VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,now())
         ON CONFLICT (subscription_id) DO UPDATE SET plan=$4,billing_interval=$5,status=$6,anchor=$7,
            current_period_start=$8,current_period_end=$9,cancel_at_period_end=$10,
            event_created=greatest(billing_subscriptions.event_created,$11),updated_at=now()",
    )
    .bind(&sub.id)
    .bind(&account)
    .bind(&sub.customer)
    .bind(sub.plan.name())
    .bind(&sub.interval)
    .bind(&sub.status)
    .bind(sub.anchor)
    .bind(sub.period_start)
    .bind(sub.period_end)
    .bind(sub.cancel_at_period_end)
    .bind(event_created.unwrap_or(0))
    .execute(&mut *c)
    .await?;
    recompute(c, &account).await?;
    Ok(())
}

/// Apply one verified event in the caller's transaction. Returns `false` for a duplicate.
pub async fn apply(c: &mut PgConnection, s: &AppState, event: &Value) -> Result<bool> {
    let id = event["id"]
        .as_str()
        .filter(|id| id.starts_with("evt_"))
        .ok_or_else(|| ApiError::invalid("invalid_event"))?;
    let kind = event["type"].as_str().unwrap_or("");
    let fresh: Option<String> = sqlx::query_scalar(
        "INSERT INTO billing_events(event_id,event_type) VALUES($1,$2) ON CONFLICT DO NOTHING RETURNING event_id",
    )
    .bind(id)
    .bind(&kind[..kind.len().min(64)])
    .fetch_optional(&mut *c)
    .await?;
    if fresh.is_none() {
        return Ok(false);
    }
    let created = event["created"].as_i64().unwrap_or(0);
    match machine::interpret(event) {
        Change::Ignore => {}
        Change::Checkout {
            account,
            customer,
            subscription,
        } => {
            let exists: bool =
                sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE id=$1)")
                    .bind(&account)
                    .fetch_one(&mut *c)
                    .await?;
            if exists {
                link_customer(c, &account, &customer).await?;
                // A subscription event that came first (before the customer was known) is
                // stored by its metadata already; nothing else to do.
            } else if let Some(sub) = subscription {
                cancel_later(c, &sub).await?;
            }
        }
        Change::Subscription(sub) => store(c, s, sub, Some(created)).await?,
        Change::Payment { subscription, paid } => {
            let row: Option<(String, String, i64)> = sqlx::query_as(
                "SELECT account_id,status,event_created FROM billing_subscriptions WHERE subscription_id=$1 FOR UPDATE",
            )
            .bind(&subscription)
            .fetch_optional(&mut *c)
            .await?;
            // Unknown: its subscription event (with the full state) comes as well.
            if let Some((account, status, at)) = row {
                if machine::is_current(created, at) {
                    sqlx::query(
                        "UPDATE billing_subscriptions SET status=$2,last_payment=$3,event_created=$4,updated_at=now() WHERE subscription_id=$1",
                    )
                    .bind(&subscription)
                    .bind(machine::after_payment(&status, paid))
                    .bind(if paid { "paid" } else { "failed" })
                    .bind(created)
                    .execute(&mut *c)
                    .await?;
                    recompute(c, &account).await?;
                }
            }
        }
    }
    Ok(true)
}

/// Stripe's webhook: signature first, then the event, once.
async fn webhook(State(s): State<AppState>, h: HeaderMap, body: Bytes) -> Result<Json<Value>> {
    let secret = s
        .settings
        .stripe_webhook_secret
        .as_deref()
        .ok_or_else(unavailable)?;
    let signature = h
        .get("stripe-signature")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    // Real time, not the development clock: the signature's timestamp is Stripe's.
    if !stripe::verify_signature(signature, &body, secret, Utc::now().timestamp()) {
        return Err(ApiError::new(400, "invalid_signature"));
    }
    let event: Value =
        serde_json::from_slice(&body).map_err(|_| ApiError::invalid("invalid_event"))?;
    if event["livemode"] == true {
        // Only sandbox keys are accepted (state.rs): a live event is never applied here.
        return Err(ApiError::new(400, "livemode_mismatch"));
    }
    let mut tx = s.pool.begin().await?;
    let applied = apply(&mut tx, &s, &event).await?;
    tx.commit().await?;
    Ok(Json(json!({"received": true, "duplicate": !applied})))
}

/// Worker: cancel subscriptions of erased accounts at Stripe, and forget old event ids.
pub async fn maintain(s: &AppState) -> Result<Value> {
    sqlx::query("DELETE FROM billing_events WHERE received_at < now() - interval '60 days'")
        .execute(&s.pool)
        .await?;
    let reminded = remind_promo_endings(s).await?;
    let Some(stripe) = client(s) else {
        return Ok(json!({"cancelled": 0, "promo_reminders": reminded}));
    };
    let due: Vec<String> = sqlx::query_scalar(
        "SELECT subscription_id FROM billing_cancellations WHERE next_attempt_at<=now() ORDER BY next_attempt_at LIMIT 20",
    )
    .fetch_all(&s.pool)
    .await?;
    let mut cancelled = 0;
    for id in due {
        match stripe.delete(&format!("/v1/subscriptions/{id}")).await {
            Ok(_) => cancelled += 1,
            Err(e) if e.status == 404 || e.code == "resource_missing" => {}
            Err(e) => {
                eprintln!("billing: cancelling an erased account's subscription failed: {e}");
                sqlx::query(
                    "UPDATE billing_cancellations SET attempts=attempts+1,
                       next_attempt_at=now() + least(interval '1 day', interval '1 minute' * power(2, attempts))
                     WHERE subscription_id=$1",
                )
                .bind(&id)
                .execute(&s.pool)
                .await?;
                continue;
            }
        }
        sqlx::query("DELETE FROM billing_cancellations WHERE subscription_id=$1")
            .bind(&id)
            .execute(&s.pool)
            .await?;
    }
    Ok(json!({"cancelled": cancelled, "promo_reminders": reminded}))
}

/// About 7 days before a launch promo ends, one email (owner decision, 14 Dec 2026): what
/// happens, that nothing is charged, and the price of Plus. Not for accounts that already pay.
async fn remind_promo_endings(s: &AppState) -> Result<u64> {
    let due: Vec<(String, String, Option<String>, DateTime<Utc>)> = sqlx::query_as(
        "SELECT a.id, a.email, a.language, g.expires_at FROM promo_grants g JOIN accounts a ON a.id=g.account_id
          WHERE g.reminded_at IS NULL AND a.email IS NOT NULL
            AND g.expires_at > $1 AND g.expires_at <= $1 + interval '7 days'
            AND NOT EXISTS (SELECT 1 FROM billing_subscriptions b WHERE b.account_id=a.id
                            AND b.status IN ('active','trialing','past_due'))
          ORDER BY g.expires_at LIMIT 50",
    )
    .bind(s.now())
    .fetch_all(&s.pool)
    .await?;
    let mut sent = 0;
    for (account, email, language, ends) in due {
        // Claim first, so a slow mail provider cannot make two workers send it twice.
        let claimed = sqlx::query(
            "UPDATE promo_grants SET reminded_at=now() WHERE account_id=$1 AND reminded_at IS NULL",
        )
        .bind(&account)
        .execute(&s.pool)
        .await?
        .rows_affected();
        if claimed == 0 {
            continue;
        }
        let lang = language.as_deref().map_or("en", crate::i18n::normalize);
        let (date, price) = promo_words(lang, ends, s.settings.billing.prices.plus.month);
        let args = [
            ("product", s.settings.product_name.as_str()),
            ("date", date.as_str()),
            ("price", price.as_str()),
        ];
        let subject = crate::i18n::t(lang, "email.promoEndingSubject", &args);
        let body = crate::i18n::t(lang, "email.promoEndingBody", &args);
        let id = crate::security::uid();
        let mailbox =
            json!({"email": email, "subject": subject, "body": body, "kind": "promo_ending"});
        match crate::api::deliver_email(s, &email, &subject, &body, &id, mailbox).await {
            Ok(()) => sent += 1,
            Err(e) => eprintln!("billing: promo reminder email failed: {}", e.detail),
        }
    }
    Ok(sent)
}
/// The end date and the monthly Plus price as the email's language writes them.
fn promo_words(lang: &str, ends: DateTime<Utc>, cents: u64) -> (String, String) {
    let amount = if cents.is_multiple_of(100) {
        format!("{}", cents / 100)
    } else {
        format!("{}.{:02}", cents / 100, cents % 100)
    };
    match lang {
        "de" => (
            ends.format("%d.%m.%Y").to_string(),
            format!("{} €", amount.replace('.', ",")),
        ),
        _ => (ends.format("%-d %b %Y").to_string(), format!("€{amount}")),
    }
}

/// Account erasure (privacy.rs): queue the account's live subscriptions for cancellation. The
/// billing rows themselves go with the account.
pub async fn on_erase(c: &mut PgConnection, account: &str) -> Result<()> {
    sqlx::query(
        "INSERT INTO billing_cancellations(subscription_id)
         SELECT subscription_id FROM billing_subscriptions
          WHERE account_id=$1 AND source='stripe' AND status NOT IN ('canceled','incomplete_expired')
         ON CONFLICT DO NOTHING",
    )
    .bind(account)
    .execute(c)
    .await?;
    Ok(())
}
