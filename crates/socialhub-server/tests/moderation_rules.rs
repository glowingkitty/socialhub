//! Equal rules for every post (docs/specs/posting.md "Strikes", "Reports", "Editing",
//! "Comments"; owner decisions 30 Nov 2026): reported met and close-friends posts get strikes
//! like public ones, at most one per post version; a report gets its answer at once and the
//! same version always gets the same answer without a second model call; edits are new
//! versions (public ones checked before they show); comments inherit their post's audience;
//! appeals and human-review requests reach the admin queue; a third strike suspends pending a
//! person's review; statements of reasons; the paid partnership label and its nudge. The
//! moderation provider is the deterministic mock.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_server::moderation::mock_calls;

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn marker() -> String {
    format!("m{}", uuid::Uuid::new_v4().simple())
}

/// Alice with Bob, Carol and Dave connected to her (all in her met audience).
fn circle(s: &System) -> (Sdk, Sdk, Sdk, Sdk) {
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    let mut dave = s.user("dave", true);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    connect(&mut alice, &mut dave);
    (alice, bob, carol, dave)
}

fn texts(c: &mut Sdk) -> Vec<String> {
    c.feed_page(None, 100).unwrap()["posts"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|p| p["body_access"] == "available")
        .filter_map(|p| p["text"].as_str().map(str::to_owned))
        .collect()
}

fn comments(c: &mut Sdk, post: &str) -> Vec<Value> {
    c.replies_page(post, None, 50).unwrap()["posts"]
        .as_array()
        .unwrap()
        .clone()
}

fn strikes(s: &System, who: &Sdk) -> i64 {
    s.count(&format!(
        "SELECT count(*) FROM strikes WHERE account_id='{}' AND revoked_at IS NULL",
        id(&who.account)
    ))
}

#[test]
fn a_reported_private_post_gets_an_answer_a_strike_and_a_statement_of_reasons() {
    let s = system();
    let (mut alice, mut bob, mut carol, _) = circle(&s);
    let threat = id(&alice.post("I will hurt you, Bob.", "met", None).unwrap());
    let r = bob.report_post_as(&threat, "violence", "", true).unwrap();
    assert_eq!(r["result"], "removed");
    assert_eq!(r["restricted"], true);
    assert_eq!(r["hidden"], true);
    assert_eq!(r["stored"], false);
    assert!(r["message"].as_str().unwrap().contains("removed"));
    // Hidden for everyone else at once, automatically.
    assert!(!texts(&mut carol).contains(&"I will hurt you, Bob.".to_string()));
    // The category is stored with the report (DSA reason), decided by the model.
    let stored = s.json(&format!(
        "SELECT json_build_object('category',category,'status',status,'by',decision->>'by') FROM reports WHERE target_id='{threat}'"
    ));
    assert_eq!(
        stored,
        json!({"category":"violence","status":"actioned","by":"model"})
    );
    // The author: a strike and statements of reasons on the post and in the standing.
    assert_eq!(strikes(&s, &alice), 1);
    let standing = alice.get("/me/moderation").unwrap();
    assert_eq!(standing["active_strikes"], 1);
    let st = &standing["strikes"][0]["statement"];
    assert_eq!(st["decision"], "strike");
    assert_eq!(st["automated"], true);
    assert_eq!(st["category"], "threat");
    assert_eq!(st["appeal"]["route"], format!("/posts/{threat}/appeal"));
    assert!(st["guideline"]
        .as_str()
        .unwrap()
        .starts_with("/legal/guidelines#"));
    let own = alice.get(&format!("/posts/{threat}")).unwrap();
    assert_eq!(own["status"], "restricted");
    assert_eq!(own["moderation"]["statement"]["decision"], "removed");
    assert_eq!(own["moderation"]["statement"]["automated"], true);
    thaw(&s, &mut alice);
    // Old reasons still work and map to a category.
    let other = id(&alice.post("see you at the picnic", "met", None).unwrap());
    let r = bob.report_post(&other, "toxic", "").unwrap();
    assert_eq!(r["result"], "allowed");
    assert_eq!(
        s.json(&format!(
            "SELECT to_json(category) FROM reports WHERE target_id='{other}'"
        )),
        json!("harassment")
    );
    // Unreported private posts are never scanned and never get strikes.
    alice.post("I will kill you", "met", None).unwrap();
    assert_eq!(strikes(&s, &alice), 0);
}

