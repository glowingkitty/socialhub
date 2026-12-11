//! Profile images and CSAM handling (docs/specs/profile-images.md) against the real server with
//! the mock providers. Every image is generated here (solid colours and simple shapes as the
//! mocks' markers); nothing explicit or abusive is ever created.
mod common;
use common::*;
use serde_json::json;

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

/// A picture of `w`×`h` filled with `bg`, with a `fg` block covering `share` of the area.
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
const SKY: [u8; 3] = [90, 150, 210];
const SKIN: [u8; 3] = [224, 172, 105]; // the mock's "face" marker
const CYAN: [u8; 3] = [0, 255, 255]; // the mock's "AI-generated" marker
const PINK: [u8; 3] = [255, 20, 147]; // the mock's "explicit" marker
const BEIGE: [u8; 3] = [235, 215, 180];
const SWIM: [u8; 3] = [0, 90, 200]; // swimwear band: allowed

fn pair(bg: [u8; 3], fg: [u8; 3], share: f64) -> (Vec<u8>, Vec<u8>) {
    (
        picture(480, 360, bg, fg, share),
        picture(1280, 960, bg, fg, share),
    )
}
fn rejected(c: &mut Sdk, kind: &str, images: (Vec<u8>, Vec<u8>), code: &str) {
    fail(c.set_profile_image(kind, &images.0, &images.1), code);
}

#[test]
fn guests_cannot_upload_profile_images() {
    let s = system();
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("web").unwrap();
    let (t, l) = pair(SKY, SKIN, 0.2);
    assert!(guest.set_profile_image("public", &t, &l).is_err());
    let r = guest.post_json(
        "/images/check",
        json!({"kind":"public","variants":[socialhub_client_core::encoded(&t)]}),
    );
    fail(r, "account_required");
}

#[test]
fn legacy_private_profile_check_is_paused_before_decoding() {
    let s = system();
    let mut alice = s.user("alice", true);
    let (small, _) = pair(SKY, SKIN, 0.2);
    for variant in [
        "invalid base64".to_owned(),
        socialhub_client_core::encoded(&small),
    ] {
        fail(
            alice.post_json(
                "/images/check",
                json!({"kind":"private","variants":[variant]}),
            ),
            "image_check_paused",
        );
    }
    assert_eq!(
        s.count("SELECT count(*) FROM image_checks WHERE kind='private'"),
        0
    );
}

#[test]
fn private_photo_check_sends_digests_and_encrypted_objects_only() {
    let s = system();
    let mut alice = s.user("alice", true);
    let [small, medium, large] = three(SKY, SKIN, 0.21);
    let start = alice.transport.sent.len();
    let result = alice
        .set_private_profile_image_checked(&small, &medium, &large)
        .unwrap();
    assert_eq!(result["local_check"], "unverified");
    let transmitted = &alice.transport.sent[start..];
    assert!(transmitted
        .iter()
        .any(|request| request.starts_with("/images/private-check ")));
    assert!(!transmitted
        .iter()
        .any(|request| request.starts_with("/images/check ")));
    for variant in [&small, &medium, &large] {
        let encoded = socialhub_client_core::encoded(variant);
        assert!(transmitted
            .iter()
            .all(|request| !request.contains(&encoded)));
    }
    let objects = s.json(&format!(
        "SELECT to_json(objects) FROM profile_images WHERE account_id='{}' AND kind='private'",
        id(&alice.account),
    ));
    for object in objects.as_array().unwrap() {
        let bytes = s.object(&format!("media-{}-000000", object.as_str().unwrap()));
        assert!(image::load_from_memory(&bytes).is_err());
    }
    assert_eq!(
        alice.profile_image("me", "private", "large").unwrap(),
        large
    );
}

