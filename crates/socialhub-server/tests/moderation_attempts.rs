//! Lenient pre-publication rejections and author notices (docs/specs/posting.md "Strikes",
//! owner decisions 30 Nov 2026): a single rejected public post is no strike, three within 7 days
//! are one (attempts 4–6 the second), a threat of violence counts at once, nudity and the rest
//! only when repeated; a reported post that breaks the guidelines is a strike at once and its
//! author gets an email, a web push and an in-app notice linking to the hidden post, never who
//! reported it; `moderation reevaluate-attempt-strikes` re-applies the rule to old strikes.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_server::webpush;
use std::{
    io::{BufRead, BufReader, Read, Write},
    net::TcpListener,
    sync::{Arc, Mutex},
};

const DAY: i64 = 86_400;

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
    })
}

fn active(c: &mut Sdk) -> i64 {
    c.get("/me/moderation").unwrap()["active_strikes"]
        .as_i64()
        .unwrap()
}

fn at(s: &System, days: i64) {
    s.state
        .clock_offset
        .store(days * DAY, std::sync::atomic::Ordering::Relaxed);
}

/// A rejected public post: `(gave a strike, active strikes)`.
fn attempt(c: &mut Sdk, text: &str) -> (bool, i64) {
    let r = c.post(text, "public", None).unwrap();
    assert_eq!(r["status"], "blocked", "{r}");
    (
        r["moderation"]["attempt"]["strike"].as_bool().unwrap(),
        r["moderation"]["strikes"]["active_strikes"]
            .as_i64()
            .unwrap(),
    )
}

#[test]
fn rejected_attempts_count_only_when_repeated() {
    let s = system();
    let mut alice = s.user("alice", true);

    // One rejected attempt: no strike, the author sees what is wrong.
    assert_eq!(attempt(&mut alice, "Buy now, limited offer!"), (false, 0));
    // Nudity is lenient too.
    assert_eq!(attempt(&mut alice, "nude pics here"), (false, 0));
    // The third within 7 days is one strike, counting all three.
    assert_eq!(attempt(&mut alice, "Free followers for all"), (true, 1));
    let standing = alice.get("/me/moderation").unwrap();
    assert_eq!(standing["strikes"][0]["source"], "attempt");
    assert_eq!(standing["strikes"][0]["attempts_counted"], 3);
    assert!(standing["strikes"][0]["reason"]
        .as_str()
        .unwrap()
        .contains("third post within 7 days"));
    assert!(standing["next_step"]
        .as_str()
        .unwrap()
        .starts_with("This is your first strike"));
    // Attempts 4 and 5 add nothing; the 6th is the second strike (public posting pauses).
    assert_eq!(attempt(&mut alice, "Click this link now"), (false, 1));
    assert_eq!(attempt(&mut alice, "DM me for crypto"), (false, 1));
    assert_eq!(attempt(&mut alice, "Earn $500 a day"), (true, 2));
    fail(
        alice.post("A calm public post", "public", None),
        "public_posting_paused",
    );
    // Only the account, the time, the category and the post id are kept per attempt.
    let me = id(&alice.account);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM rejected_attempts WHERE account_id='{me}'"
        )),
        6
    );

    // Attempts more than 7 days apart never add up.
    let mut bob = s.user("bob", true);
    assert_eq!(attempt(&mut bob, "Buy now, limited offer!"), (false, 0));
    at(&s, 1);
    assert_eq!(attempt(&mut bob, "nude pics here"), (false, 0));
    at(&s, 9);
    assert_eq!(attempt(&mut bob, "explicit sex"), (false, 0));
    at(&s, 10);
    assert_eq!(attempt(&mut bob, "Free followers for all"), (false, 0));
    at(&s, 11);
    assert_eq!(attempt(&mut bob, "Click this link now"), (true, 1));

    // A credible threat of violence is a strike at once, even as a first attempt.
    let mut carol = s.user("carol", true);
    let r = carol.post("I will kill you", "public", None).unwrap();
    assert_eq!(r["status"], "blocked");
    assert_eq!(r["moderation"]["category"], "threat");
    assert_eq!(r["moderation"]["attempt"]["strike"], true);
    assert_eq!(active(&mut carol), 1);
    assert_eq!(
        carol.get("/me/moderation").unwrap()["strikes"][0]["attempts_counted"],
        1
    );

    // A rejected attempt can be appealed (a person can say the check was wrong); upheld, it
    // stops counting.
    at(&s, 0);
    let mut dave = s.user("dave", true);
    let r = dave
        .post("Buy now, limited offer!", "public", None)
        .unwrap();
    let rejected = id(&r);
    let appeal = dave.appeal_post(&rejected, "it is my own bike").unwrap();
    assert_eq!(appeal["status"], "open");
    s.runtime
        .block_on(socialhub_server::reports::decide(
            &s.state,
            appeal["id"].as_str().unwrap(),
            "allow",
            "",
        ))
        .unwrap();
    assert_eq!(attempt(&mut dave, "Free followers for all"), (false, 0));
    assert_eq!(attempt(&mut dave, "Click this link now"), (false, 0));
    assert_eq!(attempt(&mut dave, "DM me for crypto"), (true, 1));
}

