//! Real posting end to end (docs/specs/posting.md): two and three people connect, met and
//! close-friends posts reach exactly their audience, close friends stay private from the
//! server, removal and demotion rotate keys, newcomers after a rotation, history for a newly
//! promoted friend, deletion, public moderation (text and images), reports, author pages and
//! the post rate limit. The moderation provider is the deterministic mock.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn feed_texts(c: &mut Sdk) -> Vec<String> {
    c.feed_page(None, 100).unwrap()["posts"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|p| p["body_access"] == "available")
        .map(|p| p["text"].as_str().unwrap().to_owned())
        .collect()
}

/// A generated image (never external media): solid colour, `w`×`h`.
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

#[test]
fn signed_out_public_posts_deliver_location_and_video_without_exposing_private_media() {
    let s = system();
    let mut alice = s.user("alice", true);
    let public_bytes = [b"\0\0\0\x18ftypmp42".as_slice(), &vec![0; 1_100_000]].concat();
    let poster = png(480, 360, [73, 124, 180]);
    let mut public_video = upload(&mut alice, &public_bytes);
    alice.add_preview(&mut public_video, &poster).unwrap();
    let location =
        json!({"precision":"city","label":"Berlin","lat_e6":52_500_000,"lon_e6":13_400_000});
    let published = alice
        .post_payload(
            json!({"text":"Public clip","location":location,"media":[public_video]}),
            "public",
            None,
        )
        .unwrap();
    assert_eq!(published["status"], "published");
    let public = id(&published);
    let mut private_video = upload(&mut alice, &public_bytes);
    alice.add_preview(&mut private_video, &poster).unwrap();
    let private = id(&alice
        .post_with_media("Private clip", "met", None, &[private_video])
        .unwrap());
    let preview = s.client().get("/public/preview").unwrap();
    let post = &preview["posts"][0];
    assert_eq!(post["id"], public.as_str());
    assert_eq!(post["location"], location);
    assert_eq!(post["media"][0]["mime"], "video/mp4");
    assert_eq!(post["media"][0]["preview"], true);
    assert!(post["media"][0].get("key").is_none());
    let url = format!("{}/public/posts/{public}/media/0/full", s.base);
    let http = reqwest::blocking::Client::new();
    let split = socialhub_crypto::stream::CHUNK_SIZE;
    for (range, start, end) in [
        (
            format!("bytes={}-{}", split - 2, split + 3),
            split - 2,
            split + 3,
        ),
        (
            "bytes=-16".to_string(),
            public_bytes.len() - 16,
            public_bytes.len() - 1,
        ),
    ] {
        let response = http.get(&url).header("Range", range).send().unwrap();
        assert_eq!(response.status(), 206);
        assert_eq!(
            response.headers()["content-range"].to_str().unwrap(),
            format!("bytes {start}-{end}/{}", public_bytes.len())
        );
        assert_eq!(
            response.bytes().unwrap().as_ref(),
            &public_bytes[start..=end]
        );
    }
    let invalid = http
        .get(&url)
        .header("Range", "bytes=9000000-")
        .send()
        .unwrap();
    assert_eq!(invalid.status(), 416);
    for (part, bytes) in [("thumb", poster), ("full", public_bytes)] {
        let response = s.request(
            "GET",
            &format!("/public/posts/{public}/media/0/{part}"),
            None,
            Value::Null,
        );
        assert_eq!(response.status(), 200);
        assert_eq!(response.bytes().unwrap().as_ref(), bytes);
    }
    assert_eq!(
        s.request(
            "GET",
            &format!("/public/posts/{private}/media/0/full"),
            None,
            Value::Null
        )
        .status(),
        404
    );
    alice.delete_post(&public).unwrap();
    assert_eq!(
        s.request(
            "GET",
            &format!("/public/posts/{public}/media/0/full"),
            None,
            Value::Null
        )
        .status(),
        404
    );
}

