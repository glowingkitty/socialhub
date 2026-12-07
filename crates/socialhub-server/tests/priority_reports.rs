//! Intimate-image abuse, impersonation and child safety (owner decision 6 Dec 2026, fix 7;
//! docs/specs/report-evidence.md "Priority reports", docs/specs/removal-requests.md):
//! the new report reasons are accepted on posts, profiles, chat messages and message requests,
//! go to the top of the human queue, are never dismissed by the model, and email the admin
//! (ids only, once per reported item a day). Unverified evidence still never leads to a
//! strike or a suspension. Removal requests from people without an account (DSA Art. 16) are
//! stored, confirmed, rate-limited per address, decided by a person and deleted after 183 days.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_server::limits::Window;
use std::time::{Duration, Instant};

const ADMIN: &str = "priority-admin@example.test";

fn system(admin: &str) -> System {
    let admin = admin.to_owned();
    System::configured(move |s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some(admin);
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.notices = Window::new(Some(2), None, None);
    })
}

/// Development-mailbox emails to `to` of `kind` (removed once read). Waits up to `wait` for the
/// first one.
fn mails(to: &str, kind: &str, wait: Duration) -> Vec<Value> {
    let start = Instant::now();
    loop {
        let mut found = vec![];
        for dir in [
            "../../.local/development-mailbox",
            ".local/development-mailbox",
        ] {
            for entry in std::fs::read_dir(dir).into_iter().flatten().flatten() {
                let Ok(mail) = serde_json::from_slice::<Value>(
                    &std::fs::read(entry.path()).unwrap_or_default(),
                ) else {
                    continue;
                };
                if mail["kind"] == kind && mail["email"] == to {
                    let _ = std::fs::remove_file(entry.path());
                    found.push(mail);
                }
            }
        }
        if !found.is_empty() || start.elapsed() > wait {
            return found;
        }
        std::thread::sleep(Duration::from_millis(100));
    }
}

fn queue(s: &System) -> Vec<Value> {
    s.runtime
        .block_on(socialhub_server::reports::queue(&s.state))
        .unwrap()
}

fn report_status(s: &System, report: &Value) -> String {
    s.json(&format!(
        "SELECT to_json(status) FROM reports WHERE id='{}'",
        id(report)
    ))
    .as_str()
    .unwrap()
    .to_owned()
}

