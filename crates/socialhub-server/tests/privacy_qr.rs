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

/// Marco's decision B (23 Dec), with every stage-a QR switch on.
fn once_system() -> System {
    System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.privacy_qr_strict = true;
        settings.privacy_qr_once = true;
        settings.privacy_delete_ended = true;
    })
}

/// The one-time copies Dragonfly holds for this QR key (other tests share the instance).
fn copies(s: &System, key_id: &str) -> Vec<(String, String)> {
    let mut c = s.state.cache.get_connection().unwrap();
    let keys: Vec<String> = redis::cmd("KEYS")
        .arg(format!("qr-once:{key_id}:*"))
        .query(&mut c)
        .unwrap();
    keys.into_iter()
        .map(|k| {
            let v: String = redis::cmd("GET").arg(&k).query(&mut c).unwrap();
            (k, v)
        })
        .collect()
}

fn owner_with_codes(s: &System, name: &str) -> (Sdk, String, serde_json::Value) {
    let mut owner = s.user(name, false);
    owner
        .set_private_profile(&json!({"name":"Ari Secretname","phone":"+49 30 5550123"}))
        .unwrap();
    owner.qr_key_ensure().unwrap();
    let codes = owner.qr_code_local(3).unwrap();
    let key_id = owner.state["qr_key"]["key_id"].as_str().unwrap().to_owned();
    (owner, key_id, codes)
}

/// PA-29: a fresh random key per code, not the profile key, not in the token, never on the
/// server: the server holds only sealed copies.
#[test]
fn once_keys_are_fresh_and_stay_in_the_qr() {
    let s = once_system();
    let (mut ari, key_id, codes) = owner_with_codes(&s, "ari_once_keys");
    let upcoming = codes["upcoming"].as_array().unwrap().clone();
    let profile_key = ari.private_profile_qr_key().unwrap();
    let onces: Vec<String> = upcoming.iter().map(|c| field(c, "once")).collect();
    let mut unique = onces.clone();
    unique.sort();
    unique.dedup();
    assert_eq!(unique.len(), onces.len(), "a one-time key was reused");
    for (code, once) in upcoming.iter().zip(&onces) {
        assert_eq!(once.len(), 43);
        assert_ne!(once, &profile_key);
        assert!(!field(code, "token").contains(once.as_str()));
    }
    // Codes made again get new keys.
    let again = ari.qr_code_local(3).unwrap();
    assert!(again["upcoming"]
        .as_array()
        .unwrap()
        .iter()
        .all(|c| !onces.contains(&field(c, "once"))));

    ari.qr_copies_publish(&json!(upcoming)).unwrap();
    let stored = copies(&s, &key_id);
    assert_eq!(stored.len(), 3, "{stored:?}");
    for (_, value) in &stored {
        assert!(!value.contains(&profile_key));
        assert!(onces.iter().all(|o| !value.contains(o.as_str())));
    }
    // Nothing of it in Postgres either.
    let dump = s.json(
        "SELECT COALESCE(to_json(array_agg(row_to_json(r))), '[]'::json) FROM qr_redemptions r",
    );
    assert!(onces.iter().all(|o| !dump.to_string().contains(o.as_str())));
}

/// PA-28 and PA-29: the first preview uses the code up; only its redemption gets the copy
/// (and About me at once); a second scan, at the same time or later, gets nothing; the copy
/// is gone from the server afterwards.
#[test]
fn one_time_code_works_once() {
    let s = once_system();
    let (mut ari, key_id, codes) = owner_with_codes(&s, "ari_once");
    let ari_id = id(&ari.account);
    let code = codes["upcoming"][0].clone();
    let (token, once) = (field(&code, "token"), field(&code, "once"));
    ari.qr_copies_publish(&json!([code])).unwrap();
    assert_eq!(copies(&s, &key_id).len(), 1);

    let mut bo = s.user("bo_once", false);
    let mut eve = s.user("eve_once", false);
    let preview = bo.preview_connection_code(&token, None).unwrap();
    // A second scan of the same code, right after the first preview: nothing about Ari.
    let second = eve.preview_connection_code(&token, None);
    let error = format!("{:#}", second.unwrap_err());
    assert!(error.contains("connection_code_used"), "{error}");
    assert!(
        !error.contains(&ari_id) && !error.contains("ari_once"),
        "{error}"
    );

    let redeemed = bo
        .redeem_connection_code_once(
            preview["ticket"].as_str().unwrap(),
            &token,
            &preview["peer"],
            Some(&once),
        )
        .unwrap();
    assert_eq!(redeemed["state"], "accepted", "{redeemed}");
    assert!(
        redeemed.get("once_copy").is_none(),
        "the copy stays inside the core"
    );
    // About me opens at once, without any peer card sync.
    let profile = bo.private_profile_refresh(&ari_id).unwrap();
    assert_eq!(profile["shared"]["name"], "Ari Secretname");
    // The copy is gone: an old photo plus a copy of the server's data opens nothing.
    assert!(copies(&s, &key_id).is_empty());
    // A replay later gets nothing either.
    let replay = format!(
        "{:#}",
        eve.preview_connection_code(&token, None).unwrap_err()
    );
    assert!(replay.contains("connection_code_used"), "{replay}");
}

/// PA-32: without a copy (the owner's device was offline when the code was made) the scan
/// works on the strict path: About me opens with the owner's first card.
#[test]
fn offline_code_falls_back_to_strict() {
    let s = once_system();
    let (mut ari, _, codes) = owner_with_codes(&s, "ari_offline");
    let ari_id = id(&ari.account);
    let code = codes["upcoming"][0].clone();
    let (token, once) = (field(&code, "token"), field(&code, "once"));
    let mut bo = s.user("bo_offline", false);
    let preview = bo.preview_connection_code(&token, None).unwrap();
    bo.redeem_connection_code_once(
        preview["ticket"].as_str().unwrap(),
        &token,
        &preview["peer"],
        Some(&once),
    )
    .unwrap();
    fail(bo.private_profile_refresh(&ari_id), "no_profile_key");
    ari.publish_cards_to_new_connections().unwrap();
    bo.receive_peer_cards().unwrap();
    let profile = bo.private_profile_refresh(&ari_id).unwrap();
    assert_eq!(profile["shared"]["name"], "Ari Secretname");
}

/// PA-31: lockdown mode keeps the strict variant: no one-time copy leaves the device, and a scan
/// opens About me only with the owner's first card.
#[test]
fn lockdown_publishes_no_once_copy() {
    let s = once_system();
    let (mut ari, key_id, codes) = owner_with_codes(&s, "ari_lockdown");
    ari.set_preference("lockdown", json!({"on":true,"places":[]}))
        .unwrap();
    let published = ari.qr_copies_publish(&codes["upcoming"]).unwrap();
    assert_eq!(published["stored"], 0, "{published}");
    assert_eq!(published["reason"], "lockdown", "{published}");
    assert!(copies(&s, &key_id).is_empty());
}