#[test]
fn mass_reports_give_one_strike_and_the_same_version_the_same_answer() {
    let s = system();
    let (mut alice, mut bob, mut carol, mut dave) = circle(&s);
    let m = marker();
    let bad = id(&alice
        .post(&format!("{m} you are worthless"), "met", None)
        .unwrap());
    // Carol and Dave opened the post before it was removed (their devices hold its key).
    let mut keys = vec![];
    for reporter in [&mut carol, &mut dave] {
        let record = reporter.get(&format!("/posts/{bad}")).unwrap();
        keys.push(reporter.post_key(&record).unwrap());
    }
    let first = bob.report_post_as(&bad, "harassment", "", true).unwrap();
    assert_eq!(first["result"], "removed");
    assert_eq!(mock_calls(&m), 1);
    for (reporter, key) in [&mut carol, &mut dave].into_iter().zip(keys) {
        let r = reporter
            .report("post", &bad, "spam", "", json!({"post_key":key}))
            .unwrap();
        assert_eq!(r["result"], "removed");
        assert_eq!(r["stored"], true, "the stored answer, no new check");
    }
    assert_eq!(
        mock_calls(&m),
        1,
        "no second model call for the same version"
    );
    assert_eq!(strikes(&s, &alice), 1, "mass reports never stack strikes");
    // Reporting again returns the same answer too.
    assert_eq!(
        bob.report("post", &bad, "harassment", "", json!({}))
            .unwrap()["result"],
        "removed"
    );
    // An allowed version: the same answer for everyone, one call, no strike; the reporter may
    // keep it in their feed.
    let m2 = marker();
    let fine = id(&alice.post(&format!("{m2} picnic"), "met", None).unwrap());
    let r = bob.report_post_as(&fine, "other", "", false).unwrap();
    assert_eq!(
        (r["result"].clone(), r["hidden"].clone()),
        (json!("allowed"), json!(false))
    );
    assert!(texts(&mut bob).contains(&format!("{m2} picnic")));
    let r = carol.report_post_as(&fine, "harassment", "", true).unwrap();
    assert_eq!(
        (r["result"].clone(), r["stored"].clone()),
        (json!("allowed"), json!(true))
    );
    assert!(!texts(&mut carol).contains(&format!("{m2} picnic")));
    assert_eq!(mock_calls(&m2), 1);
    assert_eq!(strikes(&s, &alice), 1);
    // The stored answer holds no content: only a keyed version hash and the outcome.
    let row = s.json(&format!(
        "SELECT row_to_json(c) FROM post_version_checks c WHERE post_id='{fine}'"
    ));
    assert!(!row.to_string().contains(&m2));
    assert_eq!(row["version_key"].as_str().unwrap().len(), 64);
}

