//! Community membership against the real server and both MLS adapters
//! (docs/specs/community-spaces-and-membership.md): removal and bans rotate every channel through
//! the MLS removal flow, the 500-account cap holds for concurrent joins and approvals, hidden
//! memberships stay out of public views, and history reaches a new member's device from another
//! member's device within the community's policy, including when no holder was online at first.
mod common;
use common::*;
use serde_json::{json, Value};
use std::sync::{Arc, Barrier};

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn person(s: &System, name: &str, adapter: &str) -> Sdk {
    let mut c = s.user_adapter(name, false, adapter);
    c.publish_device().unwrap();
    c
}

/// Texts of a chat as this device keeps them (no server read).
fn kept(c: &Sdk, chat: &str) -> Vec<String> {
    c.local_chat_history(chat)
        .as_array()
        .unwrap()
        .iter()
        .filter_map(|m| m["body"]["text"].as_str().map(str::to_owned))
        .collect()
}

fn newest_application(s: &System, chat: &str) -> Value {
    s.json(&format!(
        "SELECT packet FROM chat_messages WHERE conversation_id='{chat}' AND kind='application' ORDER BY sequence DESC LIMIT 1"
    ))
}

/// One HTTP request outside the SDK (the SDK client is not `Send`): `(status, body)`.
fn raw(base: &str, token: &str, method: &str, path: &str, body: Value) -> (u16, Value) {
    let r = reqwest::blocking::Client::new()
        .request(
            reqwest::Method::from_bytes(method.as_bytes()).unwrap(),
            format!("{base}{path}"),
        )
        .bearer_auth(token)
        .json(&body)
        .send()
        .unwrap();
    let status = r.status().as_u16();
    (status, r.json().unwrap_or(Value::Null))
}

fn token(c: &Sdk) -> String {
    c.token.as_str().unwrap().to_owned()
}

#[test]
fn starting_a_community_provisions_one_encrypted_general_on_retry() {
    let s = system();
    let mut owner = person(&s, "creator", "mls-rs");
    let id = socialhub_client_core::uid();
    let details = json!({"id":id,"title":"Repair Club","description":"Fix things together"});
    let created = owner
        .create_community_with_general(&details, None, None)
        .unwrap();
    assert_eq!(
        owner
            .create_community_with_general(&details, None, None)
            .unwrap(),
        created
    );
    let channel = created["channel_id"].as_str().unwrap();
    let rows = owner.chat_list().unwrap();
    assert_eq!(
        rows["chats"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|row| row["community_id"] == id)
            .count(),
        1
    );
    assert_eq!(owner.group_info(channel).unwrap()["name"], "General");
    owner.send_chat(channel, "See you on Sunday").unwrap();
    owner.sync_chat(channel).unwrap();
    assert!(kept(&owner, channel).contains(&"See you on Sunday".to_owned()));
}