#[test]
fn priority_reasons_are_accepted_go_first_and_are_never_dismissed_by_the_model() {
    let admin = format!("a-{}", ADMIN);
    let s = system(&admin);
    let mut alice = s.user("pr_alice", true);
    let mut bob = s.user("pr_bob", true);
    let mut carol = s.user("pr_carol", true);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    let alice_id = id(&alice.account);

    // An ordinary report first: it should end up behind the priority ones.
    let plain = id(&alice.post("see you at the picnic", "met", None).unwrap());
    let r = carol.report_post_as(&plain, "spam", "", false).unwrap();
    assert_eq!(r["result"], "allowed", "{r}");

    // A post reported as an intimate image shared without consent: the model finds nothing,
    // but a person decides (the report stays open, the reporter is told so).
    let post = id(&alice.post("a photo from last night", "met", None).unwrap());
    let r = bob
        .report_post_as(&post, "intimate_image", "", false)
        .unwrap();
    assert_eq!(r["result"], "review", "{r}");
    assert_eq!(report_status(&s, &r), "open");
    // Reporting it again gives the same answer.
    let again = bob
        .report_post_as(&post, "intimate_image", "", false)
        .unwrap();
    assert_eq!(again["result"], "review");
    assert_eq!(again["stored"], true);
    // Another reader reports the same version as fake: the stored "allowed" answer is not
    // used to dismiss a priority report either.
    let r2 = carol
        .report_post_as(&post, "fake_image", "", false)
        .unwrap();
    assert_eq!(r2["result"], "review", "{r2}");
    assert_eq!(report_status(&s, &r2), "open");

    // Profiles, chat messages and message requests take the new reasons (unverified).
    let profile = bob
        .report(
            "profile",
            &alice_id,
            "impersonation",
            "uses my name and photos",
            json!({"text":"Alice"}),
        )
        .unwrap();
    assert_eq!(profile["result"], "review", "{profile}");
    let message = bob
        .report(
            "message",
            &uuid::Uuid::new_v4().to_string(),
            "sextortion",
            "",
            json!({"text":"pay or I share your photos"}),
        )
        .unwrap();
    assert_eq!(report_status(&s, &message), "open");
    for reason in ["fake_image", "child_safety", "intimate_image"] {
        let r = carol
            .report(
                "message",
                &uuid::Uuid::new_v4().to_string(),
                reason,
                "",
                json!({"text":"see this"}),
            )
            .unwrap();
        assert_eq!(report_status(&s, &r), "open", "{reason}");
    }
    let stored = s.json(&format!(
        "SELECT json_build_object('reason',reason,'category',category,'verified',verified) FROM reports WHERE id='{}'",
        id(&profile)
    ));
    assert_eq!(
        stored,
        json!({"reason":"impersonation","category":"impersonation","verified":false})
    );
    // Unknown reasons are still refused.
    fail(
        bob.report("profile", &alice_id, "nudes", "", json!({})),
        "invalid_report",
    );

    // Unverified evidence never strikes or suspends anyone.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM strikes WHERE account_id='{alice_id}'"
        )),
        0
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM account_restrictions WHERE account_id='{alice_id}'"
        )),
        0
    );

    // The queue: every priority report before anything else, marked as such.
    let q = queue(&s);
    let first_plain = q
        .iter()
        .position(|i| i["priority"] != true)
        .unwrap_or(q.len());
    assert!(q[..first_plain].len() >= 7, "{q:#?}");
    assert!(q[first_plain..].iter().all(|i| i["priority"] != true));
    for want in [&r, &r2, &profile, &message] {
        let at = q.iter().position(|i| i["id"] == want["id"]).unwrap();
        assert!(at < first_plain, "{want} at {at}");
    }

    // The admin gets one email per reported item, with ids and no content or reporter.
    let mails = mails(&admin, "priority_report", Duration::from_secs(3));
    let post_mails: Vec<_> = mails
        .iter()
        .filter(|m| m["body"].as_str().unwrap().contains(&post))
        .collect();
    assert_eq!(post_mails.len(), 1, "two reports of one post: one email");
    for m in &mails {
        let body = m["body"].as_str().unwrap();
        assert!(!body.contains("last night") && !body.contains("pay or I share"));
        assert!(!body.contains(&id(&bob.account)));
    }
    assert!(mails
        .iter()
        .any(|m| m["body"].as_str().unwrap().contains(&alice_id)));

    // A person decides; the report leaves the queue.
    s.runtime
        .block_on(socialhub_server::reports::decide(
            &s.state,
            &id(&profile),
            "remove",
            "",
        ))
        .unwrap();
    assert_eq!(report_status(&s, &profile), "actioned");
    assert!(!queue(&s).iter().any(|i| i["id"] == profile["id"]));
}

#[test]
fn anyone_can_send_a_removal_request_and_gets_a_confirmation_and_the_decision() {
    let admin = format!("n-{}", ADMIN);
    let s = system(&admin);
    let sender = format!("victim-{}@example.test", uuid::Uuid::new_v4().simple());
    // No account: a plain client.
    let mut visitor = s.client();
    let r = visitor
        .removal_request(
            "https://socialhub.example/p/abc123",
            "intimate_image",
            "This is a private photo of me, shared without my consent.",
            &sender,
            true,
        )
        .unwrap();
    assert_eq!(r["status"], "received");
    let notice = id(&r);
    assert!(r["message"].as_str().unwrap().contains(&notice));
    let row = s.json(&format!(
        "SELECT json_build_object('reason',reason,'status',status,'email',email) FROM removal_notices WHERE id='{notice}'"
    ));
    assert_eq!(
        row,
        json!({"reason":"intimate_image","status":"open","email":sender})
    );
    // Confirmation of receipt by email (DSA Art. 16(4)); the admin gets ids only.
    let receipt = mails(&sender, "notice_receipt", Duration::from_secs(3));
    assert_eq!(receipt.len(), 1);
    assert!(receipt[0]["body"].as_str().unwrap().contains(&notice));
    let alert = mails(&admin, "removal_notice", Duration::from_secs(3));
    assert_eq!(alert.len(), 1);
    let body = alert[0]["body"].as_str().unwrap();
    assert!(body.contains(&notice));
    assert!(!body.contains("private photo") && !body.contains(&sender));

    // In the queue, first (a priority reason).
    let q = queue(&s);
    assert_eq!(q[0]["kind"], "notice");
    assert_eq!(q[0]["id"], notice.as_str());
    assert_eq!(q[0]["priority"], true);

    // A person decides; the sender gets the decision (DSA Art. 16(5)).
    let changed = s
        .runtime
        .block_on(socialhub_server::reports::decide(
            &s.state,
            &notice,
            "remove",
            "We removed the post.",
        ))
        .unwrap();
    assert_eq!(changed["status"], "actioned");
    let decision = mails(&sender, "notice_decision", Duration::from_secs(3));
    assert_eq!(decision.len(), 1);
    assert!(decision[0]["body"]
        .as_str()
        .unwrap()
        .contains("We removed the post."));
    assert!(!queue(&s).iter().any(|i| i["id"] == notice.as_str()));
}

