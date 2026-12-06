//! Chat reminders without content (docs/specs/chat-reminders.md): reply reminders go only to
//! chats waiting for this account's reply, after its delay, once per wait, never while a manual
//! reminder pauses them, and stop when the account replies from any device; manual reminders
//! sync end-to-end encrypted between devices and wake browsers at their due time. Every push
//! is decrypted here with the browser's key and must hold random ids only: no names, no text.
mod common;
use base64::{engine::general_purpose::URL_SAFE_NO_PAD as B64, Engine};
use chrono::{DateTime, Duration, Utc};
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::reminders::Removal;
use socialhub_server::webpush;
use std::{
    io::{BufRead, BufReader, Read, Write},
    net::TcpListener,
    sync::{Arc, Mutex},
};

/// One received push: path, headers, body.
type Push = (String, Vec<(String, String)>, Vec<u8>);

/// A local stand-in for a browser push service: records every push and answers 201, or 410
/// for paths containing `gone`.
struct PushService {
    base: String,
    received: Arc<Mutex<Vec<Push>>>,
}
impl PushService {
    fn start() -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port());
        let received = Arc::new(Mutex::new(vec![]));
        let sink = received.clone();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { continue };
                let mut reader = BufReader::new(stream.try_clone().unwrap());
                let mut line = String::new();
                reader.read_line(&mut line).unwrap();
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
                let status = if path.contains("gone") {
                    "410 Gone"
                } else {
                    "201 Created"
                };
                sink.lock().unwrap().push((path, headers, body));
                let _ = stream.write_all(
                    format!("HTTP/1.1 {status}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                        .as_bytes(),
                );
            }
        });
        Self { base, received }
    }
    fn take(&self) -> Vec<Push> {
        std::mem::take(&mut *self.received.lock().unwrap())
    }
}

/// A browser subscription: its push address and the private key it decrypts with.
struct Browser {
    path: String,
    key: openssl::ec::EcKey<openssl::pkey::Private>,
    auth: Vec<u8>,
}
fn subscribe(client: &mut Sdk, push: &PushService, name: &str) -> Browser {
    let (key, p256dh, auth, auth_b64) = webpush::browser_keys().unwrap();
    let path = format!("/push/{name}");
    // Only reminder pushes here: new-message pushes (push_notifications.rs) are switched off.
    put(
        client,
        "/settings/notifications",
        json!({"messages": false, "groups": false, "calls": false}),
    )
    .unwrap();
    put(
        client,
        &format!("/push/subscriptions/{}", socialhub_client_core::uid()),
        json!({"endpoint": format!("{}{path}", push.base), "p256dh": p256dh, "auth": auth_b64}),
    )
    .unwrap();
    Browser { path, key, auth }
}
/// The pushes one browser got, decrypted.
fn opened(pushes: &[Push], browser: &Browser) -> Vec<Value> {
    pushes
        .iter()
        .filter(|(path, _, _)| *path == browser.path)
        .map(|(_, headers, body)| {
            let header = |n: &str| headers.iter().find(|(k, _)| k == n).map(|(_, v)| v.clone());
            assert_eq!(header("content-encoding").as_deref(), Some("aes128gcm"));
            assert!(header("authorization").unwrap().starts_with("vapid t="));
            let plain = webpush::decrypt(&browser.key, &browser.auth, body).unwrap();
            serde_json::from_slice(&plain).unwrap()
        })
        .collect()
}
/// A push names nothing: exactly `v`, `reply` and `remind`, holding random ids only.
fn assert_content_free(payload: &Value, forbidden: &[&str]) {
    let object = payload.as_object().unwrap();
    let mut keys: Vec<_> = object.keys().cloned().collect();
    keys.sort();
    assert_eq!(keys, ["remind", "reply", "v"], "{payload}");
    for id in object["reply"]
        .as_array()
        .unwrap()
        .iter()
        .chain(object["remind"].as_array().unwrap())
    {
        let id = id.as_str().unwrap();
        assert!(uuid::Uuid::parse_str(id).is_ok(), "not a random id: {id}");
    }
    let text = payload.to_string();
    for word in forbidden {
        assert!(
            !text.to_lowercase().contains(&word.to_lowercase()),
            "push mentions {word}: {text}"
        );
    }
}

