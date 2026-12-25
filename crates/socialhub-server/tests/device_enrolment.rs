//! A newly paired device (Marco's Apple Watch, 6 Dec 2026) on an account with many chats, through
//! the Apple bridge ops the apps send. The watch read every chat but "your device is still being
//! added" refused every send: an enrolled device adds a new device by claiming one of its key
//! packages per chat, and the new device published only one, so a maintenance pass over many
//! chats added it to a single chat. It also showed the username and an initial instead of the
//! account's private name and picture, and its QR code needs the account's profile key.
//! Every image is generated here (solid colours and the mock's face marker).
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::{b64, AppleCore};

fn system() -> System {
    System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        // A real account's many groups, made within a minute here.
        s.limits.account.groups = socialhub_server::limits::Window::new(None, None, None);
        s.limits.account.group_checks = socialhub_server::limits::Window::new(None, None, None);
    })
}

#[track_caller]
fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    match core.call(op, &args, None) {
        Ok(v) => v,
        Err(e) => panic!("{op} {args}: {e:#}"),
    }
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

fn picture(w: u32, h: u32) -> Vec<u8> {
    let img = image::RgbImage::from_fn(w, h, |x, y| {
        let inside = x > w * 3 / 10 && x < w * 7 / 10 && y > h * 3 / 10 && y < h * 7 / 10;
        // The mock's "face" marker in the middle.
        image::Rgb(if inside {
            [224, 172, 105]
        } else {
            [90, 150, 210]
        })
    });
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(img)
        .write_to(&mut out, image::ImageFormat::Jpeg)
        .unwrap();
    out.into_inner()
}

/// A peer's app opens its chats: it joins the new ones and publishes a fresh key package for
/// each (so the next chat can add it).
fn catch_up(peer: &mut AppleCore) {
    for chat in ids(&ok(peer, "chats", json!({}))) {
        ok(peer, "chat_messages", json!({"id":chat}));
    }
}

fn ids(list: &Value) -> Vec<String> {
    list["chats"]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| c["id"].as_str().unwrap().to_owned())
        .collect()
}

fn pending(result: &Value) -> Vec<String> {
    result["pending"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap().to_owned())
        .collect()
}

/// The watch's pairing: it shows a link, the phone approves it, the watch finishes.
fn pair(s: &System, phone: &mut AppleCore) -> AppleCore {
    let mut watch = AppleCore::new(&s.base).unwrap();
    let started = ok(&mut watch, "pairing_start", json!({}));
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
    let code = ok(phone, "pairing_code", link.clone());
    assert_eq!(code["code"], started["code"]);
    ok(phone, "pairing_approve", link);
    assert_eq!(ok(&mut watch, "pairing_poll", json!({}))["approved"], true);
    let status = ok(
        &mut watch,
        "pairing_finish",
        json!({"password":"watch local password 2026 long enough"}),
    );
    assert_eq!(status["signed_in"], true, "{status}");
    watch
}

