//! Photos and videos in chats (docs/specs/chat-media.md) against the real server: the sender's
//! device uploads each size (thumb ≈480, feed ≈1280, full, video poster) as its own encrypted
//! media object; members decrypt every size, in one-to-one and group chats and on a new device
//! from the archive; the server stores no plaintext; guests cannot send; expired media is 410.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;

/// Distinct, incompressible-looking "JPEG" bytes (the media pipeline checks only the magic).
fn jpeg(len: usize, seed: u8) -> Vec<u8> {
    let mut v = vec![0xFF, 0xD8, 0xFF, 0xE0];
    let mut x = (seed as u32).wrapping_mul(2_654_435_761).wrapping_add(7);
    while v.len() < len {
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        v.push(x as u8);
    }
    v
}
fn mp4(len: usize, seed: u8) -> Vec<u8> {
    let mut v = b"\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom".to_vec();
    v.extend(jpeg(len, seed).into_iter().skip(4));
    v.truncate(len);
    v
}

struct Item {
    kind: &'static str,
    full: Vec<u8>,
    thumb: Vec<u8>,
    feed: Vec<u8>,
    poster: Option<Vec<u8>>,
}

/// What the web and Apple apps do: upload the file in the chat scope, then its sizes.
fn upload(c: &mut Sdk, chat: &str, item: &Item, name: &str) -> Value {
    let mut m = c
        .prepare_media(&mut MemorySource(&item.full), "chat", Some(chat), None)
        .unwrap();
    c.upload_media(&m, &mut MemorySource(&item.full)).unwrap();
    c.add_preview(&mut m, &item.thumb).unwrap();
    c.add_variant(&mut m, "feed", &item.feed).unwrap();
    if let Some(poster) = &item.poster {
        c.add_variant(&mut m, "poster", poster).unwrap();
    }
    let (w, h) = if item.kind == "video" {
        (1920, 1080)
    } else {
        (3, 4)
    };
    json!({"kind":item.kind,"width":w,"height":h,"duration_ms":if item.kind == "video" {json!(12_500)} else {Value::Null},
           "blur":"data:image/jpeg;base64,/9j/","filename":name,"file":m})
}

fn items() -> Vec<Item> {
    vec![
        Item {
            kind: "image",
            full: jpeg(2_100_000, 1),
            thumb: jpeg(30_000, 2),
            feed: jpeg(200_000, 3),
            poster: None,
        },
        Item {
            kind: "image",
            full: jpeg(900_000, 4),
            thumb: jpeg(25_000, 5),
            feed: jpeg(150_000, 6),
            poster: None,
        },
        Item {
            kind: "video",
            full: mp4(3_500_000, 7),
            thumb: jpeg(28_000, 8),
            feed: jpeg(180_000, 9),
            poster: Some(jpeg(400_000, 10)),
        },
    ]
}

fn last_id(c: &mut Sdk, chat: &str) -> String {
    field(
        c.history(chat).unwrap().as_array().unwrap().last().unwrap(),
        "id",
    )
}

/// Every size of every item decrypts for `reader` to exactly the sender's bytes.
fn check_sizes(reader: &mut Sdk, chat: &str, message: &str, sent: &[Item]) {
    for (i, item) in sent.iter().enumerate() {
        assert_eq!(
            reader.chat_media(chat, message, i, "thumb").unwrap(),
            item.thumb
        );
        assert_eq!(
            reader.chat_media(chat, message, i, "feed").unwrap(),
            item.feed
        );
        assert_eq!(
            reader.chat_media(chat, message, i, "full").unwrap(),
            item.full
        );
        if let Some(poster) = &item.poster {
            assert_eq!(
                &reader.chat_media(chat, message, i, "poster").unwrap(),
                poster
            );
        }
    }
}

/// No stored chunk contains a recognisable run of any plaintext size.
fn no_plaintext(s: &System, sent: &[Item]) {
    let chunks: Vec<Vec<u8>> = s
        .runtime
        .block_on(
            sqlx::query_scalar::<_, String>(
                "SELECT object_id || '-' || lpad(chunk_index::text, 6, '0') FROM media_chunks",
            )
            .fetch_all(&s.state.pool),
        )
        .unwrap_or_default()
        .iter()
        .map(|key| s.object(&format!("media-{key}")))
        .collect();
    let packets = s
        .json("SELECT coalesce(json_agg(packet),'[]'::json) FROM chat_messages")
        .to_string();
    for item in sent {
        for bytes in [&item.full, &item.thumb, &item.feed] {
            let probe = &bytes[64..96];
            assert!(
                !chunks
                    .iter()
                    .any(|c| c.windows(probe.len()).any(|w| w == probe)),
                "plaintext media on the server"
            );
        }
    }
    for marker in ["holiday.jpg", "clip.mp4", "Our picnic"] {
        assert!(!packets.contains(marker), "{marker} in a stored packet");
    }
}

