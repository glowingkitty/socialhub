//! Plan quotas and the launch promo (docs/specs/subscriptions.md): each tier hits its own
//! monthly and daily caps with a friendly error code and reset time, public photos count in
//! units, videos have their own allowance, uploads count bytes, the first N email-verified signups get Plus
//! for a while and fall back to Free through the development clock, guests cannot post, and
//! `SOCIALHUB_LIMITS` overrides change single numbers.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;
use socialhub_server::limits::{Limits, Window};

/// A server whose limits come from a `SOCIALHUB_LIMITS` JSON, as `Settings::from_env` reads it.
fn system(limits: &str) -> System {
    let limits: Limits = serde_json::from_str(limits).unwrap();
    System::configured(move |s| {
        // Only the given limits replace the harness's: keep its namespace and its per-address
        // signup, proof-of-work spike and lookup settings (off), which count on the wall clock and
        // are tested in tests/rate_limits.rs. Otherwise the default 3 signups a minute refuses a
        // test's fourth account whenever all four fall in one minute (shift_days moves only the
        // development clock).
        let harness = std::mem::replace(&mut s.limits, limits);
        s.limits.namespace = harness.namespace;
        s.limits.signups_per_ip = harness.signups_per_ip;
        s.limits.guest_pow = harness.guest_pow;
        s.limits.lookups = harness.lookups;
        // Only the plan quotas are under test; the short-window post limit stays out of the way.
        s.limits.account.posts = Window::default();
        s.anonymous_pow_bits = 0;
    })
}

fn png(w: u32, h: u32, rgb: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(w, h, image::Rgb(rgb))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

fn upload(c: &mut Sdk, bytes: &[u8]) -> Value {
    let m = c
        .prepare_media(&mut MemorySource(bytes), "post", None, None)
        .unwrap();
    c.upload_media(&m, &mut MemorySource(bytes)).unwrap();
    m
}

fn photo(c: &mut Sdk, shade: u8) -> Value {
    upload(c, &png(64, 48, [shade, 90, 160]))
}

fn video(c: &mut Sdk) -> Value {
    let mp4: Vec<u8> = [b"\0\0\0\x18ftypmp42".as_slice(), &[0u8; 4096]].concat();
    let mut v = upload(c, &mp4);
    c.add_preview(&mut v, &png(48, 27, [20, 20, 20])).unwrap();
    v
}

fn quota(c: &mut Sdk) -> Value {
    c.post_quota().unwrap()
}

fn shift_days(s: &System, days: i64) {
    s.state
        .clock_offset
        .store(days * 86_400, std::sync::atomic::Ordering::Relaxed);
}

#[test]
fn each_tier_hits_its_own_post_limits_with_a_reset_time() {
    let s = system(
        r#"{"quotas":{"free":{"public_posts":{"day":2},"private_posts":{"month":3}},
            "plus":{"public_posts":{"day":3}}},"promo":{"slots":0}}"#,
    );
    let mut alice = s.user("alice", false);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);

    let q = quota(&mut alice);
    assert_eq!(q["plan"], "free");
    assert_eq!(q["enforced"], true);
    assert_eq!(q["quotas"]["public_posts"]["day"]["limit"], 2);
    assert_eq!(q["quotas"]["public_posts"]["month"]["limit"], 100);
    assert_eq!(q["quotas"]["public_media"]["month"]["limit"], 20);
    assert_eq!(q["units"], json!({"photo":1,"video":0}));
    assert_eq!(q["quotas"]["videos"]["month"]["limit"], 2);

    // Free: two public posts a day here; the third is refused, counted nowhere.
    alice.post("one", "public", None).unwrap();
    alice.post("two", "public", None).unwrap();
    fail(
        alice.post("three", "public", None),
        "429: quota_public_posts",
    );
    let q = quota(&mut alice);
    assert_eq!(q["quotas"]["public_posts"]["day"]["left"], 0);
    assert_eq!(q["quotas"]["public_posts"]["month"]["used"], 2);
    assert_eq!(
        s.count("SELECT count(*) FROM posts WHERE payload->>'text'='three'"),
        0
    );

    // The daily cap resets at the next UTC midnight.
    let reset = q["quotas"]["public_posts"]["day"]["resets_at"]
        .as_str()
        .unwrap()
        .to_owned();
    assert!(reset.contains("T00:00:00"), "{reset}");

    // Private posts have their own monthly cap.
    for i in 0..3 {
        alice.post(&format!("met {i}"), "met", None).unwrap();
    }
    fail(alice.post("met 3", "met", None), "429: quota_private_posts");

    // Plus (the `basic` fixture plan is an alias): three public posts a day.
    assert_eq!(quota(&mut bob)["plan"], "plus");
    for i in 0..3 {
        bob.post(&format!("bob {i}"), "public", None).unwrap();
    }
    fail(bob.post("bob 3", "public", None), "quota_public_posts");

    // The next UTC day the daily cap is back; the monthly count goes on.
    shift_days(&s, 1);
    let q = quota(&mut alice);
    assert_eq!(q["quotas"]["public_posts"]["day"]["used"], 0);
    alice.post("tomorrow", "public", None).unwrap();
}

