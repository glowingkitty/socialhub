//! Provable chat reports (docs/specs/report-evidence.md "Chats"): the recipient's report proves
//! what was written, by whom, in which chat and when; nobody can forge, swap or replay one, and a
//! sender can't send a message that can't be reported. Unproven reports never count.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{chat_messages::MessageAction, franking};
use socialhub_server::limits::Window;

const THREAT: &str = "I will kill you";

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        // Many refused reports in a row are the point here.
        s.limits.account.reports = Window::new(None, None, None);
    })
}
fn pair(s: &System) -> (Sdk, Sdk, String) {
    let mut alice = s.user("mf_alice", true);
    let mut bob = s.user("mf_bob", true);
    connect(&mut alice, &mut bob);
    alice.publish_device().unwrap();
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    (alice, bob, chat)
}
fn texts(c: &mut Sdk, chat: &str) -> Vec<String> {
    c.sync_chat(chat).unwrap();
    c.local_chat_history(chat)
        .as_array()
        .unwrap()
        .iter()
        .filter_map(|m| m["body"]["text"].as_str().map(str::to_owned))
        .collect()
}
fn report(c: &mut Sdk, chat: &str, message: &str, text: &str) -> anyhow::Result<Value> {
    c.report_message(
        "message",
        message,
        "harassment",
        "",
        json!({"text":text,"chat_id":chat}),
    )
}
fn strikes(s: &System, who: &Sdk) -> i64 {
    s.count(&format!(
        "SELECT count(*) FROM strikes WHERE account_id='{}' AND revoked_at IS NULL",
        id(&who.account)
    ))
}
fn frozen(c: &mut Sdk) -> bool {
    c.get("/me/moderation").unwrap()["freeze"].is_object()
}

#[test]
fn a_proven_threat_in_a_chat_freezes_its_author_once() {
    let s = system();
    let (mut alice, mut bob, chat) = pair(&s);
    let sent = id(&alice.send_chat(&chat, THREAT).unwrap());
    assert_eq!(texts(&mut bob, &chat), [THREAT]);
    // The key stays out of what the apps show; the server holds a commitment and no content.
    let shown = bob.local_chat_history(&chat).to_string();
    assert!(!shown.contains(franking::FIELD), "{shown}");
    let row = s.json(&format!(
        "SELECT row_to_json(m)::jsonb FROM chat_messages m WHERE id='{sent}'"
    ));
    assert_eq!(row["commitment"].as_str().unwrap().len(), 44);
    assert!(!row.to_string().contains("kill"));

    // The reporter's own words don't matter, only what is proven.
    let r = report(&mut bob, &chat, &sent, "something else").unwrap();
    assert_eq!(r["result"], "removed", "{r}");
    let kept = s.json(&format!(
        "SELECT row_to_json(r)::jsonb FROM reports r WHERE target_id='{sent}'"
    ));
    assert_eq!(kept["verified"], true);
    assert_eq!(kept["subject_id"], id(&alice.account));
    assert_eq!(kept["evidence"]["text"], THREAT);
    assert_eq!(strikes(&s, &alice), 1);
    assert!(frozen(&mut alice));
    let standing = alice.get("/me/moderation").unwrap();
    assert_eq!(standing["strikes"][0]["source"], "message");
    assert!(!standing.to_string().contains("mf_bob"));
    // Reading and writing with people one knows goes on.
    alice.send_chat(&chat, "sorry").unwrap();

    // The review can be asked for by the message too, and lifts the freeze when upheld.
    // Nothing the author gets names the message: in a chat of two it would name the reporter.
    let export = alice.get("/me/export").unwrap().to_string();
    assert!(export.contains("\"freezes\""));
    for seen in [standing.to_string(), export] {
        assert!(!seen.contains(&sent), "{seen}");
    }
    let about = standing["strikes"][0]["post_id"].as_str().unwrap();
    let asked = alice.appeal_post(about, "a film quote").unwrap();
    let queue = s
        .runtime
        .block_on(socialhub_server::reports::queue(&s.state))
        .unwrap();
    assert!(json!(queue)
        .to_string()
        .contains(&format!("\"report_id\":{}", kept["id"])));
    s.runtime
        .block_on(socialhub_server::reports::decide(
            &s.state,
            asked["id"].as_str().unwrap(),
            "allow",
            "",
        ))
        .unwrap();
    assert!(!frozen(&mut alice));
    assert_eq!(strikes(&s, &alice), 0);
}

