//! Profile backgrounds (docs/specs/profile-images.md "Backgrounds") against the real server with
//! the mock providers: the same check as profile images, without the face rule. Every image is
//! generated here (solid colours and blocks as the mocks' markers); nothing explicit or abusive
//! is ever created.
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
/// Vertical black and white stripes: a different picture from any centred block.
fn stripes(w: u32, h: u32) -> Vec<u8> {
    let img = image::RgbImage::from_fn(w, h, |x, _| {
        image::Rgb(if (x * 8 / w).is_multiple_of(2) {
            [0, 0, 0]
        } else {
            [255, 255, 255]
        })
    });
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(img)
        .write_to(&mut out, image::ImageFormat::Jpeg)
        .unwrap();
    out.into_inner()
}
const SKY: [u8; 3] = [90, 150, 210];
const FIELD: [u8; 3] = [60, 140, 60];
const CYAN: [u8; 3] = [0, 255, 255]; // the mock's "AI-generated" marker
const PINK: [u8; 3] = [255, 20, 147]; // the mock's "explicit" marker
const MAGENTA: [u8; 3] = [255, 0, 255]; // the mock's "against the guidelines" marker

/// Card (≈640 px) and header (≈1600 px) of the same landscape picture.
fn pair(bg: [u8; 3], fg: [u8; 3], share: f64) -> (Vec<u8>, Vec<u8>) {
    (
        picture(640, 400, bg, fg, share),
        picture(1600, 1000, bg, fg, share),
    )
}
fn crop() -> Value {
    json!({"header":{"x":500,"y":300,"zoom":100},"card":{"x":200,"y":500,"zoom":150}})
}

#[test]
fn guests_cannot_upload_backgrounds() {
    let s = system();
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("web").unwrap();
    let (c, h) = pair(SKY, FIELD, 0.3);
    assert!(guest
        .set_profile_background("public", &c, &h, &crop())
        .is_err());
    let r = guest.post_json(
        "/images/check",
        json!({"kind":"background","variants":[socialhub_client_core::encoded(&c)]}),
    );
    fail(r, "account_required");
}

#[test]
fn public_background_is_checked_stored_labelled_repositioned_and_removed() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut carol = s.user("carol", true); // not connected: sees the public one
    let me = id(&alice.account);

    // No face needed: a plain landscape is fine; stored in plaintext for everyone.
    let (c, h) = pair(SKY, FIELD, 0.3);
    let r = alice
        .set_profile_background("public", &c, &h, &crop())
        .unwrap();
    assert_eq!(r["ai"], false);
    assert_eq!(carol.profile_background(&me, "public", "card").unwrap(), c);
    assert_eq!(
        carol.profile_background(&me, "public", "header").unwrap(),
        h
    );
    let status = carol.profile_background_status(&me).unwrap();
    assert_eq!(status["public"]["crop"], crop());
    assert_eq!(status["private"], Value::Null);

    // An AI-generated background is allowed and carries the label.
    let (c2, h2) = pair(CYAN, CYAN, 0.0);
    let r = alice
        .set_profile_background("public", &c2, &h2, &crop())
        .unwrap();
    assert_eq!(r["ai"], true);
    assert_eq!(
        carol.profile_background_status(&me).unwrap()["public"]["ai"],
        true
    );

    // Reposition: only the visible areas change (no new check), the version moves on.
    let checks = s.count(&format!(
        "SELECT count(*) FROM image_checks WHERE account_id='{me}'"
    ));
    let moved = json!({"header":{"x":100,"y":900,"zoom":200},"card":{"x":500,"y":500,"zoom":100}});
    alice.set_profile_background_crop("public", &moved).unwrap();
    let status = carol.profile_background_status(&me).unwrap();
    assert_eq!(status["public"]["crop"], moved);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM image_checks WHERE account_id='{me}'"
        )),
        checks
    );
    fail(
        alice.set_profile_background_crop(
            "public",
            &json!({"header":{"x":2000,"y":0,"zoom":100},"card":{"x":0,"y":0,"zoom":100}}),
        ),
        "invalid_crop",
    );

    // Remove: the stored objects go and everybody falls back at once.
    alice.remove_profile_background("public").unwrap();
    assert!(carol.profile_background(&me, "public", "card").is_err());
    assert_eq!(
        carol.profile_background_status(&me).unwrap()["public"],
        Value::Null
    );
    assert!(s
        .runtime
        .block_on(s.state.objects.get(&format!("public-background-{me}-0")))
        .is_err());
    // The profile picture is untouched by all of this.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM profile_images WHERE account_id='{me}'"
        )),
        0
    );
}

