//! Link hygiene (owner, 6 Dec 2026; docs/reports/misuse-threat-assessment.md fix 9): group invite
//! links work for 30 days by default ("never" stays available), lookups that take a secret code
//! are rate limited, and a contact invite carries no private name.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{contact_model::Edit, crypto};
use socialhub_server::limits::{LookupLimits, Window};

fn day(n: u32) -> Window {
    Window::new(None, None, Some(n))
}

#[test]
fn group_links_default_to_30_days_and_never_is_still_allowed() {
    // A group name needs the guideline check: without a moderation provider the server refuses
    // it (group_name_check_unavailable), so the test double is on.
    let s = System::configured(|s| s.moderation.provider = "mock".into());
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    let chat = alice.create_group("Just me", &[], None).unwrap();
    let made = alice
        .group_link_create(&chat, false, None, None, None, None)
        .unwrap();
    let expires = chrono::DateTime::parse_from_rfc3339(made["expires_at"].as_str().unwrap())
        .unwrap()
        .with_timezone(&chrono::Utc);
    let days = (expires - chrono::Utc::now()).num_hours() as f64 / 24.0;
    assert!((29.9..=30.0).contains(&days), "{days} days");
    // The admin can still choose "never".
    let never = alice
        .group_link_settings(&chat, Some(0), None, None)
        .unwrap();
    assert!(never["expires_at"].is_null(), "{never}");
    assert_eq!(never["active"], true);
    // And nothing beyond the maximum (30 days).
    fail(
        alice.group_link_settings(&chat, Some(31), None, None),
        "invalid_link_settings",
    );
}

#[test]
fn lookups_that_take_a_secret_code_are_rate_limited() {
    let s = System::configured(|s| {
        s.limits.lookups = LookupLimits {
            code_inspects: day(2),
            contact_invite_inspects: day(2),
            pairing_creates: day(2),
            pairing_lookups: day(2),
        };
    });
    let mut alice = s.user("alice", false);
    let mut bob = s.user("bob", false);

    // QR code inspects, per device.
    let code = alice.connection_code().unwrap();
    let token = field(&code, "token");
    for _ in 0..2 {
        bob.post_json("/connections/code/inspect", json!({"token":token}))
            .unwrap();
    }
    fail(
        bob.post_json("/connections/code/inspect", json!({"token":token})),
        "429: rate_limited",
    );

    // Contact invite inspects, also for tokens that don't exist (guessing).
    let guess = "A".repeat(43);
    for _ in 0..2 {
        fail(
            bob.post_json("/contact-invites/inspect", json!({"token":guess})),
            "404",
        );
    }
    fail(
        bob.post_json("/contact-invites/inspect", json!({"token":guess})),
        "429: rate_limited",
    );

    // Pairing: create per client address (no session), lookup per account.
    let keys = crypto(json!({}), "receiving_keypair").unwrap();
    let create = |ip: &str| {
        reqwest::blocking::Client::new()
            .post(format!("{}/pairing", s.base))
            .header("X-Forwarded-For", ip)
            .json(&json!({"receiving_public_key":keys["public_key"]}))
            .send()
            .unwrap()
            .status()
            .as_u16()
    };
    assert_eq!(create("192.0.2.70"), 200);
    assert_eq!(create("192.0.2.70"), 200);
    assert_eq!(create("192.0.2.70"), 429);
    assert_eq!(create("192.0.2.71"), 200);
    for _ in 0..2 {
        fail(
            alice.post_json("/pairing/lookup", json!({"code":"0123456789ab"})),
            "404",
        );
    }
    fail(
        alice.post_json("/pairing/lookup", json!({"code":"0123456789ab"})),
        "429: rate_limited",
    );
}

#[test]
fn a_contact_invite_carries_no_private_name() {
    let s = System::new();
    let mut alice = s.user("alice", false);
    alice.set_private_name("Alice Private").unwrap();
    let mut edit = Edit::default();
    edit.fields.insert("name".into(), json!("Robin"));
    let contact_id = alice.contact_edit(None, edit, None, false).unwrap();
    let invite: Value = alice.create_contact_invite(&contact_id).unwrap();
    // What the link is built from: the token and the fingerprint only.
    let mut keys: Vec<&str> = invite
        .as_object()
        .unwrap()
        .keys()
        .map(String::as_str)
        .collect();
    keys.sort();
    assert_eq!(keys, ["expires_at", "fingerprint", "token"], "{invite}");
    assert!(!invite.to_string().contains("Alice Private"));

    // The invitee still connects, and learns the name only from the sealed introduction.
    let mut robin = s.user("robin", false);
    let peer = robin
        .redeem_contact_invite(&field(&invite, "token"), &field(&invite, "fingerprint"))
        .unwrap();
    assert_eq!(peer["id"], alice.account["id"]);
}
