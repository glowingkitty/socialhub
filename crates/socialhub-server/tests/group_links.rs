//! Group invite links (docs/specs/group-invite-links.md) against the real server: create, a guest
//! and an account join without meeting anyone, end-to-end encryption between all of them, no
//! history before joining, guests text-only, the join system line, reset and revoke, expiry,
//! most joins, removed people can't come back through the link, a forged join request is refused,
//! the size and rate limits, and that the server stores no name, secret or message.
mod common;
use common::*;
use serde_json::{json, Value};

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn member(s: &System, name: &str, creator: &mut Sdk) -> Sdk {
    let mut c = s.user(name, false);
    connect(creator, &mut c);
    c.publish_device().unwrap();
    c
}
fn guest(s: &System, name: &str) -> Sdk {
    let mut g = s.client();
    g.prepare_anonymous(PASSWORD).unwrap();
    g.register_anonymous("web").unwrap();
    g.set_private_name(name).unwrap();
    g.publish_device().unwrap();
    g
}
fn texts(c: &mut Sdk, chat: &str) -> Vec<String> {
    c.history(chat)
        .unwrap()
        .as_array()
        .unwrap()
        .iter()
        .filter(|m| m["body"]["system"].is_null())
        .map(|m| field(&m["body"], "text"))
        .collect()
}
fn systems(c: &mut Sdk, chat: &str) -> Vec<Value> {
    c.history(chat)
        .unwrap()
        .as_array()
        .unwrap()
        .iter()
        .filter(|m| !m["body"]["system"].is_null())
        .map(|m| m["body"]["system"].clone())
        .collect()
}
fn link(c: &mut Sdk, chat: &str) -> (String, String) {
    let l = c.group_link(chat).unwrap();
    (field(&l, "token"), field(&l, "key"))
}
/// Ask through the link, let a member's device add the joiner, then sync and announce.
fn join(s: &System, joiner: &mut Sdk, adder: &mut Sdk, chat: &str, token: &str, key: &str) {
    let r = joiner.group_link_join(token, key).unwrap();
    assert_eq!(r["state"], "pending", "{r}");
    assert_eq!(r["chat_id"], chat);
    let id = field(&r, "id");
    assert_eq!(
        joiner.group_link_request_state(&id).unwrap()["state"],
        "pending"
    );
    adder.maintain_group(chat).unwrap();
    assert_eq!(
        joiner.group_link_request_state(&id).unwrap()["state"],
        "member"
    );
    assert_eq!(joiner.sync_chat(chat).unwrap()["live_state"], "ready");
    joiner.group_link_announce(chat).unwrap();
    let _ = s;
}
fn stored(s: &System) -> String {
    [
        "SELECT coalesce(json_agg(c),'[]'::json) FROM conversations c",
        "SELECT coalesce(json_agg(m.packet),'[]'::json) FROM chat_messages m",
        "SELECT coalesce(json_agg(l),'[]'::json) FROM group_invite_links l",
        "SELECT coalesce(json_agg(r),'[]'::json) FROM group_join_requests r",
    ]
    .iter()
    .map(|q| s.json(q).to_string())
    .collect::<Vec<_>>()
    .join("\n")
}

