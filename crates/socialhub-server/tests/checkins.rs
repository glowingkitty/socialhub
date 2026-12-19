//! Check-ins (docs/specs/check-ins.md): the event check-in lifecycle and who sees it, and space
//! check-ins that travel only in sealed peer cards.
mod common;
use chrono::{Duration, Utc};
use common::*;
use serde_json::{json, Value};

fn window(start_in_min: i64, length_h: i64) -> (String, String) {
    let start = Utc::now() + Duration::minutes(start_in_min);
    (
        start.to_rfc3339(),
        (start + Duration::hours(length_h)).to_rfc3339(),
    )
}

fn checkin(c: &mut Sdk, id: &str, w: &(String, String)) -> anyhow::Result<Value> {
    c.event_checkin(id, Some((w.0.as_str(), w.1.as_str())))
}

fn usernames(list: &Value) -> Vec<String> {
    list["people"]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| p["username"].as_str().unwrap().to_owned())
        .collect()
}

#[test]
fn event_check_in_lifecycle_window_and_expiry() {
    let s = System::new();
    let mut ada = s.user("ada_ck", true);
    let early = window(16, 3);
    fail(checkin(&mut ada, "40c3", &early), "checkin_closed");
    let ended = window(-240, 1);
    fail(checkin(&mut ada, "40c3", &ended), "checkin_closed");
    fail(ada.event_checkin("40c3", None), "event_time_required");
    let too_long = (
        Utc::now().to_rfc3339(),
        (Utc::now() + Duration::days(40)).to_rfc3339(),
    );
    fail(checkin(&mut ada, "40c3", &too_long), "event_time_required");
    fail(checkin(&mut ada, "40C3/x", &early), "invalid_event");
    // The server refuses it too (another client).
    fail(
        put(&mut ada, "/events/40C3/checkin", json!({})),
        "invalid_event",
    );

    // From 15 minutes before the start.
    let soon = window(14, 3);
    let out = checkin(&mut ada, "40c3", &soon).unwrap();
    assert_eq!(out["event_id"], "40c3");
    assert_eq!(
        ada.own_event_checkin().unwrap()["checkin"]["event_id"],
        "40c3"
    );
    // Once per event: checking in again keeps the first time.
    let first = s.json("SELECT to_json(checked_in_at) FROM event_checkins");
    checkin(&mut ada, "40c3", &soon).unwrap();
    assert_eq!(
        s.json("SELECT to_json(checked_in_at) FROM event_checkins"),
        first
    );
    // One event at a time.
    checkin(&mut ada, "fosdem", &window(0, 2)).unwrap();
    assert_eq!(s.count("SELECT count(*) FROM event_checkins"), 1);
    assert_eq!(
        ada.own_event_checkin().unwrap()["checkin"]["event_id"],
        "fosdem"
    );

    // "I left".
    ada.event_checkout("fosdem").unwrap();
    assert!(ada.own_event_checkin().unwrap()["checkin"].is_null());

    // It ends with the event: not active once over, and maintenance drops the row.
    checkin(&mut ada, "40c3", &soon).unwrap();
    s.sql("UPDATE event_checkins SET ends_at = now() - interval '1 minute'");
    assert!(ada.own_event_checkin().unwrap()["checkin"].is_null());
    s.maintain();
    assert_eq!(s.count("SELECT count(*) FROM event_checkins"), 0);
}

#[test]
fn only_checked_in_people_see_who_is_here_met_first_public_profiles_only() {
    let s = System::new();
    let mut ada = s.user("ada_here", true);
    let mut bo = s.user("bo_here", true);
    let mut cy = s.user("cy_here", true);
    let mut di = s.user("di_here", true);
    let mut ed = s.user("ed_here", true);
    connect(&mut ada, &mut cy);
    let w = window(0, 4);

    // Not checked in: no list.
    checkin(&mut bo, "40c3", &w).unwrap();
    fail(ada.event_checkins("40c3"), "not_checked_in");
    // Checked in elsewhere: still no list.
    checkin(&mut ada, "other-event", &w).unwrap();
    fail(ada.event_checkins("40c3"), "not_checked_in");

    checkin(&mut cy, "40c3", &w).unwrap();
    checkin(&mut di, "40c3", &w).unwrap();
    checkin(&mut ed, "40c3", &w).unwrap();
    // Ed is not in the public directory: never listed, still counted.
    s.sql("UPDATE accounts SET discovery_listed=false WHERE username='ed_here'");
    checkin(&mut ada, "40c3", &w).unwrap();
    let list = ada.event_checkins("40c3").unwrap();
    assert_eq!(usernames(&list), vec!["cy_here", "bo_here", "di_here"]);
    assert_eq!(list["people"][0]["met"], true);
    assert_eq!(list["people"][1]["met"], false);
    assert_eq!(list["count"], 4);
    // Public fields only: never a position or anything private.
    let text = list.to_string();
    for private in ["lat", "lon", "email", "checked_in_at", "ends_at\":\""] {
        assert!(!text.contains(private), "{private} in {text}");
    }
    assert!(list["people"][0].get("receiving_public_key").is_none());

    // Blocks hide in both directions.
    s.sql("INSERT INTO account_blocks(blocker_id, blocked_id) SELECT a.id, b.id FROM accounts a, accounts b WHERE a.username='di_here' AND b.username='ada_here'");
    assert_eq!(
        usernames(&ada.event_checkins("40c3").unwrap()),
        vec!["cy_here", "bo_here"]
    );

    // Leaving takes you off the list at once.
    bo.event_checkout("40c3").unwrap();
    assert_eq!(
        usernames(&ada.event_checkins("40c3").unwrap()),
        vec!["cy_here"]
    );
}

