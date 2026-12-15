//! Own devices keep the latest private picture and background (docs/specs/profile-images.md
//! "Own devices"): a device that missed a replacement on another own device takes the new keys
//! from the owner's encrypted record, never sends connections the replaced ones, and reports
//! `pending` (never the public picture) while the new keys are not there yet.
//! Every image is generated here (solid colours and simple shapes as the mocks' markers).
mod common;
use common::*;
use serde_json::{json, Value};
use sha2::Digest;

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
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
const SKY: [u8; 3] = [90, 150, 210];
const FIELD: [u8; 3] = [60, 140, 60];
const SKIN: [u8; 3] = [224, 172, 105]; // the mock's "face" marker

/// Small, medium and large at the current sizes (short edges 160 and 1024; "Sizes" in
/// docs/specs/profile-images.md), so no own device backfills them with newly encoded bytes.
fn face(bg: [u8; 3], share: f64) -> [Vec<u8>; 3] {
    [
        picture(213, 160, bg, SKIN, share),
        picture(1365, 1024, bg, SKIN, share),
        picture(2048, 1536, bg, SKIN, share),
    ]
}
fn landscape(bg: [u8; 3], fg: [u8; 3]) -> (Vec<u8>, Vec<u8>) {
    (
        picture(640, 400, bg, fg, 0.3),
        picture(1600, 1000, bg, fg, 0.3),
    )
}
fn crop() -> Value {
    json!({"header":{"x":500,"y":300,"zoom":100},"card":{"x":200,"y":500,"zoom":150}})
}

#[test]
fn a_second_own_device_shows_the_private_picture_and_background_replaced_on_another() {
    let s = system();
    let mut phone = s.user("marco", true);
    let mut bob = s.user("bob", true);
    connect(&mut phone, &mut bob);
    let me = id(&phone.account);

    // The phone sets a public and a private picture and a private background.
    let public = face(FIELD, 0.3);
    phone
        .set_profile_image_sizes("public", &public[0], &public[1], &public[2])
        .unwrap();
    let first = face(SKY, 0.2);
    phone
        .set_private_profile_image_checked(&first[0], &first[1], &first[2])
        .unwrap();
    let (c1, h1) = landscape(SKY, FIELD);
    phone
        .set_private_profile_background_checked(&c1, &h1, &crop(), None)
        .unwrap();

    // The iPad signs in and shows them (its status takes the keys from the record).
    let mut ipad = s.client();
    sign_in(&mut ipad, &email(&s, "marco"), PASSWORD).unwrap();
    let status = ipad.profile_image_status("me").unwrap();
    assert_eq!(
        (status["private"].clone(), status["pending"].clone()),
        (json!(true), json!(false))
    );
    assert_eq!(
        ipad.profile_image("me", "private", "small").unwrap(),
        first[0]
    );
    assert!(ipad.profile_background_status("me").unwrap()["private"].is_object());
    assert_eq!(
        ipad.profile_background("me", "private", "card").unwrap(),
        c1
    );
    // Both devices have started (each heals once), and Bob has the phone's card.
    ipad.sync_peer_cards().unwrap();
    phone.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert_eq!(
        bob.profile_image(&me, "private", "small").unwrap(),
        first[0]
    );

    // The phone replaces both; the server deletes the old encrypted blobs at once.
    let second = face([200, 60, 60], 0.25);
    phone
        .set_private_profile_image_checked(&second[0], &second[1], &second[2])
        .unwrap();
    let (c2, h2) = landscape(FIELD, SKY);
    phone
        .set_private_profile_background_checked(&c2, &h2, &crop(), None)
        .unwrap();
    phone.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert_eq!(
        bob.profile_image(&me, "private", "small").unwrap(),
        second[0]
    );

    // The iPad still holds the replaced keys (the replaced background's blobs are already gone;
    // the picture's expire a day later): before the fix it showed the public picture and
    // background once they failed. Now its next card goes out with the current keys (a private
    // name edit bumps the card version) ...
    assert!(
        ipad.profile_background("me", "private", "card").is_err(),
        "replaced blobs are gone"
    );
    ipad.set_private_name("Marco").unwrap();
    ipad.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    assert_eq!(
        bob.profile_image(&me, "private", "small").unwrap(),
        second[0],
        "a stale own device never sends the replaced keys"
    );
    assert_eq!(bob.profile_background(&me, "private", "card").unwrap(), c2);
    // ... and it shows the new private picture and background.
    let status = ipad.profile_image_status("me").unwrap();
    assert_eq!(
        (status["private"].clone(), status["pending"].clone()),
        (json!(true), json!(false))
    );
    assert_eq!(
        ipad.profile_image("me", "private", "small").unwrap(),
        second[0]
    );
    assert_eq!(
        ipad.profile_image("me", "private", "medium").unwrap(),
        second[1]
    );
    let bg = ipad.profile_background_status("me").unwrap();
    assert_eq!(bg["pending"], false);
    assert_eq!(
        ipad.profile_background("me", "private", "card").unwrap(),
        c2
    );
    assert_eq!(
        ipad.profile_background("me", "private", "header").unwrap(),
        h2
    );

    // A replacement found by the status alone (no card in between) works the same way.
    let third = face([60, 60, 200], 0.3);
    phone
        .set_private_profile_image_checked(&third[0], &third[1], &third[2])
        .unwrap();
    assert_eq!(ipad.profile_image_status("me").unwrap()["private"], true);
    assert_eq!(
        ipad.profile_image("me", "private", "small").unwrap(),
        third[0]
    );

    // A signed-up account can replace its current private picture.
    fail(
        phone.remove_profile_image("private"),
        "private_photo_required",
    );
    assert_eq!(
        ipad.profile_image("me", "private", "small").unwrap(),
        third[0]
    );
}

