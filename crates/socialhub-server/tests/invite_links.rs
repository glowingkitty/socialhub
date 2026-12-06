//! Invite links, sealed introductions, silent rejects and request notifications
//! (docs/specs/invite-links.md).
mod common;
use common::*;
use serde_json::{json, Value};
use std::time::{Duration, Instant};

fn guest(s: &System) -> Sdk {
    let mut c = s.client();
    c.prepare_anonymous(PASSWORD).unwrap();
    c.register_anonymous("cli").unwrap();
    c
}
const PHOTO: &str = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";

fn with_name(c: &mut Sdk, name: &str) {
    c.set_private_profile(&json!({"name":name,"photo":{"mime":"image/png","data":PHOTO}}))
        .unwrap();
}
fn incoming(c: &mut Sdk) -> Vec<Value> {
    let me = c.account["id"].clone();
    c.get("/connections/requests").unwrap()["requests"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|r| r["recipient_id"] == me)
        .cloned()
        .collect()
}
/// Mailbox files (development delivery) addressed to `address`, read and removed.
fn mails_to(address: &str, wait: Duration) -> Vec<Value> {
    let start = Instant::now();
    loop {
        let mut found = vec![];
        for dir in [
            "../../.local/development-mailbox",
            ".local/development-mailbox",
        ] {
            let Ok(entries) = std::fs::read_dir(dir) else {
                continue;
            };
            for entry in entries.flatten() {
                let Ok(bytes) = std::fs::read(entry.path()) else {
                    continue;
                };
                let Ok(mail) = serde_json::from_slice::<Value>(&bytes) else {
                    continue;
                };
                if mail["email"] == address && mail["kind"] == "connection_request" {
                    let _ = std::fs::remove_file(entry.path());
                    found.push(mail);
                }
            }
        }
        if !found.is_empty() || start.elapsed() > wait {
            return found;
        }
        std::thread::sleep(Duration::from_millis(100));
    }
}

#[test]
fn a_link_is_reusable_expires_and_reset_invalidates_it() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut owner = s.user("link_owner", false);
    with_name(&mut owner, "Ownername");
    let link = owner.invite_link(false).unwrap();
    let token = field(&link, "token");
    let fingerprint = field(&link, "fingerprint");
    assert_eq!(token.len(), 43);
    assert_eq!(link["name"], "Ownername");
    // The same link on every call (and every device: it comes from the master key).
    assert_eq!(owner.invite_link(false).unwrap()["token"], token.as_str());
    // The server keeps the hash only.
    assert_eq!(s.count("SELECT count(*) FROM invite_links"), 1);
    let stored = s.json("SELECT row_to_json(l) FROM invite_links l");
    assert!(!stored.to_string().contains(&token));

    // Reusable: two people send a request through the same link.
    let mut a = s.user("link_a", false);
    let mut b = s.user("link_b", false);
    with_name(&mut a, "Alicename");
    with_name(&mut b, "Bobname");
    assert_eq!(
        a.invite_link_request(&token, &fingerprint).unwrap()["state"],
        "pending"
    );
    assert_eq!(
        b.invite_link_request(&token, &fingerprint).unwrap()["state"],
        "pending"
    );
    assert_eq!(incoming(&mut owner).len(), 2);

    // Reset: the old link is gone at once, the new one works.
    let fresh = owner.invite_link(true).unwrap();
    assert_ne!(fresh["token"], token.as_str());
    let mut c = s.user("link_c", false);
    fail(
        c.invite_link_request(&token, &fingerprint),
        "invite_link_unavailable",
    );
    assert_eq!(
        c.invite_link_request(&field(&fresh, "token"), &fingerprint)
            .unwrap()["state"],
        "pending"
    );

    // Expiry: after 7 days the link stops; the owner's next look renews it.
    s.sql("UPDATE invite_links SET expires_at = now() - interval '1 minute'");
    let mut d = s.user("link_d", false);
    fail(
        d.invite_link_request(&field(&fresh, "token"), &fingerprint),
        "invite_link_unavailable",
    );
    let renewed = owner.invite_link(false).unwrap();
    assert_ne!(renewed["token"], fresh["token"]);
    assert_eq!(
        d.invite_link_request(&field(&renewed, "token"), &fingerprint)
            .unwrap()["state"],
        "pending"
    );
    // A wrong fingerprint (someone swapped the identity) is refused before anything is sent.
    let mut e = s.user("link_e", false);
    fail(
        e.invite_link_request(&field(&renewed, "token"), &"0".repeat(64)),
        "verification_failed",
    );
}

