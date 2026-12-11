//! Device-owned chat history (docs/specs/chat-history.md) through the bridge ops the apps call:
//! per-device deliveries and acknowledgements, the non-destructive migration (legacy rows and
//! web-only accounts keep their ordinary expiry), encrypted local and cloud backups restored on
//! another device, and the approved new-device transfer. All content is generated here.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;

fn system(early: bool) -> System {
    System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.chat_relay_early_delete = early;
    })
}

fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    core.call(op, &args, None)
        .unwrap_or_else(|e| panic!("{op}: {e:#}"))
}

fn err(core: &mut AppleCore, op: &str, args: Value) -> String {
    format!("{:#}", core.call(op, &args, None).unwrap_err())
}

/// A core that reports itself as the iPhone app, like the app does at launch (without it a
/// device counts as unknown, which is treated like a browser).
fn iphone(s: &System) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    ok(&mut core, "device_platform", json!({"platform":"iphone"}));
    core
}

fn account(s: &System, name: &str) -> AppleCore {
    let mut core = iphone(s);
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

fn account_id(core: &mut AppleCore) -> String {
    ok(core, "status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned()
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
    account_id(peer)
}

/// A new device of `phone`'s account, paired by QR.
fn pair(s: &System, phone: &mut AppleCore) -> AppleCore {
    let mut device = iphone(s);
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

/// Ari and Bo with a 1:1 chat; returns (ari, bo, chat).
fn pair_of_friends(s: &System, tag: &str) -> (AppleCore, AppleCore, String) {
    let mut ari = account(s, &format!("ari_{tag}"));
    let mut bo = account(s, &format!("bo_{tag}"));
    let bo_id = connect(&mut ari, &mut bo);
    let chat = ok(&mut ari, "chat_create", json!({"peer_id":bo_id}))["id"]
        .as_str()
        .unwrap()
        .to_owned();
    (ari, bo, chat)
}

fn send(core: &mut AppleCore, chat: &str, text: &str) -> String {
    ok(core, "chat_send", json!({"id":chat,"text":text}))["id"]
        .as_str()
        .unwrap()
        .to_owned()
}

fn texts(core: &mut AppleCore, chat: &str) -> Vec<String> {
    let listed = ok(core, "chat_messages", json!({"id":chat,"local":true}));
    listed
        .as_array()
        .or(listed["messages"].as_array())
        .unwrap()
        .iter()
        .filter_map(|m| m["text"].as_str().or(m["body"]["text"].as_str()))
        .map(str::to_owned)
        .collect()
}

fn on_server(s: &System, message: &str) -> i64 {
    s.count(&format!(
        "SELECT count(*) FROM chat_messages WHERE id='{message}' AND expires_at>now()"
    ))
}

/// Past the grace period, then one worker pass.
fn settle(s: &System) {
    s.sql("UPDATE chat_messages SET created_at=created_at-interval '1 hour'");
    s.maintain();
}

#[test]
fn deliveries_end_early_only_after_durable_acks_and_a_native_copy() {
    let s = system(true);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "relay");
    let first = send(&mut ari, &chat, "stored on both phones");
    // The sender's device has it already; Bo's device is waiting.
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM chat_deliveries WHERE message_id='{first}' AND acked_at IS NOT NULL")),
        1
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM chat_deliveries WHERE message_id='{first}' AND acked_at IS NULL"
        )),
        1
    );
    // Reading stores it in the journal, but the ack waits for the platform's commit.
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM chat_deliveries WHERE message_id='{first}' AND acked_at IS NULL"
        )),
        1,
        "no ack before the journal commit"
    );
    assert_eq!(ok(&mut bo, "relay_ack_pending", json!({})), json!(true));
    assert!(
        ok(&mut bo, "relay_ack", json!({}))["acked"]
            .as_u64()
            .unwrap()
            >= 1
    );
    assert_eq!(ok(&mut bo, "relay_ack_pending", json!({})), json!(false));
    // An ack again is harmless.
    assert_eq!(ok(&mut bo, "relay_ack", json!({}))["acked"], 0);
    settle(&s);
    assert_eq!(
        on_server(&s, &first),
        0,
        "both copies native: the relay copy ends"
    );
    // Metadata outlives the packet: Bo's chat still shows it waits for a reply.
    let chats = ok(&mut bo, "chats", json!({}));
    let listed = chats["chats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["id"] == chat.as_str())
        .unwrap()
        .clone();
    assert!(listed["waiting_since"].is_string(), "{listed}");

    // Bo now only has a browser: the copy stays until Bo owns a backup.
    let bo_id = account_id(&mut bo);
    s.sql(&format!(
        "UPDATE account_devices SET platform='web/linux' WHERE account_id='{bo_id}'"
    ));
    let second = send(&mut ari, &chat, "only in a browser");
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    ok(&mut bo, "relay_ack", json!({}));
    settle(&s);
    assert_eq!(
        on_server(&s, &second),
        1,
        "a browser copy alone never ends it"
    );
    // Regression (Codex review, 11 Dec 2026): a newer backup made on another device that never
    // stored this message (empty or partial), saved locally and in the cloud, must not end it.
    // Backups don't count at all until they can prove exactly which messages they hold.
    let mut fresh = pair(&s, &mut bo);
    ok(&mut fresh, "chat_backup_key", json!({"create":true}));
    assert!(!fresh.chat_backup_file().unwrap().is_empty());
    ok(&mut fresh, "chat_backup_saved", json!({}));
    ok(&mut fresh, "chat_backup_upload", json!({}));
    settle(&s);
    assert_eq!(
        on_server(&s, &second),
        1,
        "a newer backup from a device without it covers nothing"
    );
    // Not even the browser's own backup ends it: only a native copy does.
    ok(&mut bo, "chat_backup_key", json!({"create":true}));
    assert!(!bo.chat_backup_file().unwrap().is_empty());
    ok(&mut bo, "chat_backup_saved", json!({}));
    ok(&mut bo, "chat_backup_upload", json!({}));
    settle(&s);
    assert_eq!(on_server(&s, &second), 1, "backups never end a relay copy");
}

