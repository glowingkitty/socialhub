//! Optional profile verification (docs/specs/profile-verification.md) against the real server.
//! The face check itself runs in the apps; here: only the signed result reaches the server, who
//! sees the badge, and that it ends when the private image changes, is removed or is 12 months old.
mod common;
use common::*;
use serde_json::{json, Value};

const METHOD: &str = "web-yunet-sface-v2";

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

/// A generated JPEG with the mock checker's "face" marker (no real face anywhere).
fn picture(w: u32, h: u32, shade: u8) -> Vec<u8> {
    let img = image::RgbImage::from_fn(w, h, |x, y| {
        let inside = x > w * 3 / 10 && x < w * 7 / 10 && y > h * 3 / 10 && y < h * 7 / 10;
        image::Rgb(if inside {
            [224, 172, 105]
        } else {
            [90, 150, shade]
        })
    });
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(img)
        .write_to(&mut out, image::ImageFormat::Jpeg)
        .unwrap();
    out.into_inner()
}
fn private_image(c: &mut Sdk, shade: u8) -> String {
    let (t, l) = (picture(480, 360, shade), picture(1280, 960, shade));
    c.set_profile_image("private", &t, &l).unwrap();
    c.own_private_image_sha().expect("large variant hash")
}
fn verified(status: &Value) -> bool {
    status["verified"].is_object()
}

#[test]
fn only_the_signed_result_is_stored_and_connections_see_the_badge() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);

    // No private image yet: nothing to verify against.
    fail(
        alice.submit_verification(&"0".repeat(64), METHOD, 4),
        "verification_no_private_image",
    );
    let sha = private_image(&mut alice, 210);
    assert_eq!(alice.verification_status().unwrap()["state"], "none");

    // Hash of another picture than the current private one.
    fail(
        alice.submit_verification(&"a".repeat(64), METHOD, 4),
        "verification_picture_changed",
    );
    // Too few prompts and unknown methods are refused before anything is sent.
    assert!(alice.submit_verification(&sha, METHOD, 2).is_err());
    assert!(alice
        .submit_verification(&sha, "server-side-v1", 4)
        .is_err());

    let r = alice.submit_verification(&sha, METHOD, 4).unwrap();
    assert_eq!(r["state"], "verified");
    let year = r["expires_at"].as_i64().unwrap() - r["verified_at"].as_i64().unwrap();
    assert_eq!(year, 365 * 24 * 3600 * 1000);

    // The server row holds the result and nothing biometric.
    let row = s.json(&format!(
        "SELECT to_jsonb(v) FROM profile_verifications v WHERE account_id='{me}'"
    ));
    let message = &row["packet"]["message"];
    let mut keys: Vec<&str> = message
        .as_object()
        .unwrap()
        .keys()
        .map(String::as_str)
        .collect();
    keys.sort();
    assert_eq!(
        keys,
        [
            "account_id",
            "challenges",
            "image_sha256",
            "method",
            "purpose",
            "v",
            "verified_at"
        ]
    );
    assert_eq!(row["image_sha256"], sha.as_str());

    // A raw request carrying anything more (an embedding) is refused, even when signed.
    let mut extra = message.clone();
    extra["embedding"] = json!("AAECAwQFBgcICQ");
    let packet = alice.packet(extra, false).unwrap();
    fail(
        alice.call("PUT", "/me/verification", Some(packet), Default::default()),
        "invalid_verification",
    );
    // A packet signed by someone else is refused.
    let mut forged = message.clone();
    forged["verified_at"] = json!(alice_now());
    let packet = carol.packet(forged, false).unwrap();
    fail(
        alice.call("PUT", "/me/verification", Some(packet), Default::default()),
        "invalid_signature",
    );

    // Owner and an active connection see it, for the very picture they see.
    assert!(verified(&alice.profile_image_status("me").unwrap()));
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert!(verified(&bob.profile_image_status(&me).unwrap()));
    // Someone not connected learns nothing (not even through the raw endpoint).
    assert!(!verified(&carol.profile_image_status(&me).unwrap()));
    let meta = carol
        .get(&format!("/people/{me}/profile-image/meta"))
        .unwrap();
    assert!(meta["verified"].is_null());

    // A result from long ago is refused (clock of the device far behind the server).
    alice.wall_clock = || 1_000_000;
    fail(
        alice.submit_verification(&sha, METHOD, 4),
        "verification_stale",
    );
}