#[test]
fn met_and_close_friends_posts_reach_exactly_their_audience() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    let mut outsider = s.user("outsider", true);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    let (bob_id, carol_id) = (id(&bob.account), id(&carol.account));

    // Met: both connections read it, the outsider never receives it.
    let met = id(&alice.post("met hello", "met", None).unwrap());
    assert!(feed_texts(&mut bob).contains(&"met hello".to_string()));
    assert!(feed_texts(&mut carol).contains(&"met hello".to_string()));
    assert!(feed_texts(&mut outsider).is_empty());
    fail(outsider.get(&format!("/posts/{met}")), "404");

    // Close friends: Carol only. The server stores no close flag and gives Bob and Carol
    // equally sized packets for the close-friends version.
    alice.set_close(&carol_id, true, true).unwrap();
    assert_eq!(s.count("SELECT count(*) FROM connections WHERE close"), 0);
    let close = id(&alice.post("close only", "close", None).unwrap());
    assert_eq!(post_body(&mut carol, &close)["text"], "close only");
    assert!(feed_texts(&mut carol).contains(&"close only".to_string()));
    assert!(!feed_texts(&mut bob).contains(&"close only".to_string()));
    let bob_view = bob.feed_page(None, 100).unwrap()["posts"]
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"] == close.as_str())
        .cloned()
        .unwrap();
    assert_eq!(bob_view["body_access"], "hidden");
    let sizes = s.json(&format!(
        "SELECT json_agg(length(g.packet::text)) FROM audience_grants g JOIN audience_epochs e ON e.id=g.epoch_id WHERE e.owner_id='{}' AND e.kind='close' AND e.version=(SELECT max(version) FROM audience_epochs WHERE owner_id='{}' AND kind='close')",
        id(&alice.account),
        id(&alice.account)
    ));
    let sizes = sizes.as_array().unwrap();
    assert_eq!(sizes.len(), 2, "every met connection gets a close packet");
    assert_eq!(sizes[0], sizes[1], "real and decoy packets look alike");
    // The connections API no longer carries a close flag; the author's own list does.
    let rows = alice.get("/connections").unwrap();
    assert!(rows["connections"][0].get("close").is_none());
    assert_eq!(
        alice
            .close_friends()
            .unwrap()
            .into_iter()
            .collect::<Vec<_>>(),
        vec![carol_id.clone()]
    );
    fail(
        put(
            &mut alice,
            &format!("/connections/{bob_id}/close"),
            json!({"close":true,"share_history":true}),
        ),
        "410",
    );

    // Demotion: a fresh close key Carol never receives; Alice's old close post stays as it was.
    alice.set_close(&carol_id, false, false).unwrap();
    let after = id(&alice.post("close after demotion", "close", None).unwrap());
    let record = carol.get(&format!("/posts/{after}")).unwrap();
    assert!(carol
        .read_post(&record)
        .unwrap_err()
        .to_string()
        .contains("not_in_audience"));
    assert_eq!(post_body(&mut carol, &close)["text"], "close only");

    // Removal: Bob is disconnected, the met key rotates, Carol still reads new met posts.
    alice.disconnect(&bob_id).unwrap();
    let rotated = id(&alice.post("met after removal", "met", None).unwrap());
    fail(bob.get(&format!("/posts/{rotated}")), "404");
    assert!(feed_texts(&mut carol).contains(&"met after removal".to_string()));
    assert!(!feed_texts(&mut bob).contains(&"met after removal".to_string()));

    // A newcomer after the rotation reads current met posts (history shared by default).
    let mut dave = s.user("dave", true);
    connect(&mut alice, &mut dave);
    assert!(feed_texts(&mut dave).contains(&"met after removal".to_string()));
    let dave_id = id(&dave.account);
    // A close post Dave cannot read yet; promoted with history he can, through the chain.
    let early = id(&alice.post("close before promotion", "close", None).unwrap());
    assert!(!feed_texts(&mut dave).contains(&"close before promotion".to_string()));
    alice.set_close(&dave_id, true, true).unwrap();
    dave.audience_cache_clear();
    assert_eq!(
        post_body(&mut dave, &early)["text"],
        "close before promotion"
    );
    let later = id(&alice.post("close after promotion", "close", None).unwrap());
    assert_eq!(
        post_body(&mut dave, &later)["text"],
        "close after promotion"
    );
    let record = carol.get(&format!("/posts/{later}")).unwrap();
    assert!(carol.read_post(&record).is_err());

    // Author page: Dave sees Alice's posts he may read, newest first.
    let page = dave.author_page(&id(&alice.account), None, 50).unwrap();
    let texts: Vec<_> = page["posts"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|p| p["body_access"] == "available")
        .map(|p| p["text"].as_str().unwrap().to_owned())
        .collect();
    assert_eq!(texts[0], "close after promotion");
    assert!(texts.contains(&"met after removal".to_string()));

    // Deletion: gone for everyone, including the media references.
    // The post is gone; its tombstone (id and time only) says so to shared-post cards
    // (docs/specs/chat-shared-items.md).
    alice.delete_post(&later).unwrap();
    fail(dave.get(&format!("/posts/{later}")), "410: deleted");
    assert!(!feed_texts(&mut dave).contains(&"close after promotion".to_string()));
    assert!(!feed_texts(&mut alice).contains(&"close after promotion".to_string()));
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM posts WHERE id='{later}'")),
        0,
        "a deleted post without an open report is removed completely"
    );
    fail(dave.delete_post(&met), "404");
}

