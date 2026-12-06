//! End-to-end encrypted media: chunked upload/download through real CLI devices (chat video with
//! preview, seek, offline queue and resume, private post images), plus SDK-level resumability,
//! integrity, caching, authorization and retention checks.
mod common;
use common::cli::Cli;
use common::*;
use serde_json::json;
use socialhub_client_core::media::{ChunkCache, MemorySource, NoCache};
use std::collections::BTreeMap;

const MIB: usize = 1024 * 1024;

/// A fake MP4 (valid `ftyp` box) with incompressible-looking content.
fn video(len: usize, seed: u32) -> Vec<u8> {
    let mut v = b"\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom".to_vec();
    let mut x = seed.wrapping_mul(2_654_435_761).wrapping_add(1);
    while v.len() < len {
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        v.push(x as u8);
    }
    v
}
fn jpeg(len: usize, seed: u8) -> Vec<u8> {
    let mut v = vec![0xFF, 0xD8, 0xFF, 0xE0];
    v.extend((0..len).map(|i| (i as u8).wrapping_mul(13).wrapping_add(seed)));
    v
}
fn file(system: &System, name: &str, data: &[u8]) -> String {
    let path = system.local_path(name);
    std::fs::write(&path, data).unwrap();
    path.to_str().unwrap().into()
}

