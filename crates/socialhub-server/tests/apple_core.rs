//! The native Apple bridge (`socialhub-apple-core`) against a real server: the same JSON ops the
//! iOS and macOS apps send. Two guests connect by QR, exchange usernames end to end, rename,
//! chat, and a device reopens from its journal and master key.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;

fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    core.call(op, &args, None)
        .unwrap_or_else(|e| panic!("{op}: {e:#}"))
}

fn guest(s: &System, name: &str) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    let started = ok(&mut core, "guest_start", json!({"username":name}));
    assert_eq!(started["anonymous"], true);
    assert!(
        core.take_journal().is_some(),
        "keys are journaled before the first request"
    );
    let online = ok(&mut core, "guest_connect", json!({}));
    assert_eq!(online["guest_online"], true);
    core
}

#[test]
fn apple_guests_connect_by_qr_exchange_names_rename_chat_and_reopen() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut ari = guest(&s, "ari_ios");
    let mut bo = guest(&s, "bo_mac");
    let ari_id = ok(&mut ari, "status", json!({}))["device_id"]
        .as_str()
        .unwrap()
        .to_owned();

    // Bo scans Ari's rotating code; Ari sees the request with Bo's end-to-end name.
    let code = ok(&mut ari, "connection_code", json!({}));
    let token = code["token"].as_str().unwrap();
    let scanned = ok(&mut bo, "connection_scan", json!({"token":token}));
    assert_eq!(scanned["state"], "pending");
    let requests = ok(&mut ari, "connection_requests", json!({}));
    let incoming: Vec<&Value> = requests
        .as_array()
        .unwrap()
        .iter()
        .filter(|r| r["direction"] == "incoming")
        .collect();
    assert_eq!(incoming.len(), 1, "{requests}");
    let _ = ok(&mut ari, "peer_cards_sync", json!({}));
    let requests = ok(&mut ari, "connection_requests", json!({}));
    let request = requests
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["direction"] == "incoming")
        .unwrap()
        .clone();
    assert_eq!(request["name"], "bo_mac");
    let bo_outgoing = ok(&mut bo, "connection_requests", json!({}));
    assert!(bo_outgoing
        .as_array()
        .unwrap()
        .iter()
        .any(|r| r["direction"] == "outgoing"));

    ok(&mut ari, "connection_accept", json!({"id":request["id"]}));
    let bo_names = ok(&mut bo, "peer_cards_sync", json!({}));
    assert_eq!(bo_names["names"][&ari_id], "ari_ios");
    let connections = ok(&mut bo, "connections", json!({}));
    assert_eq!(
        connections[0]["peer"]["card_name"], "ari_ios",
        "{connections}"
    );

    // A rename reaches the connection, still end to end.
    ok(&mut ari, "profile_set", json!({"username":"ari_renamed"}));
    let bo_names = ok(&mut bo, "peer_cards_sync", json!({}));
    assert_eq!(bo_names["names"][&ari_id], "ari_renamed");
    // Ari's card to an active connection carries mutual-connection hints; they have none.
    assert_eq!(bo_names["mutuals"], json!({ari_id.clone():[]}));
    assert_eq!(
        ok(&mut bo, "mutual_connections", json!({})),
        bo_names["mutuals"]
    );

    // Encrypted text chat; files stay account-only.
    let bo_id = ok(&mut bo, "status", json!({}))["device_id"]
        .as_str()
        .unwrap()
        .to_owned();
    let chat = ok(&mut ari, "chat_create", json!({"peer_id":bo_id}))["id"]
        .as_str()
        .unwrap()
        .to_owned();
    let incoming = ok(
        &mut ari,
        "chat_send",
        json!({"id":chat,"text":"hello from iOS"}),
    );
    let file = ari.call(
        "chat_send",
        &json!({"id":chat,"text":"","filename":"a.txt"}),
        Some(b"file bytes"),
    );
    assert!(format!("{:#}", file.unwrap_err()).contains("account_required"));
    let chats = ok(&mut bo, "chats", json!({}));
    let listed = chats["chats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["id"] == chat.as_str())
        .unwrap();
    assert!(listed["sequence"].as_i64().unwrap() > 0, "{listed}");
    let messages = ok(&mut bo, "chat_messages", json!({"id":chat,"archive":true}));
    assert!(
        messages
            .as_array()
            .unwrap()
            .iter()
            .any(|m| m["text"] == "hello from iOS"),
        "{messages}"
    );

    // Notification actions use explicit IDs so retrying the same input is idempotent.
    let reply = json!({
        "id":chat,"text":"hello from the notification","reply_to":incoming["id"],
        "message_id":"58eefbda-8a94-45ef-a82d-af4419650559",
    });
    let sent = ok(&mut bo, "chat_send", reply.clone());
    let retried = ok(&mut bo, "chat_send", reply);
    assert_eq!(sent["sequence"], retried["sequence"]);
    ok(
        &mut bo,
        "chat_mark_read",
        json!({"id":chat,"through":sent["sequence"]}),
    );
    let reaction = json!({
        "id":chat,"message_id":"d31a10f4-bd51-4e51-846f-028d452fd002",
        "action":{"kind":"react","message":incoming["id"],"emoji":"👍","active":true},
    });
    let reacted = ok(&mut bo, "chat_message_action", reaction.clone());
    let retried = ok(&mut bo, "chat_message_action", reaction);
    assert_eq!(reacted["sequence"], retried["sequence"]);
    assert!(reacted["sequence"].as_u64().unwrap() > sent["sequence"].as_u64().unwrap());
    let received = ok(&mut ari, "chat_messages", json!({"id":chat,"archive":true}));
    let received = received.as_array().unwrap();
    assert_eq!(
        received
            .iter()
            .filter(|message| message["text"] == "hello from the notification")
            .count(),
        1,
    );
    let original = received
        .iter()
        .find(|msg| msg["id"] == incoming["id"])
        .unwrap();
    assert_eq!(original["reactions"][0]["emoji"], "👍");

    // Reopen Ari from the last journal record and the master key (what the app keeps on disk
    // and in the Keychain).
    let mut record = None;
    while let Some(next) = ari.take_journal() {
        record = Some(next);
    }
    let record = record.unwrap_or_else(|| {
        ok(&mut ari, "profile_set", json!({"username":"ari_renamed"}));
        ari.take_journal().unwrap()
    });
    let master = ari.master().unwrap();
    drop(ari);
    let mut reopened = AppleCore::new(&s.base).unwrap();
    let status = reopened.restore(&record, &master).unwrap();
    assert_eq!(status["device_id"], ari_id.as_str());
    assert_eq!(
        ok(&mut reopened, "profile", json!({}))["username"],
        "ari_renamed"
    );
    let names = ok(&mut reopened, "peer_cards_sync", json!({}));
    assert_eq!(names["names"][&bo_id], "bo_mac");
}

