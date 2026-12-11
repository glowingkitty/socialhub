//! Sightengine outages (staging, 5–6 Dec 2026: "quota_exhausted"; docs/specs/trust-moderation.md
//! "When Sightengine is down"). Posting and picture uploads never fail or wait on Sightengine:
//! nudity falls back to Jev, AI-generated detection goes to the recheck queue and the worker labels
//! the post or picture afterwards; the admin gets one urgent outage email and one recovery email
//! with counts; CSAM hash matching is unaffected. A local stub answers like Sightengine: a used-up
//! plan, a 503, no answer in time, then success. Every image is generated here.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;
use std::sync::{
    atomic::{AtomicUsize, Ordering},
    Arc,
};

const QUOTA: usize = 0;
const DOWN: usize = 1;
const SLOW: usize = 2;
const OK: usize = 3;
/// Answers, and finds explicit nudity in every picture.
const EXPLICIT: usize = 4;

struct Stub {
    mode: Arc<AtomicUsize>,
    calls: Arc<AtomicUsize>,
    safety_calls: Arc<AtomicUsize>,
    url: String,
}
impl Stub {
    fn set(&self, mode: usize) {
        self.mode.store(mode, Ordering::SeqCst);
    }
    fn calls(&self) -> usize {
        self.calls.load(Ordering::SeqCst)
    }
}

/// A stand-in for `POST /1.0/check.json` on its own thread and runtime.
fn stub() -> Stub {
    let mode = Arc::new(AtomicUsize::new(QUOTA));
    let calls = Arc::new(AtomicUsize::new(0));
    let safety_calls = Arc::new(AtomicUsize::new(0));
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    listener.set_nonblocking(true).unwrap();
    let url = format!("http://{}/1.0/check.json", listener.local_addr().unwrap());
    let (m, c, safety) = (mode.clone(), calls.clone(), safety_calls.clone());
    std::thread::spawn(move || {
        let rt = tokio::runtime::Runtime::new().unwrap();
        rt.block_on(async move {
            let app = axum::Router::new()
                .route(
                    "/1.0/check.json",
                    axum::routing::post(move |body: axum::body::Bytes| {
                        let (m, c, safety) = (m.clone(), c.clone(), safety.clone());
                        async move {
                            if body
                                .windows(b"nudity-2.1".len())
                                .any(|part| part == b"nudity-2.1")
                            {
                                safety.fetch_add(1, Ordering::SeqCst);
                            }
                            answer(m.load(Ordering::SeqCst), &c, &body).await
                        }
                    }),
                )
                .layer(axum::extract::DefaultBodyLimit::disable());
            axum::serve(tokio::net::TcpListener::from_std(listener).unwrap(), app)
                .await
                .unwrap();
        });
    });
    Stub {
        mode,
        calls,
        safety_calls,
        url,
    }
}

async fn answer(mode: usize, calls: &AtomicUsize, body: &[u8]) -> (axum::http::StatusCode, String) {
    calls.fetch_add(1, Ordering::SeqCst);
    let ok = |body: &[u8]| {
        let genai = body.windows(5).any(|w| w == b"genai");
        let mut v = json!({"status":"success","nudity":{"sexual_activity":0.01,"sexual_display":0.01,"erotica":0.01}});
        if genai {
            v["type"] = json!({"ai_generated":0.99});
        }
        (axum::http::StatusCode::OK, v.to_string())
    };
    match mode {
        QUOTA => (
            axum::http::StatusCode::OK,
            json!({"status":"failure","error":{"type":"usage_limit","code":31,"message":"30-day usage limit reached. Please keep in mind that free plans have a rolling 30-day usage limit."}}).to_string(),
        ),
        DOWN => (
            axum::http::StatusCode::SERVICE_UNAVAILABLE,
            "<html>Service Unavailable</html>".into(),
        ),
        EXPLICIT => {
            let mut v = json!({"status":"success","nudity":{"sexual_activity":0.01,"sexual_display":0.99,"erotica":0.2}});
            if body.windows(5).any(|w| w == b"genai") {
                v["type"] = json!({"ai_generated":0.01});
            }
            (axum::http::StatusCode::OK, v.to_string())
        }
        SLOW => {
            tokio::time::sleep(std::time::Duration::from_secs(10)).await;
            ok(body)
        }
        _ => ok(body),
    }
}

