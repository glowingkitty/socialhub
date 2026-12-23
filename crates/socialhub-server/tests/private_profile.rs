//! End-to-end encrypted private profiles (docs/specs/private-profile.md): the server stores
//! ciphertext only, readers need a valid connection code (or a relationship) and the QR key,
//! versions only grow and the packet size is capped.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{
    encoded,
    private_profile::{qr_key, random_key, seal},
};
use socialhub_server::limits::Window;

fn guest(s: &System) -> Sdk {
    let mut c = s.client();
    c.prepare_anonymous(PASSWORD).unwrap();
    c.register_anonymous("cli").unwrap();
    c
}

fn shared(name: &str) -> Value {
    json!({
        "name":name,
        "accounts":[{"platform":"signal","kind":"username","raw":"ari.signal.handle","handle":"ari.signal.handle","label":"Signal"},
                    {"platform":"telegram","kind":"username","raw":"@aritelegramhandle","handle":"aritelegramhandle","href":"https://t.me/aritelegramhandle"}],
        "phone":"+49 30 5550123",
        "email":"ari-private@example.org",
        "home_city":{"name":"Hometownville"},
        "home_address":{"label":"Privatestreet 9, Hometownville"},
    })
}

const SECRETS: [&str; 7] = [
    "Secretname",
    "ari.signal.handle",
    "aritelegramhandle",
    "5550123",
    "ari-private",
    "Hometownville",
    "Privatestreet",
];

fn assert_opaque(text: &str) {
    for secret in SECRETS {
        assert!(!text.contains(secret), "{secret} in {text}");
    }
}

/// A token with one dot-separated field replaced.
fn with_field(token: &str, index: usize, value: &str) -> String {
    let mut fields: Vec<String> = token.split('.').map(str::to_owned).collect();
    fields[index] = value.into();
    fields.join(".")
}

