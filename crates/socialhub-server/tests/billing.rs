//! Paid plans (docs/specs/subscriptions.md "Payments") against a local Stripe stand-in: Checkout
//! with Managed Payments and the account reference, signed and idempotent webhooks that move
//! `accounts.plan` (subscribe, failed renewal, recovery, upgrade, downgrade, cancel), stale
//! events, the return from Checkout before the webhook, plan changes through the portal's
//! confirm page, the launch promo's Plus offer without any charge, quota months that follow
//! the billing anchor, and cancellation at Stripe when an account is erased. Apple In-App
//! Purchase: signed transactions and App Store Server Notifications V2 (verified against a test
//! root with Apple's marker extensions) set the same plan, follow grace periods, billing retry,
//! refunds and plan changes, and keep Stripe and Apple from selling twice.
mod common;
use axum::{
    extract::{Path, Query, State},
    routing::{get, post},
    Form, Json, Router,
};
use common::*;
use serde_json::{json, Value};
use socialhub_server::billing::stripe::sign;
use std::{
    collections::HashMap,
    sync::{Arc, Mutex},
};

const WHSEC: &str = "whsec_test_secret";

/// One request to the stand-in: method, path and form fields.
type Call = (String, String, Vec<(String, String)>);
/// What the stand-in was asked, and what it answers for sessions and subscriptions.
#[derive(Default)]
struct Calls {
    log: Vec<Call>,
    sessions: HashMap<String, Value>,
    subscriptions: HashMap<String, Value>,
}
type Shared = Arc<Mutex<Calls>>;

fn record(s: &Shared, method: &str, path: &str, form: Vec<(String, String)>) {
    s.lock()
        .unwrap()
        .log
        .push((method.into(), path.into(), form));
}

/// A minimal Stripe API on a local port (its own thread and runtime).
fn stand_in() -> (String, Shared) {
    let shared: Shared = Default::default();
    let state = shared.clone();
    let (tx, rx) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        tokio::runtime::Runtime::new().unwrap().block_on(async move {
            let app = Router::new()
                .route("/v1/prices", get(|Query(q): Query<Vec<(String, String)>>| async move {
                    let key = q.iter().find(|(k, _)| k == "lookup_keys[]").map(|(_, v)| v.clone()).unwrap_or_default();
                    let id = key.replace("socialhub_", "price_");
                    Json(json!({"data": [{"id": id, "lookup_key": key}]}))
                }))
                .route("/v1/checkout/sessions", post(|State(s): State<Shared>, Form(f): Form<Vec<(String, String)>>| async move {
                    record(&s, "POST", "/v1/checkout/sessions", f);
                    Json(json!({"id": "cs_test_1", "url": "https://checkout.stripe.test/c/pay/cs_test_1"}))
                }))
                .route("/v1/checkout/sessions/{id}", get(|State(s): State<Shared>, Path(id): Path<String>| async move {
                    let found = s.lock().unwrap().sessions.get(&id).cloned();
                    match found {
                        Some(session) => (axum::http::StatusCode::OK, Json(session)),
                        None => (axum::http::StatusCode::NOT_FOUND, Json(json!({"error": {"code": "resource_missing"}}))),
                    }
                }))
                .route("/v1/subscriptions/{id}", get(|State(s): State<Shared>, Path(id): Path<String>| async move {
                    Json(s.lock().unwrap().subscriptions.get(&id).cloned().unwrap_or(json!({})))
                }).delete(|State(s): State<Shared>, Path(id): Path<String>| async move {
                    record(&s, "DELETE", &format!("/v1/subscriptions/{id}"), vec![]);
                    Json(json!({"id": id, "status": "canceled"}))
                }))
                .route("/v1/billing_portal/configurations", get(|| async {
                    Json(json!({"data": [{"id": "bpc_plans", "metadata": {"socialhub": "plans"}}]}))
                }))
                .route("/v1/billing_portal/sessions", post(|State(s): State<Shared>, Form(f): Form<Vec<(String, String)>>| async move {
                    record(&s, "POST", "/v1/billing_portal/sessions", f);
                    Json(json!({"url": "https://billing.stripe.test/p/session/test_1"}))
                }))
                .with_state(state);
            let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
            tx.send(format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port())).unwrap();
            axum::serve(listener, app).await.unwrap();
        });
    });
    (rx.recv().unwrap(), shared)
}

fn system(keys: bool) -> (System, Shared) {
    let (base, shared) = stand_in();
    let s = System::configured(move |s| {
        s.stripe_api_base = base;
        if keys {
            s.stripe_secret_key = Some("sk_test_standin".into());
            s.stripe_webhook_secret = Some(WHSEC.into());
        }
        s.limits.promo.slots = 0;
        s.anonymous_pow_bits = 0;
    });
    (s, shared)
}

