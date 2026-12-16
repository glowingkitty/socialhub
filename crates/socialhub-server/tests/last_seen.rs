//! Rough last seen (docs/specs/last-seen.md) against the real server: only people met in person,
//! sealed in the receipt record (never a chat message, nothing readable on the server, the same
//! size on or off), announced after a random delay, decayed by the receiver, mutual and off at
//! once.
mod common;
use common::*;
use serde_json::Value;
use std::sync::atomic::{AtomicU64, Ordering};

/// Test time: the real clock plus a shift the test moves forward (one shared clock).
static SHIFT_MS: AtomicU64 = AtomicU64::new(0);
const MINUTE: u64 = 60_000;
const DAY: u64 = 86_400_000;

fn clock() -> u64 {
    let real = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_millis() as u64;
    real + SHIFT_MS.load(Ordering::SeqCst)
}
fn advance(ms: u64) {
    SHIFT_MS.fetch_add(ms, Ordering::SeqCst);
}

fn system() -> System {
    System::configured(|s| {
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn user(s: &System, name: &str) -> Sdk {
    let mut c = s.user(name, false);
    c.wall_clock = clock;
    c.publish_device().unwrap();
    c
}

/// What `viewer` shows for `person` (`None`: nothing).
fn shown(viewer: &mut Sdk, person: &Sdk) -> Option<String> {
    viewer.last_seen(0)["people"][id(&person.account)]
        .as_str()
        .map(str::to_owned)
}

/// The sealed receipt record `author` keeps in `chat`, as the server stores it.
fn sealed(reader: &mut Sdk, chat: &str, author: &Sdk) -> Value {
    reader.get(&format!("/chats/{chat}/messages")).unwrap()["receipts"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["account_id"] == author.account["id"])
        .cloned()
        .unwrap_or(Value::Null)
}

#[test]
fn last_seen_reaches_only_people_met_in_person_sealed_delayed_decayed_and_mutual() {
    let s = system();
    let mut alice = user(&s, "alilast");
    let mut bob = user(&s, "boblast");
    // Start on a Tuesday noon, so "the next day" stays in the same Monday-based week.
    let into_week = (clock() + 3 * DAY) % (7 * DAY);
    advance((8 * DAY + DAY / 2 - into_week) % (7 * DAY));
    connect(&mut alice, &mut bob); // a QR code: met in person
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    assert_eq!(
        alice.get(&format!("/chats/{chat}")).unwrap()["met_in_person"],
        true
    );

    let lines = bob.history(&chat).unwrap().as_array().unwrap().len();
    // Nothing is shown before anyone was active.
    assert_eq!(shown(&mut bob, &alice), None);
    assert_eq!(bob.last_seen(0)["enabled"], true, "on by default");

    // Alice uses the app: her first record of the day says today, and Bob sees it.
    alice.last_seen_activity(0).unwrap();
    alice.sync_chat(&chat).unwrap();
    bob.last_seen_activity(0).unwrap();
    bob.sync_chat(&chat).unwrap();
    assert_eq!(shown(&mut bob, &alice).as_deref(), Some("today"));

    // The server holds only the sealed record: no day, no switch, and no chat message.
    let raw = alice
        .get(&format!("/chats/{chat}/messages"))
        .unwrap()
        .to_string();
    for word in ["\"active\"", "last_seen", "\"day\""] {
        assert!(!raw.contains(word), "{word} readable on the server");
    }
    let history = bob.history(&chat).unwrap();
    assert_eq!(
        history.as_array().unwrap().len(),
        lines,
        "last seen became a chat message: {history}"
    );

    // The next day Bob's device decays it by itself: this week.
    advance(DAY);
    assert_eq!(shown(&mut bob, &alice).as_deref(), Some("week"));

    // Alice is active again: the new day waits for its random delay (1 to 10 minutes)...
    alice.last_seen_activity(0).unwrap();
    alice.sync_chat(&chat).unwrap();
    bob.sync_chat(&chat).unwrap();
    assert_eq!(
        shown(&mut bob, &alice).as_deref(),
        Some("week"),
        "announced without the delay"
    );
    // ...and goes out once it is over.
    advance(11 * MINUTE);
    let tick = alice.last_seen_activity(0).unwrap();
    assert_eq!(tick["updated"], 1, "{tick}");
    bob.sync_chat(&chat).unwrap();
    assert_eq!(shown(&mut bob, &alice).as_deref(), Some("today"));

    // Bob's device also remembers when Alice last wrote: activity it already knows about.
    alice.send_chat(&chat, "hi").unwrap();
    bob.sync_chat(&chat).unwrap();
    assert!(bob.state["last_seen"]["people"][id(&alice.account)]["messaged_at"].is_u64());

    // Over a week without news: older.
    advance(8 * DAY);
    assert_eq!(shown(&mut bob, &alice).as_deref(), Some("older"));
    advance(MINUTE);
    alice.last_seen_activity(0).unwrap();
    advance(11 * MINUTE);
    alice.last_seen_activity(0).unwrap();

    // Alice turns it off: hidden at once, the record keeps its size, and she sees nobody's.
    let before = sealed(&mut bob, &chat, &alice);
    alice.set_last_seen(false).unwrap();
    let after = sealed(&mut bob, &chat, &alice);
    assert_ne!(before["envelope"], after["envelope"], "no new record");
    assert_eq!(
        before["envelope"].to_string().len(),
        after["envelope"].to_string().len(),
        "the size tells on from off"
    );
    bob.sync_chat(&chat).unwrap();
    assert_eq!(shown(&mut bob, &alice), None);
    let view = alice.last_seen(0);
    assert_eq!(view["enabled"], false);
    assert!(view["people"].as_object().unwrap().is_empty());

    // While off, the record is still rewritten once a day (sealed anew, still hidden): the
    // server sees the same pattern either way.
    advance(DAY);
    alice.last_seen_activity(0).unwrap();
    advance(11 * MINUTE);
    let quiet = sealed(&mut bob, &chat, &alice);
    assert_eq!(alice.last_seen_activity(0).unwrap()["updated"], 1);
    let rewritten = sealed(&mut bob, &chat, &alice);
    assert_ne!(quiet["envelope"], rewritten["envelope"]);
    assert_eq!(
        quiet["envelope"].to_string().len(),
        rewritten["envelope"].to_string().len()
    );
    bob.sync_chat(&chat).unwrap();
    assert_eq!(shown(&mut bob, &alice), None);

    // On again: shown again at once.
    alice.set_last_seen(true).unwrap();
    bob.sync_chat(&chat).unwrap();
    assert_eq!(shown(&mut bob, &alice).as_deref(), Some("today"));
    alice.sync_chat(&chat).unwrap();
    assert!(shown(&mut alice, &bob).is_some(), "Bob's day is gone");

    // Mutual: Bob turns it off. Alice stops seeing his, and her next record hides hers from him.
    bob.set_last_seen(false).unwrap();
    alice.sync_chat(&chat).unwrap();
    assert_eq!(shown(&mut alice, &bob), None);
    bob.sync_chat(&chat).unwrap();
    assert_eq!(
        shown(&mut bob, &alice),
        None,
        "Alice's record still shows Bob her day"
    );
    bob.set_last_seen(true).unwrap();
    // Once Alice's device sees Bob on again, her record shows him her day again.
    alice.sync_chat(&chat).unwrap();
    bob.sync_chat(&chat).unwrap();
    assert_eq!(shown(&mut bob, &alice).as_deref(), Some("today"));
}

#[test]
fn last_seen_never_reaches_people_not_met_in_person() {
    let s = system();
    let mut dana = user(&s, "danlast");
    let mut erin = user(&s, "erilast");
    connect(&mut dana, &mut erin);
    // A connection made remotely, not by a code or a confirmed "We've met in person".
    s.sql(&format!(
        "UPDATE connection_requests SET code_expires_at=NULL, via=NULL WHERE sender_id IN ('{0}','{1}') AND recipient_id IN ('{0}','{1}')",
        id(&dana.account),
        id(&erin.account)
    ));
    let chat = dana.create_chat(&[id(&erin.account)]).unwrap();
    erin.sync_chat(&chat).unwrap();
    assert_eq!(
        dana.get(&format!("/chats/{chat}")).unwrap()["met_in_person"],
        false
    );
    dana.last_seen_activity(0).unwrap();
    dana.send_chat(&chat, "hi").unwrap();
    dana.sync_chat(&chat).unwrap();
    erin.last_seen_activity(0).unwrap();
    erin.sync_chat(&chat).unwrap();
    dana.sync_chat(&chat).unwrap();
    assert_eq!(shown(&mut erin, &dana), None);
    assert_eq!(shown(&mut dana, &erin), None);
    // The record still has the same fields (the same size as one that shows a day).
    let record = sealed(&mut erin, &chat, &dana);
    assert!(record["envelope"].is_object(), "{record}");
}
