//! Sealed introductions, silent rejects and request notifications
//! (docs/specs/invite-links.md). The personal invite link became the profile link
//! (tests/profile_links.rs); requests here come from QR scans.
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
fn a_silent_reject_looks_pending_to_the_requester_and_can_be_undone() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut owner = s.user("reject_owner", false);
    let mut requester = s.user("reject_requester", false);
    let code = owner.connection_code().unwrap();
    let token = field(&code, "token");
    let r = requester.scan_connection_code(&token).unwrap();
    let request_id = id(&r);
    owner.reject_connection(&request_id).unwrap();
    assert_eq!(incoming(&mut owner)[0]["state"], "rejected");
    // The requester still sees "pending", in the list and in their data export.
    let theirs = requester.get("/connections/requests").unwrap();
    assert_eq!(theirs["requests"][0]["state"], "pending");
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
        let code = owner.connection_code().unwrap();
        requester
            .scan_connection_code(code["token"].as_str().unwrap())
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
        json!({"connection_requests":true,"message_requests":true,"plan_reminders":true,"native_app":true})
    );
    ask(&mut native);
    assert!(mails_to(&email(&s, "mail_native"), Duration::from_millis(1500)).is_empty());

    // Default (on, no Apple app): one neutral email, no name in subject or body.
    let mut plain = s.user("mail_plain", false);
    assert_eq!(
        plain.get("/settings/email").unwrap(),
        json!({"connection_requests":true,"message_requests":true,"plan_reminders":true,"native_app":false})
    );
    ask(&mut plain);
    let mails = mails_to(&email(&s, "mail_plain"), Duration::from_secs(5));
    assert_eq!(mails.len(), 1);
    assert_eq!(mails[0]["subject"], "You have a new connection request");
    let text = mails[0].to_string();
    assert!(!text.contains("Mailrequester") && !text.contains("mail_requester"));

    // Its unsubscribe link needs no login and names no account (docs/specs/emails.md).
    let header = mails[0]["List-Unsubscribe"].as_str().unwrap();
    let link = header.trim_matches(['<', '>']).to_owned();
    assert_eq!(
        mails[0]["List-Unsubscribe-Post"],
        "List-Unsubscribe=One-Click"
    );
    assert!(mails[0]["html"].as_str().unwrap().contains(&link));
    assert!(mails[0]["body"].as_str().unwrap().contains(&link));
    let account = plain.account["id"].as_str().unwrap().to_owned();
    assert!(!link.contains(&account) && !link.contains('@') && !link.contains("mail_plain"));
    let http = reqwest::blocking::Client::new();
    let mut setting = |name: &str| plain.get("/settings/email").unwrap()[name].clone();

    // A mail scanner that opens every link changes nothing.
    let page = http.get(&link).send().unwrap();
    assert_eq!(page.status(), 200);
    let page = page.text().unwrap();
    assert!(page.contains("Stop these emails?") && page.contains("method=\"post\""));
    assert_eq!(setting("connection_requests"), true);

    // The mail app's own button: one POST, at once, and only this kind.
    let one_click = |body: &'static str| {
        http.post(&link)
            .header("content-type", "application/x-www-form-urlencoded")
            .body(body)
            .send()
            .unwrap()
    };
    assert_eq!(one_click("List-Unsubscribe=One-Click").status(), 200);
    assert_eq!(setting("connection_requests"), false);
    assert_eq!(setting("plan_reminders"), true);
    assert_eq!(one_click("on=1").status(), 200);
    assert_eq!(setting("connection_requests"), true);

    // The page with all email settings, with the same signed link.
    let token = link.rsplit('/').next().unwrap();
    let all = format!("{}/email/settings/{token}", s.base);
    assert_eq!(http.get(&all).send().unwrap().status(), 200);
    http.post(&all)
        .body("plan-reminders=off")
        .send()
        .unwrap()
        .error_for_status()
        .unwrap();
    assert_eq!(setting("plan_reminders"), false);
    assert_eq!(setting("connection_requests"), true);

    // Any other token opens nothing.
    let other = format!(
        "{}/email/unsubscribe/connection-requests/{}",
        s.base,
        "A".repeat(43)
    );
    assert_eq!(http.post(&other).send().unwrap().status(), 404);
    assert_eq!(setting("connection_requests"), true);
}