fn deliver(s: &System, at: DateTime<Utc>) -> Value {
    s.runtime
        .block_on(socialhub_server::reminders::deliver(&s.state, at))
        .unwrap()
}
fn waiting(client: &mut Sdk, chat: &str) -> Option<String> {
    let chats = client.get("/chats").unwrap();
    let row = chats["chats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["id"] == chat)
        .cloned()
        .unwrap();
    row["waiting_since"].as_str().map(str::to_owned)
}
/// Bob writes to Alice in a new chat. Returns (chat id, Alice's second device).
fn chat(s: &System, alice: &mut Sdk, bob: &mut Sdk) -> (String, Sdk) {
    let bob_id = id(&bob.account);
    connect(alice, bob);
    bob.publish_device().unwrap();
    let chat = alice.create_chat(std::slice::from_ref(&bob_id)).unwrap();
    bob.sync_chat(&chat).unwrap();
    let mut second = s.client();
    sign_in(&mut second, &email(s, "alice"), PASSWORD).unwrap();
    (chat, second)
}

#[test]
fn reply_reminders_go_only_to_waiting_chats_after_the_delay_and_stop_on_reply() {
    let s = System::new();
    let push = PushService::start();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let (chat, mut alice_phone) = chat(&s, &mut alice, &mut bob);
    let laptop = subscribe(&mut alice, &push, "alice-laptop");
    let bobs = subscribe(&mut bob, &push, "bob-browser");
    let forbidden = [
        "alice",
        "bob",
        "Christopher is free on Friday",
        "waiting",
        "reply",
    ];

    // Nothing waits yet: no push, whatever the time.
    assert!(waiting(&mut alice, &chat).is_none());
    deliver(&s, Utc::now() + Duration::days(30));
    assert!(push.take().is_empty());

    bob.send_chat(&chat, "Christopher is free on Friday")
        .unwrap();
    let sent = Utc::now();
    assert!(waiting(&mut alice, &chat).is_some());
    assert!(waiting(&mut alice_phone, &chat).is_some());
    // Bob wrote last: nothing waits for him.
    assert!(waiting(&mut bob, &chat).is_none());
    // Default delay: 2 days.
    assert_eq!(
        alice.get("/reply-reminders").unwrap()["delay_minutes"],
        2880
    );
    deliver(&s, sent + Duration::days(1));
    assert!(push.take().is_empty(), "too early");

    deliver(&s, sent + Duration::days(2) + Duration::minutes(1));
    let pushes = push.take();
    let got = opened(&pushes, &laptop);
    assert_eq!(got, [json!({"v": 1, "reply": [chat], "remind": []})]);
    for payload in &got {
        // The "reply" key is the only fixed word; check the values separately.
        assert_content_free(payload, &forbidden[..3]);
        assert!(!payload["reply"].to_string().contains("waiting"));
    }
    assert!(opened(&pushes, &bobs).is_empty(), "Bob wrote last");

    // Once per wait: more messages from Bob don't remind again before Alice replies.
    deliver(&s, sent + Duration::days(3));
    assert!(push.take().is_empty());
    bob.send_chat(&chat, "Are you coming?").unwrap();
    deliver(&s, Utc::now() + Duration::days(5));
    assert!(push.take().is_empty());

    // Alice replies from her phone: the wait ends on every device, and nothing is sent.
    alice.send_chat(&chat, "Yes, see you there").unwrap();
    assert!(waiting(&mut alice_phone, &chat).is_none());
    assert!(waiting(&mut alice, &chat).is_none());
    deliver(&s, Utc::now() + Duration::days(5));
    let pushes = push.take();
    assert!(opened(&pushes, &laptop).is_empty());
    // Now Bob waits for Alice's answer.
    assert_eq!(opened(&pushes, &bobs).len(), 1);

    // A new message starts a new wait, with a delay Alice chose; off stops it.
    put(
        &mut alice,
        "/reply-reminders",
        json!({"delay_minutes": null}),
    )
    .unwrap();
    bob.send_chat(&chat, "Bring the cake").unwrap();
    let sent = Utc::now();
    deliver(&s, sent + Duration::days(10));
    assert!(
        opened(&push.take(), &laptop).is_empty(),
        "reminders are off"
    );
    fail(
        put(&mut alice, "/reply-reminders", json!({"delay_minutes": 5})),
        "invalid_delay",
    );
    put(&mut alice, "/reply-reminders", json!({"delay_minutes": 60})).unwrap();
    assert_eq!(
        alice_phone.get("/reply-reminders").unwrap()["delay_minutes"],
        60
    );
    deliver(&s, sent + Duration::minutes(59));
    assert!(push.take().is_empty());
    deliver(&s, sent + Duration::minutes(61));
    assert_eq!(opened(&push.take(), &laptop).len(), 1);

    // The server only stored ids, times and sequence numbers.
    let state = s.json(&format!(
        "SELECT to_json(r) FROM reply_reminder_state r WHERE account_id='{}' AND conversation_id='{chat}'",
        id(&alice.account)
    ));
    let mut keys: Vec<_> = state.as_object().unwrap().keys().cloned().collect();
    keys.sort();
    assert_eq!(
        keys,
        [
            "account_id",
            "conversation_id",
            "held_sequence",
            "notified_sequence"
        ]
    );
}

#[test]
fn manual_reminders_sync_between_devices_pause_reply_reminders_and_wake_browsers() {
    let s = System::new();
    let push = PushService::start();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let (chat, mut phone) = chat(&s, &mut alice, &mut bob);
    let laptop = subscribe(&mut alice, &push, "alice-laptop");
    bob.send_chat(&chat, "Lunch on Friday?").unwrap();
    let sent = Utc::now();

    // Set on the phone: the laptop sees it, the server only a random id and a time.
    let at = (sent + Duration::hours(3)).to_rfc3339();
    phone
        .set_chat_reminder(&chat, Some(&at), Removal::Cancel)
        .unwrap();
    let on_laptop = alice.chat_reminders().unwrap();
    let wake = on_laptop[&chat]["wake"].as_str().unwrap().to_owned();
    assert_eq!(on_laptop[&chat]["at"], at);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM reminder_wakes WHERE id='{wake}'"
        )),
        1
    );
    let stored = s.json(&format!(
        "SELECT coalesce(json_agg(envelope), '[]'::json) FROM encrypted_records WHERE purpose='chat_reminders' AND owner_id='{}'",
        id(&alice.account)
    ));
    assert!(
        !stored.to_string().contains(&chat),
        "the chat id is encrypted"
    );

    // Edited on the laptop: same id, new time, on both devices.
    let later = (sent + Duration::hours(5)).to_rfc3339();
    alice
        .set_chat_reminder(&chat, Some(&later), Removal::Cancel)
        .unwrap();
    assert_eq!(phone.chat_reminders().unwrap()[&chat]["at"], later);
    assert_eq!(phone.chat_reminders().unwrap()[&chat]["wake"], wake);

    // Not due yet; then one push with the reminder's id only.
    deliver(&s, sent + Duration::hours(4));
    assert!(push.take().is_empty());
    deliver(&s, sent + Duration::hours(5) + Duration::seconds(1));
    let got = opened(&push.take(), &laptop);
    assert_eq!(got, [json!({"v": 1, "reply": [], "remind": [wake]})]);
    assert_content_free(&got[0], &["alice", "bob", "Lunch", "Friday"]);
    deliver(&s, sent + Duration::hours(6));
    assert!(push.take().is_empty(), "once");

    // The manual reminder paused reply reminders for this chat.
    deliver(&s, sent + Duration::days(3));
    assert!(opened(&push.take(), &laptop).is_empty());

    // Replying ends the reminder everywhere (the client core does this after sending).
    alice.send_chat(&chat, "Friday works").unwrap();
    alice.reminder_after_reply(&chat).unwrap();
    assert!(phone.chat_reminders().unwrap().get(&chat).is_none());
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM reminder_wakes WHERE id='{wake}'"
        )),
        0
    );

    // Set and cancelled (deleted): its wake-up goes and reply reminders apply again.
    bob.send_chat(&chat, "Great").unwrap();
    let sent = Utc::now();
    phone
        .set_chat_reminder(
            &chat,
            Some(&(sent + Duration::days(9)).to_rfc3339()),
            Removal::Cancel,
        )
        .unwrap();
    deliver(&s, sent + Duration::days(3));
    assert!(opened(&push.take(), &laptop).is_empty(), "paused");
    alice
        .set_chat_reminder(&chat, None, Removal::Cancel)
        .unwrap();
    assert!(phone.chat_reminders().unwrap().get(&chat).is_none());
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM reminder_wakes WHERE account_id='{}'",
            id(&alice.account)
        )),
        0
    );
    deliver(&s, sent + Duration::days(3));
    assert_eq!(
        opened(&push.take(), &laptop),
        [json!({"v": 1, "reply": [chat], "remind": []})]
    );

    // Two devices adding reminders for different chats at once keep both.
    bob.publish_device().unwrap();
    let second = alice
        .create_chat(std::slice::from_ref(&id(&bob.account)))
        .unwrap();
    let soon = (Utc::now() + Duration::hours(1)).to_rfc3339();
    phone
        .set_chat_reminder(&chat, Some(&soon), Removal::Cancel)
        .unwrap();
    alice
        .set_chat_reminder(&second, Some(&soon), Removal::Cancel)
        .unwrap();
    let both = phone.chat_reminders().unwrap();
    assert!(
        both.get(&chat).is_some() && both.get(&second).is_some(),
        "{both}"
    );
    // A chat that isn't ours is refused before anything is saved.
    let stranger = uuid::Uuid::new_v4().to_string();
    assert!(alice
        .set_chat_reminder(&stranger, Some(&soon), Removal::Cancel)
        .is_err());
    assert!(phone.chat_reminders().unwrap().get(&stranger).is_none());

    // A reply ends a reminder this device hasn't pulled yet (its copy is stale): set on the
    // phone after the laptop last read the record.
    alice
        .set_chat_reminder(&chat, None, Removal::Cancel)
        .unwrap();
    assert!(alice.cached_chat_reminders().get(&chat).is_none());
    phone
        .set_chat_reminder(&chat, Some(&soon), Removal::Cancel)
        .unwrap();
    assert!(alice.cached_chat_reminders().get(&chat).is_none(), "stale");
    alice.send_chat(&chat, "On my way").unwrap();
    alice.reminder_after_reply(&chat).unwrap();
    assert!(phone.chat_reminders().unwrap().get(&chat).is_none());
    assert!(alice.cached_chat_reminders().get(&chat).is_none());
}

