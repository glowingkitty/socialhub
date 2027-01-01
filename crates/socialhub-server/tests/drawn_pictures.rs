//! Drawings instead of pictures in lockdown mode (docs/specs/drawn-pictures.md), against the real
//! server: connections see the drawing, and what the server stores has the same size with a face
//! photo and with a drawing in its place.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;

fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    core.call(op, &args, None)
        .unwrap_or_else(|e| panic!("{op}: {e:#}"))
}

fn device_id(core: &mut AppleCore) -> String {
    ok(core, "status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned()
}

fn guest(s: &System, name: &str) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    ok(&mut core, "guest_start", json!({"name":name}));
    ok(&mut core, "guest_connect", json!({}));
    core
}

fn account(s: &System, name: &str, username: &str) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    let address = email(s, username);
    let sent = ok(&mut core, "email_code", json!({"email":address}));
    let id = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&id);
    ok(
        &mut core,
        "signup",
        json!({"email":address,"username":username,"password":PASSWORD,"verification_id":id,"code":code}),
    );
    ok(&mut core, "profile_private_name_set", json!({"name":name}));
    core
}

fn qr_connect(scanner: &mut AppleCore, owner: &mut AppleCore) -> Value {
    let code = ok(owner, "connection_code", json!({}));
    let token = code["token"].as_str().unwrap().to_owned();
    let preview = ok(
        scanner,
        "connection_preview",
        json!({"token":token,"key":code["profile_key"]}),
    );
    let redeemed = ok(
        scanner,
        "connection_redeem",
        json!({"ticket":preview["ticket"],"token":token,"peer":preview["peer"]}),
    );
    assert_eq!(redeemed["state"], "accepted", "{redeemed}");
    preview
}