fn removal(adapter: &str) {
    let s = system();
    let mut alice = s.user_adapter("alice", true, adapter);
    alice.publish_device().unwrap();
    let community = alice.community_create("Makers", None).unwrap();
    let general = alice
        .create_community_channel(&community, "General", &[])
        .unwrap();
    let sewing = alice
        .create_community_channel(&community, "Sewing", &[])
        .unwrap();
    let mut bob = person(&s, "bobby", adapter);
    let mut carol = person(&s, "carol", adapter);
    for c in [&mut bob, &mut carol] {
        assert_eq!(
            c.community_join(&community, &[]).unwrap()["state"],
            "member"
        );
    }
    // Admitted, not yet in the encrypted groups: any member's device adds them.
    let info = alice.get(&format!("/chats/{general}")).unwrap();
    assert_eq!(info["community_adds"].as_array().unwrap().len(), 2);
    for chat in [&general, &sewing] {
        alice.maintain_group(chat).unwrap();
        for c in [&mut bob, &mut carol] {
            assert_eq!(c.sync_chat(chat).unwrap()["live_state"], "ready");
        }
    }
    // Community channels admit through the community only, never by a channel link.
    fail(
        alice.group_link_create(&general, false, None, None, None, None),
        "community_channel_link",
    );
    bob.send_chat(&general, "hello makers").unwrap();
    carol.send_chat(&sewing, "thread colours?").unwrap();
    alice.sync_chat(&general).unwrap();
    assert!(kept(&alice, &general).contains(&"hello makers".to_owned()));

    // Remove Bob: he stops receiving at once in every channel; each channel is paused until a
    // remaining device commits his removal with a fresh epoch that grants him nothing.
    let bob_id = id(&bob.account);
    let bob_states: Vec<Value> = [&general, &sewing]
        .iter()
        .map(|c| bob.state["groups"][c.as_str()].clone())
        .collect();
    fail(
        alice.community_remove(&community, &id(&alice.account), false),
        "invalid_membership_change",
    );
    fail(
        carol.community_remove(&community, &bob_id, false),
        "admin_required",
    );
    alice.community_remove(&community, &bob_id, false).unwrap();
    for chat in [&general, &sewing] {
        assert_eq!(
            alice.get(&format!("/chats/{chat}")).unwrap()["pending_removals"],
            json!([bob_id])
        );
        fail(bob.sync_chat(chat), "404");
    }
    carol.send_chat(&general, "after Bob left").unwrap();
    alice.send_chat(&sewing, "sewing after Bob").unwrap();
    for (chat, old) in [(&general, &bob_states[0]), (&sewing, &bob_states[1])] {
        assert_eq!(
            alice.get(&format!("/chats/{chat}")).unwrap()["pending_removals"],
            json!([])
        );
        let newest = newest_application(&s, chat);
        let epoch = newest["message"]["epoch_id"].as_str().unwrap();
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM archive_grants WHERE epoch_id='{epoch}' AND recipient_id='{bob_id}'"
            )),
            0,
            "the rotated epoch grants nothing to the removed member"
        );
        assert!(bob
            .mls(
                "receive",
                Some(old),
                json!({"message":newest["message"]["mls_message"]})
            )
            .is_err());
    }
    carol.sync_chat(&sewing).unwrap();
    assert!(kept(&carol, &sewing).contains(&"sewing after Bob".to_owned()));

    // Only active community members can be in a channel, whoever commits the add: a removed
    // member's key packages aren't even handed out any more.
    fail(
        alice.group_add(&general, std::slice::from_ref(&bob_id)),
        "unavailable",
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM community_channel_adds WHERE account_id='{bob_id}'"
        )),
        0
    );
    // A removed member asks again (approval even in an open community); a banned one can't.
    let again = bob.community_join(&community, &[]).unwrap();
    assert_eq!(again["state"], "pending");
    let carol_id = id(&carol.account);
    alice.community_remove(&community, &carol_id, true).unwrap();
    fail(carol.community_join(&community, &[]), "community_banned");
    alice.send_chat(&general, "after the ban").unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM conversation_members m JOIN conversations c ON c.id=m.conversation_id
              WHERE c.community_id='{community}' AND m.account_id IN ('{bob_id}','{carol_id}') AND m.active"
        )),
        0
    );
    // Unban: admitted again without any history backfill (nothing from the ban interval).
    alice.community_unban(&community, &carol_id).unwrap();
    alice.maintain_group(&general).unwrap();
    assert_eq!(carol.sync_chat(&general).unwrap()["live_state"], "ready");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM community_history_grants g JOIN community_members m
               ON m.community_id=g.community_id AND m.account_id=g.account_id
              WHERE g.account_id='{carol_id}' AND g.admitted_at=m.admitted_at"
        )),
        0,
        "nothing is handed over for the admission after the ban"
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM community_history_grants WHERE account_id='{carol_id}'
              AND state NOT IN ('cancelled','delivered','expired')"
        )),
        0,
        "the ban cancelled what was still open from before"
    );
    alice.send_chat(&general, "welcome back").unwrap();
    carol.sync_chat(&general).unwrap();
    assert!(kept(&carol, &general).contains(&"welcome back".to_owned()));

    // Banning someone who never joined and lifting it doesn't make them a member.
    let mut dave = person(&s, "davey", adapter);
    let dave_id = id(&dave.account);
    alice.community_remove(&community, &dave_id, true).unwrap();
    assert_eq!(
        alice.community_unban(&community, &dave_id).unwrap()["state"],
        "left"
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM community_members WHERE community_id='{community}' AND account_id='{dave_id}' AND state='active'"
        )),
        0
    );
    assert_eq!(
        dave.community_join(&community, &[]).unwrap()["state"],
        "member"
    );
}

#[test]
fn removal_and_ban_rotate_every_channel_openmls() {
    removal("openmls")
}
#[test]
fn removal_and_ban_rotate_every_channel_mls_rs() {
    removal("mls-rs")
}

