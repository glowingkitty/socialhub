//! Disappearing messages for whole chats (docs/specs/disappearing-messages.md) against the real
//! server: a timer change is an encrypted system line both sides see, timed messages carry the
//! `expires_in` hint that shortens the server copy's life, expired rows are neither listed nor
//! kept, attachments of a timed message expire with it, and in groups only admins change it.
mod common;
use common::*;
use serde_json::{json, Value};

fn system() -> System {
    System::configured(|s| {
        // Group names are checked (group_chats.rs uses the same mocks).
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn pair(s: &System, a: &str, b: &str) -> (Sdk, Sdk, String) {
    let mut alice = s.user_adapter(a, false, "openmls-pq");
    let mut bob = s.user_adapter(b, false, "openmls-pq");
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    (alice, bob, chat)
}

/// Seconds the server keeps a row: `expires_at - created_at`.
fn kept(s: &System, table: &str, row: &str) -> i64 {
    s.count(&format!(
        "SELECT extract(epoch FROM expires_at - created_at)::bigint FROM {table} WHERE id='{row}'"
    ))
}

fn timer_lines(history: &Value) -> Vec<u64> {
    history
        .as_array()
        .unwrap()
        .iter()
        .filter(|m| m["body"]["system"]["type"] == "timer")
        .map(|m| m["body"]["system"]["seconds"].as_u64().unwrap())
        .collect()
}

fn later() -> u64 {
    socialhub_client_core::contact_sync::system_ms() + 60_000
}

#[test]
fn a_timer_change_times_new_messages_on_both_sides_and_on_the_server() {
    let s = system();
    let (mut alice, mut bob, chat) = pair(&s, "dis_alice", "dis_bobby");
    let before = alice.send_chat(&chat, "before").unwrap();
    assert_eq!(
        kept(&s, "chat_messages", &field(&before, "id")),
        30 * 86_400
    );
    assert_eq!(
        bob.chat_disappearing(&chat).unwrap(),
        json!({"seconds":0,"can_change":true})
    );

    // Unknown values are refused before anything is sent.
    fail(
        alice.set_chat_disappearing(&chat, 31),
        "invalid_disappearing_timer",
    );
    let set = alice.set_chat_disappearing(&chat, 30).unwrap();
    assert_eq!(set["changed"], true);
    // The change line itself is not timed.
    assert_eq!(
        kept(&s, "chat_messages", &field(&set["message"], "id")),
        30 * 86_400
    );
    // Setting the same value again sends nothing.
    assert_eq!(
        alice.set_chat_disappearing(&chat, 30).unwrap()["changed"],
        false
    );
    // Bob (one-to-one: both may change it) sees the line and the setting.
    assert_eq!(
        bob.chat_disappearing(&chat).unwrap(),
        json!({"seconds":30,"can_change":true})
    );
    assert_eq!(timer_lines(&bob.history(&chat).unwrap()), [30]);

    let timed = alice.send_chat(&chat, "soon gone").unwrap();
    let timed_id = field(&timed, "id");
    assert_eq!(kept(&s, "chat_messages", &timed_id), 30);
    let history = bob.history(&chat).unwrap();
    let message = history
        .as_array()
        .unwrap()
        .iter()
        .find(|m| m["id"] == timed_id.as_str())
        .unwrap();
    assert_eq!(message["body"]["expires_in"], 30);
    let sent =
        chrono::DateTime::parse_from_rfc3339(message["created_at"].as_str().unwrap()).unwrap();
    let ends =
        chrono::DateTime::parse_from_rfc3339(message["expires_at"].as_str().unwrap()).unwrap();
    // Counted in whole milliseconds from the server time (which has microseconds).
    assert!((29_999..=30_000).contains(&(ends - sent).num_milliseconds()));
    // The message from before the change keeps no timer.
    assert!(history[0]["expires_at"].is_null());

    // A reaction is not timed, an edit carries the remaining time of its message.
    let reacted = bob
        .message_action(
            &chat,
            socialhub_client_core::chat_messages::MessageAction::React {
                message: timed_id.clone(),
                emoji: "❤️".into(),
                active: true,
            },
        )
        .unwrap();
    assert_eq!(
        kept(&s, "chat_messages", &field(&reacted, "id")),
        30 * 86_400
    );
    let edited = alice
        .message_action(
            &chat,
            socialhub_client_core::chat_messages::MessageAction::Edit {
                message: timed_id.clone(),
                text: "edited".into(),
            },
        )
        .unwrap();
    let edit_kept = s.count(&format!(
        "SELECT extract(epoch FROM expires_at - (SELECT created_at FROM chat_messages WHERE id='{timed_id}'))::bigint FROM chat_messages WHERE id='{}'",
        field(&edited, "id")
    ));
    assert!((29..=31).contains(&edit_kept), "{edit_kept}");

    // Its time is up (moved back on the server; the devices' clocks moved forward): the server
    // no longer lists it, the devices leave it out and prune it, and the worker deletes it.
    s.sql(&format!(
        "UPDATE chat_messages SET created_at=created_at-interval '1 minute', expires_at=expires_at-interval '1 minute' WHERE id='{timed_id}'"
    ));
    bob.wall_clock = later;
    alice.wall_clock = later;
    for c in [&mut alice, &mut bob] {
        let lines = messages(c, &chat);
        assert!(!lines.contains(&"soon gone".to_owned()), "{lines:?}");
        assert!(!lines.contains(&"edited".to_owned()), "{lines:?}");
        assert!(lines.contains(&"before".to_owned()));
        let stored = c.state["history"][&chat].as_array().unwrap();
        assert!(stored.iter().all(|m| m["id"] != timed_id.as_str()));
    }
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM chat_messages WHERE id='{timed_id}'"
        )),
        0
    );

    // Off again: new messages get the 30-day default.
    bob.set_chat_disappearing(&chat, 0).unwrap();
    assert_eq!(alice.chat_disappearing(&chat).unwrap()["seconds"], 0);
    let after = alice.send_chat(&chat, "after").unwrap();
    assert_eq!(kept(&s, "chat_messages", &field(&after, "id")), 30 * 86_400);
    assert_eq!(timer_lines(&alice.history(&chat).unwrap()), [30, 0]);
}

