//! Profile picture likes, replies and history (docs/specs/profile-picture-history.md) against the
//! real server with the mock providers. Every image is generated here (solid colours and a
//! block; the mocks read the block's colour as a marker).
mod common;
use common::*;
use serde_json::{json, Value};

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn picture(w: u32, h: u32, bg: [u8; 3], fg: [u8; 3], share: f64) -> Vec<u8> {
    let side = share.sqrt();
    let (bw, bh) = ((w as f64 * side) as u32, (h as f64 * side) as u32);
    let (x0, y0) = ((w - bw) / 2, (h - bh) / 2);
    let img = image::RgbImage::from_fn(w, h, |x, y| {
        image::Rgb(if x >= x0 && x < x0 + bw && y >= y0 && y < y0 + bh {
            fg
        } else {
            bg
        })
    });
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(img)
        .write_to(&mut out, image::ImageFormat::Jpeg)
        .unwrap();
    out.into_inner()
}
const SKIN: [u8; 3] = [224, 172, 105]; // the mock's "face" marker

/// Small, medium and large of one picture (distinct per `bg`).
fn sizes(bg: [u8; 3], fg: [u8; 3]) -> (Vec<u8>, Vec<u8>, Vec<u8>) {
    (
        picture(160, 160, bg, fg, 0.2),
        picture(640, 640, bg, fg, 0.2),
        picture(1600, 1600, bg, fg, 0.2),
    )
}

fn set(c: &mut Sdk, kind: &str, p: &(Vec<u8>, Vec<u8>, Vec<u8>)) -> Value {
    // Private pictures go through the on-device check (digests and encrypted objects only).
    if kind == "private" {
        c.set_private_profile_image_checked(&p.0, &p.1, &p.2)
            .unwrap()
    } else {
        c.set_profile_image_sizes(kind, &p.0, &p.1, &p.2).unwrap()
    }
}

fn listed(c: &mut Sdk, person: &str) -> Vec<Value> {
    c.profile_pictures(person).unwrap()["pictures"]
        .as_array()
        .unwrap()
        .clone()
}
fn has(list: &[Value], id: &str) -> bool {
    list.iter().any(|p| p["id"] == id)
}