#[test]
fn private_photo_check_invites_qr_contacts_once_per_revision() {
    let s = system();
    let mut alice = s.user("photo-owner", true);
    let mut bob = s.user("photo-peer", true);
    let mut outsider = s.user("photo-outsider", true);
    let me = id(&alice.account);
    let bob_id = id(&bob.account);
    let [small, medium, large] = three(SKY, SKIN, 0.21);
    alice
        .set_private_profile_image_checked(&small, &medium, &large)
        .unwrap();
    connect(&mut alice, &mut bob);
    bob.sync_peer_cards().unwrap();
    let where_clause = format!("WHERE subject_id='{me}' AND voter_id='{bob_id}'");
    let query = format!("SELECT to_json(check_id) FROM profile_photo_questions {where_clause}");
    let check = s.json(&query).as_str().unwrap().to_owned();
    assert_eq!(s.count(&format!(
        "SELECT count(*) FROM profile_photo_questions q JOIN profile_images p ON p.check_id=q.check_id
         {where_clause} AND q.due_at BETWEEN p.updated_at+interval '12 hours'
               AND p.updated_at+interval '72 hours'+interval '10 seconds'",
    )), 1);
    assert_eq!(
        bob.profile_image_status(&me).unwrap()["confirmation"]["prompt"],
        json!(null)
    );
    assert!(bob.confirm_profile_photo(&me, &check, true).is_err());
    s.sql(&format!(
        "UPDATE profile_photo_questions SET due_at=now()-interval '1 minute' {where_clause}"
    ));
    assert_eq!(
        bob.profile_image_status(&me).unwrap()["confirmation"]["prompt"],
        check
    );
    assert!(outsider.confirm_profile_photo(&me, &check, true).is_err());
    bob.confirm_profile_photo(&me, &check, true).unwrap();
    assert!(bob.confirm_profile_photo(&me, &check, false).is_err());
    assert_eq!(
        bob.profile_image_status(&me).unwrap()["confirmation"]["prompt"],
        json!(null)
    );
    let own = alice.profile_image_status("me").unwrap();
    assert_eq!(own["confirmation"]["state"], "pending");
    assert_eq!(own["confirmation"]["prompt"], json!(null));
    assert!(own["confirmation"].get("votes").is_none());
    let [small, medium, large] = three(SKIN, SKY, 0.50);
    alice
        .set_private_profile_image_checked(&small, &medium, &large)
        .unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM profile_photo_questions {where_clause}"
        )),
        2
    );
    assert!(bob.confirm_profile_photo(&me, &check, false).is_err());
}

#[test]
fn public_and_private_images_are_checked_stored_and_shared() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);

    // Public: anything the guidelines allow (here a landscape); stored in plaintext.
    let (t, l) = pair(SKY, [60, 140, 60], 0.3);
    let r = alice.set_profile_image("public", &t, &l).unwrap();
    assert_eq!(r["ai"], false);
    assert_eq!(bob.profile_image(&me, "public", "thumb").unwrap(), t);
    let signed_out = s.request(
        "GET",
        &format!("/people/{me}/profile-image?size=thumb"),
        None,
        json!(null),
    );
    assert_eq!(signed_out.status(), 200);
    assert_eq!(signed_out.bytes().unwrap().as_ref(), t);
    // An AI-generated public image is allowed and labelled.
    let (t, l) = pair(CYAN, CYAN, 0.0);
    assert_eq!(
        alice.set_profile_image("public", &t, &l).unwrap()["ai"],
        true
    );
    assert_eq!(bob.profile_image_status(&me).unwrap()["public"]["ai"], true);

    // Private: a clear face; checked first, then only ciphertext reaches the server.
    let (t, l) = pair(SKY, SKIN, 0.2);
    let checks_before = s.count("SELECT count(*) FROM image_checks WHERE kind='private' AND ok");
    alice.set_profile_image("private", &t, &l).unwrap();
    assert_eq!(
        s.count("SELECT count(*) FROM image_checks WHERE kind='private' AND ok"),
        checks_before + 1
    );
    let check = s.json(&format!(
        "SELECT json_build_object('check',check_id,'objects',objects) FROM profile_images WHERE account_id='{me}' AND kind='private'"
    ));
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM image_checks WHERE id='{}' AND created_at <= now()",
            check["check"].as_str().unwrap()
        )),
        1
    );
    for object in check["objects"].as_array().unwrap() {
        let stored = s.object(&format!("media-{}-000000", object.as_str().unwrap()));
        assert!(
            !stored.windows(16).any(|w| t.windows(16).next() == Some(w)),
            "ciphertext only"
        );
        assert!(
            image::load_from_memory(&stored).is_err(),
            "not a readable image"
        );
    }
    // A connection gets the key in the card and verifies the bytes against the check.
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    let started = std::time::Instant::now();
    let http_before = bob.transport.http_time;
    let requests_before = bob.transport.requests;
    let status = bob.profile_image_status(&me).unwrap();
    assert_eq!(status["private"], true);
    assert_eq!(
        status["private_revision"],
        bob.peer_private_image_versions()[&me]
    );
    assert_eq!(bob.profile_image(&me, "private", "thumb").unwrap(), t);
    let total = started.elapsed();
    let http = bob.transport.http_time - http_before;
    eprintln!(
        "Private profile thumbnail: {} HTTP requests, {:.2?} transport, {:.2?} client work (including decryption and integrity checks)",
        bob.transport.requests - requests_before,
        http,
        total.saturating_sub(http)
    );
    assert_eq!(bob.profile_image(&me, "private", "large").unwrap(), l);
    // Someone not connected cannot.
    let mut carol = s.user("carol", true);
    assert!(carol.profile_image(&me, "private", "thumb").is_err());
    // A new device of Alice restores the private image from her encrypted record.
    alice.restore_profile_image().unwrap();
    assert_eq!(alice.profile_image("me", "private", "thumb").unwrap(), t);
}