#[test]
fn space_check_ins_reach_only_the_audience_and_never_the_server() {
    let s = System::new();
    let mut ada = s.user("ada_sp", true);
    let mut bo = s.user("bo_sp", true);
    let mut cy = s.user("cy_sp", true);
    connect(&mut ada, &mut bo);
    connect(&mut ada, &mut cy);
    let space = s.seed_space();
    ada.set_close(&id(&bo.account), true, true).unwrap();

    // The settings default: people met, no pushes, not asked yet.
    let settings = ada.checkin_settings().unwrap();
    assert_eq!(settings["audience"], "met");
    assert_eq!(settings["notify"], false);
    assert_eq!(settings["asked"], false);

    // Nobody: no card carries it.
    ada.space_checkin(space, "Test Hall", "nobody", false)
        .unwrap();
    for c in [&mut ada, &mut bo, &mut cy] {
        c.sync_peer_cards().unwrap();
    }
    assert!(bo.peer_space_checkins().as_object().unwrap().is_empty());
    // The choice becomes the default.
    assert_eq!(ada.checkin_settings().unwrap()["audience"], "nobody");
    assert_eq!(ada.checkin_settings().unwrap()["asked"], true);

    // Close friends: only Bo.
    ada.space_checkin(space, "Test Hall", "close", false)
        .unwrap();
    for c in [&mut ada, &mut bo, &mut cy] {
        c.sync_peer_cards().unwrap();
    }
    let ada_id = id(&ada.account);
    assert_eq!(bo.peer_space_checkins()[&ada_id]["s"], space);
    assert!(cy.peer_space_checkins().get(&ada_id).is_none());

    // People met: both. The card carries only the space and the end: no position.
    ada.space_checkin(space, "Test Hall", "met", false).unwrap();
    for c in [&mut ada, &mut bo, &mut cy] {
        c.sync_peer_cards().unwrap();
    }
    let entry = cy.peer_space_checkins()[&ada_id].clone();
    assert_eq!(entry["s"], space);
    assert_eq!(entry.as_object().unwrap().len(), 2, "{entry}");

    // The server can't read it: the preferences record and the cards are sealed, and nothing is
    // stored in the clear.
    let records = s.json("SELECT to_json(array_agg(envelope::text)) FROM encrypted_records");
    assert!(!records.to_string().contains(space), "{records}");
    assert_eq!(s.count("SELECT count(*) FROM event_checkins"), 0);

    // "I left" removes it from the next cards.
    ada.space_checkout().unwrap();
    for c in [&mut ada, &mut bo, &mut cy] {
        c.sync_peer_cards().unwrap();
    }
    assert!(cy.peer_space_checkins().get(&ada_id).is_none());
    assert!(ada.own_space_checkin().unwrap()["checkin"].is_null());

    // Switching accounts ends everything.
    ada.space_checkin(space, "Test Hall", "met", false).unwrap();
    checkin(&mut ada, "40c3", &window(0, 2)).unwrap();
    let ended = ada.end_all_checkins().unwrap();
    assert_eq!(ended, json!({"event": true, "space": true}));
    assert!(ada.own_space_checkin().unwrap()["checkin"].is_null());
    assert!(ada.own_event_checkin().unwrap()["checkin"].is_null());
}

#[test]
fn notification_keys_and_pushes_only_for_connections() {
    let s = System::new();
    let mut ada = s.user("ada_nt", true);
    let mut bo = s.user("bo_nt", true);
    let stranger = s.user("cy_nt", true);
    connect(&mut ada, &mut bo);
    let bo_id = id(&bo.account);
    let cy_id = id(&stranger.account);
    let keys = ada
        .get(&format!(
            "/push/recipient-keys/people?people={bo_id},{cy_id}"
        ))
        .unwrap();
    for d in keys["devices"].as_array().unwrap() {
        assert_eq!(
            d["account_id"],
            bo_id.as_str(),
            "a stranger's devices never come back"
        );
    }
    // A notification to a stranger sends nothing.
    let out = ada
        .post_json(
            "/checkins/notify",
            json!({"people": [cy_id], "previews": {}}),
        )
        .unwrap();
    assert_eq!(out["sent"], 0);
    fail(
        ada.post_json("/checkins/notify", json!({"people": [], "previews": {}})),
        "invalid_people",
    );
}