fn system(stub: &Stub, token: &str) -> System {
    System::configured(|s| {
        // A unique product name tells this test's admin emails apart in the shared mailbox.
        s.product_name = token.into();
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "sightengine".into();
        s.ai_detection.url = stub.url.clone();
        s.ai_detection.timeout_ms = 1000;
        s.ai_detection.api_user = Some("test".into());
        s.ai_detection.api_secret = Some("test".into());
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
    })
}

fn token() -> String {
    format!("SH{}", &uuid::Uuid::new_v4().simple().to_string()[..12])
}

/// The admin emails of this test of one kind (`provider_down`, `provider_recovered`).
fn mails(token: &str, kind: &str) -> Vec<Value> {
    [
        "../../.local/development-mailbox",
        ".local/development-mailbox",
    ]
    .iter()
    .filter_map(|d| std::fs::read_dir(d).ok())
    .flatten()
    .flatten()
    .filter_map(|f| std::fs::read_to_string(f.path()).ok())
    .filter_map(|t| serde_json::from_str::<Value>(&t).ok())
    .filter(|m| m["kind"] == kind && m["subject"].as_str().is_some_and(|s| s.contains(token)))
    .collect()
}

/// The pause after a failure is over and queued items are due (instead of waiting minutes).
fn time_passes(s: &System) {
    s.sql("UPDATE provider_status SET checked_at=now()-interval '1 hour'; UPDATE ai_recheck_queue SET next_attempt_at=now() WHERE status='pending'");
}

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

fn post_photo(c: &mut Sdk, text: &str, rgb: [u8; 3]) -> anyhow::Result<Value> {
    let m = photo(c, rgb);
    c.post_with_media(text, "public", None, &[m])
}

const BLUE: [u8; 3] = [30, 120, 200];
const PINK: [u8; 3] = [255, 20, 147]; // the mocks' "explicit" marker
const SKY: [u8; 3] = [90, 150, 210];
const SKIN: [u8; 3] = [224, 172, 105]; // the mocks' "face" marker
const OLIVE: [u8; 3] = [128, 128, 0]; // the mock Jev can't read these for nudity