#[test]
fn expired_post_report_leaves_only_the_original_date_and_outcome() {
    let s = system();
    let (mut alice, mut bob, mut carol, _) = circle(&s);
    let mark = marker();
    let post = id(&alice.post(&format!("{mark} picnic"), "met", None).unwrap());
    let first = bob
        .report_post_as(&post, "other", "private report note", false)
        .unwrap();
    let report = id(&first);
    s.sql(&format!(
        "UPDATE reports SET decided_at = now() - interval '184 days' WHERE id = '{report}'"
    ));
    s.maintain();
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM reports WHERE id='{report}'")),
        0
    );
    let stored = s.json(&format!(
        "SELECT row_to_json(r) FROM expired_post_report_receipts r WHERE post_id='{post}'"
    ));
    assert_eq!(stored.as_object().unwrap().len(), 4);
    assert_eq!(stored["outcome"], "allowed");
    assert_eq!(stored["receipt_key"].as_str().unwrap().len(), 64);
    assert!(!stored
        .to_string()
        .contains(bob.account["id"].as_str().unwrap()));
    assert!(!stored.to_string().contains("private report note"));

    let receipt = bob.post_report_receipt(&post).unwrap();
    assert_eq!(receipt["reported_at"], first["reported_at"]);
    assert_eq!(receipt["result"], "allowed");
    assert_eq!(receipt["id"], "");
    assert!(receipt.get("human_review").is_none());
    assert!(carol.post_report_receipt(&post).unwrap().is_null());
    let repeat = bob.report_post_as(&post, "hate", "", false).unwrap();
    assert_eq!(repeat["reported_at"], first["reported_at"]);
    assert_eq!(repeat["hidden"], false);
    assert_eq!(mock_calls(&mark), 1);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM reports WHERE target_id='{post}'"
        )),
        0
    );

    let edit = alice
        .edit_post(&post, &json!({"text": format!("{mark} garden picnic")}))
        .unwrap();
    assert_eq!(edit["applied"], true);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM expired_post_report_receipts WHERE post_id='{post}'"
        )),
        0
    );
    assert!(bob.post_report_receipt(&post).unwrap().is_null());
    let next = bob.report_post_as(&post, "other", "", false).unwrap();
    assert_ne!(next["id"], "");
    assert_eq!(mock_calls(&mark), 2);
}

#[test]
fn an_edited_version_is_checked_fresh() {
    let s = system();
    let (mut alice, mut bob, mut carol, _) = circle(&s);
    let m = marker();
    let post = id(&alice.post(&format!("{m} hello"), "met", None).unwrap());
    assert!(bob.post_report_receipt(&post).unwrap().is_null());
    let first = bob.report_post_as(&post, "other", "", false).unwrap();
    assert_eq!(first["result"], "allowed");
    assert!(first["reported_at"].is_string());
    let receipt = bob.post_report_receipt(&post).unwrap();
    assert_eq!(receipt["id"], first["id"]);
    assert_eq!(receipt["reported_at"], first["reported_at"]);
    assert_eq!(carol.post_report_receipt(&post).unwrap(), Value::Null);
    let repeat = bob.report_post_as(&post, "hate", "", false).unwrap();
    assert_eq!(repeat["id"], first["id"]);
    assert_eq!(mock_calls(&m), 1);
    let r = alice
        .edit_post(&post, &json!({"text": format!("{m} you are worthless")}))
        .unwrap();
    assert_eq!(
        (r["applied"].clone(), r["revision"].clone()),
        (json!(true), json!(1))
    );
    // Readers see the new text, the revision and the edited mark.
    let view = carol.feed_page(None, 50).unwrap()["posts"]
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"] == post.as_str())
        .cloned()
        .unwrap();
    assert_eq!(view["text"], format!("{m} you are worthless"));
    assert_eq!(view["revision"], 1);
    assert!(view["edited_at"].is_string());
    assert!(bob.post_report_receipt(&post).unwrap().is_null());
    let r = bob.report_post_as(&post, "harassment", "", true).unwrap();
    assert_ne!(r["id"], first["id"]);
    assert_eq!(
        (r["result"].clone(), r["stored"].clone()),
        (json!("removed"), json!(false))
    );
    assert_eq!(mock_calls(&m), 2, "one check per version");
    assert_eq!(strikes(&s, &alice), 1);
}