#[test]
fn apple_signup_checks_usernames_and_suggests_free_ones() {
    let s = System::new();
    let _taken = s.user("taken_name", false);
    let mut core = AppleCore::new(&s.base).unwrap();
    let check = ok(
        &mut core,
        "username_check",
        json!({"username":"taken_name"}),
    );
    assert_eq!(check["available"], false);
    let suggestions = check["suggestions"].as_array().unwrap();
    assert!(!suggestions.is_empty());
    for name in suggestions {
        let free = ok(&mut core, "username_check", json!({"username":name}));
        assert_eq!(free["available"], true, "{name}");
    }
    assert_eq!(
        ok(&mut core, "username_check", json!({"username":"Not Valid"}))["valid"],
        false
    );
}

fn fails(core: &mut AppleCore, op: &str, args: Value, message: &str) {
    let error = core.call(op, &args, None).expect_err(op);
    assert!(format!("{error:#}").contains(message), "{op}: {error:#}");
}

/// The private-profile ops of the shared dispatcher (web worker and Apple bridge alike).
#[test]
fn apple_private_profile_travels_with_the_qr_key() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut ari = guest(&s, "ari_ios");
    let mut bo = guest(&s, "bo_mac");
    let ari_id = ok(&mut ari, "status", json!({}))["device_id"]
        .as_str()
        .unwrap()
        .to_owned();
    let shared = json!({"name":"Ari Example","username":"ari_ios","phone":"+49 30 5550199",
        "accounts":[{"platform":"instagram","kind":"username","raw":"@ari.example","handle":"ari.example"}],
        "home_city":{"name":"Berlin"}});
    let profile = ok(&mut ari, "profile_shared_set", json!({"shared":shared}));
    assert_eq!(profile["username"], "ari_ios");
    assert_eq!(profile["shared"]["name"], "Ari Example");
    assert_eq!(profile["shared_published"], true);
    assert_eq!(
        ok(&mut ari, "profile", json!({}))["shared"],
        profile["shared"]
    );
    assert!(profile.to_string().find("profile_key").is_none());
    fails(
        &mut ari,
        "profile_shared_set",
        json!({"shared":{"age":3}}),
        "unknown_shared_field",
    );

    let code = ok(&mut ari, "connection_code", json!({}));
    let token = code["token"].as_str().unwrap().to_owned();
    let key = code["profile_key"].as_str().unwrap().to_owned();
    assert!(code["profile_error"].is_null());
    let fetched = ok(
        &mut bo,
        "private_profile_fetch",
        json!({"token":token,"key":key}),
    );
    assert_eq!(fetched["owner_id"], ari_id.as_str());
    assert_eq!(fetched["shared"], profile["shared"]);
    fails(
        &mut bo,
        "private_profile_fetch",
        json!({"token":token,"key":"A".repeat(43)}),
        "private_profile_undecryptable",
    );

    // Scan, then refresh by peer id; rotation hands out a new key.
    ok(&mut bo, "connection_scan", json!({"token":token}));
    let again = ok(
        &mut bo,
        "private_profile_refresh",
        json!({"peer_id":ari_id}),
    );
    assert_eq!(again["shared"]["phone"], "+49 30 5550199");
    let rotated = ok(&mut ari, "profile_key_rotate", json!({}));
    assert_ne!(rotated["profile_key"], json!(key));
    let code = ok(&mut ari, "connection_code", json!({}));
    assert_eq!(code["profile_key"], rotated["profile_key"]);
}