#[test]
fn media_units_video_minutes_and_upload_bytes_are_counted() {
    let s = system(
        r#"{"quotas":{"free":{"public_media":{"day":6},"private_media":{"day":3},"videos":{"day":5,"month":5},
            "video_minutes":{"month":3},"upload_bytes":{"month":200000}}},"promo":{"slots":0}}"#,
    );
    let mut carol = s.user("carol", false);
    let mut dave = s.user("dave", false);
    connect(&mut carol, &mut dave);

    // A photo is one unit; a video takes none (it counts in `videos`).
    let p = photo(&mut carol, 10);
    carol
        .post_with_media("photo", "public", None, &[p])
        .unwrap();
    let v = video(&mut carol);
    carol
        .post_payload_counted(json!({"text":"clip","media":[v]}), "public", None, Some(2))
        .unwrap();
    let q = quota(&mut carol);
    assert_eq!(q["quotas"]["public_media"]["day"]["used"], 1);
    assert_eq!(q["quotas"]["videos"]["day"]["used"], 1);
    assert_eq!(q["quotas"]["video_minutes"]["month"]["used"], 2);
    let six: Vec<Value> = (0..6).map(|i| photo(&mut carol, 30 + i)).collect();
    fail(
        carol.post_with_media("six more", "public", None, &six),
        "quota_public_media",
    );
    // A text-only public post still works.
    carol.post("words only", "public", None).unwrap();

    // Private media are items: four photos are over a cap of three a day.
    let items: Vec<Value> = (0..4).map(|i| photo(&mut carol, 40 + i)).collect();
    fail(
        carol.post_with_media("four photos", "met", None, &items),
        "quota_private_media",
    );
    carol
        .post_with_media("two photos", "met", None, &items[..2])
        .unwrap();
    assert_eq!(
        quota(&mut carol)["quotas"]["private_media"]["day"]["used"],
        2
    );

    // Video minutes count public and private videos (a declared 2 with 1 left; the item fits).
    let v = video(&mut carol);
    fail(
        carol.post_payload_counted(json!({"text":"long","media":[v]}), "met", None, Some(2)),
        "quota_video_minutes",
    );

    // Upload bytes: every encrypted object counts when it is created.
    let used = quota(&mut dave)["quotas"]["upload_bytes"]["month"]["used"]
        .as_u64()
        .unwrap();
    assert_eq!(used, 0);
    let create = |c: &mut Sdk, size: u64| {
        c.post_json(
            "/media",
            json!({"id": uuid::Uuid::new_v4().to_string(), "purpose": "post", "size": size, "chunk_count": 1}),
        )
    };
    create(&mut dave, 120_000).unwrap();
    fail(create(&mut dave, 120_000), "quota_upload_bytes");
    // The refusal names the period, the limit, what is left and when it resets.
    let token = dave.token.as_str().unwrap().to_owned();
    let r = s.request(
        "POST",
        "/media",
        Some(&token),
        json!({"id": uuid::Uuid::new_v4().to_string(), "purpose": "post", "size": 120_000, "chunk_count": 1}),
    );
    assert_eq!(r.status(), 429);
    assert!(r.headers().get("retry-after").is_some());
    let body: Value = r.json().unwrap();
    assert_eq!(body["detail"], "quota_upload_bytes");
    assert_eq!(body["period"], "month");
    assert_eq!(body["limit"], 200_000);
    assert_eq!(body["left"], 80_000);
    assert!(body["resets_at"].as_str().unwrap().contains("-01T00:00:00"));
    assert_eq!(
        quota(&mut dave)["quotas"]["upload_bytes"]["month"]["used"],
        120_000
    );
}