#[test]
fn public_posts_are_checked_before_anyone_sees_them() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);

    let ok = alice
        .post("Lovely morning at the market.", "public", None)
        .unwrap();
    assert_eq!(ok["status"], "published");
    let threat = alice
        .post("I know where you live.", "public", None)
        .unwrap();
    assert_eq!(threat["status"], "blocked");
    assert_eq!(threat["moderation"]["category"], "threat");
    thaw(&s, &mut alice);
    assert!(threat["moderation"]["reason"]
        .as_str()
        .unwrap()
        .contains("threat"));
    let toxic = alice.post("Shut up, idiot.", "public", None).unwrap();
    assert_eq!(toxic["status"], "held");
    let bob_feed = feed_texts(&mut bob);
    assert!(bob_feed.contains(&"Lovely morning at the market.".to_string()));
    assert!(!bob_feed.contains(&"I know where you live.".to_string()));
    assert!(!bob_feed.contains(&"Shut up, idiot.".to_string()));
    fail(bob.get(&format!("/posts/{}", id(&threat))), "404");
    // Never published, not even for its author: it left the feed tables for the admin-only
    // record, and the author got a first strike (a warning).
    let own = alice.feed_page(None, 100).unwrap();
    assert!(own["posts"]
        .as_array()
        .unwrap()
        .iter()
        .all(|p| p["id"] != threat["id"]));
    fail(alice.get(&format!("/posts/{}", id(&threat))), "404");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id='{}'",
            id(&threat)
        )),
        0
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM rejected_posts WHERE id='{}' AND category='threat' AND payload->>'text'='I know where you live.'",
            id(&threat)
        )),
        1
    );
    // A credible threat of violence is a strike even as an attempt; the text is what broke it.
    assert_eq!(threat["moderation"]["attempt"]["strike"], true);
    assert_eq!(
        threat["moderation"]["flagged"],
        json!({"text":true,"media":[]})
    );
    assert_eq!(threat["moderation"]["strikes"]["active_strikes"], 1);
    assert_eq!(threat["moderation"]["strikes"]["next"], "public_pause");

    // Images: a generated marker image (mock "violating") is blocked, a plain one is published
    // and readable by others. The author learns which item broke the guidelines (the second of
    // two here), and one rejected attempt gives no strike.
    let mut carol = s.user("carol", true);
    let calm = upload(&mut carol, &png(320, 320, [30, 160, 90]));
    let bad = upload(&mut carol, &png(320, 320, [255, 0, 255]));
    let r = carol
        .post_with_media("evening sky", "public", None, &[calm, bad])
        .unwrap();
    assert_eq!(r["status"], "blocked");
    assert_eq!(
        r["moderation"]["flagged"],
        json!({"text":false,"media":[1]})
    );
    assert_eq!(r["moderation"]["attempt"]["strike"], false);
    assert_eq!(carol.get("/me/moderation").unwrap()["active_strikes"], 0);
    let fine = upload(&mut alice, &png(320, 320, [30, 120, 200]));
    let r = alice
        .post_with_media("evening sky", "public", None, std::slice::from_ref(&fine))
        .unwrap();
    assert_eq!(r["status"], "published");
    let bytes = bob
        .download_file(&fine)
        .or_else(|_| {
            let mut out = vec![];
            bob.download_media(
                &fine,
                &mut |b| {
                    out.extend_from_slice(b);
                    Ok(())
                },
                &mut socialhub_client_core::media::NoCache,
            )
            .map(|_| out)
        })
        .unwrap();
    assert_eq!(bytes, png(320, 320, [30, 120, 200]));

    // A person reviews the held post and publishes it.
    let queue = s
        .runtime
        .block_on(socialhub_server::reports::queue(&s.state))
        .unwrap();
    assert!(queue.iter().any(|q| q["id"] == toxic["id"]));
    s.runtime
        .block_on(socialhub_server::reports::decide(
            &s.state,
            toxic["id"].as_str().unwrap(),
            "allow",
            "",
        ))
        .unwrap();
    assert!(feed_texts(&mut bob).contains(&"Shut up, idiot.".to_string()));
}