#[test]
fn subscriptions_are_checked_and_dropped_when_the_push_service_says_gone() {
    let s = System::new();
    let push = PushService::start();
    let mut alice = s.user("alice", true);
    let (_, p256dh, _, auth) = webpush::browser_keys().unwrap();
    let id = socialhub_client_core::uid();
    for (endpoint, keys, error) in [
        (
            "https://attacker.example.org/collect".to_owned(),
            (p256dh.clone(), auth.clone()),
            "invalid_endpoint",
        ),
        (
            "http://fcm.googleapis.com/fcm/send/x".to_owned(),
            (p256dh.clone(), auth.clone()),
            "invalid_endpoint",
        ),
        (
            format!("{}/push/ok", push.base),
            ("AAAA".to_owned(), auth.clone()),
            "invalid_keys",
        ),
    ] {
        fail(
            put(
                &mut alice,
                &format!("/push/subscriptions/{id}"),
                json!({"endpoint": endpoint, "p256dh": keys.0, "auth": keys.1}),
            ),
            error,
        );
    }
    let key = alice.get("/push/key").unwrap()["public_key"]
        .as_str()
        .unwrap()
        .to_owned();
    assert_eq!(B64.decode(&key).unwrap().len(), 65);
    // Stable across calls (kept in the database).
    assert_eq!(alice.get("/push/key").unwrap()["public_key"], key);

    subscribe(&mut alice, &push, "gone");
    let wake = socialhub_client_core::uid();
    put(
        &mut alice,
        &format!("/reminder-wakes/{wake}"),
        json!({"due_at": Utc::now().to_rfc3339()}),
    )
    .unwrap();
    let result = deliver(&s, Utc::now() + Duration::seconds(1));
    assert_eq!(result["subscriptions_gone"], 1, "{result}");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM push_subscriptions WHERE account_id='{}'",
            alice.account["id"].as_str().unwrap()
        )),
        0
    );
    // Someone else's id can't be moved or deleted.
    let mut bob = s.user("bob", true);
    fail(
        put(
            &mut bob,
            &format!("/reminder-wakes/{wake}"),
            json!({"due_at": Utc::now().to_rfc3339()}),
        ),
        "id_taken",
    );
}

