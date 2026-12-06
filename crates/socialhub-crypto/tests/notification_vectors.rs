//! Shared test vectors for sealed notification previews
//! (`frontend/tests/unit/notification-seal.vectors.json`, docs/specs/push-notifications.md).
//! The Rust core makes them (deterministically, so they can be regenerated) and opens them; the
//! web service worker code and the Apple extension code open the same file.
//!
//! Regenerate: `SOCIALHUB_WRITE_VECTORS=1 cargo test -p socialhub-crypto --test notification_vectors`.
use rand09::SeedableRng;
use serde_json::{json, Value};
use socialhub_crypto::notify;
use std::path::PathBuf;

fn path() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../frontend/tests/unit/notification-seal.vectors.json")
}

/// The cases: name, recipient key seed, preview fields.
fn cases() -> Vec<(&'static str, Vec<u8>)> {
    let long = "Wir treffen uns um sieben am Eingang der Kletterhalle, bring bitte das zweite Seil und die Expressen mit, ich habe meine im Auto vergessen. Danke!";
    vec![
        (
            "direct message",
            notify::preview("Anna", None, Some("See you at 7?"), None),
        ),
        (
            "group message",
            notify::preview(
                "Anna",
                Some("Climbing crew"),
                Some("Rope is in my car"),
                None,
            ),
        ),
        (
            "long text cut to 140 characters",
            notify::preview("Jörg Müller", None, Some(long), None),
        ),
        (
            "photo",
            notify::preview("Lena 🌿", None, Some("Photo"), None),
        ),
        ("like", notify::preview("Anna", None, None, None)),
        (
            "comment",
            notify::preview("Ben", None, Some("Looks great! Where was this?"), None),
        ),
        ("call", notify::preview("Anna", None, None, None)),
    ]
}

fn generate() -> Value {
    let mut rng = rand09::rngs::StdRng::seed_from_u64(20261206);
    let cases: Vec<Value> = cases()
        .into_iter()
        .enumerate()
        .map(|(i, (name, plaintext))| {
            let ikm = format!("socialhub notification vector {i}");
            let (private_key, public_key) = notify::derive_keypair(ikm.as_bytes());
            let sealed = notify::seal_with_rng(&public_key, &plaintext, &mut rng).unwrap();
            let text = String::from_utf8(plaintext).unwrap();
            json!({
                "name": name,
                "private_key": private_key.as_str(),
                "public_key": public_key,
                "sealed": sealed,
                "plaintext": text,
                "preview": serde_json::from_str::<Value>(&text).unwrap(),
            })
        })
        .collect();
    json!({
        "description": "Sealed notification previews (docs/specs/push-notifications.md). Made by crates/socialhub-crypto/tests/notification_vectors.rs; open each `sealed` with `private_key` and compare the bytes with `plaintext` (UTF-8 JSON).",
        "suite": {
            "mode": "base",
            "kem": "DHKEM(X25519, HKDF-SHA256)", "kem_id": 32,
            "kdf": "HKDF-SHA256", "kdf_id": 1,
            "aead": "AES-128-GCM", "aead_id": 1,
            "info": "socialhub-notification-v1",
            "aad": "",
        },
        "wire": "base64url without padding of enc (32 bytes) followed by the AEAD ciphertext and tag",
        "keys": "private_key: raw 32-byte X25519 secret, public_key: raw 32-byte X25519 public key, both base64url without padding",
        "cases": cases,
    })
}

#[test]
fn vectors_file_is_current_and_opens() {
    let fresh = generate();
    if std::env::var("SOCIALHUB_WRITE_VECTORS").is_ok_and(|v| v == "1") {
        let mut text = serde_json::to_string_pretty(&fresh).unwrap();
        text.push('\n');
        std::fs::write(path(), text).unwrap();
    }
    let file: Value = serde_json::from_slice(&std::fs::read(path()).unwrap()).unwrap();
    assert_eq!(
        file, fresh,
        "regenerate with SOCIALHUB_WRITE_VECTORS=1 (see this file's header)"
    );
    let cases = file["cases"].as_array().unwrap();
    assert!(cases.len() >= 5);
    for case in cases {
        let private_key = case["private_key"].as_str().unwrap();
        let opened = notify::open(private_key, case["sealed"].as_str().unwrap()).unwrap();
        assert_eq!(
            std::str::from_utf8(&opened).unwrap(),
            case["plaintext"].as_str().unwrap(),
            "{}",
            case["name"]
        );
        assert!(opened.len() <= notify::MAX_PLAINTEXT);
        assert!(notify::valid_public_key(
            case["public_key"].as_str().unwrap()
        ));
        // A preview sealed to another case's key does not open with this one.
        let other = cases.iter().find(|c| c["name"] != case["name"]).unwrap();
        assert!(notify::open(private_key, other["sealed"].as_str().unwrap()).is_err());
    }
    let long = cases
        .iter()
        .find(|c| c["name"] == "long text cut to 140 characters")
        .unwrap();
    let text = long["preview"]["text"].as_str().unwrap();
    assert_eq!(text.chars().count(), 140);
    assert!(text.ends_with('…'));
}