#[test]
fn legacy_rows_and_offline_devices_keep_the_ordinary_expiry() {
    let s = system(true);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "legacy");
    let legacy = send(&mut ari, &chat, "sent before the migration");
    // Written by an old binary: no delivery snapshot.
    s.sql(&format!(
        "DELETE FROM chat_deliveries WHERE message_id='{legacy}'"
    ));
    let offline = send(&mut ari, &chat, "Bo's second phone is off");
    // A second device of Bo's that never reads.
    let _second = pair(&s, &mut bo);
    let late = send(&mut ari, &chat, "after the second phone");
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    ok(&mut bo, "relay_ack", json!({}));
    settle(&s);
    assert_eq!(
        on_server(&s, &legacy),
        1,
        "legacy rows wait for their expiry"
    );
    assert_eq!(
        on_server(&s, &offline),
        0,
        "snapshotted before the second phone existed"
    );
    assert_eq!(on_server(&s, &late), 1, "the offline phone still needs it");
    // Legacy reads keep working for a device that missed everything.
    let archive = ok(&mut ari, "chat_messages", json!({"id":chat,"archive":true}));
    assert!(archive.is_array(), "{archive}");
}

#[test]
fn phase_one_collects_acks_without_deleting() {
    let s = system(false);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "phase");
    let message = send(&mut ari, &chat, "kept during phase one");
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    ok(&mut bo, "relay_ack", json!({}));
    settle(&s);
    assert_eq!(on_server(&s, &message), 1);
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM chat_deliveries WHERE message_id='{message}' AND acked_at IS NULL")),
        0
    );
}