fn price(plan: &str, interval: &str) -> Value {
    json!({"id": format!("price_{plan}_{interval}"), "lookup_key": format!("socialhub_{plan}_{interval}"),
           "recurring": {"interval": interval}, "metadata": {"socialhub_plan": plan}})
}
const ANCHOR: i64 = 1_765_708_200; // 2025-12-14T10:30:00Z
fn subscription(account: &str, status: &str, plan: &str, interval: &str) -> Value {
    json!({"object": "subscription", "id": "sub_1", "customer": "cus_1", "status": status,
           "metadata": {"account_id": account}, "billing_cycle_anchor": ANCHOR,
           "cancel_at_period_end": false, "cancel_at": null,
           "items": {"data": [{"id": "si_1", "price": price(plan, interval),
               "current_period_start": ANCHOR, "current_period_end": ANCHOR + 31 * 86_400}]}})
}

/// Deliver an event like Stripe does; returns the HTTP status and body.
fn deliver(s: &System, id: &str, kind: &str, created: i64, object: Value) -> (u16, Value) {
    let body = serde_json::to_vec(
        &json!({"id": id, "object": "event", "type": kind, "created": created,
                                          "livemode": false, "data": {"object": object}}),
    )
    .unwrap();
    let signature = sign(&body, WHSEC, chrono::Utc::now().timestamp());
    post_raw(s, &body, Some(&signature))
}
fn post_raw(s: &System, body: &[u8], signature: Option<&str>) -> (u16, Value) {
    let mut r = reqwest::blocking::Client::new()
        .post(format!("{}/billing/webhook", s.base))
        .header("content-type", "application/json")
        .body(body.to_vec());
    if let Some(sig) = signature {
        r = r.header("stripe-signature", sig);
    }
    let r = r.send().unwrap();
    (r.status().as_u16(), r.json().unwrap_or(Value::Null))
}
fn billing(c: &mut Sdk) -> Value {
    c.get("/me/billing").unwrap()
}
fn form_value<'a>(form: &'a [(String, String)], key: &str) -> Option<&'a str> {
    form.iter().find(|(k, _)| k == key).map(|(_, v)| v.as_str())
}

#[test]
fn without_keys_plans_show_but_payments_are_unavailable() {
    let (s, _) = system(false);
    let mut alice = s.user("alice", false);
    let plans = alice.get("/billing/plans").unwrap();
    assert_eq!(plans["available"], false);
    assert_eq!(plans["currency"], "eur");
    let ids: Vec<&str> = plans["plans"]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| p["id"].as_str().unwrap())
        .collect();
    assert_eq!(ids, ["free", "plus", "pro", "max"]);
    // Owner decision 14 Dec 2026 (final): €3 / €5 / €10 gross; yearly two months free.
    assert_eq!(
        plans["plans"][1]["price"],
        json!({"month": 300, "year": 3000})
    );
    assert_eq!(
        plans["plans"][3]["price"],
        json!({"month": 1000, "year": 10000})
    );
    assert_eq!(
        plans["plans"][2]["limits"]["public_posts"],
        json!({"month": 1000, "day": 50})
    );
    fail(
        alice.post_json(
            "/billing/checkout",
            json!({"plan": "plus", "interval": "month"}),
        ),
        "billing_unavailable",
    );
    let (status, _) = post_raw(&s, b"{}", Some("t=1,v1=00"));
    assert_eq!(status, 503);
    assert_eq!(billing(&mut alice)["plan"], "free");
}

#[test]
fn checkout_uses_managed_payments_and_names_the_account() {
    let (s, calls) = system(true);
    let mut alice = s.user("alice", false);
    let id = alice.account["id"].as_str().unwrap().to_owned();
    let out = alice
        .post_json(
            "/billing/checkout",
            json!({"plan": "pro", "interval": "year"}),
        )
        .unwrap();
    assert_eq!(out["kind"], "checkout");
    assert!(out["url"]
        .as_str()
        .unwrap()
        .starts_with("https://checkout.stripe.test/"));
    let log = calls.lock().unwrap().log.clone();
    let (_, path, form) = log.last().unwrap();
    assert_eq!(path, "/v1/checkout/sessions");
    assert_eq!(form_value(form, "mode"), Some("subscription"));
    assert_eq!(form_value(form, "managed_payments[enabled]"), Some("true"));
    assert_eq!(
        form_value(form, "line_items[0][price]"),
        Some("price_pro_year")
    );
    assert_eq!(form_value(form, "client_reference_id"), Some(id.as_str()));
    assert_eq!(
        form_value(form, "subscription_data[metadata][account_id]"),
        Some(id.as_str())
    );
    assert!(form_value(form, "success_url")
        .unwrap()
        .contains("settings=plan&checkout=success&session_id={CHECKOUT_SESSION_ID}"));
    // Never sent: anything Managed Payments refuses, or the person's email.
    for refused in [
        "automatic_tax[enabled]",
        "payment_method_types[]",
        "customer_email",
        "tax_id_collection[enabled]",
    ] {
        assert_eq!(form_value(form, refused), None, "{refused}");
    }
    fail(
        alice.post_json(
            "/billing/checkout",
            json!({"plan": "free", "interval": "month"}),
        ),
        "invalid_plan",
    );
    fail(
        alice.post_json(
            "/billing/checkout",
            json!({"plan": "plus", "interval": "week"}),
        ),
        "invalid_interval",
    );
    // Guests have no plan to buy.
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("cli").unwrap();
    fail(
        guest.post_json(
            "/billing/checkout",
            json!({"plan": "plus", "interval": "month"}),
        ),
        "account_required",
    );
}

