//! Space and event mentions in chats (docs/specs/chat-mentions.md) against the real server:
//! the snapshot (id, name, date or area) travels inside the encrypted message, recipients in
//! one-to-one and group chats read it back, the server stores none of it, and an edit that
//! removes "@Name" drops that mention.
mod common;
use common::*;
use serde_json::{json, Value};

fn last(client: &mut Sdk, chat: &str) -> Value {
    client
        .history(chat)
        .unwrap()
        .as_array()
        .unwrap()
        .last()
        .unwrap()
        .clone()
}

#[test]
fn mentions_travel_encrypted_in_direct_and_group_chats() {
    use socialhub_client_core::chat_messages::MessageAction;

    // Group names go through the moderation check; the mock provider answers it.
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bobby", true);
    let mut carol = s.user("carol", true);
    for reader in [&mut bob, &mut carol] {
        connect(&mut alice, reader);
        reader.publish_device().unwrap();
    }
    let bob_id = id(&bob.account);
    let space = format!("space-{}", uuid::Uuid::new_v4().simple());
    let event = format!("event-{}", uuid::Uuid::new_v4().simple());
    let mentions = json!([
        {"kind":"space","id":space,"name":"Zebra Repair Corner","area":"Kreuzberg"},
        {"kind":"event","id":event,"name":"Quiet Lantern Walk","starts_at":"2026-12-11T18:00:00Z"},
        {"kind":"space","id":"left-out","name":"Not In Text"},
    ]);

    // One-to-one.
    let direct = alice.create_chat(std::slice::from_ref(&bob_id)).unwrap();
    bob.sync_chat(&direct).unwrap();
    alice
        .send_chat_text(
            &direct,
            "Come by @Zebra Repair Corner before @Quiet Lantern Walk",
            None,
            &Value::Null,
            &mentions,
        )
        .unwrap();
    bob.sync_chat(&direct).unwrap();
    let received = last(&mut bob, &direct);
    let sent = received["body"]["mentions"].as_array().unwrap();
    assert_eq!(sent.len(), 2, "{received}");
    assert_eq!(sent[0]["id"], space.as_str());
    assert_eq!(sent[0]["area"], "Kreuzberg");
    assert_eq!(sent[1]["kind"], "event");
    assert_eq!(sent[1]["starts_at"], "2026-12-11T18:00:00Z");

    // Group chat, as a reply.
    alice.publish_device().unwrap();
    let group = alice
        .create_group("Weekend", &[bob_id.clone(), id(&carol.account)], None)
        .unwrap();
    bob.sync_chat(&group).unwrap();
    carol.sync_chat(&group).unwrap();
    let first = field(&alice.send_chat(&group, "Plans?").unwrap(), "id");
    let reply = field(
        &alice
            .send_chat_text(
                &group,
                "Try @Zebra Repair Corner",
                Some(&first),
                &Value::Null,
                &mentions,
            )
            .unwrap(),
        "id",
    );
    carol.sync_chat(&group).unwrap();
    let received = last(&mut carol, &group);
    assert_eq!(received["body"]["reply_to"], first.as_str());
    assert_eq!(received["body"]["mentions"][0]["id"], space.as_str());
    assert_eq!(received["body"]["mentions"].as_array().unwrap().len(), 1);

    // The server never sees who mentioned what.
    let stored = s
        .json("SELECT coalesce(json_agg(t),'[]'::json) FROM chat_messages t")
        .to_string();
    for secret in [
        space.as_str(),
        event.as_str(),
        "Zebra Repair Corner",
        "Kreuzberg",
    ] {
        assert!(!stored.contains(secret), "{secret} stored in plaintext");
    }

    // The edit keeps the body; the text no longer names the space.
    alice
        .message_action(
            &group,
            MessageAction::Edit {
                message: reply.clone(),
                text: "Never mind".into(),
            },
        )
        .unwrap();
    carol.sync_chat(&group).unwrap();
    let edited = carol
        .history(&group)
        .unwrap()
        .as_array()
        .unwrap()
        .iter()
        .find(|m| m["id"] == reply.as_str())
        .cloned()
        .unwrap();
    assert_eq!(edited["body"]["text"], "Never mind");
    assert!(socialhub_client_core::mentions::attached_to(
        edited["body"]["text"].as_str().unwrap(),
        &edited["body"]["mentions"]
    )
    .is_empty());
}
