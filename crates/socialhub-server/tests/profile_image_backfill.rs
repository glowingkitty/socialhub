//! Silent backfill of profile pictures saved before the three sizes (docs/specs/profile-images.md
//! "Sizes"): public ones on the server (worker), private ones on the owner's device (core).
//! Every image is generated here (solid colours and the mocks' markers).
mod common;
use common::*;
use serde_json::json;
use socialhub_server::profile_image_backfill;

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn picture(w: u32, h: u32, fg: [u8; 3]) -> Vec<u8> {
    let img = image::RgbImage::from_fn(w, h, |x, y| {
        let inside = x > w * 3 / 10 && x < w * 7 / 10 && y > h * 3 / 10 && y < h * 7 / 10;
        image::Rgb(if inside { fg } else { [90, 150, 210] })
    });
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(img)
        .write_to(&mut out, image::ImageFormat::Jpeg)
        .unwrap();
    out.into_inner()
}
const GREEN: [u8; 3] = [60, 140, 60];
const SKIN: [u8; 3] = [224, 172, 105]; // the mock's "face" marker

fn dimensions(bytes: &[u8]) -> (u32, u32) {
    let img = image::load_from_memory(bytes).unwrap();
    (img.width(), img.height())
}

fn backfill(s: &System) -> serde_json::Value {
    s.runtime
        .block_on(profile_image_backfill::run(&s.state, 1000))
        .unwrap()
}

#[test]
fn legacy_public_pictures_get_three_sizes_on_the_server() {
    let s = system();
    let mut alice = s.user("alice", true);
    let me = id(&alice.account);
    let get = |size: &str| {
        let r = s.request(
            "GET",
            &format!("/people/{me}/profile-image?size={size}"),
            None,
            json!(null),
        );
        assert_eq!(r.status(), 200, "size={size}");
        r.bytes().unwrap().to_vec()
    };
    let (t, l) = (picture(480, 360, GREEN), picture(1280, 960, GREEN));
    let version = alice.set_profile_image("public", &t, &l).unwrap()["version"]
        .as_i64()
        .unwrap();
    let check = s.json(&format!(
        "SELECT to_jsonb(check_id) FROM profile_images WHERE account_id='{me}' AND kind='public'"
    ));
    assert_eq!(
        alice.profile_image_status("me").unwrap()["sizes"]["public"],
        2
    );

    assert!(backfill(&s)["backfilled"].as_u64().unwrap() >= 1);
    let status = alice.profile_image_status("me").unwrap();
    assert_eq!(status["sizes"]["public"], 3);
    assert_eq!(status["public"]["version"], version + 1);
    assert_eq!(dimensions(&get("small")), (213, 160));
    assert_eq!(dimensions(&get("medium")), (853, 640));
    assert_eq!(get("large"), l, "the large picture is kept as it was");
    // The same check, now with the hashes of the three stored sizes.
    let row = s.json(&format!(
        "SELECT json_build_object('check',p.check_id,'objects',p.objects,'hashes',c.sha256s) FROM profile_images p JOIN image_checks c ON c.id=p.check_id WHERE p.account_id='{me}' AND p.kind='public'"
    ));
    assert_eq!(row["check"], check);
    let objects = row["objects"].as_array().unwrap();
    assert_eq!(objects.len(), 3);
    for (object, hash) in objects.iter().zip(row["hashes"].as_array().unwrap()) {
        let bytes = s.object(object.as_str().unwrap());
        assert_eq!(hash.as_str().unwrap(), format!("{:x}", sha2_digest(&bytes)));
    }

    // Safe to rerun: nothing left to do for Alice.
    backfill(&s);
    assert_eq!(
        alice.profile_image_status("me").unwrap()["public"]["version"],
        version + 1
    );

    // Interrupted after the first step (large already moved to the third slot): a rerun reads
    // the original large picture and finishes.
    let (t, l) = (
        picture(480, 360, [200, 60, 60]),
        picture(1280, 960, [200, 60, 60]),
    );
    alice.set_profile_image("public", &t, &l).unwrap();
    let large_key = format!("public-image-{me}-2");
    s.runtime
        .block_on(s.state.objects.put(&large_key, &l))
        .unwrap();
    s.sql(&format!(
        "UPDATE profile_images SET objects=ARRAY['public-image-{me}-0','{large_key}'] WHERE account_id='{me}' AND kind='public'"
    ));
    assert_eq!(get("large"), l);
    backfill(&s);
    assert_eq!(dimensions(&get("medium")), (853, 640));
    assert_eq!(get("large"), l);
}

fn sha2_digest(bytes: &[u8]) -> impl std::fmt::LowerHex {
    use sha2::Digest;
    sha2::Sha256::digest(bytes)
}

#[test]
fn legacy_private_pictures_get_three_sizes_on_the_owners_device() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);
    let (t, l) = (picture(480, 360, SKIN), picture(1280, 960, SKIN));
    alice.set_profile_image("private", &t, &l).unwrap();
    assert_eq!(alice.own_private_image_sha().unwrap().len(), 64);

    // Refreshing the own status backfills the private picture silently, once.
    let status = alice.profile_image_status("me").unwrap();
    assert_eq!(status["sizes"]["private"], 3);
    assert_eq!(status["legacy"], false);
    assert_eq!(alice.backfill_private_image_sizes(), "none");
    assert_eq!(
        dimensions(&alice.profile_image("me", "private", "small").unwrap()),
        (213, 160)
    );
    assert_eq!(alice.profile_image("me", "private", "large").unwrap(), l);

    // Connections get the three sizes in the next card, verified against the new check.
    alice.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert_eq!(
        bob.profile_image_status(&me).unwrap()["sizes"]["private"],
        3
    );
    assert_eq!(
        dimensions(&bob.profile_image(&me, "private", "medium").unwrap()),
        (853, 640)
    );
    assert_eq!(bob.profile_image(&me, "private", "large").unwrap(), l);
}
