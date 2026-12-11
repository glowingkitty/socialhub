//! Voice messages, any file type and receiver-side transcripts in chats
//! (docs/specs/chat-files.md) against the real server: `chat_file` objects are uploaded in
//! encrypted chunks (any type, up to `limits.chat_file_bytes`), members decrypt the same bytes in
//! one-to-one and group chats, the waveform travels inside the encrypted message, guests cannot
//! send, and a receiver's transcript is an owner record the server cannot read.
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

    // Transcripts: Bob (the receiver) saves his; it is an owner record the server cannot read,
    // only Bob's devices see it, and the audio is never involved.
    let saved_before = s.count("SELECT count(*) FROM media_objects");
    bob.save_transcript(
        &chat,
        &id_,
        0,
        "Bring the drill on Friday, please.",
        Some("en"),
    )
    .unwrap();
    assert_eq!(
        bob.transcripts(&chat).unwrap()[format!("{id_}/0")]["text"],
        "Bring the drill on Friday, please."
    );
    assert_eq!(s.count("SELECT count(*) FROM media_objects"), saved_before);
    let records = s
        .json("SELECT coalesce(json_agg(envelope),'[]'::json) FROM encrypted_records WHERE purpose='transcript'")
        .to_string();
    assert!(records.len() > 100 && !records.contains("drill") && !records.contains(&id_));
    assert_eq!(alice.transcripts(&chat).unwrap(), json!({}));
    let mut fresh = s.client();
    sign_in(&mut fresh, bob.email.as_str().unwrap(), PASSWORD).unwrap();
    assert_eq!(
        fresh.transcripts(&chat).unwrap()[format!("{id_}/0")]["language"],
        "en"
    );
    // A rough one from the web's in-browser model is marked on every device ...
    bob.save_transcript_as(&chat, &id_, 0, "Bring the dril on Friday.", None, true)
        .unwrap();
    assert_eq!(
        fresh.transcripts(&chat).unwrap()[format!("{id_}/0")]["rough"],
        true
    );
    // ... and saving again replaces it (one record per voice message), unmarked.
    bob.save_transcript(&chat, &id_, 0, "Bring the drill on Friday.", None)
        .unwrap();
    assert!(fresh.transcripts(&chat).unwrap()[format!("{id_}/0")]
        .get("rough")
        .is_none());
    assert_eq!(
        s.count(
            "SELECT count(*) FROM encrypted_records WHERE purpose='transcript' AND NOT deleted"
        ),
        1
    );
    fail(
        bob.save_transcript(&chat, &id_, 0, "  ", None),
        "invalid_transcript",
    );
    // A guest keeps theirs on the device.
    guest
        .save_transcript(&chat, &id_, 0, "Guest copy", None)
        .unwrap();
    assert_eq!(
        guest.transcripts(&chat).unwrap()[format!("{id_}/0")]["text"],
        "Guest copy"
    );
}