/// The private name (how someone introduces themselves) is part of the encrypted private
/// profile: a scanner reads it with the QR key, connections get it in the peer card and show it
/// instead of the username, pending requests do not, and the server never sees it.
#[test]
fn apple_private_name_reaches_connections_end_to_end() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut ari = guest(&s, "ari_ios");
    let mut bo = guest(&s, "bo_mac");
    let ari_id = ok(&mut ari, "status", json!({}))["device_id"]
        .as_str()
        .unwrap()
        .to_owned();
    ok(
        &mut ari,
        "profile_shared_set",
        json!({"shared":{"phone":"+49 30 5550123"}}),
    );
    let profile = ok(
        &mut ari,
        "profile_private_name_set",
        json!({"name":"  Christopher  "}),
    );
    assert_eq!(
        profile["shared"],
        json!({"name":"Christopher","phone":"+49 30 5550123"}),
        "the name is trimmed and the other shared fields stay"
    );
    fails(
        &mut ari,
        "profile_private_name_set",
        json!({"name":"x".repeat(201)}),
        "invalid_name",
    );

    // The scanner reads it with the key from the QR code, before connecting.
    let code = ok(&mut ari, "connection_code", json!({}));
    let token = code["token"].as_str().unwrap().to_owned();
    let fetched = ok(
        &mut bo,
        "private_profile_fetch",
        json!({"token":token,"key":code["profile_key"]}),
    );
    assert_eq!(fetched["shared"]["name"], "Christopher");

    // Pending: Ari's card reaches Bo without the private name.
    ok(&mut bo, "connection_scan", json!({"token":token}));
    ok(&mut ari, "peer_cards_sync", json!({}));
    ok(&mut bo, "peer_cards_sync", json!({}));
    let requests = ok(&mut ari, "connection_requests", json!({}));
    let request = requests
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["direction"] == "incoming")
        .unwrap()
        .clone();
    let bo_view = ok(&mut bo, "connection_requests", json!({}));
    assert!(!bo_view.to_string().contains("Christopher"), "{bo_view}");

    // Connected: Bo's row carries the private name next to the username.
    ok(&mut ari, "connection_accept", json!({"id":request["id"]}));
    ok(&mut ari, "peer_cards_sync", json!({}));
    let synced = ok(&mut bo, "peer_cards_sync", json!({}));
    assert_eq!(synced["private_names"][&ari_id], "Christopher", "{synced}");
    assert_eq!(synced["names"][&ari_id], "ari_ios");
    let rows = ok(&mut bo, "connections", json!({}));
    assert_eq!(rows[0]["peer"]["id"], ari_id.as_str());
    assert_eq!(rows[0]["peer"]["private_name"], "Christopher", "{rows}");
    assert_eq!(rows[0]["peer"]["card_name"], "ari_ios");

    // A change reaches the connection; clearing it falls back to the username.
    ok(
        &mut ari,
        "profile_private_name_set",
        json!({"name":"Chris"}),
    );
    ok(&mut bo, "peer_cards_sync", json!({}));
    let rows = ok(&mut bo, "connections", json!({}));
    assert_eq!(rows[0]["peer"]["private_name"], "Chris");
    ok(&mut ari, "profile_private_name_set", json!({"name":""}));
    assert_eq!(
        ok(&mut ari, "profile", json!({}))["shared"],
        json!({"phone":"+49 30 5550123"})
    );
    ok(&mut bo, "peer_cards_sync", json!({}));
    let rows = ok(&mut bo, "connections", json!({}));
    assert!(rows[0]["peer"]["private_name"].is_null(), "{rows}");
    assert_eq!(rows[0]["peer"]["card_name"], "ari_ios");

    // The server holds ciphertext only.
    assert_eq!(
        s.count("SELECT count(*) FROM peer_cards WHERE strpos(packet::text,'Chris')>0")
            + s.count("SELECT count(*) FROM private_profiles WHERE strpos(packet::text,'Chris')>0"),
        0
    );
}