#[test]
fn edits_keep_the_audience_and_a_failing_public_edit_keeps_the_old_version() {
    let s = system();
    let (mut alice, mut bob, _, _) = circle(&s);
    let post = id(&alice.post("Market at noon.", "public", None).unwrap());
    let r = alice
        .edit_post(&post, &json!({"text":"I will kill you"}))
        .unwrap();
    assert_eq!(r["status"], "blocked");
    assert_eq!(r["applied"], false);
    assert_eq!(r["moderation"]["statement"]["decision"], "not_published");
    assert_eq!(post_body(&mut bob, &post)["text"], "Market at noon.");
    assert_eq!(
        strikes(&s, &alice),
        1,
        "strike rules as for a new public post"
    );
    thaw(&s, &mut alice);
    // A held edit is not applied either.
    let r = alice
        .edit_post(&post, &json!({"text":"Shut up, idiot."}))
        .unwrap();
    assert_eq!(
        (r["status"].clone(), r["applied"].clone()),
        (json!("held"), json!(false))
    );
    assert_eq!(post_body(&mut bob, &post)["text"], "Market at noon.");
    // A fine edit applies, with a location.
    let r = alice
        .edit_post(
            &post,
            &json!({"text":"Market at one.","location":{"precision":"city","label":"Berlin","lat_e6":52520000,"lon_e6":13405000}}),
        )
        .unwrap();
    assert_eq!(
        (r["status"].clone(), r["revision"].clone()),
        (json!("published"), json!(1))
    );
    let body = post_body(&mut bob, &post);
    assert_eq!(body["text"], "Market at one.");
    assert_eq!(body["location"]["label"], "Berlin");
    let record = bob.get(&format!("/posts/{post}")).unwrap();
    assert_eq!(record["header"]["revision"], 1);
    assert!(record["edited_at"].is_string());
    // A private edit is not scanned and keeps the content key (share links keep working).
    let private = id(&alice.post("see you soon", "met", None).unwrap());
    let link = alice.post_share_link(&private).unwrap();
    alice
        .edit_post(
            &private,
            &json!({"text":"I will kill you (a quote)","location":null}),
        )
        .unwrap();
    assert_eq!(
        post_body(&mut bob, &private)["text"],
        "I will kill you (a quote)"
    );
    let token = link["url_path"]
        .as_str()
        .unwrap()
        .trim_start_matches("/s/")
        .to_owned();
    let mut stranger = s.client();
    let opened = stranger.open_shared_post(&token, &link["key"]).unwrap();
    assert_eq!(opened["body"]["text"], "I will kill you (a quote)");
    assert_eq!(opened["previous_versions"][0]["text"], "see you soon");
    let raw = stranger.get(&format!("/shared/{token}")).unwrap();
    assert!(raw["versions"][0].get("wrapped_key").is_none());
    assert!(raw["versions"][0]["payload"].get("text").is_none());
    alice.stop_sharing_post(&private).unwrap();
    fail(
        stranger.open_shared_post(&token, &link["key"]),
        "share_link_expired",
    );
    let new_link = alice.post_share_link(&private).unwrap();
    let new_token = new_link["url_path"]
        .as_str()
        .unwrap()
        .trim_start_matches("/s/");
    let reopened = stranger
        .open_shared_post(new_token, &new_link["key"])
        .unwrap();
    assert_eq!(reopened["previous_versions"], json!([]));

    // The audience cannot change by an edit, and others cannot edit.
    fail(
        bob.edit_post(&private, &json!({"text":"x"})),
        "not_your_post",
    );
    // An audience change after an edit keeps the revision.
    let moved = id(&alice.post("Coffee tomorrow", "met", None).unwrap());
    alice
        .edit_post(&moved, &json!({"text":"Coffee on Sunday"}))
        .unwrap();
    assert_eq!(
        alice.change_post_audience(&moved, "public").unwrap()["status"],
        "published"
    );
    let record = bob.get(&format!("/posts/{moved}")).unwrap();
    assert_eq!(record["header"]["revision"], 1);
    assert_eq!(record["payload"]["text"], "Coffee on Sunday");
}