/// Owner, 6 Dec 2026: when neither Sightengine nor Jev can read a post's pictures for nudity,
/// the answer is "unknown", never "not explicit": the post is held (no review email: it is not
/// waiting for a person) and rechecked like the AI labels. Clean: published by itself. Explicit:
/// rejected like a check up front.
#[test]
fn nudity_nobody_could_read_is_held_and_rechecked() {
    let st = stub();
    let t = token();
    let s = system(&st, &t);
    let mut alice = s.user("alice", true);

    let a = post_photo(&mut alice, "unread a", OLIVE).unwrap();
    assert_eq!(a["status"], "held", "{a}");
    assert_eq!(a["moderation"]["nudity_unchecked"], true);
    assert_eq!(a["moderation"]["explicit_check"], "pending");
    let b = post_photo(&mut alice, "unread b", OLIVE).unwrap();
    assert_eq!(b["status"], "held");
    let (a, b) = (id(&a), id(&b));
    assert_eq!(
        s.count(
            "SELECT count(*) FROM ai_recheck_queue WHERE status='pending' AND kind='post_nudity'"
        ),
        2
    );
    // Not public meanwhile, and no "waits for review" email (the recheck decides).
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id IN ('{a}','{b}') AND status='published'"
        )),
        0
    );
    assert!(mails(&t, "review").is_empty());
    // Still down: the worker keeps them held.
    time_passes(&s);
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id IN ('{a}','{b}') AND status='held'"
        )),
        2
    );

    // Sightengine answers and finds explicit nudity in A (B waits its turn): A is rejected.
    st.set(EXPLICIT);
    time_passes(&s);
    s.sql(&format!("UPDATE ai_recheck_queue SET next_attempt_at=now()+interval '1 day' WHERE kind='post_nudity' AND target_id='{b}'"));
    s.maintain();
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM posts WHERE id='{a}'")),
        0
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM rejected_posts WHERE id='{a}' AND category='sexual'"
        )),
        1
    );
    // B is clean: published by itself.
    st.set(OK);
    s.sql(&format!("UPDATE ai_recheck_queue SET next_attempt_at=now() WHERE kind='post_nudity' AND target_id='{b}'"));
    s.maintain();
    let row = s.json(&format!(
        "SELECT json_build_object('status',status,'unchecked',moderation->'nudity_unchecked','by',moderation->'explicit_check') FROM posts WHERE id='{b}'"
    ));
    assert_eq!(
        row,
        json!({"status":"published","unchecked":null,"by":"sightengine"})
    );
    assert_eq!(
        s.count("SELECT count(*) FROM ai_recheck_queue WHERE kind='post_nudity' AND status='done'"),
        2
    );
}

#[test]
fn a_used_up_plan_never_stops_posting_and_the_queue_labels_the_post_afterwards() {
    let st = stub();
    let t = token();
    let s = system(&st, &t);
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);

    // The plan is used up: the post is published at once, Jev did the nudity check, and the
    // AI check waits in the queue.
    let first = post_photo(&mut alice, "first", BLUE).unwrap();
    assert_eq!(first["status"], "published");
    assert_eq!(first["moderation"]["explicit_check"], "jev");
    assert_eq!(first["moderation"]["ai_detection_deferred"], true);
    assert_eq!(
        first["moderation"]["sightengine_problem"],
        "quota_exhausted"
    );
    assert_eq!(st.calls(), 1);
    // The next post doesn't even ask: Sightengine failed moments ago.
    let second = post_photo(&mut alice, "second", BLUE).unwrap();
    assert_eq!(second["status"], "published");
    assert_eq!(st.calls(), 1, "paused after the failure");
    assert_eq!(
        s.count("SELECT count(*) FROM ai_recheck_queue WHERE status='pending' AND kind='post'"),
        2
    );
    // Safety checks keep running: Jev finds explicit nudity in the post's pictures.
    let pink = post_photo(&mut alice, "pink", PINK).unwrap();
    assert_eq!(pink["status"], "blocked");
    assert_eq!(pink["moderation"]["category"], "sexual");
    assert_eq!(pink["moderation"]["provider"], "jev");
    // A text-only post doesn't touch Sightengine at all.
    assert_eq!(
        alice.post("just words", "public", None).unwrap()["status"],
        "published"
    );

    // One urgent email for the outage, not one per post.
    let down = mails(&t, "provider_down");
    assert_eq!(down.len(), 1, "{down:?}");
    assert!(down[0]["subject"].as_str().unwrap().starts_with("URGENT"));
    assert!(down[0]["body"].as_str().unwrap().contains("recheck queue"));

    // While it is paused the worker doesn't call it either.
    s.maintain();
    assert_eq!(st.calls(), 1);

    // Sightengine is back: the worker checks the queue and labels both posts.
    st.set(OK);
    time_passes(&s);
    let run = s.maintain();
    assert_eq!(run["ai_rechecked"]["checked"], 2, "{run}");
    for post in [&first, &second] {
        let view = bob.get(&format!("/posts/{}", id(post))).unwrap();
        assert_eq!(view["labels"][0]["ai"], true, "{view}");
        assert_eq!(view["labels"][0]["rechecked"], true);
    }
    assert!(s.count("SELECT count(*) FROM outbox WHERE topic='post.updated'") >= 2);
    assert_eq!(
        s.json("SELECT to_json(ok) FROM provider_status WHERE provider='sightengine'"),
        json!(true)
    );
    // One recovery email with what the queue did, sent once.
    let back = mails(&t, "provider_recovered");
    assert_eq!(back.len(), 1, "{back:?}");
    assert_eq!(back[0]["counts"]["done"], 2);
    assert_eq!(back[0]["counts"]["ai"], 2);
    assert_eq!(back[0]["counts"]["pending"], 0);
    s.maintain();
    assert_eq!(mails(&t, "provider_recovered").len(), 1);

    // Healthy again: a new post is labelled up front in one request per picture.
    let calls = st.calls();
    let late = post_photo(&mut alice, "late", BLUE).unwrap();
    let view = bob.get(&format!("/posts/{}", id(&late))).unwrap();
    assert_eq!(view["labels"][0]["ai"], true, "{view}");
    assert_eq!(st.calls() - calls, 1, "nudity and genai in one request");
}

