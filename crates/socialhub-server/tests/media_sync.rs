//! Media sync (docs/specs/media-sync.md) through the bridge ops the apps call: the server keeps a
//! chat object only until every counting device has it (an offline device holds it back, a
//! web-only member keeps it for 30 days), a device that lost a file gets a fresh copy from the
//! account's other device, and a new device receives the local history from an existing one.
//! The bytes are generated here.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;

fn system() -> System {
    System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    core.call(op, &args, None)
        .unwrap_or_else(|e| panic!("{op}: {e:#}"))
}

fn account(s: &System, name: &str) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    let address = email(s, name);
    let sent = ok(&mut core, "email_code", json!({"email":address}));
    let id = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&id);
    ok(
        &mut core,
        "signup",
        json!({"email":address,"username":name,"password":PASSWORD,"verification_id":id,"code":code}),
    );
    core
}

/// `peer` scans `owner`'s code, `owner` accepts; returns `peer`'s account id.
fn connect(owner: &mut AppleCore, peer: &mut AppleCore) -> String {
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
    ok(peer, "status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned()
}

/// A new device of `phone`'s account, paired by QR.
fn pair(s: &System, phone: &mut AppleCore) -> AppleCore {
    let mut device = AppleCore::new(&s.base).unwrap();
    let started = ok(&mut device, "pairing_start", json!({}));
    let url = started["url"].as_str().unwrap();
    let fragment = url.split_once('#').unwrap().1;
    let field = |name: &str| -> String {
        fragment
            .split('&')
            .find_map(|kv| kv.strip_prefix(&format!("{name}=")))
            .unwrap()
            .replace("%3A", ":")
    };
    let link =
        json!({"pair_id":field("pair_id"),"receiving_public_key":field("receiving_public_key")});
    ok(phone, "pairing_approve", link);
    assert_eq!(ok(&mut device, "pairing_poll", json!({}))["approved"], true);
    ok(
        &mut device,
        "pairing_finish",
        json!({"password":"second device password 2026 long enough"}),
    );
    device
}

/// A voice message as the apps send it; returns the message id.
fn send_voice(core: &mut AppleCore, chat: &str, audio: &[u8]) -> String {
    let begun = core
        .call(
            "media_begin",
            &json!({"chat":chat,"file":true}),
            Some(audio),
        )
        .unwrap_or_else(|e| panic!("media_begin: {e:#}"));
    let handle = begun["handle"].as_str().unwrap().to_owned();
    let mut done = 0;
    loop {
        let part = ok(
            core,
            "media_upload_part",
            json!({"handle":handle,"first":done,"count":2}),
        );
        done = part["done"].as_u64().unwrap();
        if part["complete"] == true {
            break;
        }
    }
    let sent = ok(
        core,
        "chat_send_media",
        json!({"id":chat,"text":"","reply_to":null,"media":[{
            "handle":handle,"kind":"audio","duration":3.0,
            "waveform":[1,2,3],"mime":"audio/mp4","filename":"Voice message.m4a"}]}),
    );
    sent["id"].as_str().unwrap().to_owned()
}

fn audio(seed: u32) -> Vec<u8> {
    let mut v = b"\x00\x00\x00\x1cftypM4A \x00\x00\x00\x00M4A mp42isom".to_vec();
    v.extend((0..60_000u32).map(|i| ((i ^ seed).wrapping_mul(2_654_435_761) >> 13) as u8));
    v
}

fn chat_with(owner: &mut AppleCore, peer: &str) -> String {
    ok(owner, "chat_create", json!({"peer_id":peer}))["id"]
        .as_str()
        .unwrap()
        .to_owned()
}

/// Objects of one chat still on the server.
fn live(s: &System, chat: &str) -> i64 {
    s.count(&format!(
        "SELECT count(*) FROM media_objects WHERE conversation_id='{chat}' AND status='ready' AND expires_at>now()"
    ))
}

/// Past the 10-minute grace, then one worker pass.
fn settle(s: &System) {
    s.sql("UPDATE media_objects SET completed_at=completed_at-interval '1 hour'");
    // Devices keep counting for objects uploaded after they registered.
    s.sql("UPDATE media_devices SET first_seen=first_seen-interval '1 hour'");
    s.maintain();
}

#[test]
fn the_server_keeps_chat_media_until_every_device_has_it() {
    let s = system();
    let mut ari = account(&s, "ari_sync");
    let mut bo = account(&s, "bo_sync");
    let bo_id = connect(&mut ari, &mut bo);
    let chat = chat_with(&mut ari, &bo_id);
    ok(&mut ari, "chat_send", json!({"id":chat,"text":"hi"}));
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    // Ari's Mac, paired before the message (it is a counting device for it).
    let mut mac = pair(&s, &mut ari);
    for core in [&mut ari, &mut bo, &mut mac] {
        let seen = ok(core, "media_device_seen", json!({"native":true}));
        assert_eq!(seen["native"], true, "{seen}");
        assert_eq!(seen["retention_days"], 30);
    }
    let bytes = audio(1);
    let message = send_voice(&mut ari, &chat, &bytes);
    // Thirty days at most (was seven).
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM media_objects WHERE conversation_id='{chat}' AND expires_at > now() + interval '29 days'"
        )),
        1
    );
    settle(&s);
    assert_eq!(live(&s, &chat), 1, "nobody has it yet");

    // Bo's phone downloads on arrival and acknowledges.
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    assert_eq!(bo.chat_media(&chat, &message, 0, "full").unwrap(), bytes);
    assert_eq!(
        ok(
            &mut bo,
            "media_ack",
            json!({"chat":chat,"message":message,"index":0})
        )["acked"],
        1
    );
    settle(&s);
    assert_eq!(live(&s, &chat), 1, "the Mac (offline) holds it back");

    // The Mac comes online, fetches and acknowledges: the server copy goes.
    assert_eq!(mac.chat_media(&chat, &message, 0, "full").unwrap(), bytes);
    ok(
        &mut mac,
        "media_ack",
        json!({"chat":chat,"message":message,"index":0}),
    );
    settle(&s);
    assert_eq!(live(&s, &chat), 0, "every device has it: deleted");

    // A device that lost it: not "expired" for good, the other device refills it.
    let mut ipad = pair(&s, &mut ari);
    ok(&mut ipad, "media_device_seen", json!({"native":true}));
    let gone = ipad.chat_media(&chat, &message, 0, "full").unwrap_err();
    assert!(gone.to_string().contains("410"), "{gone:#}");
    ok(
        &mut ipad,
        "media_request",
        json!({"items":[{"chat":chat,"message":message,"index":0}]}),
    );
    assert_eq!(
        ok(
            &mut ipad,
            "media_requested",
            json!({"chat":chat,"message":message,"index":0})
        )["requested"],
        true
    );
    // Bo never sees the account's own requests (they are sealed account records).
    let asks = ok(&mut mac, "media_requests", json!({}));
    let ask = asks
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["message"] == message.as_str())
        .unwrap_or_else(|| panic!("{asks}"))
        .clone();
    assert_eq!(ask["kind"], "audio");
    // The phone also has it; the Mac answers first.
    let refill = mac
        .call(
            "media_refill",
            &json!({"to_device":ask["from_device"],"chat":chat,"message":message,"index":0,"part":"full"}),
            Some(&bytes),
        )
        .unwrap_or_else(|e| panic!("media_refill: {e:#}"));
    assert_eq!(refill["objects"].as_array().unwrap().len(), 1);
    // Answered once: the phone no longer sees it.
    let left = ok(&mut ari, "media_requests", json!({}));
    assert!(
        !left
            .as_array()
            .unwrap()
            .iter()
            .any(|r| r["message"] == message.as_str()),
        "{left}"
    );
    let applied = ok(&mut ipad, "media_refills_apply", json!({}));
    assert_eq!(applied.as_array().unwrap().len(), 1, "{applied}");
    assert_eq!(ipad.chat_media(&chat, &message, 0, "full").unwrap(), bytes);
    assert_eq!(
        ok(
            &mut ipad,
            "media_requested",
            json!({"chat":chat,"message":message,"index":0})
        )["requested"],
        false
    );
    // The copy was for the iPad only: its acknowledgement alone removes it.
    assert_eq!(live(&s, &chat), 1);
    ok(
        &mut ipad,
        "media_ack",
        json!({"chat":chat,"message":message,"index":0}),
    );
    settle(&s);
    assert_eq!(live(&s, &chat), 0);

    // The server stored only ciphertext and object ids for all this.
    assert_eq!(
        s.count("SELECT count(*) FROM encrypted_records WHERE purpose IN ('media_request','media_refill') AND envelope::text LIKE '%Voice message%'"),
        0
    );
}