#[test]
fn comments_inherit_the_audience_and_are_checked_like_posts() {
    let s = system();
    let (mut alice, mut bob, mut carol, _) = circle(&s);
    // Public post: comments are public and checked before they appear.
    let public = id(&alice.post("Garden day!", "public", None).unwrap());
    let r = bob.post("I will kill you", "met", Some(&public)).unwrap();
    assert_eq!(r["status"], "blocked");
    assert!(comments(&mut carol, &public).is_empty());
    assert_eq!(strikes(&s, &bob), 1);
    thaw(&s, &mut bob);
    let ok = bob
        .post("Lovely, see you there", "met", Some(&public))
        .unwrap();
    assert_eq!(ok["status"], "published");
    let list = comments(&mut carol, &public);
    assert_eq!(list.len(), 1);
    assert_eq!(list[0]["visibility"], "public");
    assert_eq!(list[0]["text"], "Lovely, see you there");
    // Carol is not connected to Bob: her device cannot tell, so links stay plain text.
    assert_eq!(list[0]["met_author"], false);
    // The post's author knows her own connections.
    assert_eq!(comments(&mut alice, &public)[0]["met_author"], true);
    // Comments are text only.
    fail(
        bob.post_with_location(
            "with a place",
            "public",
            Some(&public),
            Some(json!({"precision":"city","label":"Berlin","lat_e6":52520000,"lon_e6":13405000})),
        ),
        "comments_are_text_only",
    );

    // Private post: the comment is sealed for the post's audience; reported, it gets a strike.
    let private = id(&alice.post("Dinner on Friday?", "met", None).unwrap());
    let c = id(&bob
        .post("you are worthless", "public", Some(&private))
        .unwrap());
    let record = carol.get(&format!("/posts/{c}")).unwrap();
    assert_eq!(record["header"]["visibility"], "private");
    assert_eq!(
        comments(&mut carol, &private)[0]["text"],
        "you are worthless"
    );
    assert_eq!(comments(&mut carol, &private)[0]["met_author"], true);
    let r = carol.report_post_as(&c, "harassment", "", true).unwrap();
    assert_eq!(r["result"], "removed");
    assert_eq!(strikes(&s, &bob), 1);
    assert!(comments(&mut alice, &private).is_empty());
}

#[test]
fn the_post_author_deletes_any_comment_under_their_post() {
    let s = system();
    let (mut alice, mut bob, mut carol, _) = circle(&s);
    let post = id(&alice.post("Photos later", "met", None).unwrap());
    let c1 = id(&bob.post("first", "met", Some(&post)).unwrap());
    let c2 = id(&bob.post("second", "met", Some(&post)).unwrap());
    fail(carol.delete_comment(&post, &c1), "404");
    let r = alice.delete_comment(&post, &c1).unwrap();
    assert_eq!(r["by"], "post_author");
    assert_eq!(bob.delete_comment(&post, &c2).unwrap()["by"], "author");
    assert!(comments(&mut carol, &post).is_empty());
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id IN ('{c1}','{c2}')"
        )),
        0
    );
    // Only comments of that post.
    let other = id(&alice.post("Another", "met", None).unwrap());
    let c3 = id(&bob.post("third", "met", Some(&other)).unwrap());
    fail(alice.delete_comment(&post, &c3), "404");
}

#[test]
fn comments_and_edits_are_rate_limited() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.account.comments.minute = Some(2);
        s.limits.account.post_edits.minute = Some(2);
    });
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let post = id(&alice.post("Tea?", "met", None).unwrap());
    for i in 0..2 {
        bob.post(&format!("yes {i}"), "met", Some(&post)).unwrap();
    }
    fail(
        bob.post("one more", "met", Some(&post)),
        "comment_rate_limited",
    );
    for i in 0..2 {
        alice
            .edit_post(&post, &json!({"text": format!("Tea at {i}?")}))
            .unwrap();
    }
    fail(
        alice.edit_post(&post, &json!({"text":"Tea at 5?"})),
        "edit_rate_limited",
    );
    // Root posts keep their own limit.
    alice.post("Still posting", "met", None).unwrap();
}