#[test]
fn backups_restore_on_another_device_with_the_right_key_only() {
    let s = system(false);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "backup");
    send(&mut ari, &chat, "first backed up line");
    send(&mut ari, &chat, "second backed up line");
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    let key = ok(&mut bo, "chat_backup_key", json!({"create":true}))["key"]
        .as_str()
        .unwrap()
        .to_owned();
    // The same key until the user makes a new one.
    assert_eq!(ok(&mut bo, "chat_backup_key", json!({}))["key"], json!(key));
    let file = bo.chat_backup_file().unwrap();
    assert!(!String::from_utf8_lossy(&file).contains("backed up line"));

    // Cloud: published only when complete; the server never sees the key.
    let status = ok(&mut bo, "chat_backup_upload", json!({}));
    let first_blob = status["backup"]["id"].as_str().unwrap().to_owned();
    assert_eq!(status["backup"]["status"], "current");

    // The old phone is gone: a new device restores without it.
    let mut fresh = pair(&s, &mut bo);
    ok(&mut bo, "sign_out", json!({}));
    let wrong = ok(&mut fresh, "chat_backup_key", json!({"create":true}))["key"]
        .as_str()
        .unwrap()
        .to_owned();
    let refused = fresh
        .call("chat_backup_restore", &json!({"key":wrong}), Some(&file))
        .unwrap_err();
    assert!(format!("{refused:#}").contains("unlock"), "{refused:#}");
    assert!(err(
        &mut fresh,
        "chat_backup_restore_cloud",
        json!({"key":wrong})
    )
    .contains("unlock"));
    let restored = fresh
        .call("chat_backup_restore", &json!({"key":key}), Some(&file))
        .unwrap();
    assert!(restored["restored"].as_u64().unwrap() >= 2, "{restored}");
    let again = ok(&mut fresh, "chat_backup_restore_cloud", json!({"key":key}));
    assert_eq!(again["restored"], 0, "nothing twice: {again}");
    let lines = texts(&mut fresh, &chat);
    assert!(
        lines.iter().any(|t| t == "first backed up line"),
        "{lines:?}"
    );

    // A new cloud backup replaces the old one; the old objects go only after that.
    let replaced = ok(&mut fresh, "chat_backup_upload", json!({}));
    assert_ne!(replaced["backup"]["id"], json!(first_blob));
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM chat_blobs WHERE id='{first_blob}'"
        )),
        0
    );
    ok(&mut fresh, "chat_backup_cloud_off", json!({}));
    assert!(ok(&mut fresh, "chat_backup_status", json!({}))["backup"].is_null());
}

#[test]
fn restores_respect_deletions_made_after_the_backup() {
    let s = system(false);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "floors");
    send(&mut ari, &chat, "deleted later");
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    let key = ok(&mut bo, "chat_backup_key", json!({"create":true}))["key"]
        .as_str()
        .unwrap()
        .to_owned();
    let file = bo.chat_backup_file().unwrap();
    ok(&mut bo, "chat_delete", json!({"id":chat}));
    let mut fresh = pair(&s, &mut bo);
    let restored = fresh
        .call("chat_backup_restore", &json!({"key":key}), Some(&file))
        .unwrap();
    assert_eq!(restored["floors_applied"], true, "{restored}");
    assert!(!texts(&mut fresh, &chat)
        .iter()
        .any(|t| t == "deleted later"));
}

#[test]
fn cloud_backups_stop_at_the_cap() {
    let s = System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.history.backup_bytes = 10;
    });
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "cap");
    send(&mut ari, &chat, "too much for a ten byte cap");
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    ok(&mut bo, "chat_backup_key", json!({"create":true}));
    assert!(err(&mut bo, "chat_backup_upload", json!({})).contains("history_quota_exceeded"));
    assert_eq!(
        s.count("SELECT count(*) FROM chat_backups"),
        0,
        "nothing published"
    );
}

