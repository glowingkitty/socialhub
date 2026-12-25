//! PA-2 (docs/specs/privacy-architecture.md): with `privacy_delete_ended`, ending a contact
//! deletes the rows that tied the two together, and nobody loses a message: both keep the chat
//! and its history, also on a device added later, and can connect and write again.
//! Goes through the bridge ops the web and Apple apps call.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;

fn system() -> System {
    System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.privacy_delete_ended = true;
    })
}
fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    core.call(op, &args, None)
        .unwrap_or_else(|e| panic!("{op}: {e:#}"))
}
fn account(s: &System, name: &str) -> (AppleCore, String) {
    let mut core = AppleCore::new(&s.base).unwrap();
    ok(&mut core, "device_platform", json!({"platform":"iphone"}));
    let address = email(s, name);
    let sent = ok(&mut core, "email_code", json!({"email":address}));
    let id = field(&sent, "verification_id");
    let code = mailbox_code(&id);
    ok(
        &mut core,
        "signup",
        json!({"email":address,"username":name,"password":PASSWORD,"verification_id":id,"code":code}),
    );
    let me = field(&ok(&mut core, "status", json!({}))["account"], "id");
    (core, me)
}
fn connect(owner: &mut AppleCore, peer: &mut AppleCore) {
    let code = ok(owner, "connection_code", json!({}));
    ok(peer, "connection_scan", json!({"token":code["token"]}));
    let requests = ok(owner, "connection_requests", json!({}));
    let request = requests
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["direction"] == "incoming")
        .unwrap()
        .clone();
    ok(owner, "connection_accept", json!({"id":request["id"]}));
    ok(peer, "peer_cards_sync", json!({}));
}
fn contacts(core: &mut AppleCore) -> Vec<String> {
    let mut ids: Vec<String> = ok(core, "connections", json!({}))
        .as_array()
        .unwrap()
        .iter()
        .map(|c| field(&c["peer"], "id"))
        .collect();
    ids.sort();
    ids
}
fn texts(core: &mut AppleCore, chat: &str) -> Vec<String> {
    ok(core, "chat_messages", json!({"id":chat,"limit":40}))
        .as_array()
        .unwrap()
        .iter()
        .filter_map(|m| m["text"].as_str().map(str::to_owned))
        .collect()
}
fn lists_chat(core: &mut AppleCore, chat: &str) -> bool {
    ok(core, "chats", json!({}))
        .to_string()
        .contains(&format!("\"{chat}\""))
}
fn pair_rows(s: &System, a: &str, b: &str) -> i64 {
    s.count(&format!(
        "SELECT (SELECT count(*) FROM connections WHERE (owner_id='{a}' AND peer_id='{b}') OR (owner_id='{b}' AND peer_id='{a}'))
              + (SELECT count(*) FROM connection_requests WHERE (sender_id='{a}' AND recipient_id='{b}') OR (sender_id='{b}' AND recipient_id='{a}'))
              + (SELECT count(*) FROM peer_cards WHERE (owner_id='{a}' AND peer_id='{b}') OR (owner_id='{b}' AND peer_id='{a}'))
              + (SELECT count(*) FROM audience_links WHERE (owner_id='{a}' AND peer_id='{b}') OR (owner_id='{b}' AND peer_id='{a}'))
              + (SELECT count(*) FROM audience_grants g JOIN audience_epochs e ON e.id=g.epoch_id
                 WHERE (e.owner_id='{a}' AND g.recipient_id='{b}') OR (e.owner_id='{b}' AND g.recipient_id='{a}'))"
    ))
}

#[test]
fn ended_contact_keeps_the_chat_and_leaves_no_pair_rows() {
    let s = system();
    let (mut ari, ari_id) = account(&s, "ari_ended");
    let (mut bo, bo_id) = account(&s, "bo_ended");
    connect(&mut ari, &mut bo);
    let chat = field(&ok(&mut ari, "chat_create", json!({"peer_id":bo_id})), "id");
    ok(&mut ari, "chat_send", json!({"id":chat,"text":"first"}));
    assert_eq!(texts(&mut bo, &chat), ["first"]);
    ok(&mut bo, "chat_send", json!({"id":chat,"text":"second"}));
    assert_eq!(texts(&mut ari, &chat), ["first", "second"]);
    // One message Bo has not fetched yet when the contact ends.
    ok(
        &mut ari,
        "chat_send",
        json!({"id":chat,"text":"on its way"}),
    );
    assert_eq!(contacts(&mut bo), std::slice::from_ref(&ari_id));
    assert!(pair_rows(&s, &ari_id, &bo_id) > 0);

    ok(&mut ari, "disconnect", json!({"id":bo_id}));
    assert_eq!(pair_rows(&s, &ari_id, &bo_id), 0);

    // Neither sees the other as a contact, and no message is gone.
    let all = ["first", "second", "on its way"];
    assert!(contacts(&mut ari).is_empty());
    assert!(contacts(&mut bo).is_empty());
    for core in [&mut ari, &mut bo] {
        assert!(lists_chat(core, &chat), "the chat left the list");
        assert_eq!(texts(core, &chat), all);
    }

    // They meet again: connected, and the same chat works both ways.
    connect(&mut bo, &mut ari);
    assert_eq!(contacts(&mut ari), [bo_id]);
    assert_eq!(contacts(&mut bo), [ari_id]);
    ok(
        &mut bo,
        "chat_send",
        json!({"id":chat,"text":"hello again"}),
    );
    assert_eq!(
        texts(&mut ari, &chat).last().map(String::as_str),
        Some("hello again")
    );
    ok(&mut ari, "chat_send", json!({"id":chat,"text":"hi"}));
    assert_eq!(texts(&mut bo, &chat).last().map(String::as_str), Some("hi"));
}