#[test]
fn a_web_only_member_keeps_the_server_copy_for_thirty_days() {
    let s = system();
    let mut ari = account(&s, "ari_web");
    let mut cy = account(&s, "cy_web");
    let cy_id = connect(&mut ari, &mut cy);
    let chat = chat_with(&mut ari, &cy_id);
    ok(&mut ari, "chat_send", json!({"id":chat,"text":"hi"}));
    ok(&mut ari, "media_device_seen", json!({"native":true}));
    // Cy only uses the browser: never a counting device.
    let web = ok(&mut cy, "media_device_seen", json!({"native":false}));
    assert_eq!(web["native"], false, "{web}");
    let message = send_voice(&mut ari, &chat, &audio(2));
    ok(&mut cy, "chat_messages", json!({"id":chat}));
    assert!(cy.chat_media(&chat, &message, 0, "full").is_ok());
    settle(&s);
    assert_eq!(live(&s, &chat), 1, "kept for the web-only member");
    // At the latest after 30 days it goes.
    s.sql(
        "UPDATE media_objects SET expires_at=now()-interval '1 minute' WHERE purpose='chat_file'",
    );
    s.maintain();
    assert_eq!(live(&s, &chat), 0);
}

#[test]
fn a_new_device_receives_history_and_media_from_an_existing_one() {
    let s = system();
    let mut ari = account(&s, "ari_move");
    let mut bo = account(&s, "bo_move");
    let bo_id = connect(&mut ari, &mut bo);
    let chat = chat_with(&mut ari, &bo_id);
    ok(
        &mut ari,
        "chat_send",
        json!({"id":chat,"text":"before the new phone"}),
    );
    let bytes = audio(3);
    let message = send_voice(&mut ari, &chat, &bytes);
    ok(&mut ari, "chat_messages", json!({"id":chat}));
    ok(&mut ari, "media_device_seen", json!({"native":true}));
    // The server copy is gone (every device had it, or 30 days passed).
    s.sql(
        "UPDATE media_objects SET expires_at=now()-interval '1 minute' WHERE purpose='chat_file'",
    );
    s.maintain();

    let mut phone = pair(&s, &mut ari);
    ok(&mut phone, "media_device_seen", json!({"native":true}));
    ok(&mut phone, "chats", json!({}));
    ok(&mut phone, "chat_messages", json!({"id":chat}));
    let started = ok(&mut phone, "media_transfer_start", json!({"have":[]}));
    assert_eq!(started["active"], true, "{started}");
    assert_eq!(started["total"], 1, "{started}");
    assert_eq!(started["received"], 0);
    // Starting again (an interrupted app) changes nothing.
    assert_eq!(
        ok(&mut phone, "media_transfer_start", json!({"have":[]}))["id"],
        started["id"]
    );

    // History moves only after the user approves it on the old phone (docs/specs/chat-history.md).
    let asked = ok(&mut phone, "history_transfer_request", json!({}));
    let waiting = ok(&mut ari, "history_transfer_requests", json!({}));
    assert_eq!(waiting[0]["code"], asked["code"], "{waiting}");
    ok(
        &mut ari,
        "history_transfer_approve",
        json!({"id":asked["id"]}),
    );
    // The file comes from the old phone's storage in the background.
    for ask in ok(&mut ari, "media_requests", json!({}))
        .as_array()
        .unwrap()
    {
        ari.call(
            "media_refill",
            &json!({"to_device":ask["from_device"],"chat":ask["chat"],"message":ask["message"],"index":ask["index"],"part":"full"}),
            Some(&bytes),
        )
        .unwrap();
    }
    let imported = ok(&mut phone, "history_transfer_import", json!({}));
    assert_eq!(imported["status"], "imported", "{imported}");
    ok(&mut phone, "history_transfer_complete", json!({}));
    ok(&mut phone, "media_refills_apply", json!({}));
    let status = ok(&mut phone, "media_transfer_status", json!({"have":[]}));
    assert_eq!(status["received"], 1, "{status}");
    assert_eq!(status["history"], "transfer", "{status}");
    assert_eq!(status["active"], false, "{status}");
    assert_eq!(phone.chat_media(&chat, &message, 0, "full").unwrap(), bytes);
    let items = ok(&mut phone, "media_items", json!({"chat":chat}));
    assert_eq!(items.as_array().unwrap().len(), 1, "{items}");
    ok(&mut phone, "media_transfer_finish", json!({}));
    assert_eq!(
        ok(&mut phone, "media_transfer_status", json!({"have":[]}))["active"],
        false
    );
}