#[test]
fn reports_verify_private_content_and_hide_it_at_once() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    let calm = id(&alice.post("see you at the picnic", "met", None).unwrap());
    let threat = id(&alice.post("I will hurt you, Bob.", "met", None).unwrap());

    // An ordinary report: hidden for the reporter only, verified, queued for a person.
    let r = bob.report_post(&calm, "spam", "").unwrap();
    assert_eq!(r["hidden"], true);
    assert_eq!(r["restricted"], false);
    assert!(!feed_texts(&mut bob).contains(&"see you at the picnic".to_string()));
    assert!(feed_texts(&mut carol).contains(&"see you at the picnic".to_string()));
    let stored = s.json(&format!(
        "SELECT json_build_object('verified',verified,'text',evidence->>'text') FROM reports WHERE target_id='{calm}'"
    ));
    assert_eq!(stored["verified"], true);
    assert_eq!(stored["text"], "see you at the picnic");

    // A violating private post: the disclosed post key proves the content, the model blocks
    // it, so it is restricted for everyone but its author until a person decides.
    let r = bob.report_post(&threat, "threat", "aimed at me").unwrap();
    assert_eq!(r["restricted"], true);
    assert!(!feed_texts(&mut carol).contains(&"I will hurt you, Bob.".to_string()));
    let own = alice.feed_page(None, 100).unwrap();
    assert!(own["posts"]
        .as_array()
        .unwrap()
        .iter()
        .any(|p| p["id"] == threat.as_str() && p["status"] == "restricted"));
    s.runtime
        .block_on(socialhub_server::reports::decide(
            &s.state, &threat, "remove", "",
        ))
        .unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM reports WHERE target_id='{threat}' AND status='actioned'"
        )),
        1
    );

    thaw(&s, &mut alice);

    // A forged key is refused: evidence must match the author-signed ciphertext.
    let other = id(&alice.post("another one", "met", None).unwrap());
    fail(
        bob.report(
            "post",
            &other,
            "spam",
            "",
            json!({"post_key":socialhub_client_core::encoded([7u8; 32])}),
        ),
        "evidence_does_not_match",
    );
    // Profiles and chat messages carry the reporter's text, marked unverified.
    bob.report(
        "profile",
        &id(&alice.account),
        "harassment",
        "",
        json!({"text":"alice"}),
    )
    .unwrap();
    assert_eq!(
        s.count("SELECT count(*) FROM reports WHERE target_kind='profile' AND NOT verified"),
        1
    );
}

#[test]
fn posts_are_rate_limited_per_account() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.account.posts.minute = Some(3);
    });
    let mut alice = s.user("alice", true);
    for i in 0..3 {
        alice.post(&format!("post {i}"), "public", None).unwrap();
    }
    fail(
        alice.post("one too many", "public", None),
        "post_rate_limited",
    );
    // Guests still cannot post at all.
    let mut guest = s.client();
    assert!(guest.post("guest post", "public", None).is_err());
}

fn mailbox_notices(account: &str) -> usize {
    [
        "../../.local/development-mailbox",
        ".local/development-mailbox",
    ]
    .iter()
    .filter_map(|d| std::fs::read_dir(d).ok())
    .flatten()
    .flatten()
    .filter_map(|f| std::fs::read_to_string(f.path()).ok())
    .filter(|t| t.contains("\"kind\":\"suspension\"") && t.contains(account))
    .count()
}

