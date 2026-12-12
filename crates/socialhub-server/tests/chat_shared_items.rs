//! Posts, events and spaces shared into a chat (docs/specs/chat-shared-items.md), against the
//! real server: the reference travels only inside the encrypted message, the recipient's card
//! follows the post (edits, deletion) and says nothing of a post the recipient may not see.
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
fn shared_posts_travel_encrypted_and_follow_the_post() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bobby", true);
    let mut dave = s.user("daveo", true);
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let bob_id = id(&bob.account);

    let public = id(&alice
        .post("Lantern walk tonight by the river", "public", None)
        .unwrap());
    let met = id(&alice.post("Only for people I met", "met", None).unwrap());
    let close = id(&alice.post("Close friends only", "close", None).unwrap());

    let chat = alice.create_chat(std::slice::from_ref(&bob_id)).unwrap();
    bob.sync_chat(&chat).unwrap();
    let link = format!("https://app.example.org/p/{public}");
    alice
        .send_chat_text_shared(
            &chat,
            &link,
            None,
            &Value::Null,
            &Value::Null,
            &json!({"kind":"post","id":public,"audience":"public","author":"alice",
                "text":"Lantern walk tonight by the river","media_count":0}),
        )
        .unwrap();
    // A close-friends post shared by its author: the snapshot carries no content.
    alice
        .send_chat_text_shared(
            &chat,
            &format!("https://app.example.org/p/{close}"),
            None,
            &Value::Null,
            &Value::Null,
            &json!({"kind":"post","id":close,"audience":"close","author":"alice",
                "text":"Close friends only","location":"Home"}),
        )
        .unwrap();
    alice
        .send_chat_text_shared(
            &chat,
            "https://app.example.org/?panel=space:sp-garden#spaces",
            None,
            &Value::Null,
            &Value::Null,
            &json!({"kind":"space","id":"sp-garden","name":"Quiet Garden","area":"Mitte"}),
        )
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    let history = bob.history(&chat).unwrap();
    let rows = history.as_array().unwrap();
    let shared: Vec<&Value> = rows.iter().map(|m| &m["body"]["shared"]).collect();
    let n = shared.len();
    assert_eq!(shared[n - 3]["id"], public.as_str());
    assert_eq!(shared[n - 3]["text"], "Lantern walk tonight by the river");
    assert_eq!(shared[n - 2]["audience"], "close");
    assert!(shared[n - 2].get("text").is_none(), "{}", shared[n - 2]);
    assert!(shared[n - 2].get("location").is_none());
    assert_eq!(shared[n - 1]["name"], "Quiet Garden");
    assert_eq!(last(&mut bob, &chat)["body"]["shared"]["kind"], "space");

    // Nothing of the reference reaches the server in plaintext.
    let stored = s
        .json("SELECT coalesce(json_agg(t),'[]'::json) FROM chat_messages t")
        .to_string();
    for secret in [public.as_str(), close.as_str(), "Quiet Garden", "sp-garden"] {
        assert!(!stored.contains(secret), "{secret} stored in plaintext");
    }

    // The recipient's card: public and met posts open, the close-friends post doesn't.
    let card = bob.shared_post(&public).unwrap();
    assert_eq!(card["state"], "available", "{card}");
    assert_eq!(card["post"]["text"], "Lantern walk tonight by the river");
    assert_eq!(bob.shared_post(&met).unwrap()["state"], "available");
    assert_eq!(bob.shared_post(&close).unwrap()["state"], "unavailable");
    // Someone outside the audience (not connected) sees the met post as unavailable.
    assert_eq!(dave.shared_post(&met).unwrap()["state"], "unavailable");
    assert_eq!(
        dave.shared_post("00000000-0000-4000-8000-000000000000")
            .unwrap()["state"],
        "unavailable"
    );

    // Deleted: the tombstone holds only the opaque id and the time, and goes after 30 days.
    alice.delete_post(&public).unwrap();
    alice.delete_post(&met).unwrap();
    assert_eq!(bob.shared_post(&public).unwrap()["state"], "deleted");
    assert_eq!(bob.shared_post(&met).unwrap()["state"], "deleted");
    assert_eq!(
        s.json("SELECT to_jsonb(t) - 'deleted_at' FROM post_tombstones t LIMIT 1")
            .as_object()
            .unwrap()
            .len(),
        1,
        "a tombstone is the id and the time only"
    );
    s.sql("UPDATE post_tombstones SET deleted_at=now()-interval '31 days'");
    s.maintain();
    assert_eq!(s.count("SELECT count(*) FROM post_tombstones"), 0);
    assert_eq!(bob.shared_post(&public).unwrap()["state"], "unavailable");
}
