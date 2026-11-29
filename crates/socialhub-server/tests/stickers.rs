//! Private sticker libraries and the Telegram import (docs/specs/stickers.md): packs and
//! stickers are end-to-end encrypted owner records with owner-only artwork, synced to the
//! account's other devices; the Telegram helper passes Bot API files through (a local mock of
//! the Bot API here, with synthetic fixtures from scripts/stickers/make-fixtures.sh), signs
//! file tickets, caches nothing, is rate-limited and refuses guests.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::stickers::{telegram_pack_name, Part};
use std::{
    io::{BufRead, BufReader, Write},
    net::TcpListener,
    sync::{
        atomic::{AtomicUsize, Ordering},
        Arc,
    },
};

const TOKEN: &str = "123456:TEST-token";

fn fixture(name: &str) -> Vec<u8> {
    std::fs::read(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../frontend/tests/fixtures/stickers")
            .join(name),
    )
    .unwrap()
}

/// A local stand-in for the Telegram Bot API with one pack in all three formats.
struct BotApi {
    base: String,
    calls: Arc<AtomicUsize>,
}
impl BotApi {
    fn start() -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port());
        let calls = Arc::new(AtomicUsize::new(0));
        let counter = calls.clone();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { continue };
                let counter = counter.clone();
                std::thread::spawn(move || {
                    let mut reader = BufReader::new(stream.try_clone().unwrap());
                    let mut line = String::new();
                    reader.read_line(&mut line).unwrap();
                    loop {
                        let mut h = String::new();
                        reader.read_line(&mut h).unwrap();
                        if h.trim().is_empty() {
                            break;
                        }
                    }
                    counter.fetch_add(1, Ordering::SeqCst);
                    let path = line.split_whitespace().nth(1).unwrap_or("").to_owned();
                    let (status, body) = answer(&path);
                    let _ = write!(
                        stream,
                        "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                        body.len()
                    );
                    let _ = stream.write_all(&body);
                });
            }
        });
        Self { base, calls }
    }
}
fn answer(path: &str) -> (&'static str, Vec<u8>) {
    let ok = |v: Value| {
        (
            "200 OK",
            json!({"ok":true,"result":v}).to_string().into_bytes(),
        )
    };
    let bot = format!("/bot{TOKEN}/");
    let files = format!("/file/bot{TOKEN}/");
    if let Some(rest) = path.strip_prefix(&bot) {
        if rest.starts_with("getStickerSet?name=fixture_pack") {
            return ok(
                json!({"name":"fixture_pack","title":"Fixture pack","sticker_type":"regular","stickers":[
                    {"file_id":"STATIC_FILE_01","file_unique_id":"u1","type":"regular","width":512,"height":512,"is_animated":false,"is_video":false,"emoji":"😀","file_size":888,"thumbnail":{"file_id":"STATIC_THUMB_01","width":128,"height":128}},
                    {"file_id":"ANIMATED_FILE_1","file_unique_id":"u2","type":"regular","width":512,"height":512,"is_animated":true,"is_video":false,"emoji":"🎉","thumbnail":{"file_id":"ANIMATED_THUMB1","width":128,"height":128}},
                    {"file_id":"VIDEO_FILE_0001","file_unique_id":"u3","type":"regular","width":512,"height":512,"is_animated":false,"is_video":true,"emoji":"🐝","thumbnail":{"file_id":"VIDEO_THUMB_001","width":128,"height":128}},
                    {"file_id":"EVIL_FILE_00001","file_unique_id":"u4","type":"regular","width":512,"height":512,"is_animated":false,"is_video":false,"emoji":"😈"}
                ]}),
            );
        }
        if rest.starts_with("getStickerSet") {
            return (
                "400 Bad Request",
                br#"{"ok":false,"error_code":400,"description":"Bad Request: STICKERSET_INVALID"}"#
                    .to_vec(),
            );
        }
        if let Some(id) = rest.strip_prefix("getFile?file_id=") {
            let file_path = match id {
                "STATIC_FILE_01" => "stickers/file_1.webp",
                "STATIC_THUMB_01" => "thumbnails/file_1.webp",
                "ANIMATED_FILE_1" => "stickers/file_2.tgs",
                "ANIMATED_THUMB1" => "thumbnails/file_2.webp",
                "VIDEO_THUMB_001" => "thumbnails/file_3.webp",
                "VIDEO_FILE_0001" => "stickers/file_3.webm",
                _ => "documents/file_9.pdf",
            };
            return ok(
                json!({"file_id":id,"file_unique_id":"x","file_size":1000,"file_path":file_path}),
            );
        }
    }
    if let Some(rest) = path.strip_prefix(&files) {
        let name = match rest {
            "stickers/file_1.webp" => "static.webp",
            "thumbnails/file_1.webp" => "static-thumb.webp",
            "stickers/file_2.tgs" => "animated.tgs",
            "thumbnails/file_2.webp" => "animated-thumb.webp",
            "thumbnails/file_3.webp" => "video-thumb.webp",
            "stickers/file_3.webm" => "video.webm",
            _ => return ("404 Not Found", vec![]),
        };
        return ("200 OK", fixture(name));
    }
    (
        "404 Not Found",
        br#"{"ok":false,"error_code":404,"description":"Not Found"}"#.to_vec(),
    )
}

