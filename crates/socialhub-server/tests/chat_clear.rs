//! "Clear chat" for everyone (docs/specs/chat-clear.md) against the real server: one member
//! clears, and every device of every member (online, offline until later, or signed in fresh)
//! drops the messages up to the clear line for good; messages after it stay; the server deletes
//! the ciphertext and media it held for them; the clear line wakes no reply reminder and does
//! not bring back a chat someone deleted.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;

/// What a device shows: texts, and `cleared` for the clear line.
fn shown(client: &mut Sdk, chat: &str) -> Vec<String> {
    lines(&client.history(chat).unwrap())
}
fn lines(history: &Value) -> Vec<String> {
    history
        .as_array()
        .unwrap()
        .iter()
        .map(|m| match m["body"]["system"]["type"].as_str() {
            Some(kind) => kind.to_owned(),
            None => m["body"]["text"].as_str().unwrap_or("").to_owned(),
        })
        .collect()
}
fn waiting(client: &mut Sdk, chat: &str) -> Option<String> {
    let chats = client.get("/chats").unwrap();
    let row = chats["chats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["id"] == chat)
        .cloned()?;
    row["waiting_since"].as_str().map(str::to_owned)
}
fn listed(client: &mut Sdk, chat: &str) -> bool {
    client.chat_list().unwrap()["chats"]
        .as_array()
        .unwrap()
        .iter()
        .any(|c| c["id"] == chat)
}

#[test]
fn clearing_a_chat_removes_it_for_everyone_on_every_device_and_on_the_server() {
    let s = System::new();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    // Alice's phone reads the chat, then goes offline until after the clear.
    let mut phone = s.client();
    sign_in(&mut phone, &email(&s, "alice"), PASSWORD).unwrap();

    alice.send_chat(&chat, "one").unwrap();
    bob.send_chat(&chat, "two").unwrap();
    let pdf = [b"%PDF-1.7\n".to_vec(), vec![7u8; 4000]].concat();
    let manifest = bob
        .prepare_media(&mut MemorySource(&pdf), "chat_file", Some(&chat), None)
        .unwrap();
    bob.upload_media(&manifest, &mut MemorySource(&pdf))
        .unwrap();
    let object = manifest["object_id"].as_str().unwrap().to_owned();
    bob.send_chat_media(
        &chat,
        "the plan",
        vec![json!({"kind":"file","filename":"Plan.pdf","mime":"application/pdf","size":manifest["size"],"file":manifest})],
    )
    .unwrap();
    for device in [&mut alice, &mut phone] {
        assert_eq!(shown(device, &chat), ["one", "two", "the plan"]);
    }
    assert!(waiting(&mut alice, &chat).is_some(), "bob wrote last");

    // Bob clears the chat for everyone.
    let cleared = bob.clear_chat_for_everyone(&chat).unwrap();
    let through = cleared["through"].as_u64().unwrap();
    assert_eq!(cleared["cleared"], true);
    assert_eq!(lines(&bob.local_chat_history(&chat)), ["cleared"]);
    // Alice writes after the clear: that stays.
    alice.send_chat(&chat, "after").unwrap();
    for device in [&mut alice, &mut bob] {
        assert_eq!(shown(device, &chat), ["cleared", "after"]);
    }
    // The phone still has its old copy offline; once it is back it drops it.
    assert_eq!(
        lines(&phone.local_chat_history(&chat)),
        ["one", "two", "the plan"]
    );
    assert_eq!(shown(&mut phone, &chat), ["cleared", "after"]);
    assert_eq!(
        lines(&phone.local_chat_history(&chat)),
        ["cleared", "after"]
    );
    // A device signed in fresh never sees the old messages either.
    let mut laptop = s.client();
    sign_in(&mut laptop, &email(&s, "bob"), PASSWORD).unwrap();
    assert_eq!(shown(&mut laptop, &chat), ["cleared", "after"]);
    // The clear line is not a message waiting for a reply.
    assert!(waiting(&mut bob, &chat).is_some(), "alice's 'after' waits");
    bob.send_chat(&chat, "ok").unwrap();
    assert!(waiting(&mut alice, &chat).is_some());
    alice.send_chat(&chat, "👍").unwrap();
    // Nothing reappears from a later sync either.
    for device in [&mut alice, &mut bob, &mut phone] {
        device.sync_chat(&chat).unwrap();
        assert_eq!(shown(device, &chat), ["cleared", "after", "ok", "👍"]);
    }

    // The server kept no ciphertext of the cleared messages, and the file is gone.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM chat_messages WHERE conversation_id='{chat}' AND kind='application' AND sequence<={through}"
        )),
        0
    );
    assert!(
        s.count(&format!(
        "SELECT count(*) FROM chat_messages WHERE conversation_id='{chat}' AND kind<>'application'"
    )) > 0,
        "commits and welcomes stay"
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM media_objects WHERE id='{object}' AND expires_at<=now()"
        )),
        1
    );
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM media_objects WHERE id='{object}' AND status='expired'"
        )),
        1
    );
    // A second clear removes the first clear line and everything since, for everyone.
    let again = alice.clear_chat_for_everyone(&chat).unwrap();
    assert_eq!(again["cleared"], true);
    assert_eq!(shown(&mut bob, &chat), ["cleared"]);
}

#[test]
fn a_clear_never_brings_back_a_deleted_chat_and_works_in_groups() {
    // Group names are checked by moderation; the mock passes them.
    let s = System::configured(|s| s.moderation.provider = "mock".into());
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    for c in [&mut bob, &mut carol] {
        connect(&mut alice, c);
        c.publish_device().unwrap();
    }
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    bob.send_chat(&chat, "hi").unwrap();
    alice.delete_chat(&chat).unwrap();
    assert!(!listed(&mut alice, &chat));
    // Bob clears: Alice's deleted chat stays deleted, with no reminder.
    bob.clear_chat_for_everyone(&chat).unwrap();
    assert!(!listed(&mut alice, &chat));
    assert!(waiting(&mut alice, &chat).is_none());
    // A real new message brings it back with only that message after the clear line.
    bob.send_chat(&chat, "lunch?").unwrap();
    assert!(listed(&mut alice, &chat));
    assert_eq!(shown(&mut alice, &chat), ["lunch?"]);

    // Groups: any member clears for everyone (for now; docs/specs/chat-clear.md "Groups").
    let group = alice
        .create_group("Supper club", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    bob.sync_chat(&group).unwrap();
    carol.sync_chat(&group).unwrap();
    alice.send_chat(&group, "bread?").unwrap();
    bob.send_chat(&group, "yes").unwrap();
    carol.clear_chat_for_everyone(&group).unwrap();
    bob.send_chat(&group, "and wine").unwrap();
    for member in [&mut alice, &mut bob, &mut carol] {
        let shown: Vec<String> = shown(member, &group)
            .into_iter()
            .filter(|line| line == "cleared" || !line.is_empty() && line != "created")
            .collect();
        assert_eq!(shown, ["cleared", "and wine"]);
    }
}
