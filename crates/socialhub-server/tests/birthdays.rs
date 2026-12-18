//! Birthdays (docs/specs/birthdays.md): the own settings are an end-to-end encrypted record,
//! and the birthday reaches only the chosen audience inside the sealed peer card.
mod common;
use common::*;
use serde_json::json;

#[test]
fn the_birthday_reaches_only_its_audience_and_the_server_never_sees_it() {
    let s = System::new();
    let mut ada = s.user("ada_b", true);
    let mut bo = s.user("bo_b", true);
    let mut cy = s.user("cy_b", true);
    connect(&mut ada, &mut bo);
    connect(&mut ada, &mut cy);
    let (bo_id, cy_id) = (id(&bo.account), id(&cy.account));
    ada.set_close(&bo_id, true, true).unwrap();

    // Defaults: close friends, reminders on, nothing set.
    let own = ada.refresh_own_birthday().unwrap();
    assert_eq!(own["audience"], "close");
    assert_eq!(own["reminders"], true);
    assert!(own["day"].is_null());

    fail(
        ada.set_own_birthday(&json!({"day":{"m":2,"d":30}})),
        "invalid_birthday",
    );
    fail(
        ada.set_own_birthday(&json!({"audience":"world"})),
        "invalid_birthday_audience",
    );

    // The year is a separate opt-in: not shared by default.
    ada.set_own_birthday(&json!({"day":{"m":2,"d":29,"y":1996}}))
        .unwrap();
    ada.sync_peer_cards().unwrap();
    bo.sync_peer_cards().unwrap();
    cy.sync_peer_cards().unwrap();
    assert_eq!(bo.peer_birthdays()[id(&ada.account)], json!({"m":2,"d":29}));
    // Close friends only: the person who is just met gets nothing.
    assert!(cy.peer_birthdays().as_object().unwrap().is_empty());

    // Server: only an envelope, no day or month in plain text.
    let stored =
        s.json("SELECT to_json(envelope::text) FROM encrypted_records WHERE purpose='birthday'");
    assert!(!stored.to_string().contains("1996") && !stored.to_string().contains("\"d\""));

    // Opt in to the year and widen the audience to everyone met.
    ada.set_own_birthday(&json!({"show_year":true,"audience":"met"}))
        .unwrap();
    ada.sync_peer_cards().unwrap();
    bo.sync_peer_cards().unwrap();
    cy.sync_peer_cards().unwrap();
    let expect = json!({"m":2,"d":29,"y":1996});
    assert_eq!(bo.peer_birthdays()[id(&ada.account)], expect);
    assert_eq!(cy.peer_birthdays()[id(&ada.account)], expect);

    // Demoting a close friend does not matter for "met"; "nobody" removes it from everyone.
    ada.set_own_birthday(&json!({"audience":"nobody"})).unwrap();
    ada.sync_peer_cards().unwrap();
    bo.sync_peer_cards().unwrap();
    cy.sync_peer_cards().unwrap();
    assert!(bo.peer_birthdays().as_object().unwrap().is_empty());
    assert!(cy.peer_birthdays().as_object().unwrap().is_empty());

    // Back to close friends, then Cy is promoted: Cy now gets it with the next card.
    ada.set_own_birthday(&json!({"audience":"close"})).unwrap();
    ada.set_close(&cy_id, true, true).unwrap();
    ada.sync_peer_cards().unwrap();
    cy.sync_peer_cards().unwrap();
    assert_eq!(cy.peer_birthdays()[id(&ada.account)], expect);
    // Demoted again: the next card drops it.
    ada.set_close(&cy_id, false, false).unwrap();
    ada.sync_peer_cards().unwrap();
    cy.sync_peer_cards().unwrap();
    assert!(cy.peer_birthdays().as_object().unwrap().is_empty());

    // A second device of the same account sees the same settings (one synced record).
    let mut laptop = s.client();
    sign_in(&mut laptop, &email(&s, "ada_b"), PASSWORD).unwrap();
    let synced = laptop.refresh_own_birthday().unwrap();
    assert_eq!(synced["audience"], "close");
    assert_eq!(synced["day"], json!({"m":2,"d":29,"y":1996}));
    laptop
        .set_own_birthday(&json!({"reminders":false}))
        .unwrap();
    assert_eq!(ada.refresh_own_birthday().unwrap()["reminders"], false);
}