#[test]
fn guests_and_accounts_join_through_the_link_end_to_end() {
    let s = system();
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", &mut alice);
    let chat = alice
        .create_group("Climbing crew", &[id(&bob.account)], None)
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    alice.send_chat(&chat, "before anyone joined").unwrap();

    // Only admins make the link; members can't.
    fail(
        bob.group_link_create(&chat, false, None, None, None),
        "admin_required",
    );
    let made = alice
        .group_link_create(&chat, false, Some(b"tiny-jpeg".as_slice()), None, None)
        .unwrap();
    assert_eq!(made["version"], 1);
    assert_eq!(made["active"], true);
    assert!(made["expires_at"].is_string(), "7 days by default");
    let (token, key) = (field(&made, "token"), field(&made, "key"));
    // Every member's device reads the same link from the sealed record.
    assert_eq!(link(&mut bob, &chat), (token.clone(), key.clone()));

    // Opening the link: no session needed, the preview opens only with the secret.
    let mut visitor = s.client();
    let preview = visitor.group_link_inspect(&token, &key).unwrap();
    assert_eq!(preview["name"], "Climbing crew");
    assert_eq!(preview["members"], 2);
    assert_eq!(
        preview["photo"],
        socialhub_client_core::encoded(b"tiny-jpeg")
    );
    let wrong = "A".repeat(43);
    fail(
        visitor.group_link_inspect(&token, &wrong),
        "invalid_group_link",
    );
    fail(
        visitor.group_link_inspect(&wrong, &key),
        "group_link_unavailable",
    );

    // A guest who met no one joins; Bob (not an admin) adds them from his device.
    let mut anna = guest(&s, "Anna");
    join(&s, &mut anna, &mut bob, &chat, &token, &key);
    assert!(
        texts(&mut anna, &chat).is_empty(),
        "no history before joining"
    );
    anna.send_chat(&chat, "hi from Anna").unwrap();
    // An account joins too (Alice's device adds them).
    let mut chris = s.user("chris", false);
    chris.publish_device().unwrap();
    join(&s, &mut chris, &mut alice, &chat, &token, &key);
    chris.send_chat(&chat, "hi from Chris").unwrap();
    alice.send_chat(&chat, "welcome both").unwrap();
    for c in [&mut alice, &mut bob] {
        let t = texts(c, &chat);
        assert_eq!(
            t[t.len() - 3..],
            ["hi from Anna", "hi from Chris", "welcome both"]
        );
    }
    assert_eq!(
        texts(&mut anna, &chat),
        ["hi from Anna", "hi from Chris", "welcome both"]
    );
    assert_eq!(texts(&mut chris, &chat), ["hi from Chris", "welcome both"]);
    // "Anna joined via invite link": the line carries her private name, end to end.
    let joined: Vec<Value> = systems(&mut alice, &chat)
        .into_iter()
        .filter(|e| e["type"] == "joined")
        .collect();
    assert_eq!(joined.len(), 2);
    assert_eq!(
        joined[0],
        json!({"type":"joined","via":"link","name":"Anna"})
    );
    // Announced once.
    anna.group_link_announce(&chat).unwrap();
    assert_eq!(
        systems(&mut bob, &chat)
            .iter()
            .filter(|e| e["type"] == "joined")
            .count(),
        2
    );
    assert_eq!(
        anna.group_info(&chat).unwrap()["members"]
            .as_array()
            .unwrap()
            .len(),
        4
    );

    // Guests stay text-only; accounts send files as usual.
    fail(
        anna.send_chat_file(&chat, "a file", b"bytes", "f.txt"),
        "account_required",
    );
    chris
        .send_chat_file(&chat, "notes", b"route beta", "beta.txt")
        .unwrap();
    // Joining again: already a member.
    assert_eq!(
        anna.group_link_join(&token, &key).unwrap()["state"],
        "member"
    );
    assert_eq!(
        s.count("SELECT count(*) FROM group_join_requests WHERE state='pending' OR packet::text <> '{}'"),
        0,
        "done requests keep nothing but their state"
    );
    assert_eq!(alice.group_link(&chat).unwrap()["joins"], 2);

    // Nothing readable on the server: no name, no secret, no token, no message.
    let all = stored(&s);
    for secret in [
        "Climbing crew",
        "Anna",
        "hi from Anna",
        "welcome both",
        &key,
        &token,
        "tiny-jpeg",
    ] {
        assert!(!all.contains(secret), "server stores {secret}");
    }
    assert!(!all.contains(&socialhub_client_core::encoded(b"tiny-jpeg")));

    // Removed by an admin: the link can't bring them back.
    alice.group_remove(&chat, &id(&anna.account)).unwrap();
    fail(anna.group_link_join(&token, &key), "removed_from_group");

    // Rename: the preview follows.
    alice.group_rename(&chat, "Climbing club").unwrap();
    assert_eq!(
        visitor.group_link_inspect(&token, &key).unwrap()["name"],
        "Climbing club"
    );
    assert_eq!(link(&mut bob, &chat).0, token, "a rename keeps the link");

    // Reset: the old link stops at once, the new one works.
    let reset = alice
        .group_link_create(&chat, true, None, None, None)
        .unwrap();
    assert_eq!(reset["version"], 2);
    assert_ne!(field(&reset, "token"), token);
    fail(
        visitor.group_link_inspect(&token, &key),
        "group_link_unavailable",
    );
    let (token2, key2) = (field(&reset, "token"), field(&reset, "key"));
    assert_eq!(link(&mut chris, &chat), (token2.clone(), key2.clone()));
    let mut dora = guest(&s, "Dora");
    let pending = dora.group_link_join(&token2, &key2).unwrap();
    // Revoke while Dora waits: her request is gone and the link says so.
    fail(bob.group_link_revoke(&chat), "admin_required");
    alice.group_link_revoke(&chat).unwrap();
    assert_eq!(
        dora.group_link_request_state(&field(&pending, "id"))
            .unwrap()["state"],
        "gone"
    );
    fail(
        dora.group_link_join(&token2, &key2),
        "group_link_unavailable",
    );
    assert!(bob.group_link(&chat).unwrap().is_null());
    assert!(alice.group_info(&chat).unwrap()["invite_link"].is_null());
}

