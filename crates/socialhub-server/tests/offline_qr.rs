//! The offline in-person QR (docs/specs/offline-qr.md): codes made on the device from a
//! registered signing key, checked at redemption: signature, the slot window and clock skew,
//! replays, revocation and the old server-issued codes during the transition.
mod common;
use common::*;
use serde_json::json;
use socialhub_crypto::qr;
use std::time::Instant;

fn guest(s: &System) -> Sdk {
    let mut c = s.client();
    c.prepare_anonymous(PASSWORD).unwrap();
    c.register_anonymous("cli").unwrap();
    c
}

fn system() -> System {
    System::configured(|settings| settings.anonymous_pow_bits = 0)
}

fn now_ms() -> i64 {
    chrono::Utc::now().timestamp_millis()
}

fn token_at(c: &Sdk, local_ms: i64) -> String {
    field(&c.qr_code_at(local_ms).unwrap(), "token")
}

#[test]
fn a_registered_device_makes_codes_offline_in_well_under_100_ms() {
    let s = system();
    let mut ari = s.user("ari_offline", false);
    assert!(!ari.qr_key_ready());
    let registered = ari.qr_key_ensure().unwrap();
    assert_eq!(registered["registered"], true);
    assert_eq!(ari.qr_key_ensure().unwrap()["registered"], false);
    let stored = s.json("SELECT to_jsonb(k) FROM qr_signing_keys k");
    // The server keeps an opaque key id, never the account id as the key's name.
    assert_ne!(stored["key_id"], ari.account["id"]);
    assert!(qr::parse(&field(&ari.qr_code_offline().unwrap(), "token")).is_ok());

    // Offline: `qr_code_offline` takes `&self`, so it can't reach the transport at all; the
    // server being gone changes nothing.
    let offline = ari.qr_code_offline().unwrap();
    let started = Instant::now();
    for _ in 0..100 {
        ari.qr_code_offline().unwrap();
    }
    let each = started.elapsed() / 100;
    eprintln!("time to QR (core, per code): {each:?}");
    assert!(each.as_millis() < 100, "{each:?}");
    let refresh = offline["refresh_in_ms"].as_i64().unwrap();
    assert!((0..=25_000).contains(&refresh), "{offline}");
    // The code names nobody: neither the account id nor the username.
    let token = field(&offline, "token");
    assert!(!token.contains(&id(&ari.account)) && !token.contains("ari_offline"));

    // A scanner gets the request as with the old codes.
    let mut bo = s.user("bo_offline", false);
    let request = bo.scan_connection_code(&token).unwrap();
    assert_eq!(request["state"], "pending");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM connection_requests WHERE id='{}' AND recipient_id='{}' AND via='qr'",
            id(&request),
            id(&ari.account)
        )),
        1
    );
}

#[test]
fn signatures_slots_and_clock_skew_are_checked_at_redemption() {
    let s = system();
    let mut ari = s.user("ari_slots", false);
    ari.qr_key_ensure().unwrap();
    let mut bo = s.user("bo_slots", false);
    let slot = qr::SLOT_SECONDS * 1000;
    let inspect = |bo: &mut Sdk, token: &str| {
        bo.post_json("/connections/code/inspect", json!({"token":token}))
    };
    // The current slot and one either side (small clock differences) are accepted.
    for shift in [-1, 0, 1] {
        inspect(&mut bo, &token_at(&ari, now_ms() + shift * slot)).unwrap();
    }
    // Further off: refused with the skew, so the scanner can say what's wrong.
    for shift in [-3_i64, 4, 100] {
        let error = inspect(&mut bo, &token_at(&ari, now_ms() + shift * slot)).unwrap_err();
        assert_eq!(error.to_string(), "409: qr_clock_skew", "{shift}");
    }
    // Far off (a screenshot from yesterday): expired.
    fail(
        inspect(&mut bo, &token_at(&ari, now_ms() - 86_400_000)),
        "410: connection_code_expired",
    );
    // Any change to the signed parts, and codes of unknown keys, reveal nothing.
    let good = token_at(&ari, now_ms());
    let (head, blob) = good.rsplit_once('.').unwrap();
    for at in [0, 20, 40, 100] {
        let mut bytes = blob.as_bytes().to_vec();
        bytes[at] = if bytes[at] == b'A' { b'B' } else { b'A' };
        let changed = format!("{head}.{}", String::from_utf8(bytes).unwrap());
        fail(inspect(&mut bo, &changed), "404: unavailable");
    }
    let (private, _, _) = qr::new_key();
    let unknown = qr::payload(
        &private,
        "no-such-key",
        &"0".repeat(64),
        qr::slot_at(now_ms() / 1000),
        None,
    );
    fail(inspect(&mut bo, &unknown), "404: unavailable");
    // The issuer's own code.
    fail(inspect(&mut ari, &good), "404: unavailable");

    // The showing device corrects its clock with the offset measured at registration.
    ari.state["qr_clock_offset_ms"] = json!(-10 * slot);
    let corrected = token_at(&ari, now_ms() + 10 * slot);
    inspect(&mut bo, &corrected).unwrap();
}

