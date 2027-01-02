//! Voice messages, any file type and receiver-side transcripts in chats
//! (docs/specs/chat-files.md) against the real server: `chat_file` objects are uploaded in
//! encrypted chunks (any type, up to `limits.chat_file_bytes`), members decrypt the same bytes in
//! one-to-one and group chats, the waveform travels inside the encrypted message, guests cannot
//! send, and a transcript companion is encrypted for the whole chat.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;

fn bytes(len: usize, seed: u8) -> Vec<u8> {
    let mut v = Vec::with_capacity(len);
    let mut x = (seed as u32).wrapping_mul(2_654_435_761).wrapping_add(11);
    while v.len() < len {
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        v.push(x as u8);
    }
    v
}
fn pdf(len: usize) -> Vec<u8> {
    let mut v = b"%PDF-1.7\n".to_vec();
    v.extend(bytes(len - v.len(), 3));
    v
}
fn m4a(len: usize) -> Vec<u8> {
    let mut v = b"\x00\x00\x00\x1cftypM4A \x00\x00\x00\x00M4A mp42isom".to_vec();
    v.extend(bytes(len - v.len(), 5));
    v
}

fn upload(c: &mut Sdk, chat: &str, data: &[u8]) -> Value {
    let m = c
        .prepare_media(&mut MemorySource(data), "chat_file", Some(chat), None)
        .unwrap();
    c.upload_media(&m, &mut MemorySource(data)).unwrap();
    m
}
fn voice(c: &mut Sdk, chat: &str, data: &[u8]) -> Value {
    let waveform: Vec<u64> = (0..64).map(|i| (i * 4) % 256).collect();
    json!({"kind":"audio","duration_ms":7_400,"waveform":waveform,"mime":"audio/mp4","filename":"voice.m4a","file":upload(c, chat, data)})
}
fn file(c: &mut Sdk, chat: &str, data: &[u8], name: &str) -> Value {
    let m = upload(c, chat, data);
    json!({"kind":"file","filename":name,"mime":"application/pdf","size":m["size"],"file":m})
}
fn last(c: &mut Sdk, chat: &str) -> Value {
    c.history(chat)
        .unwrap()
        .as_array()
        .unwrap()
        .last()
        .unwrap()
        .clone()
}