#[test]
fn a_transfer_waits_for_approval_and_reaches_only_the_new_device() {
    let s = system(false);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "transfer");
    send(&mut ari, &chat, "from the old phone");
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    // The server's copy is gone; only Bo's phone has it.
    s.sql(&format!(
        "UPDATE chat_messages SET expires_at=now() WHERE conversation_id='{chat}'"
    ));
    s.maintain();

    let mut fresh = pair(&s, &mut bo);
    // Asked while the old phone is offline: it waits.
    let asked = ok(&mut fresh, "history_transfer_request", json!({}));
    assert_eq!(asked["status"], "requested", "{asked}");
    assert_eq!(
        ok(&mut fresh, "history_transfer_import", json!({}))["status"],
        "requested"
    );
    // A third device sees nothing to import and can't take over the request.
    let mut third = pair(&s, &mut bo);
    assert_eq!(
        ok(&mut third, "history_transfer_status", json!({}))["status"],
        "none"
    );
    // The old phone comes online: the same code on both screens, then approval.
    let waiting = ok(&mut bo, "history_transfer_requests", json!({}));
    let request = waiting.as_array().unwrap()[0].clone();
    assert_eq!(request["code"], asked["code"]);
    ok(
        &mut bo,
        "history_transfer_approve",
        json!({"id":request["id"]}),
    );
    // Not twice.
    assert!(err(
        &mut bo,
        "history_transfer_approve",
        json!({"id":request["id"]})
    )
    .contains("transfer_closed"));
    let imported = ok(&mut fresh, "history_transfer_import", json!({}));
    assert_eq!(imported["status"], "imported", "{imported}");
    assert!(imported["messages"].as_u64().unwrap() >= 1);
    assert!(texts(&mut fresh, &chat)
        .iter()
        .any(|t| t == "from the old phone"));
    ok(&mut fresh, "history_transfer_complete", json!({}));
    assert_eq!(
        ok(&mut fresh, "history_transfer_status", json!({}))["status"],
        "none"
    );
    s.maintain();
    assert_eq!(
        s.count("SELECT count(*) FROM chat_blobs WHERE purpose='transfer'"),
        0,
        "the ciphertext is gone after the import"
    );

    // Declined requests end without data.
    let again = ok(&mut third, "history_transfer_request", json!({}));
    ok(
        &mut bo,
        "history_transfer_decline",
        json!({"id":again["id"]}),
    );
    assert_eq!(
        ok(&mut third, "history_transfer_status", json!({}))["status"],
        "declined"
    );
}

/// What a device added after a message was sent finds for it on the server, while the packet is
/// still queued for the account's other device.
fn queued_message_on_a_new_device(early: bool) -> (bool, bool) {
    let s = system(early);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, if early { "scoped" } else { "legacy" });
    send(&mut ari, &chat, "queued for the old phone");
    let mut fresh = pair(&s, &mut bo);
    let _ = fresh.call("chat_messages", &json!({"id":chat}), None);
    let _ = fresh.call("chat_messages", &json!({"id":chat,"archive":true}), None);
    let before = texts(&mut fresh, &chat)
        .iter()
        .any(|t| t == "queued for the old phone");
    // The approved transfer brings it from the old phone.
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    ok(&mut fresh, "history_transfer_request", json!({}));
    let request = ok(&mut bo, "history_transfer_requests", json!({}))
        .as_array()
        .unwrap()[0]
        .clone();
    ok(
        &mut bo,
        "history_transfer_approve",
        json!({"id":request["id"]}),
    );
    assert_eq!(
        ok(&mut fresh, "history_transfer_import", json!({}))["status"],
        "imported"
    );
    let after = texts(&mut fresh, &chat)
        .iter()
        .any(|t| t == "queued for the old phone");
    (before, after)
}