#[test]
fn cli_chat_video_preview_seek_offline_resume_and_private_post_media() {
    let system = System::new();
    let alice = Cli::new(&system, "media-alice");
    let bob = Cli::new(&system, "media-bob");
    let eve = Cli::new(&system, "media-eve");
    alice.signup(&system, "media_alice");
    let bob_id = id(&bob.signup(&system, "media_bob"));
    eve.signup(&system, "media_eve");
    // Remote connection requests need paid profiles on both sides.
    alice.run(&["development-entitlement"]);
    bob.run(&["development-entitlement"]);
    let request = alice.run(&["connect", &bob_id]);
    bob.run(&["accept", &id(&request)]);
    alice.run(&["share-keys"]);
    let chat = id(&alice.run(&["chat-create", &bob_id]));
    bob.run(&["chat-sync", &chat]);

    // A 5 MiB+ video: above the old 4 MiB limit, six encrypted 1 MiB chunks, with a preview.
    let clip = video(5 * MIB + 123, 1);
    let thumb = jpeg(30_000, 9);
    let sent = alice.run(&[
        "media",
        "send",
        &chat,
        &file(&system, "clip.mp4", &clip),
        "--preview",
        &file(&system, "thumb.jpg", &thumb),
    ]);
    assert_eq!(sent["mime"], "video/mp4");
    let object = field(&sent, "object_id");
    assert_eq!(
        system.count(&format!(
            "SELECT chunk_count::bigint FROM media_objects WHERE id='{object}' AND status='ready'"
        )),
        6
    );
    assert_eq!(
        system.count(&format!(
            "SELECT size FROM media_objects WHERE id='{object}'"
        )),
        (clip.len() + 6 * 16) as i64
    );
    // Chat media waits at most 30 days for devices that never fetch it (docs/specs/media-sync.md).
    assert_eq!(system.count(&format!("SELECT count(*) FROM media_objects WHERE id='{object}' AND expires_at BETWEEN now()+interval '29 days' AND now()+interval '31 days'")), 1);
    // Stored chunks are ciphertext.
    for index in 0..6 {
        let stored = system.object(&format!("media-{object}-{index:06}"));
        let plain = &clip[index * MIB..(index * MIB + 64).min(clip.len())];
        assert!(!stored.windows(plain.len()).any(|w| w == plain));
    }

    let history = bob.run(&["chat-history", &chat]);
    let message = id(history.as_array().unwrap().last().unwrap());
    let preview = system.local_path("bob-thumb.jpg");
    bob.run(&[
        "media",
        "download",
        &chat,
        &message,
        preview.to_str().unwrap(),
        "--preview",
    ]);
    assert_eq!(std::fs::read(&preview).unwrap(), thumb);
    // Seek across a chunk boundary without downloading the whole video.
    let part = system.local_path("bob-part.bin");
    let offset = 2 * MIB - 50;
    bob.run(&[
        "media",
        "download",
        &chat,
        &message,
        part.to_str().unwrap(),
        "--range",
        &format!("{offset}:100"),
    ]);
    assert_eq!(std::fs::read(&part).unwrap(), &clip[offset..offset + 100]);
    let whole = system.local_path("bob-clip.mp4");
    let saved = bob.run(&[
        "media",
        "download",
        &chat,
        &message,
        whole.to_str().unwrap(),
    ]);
    assert_eq!(saved["filename"], "clip.mp4");
    assert_eq!(std::fs::read(&whole).unwrap(), clip);
    // Eve is not in the chat: no access to the manifest, and the server refuses the chunks.
    assert!(!eve
        .fails(
            &[
                "media",
                "download",
                &chat,
                &message,
                system.local_path("eve.bin").to_str().unwrap()
            ],
            &[PASSWORD]
        )
        .is_empty());

    // Offline: the send is queued durably and delivered by `media resume`.
    let second = video(MIB + 7, 2);
    let queued = alice.run(&[
        "--offline",
        "media",
        "send",
        &chat,
        &file(&system, "second.mp4", &second),
    ]);
    assert_eq!(queued["queued"], true);
    let resumed = alice.run(&["media", "resume"]);
    assert_eq!(resumed["uploaded_chunks"], 2);
    assert_eq!(resumed["delivered"].as_array().unwrap().len(), 1);
    assert_eq!(alice.run(&["media", "resume"])["uploaded_chunks"], 0);
    let history = bob.run(&["chat-history", &chat]);
    let message = id(history.as_array().unwrap().last().unwrap());
    let copy = system.local_path("bob-second.mp4");
    bob.run(&["media", "download", &chat, &message, copy.to_str().unwrap()]);
    assert_eq!(std::fs::read(&copy).unwrap(), second);

    // Private post with two images; only the post's audience can read them.
    let photo = jpeg(2 * MIB, 3);
    let small = jpeg(1000, 4);
    let posted = alice.run(&[
        "media",
        "post",
        "Our walk",
        "--audience",
        "met",
        "--file",
        &file(&system, "walk.jpg", &photo),
        "--file",
        &file(&system, "small.jpg", &small),
        "--preview",
        &file(&system, "walk-thumb.jpg", &jpeg(500, 5)),
    ]);
    let post = id(&posted["delivered"][0]);
    assert!(bob
        .run(&["feed"])
        .as_array()
        .unwrap()
        .iter()
        .any(|p| p["body"]["text"] == "Our walk"
            && p["body"]["media"].as_array().unwrap().len() == 2));
    let got = system.local_path("bob-walk.jpg");
    bob.run(&["media", "post-download", &post, "0", got.to_str().unwrap()]);
    assert_eq!(std::fs::read(&got).unwrap(), photo);
    let got = system.local_path("bob-small.jpg");
    bob.run(&["media", "post-download", &post, "1", got.to_str().unwrap()]);
    assert_eq!(std::fs::read(&got).unwrap(), small);
    assert!(!eve
        .fails(
            &[
                "media",
                "post-download",
                &post,
                "0",
                system.local_path("eve.jpg").to_str().unwrap()
            ],
            &[PASSWORD]
        )
        .is_empty());
    // Public posts cannot carry media until the moderation pipeline exists.
    assert!(alice
        .fails(
            &[
                "media",
                "post",
                "x",
                "--audience",
                "public",
                "--file",
                &file(&system, "p.jpg", &small)
            ],
            &[PASSWORD]
        )
        .contains("public_media_unsupported"));

    // Retention: expired chat media is deleted from storage and refused.
    system.sql(&format!(
        "UPDATE media_objects SET expires_at=now()-interval '1 minute' WHERE id='{object}'"
    ));
    assert!(system.maintain()["expired_media"].as_u64().unwrap() >= 1);
    assert_eq!(
        system.count(&format!(
            "SELECT count(*) FROM media_chunks WHERE object_id='{object}'"
        )),
        0
    );
    // Bob's local ciphertext cache is his own copy; clear it to see the server's refusal.
    std::fs::remove_dir_all(bob.journal.with_extension("media-cache")).unwrap();
    assert!(bob
        .fails(
            &[
                "media",
                "download",
                &chat,
                &id(&history[history.as_array().unwrap().len() - 2]),
                system.local_path("late.mp4").to_str().unwrap()
            ],
            &[PASSWORD]
        )
        .contains("410"));
    // Post media stays as long as the post.
    assert_eq!(
        system.count("SELECT count(*) FROM media_objects WHERE purpose='post' AND status='ready'"),
        3
    );
}

#[derive(Default)]
struct MemoryCache(BTreeMap<(String, u64), Vec<u8>>);
impl ChunkCache for MemoryCache {
    fn get(&mut self, o: &str, i: u64) -> Option<Vec<u8>> {
        self.0.get(&(o.to_owned(), i)).cloned()
    }
    fn put(&mut self, o: &str, i: u64, c: &[u8]) {
        self.0.insert((o.to_owned(), i), c.to_vec());
    }
}

