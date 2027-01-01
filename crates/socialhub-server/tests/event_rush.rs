//! Who can join an event, and the rush guard (docs/specs/events-projects.md "Who can join, and
//! the rush guard"): a flood of new guests, a real rush at a conference, and a small event that
//! never notices anything.
mod common;
use anyhow::Result;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::Client;
use socialhub_server::limits::Window;
use std::sync::atomic::Ordering;

/// Every guest counts as coming from an address of their own: no limit per address applies.
fn system() -> System {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.per_ip.guest_registrations = Window::default();
        s.limits.per_ip.guest_rsvps = Window::default();
        // One guest comes and goes many times here.
        s.limits.guest.rsvps = Window::default();
        s.limits.per_ip.guest_connection_requests = Window::default();
    });
    s.seed_space();
    s
}

/// A public event whose address only people who are in see.
fn event(host: &mut Sdk) -> String {
    let day = chrono::Utc::now().date_naive() + chrono::Duration::days(5);
    let item = json!({"title":"Open evening","text":"Come by.","starts_at":format!("{day}T18:00:00+01:00"),"ends_at":format!("{day}T21:00:00+01:00"),"timezone":"Europe/Berlin",
        "place":{"address":"Tempelhofer Feld, Berlin","space_id":SPACE,"lat_e6":52_473_000,"lon_e6":13_401_000,"visibility":"attendees"}});
    id(&host.item_write("event", item, "public", &[], None).unwrap())
}

fn guest(s: &System) -> Sdk {
    let mut g = s.client();
    g.prepare_anonymous(PASSWORD).unwrap();
    g.register_anonymous("web").unwrap();
    g
}
/// The host met this guest: their code was scanned and the host accepted.
fn meet(guest: &mut Sdk, host: &mut Sdk) {
    let code = host.connection_code().unwrap();
    let request = guest
        .scan_connection_code(code["token"].as_str().unwrap())
        .unwrap();
    host.accept_connection(&id(&request)).unwrap();
}
fn guests(s: &System, n: usize) -> Vec<Sdk> {
    (0..n).map(|_| guest(s)).collect()
}

fn pending(c: &mut Sdk, e: &str) -> bool {
    c.rsvp(e, "going").unwrap()["approval"] == "pending"
}
/// Joins with one session from its own thread; a client itself stays on its thread.
fn join_as(base: &str, token: &Value, e: &str) -> Result<Value> {
    let mut c = Client::new(base, Http::new(base))?;
    c.token = token.clone();
    put(
        &mut c,
        &format!("/events/{e}/rsvp"),
        json!({"status":"going"}),
    )
}
/// Everyone joins at the same moment; returns who is in and who waits.
fn all_at_once(s: &System, people: Vec<Sdk>, e: &str) -> (Vec<Sdk>, Vec<Sdk>) {
    let start = std::sync::Barrier::new(people.len());
    let tokens: Vec<Value> = people.iter().map(|g| g.token.clone()).collect();
    let waits: Vec<bool> = std::thread::scope(|scope| {
        let threads: Vec<_> = tokens
            .iter()
            .map(|token| {
                let (start, base) = (&start, &s.base);
                scope.spawn(move || {
                    start.wait();
                    join_as(base, token, e).unwrap()["approval"] == "pending"
                })
            })
            .collect();
        threads.into_iter().map(|t| t.join().unwrap()).collect()
    });
    let (mut inside, mut waiting) = (vec![], vec![]);
    for (g, w) in people.into_iter().zip(waits) {
        if w { &mut waiting } else { &mut inside }.push(g);
    }
    (inside, waiting)
}
fn rush_notices(c: &mut Sdk) -> Vec<Value> {
    let all = c.item_notices().unwrap();
    let of = |k: &str| -> Vec<Value> {
        let list = all.as_array().unwrap().iter();
        list.filter(|n| n["kind"] == k).cloned().collect()
    };
    assert!(of("signup").is_empty(), "no notice per person: {all}");
    of("rush")
}
fn waiting_ids(host: &mut Sdk, e: &str) -> Vec<String> {
    let list = host.attendees(e).unwrap();
    let list = list.as_array().unwrap().iter();
    list.filter(|a| a["approval"] == "pending")
        .map(id)
        .collect()
}
fn going(c: &mut Sdk, e: &str) -> i64 {
    c.event_get(e).unwrap()["rsvp"]["going"].as_i64().unwrap()
}
fn later(s: &System, minutes: i64) {
    s.state
        .clock_offset
        .fetch_add(minutes * 60, Ordering::Relaxed);
}

