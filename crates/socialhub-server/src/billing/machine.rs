//! The webhook state machine, without I/O: what a Stripe event means for a subscription row and
//! for `accounts.plan` (docs/specs/subscriptions.md "Payments"). The routes in `mod.rs` read the
//! stored row, call these functions and write the result.
use crate::limits::Plan;
use chrono::{DateTime, Datelike, Duration, NaiveDate, TimeZone, Utc};
use serde_json::Value;

/// What one subscription is, as Stripe reports it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Subscription {
    pub id: String,
    pub customer: String,
    /// The reference Checkout set: `metadata.billing_ref` (a random per-account reference),
    /// or `metadata.account_id` on subscriptions made before references existed.
    pub reference: Option<String>,
    pub plan: Plan,
    /// `month` or `year`.
    pub interval: String,
    pub status: String,
    pub anchor: DateTime<Utc>,
    pub period_start: DateTime<Utc>,
    pub period_end: DateTime<Utc>,
    pub cancel_at_period_end: bool,
}

/// What an event asks for.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Change {
    /// Store this subscription state (created, updated, deleted, or read back after Checkout).
    Subscription(Subscription),
    /// Checkout finished: remember the account's customer (and the subscription it made).
    /// `reference` is the billing reference (or, before references, the account id).
    Checkout {
        reference: String,
        customer: String,
        subscription: Option<String>,
    },
    /// An invoice of a subscription was paid or failed.
    Payment { subscription: String, paid: bool },
    /// A payment was refunded in full; its PaymentIntent leads to the invoice and the
    /// subscription (looked up at Stripe before the event is applied).
    Refund { payment_intent: String },
    /// Nothing to do (another event type, or a one-off payment).
    Ignore,
}

/// Stripe statuses that keep the paid plan. `past_due` keeps it while Stripe retries the
/// payment (Smart Retries, then the subscription becomes `canceled` or `unpaid`).
pub fn entitled(status: &str) -> bool {
    matches!(status, "active" | "trialing" | "past_due")
}

/// The plan an account gets from its subscriptions: the highest entitled one, else Free.
pub fn plan_of<'a>(subscriptions: impl IntoIterator<Item = (Plan, &'a str)>) -> Plan {
    subscriptions
        .into_iter()
        .filter(|(_, status)| entitled(status))
        .map(|(plan, _)| plan)
        .max()
        .unwrap_or(Plan::Free)
}

/// A price's plan and interval: `metadata.socialhub_plan` (set by `billing-setup`), else the
/// lookup key `socialhub_<plan>_<interval>`. Free or unknown prices are not ours.
pub fn price_plan(price: &Value) -> Option<(Plan, String)> {
    let interval = price["recurring"]["interval"].as_str()?.to_owned();
    let name = price["metadata"]["socialhub_plan"]
        .as_str()
        .map(str::to_owned)
        .or_else(|| {
            let key = price["lookup_key"].as_str()?;
            let rest = key.strip_prefix("socialhub_")?;
            Some(rest.split('_').next()?.to_owned())
        })?;
    let plan = match name.as_str() {
        "plus" => Plan::Plus,
        "pro" => Plan::Pro,
        "max" => Plan::Max,
        _ => return None,
    };
    matches!(interval.as_str(), "month" | "year").then_some((plan, interval))
}

fn time(v: &Value) -> Option<DateTime<Utc>> {
    Utc.timestamp_opt(v.as_i64()?, 0).single()
}
fn id_of(v: &Value) -> Option<String> {
    // An expandable field is an id or the expanded object.
    v.as_str().or_else(|| v["id"].as_str()).map(str::to_owned)
}

/// A subscription object (any API version: the billing period moved from the subscription to
/// its items in 2025-03-31).
pub fn subscription(obj: &Value) -> Option<Subscription> {
    if obj["object"] != "subscription" {
        return None;
    }
    let item = obj["items"]["data"]
        .as_array()?
        .iter()
        .find(|item| price_plan(&item["price"]).is_some())?;
    let (plan, interval) = price_plan(&item["price"])?;
    let period_start =
        time(&item["current_period_start"]).or_else(|| time(&obj["current_period_start"]))?;
    let period_end =
        time(&item["current_period_end"]).or_else(|| time(&obj["current_period_end"]))?;
    Some(Subscription {
        id: obj["id"].as_str()?.to_owned(),
        customer: id_of(&obj["customer"])?,
        reference: obj["metadata"]["billing_ref"]
            .as_str()
            .or_else(|| obj["metadata"]["account_id"].as_str())
            .filter(|a| !a.is_empty())
            .map(str::to_owned),
        plan,
        interval,
        status: obj["status"].as_str()?.to_owned(),
        anchor: time(&obj["billing_cycle_anchor"]).unwrap_or(period_start),
        period_start,
        period_end,
        cancel_at_period_end: obj["cancel_at_period_end"].as_bool().unwrap_or(false)
            || !obj["cancel_at"].is_null(),
    })
}

