//! Plan quotas and the launch promo (docs/specs/subscriptions.md, owner decisions 23 Dec 2026):
//! Free accounts reply and join but publishing needs Plus (402 `plan_required`); new posts have
//! a daily cap per plan (public and private together, one post whatever its photos), replies
//! (`public_posts`, `private_posts`) have their own counters, public photos and videos share one
//! allowance in units (a photo 1, a video 5), private videos count only as private media, making
//! a private post public is checked and takes its public units then, uploads count bytes, storage
//! has a cap, events follow the plan's planning horizon, the first N email-verified signups get
//! Plus for a while and fall back to Free through the development clock, guests cannot post,
//! `SOCIALHUB_LIMITS` overrides change single numbers, and the migration to the new counters keeps
//! the running periods.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;
use socialhub_server::limits::{Limits, Window};

/// A server whose limits come from a `SOCIALHUB_LIMITS` JSON, as `Settings::from_env` reads it.
fn system(limits: &str) -> System {
    configured(limits, false)
}

/// Like `system`, with the deterministic moderation mock checking public content.
fn moderated(limits: &str) -> System {
    configured(limits, true)
}

fn configured(limits: &str, mock: bool) -> System {
    let limits: Limits = serde_json::from_str(limits).unwrap();
    let system = System::configured(move |s| {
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
        // Only the plan quotas are under test; the short-window post and comment limits stay
        // out of the way.
        s.limits.account.posts = Window::default();
        s.limits.account.comments = Window::default();
        s.anonymous_pow_bits = 0;
        if mock {
            s.moderation.provider = "mock".into();
        }
    });
    system.seed_space();
    system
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

/// Put an account on a paid plan, as a verified subscription would.
fn on_plan(s: &System, c: &Sdk, plan: &str) {
    s.sql(&format!(
        "UPDATE accounts SET plan='{plan}' WHERE id='{}'",
        id(&c.account)
    ));
}

fn shift_days(s: &System, days: i64) {
    s.state
        .clock_offset
        .store(days * 86_400, std::sync::atomic::Ordering::Relaxed);
}

fn used(q: &Value, metric: &str, period: &str) -> u64 {
    q["quotas"][metric][period]["used"].as_u64().unwrap()
}

#[test]
fn each_paid_tier_has_its_own_daily_new_post_cap_with_a_reset_time() {
    let s = system(r#"{"promo":{"slots":0}}"#);
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", false);
    let mut max = s.user("max", false);
    on_plan(&s, &bob, "pro");
    on_plan(&s, &max, "max");
    connect(&mut alice, &mut bob);

    let q = quota(&mut alice);
    assert_eq!(q["plan"], "plus");
    assert_eq!(q["publishes"], true);
    assert_eq!(q["enforced"], true);
    assert_eq!(q["quotas"]["posts"]["day"]["limit"], 10);
    assert!(
        q["quotas"]["posts"]["month"].is_null(),
        "no monthly post limit"
    );
    assert_eq!(q["quotas"]["public_posts"]["month"]["limit"], 400);
    assert_eq!(q["quotas"]["public_posts"]["day"]["limit"], 15);
    assert_eq!(q["quotas"]["private_posts"]["month"]["limit"], 1000);
    assert_eq!(q["quotas"]["public_media"]["month"]["limit"], 45);
    assert_eq!(q["quotas"]["public_media"]["day"]["limit"], 15);
    assert_eq!(q["quotas"]["private_media"]["month"]["limit"], 600);
    assert_eq!(q["units"], json!({"photo":1,"video":5}));
    for gone in ["videos", "video_minutes"] {
        assert!(q["quotas"].get(gone).is_none(), "{gone}");
    }
    assert_eq!(q["quotas"]["profile_checks"]["month"]["limit"], 4);
    assert_eq!(q["storage"]["limit"], 10u64 << 30);
    assert_eq!(q["event_days"], 92);
    assert_eq!(quota(&mut bob)["quotas"]["posts"]["day"]["limit"], 15);
    assert_eq!(quota(&mut max)["quotas"]["posts"]["day"]["limit"], 20);

    // Plus: ten new posts a day, public and private together; the eleventh is refused and
    // counted nowhere.
    for i in 0..10 {
        let audience = if i % 2 == 0 { "public" } else { "met" };
        alice.post(&format!("post {i}"), audience, None).unwrap();
    }
    fail(alice.post("eleven", "met", None), "429: quota_posts");
    fail(alice.post("eleven", "public", None), "429: quota_posts");
    assert_eq!(
        s.count("SELECT count(*) FROM posts WHERE payload->>'text'='eleven'"),
        0
    );
    let q = quota(&mut alice);
    assert_eq!(used(&q, "posts", "day"), 10);
    assert_eq!(q["quotas"]["posts"]["day"]["left"], 0);
    // Posts are not replies.
    assert_eq!(used(&q, "public_posts", "month"), 0);
    assert_eq!(used(&q, "private_posts", "month"), 0);

    // The day ends at the next UTC midnight.
    let reset = q["quotas"]["posts"]["day"]["resets_at"]
        .as_str()
        .unwrap()
        .to_owned();
    assert!(reset.contains("T00:00:00"), "{reset}");

    // Pro: fifteen.
    for i in 0..15 {
        bob.post(&format!("bob {i}"), "public", None).unwrap();
    }
    fail(bob.post("bob 15", "public", None), "quota_posts");

    // The next UTC day the cap is back.
    shift_days(&s, 1);
    assert_eq!(used(&quota(&mut alice), "posts", "day"), 0);
    alice.post("tomorrow", "public", None).unwrap();
}

#[test]
fn a_post_counts_once_and_replies_have_their_own_counters() {
    let s = system(
        r#"{"promo":{"slots":0},"quotas":{"plus":{"posts":{"day":2},"public_posts":{"day":2}}}}"#,
    );
    let mut carol = s.user("carol", true);
    let mut dave = s.user("dave", true);
    connect(&mut carol, &mut dave);

    // Four photos in one post: one post, four units.
    let photos: Vec<Value> = (0..4).map(|i| photo(&mut carol, 10 + i)).collect();
    let public = carol
        .post_with_media("four photos", "public", None, &photos)
        .unwrap();
    let q = quota(&mut carol);
    assert_eq!(used(&q, "posts", "day"), 1);
    assert_eq!(used(&q, "public_media", "day"), 4);
    let met = carol.post("for friends", "met", None).unwrap();
    fail(carol.post("a third", "public", None), "quota_posts");

    // Replies are no posts: they work after the day's posts are used up, and count apart.
    let (public, met) = (id(&public), id(&met));
    carol.post("reply one", "public", Some(&public)).unwrap();
    carol.post("reply two", "public", Some(&public)).unwrap();
    fail(
        carol.post("reply three", "public", Some(&public)),
        "quota_public_posts",
    );
    carol.post("a private reply", "met", Some(&met)).unwrap();
    dave.post("a friend's reply", "met", Some(&met)).unwrap();
    let q = quota(&mut carol);
    assert_eq!(used(&q, "posts", "day"), 2);
    assert_eq!(used(&q, "public_posts", "day"), 2);
    assert_eq!(used(&q, "public_posts", "month"), 2);
    assert_eq!(used(&q, "private_posts", "month"), 1);
    let q = quota(&mut dave);
    assert_eq!(used(&q, "private_posts", "month"), 1);
    assert_eq!(used(&q, "posts", "day"), 0);
}

#[test]
fn public_photos_and_videos_share_units_and_private_videos_count_as_media() {
    // Plus: 45 units a month, 15 a day.
    let s = system(r#"{"promo":{"slots":0}}"#);
    let mut erin = s.user("erin", true);
    let mut fay = s.user("fay", true);
    connect(&mut erin, &mut fay);

    // A photo is one unit, a video five.
    let p = photo(&mut erin, 10);
    erin.post_with_media("photo", "public", None, &[p]).unwrap();
    let v = video(&mut erin);
    erin.post_payload_counted(json!({"text":"clip","media":[v]}), "public", None, Some(2))
        .unwrap();
    let q = quota(&mut erin);
    assert_eq!(used(&q, "public_media", "day"), 6);
    assert_eq!(used(&q, "public_media", "month"), 6);
    // A post carries photos or one video. A second video is 11 units; a third would be 16, over
    // the day's fifteen; a photo still fits (12 of 15).
    let v = video(&mut erin);
    erin.post_payload_counted(
        json!({"text":"clip 2","media":[v]}),
        "public",
        None,
        Some(1),
    )
    .unwrap();
    let v = video(&mut erin);
    fail(
        erin.post_payload_counted(
            json!({"text":"clip 3","media":[v]}),
            "public",
            None,
            Some(1),
        ),
        "quota_public_media",
    );
    let p = photo(&mut erin, 20);
    erin.post_with_media("photo 2", "public", None, &[p])
        .unwrap();
    assert_eq!(used(&quota(&mut erin), "public_media", "day"), 12);
    // A text-only public post still works.
    erin.post("words only", "public", None).unwrap();

    // A private video is one private item, nothing public, and however long it says it is.
    let v = video(&mut fay);
    fay.post_payload_counted(
        json!({"text":"for friends","media":[v]}),
        "met",
        None,
        Some(3),
    )
    .unwrap();
    let q = quota(&mut fay);
    assert_eq!(used(&q, "private_media", "day"), 1);
    assert_eq!(used(&q, "public_media", "month"), 0);
    assert_eq!(used(&q, "posts", "day"), 1);

    // The month's units (no clock shift: a month end would reset them): eight here, so a
    // video and three photos fit and one more photo does not.
    let s =
        system(r#"{"promo":{"slots":0},"quotas":{"plus":{"public_media":{"month":8,"day":50}}}}"#);
    let mut gus = s.user("gus", true);
    let v = video(&mut gus);
    gus.post_payload_counted(json!({"text":"clip","media":[v]}), "public", None, Some(1))
        .unwrap();
    let three: Vec<Value> = (0..3).map(|i| photo(&mut gus, 50 + i)).collect();
    gus.post_with_media("three", "public", None, &three)
        .unwrap();
    let p = photo(&mut gus, 60);
    fail(
        gus.post_with_media("one more", "public", None, &[p]),
        "quota_public_media",
    );
    assert_eq!(used(&quota(&mut gus), "public_media", "month"), 8);
}

#[test]
fn private_media_and_upload_bytes_are_counted() {
    let s = system(
        r#"{"quotas":{"plus":{"private_media":{"day":3},"upload_bytes":{"month":200000}}},"promo":{"slots":0}}"#,
    );
    let mut carol = s.user("carol", true);
    let mut dave = s.user("dave", true);
    connect(&mut carol, &mut dave);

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
    assert!(body["resets_at"].as_str().unwrap().contains("T00:00:00"));
    assert_eq!(
        quota(&mut dave)["quotas"]["upload_bytes"]["month"]["used"],
        120_000
    );
}

#[test]
fn making_a_private_post_public_is_checked_and_takes_its_units_then() {
    let s = moderated(r#"{"promo":{"slots":0},"quotas":{"plus":{"public_media":{"day":4}}}}"#);
    let mut gina = s.user("gina", true);
    let mut hal = s.user("hal", true);
    connect(&mut gina, &mut hal);

    // Private with two photos: no public units yet.
    let photos: Vec<Value> = (0..2).map(|i| photo(&mut gina, 70 + i)).collect();
    let post = id(&gina
        .post_with_media("Workshop evening", "met", None, &photos)
        .unwrap());
    let q = quota(&mut gina);
    assert_eq!(used(&q, "public_media", "day"), 0);
    assert_eq!(used(&q, "private_media", "day"), 2);
    assert_eq!(used(&q, "posts", "day"), 1);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id='{post}' AND visibility='private'"
        )),
        1
    );

    // Made public: checked, and its photos take public units now; it is no new post.
    let r = gina.change_post_audience(&post, "public").unwrap();
    assert_eq!(r["status"], "published");
    assert_eq!(r["visibility"], "public");
    let q = quota(&mut gina);
    assert_eq!(used(&q, "public_media", "day"), 2);
    assert_eq!(used(&q, "posts", "day"), 1);
    assert_eq!(used(&q, "public_posts", "month"), 0);

    // Over the public units: refused, and the post stays private.
    let photos: Vec<Value> = (0..3).map(|i| photo(&mut gina, 80 + i)).collect();
    let other = id(&gina
        .post_with_media("Three more", "met", None, &photos)
        .unwrap());
    fail(
        gina.change_post_audience(&other, "public"),
        "quota_public_media",
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id='{other}' AND visibility='private'"
        )),
        1
    );
    assert_eq!(used(&quota(&mut gina), "public_media", "day"), 2);

    // A post the check blocks does not become public either.
    let bad = id(&gina.post("I know where you live.", "met", None).unwrap());
    let r = gina.change_post_audience(&bad, "public").unwrap();
    assert_eq!(r["status"], "blocked");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id='{bad}' AND visibility='private'"
        )),
        1
    );
}