#[test]
fn webhooks_are_signed_idempotent_and_move_the_plan() {
    let (s, _) = system(true);
    let mut alice = s.user("alice", false);
    let id = alice.account["id"].as_str().unwrap().to_owned();
    let t = ANCHOR + 10;

    // Unsigned, wrongly signed or stale deliveries change nothing.
    let body = serde_json::to_vec(
        &json!({"id": "evt_x", "type": "customer.subscription.created", "created": t,
        "data": {"object": subscription(&id, "active", "max", "month")}}),
    )
    .unwrap();
    assert_eq!(post_raw(&s, &body, None).0, 400);
    assert_eq!(
        post_raw(
            &s,
            &body,
            Some(&sign(&body, "whsec_other", chrono::Utc::now().timestamp()))
        )
        .0,
        400
    );
    assert_eq!(
        post_raw(
            &s,
            &body,
            Some(&sign(&body, WHSEC, chrono::Utc::now().timestamp() - 3600))
        )
        .0,
        400
    );
    // A live-mode event never applies on this sandbox server.
    let live = serde_json::to_vec(
        &json!({"id": "evt_live", "type": "customer.subscription.created", "created": t,
        "livemode": true, "data": {"object": subscription(&id, "active", "max", "month")}}),
    )
    .unwrap();
    assert_eq!(
        post_raw(
            &s,
            &live,
            Some(&sign(&live, WHSEC, chrono::Utc::now().timestamp()))
        )
        .0,
        400
    );
    assert_eq!(billing(&mut alice)["plan"], "free");

    // Subscribe: the subscription event may come before Checkout's; both orders work.
    let (status, out) = deliver(
        &s,
        "evt_1",
        "customer.subscription.created",
        t,
        subscription(&id, "incomplete", "plus", "month"),
    );
    assert_eq!((status, out["duplicate"].clone()), (200, json!(false)));
    assert_eq!(billing(&mut alice)["plan"], "free", "not paid yet");
    deliver(
        &s,
        "evt_2",
        "checkout.session.completed",
        t + 1,
        json!({"object": "checkout.session", "mode": "subscription",
        "client_reference_id": id, "customer": "cus_1", "subscription": "sub_1"}),
    );
    deliver(
        &s,
        "evt_3",
        "customer.subscription.updated",
        t + 2,
        subscription(&id, "active", "plus", "month"),
    );
    deliver(
        &s,
        "evt_4",
        "invoice.paid",
        t + 2,
        json!({"object": "invoice", "parent": {"subscription_details": {"subscription": "sub_1"}}}),
    );
    let b = billing(&mut alice);
    assert_eq!(b["plan"], "plus");
    assert_eq!(b["subscription"]["status"], "active");
    assert_eq!(b["subscription"]["interval"], "month");
    assert_eq!(b["manage"], true);
    assert_eq!(alice.post_quota().unwrap()["plan"], "plus");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM accounts WHERE id='{id}' AND plan='plus'"
        )),
        1
    );

    // The same event again (Stripe retries): acknowledged, nothing applied twice.
    let (status, out) = deliver(
        &s,
        "evt_3",
        "customer.subscription.updated",
        t + 2,
        subscription(&id, "canceled", "plus", "month"),
    );
    assert_eq!((status, out["duplicate"].clone()), (200, json!(true)));
    assert_eq!(billing(&mut alice)["plan"], "plus");
    // An older event delivered late does not roll the state back.
    deliver(
        &s,
        "evt_old",
        "customer.subscription.updated",
        t,
        subscription(&id, "incomplete", "plus", "month"),
    );
    assert_eq!(billing(&mut alice)["subscription"]["status"], "active");

    // A failed renewal: past due, the plan stays while Stripe retries.
    deliver(
        &s,
        "evt_5",
        "invoice.payment_failed",
        t + 100,
        json!({"object": "invoice", "parent": {"subscription_details": {"subscription": "sub_1"}}}),
    );
    let b = billing(&mut alice);
    assert_eq!(
        (
            b["plan"].clone(),
            b["subscription"]["status"].clone(),
            b["subscription"]["payment_failed"].clone()
        ),
        (json!("plus"), json!("past_due"), json!(true))
    );
    fail(
        alice.post_json(
            "/billing/checkout",
            json!({"plan": "pro", "interval": "month"}),
        ),
        "payment_overdue",
    );
    // Paid on retry: active again.
    deliver(
        &s,
        "evt_6",
        "invoice.paid",
        t + 200,
        json!({"object": "invoice", "subscription": "sub_1"}),
    );
    assert_eq!(billing(&mut alice)["subscription"]["status"], "active");

    // Upgrade and downgrade arrive as subscription updates with the new price.
    deliver(
        &s,
        "evt_7",
        "customer.subscription.updated",
        t + 300,
        subscription(&id, "active", "max", "year"),
    );
    let b = billing(&mut alice);
    assert_eq!(
        (b["plan"].clone(), b["subscription"]["interval"].clone()),
        (json!("max"), json!("year"))
    );
    deliver(
        &s,
        "evt_8",
        "customer.subscription.updated",
        t + 400,
        subscription(&id, "active", "pro", "month"),
    );
    assert_eq!(billing(&mut alice)["plan"], "pro");

    // Cancel at the period's end: still Pro, marked as ending.
    let mut ending = subscription(&id, "active", "pro", "month");
    ending["cancel_at_period_end"] = json!(true);
    deliver(
        &s,
        "evt_9",
        "customer.subscription.updated",
        t + 500,
        ending,
    );
    let b = billing(&mut alice);
    assert_eq!(
        (
            b["plan"].clone(),
            b["subscription"]["cancel_at_period_end"].clone()
        ),
        (json!("pro"), json!(true))
    );
    // Ended: Free again.
    deliver(
        &s,
        "evt_10",
        "customer.subscription.deleted",
        t + 600,
        subscription(&id, "canceled", "pro", "month"),
    );
    let b = billing(&mut alice);
    assert_eq!(b["plan"], "free");
    assert_eq!(b["subscription"]["entitled"], false);
    // A payment for an ended subscription does not revive it.
    deliver(
        &s,
        "evt_11",
        "invoice.paid",
        t + 700,
        json!({"object": "invoice", "subscription": "sub_1"}),
    );
    assert_eq!(billing(&mut alice)["plan"], "free");

    // Unpaid after all retries: Free.
    let mut second = subscription(&id, "active", "plus", "month");
    second["id"] = json!("sub_2");
    deliver(
        &s,
        "evt_12",
        "customer.subscription.created",
        t + 800,
        second.clone(),
    );
    assert_eq!(billing(&mut alice)["plan"], "plus");
    second["status"] = json!("unpaid");
    deliver(
        &s,
        "evt_13",
        "customer.subscription.updated",
        t + 900,
        second,
    );
    assert_eq!(billing(&mut alice)["plan"], "free");
    assert_eq!(s.count("SELECT count(*) FROM billing_events"), 14);
}