#[test]
fn only_accounts_can_request_and_the_intro_is_ciphertext() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut owner = s.user("intro_owner", false);
    let link = owner.invite_link(false).unwrap();
    let (token, fingerprint) = (field(&link, "token"), field(&link, "fingerprint"));

    // A guest (or a signed-out visitor, who has no identity at all) must sign up first.
    let mut visitor = guest(&s);
    visitor
        .set_private_profile(&json!({"name":"Guestname"}))
        .unwrap();
    fail(
        visitor.invite_link_request(&token, &fingerprint),
        "signup_required",
    );
    fail(
        visitor.post_json("/invite-links/inspect", json!({"token":token})),
        "signup_required",
    );
    let status = s.request(
        "POST",
        "/invite-links/inspect",
        None,
        json!({"token":token}),
    );
    assert_eq!(status.status().as_u16(), 401);
    assert_eq!(incoming(&mut owner).len(), 0);

    // An account's request carries its private name and photo, sealed to the owner.
    let mut requester = s.user("intro_requester", false);
    with_name(&mut requester, "Secretrequester");
    let sent = requester.invite_link_request(&token, &fingerprint).unwrap();
    let rows = incoming(&mut owner);
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0]["via"], "link");
    let stored = s.json("SELECT row_to_json(r) FROM connection_requests r");
    assert!(!stored.to_string().contains("Secretrequester"));
    assert!(!stored.to_string().contains(PHOTO));
    let intro = owner.open_intro(&rows[0]).unwrap();
    assert_eq!(intro["name"], "Secretrequester");
    assert_eq!(intro["photo"]["data"], PHOTO);
    // The requester never gets the intro back, and nobody else can open it.
    let theirs = requester.get("/connections/requests").unwrap();
    assert!(theirs["requests"][0]["intro"].is_null());
    assert!(requester.open_intro(&rows[0]).is_err());
    assert_eq!(sent["id"], rows[0]["id"]);

    // Own link: refused.
    fail(
        owner.invite_link_request(&token, &fingerprint),
        "own_invite_link",
    );
}

#[test]
fn accepting_a_link_request_connects_like_a_qr_scan() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    // Free accounts: a link request needs no paid plan (like meeting in person).
    let mut owner = s.user("accept_owner", false);
    let mut requester = s.user("accept_requester", false);
    with_name(&mut owner, "Ownerprivate");
    with_name(&mut requester, "Requesterprivate");
    let link = owner.invite_link(false).unwrap();
    let r = requester
        .invite_link_request(&field(&link, "token"), &field(&link, "fingerprint"))
        .unwrap();
    owner.accept_connection(&id(&r)).unwrap();
    requester.share_audiences().unwrap();
    assert_eq!(
        s.count("SELECT count(*) FROM connections WHERE active"),
        2,
        "both directions"
    );
    // The met audience key reached the requester (they read a met-only post), and private
    // names travel in peer cards.
    let post = id(&owner.post("Met-only hello", "met", None).unwrap());
    assert!(post_body(&mut requester, &post)
        .to_string()
        .contains("Met-only hello"));
    owner.sync_peer_cards().unwrap();
    requester.sync_peer_cards().unwrap();
    let owner_id = id(&owner.account);
    assert_eq!(requester.peer_private_names()[&owner_id], "Ownerprivate");
}