#[test]
fn strikes_warn_then_pause_public_posts_then_suspend_and_expire() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);
    let day = 86_400i64;

    // Three rejected attempts are one strike (rejected_attempts_count_only_when_repeated). A
    // threat would freeze the account at once instead (tests/protect_people.rs).
    let mut n = 0;
    let mut strike = |c: &mut Sdk| {
        let mut last = Value::Null;
        for _ in 0..3 {
            n += 1;
            last = c
                .post(&format!("Buy now, limited offer! {n}"), "public", None)
                .unwrap();
            assert_eq!(last["status"], "blocked");
        }
        last
    };
    // Strike 1: a warning only; public posting still works.
    let r = strike(&mut alice);
    assert_eq!(r["moderation"]["strikes"]["active_strikes"], 1);
    assert_eq!(
        alice.post("Market at noon.", "public", None).unwrap()["status"],
        "published"
    );

    // Strike 2: no public posts for 7 days (with the end date); private posts still work.
    let r = strike(&mut alice);
    assert_eq!(r["moderation"]["strikes"]["active_strikes"], 2);
    assert_eq!(r["moderation"]["strikes"]["next"], "suspension");
    assert!(r["moderation"]["strikes"]["public_posts_until"].is_string());
    fail(
        alice.post("Another public one", "public", None),
        "public_posting_paused",
    );
    alice.post("Only for people I met", "met", None).unwrap();
    let standing = alice.get("/me/moderation").unwrap();
    assert_eq!(standing["active_strikes"], 2);

    // After the 7-day pause a third strike suspends the account and emails the
    // admin; a suspended account cannot post at all or send connection requests.
    s.state
        .clock_offset
        .store(8 * day, std::sync::atomic::Ordering::Relaxed);
    let r = strike(&mut alice);
    assert_eq!(r["moderation"]["strikes"]["active_strikes"], 3);
    assert!(r["moderation"]["strikes"]["suspended_until"].is_string());
    fail(
        alice.post("private while suspended", "met", None),
        "account_suspended",
    );
    assert_eq!(mailbox_notices(&me), 1, "the admin was emailed once");
    let rt = &s.runtime;
    let listed = rt
        .block_on(socialhub_server::strikes::restricted(&s.state))
        .unwrap();
    assert!(listed.iter().any(|a| a["account"] == me.as_str()));
    let shown = rt
        .block_on(socialhub_server::strikes::account(&s.state, "alice"))
        .unwrap();
    assert_eq!(shown["strikes"].as_array().unwrap().len(), 3);
    let rejected = shown["rejected_posts"].as_array().unwrap();
    assert_eq!(rejected.len(), 9);
    assert!(rejected
        .iter()
        .any(|p| p["text"] == "Buy now, limited offer! 4" && p["category"] == "spam"));
    assert!(rejected
        .iter()
        .all(|p| p["score"].is_number() && p["rejected_at"].is_string()));
    // No rejected post is visible anywhere through the API.
    for p in rejected {
        let pid = p["id"].as_str().unwrap();
        fail(alice.get(&format!("/posts/{pid}")), "404");
        fail(bob.get(&format!("/posts/{pid}")), "404");
    }
    for c in [&mut alice, &mut bob] {
        let texts = feed_texts(c);
        assert!(!texts.iter().any(|t| t.contains("Buy now")));
    }
    let page = bob.author_page(&me, None, 50).unwrap();
    assert!(page["posts"]
        .as_array()
        .unwrap()
        .iter()
        .all(|p| !p["text"].as_str().unwrap_or("").contains("Buy now")));

    // Admin: removing a false-positive strike lifts the suspension it caused; extend and lift.
    let strike = shown["strikes"][2]["id"].as_str().unwrap().to_owned();
    let after = rt
        .block_on(socialhub_server::strikes::remove_strike(
            &s.state,
            &strike,
            "false positive",
        ))
        .unwrap();
    assert_eq!(after["active_strikes"], 2);
    assert!(after["suspended_until"].is_null());
    alice.post("back to private posting", "met", None).unwrap();
    rt.block_on(socialhub_server::strikes::extend(
        &s.state, "alice", 3, "manual",
    ))
    .unwrap();
    fail(
        alice.post("suspended again", "met", None),
        "account_suspended",
    );
    rt.block_on(socialhub_server::strikes::lift(&s.state, "alice", ""))
        .unwrap();
    alice.post("lifted", "met", None).unwrap();

    // Strikes expire 30 days after they were given (rolling window).
    s.state
        .clock_offset
        .store(40 * day, std::sync::atomic::Ordering::Relaxed);
    assert_eq!(alice.get("/me/moderation").unwrap()["active_strikes"], 0);
    assert_eq!(
        alice.post("A new start.", "public", None).unwrap()["status"],
        "published"
    );

    // Rejected-post records go after 90 days once nothing they caused is active.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM rejected_posts WHERE account_id='{me}'"
        )),
        9
    );
    s.state
        .clock_offset
        .store(60 * day, std::sync::atomic::Ordering::Relaxed);
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM rejected_posts WHERE account_id='{me}'"
        )),
        9,
        "kept within 90 days"
    );
    s.state
        .clock_offset
        .store(100 * day, std::sync::atomic::Ordering::Relaxed);
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM rejected_posts WHERE account_id='{me}'"
        )),
        0
    );
}