#[test]
fn one_to_one_and_group_media_all_sizes_new_device_guests_and_expiry() {
    // Mock moderation for the group name check.
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bobby", true);
    let mut carol = s.user("carol", true);
    for c in [&mut bob, &mut carol] {
        connect(&mut alice, c);
        c.publish_device().unwrap();
    }

    // One-to-one: two photos and a video in one message.
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    let sent = items();
    let media: Vec<Value> = sent
        .iter()
        .zip(["holiday.jpg", "beach.jpg", "clip.mp4"])
        .map(|(item, name)| upload(&mut alice, &chat, item, name))
        .collect();
    alice
        .send_chat_media(&chat, "Our picnic", media.clone())
        .unwrap();
    let message = last_id(&mut bob, &chat);
    let history = bob.history(&chat).unwrap();
    let body = &history.as_array().unwrap().last().unwrap()["body"];
    assert_eq!(body["text"], "Our picnic");
    assert_eq!(body["media"].as_array().unwrap().len(), 3);
    assert_eq!(body["media"][2]["kind"], "video");
    assert_eq!(body["media"][2]["duration_ms"], 12_500);
    check_sizes(&mut bob, &chat, &message, &sent);
    // Every size is its own object under its own key.
    let keys: Vec<&Value> = media
        .iter()
        .flat_map(|m| {
            [
                &m["file"]["key"],
                &m["file"]["preview"]["key"],
                &m["file"]["feed"]["key"],
            ]
        })
        .collect();
    let unique: std::collections::HashSet<String> = keys.iter().map(|k| k.to_string()).collect();
    assert_eq!(unique.len(), keys.len());
    assert_eq!(
        s.count("SELECT count(*) FROM media_objects WHERE purpose='chat'"),
        3 * 3 + 1,
        "full, thumb and feed per item plus the video poster, all chat media"
    );
    no_plaintext(&s, &sent);

    // Media naming another conversation is refused before sending.
    let other = alice.create_chat(&[id(&carol.account)]).unwrap();
    // Joining used Carol's key package; her device publishes a fresh one when it syncs.
    carol.sync_chat(&other).unwrap();
    fail(
        alice.send_chat_media(&other, "", media.clone()),
        "invalid_chat_media",
    );

    // A group: everyone decrypts; a new device of Bob reads older media from the archive.
    let group = alice
        .create_group("Picnic", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    bob.sync_chat(&group).unwrap();
    carol.sync_chat(&group).unwrap();
    let one = vec![items().remove(1)];
    let m = vec![upload(&mut carol, &group, &one[0], "beach.jpg")];
    carol.send_chat_media(&group, "", m).unwrap();
    let message = last_id(&mut alice, &group);
    check_sizes(&mut alice, &group, &message, &one);
    check_sizes(&mut bob, &group, &message, &one);
    let mut fresh = s.client();
    sign_in(&mut fresh, bob.email.as_str().unwrap(), PASSWORD).unwrap();
    check_sizes(&mut fresh, &group, &message, &one);
    let older = last_id(&mut fresh, &chat);
    check_sizes(&mut fresh, &chat, &older, &sent);

    // An existing participant enrolls a linked device in the direct chat. Both devices then
    // receive newly sent encrypted controls, including this reaction from the linked device.
    fresh.publish_device().unwrap();
    alice.maintain_group(&chat).unwrap();
    fresh.sync_chat(&chat).unwrap();
    fresh
        .message_action(
            &chat,
            socialhub_client_core::chat_messages::MessageAction::React {
                message: older,
                emoji: "👍".into(),
                active: true,
            },
        )
        .unwrap();
    assert_eq!(bob.history(&chat).unwrap()[0]["reactions"][0]["mine"], true);

    // Outsiders and guests: no reading, no sending.
    let mut outsider = s.user("outsider", true);
    fail(
        outsider.chat_media(&chat, &last_id(&mut bob, &chat), 0, "thumb"),
        "404",
    );
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("web").unwrap();
    connect(&mut alice, &mut guest);
    fail(
        guest.prepare_media(&mut MemorySource(&jpeg(1000, 3)), "chat", Some(&chat), None),
        "account_required",
    );
    fail(guest.send_chat_media(&chat, "", vec![]), "account_required");

    // Retention: chat media expires after CHAT_RETENTION_DAYS; the message stays, the media 410.
    s.sql("UPDATE media_objects SET expires_at=now()-interval '1 minute' WHERE purpose='chat'");
    s.maintain();
    let message = last_id(&mut bob, &chat);
    fail(bob.chat_media(&chat, &message, 0, "thumb"), "410");
    assert_eq!(
        bob.history(&chat)
            .unwrap()
            .as_array()
            .unwrap()
            .last()
            .unwrap()["body"]["text"],
        "Our picnic"
    );
}

#[test]
fn encrypted_message_actions_and_recipient_retirement() {
    use socialhub_client_core::chat_messages::{MediaExpiry, MessageAction};

    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bobby", true);
    let mut carol = s.user("carol", true);
    for reader in [&mut bob, &mut carol] {
        connect(&mut alice, reader);
        reader.publish_device().unwrap();
    }
    let chat = alice
        .create_group("Picnic", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    carol.sync_chat(&chat).unwrap();
    let original = field(
        &alice.send_chat(&chat, "Original private line").unwrap(),
        "id",
    );
    bob.send_chat_reply(&chat, "Private quote", &original)
        .unwrap();
    alice
        .message_action(
            &chat,
            MessageAction::Edit {
                message: original.clone(),
                text: "Private edit".into(),
            },
        )
        .unwrap();
    bob.message_action(
        &chat,
        MessageAction::Pin {
            message: original.clone(),
            pinned: true,
        },
    )
    .unwrap();
    bob.message_action(
        &chat,
        MessageAction::React {
            message: original.clone(),
            emoji: "❤️".into(),
            active: true,
        },
    )
    .unwrap();
    let history = carol.history(&chat).unwrap();
    let edited = history
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == original)
        .unwrap();
    assert_eq!(edited["body"]["text"], "Private edit");
    assert_eq!(edited["edited"], true);
    assert_eq!(edited["reactions"][0]["people"][0]["id"], id(&bob.account));
    assert!(edited["pinned_at"].is_number());
    alice
        .message_action(
            &chat,
            MessageAction::Delete {
                message: original.clone(),
            },
        )
        .unwrap();
    let history = bob.history(&chat).unwrap();
    let deleted = history
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == original)
        .unwrap();
    assert_eq!(deleted["body"]["text"], "This message was deleted");

    let photo = Item {
        kind: "image",
        full: jpeg(1048, 41),
        thumb: jpeg(180, 42),
        feed: jpeg(800, 43),
        poster: None,
    };
    let uploaded = upload(&mut alice, &chat, &photo, "Private name.jpg");
    let once = field(
        &alice
            .send_chat_media_options(
                &chat,
                "Private caption",
                vec![uploaded],
                None,
                Some(MediaExpiry::Once),
            )
            .unwrap(),
        "id",
    );
    fail(bob.chat_media(&chat, &once, 0, "thumb"), "410");
    bob.message_action(
        &chat,
        MessageAction::OpenMedia {
            message: once.clone(),
        },
    )
    .unwrap();
    assert_eq!(bob.chat_media(&chat, &once, 0, "full").unwrap(), photo.full);
    bob.message_action(
        &chat,
        MessageAction::CloseMedia {
            message: once.clone(),
        },
    )
    .unwrap();
    fail(bob.chat_media(&chat, &once, 0, "full"), "410");
    fail(
        bob.forward_chat_message(&chat, &once, &chat),
        "forward_unavailable",
    );
    s.maintain();
    assert_eq!(
        s.count("SELECT count(*) FROM media_objects WHERE status='expired'"),
        0
    );
    carol
        .message_action(
            &chat,
            MessageAction::OpenMedia {
                message: once.clone(),
            },
        )
        .unwrap();
    assert_eq!(
        carol.chat_media(&chat, &once, 0, "full").unwrap(),
        photo.full
    );
    carol
        .message_action(&chat, MessageAction::CloseMedia { message: once })
        .unwrap();
    s.maintain();
    assert_eq!(
        s.count("SELECT count(*) FROM media_objects WHERE status='expired'"),
        3
    );
    assert_eq!(s.count("SELECT count(*) FROM media_chunks"), 0);
    let uploaded = upload(&mut alice, &chat, &photo, "Timed image.jpg");
    let timed = field(
        &alice
            .send_chat_media_options(
                &chat,
                "",
                vec![uploaded],
                None,
                Some(MediaExpiry::Timed { seconds: 10 }),
            )
            .unwrap(),
        "id",
    );
    s.sql("UPDATE media_objects SET expires_at=now()-interval '1 minute' WHERE status='ready'");
    s.maintain();
    s.maintain();
    bob.message_action(
        &chat,
        MessageAction::OpenMedia {
            message: timed.clone(),
        },
    )
    .unwrap();
    fail(bob.chat_media(&chat, &timed, 0, "full"), "410");
    bob.send_chat(&chat, "Text after retirement").unwrap();

    for secret in [
        "Private edit",
        "❤️",
        "Private caption",
        "Private name.jpg",
        "open_media",
    ] {
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM chat_messages WHERE packet::text LIKE '%{secret}%'"
            )),
            0
        );
    }
}
