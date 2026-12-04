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
    assert_eq!(bob.profile_image(&me, "private", "thumb").unwrap(), t);
    assert_eq!(bob.profile_image(&me, "private", "large").unwrap(), l);
    // Someone not connected cannot.
    let mut carol = s.user("carol", true);
    assert!(carol.profile_image(&me, "private", "thumb").is_err());
    // A new device of Alice restores the private image from her encrypted record.
    alice.restore_profile_image().unwrap();
    assert_eq!(alice.profile_image("me", "private", "thumb").unwrap(), t);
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
    assert_eq!(report["images"], 2);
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
    assert_eq!(hashes.as_array().unwrap().len(), 2);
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