/// docs/specs/profile-images.md "Sizes": small ≈160, medium ≈640 and large ≈2048 px.
fn three(bg: [u8; 3], fg: [u8; 3], share: f64) -> [Vec<u8>; 3] {
    [
        picture(160, 120, bg, fg, share),
        picture(640, 480, bg, fg, share),
        picture(2048, 1536, bg, fg, share),
    ]
}

#[test]
fn pictures_are_stored_in_three_sizes_and_legacy_pictures_keep_working() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);
    let url = |size: &str| format!("/people/{me}/profile-image?size={size}");
    let get = |size: &str| {
        let r = s.request("GET", &url(size), None, json!(null));
        assert_eq!(r.status(), 200, "size={size}");
        r.bytes().unwrap().to_vec()
    };

    // A legacy public picture (two sizes): small is its thumb, medium and large its large one.
    let (t, l) = pair(SKY, [60, 140, 60], 0.3);
    alice.set_profile_image("public", &t, &l).unwrap();
    assert_eq!(get("small"), t);
    assert_eq!(get("thumb"), t);
    assert_eq!(get("medium"), l);
    assert_eq!(get("large"), l);
    let status = alice.profile_image_status("me").unwrap();
    assert_eq!(status["sizes"]["public"], 2);
    assert_eq!(status["legacy"], true);

    // Three sizes: each size returns its own bytes; the old `thumb` is the small one.
    let [small, medium, large] = three(SKY, [60, 140, 60], 0.3);
    let r = alice
        .set_profile_image_sizes("public", &small, &medium, &large)
        .unwrap();
    assert_eq!(r["sizes"], 3);
    assert_eq!(get("small"), small);
    assert_eq!(get("thumb"), small);
    assert_eq!(get("medium"), medium);
    assert_eq!(get("large"), large);
    assert_eq!(get(""), large);
    assert_eq!(bob.profile_image(&me, "public", "medium").unwrap(), medium);
    assert_eq!(
        s.count(&format!(
            "SELECT cardinality(objects)::bigint FROM profile_images WHERE account_id='{me}' AND kind='public'"
        )),
        3
    );
    let meta = bob.profile_image_status(&me).unwrap();
    assert_eq!(meta["public"]["sizes"], 3);
    assert_eq!(meta["sizes"]["public"], 3);
    assert_eq!(meta["legacy"], false);

    // A legacy private picture still decrypts, and maps medium and large to its large one.
    let (pt, pl) = pair(SKY, SKIN, 0.2);
    alice.set_profile_image("private", &pt, &pl).unwrap();
    // (Alice's own status would backfill it silently: tests/profile_image_backfill.rs.)
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert_eq!(bob.profile_image(&me, "private", "small").unwrap(), pt);
    assert_eq!(bob.profile_image(&me, "private", "medium").unwrap(), pl);
    assert_eq!(bob.profile_image(&me, "private", "large").unwrap(), pl);
    assert_eq!(
        bob.profile_image_status(&me).unwrap()["sizes"]["private"],
        2
    );

    // Three private sizes: each encrypted with its own key, ciphertext only on the server.
    let [small, medium, large] = three(SKY, SKIN, 0.2);
    let r = alice
        .set_profile_image_sizes("private", &small, &medium, &large)
        .unwrap();
    assert_eq!(r["sizes"], 3);
    let stored = s.json(&format!(
        "SELECT json_build_object('objects',p.objects,'hashes',c.sha256s) FROM profile_images p JOIN image_checks c ON c.id=p.check_id WHERE p.account_id='{me}' AND p.kind='private'"
    ));
    let objects = stored["objects"].as_array().unwrap();
    assert_eq!(objects.len(), 3);
    assert_eq!(stored["hashes"].as_array().unwrap().len(), 3);
    for (object, plain) in objects.iter().zip([&small, &medium, &large]) {
        let blob = s.object(&format!("media-{}-000000", object.as_str().unwrap()));
        assert!(
            !blob
                .windows(16)
                .any(|w| plain.windows(16).next() == Some(w)),
            "ciphertext only"
        );
        assert!(image::load_from_memory(&blob).is_err());
    }
    let own = alice.profile_image_status("me").unwrap();
    assert_eq!(own["sizes"], json!({"public":3,"private":3}));
    assert_eq!(own["legacy"], false);
    let card = alice.state["profile"]["image"].clone();
    let keys: Vec<&str> = ["thumb", "medium", "large"]
        .iter()
        .map(|f| card[*f]["key"].as_str().unwrap())
        .collect();
    assert!(
        keys[0] != keys[1] && keys[1] != keys[2] && keys[0] != keys[2],
        "each size has its own key"
    );
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert_eq!(bob.profile_image(&me, "private", "small").unwrap(), small);
    assert_eq!(bob.profile_image(&me, "private", "thumb").unwrap(), small);
    assert_eq!(bob.profile_image(&me, "private", "medium").unwrap(), medium);
    assert_eq!(bob.profile_image(&me, "private", "large").unwrap(), large);
    assert_eq!(
        bob.profile_image_status(&me).unwrap()["sizes"]["private"],
        3
    );
    // A new device of Alice restores all three sizes from her encrypted record.
    alice.restore_profile_image().unwrap();
    assert_eq!(
        alice.profile_image("me", "private", "medium").unwrap(),
        medium
    );
    // Four variants are refused.
    let four: Vec<String> = [&small, &medium, &large, &large]
        .iter()
        .map(socialhub_client_core::encoded)
        .collect();
    fail(
        alice.post_json("/images/check", json!({"kind":"public","variants":four})),
        "invalid_image",
    );
}

