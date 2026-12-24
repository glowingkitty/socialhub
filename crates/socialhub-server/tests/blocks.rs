//! Blocking a person (docs/specs/message-requests.md "Block") against the real server: the
//! block ends the connection both ways with key rotation, declines pending message requests,
//! keeps the blocked person's 1:1 messages and calls from the blocker without telling them,
//! refuses the blocker's own, leaves group chats alone, and unblocking never reconnects.
mod common;
use common::*;
use serde_json::{json, Value};

fn system() -> System {
    System::configured(|s| {
        s.anonymous_pow_bits = 0;
        // Calls between people who no longer share an in-person connection go through TURN.
        s.turn_secret = Some("test-turn-secret".into());
        s.calls.turn_urls = vec!["turn:127.0.0.1:3478?transport=udp".into()];
        // Group names are checked (group_chats.rs uses the same mocks).
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

/// A QR-connected pair with a direct chat both have joined.
fn pair(s: &System, a: &str, b: &str) -> (Sdk, Sdk, String) {
    let mut alice = s.user_adapter(a, false, "openmls-pq");
    let mut bob = s.user_adapter(b, false, "openmls-pq");
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    (alice, bob, chat)
}

fn active(s: &System, owner: &Sdk, peer: &Sdk) -> bool {
    s.count(&format!(
        "SELECT count(*) FROM connections WHERE owner_id='{}' AND peer_id='{}' AND active",
        id(&owner.account),
        id(&peer.account)
    )) == 1
}

fn keys(v: &Value) -> Vec<String> {
    let mut k: Vec<String> = v.as_object().unwrap().keys().cloned().collect();
    k.sort();
    k
}

#[test]
fn a_block_ends_the_connection_and_hides_the_blocked_persons_messages() {
    let s = system();
    let (mut alice, mut bob, chat) = pair(&s, "blk_alice", "blk_bobby");
    alice.send_chat(&chat, "hello").unwrap();
    let normal = bob.send_chat(&chat, "hi back").unwrap();
    assert_eq!(messages(&mut alice, &chat), ["hello", "hi back"]);
    let met = |who: &Sdk| {
        s.count(&format!(
            "SELECT met_min_version::bigint FROM accounts WHERE id='{}'",
            id(&who.account)
        ))
    };
    let before = (met(&alice), met(&bob));

    // The block ends the connection both ways and asks for a key rotation, which the core does.
    let blocked = alice.block_account(&id(&bob.account)).unwrap();
    assert_eq!(blocked["blocked"], json!(id(&bob.account)));
    assert_eq!(blocked["rotation_required"], true);
    assert!(blocked["audiences"].is_array(), "{blocked}");
    assert!(!active(&s, &alice, &bob));
    assert!(!active(&s, &bob, &alice));
    // Both minimum versions go up, as after a disconnect; the core rotated Alice's met key.
    assert!(met(&alice) > before.0 && met(&bob) > before.1);
    assert!(
        s.count(&format!(
            "SELECT coalesce(max(version),0)::bigint FROM audience_epochs WHERE owner_id='{}' AND kind='met'",
            id(&alice.account)
        )) >= met(&alice),
        "the blocker's met key rotated"
    );
    // Blocking again changes nothing and needs no rotation.
    assert_eq!(
        alice.block_account(&id(&bob.account)).unwrap()["rotation_required"],
        false
    );

    // Bob's send looks exactly like any other; Alice never receives it.
    let hidden = bob.send_chat(&chat, "are you there?").unwrap();
    assert_eq!(keys(&hidden), keys(&normal));
    assert_eq!(hidden["duplicate"], false);
    assert_eq!(
        messages(&mut bob, &chat),
        ["hello", "hi back", "are you there?"]
    );
    assert_eq!(messages(&mut alice, &chat), ["hello", "hi back"]);
    let raw = alice.get(&format!("/chats/{chat}/messages")).unwrap();
    assert!(!raw.to_string().contains(&field(&hidden, "id")));

    // Alice can't message the person she blocked (she knows she blocked them).
    fail(alice.send_chat(&chat, "go away"), "blocked");

    // Unblock removes the block only: no reconnection, the hidden message stays hidden.
    alice.unblock_account(&id(&bob.account)).unwrap();
    assert!(!active(&s, &alice, &bob));
    assert!(!active(&s, &bob, &alice));
    assert_eq!(alice.get("/blocks").unwrap()["blocked"], json!([]));
    assert_eq!(messages(&mut alice, &chat), ["hello", "hi back"]);
    bob.send_chat(&chat, "after unblock").unwrap();
    alice.send_chat(&chat, "ok").unwrap();
    assert_eq!(
        messages(&mut alice, &chat),
        ["hello", "hi back", "after unblock", "ok"]
    );
}

#[test]
fn calls_from_the_blocked_person_never_ring_and_the_blocker_cannot_call() {
    let s = system();
    let (mut alice, mut bob, chat) = pair(&s, "blc_alice", "blc_bobby");
    alice.block_account(&id(&bob.account)).unwrap();
    let cursor = alice.call_poll(0, 0).unwrap()["cursor"].as_i64().unwrap();

    // Bob's call starts like any call that nobody answers.
    let call = bob.call_start(&chat, "audio").unwrap();
    let call_id = field(&call, "id");
    assert_eq!(call["relay_required"], true);
    assert!(call["ring_seconds"].as_i64().unwrap() > 0);
    let seen = bob.get(&format!("/calls/{call_id}")).unwrap();
    assert_eq!(seen["state"], "ringing");
    let from = bob.call_participant();
    bob.call_signal(
        &chat,
        &call_id,
        &field(&call, "epoch_id"),
        &json!({"kind":"offer","from":from,"sdp":"v=0"}),
    )
    .unwrap();

    // Alice's devices see no ringing call and no signal.
    let poll = alice.call_poll(cursor, 0).unwrap();
    assert_eq!(poll["calls"], json!([]), "{poll}");
    assert_eq!(poll["signals"], json!([]), "{poll}");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM call_signals WHERE recipient_id='{}'",
            id(&alice.account)
        )),
        0
    );
    // Bob gives up: still nothing for Alice.
    bob.post_json(
        &format!("/calls/{call_id}/state"),
        json!({"state":"ended","reason":"missed"}),
    )
    .unwrap();

    // Alice can't call the person she blocked.
    fail(alice.call_start(&chat, "audio"), "blocked");
    fail(alice.call_start(&chat, "video"), "blocked");
}