#[test]
fn the_blocked_part_is_named_text_or_which_image() {
    let s = system();
    let mut alice = s.user("alice", true);
    let fine = |c: &mut Sdk, rgb: [u8; 3]| {
        let mut out = std::io::Cursor::new(Vec::new());
        image::RgbImage::from_pixel(64, 64, image::Rgb(rgb))
            .write_to(&mut out, image::ImageFormat::Png)
            .unwrap();
        let bytes = out.into_inner();
        let m = c
            .prepare_media(
                &mut socialhub_client_core::media::MemorySource(&bytes),
                "post",
                None,
                None,
            )
            .unwrap();
        c.upload_media(&m, &mut socialhub_client_core::media::MemorySource(&bytes))
            .unwrap();
        m
    };
    let (a, b, c) = (
        fine(&mut alice, [20, 90, 160]),
        fine(&mut alice, [255, 0, 255]),
        fine(&mut alice, [200, 200, 40]),
    );
    let r = alice
        .post_with_media("Market day", "public", None, &[a, b, c])
        .unwrap();
    assert_eq!(
        r["moderation"]["flagged"],
        json!({"text":false,"media":[1]})
    );
    let d = fine(&mut alice, [20, 90, 160]);
    let r = alice
        .post_with_media("Buy now, limited offer!", "public", None, &[d])
        .unwrap();
    assert_eq!(r["moderation"]["flagged"], json!({"text":true,"media":[]}));
    assert_eq!(r["moderation"]["statement"]["decision"], "not_published");
}

/// One received push: path, headers, body.
type Push = (String, Vec<(String, String)>, Vec<u8>);

/// A local stand-in for a browser push service (answers 201 and records every push).
fn push_service() -> (String, Arc<Mutex<Vec<Push>>>) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let base = format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port());
    let received = Arc::new(Mutex::new(vec![]));
    let sink = received.clone();
    std::thread::spawn(move || {
        for stream in listener.incoming() {
            let Ok(mut stream) = stream else { continue };
            let mut reader = BufReader::new(stream.try_clone().unwrap());
            let mut line = String::new();
            reader.read_line(&mut line).unwrap();
            let path = line.split_whitespace().nth(1).unwrap_or("").to_owned();
            let mut headers = vec![];
            loop {
                let mut header = String::new();
                reader.read_line(&mut header).unwrap();
                let header = header.trim_end();
                if header.is_empty() {
                    break;
                }
                let (name, value) = header.split_once(':').unwrap();
                headers.push((name.trim().to_lowercase(), value.trim().to_owned()));
            }
            let length: usize = headers
                .iter()
                .find(|(n, _)| n == "content-length")
                .map(|(_, v)| v.parse().unwrap())
                .unwrap_or(0);
            let mut body = vec![0; length];
            reader.read_exact(&mut body).unwrap();
            sink.lock().unwrap().push((path, headers, body));
            let _ = stream.write_all(
                b"HTTP/1.1 201 Created\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
            );
        }
    });
    (base, received)
}

fn mailbox(name: &str) -> Value {
    for dir in [
        "../../.local/development-mailbox",
        ".local/development-mailbox",
    ] {
        let path = std::path::Path::new(dir).join(name);
        if path.exists() {
            let value = read_json(&path);
            let _ = std::fs::remove_file(path);
            return value;
        }
    }
    panic!("no email {name}");
}