#[test]
fn quota_months_follow_the_billing_anchor() {
    let (s, _) = system(true);
    let mut alice = s.user("alice", false);
    let id = alice.account["id"].as_str().unwrap().to_owned();
    let now = chrono::Utc::now().timestamp();
    let mut sub = subscription(&id, "active", "plus", "month");
    // Anchored 40 days ago at this time of day: the quota month ends at the next anniversary.
    let anchor = now - 40 * 86_400;
    sub["billing_cycle_anchor"] = json!(anchor);
    deliver(&s, "evt_1", "customer.subscription.created", now, sub);
    let q = alice.post_quota().unwrap();
    let resets = q["quotas"]["public_posts"]["month"]["resets_at"]
        .as_str()
        .unwrap();
    let anchor_time = chrono::DateTime::from_timestamp(anchor, 0).unwrap();
    let (_, end) =
        socialhub_server::billing::machine::anniversary_month(anchor_time, chrono::Utc::now());
    assert_eq!(chrono::DateTime::parse_from_rfc3339(resets).unwrap(), end);
    assert_eq!(
        billing(&mut alice)["quota_month_ends_at"]
            .as_str()
            .map(|t| chrono::DateTime::parse_from_rfc3339(t).unwrap()),
        Some(end.into())
    );
}

#[test]
fn return_from_checkout_applies_the_plan_before_the_webhook() {
    let (s, calls) = system(true);
    let mut alice = s.user("alice", false);
    let mut bob = s.user("bob", false);
    let id = alice.account["id"].as_str().unwrap().to_owned();
    calls.lock().unwrap().sessions.insert("cs_test_1".into(), json!({"id": "cs_test_1", "status": "complete",
        "client_reference_id": id, "customer": "cus_1", "subscription": subscription(&id, "active", "plus", "year")}));
    // Only the account that paid may read it.
    fail(bob.get("/billing/checkout/cs_test_1"), "unavailable");
    fail(
        alice.get("/billing/checkout/not-a-session"),
        "invalid_session",
    );
    let out = alice.get("/billing/checkout/cs_test_1").unwrap();
    assert_eq!(
        (out["checkout"].clone(), out["plan"].clone()),
        (json!("complete"), json!("plus"))
    );
    assert_eq!(billing(&mut bob)["plan"], "free");
    // The webhook that follows still applies (the read-back kept the event time at zero).
    deliver(
        &s,
        "evt_1",
        "customer.subscription.updated",
        ANCHOR,
        subscription(&id, "active", "pro", "year"),
    );
    assert_eq!(billing(&mut alice)["plan"], "pro");
}