fn alice_now() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_millis() as u64
}

#[test]
fn the_badge_ends_when_the_private_image_changes_is_removed_or_expires() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);

    let sha = private_image(&mut alice, 210);
    alice.submit_verification(&sha, METHOD, 4).unwrap();
    assert_eq!(alice.verification_status().unwrap()["state"], "verified");

    // A new private image: the verification is gone, for the owner and for connections.
    let new_sha = private_image(&mut alice, 40);
    assert_ne!(new_sha, sha);
    assert_eq!(alice.verification_status().unwrap()["state"], "none");
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert!(!verified(&bob.profile_image_status(&me).unwrap()));
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM profile_verifications WHERE account_id='{me}'"
        )),
        0
    );

    // Verify again, then remove the private image.
    alice.submit_verification(&new_sha, METHOD, 4).unwrap();
    alice.remove_profile_image("private").unwrap();
    assert_eq!(alice.verification_status().unwrap()["state"], "none");

    // After 12 months it no longer counts and the owner sees "expired".
    let sha = private_image(&mut alice, 120);
    alice.submit_verification(&sha, METHOD, 4).unwrap();
    s.sql(&format!(
        "UPDATE profile_verifications SET verified_at=now()-interval '366 days', expires_at=now()-interval '1 day' WHERE account_id='{me}'"
    ));
    assert_eq!(alice.verification_status().unwrap()["state"], "expired");
    assert!(!verified(&alice.profile_image_status("me").unwrap()));
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert!(!verified(&bob.profile_image_status(&me).unwrap()));

    // Withdrawing it removes the row.
    alice.submit_verification(&sha, METHOD, 4).unwrap();
    alice.remove_verification().unwrap();
    assert_eq!(alice.verification_status().unwrap()["state"], "none");
}

/// A three-size private picture (small, medium, large) of the given shade.
fn sizes(shade: u8) -> [Vec<u8>; 3] {
    [
        picture(160, 160, shade),
        picture(1024, 1024, shade),
        picture(2048, 2048, shade),
    ]
}
fn objects_of(s: &System, me: &str, kind: &str) -> String {
    s.json(&format!(
        "SELECT to_jsonb(objects) FROM profile_images WHERE account_id='{me}' AND kind='{kind}'"
    ))
    .to_string()
}