#[test]
fn server_errors_and_timeouts_fall_back_too_and_stale_items_are_dropped() {
    let st = stub();
    let t = token();
    let s = system(&st, &t);
    let mut alice = s.user("alice", true);

    st.set(DOWN);
    let a = post_photo(&mut alice, "on a 503", BLUE).unwrap();
    assert_eq!(a["status"], "published");
    assert_eq!(a["moderation"]["sightengine_problem"], "server_error");

    st.set(SLOW);
    time_passes(&s);
    // Media ready first: only posting itself is timed (Sightengine hangs for 10 s here).
    let media = photo(&mut alice, BLUE);
    let started = std::time::Instant::now();
    let b = alice
        .post_with_media("when slow", "public", None, &[media])
        .unwrap();
    assert_eq!(b["status"], "published");
    assert_eq!(b["moderation"]["sightengine_problem"], "timeout");
    assert!(
        started.elapsed() < std::time::Duration::from_secs(7),
        "the 1 s timeout, not Sightengine, decides how long posting waits: {:?}",
        started.elapsed()
    );
    // Still slow: the next post doesn't ask (and so doesn't wait) at all.
    let calls = st.calls();
    let c = post_photo(&mut alice, "still slow", BLUE).unwrap();
    assert_eq!(c["status"], "published");
    assert_eq!(st.calls(), calls, "paused: no second wait");

    // The worker backs off while it keeps failing.
    time_passes(&s);
    let run = s.maintain();
    assert_eq!(run["ai_rechecked"]["failed"], "timeout", "{run}");
    assert_eq!(
        s.count("SELECT count(*) FROM ai_recheck_queue WHERE status='pending' AND attempts=1 AND next_attempt_at>now()+interval '30 seconds'"),
        1
    );

    // A post deleted meanwhile needs no label: dropped, the others are checked.
    alice.delete_post(&id(&a)).unwrap();
    st.set(OK);
    time_passes(&s);
    let run = s.maintain();
    assert_eq!(run["ai_rechecked"]["checked"], 2, "{run}");
    assert_eq!(run["ai_rechecked"]["stale"], 1, "{run}");
    let back = mails(&t, "provider_recovered");
    assert_eq!(back.len(), 1);
    assert_eq!(back[0]["counts"]["stale"], 1);
}