#[test]
fn a_code_is_used_up_like_before_and_replays_fail() {
    let s = system();
    let mut guest_issuer = guest(&s);
    guest_issuer.qr_key_ensure().unwrap();
    let mut ari = s.user("ari_replay", false);
    ari.qr_key_ensure().unwrap();
    let mut scanners: Vec<Sdk> = (0..12)
        .map(|i| s.user(&format!("scan_{i}"), false))
        .collect();

    // A guest's code connects once; the same scanner may repeat its scan.
    let token = field(&guest_issuer.qr_code_offline().unwrap(), "token");
    let first = scanners[0].scan_connection_code(&token).unwrap();
    assert_eq!(scanners[0].scan_connection_code(&token).unwrap(), first);
    fail(
        scanners[1].scan_connection_code(&token),
        "connection_code_used",
    );
    // The next code (a new nonce) works again.
    let next = field(&guest_issuer.qr_code_offline().unwrap(), "token");
    scanners[1].scan_connection_code(&next).unwrap();

    // An account's code: ten scanners (a group around the screen), then used up.
    let token = field(&ari.qr_code_offline().unwrap(), "token");
    for scanner in scanners.iter_mut().skip(2) {
        scanner.scan_connection_code(&token).unwrap();
    }
    let mut late = s.user("scan_late", false);
    fail(late.scan_connection_code(&token), "connection_code_used");
    assert_eq!(s.count("SELECT count(*) FROM qr_redemptions"), 3);

    // Once the window has passed the code is refused (a screenshot shown later does nothing).
    s.state
        .clock_offset
        .store(10 * qr::SLOT_SECONDS, std::sync::atomic::Ordering::Relaxed);
    fail(
        late.post_json("/connections/code/inspect", json!({"token":token})),
        "409: qr_clock_skew",
    );
}

#[test]
fn signing_out_or_rotating_revokes_the_key() {
    let s = system();
    let mut ari = s.user("ari_revoke", false);
    ari.qr_key_ensure().unwrap();
    let mut bo = s.user("bo_revoke", false);
    let before = token_at(&ari, now_ms());
    bo.post_json("/connections/code/inspect", json!({"token":before}))
        .unwrap();

    // Rotation: a new key once due; the old one is revoked.
    ari.state["qr_key"]["rotate_after"] = json!(0);
    let old = ari.state["qr_key"]["key_id"].clone();
    assert_eq!(ari.qr_key_ensure().unwrap()["registered"], true);
    assert_ne!(ari.state["qr_key"]["key_id"], old);
    fail(
        bo.post_json("/connections/code/inspect", json!({"token":before})),
        "404: unavailable",
    );
    let rotated = token_at(&ari, now_ms());
    bo.post_json("/connections/code/inspect", json!({"token":rotated}))
        .unwrap();

    // A preview made before the sign-out can't be redeemed after it.
    let preview = bo.preview_connection_code(&rotated, None).unwrap();
    // Signing out revokes the device's key on the server, even if the device keeps it.
    ari.post_json("/auth/logout", json!({})).unwrap();
    assert_eq!(
        s.count("SELECT count(*) FROM qr_signing_keys WHERE revoked_at IS NULL"),
        0
    );
    let still = token_at(&ari, now_ms());
    fail(
        bo.post_json("/connections/code/inspect", json!({"token":still})),
        "404: unavailable",
    );
    let peer = preview["peer"].clone();
    fail(
        bo.redeem_connection_code(&field(&preview, "ticket"), &rotated, &peer),
        "410: connection_code_expired",
    );
}

#[test]
fn removing_another_device_revokes_its_key_and_keys_per_device_are_capped() {
    let s = system();
    let mut ari = s.user("ari_devices", false);
    let address = email(&s, "ari_devices");
    let mut laptop = s.client();
    sign_in(&mut laptop, &address, PASSWORD).unwrap();
    laptop.qr_key_ensure().unwrap();
    let laptop_device: String = s
        .json("SELECT to_jsonb(device_id) FROM qr_signing_keys")
        .as_str()
        .unwrap()
        .to_owned();
    let mut bo = s.user("bo_devices", false);
    let token = token_at(&laptop, now_ms());
    bo.post_json("/connections/code/inspect", json!({"token":token}))
        .unwrap();
    ari.post_json(&format!("/me/devices/{laptop_device}/sign-out"), json!({}))
        .unwrap();
    fail(
        bo.post_json("/connections/code/inspect", json!({"token":token})),
        "404: unavailable",
    );

    // At most three active keys per device: a fourth revokes the oldest.
    for _ in 0..4 {
        ari.state["qr_key"] = json!(null);
        ari.qr_key_ensure().unwrap();
    }
    assert_eq!(
        s.count("SELECT count(*) FROM qr_signing_keys WHERE revoked_at IS NULL"),
        3
    );
}