#[test]
fn a_flood_of_new_guests_waits_for_the_host() {
    let s = system();
    let mut host = s.user("rush_host", true);
    let e = event(&mut host);
    let (mut inside, mut waiting) = all_at_once(&s, guests(&s, 32), &e);
    assert_eq!((inside.len(), waiting.len()), (20, 12));
    assert_eq!(going(&mut host, &e), 20);

    // One notice for the whole flood, without anyone's name.
    let told = rush_notices(&mut host);
    assert_eq!(told.len(), 1, "{told:?}");
    assert_eq!(told[0]["title"], Value::Null);

    // Waiting people see no address and do not count; people who are in do see it.
    let seen = waiting[0].event_get(&e).unwrap();
    assert!(!seen.to_string().contains("Tempelhofer"), "{seen}");
    assert_eq!(seen["rsvp"]["approval"], "pending");
    assert!(inside[0]
        .event_get(&e)
        .unwrap()
        .to_string()
        .contains("Tempelhofer"));

    // Leaving frees no place, and asking again or coming back changes nothing.
    for g in &mut inside[..5] {
        g.leave_event(&e).unwrap();
    }
    assert!(pending(&mut waiting[0], &e));
    waiting[1].leave_event(&e).unwrap();
    assert!(pending(&mut waiting[1], &e));
    assert!(pending(&mut guest(&s), &e));
    assert!(!pending(&mut inside[0], &e), "was in before the rush");

    // Nobody else waits because of the guard.
    let mut member = s.user("rush_member", true);
    assert!(!pending(&mut member, &e));
    let mut met = guest(&s);
    meet(&mut met, &mut host);
    assert!(!pending(&mut met, &e));
    let mut old = guest(&s);
    let old_id = id(&old.account);
    s.sql(&format!(
        "UPDATE accounts SET created_at=now()-interval '25 hours' WHERE id='{old_id}'"
    ));
    assert!(!pending(&mut old, &e));

    // At most one notice an hour, then one with the number of people waiting.
    s.maintain();
    assert_eq!(rush_notices(&mut host).len(), 1);
    later(&s, 30);
    assert!(pending(&mut guest(&s), &e));
    later(&s, 31);
    s.maintain();
    let told = rush_notices(&mut host);
    assert_eq!(told.len(), 1);
    assert_eq!(told[0]["count"], 14);
    s.maintain();
    assert_eq!(rush_notices(&mut host).len(), 1);

    // The rush went on for half an hour: an hour after its last request new guests are in again.
    assert!(pending(&mut guest(&s), &e));
    later(&s, 61);
    assert!(!pending(&mut guest(&s), &e));
    // The people who asked during the rush still wait for the host.
    assert_eq!(waiting_ids(&mut host, &e).len(), 15);
}

#[test]
fn a_conference_rush_is_let_in_with_one_step() {
    let s = system();
    let mut host = s.user("conf_host", true);
    let mut other = s.user("conf_other", true);
    let e = event(&mut host);
    let (_inside, _waiting) = all_at_once(&s, guests(&s, 26), &e);
    let seen = waiting_ids(&mut host, &e);
    assert_eq!(seen.len(), 6);
    // Two more ask after the host opened the list.
    assert!(pending(&mut guest(&s), &e));
    assert!(pending(&mut guest(&s), &e));

    fail(
        other.decide_signups(&e, &seen, "accepted", None),
        "host_only",
    );
    fail(other.event_joining(&e), "host_only");
    let done = host.decide_signups(&e, &seen, "accepted", None).unwrap();
    assert_eq!(done["decided"].as_array().unwrap().len(), 6);
    assert_eq!(done["joining"]["waiting"], 2);
    assert_eq!(waiting_ids(&mut host, &e).len(), 2);
    assert_eq!(going(&mut host, &e), 26);
    // The same step twice decides nobody and does not open the event further.
    let again = host.decide_signups(&e, &seen, "accepted", None).unwrap();
    assert_eq!(again["decided"], json!([]));

    // Twice as many get in now before anyone waits.
    let (inside, waiting) = all_at_once(&s, guests(&s, 43), &e);
    assert_eq!((inside.len(), waiting.len()), (40, 3));
}