#[test]
fn a_paired_watch_is_added_to_every_chat_and_shows_the_accounts_private_profile() {
    let s = system();
    let mut ari = account(&s, "ari_watch");

    // The account's private name and private picture (set on the phone).
    ok(
        &mut ari,
        "profile_private_name_set",
        json!({"name":"Ari Private"}),
    );
    let large = picture(2048, 1536);
    let set = ari.call(
        "private_profile_image_set_checked",
        &json!({"small":b64(&picture(213, 160)),"medium":b64(&picture(1365, 1024))}),
        Some(&large),
    );
    set.unwrap_or_else(|e| panic!("private_profile_image_set_checked: {e:#}"));
    let own_small = ari.profile_image("me", "private", "small").unwrap();
    // PA-4: codes carry no profile key; the watch proves it holds the key by opening the
    // private profile below (name and picture come from the key-sealed record).
    assert!(ok(&mut ari, "connection_code", json!({}))["profile_key"].is_null());

    // Real-account-like: several direct chats and two group chats, each with history.
    let mut peers: Vec<AppleCore> = (0..5)
        .map(|i| account(&s, &format!("peer_{i}_watch")))
        .collect();
    let mut peer_ids = vec![];
    for peer in peers.iter_mut() {
        peer_ids.push(connect(&mut ari, peer));
    }
    // The chats as created (the chat list is ordered by activity, not by creation).
    let mut direct_chats = vec![];
    let mut group_chats = vec![];
    for (i, id) in peer_ids.iter().enumerate() {
        let chat = ok(&mut ari, "chat_create", json!({"peer_id":id}))["id"].clone();
        direct_chats.push(chat.as_str().unwrap().to_owned());
        ok(
            &mut ari,
            "chat_send",
            json!({"id":chat,"text":format!("hello {i}")}),
        );
        catch_up(&mut peers[i]);
    }
    for name in ["Supper club", "Climbing"] {
        let group = ok(
            &mut ari,
            "group_create",
            json!({"name":name,"members":peer_ids[..3]}),
        )["id"]
            .clone();
        group_chats.push(group.as_str().unwrap().to_owned());
        ok(
            &mut ari,
            "chat_send",
            json!({"id":group,"text":format!("welcome to {name}")}),
        );
        peers[..3].iter_mut().for_each(catch_up);
    }
    let chats = ids(&ok(&mut ari, "chats", json!({})));
    assert_eq!(chats.len(), 7);
    // The phone maintained every chat before the watch existed (its regular pass).
    for chat in &chats {
        ok(&mut ari, "group_maintain", json!({"id":chat}));
    }

    let mut watch = pair(&s, &mut ari);

    // The account's private name, picture and profile key on the watch.
    let profile = ok(&mut watch, "profile", json!({}));
    assert_eq!(profile["shared"]["name"], "Ari Private", "{profile}");
    assert_eq!(
        watch.profile_image("me", "private", "small").unwrap(),
        own_small
    );
    let code = ok(&mut watch, "connection_code", json!({}));
    assert!(code["profile_key"].is_null(), "{code}");

    // The watch reads every chat but can't send yet; the app keeps the text and waits.
    let listed = ids(&ok(&mut watch, "chats", json!({})));
    assert_eq!(listed.len(), 7);
    // The direct chat with peers[0].
    let direct = direct_chats[0].clone();
    let refused = watch
        .call(
            "chat_send",
            &json!({"id":direct,"text":"from the watch"}),
            None,
        )
        .unwrap_err();
    assert!(
        format!("{refused:#}").contains("device_enrollment_pending"),
        "{refused:#}"
    );
    let first = ok(&mut watch, "chats_enrol", json!({"ids":listed}));
    assert_eq!(pending(&first).len(), 7, "{first}");
    assert!(first["published"].as_u64().unwrap() >= 6, "{first}");

    // One maintenance pass of the phone (forced right after the approval) adds it everywhere.
    let mut added = 0;
    for chat in &chats {
        if ok(&mut ari, "group_maintain", json!({"id":chat}))["changed"] == true {
            added += 1;
        }
    }
    assert_eq!(added, 7);
    let joined = ok(&mut watch, "chats_enrol", json!({"ids":listed}));
    assert!(pending(&joined).is_empty(), "{joined}");
    assert_eq!(joined["joined"].as_array().unwrap().len(), 7, "{joined}");
    for chat in &listed {
        assert_eq!(
            ok(&mut watch, "chat_live_state", json!({"id":chat}))["live_state"],
            "ready"
        );
    }

    // The text that waited goes out (the app resends it), in direct and group chats alike.
    ok(
        &mut watch,
        "chat_send",
        json!({"id":direct,"text":"from the watch"}),
    );
    let got = ok(&mut peers[0], "chat_messages", json!({"id":direct}));
    assert!(got.to_string().contains("from the watch"), "{got}");
    let group = group_chats.last().unwrap().clone();
    ok(
        &mut watch,
        "chat_send",
        json!({"id":group,"text":"watch in the group"}),
    );
    let got = ok(&mut peers[1], "chat_messages", json!({"id":group}));
    assert!(got.to_string().contains("watch in the group"), "{got}");
}