#[test]
fn private_profile_is_ciphertext_and_needs_a_valid_code_and_the_key() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut ari = s.user("ari_owner", false);
    let mut bo = guest(&s);
    let mut stranger = guest(&s);
    let ari_id = id(&ari.account);

    let view = ari.set_private_profile(&shared("Ari Secretname")).unwrap();
    assert_eq!(view["shared"]["name"], "Ari Secretname");
    assert_eq!(view["shared_published"], true);
    // The stored row holds no plaintext: not the name, a handle, the phone, email or places.
    assert_eq!(s.count("SELECT count(*) FROM private_profiles"), 1);
    let stored = s.json("SELECT packet FROM private_profiles");
    assert_opaque(&stored.to_string());
    assert_eq!(stored["message"]["owner_id"], ari_id.as_str());

    let code = ari.connection_code_with_profile().unwrap();
    let token = field(&code, "token");
    // PA-4: the code never carries the key any more; old apps still put it in the QR, and the
    // server's by-code path (switch `privacy_qr_strict` off) is what this test covers.
    assert!(code["profile_key"].is_null());
    let key = ari.private_profile_qr_key().unwrap();
    assert_eq!(key.len(), 43);
    assert!(!stored.to_string().contains(&key));

    // The raw GET response: the profile envelope only, still ciphertext, no owner key.
    let raw = bo.query("/profile/private", "code", &token).unwrap();
    assert_eq!(raw["owner_id"], ari_id.as_str());
    assert!(raw["envelope"]["ciphertext"].is_string());
    assert!(raw.get("packet").is_none() && raw.to_string().find("owner_key").is_none());
    assert_opaque(&raw.to_string());

    // The scanner opens it with the QR key.
    let profile = bo.private_profile_fetch(&token, &key).unwrap();
    assert_eq!(profile["owner_id"], ari_id.as_str());
    assert_eq!(profile["shared"]["name"], "Ari Secretname");
    assert_eq!(
        profile["shared"]["accounts"][0]["handle"],
        "ari.signal.handle"
    );
    assert_eq!(profile["shared"]["phone"], "+49 30 5550123");
    // The home address went to its own record (close friends by default), never to the
    // private profile anyone with the QR key reads (docs/specs/private-profile.md).
    assert!(profile["shared"].get("home_address").is_none(), "{profile}");
    assert_eq!(view["home_address"]["visibility"], "close_friends");
    assert_eq!(
        view["home_address"]["address"]["label"],
        "Privatestreet 9, Hometownville"
    );

    // A wrong key, an invalid code and an expired code fail clearly.
    fail(
        bo.private_profile_fetch(&token, &qr_key(&random_key().unwrap())),
        "private_profile_undecryptable",
    );
    fail(
        bo.private_profile_fetch(&token, "short"),
        "invalid_profile_key",
    );
    fail(
        bo.private_profile_fetch(&with_field(&token, 2, &"A".repeat(150)), &key),
        "404: unavailable",
    );
    // An hour earlier (v2 tokens: `v2.<slot>.<signed blob>`, slots of 25 s).
    let expired = token.split('.').nth(1).unwrap().parse::<i64>().unwrap() - 144;
    fail(
        bo.private_profile_fetch(&with_field(&token, 1, &expired.to_string()), &key),
        "404: unavailable",
    );
    // The issuer cannot fetch through its own code.
    fail(
        ari.query("/profile/private", "code", &token),
        "404: unavailable",
    );

    // Fetching neither used the code nor created a request: the guest's single scan still works.
    assert_eq!(s.count("SELECT count(*) FROM connection_requests"), 0);
    let request = id(&bo.scan_connection_code(&token).unwrap());
    // Once used up for another guest, the code no longer releases the profile to it.
    fail(
        stranger.query("/profile/private", "code", &token),
        "409: connection_code_used",
    );

    // While the request is pending the scanner may refresh; a stranger may not.
    bo.private_profile_refresh(&ari_id).unwrap();
    fail(stranger.private_profile_refresh(&ari_id), "no_profile_key");
    fail(
        stranger.get(&format!("/profile/private/{ari_id}")),
        "403: private_profile_not_allowed",
    );
    ari.set_private_profile(&json!({"name":"Ari Renamed","phone":"+49 30 5550123"}))
        .unwrap();
    let refreshed = bo.private_profile_refresh(&ari_id).unwrap();
    assert_eq!(
        refreshed["shared"],
        json!({"name":"Ari Renamed","phone":"+49 30 5550123"})
    );

    // Another device of the owner recovers the same key through the master-sealed copy.
    let before = ari.state["private_profile"].clone();
    ari.state["private_profile"] = Value::Null;
    assert_eq!(ari.private_profile_qr_key().unwrap(), key);
    assert_eq!(ari.private_profile_view()["shared"]["name"], "Ari Renamed");
    assert_eq!(
        ari.state["private_profile"]["version"], before["version"],
        "no new version was published"
    );

    // Rotation: the old key no longer opens new versions; after accepting, the connection
    // receives the new key in Ari's peer card and can refresh again.
    let rotated = ari.rotate_profile_key().unwrap();
    assert_ne!(field(&rotated, "profile_key"), key);
    fail(
        bo.private_profile_refresh(&ari_id),
        "private_profile_undecryptable",
    );
    ari.accept_connection(&request).unwrap();
    ari.sync_peer_cards().unwrap();
    bo.sync_peer_cards().unwrap();
    assert_eq!(
        bo.private_profile_refresh(&ari_id).unwrap()["shared"]["name"],
        "Ari Renamed"
    );
    assert_opaque(&s.json("SELECT packet FROM private_profiles").to_string());
}

/// A packet built by hand, so tests can choose version, previous and contents.
fn packet(owner: &Sdk, version: u64, previous: u64, name: &str) -> Value {
    let me = id(&owner.account);
    let key = random_key().unwrap();
    let envelope = seal(&key, &me, version, &json!({"name":name})).unwrap();
    let owner_key = seal(&key, &me, version, &json!({})).unwrap();
    owner
        .packet(
            json!({"v":1,"purpose":"private-profile","owner_id":me,"version":version,
                   "previous":previous,"envelope":envelope,"owner_key":owner_key}),
            false,
        )
        .unwrap()
}