#[test]
fn subscribers_change_plan_on_the_portals_confirm_page() {
    let (s, calls) = system(true);
    let mut alice = s.user("alice", false);
    let id = alice.account["id"].as_str().unwrap().to_owned();
    fail(
        alice.post_json("/billing/portal", json!({})),
        "no_subscription",
    );
    deliver(
        &s,
        "evt_1",
        "checkout.session.completed",
        ANCHOR,
        json!({"object": "checkout.session", "mode": "subscription",
        "client_reference_id": id, "customer": "cus_1", "subscription": "sub_1"}),
    );
    let sub = subscription(&id, "active", "plus", "month");
    deliver(
        &s,
        "evt_2",
        "customer.subscription.created",
        ANCHOR,
        sub.clone(),
    );
    calls
        .lock()
        .unwrap()
        .subscriptions
        .insert("sub_1".into(), sub);
    fail(
        alice.post_json(
            "/billing/checkout",
            json!({"plan": "plus", "interval": "month"}),
        ),
        "already_subscribed",
    );

    let out = alice
        .post_json(
            "/billing/checkout",
            json!({"plan": "max", "interval": "month"}),
        )
        .unwrap();
    assert_eq!(out["kind"], "change");
    let log = calls.lock().unwrap().log.clone();
    let (_, path, form) = log.last().unwrap();
    assert_eq!(path, "/v1/billing_portal/sessions");
    assert_eq!(form_value(form, "customer"), Some("cus_1"));
    assert_eq!(form_value(form, "configuration"), Some("bpc_plans"));
    assert_eq!(
        form_value(form, "flow_data[type]"),
        Some("subscription_update_confirm")
    );
    assert_eq!(
        form_value(form, "flow_data[subscription_update_confirm][subscription]"),
        Some("sub_1")
    );
    assert_eq!(
        form_value(form, "flow_data[subscription_update_confirm][items][0][id]"),
        Some("si_1")
    );
    assert_eq!(
        form_value(
            form,
            "flow_data[subscription_update_confirm][items][0][price]"
        ),
        Some("price_max_month")
    );
    // Nothing changes until Stripe confirms it with a webhook.
    assert_eq!(billing(&mut alice)["plan"], "plus");

    let portal = alice.post_json("/billing/portal", json!({})).unwrap();
    assert!(portal["url"]
        .as_str()
        .unwrap()
        .starts_with("https://billing.stripe.test/"));
}

#[test]
fn launch_promo_ends_with_an_offer_and_no_charge() {
    let (s, _) = system(true);
    let mut alice = s.user("alice", false);
    let id = alice.account["id"].as_str().unwrap().to_owned();
    s.sql(&format!("INSERT INTO promo_grants(account_id,granted_at,expires_at) VALUES('{id}',now()-interval '31 days',now()+interval '1 hour')"));
    let b = billing(&mut alice);
    assert_eq!(
        (b["plan"].clone(), b["offer"].clone()),
        (json!("plus"), Value::Null),
        "promo running"
    );
    s.sql(&format!(
        "UPDATE promo_grants SET expires_at=now()-interval '1 minute' WHERE account_id='{id}'"
    ));
    let b = billing(&mut alice);
    assert_eq!(b["plan"], "free");
    assert_eq!(b["offer"]["plan"], "plus");
    assert_eq!(b["offer"]["reason"], "launch_promo_ended");
    assert_eq!(b["subscription"], Value::Null, "nothing renews by itself");
    // Once subscribed, no offer.
    deliver(
        &s,
        "evt_1",
        "customer.subscription.created",
        ANCHOR,
        subscription(&id, "active", "plus", "month"),
    );
    assert_eq!(billing(&mut alice)["offer"], Value::Null);
}

#[test]
fn erasing_an_account_cancels_its_subscription_at_stripe() {
    let (s, calls) = system(true);
    let alice = s.user("alice", false);
    let id = alice.account["id"].as_str().unwrap().to_owned();
    deliver(
        &s,
        "evt_1",
        "customer.subscription.created",
        ANCHOR,
        subscription(&id, "active", "plus", "month"),
    );
    s.runtime
        .block_on(socialhub_server::privacy::erase(&s.state, &id))
        .unwrap();
    assert_eq!(s.count("SELECT count(*) FROM billing_subscriptions"), 0);
    assert_eq!(
        s.count("SELECT count(*) FROM billing_cancellations WHERE subscription_id='sub_1'"),
        1
    );
    let out = s.maintain();
    assert_eq!(out["billing"]["cancelled"], 1);
    assert!(calls
        .lock()
        .unwrap()
        .log
        .iter()
        .any(|(m, p, _)| m == "DELETE" && p == "/v1/subscriptions/sub_1"));
    assert_eq!(s.count("SELECT count(*) FROM billing_cancellations"), 0);
    // A late event for the erased account queues the cancellation again instead of applying.
    deliver(
        &s,
        "evt_2",
        "customer.subscription.updated",
        ANCHOR + 1,
        subscription(&id, "active", "plus", "month"),
    );
    assert_eq!(s.count("SELECT count(*) FROM billing_cancellations"), 1);
}