#[test]
fn a_block_declines_pending_requests_and_refuses_new_ones() {
    let s = system();
    let mut alice = s.user("blr_alice", false);
    let mut bob = s.user("blr_bobby", false);
    let mut carol = s.user("blr_carol", false);
    let bob_id = id(&bob.account);
    let request = bob
        .send_message_request(&id(&alice.account), "hi there")
        .unwrap();
    assert_eq!(request["state"], "pending");
    // Alice has her own pending request to Carol; Carol blocks Alice.
    alice
        .send_message_request(&id(&carol.account), "hello")
        .unwrap();

    alice.block_account(&bob_id).unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM message_requests WHERE sender_id='{bob_id}' AND state='declined'"
        )),
        1
    );
    assert_eq!(
        alice.message_requests(false).unwrap()["incoming"],
        json!([])
    );
    // Alice drops out of Bob's directory (as before); a request sent anyway resolves to the
    // same one, still shown as pending (no hint).
    fail(
        bob.send_message_request(&id(&alice.account), "hi again"),
        "404",
    );
    let sealed = json!({"v":1,"enc":"a".repeat(43),"ciphertext":"b".repeat(100)});
    let again = bob
        .post_json(
            "/message-requests",
            json!({"id":uuid::Uuid::new_v4().to_string(),"recipient_id":id(&alice.account),
                   "message":sealed,"sender_copy":sealed}),
        )
        .unwrap();
    assert_eq!(again["state"], "pending");
    assert_eq!(again["id"], request["id"]);

    carol.block_account(&id(&alice.account)).unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM message_requests WHERE recipient_id='{}' AND state='declined'",
            id(&carol.account)
        )),
        1
    );
    // Someone the blocker never heard from can't start a request either.
    fail(carol.send_message_request(&id(&alice.account), "hi"), "404");
    let mut dave = s.user("blr_david", false);
    dave.block_account(&bob_id).unwrap();
    fail(bob.send_message_request(&id(&dave.account), "hi"), "404");
    // Unblocking does not bring the request back as pending.
    alice.unblock_account(&bob_id).unwrap();
    assert_eq!(
        alice.message_requests(false).unwrap()["incoming"],
        json!([])
    );
}