#[test]
fn a_private_picture_whose_keys_have_not_arrived_is_pending_not_public() {
    let s = system();
    let mut phone = s.user("marco", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    connect(&mut phone, &mut bob);
    let me = id(&phone.account);
    let public = face(FIELD, 0.3);
    phone
        .set_profile_image_sizes("public", &public[0], &public[1], &public[2])
        .unwrap();
    let first = face(SKY, 0.2);
    phone
        .set_private_profile_image_checked(&first[0], &first[1], &first[2])
        .unwrap();
    phone.sync_peer_cards().unwrap();
    bob.sync_peer_cards().unwrap();
    let mut ipad = s.client();
    sign_in(&mut ipad, &email(&s, "marco"), PASSWORD).unwrap();
    assert_eq!(ipad.profile_image_status("me").unwrap()["private"], true);

    // The server switches to a newer checked picture whose keys are in no record or card yet
    // (the uploading device saves the record right after the server).
    let newer = face([200, 60, 60], 0.25);
    let digests: Vec<String> = newer
        .iter()
        .map(|bytes| format!("{:x}", sha2::Sha256::digest(bytes)))
        .collect();
    let check = phone
        .post_json("/images/private-check", json!({"sha256s":digests}))
        .unwrap();
    s.sql(&format!(
        "UPDATE profile_images SET check_id='{}' WHERE account_id='{me}' AND kind='private'",
        field(&check, "check_id")
    ));
    // Own device: pending, not "no private picture" (which would show the public one).
    let status = ipad.profile_image_status("me").unwrap();
    assert_eq!(
        (status["private"].clone(), status["pending"].clone()),
        (json!(false), json!(true))
    );
    assert!(status["public"].is_object());
    // A connection holding the older card: pending too.
    let status = bob.profile_image_status(&me).unwrap();
    assert_eq!(
        (status["private"].clone(), status["pending"].clone()),
        (json!(false), json!(true))
    );
    // Someone not connected learns nothing of it and sees the public picture.
    let status = carol.profile_image_status(&me).unwrap();
    assert_eq!(
        (status["private"].clone(), status["pending"].clone()),
        (json!(false), json!(false))
    );
    let meta = carol
        .get(&format!("/people/{me}/profile-image/meta"))
        .unwrap();
    assert!(
        meta.get("private_check").is_none(),
        "check ids only for the owner and connections"
    );
}

#[test]
fn met_confirmation_exchanges_both_private_pictures_and_replacements() {
    let s = system();
    let mut owner = s.user("photoowner", false);
    let mut friend = s.user("photofriend", false);
    owner.publish_device().unwrap();
    friend.publish_device().unwrap();
    let owner_id = id(&owner.account);
    let friend_id = id(&friend.account);
    let yours = face(SKY, 0.2);
    let theirs = face(FIELD, 0.2);
    owner
        .set_private_profile_image_checked(&yours[0], &yours[1], &yours[2])
        .unwrap();
    friend
        .set_private_profile_image_checked(&theirs[0], &theirs[1], &theirs[2])
        .unwrap();

    let link = owner.profile_link(false).unwrap();
    let chat = field(
        &friend
            .profile_link_chat(&field(&link, "code"), Some(&owner_id), None, None)
            .unwrap(),
        "chat_id",
    );
    friend.send_chat(&chat, "Hi").unwrap();
    for (client, other) in [(&mut owner, &friend_id), (&mut friend, &owner_id)] {
        client.sync_peer_cards().unwrap();
        assert_eq!(client.group_info(&chat).unwrap()["met"], false);
        assert!(client.profile_image(other, "private", "small").is_err());
    }
    let asked = owner.profile_link_met(&friend_id).unwrap();
    let request = field(&asked, "id");
    assert_eq!(
        owner
            .post_json(
                &format!("/connections/requests/{request}/remind"),
                json!({})
            )
            .unwrap()["sent"],
        true
    );
    friend.accept_connection(&request).unwrap();
    owner.sync_peer_cards().unwrap();
    friend.sync_peer_cards().unwrap();
    owner.sync_peer_cards().unwrap();
    for (client, other, thumbnail) in [
        (&mut owner, &friend_id, &theirs[0]),
        (&mut friend, &owner_id, &yours[0]),
    ] {
        assert_eq!(client.group_info(&chat).unwrap()["met"], true);
        assert_eq!(
            &client.profile_image(other, "private", "small").unwrap(),
            thumbnail
        );
    }
    let newer = face([115, 77, 189], 0.3);
    friend
        .set_private_profile_image_checked(&newer[0], &newer[1], &newer[2])
        .unwrap();
    owner.sync_peer_cards().unwrap();
    assert_eq!(
        owner.profile_image(&friend_id, "private", "small").unwrap(),
        newer[0]
    );
}