#[test]
fn old_server_issued_codes_still_connect_for_one_release() {
    let s = system();
    let mut ari = s.user("ari_v1", false);
    let mut bo = s.user("bo_v1", false);
    let code = ari.connection_code_v1().unwrap();
    let token = field(&code, "token");
    assert!(token.starts_with("v1."));
    let request = bo.scan_connection_code(&token).unwrap();
    assert_eq!(request["state"], "pending");
    // And a v2 preview/redeem connects at once, as the app's scan flow does.
    let mut cy = s.user("cy_v2", false);
    let token = field(&ari.connection_code().unwrap(), "token");
    assert!(qr::is_v2(&token));
    let preview = cy.preview_connection_code(&token, None).unwrap();
    let redeemed = cy
        .redeem_connection_code(&field(&preview, "ticket"), &token, &preview["peer"])
        .unwrap();
    assert_eq!(redeemed["state"], "accepted");
}

#[test]
fn a_scanner_refuses_a_server_that_swaps_the_identity() {
    // The code commits to the showing device's identity; a server answering with another
    // person's keys is caught by the scanner.
    let s = system();
    let mut ari = s.user("ari_commit", false);
    let cy = s.user("cy_commit", false);
    ari.qr_key_ensure().unwrap();
    let token = token_at(&ari, now_ms());
    assert!(socialhub_client_core::qr_codes::code_names(&token, &ari.account).unwrap());
    assert!(!socialhub_client_core::qr_codes::code_names(&token, &cy.account).unwrap());
}

#[test]
fn a_key_made_offline_shows_codes_at_once_and_they_count_once_registered() {
    let s = system();
    let mut ari = s.user("ari_prepared", false);
    // At sign-up or launch, with no network: the key and its id are made on the device.
    assert!(ari.qr_key_prepare().unwrap());
    assert!(!ari.qr_key_prepare().unwrap(), "made once");
    assert_eq!(
        s.count("SELECT count(*) FROM qr_signing_keys"),
        0,
        "nothing sent yet"
    );
    let early = field(&ari.qr_code_offline().unwrap(), "token");
    let key_id = field(&ari.state["qr_key"], "key_id");
    assert_eq!(uuid::Uuid::parse_str(&key_id).unwrap().get_version_num(), 4);

    // Made from the material alone (what the app keeps in memory, outside the core's queue):
    // the same key and slot as the core's own code.
    let material = ari.qr_material(serde_json::Value::Null).unwrap();
    let codes =
        socialhub_client_core::qr_codes::codes_from_material(&material, now_ms(), 8).unwrap();
    assert_eq!(codes["upcoming"].as_array().unwrap().len(), 8);
    let made = qr::parse(&field(&codes, "token")).unwrap();
    assert_eq!(made.slot, qr::parse(&early).unwrap().slot);
    let started = Instant::now();
    for _ in 0..100 {
        socialhub_client_core::qr_codes::codes_from_material(&material, now_ms(), 8).unwrap();
    }
    eprintln!(
        "time to QR (8 codes from material): {:?}",
        started.elapsed() / 100
    );

    // A scan before registration finds no key.
    let mut bo = s.user("bo_prepared", false);
    let error = bo.scan_connection_code(&early).unwrap_err();
    assert!(format!("{error:#}").contains("unavailable"), "{error:#}");

    // Registered lazily under the id it already had: the earlier code now connects.
    assert_eq!(ari.qr_key_ensure().unwrap()["registered"], true);
    assert_eq!(field(&ari.state["qr_key"], "key_id"), key_id);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM qr_signing_keys WHERE key_id='{key_id}'"
        )),
        1
    );
    assert_eq!(bo.scan_connection_code(&early).unwrap()["state"], "pending");
    assert_eq!(
        ari.qr_key_ensure().unwrap()["registered"],
        false,
        "registered once"
    );

    // A lost answer: sending the same key again is a success, not a second key.
    let private: [u8; 32] = socialhub_client_core::decoded(&ari.state["qr_key"]["private_key"])
        .unwrap()
        .try_into()
        .unwrap();
    let again = json!({
        "public_key": socialhub_client_core::encoded(qr::public_key(&private)),
        "tag_secret": socialhub_client_core::encoded(qr::tag_secret(&private).as_ref()),
        "key_id": key_id,
    });
    assert_eq!(
        field(
            &ari.post_json("/connections/qr-keys", again.clone())
                .unwrap(),
            "key_id"
        ),
        key_id
    );
    // Another account can't take the id, and an id must be a v4 UUID.
    let taken = bo
        .post_json("/connections/qr-keys", again.clone())
        .unwrap_err();
    assert!(
        format!("{taken:#}").contains("qr_key_conflict"),
        "{taken:#}"
    );
    let mut odd = again;
    odd["key_id"] = json!("ari");
    let refused = bo.post_json("/connections/qr-keys", odd).unwrap_err();
    assert!(
        format!("{refused:#}").contains("invalid_request"),
        "{refused:#}"
    );
}