/// A throwaway PKI shaped like Apple's: root, WWDR-like intermediate and a signing leaf, with
/// Apple's marker extensions. The server trusts its root only in development.
mod apple_pki {
    use base64::{
        engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD},
        Engine,
    };
    use openssl::{
        asn1::{Asn1Integer, Asn1Object, Asn1OctetString, Asn1Time},
        bn::BigNum,
        ec::{EcGroup, EcKey},
        ecdsa::EcdsaSig,
        hash::MessageDigest,
        nid::Nid,
        pkey::{PKey, Private},
        x509::{
            extension::{BasicConstraints, KeyUsage},
            X509Builder, X509Extension, X509NameBuilder, X509,
        },
    };
    use serde_json::{json, Value};
    use sha2::{Digest, Sha256};

    pub struct Pki {
        pub root_pem: String,
        leaf_key: PKey<Private>,
        chain: Vec<String>,
    }
    fn key() -> PKey<Private> {
        let group = EcGroup::from_curve_name(Nid::X9_62_PRIME256V1).unwrap();
        PKey::from_ec_key(EcKey::generate(&group).unwrap()).unwrap()
    }
    fn cert(
        name: &str,
        key: &PKey<Private>,
        issuer: Option<(&X509, &PKey<Private>)>,
        ca: bool,
        oid: Option<&str>,
    ) -> X509 {
        let mut b = X509Builder::new().unwrap();
        b.set_version(2).unwrap();
        let serial = BigNum::from_u32(rand::random::<u32>() >> 1).unwrap();
        b.set_serial_number(&Asn1Integer::from_bn(&serial).unwrap())
            .unwrap();
        let mut n = X509NameBuilder::new().unwrap();
        n.append_entry_by_text("CN", name).unwrap();
        let n = n.build();
        b.set_subject_name(&n).unwrap();
        b.set_issuer_name(issuer.map_or(&n, |(i, _)| i.subject_name()))
            .unwrap();
        b.set_pubkey(key).unwrap();
        let now = chrono::Utc::now().timestamp();
        b.set_not_before(&Asn1Time::from_unix(now - 86_400).unwrap())
            .unwrap();
        b.set_not_after(&Asn1Time::from_unix(now + 30 * 86_400).unwrap())
            .unwrap();
        if ca {
            b.append_extension(BasicConstraints::new().critical().ca().build().unwrap())
                .unwrap();
            b.append_extension(
                KeyUsage::new()
                    .critical()
                    .key_cert_sign()
                    .crl_sign()
                    .build()
                    .unwrap(),
            )
            .unwrap();
        }
        if let Some(oid) = oid {
            let object = Asn1Object::from_str(oid).unwrap();
            let value = Asn1OctetString::new_from_bytes(&[0x05, 0x00]).unwrap();
            b.append_extension(X509Extension::new_from_der(&object, false, &value).unwrap())
                .unwrap();
        }
        b.sign(issuer.map_or(key, |(_, k)| k), MessageDigest::sha256())
            .unwrap();
        b.build()
    }
    pub fn new() -> Pki {
        let (root_key, mid_key, leaf_key) = (key(), key(), key());
        let root = cert("Test Root", &root_key, None, true, None);
        let mid = cert(
            "Test WWDR",
            &mid_key,
            Some((&root, &root_key)),
            true,
            Some("1.2.840.113635.100.6.2.1"),
        );
        let leaf = cert(
            "Test StoreKit",
            &leaf_key,
            Some((&mid, &mid_key)),
            false,
            Some("1.2.840.113635.100.6.11.1"),
        );
        let der = |c: &X509| STANDARD.encode(c.to_der().unwrap());
        Pki {
            root_pem: String::from_utf8(root.to_pem().unwrap()).unwrap(),
            chain: vec![der(&leaf), der(&mid), der(&root)],
            leaf_key,
        }
    }
    impl Pki {
        pub fn sign(&self, payload: &Value) -> String {
            let head = URL_SAFE_NO_PAD
                .encode(serde_json::to_vec(&json!({"alg": "ES256", "x5c": self.chain})).unwrap());
            let body = URL_SAFE_NO_PAD.encode(serde_json::to_vec(payload).unwrap());
            let input = format!("{head}.{body}");
            let key = self.leaf_key.ec_key().unwrap();
            let sig = EcdsaSig::sign(&Sha256::digest(input.as_bytes()), &key).unwrap();
            let mut raw = sig.r().to_vec_padded(32).unwrap();
            raw.extend(sig.s().to_vec_padded(32).unwrap());
            format!("{input}.{}", URL_SAFE_NO_PAD.encode(raw))
        }
    }
}

