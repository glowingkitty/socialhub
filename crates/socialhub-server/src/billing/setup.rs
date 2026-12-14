//! `socialhub-server billing-setup`: create or update the Stripe catalog (sandbox only),
//! idempotently. Products `socialhub_<plan>` with the Managed Payments tax code, one active
//! gross (VAT-inclusive) price per plan and interval found by its lookup key
//! `socialhub_<plan>_<interval>`, the Customer Portal configuration, and a check (or creation)
//! of the webhook endpoint. Running it twice changes nothing the second time.
use super::{
    lookup_key,
    stripe::{form, Form, Stripe, StripeError, API_VERSION},
    BillingSettings, PAID,
};
use crate::limits::Plan;
use serde_json::{json, Value};

/// Marks the portal configuration this server uses.
const PORTAL_TAG: &str = "plans";
pub const WEBHOOK_EVENTS: [&str; 8] = [
    "checkout.session.completed",
    "checkout.session.async_payment_succeeded",
    "customer.subscription.created",
    "customer.subscription.updated",
    "customer.subscription.deleted",
    "customer.subscription.paused",
    "invoice.paid",
    "invoice.payment_failed",
];

fn product_id(plan: Plan) -> String {
    format!("socialhub_{}", plan.name())
}
fn product_name(plan: Plan) -> String {
    let name = plan.name();
    format!("SocialHub {}{}", name[..1].to_uppercase(), &name[1..])
}

/// The portal configuration made by `billing-setup` (metadata `socialhub=plans`), remembered
/// once found. `None` uses the account's default configuration.
pub async fn portal_configuration(stripe: &Stripe) -> Result<Option<String>, StripeError> {
    static FOUND: std::sync::Mutex<Option<String>> = std::sync::Mutex::new(None);
    if let Some(id) = FOUND.lock().ok().and_then(|f| f.clone()) {
        return Ok(Some(id));
    }
    let list = stripe
        .get(
            "/v1/billing_portal/configurations",
            &form![("active", "true"), ("limit", 100)],
        )
        .await?;
    let id = list["data"]
        .as_array()
        .into_iter()
        .flatten()
        .find(|c| c["metadata"]["socialhub"] == PORTAL_TAG)
        .and_then(|c| c["id"].as_str())
        .map(str::to_owned);
    if let (Some(id), Ok(mut f)) = (&id, FOUND.lock()) {
        *f = Some(id.clone());
    }
    Ok(id)
}

pub struct Options {
    pub dry_run: bool,
    /// The staging webhook URL to check (and create with `create_webhook`).
    pub webhook_url: Option<String>,
    pub create_webhook: bool,
    /// Where a newly created endpoint's signing secret is written (mode 600); never printed.
    pub secret_file: Option<std::path::PathBuf>,
}

