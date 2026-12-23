//! Scheduled posts count for the day and month they go out (owner, 23 Dec 2026): many can be
//! scheduled in a row as long as no single day is over the plan's daily allowance; moving or
//! deleting one gives its day back; at most 100 wait at once; only a short-window limit guards
//! against scripts (limits.rs `scheduled_posts`).
mod common;
use chrono::{Datelike, Duration, NaiveDate, Utc};
use common::*;
use serde_json::{json, Value};
use socialhub_server::limits::{Limits, Window};

fn system(limits: &str, configure: impl FnOnce(&mut Limits) + Send + 'static) -> System {
    let limits: Limits = serde_json::from_str(limits).unwrap();
    let system = System::configured(move |s| {
        let harness = std::mem::replace(&mut s.limits, limits);
        s.limits.namespace = harness.namespace;
        s.limits.signups_per_ip = harness.signups_per_ip;
        s.limits.guest_pow = harness.guest_pow;
        s.limits.lookups = harness.lookups;
        s.anonymous_pow_bits = 0;
        configure(&mut s.limits);
    });
    system.seed_space();
    system
}

/// Noon UTC, `days` days from today.
fn noon(days: i64) -> String {
    let day = Utc::now().date_naive() + Duration::days(days);
    day.and_hms_opt(12, 0, 0).unwrap().and_utc().to_rfc3339()
}

fn schedule(c: &mut Sdk, text: &str, at: &str) -> anyhow::Result<Value> {
    c.post_payload_with_schedule(json!({"text": text}), "public", None, None, Some(at))
}

fn used(s: &System, c: &Sdk, period: &str, start: NaiveDate) -> i64 {
    s.count(&format!(
        "SELECT COALESCE(SUM(used),0)::bigint FROM quota_usage WHERE account_id='{}'
           AND metric='public_posts' AND period='{period}' AND period_start='{start}'",
        id(&c.account)
    ))
}

#[test]
fn fifty_posts_over_several_days_schedule_in_a_row_and_each_day_keeps_its_allowance() {
    // Plus with 10 public posts a day (the owner's example); the short window out of the way.
    let s = system(
        r#"{"quotas":{"plus":{"public_posts":{"day":10}}},"promo":{"slots":0}}"#,
        |l| l.account.scheduled_posts = Window::new(None, Some(120), None),
    );
    let mut alice = s.user("alice", true);
    let mut ids = Vec::new();
    for day in 1..=5 {
        for n in 0..10 {
            let post = schedule(&mut alice, &format!("day {day} post {n}"), &noon(day)).unwrap();
            assert_eq!(post["status"], "scheduled");
            ids.push((day, id(&post)));
        }
    }
    // Nothing is counted for today; each posting day has its 10.
    let today = Utc::now().date_naive();
    assert_eq!(used(&s, &alice, "d", today), 0);
    assert_eq!(used(&s, &alice, "d", today + Duration::days(1)), 10);
    // Posting today still works: today's allowance is untouched.
    alice.post("now", "public", None).unwrap();

    // The 11th on a full day is refused with the day, and nothing is kept.
    let refused = schedule(&mut alice, "one too many", &noon(1));
    fail(refused, "scheduled_day_full");
    assert_eq!(
        s.count("SELECT count(*) FROM posts WHERE payload->>'text'='one too many'"),
        0
    );
    // Another day is fine.
    schedule(&mut alice, "day 6", &noon(6)).unwrap();

    // Deleting gives the day back.
    let (_, first) = ids[0].clone();
    alice.cancel_scheduled_post(&first).unwrap();
    assert_eq!(used(&s, &alice, "d", today + Duration::days(1)), 9);
    schedule(&mut alice, "back on day 1", &noon(1)).unwrap();

    // Moving onto a full day is refused and changes nothing; moving to a free day frees the old.
    let (_, second_day) = ids[10].clone();
    fail(
        alice.update_scheduled_post(&second_day, &noon(1), None),
        "scheduled_day_full",
    );
    assert_eq!(used(&s, &alice, "d", today + Duration::days(2)), 10);
    alice
        .update_scheduled_post(&second_day, &noon(7), None)
        .unwrap();
    assert_eq!(used(&s, &alice, "d", today + Duration::days(2)), 9);
    assert_eq!(used(&s, &alice, "d", today + Duration::days(7)), 1);

    // When it goes out it stays counted for its day, once.
    s.sql(&format!(
        "UPDATE posts SET scheduled_at=now()-interval '1 second' WHERE id='{second_day}'"
    ));
    assert_eq!(s.maintain()["scheduled_posts"], 1);
    assert_eq!(used(&s, &alice, "d", today + Duration::days(7)), 1);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM scheduled_post_charges WHERE post_id='{second_day}'"
        )),
        0
    );
}

