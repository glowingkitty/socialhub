//! The minimal legal kit (owner decision 7 Dec 2026; docs/legal/README.md "Operations"): every
//! operator action through the server CLI writes one append-only audit row (who, what, which
//! ids, why, when) and decisions need a reason; the person sees that a person decided their
//! appeal and when, never who; a legal hold on a named account keeps its existing server data
//! through retention and account deletion; removal orders take content down at once; the
//! yearly transparency counts hold numbers only. The moderation provider is the mock.
mod common;
use common::*;
use serde_json::Value;
use socialhub_server::{audit, legal};

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn rows(s: &System, action: &str) -> Vec<Value> {
    let v = s.json(&format!(
        "SELECT coalesce(json_agg(json_build_object('operator',operator,'action',action,'target_kind',target_kind,'target_id',target_id,'account',account_id,'reason',reason,'detail',detail) ORDER BY id),'[]'::json) FROM moderator_audit WHERE action='{action}'"
    ));
    v.as_array().unwrap().clone()
}

fn year() -> i32 {
    use chrono::Datelike;
    chrono::Utc::now().year()
}

#[test]
fn every_moderation_action_is_audited_and_decisions_need_a_reason() {
    let s = system();
    let rt = &s.runtime;
    let st = &s.state;
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);

    // No operator, no action.
    assert!(audit::Operator::new("  ").is_err());
    assert!(audit::Operator::new(&"x".repeat(81)).is_err());
    let op = audit::Operator::new("ops-anna").unwrap();

    let post = id(&alice
        .post("Selling cheap followers here", "public", None)
        .unwrap());
    // A decision without a reason is refused and leaves no row.
    let refused = rt.block_on(audit::decide(st, &op, &post, "remove", "  "));
    assert!(format!("{:#}", refused.unwrap_err()).contains("reason"));
    assert_eq!(s.count("SELECT count(*) FROM moderator_audit"), 0);

    // Reading the queue (it shows report evidence) is logged.
    bob.report_post_as(&post, "spam", "ads", true).unwrap();
    rt.block_on(audit::queue(st, &op)).unwrap();
    let read = rows(&s, "read_queue");
    assert_eq!(read.len(), 1);
    assert_eq!(read[0]["operator"], "ops-anna");

    // A removal: who, what, which post, whose account and the reason.
    rt.block_on(audit::decide(
        st,
        &op,
        &post,
        "remove",
        "Spam: sells followers",
    ))
    .unwrap();
    let decided = rows(&s, "decide");
    assert_eq!(decided.len(), 1);
    assert_eq!(decided[0]["target_kind"], "post");
    assert_eq!(decided[0]["target_id"], post.as_str());
    assert_eq!(decided[0]["account"], me.as_str());
    assert_eq!(decided[0]["reason"], "Spam: sells followers");
    assert_eq!(decided[0]["detail"]["decision"], "remove");

    // The author appeals; a person rejects it. The author sees that a person decided, and
    // when, never who.
    let appeal = alice.appeal_post(&post, "these are real fans").unwrap();
    rt.block_on(audit::decide(
        st,
        &op,
        appeal["id"].as_str().unwrap(),
        "dismiss",
        "Still an ad for bought followers",
    ))
    .unwrap();
    let view = alice.get(&format!("/posts/{post}")).unwrap();
    assert_eq!(view["appeal"]["status"], "rejected");
    assert!(view["appeal"]["decided_at"].is_string());
    assert!(!view.to_string().contains("ops-anna"));
    let decided = rows(&s, "decide");
    assert_eq!(decided[1]["target_kind"], "appeal");
    assert_eq!(decided[1]["account"], me.as_str());

    // A threat gives a strike at once; the strike's appeal date reaches /me/moderation.
    alice.post("You will die.", "public", None).unwrap();
    let shown = rt.block_on(audit::account(st, &op, "alice")).unwrap();
    assert_eq!(rows(&s, "read_account")[0]["account"], me.as_str());
    let strike = shown["strikes"][0]["id"].as_str().unwrap().to_owned();
    let rejected = shown["rejected_posts"][0]["id"]
        .as_str()
        .unwrap()
        .to_owned();
    let standing = alice.get("/me/moderation").unwrap();
    assert!(standing["strikes"][0]
        .as_object()
        .unwrap()
        .contains_key("appeal_decided_at"));

    // Decrypting rejected media needs a reason and is logged first.
    let dir = s.local_path("rejected");
    let dir = dir.to_str().unwrap();
    assert!(rt
        .block_on(audit::rejected_media(st, &op, &rejected, dir, ""))
        .is_err());
    rt.block_on(audit::rejected_media(
        st,
        &op,
        &rejected,
        dir,
        "checking a false-positive appeal",
    ))
    .unwrap();
    let media = rows(&s, "read_rejected_media");
    assert_eq!(media.len(), 1);
    assert_eq!(media[0]["target_id"], rejected.as_str());
    assert_eq!(media[0]["reason"], "checking a false-positive appeal");

    // Strike removal, suspensions and lifting (which takes a freeze's strikes back itself).
    rt.block_on(audit::strike_remove(
        st,
        &op,
        &strike,
        "a quote from a film",
    ))
    .unwrap();
    assert!(rt.block_on(audit::extend(st, &op, "alice", 3, "")).is_err());
    rt.block_on(audit::extend(st, &op, "alice", 3, "repeated spam"))
        .unwrap();
    rt.block_on(audit::lift(st, &op, "alice", "talked to them"))
        .unwrap();
    assert_eq!(rows(&s, "extend")[0]["detail"]["days"], 3);
    assert_eq!(rows(&s, "lift")[0]["account"], me.as_str());
    assert_eq!(rows(&s, "strike_remove")[0]["target_id"], strike.as_str());
    rt.block_on(audit::restricted(st, &op)).unwrap();
    assert_eq!(rows(&s, "read_suspended").len(), 1);

    // Re-evaluation: a dry run is not logged, a real run needs a reason.
    rt.block_on(audit::reevaluate(st, &op, true, "")).unwrap();
    assert!(rows(&s, "reevaluate_strikes").is_empty());
    assert!(rt.block_on(audit::reevaluate(st, &op, false, "")).is_err());
    rt.block_on(audit::reevaluate(st, &op, false, "new attempt rule"))
        .unwrap();
    assert_eq!(rows(&s, "reevaluate_strikes").len(), 1);

    // CSAM records: reading the list and marking one reported.
    s.sql(&format!(
        "INSERT INTO csam_reports(id,account_id,context,reference,image_hashes,objects,status,created_at,retain_until) VALUES('csam-1','{me}','post','p','{{}}',1,'pending',now(),now()+interval '1 year')"
    ));
    rt.block_on(audit::csam_reports(st, &op)).unwrap();
    assert!(rt
        .block_on(audit::csam_reported(st, &op, "csam-1", " "))
        .is_err());
    rt.block_on(audit::csam_reported(st, &op, "csam-1", "BKA-2026-77"))
        .unwrap();
    assert_eq!(rows(&s, "read_csam_reports").len(), 1);
    let marked = rows(&s, "csam_reported");
    assert_eq!(marked[0]["reason"], "BKA-2026-77");
    assert_eq!(marked[0]["account"], me.as_str());

    // Append-only: rows can't be changed or deleted before their retention ends.
    for sql in [
        "UPDATE moderator_audit SET operator='someone else'",
        "DELETE FROM moderator_audit",
    ] {
        assert!(s
            .runtime
            .block_on(sqlx::raw_sql(sql).execute(&st.pool))
            .is_err());
    }
    // Maintenance keeps them for at least a year.
    let before = s.count("SELECT count(*) FROM moderator_audit");
    s.maintain();
    assert_eq!(s.count("SELECT count(*) FROM moderator_audit"), before);
    let listed = rt.block_on(audit::list(st, Some(&me), 500)).unwrap();
    assert!(listed.iter().all(|r| r["account"] == me.as_str()));
    assert!(listed.len() >= 8);
}

