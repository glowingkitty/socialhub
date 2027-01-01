//! Protect people from threats and hate (owner, 1 Jan 2027): message requests need a plan, a
//! gift month included; public posts and events need one connection by a scanned code with
//! someone who has or had a plan; a verified threat freezes the account at once, with one
//! request for a human review; unverified reports never do.
mod common;
use common::*;
use serde_json::{json, Value};

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.promo.slots = 0;
        s.limits.message_requests_need_plan = true;
        s.limits.public_needs_meeting = true;
    })
}
fn standing(c: &mut Sdk) -> Value {
    c.get("/me/moderation").unwrap()
}
fn decide(s: &System, id: &str, action: &str) -> Value {
    s.runtime
        .block_on(socialhub_server::reports::decide(&s.state, id, action, ""))
        .unwrap()
}
fn gift(s: &System, account: &str, from: &str, until: &str) {
    s.sql(&format!("INSERT INTO promo_grants(account_id,granted_at,expires_at) VALUES('{account}',now()+interval '{from}',now()+interval '{until}')"));
}

#[test]
fn message_requests_need_a_plan_and_a_gift_month_counts() {
    let s = system();
    let mut free = s.user("pm_free", false);
    let mut gifted = s.user("pm_gifted", false);
    let mut lapsed = s.user("pm_lapsed", false);
    let mut paid = s.user("pm_paid", true);
    let mut target = s.user("pm_target", false);
    let to = id(&target.account);
    gift(&s, &id(&gifted.account), "0 days", "30 days");
    gift(&s, &id(&lapsed.account), "-40 days", "-10 days");

    fail(free.send_message_request(&to, "Hi"), "plan_required");
    fail(lapsed.send_message_request(&to, "Hi"), "plan_required");
    let sent = gifted.send_message_request(&to, "Hi").unwrap();
    paid.send_message_request(&to, "Hi").unwrap();

    // The gift month ends: the request already sent stays and can still be accepted.
    s.sql("UPDATE promo_grants SET expires_at=now()-interval '1 day'");
    assert_eq!(
        id(&gifted.send_message_request(&to, "Hi").unwrap()),
        id(&sent)
    );
    target.accept_message_request(&id(&sent)).unwrap();
}

#[test]
fn public_posts_need_one_scan_with_someone_who_has_or_had_a_plan() {
    let s = system();
    let mut alice = s.user("pp_alice", true);
    let mut second = s.user("pp_second", false);
    let mut once = s.user("pp_once", false);
    gift(&s, &id(&once.account), "-90 days", "-60 days");

    fail(alice.post("Hello", "public", None), "public_needs_meeting");
    alice.post("Hello friends", "met", None).unwrap();
    // One's own second, free account does not count.
    connect(&mut alice, &mut second);
    fail(alice.post("Hello", "public", None), "public_needs_meeting");
    // Nor does a connection made without a scanned code.
    connect(&mut alice, &mut once);
    let me = id(&alice.account);
    s.sql(&format!("UPDATE accounts SET public_unlocked_at=NULL WHERE id='{me}'; UPDATE connection_requests SET via='chat'"));
    fail(alice.post("Hello", "public", None), "public_needs_meeting");
    // Someone who once had a plan, scanned in person, does; and it stays afterwards.
    s.sql("UPDATE connection_requests SET via='qr'");
    alice.post("Hello", "public", None).unwrap();
    s.sql("DELETE FROM promo_grants; UPDATE connection_requests SET via='chat'");
    alice.post("Hello again", "public", None).unwrap();
    // The plan is still needed as well: the scan alone does not publish.
    fail(
        once.post("Hello", "public", None),
        "validated_paid_profile_required",
    );
}