#[test]
fn sdk_media_resumes_rejects_tampering_and_serves_cache() {
    let system = System::new();
    let mut a = system.user("media_sdk_a", true);
    let mut b = system.user("media_sdk_b", false);
    connect(&mut a, &mut b);
    a.publish_device().unwrap();
    b.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&chat).unwrap();
    let data = video(3 * MIB + 5, 7);

    // The response for chunk 1 is lost after the server stored it: upload fails, then resumes,
    // sending only the chunks the server does not have.
    let manifest = a
        .prepare_media(&mut MemorySource(&data), "chat", Some(&chat), Some("v.mp4"))
        .unwrap();
    let object = field(&manifest, "object_id");
    a.transport.lose_response = Some(("PUT".into(), format!("/media/{object}/chunks/1")));
    fail(
        a.upload_media(&manifest, &mut MemorySource(&data)),
        "connection_lost_after_commit",
    );
    assert_eq!(a.pending_media_uploads().len(), 1);
    fail(
        a.post_json(&format!("/media/{object}/complete"), json!({})),
        "409: chunks_missing",
    );
    assert_eq!(
        a.upload_media(&manifest, &mut MemorySource(&data)).unwrap(),
        2
    );
    assert!(a.pending_media_uploads().is_empty());
    // A different source of the same size is refused instead of mixing files.
    let other = video(3 * MIB + 5, 8);
    fail(
        a.upload_media(&manifest, &mut MemorySource(&other)),
        "media_source_changed",
    );
    // Re-sending a stored chunk with different bytes is a conflict.
    let r = a.request(socialhub_client_core::Request {
        method: "PUT".into(),
        path: format!("/media/{object}/chunks/0"),
        body: Some(vec![0; 1024 * 1024 + 16]),
        ..Default::default()
    });
    fail(r, "409: chunk_conflict");
    a.send_chat_media_file(&chat, &manifest).unwrap();

    // Bob downloads with a cache; the second read needs no chunk requests at all.
    let last = id(b
        .history(&chat)
        .unwrap()
        .as_array()
        .unwrap()
        .last()
        .unwrap());
    let received = b.chat_media_manifest(&chat, &last).unwrap();
    let mut cache = MemoryCache::default();
    let mut out = vec![];
    b.download_media(
        &received,
        &mut |x| {
            out.extend_from_slice(x);
            Ok(())
        },
        &mut cache,
    )
    .unwrap();
    assert_eq!(out, data);
    let before = b.transport.seen.len();
    assert_eq!(
        b.read_media_range(&received, MIB as u64 - 3, 10, &mut cache)
            .unwrap(),
        &data[MIB - 3..MIB + 7]
    );
    assert_eq!(b.transport.seen.len(), before);

    // A corrupted stored chunk is detected on download.
    system
        .runtime
        .block_on(
            system
                .state
                .objects
                .put(&format!("media-{object}-000002"), &vec![7u8; MIB + 16]),
        )
        .unwrap();
    fail(
        b.media_chunk(&received, 2, &mut NoCache),
        "chunk_integrity_failed",
    );
    // A forged manifest (wrong size for its chunk count) is rejected before any request.
    let mut forged = received.clone();
    forged["size"] = json!(10 * MIB);
    fail(
        b.media_chunk(&forged, 0, &mut NoCache),
        "invalid_media_manifest",
    );

    // Authorization and quota.
    let mut eve = system.user("media_sdk_eve", false);
    fail(eve.get(&format!("/media/{object}")), "404");
    fail(eve.post_json("/media", json!({"id":socialhub_client_core::uid(),"purpose":"chat","conversation_id":chat,"size":32,"chunk_count":1})), "404");
    fail(eve.post_json("/media", json!({"id":socialhub_client_core::uid(),"purpose":"post","size":3 * 1024_i64.pow(3),"chunk_count":3073})), "422");
    let gib = 1024_i64.pow(3);
    let size = gib + (gib / (1024 * 1024)) * 16;
    fail(eve.post_json("/media", json!({"id":socialhub_client_core::uid(),"purpose":"post","size":size + 16,"chunk_count":1025})), "429: daily_upload_limit");
    // Unattached post media is collected after a day.
    let loose = a
        .prepare_media(&mut MemorySource(&jpeg(100, 1)), "post", None, None)
        .unwrap();
    a.upload_media(&loose, &mut MemorySource(&jpeg(100, 1)))
        .unwrap();
    system
        .sql("UPDATE media_objects SET completed_at=now()-interval '2 days' WHERE purpose='post'");
    system.maintain();
    assert_eq!(
        system.count(&format!(
            "SELECT count(*) FROM media_objects WHERE id='{}' AND status='expired'",
            field(&loose, "object_id")
        )),
        1
    );
}