#[test]
fn past_public_pictures_keep_their_large_size_and_follow_their_visibility() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);

    let first = sizes([90, 150, 210], [60, 140, 60]);
    let r = set(&mut alice, "public", &first);
    assert!(r["retired"].is_null());
    let first_id = r["picture"].as_str().unwrap().to_owned();
    // Bob likes it while it is current; the like stays with the picture.
    bob.like_profile_picture(&first_id, true).unwrap();
    let r = set(&mut alice, "public", &sizes([200, 120, 40], [60, 140, 60]));
    assert_eq!(r["retired"], first_id.as_str());

    // Only the large variant is kept, under its own key; the small and medium ones are gone.
    let row = s.json(&format!(
        "SELECT json_build_object('objects',objects,'visibility',visibility,'encrypted',encrypted) FROM profile_pictures WHERE id='{first_id}'"
    ));
    assert_eq!(row["visibility"], "owner");
    assert_eq!(row["encrypted"], false);
    let objects = row["objects"].as_array().unwrap();
    assert_eq!(objects.len(), 1);
    assert_eq!(s.object(objects[0].as_str().unwrap()), first.2);

    // The owner sees it (visibility Only me); nobody else does.
    let own = listed(&mut alice, "me");
    assert!(own[0]["current"] == true && own[0]["kind"] == "public");
    let past = own.iter().find(|p| p["id"] == first_id.as_str()).unwrap();
    assert_eq!(past["visibility"], "owner");
    assert_eq!(past["likes"], 1);
    assert_eq!(past["sizes"], 1);
    assert!(!has(&listed(&mut bob, &me), &first_id));
    assert!(!has(&listed(&mut carol, &me), &first_id));
    fail(carol.like_profile_picture(&first_id, true), "unavailable");
    fail(
        carol.profile_picture_image(&me, &first_id, "large"),
        "unavailable",
    );

    // People I've met: Bob (a connection) sees it, Carol doesn't, signed out neither.
    alice
        .set_profile_picture_visibility(&first_id, "met")
        .unwrap();
    assert!(has(&listed(&mut bob, &me), &first_id));
    assert!(listed(&mut bob, &me)
        .iter()
        .all(|p| p.get("visibility").is_none()));
    assert_eq!(
        bob.profile_picture_image(&me, &first_id, "small").unwrap(),
        first.2
    );
    assert!(!has(&listed(&mut carol, &me), &first_id));
    let out: Value = s
        .request(
            "GET",
            &format!("/people/{me}/profile-pictures"),
            None,
            json!(null),
        )
        .json()
        .unwrap();
    assert_eq!(
        out["pictures"].as_array().unwrap().len(),
        1,
        "signed out: the current public one"
    );

    // Everyone: also signed out (public profile, share link).
    alice
        .set_profile_picture_visibility(&first_id, "everyone")
        .unwrap();
    assert!(has(&listed(&mut carol, &me), &first_id));
    let image = s.request(
        "GET",
        &format!("/profile-pictures/{first_id}/image"),
        None,
        json!(null),
    );
    assert_eq!(image.status(), 200);
    assert_eq!(image.bytes().unwrap().as_ref(), first.2);

    // Likes: count for viewers, who for the owner; never the owner's own like.
    carol.like_profile_picture(&first_id, true).unwrap();
    let seen = listed(&mut carol, &me);
    let p = seen.iter().find(|p| p["id"] == first_id.as_str()).unwrap();
    assert_eq!(
        (p["likes"].as_i64(), p["liked"].as_bool()),
        (Some(2), Some(true))
    );
    fail(alice.like_profile_picture(&first_id, true), "own_picture");
    fail(bob.profile_picture_likes(&first_id), "unavailable");
    let who = alice.profile_picture_likes(&first_id).unwrap();
    let names: Vec<&str> = who["likes"]
        .as_array()
        .unwrap()
        .iter()
        .map(|l| l["username"].as_str().unwrap())
        .collect();
    assert_eq!(names.len(), 2);
    assert!(
        names.iter().any(|n| n.starts_with("carol")) && names.iter().any(|n| n.starts_with("bob"))
    );
    carol.like_profile_picture(&first_id, false).unwrap();
    assert_eq!(
        alice.profile_picture_likes(&first_id).unwrap()["likes"]
            .as_array()
            .unwrap()
            .len(),
        1
    );

    // Current pictures can't be changed or deleted here (Remove does that).
    let current = listed(&mut alice, "me")[0]["id"]
        .as_str()
        .unwrap()
        .to_owned();
    fail(
        alice.set_profile_picture_visibility(&current, "owner"),
        "picture_current",
    );
    fail(alice.delete_profile_picture(&current), "picture_current");

    // Delete: completely, with its file and likes.
    let key = objects[0].as_str().unwrap().to_owned();
    alice.delete_profile_picture(&first_id).unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM profile_pictures WHERE id='{first_id}'"
        )),
        0
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM profile_picture_likes WHERE picture_id='{first_id}'"
        )),
        0
    );
    assert!(
        std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| s.object(&key))).is_err(),
        "the file is deleted"
    );
    assert!(!has(&listed(&mut alice, "me"), &first_id));
}

