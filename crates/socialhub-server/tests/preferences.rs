//! Private account settings (owner decision, 29 Nov 2026): one end-to-end encrypted record
//! (`preferences`) synced to every device of the account, e.g. hiding posts with AI media.
mod common;
use common::*;
use serde_json::json;

#[test]
fn a_private_setting_syncs_to_the_accounts_other_device_and_the_server_cannot_read_it() {
    let s = System::new();
    let mut phone = s.user("ada", true);
    assert_eq!(phone.preferences().unwrap(), json!({}));
    phone.set_preference("hide_ai_media", json!(true)).unwrap();
    // Encrypted: the server stores only an envelope.
    let stored =
        s.json("SELECT to_json(envelope::text) FROM encrypted_records WHERE purpose='preferences'");
    assert!(!stored.to_string().contains("hide_ai_media"));
    // The account's other device reads it.
    let mut laptop = s.client();
    sign_in(&mut laptop, &email(&s, "ada"), PASSWORD).unwrap();
    assert_eq!(
        laptop.preferences().unwrap(),
        json!({"hide_ai_media": true})
    );
    laptop
        .set_preference("hide_ai_media", json!(false))
        .unwrap();
    assert_eq!(
        phone.preferences().unwrap(),
        json!({"hide_ai_media": false})
    );
    // Blocked people: a short list of person ids, synced like the other settings.
    phone
        .set_preference("blocked_people", json!(["acct:one", "acct:two"]))
        .unwrap();
    assert_eq!(
        laptop.preferences().unwrap()["blocked_people"],
        json!(["acct:one", "acct:two"])
    );
    fail(
        phone.set_preference("blocked_people", json!([1, 2])),
        "invalid_preference",
    );
    fail(
        phone.set_preference("blocked_people", json!(["x".repeat(81)])),
        "invalid_preference",
    );
    phone
        .set_preference("post_composer_audience", json!("close"))
        .unwrap();
    assert_eq!(
        laptop.preferences().unwrap()["post_composer_audience"],
        json!("close")
    );
    fail(
        phone.set_preference("post_composer_audience", json!("all")),
        "invalid_preference",
    );
    phone
        .set_preference("public_post_audio", json!("transcript"))
        .unwrap();
    assert_eq!(
        laptop.preferences().unwrap()["public_post_audio"],
        json!("transcript")
    );
    phone
        .set_preference("public_post_audio", json!(null))
        .unwrap();
    fail(
        phone.set_preference("public_post_audio", json!("always")),
        "invalid_preference",
    );
    // Only known settings, small values; guests have none.
    fail(
        phone.set_preference("anything", json!(true)),
        "unknown_preference",
    );
    fail(
        phone.set_preference("hide_ai_media", json!("x".repeat(100))),
        "invalid_preference",
    );
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("web").unwrap();
    fail(guest.preferences(), "account_required");
}