#[test]
fn private_posts_never_get_strikes() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    for _ in 0..4 {
        alice.post("I will kill you", "met", None).unwrap();
    }
    assert_eq!(alice.get("/me/moderation").unwrap()["active_strikes"], 0);
    assert_eq!(s.count("SELECT count(*) FROM strikes"), 0);
}

/// Two pictures: left half one colour, right half another (generated, never external).
fn split_png(w: u32, h: u32, left: [u8; 3], right: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_fn(w, h, |x, _| {
        image::Rgb(if x < w / 2 { left } else { right })
    })
    .write_to(&mut out, image::ImageFormat::Png)
    .unwrap();
    out.into_inner()
}
/// A photo with all three variants made from the same picture (or a different thumbnail).
fn photo(c: &mut Sdk, full: &[u8], feed: &[u8], thumb: &[u8]) -> Value {
    let mut m = upload(c, full);
    c.add_variant(&mut m, "feed", feed).unwrap();
    c.add_preview(&mut m, thumb).unwrap();
    m
}

#[test]
fn every_public_variant_is_checked_matched_and_labelled() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let (blue, orange) = ([30, 120, 200], [230, 140, 40]);

    // Three consistent variants: published, unlabelled.
    let ok = photo(
        &mut alice,
        &split_png(1600, 1200, blue, orange),
        &split_png(1280, 960, blue, orange),
        &split_png(480, 360, blue, orange),
    );
    let r = alice
        .post_with_media("three sizes", "public", None, &[ok])
        .unwrap();
    assert_eq!(r["status"], "published");
    let view = bob.feed_page(None, 10).unwrap()["posts"][0].clone();
    assert_eq!(view["labels"][0]["ai"], false);

    // A clean thumbnail and feed image over a different full image: rejected, never stored.
    let forged = photo(
        &mut alice,
        &split_png(1600, 1200, orange, blue),
        &split_png(1280, 960, blue, orange),
        &split_png(480, 360, blue, orange),
    );
    fail(
        alice.post_with_media("swap", "public", None, &[forged]),
        "media_variants_mismatch",
    );
    assert_eq!(
        s.count("SELECT count(*) FROM posts WHERE payload->>'text'='swap'"),
        0
    );
    assert_eq!(
        s.count("SELECT count(*) FROM strikes"),
        0,
        "a mismatch is not a strike"
    );

    // A video whose posters are clean but one keyframe violates: every image is checked.
    let mp4: Vec<u8> = [b"\0\0\0\x18ftypmp42".as_slice(), &[0u8; 4096]].concat();
    let mut video = upload(&mut alice, &mp4);
    alice
        .add_preview(&mut video, &split_png(480, 270, blue, orange))
        .unwrap();
    alice
        .add_variant(&mut video, "feed", &split_png(1280, 720, blue, orange))
        .unwrap();
    alice
        .add_keyframes(&mut video, &[png(320, 180, [255, 0, 255])])
        .unwrap();
    let r = alice
        .post_with_media("clip", "public", None, &[video])
        .unwrap();
    assert_eq!(r["status"], "blocked");

    // A likely AI-generated picture (the mock's cyan marker) gets the label for every reader.
    let mut carol = s.user("carol", true);
    connect(&mut carol, &mut bob);
    let cyan = [0, 255, 255];
    let ai = photo(
        &mut carol,
        &png(1600, 1200, cyan),
        &png(1280, 960, cyan),
        &png(480, 360, cyan),
    );
    let r = carol
        .post_with_media("render", "public", None, &[ai])
        .unwrap();
    assert_eq!(r["status"], "published");
    let view = bob.feed_page(None, 10).unwrap()["posts"][0].clone();
    assert_eq!(view["text"], "render");
    assert_eq!(view["labels"][0]["ai"], true);
    assert!(view["labels"][0]["ai_generated"].as_f64().unwrap() > 0.9);
}