#[test]
fn pictures_are_saved_during_an_outage_and_relabelled_later_and_csam_is_never_skipped() {
    let st = stub();
    let t = token();
    let s = system(&st, &t);
    let mut alice = s.user("alice", true);
    let me = id(&alice.account);

    // Public picture: saved with Jev's reading (no AI), its AI check queued.
    alice
        .set_profile_image("public", &png(480, 360, SKY), &png(1280, 960, SKY))
        .unwrap();
    assert_eq!(
        alice.profile_image_status("me").unwrap()["public"]["ai"],
        false
    );
    // Private picture: Jev decides up front (it is encrypted afterwards): nothing queued.
    let face = |w: u32, h: u32| {
        let img = image::RgbImage::from_fn(w, h, |x, y| {
            let (cx, cy) = (x as f64 / w as f64 - 0.5, y as f64 / h as f64 - 0.5);
            image::Rgb(if cx.abs() < 0.22 && cy.abs() < 0.22 {
                SKIN
            } else {
                SKY
            })
        });
        let mut out = std::io::Cursor::new(Vec::new());
        image::DynamicImage::ImageRgb8(img)
            .write_to(&mut out, image::ImageFormat::Jpeg)
            .unwrap();
        out.into_inner()
    };
    alice
        .set_private_profile_image_checked(&face(160, 160), &face(640, 640), &face(1280, 960))
        .unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM ai_recheck_queue WHERE kind='profile_image' AND target_id='{me}'"
        )),
        1
    );
    assert_eq!(
        s.json(&format!(
            "SELECT to_json(item) FROM ai_recheck_queue WHERE target_id='{me}'"
        )),
        json!("public")
    );

    // Known CSAM is still matched and refused while Sightengine is down (other accounts: a
    // match suspends the account).
    let pattern = socialhub_server::csam::test_pattern();
    let large = {
        let img = image::load_from_memory(&pattern).unwrap().resize_exact(
            512,
            512,
            image::imageops::FilterType::Nearest,
        );
        let mut out = std::io::Cursor::new(Vec::new());
        img.write_to(&mut out, image::ImageFormat::Png).unwrap();
        out.into_inner()
    };
    let mut carol = s.user("carol", true);
    fail(
        carol.set_profile_image("public", &pattern, &large),
        "image_not_allowed",
    );
    let mut bob = s.user("bob", true);
    let m = bob
        .prepare_media(&mut MemorySource(&large), "post", None, None)
        .unwrap();
    bob.upload_media(&m, &mut MemorySource(&large)).unwrap();
    fail(
        bob.post_with_media("look", "public", None, std::slice::from_ref(&m)),
        "media_not_allowed",
    );
    assert_eq!(s.count("SELECT count(*) FROM csam_reports"), 2);

    // Back: the stub calls the picture AI-generated; the public picture gets the label.
    st.set(OK);
    time_passes(&s);
    let run = s.maintain();
    assert_eq!(run["ai_rechecked"]["checked"], 1, "{run}");
    assert_eq!(
        alice.profile_image_status("me").unwrap()["public"]["ai"],
        true
    );
}

#[test]
fn attachment_safety_reuses_exact_renditions_for_the_same_owner() {
    let st = stub();
    st.set(OK);
    let s = system(&st, &token());
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);

    let initial = photo(&mut alice, BLUE);
    assert_eq!(alice.media_ai_check(&initial).unwrap()["ai"], true);
    assert_eq!(st.safety_calls.load(Ordering::SeqCst), 1);

    let identical = photo(&mut alice, BLUE);
    assert_ne!(initial["object_id"], identical["object_id"]);
    assert_eq!(alice.media_ai_check(&identical).unwrap()["ai"], true);
    assert_eq!(st.safety_calls.load(Ordering::SeqCst), 1);
    let posted = alice
        .post_with_media("By the canal", "public", None, &[identical])
        .unwrap();
    assert_eq!(posted["status"], "published");
    assert_eq!(st.safety_calls.load(Ordering::SeqCst), 1);

    let changed = photo(&mut alice, SKY);
    alice.media_ai_check(&changed).unwrap();
    assert_eq!(st.safety_calls.load(Ordering::SeqCst), 2);

    let other_owner = photo(&mut bob, BLUE);
    bob.media_ai_check(&other_owner).unwrap();
    assert_eq!(st.safety_calls.load(Ordering::SeqCst), 3);
}