#[test]
fn private_images_must_show_a_real_face_and_no_image_may_be_explicit() {
    let s = system();
    let mut alice = s.user("alice", true);
    rejected(
        &mut alice,
        "private",
        pair(CYAN, SKIN, 0.2),
        "image_ai_generated",
    );
    rejected(
        &mut alice,
        "private",
        pair(SKY, [60, 140, 60], 0.3),
        "image_no_face",
    );
    rejected(
        &mut alice,
        "private",
        pair(SKY, SKIN, 0.01),
        "image_no_face",
    );
    rejected(
        &mut alice,
        "public",
        pair(PINK, PINK, 0.0),
        "image_explicit",
    );
    rejected(
        &mut alice,
        "private",
        pair(PINK, SKIN, 0.2),
        "image_explicit",
    );
    // Swimwear is fine (Instagram-like standard).
    let (t, l) = pair(BEIGE, SWIM, 0.25);
    alice.set_profile_image("public", &t, &l).unwrap();
    // A mismatched pair (clean thumbnail, different large image) is refused.
    let t = picture(480, 360, SKY, SKIN, 0.2);
    let l = picture(1280, 960, [20, 20, 20], [240, 240, 240], 0.5);
    fail(
        alice.set_profile_image("public", &t, &l),
        "image_variants_mismatch",
    );
    // Rejections store only the outcome and hashes, never the image.
    assert!(s.count("SELECT count(*) FROM image_checks WHERE NOT ok") >= 5);
}

