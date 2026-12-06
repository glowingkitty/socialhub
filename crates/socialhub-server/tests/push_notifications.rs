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