/// Listed chat ids of one device.
fn listed(client: &mut Sdk) -> Vec<String> {
    client.chat_list().unwrap()["chats"]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| c["id"].as_str().unwrap().to_owned())
        .collect()
}
fn texts(client: &mut Sdk, chat: &str) -> Vec<String> {
    client
        .history(chat)
        .unwrap()
        .as_array()
        .unwrap()
        .iter()
        .filter_map(|m| m["body"]["text"].as_str().map(str::to_owned))
        .collect()
}

#[test]
fn a_deleted_chat_stays_gone_on_every_device_without_reminders_until_someone_writes_again() {
    let s = System::new();
    let push = PushService::start();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let (chat, mut alice_phone) = chat(&s, &mut alice, &mut bob);
    let laptop = subscribe(&mut alice, &push, "alice-laptop");

    bob.send_chat(&chat, "Are you free on Friday?").unwrap();
    let sent = Utc::now();
    assert_eq!(texts(&mut alice, &chat), ["Are you free on Friday?"]);
    assert!(waiting(&mut alice_phone, &chat).is_some());
    // A manual reminder too: deleting the chat removes it on every device.
    let due = (Utc::now() + Duration::hours(1)).to_rfc3339();
    alice
        .set_chat_reminder(&chat, Some(&due), Removal::Cancel)
        .unwrap();

    alice_phone.delete_chat(&chat).unwrap();
    for device in [&mut alice, &mut alice_phone] {
        assert!(!listed(device).contains(&chat), "deleted on every device");
        assert!(device.chat_reminders().unwrap().get(&chat).is_none());
    }
    // The other person keeps the chat.
    assert!(listed(&mut bob).contains(&chat));
    // Reply reminder and manual reminder time pass: no push, still gone.
    deliver(&s, sent + Duration::days(10));
    assert!(opened(&push.take(), &laptop).is_empty());
    assert!(!listed(&mut alice).contains(&chat));
    // Deleting again is harmless.
    alice.delete_chat(&chat).unwrap();
    assert!(!listed(&mut alice_phone).contains(&chat));

    // Bob writes again: the chat is back on both devices, fresh, waiting since the new message.
    bob.send_chat(&chat, "Lunch next week?").unwrap();
    let again = Utc::now();
    for device in [&mut alice, &mut alice_phone] {
        assert!(listed(device).contains(&chat));
        assert_eq!(texts(device, &chat), ["Lunch next week?"]);
        let since = DateTime::parse_from_rfc3339(&waiting(device, &chat).unwrap())
            .unwrap()
            .with_timezone(&Utc);
        assert!(since > sent, "the old message doesn't count");
        assert!(since <= again + Duration::seconds(5));
    }
    // Its reply reminder follows the new message only.
    deliver(&s, again + Duration::days(1));
    assert!(opened(&push.take(), &laptop).is_empty());
    deliver(&s, again + Duration::days(2) + Duration::minutes(1));
    assert_eq!(
        opened(&push.take(), &laptop),
        [json!({"v": 1, "reply": [chat], "remind": []})]
    );
    // Only ids and a sequence number are stored for the deletion.
    let row = s.json(&format!(
        "SELECT to_json(d) FROM chat_deletions d WHERE account_id='{}'",
        id(&alice.account)
    ));
    let mut keys: Vec<_> = row.as_object().unwrap().keys().cloned().collect();
    keys.sort();
    assert_eq!(
        keys,
        [
            "account_id",
            "conversation_id",
            "deleted_at",
            "through_sequence"
        ]
    );
}
