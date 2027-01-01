//! The private name and picture a message request carries (docs/specs/message-requests.md
//! "Private name and picture"): only the recipient opens them, they are a snapshot, the server
//! holds one fixed size of ciphertext, and a decline ends access.
//! Every image is generated here (solid colours as the mocks' markers).
mod common;
use common::*;
use serde_json::{json, Value};

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
    })
}
/// The mock's "face" marker on a plain background.
fn face(w: u32, h: u32) -> Vec<u8> {
    let img = image::RgbImage::from_fn(w, h, |x, y| {
        let inside = x > w / 4 && x < w * 3 / 4 && y > h / 4 && y < h * 3 / 4;
        image::Rgb(if inside {
            [224, 172, 105]
        } else {
            [90, 150, 210]
        })
    });
    let mut out = std::io::Cursor::new(Vec::new());
    img.write_to(&mut out, image::ImageFormat::Jpeg).unwrap();
    out.into_inner()
}
fn send(c: &mut Sdk, to: &str) -> String {
    let sent = c
        .send_message_request_introduced(to, "Hi from the market", &Value::Null, true)
        .unwrap();
    sent["id"].as_str().unwrap().to_owned()
}

#[test]
fn only_the_recipient_sees_the_private_name_and_picture_of_that_moment() {
    let s = system();
    let mut alice = s.user("ri_alice", true);
    let mut bare = s.user("ri_bare", true);
    let mut bob = s.user("ri_bob", false);
    let mut eve = s.user("ri_eve", false);
    let to = id(&bob.account);
    alice.set_private_name("Alice Example").unwrap();
    alice
        .set_private_profile_image_checked(&face(213, 160), &face(1365, 1024), &face(2048, 1536))
        .unwrap();
    let request = send(&mut alice, &to);
    let plain = send(&mut bare, &to);

    let list = bob.message_requests(false).unwrap();
    assert_eq!(list["incoming"][0]["intro"], true);
    let seen = bob.message_request_intro(&request).unwrap();
    assert_eq!(seen["name"], "Alice Example");
    let jpeg = socialhub_client_core::decoded(&seen["picture"]).unwrap();
    let shown = image::load_from_memory(&jpeg).unwrap();
    assert_eq!(shown.width().max(shown.height()), 640);
    // Someone with neither sends the same size, so the server can't tell.
    assert_eq!(
        bob.message_request_intro(&plain).unwrap(),
        json!({"name":null,"picture":null})
    );
    assert_eq!(
        s.count("SELECT count(DISTINCT length(intro::jsonb->>'ciphertext')) FROM message_requests"),
        1
    );
    let row = s.json(&format!(
        "SELECT row_to_json(r)::jsonb FROM message_requests r WHERE id='{request}'"
    ));
    assert!(!row.to_string().contains("Alice Example"));

    // Nobody else can fetch it, the sender included.
    fail(eve.message_request_intro(&request), "404");
    fail(alice.message_request_intro(&request), "404");

    // A snapshot: a later name does not reach it, and no profile key was handed over.
    alice.set_private_name("Another Name").unwrap();
    assert_eq!(
        bob.message_request_intro(&request).unwrap()["name"],
        "Alice Example"
    );
    assert_eq!(bob.peer_private_names(), json!({}));

    // Moved to another request it does not open.
    s.sql(&format!(
        "UPDATE message_requests SET intro=(SELECT intro FROM message_requests WHERE id='{request}') WHERE id='{plain}'"
    ));
    assert!(bob.message_request_intro(&plain).is_err());

    // Declined: gone for the recipient at once, deleted after 30 days.
    bob.decline_message_request(&request).unwrap();
    fail(bob.message_request_intro(&request), "404");
    s.maintain();
    let left =
        format!("SELECT count(*) FROM message_requests WHERE id='{request}' AND intro IS NOT NULL");
    assert_eq!(s.count(&left), 1);
    s.sql(&format!(
        "UPDATE message_requests SET decided_at=now()-interval '31 days' WHERE id='{request}'"
    ));
    s.maintain();
    assert_eq!(s.count(&left), 0);
}

#[test]
fn requests_without_it_still_work_and_odd_sizes_are_refused() {
    let s = system();
    let mut alice = s.user("rj_alice", true);
    let mut bob = s.user("rj_bob", false);
    let to = id(&bob.account);
    fail(
        alice.post_json(
            "/message-requests",
            json!({"id":"00000000-0000-4000-8000-000000000001","recipient_id":to,
                   "message":{"v":1,"enc":"A".repeat(43),"ciphertext":"A".repeat(64)},
                   "sender_copy":{"v":1,"enc":"A".repeat(43),"ciphertext":"A".repeat(64)},
                   "intro":{"v":1,"enc":"A".repeat(43),"ciphertext":"A".repeat(64)}}),
        ),
        "invalid_message_request",
    );
    let sent = alice.send_message_request(&to, "Hi").unwrap();
    let list = bob.message_requests(false).unwrap();
    assert_eq!(list["incoming"][0]["intro"], false);
    assert_eq!(bob.message_request_intro(&id(&sent)).unwrap(), Value::Null);
}