#[test]
fn known_csam_is_blocked_preserved_reported_and_the_admin_is_emailed() {
    let s = system();
    let mut alice = s.user("alice", true);
    let me = id(&alice.account);
    // The mock provider's generated checkerboard stands in for a hash match.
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
    fail(
        alice.set_profile_image("public", &pattern, &large),
        "image_not_allowed",
    );
    let report = s.json(&format!(
        "SELECT json_build_object('status',status,'context',context,'images',cardinality(image_hashes),'stored',objects) FROM csam_reports WHERE account_id='{me}'"
    ));
    assert_eq!(report["status"], "to_report");
    assert_eq!(report["context"], "public_profile_image");
    assert_eq!(report["images"], 1);
    // Nothing of the content is stored, not even encrypted: only hashes and report metadata.
    let id: String = s
        .json(&format!(
            "SELECT to_json(id) FROM csam_reports WHERE account_id='{me}'"
        ))
        .as_str()
        .unwrap()
        .to_owned();
    assert!(s
        .runtime
        .block_on(s.state.objects.get(&format!("evidence-{id}-0")))
        .is_err());
    let hashes = s.json(&format!(
        "SELECT to_json(image_hashes) FROM csam_reports WHERE id='{id}'"
    ));
    assert_eq!(hashes.as_array().unwrap().len(), 1);
    assert_eq!(s.count("SELECT count(*) FROM profile_images"), 0);
    // The account is suspended and the admin was emailed (ids only, no content).
    fail(alice.post("hello", "met", None), "account_suspended");
    let mails: Vec<String> = [
        "../../.local/development-mailbox",
        ".local/development-mailbox",
    ]
    .iter()
    .filter_map(|d| std::fs::read_dir(d).ok())
    .flatten()
    .flatten()
    .filter_map(|f| std::fs::read_to_string(f.path()).ok())
    .filter(|t| t.contains("\"kind\":\"csam\"") && t.contains(&me))
    .collect();
    assert_eq!(mails.len(), 1);
    assert!(!mails[0].contains("base64") && !mails[0].contains("data:image"));
    // The admin tooling lists it and records the filed report.
    let listed = s
        .runtime
        .block_on(socialhub_server::csam::reports(&s.state))
        .unwrap();
    assert!(listed.iter().any(|r| r["id"] == id.as_str()));
    s.runtime
        .block_on(socialhub_server::csam::mark_reported(
            &s.state,
            &id,
            "TEST-REF-1",
        ))
        .unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM csam_reports WHERE id='{id}' AND status='reported'"
        )),
        1
    );

    // The same pattern in a public post's media is blocked before anyone sees it.
    let mut bob = s.user("bob", true);
    let m = bob
        .prepare_media(
            &mut socialhub_client_core::media::MemorySource(&large),
            "post",
            None,
            None,
        )
        .unwrap();
    bob.upload_media(&m, &mut socialhub_client_core::media::MemorySource(&large))
        .unwrap();
    fail(
        bob.post_with_media("look", "public", None, std::slice::from_ref(&m)),
        "media_not_allowed",
    );
    assert_eq!(
        s.count("SELECT count(*) FROM posts WHERE payload->>'text'='look'"),
        0
    );
    // The uploaded media were deleted at once (no chunk is left in storage).
    let object = m["object_id"].as_str().unwrap();
    assert!(s
        .runtime
        .block_on(s.state.objects.get(&format!("media-{object}-000000")))
        .is_err());
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM media_objects WHERE id='{object}' AND status='expired'"
        )),
        1
    );
}

