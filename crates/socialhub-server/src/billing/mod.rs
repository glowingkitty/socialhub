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
    security::current_or_paused,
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
    /// How often the worker reconciles with Stripe (its event list of the last
    /// `sync_days`, and subscriptions whose period ended without news), in minutes.
    pub sync_minutes: u64,
    pub sync_days: u64,
}
impl Default for BillingSettings {
    fn default() -> Self {
        Self {
            prices: Prices::default(),
            currency: "eur".into(),
            tax_code: "txcd_10103000".into(),
            managed_payments: true,
            apple: apple::AppleSettings::default(),
            sync_minutes: 15,
            sync_days: 3,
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
    let a = current_or_paused(&s, &h).await?;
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

/// The Stripe client, when a secret key is configured and billing is not refused (a key of the
/// wrong mode, live mode off or outside production): then Stripe is never called.
fn client(s: &AppState) -> Option<Stripe> {
    if s.settings.billing_refusal().is_some() {
        return None;
    }
    s.settings
        .stripe_secret_key
        .as_deref()
        .map(|key| Stripe::new(&s.settings.stripe_api_base, key))
}
/// Payments can start only with both the API key and the webhook secret (without the webhook
/// a payment would never reach the account), and only when the keys match the mode.
fn available(s: &AppState) -> bool {
    s.settings.stripe_secret_key.is_some()
        && s.settings.stripe_webhook_secret.is_some()
        && s.settings.billing_refusal().is_none()
}
/// One line at startup: the mode and whether billing is on, never a key.
pub fn announce(settings: &crate::state::Settings) {
    if settings.stripe_secret_key.is_none() && settings.stripe_webhook_secret.is_none() {
        return;
    }
    match settings.billing_refusal() {
        None => eprintln!("billing: Stripe {} mode, on", settings.stripe_mode.name()),
        Some(reason) => eprintln!(
            "billing: Stripe {} mode, off ({reason})",
            settings.stripe_mode.name()
        ),
    }
}
fn unavailable() -> ApiError {
    ApiError::new(503, "billing_unavailable")
}
fn stripe_failed(e: stripe::StripeError) -> ApiError {
    eprintln!("billing: {}", stripe::redact(&e.to_string()));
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
        // A public photo takes `photo` units of `public_media`, a video `video` units.
        "units": {"photo": q.photo_units, "video": q.video_units},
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
        // The random UUID the app passes to Apple as `appAccountToken`, never the account id.
        "apple": {"products": s.settings.billing.apple.products(),
                  "purchases": s.settings.billing.apple.purchases,
                  "account_token": if a.anonymous() { Value::Null } else { json!(refs(c, &a.id).await?.1) }},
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
    let mut a = current_or_paused(&s, &h).await?;
    if portal_opened_lately(&a.id) {
        // A failed read-back only means waiting for the webhook, as before.
        if let Err(e) = read_back(&s, &a.id).await {
            eprintln!("billing: read-back failed: {}", e.status);
        }
        // The account again: its plan may just have changed.
        a = current_or_paused(&s, &h).await?;
    }
    let mut c = s.pool.acquire().await?;
    let mut out = status(&mut c, &s, &a).await?;
    out["device_choice"] = json!(crate::account_security::device_choice(&mut c, &s, &h, &a).await?);
    Ok(Json(out))
}

/// `POST /me/billing/welcome-seen`: the launch promo's welcome note was shown (once, on any
/// device).
async fn welcome_seen(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_or_paused(&s, &h).await?;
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
/// The account's billing reference: 16 random bytes, base64url, made on first use. Stripe gets
/// only this (as `client_reference_id` and metadata), never the account id.
async fn billing_ref(c: &mut PgConnection, account: &str) -> Result<String> {
    Ok(refs(c, account).await?.0)
}
/// The account's references: the Stripe reference and the random UUID the apps pass to Apple
/// as `appAccountToken` (instead of the account id), both made on first use.
pub(crate) async fn refs(c: &mut PgConnection, account: &str) -> Result<(String, String)> {
    use base64::Engine;
    let fresh = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(rand::random::<[u8; 16]>());
    sqlx::query(
        "INSERT INTO billing_refs(account_id,billing_ref) VALUES($1,$2) ON CONFLICT (account_id) DO NOTHING",
    )
    .bind(account)
    .bind(&fresh)
    .execute(&mut *c)
    .await?;
    Ok(sqlx::query_as(
        "SELECT billing_ref, apple_token::text FROM billing_refs WHERE account_id=$1",
    )
    .bind(account)
    .fetch_one(c)
    .await?)
}
/// The account a reference from Stripe names: a billing reference, or (subscriptions made
/// before references) the account id itself.
async fn account_of(c: &mut PgConnection, reference: &str) -> Result<Option<String>> {
    Ok(sqlx::query_scalar(
        "SELECT account_id FROM billing_refs WHERE billing_ref=$1
         UNION ALL SELECT id FROM accounts WHERE id=$1 LIMIT 1",
    )
    .bind(reference)
    .fetch_optional(c)
    .await?)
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
    let a = current_or_paused(&s, &h).await?;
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
    let reference = billing_ref(&mut c, &a.id).await?;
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
        mark_portal_opened(&a.id);
        return Ok(Json(json!({"url": url, "kind": "change"})));
    }
    // Stripe keeps a payment page open for a day: one left in another tab could be paid as well.
    let earlier = open_checkout(&a.id);
    if let Some(earlier) = &earlier {
        close_checkout(&s, &stripe, &a.id, earlier).await?;
    }
    let mut f = form![
        ("mode", "subscription"),
        ("line_items[0][price]", price_id),
        ("line_items[0][quantity]", 1),
        ("client_reference_id", reference),
        ("metadata[billing_ref]", reference),
        ("subscription_data[metadata][billing_ref]", reference),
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
        .map_err(|e| {
            // Managed Payments not finished in the dashboard (or the catalog incomplete):
            // refuse cleanly, as without keys, instead of a provider error.
            if e.status == 400 || e.status == 403 {
                eprintln!(
                    "billing: Checkout refused by Stripe ({})",
                    stripe::redact(&e.code)
                );
                unavailable()
            } else {
                stripe_failed(e)
            }
        })?;
    let url = session["url"].as_str().ok_or_else(unavailable)?;
    if let Some(id) = session["id"].as_str() {
        // Another request opened a page at the same moment: only the newest one stays.
        let other = mark_checkout_opened(&a.id, id);
        if let Some(other) = other.filter(|o| Some(o) != earlier.as_ref() && o != id) {
            close_checkout(&s, &stripe, &a.id, &other).await?;
        }
    }
    Ok(Json(json!({"url": url, "kind": "checkout"})))
}

/// Each account's newest payment page, by when it was opened. In memory: after a restart an older
/// page can still be paid, and the worker and the webhook apply whatever was paid.
type OpenCheckouts = std::collections::HashMap<String, (String, i64)>;
fn open_checkouts() -> std::sync::MutexGuard<'static, OpenCheckouts> {
    static OPENED: std::sync::OnceLock<std::sync::Mutex<OpenCheckouts>> =
        std::sync::OnceLock::new();
    OPENED
        .get_or_init(Default::default)
        .lock()
        .unwrap_or_else(|e| e.into_inner())
}
/// Stripe ends a payment page by itself after 24 hours.
const CHECKOUT_OPEN_SECS: i64 = 24 * 60 * 60;
fn open_checkout(account: &str) -> Option<String> {
    open_checkouts().get(account).map(|(id, _)| id.clone())
}
/// Remembers the page and returns the one it replaces.
fn mark_checkout_opened(account: &str, session: &str) -> Option<String> {
    let now = Utc::now().timestamp();
    let mut opened = open_checkouts();
    opened.retain(|_, (_, at)| now - *at < CHECKOUT_OPEN_SECS);
    opened
        .insert(account.to_owned(), (session.to_owned(), now))
        .map(|(id, _)| id)
}

/// Close an earlier payment page so it can't be paid any more. Paid already: take the plan over
/// and refuse a second one. Stripe unreachable: refuse too, never two subscriptions.
async fn close_checkout(
    s: &AppState,
    stripe: &stripe::Stripe,
    account: &str,
    session: &str,
) -> Result<()> {
    let path = format!("/v1/checkout/sessions/{session}");
    let found = match stripe
        .get(&path, &form![("expand[]", "subscription")])
        .await
    {
        Ok(found) => found,
        Err(e) if e.status == 404 => return Ok(()),
        Err(e) => return Err(stripe_failed(e)),
    };
    match found["status"].as_str() {
        Some("complete") => {
            apply_checkout(s, account, &found).await?;
            let mut c = s.pool.acquire().await?;
            // Cancelled since: subscribing again is fine.
            if decisive(&rows(&mut c, account).await?).is_some() {
                return Err(ApiError::new(409, "already_subscribed"));
            }
        }
        Some("open") => {
            stripe
                .post(&format!("{path}/expire"), &vec![], None)
                .await
                .map_err(stripe_failed)?;
        }
        _ => {}
    }
    Ok(())
}

/// Store the customer and subscription of a completed Checkout Session of this account.
async fn apply_checkout(s: &AppState, account: &str, found: &Value) -> Result<()> {
    let mut tx = s.pool.begin().await?;
    if let Some(customer) = found["customer"]
        .as_str()
        .or_else(|| found["customer"]["id"].as_str())
    {
        link_customer(&mut tx, account, customer).await?;
    }
    if let Some(sub) = machine::subscription(&found["subscription"]) {
        // Read-back: keeps the stored event time, so every later webhook still applies.
        store(&mut tx, s, sub, None).await?;
    }
    tx.commit().await?;
    Ok(())
}

/// Back from Checkout: read the session and its subscription from Stripe so the plan shows at
/// once, even before the webhook arrives. Only the account that started it may read it.
async fn checkout_return(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(session): Path<String>,
) -> Result<Json<Value>> {
    let a = current_or_paused(&s, &h).await?;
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
    let mut c = s.pool.acquire().await?;
    let owner = match found["client_reference_id"].as_str() {
        Some(reference) => account_of(&mut c, reference).await?,
        None => None,
    };
    drop(c);
    if owner.as_deref() != Some(a.id.as_str()) {
        return Err(ApiError::unavailable());
    }
    let state = found["status"].as_str().unwrap_or("open").to_owned();
    if state == "complete" {
        apply_checkout(&s, &a.id, &found).await?;
    }
    let a = current_or_paused(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    let mut out = status(&mut c, &s, &a).await?;
    out["checkout"] = json!(state);
    Ok(Json(out))
}

/// Accounts that opened Stripe's portal or a plan change lately, by the time they did: their
/// plan page reads the subscription back from Stripe, so a change shows at once even before
/// its webhook (the page reloads its status on the return). In memory: after a restart the
/// webhook and the reconciliation still apply the change.
fn portal_opened() -> &'static std::sync::Mutex<std::collections::HashMap<String, i64>> {
    static OPENED: std::sync::OnceLock<std::sync::Mutex<std::collections::HashMap<String, i64>>> =
        std::sync::OnceLock::new();
    OPENED.get_or_init(Default::default)
}
const READ_BACK_SECS: i64 = 30 * 60;
fn mark_portal_opened(account: &str) {
    let now = Utc::now().timestamp();
    let mut opened = portal_opened().lock().unwrap_or_else(|e| e.into_inner());
    opened.retain(|_, at| now - *at < READ_BACK_SECS);
    opened.insert(account.to_owned(), now);
}
fn portal_opened_lately(account: &str) -> bool {
    let opened = portal_opened().lock().unwrap_or_else(|e| e.into_inner());
    opened
        .get(account)
        .is_some_and(|at| Utc::now().timestamp() - at < READ_BACK_SECS)
}

/// Read the account's own Stripe subscriptions back (rows of its own customer only) and store
/// them, keeping the stored event time so every later webhook still applies.
async fn read_back(s: &AppState, account: &str) -> Result<()> {
    let Some(stripe) = client(s).filter(|_| available(s)) else {
        return Ok(());
    };
    let mut c = s.pool.acquire().await?;
    let customer = customer_of(&mut c, account).await?;
    let ids: Vec<String> = rows(&mut c, account)
        .await?
        .into_iter()
        .filter(|r| r.source == "stripe" && r.status != "canceled")
        .map(|r| r.subscription_id)
        .take(3)
        .collect();
    drop(c);
    for id in ids {
        let found = match stripe
            .get(&format!("/v1/subscriptions/{id}"), &vec![])
            .await
        {
            Ok(v) => v,
            Err(e) if e.status == 404 => continue,
            Err(e) => return Err(stripe_failed(e)),
        };
        let owner = found["customer"]
            .as_str()
            .or_else(|| found["customer"]["id"].as_str());
        if owner.is_none() || owner != customer.as_deref() {
            continue;
        }
        if let Some(sub) = machine::subscription(&found) {
            let mut tx = s.pool.begin().await?;
            store(&mut tx, s, sub, None).await?;
            tx.commit().await?;
        }
    }
    Ok(())
}

/// Manage the subscription in Stripe's Customer Portal: payment method, invoices, plan change
/// and cancellation (at the period's end).
async fn portal(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_or_paused(&s, &h).await?;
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
    mark_portal_opened(&a.id);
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
        .execute(&mut *c)
        .await?;
    if plan != Plan::Free {
        crate::account_security::resume_all(c, account).await?;
    }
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
    let by_reference = match &sub.reference {
        Some(reference) => account_of(&mut *c, reference).await?,
        None => None,
    };
    let account = match stored
        .as_ref()
        .map(|r| r.0.clone())
        .or(by_reference)
        .or(by_customer)
    {
        Some(account) => account,
        // A reference Checkout set that names no account any more: the account (and its
        // reference) was erased while Stripe still bills it. Stop that.
        None if sub.reference.is_some() => {
            if !matches!(sub.status.as_str(), "canceled" | "incomplete_expired") {
                cancel_later(c, &sub.id).await?;
            }
            return Ok(());
        }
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
/// `refunded`: for a full refund, the subscription whose latest invoice it refunded (looked up
/// at Stripe first, `refund_target`).
pub async fn apply(
    c: &mut PgConnection,
    s: &AppState,
    event: &Value,
    refunded: Option<String>,
) -> Result<bool> {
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
            reference,
            customer,
            subscription,
        } => {
            if let Some(account) = account_of(&mut *c, &reference).await? {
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
        Change::Refund { .. } => {
            // A full refund of the current period ends the plan at once (as an Apple refund
            // does), and the subscription is cancelled at Stripe so it does not renew. Nothing
            // the account made is deleted.
            if let Some(subscription) = refunded {
                let row: Option<String> = sqlx::query_scalar(
                    "UPDATE billing_subscriptions SET status='canceled',last_payment='refunded',
                        event_created=greatest(event_created,$2),updated_at=now()
                      WHERE subscription_id=$1 AND source='stripe' RETURNING account_id",
                )
                .bind(&subscription)
                .bind(created)
                .fetch_optional(&mut *c)
                .await?;
                cancel_later(c, &subscription).await?;
                if let Some(account) = row {
                    recompute(c, &account).await?;
                }
            }
        }
    }
    Ok(true)
}

/// The subscription a full refund ends: the refunded PaymentIntent's invoice, when it is the
/// subscription's latest invoice (refunding an older period changes nothing now).
pub async fn refund_target(stripe: &Stripe, event: &Value) -> Result<Option<String>> {
    let Change::Refund { payment_intent } = machine::interpret(event) else {
        return Ok(None);
    };
    let payments = stripe
        .get(
            "/v1/invoice_payments",
            &form![
                ("payment[type]", "payment_intent"),
                ("payment[payment_intent]", payment_intent),
                ("limit", 1)
            ],
        )
        .await
        .map_err(stripe_failed)?;
    let Some(invoice) = payments["data"][0]["invoice"]
        .as_str()
        .or_else(|| payments["data"][0]["invoice"]["id"].as_str())
        .map(str::to_owned)
    else {
        return Ok(None);
    };
    let invoice_obj = stripe
        .get(&format!("/v1/invoices/{invoice}"), &vec![])
        .await
        .map_err(stripe_failed)?;
    let Some(subscription) = machine::invoice_subscription(&invoice_obj) else {
        return Ok(None);
    };
    let sub = stripe
        .get(&format!("/v1/subscriptions/{subscription}"), &vec![])
        .await
        .map_err(stripe_failed)?;
    let latest = sub["latest_invoice"]
        .as_str()
        .or_else(|| sub["latest_invoice"]["id"].as_str());
    Ok((latest == Some(invoice.as_str())).then_some(subscription))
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
    // Test and live are strictly apart: an event of the other mode is never applied.
    let live = s.settings.stripe_mode == stripe::Mode::Live;
    if event["livemode"].as_bool() != Some(live) {
        return Err(ApiError::new(400, "livemode_mismatch"));
    }
    // Billing refused (wrong keys, live switch off): 503, so Stripe retries later.
    let stripe = client(&s)
        .filter(|_| available(&s))
        .ok_or_else(unavailable)?;
    let refunded = refund_target(&stripe, &event).await?;
    let mut tx = s.pool.begin().await?;
    let applied = apply(&mut tx, &s, &event, refunded).await?;
    tx.commit().await?;
    Ok(Json(json!({"received": true, "duplicate": !applied})))
}

/// Worker: cancel subscriptions of erased accounts at Stripe, and forget old event ids.
pub async fn maintain(s: &AppState) -> Result<Value> {
    sqlx::query("DELETE FROM billing_events WHERE received_at < now() - interval '60 days'")
        .execute(&s.pool)
        .await?;
    let reminded = remind_promo_endings(s).await?;
    let Some(stripe) = client(s).filter(|_| available(s)) else {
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
                eprintln!(
                    "billing: cancelling a subscription failed: {}",
                    stripe::redact(&e.to_string())
                );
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
    let reconciled = match reconcile(s, &stripe).await {
        Ok(v) => v,
        Err(e) => {
            eprintln!("billing: reconcile failed: {}", stripe::redact(&e.detail));
            json!(null)
        }
    };
    Ok(json!({"cancelled": cancelled, "promo_reminders": reminded, "reconciled": reconciled}))
}

/// Reconcile with Stripe every `sync_minutes`, so a missed or failed webhook never leaves
/// someone paid but locked out (or the reverse): apply every billing event of the last
/// `sync_days` from Stripe's event list (handled ones are skipped by their id, older states by
/// their time), then read back subscriptions whose period ended without news.
pub async fn reconcile(s: &AppState, stripe: &Stripe) -> Result<Value> {
    let b = &s.settings.billing;
    let due: Option<String> = sqlx::query_scalar(
        "INSERT INTO billing_sync(name,ran_at) VALUES('stripe',now())
         ON CONFLICT (name) DO UPDATE SET ran_at=now()
           WHERE billing_sync.ran_at <= now() - make_interval(mins => $1::int)
         RETURNING name",
    )
    .bind(b.sync_minutes.min(24 * 60) as i32)
    .fetch_optional(&s.pool)
    .await?;
    if due.is_none() {
        return Ok(json!({"skipped": true}));
    }
    let since = Utc::now().timestamp() - b.sync_days.clamp(1, 30) as i64 * 86_400;
    let mut events = vec![];
    let mut after: Option<String> = None;
    // Newest first, 100 a page; 20 pages is far beyond a few days of this catalog.
    for _ in 0..20 {
        let mut q = form![("limit", 100), ("created[gte]", since)];
        for kind in setup::WEBHOOK_EVENTS {
            q.push(("types[]".into(), kind.into()));
        }
        if let Some(id) = &after {
            q.push(("starting_after".into(), id.clone()));
        }
        let page = stripe.get("/v1/events", &q).await.map_err(stripe_failed)?;
        let data = page["data"].as_array().cloned().unwrap_or_default();
        after = data
            .last()
            .and_then(|e| e["id"].as_str())
            .map(str::to_owned);
        events.extend(data);
        if page["has_more"] != true || after.is_none() {
            break;
        }
    }
    let live = s.settings.stripe_mode == stripe::Mode::Live;
    let mut applied = 0;
    for event in events.iter().rev() {
        if event["livemode"].as_bool() != Some(live) {
            continue;
        }
        let refunded = refund_target(stripe, event).await?;
        let mut tx = s.pool.begin().await?;
        if apply(&mut tx, s, event, refunded).await? {
            applied += 1;
        }
        tx.commit().await?;
    }
    // A renewal whose events are older than the window (or never came): read it back.
    let overdue: Vec<String> = sqlx::query_scalar(
        "SELECT subscription_id FROM billing_subscriptions
          WHERE source='stripe' AND status IN ('active','trialing','past_due')
            AND current_period_end < $1 - interval '1 hour'
          ORDER BY current_period_end LIMIT 20",
    )
    .bind(s.now())
    .fetch_all(&s.pool)
    .await?;
    let mut refreshed = 0;
    for id in overdue {
        let found = match stripe
            .get(&format!("/v1/subscriptions/{id}"), &vec![])
            .await
        {
            Ok(v) => v,
            Err(e) if e.status == 404 => continue,
            Err(e) => return Err(stripe_failed(e)),
        };
        if let Some(sub) = machine::subscription(&found) {
            let mut tx = s.pool.begin().await?;
            store(&mut tx, s, sub, None).await?;
            tx.commit().await?;
            refreshed += 1;
        }
    }
    Ok(json!({"events": events.len(), "applied": applied, "refreshed": refreshed}))
}

/// About 7 days before a launch promo ends, one email (owner decision, 14 Dec 2026): what
/// happens, that nothing is charged, and the price of Plus. Not for accounts that already pay or
/// that turned these reminders off.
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
        let links = match crate::email::optional::links(
            s,
            &account,
            crate::email::optional::Kind::PlanReminders,
        )
        .await?
        {
            Some(links) => links,
            None => continue,
        };
        let lang = language.as_deref().map_or("en", crate::i18n::normalize);
        let message = promo_email(lang, &s.settings, ends).optional(links);
        let id = crate::security::uid();
        match crate::email::deliver(s, &email, &message, &id, json!({"kind": "promo_ending"})).await
        {
            Ok(()) => sent += 1,
            Err(e) => eprintln!("billing: promo reminder email failed: {}", e.detail),
        }
    }
    Ok(sent)
}
/// "€3" or "€3.50"; in German "3 €" or "3,50 €".
fn monthly_price(lang: &str, cents: u64) -> String {
    let amount = if cents.is_multiple_of(100) {
        format!("{}", cents / 100)
    } else {
        format!("{}.{:02}", cents / 100, cents % 100)
    };
    match lang {
        "de" => format!("{} €", amount.replace('.', ",")),
        _ => format!("€{amount}"),
    }
}
/// When it ends, what stays, that nothing is charged, and the price of Plus (owner decision,
/// 14 Dec 2026; whether the price stays is open, docs/specs/emails.md).
pub fn promo_email(
    lang: &str,
    s: &crate::state::Settings,
    ends: DateTime<Utc>,
) -> crate::email::Email {
    let date = crate::i18n::long_date(lang, ends);
    let args = [
        ("product", s.product_name.as_str()),
        ("date", date.as_str()),
    ];
    let price = monthly_price(lang, s.billing.prices.plus.month);
    crate::email::Email::named(lang, "promoEnding", &args)
        .text(crate::i18n::t(
            lang,
            "email.promoEndingPrice",
            &[("price", price.as_str())],
        ))
        .button(
            crate::i18n::t(lang, "email.promoEndingButton", &[]),
            format!("{}/?settings=plan", s.web_url().trim_end_matches('/')),
        )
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
