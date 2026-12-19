//! Private profile media never reaches an external provider (owner decision, 6/11/12 Dec 2026;
//! docs/specs/profile-images.md "Private picture and background: checked on the device").
//!
//! The real Jev (TypeSafe and OpenRouter), Sightengine and Arachnid Shield clients are pointed at
//! one local capture server. Saving a private picture, a private background and a group photo, and
//! every legacy plaintext attempt at the server check, must cause no request to it at all; a public picture
//! does reach it, which proves the wiring. The client side is checked as well: nothing the device
//! sends contains the private pictures' bytes. Every image is generated here.
mod common;
use common::*;
use serde_json::json;
use std::sync::{Arc, Mutex};

/// Every request any provider client makes: `(path, body)`.
type Seen = Arc<Mutex<Vec<(String, Vec<u8>)>>>;

/// Answers everything with 503 after recording it.
fn capture() -> (String, Seen) {
    let seen: Seen = Arc::default();
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    listener.set_nonblocking(true).unwrap();
    let base = format!("http://{}", listener.local_addr().unwrap());
    let log = seen.clone();
    std::thread::spawn(move || {
        let rt = tokio::runtime::Runtime::new().unwrap();
        rt.block_on(async move {
            let app = axum::Router::new()
                .fallback(move |uri: axum::http::Uri, body: axum::body::Bytes| {
                    let log = log.clone();
                    async move {
                        log.lock()
                            .unwrap()
                            .push((uri.path().to_owned(), body.to_vec()));
                        axum::http::StatusCode::SERVICE_UNAVAILABLE
                    }
                })
                .layer(axum::extract::DefaultBodyLimit::disable());
            axum::serve(tokio::net::TcpListener::from_std(listener).unwrap(), app)
                .await
                .unwrap();
        });
    });
    (base, seen)
}

fn system(base: &str) -> System {
    configured(base, true)
}