fn with_bot(api: &BotApi) -> System {
    let base = api.base.clone();
    System::configured(move |s| {
        s.telegram_bot_token = Some(TOKEN.into());
        s.telegram_api_base = base;
    })
}
fn part(data: &[u8]) -> Part<'_> {
    Part {
        data,
        width: 512,
        height: 512,
    }
}

#[test]
fn own_pack_is_encrypted_synced_renamed_reordered_and_deleted() {
    let system = System::new();
    let mut phone = system.user("sticker_owner", false);
    let mut laptop = system.client();
    sign_in(&mut laptop, &email(&system, "sticker_owner"), PASSWORD).unwrap();

    let pack = phone.sticker_pack_create("Garden cut-outs", None).unwrap();
    let pack_id = field(&pack, "id");
    let webp = fixture("static.webp");
    let sticker = phone
        .sticker_add(&pack_id, part(&webp), Some("🌱"), None, None)
        .unwrap();
    assert_eq!(sticker["format"], "webp");
    assert_eq!(sticker["emoji"], "🌱");
    let second = phone.sticker_pack_create("Second", None).unwrap();

    // Second device: same library, same bytes.
    let library = laptop.sticker_library().unwrap();
    let packs = library["packs"].as_array().unwrap();
    assert_eq!(packs.len(), 2);
    assert_eq!(packs[0]["title"], "Garden cut-outs");
    assert_eq!(packs[0]["stickers"][0]["emoji"], "🌱");
    let sid = field(&packs[0]["stickers"][0], "id");
    assert_eq!(laptop.sticker_bytes(&sid, "main").unwrap(), webp);

    // Nothing readable on the server: titles, emoji and artwork are ciphertext only.
    let rows = system.json("SELECT coalesce(json_agg(envelope),'[]'::json) FROM encrypted_records WHERE purpose LIKE 'sticker%'");
    for marker in ["Garden", "cut-outs", "🌱", "webp", "Second"] {
        assert!(!rows.to_string().contains(marker), "record leaks {marker}");
    }
    let object = system.object(sticker["main"]["object_id"].as_str().unwrap());
    assert!(
        !object.windows(4).any(|w| w == b"WEBP"),
        "artwork stored in plaintext"
    );
    assert!(!object.windows(4).any(|w| w == b"RIFF"));

    // Rename and reorder from the laptop, seen on the phone.
    laptop
        .sticker_pack_update(&pack_id, &json!({"title":"Garden"}))
        .unwrap();
    laptop
        .sticker_packs_reorder(&[field(&second, "id"), pack_id.clone()])
        .unwrap();
    let library = phone.sticker_library().unwrap();
    assert_eq!(library["packs"][0]["title"], "Second");
    assert_eq!(library["packs"][1]["title"], "Garden");

    // Artwork is owner-only.
    let mut other = system.user("sticker_stranger", false);
    fail(other.download_file(&sticker["main"]), "404");

    // Deleting the pack removes its stickers everywhere and frees the storage at once.
    phone.sticker_pack_delete(&pack_id).unwrap();
    let library = laptop.sticker_library().unwrap();
    assert_eq!(library["packs"].as_array().unwrap().len(), 1);
    assert_eq!(
        system.count(
            "SELECT count(*) FROM encrypted_records WHERE purpose='sticker' AND NOT deleted"
        ),
        0
    );
    assert_eq!(
        system.count("SELECT count(*) FROM attachments WHERE purpose='sticker' AND (expires_at IS NULL OR expires_at>now())"),
        0
    );
    system.maintain();
    assert_eq!(
        system.count(
            "SELECT count(*) FROM attachments WHERE purpose='sticker' AND status<>'expired'"
        ),
        0
    );
}