/// Guests enter only their private name (30 Nov 2026): no username anywhere (the server row of
/// a guest has none). The request shows the scanner's private name from its end-to-end
/// encrypted card, the connection sees it too, and the server holds no name in clear text.
#[test]
fn apple_name_only_guests_connect_by_private_name() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let start = |name: &str| {
        let mut core = AppleCore::new(&s.base).unwrap();
        ok(&mut core, "guest_start", json!({"name":name}));
        ok(&mut core, "guest_connect", json!({}));
        core
    };
    let mut ari = start("Ariadne Quill");
    let mut bo = start("Bodhi Wren");
    let id = |core: &mut AppleCore| {
        ok(core, "status", json!({}))["device_id"]
            .as_str()
            .unwrap()
            .to_owned()
    };
    let (ari_id, bo_id) = (id(&mut ari), id(&mut bo));
    let profile = ok(&mut ari, "profile", json!({}));
    assert!(profile["username"].is_null(), "{profile}");
    assert_eq!(profile["shared"]["name"], "Ariadne Quill");

    // Bo scans Ari's code: the QR key gives Bo Ari's name; Ari's request row names Bo.
    let code = ok(&mut ari, "connection_code", json!({}));
    let token = code["token"].as_str().unwrap().to_owned();
    let fetched = ok(
        &mut bo,
        "private_profile_fetch",
        json!({"token":token,"key":code["profile_key"]}),
    );
    assert_eq!(fetched["shared"]["name"], "Ariadne Quill");
    ok(&mut bo, "connection_scan", json!({"token":token}));
    ok(&mut bo, "peer_cards_sync", json!({}));
    ok(&mut ari, "peer_cards_sync", json!({}));
    let requests = ok(&mut ari, "connection_requests", json!({}));
    let request = requests
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["direction"] == "incoming")
        .unwrap()
        .clone();
    assert_eq!(request["name"], "Bodhi Wren", "{requests}");

    // Connected: both see the other's private name.
    ok(&mut ari, "connection_accept", json!({"id":request["id"]}));
    ok(&mut ari, "peer_cards_sync", json!({}));
    let synced = ok(&mut bo, "peer_cards_sync", json!({}));
    assert_eq!(
        synced["private_names"][&ari_id], "Ariadne Quill",
        "{synced}"
    );
    assert_eq!(synced["names"][&ari_id], "Ariadne Quill");
    let rows = ok(&mut bo, "connections", json!({}));
    assert_eq!(rows[0]["peer"]["private_name"], "Ariadne Quill", "{rows}");
    let rows = ok(&mut ari, "connections", json!({}));
    assert_eq!(rows[0]["peer"]["id"], bo_id.as_str());
    assert_eq!(rows[0]["peer"]["private_name"], "Bodhi Wren", "{rows}");

    // An edit reaches the connection.
    ok(
        &mut ari,
        "profile_private_name_set",
        json!({"name":"Ari Quill"}),
    );
    ok(&mut bo, "peer_cards_sync", json!({}));
    let rows = ok(&mut bo, "connections", json!({}));
    assert_eq!(rows[0]["peer"]["private_name"], "Ari Quill");

    // The server never holds a name in clear text.
    for name in ["Ariadne", "Bodhi", "Quill"] {
        let found = s.count(&format!(
            "SELECT count(*) FROM peer_cards WHERE strpos(packet::text,'{name}')>0"
        )) + s.count(&format!(
            "SELECT count(*) FROM private_profiles WHERE strpos(packet::text,'{name}')>0"
        )) + s.count(&format!(
            "SELECT count(*) FROM accounts WHERE strpos(coalesce(username,''),'{name}')>0"
        ));
        assert_eq!(found, 0, "{name}");
    }
}

/// An account on the Apple bridge, signed up with the same ops the app sends.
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