/// Staging, 5 Dec 2026: Sightengine's plan was used up and every private picture failed with
/// "can't be checked right now". Now Jev's reading of the same photo stands in (nudity, AI, a
/// face), the outage is recorded and the owner alerted, and nothing is saved unchecked.
#[test]
fn a_used_up_sightengine_plan_falls_back_to_jev_and_alerts_the_owner() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock_quota".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = s.user("alice", true);
    let me = id(&alice.account);

    // A real-looking photo with a face uploads on the first try, checked by Jev.
    let (t, l) = pair(SKY, SKIN, 0.2);
    alice.set_profile_image("private", &t, &l).unwrap();
    assert_eq!(alice.profile_image("me", "private", "small").unwrap(), t);
    let by = s.json(&format!(
        "SELECT result FROM image_checks WHERE account_id='{me}' AND kind='private' AND ok"
    ));
    assert_eq!(by["by"], "jev");
    // The rules still hold: no face, AI-generated and explicit pictures are refused.
    rejected(&mut alice, "private", pair(SKY, SKY, 0.0), "image_no_face");
    rejected(
        &mut alice,
        "private",
        pair(CYAN, SKIN, 0.2),
        "image_ai_generated",
    );
    rejected(&mut alice, "public", pair(PINK, SKY, 0.1), "image_explicit");
    // A public picture still gets its AI label.
    alice
        .set_profile_image("public", &pair(CYAN, SKY, 0.1).0, &pair(CYAN, SKY, 0.1).1)
        .unwrap();
    assert_eq!(
        alice.profile_image_status("me").unwrap()["public"]["ai"],
        true
    );

    // The outage is kept, alerted once (not on every upload) and visible on /health/providers.
    let row = s.json(
        "SELECT json_build_object('ok',ok,'problem',problem,'alerted',alerted_at IS NOT NULL) FROM provider_status WHERE provider='sightengine'",
    );
    assert_eq!(
        row,
        json!({"ok":false,"problem":"quota_exhausted","alerted":true})
    );
    // Admin only (tests/fail_loudly.rs covers the refusals): alice is made the admin here.
    s.sql(&format!(
        "UPDATE accounts SET email='admin@example.test' WHERE id='{me}'"
    ));
    let health = s.request(
        "GET",
        "/health/providers",
        alice.token.as_str(),
        json!(null),
    );
    assert_eq!(health.status(), 200);
    let health: serde_json::Value = health.json().unwrap();
    assert_eq!(
        health["providers"]["sightengine"]["problem"],
        "quota_exhausted"
    );
    assert!(
        health["providers"]["sightengine"]["detail"].is_null(),
        "no provider message in public"
    );
    // The mock moderation is not Jev: only the configured real providers get a row.
    assert!(health["providers"]["jev"].is_null());
}

/// With neither Sightengine nor a photo reading, a private picture is not saved, and the
/// error says the checks are paused (the owner has to act), not "try again in a few minutes".
#[test]
fn without_any_photo_check_the_error_says_checks_are_paused() {
    let s = System::configured(|s| {
        s.moderation.provider = "none".into();
        s.ai_detection.provider = "mock_quota".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = s.user("alice", true);
    rejected(
        &mut alice,
        "private",
        pair(SKY, SKIN, 0.2),
        "image_check_paused",
    );
    assert_eq!(
        s.count("SELECT count(*) FROM profile_images WHERE kind='private'"),
        0
    );
}

/// The private picture survives a username sync at sign-in, and a device that lost it takes it
/// back from the owner's encrypted record when it next asks for its pictures.
#[test]
fn the_own_private_picture_survives_a_sign_in_and_comes_back_when_lost() {
    let s = system();
    let mut alice = s.user("alice", true);
    // Three sizes: a legacy picture would be backfilled by the own status calls below.
    let [t, m, l] = three(SKY, SKIN, 0.2);
    alice
        .set_profile_image_sizes("private", &t, &m, &l)
        .unwrap();
    // A stored name that differs from the account's (an older device state): the sign-in
    // sync used to replace the whole local profile, keys of the picture included.
    alice.state["profile"]["username"] = json!("someone-else");
    alice.refresh_session().unwrap();
    assert!(
        alice.state["profile"]["image"].is_object(),
        "a sign-in keeps the picture"
    );
    assert_eq!(alice.profile_image_status("me").unwrap()["private"], true);

    // Lost locally (as on the owner's phone on 5 Dec 2026): the status restores it.
    alice.state["profile"]["image"] = serde_json::Value::Null;
    let version = alice.state["profile"]["version"].as_u64().unwrap();
    assert_eq!(alice.profile_image_status("me").unwrap()["private"], true);
    assert_eq!(alice.profile_image("me", "private", "small").unwrap(), t);
    assert!(
        alice.state["profile"]["version"].as_u64().unwrap() > version,
        "connections get it back with the next peer cards"
    );
}