fn apple_system() -> (System, Shared, apple_pki::Pki) {
    let pki = apple_pki::new();
    let root = pki.root_pem.clone();
    let (base, shared) = stand_in();
    let s = System::configured(move |s| {
        s.stripe_api_base = base;
        s.stripe_secret_key = Some("sk_test_standin".into());
        s.stripe_webhook_secret = Some(WHSEC.into());
        s.billing.apple.root_pem = Some(root);
        // Publishing follows the plan here (the harness turns quota enforcement off).
        s.limits.quotas.enabled = true;
        s.limits.promo.slots = 0;
        s.anonymous_pow_bits = 0;
    });
    (s, shared, pki)
}
fn now_ms() -> i64 {
    chrono::Utc::now().timestamp_millis()
}
const DAY_MS: i64 = 86_400_000;
fn apple_tx(account: &str, product: &str, expires: i64, signed: i64) -> Value {
    json!({
        "bundleId": "dev.socialhub.app", "environment": "Sandbox",
        "productId": format!("dev.socialhub.app.{product}"),
        "transactionId": format!("{signed}"), "originalTransactionId": "2000000777",
        "purchaseDate": expires - 30 * DAY_MS, "originalPurchaseDate": expires - 30 * DAY_MS,
        "expiresDate": expires, "appAccountToken": account, "signedDate": signed,
        "type": "Auto-Renewable Subscription",
    })
}
fn notify(
    s: &System,
    pki: &apple_pki::Pki,
    kind: &str,
    tx: &Value,
    renewal: Value,
) -> (u16, Value) {
    let signed = tx["signedDate"].as_i64().unwrap();
    let payload = json!({
        "notificationType": kind, "notificationUUID": uuid::Uuid::new_v4().to_string(),
        "signedDate": signed, "version": "2.0",
        "data": {"bundleId": "dev.socialhub.app", "environment": "Sandbox",
                 "signedTransactionInfo": pki.sign(tx), "signedRenewalInfo": pki.sign(&renewal)},
    });
    let r = s.request(
        "POST",
        "/billing/apple/notifications",
        None,
        json!({"signedPayload": pki.sign(&payload)}),
    );
    (r.status().as_u16(), r.json().unwrap_or(Value::Null))
}