#[test]
fn newly_created_apple_account_can_sign_in_with_email_and_password() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    for (name, mut first) in [
        ("new_email_account", account(&s, "new_email_account")),
        ("upgraded_email_account", guest(&s, "new_apple_guest")),
    ] {
        let address = email(&s, name);
        if name == "upgraded_email_account" {
            let sent = ok(&mut first, "email_code", json!({"email":address}));
            let id = sent["verification_id"].as_str().unwrap();
            ok(&mut first, "signup_prepare", json!({"password":PASSWORD}));
            let status = ok(
                &mut first,
                "signup",
                json!({"email":address,"username":name,"password":PASSWORD,"verification_id":id,"code":mailbox_code(id)}),
            );
            assert_eq!(status["anonymous"], false);
        }
        let expected = ok(&mut first, "status", json!({}));
        let mut second = AppleCore::new(&s.base).unwrap();
        let start = ok(
            &mut second,
            "password_login",
            json!({"email":address,"password":PASSWORD}),
        );
        assert_eq!(start["step"], "email_code");
        let id = s.json(&format!(
            "SELECT to_jsonb(id) FROM email_verifications WHERE email='{address}' AND NOT used ORDER BY expires_at DESC LIMIT 1"
        ));
        let status = ok(
            &mut second,
            "password_login_code",
            json!({"code":mailbox_code(id.as_str().unwrap())}),
        );
        assert_eq!(status["signed_in"], true);
        assert_eq!(status["account"]["id"], expected["account"]["id"]);
    }
}

/// A voice message exactly as the iOS app sends it (`LiveSession.sendFiles`): `media_begin` with
/// `file: true`, `media_upload_part` two chunks at a time, then `chat_send_media` with the
/// duration in seconds (a fraction) and the 64-bar waveform as numbers. The receiver gets the
/// waveform and the same bytes (Marco, 5 Dec 2026: a 7 s voice message from the app showed no
/// waveform and "Not sent").
#[test]
fn apple_voice_message_reaches_the_receiver_with_its_waveform() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut ari = account(&s, "ari_voice");
    let mut bo = account(&s, "bo_voice");
    let code = ok(&mut ari, "connection_code", json!({}));
    ok(&mut bo, "connection_scan", json!({"token":code["token"]}));
    let requests = ok(&mut ari, "connection_requests", json!({}));
    let request = requests
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["direction"] == "incoming")
        .unwrap()
        .clone();
    ok(&mut ari, "connection_accept", json!({"id":request["id"]}));
    ok(&mut bo, "peer_cards_sync", json!({}));
    let rows = ok(&mut ari, "connections", json!({}));
    let bo_id = rows[0]["peer"]["id"]
        .as_str()
        .unwrap_or_else(|| panic!("{rows}"))
        .to_owned();
    let chat = ok(&mut ari, "chat_create", json!({"peer_id":bo_id}))["id"]
        .as_str()
        .unwrap()
        .to_owned();
    ok(&mut ari, "chat_send", json!({"id":chat,"text":"hi"}));

    let mut audio = b"\x00\x00\x00\x1cftypM4A \x00\x00\x00\x00M4A mp42isom".to_vec();
    audio.extend((0..105_000u32).map(|i| (i.wrapping_mul(2_654_435_761) >> 13) as u8));
    let begun = ari
        .call(
            "media_begin",
            &json!({"chat":chat,"file":true}),
            Some(&audio),
        )
        .unwrap_or_else(|e| panic!("media_begin: {e:#}"));
    let handle = begun["handle"].as_str().unwrap().to_owned();
    let mut done = 0;
    loop {
        let part = ok(
            &mut ari,
            "media_upload_part",
            json!({"handle":handle,"first":done,"count":2}),
        );
        done = part["done"].as_u64().unwrap();
        if part["complete"] == true {
            break;
        }
    }
    let waveform: Vec<Value> = (0..64).map(|i| json!((i * 37) % 256)).collect();
    let sent = ok(
        &mut ari,
        "chat_send_media",
        json!({"id":chat,"text":"","reply_to":null,"media":[{
            "handle":handle,"kind":"audio","duration":7.034_013_605_442_177,
            "waveform":waveform,"mime":"audio/mp4","filename":"Voice message.m4a"}]}),
    );
    let message = sent["id"].as_str().unwrap().to_owned();

    let messages = ok(&mut bo, "chat_messages", json!({"id":chat}));
    let got = messages
        .as_array()
        .unwrap()
        .iter()
        .find(|m| m["id"] == message.as_str())
        .unwrap_or_else(|| panic!("{messages}"))
        .clone();
    let item = &got["media"][0];
    assert_eq!(item["kind"], "audio", "{got}");
    assert_eq!(item["waveform"].as_array().unwrap().len(), 64, "{got}");
    assert_eq!(item["duration"], 7.034, "{got}");
    let bytes = bo
        .chat_media(&chat, &message, 0, "full")
        .unwrap_or_else(|e| panic!("chat_media: {e:#}"));
    assert_eq!(bytes, audio);
}