/// Bring the Stripe catalog in line with the settings. Returns what was done, without secrets.
pub async fn run(stripe: &Stripe, b: &BillingSettings, o: &Options) -> anyhow::Result<Value> {
    let mut done = vec![];
    let mut prices: Vec<(Plan, Vec<String>)> = vec![];
    for plan in PAID {
        let id = product_id(plan);
        let product_form = form![
            ("name", product_name(plan)),
            ("tax_code", b.tax_code),
            ("metadata[socialhub_plan]", plan.name()),
        ];
        match stripe.get(&format!("/v1/products/{id}"), &vec![]).await {
            Ok(p) => {
                let stale = p["name"] != json!(product_name(plan))
                    || p["tax_code"]
                        .as_str()
                        .or_else(|| p["tax_code"]["id"].as_str())
                        != Some(b.tax_code.as_str())
                    || p["active"] != true;
                if stale {
                    done.push(format!("update product {id}"));
                    if !o.dry_run {
                        let mut f = product_form.clone();
                        f.push(("active".into(), "true".into()));
                        stripe.post(&format!("/v1/products/{id}"), &f, None).await?;
                    }
                }
            }
            Err(e) if e.status == 404 => {
                done.push(format!("create product {id}"));
                if !o.dry_run {
                    let mut f = product_form.clone();
                    f.push(("id".into(), id.clone()));
                    stripe
                        .post("/v1/products", &f, Some(&format!("product-{id}")))
                        .await?;
                }
            }
            Err(e) => return Err(e.into()),
        }
        let mut ids = vec![];
        for interval in ["month", "year"] {
            let key = lookup_key(plan, interval);
            let amount = b
                .prices
                .of(plan)
                .map(|p| if interval == "month" { p.month } else { p.year })
                .unwrap_or(0);
            let found = stripe
                .get(
                    "/v1/prices",
                    &form![("lookup_keys[]", key), ("active", "true"), ("limit", 1)],
                )
                .await?;
            let current = &found["data"][0];
            let matches = current["unit_amount"] == json!(amount)
                && current["currency"] == json!(b.currency)
                && current["recurring"]["interval"] == interval
                && current["tax_behavior"] == "inclusive"
                && current["product"] == json!(id);
            if matches {
                ids.push(current["id"].as_str().unwrap_or_default().to_owned());
                continue;
            }
            done.push(format!("create price {key} = {amount} {}", b.currency));
            if !o.dry_run {
                // `transfer_lookup_key` moves the key to the new price; subscriptions on the
                // old one keep it until they change plan.
                let created = stripe
                    .post(
                        "/v1/prices",
                        &form![
                            ("product", id),
                            ("currency", b.currency),
                            ("unit_amount", amount),
                            ("recurring[interval]", interval),
                            ("tax_behavior", "inclusive"),
                            ("lookup_key", key),
                            ("transfer_lookup_key", "true"),
                            ("metadata[socialhub_plan]", plan.name()),
                        ],
                        Some(&format!("price-{key}-{amount}-{}", b.currency)),
                    )
                    .await?;
                ids.push(created["id"].as_str().unwrap_or_default().to_owned());
            }
        }
        prices.push((plan, ids));
    }

    // The Customer Portal: change plan (all three, both intervals), cancel at the period's end,
    // payment method and invoices. Name and address belong to Stripe as merchant of record.
    let mut portal: Form = form![
        ("metadata[socialhub]", PORTAL_TAG),
        ("features[payment_method_update][enabled]", "true"),
        ("features[invoice_history][enabled]", "true"),
        ("features[customer_update][enabled]", "false"),
        ("features[subscription_cancel][enabled]", "true"),
        ("features[subscription_cancel][mode]", "at_period_end"),
        (
            "features[subscription_cancel][cancellation_reason][enabled]",
            "false"
        ),
        ("features[subscription_update][enabled]", "true"),
        (
            "features[subscription_update][default_allowed_updates][]",
            "price"
        ),
        (
            "features[subscription_update][proration_behavior]",
            "create_prorations"
        ),
    ];
    for (i, (plan, ids)) in prices.iter().enumerate() {
        portal.push((
            format!("features[subscription_update][products][{i}][product]"),
            product_id(*plan),
        ));
        for id in ids {
            portal.push((
                format!("features[subscription_update][products][{i}][prices][]"),
                id.clone(),
            ));
        }
    }
    let complete = prices
        .iter()
        .all(|(_, ids)| ids.len() == 2 && ids.iter().all(|id| !id.is_empty()));
    if complete {
        let existing = portal_configuration(stripe).await?;
        done.push(match &existing {
            Some(id) => format!("update portal configuration {id}"),
            None => "create portal configuration".into(),
        });
        if !o.dry_run {
            let path = match &existing {
                Some(id) => format!("/v1/billing_portal/configurations/{id}"),
                None => "/v1/billing_portal/configurations".into(),
            };
            stripe.post(&path, &portal, None).await?;
        }
    }

    // The webhook endpoint (its secret goes to Vault as `stripe_webhook_secret`).
    let mut webhook = json!(null);
    if let Some(url) = &o.webhook_url {
        let list = stripe
            .get("/v1/webhook_endpoints", &form![("limit", 100)])
            .await?;
        let found = list["data"]
            .as_array()
            .into_iter()
            .flatten()
            .find(|w| w["url"] == json!(url))
            .cloned();
        let missing: Vec<&str> = match &found {
            Some(w) => {
                let enabled: Vec<&str> = w["enabled_events"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(Value::as_str)
                    .collect();
                if enabled.contains(&"*") {
                    vec![]
                } else {
                    WEBHOOK_EVENTS
                        .iter()
                        .copied()
                        .filter(|e| !enabled.contains(e))
                        .collect()
                }
            }
            None => WEBHOOK_EVENTS.to_vec(),
        };
        webhook = json!({"url": url, "exists": found.is_some(), "missing_events": missing,
                         "api_version": found.as_ref().map(|w| w["api_version"].clone())});
        if found.is_none() && o.create_webhook && !o.dry_run {
            let file = o
                .secret_file
                .as_ref()
                .ok_or_else(|| anyhow::anyhow!("--create-webhook needs --secret-file"))?;
            let mut f = form![
                ("url", url),
                ("api_version", API_VERSION),
                ("description", "SocialHub staging plans")
            ];
            for e in WEBHOOK_EVENTS {
                f.push(("enabled_events[]".into(), e.into()));
            }
            let created = stripe.post("/v1/webhook_endpoints", &f, None).await?;
            let secret = created["secret"]
                .as_str()
                .ok_or_else(|| anyhow::anyhow!("no secret returned"))?;
            write_private(file, secret)?;
            done.push(format!(
                "create webhook endpoint (secret written to {})",
                file.display()
            ));
        }
    }
    Ok(
        json!({"dry_run": o.dry_run, "changes": done, "webhook": webhook, "api_version": API_VERSION}),
    )
}

fn write_private(path: &std::path::Path, value: &str) -> anyhow::Result<()> {
    use std::io::Write;
    #[cfg(unix)]
    use std::os::unix::fs::OpenOptionsExt;
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    options.mode(0o600);
    options.open(path)?.write_all(value.as_bytes())?;
    Ok(())
}