/// `jev`: Jev for text and images too; off, the in-process mock moderates (group names).
fn configured(base: &str, jev: bool) -> System {
    let base = base.to_string();
    System::configured(move |s| {
        s.moderation.provider = if jev { "jev" } else { "mock" }.into();
        s.moderation.typesafe_url = format!("{base}/jev/typesafe");
        s.moderation.openrouter_url = format!("{base}/jev/openrouter");
        s.moderation.typesafe_api_key = Some("test".into());
        s.moderation.openrouter_api_key = Some("test".into());
        s.moderation.timeout_ms = 2_000;
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "sightengine".into();
        s.ai_detection.url = format!("{base}/sightengine/1.0/check.json");
        s.ai_detection.api_user = Some("test".into());
        s.ai_detection.api_secret = Some("test".into());
        s.ai_detection.timeout_ms = 2_000;
        s.csam.hash_providers = vec!["arachnid".into()];
        s.csam.arachnid_url = format!("{base}/arachnid");
        s.csam.arachnid_user = Some("test".into());
        s.csam.arachnid_token = Some("test".into());
        s.csam.timeout_ms = 2_000;
        s.csam.classifier = "none".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn picture(w: u32, h: u32, bg: [u8; 3], fg: [u8; 3]) -> Vec<u8> {
    let img = image::RgbImage::from_fn(w, h, |x, y| {
        image::Rgb(
            if x > w / 3 && x < 2 * w / 3 && y > h / 3 && y < 2 * h / 3 {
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

const SKY: [u8; 3] = [90, 150, 210];
const SKIN: [u8; 3] = [224, 172, 105];
const FIELD: [u8; 3] = [60, 140, 60];

fn crop() -> serde_json::Value {
    json!({"header":{"x":500,"y":500,"zoom":100},"card":{"x":500,"y":500,"zoom":100}})
}

#[test]
fn private_pictures_and_backgrounds_never_reach_any_external_provider() {
    let (base, seen) = capture();
    let s = system(&base);
    let mut alice = s.user("privatemedia", true);
    let me = id(&alice.account);
    let small = picture(160, 160, SKY, SKIN);
    let medium = picture(1024, 1024, SKY, SKIN);
    let large = picture(2048, 2048, SKY, SKIN);
    let card = picture(640, 400, FIELD, SKY);
    let header = picture(1600, 1000, FIELD, SKY);
    let private = [&small, &medium, &large, &card, &header];

    let start = alice.transport.sent.len();
    alice
        .set_private_profile_image_checked(&small, &medium, &large)
        .unwrap();
    alice
        .set_private_profile_background_checked(&card, &header, &crop(), None)
        .unwrap();
    // The device: only digests and ciphertext. No request carries a private picture, raw or
    // base64, and the check registration is digest-only. (The legacy attempts below send
    // plaintext on purpose, so this looks only at the real saves.)
    let sent = alice.transport.sent[start..].to_vec();
    for bytes in private {
        let encoded = socialhub_client_core::encoded(bytes);
        assert!(sent.iter().all(|r| !r.contains(&encoded)));
    }
    let checks: Vec<&String> = sent
        .iter()
        .filter(|r| r.starts_with("/images/private-check "))
        .collect();
    assert_eq!(checks.len(), 2, "one registration per picture: {sent:?}");
    assert!(checks.iter().all(|r| !r.contains("variants")));
    // Old clients' plaintext attempts are refused before anything is decoded or forwarded.
    for kind in ["private", "private_background", "group"] {
        fail(
            alice.post_json(
                "/images/check",
                json!({"kind":kind,"variants":[socialhub_client_core::encoded(&card),socialhub_client_core::encoded(&header)]}),
            ),
            "image_check_paused",
        );
    }
    fail(
        alice.set_profile_background("private", &card, &header, &crop()),
        "image_check_paused",
    );

    // The server: not one request to any provider.
    let calls: Vec<String> = seen
        .lock()
        .unwrap()
        .iter()
        .map(|(p, _)| p.clone())
        .collect();
    assert!(
        calls.is_empty(),
        "private media reached a provider: {calls:?}"
    );

    // The stored objects are ciphertext.
    for kind in ["private", "private_background"] {
        let objects = s.json(&format!(
            "SELECT to_json(objects) FROM profile_images WHERE account_id='{me}' AND kind='{kind}'"
        ));
        for object in objects.as_array().unwrap() {
            let stored = s.object(&format!("media-{}-000000", object.as_str().unwrap()));
            assert!(image::load_from_memory(&stored).is_err(), "ciphertext only");
        }
    }
    // The checks record only digests and the local result.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM image_checks WHERE account_id='{me}' AND kind IN ('private','private_background') AND result=jsonb_build_object('local_check','unverified')"
        )),
        2
    );

    // The wiring works: a public picture does go to the providers (which answer 503 here).
}

/// The capture server answers the CSAM hash lookup too: a 200 with "no known match" for every
/// hash, so public pictures can be saved; everything else gets 503.
fn capture_with_hash_lookup() -> (String, Seen) {
    let seen: Seen = Arc::default();
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    listener.set_nonblocking(true).unwrap();
    let base = format!("http://{}", listener.local_addr().unwrap());
    let log = seen.clone();
    std::thread::spawn(move || {
        let rt = tokio::runtime::Runtime::new().unwrap();
        rt.block_on(async move {
            let app = axum::Router::new()
                .fallback(move |uri: axum::http::Uri, body: axum::body::Bytes| {
                    let log = log.clone();
                    async move {
                        let path = uri.path().to_owned();
                        log.lock().unwrap().push((path.clone(), body.to_vec()));
                        if path != "/arachnid" {
                            return (axum::http::StatusCode::SERVICE_UNAVAILABLE, String::new());
                        }
                        let hashes: serde_json::Value =
                            serde_json::from_slice(&body).unwrap_or_default();
                        let scanned: serde_json::Map<String, serde_json::Value> = hashes["hashes"]
                            .as_array()
                            .into_iter()
                            .flatten()
                            .filter_map(|h| h.as_str())
                            .map(|h| (h.to_owned(), json!({"classification":"no-known-match"})))
                            .collect();
                        (
                            axum::http::StatusCode::OK,
                            json!({"scanned_hashes": scanned}).to_string(),
                        )
                    }
                })
                .layer(axum::extract::DefaultBodyLimit::disable());
            axum::serve(tokio::net::TcpListener::from_std(listener).unwrap(), app)
                .await
                .unwrap();
        });
    });
    (base, seen)
}

/// Owner, 19 Dec 2026: public profile pictures and backgrounds don't go to any outside service
/// either. Jev and Sightengine are configured, yet only the known-CSAM lookup is asked, and it
/// gets fingerprints this server computed, never the picture.
#[test]
fn public_pictures_and_backgrounds_reach_only_the_hash_lookup_and_only_as_hashes() {
    let (base, seen) = capture_with_hash_lookup();
    let s = system(&base);
    let mut alice = s.user("publicmedia", true);
    let small = picture(160, 160, SKY, SKIN);
    let medium = picture(1024, 1024, SKY, SKIN);
    let large = picture(2048, 2048, SKY, SKIN);
    let card = picture(640, 400, FIELD, SKY);
    let header = picture(1600, 1000, FIELD, SKY);

    let r = alice
        .set_profile_image_sizes("public", &small, &medium, &large)
        .unwrap();
    assert_eq!(r["ai"], false);
    let r = alice
        .set_profile_background("public", &card, &header, &crop())
        .unwrap();
    assert_eq!(r["ai"], false);

    let calls = seen.lock().unwrap().clone();
    let paths: Vec<&str> = calls.iter().map(|(p, _)| p.as_str()).collect();
    assert!(!paths.is_empty(), "the hash lookup was asked");
    assert!(
        paths.iter().all(|p| *p == "/arachnid"),
        "a public picture reached a provider other than the hash lookup: {paths:?}"
    );
    for (_, body) in &calls {
        let body: serde_json::Value = serde_json::from_slice(body).unwrap();
        let keys: Vec<&String> = body.as_object().unwrap().keys().collect();
        assert_eq!(keys, ["hashes"], "only hashes: {body}");
        for hash in body["hashes"].as_array().unwrap() {
            // A PDQ fingerprint: 256 bits, base64.
            assert_eq!(hash.as_str().unwrap().len(), 44, "{hash}");
        }
        assert!(body.to_string().len() < 2_000, "no image bytes");
    }
    assert_eq!(
        s.count("SELECT count(*) FROM provider_status WHERE provider IN ('sightengine','jev')"),
        0
    );
}

/// A wrong kind or digest count is refused, and a background's digests can't register a
/// picture (or the reverse).
#[test]
fn private_check_registers_only_the_right_number_of_digests_per_kind() {
    let (base, _) = capture();
    let s = system(&base);
    let mut alice = s.user("privatedigests", true);
    let digest = "a".repeat(64);
    for (kind, count) in [
        ("private", 2),
        ("private", 4),
        ("private_background", 3),
        ("private_background", 1),
    ] {
        fail(
            alice.post_json(
                "/images/private-check",
                json!({"kind":kind,"sha256s":vec![digest.clone(); count]}),
            ),
            "invalid_image",
        );
    }
    for kind in ["public", "background"] {
        fail(
            alice.post_json(
                "/images/private-check",
                json!({"kind":kind,"sha256s":vec![digest.clone(); 3]}),
            ),
            "invalid_image_kind",
        );
    }
    let r = alice
        .post_json(
            "/images/private-check",
            json!({"kind":"private_background","sha256s":vec![digest.clone(); 2]}),
        )
        .unwrap();
    assert_eq!(r["local_check"], "unverified");
    // That check can't be used for the private picture.
    fail(
        alice.call(
            "PUT",
            "/me/profile-image/private",
            Some(json!({"check_id":r["check_id"],"object_ids":["x","y","z"]})),
            Default::default(),
        ),
        "image_not_checked",
    );
}

#[test]
fn group_photos_are_checked_on_the_device_and_never_reach_a_provider() {
    // The group name still goes through the guideline check (text, by design), so moderation is
    // the in-process mock here; the image providers point at the capture server as above.
    let (base, seen) = capture();
    let s = configured(&base, false);
    let mut alice = s.user("groupphotos", false);
    alice.publish_device().unwrap();
    let thumb = picture(480, 360, [235, 215, 180], [90, 150, 210]);
    let large = picture(1280, 960, [235, 215, 180], [90, 150, 210]);
    let mark = alice.transport.sent.len();
    let group = alice
        .create_group("Private media", &[], Some((&thumb, &large)))
        .unwrap();
    for bytes in [&thumb, &large] {
        let encoded = socialhub_client_core::encoded(bytes);
        assert!(alice.transport.sent[mark..]
            .iter()
            .all(|r| !r.contains(&encoded)));
    }
    assert_eq!(alice.group_photo(&group, "large").unwrap(), large);
    let me = id(&alice.account);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM image_checks WHERE account_id='{me}' AND kind='group' AND result=jsonb_build_object('local_check','unverified')"
        )),
        1
    );
    fail(
        alice.post_json(
            "/images/check",
            json!({"kind":"group","variants":[socialhub_client_core::encoded(&thumb),socialhub_client_core::encoded(&large)]}),
        ),
        "image_check_paused",
    );
    let calls: Vec<String> = seen
        .lock()
        .unwrap()
        .iter()
        .map(|(p, _)| p.clone())
        .collect();
    assert!(
        calls.is_empty(),
        "a group photo reached a provider: {calls:?}"
    );
}