/// A generated image (never external media): solid colour, `w`×`h`.
fn png(w: u32, h: u32, rgb: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(w, h, image::Rgb(rgb))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

/// A photo as the iOS app's post upload queue sends it (`PostUploads.upload`): `media_begin`
/// with the full picture, `media_preview` and `media_feed`, then the parts. Returns the handle.
fn upload_photo(core: &mut AppleCore, rgb: [u8; 3]) -> String {
    let full = png(1600, 1200, rgb);
    let begun = core
        .call("media_begin", &json!({}), Some(&full))
        .unwrap_or_else(|e| panic!("media_begin: {e:#}"));
    let handle = begun["handle"].as_str().unwrap().to_owned();
    for (op, bytes) in [
        ("media_preview", png(480, 360, rgb)),
        ("media_feed", png(1280, 960, rgb)),
    ] {
        core.call(op, &json!({"handle":handle}), Some(&bytes))
            .unwrap_or_else(|e| panic!("{op}: {e:#}"));
    }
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
    handle
}

/// Projects from the own profile exactly as the iOS app makes them (`LiveSession.saveProject`,
/// `projects(of: "me")`, `project(_:)`): a met-only project with a photo is on the author's own
/// Projects tab (decrypted, with its media and audience), a connection sees it on the author's
/// tab and opens it by id, a stranger sees nothing and can't open it; a public project with a
/// likely AI-generated photo carries the AI label (Marco, 5 Dec 2026: "No shared projects to
/// show yet" after creating one).
#[test]
fn apple_projects_reach_the_own_tab_connections_and_not_strangers() {
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.moderation.provider = "mock".into();
        settings.ai_detection.provider = "mock".into();
    });
    let mut ari = account(&s, "ari_projects");
    let mut bo = account(&s, "bo_projects");
    let mut cem = account(&s, "cem_projects");
    let code = ok(&mut ari, "connection_code", json!({}));
    ok(&mut bo, "connection_scan", json!({"token":code["token"]}));
    let requests = ok(&mut ari, "connection_requests", json!({}));
    let request = requests
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["direction"] == "incoming")
        .unwrap()
        .clone();
    ok(&mut ari, "connection_accept", json!({"id":request["id"]}));
    ok(&mut bo, "peer_cards_sync", json!({}));
    let ari_id = ok(&mut ari, "status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned();

    // Met only, with a photo: end-to-end encrypted.
    let photo = upload_photo(&mut ari, [90, 140, 80]);
    let saved = ok(
        &mut ari,
        "item_create",
        json!({"kind":"project","item":{"title":"Repair corner","text":"Bring broken lamps."},
            "audience":"met","invitees":[],"media":[photo]}),
    );
    assert_eq!(saved["status"], "published", "{saved}");
    let id = saved["id"].as_str().unwrap().to_owned();

    let mine = ok(
        &mut ari,
        "author_items",
        json!({"id":"me","kind":"project"}),
    );
    let items = mine["items"].as_array().unwrap();
    assert_eq!(items.len(), 1, "{mine}");
    assert_eq!(items[0]["id"], id.as_str());
    assert_eq!(items[0]["body_access"], "available");
    assert_eq!(items[0]["item"]["title"], "Repair corner");
    assert_eq!(items[0]["audience_kind"], "met");
    assert_eq!(items[0]["media"].as_array().unwrap().len(), 1, "{mine}");

    let theirs = ok(
        &mut bo,
        "author_items",
        json!({"id":ari_id,"kind":"project"}),
    );
    assert_eq!(
        theirs["items"][0]["item"]["title"], "Repair corner",
        "{theirs}"
    );
    let opened = ok(&mut bo, "item_get", json!({"id":id}));
    assert_eq!(opened["item"]["text"], "Bring broken lamps.");
    assert_eq!(opened["media"].as_array().unwrap().len(), 1);

    let strangers = ok(
        &mut cem,
        "author_items",
        json!({"id":ari_id,"kind":"project"}),
    );
    assert!(
        strangers["items"].as_array().unwrap().is_empty(),
        "{strangers}"
    );
    assert!(cem.call("item_get", &json!({"id":id}), None).is_err());

    // Public, with a likely AI-generated photo (the mock's cyan marker): labelled.
    let ai = upload_photo(&mut ari, [0, 255, 255]);
    let saved = ok(
        &mut ari,
        "item_create",
        json!({"kind":"project","item":{"title":"Mural idea","text":""},
            "audience":"public","invitees":[],"media":[ai]}),
    );
    assert_eq!(saved["status"], "published", "{saved}");
    let mine = ok(
        &mut ari,
        "author_items",
        json!({"id":"me","kind":"project"}),
    );
    let titles: Vec<&str> = mine["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v["item"]["title"].as_str().unwrap())
        .collect();
    assert_eq!(titles, ["Mural idea", "Repair corner"]);
    assert_eq!(mine["items"][0]["labels"][0]["ai"], true, "{mine}");
    let public = ok(&mut cem, "item_get", json!({"id":saved["id"]}));
    assert_eq!(public["item"]["title"], "Mural idea");
}

/// The same account signed in on another device (Marco, 5 Dec 2026: "Not sent · Retry" on a
/// voice message whose upload had completed). A newly signed-in device is not in the chat's MLS
/// group until an enrolled device (the partner's, or one of the account's own) runs maintenance:
/// it reads the chat from the archive, uploads fine, but cannot encrypt, so `chat_send_media`
/// fails with `device_enrollment_pending`. `chat_live_state` tells the app (it shows the notice
/// and sends again once ready); the partner's maintenance enrolls it and the send goes through.
#[test]
fn a_newly_signed_in_device_sends_once_an_enrolled_device_adds_it() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut ari = account(&s, "ari_second");
    let mut bo = account(&s, "bo_second");
    let code = ok(&mut ari, "connection_code", json!({}));
    ok(&mut bo, "connection_scan", json!({"token":code["token"]}));
    let requests = ok(&mut ari, "connection_requests", json!({}));
    let request = requests
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["direction"] == "incoming")
        .unwrap()
        .clone();
    ok(&mut ari, "connection_accept", json!({"id":request["id"]}));
    ok(&mut bo, "peer_cards_sync", json!({}));
    let rows = ok(&mut ari, "connections", json!({}));
    let bo_id = rows[0]["peer"]["id"].as_str().unwrap().to_owned();
    let chat = ok(&mut ari, "chat_create", json!({"peer_id":bo_id}))["id"]
        .as_str()
        .unwrap()
        .to_owned();
    ok(
        &mut ari,
        "chat_send",
        json!({"id":chat,"text":"from the first device"}),
    );

    // The same account on a second device (email code + password, as the app's sign-in).
    let mut phone = AppleCore::new(&s.base).unwrap();
    let address = email(&s, "ari_second");
    let sent = ok(&mut phone, "email_code", json!({"email":address}));
    let vid = sent["verification_id"].as_str().unwrap().to_owned();
    ok(
        &mut phone,
        "login",
        json!({"email":address,"verification_id":vid,"code":mailbox_code(&vid),"password":PASSWORD}),
    );
    // It reads the chat (from the archive) like any other device.
    let history = ok(&mut phone, "chat_messages", json!({"id":chat}));
    assert!(
        history.to_string().contains("from the first device"),
        "{history}"
    );
    assert_eq!(
        ok(&mut phone, "chat_live_state", json!({"id":chat}))["live_state"],
        "device_enrollment_pending"
    );

    let voice = |core: &mut AppleCore| -> Result<Value, String> {
        let mut audio = b"\x00\x00\x00\x1cftypM4A \x00\x00\x00\x00M4A mp42isom".to_vec();
        audio.extend((0..60_000u32).map(|i| (i.wrapping_mul(2_654_435_761) >> 11) as u8));
        let begun = core
            .call(
                "media_begin",
                &json!({"chat":chat,"file":true}),
                Some(&audio),
            )
            .map_err(|e| e.to_string())?;
        let handle = begun["handle"].as_str().unwrap().to_owned();
        let mut done = 0;
        loop {
            let part = core
                .call(
                    "media_upload_part",
                    &json!({"handle":handle,"first":done,"count":2}),
                    None,
                )
                .map_err(|e| e.to_string())?;
            done = part["done"].as_u64().unwrap();
            if part["complete"] == true {
                break;
            }
        }
        let waveform: Vec<Value> = (0..64).map(|i| json!(i * 3)).collect();
        core.call(
            "chat_send_media",
            &json!({"id":chat,"text":"","reply_to":null,"media":[{
                "handle":handle,"kind":"audio","duration":4.2,
                "waveform":waveform,"mime":"audio/mp4","filename":"Voice message.m4a"}]}),
            None,
        )
        .map_err(|e| e.to_string())
    };
    let before =
        s.count("SELECT count(*) FROM media_objects WHERE purpose='chat_file' AND status='ready'");
    let refused = voice(&mut phone).unwrap_err();
    assert!(refused.contains("device_enrollment_pending"), "{refused}");
    // Exactly what staging showed: the upload completed, the message was never sent.
    assert_eq!(
        s.count("SELECT count(*) FROM media_objects WHERE purpose='chat_file' AND status='ready'"),
        before + 1
    );

    // The partner's app maintains the chat (what both apps now do for every chat, not only the
    // open one): the new device is added and its voice message goes through.
    ok(&mut bo, "group_maintain", json!({"id":chat}));
    assert_eq!(
        ok(&mut phone, "chat_live_state", json!({"id":chat}))["live_state"],
        "ready"
    );
    let sent = voice(&mut phone).unwrap_or_else(|e| panic!("send after enrollment: {e}"));
    let message = sent["id"].as_str().unwrap().to_owned();
    let got = ok(&mut bo, "chat_messages", json!({"id":chat}));
    assert!(got.to_string().contains(&message), "{got}");
    assert!(bo.chat_media(&chat, &message, 0, "full").is_ok());

    // A third device of the same account is added by the account's own first device, too.
    let mut tablet = AppleCore::new(&s.base).unwrap();
    let sent = ok(&mut tablet, "email_code", json!({"email":address}));
    let vid = sent["verification_id"].as_str().unwrap().to_owned();
    ok(
        &mut tablet,
        "login",
        json!({"email":address,"verification_id":vid,"code":mailbox_code(&vid),"password":PASSWORD}),
    );
    assert_eq!(
        ok(&mut tablet, "chat_live_state", json!({"id":chat}))["live_state"],
        "device_enrollment_pending"
    );
    ok(&mut ari, "group_maintain", json!({"id":chat}));
    assert_eq!(
        ok(&mut tablet, "chat_live_state", json!({"id":chat}))["live_state"],
        "ready"
    );
    ok(
        &mut tablet,
        "chat_send",
        json!({"id":chat,"text":"from the tablet"}),
    );
}