#[test]
fn pack_and_storage_limits_and_guests() {
    let system = System::configured(|s| {
        s.limits.stickers.per_pack = 2;
        s.limits.stickers.packs = 2;
        s.limits.stickers.storage_bytes = 3000;
    });
    let mut a = system.user("sticker_limits", false);
    let pack = field(&a.sticker_pack_create("One", None).unwrap(), "id");
    let webp = fixture("static.webp");
    a.sticker_add(&pack, part(&webp), None, None, None).unwrap();
    a.sticker_add(&pack, part(&webp), None, None, None).unwrap();
    fail(
        a.sticker_add(&pack, part(&webp), None, None, None),
        "pack_full",
    );
    a.sticker_pack_create("Two", None).unwrap();
    fail(a.sticker_pack_create("Three", None), "sticker_pack_limit");
    // Storage across packs: 3000 bytes hold two small stickers' ciphertext, not a third.
    let pack2 = a.sticker_library().unwrap()["packs"][1]["id"]
        .as_str()
        .unwrap()
        .to_owned();
    fail(
        a.sticker_add(&pack2, part(&webp), None, None, None),
        "sticker_storage_limit",
    );
    fail(
        a.sticker_add(
            &pack2,
            part(b"\xff\xd8\xff\xe0 not a sticker"),
            None,
            None,
            None,
        ),
        "unsupported_sticker_type",
    );

    // Guests: no library on the server, no creating, no importing.
    let mut guest = system.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("cli").unwrap();
    assert_eq!(guest.sticker_library().unwrap()["packs"], json!([]));
    fail(guest.sticker_pack_create("Mine", None), "account_required");
    fail(
        guest.telegram_sticker_set("fixture_pack"),
        "account_required",
    );
    let r = system.request(
        "GET",
        "/stickers/telegram/sets/fixture_pack",
        guest.token.as_str(),
        json!(null),
    );
    assert_eq!(r.status(), 403);

    let config = a.get("/client-config").unwrap();
    assert_eq!(config["stickers"]["per_pack"], 2);
    assert_eq!(config["stickers"]["telegram_import"], false);
    fail(
        a.telegram_sticker_set("fixture_pack"),
        "telegram_import_unavailable",
    );
}