#[test]
fn attachments_of_a_timed_message_expire_with_it() {
    let s = system();
    let (mut alice, _bob, chat) = pair(&s, "dis_anna", "dis_bert");
    alice.set_chat_disappearing(&chat, 300).unwrap();
    let sent = alice
        .send_chat_file(&chat, "a file", b"timed bytes", "f.txt")
        .unwrap();
    assert_eq!(kept(&s, "chat_messages", &field(&sent, "id")), 300);
    let object = alice
        .history(&chat)
        .unwrap()
        .as_array()
        .unwrap()
        .last()
        .unwrap()["body"]["attachment"]["object_id"]
        .as_str()
        .unwrap()
        .to_owned();
    // The timer plus the upload grace (the object exists before its message is sent).
    assert_eq!(kept(&s, "attachments", &object), 300 + 3600);

    // Chunked chat media: the same hint, capped at the 30-day media retention.
    let media = |c: &mut Sdk, purpose: &str, expires_in: Value| {
        let id = uuid::Uuid::new_v4().to_string();
        c.post_json(
            "/media",
            json!({"id":id,"purpose":purpose,"conversation_id":chat,"size":116,"chunk_count":1,"expires_in":expires_in}),
        )
        .map(|_| id)
    };
    let id = media(&mut alice, "chat", json!(30)).unwrap();
    assert!(
        s.count(&format!(
            "SELECT extract(epoch FROM expires_at - now())::bigint FROM media_objects WHERE id='{id}'"
        ))
        .abs_diff(30 + 3600)
            <= 5
    );
    let id = media(&mut alice, "chat_file", json!(2_419_200)).unwrap();
    assert!(
        s.count(&format!(
            "SELECT extract(epoch FROM expires_at - now())::bigint FROM media_objects WHERE id='{id}'"
        ))
        .abs_diff(2_419_200 + 3600)
            <= 5
    );
    // Out of range or on a purpose that never expires with a message: refused.
    fail(media(&mut alice, "chat", json!(0)), "invalid_expiry");
    fail(
        media(&mut alice, "chat", json!(2_592_001)),
        "invalid_expiry",
    );
    fail(media(&mut alice, "group", json!(30)), "invalid_expiry");
    let digest = "0".repeat(64);
    fail(
        alice.post_json(
            "/attachments",
            json!({"id":uuid::Uuid::new_v4().to_string(),"purpose":"chat","conversation_id":chat,"size":100,"digest":digest,"expires_in":-1}),
        ),
        "invalid_expiry",
    );
}

#[test]
fn in_groups_only_admins_change_the_timer() {
    let s = system();
    let mut alice = s.user("dis_admin", false);
    alice.publish_device().unwrap();
    let mut bob = s.user("dis_member", false);
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let chat = alice
        .create_group("Timer club", &[id(&bob.account)], None)
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    assert_eq!(
        bob.chat_disappearing(&chat).unwrap(),
        json!({"seconds":0,"can_change":false})
    );
    fail(bob.set_chat_disappearing(&chat, 30), "403: admin_required");
    assert_eq!(
        alice.chat_disappearing(&chat).unwrap(),
        json!({"seconds":0,"can_change":true})
    );
    alice.set_chat_disappearing(&chat, 3600).unwrap();
    assert_eq!(bob.chat_disappearing(&chat).unwrap()["seconds"], 3600);
    // Bob's message follows the admin's setting.
    let sent = bob.send_chat(&chat, "hi all").unwrap();
    assert_eq!(kept(&s, "chat_messages", &field(&sent, "id")), 3600);
    assert_eq!(timer_lines(&bob.history(&chat).unwrap()), [3600]);
}