#[test]
fn forged_swapped_and_replayed_evidence_is_refused() {
    let s = system();
    let (mut alice, mut bob, chat) = pair(&s);
    let calm = id(&alice.send_chat(&chat, "See you at six").unwrap());
    let other = id(&alice.send_chat(&chat, "Bring bread").unwrap());
    let own = id(&bob.send_chat(&chat, THREAT).unwrap());
    bob.sync_chat(&chat).unwrap();
    let proof = |c: &Sdk, message: &str| {
        json!(franking::report_evidence(
            &c.state["history"][&chat],
            message
        ))
    };
    let good = proof(&bob, &calm);
    assert_eq!(good.as_array().unwrap().len(), 1);
    let second = proof(&bob, &other);
    let send = |c: &mut Sdk, target: &str, chat: &str, messages: Value| {
        c.report(
            "message",
            target,
            "harassment",
            "",
            json!({"chat_id":chat,"messages":messages}),
        )
    };
    let change = |path: &str, value: Value| {
        let mut m = good.clone();
        *m[0].pointer_mut(path).unwrap() = value;
        m
    };
    let flipped = socialhub_client_core::encoded([7u8; 32]);
    for (what, messages) in [
        ("body", change("/body/text", json!(THREAT))),
        ("key", change("/key", json!(flipped))),
        ("sender", change("/sender_id", json!(id(&bob.account)))),
        ("time", change("/created_at", json!("2027-01-01T00:00:00Z"))),
        ("tag", change("/tag", second[0]["tag"].clone())),
        ("tag text", change("/tag/tag", json!("0".repeat(64)))),
    ] {
        let r = send(&mut bob, &calm, &chat, messages);
        assert!(
            r.as_ref()
                .is_err_and(|e| e.to_string().contains("evidence_does_not_match")),
            "{what}: {r:?}"
        );
    }
    // Another message's proof, two unrelated messages, one's own message.
    fail(
        send(&mut bob, &other, &chat, good.clone()),
        "evidence_does_not_match",
    );
    let both = json!([good[0], second[0]]);
    fail(
        send(&mut bob, &calm, &chat, both),
        "evidence_does_not_match",
    );
    let mine = proof(&bob, &own);
    if mine != json!([]) {
        fail(send(&mut bob, &own, &chat, mine), "evidence_does_not_match");
    }
    // Replayed into another chat, or by someone who was never in this one.
    let mut carol = s.user("mf_carol", true);
    connect(&mut carol, &mut bob);
    carol.publish_device().unwrap();
    let second_chat = bob.create_chat(&[id(&carol.account)]).unwrap();
    fail(
        send(&mut bob, &calm, &second_chat, good.clone()),
        "evidence_does_not_match",
    );
    fail(
        send(&mut carol, &calm, &chat, good.clone()),
        "evidence_does_not_match",
    );
    // Not accepted for anything but chat messages.
    fail(
        bob.report(
            "profile",
            &id(&alice.account),
            "harassment",
            "",
            json!({"messages":good}),
        ),
        "evidence_not_accepted",
    );
    assert_eq!(s.count("SELECT count(*) FROM reports"), 0);
    // Without proof it is accepted as before and never counts.
    let r = send(&mut bob, &calm, &chat, json!([])).unwrap();
    assert_ne!(r["result"], "removed");
    let unproven = bob
        .report(
            "message",
            &other,
            "violence",
            "",
            json!({"chat_id":chat,"text":THREAT}),
        )
        .unwrap();
    assert_eq!(unproven["result"], "review");
    assert_eq!(strikes(&s, &alice), 0);
    assert!(!frozen(&mut alice));
    // A person who agrees with an unproven report doesn't make it count either.
    let changed = s
        .runtime
        .block_on(socialhub_server::reports::decide(
            &s.state,
            unproven["id"].as_str().unwrap(),
            "remove",
            "",
        ))
        .unwrap();
    assert!(changed["standing"].is_null());
    assert_eq!(strikes(&s, &alice), 0);
}

#[test]
fn a_message_that_could_not_be_proven_never_arrives() {
    let s = system();
    let (mut alice, mut bob, chat) = pair(&s);
    let first = id(&alice.send_chat(&chat, "one").unwrap());
    let second = id(&alice.send_chat(&chat, "two").unwrap());
    alice.send_chat(&chat, "three").unwrap();
    // What a changed app would send: a commitment to something else, or none.
    s.sql(&format!(
        "UPDATE chat_messages SET commitment='{}' WHERE id='{first}'",
        socialhub_client_core::encoded([9u8; 32])
    ));
    s.sql(&format!(
        "UPDATE chat_messages SET commitment=NULL WHERE id='{second}'"
    ));
    assert_eq!(texts(&mut bob, &chat), ["three"]);
    // Neither does it come in through the archive.
    bob.history(&chat).unwrap();
    assert_eq!(texts(&mut bob, &chat), ["three"]);
    // The chat goes on both ways.
    bob.send_chat(&chat, "four").unwrap();
    assert!(texts(&mut alice, &chat).contains(&"four".to_owned()));
}