#[test]
fn voice_messages_files_limits_guests_and_transcripts() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        // A small cap keeps the test fast; the default is 100 MiB (limits.rs).
        s.limits.chat_file_bytes = 6 * 1024 * 1024;
    });
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bobby", true);
    let mut carol = s.user("carol", true);
    for c in [&mut bob, &mut carol] {
        connect(&mut alice, c);
        c.publish_device().unwrap();
    }
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();

    // A voice message and a 5 MB PDF (several chunks), sent in one message.
    let audio = m4a(180_000);
    let doc = pdf(5 * 1024 * 1024 + 17);
    let items = vec![
        voice(&mut alice, &chat, &audio),
        file(&mut alice, &chat, &doc, "Plan.pdf"),
    ];
    alice.send_chat_media(&chat, "", items).unwrap();
    let message = last(&mut bob, &chat);
    let id_ = message["id"].as_str().unwrap().to_owned();
    let body = &message["body"];
    assert_eq!(body["media"][0]["kind"], "audio");
    assert_eq!(body["media"][0]["waveform"].as_array().unwrap().len(), 64);
    assert_eq!(body["media"][0]["duration_ms"], 7_400);
    assert_eq!(body["media"][1]["filename"], "Plan.pdf");
    assert_eq!(bob.chat_media(&chat, &id_, 0, "full").unwrap(), audio);
    assert_eq!(bob.chat_media(&chat, &id_, 1, "full").unwrap(), doc);
    // One size only for voice; a file has a thumb only when its sender added a document
    // preview (b6e326e5), and this one has none.
    fail(
        bob.chat_media(&chat, &id_, 0, "thumb"),
        "invalid_media_part",
    );
    fail(
        bob.chat_media(&chat, &id_, 1, "thumb"),
        "404: media_part_unavailable",
    );
    assert_eq!(
        s.count("SELECT count(*) FROM media_objects WHERE purpose='chat_file'"),
        2
    );
    // Any type: a ZIP-like and a plain text file go through as well.
    let zip = [b"PK\x03\x04".to_vec(), bytes(3000, 9)].concat();
    let text = b"hello, plain text file\n".repeat(10);
    let more = vec![
        file(&mut alice, &chat, &zip, "tools.zip"),
        file(&mut alice, &chat, &text, "notes.txt"),
    ];
    alice.send_chat_media(&chat, "two more", more).unwrap();
    let m = last(&mut bob, &chat);
    let mid = m["id"].as_str().unwrap().to_owned();
    assert_eq!(bob.chat_media(&chat, &mid, 0, "full").unwrap(), zip);
    assert_eq!(bob.chat_media(&chat, &mid, 1, "full").unwrap(), text);

    // Nothing readable on the server: no chunk holds plaintext, no packet the names.
    let chunks: Vec<Vec<u8>> = s
        .runtime
        .block_on(
            sqlx::query_scalar::<_, String>(
                "SELECT object_id || '-' || lpad(chunk_index::text, 6, '0') FROM media_chunks",
            )
            .fetch_all(&s.state.pool),
        )
        .unwrap()
        .iter()
        .map(|key| s.object(&format!("media-{key}")))
        .collect();
    for probe in [&audio[100..132], &doc[4000..4032], &text[0..22]] {
        assert!(!chunks
            .iter()
            .any(|c| c.windows(probe.len()).any(|w| w == probe)));
    }
    let packets = s
        .json("SELECT coalesce(json_agg(packet),'[]'::json) FROM chat_messages")
        .to_string();
    for marker in ["Plan.pdf", "voice.m4a", "waveform", "notes.txt"] {
        assert!(!packets.contains(marker), "{marker} in a stored packet");
    }

    // Over the server's limit: refused (413) before anything is stored.
    let big = pdf(6 * 1024 * 1024 + 1);
    fail(
        alice
            .prepare_media(&mut MemorySource(&big), "chat_file", Some(&chat), None)
            .and_then(|m| alice.upload_media(&m, &mut MemorySource(&big)).map(|_| m)),
        "file_too_large",
    );
    // The client's own cap (100 MiB) refuses larger files before encrypting.
    let huge = vec![0u8; socialhub_client_core::MAX_CHAT_FILE as usize + 1];
    fail(
        alice.prepare_media(&mut MemorySource(&huge), "chat_file", Some(&chat), None),
        "file_too_large",
    );
    // A voice item without a waveform, or a file whose size doesn't match, is refused.
    let bad = upload(&mut alice, &chat, &audio);
    fail(
        alice.send_chat_media(
            &chat,
            "",
            vec![json!({"kind":"audio","duration_ms":1000,"file":bad})],
        ),
        "invalid_chat_media",
    );

    // Voice messages stop at 10 minutes: a longer one is refused when sending.
    let long = json!({"kind":"audio","duration_ms":601_001,"waveform":[1,2,3],"mime":"audio/mp4",
        "filename":"voice.m4a","file":upload(&mut alice, &chat, &audio)});
    fail(
        alice.send_chat_media(&chat, "", vec![long]),
        "invalid_chat_media",
    );

    // A group: Carol sends a voice message, everyone plays the same bytes.
    let group = alice
        .create_group("Voices", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    bob.sync_chat(&group).unwrap();
    carol.sync_chat(&group).unwrap();
    let hers = m4a(90_000);
    let v = vec![voice(&mut carol, &group, &hers)];
    carol.send_chat_media(&group, "", v).unwrap();
    let gm = last(&mut alice, &group)["id"].as_str().unwrap().to_owned();
    assert_eq!(alice.chat_media(&group, &gm, 0, "full").unwrap(), hers);
    assert_eq!(bob.chat_media(&group, &gm, 0, "full").unwrap(), hers);

    // Guests receive but cannot send voice messages or files.
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("web").unwrap();
    connect(&mut alice, &mut guest);
    fail(
        guest.prepare_media(&mut MemorySource(&audio), "chat_file", Some(&chat), None),
        "account_required",
    );

    // A receiver publishes an encrypted companion. It is projected onto the original
    // audio for both sides, with no extra line or owner record.
    let before = s.count("SELECT count(*) FROM chat_messages");
    bob.save_transcript_as(
        &chat,
        &id_,
        0,
        "Bring the drill on Friday.",
        Some("en"),
        true,
    )
    .unwrap();
    alice
        .save_transcript(&chat, &id_, 0, "A competing result", None)
        .unwrap();
    assert_eq!(s.count("SELECT count(*) FROM chat_messages"), before + 1);
    assert_eq!(
        s.count("SELECT count(*) FROM encrypted_records WHERE purpose='transcript'"),
        0
    );
    for client in [&mut alice, &mut bob] {
        let messages = client.history(&chat).unwrap();
        let original = messages
            .as_array()
            .unwrap()
            .iter()
            .find(|m| m["id"] == id_)
            .unwrap();
        assert_eq!(
            original["body"]["media"][0]["transcript"],
            json!({"text":"Bring the drill on Friday.","lang":"en","rough":true})
        );
        assert_eq!(messages.as_array().unwrap().len(), 2);
        assert_eq!(client.chat_media(&chat, &id_, 0, "full").unwrap(), audio);
    }
    let packets = s
        .json("SELECT json_agg(packet) FROM chat_messages")
        .to_string();
    assert!(!packets.contains("Bring the drill"));
    fail(
        bob.save_transcript(&chat, &id_, 0, "  ", None),
        "invalid_transcript",
    );
    fail(
        bob.save_transcript(&chat, &id_, 1, "This is not a voice message", None),
        "invalid_transcript_target",
    );

    // Guests can still download a voice message and share an on-device transcript.
    guest.publish_device().unwrap();
    let direct = alice.create_chat(&[id(&guest.account)]).unwrap();
    let item = voice(&mut alice, &direct, &audio);
    fail(
        guest.send_chat_media(&direct, "", vec![item.clone()]),
        "account_required",
    );
    let sent = alice.send_chat_media(&direct, "", vec![item]).unwrap();
    let message = field(&sent, "id");
    guest.sync_chat(&direct).unwrap();
    assert_eq!(
        guest.chat_media(&direct, &message, 0, "full").unwrap(),
        audio
    );
    guest
        .save_transcript(&direct, &message, 0, "The guest's transcript", None)
        .unwrap();
    assert_eq!(
        last(&mut alice, &direct)["body"]["media"][0]["transcript"]["text"],
        "The guest's transcript"
    );
    assert_eq!(
        guest.chat_media(&direct, &message, 0, "full").unwrap(),
        audio
    );
}