/// The subscription an invoice belongs to (`parent.subscription_details` since 2025-03-31,
/// `subscription` before).
pub fn invoice_subscription(invoice: &Value) -> Option<String> {
    id_of(&invoice["parent"]["subscription_details"]["subscription"])
        .or_else(|| id_of(&invoice["subscription"]))
}

/// What a verified event asks for.
pub fn interpret(event: &Value) -> Change {
    let obj = &event["data"]["object"];
    match event["type"].as_str().unwrap_or("") {
        "checkout.session.completed" | "checkout.session.async_payment_succeeded" => {
            if obj["mode"] != "subscription" {
                return Change::Ignore;
            }
            let reference = obj["client_reference_id"]
                .as_str()
                .or_else(|| obj["metadata"]["billing_ref"].as_str())
                .or_else(|| obj["metadata"]["account_id"].as_str());
            match (reference, id_of(&obj["customer"])) {
                (Some(reference), Some(customer)) => Change::Checkout {
                    reference: reference.to_owned(),
                    customer,
                    subscription: id_of(&obj["subscription"]),
                },
                _ => Change::Ignore,
            }
        }
        "customer.subscription.created"
        | "customer.subscription.updated"
        | "customer.subscription.deleted"
        | "customer.subscription.paused"
        | "customer.subscription.resumed" => {
            subscription(obj).map_or(Change::Ignore, Change::Subscription)
        }
        kind @ ("invoice.paid" | "invoice.payment_failed") => {
            invoice_subscription(obj).map_or(Change::Ignore, |subscription| Change::Payment {
                subscription,
                paid: kind == "invoice.paid",
            })
        }
        // Only a full refund ends the plan (as an Apple refund does); a partial one is a
        // goodwill credit and changes nothing.
        "charge.refunded" if obj["refunded"] == true => id_of(&obj["payment_intent"])
            .map_or(Change::Ignore, |payment_intent| Change::Refund {
                payment_intent,
            }),
        _ => Change::Ignore,
    }
}

/// A subscription's status after a payment event. A failed renewal of an active subscription
/// is past due until Stripe's own `customer.subscription.updated` says otherwise; a paid
/// invoice brings a past-due or unpaid subscription back. Ended subscriptions stay ended.
pub fn after_payment(status: &str, paid: bool) -> &str {
    match (status, paid) {
        ("active" | "trialing", false) => "past_due",
        ("past_due" | "unpaid" | "incomplete", true) => "active",
        (s, _) => s,
    }
}

/// Whether an event (Stripe's `created`, seconds) may change a row last changed by an event
/// created at `stored`. Equal times apply too: Stripe sends several events in one second and
/// each carries the full object.
pub fn is_current(event_created: i64, stored: i64) -> bool {
    event_created >= stored
}

