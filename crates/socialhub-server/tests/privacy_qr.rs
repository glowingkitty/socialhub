//! PA-4 (docs/specs/privacy-architecture.md): a QR code, or a photo of one, never opens the
//! private profile. With `privacy_qr_strict` the profile opens only for an active connection,
//! with the key from the owner's end-to-end encrypted peer card.
mod common;
use common::*;
use serde_json::json;

#[test]
fn code_opens_no_private_profile() {
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.privacy_qr_strict = true;
        settings.privacy_delete_ended = true;
    });
    let mut ari = s.user("ari_strict", false);
    let mut bo = s.user("bo_strict", false);
    let mut photographer = s.user("eve_strict", false);
    let ari_id = id(&ari.account);
    ari.set_private_profile(&json!({"name":"Ari Secretname","phone":"+49 30 5550123"}))
        .unwrap();

    // The code names no key, and holding it (a photo) opens nothing.
    let code = ari.connection_code_with_profile().unwrap();
    assert!(code["profile_key"].is_null(), "{code}");
    let token = field(&code, "token");
    assert!(!token.contains(&ari.private_profile_qr_key().unwrap()));
    fail(
        photographer.query("/profile/private", "code", &token),
        "403: private_profile_after_confirm",
    );

    // Scanning creates a request; while it is pending neither side reads the other's profile.
    let request = id(&bo.scan_connection_code(&token).unwrap());
    fail(
        bo.get(&format!("/profile/private/{ari_id}")),
        "403: private_profile_not_allowed",
    );

    // Once Ari confirmed, Bo gets the key in Ari's peer card and opens the profile.
    ari.accept_connection(&request).unwrap();
    bo.sync_peer_cards().unwrap();
    let profile = bo.private_profile_refresh(&ari_id).unwrap();
    assert_eq!(profile["shared"]["name"], "Ari Secretname");

    // PA-2 and PA-3: ending the connection deletes it on the server and rotates the key, so Bo
    // can't read the profile any more.
    let before = ari.private_profile_qr_key().unwrap();
    ari.disconnect(&id(&bo.account)).unwrap();
    assert_ne!(ari.private_profile_qr_key().unwrap(), before);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM connections WHERE owner_id='{ari_id}' OR peer_id='{ari_id}'"
        )),
        0
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM connection_requests WHERE sender_id='{ari_id}' OR recipient_id='{ari_id}'"
        )),
        0
    );
    fail(
        bo.get(&format!("/profile/private/{ari_id}")),
        "403: private_profile_not_allowed",
    );
    // Bo's devices notice the deleted row (active_digest) without the server keeping a trace.
    assert!(bo.connections_synced().unwrap().is_empty());
}