/// Guest and Plus: guests send files too, smaller ones, so many a day, and kept for a shorter time.
#[test]
fn what_may_be_sent_follows_the_plan() {
    use socialhub_server::limits::{ChatFiles, ChatFilesByPlan};
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.promo.slots = 0;
        s.limits.chat_files_by_plan = Some(ChatFilesByPlan {
            guest: ChatFiles {
                file_bytes: 100_000,
                day_bytes: Some(250_000),
                days: 7,
            },
            paid: ChatFiles {
                file_bytes: 300_000,
                day_bytes: None,
                days: 30,
            },
        });
    });
    let mut alice = s.user("alice", true);
    s.sql("UPDATE accounts SET plan='plus'");
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("web").unwrap();
    connect(&mut alice, &mut guest);
    guest.publish_device().unwrap();
    alice.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&guest.account)]).unwrap();
    guest.sync_chat(&chat).unwrap();
    let limits = guest.my_limits().unwrap();
    assert_eq!(limits["file_bytes"], 100_000);
    assert_eq!(limits["files_left_today"], 250_000);
    assert_eq!(limits["plus"]["file_bytes"], 300_000);

    // A guest's file arrives, and waits seven days.
    let small = pdf(90_000);
    let item = file(&mut guest, &chat, &small, "Plan.pdf");
    let object = item["file"]["object_id"].as_str().unwrap().to_owned();
    guest.send_chat_media(&chat, "here", vec![item]).unwrap();
    alice.sync_chat(&chat).unwrap();
    let message = last(&mut alice, &chat)["id"].as_str().unwrap().to_owned();
    assert_eq!(alice.chat_media(&chat, &message, 0, "full").unwrap(), small);
    let days = |object: &str| {
        s.count(&format!("SELECT round(extract(epoch FROM expires_at-created_at)/86400)::bigint FROM media_objects WHERE id='{object}'"))
    };
    assert_eq!(days(&object), 7);

    // Ten with a long description in one message: more than a guest's text message may have.
    let mut items = vec![];
    for n in 0..10 {
        let mut item = file(&mut guest, &chat, &pdf(1_000), &format!("Plan {n}.pdf"));
        item["summary"] = json!(vec!["a".repeat(450); 4]);
        items.push(item);
    }
    guest.send_chat_media(&chat, "ten", items).unwrap();
    alice.sync_chat(&chat).unwrap();
    let ten = last(&mut alice, &chat)["id"].as_str().unwrap().to_owned();
    assert_eq!(
        alice.chat_media(&chat, &ten, 9, "full").unwrap(),
        pdf(1_000)
    );
    s.sql("UPDATE media_objects SET created_at=created_at-interval '2 days' WHERE purpose='chat_file'");
    let limits = guest.my_limits().unwrap();
    assert_eq!(limits["files_left_today"], 250_000);
    let item = file(&mut guest, &chat, &small, "Plan.pdf");
    guest.send_chat_media(&chat, "again", vec![item]).unwrap();

    // One file too big; then the day is used up, also when a file was taken back.
    let try_upload = |c: &mut Sdk, len: usize| {
        let data = pdf(len);
        let m = c
            .prepare_media(&mut MemorySource(&data), "chat_file", Some(&chat), None)
            .unwrap();
        c.upload_media(&m, &mut MemorySource(&data)).map(|_| m)
    };
    fail(try_upload(&mut guest, 100_001), "file_too_large");
    let second = try_upload(&mut guest, 100_000).unwrap();
    s.sql(&format!(
        "UPDATE media_objects SET status='expired' WHERE id='{}'",
        second["object_id"].as_str().unwrap()
    ));
    fail(try_upload(&mut guest, 90_000), "daily_files_limit");
    try_upload(&mut guest, 40_000).unwrap();

    // With Plus larger ones, for thirty days. Still no upload outside chats for guests.
    let big = try_upload(&mut alice, 300_000).unwrap();
    assert_eq!(days(big["object_id"].as_str().unwrap()), 30);
    fail(try_upload(&mut alice, 300_001), "file_too_large");
    fail(
        guest.prepare_media(&mut MemorySource(&small), "post", None, None),
        "account_required",
    );
}