fn system() -> System {
    System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn jpeg(w: u32, h: u32, bg: [u8; 3], fg: [u8; 3]) -> Vec<u8> {
    let img = image::RgbImage::from_fn(w, h, |x, y| {
        image::Rgb(
            if x > w / 4 && x < 3 * w / 4 && y > h / 4 && y < 3 * h / 4 {
                fg
            } else {
                bg
            },
        )
    });
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(img)
        .write_to(&mut out, image::ImageFormat::Jpeg)
        .unwrap();
    out.into_inner()
}

const SKIN: [u8; 3] = [224, 172, 105]; // the mock's "face" marker

fn face_photo(core: &mut AppleCore) {
    let bg = [90, 150, 210];
    let (small, medium) = (jpeg(213, 160, bg, SKIN), jpeg(1365, 1024, bg, SKIN));
    core.call(
        "private_profile_image_set_checked",
        &json!({"small":socialhub_client_core::encoded(&small),"medium":socialhub_client_core::encoded(&medium)}),
        Some(&jpeg(2048, 1536, bg, SKIN)),
    )
    .unwrap_or_else(|e| panic!("private_profile_image_set_checked: {e:#}"));
}

/// Stored sizes of the owner's cards and private profile, as the server sees them.
fn stored(s: &System, owner: &str) -> (i64, i64) {
    (
        s.count(&format!(
            "SELECT max(length(packet::text))::bigint FROM peer_cards WHERE owner_id='{owner}'"
        )),
        s.count(&format!(
            "SELECT length(packet::text)::bigint FROM private_profiles WHERE owner_id='{owner}'"
        )),
    )
}

fn owl() -> Value {
    json!({"thing":"owl","background":"night"})
}
fn person() -> Value {
    json!({"person":{"style":"curls","hair":"red","skin":"1","background":"teal","wear":"hood",
        "cloth":"#fff6ee","wrap":"#d9785a","frame":"#241a15","extras":["freckles","glasses"]}})
}

/// What `viewer` shows for `owner` after its normal sync.
fn shown(viewer: &mut AppleCore, owner: &str) -> (Value, Value) {
    let synced = ok(viewer, "peer_cards_sync", json!({}));
    let status = ok(viewer, "profile_image_status", json!({"person":owner}));
    assert_eq!(synced["drawings"][owner], status["drawing"]);
    (status["drawing"].clone(), status["private"].clone())
}

#[test]
fn a_drawing_takes_the_photos_place_and_the_server_sees_no_difference() {
    let s = system();
    let mut lena = account(&s, "Lena", "lena_draws");
    let mut tom = account(&s, "Tom", "tom_draws");
    let id = device_id(&mut lena);
    face_photo(&mut lena);
    qr_connect(&mut tom, &mut lena);
    ok(&mut lena, "peer_cards_sync", json!({}));
    assert_eq!(shown(&mut tom, &id), (Value::Null, json!(true)));
    // Only in lockdown mode.
    let refused = lena
        .call("drawn_picture_set", &json!({"choice":owl()}), None)
        .unwrap_err();
    assert!(refused.to_string().contains("drawn_picture_needs_lockdown"));
    ok(&mut lena, "connection_code", json!({}));
    let with_photo = stored(&s, &id);

    ok(
        &mut lena,
        "lockdown_set",
        json!({"on":true,"places":"keep"}),
    );
    for choice in [owl(), person()] {
        ok(&mut lena, "drawn_picture_set", json!({"choice":choice}));
        ok(&mut lena, "connection_code", json!({}));
        assert_eq!(shown(&mut tom, &id), (choice.clone(), json!(false)));
        let status = ok(&mut tom, "profile_image_status", json!({"person":id}));
        assert_eq!(status["pending"], false, "no endless loading: {status}");
        let now = stored(&s, &id);
        assert_eq!(now.0, with_photo.0, "the card keeps its size");
        // The record is padded to whole blocks; rounding may move it by one.
        assert!(
            (now.1 - with_photo.1).abs() <= 1400,
            "{now:?} {with_photo:?}"
        );
    }
    let own = ok(&mut lena, "profile_image_status", json!({"person":"me"}));
    assert_eq!(
        (&own["drawing"], &own["face_kept"]),
        (&person(), &json!(true))
    );

    // Whoever scans the code sees the drawing and no photo, also a guest.
    let mut guest = guest(&s, "Sam");
    let preview = qr_connect(&mut guest, &mut lena);
    assert_eq!(preview["drawing"], person());
    assert!(preview["shared"]["photo"].is_null());

    // Leaving lockdown mode ends the drawing and brings the photo back.
    ok(
        &mut lena,
        "lockdown_set",
        json!({"on":false,"places":"keep"}),
    );
    ok(&mut lena, "peer_cards_sync", json!({}));
    assert_eq!(shown(&mut tom, &id), (Value::Null, json!(true)));
    let preview_code = ok(&mut lena, "connection_code", json!({}));
    let preview = ok(
        &mut tom,
        "connection_preview",
        json!({"token":preview_code["token"],"key":preview_code["profile_key"]}),
    );
    assert!(preview["drawing"].is_null());
    assert!(preview["shared"]["photo"].is_object());
}

#[test]
fn without_a_photo_choosing_a_drawing_changes_no_size() {
    let s = system();
    let mut lena = account(&s, "Lena", "lena_plain");
    let mut tom = account(&s, "Tom", "tom_plain");
    let id = device_id(&mut lena);
    qr_connect(&mut tom, &mut lena);
    ok(&mut lena, "peer_cards_sync", json!({}));
    ok(&mut lena, "connection_code", json!({}));
    let before = stored(&s, &id);
    ok(
        &mut lena,
        "lockdown_set",
        json!({"on":true,"places":"keep"}),
    );
    ok(&mut lena, "drawn_picture_set", json!({"choice":person()}));
    assert_eq!(shown(&mut tom, &id), (person(), json!(false)));
    // Every record after the first names the one before it: its 13-digit time instead of 0.
    assert_eq!(stored(&s, &id), (before.0, before.1 + 12));
    // A new photo of the face takes the drawing's place.
    face_photo(&mut lena);
    assert_eq!(shown(&mut tom, &id), (Value::Null, json!(true)));
}

#[test]
fn a_guest_keeps_the_choice_when_it_becomes_visible_to_someone() {
    let s = system();
    let mut lena = guest(&s, "Lena");
    let mut tom = account(&s, "Tom", "tom_guest");
    let id = device_id(&mut lena);
    ok(
        &mut lena,
        "lockdown_set",
        json!({"on":true,"places":"keep"}),
    );
    ok(&mut lena, "drawn_picture_set", json!({"choice":owl()}));
    let preview = qr_connect(&mut tom, &mut lena);
    assert_eq!(preview["drawing"], owl());
    ok(&mut lena, "peer_cards_sync", json!({}));
    assert_eq!(shown(&mut tom, &id).0, owl());
}

#[test]
fn a_drawing_is_gone_once_the_connection_ended() {
    let s = system();
    for theirs in [false, true] {
        let mut lena = account(&s, "Lena", &format!("lena_ends_{theirs}"));
        let mut tom = account(&s, "Tom", &format!("tom_ends_{theirs}"));
        let (lena_id, tom_id) = (device_id(&mut lena), device_id(&mut tom));
        qr_connect(&mut tom, &mut lena);
        ok(
            &mut lena,
            "lockdown_set",
            json!({"on":true,"places":"keep"}),
        );
        ok(&mut lena, "drawn_picture_set", json!({"choice":person()}));
        assert_eq!(shown(&mut tom, &lena_id).0, person());
        if theirs {
            ok(&mut lena, "disconnect", json!({"id":tom_id}));
        } else {
            ok(&mut tom, "disconnect", json!({"id":lena_id}));
        }
        assert_eq!(shown(&mut tom, &lena_id), (Value::Null, json!(false)));
        // And it stays away.
        assert_eq!(shown(&mut tom, &lena_id), (Value::Null, json!(false)));
    }
}