#[test]
fn an_edit_is_proven_with_its_message_and_gives_one_strike() {
    let s = system();
    let (mut alice, mut bob, chat) = pair(&s);
    let sent = id(&alice.send_chat(&chat, "you are worthless").unwrap());
    alice
        .message_action(
            &chat,
            MessageAction::Edit {
                message: sent.clone(),
                text: "have a nice day".into(),
            },
        )
        .unwrap();
    assert_eq!(texts(&mut bob, &chat), ["have a nice day"]);
    let r = report(&mut bob, &chat, &sent, "").unwrap();
    assert_eq!(r["result"], "removed", "the first version counts too: {r}");
    assert_eq!(strikes(&s, &alice), 1);
    assert!(!frozen(&mut alice), "only a threat freezes");
    let notice = &alice.get("/me/moderation").unwrap()["notices"][0];
    assert_eq!(notice["kind"], "message_strike");
    // Reported again it stays one strike.
    report(&mut bob, &chat, &sent, "").unwrap();
    assert_eq!(strikes(&s, &alice), 1);
}

#[test]
fn files_go_to_a_person_whose_decision_counts() {
    let s = system();
    let (mut alice, mut bob, chat) = pair(&s);
    let sent = alice
        .send_chat_file(&chat, THREAT, b"synthetic", "note.txt")
        .unwrap();
    let sent = id(&sent);
    bob.sync_chat(&chat).unwrap();
    let r = report(&mut bob, &chat, &sent, "").unwrap();
    assert_eq!(r["result"], "review");
    assert_eq!(strikes(&s, &alice), 0);
    let changed = s
        .runtime
        .block_on(socialhub_server::reports::decide(
            &s.state,
            r["id"].as_str().unwrap(),
            "remove",
            "",
        ))
        .unwrap();
    assert!(changed["standing"].is_object());
    assert_eq!(strikes(&s, &alice), 1);
}

#[test]
fn a_message_request_is_proven_against_its_stored_commitment() {
    let s = system();
    let mut alice = s.user("mq_alice", true);
    let mut bob = s.user("mq_bob", false);
    let mut carol = s.user("mq_carol", true);
    let to = id(&bob.account);
    let bad = id(&alice.send_message_request(&to, THREAT).unwrap());
    let calm = id(&carol.send_message_request(&to, "Hi there").unwrap());
    // Made-up words with a made-up key are refused, without any they stay unverified.
    fail(
        bob.report(
            "message_request",
            &calm,
            "violence",
            "",
            json!({"request":{"key":socialhub_client_core::encoded([1u8; 32]),"body":{"v":1,"text":THREAT}}}),
        ),
        "evidence_does_not_match",
    );
    let r = bob
        .report(
            "message_request",
            &calm,
            "violence",
            "",
            json!({"text":THREAT}),
        )
        .unwrap();
    assert_eq!(r["result"], "review");
    assert_eq!(strikes(&s, &carol), 0);
    let r = bob
        .report_message("message_request", &bad, "violence", "", json!({"text":"x"}))
        .unwrap();
    assert_eq!(r["result"], "removed", "{r}");
    assert!(frozen(&mut alice));
    assert!(!frozen(&mut carol));
}

#[test]
fn scheduled_and_group_messages_are_proven_too() {
    let s = system();
    let (mut alice, mut bob, chat) = pair(&s);
    // Released by the server while the sender is away: the tag covers the delivery time.
    let at = chrono::Utc::now() + chrono::Duration::hours(1);
    let prepared = alice
        .prepare_message_schedule(&json!({"chat_id":chat,"text":"you are worthless","due_at":at}))
        .unwrap();
    alice
        .commit_message_schedule(prepared["id"].as_str().unwrap())
        .unwrap();
    s.sql("UPDATE scheduled_messages SET due_at=now()-interval '2 seconds', next_attempt_at=now()-interval '2 seconds'");
    assert_eq!(s.maintain()["scheduled_messages"], 1);
    assert_eq!(texts(&mut bob, &chat), ["you are worthless"]);
    let sent = s.json("SELECT to_jsonb(m) FROM chat_messages m WHERE scheduled")["id"]
        .as_str()
        .unwrap()
        .to_owned();
    let r = report(&mut bob, &chat, &sent, "").unwrap();
    assert_eq!(r["result"], "removed", "{r}");
    assert_eq!(strikes(&s, &alice), 1);

    // In a group the strike goes to the one who wrote it, nobody else.
    let mut carol = s.user("mf_carol", true);
    connect(&mut carol, &mut alice);
    connect(&mut carol, &mut bob);
    carol.publish_device().unwrap();
    let group = alice
        .create_chat(&[id(&bob.account), id(&carol.account)])
        .unwrap();
    carol.sync_chat(&group).unwrap();
    alice.send_chat(&group, "Hello all").unwrap();
    let threat = id(&carol.send_chat(&group, THREAT).unwrap());
    assert!(texts(&mut bob, &group).contains(&THREAT.to_owned()));
    let r = report(&mut bob, &group, &threat, "").unwrap();
    assert_eq!(r["result"], "removed", "{r}");
    assert!(frozen(&mut carol));
    assert_eq!(strikes(&s, &carol), 1);
    assert_eq!(strikes(&s, &alice), 1);
    assert!(!frozen(&mut alice));
}