fn publish(owner: &mut Sdk, version: u64, previous: u64, name: &str) -> anyhow::Result<Value> {
    let p = packet(owner, version, previous, name);
    put(owner, "/profile/private", p)
}

#[test]
fn private_profile_versions_grow_packets_are_checked_and_size_is_capped() {
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        // This test publishes far faster than people do; the limit has its own test.
        settings.limits.guest.profile_updates = Window::default();
    });
    let mut a = guest(&s);
    let other = guest(&s);
    fail(
        a.get("/profile/private/own"),
        "404: private_profile_missing",
    );
    // The first version must say it replaces nothing.
    fail(publish(&mut a, 5, 3, "a"), "409: private_profile_conflict");
    let first = packet(&a, 5, 0, "a");
    put(&mut a, "/profile/private", first.clone()).unwrap();
    put(&mut a, "/profile/private", first.clone()).unwrap(); // a retry is idempotent
    let own = a.get("/profile/private/own").unwrap();
    assert_eq!(
        (own["version"].clone(), own["packet"].clone()),
        (json!(5), first)
    );
    let current = a
        .call(
            "GET",
            "/profile/private/own",
            None,
            [("known".to_owned(), "5".to_owned())].into(),
        )
        .unwrap();
    assert_eq!(current, json!({"version":5}));
    for (version, previous, error) in [
        (5, 0, "409: private_profile_version_regression"),
        (4, 0, "409: private_profile_version_regression"),
        (7, 3, "409: private_profile_conflict"),
    ] {
        fail(publish(&mut a, version, previous, "b"), error);
    }
    publish(&mut a, 6, 5, "b").unwrap();

    // Shape, owner, signature and size.
    let mut extra = packet(&a, 9, 6, "c")["message"].clone();
    extra["name"] = json!("plaintext");
    let mut wrong_owner = packet(&a, 9, 6, "c")["message"].clone();
    wrong_owner["owner_id"] = json!(id(&other.account));
    let not_above_previous = packet(&a, 6, 6, "c")["message"].clone();
    for message in [extra, wrong_owner, not_above_previous] {
        let signed = a.packet(message, false).unwrap();
        fail(
            put(&mut a, "/profile/private", signed),
            "422: invalid_private_profile",
        );
    }
    let mut forged = packet(&a, 9, 6, "c");
    forged["signature"] = packet(&other, 9, 6, "c")["signature"].clone();
    fail(
        put(&mut a, "/profile/private", forged),
        "403: invalid_signature",
    );
    let mut large = packet(&a, 9, 6, "c");
    large["message"]["envelope"]["ciphertext"] = json!(encoded(vec![0u8; 120 * 1024]));
    let large = a.packet(large["message"].take(), false).unwrap();
    fail(
        put(&mut a, "/profile/private", large),
        "413: private_profile_too_large",
    );
    assert_eq!(
        s.count("SELECT version FROM private_profiles"),
        6,
        "nothing rejected was stored"
    );
}

#[test]
fn private_profile_fetches_and_updates_are_rate_limited() {
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.limits.guest.profile_fetches = Window::new(Some(2), None, None);
        settings.limits.guest.profile_updates = Window::new(Some(1), None, None);
    });
    let mut a = guest(&s);
    let mut b = guest(&s);
    a.set_private_profile(&json!({"name":"A"})).unwrap();
    fail(
        a.set_private_profile(&json!({"name":"B"})),
        "429: profile_rate_limited",
    );
    let code = a.connection_code_with_profile().unwrap();
    let (token, key) = (field(&code, "token"), a.private_profile_qr_key().unwrap());
    b.private_profile_fetch(&token, &key).unwrap();
    // Invalid codes count too, so the limit also slows down guessing.
    fail(
        b.private_profile_fetch(&with_field(&token, 2, &"A".repeat(150)), &key),
        "404: unavailable",
    );
    fail(
        b.private_profile_fetch(&token, &key),
        "429: profile_rate_limited",
    );
}