#[test]
fn policy_op_matches_the_defaults() {
    let s = system();
    let mut core = AppleCore::new(&s.base).unwrap();
    let p = |core: &mut AppleCore, kind: &str, size: u64, network: &str, known: bool| {
        ok(
            core,
            "media_policy",
            json!({"kind":kind,"size":size,"network":network,"known":known}),
        )["policy"]
            .as_str()
            .unwrap()
            .to_owned()
    };
    assert_eq!(p(&mut core, "pdf_preview", 0, "cellular", true), "auto");
    assert_eq!(p(&mut core, "pdf_preview", 0, "wifi", false), "tap");
    assert_eq!(p(&mut core, "pdf_preview", 0, "offline", true), "tap");
    assert_eq!(p(&mut core, "image", 1000, "cellular", true), "auto");
    assert_eq!(p(&mut core, "video", 1000, "cellular", true), "tap");
    assert_eq!(p(&mut core, "video", 1000, "wifi", true), "auto");
    assert_eq!(p(&mut core, "image", 1000, "wifi", false), "tap");
    assert_eq!(
        p(&mut core, "video", 200 * 1024 * 1024, "wifi", true),
        "tap"
    );
}

fn ack(core: &mut AppleCore, chat: &str, message: &str) -> i64 {
    ok(
        core,
        "media_ack",
        json!({"chat":chat,"message":message,"index":0}),
    )["acked"]
        .as_i64()
        .unwrap()
}