/// Quota months of a subscription: monthly anniversaries of `anchor` (the day clamped to the
/// month's length, as Stripe does). Returns the start and end of the month containing `now`.
pub fn anniversary_month(
    anchor: DateTime<Utc>,
    now: DateTime<Utc>,
) -> (DateTime<Utc>, DateTime<Utc>) {
    let at = |months: i32| -> DateTime<Utc> {
        let total = anchor.year() * 12 + anchor.month0() as i32 + months;
        let (year, month0) = (total.div_euclid(12), total.rem_euclid(12) as u32);
        let first = NaiveDate::from_ymd_opt(year, month0 + 1, 1).unwrap_or_default();
        let next =
            NaiveDate::from_ymd_opt(year + i32::from(month0 == 11), (month0 + 1) % 12 + 1, 1)
                .unwrap_or_default();
        let last_day = (next - first).num_days() as u32;
        let day = first.with_day(anchor.day().min(last_day)).unwrap_or(first);
        day.and_time(anchor.time()).and_utc()
    };
    let mut months = (now.year() - anchor.year()) * 12 + now.month() as i32 - anchor.month() as i32;
    // Step to the period that contains `now` (at most a step or two either way).
    while at(months) > now {
        months -= 1;
    }
    while at(months + 1) <= now {
        months += 1;
    }
    let start = at(months);
    let end = at(months + 1);
    debug_assert!(end - start <= Duration::days(31));
    (start, end)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn at(s: &str) -> DateTime<Utc> {
        DateTime::parse_from_rfc3339(s).unwrap().with_timezone(&Utc)
    }
    fn price(plan: &str, interval: &str) -> Value {
        json!({"id": format!("price_{plan}_{interval}"), "lookup_key": format!("socialhub_{plan}_{interval}"),
               "recurring": {"interval": interval}, "metadata": {"socialhub_plan": plan}})
    }
    /// A subscription in the 2025-03-31+ shape (period on the item).
    fn sub(status: &str, plan: &str, interval: &str) -> Value {
        json!({"object": "subscription", "id": "sub_1", "customer": "cus_1", "status": status,
               "metadata": {"account_id": "acct-1"}, "billing_cycle_anchor": 1_765_700_000,
               "cancel_at_period_end": false, "cancel_at": null,
               "items": {"data": [{"price": price(plan, interval),
                   "current_period_start": 1_765_700_000, "current_period_end": 1_768_378_400}]}})
    }
    fn event(kind: &str, object: Value) -> Value {
        json!({"id": "evt_1", "type": kind, "created": 1_765_700_001, "data": {"object": object}})
    }

    #[test]
    fn prices_name_their_plan_by_metadata_or_lookup_key() {
        assert_eq!(
            price_plan(&price("pro", "year")),
            Some((Plan::Pro, "year".into()))
        );
        let by_key =
            json!({"lookup_key": "socialhub_max_month", "recurring": {"interval": "month"}});
        assert_eq!(price_plan(&by_key), Some((Plan::Max, "month".into())));
        assert_eq!(
            price_plan(&json!({"lookup_key": "other", "recurring": {"interval": "month"}})),
            None
        );
        assert_eq!(
            price_plan(&json!({"metadata": {"socialhub_plan": "plus"}})),
            None,
            "one-off price"
        );
        assert_eq!(
            price_plan(
                &json!({"metadata": {"socialhub_plan": "free"}, "recurring": {"interval": "month"}})
            ),
            None
        );
    }

    #[test]
    fn subscription_events_carry_the_whole_state() {
        let Change::Subscription(s) = interpret(&event(
            "customer.subscription.created",
            sub("active", "plus", "month"),
        )) else {
            panic!("not a subscription change")
        };
        assert_eq!(
            (s.plan, s.interval.as_str(), s.status.as_str()),
            (Plan::Plus, "month", "active")
        );
        assert_eq!(
            s.reference.as_deref(),
            Some("acct-1"),
            "legacy account_id metadata"
        );
        let mut with_ref = sub("active", "plus", "month");
        with_ref["metadata"] = json!({"billing_ref": "ref-1", "account_id": "acct-1"});
        let Change::Subscription(r) = interpret(&event("customer.subscription.updated", with_ref))
        else {
            panic!()
        };
        assert_eq!(r.reference.as_deref(), Some("ref-1"), "the reference wins");
        assert_eq!(s.customer, "cus_1");
        assert_eq!(s.period_end.timestamp(), 1_768_378_400);
        assert!(!s.cancel_at_period_end);

        // Older API versions: the period on the subscription, the customer expanded.
        let mut old = sub("past_due", "max", "year");
        old["items"]["data"][0]
            .as_object_mut()
            .unwrap()
            .remove("current_period_start");
        old["items"]["data"][0]
            .as_object_mut()
            .unwrap()
            .remove("current_period_end");
        old["current_period_start"] = json!(1_765_700_000);
        old["current_period_end"] = json!(1_797_236_000);
        old["customer"] = json!({"id": "cus_9"});
        old["cancel_at_period_end"] = json!(true);
        let Change::Subscription(s) = interpret(&event("customer.subscription.updated", old))
        else {
            panic!()
        };
        assert_eq!(
            (s.plan, s.customer.as_str(), s.cancel_at_period_end),
            (Plan::Max, "cus_9", true)
        );
        assert_eq!(s.period_end.timestamp(), 1_797_236_000);

        // A subscription to something else is not ours.
        let mut foreign = sub("active", "plus", "month");
        foreign["items"]["data"][0]["price"] =
            json!({"lookup_key": "x", "recurring": {"interval": "month"}});
        assert_eq!(
            interpret(&event("customer.subscription.created", foreign)),
            Change::Ignore
        );
    }

    #[test]
    fn checkout_links_the_customer_and_payments_find_their_subscription() {
        let session = json!({"object": "checkout.session", "mode": "subscription", "client_reference_id": "acct-1",
                             "customer": "cus_1", "subscription": "sub_1"});
        assert_eq!(
            interpret(&event("checkout.session.completed", session)),
            Change::Checkout {
                reference: "acct-1".into(),
                customer: "cus_1".into(),
                subscription: Some("sub_1".into())
            }
        );
        let payment = json!({"object": "checkout.session", "mode": "payment", "client_reference_id": "acct-1", "customer": "cus_1"});
        assert_eq!(
            interpret(&event("checkout.session.completed", payment)),
            Change::Ignore
        );

        let new = json!({"object": "invoice", "parent": {"subscription_details": {"subscription": "sub_1"}}});
        assert_eq!(
            interpret(&event("invoice.paid", new)),
            Change::Payment {
                subscription: "sub_1".into(),
                paid: true
            }
        );
        let old = json!({"object": "invoice", "subscription": "sub_2"});
        assert_eq!(
            interpret(&event("invoice.payment_failed", old)),
            Change::Payment {
                subscription: "sub_2".into(),
                paid: false
            }
        );
        assert_eq!(
            interpret(&event("invoice.paid", json!({"object": "invoice"}))),
            Change::Ignore,
            "one-off invoice"
        );
        assert_eq!(
            interpret(&event("charge.refunded", json!({}))),
            Change::Ignore
        );
        // A full refund ends the plan; a partial one does not.
        assert_eq!(
            interpret(&event(
                "charge.refunded",
                json!({"object": "charge", "refunded": true, "payment_intent": "pi_1"})
            )),
            Change::Refund {
                payment_intent: "pi_1".into()
            }
        );
        assert_eq!(
            interpret(&event(
                "charge.refunded",
                json!({"object": "charge", "refunded": false, "amount_refunded": 100, "payment_intent": "pi_1"})
            )),
            Change::Ignore
        );
    }

    #[test]
    fn the_plan_follows_entitled_subscriptions() {
        assert_eq!(plan_of([]), Plan::Free);
        assert_eq!(plan_of([(Plan::Plus, "active")]), Plan::Plus);
        assert_eq!(
            plan_of([(Plan::Pro, "past_due")]),
            Plan::Pro,
            "grace while Stripe retries"
        );
        for ended in [
            "canceled",
            "unpaid",
            "incomplete",
            "incomplete_expired",
            "paused",
        ] {
            assert_eq!(plan_of([(Plan::Max, ended)]), Plan::Free, "{ended}");
        }
        // Two subscriptions (a double checkout): the higher entitled one counts.
        assert_eq!(
            plan_of([(Plan::Plus, "active"), (Plan::Max, "trialing")]),
            Plan::Max
        );
        assert_eq!(
            plan_of([(Plan::Plus, "active"), (Plan::Max, "canceled")]),
            Plan::Plus
        );
    }

    #[test]
    fn payments_move_the_status_but_never_revive_an_ended_subscription() {
        assert_eq!(after_payment("active", false), "past_due");
        assert_eq!(after_payment("past_due", false), "past_due");
        assert_eq!(after_payment("past_due", true), "active");
        assert_eq!(after_payment("unpaid", true), "active");
        assert_eq!(after_payment("incomplete", true), "active");
        assert_eq!(after_payment("active", true), "active");
        assert_eq!(after_payment("canceled", true), "canceled");
        assert_eq!(
            after_payment("incomplete_expired", true),
            "incomplete_expired"
        );
    }

    #[test]
    fn older_events_never_roll_the_state_back() {
        assert!(is_current(10, 0));
        assert!(is_current(10, 10), "several events in one second");
        assert!(!is_current(9, 10));
    }

    #[test]
    fn quota_months_follow_the_subscription_anchor() {
        let anchor = at("2026-12-14T10:30:00Z");
        assert_eq!(
            anniversary_month(anchor, at("2026-12-20T00:00:00Z")),
            (anchor, at("2027-01-14T10:30:00Z"))
        );
        assert_eq!(
            anniversary_month(anchor, at("2027-01-14T10:29:59Z")),
            (anchor, at("2027-01-14T10:30:00Z"))
        );
        assert_eq!(
            anniversary_month(anchor, at("2027-01-14T10:30:00Z")),
            (at("2027-01-14T10:30:00Z"), at("2027-02-14T10:30:00Z"))
        );
        // A yearly plan still counts months, eleven anniversaries later.
        assert_eq!(
            anniversary_month(anchor, at("2027-12-01T00:00:00Z")),
            (at("2027-11-14T10:30:00Z"), at("2027-12-14T10:30:00Z"))
        );
        // The 31st becomes the last day of shorter months, as Stripe bills it.
        let end_of_month = at("2027-01-31T08:00:00Z");
        assert_eq!(
            anniversary_month(end_of_month, at("2027-02-15T00:00:00Z")),
            (at("2027-01-31T08:00:00Z"), at("2027-02-28T08:00:00Z"))
        );
        assert_eq!(
            anniversary_month(end_of_month, at("2027-03-01T00:00:00Z")),
            (at("2027-02-28T08:00:00Z"), at("2027-03-31T08:00:00Z"))
        );
        // Before the anchor (clock skew): the month before it.
        assert_eq!(
            anniversary_month(anchor, at("2026-12-01T00:00:00Z")),
            (at("2026-11-14T10:30:00Z"), anchor)
        );
    }
}