#[test]
fn human_review_requests_and_appeals_go_to_the_admin_queue() {
    let s = system();
    let (mut alice, mut bob, _, _) = circle(&s);
    let fine = id(&alice.post("see you at the lake", "met", None).unwrap());
    let r = bob
        .report_post_as(&fine, "harassment", "it's a dog whistle", true)
        .unwrap();
    assert_eq!(r["result"], "allowed");
    let report = r["id"].as_str().unwrap().to_owned();
    assert_eq!(
        bob.report_human_review(&report, "please look").unwrap()["status"],
        "review_requested"
    );
    fail(alice.report_human_review(&report, ""), "404");
    // A false positive: the author appeals; a person upholds it.
    let bad = id(&alice.post("I will hurt you, Bob.", "met", None).unwrap());
    bob.report_post_as(&bad, "violence", "", true).unwrap();
    let appeal = alice.appeal_post(&bad, "it's a line from a play").unwrap();
    assert_eq!(appeal["status"], "open");
    assert!(appeal["strike_id"].is_string());
    // Idempotent while open; nothing to appeal on a fine post.
    assert_eq!(alice.appeal_post(&bad, "").unwrap()["id"], appeal["id"]);
    fail(alice.appeal_post(&fine, ""), "nothing_to_appeal");
    assert_eq!(
        alice.get(&format!("/posts/{bad}")).unwrap()["appeal"]["status"],
        "open"
    );
    assert_eq!(
        alice.get("/me/moderation").unwrap()["strikes"][0]["appeal"],
        "open"
    );
    let queue = s
        .runtime
        .block_on(socialhub_server::reports::queue(&s.state))
        .unwrap();
    let reviewed = queue
        .iter()
        .find(|q| q["kind"] == "report" && q["id"] == report.as_str())
        .unwrap();
    assert!(reviewed["review_requested_at"].is_string());
    assert_eq!(reviewed["category"], "harassment");
    assert!(queue
        .iter()
        .any(|q| q["kind"] == "appeal" && q["id"] == appeal["id"]));
    s.runtime
        .block_on(socialhub_server::reports::decide(
            &s.state,
            appeal["id"].as_str().unwrap(),
            "allow",
            "a quote",
        ))
        .unwrap();
    assert_eq!(strikes(&s, &alice), 0);
    assert_eq!(
        alice.get(&format!("/posts/{bad}")).unwrap()["status"],
        "published"
    );
    // The person's answer is the stored answer from now on.
    let mut carol = s.user("carol2", true);
    connect(&mut alice, &mut carol);
    assert_eq!(
        carol.report_post_as(&bad, "violence", "", true).unwrap()["result"],
        "allowed"
    );
}

#[test]
fn a_third_strike_suspends_pending_review_and_never_deletes_the_account() {
    let s = system();
    let (mut alice, mut bob, mut carol, mut dave) = circle(&s);
    for (n, r) in [&mut bob, &mut carol, &mut dave].into_iter().enumerate() {
        let p = id(&alice
            .post(&format!("you are worthless {n}"), "met", None)
            .unwrap());
        assert_eq!(
            r.report_post_as(&p, "harassment", "", true).unwrap()["result"],
            "removed"
        );
    }
    let standing = alice.get("/me/moderation").unwrap();
    assert_eq!(standing["active_strikes"], 3);
    assert_eq!(standing["suspended"], true);
    assert_eq!(standing["review_pending"], true);
    assert_eq!(standing["restrictions"][0]["decision"], "suspended");
    assert_eq!(standing["restrictions"][0]["automated"], true);
    fail(
        alice.post("while suspended", "met", None),
        "account_suspended",
    );
    // Pending suspensions come first in the admin queue.
    let other = id(&bob.post("Shut up, idiot.", "public", None).unwrap());
    let queue = s
        .runtime
        .block_on(socialhub_server::reports::queue(&s.state))
        .unwrap();
    assert_eq!(queue[0]["kind"], "suspension");
    assert_eq!(queue[0]["account"], id(&alice.account).as_str());
    assert!(queue.iter().any(|q| q["id"] == other.as_str()));
    // The suspension outlasts its days until a person reviews it.
    s.state
        .clock_offset
        .store(40 * 86_400, std::sync::atomic::Ordering::Relaxed);
    fail(
        alice.post("still suspended", "met", None),
        "account_suspended",
    );
    // Nothing deletes it automatically, not even the guest expiry.
    s.sql(&format!(
        "UPDATE accounts SET device_origin=true, last_seen_at=now()-interval '400 days' WHERE id='{}'",
        id(&alice.account)
    ));
    s.runtime
        .block_on(socialhub_server::privacy::expire_inactive_guests(&s.state))
        .unwrap();
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM accounts WHERE id='{}'",
            id(&alice.account)
        )),
        1
    );
    s.sql(&format!(
        "UPDATE accounts SET device_origin=false WHERE id='{}'",
        id(&alice.account)
    ));
    // A person lifts it.
    s.runtime
        .block_on(socialhub_server::strikes::lift(
            &s.state, "alice", "reviewed",
        ))
        .unwrap();
    alice.post("back", "met", None).unwrap();
}