#[test]
fn removal_requests_are_checked_rate_limited_and_deleted_after_183_days() {
    let admin = format!("l-{}", ADMIN);
    let s = system(&admin);
    let mut visitor = s.client();
    let ok = |c: &mut Sdk, about: &str| {
        c.removal_request(
            about,
            "illegal_content",
            "It sells stolen goods.",
            "someone@example.test",
            true,
        )
    };
    // Every field is required, and the statement of good faith.
    fail(
        visitor.removal_request("x", "illegal_content", "why", "someone@example.test", false),
        "good_faith_required",
    );
    fail(
        visitor.post_json(
            "/notices",
            json!({"about":"x","reason":"illegal_content","explanation":"why","email":"someone@example.test","good_faith":false}),
        ),
        "good_faith_required",
    );
    fail(
        visitor.post_json(
            "/notices",
            json!({"about":"x","reason":"illegal_content","explanation":"why","email":"not an address","good_faith":true}),
        ),
        "invalid_email",
    );
    fail(
        visitor.post_json(
            "/notices",
            json!({"about":"x","reason":"spam","explanation":"why","email":"someone@example.test","good_faith":true}),
        ),
        "invalid_notice",
    );
    fail(
        visitor.post_json(
            "/notices",
            json!({"about":" ","reason":"illegal_content","explanation":"why","email":"someone@example.test","good_faith":true}),
        ),
        "invalid_notice",
    );
    assert_eq!(s.count("SELECT count(*) FROM removal_notices"), 0);

    // Two a minute from one address (test setting), then 429.
    let first = id(&ok(&mut visitor, "https://socialhub.example/p/one").unwrap());
    ok(&mut visitor, "https://socialhub.example/p/two").unwrap();
    fail(
        ok(&mut visitor, "https://socialhub.example/p/three"),
        "notice_rate_limited",
    );
    assert_eq!(s.count("SELECT count(*) FROM removal_notices"), 2);
    // Not a priority reason: after the priority items, last in the queue.
    let q = queue(&s);
    assert_eq!(q.last().unwrap()["kind"], "notice");
    assert_eq!(q.last().unwrap()["priority"], false);

    // Retention: 183 days after the decision (or after it was sent while still open).
    s.runtime
        .block_on(socialhub_server::reports::decide(
            &s.state, &first, "dismiss", "",
        ))
        .unwrap();
    s.sql("UPDATE removal_notices SET decided_at=now()-interval '182 days' WHERE decided_at IS NOT NULL");
    s.sql(
        "UPDATE removal_notices SET created_at=now()-interval '182 days' WHERE decided_at IS NULL",
    );
    s.maintain();
    assert_eq!(s.count("SELECT count(*) FROM removal_notices"), 2);
    s.sql("UPDATE removal_notices SET decided_at=now()-interval '184 days' WHERE decided_at IS NOT NULL");
    s.sql(
        "UPDATE removal_notices SET created_at=now()-interval '184 days' WHERE decided_at IS NULL",
    );
    s.maintain();
    assert_eq!(s.count("SELECT count(*) FROM removal_notices"), 0);
    // Two confirmations went out (the refused request sent none).
    let receipts = mails("someone@example.test", "notice_receipt", Duration::ZERO);
    assert!(receipts.len() >= 2);
    mails(&admin, "removal_notice", Duration::ZERO);
}