#[test]
fn group_chats_are_unaffected_by_a_block() {
    let s = system();
    let mut alice = s.user("blg_alice", false);
    alice.publish_device().unwrap();
    let mut bob = s.user("blg_bobby", false);
    let mut carol = s.user("blg_carol", false);
    for c in [&mut bob, &mut carol] {
        connect(&mut alice, c);
        c.publish_device().unwrap();
    }
    let group = alice
        .create_group("Supper club", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    bob.sync_chat(&group).unwrap();
    carol.sync_chat(&group).unwrap();
    alice.block_account(&id(&bob.account)).unwrap();
    bob.send_chat(&group, "bringing bread").unwrap();
    alice.send_chat(&group, "great").unwrap();
    let texts = |c: &mut Sdk| -> Vec<String> {
        c.history(&group)
            .unwrap()
            .as_array()
            .unwrap()
            .iter()
            .filter_map(|m| {
                m["body"]["text"]
                    .as_str()
                    .filter(|t| !t.is_empty())
                    .map(String::from)
            })
            .collect()
    };
    assert_eq!(texts(&mut alice), ["bringing bread", "great"]);
    assert_eq!(texts(&mut carol), ["bringing bread", "great"]);
}

/// A guest (device account without email) whose device can chat.
fn guest(s: &System) -> Sdk {
    let mut g = s.client();
    g.prepare_anonymous(PASSWORD).unwrap();
    g.register_anonymous("web").unwrap();
    g.publish_device().unwrap();
    g
}

#[test]
fn a_guest_blocks_and_unblocks_people_they_can_reach_and_nobody_else() {
    let s = system();
    let mut g = guest(&s);
    let mut bob = s.user_adapter("blh_bobby", false, "openmls-pq");
    bob.publish_device().unwrap();
    let stranger = s.user("blh_stranger", false);

    // No connection and no shared chat: refused as before, and nothing is stored.
    fail(
        g.block_account(&id(&stranger.account)),
        "403: account_required",
    );
    fail(g.block_account(&id(&bob.account)), "403: account_required");
    assert_eq!(g.get("/blocks").unwrap()["blocked"], json!([]));

    let code = bob.connection_code().unwrap();
    let request = id(&g.scan_connection_code(&field(&code, "token")).unwrap());
    bob.accept_connection(&request).unwrap();
    let chat = g.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    bob.send_chat(&chat, "hi").unwrap();
    assert_eq!(messages(&mut g, &chat), ["hi"]);

    // The connection ends; a guest has no audience keys, so no rotation is asked for.
    let blocked = g.block_account(&id(&bob.account)).unwrap();
    assert_eq!(blocked["disconnected"], true);
    assert_eq!(blocked["rotation_required"], false);
    assert!(!active(&s, &g, &bob));
    assert!(!active(&s, &bob, &g));
    assert_eq!(
        g.get("/blocks").unwrap()["blocked"],
        json!([id(&bob.account)])
    );
    bob.send_chat(&chat, "are you there?").unwrap();
    assert_eq!(messages(&mut g, &chat), ["hi"]);
    fail(g.send_chat(&chat, "go away"), "blocked");

    // Unblock, then block again: no longer connected, but the shared chat is enough.
    g.unblock_account(&id(&bob.account)).unwrap();
    assert_eq!(g.get("/blocks").unwrap()["blocked"], json!([]));
    bob.send_chat(&chat, "after unblock").unwrap();
    assert_eq!(messages(&mut g, &chat), ["hi", "after unblock"]);
    let again = g.block_account(&id(&bob.account)).unwrap();
    assert_eq!(again["disconnected"], false);
}

#[test]
fn a_guest_can_be_blocked_and_blocks_another_guest() {
    let s = system();
    let (mut a, mut b) = (guest(&s), guest(&s));
    let code = b.connection_code().unwrap();
    let request = id(&a.scan_connection_code(&field(&code, "token")).unwrap());
    b.accept_connection(&request).unwrap();
    // Connected without a chat yet.
    let blocked = a.block_account(&id(&b.account)).unwrap();
    assert_eq!(blocked["disconnected"], true);
    assert_eq!(blocked["rotation_required"], false);
    fail(
        b.create_chat(&[id(&a.account)]),
        "in_person_connection_required",
    );
}