/// Accounts that exist only as rows, to fill a community to its boundary quickly.
fn seed_members(s: &System, community: &str, n: usize) -> Vec<String> {
    let ids: Vec<String> = (0..n).map(|_| socialhub_client_core::uid()).collect();
    let list = ids
        .iter()
        .map(|i| format!("'{i}'"))
        .collect::<Vec<_>>()
        .join(",");
    s.sql(&format!(
        "INSERT INTO accounts(id,email,username,bundle,auth_public_key,signing_public_key,receiving_public_key)
         SELECT i, i||'@seed.example.test', 'seed_'||replace(i,'-',''), '{{}}', 'seed', 'seed', 'seed'
           FROM unnest(ARRAY[{list}]) AS i;
         INSERT INTO community_members(community_id,account_id,state,role)
         SELECT '{community}', i, 'active', 'member' FROM unnest(ARRAY[{list}]) AS i;"
    ));
    ids
}

fn active(s: &System, community: &str) -> i64 {
    s.count(&format!(
        "SELECT count(*) FROM community_members WHERE community_id='{community}' AND state='active'"
    ))
}

#[test]
fn the_500_account_cap_holds_for_concurrent_joins_and_approvals() {
    let s = system();
    assert_eq!(s.state.settings.limits.community_members, 500);
    let mut owner = s.user("owner", true);
    let community = owner.community_create("Repair café", None).unwrap();
    let seeded = seed_members(&s, &community, 497);
    assert_eq!(active(&s, &community), 498);

    // Five people join at the same moment with room for two: exactly two get in.
    let joiners: Vec<Sdk> = (0..5)
        .map(|n| s.user(&format!("joiner{n}"), false))
        .collect();
    let barrier = Arc::new(Barrier::new(joiners.len()));
    let results: Vec<(u16, Value)> = std::thread::scope(|scope| {
        let handles: Vec<_> = joiners
            .iter()
            .map(|j| {
                let (base, token, barrier, community) =
                    (s.base.clone(), token(j), barrier.clone(), community.clone());
                scope.spawn(move || {
                    barrier.wait();
                    raw(
                        &base,
                        &token,
                        "POST",
                        &format!("/communities/{community}/join"),
                        json!({"answers":[]}),
                    )
                })
            })
            .collect();
        handles.into_iter().map(|h| h.join().unwrap()).collect()
    });
    let admitted = results.iter().filter(|(code, _)| *code == 200).count();
    let full = results
        .iter()
        .filter(|(code, body)| *code == 409 && body.to_string().contains("community_full"))
        .count();
    assert_eq!((admitted, full), (2, 3), "{results:?}");
    assert_eq!(active(&s, &community), 500);
    let view = owner.community(&community).unwrap();
    assert_eq!(
        (view["members"].clone(), view["full"].clone()),
        (json!(500), json!(true))
    );
    // A member joining again gets their membership, even at capacity.
    let member = joiners
        .iter()
        .zip(&results)
        .find(|(_, (code, _))| *code == 200)
        .unwrap()
        .0;
    let (code, body) = raw(
        &s.base,
        &token(member),
        "POST",
        &format!("/communities/{community}/join"),
        json!({"answers":[]}),
    );
    assert_eq!((code, body["state"].clone()), (200, json!("member")));

    // Approval with a question: requests reserve no place; approvals share the same check.
    owner
        .community_settings(
            &community,
            "approval",
            &["What do you repair?".into()],
            "full",
        )
        .unwrap();
    for gone in &seeded[..2] {
        owner.community_remove(&community, gone, false).unwrap();
    }
    assert_eq!(active(&s, &community), 498);
    let askers: Vec<Sdk> = (0..3)
        .map(|n| s.user(&format!("asker{n}"), false))
        .collect();
    let mut requests = vec![];
    for a in &askers {
        let (code, body) = raw(
            &s.base,
            &token(a),
            "POST",
            &format!("/communities/{community}/join"),
            json!({"answers":[]}),
        );
        assert_eq!(
            (code, body.to_string().contains("invalid_answers")),
            (422, true)
        );
        let (code, body) = raw(
            &s.base,
            &token(a),
            "POST",
            &format!("/communities/{community}/join"),
            json!({"answers":["bikes and lamps"]}),
        );
        assert_eq!((code, body["state"].clone()), (200, json!("pending")));
        requests.push(body["request_id"].as_str().unwrap().to_owned());
    }
    assert_eq!(active(&s, &community), 498);
    // Answers: admins only; never in the public view or on a profile.
    let listed = owner.community_requests(&community).unwrap();
    assert_eq!(listed["requests"][0]["answers"], json!(["bikes and lamps"]));
    let asker_id = id(&askers[0].account);
    let (code, _) = raw(
        &s.base,
        &token(&askers[1]),
        "GET",
        &format!("/communities/{community}/join-requests"),
        Value::Null,
    );
    assert_eq!(code, 403);
    for path in [
        format!("/communities/{community}"),
        format!("/people/{asker_id}/communities"),
    ] {
        let mut visitor = s.client();
        assert!(!visitor
            .get(&path)
            .unwrap()
            .to_string()
            .contains("bikes and lamps"));
    }
    let barrier = Arc::new(Barrier::new(requests.len()));
    let approvals: Vec<(u16, Value)> = std::thread::scope(|scope| {
        let handles: Vec<_> = requests
            .iter()
            .map(|rid| {
                let (base, token, barrier, path) = (
                    s.base.clone(),
                    token(&owner),
                    barrier.clone(),
                    format!("/communities/{community}/join-requests/{rid}/approve"),
                );
                scope.spawn(move || {
                    barrier.wait();
                    raw(&base, &token, "POST", &path, json!({}))
                })
            })
            .collect();
        handles.into_iter().map(|h| h.join().unwrap()).collect()
    });
    let approved = approvals.iter().filter(|(code, _)| *code == 200).count();
    assert_eq!(approved, 2, "{approvals:?}");
    assert!(approvals
        .iter()
        .any(|(code, body)| *code == 409 && body.to_string().contains("community_full")));
    assert_eq!(active(&s, &community), 500);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM community_join_requests WHERE community_id='{community}' AND state='pending'"
        )),
        1,
        "the request that didn't fit keeps waiting"
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM community_join_requests WHERE community_id='{community}'
              AND state<>'pending' AND answers<>'[]'::jsonb"
        )),
        0,
        "answers are erased once a request is decided"
    );
}