#[test]
fn private_background_is_checked_on_the_device_encrypted_and_shared_with_connections_only() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);

    let (pc, ph) = pair(SKY, FIELD, 0.3);
    alice
        .set_profile_background("public", &pc, &ph, &crop())
        .unwrap();
    // The private background is checked on the device only (no face rule). The server can't
    // see it, so it gets no AI label, even when the picture would have scored as generated.
    let (c, h) = pair(CYAN, [250, 250, 250], 0.2);
    let r = alice
        .set_private_profile_background_checked(&c, &h, &crop(), None)
        .unwrap();
    assert_eq!(r["ai"], false);
    assert_eq!(r["local_check"], "unverified");
    assert_eq!(
        s.count("SELECT count(*) FROM image_checks WHERE kind='private_background' AND ok"),
        1
    );
    // Nothing readable of it stays on the server: only ciphertext media objects.
    let row = s.json(&format!(
        "SELECT json_build_object('objects',objects) FROM profile_images WHERE account_id='{me}' AND kind='private_background'"
    ));
    let objects: Vec<String> = row["objects"]
        .as_array()
        .unwrap()
        .iter()
        .map(|o| o.as_str().unwrap().to_owned())
        .collect();
    assert_eq!(objects.len(), 2);
    for object in &objects {
        let stored = s.object(&format!("media-{object}-000000"));
        assert!(image::load_from_memory(&stored).is_err(), "ciphertext only");
        assert!(!stored.windows(32).any(|w| c.windows(32).next() == Some(w)));
    }
    // The only plaintext background objects are the public one's.
    assert_eq!(s.object(&format!("public-background-{me}-0")), pc);
    assert_eq!(s.object(&format!("public-background-{me}-1")), ph);

    // Bob (connected) gets it through the card, verified against the check; Carol doesn't.
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    let status = bob.profile_background_status(&me).unwrap();
    assert_eq!(status["private"]["crop"], crop());
    assert_eq!(status["private"]["ai"], false);
    assert_eq!(bob.profile_background(&me, "private", "card").unwrap(), c);
    assert_eq!(bob.profile_background(&me, "private", "header").unwrap(), h);
    carol.sync_peer_cards().unwrap();
    assert_eq!(
        carol.profile_background_status(&me).unwrap()["private"],
        Value::Null
    );
    assert!(carol.profile_background(&me, "private", "card").is_err());
    // A card with a private picture and a private background still fits.
    let face = pair(SKY, [224, 172, 105], 0.2);
    alice
        .set_private_profile_image_checked(&face.0, &face.1, &face.1)
        .unwrap();
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert!(bob.profile_image_status(&me).unwrap()["private"] == true);
    assert!(bob.profile_background_status(&me).unwrap()["private"].is_object());

    // Reposition travels in the next card.
    let moved = json!({"header":{"x":0,"y":1000,"zoom":300},"card":{"x":1000,"y":0,"zoom":100}});
    alice
        .set_profile_background_crop("private", &moved)
        .unwrap();
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert_eq!(
        bob.profile_background_status(&me).unwrap()["private"]["crop"],
        moved
    );
    // A new device restores it from Alice's encrypted record.
    alice.restore_profile_image().unwrap();
    assert_eq!(
        alice.profile_background("me", "private", "card").unwrap(),
        c
    );

    // Replacing deletes the old encrypted blobs at once.
    let (c3, h3) = pair(FIELD, SKY, 0.4);
    alice
        .set_private_profile_background_checked(&c3, &h3, &crop(), None)
        .unwrap();
    for object in &objects {
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM media_objects WHERE id='{object}' AND status<>'expired'"
            )),
            0
        );
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM media_chunks WHERE object_id='{object}'"
            )),
            0
        );
        assert!(s
            .runtime
            .block_on(s.state.objects.get(&format!("media-{object}-000000")))
            .is_err());
    }
    // Removing deletes them too, and Bob falls back to the public one with the next card.
    let row = s.json(&format!(
        "SELECT json_build_object('objects',objects) FROM profile_images WHERE account_id='{me}' AND kind='private_background'"
    ));
    alice.remove_profile_background("private").unwrap();
    for object in row["objects"].as_array().unwrap() {
        let object = object.as_str().unwrap();
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM media_objects WHERE id='{object}' AND status<>'expired'"
            )),
            0
        );
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM media_chunks WHERE object_id='{object}'"
            )),
            0
        );
    }
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    let status = bob.profile_background_status(&me).unwrap();
    assert_eq!(status["private"], Value::Null);
    assert!(status["public"].is_object());
}