#[test]
fn a_reported_violation_is_a_strike_with_an_email_a_push_and_a_notice() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let (push_base, pushes) = push_service();
    let (key, p256dh, auth, auth_b64) = webpush::browser_keys().unwrap();
    put(
        &mut alice,
        &format!("/push/subscriptions/{}", socialhub_client_core::uid()),
        json!({"endpoint": format!("{push_base}/push/alice"), "p256dh": p256dh, "auth": auth_b64}),
    )
    .unwrap();

    let text = "Buy now: my old bike, limited offer for friends.";
    let post = id(&alice.post(text, "met", None).unwrap());
    let r = bob.report_post_as(&post, "spam", "", true).unwrap();
    assert_eq!(r["result"], "removed");

    // A strike at once (published, then reported and confirmed).
    let standing = alice.get("/me/moderation").unwrap();
    assert_eq!(standing["active_strikes"], 1);
    assert_eq!(standing["strikes"][0]["source"], "report");

    // The in-app notice: the hidden post, the category and the link to the own profile with
    // the post pinned; nothing about who reported it.
    let notice = standing["notices"][0].clone();
    let nid = notice["id"].as_str().unwrap().to_owned();
    assert_eq!(notice["kind"], "post_hidden");
    assert_eq!(notice["post_id"], post.as_str());
    assert_eq!(notice["category"], "spam");
    assert_eq!(notice["seen"], false);
    assert_eq!(
        notice["link"],
        format!("/profile/own/posts/{post}?notice={nid}#posts")
    );
    let bob_id = id(&bob.account);
    for forbidden in [bob_id.as_str(), "bob"] {
        assert!(!standing["notices"].to_string().contains(forbidden));
    }

    // The email: plain text, the category, the deep link and the next step; no post content and
    // no reporter. Nothing says the account is deleted on a third strike.
    let mail = mailbox(&format!("moderation-{nid}"));
    assert!(mail["email"].as_str().unwrap().starts_with("alice-"));
    assert!(mail["subject"].as_str().unwrap().contains("hidden"));
    let body = mail["body"].as_str().unwrap();
    assert!(body.contains("Spam or ads"), "{body}");
    assert!(body.contains(&format!(
        "{}/profile/own/posts/{post}?notice={nid}#posts",
        s.base
    )));
    assert!(body.contains("This is your first strike"));
    assert!(body.contains("suspends your account until a person has reviewed it"));
    assert!(body.contains("not deleted"));
    for forbidden in [text, "Buy now", "bob", bob_id.as_str()] {
        assert!(!body.contains(forbidden), "email mentions {forbidden}");
    }

    // The web push: ids only (the browser words it).
    let got = std::mem::take(&mut *pushes.lock().unwrap());
    let mine: Vec<Value> = got
        .iter()
        .filter(|(path, _, _)| path == "/push/alice")
        .map(|(_, _, body)| {
            serde_json::from_slice(&webpush::decrypt(&key, &auth, body).unwrap()).unwrap()
        })
        .collect();
    assert_eq!(
        mine,
        [json!({"v":1,"moderation":{"notice":nid,"post":post,"kind":"post_hidden"}})]
    );

    // Seen: the app stops showing it as new.
    assert_eq!(
        alice
            .post_json("/me/moderation/notices/seen", json!({"ids":[nid]}))
            .unwrap()["seen"],
        1
    );
    assert_eq!(
        alice.get("/me/moderation").unwrap()["notices"][0]["seen"],
        true
    );
    // The author still sees the hidden post, marked restricted, with Appeal.
    let own = alice.feed_page(None, 50).unwrap();
    assert!(own["posts"]
        .as_array()
        .unwrap()
        .iter()
        .any(|p| p["id"] == post.as_str() && p["status"] == "restricted"));
}