#[test]
fn expiry_most_joins_and_forged_requests() {
    let s = system();
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", &mut alice);
    let chat = alice
        .create_group("Book club", &[id(&bob.account)], None)
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    let made = alice
        .group_link_create(&chat, false, None, Some(1), Some(1))
        .unwrap();
    assert_eq!(made["max_joins"], 1);
    let (token, key) = (field(&made, "token"), field(&made, "key"));

    // A request whose proof wasn't made with the link's secret: the server can't tell, a
    // member's device refuses it and adds nobody.
    let mut eve = guest(&s, "Eve");
    let wrong_key = "B".repeat(43);
    let inspect = eve
        .post_json("/group-links/inspect", json!({"token":token}))
        .unwrap();
    let me = id(&eve.account);
    let proof = socialhub_client_core::crypto(
        json!({"key":socialhub_client_core::encoded([7u8;32]),"plaintext":socialhub_client_core::encoded(b"join"),"context":{"purpose":"group-link-join-proof","conversation_id":chat,"link_version":1,"account_id":me,"signing_public_key":eve.account["signing_public_key"]}}),
        "seal",
    )
    .unwrap();
    let request = eve
        .packet(
            json!({"v":1,"purpose":"group-link-join","request_id":socialhub_client_core::uid(),"conversation_id":chat,"link_version":inspect["version"],"account_id":me,"proof":proof}),
            false,
        )
        .unwrap();
    let forged = eve
        .post_json(
            "/group-links/join",
            json!({"token":token,"request":request}),
        )
        .unwrap();
    bob.maintain_group(&chat).unwrap();
    assert_eq!(
        eve.group_link_request_state(&field(&forged, "id")).unwrap()["state"],
        "refused"
    );
    assert_eq!(
        alice.group_info(&chat).unwrap()["members"]
            .as_array()
            .unwrap()
            .len(),
        2
    );
    let _ = wrong_key;

    // Most joins: 1 (Eve's request counted), so the next person sees the link as full.
    let mut finn = guest(&s, "Finn");
    fail(finn.group_link_inspect(&token, &key), "group_link_full");
    alice.group_link_settings(&chat, None, Some(0)).unwrap();
    join(&s, &mut finn, &mut alice, &chat, &token, &key);
    assert_eq!(finn.group_info(&chat).unwrap()["name"], "Book club");

    // Expired: a clear error.
    s.sql("UPDATE group_invite_links SET expires_at = now() - interval '1 minute'");
    let mut gina = guest(&s, "Gina");
    fail(gina.group_link_inspect(&token, &key), "group_link_expired");
    fail(gina.group_link_join(&token, &key), "group_link_expired");
    // Never expires.
    alice.group_link_settings(&chat, Some(0), None).unwrap();
    assert!(alice.group_link(&chat).unwrap()["expires_at"].is_null());
    assert_eq!(
        gina.group_link_inspect(&token, &key).unwrap()["name"],
        "Book club"
    );
}

#[test]
fn link_groups_take_more_guests_up_to_the_group_size() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.group_members = 7;
        s.limits.group_links.guest_joins_per_ip =
            socialhub_server::limits::Window::new(None, None, None);
        s.limits.group_links.joins_per_link =
            socialhub_server::limits::Window::new(None, None, Some(5));
    });
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", &mut alice);
    let chat = alice
        .create_group("Big", &[id(&bob.account)], None)
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    let (token, key) = {
        let l = alice
            .group_link_create(&chat, false, None, None, None)
            .unwrap();
        (field(&l, "token"), field(&l, "key"))
    };
    // Guests beyond the 5-member guest rule (this is a link group), up to the group size.
    let mut guests = vec![];
    for n in 0..5 {
        let mut g = guest(&s, &format!("Guest {n}"));
        if n < 5 {
            join(&s, &mut g, &mut alice, &chat, &token, &key);
        }
        guests.push(g);
    }
    assert_eq!(
        alice.group_info(&chat).unwrap()["members"]
            .as_array()
            .unwrap()
            .len(),
        7
    );
    let mut late = guest(&s, "Late");
    fail(late.group_link_join(&token, &key), "group_full");
    // The per-link rate limit: 5 joins today used up.
    alice.group_remove(&chat, &id(&guests[0].account)).unwrap();
    fail(
        late.group_link_join(&token, &key),
        "group_link_rate_limited",
    );
    // Without a link, a hand-made group with a guest keeps the 5-member rule.
    let mut carol = member(&s, "carol", &mut alice);
    let mut dave = member(&s, "david", &mut alice);
    let mut met = guest(&s, "Met");
    connect(&mut alice, &mut met);
    met.publish_device().unwrap();
    let mut erin = member(&s, "erinn", &mut alice);
    let mut frank = member(&s, "frank", &mut alice);
    fail(
        alice.create_group(
            "Small",
            &[
                id(&carol.account),
                id(&dave.account),
                id(&met.account),
                id(&erin.account),
                id(&frank.account),
            ],
            None,
        ),
        "anonymous_group_limit",
    );
    let _ = (&mut carol, &mut dave, &mut erin, &mut frank);
}