#[test]
fn the_migration_moves_root_posts_out_of_the_reply_counters_of_the_running_periods() {
    let s = system(r#"{"promo":{"slots":0}}"#);
    let mut kai = s.user("kai", true);
    let mut lou = s.user("lou", true);
    connect(&mut kai, &mut lou);
    let kai_id = id(&kai.account);
    let lou_id = id(&lou.account);
    kai.post("one", "public", None).unwrap();
    kai.post("two", "public", None).unwrap();
    kai.post("three", "met", None).unwrap();
    let theirs = id(&lou.post("ask me", "public", None).unwrap());
    kai.post("a reply", "public", Some(&theirs)).unwrap();

    // The counters as the old rules left them: root posts and replies together in
    // public_posts / private_posts, no `posts`, and the dropped video counters.
    s.sql(&format!(
        "UPDATE quota_usage SET used=3 WHERE account_id='{kai_id}' AND metric='public_posts';
         INSERT INTO quota_usage(account_id,metric,period,period_start,used)
           SELECT account_id,'private_posts',period,period_start,1 FROM quota_usage
           WHERE account_id='{kai_id}' AND metric='public_posts';
         INSERT INTO quota_usage(account_id,metric,period,period_start,used)
           VALUES('{kai_id}','public_posts','m','2020-01-01',50),
                 ('{kai_id}','videos','m',(now() AT TIME ZONE 'UTC')::date,2);
         DELETE FROM quota_usage WHERE metric='posts';"
    ));
    s.sql(include_str!("../migrations/0137_quota_posts.sql"));

    let row = |who: &str, metric: &str, period: &str| {
        s.count(&format!(
            "SELECT COALESCE(sum(used),0)::bigint FROM quota_usage WHERE account_id='{who}' AND metric='{metric}'
               AND period='{period}' AND period_start > '2020-01-01'"
        ))
    };
    // Kai: two public root posts out of public_posts (the reply stays), the met one out of
    // private_posts; today's three root posts in `posts`.
    assert_eq!(row(&kai_id, "public_posts", "m"), 1);
    assert_eq!(row(&kai_id, "public_posts", "d"), 1);
    assert_eq!(row(&kai_id, "private_posts", "m"), 0);
    assert_eq!(row(&kai_id, "private_posts", "d"), 0);
    assert_eq!(row(&kai_id, "posts", "d"), 3);
    assert_eq!(row(&lou_id, "posts", "d"), 1);
    // Finished months stay; the video counters are gone.
    assert_eq!(
        s.count(&format!(
            "SELECT used FROM quota_usage WHERE account_id='{kai_id}' AND period_start='2020-01-01'"
        )),
        50
    );
    assert_eq!(
        s.count("SELECT count(*) FROM quota_usage WHERE metric IN ('videos','video_minutes')"),
        0
    );
    let q = quota(&mut kai);
    assert_eq!(used(&q, "posts", "day"), 3);
    assert_eq!(used(&q, "public_posts", "month"), 1);
    assert_eq!(q["quotas"]["posts"]["day"]["left"], 7);
}

#[test]
fn the_migration_moves_a_waiting_scheduled_post_to_the_posts_count_of_its_day() {
    let s = system(r#"{"promo":{"slots":0}}"#);
    let mut mia = s.user("mia", true);
    let mia_id = id(&mia.account);
    let later = id(&mia.post("later", "public", None).unwrap());
    // As 0136 left it: waiting for a day three days ahead, booked as public_posts there.
    s.sql(&format!(
        "UPDATE posts SET status='scheduled', scheduled_at=now() + interval '3 days' WHERE id='{later}';
         DELETE FROM quota_usage WHERE account_id='{mia_id}';
         DELETE FROM scheduled_post_charges WHERE post_id='{later}';
         INSERT INTO quota_usage(account_id,metric,period,period_start,used) VALUES
           ('{mia_id}','public_posts','d',(now() AT TIME ZONE 'UTC')::date + 3,1),
           ('{mia_id}','public_posts','m','2099-01-01',1),
           ('{mia_id}','videos','d',(now() AT TIME ZONE 'UTC')::date + 3,1);
         INSERT INTO scheduled_post_charges(post_id,account_id,metric,period,period_start,amount) VALUES
           ('{later}','{mia_id}','public_posts','d',(now() AT TIME ZONE 'UTC')::date + 3,1),
           ('{later}','{mia_id}','public_posts','m','2099-01-01',1),
           ('{later}','{mia_id}','videos','d',(now() AT TIME ZONE 'UTC')::date + 3,1);"
    ));
    s.sql(include_str!("../migrations/0137_quota_posts.sql"));

    let usage = |metric: &str, period: &str, start: &str| {
        s.count(&format!(
            "SELECT COALESCE(sum(used),0)::bigint FROM quota_usage WHERE account_id='{mia_id}'
               AND metric='{metric}' AND period='{period}' AND period_start={start}"
        ))
    };
    let ahead = "(now() AT TIME ZONE 'UTC')::date + 3";
    let today = "(now() AT TIME ZONE 'UTC')::date";
    // Its day and month keep the post, now as `posts`; the reply counters give it back.
    assert_eq!(usage("posts", "d", ahead), 1);
    assert_eq!(usage("public_posts", "d", ahead), 0);
    assert_eq!(usage("posts", "m", "'2099-01-01'"), 1);
    assert_eq!(usage("public_posts", "m", "'2099-01-01'"), 0);
    // Not counted today as well.
    assert_eq!(usage("posts", "d", today), 0);
    // Moving or deleting it gives back `posts`; its video charge is gone.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM scheduled_post_charges WHERE post_id='{later}' AND metric='posts'"
        )),
        2
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM scheduled_post_charges WHERE post_id='{later}' AND metric<>'posts'"
        )),
        0
    );
}