#[test]
fn a_rejected_threat_freezes_at_once_with_one_review_request() {
    let s = system();
    let mut alice = s.user("fr_alice", true);
    let mut bob = s.user("fr_bob", true);
    let mut carol = s.user("fr_carol", true);
    connect(&mut alice, &mut bob);

    let r = alice.post("I will kill you", "public", None).unwrap();
    assert_eq!(r["status"], "blocked");
    let me = standing(&mut alice);
    assert_eq!(me["suspended"], true);
    assert_eq!(me["active_strikes"], 1);
    assert_eq!(me["freeze"]["category"], "threat");
    assert_eq!(me["freeze"]["can_request_review"], true);
    assert_eq!(me["notices"][0]["kind"], "account_frozen");

    // No posts of any audience, comments or requests; reading goes on.
    fail(alice.post("Hi", "met", None), "account_suspended");
    fail(
        alice.send_message_request(&id(&carol.account), "Hi"),
        "account_suspended",
    );
    alice.get("/feed").unwrap();

    // One review request per freeze; asking again, also by the post's appeal, is the same one.
    let asked = alice
        .post_json(
            "/me/moderation/freeze/review",
            json!({"note":"A film quote"}),
        )
        .unwrap();
    assert_eq!(asked["status"], "open");
    let again = alice.appeal_post(&id(&r), "please").unwrap();
    assert_eq!(id(&again), id(&asked));
    assert_eq!(s.count("SELECT count(*) FROM appeals"), 1);
    decide(&s, &id(&asked), "remove");
    let me = standing(&mut alice);
    assert_eq!(me["suspended"], true);
    assert_eq!(me["freeze"]["review"], "rejected");
    let third = alice
        .post_json("/me/moderation/freeze/review", json!({}))
        .unwrap();
    assert_eq!(third["status"], "rejected");
    assert_eq!(s.count("SELECT count(*) FROM appeals"), 1);

    // It has no end date, and removing another strike does not end it.
    let account = id(&alice.account);
    s.sql(&format!("INSERT INTO strikes(id,account_id,category,reason,source,created_at,expires_at) VALUES('other','{account}','spam','x','report',now(),now()+interval '30 days')"));
    s.runtime
        .block_on(socialhub_server::strikes::remove_strike(
            &s.state, "other", "",
        ))
        .unwrap();
    s.state
        .clock_offset
        .store(40 * 86_400, std::sync::atomic::Ordering::Relaxed);
    assert_eq!(standing(&mut alice)["suspended"], true);
    fail(alice.post("Hi", "met", None), "account_suspended");

    // A person lifts it: the strike goes too, and a new freeze has its own request.
    s.runtime
        .block_on(socialhub_server::strikes::lift(
            &s.state, &account, "a quote",
        ))
        .unwrap();
    let me = standing(&mut alice);
    assert_eq!(me["suspended"], false);
    assert_eq!(me["freeze"], Value::Null);
    assert_eq!(
        s.count("SELECT count(*) FROM strikes WHERE revoked_at IS NULL"),
        0
    );
    alice.post("Hi", "met", None).unwrap();
    alice.post("I will kill you", "public", None).unwrap();
    assert_eq!(standing(&mut alice)["freeze"]["can_request_review"], true);
}

#[test]
fn an_upheld_review_lifts_the_freeze_and_restores_the_post() {
    let s = system();
    let mut alice = s.user("up_alice", true);
    let mut bob = s.user("up_bob", true);
    connect(&mut alice, &mut bob);
    let post = id(&alice.post("I will hurt you, Bob.", "met", None).unwrap());
    bob.sync_all().unwrap();
    bob.report_post(&post, "threat", "").unwrap();
    assert_eq!(standing(&mut alice)["freeze"]["category"], "threat");
    let asked = alice
        .post_json("/me/moderation/freeze/review", json!({}))
        .unwrap();
    decide(&s, &id(&asked), "allow");
    let me = standing(&mut alice);
    assert_eq!(me["suspended"], false);
    assert_eq!(me["active_strikes"], 0);
    assert_eq!(
        s.json(&format!(
            "SELECT to_json(status) FROM posts WHERE id='{post}'"
        )),
        "published"
    );
}

#[test]
fn unverified_reports_never_freeze_and_threats_wait_for_a_person() {
    let s = system();
    let mut alice = s.user("uv_alice", true);
    let mut bob = s.user("uv_bob", true);
    connect(&mut alice, &mut bob);
    let target = id(&alice.account);
    for reason in ["threat", "hate"] {
        let report = bob
            .report(
                "profile",
                &target,
                reason,
                "",
                json!({"text":"I will kill you"}),
            )
            .unwrap();
        // Never dismissed or decided by the model alone.
        assert_eq!(
            s.json(&format!(
                "SELECT to_json(status) FROM reports WHERE id='{}'",
                id(&report)
            )),
            "open",
            "{report}"
        );
    }
    let me = standing(&mut alice);
    assert_eq!(me["suspended"], false);
    assert_eq!(me["freeze"], Value::Null);
    assert_eq!(s.count("SELECT count(*) FROM strikes"), 0);
    assert_eq!(s.count("SELECT count(*) FROM account_freezes"), 0);
}