#[test]
fn a_silent_reject_looks_pending_to_the_requester_and_can_be_undone() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut owner = s.user("reject_owner", false);
    let mut requester = s.user("reject_requester", false);
    let link = owner.invite_link(false).unwrap();
    let (token, fingerprint) = (field(&link, "token"), field(&link, "fingerprint"));
    let r = requester.invite_link_request(&token, &fingerprint).unwrap();
    let request_id = id(&r);
    owner.reject_connection(&request_id).unwrap();
    assert_eq!(incoming(&mut owner)[0]["state"], "rejected");
    // The requester still sees "pending", in the list and in their data export.
    let theirs = requester.get("/connections/requests").unwrap();
    assert_eq!(theirs["requests"][0]["state"], "pending");
    // Sending again resolves to the same request; nothing new reaches the owner.
    let again = requester.invite_link_request(&token, &fingerprint).unwrap();
    assert_eq!(again["id"], request_id.as_str());
    assert_eq!(again["state"], "pending");
    assert_eq!(s.count("SELECT count(*) FROM connection_requests"), 1);
    // The owner can still look the requester up (Settings lists who they rejected), and the
    // requester still sees the owner, as with any pending request.
    let requester_id = id(&requester.account);
    owner.person(&requester_id).unwrap();
    requester.person(&id(&owner.account)).unwrap();
    // A rejected request cannot be accepted until it is restored.
    fail(owner.accept_connection(&request_id), "not_pending");
    assert_eq!(s.count("SELECT count(*) FROM connections"), 0);
    owner.restore_connection(&request_id).unwrap();
    assert_eq!(incoming(&mut owner)[0]["state"], "pending");
    owner.accept_connection(&request_id).unwrap();
    // Only the recipient can reject or restore.
    let mut other = s.user("reject_other", false);
    fail(other.reject_connection(&request_id), "unavailable");
}

#[test]
fn qr_scans_carry_the_intro_too() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut owner = s.user("qr_owner", false);
    let mut scanner = guest(&s);
    scanner
        .set_private_profile(&json!({"name":"Scannername"}))
        .unwrap();
    let code = owner.connection_code().unwrap();
    scanner
        .scan_connection_code(code["token"].as_str().unwrap())
        .unwrap();
    let rows = incoming(&mut owner);
    assert_eq!(rows[0]["via"], "qr");
    assert_eq!(owner.open_intro(&rows[0]).unwrap()["name"], "Scannername");
}

#[test]
fn request_email_only_without_a_native_app_and_when_switched_on() {
    // An APNs key is configured (pushes go nowhere here): only then does a registered Apple app
    // replace the email (docs/specs/push-notifications.md).
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        let group =
            openssl::ec::EcGroup::from_curve_name(openssl::nid::Nid::X9_62_PRIME256V1).unwrap();
        let key = openssl::pkey::PKey::from_ec_key(openssl::ec::EcKey::generate(&group).unwrap())
            .unwrap();
        settings.apns_key =
            Some(String::from_utf8(key.private_key_to_pem_pkcs8().unwrap()).unwrap());
        settings.apns_key_id = Some("KEY1234567".into());
        settings.apns_team_id = Some("TEAM123456".into());
        settings.apns_url = Some("http://127.0.0.1:9".into());
    });
    let mut requester = s.user("mail_requester", false);
    with_name(&mut requester, "Mailrequester");
    let mut ask = |owner: &mut Sdk| {
        let link = owner.invite_link(false).unwrap();
        requester
            .invite_link_request(&field(&link, "token"), &field(&link, "fingerprint"))
            .unwrap();
    };

    // Email switched off: no email.
    let mut off = s.user("mail_off", false);
    put(
        &mut off,
        "/settings/email",
        json!({"connection_requests":false}),
    )
    .unwrap();
    ask(&mut off);
    assert!(mails_to(&email(&s, "mail_off"), Duration::from_millis(1500)).is_empty());

    // An Apple app is registered (pushes reach it): no email either.
    let mut native = s.user("mail_native", false);
    put(
        &mut native,
        "/push/apns-alert",
        json!({"token":"ab".repeat(32),"platform":"ios","environment":"sandbox"}),
    )
    .unwrap();
    assert_eq!(
        native.get("/settings/email").unwrap(),
        json!({"connection_requests":true,"message_requests":true,"native_app":true})
    );
    ask(&mut native);
    assert!(mails_to(&email(&s, "mail_native"), Duration::from_millis(1500)).is_empty());

    // Default (on, no Apple app): one neutral email, no name in subject or body.
    let mut plain = s.user("mail_plain", false);
    assert_eq!(
        plain.get("/settings/email").unwrap(),
        json!({"connection_requests":true,"message_requests":true,"native_app":false})
    );
    ask(&mut plain);
    let mails = mails_to(&email(&s, "mail_plain"), Duration::from_secs(5));
    assert_eq!(mails.len(), 1);
    assert_eq!(mails[0]["subject"], "You have a new connection request");
    let text = mails[0].to_string();
    assert!(!text.contains("Mailrequester") && !text.contains("mail_requester"));
}