#[test]
fn a_legal_hold_keeps_existing_data_through_retention_and_deletion() {
    let s = system();
    let rt = &s.runtime;
    let st = &s.state;
    let alice = s.user("alice", true);
    let bob = s.user("bob", true);
    let (a, b) = (id(&alice.account), id(&bob.account));
    let op = audit::Operator::new("ops-ben").unwrap();

    // Only with an order reference and a bounded duration.
    assert!(rt
        .block_on(legal::hold_set(st, &op, "alice", " ", 30))
        .is_err());
    assert!(rt
        .block_on(legal::hold_set(
            st,
            &op,
            "alice",
            "AG Berlin 1 Gs 1/26",
            400
        ))
        .is_err());
    let held = rt
        .block_on(legal::hold_set(st, &op, "alice", "AG Berlin 1 Gs 1/26", 30))
        .unwrap();
    assert_eq!(held["account"], a.as_str());
    let set = rows(&s, "legal_hold_set");
    assert_eq!(set.len(), 1);
    assert_eq!(set[0]["reason"], "AG Berlin 1 Gs 1/26");

    // Old rows that retention would delete: kept for Alice, deleted for Bob.
    for who in [&a, &b] {
        s.sql(&format!(
            "INSERT INTO key_material_audit(account_id,method,outcome,created_at) VALUES('{who}','password','released',now()-interval '100 days');
             INSERT INTO strikes(id,account_id,category,reason,created_at,expires_at) VALUES(gen_random_uuid()::text,'{who}','spam','old',now()-interval '200 days',now()-interval '170 days');
             INSERT INTO moderation_notices(id,account_id,kind,post_id,category,reason,created_at) VALUES(gen_random_uuid()::text,'{who}','post_hidden','p','spam','old',now()-interval '100 days');"
        ));
    }
    s.maintain();
    for (table, column) in [
        ("key_material_audit", "account_id"),
        ("strikes", "account_id"),
        ("moderation_notices", "account_id"),
    ] {
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM {table} WHERE {column}='{a}'"
            )),
            1,
            "{table} kept for the held account"
        );
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM {table} WHERE {column}='{b}'"
            )),
            0,
            "{table} deleted for others"
        );
    }

    // Deleting the held account: it is gone for everyone, but a copy of its rows stays until the
    // hold ends.
    rt.block_on(socialhub_server::privacy::erase(st, &a))
        .unwrap();
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM accounts WHERE id='{a}'")),
        0
    );
    let preserved = s.json(&format!(
        "SELECT rows FROM legal_hold_preserved WHERE account_id='{a}'"
    ));
    assert_eq!(preserved["identity"]["id"], a.as_str());
    assert!(preserved["key_releases"].as_array().unwrap().len() == 1);
    // Bob's deletion keeps nothing.
    rt.block_on(socialhub_server::privacy::erase(st, &b))
        .unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM legal_hold_preserved WHERE account_id='{b}'"
        )),
        0
    );
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM legal_hold_preserved WHERE account_id='{a}'"
        )),
        1
    );

    // A data request on a valid order hands over what exists (the preserved copy) and is logged.
    let file = s.local_path("handover.json");
    let file = file.to_str().unwrap();
    assert!(rt
        .block_on(legal::data_request(
            st,
            &op,
            "LG Berlin 2/26",
            &a,
            "maybe",
            None
        ))
        .is_err());
    let done = rt
        .block_on(legal::data_request(
            st,
            &op,
            "LG Berlin 2/26",
            &a,
            "handed_over",
            Some(file),
        ))
        .unwrap();
    assert!(done["sections"]
        .as_array()
        .unwrap()
        .iter()
        .any(|x| x == "identity"));
    let handed: Value = serde_json::from_slice(&std::fs::read(file).unwrap()).unwrap();
    assert_eq!(handed["identity"]["id"], a.as_str());
    let logged = rows(&s, "data_request");
    assert_eq!(logged[0]["detail"]["outcome"], "handed_over");
    assert_eq!(logged[0]["reason"], "LG Berlin 2/26");

    // Clearing the hold: the copy goes at the next maintenance run.
    assert!(rt.block_on(legal::hold_clear(st, &op, &a, "")).is_err());
    rt.block_on(legal::hold_clear(st, &op, &a, "order ended"))
        .unwrap();
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM legal_hold_preserved WHERE account_id='{a}'"
        )),
        0
    );
    assert_eq!(rows(&s, "legal_hold_clear").len(), 1);
}

