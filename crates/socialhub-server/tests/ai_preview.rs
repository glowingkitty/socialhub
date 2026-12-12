//! AI-generated checks at upload (owner decision, 29 Nov 2026; docs/specs/posting.md "AI labels"):
//! a public draft's media are checked as soon as they are uploaded, the verdict is cached per
//! object (never the media or the key), posting reuses it, only the owner can ask, and a failed
//! check shows nothing and lets posting check again. The provider is the deterministic mock (a
//! mostly cyan image is "AI generated"); every image is generated here.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;

fn png(w: u32, h: u32, rgb: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(w, h, image::Rgb(rgb))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

fn photo(c: &mut Sdk, rgb: [u8; 3]) -> Value {
    let full = png(1600, 1200, rgb);
    let mut m = c
        .prepare_media(&mut MemorySource(&full), "post", None, None)
        .unwrap();
    c.upload_media(&m, &mut MemorySource(&full)).unwrap();
    c.add_variant(&mut m, "feed", &png(1280, 960, rgb)).unwrap();
    c.add_preview(&mut m, &png(480, 360, rgb)).unwrap();
    m
}

const CYAN: [u8; 3] = [0, 255, 255];
const BLUE: [u8; 3] = [30, 120, 200];

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

#[test]
fn media_are_checked_at_upload_and_posting_reuses_the_verdict() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);

    let ai = photo(&mut alice, CYAN);
    let real = photo(&mut alice, BLUE);
    assert_eq!(s.count("SELECT count(*) FROM media_ai_checks"), 0);
    // Checked right after the upload, before anything is posted.
    let r = alice.media_ai_check(&ai).unwrap();
    assert_eq!(r["ai"], true);
    assert_eq!(r["cached"], false);
    assert_eq!(alice.media_ai_check(&real).unwrap()["ai"], false);
    // Asked again (the composer re-renders): the cached verdict, no new provider call.
    assert_eq!(alice.media_ai_check(&ai).unwrap()["cached"], true);
    // Only the verdict is kept: no key, no image.
    let row = s.json(&format!(
        "SELECT row_to_json(c) FROM media_ai_checks c WHERE object_id='{}'",
        ai["object_id"].as_str().unwrap()
    ));
    assert_eq!(row["ai"], true);
    assert!(!row.to_string().contains(ai["key"].as_str().unwrap()));

    // Posting reuses both verdicts: no second AI-detection call, and the labels match.
    let post = alice
        .post_with_media("market", "public", None, &[ai.clone(), real.clone()])
        .unwrap();
    assert_eq!(post["status"], "published");
    assert_eq!(post["moderation"]["ai_detection_calls"], 0);
    let view = bob.get(&format!("/posts/{}", id(&post))).unwrap();
    assert_eq!(view["labels"][0]["ai"], true);
    assert_eq!(view["labels"][1]["ai"], false);

    // Media posted without an upload-time check are checked at posting, as before.
    let late = photo(&mut alice, CYAN);
    let post = alice
        .post_with_media("late", "public", None, &[late])
        .unwrap();
    assert!(post["moderation"]["ai_detection_calls"].as_u64().unwrap() >= 1);
}

#[test]
fn only_the_owner_can_ask_and_other_variants_are_checked_again() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut mallory = s.user("mallory", true);
    let ai = photo(&mut alice, CYAN);
    fail(mallory.media_ai_check(&ai), "404");
    // A manifest with a different feed variant does not reuse the cached verdict.
    alice.media_ai_check(&ai).unwrap();
    let mut other = ai.clone();
    alice
        .add_variant(&mut other, "feed", &png(1280, 960, CYAN))
        .unwrap();
    assert_eq!(alice.media_ai_check(&other).unwrap()["cached"], false);
}

#[test]
fn a_failed_check_shows_nothing_and_posting_still_works() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "sightengine".into();
        // Nothing listens here: the call fails at once, like a provider outage.
        s.ai_detection.url = "http://127.0.0.1:9/check".into();
        s.ai_detection.timeout_ms = 1000;
        s.ai_detection.api_user = Some("test".into());
        s.ai_detection.api_secret = Some("test".into());
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = s.user("alice", true);
    let m = photo(&mut alice, CYAN);
    assert_eq!(alice.media_ai_check(&m).unwrap(), json!({"ai": null}));
    assert_eq!(s.count("SELECT count(*) FROM media_ai_checks"), 0);
    let post = alice
        .post_with_media("outage", "public", None, &[m])
        .unwrap();
    assert_eq!(post["status"], "published");
}

/// The author's device writes the AI marker (IPTC Digital Source Type in XMP) into an item that
/// the upload-time check found AI-generated and uploads it again: the new objects are labelled
/// from the marker without a second provider call.
#[test]
fn media_carrying_the_ai_marker_are_labelled_without_another_call() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let marked = |rgb, w, h| socialhub_media_meta::clean(&png(w, h, rgb), true).unwrap();
    // Blue would score as real; the marker decides.
    let full = marked(BLUE, 1600, 1200);
    let mut m = alice
        .prepare_media(&mut MemorySource(&full), "post", None, None)
        .unwrap();
    alice.upload_media(&m, &mut MemorySource(&full)).unwrap();
    alice
        .add_variant(&mut m, "feed", &marked(BLUE, 1280, 960))
        .unwrap();
    alice.add_preview(&mut m, &marked(BLUE, 480, 360)).unwrap();
    let r = alice.media_ai_check(&m).unwrap();
    assert_eq!(r["ai"], true);
    let calls = s.count(&format!(
        "SELECT count(*) FROM media_ai_checks WHERE object_id='{}' AND calls=0 AND ai",
        m["object_id"].as_str().unwrap()
    ));
    assert_eq!(calls, 1);

    let unmarked = photo(&mut alice, BLUE);
    let post = alice
        .post_with_media("declared", "public", None, &[m, unmarked])
        .unwrap();
    assert_eq!(post["status"], "published");
    let view = bob.get(&format!("/posts/{}", id(&post))).unwrap();
    assert_eq!(view["labels"][0]["ai"], true);
    assert_eq!(view["labels"][1]["ai"], false);
}

#[test]
fn positive_provenance_labels_without_a_provider_and_negative_flags_cannot_clear_a_label() {
    let no_detector = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = no_detector.user("alice", true);
    let mut declared = photo(&mut alice, BLUE);
    declared["ai_provenance"] = json!({"version":1,"source":"iptc"});
    assert_eq!(alice.media_ai_check(&declared).unwrap()["ai"], true);
    let post = alice
        .post_with_media("declared source", "public", None, &[declared])
        .unwrap();
    let view = alice.get(&format!("/posts/{}", id(&post))).unwrap();
    assert_eq!(post["moderation"]["ai_detection_calls"], 0);
    assert_eq!(view["labels"][0]["ai"], true);

    let detector = system();
    let mut bob = detector.user("bob", true);
    let mut synthetic = photo(&mut bob, CYAN);
    synthetic["ai_provenance"] = json!({"version":1,"source":"digitalCapture","ai":false});
    let post = bob
        .post_with_media("detected", "public", None, &[synthetic])
        .unwrap();
    let view = bob.get(&format!("/posts/{}", id(&post))).unwrap();
    assert_eq!(post["moderation"]["ai_detection_calls"], 1);
    assert_eq!(view["labels"][0]["ai"], true);
}
