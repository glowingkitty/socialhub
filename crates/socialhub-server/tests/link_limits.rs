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

#[test]
fn contact_invites_only_connect_after_redemption_and_are_revocable_and_single_use() {
    let s = System::configured(|settings| settings.moderation.provider = "mock".into());
    let mut inviter = s.user("inviter", false);
    let mut invitee = s.user("invitee", false);
    let mut forwarded = s.user("forwarded", false);
    inviter.set_public_profile(json!({"name":"Marco"})).unwrap();
    inviter.set_private_name("Marco Private").unwrap();

    let mut edit = Edit::default();
    edit.fields.insert("name".into(), json!("Imported Robin"));
    edit.fields.insert("phone".into(), json!("+12025550129"));
    let contact = inviter.contact_edit(None, edit, None, false).unwrap();
    let first = inviter.create_contact_invite(&contact).unwrap();
    assert_eq!(inviter.create_contact_invite(&contact).unwrap(), first);
    let separate = inviter
        .contact_import_form(None, &json!({"name":"Other contact"}), None)
        .unwrap();
    let separate_invite = inviter.create_contact_invite(&separate).unwrap();
    let token = field(&first, "token");
    let fingerprint = field(&first, "fingerprint");
    let expires = chrono::DateTime::parse_from_rfc3339(&field(&first, "expires_at"))
        .unwrap()
        .with_timezone(&chrono::Utc);
    assert!((29..=30).contains(&(expires - chrono::Utc::now()).num_days()));
    assert!(!inviter
        .encrypted_record()
        .unwrap()
        .to_string()
        .contains(&token));
    assert!(inviter
        .records("contact_invite")
        .unwrap()
        .as_array()
        .unwrap()
        .is_empty());
    assert_eq!(
        invitee
            .inspect_contact_invite(&token, &fingerprint)
            .unwrap(),
        json!({"name":"Marco","photo":null})
    );
    forwarded.revoke_contact_invite(&token).unwrap();
    forwarded
        .inspect_contact_invite(&token, &fingerprint)
        .unwrap();
    assert_eq!(s.count("SELECT count(*) FROM connections"), 0);
    assert_eq!(
        inviter.get("/connections/acceptance-notices").unwrap()["requests"],
        json!([])
    );

    inviter
        .revoke_contact_invites_for_contact(&contact)
        .unwrap();
    forwarded
        .inspect_contact_invite(&field(&separate_invite, "token"), &fingerprint)
        .unwrap();
    fail(
        invitee.inspect_contact_invite(&token, &fingerprint),
        "invite_link_unavailable",
    );
    let invite = inviter.create_contact_invite(&contact).unwrap();
    let token = field(&invite, "token");
    assert_ne!(token, field(&first, "token"));
    forwarded
        .inspect_contact_invite(&token, &fingerprint)
        .unwrap();
    invitee.redeem_contact_invite(&token, &fingerprint).unwrap();
    assert_eq!(s.count("SELECT count(*) FROM connections"), 2);
    assert_eq!(
        inviter.get("/connections/acceptance-notices").unwrap()["requests"][0]["sender_id"],
        invitee.account["id"]
    );
    fail(
        forwarded.redeem_contact_invite(&token, &fingerprint),
        "invite_link_unavailable",
    );
    fail(
        inviter.revoke_contact_invite(&token),
        "invite_already_claimed",
    );
    assert!(inviter.sync_contact_invites().unwrap());
    assert!(!inviter.sync_contact_invites().unwrap());

    let saved = inviter.contact_show(&contact).unwrap();
    let expected = format!("acct:{}", field(&invitee.account, "id"));
    assert!(saved["accounts"]
        .as_array()
        .unwrap()
        .iter()
        .any(|entry| { entry["kind"] == "socialhub-profile" && entry["raw"] == expected }));
    assert_eq!(saved["name"], "Imported Robin");

    let expired = inviter.create_contact_invite(&contact).unwrap();
    s.sql(
        "UPDATE contact_invites SET expires_at = now() - interval '1 day' WHERE request_id IS NULL",
    );
    fail(
        forwarded.redeem_contact_invite(&field(&expired, "token"), &fingerprint),
        "invite_link_unavailable",
    );
}