#[test]
fn hidden_memberships_stay_out_of_public_views() {
    let s = system();
    let mut owner = s.user("owner", true);
    let community = owner.community_create("Choir", None).unwrap();
    let mut visible = s.user("visible", false);
    let mut quiet = s.user("quiet", false);
    for c in [&mut visible, &mut quiet] {
        c.community_join(&community, &[]).unwrap();
    }
    quiet.community_set_hidden(&community, true).unwrap();
    let quiet_id = id(&quiet.account);
    let mut visitor = s.client();
    assert_eq!(
        visitor
            .get(&format!("/people/{quiet_id}/communities"))
            .unwrap(),
        json!({"communities":[]})
    );
    assert_eq!(
        visitor
            .get(&format!("/people/{}/communities", id(&visible.account)))
            .unwrap()["communities"][0]["id"],
        community
    );
    let listed = |c: &mut Sdk| -> Vec<String> {
        c.community_members(&community).unwrap()["members"]
            .as_array()
            .unwrap()
            .iter()
            .map(|m| id(&m["account"]))
            .collect()
    };
    assert!(!listed(&mut visible).contains(&quiet_id));
    assert!(listed(&mut quiet).contains(&quiet_id));
    let admin_view = owner.community_members(&community).unwrap();
    let row = admin_view["members"]
        .as_array()
        .unwrap()
        .iter()
        .find(|m| id(&m["account"]) == quiet_id)
        .unwrap()
        .clone();
    assert_eq!(row["hidden"], true);
    assert_eq!(
        quiet.my_communities().unwrap()["communities"][0]["hidden"],
        true
    );
    // Hiding never removes the membership itself: the count still includes it.
    assert_eq!(
        visitor.get(&format!("/communities/{community}")).unwrap()["members"],
        3
    );
}