#[test]
fn a_guest_phone_counts_like_any_device() {
    let s = system();
    let mut ari = account(&s, "ari_guest");
    let mut gia = AppleCore::new(&s.base).unwrap();
    ok(&mut gia, "guest_start", json!({"username":"gia_guest"}));
    ok(&mut gia, "guest_connect", json!({}));
    let gia_id = connect(&mut ari, &mut gia);
    let chat = chat_with(&mut ari, &gia_id);
    ok(&mut ari, "chat_send", json!({"id":chat,"text":"hi"}));
    ok(&mut gia, "chat_messages", json!({"id":chat}));
    for core in [&mut ari, &mut gia] {
        ok(core, "media_device_seen", json!({"native":true}));
    }
    let bytes = audio(3);
    let message = send_voice(&mut ari, &chat, &bytes);
    ok(&mut gia, "chat_messages", json!({"id":chat}));
    settle(&s);
    assert_eq!(live(&s, &chat), 1, "the guest doesn't have it yet");
    assert_eq!(gia.chat_media(&chat, &message, 0, "full").unwrap(), bytes);
    settle(&s);
    assert_eq!(live(&s, &chat), 1, "downloading alone deletes nothing");
    assert_eq!(ack(&mut gia, &chat, &message), 1);
    settle(&s);
    assert_eq!(live(&s, &chat), 0);
}

#[test]
fn someone_who_joins_a_group_later_keeps_undelivered_files_on_the_server() {
    let s = system();
    let mut ari = account(&s, "ari_late");
    let mut bo = account(&s, "bo_late");
    let mut dee = account(&s, "dee_late");
    let bo_id = connect(&mut ari, &mut bo);
    let dee_id = connect(&mut ari, &mut dee);
    for core in [&mut ari, &mut bo, &mut dee] {
        ok(core, "media_device_seen", json!({"native":true}));
    }
    let chat = ok(
        &mut ari,
        "group_create",
        json!({"name":"Supper club","members":[bo_id]}),
    )["id"]
        .as_str()
        .unwrap()
        .to_owned();
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    let message = send_voice(&mut ari, &chat, &audio(4));
    ok(&mut ari, "group_add", json!({"id":chat,"members":[dee_id]}));
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    assert_eq!(ack(&mut bo, &chat, &message), 1);
    settle(&s);
    assert_eq!(live(&s, &chat), 1, "Dee's phone never confirmed it");
}

#[test]
fn a_device_silent_for_over_a_month_no_longer_holds_a_file_back() {
    let s = system();
    let mut ari = account(&s, "ari_silent");
    let mut bo = account(&s, "bo_silent");
    let bo_id = connect(&mut ari, &mut bo);
    let chat = chat_with(&mut ari, &bo_id);
    ok(&mut ari, "chat_send", json!({"id":chat,"text":"hi"}));
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    let mut mac = pair(&s, &mut ari);
    let mac_id = ok(&mut mac, "status", json!({}))["device_id"]
        .as_str()
        .unwrap()
        .to_owned();
    for core in [&mut ari, &mut bo, &mut mac] {
        ok(core, "media_device_seen", json!({"native":true}));
    }
    let message = send_voice(&mut ari, &chat, &audio(5));
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    ack(&mut bo, &chat, &message);
    settle(&s);
    assert_eq!(live(&s, &chat), 1, "the Mac holds it back");
    s.sql(&format!(
        "UPDATE media_devices SET last_seen=now()-interval '31 days' WHERE device_id='{mac_id}'"
    ));
    settle(&s);
    assert_eq!(live(&s, &chat), 0);
}
