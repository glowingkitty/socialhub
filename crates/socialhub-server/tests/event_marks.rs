//! Going and interested (docs/specs/events-projects.md "Interested and who sees it"): the marks
//! reach only the chosen audience inside the sealed peer cards, switching replaces the older
//! mark, and the server never sees which events a person is interested in.
mod common;
use common::*;
use serde_json::{json, Value};

fn marks_of(viewer: &Sdk, author: &Sdk) -> Vec<Value> {
    viewer.peer_event_marks()[id(&author.account)]
        .as_array()
        .cloned()
        .unwrap_or_default()
}

#[test]
fn marks_reach_only_their_audience_and_the_server_never_sees_them() {
    let s = System::new();
    let mut ada = s.user("ada_m", true);
    let mut bo = s.user("bo_m", true);
    let mut cy = s.user("cy_m", true);
    connect(&mut ada, &mut bo);
    connect(&mut ada, &mut cy);
    let cy_id = id(&cy.account);
    ada.set_close(&id(&bo.account), true, true).unwrap();

    ada.set_event_mark("listing-one", Some("interested"))
        .unwrap();
    ada.join_listing("listing-two", true).unwrap();
    for c in [&mut ada, &mut bo, &mut cy] {
        c.sync_peer_cards().unwrap();
    }
    // The default audience is the people met in person: both see both.
    for viewer in [&bo, &cy] {
        let marks = marks_of(viewer, &ada);
        assert!(
            marks.contains(&json!({"i":"listing-one","s":"i"})),
            "{marks:?}"
        );
        assert!(
            marks.contains(&json!({"i":"listing-two","s":"g"})),
            "{marks:?}"
        );
    }

    // Close friends only.
    ada.set_event_audience("close").unwrap();
    for c in [&mut ada, &mut bo, &mut cy] {
        c.sync_peer_cards().unwrap();
    }
    assert_eq!(marks_of(&bo, &ada).len(), 2);
    assert!(marks_of(&cy, &ada).is_empty());

    // Making cy a close friend gives cy the marks; taking it back removes them again.
    ada.set_close(&cy_id, true, true).unwrap();
    for c in [&mut ada, &mut cy] {
        c.sync_peer_cards().unwrap();
    }
    assert_eq!(marks_of(&cy, &ada).len(), 2);
    ada.set_close(&cy_id, false, false).unwrap();
    for c in [&mut ada, &mut cy] {
        c.sync_peer_cards().unwrap();
    }
    assert!(marks_of(&cy, &ada).is_empty());

    // Only me.
    ada.set_event_audience("nobody").unwrap();
    for c in [&mut ada, &mut bo] {
        c.sync_peer_cards().unwrap();
    }
    assert!(marks_of(&bo, &ada).is_empty());

    // Switching replaces the older mark; going on a listing leaves "interested" behind.
    ada.set_event_audience("met").unwrap();
    ada.set_event_mark("listing-one", Some("going")).unwrap();
    ada.set_event_mark("listing-two", Some("interested"))
        .unwrap();
    for c in [&mut ada, &mut bo] {
        c.sync_peer_cards().unwrap();
    }
    let marks = marks_of(&bo, &ada);
    assert!(
        marks.contains(&json!({"i":"listing-one","s":"g"})),
        "{marks:?}"
    );
    assert!(
        marks.contains(&json!({"i":"listing-two","s":"i"})),
        "{marks:?}"
    );
    assert_eq!(marks.len(), 2);
    let settings = ada.preferences().unwrap();
    assert!(
        settings["joined_listings"].is_null(),
        "interested leaves the joined list"
    );

    // Clearing removes it.
    ada.set_event_mark("listing-two", None).unwrap();
    for c in [&mut ada, &mut bo] {
        c.sync_peer_cards().unwrap();
    }
    assert_eq!(
        marks_of(&bo, &ada),
        vec![json!({"i":"listing-one","s":"g"})]
    );

    fail(ada.set_event_audience("world"), "invalid_preference");
    fail(
        ada.set_event_mark("listing-one", Some("maybe")),
        "invalid_preference",
    );

    // The server holds ciphertext only: no event id in the stored records.
    let stored =
        s.json("SELECT to_json(envelope::text) FROM encrypted_records WHERE purpose='preferences'");
    assert!(!stored.to_string().contains("listing-"), "{stored}");

    // Another device of the same account sees the audience and the marks.
    let mut laptop = s.client();
    sign_in(&mut laptop, &email(&s, "ada_m"), PASSWORD).unwrap();
    let synced = laptop.preferences().unwrap();
    assert_eq!(synced["event_audience"], "met");
    assert_eq!(synced["event_marks"], json!(["g:listing-one"]));
}