#[test]
fn relay_only_reads_reach_only_the_devices_a_packet_was_queued_for() {
    // Phase 1 keeps the legacy reads: the account's archive still serves the new device.
    assert_eq!(queued_message_on_a_new_device(false), (true, true));
    // Relay-only: the server never hands an old packet to a device added later; only the
    // approved transfer does.
    assert_eq!(queued_message_on_a_new_device(true), (false, true));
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
    loop {
        let part = ok(
            core,
            "media_upload_part",
            json!({"handle":handle,"first":0,"count":4}),
        );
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

fn media_blobs(s: &System, status: &str) -> i64 {
    s.count(&format!(
        "SELECT count(*) FROM chat_blobs WHERE purpose='backup-media' AND status='{status}'"
    ))
}

#[test]
fn cloud_backups_can_carry_photos_and_files_to_a_new_device() {
    let s = system(false);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "media");
    let voice = audio(7);
    let message = send_voice(&mut ari, &chat, &voice);
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    let key = ok(&mut bo, "chat_backup_key", json!({"create":true}))["key"]
        .as_str()
        .unwrap()
        .to_owned();
    let item = json!({"chat":chat,"message":message,"index":0});
    let put = bo
        .call("chat_backup_media_put", &item, Some(&voice))
        .unwrap();
    assert!(put["blob"].is_string(), "{put}");
    // The same file isn't uploaded twice.
    let again = bo
        .call("chat_backup_media_put", &item, Some(&voice))
        .unwrap();
    assert_eq!(again["skipped"], true);
    // Nothing that isn't a stored media item of a kept message goes in.
    let missing = json!({"chat":chat,"message":message,"index":3});
    assert!(bo
        .call("chat_backup_media_put", &missing, Some(&voice))
        .unwrap_err()
        .to_string()
        .contains("media_not_backed_up"));
    let published = ok(&mut bo, "chat_backup_upload", json!({"with_media":true}));
    assert_eq!(published["backup"]["with_media"], true, "{published}");
    assert_eq!(published["backup"]["media"]["count"], 1, "{published}");
    // The server sees a size and digests; the file is sealed on the device (unit tests in
    // chat_history.rs check the sealing).
    assert_eq!(media_blobs(&s, "current"), 1);

    // A new device restores the messages, then the file, with the backup key only.
    let mut fresh = pair(&s, &mut bo);
    let listed = ok(&mut fresh, "chat_backup_media_list", json!({}));
    let blob = listed.as_array().unwrap()[0].clone();
    // Before the messages are back there's nothing to attach it to.
    assert!(err(
        &mut fresh,
        "chat_backup_media_get",
        json!({"blob":blob,"key":key})
    )
    .contains("media_not_backed_up"));
    ok(&mut fresh, "chat_backup_restore_cloud", json!({"key":key}));
    let wrong = "A".repeat(43);
    assert!(err(
        &mut fresh,
        "chat_backup_media_get",
        json!({"blob":blob,"key":wrong})
    )
    .contains("invalid_backup_key"));
    let got = ok(
        &mut fresh,
        "chat_backup_media_get",
        json!({"blob":blob,"key":key}),
    );
    assert_eq!(got["message"], json!(message));
    // The voice message's own type survives the round trip (not its container's).
    assert_eq!(got["mime"], "audio/mp4", "{}", got["mime"]);
    assert_eq!(got["kind"], "audio");
    use base64::Engine;
    let data = base64::engine::general_purpose::STANDARD
        .decode(got["data"].as_str().unwrap())
        .unwrap();
    assert_eq!(data, voice);

    // The current backup's media survives collection.
    s.maintain();
    assert_eq!(media_blobs(&s, "current"), 1);
    // A browser re-backs up with media on but no files of its own: the set is kept.
    let kept = ok(&mut fresh, "chat_backup_upload", json!({"with_media":true}));
    assert_eq!(kept["backup"]["media"]["count"], 1, "{kept}");
    // Media off: the next backup drops it, and the worker removes it.
    let off = ok(&mut bo, "chat_backup_upload", json!({"with_media":false}));
    assert_eq!(off["backup"]["media"]["count"], 0, "{off}");
    s.maintain();
    assert_eq!(
        s.count("SELECT count(*) FROM chat_blobs WHERE purpose='backup-media'"),
        0
    );
}

#[test]
fn backup_media_stops_at_the_cap() {
    let s = System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.history.backup_media_bytes = 30_000;
    });
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "mediacap");
    let voice = audio(9);
    let message = send_voice(&mut ari, &chat, &voice);
    ok(&mut bo, "chat_messages", json!({"id":chat}));
    ok(&mut bo, "chat_backup_key", json!({"create":true}));
    let item = json!({"chat":chat,"message":message,"index":0});
    assert!(bo
        .call("chat_backup_media_put", &item, Some(&voice))
        .unwrap_err()
        .to_string()
        .contains("history_quota_exceeded"));
    assert_eq!(media_blobs(&s, "pending"), 0, "nothing stored");
}