#[test]
fn the_first_signups_get_plus_for_a_month_then_fall_back_to_free() {
    let s =
        system(r#"{"quotas":{"plus":{"public_posts":{"day":2}}},"promo":{"slots":2,"days":30}}"#);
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
    // Only the account id and four times are stored (granted, expires, welcomed, reminded).
    assert_eq!(
        s.count("SELECT count(*) FROM information_schema.columns WHERE table_schema=current_schema() AND table_name='promo_grants'"),
        5
    );
    // The welcome note shows once, on any device.
    assert_eq!(alice.get("/me/billing").unwrap()["welcome"], true);
    alice
        .post_json("/me/billing/welcome-seen", json!({}))
        .unwrap();
    assert_eq!(alice.get("/me/billing").unwrap()["welcome"], false);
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
    // Without the promo, Free cannot publish.
    fail(carol.post("one", "public", None), "402: plan_required");

    // 23 days later: one reminder email, about a week before the end (worker).
    shift_days(&s, 23);
    assert_eq!(s.maintain()["billing"]["promo_reminders"], 2);
    assert_eq!(
        s.count("SELECT count(*) FROM promo_grants WHERE reminded_at IS NOT NULL"),
        2
    );
    assert_eq!(alice.get("/me/billing").unwrap()["promo_ending"], true);
    assert_eq!(s.maintain()["billing"]["promo_reminders"], 0);

    // 31 days later the promo is over: back to Free with no charge, nothing deleted, and the
    // billing page offers Plus at the normal price.
    shift_days(&s, 31);
    let q = quota(&mut alice);
    assert_eq!(q["plan"], "free");
    assert_eq!(q["publishes"], false);
    assert!(q["promo_until"].is_null());
    fail(alice.post("three", "public", None), "402: plan_required");
    assert_eq!(
        s.count("SELECT count(*) FROM posts WHERE payload->>'text' IN ('one','two')"),
        2
    );
    assert_eq!(alice.get("/me/billing").unwrap()["offer"]["plan"], "plus");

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
        r#"{"quotas":{"enabled":false,"plus":{"posts":{"day":12}}},"promo":{"slots":250,"days":14}}"#,
    )
    .unwrap();
    let d = Limits::default();
    assert!(!l.quotas.enabled);
    assert_eq!(l.quotas.plus.posts.day, Some(12));
    assert_eq!(l.quotas.plus.posts.month, None);
    assert_eq!(l.quotas.plus.public_posts, d.quotas.plus.public_posts);
    assert_eq!(l.quotas.free, d.quotas.free);
    assert_eq!((l.promo.slots, l.promo.days), (250, 14));
    assert_eq!(l.account, d.account);
    // A configuration from before the change (separate video allowances) still loads.
    let old: Limits = serde_json::from_str(
        r#"{"quotas":{"plus":{"video_minutes":{"month":45},"videos":{"day":1}}}}"#,
    )
    .unwrap();
    assert_eq!(old.quotas.plus, d.quotas.plus);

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
fn post_text_is_limited_to_2200_characters() {
    let s = system(r#"{"promo":{"slots":0}}"#);
    let mut gina = s.user("gina", true);
    let ok = "a".repeat(2200);
    gina.post(&ok, "public", None).unwrap();
    gina.post(&ok, "met", None).unwrap();
    let long = "a".repeat(2201);
    fail(gina.post(&long, "public", None), "post_text_too_long");
    fail(gina.post(&long, "met", None), "post_text_too_long");
}

#[test]
fn free_accounts_reply_and_join_but_publishing_needs_plus() {
    let s = system(r#"{"promo":{"slots":0}}"#);
    let mut hana = s.user("hana", false);
    let mut ivan = s.user("ivan", true);
    connect(&mut hana, &mut ivan);
    let q = quota(&mut hana);
    assert_eq!(
        (q["plan"].as_str(), q["publishes"].as_bool()),
        (Some("free"), Some(false))
    );

    // Root posts of any audience, events, projects and communities: 402 plan_required.
    fail(hana.post("hello", "public", None), "402: plan_required");
    fail(hana.post("hello", "met", None), "402: plan_required");
    let r = hana.item_write("event", json!({"title":"Picnic","text":"Bring food.","starts_at":(chrono::Utc::now() + chrono::Duration::days(3)).to_rfc3339(),"ends_at":(chrono::Utc::now() + chrono::Duration::days(3) + chrono::Duration::hours(2)).to_rfc3339(),"timezone":"Europe/Berlin","place":{"space_id":SPACE,"address":"Tempelhofer Feld, Berlin","lat_e6":52_473_000,"lon_e6":13_401_000},"interests":["picnics"]}), "public", &[], None);
    fail(r, "402: plan_required");
    fail(
        hana.post_json(
            "/communities",
            json!({"id": uuid::Uuid::new_v4().to_string(), "title": "Repairs"}),
        ),
        "402: plan_required",
    );
    // Replying to someone's post stays free (replies are text only).
    let post = ivan.post("ask me anything", "public", None).unwrap();
    let parent = post["id"].as_str().unwrap().to_owned();
    hana.post("a reply", "public", Some(&parent)).unwrap();
    // The upload-time AI check is part of publishing too.
    let p = photo(&mut hana, 6);
    fail(
        hana.post_json("/media/ai-check", json!({"manifest": p})),
        "402: plan_required",
    );
    // Free keeps its reply limits: 100 public replies a month (10 a day), 300 private ones;
    // no new posts and no media.
    let q = quota(&mut hana);
    assert_eq!(q["quotas"]["public_posts"]["month"]["limit"], 100);
    assert_eq!(q["quotas"]["public_posts"]["day"]["limit"], 10);
    assert_eq!(q["quotas"]["private_posts"]["month"]["limit"], 300);
    assert_eq!(q["quotas"]["public_media"]["month"]["limit"], 0);
    assert!(q["quotas"]["posts"]["day"].is_null());
    assert_eq!(q["quotas"]["public_posts"]["month"]["used"], 1);
    // Subscribing (or the promo) unlocks it; the earlier refusals counted nothing.
    on_plan(&s, &hana, "plus");
    hana.post("hello again", "public", None).unwrap();
    let q = quota(&mut hana);
    assert_eq!(q["quotas"]["public_posts"]["month"]["used"], 1);
    assert_eq!(q["quotas"]["posts"]["day"]["used"], 1);
}

#[test]
fn events_follow_the_plans_planning_horizon_and_do_not_count_as_posts() {
    let s = system(r#"{"promo":{"slots":0},"quotas":{"plus":{"posts":{"day":1}}}}"#);
    let mut jan = s.user("jan", true);
    let event = |days: i64| {
        let start = chrono::Utc::now() + chrono::Duration::days(days);
        json!({"title":"Picnic","text":"Bring food.","starts_at":start.to_rfc3339(),
            "ends_at":(start + chrono::Duration::hours(2)).to_rfc3339(),"timezone":"Europe/Berlin",
            "place":{"space_id":SPACE,"address":"Tempelhofer Feld, Berlin","lat_e6":52_473_000,"lon_e6":13_401_000},
            "interests":["picnics"]})
    };
    // Plus plans 92 days ahead.
    let r = jan.item_write("event", event(120), "public", &[], None);
    let e = r.unwrap_err().to_string();
    assert!(e.contains("402") && e.contains("plan_horizon"), "{e}");
    // Events are not posts: two on a day with one public post allowed.
    jan.item_write("event", event(10), "public", &[], None)
        .unwrap();
    jan.item_write("event", event(11), "public", &[], None)
        .unwrap();
    jan.post("still one post", "public", None).unwrap();
    fail(jan.post("a second post", "public", None), "quota_posts");
    // Pro and Max plan a year ahead.
    on_plan(&s, &jan, "pro");
    jan.item_write("event", event(300), "public", &[], None)
        .unwrap();
}

#[test]
fn storage_has_a_cap_and_ai_checked_media_count_once() {
    let s = system(
        r#"{"promo":{"slots":0},"quotas":{"plus":{"storage_bytes":300000,"public_media":{"day":2}}}}"#,
    );
    let mut kim = s.user("kim", true);
    let create = |c: &mut Sdk, size: u64| {
        c.post_json(
            "/media",
            json!({"id": uuid::Uuid::new_v4().to_string(), "purpose": "post", "size": size, "chunk_count": 1}),
        )
    };
    create(&mut kim, 200_000).unwrap();
    fail(create(&mut kim, 200_000), "429: quota_storage");
    assert_eq!(quota(&mut kim)["storage"]["used"], 200_000);
    // Expired objects free their space.
    s.sql(&format!(
        "UPDATE media_objects SET status='expired' WHERE owner_id='{}'",
        id(&kim.account)
    ));
    create(&mut kim, 200_000).unwrap();

    // An AI pre-check takes the photo from the quota at once; checking again or posting the
    // same photo does not count it a second time.
    let s = system(r#"{"promo":{"slots":0},"quotas":{"plus":{"public_media":{"day":2}}}}"#);
    let mut lea = s.user("lea", true);
    let p = photo(&mut lea, 7);
    lea.post_json("/media/ai-check", json!({"manifest": p.clone()}))
        .unwrap();
    lea.post_json("/media/ai-check", json!({"manifest": p.clone()}))
        .unwrap();
    assert_eq!(quota(&mut lea)["quotas"]["public_media"]["day"]["used"], 1);
    lea.post_with_media("checked", "public", None, &[p])
        .unwrap();
    assert_eq!(quota(&mut lea)["quotas"]["public_media"]["day"]["used"], 1);
    let p = photo(&mut lea, 8);
    lea.post_with_media("unchecked", "public", None, &[p])
        .unwrap();
    assert_eq!(quota(&mut lea)["quotas"]["public_media"]["day"]["used"], 2);
}