#[test]
fn reevaluation_revokes_single_attempt_strikes_and_keeps_three_in_seven_days() {
    let s = system();
    let alice = s.user("alice", true);
    let bob = s.user("bob", true);
    let carol = s.user("carol", true);
    let dave = s.user("dave", true);
    let (a, b, c, d) = (
        id(&alice.account),
        id(&bob.account),
        id(&carol.account),
        id(&dave.account),
    );
    // Strikes as the old rule gave them: one per rejected attempt (the migration recorded an
    // attempt for each), plus a threat and a report strike that stay.
    let old = |strike: &str, account: &str, category: &str, days_ago: i64, source: &str| {
        s.sql(&format!(
            "INSERT INTO strikes(id,account_id,post_id,category,reason,created_at,expires_at,source,version_key)
             VALUES('{strike}','{account}','{strike}-post','{category}','r',now()-interval '{days_ago} days',now()-interval '{days_ago} days'+interval '30 days','{source}',{})",
            if source == "report" { format!("'{strike}-v'") } else { "NULL".into() }
        ));
        if source != "report" {
            s.sql(&format!(
                "INSERT INTO rejected_attempts(id,account_id,post_id,category,created_at,strike_id)
                 VALUES('{strike}-a','{account}','{strike}-post','{category}',now()-interval '{days_ago} days','{strike}')"
            ));
        }
    };
    old("a1", &a, "sexual", 2, "attempt");
    old("b1", &b, "spam", 6, "attempt");
    old("b2", &b, "spam", 4, "attempt");
    old("b3", &b, "hate", 2, "attempt");
    old("b4", &b, "threat", 1, "attempt");
    old("c1", &c, "spam", 20, "attempt");
    old("c2", &c, "spam", 10, "tag");
    old("d1", &d, "harassment", 3, "report");
    // Four strikes had suspended bob pending review.
    s.sql(&format!(
        "INSERT INTO account_restrictions(account_id,public_posts_until,suspended_until,review_required,updated_at)VALUES('{b}',now()+interval '5 days',now()+interval '30 days',true,now())"
    ));
    let active = |account: &str| {
        s.count(&format!(
            "SELECT count(*) FROM strikes WHERE account_id='{account}' AND revoked_at IS NULL"
        ))
    };

    // Dry run: says what would change, changes nothing.
    let dry = s
        .runtime
        .block_on(socialhub_server::strikes::reevaluate_attempt_strikes(
            &s.state, true,
        ))
        .unwrap();
    let summary: Vec<(String, String, String)> = dry
        .iter()
        .map(|e| {
            (
                e["action"].as_str().unwrap().into(),
                e["username"].as_str().unwrap().into(),
                e["strike"].as_str().unwrap().into(),
            )
        })
        .collect();
    let expected: Vec<(String, String, String)> = [
        ("revoke", "alice", "a1"),
        ("revoke", "bob", "b1"),
        ("revoke", "bob", "b2"),
        ("keep", "bob", "b3"),
        ("revoke", "carol", "c1"),
        ("revoke", "carol", "c2"),
    ]
    .iter()
    .map(|(x, y, z)| (x.to_string(), y.to_string(), z.to_string()))
    .collect();
    let mut sorted = summary.clone();
    sorted.sort();
    let mut want = expected.clone();
    want.sort();
    assert_eq!(sorted, want);
    let report = socialhub_server::strikes::reevaluation_report(&dry, true);
    assert!(report.contains("@alice"), "{report}");
    assert!(report.contains("sexual"));
    assert!(report.contains("5 revoked, 1 kept, 3 accounts (dry run: nothing changed)"));
    assert_eq!(
        (active(&a), active(&b), active(&c), active(&d)),
        (1, 4, 2, 1)
    );

    // For real.
    let done = s
        .runtime
        .block_on(socialhub_server::strikes::reevaluate_attempt_strikes(
            &s.state, false,
        ))
        .unwrap();
    assert_eq!(done.len(), 6);
    assert_eq!(
        (active(&a), active(&b), active(&c), active(&d)),
        (0, 2, 0, 1)
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM strikes WHERE revoked_note='{}'",
            socialhub_server::strikes::REEVALUATED_NOTE
        )),
        5
    );
    // Bob keeps the strike of his third attempt (counting all three) and the threat: two
    // strikes pause public posting but no longer suspend him.
    assert_eq!(
        s.count("SELECT count(*) FROM rejected_attempts WHERE strike_id='b3'"),
        3
    );
    let r = s.json(&format!(
        "SELECT json_build_object('suspended',suspended_until IS NOT NULL,'review',review_required,'paused',public_posts_until>now()) FROM account_restrictions WHERE account_id='{b}'"
    ));
    assert_eq!(r, json!({"suspended":false,"review":false,"paused":true}));
    // Revoked attempts count again for new attempts within 7 days.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM rejected_attempts WHERE account_id='{a}' AND strike_id IS NULL"
        )),
        1
    );
    // Running it again changes nothing.
    let again = s
        .runtime
        .block_on(socialhub_server::strikes::reevaluate_attempt_strikes(
            &s.state, false,
        ))
        .unwrap();
    assert!(again.is_empty(), "{again:?}");
}