#[test]
fn the_first_signups_get_plus_for_a_month_then_fall_back_to_free() {
    let s = system(
        r#"{"quotas":{"free":{"public_posts":{"day":1}},"plus":{"public_posts":{"day":2}}},
            "promo":{"slots":2,"days":30}}"#,
    );
    let mut alice = s.user("alice", false);
    // A guest who signs up later also verifies an email: the second slot.
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("cli").unwrap();
    let address = email(&s, "guest");
    let (verification, code) = email_code(&mut guest, &address);
    guest
        .upgrade_anonymous(&address, "guest", &verification, &code)
        .unwrap();
    let mut carol = s.user("carol", false);

    assert_eq!(s.count("SELECT count(*) FROM promo_grants"), 2);
    assert_eq!(
        s.count("SELECT granted::bigint FROM promo_counters WHERE name='launch'"),
        2
    );
    // Only the account id and two times are stored.
    assert_eq!(
        s.count("SELECT count(*) FROM information_schema.columns WHERE table_schema=current_schema() AND table_name='promo_grants'"),
        3
    );
    let q = quota(&mut alice);
    assert_eq!(q["plan"], "plus");
    assert_eq!(q["own_plan"], "free");
    assert!(q["promo_until"].is_string());
    assert_eq!(quota(&mut guest)["plan"], "plus");
    let q = quota(&mut carol);
    assert_eq!(q["plan"], "free");
    assert!(q["promo_until"].is_null());

    alice.post("one", "public", None).unwrap();
    alice.post("two", "public", None).unwrap();
    carol.post("one", "public", None).unwrap();
    fail(carol.post("two", "public", None), "quota_public_posts");

    // 31 days later the promo is over: back to Free, nothing deleted.
    shift_days(&s, 31);
    let q = quota(&mut alice);
    assert_eq!(q["plan"], "free");
    assert!(q["promo_until"].is_null());
    alice.post("three", "public", None).unwrap();
    fail(alice.post("four", "public", None), "quota_public_posts");
    assert_eq!(
        s.count("SELECT count(*) FROM posts WHERE payload->>'text' IN ('one','two')"),
        3
    );

    // Deleting a promo account does not free its slot.
    s.sql(&format!(
        "DELETE FROM promo_grants WHERE account_id='{}'",
        id(&alice.account)
    ));
    let mut erin = s.user("erin", false);
    assert_eq!(quota(&mut erin)["plan"], "free");
}