#[test]
fn paid_partnership_labels_and_the_promotion_nudge() {
    let s = system();
    let (mut alice, mut bob, _, _) = circle(&s);
    // A normal public post publishes directly.
    let plain = alice.post("Sunny market today.", "public", None).unwrap();
    assert_eq!(plain["status"], "published");
    // A post that looks like paid promotion asks first and is shown to nobody yet.
    let promo = alice
        .post("New shoes, sponsored by Acme.", "public", None)
        .unwrap();
    assert_eq!(promo["status"], "needs_paid_promotion_answer");
    let pid = id(&promo);
    assert!(!texts(&mut bob).contains(&"New shoes, sponsored by Acme.".to_string()));
    let own = alice.get(&format!("/posts/{pid}")).unwrap();
    assert_eq!(own["moderation"]["needs_paid_promotion_answer"], true);
    // The answer publishes it without a second check, never a strike.
    let calls = mock_calls("sponsored by Acme");
    let r = alice.set_paid_partnership(&pid, true).unwrap();
    assert_eq!(
        (r["status"].clone(), r["paid_partnership"].clone()),
        (json!("published"), json!(true))
    );
    assert_eq!(mock_calls("sponsored by Acme"), calls);
    let view = |c: &mut Sdk, id: &str| -> Value {
        c.feed_page(None, 50).unwrap()["posts"]
            .as_array()
            .unwrap()
            .iter()
            .find(|p| p["id"] == id)
            .cloned()
            .unwrap()
    };
    assert_eq!(view(&mut bob, &pid)["paid_partnership"], true);
    assert_eq!(view(&mut bob, &id(&plain))["paid_partnership"], false);
    // Cleared at any time.
    alice.set_paid_partnership(&pid, false).unwrap();
    assert_eq!(view(&mut bob, &pid)["paid_partnership"], false);
    assert_eq!(strikes(&s, &alice), 0);
    // Answered up front ("no"): no question.
    let r = alice
        .post_payload(
            json!({"text":"Use my code GARDEN for my own prints","paid_partnership":false}),
            "public",
            None,
        )
        .unwrap();
    assert_eq!(r["status"], "published");
    // Met and close friends: the label is inside the encrypted body; the server never sees it.
    let private = id(&alice
        .post_payload(
            json!({"text":"Sponsored by Acme","paid_partnership":true}),
            "met",
            None,
        )
        .unwrap());
    assert_eq!(view(&mut bob, &private)["paid_partnership"], true);
    alice.set_paid_partnership(&private, false).unwrap();
    assert_eq!(view(&mut bob, &private)["paid_partnership"], false);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id='{private}' AND paid_partnership IS NOT NULL"
        )),
        0
    );
}