#[test]
fn apple_purchases_set_the_same_plan_and_follow_app_store_notifications() {
    let (s, _shared, pki) = apple_system();
    let mut alice = s.user("alice", false);
    let account = id(&alice.account);
    let t0 = now_ms();

    // The app sends the purchase's signed transaction: Plus, from Apple.
    let tx = apple_tx(&account, "plus.month", t0 + 30 * DAY_MS, t0);
    let b = alice
        .post_json(
            "/billing/apple/transactions",
            json!({"signed_transaction": pki.sign(&tx)}),
        )
        .unwrap();
    assert_eq!(
        (b["plan"].as_str(), b["source"].as_str()),
        (Some("plus"), Some("apple"))
    );
    assert_eq!(b["subscription"]["source"], "apple");
    assert_eq!(b["publishes"], true);
    alice.post("bought in the app", "public", None).unwrap();
    // One subscription per person: the web offers no second one.
    fail(
        alice.post_json(
            "/billing/checkout",
            json!({"plan": "pro", "interval": "month"}),
        ),
        "409: subscribed_in_app",
    );
    // A forged signature, another app and another environment are refused.
    let mut forged = pki.sign(&tx);
    forged.replace_range(forged.len() - 4.., "AAAA");
    fail(
        alice.post_json(
            "/billing/apple/transactions",
            json!({"signed_transaction": forged}),
        ),
        "invalid_apple_signature",
    );
    let mut other = tx.clone();
    other["environment"] = json!("Production");
    fail(
        alice.post_json(
            "/billing/apple/transactions",
            json!({"signed_transaction": pki.sign(&other)}),
        ),
        "invalid_apple_transaction",
    );
    // Someone else cannot claim this subscription.
    let mut bob = s.user("bob", false);
    let mut theirs = tx.clone();
    theirs["appAccountToken"] = json!(id(&bob.account));
    fail(
        bob.post_json(
            "/billing/apple/transactions",
            json!({"signed_transaction": pki.sign(&theirs)}),
        ),
        "409: subscription_of_another_account",
    );

    // Upgrade within the group: Apple signs a new transaction for Pro at once.
    let up = apple_tx(&account, "pro.month", t0 + 30 * DAY_MS, t0 + 1_000);
    assert_eq!(
        notify(
            &s,
            &pki,
            "DID_CHANGE_RENEWAL_PREF",
            &up,
            json!({"autoRenewStatus": 1, "signedDate": t0 + 1_000})
        )
        .0,
        200
    );
    assert_eq!(billing(&mut alice)["plan"], "pro");
    // An older notification arriving late changes nothing.
    let stale = apple_tx(&account, "plus.month", t0 + 30 * DAY_MS, t0 + 500);
    notify(
        &s,
        &pki,
        "DID_RENEW",
        &stale,
        json!({"signedDate": t0 + 500}),
    );
    assert_eq!(billing(&mut alice)["plan"], "pro");
    // Auto-renew off: still Pro until the period ends.
    let off = apple_tx(&account, "pro.month", t0 + 30 * DAY_MS, t0 + 2_000);
    notify(
        &s,
        &pki,
        "DID_CHANGE_RENEWAL_STATUS",
        &off,
        json!({"autoRenewStatus": 0, "signedDate": t0 + 2_000}),
    );
    let b = billing(&mut alice);
    assert_eq!(
        (
            b["plan"].as_str(),
            b["subscription"]["cancel_at_period_end"].as_bool()
        ),
        (Some("pro"), Some(true))
    );

    // The renewal fails: inside Apple's billing grace period the plan stays, flagged.
    let lapsed = apple_tx(&account, "pro.month", t0 - DAY_MS, t0 + 3_000);
    notify(
        &s,
        &pki,
        "DID_FAIL_TO_RENEW",
        &lapsed,
        json!({"isInBillingRetryPeriod": true, "gracePeriodExpiresDate": t0 + 5 * DAY_MS, "signedDate": t0 + 3_000}),
    );
    let b = billing(&mut alice);
    assert_eq!(
        (b["plan"].as_str(), b["subscription"]["status"].as_str()),
        (Some("pro"), Some("past_due"))
    );
    assert_eq!(b["subscription"]["payment_failed"], true);
    // Grace over, Apple still retrying: no plan, nothing deleted.
    let lapsed = apple_tx(&account, "pro.month", t0 - DAY_MS, t0 + 4_000);
    notify(
        &s,
        &pki,
        "GRACE_PERIOD_EXPIRED",
        &lapsed,
        json!({"isInBillingRetryPeriod": true, "signedDate": t0 + 4_000}),
    );
    assert_eq!(billing(&mut alice)["plan"], "free");
    assert_eq!(
        s.count("SELECT count(*) FROM posts WHERE payload->>'text'='bought in the app'"),
        1
    );
    // Apple recovers the payment: Pro again.
    let renewed = apple_tx(&account, "pro.month", t0 + 29 * DAY_MS, t0 + 5_000);
    notify(
        &s,
        &pki,
        "DID_RENEW",
        &renewed,
        json!({"autoRenewStatus": 1, "signedDate": t0 + 5_000}),
    );
    assert_eq!(billing(&mut alice)["plan"], "pro");
    // A refund revokes it at once; the same notification again is a duplicate-free no-op.
    let mut refunded = apple_tx(&account, "pro.month", t0 + 29 * DAY_MS, t0 + 6_000);
    refunded["revocationDate"] = json!(t0 + 6_000);
    refunded["revocationReason"] = json!(0);
    assert_eq!(
        notify(
            &s,
            &pki,
            "REFUND",
            &refunded,
            json!({"signedDate": t0 + 6_000})
        )
        .0,
        200
    );
    let b = billing(&mut alice);
    assert_eq!(
        (b["plan"].as_str(), b["source"].clone()),
        (Some("free"), Value::Null)
    );
    fail(
        alice.post("after the refund", "public", None),
        "402: plan_required",
    );
    // Bad signatures on notifications are refused, so Apple retries.
    let r = s.request(
        "POST",
        "/billing/apple/notifications",
        None,
        json!({"signedPayload": "a.b.c"}),
    );
    assert_eq!(r.status(), 422);
    // Only the original transaction id and the plan are kept: no Apple ID, no receipt.
    assert_eq!(
        s.count("SELECT count(*) FROM billing_subscriptions WHERE source='apple' AND subscription_id='2000000777' AND customer_id='apple'"),
        1
    );
}

#[test]
fn a_web_subscriber_is_not_sold_a_second_plan_in_the_app() {
    let (s, _shared, _pki) = apple_system();
    let mut carol = s.user("carol", false);
    let account = id(&carol.account);
    let t = chrono::Utc::now().timestamp();
    let (status, _) = deliver(
        &s,
        "evt_web_1",
        "customer.subscription.created",
        t,
        subscription(&account, "active", "plus", "month"),
    );
    assert_eq!(status, 200);
    let b = billing(&mut carol);
    assert_eq!(
        (b["plan"].as_str(), b["source"].as_str()),
        (Some("plus"), Some("stripe"))
    );
    assert_eq!(b["apple"]["products"].as_array().unwrap().len(), 6);
}