#[test]
fn removal_orders_act_at_once_and_transparency_counts_hold_numbers_only() {
    let s = system();
    let rt = &s.runtime;
    let st = &s.state;
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let me = id(&alice.account);
    let op = audit::Operator::new("ops-cleo").unwrap();

    let one = id(&alice.post("first public post", "public", None).unwrap());
    let two = id(&alice.post("second public post", "public", None).unwrap());
    let other = id(&bob.post("bob's public post", "public", None).unwrap());

    // One named post.
    assert!(rt
        .block_on(legal::removal_order(
            st,
            &op,
            "TCO-1",
            "BKA",
            &[],
            None,
            false
        ))
        .is_err());
    let r = rt
        .block_on(legal::removal_order(
            st,
            &op,
            "TCO-1",
            "BKA",
            std::slice::from_ref(&other),
            None,
            false,
        ))
        .unwrap();
    assert_eq!(r["removed_posts"][0], other.as_str());
    let view = bob.get(&format!("/posts/{other}")).unwrap();
    assert_eq!(view["status"], "removed");
    assert_eq!(
        view["moderation"]["statement"]["reason"],
        legal::REMOVAL_ORDER_STATEMENT
    );

    // A whole account, confidential: every public post goes, the account is suspended until a
    // person reviews it, and the author sees only a generic reason.
    rt.block_on(legal::removal_order(
        st,
        &op,
        "TCO-2",
        "BKA",
        &[],
        Some("alice"),
        true,
    ))
    .unwrap();
    for post in [&one, &two] {
        let view = alice.get(&format!("/posts/{post}")).unwrap();
        assert_eq!(view["status"], "removed");
        assert_eq!(
            view["moderation"]["statement"]["reason"],
            legal::CONFIDENTIAL_STATEMENT
        );
    }
    fail(alice.post("still here?", "met", None), "account_suspended");
    // TCO Art. 6: removed content is preserved for six months, even if the author deletes it.
    assert!(
        s.count(&format!(
            "SELECT count(*) FROM legal_holds WHERE account_id='{me}' AND expires_at > now() + interval '180 days'"
        )) == 1
    );
    alice.delete_post(&one).unwrap();
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id='{one}' AND status='deleted'"
        )),
        1
    );
    let orders = rows(&s, "removal_order");
    assert_eq!(orders.len(), 2);
    assert_eq!(orders[1]["account"], me.as_str());
    assert_eq!(orders[1]["detail"]["confidential"], true);

    // A data request that found nothing.
    rt.block_on(legal::data_request(
        st,
        &op,
        "AG 3/26",
        "nobody",
        "nothing_held",
        None,
    ))
    .unwrap();

    let report = rt.block_on(legal::transparency(st, year())).unwrap();
    let counts = report["counts"].as_object().unwrap();
    assert_eq!(counts["removal_order"], 2);
    assert_eq!(counts["data_request"], 1);
    assert!(counts["suspensions"].as_i64().unwrap() >= 1);
    for (metric, n) in counts {
        assert!(n.is_i64(), "{metric} is a number");
        assert!(!metric.contains(&me) && !metric.contains("alice"));
    }
    let text = legal::transparency_text(&report);
    assert!(text.contains("Removal orders from authorities: 2"));
    assert!(!text.contains(&me));
    // Other years are empty.
    let empty = rt.block_on(legal::transparency(st, 1999)).unwrap();
    assert_eq!(empty["counts"]["reports"], 0);
}