#[test]
fn post_edit_window_closes_after_twelve_hours_or_engagement() {
    let s = system();
    let (mut alice, mut bob, mut carol, mut dave) = circle(&s);
    let expired = id(&alice.post("Let's get tea.", "met", None).unwrap());
    s.sql(&format!(
        "UPDATE posts SET created_at=now()-interval '12 hours' WHERE id='{expired}'"
    ));
    fail(
        alice.edit_post(&expired, &json!({"text":"Let's get tea!"})),
        "post_edit_window_expired",
    );

    let discussed = id(&alice.post("Tea for all?", "met", None).unwrap());
    let first = id(&bob.post("Yes", "met", Some(&discussed)).unwrap());
    carol.post("Yes", "met", Some(&discussed)).unwrap();
    assert_eq!(
        alice
            .edit_post(&discussed, &json!({"text":"Tea for everybody?"}))
            .unwrap()["applied"],
        true,
    );
    dave.post("Yes", "met", Some(&first)).unwrap();
    bob.delete_comment(&discussed, &first).unwrap();
    fail(
        alice.edit_post(&discussed, &json!({"text":"Tea for everyone?"})),
        "post_edit_engagement_locked",
    );

    let popular = id(&alice.post("Coffee?", "public", None).unwrap());
    let mut eve = s.user("eve", true);
    for reader in [&mut bob, &mut carol, &mut dave, &mut eve] {
        reader.like(&popular, true).unwrap();
    }
    eve.like(&popular, true).unwrap(); // Repeating a like does not increase the count.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id='{popular}' AND engagement_edit_locked"
        )),
        0,
    );
    let mut frank = s.user("frank", true);
    frank.like(&popular, true).unwrap();
    frank.like(&popular, false).unwrap();
    fail(
        alice.edit_post(&popular, &json!({"text":"Coffee!"})),
        "post_edit_engagement_locked",
    );
}

#[test]
fn public_edit_that_changes_meaning_keeps_the_published_version() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let post = id(&alice.post("Tea on Saturday", "public", None).unwrap());
    assert_eq!(
        alice
            .edit_post(&post, &json!({"text":"Tea on Saturday!"}))
            .unwrap()["applied"],
        true,
    );
    fail(
        alice.edit_post(
            &post,
            &json!({"text":"Tea on Sunday meaning-change-test-marker"}),
        ),
        "post_edit_changes_meaning",
    );
    let visible = bob.get(&format!("/posts/{post}")).unwrap();
    assert_eq!(visible["payload"]["text"], "Tea on Saturday!");
    assert_eq!(visible["header"]["revision"], 1);
}

#[test]
fn post_edit_history_opens_signed_revisions_for_their_original_audience() {
    let s = system();
    let (mut alice, mut bob, _, _) = circle(&s);
    let mut stranger = s.user("stranger", true);
    let post = id(&alice.post("Meet for tea.", "met", None).unwrap());
    alice
        .edit_post(&post, &json!({"text":"Meet for tea!"}))
        .unwrap();
    alice
        .edit_post(&post, &json!({"text":"Meet for coffee."}))
        .unwrap();

    let versions = bob.post_edit_history(&post).unwrap();
    assert_eq!(versions["versions"][0]["text"], "Meet for tea!");
    assert_eq!(versions["versions"][0]["revision"], 1);
    assert_eq!(versions["versions"][1]["text"], "Meet for tea.");
    fail(stranger.post_edit_history(&post), "404");

    alice.change_post_audience(&post, "public").unwrap();
    assert_eq!(
        stranger.post_edit_history(&post).unwrap()["versions"],
        json!([])
    );
    alice
        .edit_post(&post, &json!({"text":"Meet for coffee!"}))
        .unwrap();
    let history = stranger.post_edit_history(&post).unwrap();
    assert_eq!(s.client().post_edit_history(&post).unwrap(), history);
    assert_eq!(history["versions"].as_array().unwrap().len(), 1);
    assert_eq!(history["versions"][0]["text"], "Meet for coffee.");
    assert_eq!(
        bob.post_edit_history(&post).unwrap()["versions"]
            .as_array()
            .unwrap()
            .len(),
        3
    );

    alice.delete_post(&post).unwrap();
    fail(bob.post_edit_history(&post), "404");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM post_edit_history WHERE post_id='{post}'"
        )),
        0
    );
}