#[test]
fn telegram_import_all_formats_with_tickets_and_no_cache() {
    let api = BotApi::start();
    let system = with_bot(&api);
    let mut a = system.user("sticker_importer", false);
    assert_eq!(
        a.get("/client-config").unwrap()["stickers"]["telegram_import"],
        true
    );

    let set = a
        .telegram_sticker_set("https://t.me/addstickers/fixture_pack")
        .unwrap();
    assert_eq!(set["title"], "Fixture pack");
    assert_eq!(set["link"], "https://t.me/addstickers/fixture_pack");
    let stickers = set["stickers"].as_array().unwrap();
    let formats: Vec<&str> = stickers
        .iter()
        .map(|s| s["format"].as_str().unwrap())
        .collect();
    assert_eq!(formats, ["webp", "tgs", "webm", "webp"]);
    assert!(!set.to_string().contains("file_path") && !set.to_string().contains(TOKEN));

    // The device fetches, converts (here: keeps) and stores each file encrypted.
    let pack = a
        .sticker_pack_create(
            set["title"].as_str().unwrap(),
            Some(
                json!({"name":set["name"],"title":set["title"],"sticker_type":set["sticker_type"]}),
            ),
        )
        .unwrap();
    let pack_id = field(&pack, "id");
    assert_eq!(
        pack["source"]["link"],
        "https://t.me/addstickers/fixture_pack"
    );
    let mut failed = vec![];
    for (item, expected) in stickers.iter().zip(
        ["static.webp", "animated.tgs", "video.webm"]
            .iter()
            .map(Some)
            .chain([None]),
    ) {
        match a.telegram_sticker_file(item) {
            Ok(bytes) => {
                assert_eq!(Some(&bytes), expected.map(|e| fixture(e)).as_ref());
                let thumb = a.telegram_sticker_file(&item["thumbnail"]).unwrap();
                a.sticker_add(
                    &pack_id,
                    part(&bytes),
                    item["emoji"].as_str(),
                    Some(Part {
                        data: &thumb,
                        width: 128,
                        height: 128,
                    }),
                    None,
                )
                .unwrap();
            }
            Err(e) => failed.push((item["file_id"].clone(), e.to_string())),
        }
    }
    // A file that is not a sticker is never passed through.
    assert_eq!(
        failed,
        [(
            json!("EVIL_FILE_00001"),
            "422: not_a_sticker_file".to_owned()
        )]
    );
    let library = a.sticker_library().unwrap();
    let saved = library["packs"][0]["stickers"].as_array().unwrap();
    let formats: Vec<&str> = saved
        .iter()
        .map(|s| s["format"].as_str().unwrap())
        .collect();
    assert_eq!(formats, ["webp", "tgs", "webm"]);
    let rows = system.json("SELECT coalesce(json_agg(envelope),'[]'::json) FROM encrypted_records");
    for marker in ["fixture_pack", "Fixture pack", "t.me", "🎉"] {
        assert!(!rows.to_string().contains(marker), "record leaks {marker}");
    }

    // Tickets bind the file to this account; nothing is cached: every lookup asks Telegram.
    let mut b = system.user("sticker_other", false);
    fail(b.telegram_sticker_file(&stickers[0]), "invalid_ticket");
    fail(
        b.telegram_sticker_file(&json!({"file_id":"STATIC_FILE_01","ticket":"9999999999.0000"})),
        "invalid_ticket",
    );
    let before = api.calls.load(Ordering::SeqCst);
    a.telegram_sticker_set("fixture_pack").unwrap();
    assert_eq!(api.calls.load(Ordering::SeqCst), before + 1);
    assert_eq!(
        system.count("SELECT count(*) FROM information_schema.tables WHERE table_schema=current_schema() AND table_name LIKE '%telegram%'"),
        0
    );

    // Unknown packs and links that are not sticker packs.
    fail(
        a.telegram_sticker_set("t.me/addstickers/missing_pack"),
        "sticker_pack_not_found",
    );
    fail(
        a.telegram_sticker_set("https://t.me/+PrivateInvite"),
        "not_a_sticker_link",
    );
    fail(
        a.telegram_sticker_set("https://example.org/x"),
        "invalid_sticker_link",
    );
    let r = system.request(
        "GET",
        "/stickers/telegram/sets/9bad",
        a.token.as_str(),
        json!(null),
    );
    assert_eq!(r.status(), 422);
    assert_eq!(
        telegram_pack_name("tg://addstickers?set=fixture_pack").unwrap(),
        "fixture_pack"
    );
}

#[test]
fn telegram_lookups_and_files_are_rate_limited_per_account() {
    let api = BotApi::start();
    let base = api.base.clone();
    let system = System::configured(move |s| {
        s.telegram_bot_token = Some(TOKEN.into());
        s.telegram_api_base = base;
        s.limits.stickers.telegram_sets =
            socialhub_server::limits::Window::new(Some(2), None, None);
        s.limits.stickers.telegram_files =
            socialhub_server::limits::Window::new(Some(3), None, None);
    });
    let mut a = system.user("sticker_rate", false);
    let set = a.telegram_sticker_set("fixture_pack").unwrap();
    a.telegram_sticker_set("fixture_pack").unwrap();
    fail(
        a.telegram_sticker_set("fixture_pack"),
        "telegram_rate_limited",
    );
    for _ in 0..3 {
        a.telegram_sticker_file(&set["stickers"][0]).unwrap();
    }
    fail(
        a.telegram_sticker_file(&set["stickers"][0]),
        "telegram_rate_limited",
    );
    // Per account: someone else is not affected.
    let mut b = system.user("sticker_rate_b", false);
    b.telegram_sticker_set("fixture_pack").unwrap();
}

