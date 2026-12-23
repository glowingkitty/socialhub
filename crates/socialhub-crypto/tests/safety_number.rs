//! PA-15 (docs/specs/privacy-architecture.md): contacts added remotely show a safety number;
//! QR contacts are marked verified. The number is Signal's published construction, checked
//! against libsignal's own known-answer vector.
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use serde_json::{json, Value};
use socialhub_crypto::safety_number::{self as sn, AddedVia};

fn hex(s: &str) -> Vec<u8> {
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
        .collect()
}

/// libsignal rust/protocol/src/fingerprint.rs `fingerprint_encodings` (33-byte keys).
#[test]
fn matches_signals_known_answer() {
    let alice = hex("0506863bc66d02b40d27b8d49ca7c09e9239236f9d7d25d6fcca5ce13c7064d868");
    let bob = hex("05f781b6fb32fed9ba1cf2de978d4d5da28dc34046ae814402b5c0dbd96fda907b");
    let expected = "300354477692869396892869876765458257569162576843440918079131";
    let a = sn::safety_number(b"+14152222222", &alice, b"+14153333333", &bob);
    let b = sn::safety_number(b"+14153333333", &bob, b"+14152222222", &alice);
    assert_eq!(a, expected);
    assert_eq!(b, expected, "both sides see the same number");
    assert_eq!(a.len(), sn::DIGITS);
}

fn person(id: &str, seed: u8) -> (String, Vec<u8>) {
    (id.to_owned(), vec![seed; 32])
}

fn contact(peer: &(String, Vec<u8>), via: AddedVia) -> Value {
    json!({
        "v": 1, "peer_id": peer.0, "identity_key": URL_SAFE_NO_PAD.encode(&peer.1),
        "verified": sn::verified_on_add(via),
    })
}

#[test]
fn qr_contacts_are_verified_and_remote_contacts_show_a_safety_number() {
    let me = person("acct-me", 1);
    let met = person("acct-met", 2);
    let remote = person("acct-remote", 3);

    let in_person = contact(&met, AddedVia::Qr);
    assert_eq!(in_person["verified"], "qr");
    let shown = sn::summary(&me.0, &me.1, &in_person).unwrap();
    assert_eq!(shown["show"], false);

    let mut far = contact(&remote, AddedVia::Remote);
    assert!(far["verified"].is_null());
    let shown = sn::summary(&me.0, &me.1, &far).unwrap();
    assert_eq!(shown["show"], true);
    let display = shown["safety_number"].as_str().unwrap();
    assert_eq!(display.split(' ').count(), 12);
    assert!(display.split(' ').all(|g| g.len() == 5));

    // The other person computes the same number from their side.
    let mine_seen_by_them = json!({"peer_id": me.0, "identity_key": URL_SAFE_NO_PAD.encode(&me.1)});
    let theirs = sn::for_contact(&remote.0, &remote.1, &mine_seen_by_them).unwrap();
    assert_eq!(sn::normalized(display), theirs);

    // A wrong number changes nothing; the right one (typed with any spacing) verifies.
    let wrong = "0".repeat(60);
    assert!(sn::mark_verified(&me.0, &me.1, &mut far, &wrong).is_err());
    assert!(far["verified"].is_null());
    sn::mark_verified(&me.0, &me.1, &mut far, &theirs).unwrap();
    assert_eq!(far["verified"], "safety_number");
    assert_eq!(sn::summary(&me.0, &me.1, &far).unwrap()["show"], false);

    // A QR contact stays "qr" when the numbers are also compared.
    let mut again = in_person.clone();
    let n = sn::for_contact(&me.0, &me.1, &again).unwrap();
    sn::mark_verified(&me.0, &me.1, &mut again, &n).unwrap();
    assert_eq!(again["verified"], "qr");
}

#[test]
fn a_changed_identity_key_changes_the_number_and_clears_verification() {
    let me = person("acct-me", 1);
    let peer = person("acct-peer", 2);
    let mut c = contact(&peer, AddedVia::Qr);
    let before = sn::for_contact(&me.0, &me.1, &c).unwrap();
    assert!(!sn::identity_changed(
        &mut c,
        &URL_SAFE_NO_PAD.encode(&peer.1)
    ));
    assert_eq!(c["verified"], "qr");
    assert!(sn::identity_changed(
        &mut c,
        &URL_SAFE_NO_PAD.encode([9u8; 32])
    ));
    assert!(c["verified"].is_null());
    let after = sn::for_contact(&me.0, &me.1, &c).unwrap();
    assert_ne!(before, after);
    assert_eq!(sn::summary(&me.0, &me.1, &c).unwrap()["show"], true);
    // The account id is bound too: the same key under another id gives another number.
    let mut other = c.clone();
    other["peer_id"] = json!("acct-someone-else");
    assert_ne!(after, sn::for_contact(&me.0, &me.1, &other).unwrap());
}

#[test]
fn malformed_contacts_are_refused() {
    let me = person("acct-me", 1);
    for bad in [
        json!({"peer_id": "x"}),
        json!({"peer_id": "x", "identity_key": "not base64!"}),
        json!({"peer_id": "x", "identity_key": URL_SAFE_NO_PAD.encode([1u8; 31])}),
        json!({"identity_key": URL_SAFE_NO_PAD.encode([1u8; 32])}),
    ] {
        assert!(sn::for_contact(&me.0, &me.1, &bad).is_err(), "{bad}");
    }
    assert!(sn::for_contact(&me.0, &[1u8; 31], &contact(&me, AddedVia::Qr)).is_err());
}