#[test]
fn backgrounds_breaking_the_rules_are_refused_without_a_strike() {
    let s = system();
    let mut alice = s.user("alice", true);
    let me = id(&alice.account);
    // The public background gets the server's checks.
    let (c, h) = pair(PINK, PINK, 0.0);
    fail(
        alice.set_profile_background("public", &c, &h, &crop()),
        "image_explicit",
    );
    let (c, h) = pair(MAGENTA, MAGENTA, 0.0);
    fail(
        alice.set_profile_background("public", &c, &h, &crop()),
        "image_guidelines",
    );
    // The private one never goes to the server's check: the old plaintext path is refused
    // before anything is decoded (the device checks it; see private_media_providers.rs).
    fail(
        alice.set_profile_background("private", &c, &h, &crop()),
        "image_check_paused",
    );
    fail(
        alice.post_json(
            "/images/check",
            json!({"kind":"private_background","variants":[socialhub_client_core::encoded(&c),socialhub_client_core::encoded(&h)]}),
        ),
        "image_check_paused",
    );
    // Different pictures as card and header are refused.
    let (c, _) = pair(SKY, FIELD, 0.3);
    let h = stripes(1600, 1000);
    fail(
        alice.set_profile_background("public", &c, &h, &crop()),
        "image_variants_mismatch",
    );
    // A refused attempt is no strike (as for posts); nothing was stored.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM strikes WHERE account_id='{me}'"
        )),
        0
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM profile_images WHERE account_id='{me}'"
        )),
        0
    );
    // A bad crop is refused before anything is sent.
    let (c, h) = pair(SKY, FIELD, 0.3);
    fail(
        alice.set_profile_background("public", &c, &h, &json!({"header":{}})),
        "invalid_crop",
    );
}

#[test]
fn known_csam_as_a_public_background_is_blocked_and_reported() {
    let s = system();
    let mut alice = s.user("alice", true);
    let me = id(&alice.account);
    let pattern = socialhub_server::csam::test_pattern();
    let large = {
        let img = image::load_from_memory(&pattern).unwrap().resize_exact(
            512,
            512,
            image::imageops::FilterType::Nearest,
        );
        let mut out = std::io::Cursor::new(Vec::new());
        img.write_to(&mut out, image::ImageFormat::Png).unwrap();
        out.into_inner()
    };
    // Known-CSAM matching covers public profile media only (f555dac1,
    // docs/legal/csam-and-logging.md); private backgrounds are outside the automated check.
    fail(
        alice.set_profile_background("public", &pattern, &large, &crop()),
        "image_not_allowed",
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM csam_reports WHERE account_id='{me}' AND context='public_profile_background'"
        )),
        1
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM profile_images WHERE account_id='{me}'"
        )),
        0
    );
}