#[test]
fn declining_all_and_opening_again() {
    let s = system();
    let mut host = s.user("shut_host", true);
    let e = event(&mut host);
    let (mut inside, mut waiting) = all_at_once(&s, guests(&s, 24), &e);
    // One is declined as a person, the rest together while the event closes to guests.
    let mut single = waiting.pop().unwrap();
    let single_id = id(&single.account);
    host.decide_signup(&e, &single_id, "declined").unwrap();
    let seen = waiting_ids(&mut host, &e);
    assert_eq!(seen.len(), 3);
    let done = host
        .decide_signups(&e, &seen, "declined", Some("plus"))
        .unwrap();
    assert_eq!(done["joining"]["who"], "plus");

    // Nobody who is in is removed; they may answer again. New guests cannot join.
    assert_eq!(going(&mut host, &e), 20);
    assert!(!pending(&mut inside[0], &e));
    fail(guest(&s).rsvp(&e, "going"), "event_plus_only");
    fail(waiting[0].rsvp(&e, "going"), "signup_declined");
    assert!(!pending(&mut s.user("shut_member", true), &e));
    let mut met = guest(&s);
    meet(&mut met, &mut host);
    assert!(!pending(&mut met, &e));
    assert_eq!(met.event_get(&e).unwrap()["who_can_join"], "plus");

    // Open again: people declined together may ask, the one declined alone may not.
    host.set_event_joining(&e, "everyone").unwrap();
    assert_eq!(
        waiting[0].event_get(&e).unwrap()["rsvp"]["may_ask_again"],
        true
    );
    assert!(pending(&mut waiting[0], &e), "the rush is not over");
    fail(single.rsvp(&e, "going"), "signup_declined");
    later(&s, 61);
    assert!(!pending(&mut waiting[1], &e));
    fail(single.rsvp(&e, "going"), "signup_declined");
}

#[test]
fn declining_all_without_closing_holds_for_the_rush() {
    let s = system();
    let mut host = s.user("hold_host", true);
    let e = event(&mut host);
    let (_inside, mut waiting) = all_at_once(&s, guests(&s, 22), &e);
    let seen = waiting_ids(&mut host, &e);
    host.decide_signups(&e, &seen, "declined", None).unwrap();
    fail(waiting[0].rsvp(&e, "going"), "signup_declined");
    later(&s, 61);
    assert!(!pending(&mut waiting[0], &e));
}

#[test]
fn a_small_event_never_notices_the_guard() {
    let s = system();
    let mut host = s.user("small_host", true);
    let e = event(&mut host);
    let (mut inside, waiting) = all_at_once(&s, guests(&s, 8), &e);
    assert_eq!((inside.len(), waiting.len()), (8, 0));
    // One undecided guest is counted once, however often they come and go.
    for _ in 0..15 {
        inside[0].leave_event(&e).unwrap();
        assert!(!pending(&mut inside[0], &e));
    }
    assert!(!pending(&mut guest(&s), &e));
    assert!(rush_notices(&mut host).is_empty());
    let j = host.event_joining(&e).unwrap();
    assert_eq!(j, json!({"who":"everyone","waiting":0,"rush_until":null}));
}

/// The setting can come with a new event, and only the two choices exist.
#[test]
fn an_event_starts_with_the_chosen_setting() {
    let s = system();
    let mut host = s.user("start_host", true);
    let day = chrono::Utc::now().date_naive() + chrono::Duration::days(5);
    let item = |who: &str| json!({"title":"Members","text":"Hi.","starts_at":format!("{day}T18:00:00+01:00"),"ends_at":format!("{day}T21:00:00+01:00"),"timezone":"Europe/Berlin","online":{"url":"https://example.org/call"},"who_can_join":who});
    let e = id(&host
        .item_write("event", item("plus"), "public", &[], None)
        .unwrap());
    fail(guest(&s).rsvp(&e, "going"), "event_plus_only");
    fail(
        host.item_write("event", item("nobody"), "public", &[], None),
        "invalid_joining",
    );
    host.item_write("event", item("everyone"), "public", &[], Some(&e))
        .unwrap();
    assert!(!pending(&mut guest(&s), &e));
}

/// Parallel joins do not get a guest past the three new events a week.
#[test]
fn the_weekly_number_holds_in_parallel() {
    let s = system();
    let mut host = s.user("week_host", true);
    let events: Vec<String> = (0..8).map(|_| event(&mut host)).collect();
    let token = guest(&s).token.clone();
    std::thread::scope(|scope| {
        for e in &events {
            let (base, token) = (&s.base, &token);
            scope.spawn(move || {
                let _ = join_as(base, token, e);
            });
        }
    });
    assert_eq!(
        s.count("SELECT count(*) FROM event_rsvps WHERE status='going'"),
        3
    );
}
