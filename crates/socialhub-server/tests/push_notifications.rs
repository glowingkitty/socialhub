//! Push notifications (docs/specs/push-notifications.md) against the real server and local
//! stand-ins for APNs and a browser push service: a group join request pushes every admin
//! (Apple and web) without naming anyone; "Send test notification" reports each device, drops
//! tokens APNs calls invalid and alerts the admin when a token keeps failing; without an APNs
//! key nothing pretends to work (the test says so, request emails still go out).
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_server::webpush;
use std::{
    collections::BTreeMap,
    io::{BufRead, BufReader, Read, Write},
    net::TcpListener,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

const ADMIN2: &str = "push-admin-test@example.test";
const ADMIN3: &str = "push-admin-unset@example.test";

/// One received request: path, headers, body.
type Hit = (String, Vec<(String, String)>, Vec<u8>);

/// A local HTTP/1.1 stand-in that records every request. APNs answers by token: `dead…` is
/// `400 BadDeviceToken`, `ee…` is `500 InternalServerError`, anything else `200`; web push
/// paths answer `201`.
struct Stub {
    base: String,
    hits: Arc<Mutex<Vec<Hit>>>,
}
impl Stub {
    fn start() -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port());
        let hits = Arc::new(Mutex::new(vec![]));
        let sink = hits.clone();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { continue };
                let mut reader = BufReader::new(stream.try_clone().unwrap());
                let mut line = String::new();
                if reader.read_line(&mut line).is_err() {
                    continue;
                }
                let path = line.split_whitespace().nth(1).unwrap_or("").to_owned();
                let mut headers = vec![];
                loop {
                    let mut header = String::new();
                    reader.read_line(&mut header).unwrap();
                    let header = header.trim_end();
                    if header.is_empty() {
                        break;
                    }
                    let (name, value) = header.split_once(':').unwrap();
                    headers.push((name.trim().to_lowercase(), value.trim().to_owned()));
                }
                let length: usize = headers
                    .iter()
                    .find(|(n, _)| n == "content-length")
                    .map(|(_, v)| v.parse().unwrap())
                    .unwrap_or(0);
                let mut body = vec![0; length];
                reader.read_exact(&mut body).unwrap();
                let token = path.strip_prefix("/3/device/").unwrap_or("");
                let (status, reply) = if token.starts_with("dead") {
                    ("400 Bad Request", r#"{"reason":"BadDeviceToken"}"#)
                } else if token.starts_with("ee") {
                    (
                        "500 Internal Server Error",
                        r#"{"reason":"InternalServerError"}"#,
                    )
                } else if path.starts_with("/push/") {
                    ("201 Created", "")
                } else {
                    ("200 OK", "")
                };
                sink.lock().unwrap().push((path, headers, body));
                let _ = stream.write_all(
                    format!(
                        "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{reply}",
                        reply.len()
                    )
                    .as_bytes(),
                );
            }
        });
        Self { base, hits }
    }
    /// Waits until `n` requests matched `filter` (or the time is up) and returns them.
    fn wait(&self, n: usize, filter: impl Fn(&Hit) -> bool) -> Vec<Hit> {
        let start = Instant::now();
        loop {
            let found: Vec<Hit> = self
                .hits
                .lock()
                .unwrap()
                .iter()
                .filter(|h| filter(h))
                .cloned()
                .collect();
            if found.len() >= n || start.elapsed() > Duration::from_secs(5) {
                return found;
            }
            std::thread::sleep(Duration::from_millis(50));
        }
    }
    fn clear(&self) {
        self.hits.lock().unwrap().clear();
    }
}
fn header(hit: &Hit, name: &str) -> Option<String> {
    hit.1
        .iter()
        .find(|(k, _)| k == name)
        .map(|(_, v)| v.clone())
}