/// Blocking deletes the same rows, the block itself keeps working, and the history stays.
#[test]
fn a_block_deletes_the_rows_and_keeps_the_history() {
    let s = system();
    let (mut ari, ari_id) = account(&s, "ari_block");
    let (mut bo, bo_id) = account(&s, "bo_block");
    connect(&mut ari, &mut bo);
    let chat = field(&ok(&mut ari, "chat_create", json!({"peer_id":bo_id})), "id");
    ok(&mut bo, "chat_messages", json!({"id":chat,"limit":40}));
    ok(&mut bo, "chat_send", json!({"id":chat,"text":"kept"}));
    assert_eq!(texts(&mut ari, &chat), ["kept"]);

    ok(&mut ari, "block", json!({"id":bo_id}));
    assert_eq!(pair_rows(&s, &ari_id, &bo_id), 0);
    assert!(contacts(&mut ari).is_empty());
    assert!(contacts(&mut bo).is_empty());
    assert_eq!(texts(&mut ari, &chat), ["kept"]);
    // The block outlives the deleted rows: the blocked person's messages stay away, and the
    // blocker can't write either.
    ok(&mut bo, "chat_send", json!({"id":chat,"text":"hidden"}));
    assert_eq!(texts(&mut ari, &chat), ["kept"]);
    assert!(ari
        .call("chat_send", &json!({"id":chat,"text":"no"}), None)
        .is_err());
}

/// Switching on with people already using the app, and back off: every chat, message and contact
/// stays, whatever was ended before keeps its old rows (deleting those is a separate decision),
/// and contacts ended while it was on can meet again after the way back.
#[test]
fn switching_on_and_back_off_loses_nothing() {
    let mut s = System::configured(|s| s.anonymous_pow_bits = 0);
    let (mut ari, ari_id) = account(&s, "ari_switch");
    let (mut bo, bo_id) = account(&s, "bo_switch");
    let (mut cy, cy_id) = account(&s, "cy_switch");
    let mut chats = vec![];
    for (peer, id) in [(&mut bo, &bo_id), (&mut cy, &cy_id)] {
        connect(&mut ari, peer);
        let chat = field(&ok(&mut ari, "chat_create", json!({"peer_id":id})), "id");
        ok(&mut ari, "chat_send", json!({"id":chat,"text":"before"}));
        assert_eq!(texts(peer, &chat), ["before"]);
        chats.push(chat);
    }
    let (with_bo, with_cy) = (chats[0].clone(), chats[1].clone());
    // Ended before the switch, with a message still on its way.
    ok(&mut ari, "chat_send", json!({"id":with_cy,"text":"late"}));
    ok(&mut ari, "disconnect", json!({"id":cy_id}));
    let old_rows = pair_rows(&s, &ari_id, &cy_id);
    assert!(old_rows > 0);

    s.restart(|settings| settings.privacy_delete_ended = true);
    assert_eq!(contacts(&mut ari), std::slice::from_ref(&bo_id));
    assert_eq!(contacts(&mut bo), std::slice::from_ref(&ari_id));
    assert!(contacts(&mut cy).is_empty());
    assert_eq!(pair_rows(&s, &ari_id, &cy_id), old_rows);
    assert_eq!(texts(&mut cy, &with_cy), ["before", "late"]);
    ok(&mut bo, "chat_send", json!({"id":with_bo,"text":"during"}));
    assert_eq!(texts(&mut ari, &with_bo), ["before", "during"]);
    ok(&mut ari, "disconnect", json!({"id":bo_id}));
    assert_eq!(pair_rows(&s, &ari_id, &bo_id), 0);

    s.restart(|settings| settings.privacy_delete_ended = false);
    assert!(contacts(&mut ari).is_empty());
    assert!(contacts(&mut bo).is_empty());
    // A second scan of the very same code answers with the first request: wait for the next one.
    std::thread::sleep(std::time::Duration::from_secs(26));
    for (core, chat, all) in [
        (&mut bo, &with_bo, ["before", "during"]),
        (&mut cy, &with_cy, ["before", "late"]),
    ] {
        assert!(lists_chat(core, chat));
        assert_eq!(texts(core, chat), all);
        assert_eq!(texts(&mut ari, chat), all);
        connect(&mut ari, core);
        ok(core, "chat_send", json!({"id":chat,"text":"after"}));
        assert_eq!(
            texts(&mut ari, chat).last().map(String::as_str),
            Some("after")
        );
    }
    let mut both = vec![bo_id, cy_id];
    both.sort();
    assert_eq!(contacts(&mut ari), both);
}