fn handover(adapter: &str) {
    let s = system();
    let mut alice = s.user_adapter("alice", true, adapter);
    alice.publish_device().unwrap();
    let community = alice.community_create("Bike kitchen", None).unwrap();
    let general = alice
        .create_community_channel(&community, "General", &[])
        .unwrap();
    let mut bob = person(&s, "bobby", adapter);
    bob.community_join(&community, &[]).unwrap();
    alice.maintain_group(&general).unwrap();
    bob.sync_chat(&general).unwrap();
    alice.send_chat(&general, "early one").unwrap();
    bob.send_chat(&general, "early two").unwrap();
    bob.sync_chat(&general).unwrap();

    // Full history: Dave is added, but no holder is online yet. His device publishes its key and
    // the handover waits in the queue.
    let mut dave = person(&s, "david", adapter);
    dave.community_join(&community, &[]).unwrap();
    alice.maintain_group(&general).unwrap();
    // (maintain_group also served the handover if a key was already there; it wasn't.)
    assert_eq!(dave.sync_chat(&general).unwrap()["live_state"], "ready");
    assert!(kept(&dave, &general).is_empty());
    assert_eq!(dave.community_history_sync().unwrap()["keys"], 1);
    let dave_id = id(&dave.account);
    let grant = |s: &System, account: &str| -> Value {
        s.json(&format!(
            "SELECT to_jsonb(g) - 'sealed' - 'destination_key' FROM community_history_grants g WHERE account_id='{account}' ORDER BY created_at DESC LIMIT 1"
        ))
    };
    assert_eq!(grant(&s, &dave_id)["state"], "queued");
    // Later, Bob's device comes online and serves it; Dave's device imports and acknowledges.
    assert_eq!(bob.community_history_serve().unwrap()["served"], 1);
    assert_eq!(grant(&s, &dave_id)["state"], "sealed");
    let first = dave.community_history_sync().unwrap();
    assert_eq!(first["imported"], 2);
    assert_eq!(kept(&dave, &general), ["early one", "early two"]);
    assert_eq!(dave.community_history_sync().unwrap()["acknowledged"], 1);
    assert_eq!(grant(&s, &dave_id)["state"], "delivered");
    // The server held only ciphertext and dropped it after delivery.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM community_history_grants WHERE account_id='{dave_id}' AND sealed IS NOT NULL"
        )),
        0
    );

    // History from join date: Eve's admission forces a fresh epoch before anything is sent, so the
    // key handed to her opens only what came after she was admitted.
    alice
        .community_settings(&community, "open", &[], "from_join")
        .unwrap();
    let mut eve = person(&s, "eve", adapter);
    eve.community_join(&community, &[]).unwrap();
    assert_eq!(
        alice.get(&format!("/chats/{general}")).unwrap()["epoch_cutover"],
        true
    );
    alice.send_chat(&general, "after Eve's admission").unwrap();
    assert_eq!(
        alice.get(&format!("/chats/{general}")).unwrap()["epoch_cutover"],
        false
    );
    alice.maintain_group(&general).unwrap();
    eve.sync_chat(&general).unwrap();
    assert_eq!(eve.community_history_sync().unwrap()["keys"], 1);
    bob.sync_chat(&general).unwrap();
    assert_eq!(bob.community_history_serve().unwrap()["served"], 1);
    assert_eq!(eve.community_history_sync().unwrap()["imported"], 1);
    assert_eq!(kept(&eve, &general), ["after Eve's admission"]);
    let eve_id = id(&eve.account);
    let sealed = grant(&s, &eve_id);
    let early_epoch = s.json(&format!(
        "SELECT to_jsonb(packet->'message'->>'epoch_id') FROM chat_messages WHERE conversation_id='{general}' AND kind='application' ORDER BY sequence LIMIT 1"
    ));
    assert!(!sealed["epoch_ids"]
        .as_array()
        .unwrap()
        .contains(&early_epoch));

    // No history: nothing is queued at all.
    alice
        .community_settings(&community, "open", &[], "none")
        .unwrap();
    let mut frank = person(&s, "frank", adapter);
    frank.community_join(&community, &[]).unwrap();
    alice.maintain_group(&general).unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM community_history_grants WHERE account_id='{}'",
            id(&frank.account)
        )),
        0
    );

    // A policy change and a removal both cancel handovers that weren't delivered yet.
    alice
        .community_settings(&community, "open", &[], "full")
        .unwrap();
    let mut gina = person(&s, "ginaa", adapter);
    gina.community_join(&community, &[]).unwrap();
    alice.maintain_group(&general).unwrap();
    gina.sync_chat(&general).unwrap();
    assert_eq!(gina.community_history_sync().unwrap()["keys"], 1);
    alice
        .community_settings(&community, "open", &[], "none")
        .unwrap();
    assert_eq!(gina.community_history_sync().unwrap()["keys"], 0);
    assert_eq!(bob.community_history_serve().unwrap()["served"], 0);
    let gina_id = id(&gina.account);
    alice
        .community_settings(&community, "open", &[], "full")
        .unwrap();
    alice.community_remove(&community, &gina_id, false).unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM community_history_grants WHERE account_id='{gina_id}' AND state IN ('queued','leased','sealed')"
        )),
        0
    );
}

#[test]
fn history_handover_follows_the_policy_openmls() {
    handover("openmls")
}
#[test]
fn history_handover_follows_the_policy_mls_rs() {
    handover("mls-rs")
}