fn chat_system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
    })
}
fn last_body(c: &mut Sdk, chat: &str) -> (String, Value) {
    let history = c.history(chat).unwrap();
    let last = history.as_array().unwrap().last().unwrap().clone();
    (field(&last, "id"), last["body"].clone())
}

#[test]
fn own_stickers_travel_with_their_artwork_in_direct_and_group_chats() {
    let s = chat_system();
    let mut alice = s.user("sticker_sender", false);
    alice.publish_device().unwrap();
    let mut bob = s.user("sticker_receiver", false);
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();

    let pack = alice
        .sticker_pack_create(
            "Mine",
            Some(json!({"name":"fixture_pack","title":"Fixture pack"})),
        )
        .unwrap();
    let pack_id = field(&pack, "id");
    let tgs = fixture("animated.tgs");
    let thumb = fixture("animated-thumb.webp");
    let sticker = alice
        .sticker_add(
            &pack_id,
            part(&tgs),
            Some("🎉"),
            Some(Part {
                data: &thumb,
                width: 128,
                height: 128,
            }),
            None,
        )
        .unwrap();
    let own_id = format!("own/{}", field(&sticker, "id"));

    // One-to-one: bob has no such pack and still sees it; no pack link unless shared.
    let direct = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&direct).unwrap();
    alice
        .send_chat_sticker(&direct, &own_id, "🎉 from Mine")
        .unwrap();
    let (message, body) = last_body(&mut bob, &direct);
    assert_eq!(body["text"], "Sticker: 🎉 from Mine");
    assert_eq!(body["sticker"]["format"], "tgs");
    assert_eq!(body["sticker"]["emoji"], "🎉");
    assert!(body["sticker"]["pack"].is_null());
    assert_eq!(
        bob.chat_sticker_bytes(&direct, &message, "media").unwrap(),
        tgs
    );
    assert_eq!(
        bob.chat_sticker_bytes(&direct, &message, "still").unwrap(),
        thumb
    );
    fail(
        bob.chat_sticker_bytes(&direct, &message, "anim"),
        "sticker_part_missing",
    );
    // A fresh key per send: the chat copy is a different object from the library one.
    assert_ne!(
        body["sticker"]["media"]["object_id"],
        sticker["main"]["object_id"]
    );
    assert_ne!(body["sticker"]["media"]["key"], sticker["main"]["key"]);

    // Group chat with the pack link shared (opt-in).
    alice
        .sticker_pack_update(&pack_id, &json!({"share": true}))
        .unwrap();
    let group = alice
        .create_group("Sticker group", &[id(&bob.account)], None)
        .unwrap();
    bob.sync_chat(&group).unwrap();
    alice
        .send_chat_sticker(&group, &own_id, "🎉 from Mine")
        .unwrap();
    let (message, body) = last_body(&mut bob, &group);
    assert_eq!(
        body["sticker"]["pack"],
        json!({"title":"Fixture pack","link":"https://t.me/addstickers/fixture_pack"})
    );
    assert_eq!(
        bob.chat_sticker_bytes(&group, &message, "media").unwrap(),
        tgs
    );
    // The manifest of one chat cannot be used from another.
    fail(
        bob.chat_sticker_bytes(&direct, &message, "media"),
        "message_not_found",
    );

    // Nothing readable in the stored packets or attachments.
    let stored = s
        .json("SELECT coalesce(json_agg(packet),'[]'::json) FROM chat_messages")
        .to_string();
    for marker in ["own/", "Fixture pack", "t.me", "🎉"] {
        assert!(!stored.contains(marker), "chat packet leaks {marker}");
    }
    // Only own stickers by their library id; a made-up one is refused before anything is sent.
    fail(
        alice.send_chat_sticker(&direct, "own/not-a-uuid", "x"),
        "invalid_sticker",
    );
    fail(
        alice.send_chat_sticker(&direct, &format!("own/{}", uuid::Uuid::new_v4()), "x"),
        "sticker_not_found",
    );
}