#[test]
fn guests_cannot_post_upload_or_have_a_quota() {
    let s = system(r#"{"promo":{"slots":5}}"#);
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("cli").unwrap();
    fail(guest.post("hello", "public", None), "account_required");
    fail(guest.post_quota(), "account_required");
    fail(
        guest.post_json(
            "/media",
            json!({"id": uuid::Uuid::new_v4().to_string(), "purpose": "post", "size": 1000, "chunk_count": 1}),
        ),
        "account_required",
    );
    // A guest is not an email-verified signup: no promo slot is used.
    assert_eq!(s.count("SELECT count(*) FROM promo_grants"), 0);
}

#[test]
fn limits_json_overrides_single_numbers_and_the_test_stack_still_parses() {
    let l: Limits = serde_json::from_str(
        r#"{"quotas":{"enabled":false,"plus":{"video_minutes":{"month":45}}},"promo":{"slots":250,"days":14}}"#,
    )
    .unwrap();
    let d = Limits::default();
    assert!(!l.quotas.enabled);
    assert_eq!(l.quotas.plus.video_minutes.month, Some(45));
    assert_eq!(l.quotas.plus.public_posts, d.quotas.plus.public_posts);
    assert_eq!(l.quotas.free, d.quotas.free);
    assert_eq!((l.promo.slots, l.promo.days), (250, 14));
    assert_eq!(l.account, d.account);

    // The seeded E2B web stack relaxes the post limits and the plan quotas.
    let script = std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../scripts/e2b/web-stack.sh"),
    )
    .unwrap();
    let line = script
        .lines()
        .find(|l| l.contains("SOCIALHUB_LIMITS="))
        .unwrap();
    let json = line.split_once("SOCIALHUB_LIMITS='").unwrap().1;
    let json = json.trim_end().trim_end_matches('\'');
    let stack: Limits = serde_json::from_str(json).unwrap();
    assert_eq!(stack.account.posts, Window::default());
    assert!(!stack.quotas.enabled);
    assert_eq!(stack.quotas.free, d.quotas.free);
}

#[test]
fn videos_have_their_own_allowance_and_a_full_day_of_photos_does_not_block_them() {
    // Free: 2 videos a month, 1 a day (docs/specs/subscriptions.md), photos 5 units a day.
    let s = system(r#"{"promo":{"slots":0}}"#);
    let mut erin = s.user("erin", false);
    let photos: Vec<Value> = (0..5).map(|i| photo(&mut erin, 60 + i)).collect();
    erin.post_with_media("five photos", "public", None, &photos)
        .unwrap();
    assert_eq!(quota(&mut erin)["quotas"]["public_media"]["day"]["left"], 0);
    // The "5 of 5" report: a video still fits, in its own allowance.
    let v = video(&mut erin);
    erin.post_payload_counted(json!({"text":"clip","media":[v]}), "public", None, Some(1))
        .unwrap();
    // One video a day on Free; a private one counts too (the core declares it).
    let v = video(&mut erin);
    fail(
        erin.post_payload_counted(json!({"text":"clip 2","media":[v]}), "met", None, Some(1)),
        "quota_videos",
    );
    let q = quota(&mut erin);
    assert_eq!(q["quotas"]["videos"]["day"]["used"], 1);
    assert_eq!(q["quotas"]["videos"]["month"]["limit"], 2);

    // The month's allowance (no clock shift: a month end would reset it).
    let s = system(r#"{"promo":{"slots":0},"quotas":{"free":{"videos":{"month":2,"day":5}}}}"#);
    let mut fay = s.user("fay", false);
    for (text, audience) in [("one", "met"), ("two", "public")] {
        let v = video(&mut fay);
        fay.post_payload_counted(json!({"text":text,"media":[v]}), audience, None, Some(1))
            .unwrap();
    }
    let v = video(&mut fay);
    fail(
        fay.post_payload_counted(json!({"text":"three","media":[v]}), "met", None, Some(1)),
        "quota_videos",
    );
    assert_eq!(quota(&mut fay)["quotas"]["videos"]["month"]["used"], 2);
}

#[test]
fn post_text_is_limited_to_2200_characters() {
    let s = system(r#"{"promo":{"slots":0}}"#);
    let mut gina = s.user("gina", false);
    let ok = "a".repeat(2200);
    gina.post(&ok, "public", None).unwrap();
    gina.post(&ok, "met", None).unwrap();
    let long = "a".repeat(2201);
    fail(gina.post(&long, "public", None), "post_text_too_long");
    fail(gina.post(&long, "met", None), "post_text_too_long");
}