/// Owner bug (3 Dec 2026): a public post whose automatic check kept failing stayed "waiting
/// for review" for days, and its author got a 404 for its comments. Now each failed attempt is
/// recorded with its cause and a back-off, one post's failure never stops maintenance, the
/// author can open the comments (closed, with the reason), and after the time limit the post
/// goes to a person (`held`) with an admin email.
#[test]
fn a_public_post_whose_check_keeps_failing_goes_to_a_person() {
    let s = System::configured(|s| {
        s.moderation.provider = "jev".into();
        // Nothing listens here: every call fails at once, like an unavailable provider.
        s.moderation.typesafe_url = "http://127.0.0.1:9/v1/systemone".into();
        s.moderation.typesafe_api_key = Some("test".into());
        s.moderation.admin_email = Some("admin@example.test".into());
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);

    let post = alice
        .post("A video from the lake.", "public", None)
        .unwrap();
    assert_eq!(post["status"], "pending_moderation");
    let id = field(&post, "id");
    let m = s.json(&format!(
        "SELECT moderation::json FROM posts WHERE id='{id}'"
    ));
    assert_eq!(m["attempts"], 1);
    assert_eq!(m["cause"], "typesafe_connect");
    assert!(m["next_attempt_at"].is_string());

    // The author opens the comments: closed with the reason, not a 404. Others still get 404.
    let replies = alice.get(&format!("/posts/{id}/replies?limit=20")).unwrap();
    assert_eq!(replies["replies"], json!([]));
    assert_eq!(replies["closed"], "pending_moderation");
    assert!(bob.get(&format!("/posts/{id}/replies?limit=20")).is_err());

    // Within the back-off nothing is retried; maintenance keeps working.
    s.sql(&format!(
        "UPDATE posts SET created_at=now()-interval '1 minute' WHERE id='{id}'"
    ));
    s.maintain();
    let m = s.json(&format!(
        "SELECT moderation::json FROM posts WHERE id='{id}'"
    ));
    assert_eq!(m["attempts"], 1);

    // Back-off over: retried and recorded again.
    s.sql(&format!(
        "UPDATE posts SET moderation=jsonb_set(moderation,'{{next_attempt_at}}',to_jsonb((now()-interval '1 second')::text)) WHERE id='{id}'"
    ));
    s.maintain();
    let m = s.json(&format!(
        "SELECT moderation::json FROM posts WHERE id='{id}'"
    ));
    assert_eq!(m["attempts"], 2);

    // Older queued posts have no saved attempt record. They get a fresh check and then
    // move straight to a person if it still fails after the time limit.
    s.sql(&format!(
        "UPDATE posts SET moderation=NULL,created_at=now()-interval '31 minutes' WHERE id='{id}'"
    ));
    s.maintain();
    let status: Value = s.json(&format!(
        "SELECT to_json(status) FROM posts WHERE id='{id}'"
    ));
    assert_eq!(status, "held");
    let m = s.json(&format!(
        "SELECT moderation::json FROM posts WHERE id='{id}'"
    ));
    assert_eq!(m["outcome"], "review");
    assert!(m["reason"]
        .as_str()
        .unwrap()
        .contains("a person will review it"));
    let mails = [
        "../../.local/development-mailbox",
        ".local/development-mailbox",
    ]
    .iter()
    .filter_map(|d| std::fs::read_dir(d).ok())
    .flatten()
    .flatten()
    .filter_map(|f| std::fs::read_to_string(f.path()).ok())
    .filter(|t| t.contains("\"kind\":\"review\"") && t.contains(&id))
    .count();
    assert_eq!(mails, 1);
    let replies = alice.get(&format!("/posts/{id}/replies?limit=20")).unwrap();
    assert_eq!(replies["closed"], "held");
}

#[test]
fn profile_pins_are_visible_only_to_the_existing_audience() {
    let s = system();
    let mut alice = s.user("pin_alice", true);
    let mut bob = s.user("pin_bob", true);
    let mut other = s.user("pin_other", true);
    connect(&mut alice, &mut bob);
    let author = id(&alice.account);
    let private = id(&alice.post("Older pin for people met", "met", None).unwrap());
    let latest = id(&alice
        .post("Newest chronological post", "public", None)
        .unwrap());

    assert!(alice.set_profile_pin(&private, true).unwrap()["profile_pinned_at"].is_string());
    assert!(bob.set_profile_pin(&private, false).is_err());
    let first = bob.author_page(&author, None, 1).unwrap();
    assert_eq!(first["posts"][0]["id"], latest);
    assert_eq!(first["pinned_posts"][0]["id"], private);
    assert_eq!(first["pinned_posts"][0]["text"], "Older pin for people met");
    let other_page = other.author_page(&author, None, 10).unwrap();
    assert_eq!(other_page["pinned_posts"], json!([]));
    let feed = bob.feed_page(None, 1).unwrap();
    assert_eq!(feed["posts"][0]["id"], latest);
    let unpin = alice.set_profile_pin(&private, false).unwrap();
    assert!(unpin["profile_pinned_at"].is_null());
    assert_eq!(
        bob.author_page(&author, None, 1).unwrap()["pinned_posts"],
        json!([])
    );
}

/// One second of canonical 16 kHz mono PCM; the mock transcriber reads `MOCKTEXT:` text from the
/// start of the samples (audio_moderation.rs). Generated, never a real recording.
fn spoken_wav(said: &str) -> Vec<u8> {
    let mut data = format!("MOCKTEXT:{said}\0").into_bytes();
    data.resize(32_000, 0);
    let mut out = b"RIFF".to_vec();
    out.extend((36 + data.len() as u32).to_le_bytes());
    out.extend(b"WAVEfmt ");
    out.extend([
        16, 0, 0, 0, 1, 0, 1, 0, 128, 62, 0, 0, 0, 125, 0, 0, 2, 0, 16, 0,
    ]);
    out.extend(b"data");
    out.extend((data.len() as u32).to_le_bytes());
    out.extend(data);
    out
}

fn clip(c: &mut Sdk, said: &str, transcript: &str) -> Value {
    let wav = spoken_wav(said);
    let mut m = c.prepare_post_audio(&wav).unwrap();
    c.upload_media(&m, &mut MemorySource(&wav)).unwrap();
    socialhub_client_core::media::attach_post_transcript(
        &mut m,
        &json!({"text": transcript, "lang": "en"}),
    )
    .unwrap();
    m
}

fn status_of(s: &System, post: &Value) -> String {
    s.json(&format!(
        "SELECT to_jsonb(COALESCE((SELECT status FROM posts WHERE id='{}'),'gone'))",
        id(post)
    ))
    .as_str()
    .unwrap()
    .to_owned()
}

/// A public post may carry an audio clip (owner decision, 13 Dec 2026). The author's edited
/// transcript is shown and checked as text, but a modified client could send any transcript, so
/// the server transcribes the public clip itself and the post waits for that verdict. Only the
/// verdict is kept.
#[test]
fn a_public_clip_is_checked_by_what_it_says_not_by_its_transcript() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);

    let honest = clip(
        &mut alice,
        "the seedlings are ready",
        "The seedlings are ready.",
    );
    let ok = alice
        .post_with_media("Garden update", "public", None, &[honest])
        .unwrap();
    assert_eq!(ok["status"], "pending_moderation");
    assert!(!feed_texts(&mut bob).contains(&"Garden update".to_string()));
    assert!(s.audio_moderation_step());
    assert_eq!(status_of(&s, &ok), "published");
    assert!(feed_texts(&mut bob).contains(&"Garden update".to_string()));
    // Nothing audio-derived stays: no manifest, only the verdict and the resource numbers.
    assert_eq!(
        s.count("SELECT count(*) FROM audio_moderation WHERE status='done' AND manifest IS NULL AND verdict IS NOT NULL"),
        1
    );

    // A harmless transcript over a clip that says a threat: never published.
    let faked = clip(&mut alice, "i know where you live", "Lovely weather today.");
    let bad = alice
        .post_with_media("Weather report", "public", None, &[faked])
        .unwrap();
    assert_eq!(bad["status"], "pending_moderation");
    assert!(s.audio_moderation_step());
    assert_eq!(status_of(&s, &bad), "gone");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM rejected_posts WHERE id='{}' AND category='threat'",
            id(&bad)
        )),
        1
    );
    assert!(!feed_texts(&mut bob).contains(&"Weather report".to_string()));
    thaw(&s, &mut alice);

    // The edited transcript itself is checked as post text too.
    let shown = clip(&mut alice, "hello", "I know where you live.");
    let shown_bad = alice
        .post_with_media("Hello", "public", None, &[shown])
        .unwrap();
    assert_eq!(shown_bad["status"], "blocked");
    thaw(&s, &mut alice);

    // People I've met: encrypted for the audience, no server transcription.
    let private = clip(
        &mut alice,
        "the seedlings are ready",
        "The seedlings are ready.",
    );
    let met = alice
        .post_with_media("For friends", "met", None, &[private])
        .unwrap();
    assert_eq!(met["status"], "published");
    assert!(!s.audio_moderation_step());
}