fn apns_key() -> String {
    let group = openssl::ec::EcGroup::from_curve_name(openssl::nid::Nid::X9_62_PRIME256V1).unwrap();
    let key = openssl::ec::EcKey::generate(&group).unwrap();
    String::from_utf8(
        openssl::pkey::PKey::from_ec_key(key)
            .unwrap()
            .private_key_to_pem_pkcs8()
            .unwrap(),
    )
    .unwrap()
}
fn system(stub: Option<&Stub>, admin: &'static str) -> System {
    let base = stub.map(|s| s.base.clone());
    System::configured(move |s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some(admin.into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.anonymous_pow_bits = 0;
        if let Some(base) = base {
            // Base64 on one line, as the staging deploy passes it.
            s.apns_key = Some(base64::Engine::encode(
                &base64::engine::general_purpose::STANDARD,
                apns_key(),
            ));
            s.apns_key_id = Some("KEY1234567".into());
            s.apns_team_id = Some("TEAM123456".into());
            s.apns_url = Some(base);
        }
    })
}
fn register(c: &mut Sdk, token: &str) {
    put(
        c,
        "/push/apns-alert",
        json!({"token": token, "platform": "ios", "environment": "production"}),
    )
    .unwrap();
}
/// A browser subscription on the stub: its path and decryption keys.
struct Browser {
    path: String,
    key: openssl::ec::EcKey<openssl::pkey::Private>,
    auth: Vec<u8>,
    endpoint: String,
}
fn subscribe(c: &mut Sdk, stub: &Stub, name: &str) -> Browser {
    let (key, p256dh, auth, auth_b64) = webpush::browser_keys().unwrap();
    let path = format!("/push/{name}");
    let endpoint = format!("{}{path}", stub.base);
    put(
        c,
        &format!("/push/subscriptions/{}", socialhub_client_core::uid()),
        json!({"endpoint": endpoint, "p256dh": p256dh, "auth": auth_b64}),
    )
    .unwrap();
    Browser {
        path,
        key,
        auth,
        endpoint,
    }
}
fn push_test(c: &mut Sdk, body: Value) -> Value {
    c.call("POST", "/push/test", Some(body), BTreeMap::new())
        .unwrap()
}
fn admin_alerts(admin: &str, wait: Duration) -> Vec<Value> {
    let start = Instant::now();
    loop {
        let mut found = vec![];
        for dir in [
            "../../.local/development-mailbox",
            ".local/development-mailbox",
        ] {
            for entry in std::fs::read_dir(dir).into_iter().flatten().flatten() {
                let Ok(mail) = serde_json::from_slice::<Value>(
                    &std::fs::read(entry.path()).unwrap_or_default(),
                ) else {
                    continue;
                };
                if mail["kind"] == "push_alert" && mail["email"] == admin {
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
fn a_group_join_request_pushes_every_admin_and_names_no_one() {
    let stub = Stub::start();
    let s = system(Some(&stub), "push-admin-join@example.test");
    let mut alice = s.user("pushalice", false);
    alice.publish_device().unwrap();
    let mut bob = s.user("pushbob", false);
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let chat = alice
        .create_group("Secret Climbing Crew", &[id(&bob.account)], None)
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    let alice_token = "aa".repeat(32);
    register(&mut alice, &alice_token);
    let browser = subscribe(&mut alice, &stub, "alice-browser");
    // Bob is a member, not an admin: no push for him.
    register(&mut bob, &"bb".repeat(32));
    let l = alice
        .group_link_create(&chat, false, None, None, None, None)
        .unwrap();
    let (token, key) = (field(&l, "token"), field(&l, "key"));
    stub.clear();

    let mut anna = s.client();
    anna.prepare_anonymous(PASSWORD).unwrap();
    anna.register_anonymous("web").unwrap();
    anna.set_private_name("Anna Joiner").unwrap();
    anna.publish_device().unwrap();
    let joined = anna.group_link_join(&token, &key).unwrap();
    assert_eq!(joined["state"], "pending");

    let apns = stub.wait(1, |h| h.0.starts_with("/3/device/"));
    assert_eq!(apns.len(), 1, "one push, to the admin only: {apns:?}");
    let hit = &apns[0];
    assert_eq!(hit.0, format!("/3/device/{alice_token}"));
    assert_eq!(
        header(hit, "apns-topic").as_deref(),
        Some("dev.socialhub.app")
    );
    assert_eq!(header(hit, "apns-push-type").as_deref(), Some("alert"));
    assert!(header(hit, "authorization").unwrap().starts_with("bearer "));
    let payload: Value = serde_json::from_slice(&hit.2).unwrap();
    assert_eq!(
        payload,
        json!({"aps":{"alert":{"body":"Someone asked to join your group"},"sound":"default"},"kind":"group_join_request","chat":chat})
    );
    let web = stub.wait(1, |h| h.0 == browser.path);
    assert_eq!(web.len(), 1);
    let plain = webpush::decrypt(&browser.key, &browser.auth, &web[0].2).unwrap();
    let body: Value = serde_json::from_slice(&plain).unwrap();
    assert_eq!(body, json!({"v":1,"group_join_request":true,"chat":chat}));
    for text in [payload.to_string(), body.to_string()] {
        for word in ["Anna", "Climbing", "pushalice"] {
            assert!(!text.contains(word), "push names {word}: {text}");
        }
    }
    // Asking again through the same link is the same request: no second push.
    stub.clear();
    anna.group_link_join(&token, &key).unwrap();
    std::thread::sleep(Duration::from_millis(800));
    assert!(stub.wait(0, |h| h.0.starts_with("/3/device/")).is_empty());
    let _ = &mut bob;
}

#[test]
fn test_notification_reports_each_device_drops_dead_tokens_and_alerts_on_repeated_failures() {
    let stub = Stub::start();
    let s = system(Some(&stub), ADMIN2);
    let mut alice = s.user("pushtester", false);
    let good = "ab".repeat(32);
    let dead = format!("dead{}", "0".repeat(60));
    let failing = "ee".repeat(32);
    register(&mut alice, &failing);
    register(&mut alice, &dead);
    register(&mut alice, &good);
    let browser = subscribe(&mut alice, &stub, "tester-browser");
    admin_alerts(ADMIN2, Duration::from_millis(0));

    let r = push_test(&mut alice, json!({"apns_token": good}));
    assert_eq!(r["apns_configured"], true);
    let devices = r["devices"].as_array().unwrap();
    assert_eq!(devices.len(), 4, "{r}");
    let by = |pred: &dyn Fn(&Value) -> bool| devices.iter().find(|d| pred(d)).unwrap().clone();
    let mine = by(&|d| d["this_device"] == true);
    assert_eq!(mine["channel"], "apns");
    assert_eq!(mine["ok"], true);
    assert_eq!(mine["status"], 200);
    assert!(mine["last_success_at"].is_string());
    let gone = by(&|d| d["removed"] == true);
    assert_eq!(gone["reason"], "BadDeviceToken");
    let broken = by(&|d| d["status"] == 500);
    assert_eq!(broken["ok"], false);
    assert_eq!(broken["failures"], 1);
    assert_eq!(broken["reason"], "InternalServerError");
    let web = by(&|d| d["channel"] == "web");
    assert_eq!(web["ok"], true);
    let pushed = stub.wait(1, |h| h.0 == browser.path);
    let plain = webpush::decrypt(&browser.key, &browser.auth, &pushed[0].2).unwrap();
    assert_eq!(
        serde_json::from_slice::<Value>(&plain).unwrap(),
        json!({"v":1,"test":true})
    );
    let test_push = stub.wait(1, |h| h.0 == format!("/3/device/{good}"));
    assert_eq!(
        serde_json::from_slice::<Value>(&test_push[0].2).unwrap()["kind"],
        "test"
    );
    // The dead token is gone; the next test reaches three devices.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM alert_tokens WHERE token='{dead}'"
        )),
        0
    );
    assert!(admin_alerts(ADMIN2, Duration::from_millis(300)).is_empty());
    // The failing token fails twice more: the admin hears about it once.
    push_test(&mut alice, json!({"endpoint": browser.endpoint}));
    let third = push_test(&mut alice, json!({}));
    assert_eq!(third["devices"].as_array().unwrap().len(), 3);
    assert_eq!(
        third["devices"]
            .as_array()
            .unwrap()
            .iter()
            .find(|d| d["status"] == 500)
            .unwrap()["failures"],
        3
    );
    let alerts = admin_alerts(ADMIN2, Duration::from_secs(3));
    assert_eq!(alerts.len(), 1, "{alerts:?}");
    assert!(alerts[0]["subject"]
        .as_str()
        .unwrap()
        .contains("push keeps failing"));
    // A delivery resets the count.
    s.sql(&format!(
        "UPDATE alert_tokens SET token='ac{}' WHERE token='{failing}'",
        "0".repeat(62)
    ));
    let fixed = push_test(&mut alice, json!({}));
    assert!(fixed["devices"]
        .as_array()
        .unwrap()
        .iter()
        .all(|d| d["ok"] == true && d["failures"] == 0));
}

#[test]
fn without_an_apns_key_the_test_says_so_and_request_emails_still_go_out() {
    let s = system(None, ADMIN3);
    let mut alice = s.user("pushunset", false);
    register(&mut alice, &"cd".repeat(32));
    let r = push_test(&mut alice, json!({"apns_token": "cd".repeat(32)}));
    assert_eq!(r["apns_configured"], false);
    assert_eq!(
        r["devices"],
        json!([{"channel":"apns","platform":"ios","environment":"production","this_device":true,
                "ok":false,"status":null,"reason":"server_not_configured","removed":false,
                "failures":0,"last_success_at":null}])
    );
    // A registered Apple app does not stop request emails while pushes can't reach it.
    assert_eq!(alice.get("/settings/email").unwrap()["native_app"], false);
    let alerts = admin_alerts(ADMIN3, Duration::from_secs(3));
    assert!(
        alerts
            .iter()
            .any(|m| m["subject"].as_str().unwrap().contains("not configured")),
        "{alerts:?}"
    );
}
use socialhub_client_core::notifications::open_preview;

/// A device's notification key pair, registered for that client's device.
fn notification_key(c: &mut Sdk) -> String {
    let (private, public) = socialhub_crypto::notify::keypair();
    c.notification_key_register(&public).unwrap();
    private.to_string()
}
/// An APNs alert token for this client's device.
fn register_device(c: &mut Sdk, token: &str, platform: &str) {
    let device = c.device_id.clone();
    put(
        c,
        "/push/apns-alert",
        json!({"token": token, "platform": platform, "environment": "production", "device_id": device}),
    )
    .unwrap();
}
fn register_voip(c: &mut Sdk, token: &str, platform: &str) {
    let device = c.device_id.clone();
    put(
        c,
        "/devices/voip-token",
        json!({"token": token, "platform": platform, "environment": "production", "device_id": device}),
    )
    .unwrap();
}
/// A browser subscription of this client's device.
fn subscribe_device(c: &mut Sdk, stub: &Stub, name: &str) -> Browser {
    let (key, p256dh, auth, auth_b64) = webpush::browser_keys().unwrap();
    let path = format!("/push/{name}");
    let endpoint = format!("{}{path}", stub.base);
    let device = c.device_id.clone();
    put(
        c,
        &format!("/push/subscriptions/{}", socialhub_client_core::uid()),
        json!({"endpoint": endpoint, "p256dh": p256dh, "auth": auth_b64, "device_id": device}),
    )
    .unwrap();
    Browser {
        path,
        key,
        auth,
        endpoint,
    }
}
fn apns_to(stub: &Stub, token: &str, n: usize) -> Vec<Hit> {
    let path = format!("/3/device/{token}");
    stub.wait(n, |h| h.0 == path)
}
fn body(hit: &Hit) -> Value {
    serde_json::from_slice(&hit.2).unwrap()
}
fn web_body(browser: &Browser, hit: &Hit) -> Value {
    serde_json::from_slice(&webpush::decrypt(&browser.key, &browser.auth, &hit.2).unwrap()).unwrap()
}
/// Nothing reached `path` within a short wait (pushes go out in the background).
fn quiet_path(stub: &Stub, path: &str) {
    std::thread::sleep(Duration::from_millis(900));
    let hits = stub.wait(0, |h| h.0 == path);
    assert!(hits.is_empty(), "unexpected push to {path}: {hits:?}");
}
fn quiet(stub: &Stub, token: &str) {
    quiet_path(stub, &format!("/3/device/{token}"));
}
fn content_system(stub: &Stub, admin: &'static str, window: i64) -> System {
    let base = stub.base.clone();
    System::configured(move |s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some(admin.into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.anonymous_pow_bits = 0;
        s.limits.like_push_window_seconds = window;
        s.apns_key = Some(base64::Engine::encode(
            &base64::engine::general_purpose::STANDARD,
            apns_key(),
        ));
        s.apns_key_id = Some("KEY1234567".into());
        s.apns_team_id = Some("TEAM123456".into());
        s.apns_url = Some(base);
    })
}

#[test]
fn messages_push_each_device_its_own_sealed_preview_and_respect_mutes_switches_and_blocks() {
    let stub = Stub::start();
    let s = content_system(&stub, "push-admin-msg@example.test", 600);
    let mut anna = s.user("pnanna", false);
    anna.set_private_name("Anna").unwrap();
    let mut bob = s.user("pnbob", false);
    let mut carol = s.user("pncarol", false);
    connect(&mut anna, &mut bob);
    connect(&mut anna, &mut carol);
    bob.publish_device().unwrap();
    carol.publish_device().unwrap();
    let chat = anna.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();

    let phone_key = notification_key(&mut bob);
    let bob_phone = "b1".repeat(32);
    register_device(&mut bob, &bob_phone, "ios");
    let mut bob_web = s.client();
    sign_in(&mut bob_web, &email(&s, "pnbob"), PASSWORD).unwrap();
    let web_key = notification_key(&mut bob_web);
    let browser = subscribe_device(&mut bob_web, &stub, "bob-browser");
    notification_key(&mut anna);
    let anna_phone = "a1".repeat(32);
    register_device(&mut anna, &anna_phone, "ios");
    let anna_device = anna.device_id.clone();
    let keys = anna
        .call(
            "GET",
            "/push/recipient-keys",
            None,
            BTreeMap::from([
                ("chat".to_owned(), chat.clone()),
                ("device".to_owned(), anna_device.clone()),
            ]),
        )
        .unwrap();
    let devices: Vec<String> = keys["devices"]
        .as_array()
        .unwrap()
        .iter()
        .map(|d| d["device_id"].as_str().unwrap().to_owned())
        .collect();
    assert!(devices.contains(&bob.device_id) && devices.contains(&bob_web.device_id));
    assert!(!devices.contains(&anna_device));
    stub.clear();

    let sent = anna.send_chat(&chat, "See you at 7?").unwrap();
    let hit = apns_to(&stub, &bob_phone, 1);
    assert_eq!(hit.len(), 1, "one alert to Bob's phone");
    let p = body(&hit[0]);
    assert_eq!(p["kind"], "message");
    assert_eq!(p["person"], json!(id(&anna.account)));
    assert_eq!(p["message_id"], sent["id"]);
    assert_eq!(p.as_object().unwrap().len(), 7);
    assert_eq!(p["chat"], json!(chat));
    assert_eq!(p["group"], false);
    assert_eq!(p["aps"]["mutable-content"], 1);
    assert_eq!(p["aps"]["category"], "socialhub-message");
    assert_eq!(p["aps"]["thread-id"], json!(chat));
    assert_eq!(p["aps"]["alert"]["title"], "New message");
    assert_eq!(
        header(&hit[0], "apns-collapse-id"),
        sent["id"].as_str().map(str::to_owned)
    );
    let preview = open_preview(&phone_key, p["sealed"].as_str().unwrap()).unwrap();
    assert_eq!(
        preview,
        json!({"v":1,"from":"Anna","group":null,"text":"See you at 7?","post":null})
    );
    assert!(open_preview(&web_key, p["sealed"].as_str().unwrap()).is_err());
    let web = stub.wait(1, |h| h.0 == browser.path);
    assert_eq!(web.len(), 1);
    let w = web_body(&browser, &web[0]);
    assert_eq!(w["message"]["chat"], json!(chat));
    assert_eq!(w["message"]["group"], false);
    let preview = open_preview(&web_key, w["message"]["sealed"].as_str().unwrap()).unwrap();
    assert_eq!(preview["text"], "See you at 7?");
    for text in [p.to_string(), w.to_string()] {
        assert!(
            !text.contains("See you") && !text.contains("\"Anna"),
            "{text}"
        );
    }
    assert_eq!(
        s.count("SELECT count(*) FROM chat_messages WHERE packet::text LIKE '%previews%'"),
        0
    );
    quiet(&stub, &anna_phone);

    let group = anna
        .create_group(
            "Climbing crew",
            &[id(&bob.account), id(&carol.account)],
            None,
        )
        .unwrap();
    bob.sync_chat(&group).unwrap();
    carol.sync_chat(&group).unwrap();
    stub.clear();
    let sent = anna.send_chat(&group, "Rope is in my car").unwrap();
    let hit = apns_to(&stub, &bob_phone, 1);
    assert_eq!(hit.len(), 1);
    let p = body(&hit[0]);
    assert_eq!(p["group"], true);
    assert_eq!(p["aps"]["alert"]["title"], "New message in a group");
    assert_eq!(p["message_id"], sent["id"]);
    assert_eq!(p["aps"]["thread-id"], json!(group));
    let preview = open_preview(&phone_key, p["sealed"].as_str().unwrap()).unwrap();
    assert_eq!(preview["group"], "Climbing crew");
    assert_eq!(preview["from"], "Anna");
    assert_eq!(preview["text"], "Rope is in my car");
    quiet(&stub, &anna_phone);

    let muted = put(
        &mut bob_web,
        &format!("/chats/{chat}/mute"),
        json!({"until":"always"}),
    )
    .unwrap();
    assert_eq!(muted["muted_until"], "always");
    let row = bob.chat_list().unwrap()["chats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["id"] == json!(chat))
        .unwrap()
        .clone();
    assert_eq!(row["muted_until"], "always");
    stub.clear();
    anna.send_chat(&chat, "muted?").unwrap();
    quiet(&stub, &bob_phone);
    quiet_path(&stub, &browser.path);
    let soon = (chrono::Utc::now() + chrono::Duration::hours(1)).to_rfc3339();
    let until = bob.chat_mute(&chat, &json!(soon)).unwrap();
    assert!(until["muted_until"].is_string() && until["muted_until"] != "always");
    let past = (chrono::Utc::now() - chrono::Duration::hours(1)).to_rfc3339();
    assert_eq!(
        bob.chat_mute(&chat, &json!(past)).unwrap()["muted_until"],
        Value::Null
    );
    assert_eq!(
        bob.chat_mute(&chat, &Value::Null).unwrap()["muted_until"],
        Value::Null
    );
    stub.clear();
    anna.send_chat(&chat, "back").unwrap();
    assert_eq!(apns_to(&stub, &bob_phone, 1).len(), 1);

    let settings = bob
        .notification_settings_set(&json!({"messages": false}))
        .unwrap();
    assert_eq!(
        settings,
        json!({"messages":false,"groups":true,"calls":true,"likes":true,"comments":true})
    );
    assert_eq!(bob_web.notification_settings().unwrap(), settings);
    stub.clear();
    anna.send_chat(&chat, "switched off").unwrap();
    anna.send_chat(&group, "groups still on").unwrap();
    let hit = apns_to(&stub, &bob_phone, 1);
    assert_eq!(hit.len(), 1);
    assert_eq!(body(&hit[0])["group"], true);
    stub.clear();
    quiet(&stub, &bob_phone);
    bob.notification_settings_set(&json!({"messages": true}))
        .unwrap();

    bob.block_account(&id(&anna.account)).unwrap();
    stub.clear();
    let _ = anna.send_chat(&chat, "blocked");
    let _ = anna.send_chat(&group, "blocked in group");
    quiet(&stub, &bob_phone);
    quiet_path(&stub, &browser.path);
}

/// Someone the sender isn't connected with never learns the private name from a push: not a public
/// post's author, and not the members of a community.
#[test]
fn previews_for_strangers_name_the_username_never_the_private_name() {
    let stub = Stub::start();
    let s = content_system(&stub, "push-admin-names@example.test", 600);
    let mut anna = s.user("pnauthor", true);
    let mut eve = s.user("pnstranger", false);
    eve.set_private_name("Evelyn Private").unwrap();
    eve.publish_device().unwrap();
    anna.publish_device().unwrap();
    let username = eve.account["username"].clone();
    assert!(username.as_str().is_some_and(|n| !n.is_empty()));
    let key = notification_key(&mut anna);
    let phone = "e1".repeat(32);
    register_device(&mut anna, &phone, "ios");

    let post = id(&anna.post("Open to all", "public", None).unwrap());
    stub.clear();
    eve.like(&post, true).unwrap();
    let hit = apns_to(&stub, &phone, 1);
    assert_eq!(hit.len(), 1);
    let sealed = body(&hit[0])["sealed"].as_str().unwrap().to_owned();
    assert_eq!(open_preview(&key, &sealed).unwrap()["from"], username);

    let community = anna.community_create("Makers", None).unwrap();
    let channel = anna
        .create_community_channel(&community, "General", &[])
        .unwrap();
    eve.community_join(&community, &[]).unwrap();
    anna.maintain_group(&channel).unwrap();
    eve.sync_chat(&channel).unwrap();
    stub.clear();
    eve.send_chat(&channel, "Hello makers").unwrap();
    let hit = apns_to(&stub, &phone, 1);
    assert_eq!(hit.len(), 1);
    let sealed = body(&hit[0])["sealed"].as_str().unwrap().to_owned();
    let preview = open_preview(&key, &sealed).unwrap();
    assert_eq!(preview["text"], "Hello makers");
    assert_eq!(preview["from"], username);
}

#[test]
fn likes_push_at_once_then_grouped_per_window_and_comments_reach_the_author() {
    let stub = Stub::start();
    let s = content_system(&stub, "push-admin-likes@example.test", 120);
    let mut anna = s.user("plikeanna", false);
    let mut likers: Vec<Sdk> = ["plikebob", "plikecarol", "plikedave"]
        .iter()
        .map(|n| s.user(n, false))
        .collect();
    for (liker, name) in likers.iter_mut().zip(["Bob", "Carol", "Dave"]) {
        connect(&mut anna, liker);
        liker.set_private_name(name).unwrap();
    }
    let post = id(&anna.post("Summit!", "met", None).unwrap());
    let key = notification_key(&mut anna);
    let phone = "c1".repeat(32);
    register_device(&mut anna, &phone, "ios");
    let browser = subscribe_device(&mut anna, &stub, "anna-browser");
    stub.clear();

    likers[0].like(&post, true).unwrap();
    let hit = apns_to(&stub, &phone, 1);
    assert_eq!(hit.len(), 1, "the first like pushes at once");
    let p = body(&hit[0]);
    assert_eq!(p["kind"], "like");
    assert_eq!(p["post"], json!(post));
    assert_eq!(p["count"], 1);
    assert_eq!(p["aps"]["alert"]["title"], "Someone liked your post");
    assert_eq!(
        header(&hit[0], "apns-collapse-id"),
        Some(format!("like:{post}"))
    );
    let preview = open_preview(&key, p["sealed"].as_str().unwrap()).unwrap();
    assert_eq!(preview["from"], "Bob");
    assert!(preview["text"].is_null());
    let web = stub.wait(1, |h| h.0 == browser.path);
    let w = web_body(&browser, &web[0]);
    assert_eq!(w["like"]["post"], json!(post));
    assert_eq!(w["like"]["count"], 1);
    assert!(w["like"]["sealed"].is_string());

    stub.clear();
    likers[1].like(&post, true).unwrap();
    likers[2].like(&post, true).unwrap();
    quiet(&stub, &phone);
    assert_eq!(s.maintain()["likes"]["grouped_likes"], 0);
    quiet(&stub, &phone);
    assert_eq!(
        s.count("SELECT pending::bigint FROM like_pushes"),
        2,
        "two likes wait for the window"
    );
    s.sql("UPDATE like_pushes SET last_push_at = now() - interval '3 minutes'");
    assert_eq!(s.maintain()["likes"]["grouped_likes"], 1);
    let hit = apns_to(&stub, &phone, 1);
    assert_eq!(hit.len(), 1);
    let p = body(&hit[0]);
    assert_eq!(p["count"], 2);
    assert_eq!(
        header(&hit[0], "apns-collapse-id"),
        Some(format!("like:{post}"))
    );
    assert_eq!(
        open_preview(&key, p["sealed"].as_str().unwrap()).unwrap()["from"],
        "Dave"
    );
    assert_eq!(
        s.count("SELECT count(*) FROM like_pushes WHERE previews IS NOT NULL"),
        0,
        "sealed previews are dropped once sent"
    );
    stub.clear();
    s.maintain();
    quiet(&stub, &phone);

    anna.like(&post, true).unwrap();
    quiet(&stub, &phone);

    let comment = likers[0].post("Looks great!", "met", Some(&post)).unwrap();
    let hit = apns_to(&stub, &phone, 1);
    assert_eq!(hit.len(), 1);
    let p = body(&hit[0]);
    assert_eq!(p["kind"], "comment");
    assert_eq!(p["post"], json!(post));
    assert_eq!(p["comment"], comment["id"]);
    assert_eq!(p["aps"]["alert"]["title"], "New comment on your post");
    let preview = open_preview(&key, p["sealed"].as_str().unwrap()).unwrap();
    assert_eq!(preview["text"], "Looks great!");
    assert_eq!(preview["from"], "Bob");
    let web = stub.wait(1, |h| h.0 == browser.path);
    assert!(web
        .iter()
        .any(|h| web_body(&browser, h)["comment"]["comment"] == comment["id"]));

    anna.notification_settings_set(&json!({"likes": false, "comments": false}))
        .unwrap();
    stub.clear();
    likers[1].like(&post, false).unwrap();
    likers[1].like(&post, true).unwrap();
    likers[2].post("Nice", "met", Some(&post)).unwrap();
    s.sql("UPDATE like_pushes SET last_push_at = now() - interval '3 minutes'");
    s.maintain();
    quiet(&stub, &phone);

    let many: serde_json::Map<String, Value> = (0..101)
        .map(|_| (socialhub_client_core::uid(), json!("abc")))
        .collect();
    let refused = likers[0].call(
        "POST",
        &format!("/posts/{post}/like"),
        Some(json!({ "previews": many })),
        BTreeMap::new(),
    );
    assert!(refused
        .unwrap_err()
        .to_string()
        .contains("too_many_previews"));
}

#[test]
fn calls_ring_iphones_by_voip_macs_by_alert_and_missed_calls_alert_every_apple_device() {
    let stub = Stub::start();
    let s = content_system(&stub, "push-admin-calls@example.test", 600);
    let mut anna = s.user_adapter("pcallanna", false, "openmls-pq");
    anna.set_private_name("Anna").unwrap();
    let mut bob = s.user_adapter("pcallbob", false, "openmls-pq");
    connect(&mut anna, &mut bob);
    bob.publish_device().unwrap();
    let chat = anna.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    let phone_key = notification_key(&mut bob);
    let (phone_voip, phone_alert) = ("d1".repeat(32), "d2".repeat(32));
    register_voip(&mut bob, &phone_voip, "ios");
    register_device(&mut bob, &phone_alert, "ios");
    let mut mac = s.client();
    sign_in(&mut mac, &email(&s, "pcallbob"), PASSWORD).unwrap();
    let mac_key = notification_key(&mut mac);
    let (mac_alert, mac_voip) = ("d3".repeat(32), "d4".repeat(32));
    register_device(&mut mac, &mac_alert, "macos");
    register_voip(&mut mac, &mac_voip, "macos");
    stub.clear();

    let call = anna.call_start(&chat, "video").unwrap();
    let call_id = field(&call, "id");
    let voip = apns_to(&stub, &phone_voip, 1);
    assert_eq!(voip.len(), 1);
    assert_eq!(header(&voip[0], "apns-push-type").as_deref(), Some("voip"));
    // CallKit pushes go to the app's `.voip` topic, now or never, at the highest priority.
    assert_eq!(
        header(&voip[0], "apns-topic").as_deref(),
        Some("dev.socialhub.app.voip")
    );
    assert_eq!(header(&voip[0], "apns-expiration").as_deref(), Some("0"));
    assert_eq!(header(&voip[0], "apns-priority").as_deref(), Some("10"));
    let v = body(&voip[0]);
    assert_eq!(v["c"], json!(call_id));
    // Apple sees only the call id and ciphertext: the chat, media and group flag are sealed to
    // the phone's notification key.
    assert!(
        v.get("k").is_none() && v.get("m").is_none() && v.get("g").is_none(),
        "{v}"
    );
    let routing: Value = serde_json::from_slice(
        &socialhub_crypto::notify::open(&phone_key, v["r"].as_str().unwrap()).unwrap(),
    )
    .unwrap();
    assert_eq!(routing, json!({"v": 1, "k": chat, "m": "video", "g": 0}));
    let preview = open_preview(&phone_key, v["s"].as_str().unwrap()).unwrap();
    assert_eq!(preview["from"], "Anna");
    assert!(preview["text"].is_null());
    let ring = apns_to(&stub, &mac_alert, 1);
    assert_eq!(ring.len(), 1);
    let r = body(&ring[0]);
    assert_eq!(r["kind"], "call");
    assert_eq!(r["aps"]["interruption-level"], "time-sensitive");
    assert_eq!(r["aps"]["alert"]["title"], "Incoming call");
    assert_eq!(r["call"], json!(call_id));
    assert_eq!(r["media"], "video");
    assert_eq!(
        open_preview(&mac_key, r["sealed"].as_str().unwrap()).unwrap()["from"],
        "Anna"
    );
    quiet(&stub, &mac_voip);
    quiet(&stub, &phone_alert);
    assert_eq!(
        s.count("SELECT count(*) FROM calls WHERE push_previews IS NOT NULL"),
        1,
        "kept while it rings"
    );

    anna.call_state(&call_id, "ended", Some("cancelled"))
        .unwrap();
    for (token, key, n) in [(&phone_alert, &phone_key, 1), (&mac_alert, &mac_key, 2)] {
        let hits = apns_to(&stub, token, n);
        let missed = hits
            .iter()
            .map(body)
            .find(|b| b["kind"] == "missed_call")
            .unwrap_or_else(|| panic!("missed_call to {token}: {hits:?}"));
        assert_eq!(missed["call"], json!(call_id));
        assert_eq!(missed["chat"], json!(chat));
        assert_eq!(missed["media"], "video");
        assert_eq!(missed["aps"]["alert"]["title"], "Missed call");
        assert_eq!(
            open_preview(key, missed["sealed"].as_str().unwrap()).unwrap()["from"],
            "Anna"
        );
    }
    assert_eq!(
        s.count("SELECT count(*) FROM calls WHERE push_previews IS NOT NULL"),
        0,
        "dropped when the call ends"
    );

    bob.notification_settings_set(&json!({"calls": false}))
        .unwrap();
    stub.clear();
    let call = anna.call_start(&chat, "audio").unwrap();
    quiet(&stub, &phone_voip);
    quiet(&stub, &mac_alert);
    anna.call_state(&field(&call, "id"), "ended", Some("cancelled"))
        .unwrap();
    quiet(&stub, &phone_alert);
}

#[test]
fn a_phone_the_voip_push_cannot_ring_gets_the_call_alert_instead() {
    // Owner, 12 Dec 2026: a TestFlight phone that never registered a VoIP token showed no
    // incoming call until the app was opened. Phones without a working VoIP push get the
    // time-sensitive call alert, like a Mac; a phone CallKit rings doesn't get both.
    let stub = Stub::start();
    let s = content_system(&stub, "push-admin-fallback@example.test", 600);
    let mut anna = s.user_adapter("pfallanna", false, "openmls-pq");
    anna.set_private_name("Anna").unwrap();
    let mut bob = s.user_adapter("pfallbob", false, "openmls-pq");
    connect(&mut anna, &mut bob);
    bob.publish_device().unwrap();
    let chat = anna.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    // A phone with only an alert token (no VoIP token).
    let no_voip_key = notification_key(&mut bob);
    let no_voip_alert = "e1".repeat(32);
    register_device(&mut bob, &no_voip_alert, "ios");
    // A phone whose VoIP token APNs refuses.
    let mut refused = s.client();
    sign_in(&mut refused, &email(&s, "pfallbob"), PASSWORD).unwrap();
    notification_key(&mut refused);
    let (refused_voip, refused_alert) = (format!("dead{}", "a1".repeat(30)), "e2".repeat(32));
    register_voip(&mut refused, &refused_voip, "ios");
    register_device(&mut refused, &refused_alert, "ios");
    // A phone CallKit rings.
    let mut rung = s.client();
    sign_in(&mut rung, &email(&s, "pfallbob"), PASSWORD).unwrap();
    notification_key(&mut rung);
    let (rung_voip, rung_alert) = ("e3".repeat(32), "e4".repeat(32));
    register_voip(&mut rung, &rung_voip, "ios");
    register_device(&mut rung, &rung_alert, "ios");
    stub.clear();

    let call = anna.call_start(&chat, "audio").unwrap();
    let call_id = field(&call, "id");
    assert_eq!(apns_to(&stub, &rung_voip, 1).len(), 1);
    for token in [&no_voip_alert, &refused_alert] {
        let hits = apns_to(&stub, token, 1);
        assert_eq!(hits.len(), 1, "call alert to {token}");
        assert_eq!(header(&hits[0], "apns-push-type").as_deref(), Some("alert"));
        assert_eq!(
            header(&hits[0], "apns-topic").as_deref(),
            Some("dev.socialhub.app")
        );
        let alert = body(&hits[0]);
        assert_eq!(alert["kind"], "call");
        assert_eq!(alert["call"], json!(call_id));
        assert_eq!(alert["aps"]["interruption-level"], "time-sensitive");
        assert_eq!(alert["aps"]["alert"]["title"], "Incoming call");
    }
    let first = body(&apns_to(&stub, &no_voip_alert, 1)[0]);
    assert_eq!(
        open_preview(&no_voip_key, first["sealed"].as_str().unwrap()).unwrap()["from"],
        "Anna"
    );
    quiet(&stub, &rung_alert);
}

#[test]
fn notification_keys_settings_and_mutes_check_who_asks() {
    let stub = Stub::start();
    let s = content_system(&stub, "push-admin-keys@example.test", 600);
    let mut anna = s.user("pkeyanna", false);
    let mut bob = s.user("pkeybob", false);
    let mut eve = s.user("pkeyeve", false);
    connect(&mut anna, &mut bob);
    bob.publish_device().unwrap();
    let chat = anna.create_chat(&[id(&bob.account)]).unwrap();
    let post = id(&anna.post("Only for met", "met", None).unwrap());

    assert_eq!(
        eve.notification_settings().unwrap(),
        json!({"messages":true,"groups":true,"calls":true,"likes":true,"comments":true})
    );
    assert!(eve.notification_key_register("AAAA").is_err());
    let (_, public) = socialhub_crypto::notify::keypair();
    let anna_device = anna.device_id.clone();
    anna.notification_key_register(&public).unwrap();
    anna.notification_key_register(&public).unwrap();
    let taken = put(
        &mut eve,
        "/push/notification-key",
        json!({"public_key": public, "device_id": anna_device}),
    );
    assert!(taken.unwrap_err().to_string().contains("device_id_taken"));
    let ask = |c: &mut Sdk, k: &str, v: &str| {
        c.call(
            "GET",
            "/push/recipient-keys",
            None,
            BTreeMap::from([(k.to_owned(), v.to_owned())]),
        )
    };
    assert!(ask(&mut eve, "chat", &chat).is_err());
    assert!(ask(&mut eve, "post", &post).is_err());
    let keys = ask(&mut bob, "post", &post).unwrap();
    assert_eq!(keys["devices"][0]["device_id"], json!(anna_device));
    assert_eq!(keys["devices"][0]["account_id"], json!(id(&anna.account)));
    assert!(eve.chat_mute(&chat, &json!("always")).is_err());
    assert!(anna.chat_mute(&chat, &json!("tomorrow")).is_err());
    assert_eq!(
        anna.chat_mute(&chat, &json!("always")).unwrap()["muted_until"],
        "always"
    );
    assert_eq!(
        s.count("SELECT count(*) FROM chat_mutes WHERE until IS NULL"),
        1
    );
    let bad = anna.call(
        "PUT",
        "/settings/notifications",
        Some(json!({"pings": true})),
        BTreeMap::new(),
    );
    assert!(bad.is_err());
}