#[test]
fn a_post_scheduled_into_next_month_counts_for_that_month() {
    let s = system(r#"{"promo":{"slots":0}}"#, |_| {});
    let mut alice = s.user("alice", true);
    let today = Utc::now().date_naive();
    let next_month = if today.month() == 12 {
        NaiveDate::from_ymd_opt(today.year() + 1, 1, 1)
    } else {
        NaiveDate::from_ymd_opt(today.year(), today.month() + 1, 1)
    }
    .unwrap();
    let days = (next_month - today).num_days();
    if days > 29 {
        return; // The first of the month: next month is more than 30 days ahead.
    }
    let this_month = today.with_day(1).unwrap();
    schedule(&mut alice, "next month", &noon(days)).unwrap();
    assert_eq!(used(&s, &alice, "m", this_month), 0);
    assert_eq!(used(&s, &alice, "m", next_month), 1);
    assert_eq!(used(&s, &alice, "d", next_month), 1);
}

#[test]
fn scheduling_too_fast_and_too_many_waiting_say_so() {
    let s = system(r#"{"promo":{"slots":0}}"#, |l| {
        l.account.scheduled_posts = Window::new(Some(3), Some(120), None);
        l.scheduled_waiting = 3;
    });
    // Three waiting is the cap here: the fourth is refused for that reason.
    let mut alice = s.user("alice", true);
    for n in 0..3 {
        schedule(&mut alice, &format!("wait {n}"), &noon(n + 1)).unwrap();
    }
    fail(
        schedule(&mut alice, "wait 3", &noon(4)),
        "scheduled_waiting_full",
    );

    // With room again, the fourth within a minute is too fast.
    let mut bob = s.user("bob", true);
    let mut made = Vec::new();
    for n in 0..3 {
        made.push(id(
            &schedule(&mut bob, &format!("fast {n}"), &noon(1)).unwrap()
        ));
    }
    bob.cancel_scheduled_post(&made[0]).unwrap();
    fail(schedule(&mut bob, "fast 3", &noon(2)), "scheduled_too_fast");
}

#[test]
fn two_devices_at_once_cannot_both_take_the_last_place_of_a_day() {
    let s = system(
        r#"{"quotas":{"plus":{"public_posts":{"day":2}}},"promo":{"slots":0}}"#,
        |_| {},
    );
    let mut phone = s.user("ada", true);
    schedule(&mut phone, "first", &noon(3)).unwrap();
    let at = noon(3);
    let address = email(&s, "ada");
    // Two more devices of the same account, each signed in and sending at the same moment.
    let ready = std::sync::Barrier::new(2);
    let (a, b) = std::thread::scope(|scope| {
        let device = |name: &'static str| {
            let (s, at, address, ready) = (&s, &at, &address, &ready);
            scope.spawn(move || {
                let mut c = s.client();
                sign_in(&mut c, address, PASSWORD).unwrap();
                ready.wait();
                schedule(&mut c, name, at).is_ok()
            })
        };
        let one = device("phone");
        let two = device("laptop");
        (one.join().unwrap(), two.join().unwrap())
    });
    assert!(a ^ b, "exactly one gets the last place: {a} {b}");
    assert_eq!(
        used(&s, &phone, "d", Utc::now().date_naive() + Duration::days(3)),
        2
    );
}