#[test]
fn past_private_pictures_stay_encrypted_until_revealed() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);

    let first = sizes([90, 150, 210], SKIN);
    set(&mut alice, "private", &first);
    let before: Vec<String> = serde_json::from_value(s.json(&format!(
        "SELECT to_json(objects) FROM profile_images WHERE account_id='{me}' AND kind='private'"
    )))
    .unwrap();
    let r = set(&mut alice, "private", &sizes([120, 90, 200], SKIN));
    let past = r["retired"].as_str().unwrap().to_owned();
    // Only the large variant's encrypted media stays; small and medium are deleted at once.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM media_objects WHERE id='{}' AND status='ready'",
            before[2]
        )),
        1
    );
    for small in &before[..2] {
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM media_objects WHERE id='{small}' AND status='expired'"
            )),
            1
        );
    }
    // The owner's device holds its key and shows it; connections don't see it yet.
    assert_eq!(
        alice.profile_picture_image("me", &past, "small").unwrap(),
        first.2
    );
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert!(!has(&listed(&mut bob, &me), &past));

    // People I've met: the key travels in the next peer card.
    alice.set_profile_picture_visibility(&past, "met").unwrap();
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert!(has(&listed(&mut bob, &me), &past));
    assert_eq!(
        bob.profile_picture_image(&me, &past, "large").unwrap(),
        first.2
    );
    bob.like_profile_picture(&past, true).unwrap();
    assert!(!has(&listed(&mut carol, &me), &past));

    // Back to Only me: dropped from the cards, and the server refuses its media to Bob.
    alice
        .set_profile_picture_visibility(&past, "owner")
        .unwrap();
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert!(!has(&listed(&mut bob, &me), &past));
    assert!(bob.get(&format!("/media/{}", before[2])).is_err());

    // Everyone: the device reveals it (the checked plaintext), the encrypted media go.
    alice
        .set_profile_picture_visibility(&past, "everyone")
        .unwrap();
    let row = s.json(&format!(
        "SELECT json_build_object('encrypted',encrypted,'visibility',visibility) FROM profile_pictures WHERE id='{past}'"
    ));
    assert_eq!(
        (row["encrypted"].as_bool(), row["visibility"].as_str()),
        (Some(false), Some("everyone"))
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM media_objects WHERE id='{}' AND status='expired'",
            before[2]
        )),
        1
    );
    assert_eq!(
        carol.profile_picture_image(&me, &past, "large").unwrap(),
        first.2
    );
    // A reveal must be the checked bytes.
    let r = set(&mut alice, "private", &sizes([30, 200, 120], SKIN));
    let second = r["retired"].as_str().unwrap().to_owned();
    let wrong = socialhub_client_core::encoded(picture(1600, 1600, [1, 2, 3], SKIN, 0.2));
    fail(
        put(
            &mut alice,
            &format!("/me/profile-pictures/{second}"),
            json!({"visibility":"everyone","variants":[wrong]}),
        ),
        "image_not_checked",
    );
    fail(
        put(
            &mut alice,
            &format!("/me/profile-pictures/{second}"),
            json!({"visibility":"everyone"}),
        ),
        "picture_reveal_required",
    );

    // Reposition keeps the same picture: no new past picture.
    let count = listed(&mut alice, "me").len();
    let moved = sizes([31, 201, 121], SKIN);
    let r = alice
        .reposition_private_profile_image_checked(&moved.0, &moved.1, &moved.2, None)
        .unwrap();
    assert!(r["retired"].is_null());
    assert_eq!(listed(&mut alice, "me").len(), count);

    // A new device of Alice gets the history keys from her encrypted record.
    alice.state["profile"]["history"] = Value::Null;
    alice.restore_profile_image().unwrap();
    assert!(has(&listed(&mut alice, "me"), &second));

    // Delete an encrypted one: its media go at once.
    let media: String = s
        .json(&format!(
            "SELECT to_json(objects[1]) FROM profile_pictures WHERE id='{second}'"
        ))
        .as_str()
        .unwrap()
        .to_owned();
    alice.delete_profile_picture(&second).unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM media_objects WHERE id='{media}' AND status='expired'"
        )),
        1
    );
}

#[test]
fn replies_refer_to_the_picture_inside_the_encrypted_message() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut dave = s.user("dave", true);
    connect(&mut alice, &mut bob);
    // Chats need the peer's published device (key package).
    alice.publish_device().unwrap();
    let me = id(&alice.account);
    let r = set(&mut alice, "public", &sizes([90, 150, 210], [60, 140, 60]));
    let picture = r["picture"].as_str().unwrap().to_owned();

    // A connection: a normal chat message with the reference.
    let chat = bob.create_chat(std::slice::from_ref(&me)).unwrap();
    bob.send_chat_picture_reply(&chat, "Great photo!", &me, &picture)
        .unwrap();
    let history = alice.history(&chat).unwrap();
    let last = history.as_array().unwrap().last().unwrap();
    assert_eq!(last["body"]["text"], "Great photo!");
    assert_eq!(
        last["body"]["picture_reply"],
        json!({"owner": me, "picture": picture})
    );
    // The server never sees it: chat bodies are ciphertext.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM chat_messages WHERE packet::text LIKE '%{picture}%'"
        )),
        0
    );
    fail(
        bob.send_chat_picture_reply(&chat, "  ", &me, &picture),
        "invalid_message",
    );

    // Someone not met: a message request carrying the same reference.
    dave.send_message_request_with(
        &me,
        "Nice picture",
        &json!({"owner": me, "picture": picture}),
    )
    .unwrap();
    let requests = alice.message_requests(false).unwrap();
    let incoming = &requests["incoming"][0];
    assert_eq!(incoming["text"], "Nice picture");
    assert_eq!(incoming["picture_reply"]["picture"], picture.as_str());
}