/// docs/specs/profile-verification.md "Changing the picture": the device compares a verified
/// person's new private picture with the verified one; only a signed "same person" result moves
/// the badge. Otherwise the badge goes and the verified picture is kept 30 days to restore.
#[test]
fn changing_a_verified_picture_keeps_moves_or_removes_the_badge() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);
    let [a, b, c] = sizes(210);
    alice
        .set_profile_image_sizes("private", &a, &b, &c)
        .unwrap();
    let first = alice.own_private_image_sha().unwrap();
    alice.submit_verification(&first, METHOD, 4).unwrap();

    // 1. Clearly the same person (signed by the device): the badge moves to the new picture.
    let [a, b, c] = sizes(200);
    let r = alice
        .set_private_image_same_person(&a, &b, &c, METHOD)
        .unwrap();
    assert_eq!(r["verification"], "moved");
    assert_eq!(r["previous"], false);
    let second = alice.own_private_image_sha().unwrap();
    assert_ne!(second, first);
    let status = alice.verification_status().unwrap();
    assert_eq!(status["state"], "verified");
    assert_eq!(status["image_sha256"], second.as_str());
    assert!(status["previous"].is_null());
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert!(verified(&bob.profile_image_status(&me).unwrap()));
    // The rebind packet holds hashes only.
    let packet = s.json(&format!(
        "SELECT packet FROM profile_verifications WHERE account_id='{me}'"
    ));
    assert_eq!(
        packet["message"]["purpose"], "profile-verification",
        "the original result is kept"
    );

    // 2. Not confirmed (different person, unsure, no face): the badge goes for everyone and the
    //    verified picture is kept for 30 days.
    let kept_objects = objects_of(&s, &me, "private");
    let [a, b, c] = sizes(40);
    let r = alice
        .set_profile_image_sizes("private", &a, &b, &c)
        .unwrap();
    assert_eq!(r["verification"], "removed");
    assert_eq!(r["previous"], true);
    let status = alice.verification_status().unwrap();
    assert_eq!(status["state"], "none");
    assert_eq!(status["previous"]["verified"], true);
    let until = status["previous"]["until"].as_i64().unwrap();
    let days = (until - alice_now() as i64) as f64 / 86_400_000.0;
    assert!((29.9..=30.01).contains(&days), "{days}");
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert!(!verified(&bob.profile_image_status(&me).unwrap()));
    assert_eq!(objects_of(&s, &me, "private_previous"), kept_objects);
    // The kept objects are not expired as unreferenced media.
    s.sql("UPDATE media_objects SET completed_at=now()-interval '2 days'");
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM media_objects WHERE status='expired' AND id IN (SELECT unnest(objects) FROM profile_images WHERE account_id='{me}')"
        )),
        0
    );
    // A "same person" result for another picture than the verified one moves nothing.
    let third = alice.own_private_image_sha().unwrap();
    let [a, b, c] = sizes(60);
    let r = alice
        .set_private_image_same_person(&a, &b, &c, METHOD)
        .unwrap();
    assert_eq!(
        r["verification"], "none",
        "nothing to move: the badge is already gone"
    );
    assert_ne!(alice.own_private_image_sha().unwrap(), third);
    assert_eq!(
        alice.verification_status().unwrap()["previous"]["verified"],
        true,
        "the kept picture stays"
    );

    // 3. Restore: the previous picture and its badge come back, for connections too.
    let r = alice.restore_previous_profile_image().unwrap();
    assert_eq!(r["verified"], true);
    assert_eq!(alice.own_private_image_sha().unwrap(), second);
    let status = alice.verification_status().unwrap();
    assert_eq!(status["state"], "verified");
    assert!(status["previous"].is_null());
    assert_eq!(objects_of(&s, &me, "private"), kept_objects);
    assert!(!alice
        .profile_image("me", "private", "large")
        .unwrap()
        .is_empty());
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert!(verified(&bob.profile_image_status(&me).unwrap()));
    assert!(bob.profile_image(&me, "private", "small").is_ok());
    // Nothing left to restore.
    fail(
        alice.restore_previous_profile_image(),
        "previous_image_gone",
    );

    // 4. After 30 days the kept picture is deleted: its row goes, its objects expire.
    let [a, b, c] = sizes(90);
    alice
        .set_profile_image_sizes("private", &a, &b, &c)
        .unwrap();
    assert!(alice.verification_status().unwrap()["previous"].is_object());
    s.sql(&format!(
        "UPDATE previous_private_images SET expires_at=now()-interval '1 minute' WHERE account_id='{me}';
         UPDATE media_objects SET completed_at=now()-interval '31 days'"
    ));
    assert!(
        alice.verification_status().unwrap()["previous"].is_null(),
        "no longer offered"
    );
    s.maintain();
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM previous_private_images WHERE account_id='{me}'"
        )),
        0
    );
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM profile_images WHERE account_id='{me}' AND kind='private_previous'")),
        0
    );
    let gone: Vec<String> = serde_json::from_str(&kept_objects).unwrap();
    for object in gone {
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM media_objects WHERE id='{object}' AND status='expired'"
            )),
            1,
            "{object}"
        );
    }
    fail(
        alice.restore_previous_profile_image(),
        "previous_image_gone",
    );
}

#[test]
fn removing_the_private_picture_drops_the_kept_one() {
    let s = system();
    let mut alice = s.user("alice", true);
    let me = id(&alice.account);
    let [a, b, c] = sizes(210);
    alice
        .set_profile_image_sizes("private", &a, &b, &c)
        .unwrap();
    let sha = alice.own_private_image_sha().unwrap();
    alice.submit_verification(&sha, METHOD, 4).unwrap();
    let [a, b, c] = sizes(40);
    assert_eq!(
        alice
            .set_profile_image_sizes("private", &a, &b, &c)
            .unwrap()["previous"],
        true
    );
    alice.remove_profile_image("private").unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM previous_private_images WHERE account_id='{me}'"
        )),
        0
    );
    assert!(alice.verification_status().unwrap()["previous"].is_null());
}

#[test]
fn guests_cannot_verify() {
    let s = system();
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("web").unwrap();
    assert!(guest
        .submit_verification(&"a".repeat(64), METHOD, 4)
        .is_err());
    assert_eq!(guest.verification_status().unwrap()["state"], "none");
}