/// More chats than one top-up covers: every pass of the phone adds the watch to as many chats
/// as it has packages, and the watch keeps up, so it is in all of them after a few passes (it
/// used to gain one chat per pass).
#[test]
fn a_paired_device_catches_up_on_more_chats_than_one_top_up() {
    let s = system();
    let mut ari = account(&s, "ari_many");
    let mut peers: Vec<AppleCore> = (0..3).map(|i| account(&s, &format!("many_{i}"))).collect();
    let mut peer_ids = vec![];
    for peer in peers.iter_mut() {
        peer_ids.push(connect(&mut ari, peer));
    }
    // 20 group chats (more than the 16 packages a device keeps while it waits).
    for i in 0..20 {
        let group = ok(
            &mut ari,
            "group_create",
            json!({"name":format!("Group {i}"),"members":[peer_ids[i % 3]]}),
        )["id"]
            .clone();
        ok(&mut ari, "chat_send", json!({"id":group,"text":"hi"}));
        catch_up(&mut peers[i % 3]);
    }
    let mut watch = pair(&s, &mut ari);
    let listed = ids(&ok(&mut watch, "chats", json!({})));
    assert_eq!(listed.len(), 20);
    let mut left = listed.len();
    for _pass in 0..4 {
        left = pending(&ok(&mut watch, "chats_enrol", json!({"ids":listed}))).len();
        if left == 0 {
            break;
        }
        for chat in &listed {
            ok(&mut ari, "group_maintain", json!({"id":chat}));
        }
    }
    assert_eq!(left, 0, "the watch waits for {left} chats");
}

#[test]
fn qr_acceptance_notice_is_delivered_once_across_devices_and_relaunch() {
    let s = system();
    let mut issuer = account(&s, "notice_issuer");
    let mut second_device = pair(&s, &mut issuer);
    let mut scanner = account(&s, "notice_scanner");
    let code = ok(&mut issuer, "connection_code", json!({}));
    let preview = ok(
        &mut scanner,
        "connection_preview",
        json!({"token":code["token"]}),
    );
    let connected = ok(
        &mut scanner,
        "connection_redeem",
        json!({"token":code["token"],"ticket":preview["ticket"],"peer":preview["peer"]}),
    );
    assert_eq!(connected["state"], "accepted");

    let notices = "connection_acceptance_notices";
    assert_eq!(ok(&mut scanner, notices, json!({})), json!([]));
    let journal = issuer.take_journal().unwrap();
    let master = issuer.master().unwrap();
    let delivered = ok(&mut issuer, notices, json!({}));
    assert_eq!(delivered.as_array().unwrap().len(), 1);
    assert_eq!(delivered[0]["id"], connected["id"]);
    assert_eq!(delivered[0]["direction"], "incoming");
    // Reading the queue does not consume anything: the banner could still be behind
    // another banner when the app closes. Claim as it reaches the front.
    assert_eq!(
        ok(&mut second_device, notices, json!({}))[0]["id"],
        connected["id"]
    );
    let claim = "connection_acceptance_notice_claim";
    let args = json!({"id":connected["id"]});
    assert_eq!(ok(&mut scanner, claim, args.clone()), false);
    assert_eq!(ok(&mut issuer, claim, args.clone()), true);
    assert_eq!(ok(&mut second_device, claim, args), false);
    assert_eq!(ok(&mut second_device, notices, json!({})), json!([]));

    // Restore the pre-delivery journal: the receipt lives on the account.
    let mut relaunched = AppleCore::new(&s.base).unwrap();
    relaunched.restore(&journal, &master).unwrap();
    assert_eq!(ok(&mut relaunched, notices, json!({})), json!([]));
}

/// The watch makes its own QR signing key on the watch and registers it during pairing (the
/// private key never leaves the device), so it shows its code offline from then on and the
/// code connects to the account (docs/specs/offline-qr.md).
#[test]
fn a_paired_watch_gets_its_own_qr_key_at_pairing_and_shows_its_code_offline() {
    let s = system();
    let mut ari = account(&s, "ari_watch_qr");
    ok(&mut ari, "qr_key_ensure", json!({}));
    let mut watch = pair(&s, &mut ari);
    // Right after pairing, with no other call: the watch's code, made on the watch.
    let code = ok(&mut watch, "qr_code_local", json!({}));
    let token = code["token"].as_str().unwrap().to_owned();
    assert!(token.starts_with("v2."), "{code}");
    assert_eq!(code["upcoming"].as_array().unwrap().len(), 8, "{code}");
    let ari_id = ok(&mut ari, "status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned();
    // Two keys of the account, one per device.
    assert_eq!(
        s.count(&format!(
            "SELECT count(DISTINCT device_id) FROM qr_signing_keys WHERE account_id='{ari_id}' AND revoked_at IS NULL"
        )),
        2
    );
    let mut peer = account(&s, "peer_watch_qr");
    let scanned = ok(&mut peer, "connection_scan", json!({"token":token}));
    assert_eq!(scanned["state"], "pending", "{scanned}");
    assert_eq!(scanned["peer"]["id"], ari_id.as_str(), "{scanned}");
}