/// A new chat starts with every device of both people (a phone and a laptop, say), not only the
/// one whose key package the server happened to hand out first: each can send at once, without
/// waiting for a device already in the chat to come online and add it.
#[test]
fn a_new_chat_includes_every_signed_in_device_of_both_people() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut ari = account(&s, "ari_every");
    let mut bo = account(&s, "bo_every");
    let code = ok(&mut ari, "connection_code", json!({}));
    ok(&mut bo, "connection_scan", json!({"token":code["token"]}));
    let requests = ok(&mut ari, "connection_requests", json!({}));
    let request = requests
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["direction"] == "incoming")
        .unwrap()
        .clone();
    ok(&mut ari, "connection_accept", json!({"id":request["id"]}));
    ok(&mut bo, "peer_cards_sync", json!({}));
    let second = |name: &str| {
        let mut device = AppleCore::new(&s.base).unwrap();
        let address = email(&s, name);
        let sent = ok(&mut device, "email_code", json!({"email":address}));
        let vid = sent["verification_id"].as_str().unwrap().to_owned();
        ok(
            &mut device,
            "login",
            json!({"email":address,"verification_id":vid,"code":mailbox_code(&vid),"password":PASSWORD}),
        );
        device
    };
    // Both people are signed in on a second device before the chat exists.
    let mut ari_laptop = second("ari_every");
    let mut bo_laptop = second("bo_every");
    let rows = ok(&mut ari, "connections", json!({}));
    let bo_id = rows[0]["peer"]["id"].as_str().unwrap().to_owned();
    let chat = ok(&mut ari, "chat_create", json!({"peer_id":bo_id}))["id"]
        .as_str()
        .unwrap()
        .to_owned();
    // No device runs maintenance from here on: each is in the chat from the start.
    for (name, device) in [
        ("bo", &mut bo),
        ("bo_laptop", &mut bo_laptop),
        ("ari_laptop", &mut ari_laptop),
    ] {
        ok(device, "chat_messages", json!({"id":chat}));
        assert_eq!(
            ok(device, "chat_live_state", json!({"id":chat}))["live_state"],
            "ready",
            "{name}"
        );
        ok(
            device,
            "chat_send",
            json!({"id":chat,"text":format!("from {name}")}),
        );
    }
    let history = ok(&mut ari, "chat_messages", json!({"id":chat})).to_string();
    for name in ["bo", "bo_laptop", "ari_laptop"] {
        assert!(
            history.contains(&format!("from {name}")),
            "{name}: {history}"
        );
    }
}
