//! Group chats (docs/specs/group-chats.md) against the real server, both MLS adapters: create,
//! send and receive, add and remove with key updates, leave, rename, photo, admin rules,
//! multi-device, guests (text only), limits, and that the server stores no name or content.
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

fn member(s: &System, name: &str, adapter: &str, creator: &mut Sdk) -> Sdk {
    let mut c = s.user_adapter(name, false, adapter);
    connect(creator, &mut c);
    c.publish_device().unwrap();
    c
}

/// The texts and system events of a chat's history, e.g. `["hi", "[added]"]`.
fn lines(c: &mut Sdk, chat: &str) -> Vec<String> {
    c.history(chat)
        .unwrap()
        .as_array()
        .unwrap()
        .iter()
        .map(|m| match m["body"]["system"]["type"].as_str() {
            Some(kind) => format!("[{kind}]"),
            None => field(&m["body"], "text"),
        })
        .collect()
}
fn texts(c: &mut Sdk, chat: &str) -> Vec<String> {
    lines(c, chat)
        .into_iter()
        .filter(|l| !l.starts_with('['))
        .collect()
}

/// Everything the server keeps about chats, as one string (to assert no plaintext).
fn stored(s: &System) -> String {
    [
        "SELECT coalesce(json_agg(c),'[]'::json) FROM conversations c",
        "SELECT coalesce(json_agg(m.packet),'[]'::json) FROM chat_messages m",
        "SELECT coalesce(json_agg(g.packet),'[]'::json) FROM archive_grants g",
        "SELECT coalesce(json_agg(e.manifest),'[]'::json) FROM chat_epochs e",
    ]
    .iter()
    .map(|q| s.json(q).to_string())
    .collect::<Vec<_>>()
    .join("\n")
}

fn lifecycle(adapter: &str) {
    let s = system();
    let mut alice = s.user_adapter("alice", false, adapter);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", adapter, &mut alice);
    let mut carol = member(&s, "carol", adapter, &mut alice);
    let mut dave = member(&s, "david", adapter, &mut alice);

    // Create: three people, a checked name. Bob and Carol never met each other.
    fail(
        alice.create_group("kill yourself club", &[id(&bob.account)], None),
        "group_name_not_allowed",
    );
    let chat = alice
        .create_group(
            "  Supper   club ",
            &[id(&bob.account), id(&carol.account)],
            None,
        )
        .unwrap();
    for c in [&mut bob, &mut carol] {
        assert_eq!(c.sync_chat(&chat).unwrap()["live_state"], "ready");
        let info = c.group_info(&chat).unwrap();
        assert_eq!(info["kind"], "group");
        assert_eq!(info["name"], "Supper club");
        assert_eq!(info["admin"], false);
        assert_eq!(info["members"].as_array().unwrap().len(), 3);
    }
    assert_eq!(alice.group_info(&chat).unwrap()["admin"], true);
    alice.send_chat(&chat, "first course at eight").unwrap();
    bob.send_chat(&chat, "bringing bread").unwrap();
    carol.send_chat(&chat, "and wine").unwrap();
    let expected = ["first course at eight", "bringing bread", "and wine"];
    for c in [&mut alice, &mut bob, &mut carol] {
        assert_eq!(texts(c, &chat), expected);
    }
    assert_eq!(lines(&mut bob, &chat)[0], "[created]");

    // Admin rules: members cannot add, remove, rename or demote the creator.
    fail(bob.group_add(&chat, &[id(&dave.account)]), "admin_required");
    fail(
        bob.group_remove(&chat, &id(&carol.account)),
        "admin_required",
    );
    fail(bob.group_rename(&chat, "Bob's club"), "admin_required");
    fail(
        bob.group_set_role(&chat, &id(&alice.account), false),
        "admin_required",
    );

    // Add Dave: a fresh epoch; he reads only what is sent from now on.
    alice.group_add(&chat, &[id(&dave.account)]).unwrap();
    assert_eq!(dave.sync_chat(&chat).unwrap()["live_state"], "ready");
    assert!(texts(&mut dave, &chat).is_empty());
    alice.send_chat(&chat, "welcome Dave").unwrap();
    assert_eq!(texts(&mut dave, &chat), ["welcome Dave"]);
    assert!(lines(&mut bob, &chat).contains(&"[added]".to_string()));

    // Remove Carol: her devices leave the MLS group and she gets no key for the new epoch.
    let carol_state = carol.state["groups"][&chat].clone();
    alice.group_remove(&chat, &id(&carol.account)).unwrap();
    alice.send_chat(&chat, "after Carol left").unwrap();
    fail(carol.history(&chat), "404");
    fail(carol.sync_chat(&chat), "404");
    let newest: Value = s.json(&format!(
        "SELECT packet FROM chat_messages WHERE conversation_id='{chat}' AND kind='application' ORDER BY sequence DESC LIMIT 1"
    ));
    assert!(carol
        .mls(
            "receive",
            Some(&carol_state),
            json!({"message":newest["message"]["mls_message"]})
        )
        .is_err());
    let epoch: String = newest["message"]["epoch_id"].as_str().unwrap().into();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM archive_grants WHERE epoch_id='{epoch}' AND recipient_id='{}'",
            id(&carol.account)
        )),
        0
    );
    for c in [&mut bob, &mut dave] {
        assert_eq!(texts(c, &chat).last().unwrap(), "after Carol left");
    }

    // Roles: Alice promotes Bob; Bob renames; the creator cannot be demoted.
    alice
        .group_set_role(&chat, &id(&bob.account), true)
        .unwrap();
    bob.group_rename(&chat, "Supper club 🍝").unwrap();
    assert_eq!(dave.group_info(&chat).unwrap()["name"], "Supper club 🍝");
    fail(
        bob.group_set_role(&chat, &id(&alice.account), false),
        "creator_stays_admin",
    );
    // A member may not swap in a record of their own.
    let info = dave.get(&format!("/chats/{chat}")).unwrap();
    fail(
        put(
            &mut dave,
            &format!("/chats/{chat}/info"),
            json!({"expected_version":info["info_version"],"info":info["info"]}),
        ),
        "admin_required",
    );
    // Demoting Bob re-signs the record as Alice, so it stays valid for everyone.
    alice
        .group_set_role(&chat, &id(&bob.account), false)
        .unwrap();
    assert_eq!(dave.group_info(&chat).unwrap()["name"], "Supper club 🍝");
    assert!(lines(&mut dave, &chat).contains(&"[renamed]".to_string()));

    // Multi-device: Bob signs in on a new device; his first device adds it.
    let mut bob2 = s.client();
    bob2.adapter = adapter.into();
    sign_in(&mut bob2, bob.email.as_str().unwrap(), PASSWORD).unwrap();
    bob2.publish_device().unwrap();
    assert_eq!(
        bob2.sync_chat(&chat).unwrap()["live_state"],
        "device_enrollment_pending"
    );
    assert_eq!(bob.maintain_group(&chat).unwrap()["changed"], true);
    assert_eq!(bob2.sync_chat(&chat).unwrap()["live_state"], "ready");
    bob2.send_chat(&chat, "from Bob's tablet").unwrap();
    assert_eq!(
        texts(&mut alice, &chat).last().unwrap(),
        "from Bob's tablet"
    );
    // Older messages reach the new device through Bob's archive keys (offline catch-up).
    assert!(texts(&mut bob2, &chat).contains(&"bringing bread".to_string()));

    // Leave: Dave leaves; the next sender removes his devices before encrypting.
    let dave_state = dave.state["groups"][&chat].clone();
    dave.group_leave(&chat).unwrap();
    fail(dave.history(&chat), "404");
    assert_eq!(
        alice.get(&format!("/chats/{chat}")).unwrap()["pending_removals"],
        json!([id(&dave.account)])
    );
    bob.send_chat(&chat, "Dave is gone").unwrap();
    assert_eq!(
        alice.get(&format!("/chats/{chat}")).unwrap()["pending_removals"],
        json!([])
    );
    let newest: Value = s.json(&format!(
        "SELECT packet FROM chat_messages WHERE conversation_id='{chat}' AND kind='application' ORDER BY sequence DESC LIMIT 1"
    ));
    assert!(dave
        .mls(
            "receive",
            Some(&dave_state),
            json!({"message":newest["message"]["mls_message"]})
        )
        .is_err());
    assert!(lines(&mut alice, &chat).contains(&"[left]".to_string()));
    assert_eq!(texts(&mut alice, &chat).last().unwrap(), "Dave is gone");

    // The server never stored the name or any message text.
    let all = stored(&s);
    for secret in [
        "Supper",
        "first course",
        "bringing bread",
        "welcome Dave",
        "Dave is gone",
    ] {
        assert!(!all.contains(secret), "{secret} reached the server");
    }
    // The list shows the group and what the server knows: kind, sizes, times.
    let list = alice.get("/chats").unwrap();
    let row = list["chats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["id"] == chat.as_str())
        .unwrap()
        .clone();
    assert_eq!(row["kind"], "group");
}
#[test]
fn group_lifecycle_openmls() {
    lifecycle("openmls")
}
#[test]
fn group_lifecycle_mls_rs() {
    lifecycle("mls-rs")
}

#[test]
fn creator_leaving_hands_over_admin() {
    let s = system();
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", "openmls", &mut alice);
    let mut carol = member(&s, "carol", "openmls", &mut alice);
    let chat = alice
        .create_group("Climbing", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    carol.sync_chat(&chat).unwrap();
    alice.group_leave(&chat).unwrap();
    // The member who joined first becomes an admin and can manage the group.
    let info = bob.group_info(&chat).unwrap();
    assert_eq!(info["members"].as_array().unwrap().len(), 2);
    let admins = info["admins"].as_array().unwrap();
    assert_eq!(admins.len(), 1);
    let (mut admin, mut other) = if admins[0] == bob.account["id"] {
        (bob, carol)
    } else {
        (carol, bob)
    };
    admin.send_chat(&chat, "still here").unwrap();
    assert_eq!(texts(&mut other, &chat), ["still here"]);
    // Alice signed the name; the new admin re-signs it, so it stays readable.
    admin.maintain_group(&chat).unwrap();
    assert_eq!(other.group_info(&chat).unwrap()["name"], "Climbing");
    admin.group_rename(&chat, "Climbing Tuesdays").unwrap();
    assert_eq!(
        other.group_info(&chat).unwrap()["name"],
        "Climbing Tuesdays"
    );
}

#[test]
fn group_photo_is_checked_and_only_members_decrypt_it() {
    let s = system();
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", "openmls", &mut alice);
    let mut outsider = s.user("outsider", false);
    // `fg` covers the middle half of each side; `bg` the rest.
    let picture = |fg: [u8; 3], bg: [u8; 3]| {
        let make = |w: u32, h: u32| {
            let img = image::RgbImage::from_fn(w, h, |x, y| {
                image::Rgb(
                    if x > w / 4 && x < 3 * w / 4 && y > h / 4 && y < 3 * h / 4 {
                        fg
                    } else {
                        bg
                    },
                )
            });
            let mut out = std::io::Cursor::new(Vec::new());
            image::DynamicImage::ImageRgb8(img)
                .write_to(&mut out, image::ImageFormat::Jpeg)
                .unwrap();
            out.into_inner()
        };
        (make(480, 360), make(1280, 960))
    };
    let (thumb, large) = picture([235, 215, 180], [90, 150, 210]);
    let chat = alice
        .create_group("Garden", &[id(&bob.account)], Some((&thumb, &large)))
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    assert_eq!(bob.group_info(&chat).unwrap()["photo"], true);
    assert_eq!(bob.group_photo(&chat, "thumb").unwrap(), thumb);
    // The stored objects are ciphertext; outsiders cannot fetch them.
    let objects: Value = s.json(&format!(
        "SELECT to_json(photo_objects) FROM conversations WHERE id='{chat}'"
    ));
    assert_eq!(objects.as_array().unwrap().len(), 2);
    fail(
        outsider.get(&format!("/media/{}", objects[0].as_str().unwrap())),
        "404",
    );
    // The photo is checked on the admin's device (owner decision of 12 Dec 2026): the server
    // got only its digests, and its old plaintext check refuses group photos before decoding.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM image_checks WHERE account_id='{}' AND kind='group' AND result=jsonb_build_object('local_check','unverified')",
            id(&alice.account)
        )),
        1
    );
    fail(
        alice.post_json(
            "/images/check",
            json!({"kind":"group","variants":[socialhub_client_core::encoded(&thumb),socialhub_client_core::encoded(&large)]}),
        ),
        "image_check_paused",
    );
    fail(bob.group_set_photo(&chat, None), "admin_required");
    alice.group_set_photo(&chat, None).unwrap();
    assert_eq!(bob.group_info(&chat).unwrap()["photo"], false);
}

#[test]
fn guests_join_and_send_text_only() {
    let s = system();
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", "openmls", &mut alice);
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("web").unwrap();
    connect(&mut alice, &mut guest);
    guest.publish_device().unwrap();
    // Guests cannot create groups.
    fail(
        guest.create_group("Guests", &[id(&alice.account)], None),
        "account_required",
    );
    fail(
        guest.post_json(
            "/chats",
            json!({"id":socialhub_client_core::uid(),"adapter":"openmls","members":[id(&alice.account)],"kind":"group"}),
        ),
        "account_required",
    );
    // Added by Alice (whom the guest met), the guest chats with Bob, whom they never met.
    let chat = alice
        .create_group("Neighbours", &[id(&bob.account), id(&guest.account)], None)
        .unwrap();
    assert_eq!(guest.sync_chat(&chat).unwrap()["live_state"], "ready");
    assert_eq!(guest.group_info(&chat).unwrap()["name"], "Neighbours");
    guest.send_chat(&chat, "hello from a guest").unwrap();
    assert_eq!(texts(&mut bob, &chat), ["hello from a guest"]);
    fail(
        guest.send_chat_file(&chat, "a file", b"bytes", "f.txt"),
        "account_required",
    );
    fail(guest.group_rename(&chat, "Guest name"), "admin_required");
}

#[test]
fn group_limits_per_account() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.account.groups = socialhub_server::limits::Window::new(None, None, Some(2));
        s.limits.group_members = 3;
    });
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", "openmls", &mut alice);
    let mut carol = member(&s, "carol", "openmls", &mut alice);
    let mut dave = member(&s, "david", "openmls", &mut alice);
    let three = [id(&bob.account), id(&carol.account), id(&dave.account)];
    fail(alice.create_group("Too many", &three, None), "group_full");
    let chat = alice.create_group("One", &three[..2], None).unwrap();
    fail(alice.group_add(&chat, &three[2..]), "group_full");
    // Joining used Bob's key package; his device publishes a fresh one when it syncs.
    bob.sync_chat(&chat).unwrap();
    let two = alice.create_group("Two", &three[..1], None).unwrap();
    bob.sync_chat(&two).unwrap();
    fail(
        alice.create_group("Three", &three[..1], None),
        "group_rate_limited",
    );
    let _ = (&mut bob, &mut carol, &mut dave);
}

/// Guest and Plus: a group's size follows the plan of whoever started it.
#[test]
fn a_groups_size_follows_the_plan_of_whoever_started_it() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.promo.slots = 0;
        s.limits.group_members_by_plan =
            Some(socialhub_server::limits::GroupMembersByPlan { guest: 2, paid: 4 });
    });
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", "openmls", &mut alice);
    let carol = member(&s, "carol", "openmls", &mut alice);
    let mut dave = member(&s, "david", "openmls", &mut alice);
    let others = [id(&bob.account), id(&carol.account), id(&dave.account)];
    let alice_id = id(&alice.account);
    let plan = |plan: &str| {
        s.sql(&format!(
            "UPDATE accounts SET plan='{plan}' WHERE id='{alice_id}'"
        ))
    };
    plan("free");
    fail(
        alice.create_group("Too many", &others[..2], None),
        "group_full",
    );
    assert_eq!(alice.my_limits().unwrap()["group_members"], 2);
    plan("plus");
    assert_eq!(alice.my_limits().unwrap()["group_members"], 4);
    let chat = alice.create_group("Three", &others[..2], None).unwrap();
    assert_eq!(alice.group_info(&chat).unwrap()["capacity"], 4);
    bob.sync_chat(&chat).unwrap();
    // Plus ends: nobody is removed and everybody can write; the group only can't grow.
    plan("free");
    fail(alice.group_add(&chat, &others[2..]), "group_full");
    bob.send_chat(&chat, "still here").unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM conversation_members WHERE conversation_id='{chat}' AND active"
        )),
        3
    );
    plan("plus");
    alice.sync_chat(&chat).unwrap();
    // The refused try used up his key package; his device offers a new one when it syncs.
    dave.publish_device().unwrap();
    alice.group_add(&chat, &others[2..]).unwrap();

    // A guest starts a small group with somebody they met, and no larger one.
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("web").unwrap();
    connect(&mut alice, &mut guest);
    guest.publish_device().unwrap();
    alice.publish_device().unwrap();
    let chat = guest
        .create_group("Neighbours", std::slice::from_ref(&alice_id), None)
        .unwrap();
    assert_eq!(guest.group_info(&chat).unwrap()["capacity"], 2);
    alice.sync_chat(&chat).unwrap();
    alice.send_chat(&chat, "hello").unwrap();
}

#[test]
fn stickers_travel_by_id_in_direct_and_group_chats() {
    let s = system();
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", "openmls", &mut alice);
    let direct = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&direct).unwrap();
    alice.send_chat_sticker(&direct, "hello/hi", "Hi!").unwrap();
    let last = bob
        .history(&direct)
        .unwrap()
        .as_array()
        .unwrap()
        .last()
        .unwrap()["body"]
        .clone();
    assert_eq!(last["sticker"], json!({"id":"hello/hi","alt":"Hi!"}));
    assert_eq!(last["text"], "Sticker: Hi!");
    // Only ids from the packs' shape; nothing that could be a URL.
    fail(
        alice.send_chat_sticker(&direct, "https://example.org/x.svg", "x"),
        "invalid_sticker",
    );
    fail(
        alice.send_chat_sticker(&direct, "hello/hi", ""),
        "invalid_sticker",
    );
    let group = alice
        .create_group("Stickers", &[id(&bob.account)], None)
        .unwrap();
    bob.sync_chat(&group).unwrap();
    bob.send_chat_sticker(&group, "hello/thanks", "Thank you!")
        .unwrap();
    let last = alice
        .history(&group)
        .unwrap()
        .as_array()
        .unwrap()
        .last()
        .unwrap()["body"]
        .clone();
    assert_eq!(last["sticker"]["id"], "hello/thanks");
    let stored = s
        .json("SELECT coalesce(json_agg(packet),'[]'::json) FROM chat_messages")
        .to_string();
    assert!(!stored.contains("hello/thanks") && !stored.contains("Thank you!"));
}

/// The chat list in one request (docs/specs/chat-list.md): every chat's details come inline and
/// match `group_info`, and a removed member's list no longer has the group.
#[test]
fn chat_overview_lists_every_chat_with_its_details() {
    let s = system();
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", "openmls", &mut alice);
    let carol = member(&s, "carol", "openmls", &mut alice);
    let direct = alice.create_chat(&[id(&bob.account)]).unwrap();
    // The direct chat took Bob's key package: a fresh one for the group.
    bob.publish_device().unwrap();
    let group = alice
        .create_group("Supper club", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    // The first read opens the sealed group record (its archive key); after that one request
    // lists everything, with no `/chats/{id}` per chat.
    alice.chat_overview().unwrap();
    let mut requests = alice.transport.requests;
    let list = alice.chat_overview().unwrap();
    assert_eq!(alice.transport.requests - requests, 1);
    let rows = list["chats"].as_array().unwrap();
    assert_eq!(rows.len(), 2);
    for row in rows {
        let chat = row["id"].as_str().unwrap();
        let mut one = alice.group_info(chat).unwrap();
        one["invite_link"] = Value::Null;
        let mut many = row["info"].clone();
        many["invite_link"] = Value::Null;
        assert_eq!(one, many);
        assert!(row["post_quantum"].is_boolean());
    }
    let named = rows.iter().find(|r| r["id"] == group.as_str()).unwrap();
    assert_eq!(named["info"]["name"], "Supper club");
    assert_eq!(named["info"]["admin"], true);
    assert_eq!(named["info"]["members"].as_array().unwrap().len(), 3);
    let plain = rows.iter().find(|r| r["id"] == direct.as_str()).unwrap();
    assert_eq!(plain["info"]["kind"], "direct");
    // Another member's device opens the sealed record once, then reads it from its journal.
    bob.sync_chat(&group).unwrap();
    let first = bob.chat_overview().unwrap();
    let row = first["chats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == group.as_str())
        .unwrap()
        .clone();
    assert_eq!(row["info"]["name"], "Supper club");
    assert_eq!(row["info"]["admin"], false);
    requests = bob.transport.requests;
    bob.chat_overview().unwrap();
    assert_eq!(bob.transport.requests - requests, 1);
    // The server's plain list is unchanged for older clients (no members inline).
    let plain_list = alice.get("/chats").unwrap();
    assert!(plain_list["chats"][0]["members"].is_null());
}

/// docs/specs/chat-list.md "Order": the list comes newest activity first, with the server's
/// time of the last message each account can see (sent or received), so every device sorts the
/// same way; a chat without messages counts from when the account joined it.
#[test]
fn the_chat_list_is_ordered_by_the_last_message_sent_or_received() {
    let s = system();
    let mut alice = s.user("alorder", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "boborder", "openmls", &mut alice);
    let mut carol = member(&s, "carorder", "openmls", &mut alice);
    let with_bob = alice.create_chat(&[id(&bob.account)]).unwrap();
    let with_carol = alice.create_chat(&[id(&carol.account)]).unwrap();
    // Each chat took a key package: fresh ones for the group.
    bob.publish_device().unwrap();
    carol.publish_device().unwrap();
    let quiet = alice
        .create_group("Quiet", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    alice.send_chat(&with_bob, "first").unwrap();
    alice.send_chat(&with_carol, "second").unwrap();
    // Bob's chat: Bob answered last (received counts like sent); Carol's: an hour earlier; the
    // quiet group: created a day ago (its "created" event is its last activity).
    s.sql(&format!("UPDATE chat_send_log SET created_at=now()-interval '2 hours' WHERE conversation_id='{with_bob}'"));
    s.sql(&format!("UPDATE chat_send_log SET created_at=now()-interval '3 hours' WHERE conversation_id='{with_carol}'"));
    s.sql(&format!("UPDATE conversation_members SET joined_at=now()-interval '1 day' WHERE conversation_id='{quiet}'"));
    s.sql(&format!("UPDATE chat_send_log SET created_at=now()-interval '1 day' WHERE conversation_id='{quiet}'"));
    bob.sync_chat(&with_bob).unwrap();
    bob.send_chat(&with_bob, "reply").unwrap();
    let list = alice.get("/chats").unwrap();
    let ids: Vec<&str> = list["chats"]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| c["id"].as_str().unwrap())
        .collect();
    assert_eq!(
        ids,
        [with_bob.as_str(), with_carol.as_str(), quiet.as_str()]
    );
    let at = |chat: &str| {
        let row = list["chats"]
            .as_array()
            .unwrap()
            .iter()
            .find(|c| c["id"] == chat)
            .unwrap();
        chrono::DateTime::parse_from_rfc3339(row["last_activity_at"].as_str().unwrap()).unwrap()
    };
    assert!(at(&with_bob) > at(&with_carol) && at(&with_carol) > at(&quiet));
}

/// docs/specs/chat-sending.md: the app's local bubble id is the message's id; a retry after a lost
/// response finishes the same message (no duplicate); a new message after a stuck one goes out
/// after it, in order.
#[test]
fn a_sent_message_keeps_the_apps_id_and_a_retry_never_duplicates_it() {
    let s = system();
    let mut alice = s.user("alisend", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobsend", "openmls", &mut alice);
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();

    let first = uuid::Uuid::new_v4().to_string();
    alice.set_next_message_id(Some(&first)).unwrap();
    let sent = alice.send_chat(&chat, "one").unwrap();
    assert_eq!(sent["id"], first.as_str());
    assert!(alice.set_next_message_id(Some("not-a-uuid")).is_err());
    assert!(alice
        .set_next_message_id(Some(&first.to_uppercase()))
        .is_err());

    // The server stores the message but the answer is lost: "Not sent" on screen, then Retry.
    let second = uuid::Uuid::new_v4().to_string();
    alice.transport.lose_response = Some(("POST".into(), format!("/chats/{chat}/messages")));
    alice.set_next_message_id(Some(&second)).unwrap();
    assert!(alice.send_chat(&chat, "two").is_err());
    alice.set_next_message_id(Some(&second)).unwrap();
    let retried = alice.send_chat(&chat, "two").unwrap();
    assert_eq!(retried["id"], second.as_str());

    // Lost again, and the next message is a new one: the waiting one goes first.
    let third = uuid::Uuid::new_v4().to_string();
    let fourth = uuid::Uuid::new_v4().to_string();
    alice.transport.lose_response = Some(("POST".into(), format!("/chats/{chat}/messages")));
    alice.set_next_message_id(Some(&third)).unwrap();
    assert!(alice.send_chat(&chat, "three").is_err());
    alice.set_next_message_id(Some(&fourth)).unwrap();
    assert_eq!(
        alice.send_chat(&chat, "four").unwrap()["id"],
        fourth.as_str()
    );

    // Lost, then a background retry (group maintenance on a poll) delivers it before the person
    // taps Retry: Retry answers with the message that is there, never a second ciphertext.
    let fifth = uuid::Uuid::new_v4().to_string();
    alice.transport.lose_response = Some(("POST".into(), format!("/chats/{chat}/messages")));
    alice.set_next_message_id(Some(&fifth)).unwrap();
    assert!(alice.send_chat(&chat, "five").is_err());
    alice.maintain_group(&chat).unwrap();
    alice.set_next_message_id(Some(&fifth)).unwrap();
    assert_eq!(
        alice.send_chat(&chat, "five").unwrap()["id"],
        fifth.as_str()
    );

    let history = bob.history(&chat).unwrap();
    let ids: Vec<&str> = history
        .as_array()
        .unwrap()
        .iter()
        .map(|m| m["id"].as_str().unwrap())
        .collect();
    assert_eq!(
        ids,
        [
            first.as_str(),
            second.as_str(),
            third.as_str(),
            fourth.as_str(),
            fifth.as_str()
        ]
    );
    assert_eq!(
        texts(&mut bob, &chat),
        ["one", "two", "three", "four", "five"]
    );
}

fn seen(c: &mut Sdk, chat: &str, other: &Sdk) -> (Value, Value) {
    c.sync_chat(chat).unwrap();
    let view = c.chat_receipts(chat).unwrap();
    let entry = view["others"]
        .as_array()
        .unwrap()
        .iter()
        .find(|o| o["id"] == id(&other.account).as_str())
        .cloned()
        .unwrap();
    (entry["delivered"].clone(), entry["read"].clone())
}

/// Delivered always; Read only while both people in a one-to-one chat have read receipts on
/// (owner rules, 6 Dec 2026; docs/specs/chat-receipts.md). Off by default. Receipts are sealed,
/// never a chat message, and never end the reader's "waiting for your reply".
#[test]
fn receipts_are_sealed_delivered_always_and_read_only_when_both_have_them_on() {
    let s = system();
    let mut alice = s.user("alircpt", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobrcpt", "openmls", &mut alice);
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    alice.send_chat(&chat, "hi").unwrap();
    let sent = alice.sync_chat(&chat).unwrap()["sequence"]
        .as_u64()
        .unwrap();

    // Bob's device fetched it: Delivered. Read receipts are off by default.
    bob.sync_chat(&chat).unwrap();
    bob.chat_mark_read(&chat, sent).unwrap();
    let (delivered, read) = seen(&mut alice, &chat, &bob);
    assert!(delivered.as_u64().unwrap() >= sent);
    assert!(read.is_null());
    let view = alice.chat_receipts(&chat).unwrap();
    assert_eq!(view["read_receipts"], false);
    assert_eq!(view["setting"]["mine"], false);

    // The server holds only sealed records: no positions, no choices.
    let raw = alice.get(&format!("/chats/{chat}/messages")).unwrap()["receipts"].to_string();
    assert!(raw.contains("envelope"));
    for word in ["delivered", "read_receipts", "\"read\""] {
        assert!(!raw.contains(word), "{word} readable on the server");
    }
    // A receipt is not a reply: Bob still owes Alice one.
    let list = bob.get("/chats").unwrap();
    let row = list["chats"]
        .as_array()
        .or(list.as_array())
        .unwrap()
        .iter()
        .find(|c| c["id"] == chat.as_str())
        .cloned()
        .unwrap();
    assert!(
        !row["waiting_since"].is_null(),
        "a receipt ended the wait: {row}"
    );

    // Only Alice turns them on for this chat: still no Read (reciprocal).
    alice
        .set_read_receipts("chat", Some(&chat), Some(true))
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    bob.chat_mark_read(&chat, sent).unwrap();
    assert!(seen(&mut alice, &chat, &bob).1.is_null());
    assert_eq!(bob.chat_receipts(&chat).unwrap()["setting"]["peer"], true);

    // Bob turns his default on: now both are on, and Alice sees Read.
    bob.set_read_receipts("default", None, Some(true)).unwrap();
    bob.chat_mark_read(&chat, sent).unwrap();
    assert!(seen(&mut alice, &chat, &bob).1.as_u64().unwrap() >= sent);
    assert_eq!(alice.chat_receipts(&chat).unwrap()["read_receipts"], true);

    // Bob turns them off for this chat only: Read is gone for both.
    alice.send_chat(&chat, "still there?").unwrap();
    bob.sync_chat(&chat).unwrap();
    bob.set_read_receipts("chat", Some(&chat), Some(false))
        .unwrap();
    assert!(seen(&mut alice, &chat, &bob).1.is_null());
    let view = alice.chat_receipts(&chat).unwrap();
    assert_eq!(view["read_receipts"], false);
    assert_eq!(view["setting"]["peer"], false);
    assert_eq!(
        bob.chat_receipts(&chat).unwrap()["setting"]["chosen"],
        false
    );
}

/// Groups: one setting for everyone, changed by admins in the signed group record.
#[test]
fn group_read_receipts_are_on_or_off_for_everyone() {
    let s = system();
    let mut alice = s.user("alirgrp", false);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobrgrp", "openmls", &mut alice);
    let mut carol = member(&s, "carrgrp", "openmls", &mut alice);
    let chat = alice
        .create_group("Receipts", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    carol.sync_chat(&chat).unwrap();
    alice.send_chat(&chat, "hello all").unwrap();
    let sent = alice.sync_chat(&chat).unwrap()["sequence"]
        .as_u64()
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    bob.chat_mark_read(&chat, sent).unwrap();
    let (delivered, read) = seen(&mut alice, &chat, &bob);
    assert!(delivered.as_u64().unwrap() >= sent);
    assert!(read.is_null(), "off by default");

    // A member can't change it; an admin turns it on for everyone.
    assert!(bob
        .set_read_receipts("group", Some(&chat), Some(true))
        .is_err());
    alice
        .set_read_receipts("group", Some(&chat), Some(true))
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    let view = bob.chat_receipts(&chat).unwrap();
    assert_eq!(view["setting"]["scope"], "group");
    assert_eq!(view["setting"]["on"], true);
    assert_eq!(view["setting"]["can_change"], false);
    bob.chat_mark_read(&chat, sent).unwrap();
    assert!(seen(&mut alice, &chat, &bob).1.as_u64().unwrap() >= sent);
    assert!(
        seen(&mut alice, &chat, &carol).1.is_null(),
        "Carol hasn't read it"
    );

    // A rename keeps the setting; off again for everyone.
    alice.group_rename(&chat, "Receipts 2").unwrap();
    bob.sync_chat(&chat).unwrap();
    assert_eq!(bob.chat_receipts(&chat).unwrap()["setting"]["on"], true);
    alice
        .set_read_receipts("group", Some(&chat), Some(false))
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    assert_eq!(bob.chat_receipts(&chat).unwrap()["read_receipts"], false);
    bob.chat_mark_read(&chat, sent).unwrap();
    assert!(seen(&mut alice, &chat, &bob).1.is_null());
}

#[test]
fn community_channels_keep_the_community_id_and_private_membership() {
    let s = system();
    let mut alice = s.user_adapter("alice", true, "openmls");
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", "openmls", &mut alice);
    let community = alice.community_create("Workshop", None).unwrap();
    fail(
        bob.create_community_channel(&community, "Impostor channel", &[]),
        "404",
    );
    let channel = alice
        .create_community_channel(&community, "Woodworking", &[])
        .unwrap();
    assert_eq!(
        alice.group_info(&channel).unwrap()["community_id"],
        community
    );
    fail(bob.get(&format!("/chats/{channel}")), "404");
    bob.community_join(&community, &[]).unwrap();

    // Admitted to the community: the add is pending, and any member's device commits it.
    alice.maintain_group(&channel).unwrap();
    bob.sync_chat(&channel).unwrap();
    let chat = bob.group_info(&channel).unwrap();
    assert_eq!(chat["community_id"], community);
    assert_eq!(chat["name"], "Woodworking");
    assert_eq!(chat["community_title"], "Workshop");
    let list = bob.get("/chats?details=true").unwrap();
    assert!(list["chats"]
        .as_array()
        .unwrap()
        .iter()
        .any(|chat| chat["id"] == channel && chat["community_id"] == community));

    let settings = format!("/chats/{channel}/community-moderation");
    assert_eq!(
        bob.get(&settings).unwrap(),
        json!({
            "enabled": true, "moderators_only": false, "messages_per_minute": 20,
        })
    );
    let next = json!({"enabled": true, "moderators_only": true, "messages_per_minute": 1});
    fail(
        bob.call("PUT", &settings, Some(next.clone()), Default::default()),
        "admin_required",
    );
    let sewing = alice
        .create_community_channel(&community, "Sewing", &[id(&bob.account)])
        .unwrap();
    assert_eq!(
        alice
            .call("PUT", &settings, Some(next.clone()), Default::default())
            .unwrap(),
        next
    );
    assert_eq!(
        bob.get(&format!("/chats/{sewing}/community-moderation"))
            .unwrap(),
        next
    );
    bob.send_chat(&channel, "Is the table free?").unwrap();
    fail(
        bob.send_chat(&sewing, "Is the sewing machine free?"),
        "community_message_limit",
    );
}

/// Two people who just met: the new chat holds one of Alice's two devices, and both Alice's first
/// device and Bob's add the other one at the same moment (every new chat does this when it opens).
/// Bob's commit lands while Alice's device is still claiming the package. Until 27 Dec 2026 Alice
/// then committed on top of Bob's epoch with her older state: the server took it, and nobody in
/// the chat could read the other again (`mls_rejected`, for good).
fn two_devices_add_the_same_one(adapter: &str) {
    let s = system();
    let mut alice = s.user_adapter("alice", false, adapter);
    alice.publish_device().unwrap();
    let mut bob = member(&s, "bobby", adapter, &mut alice);
    let chat = bob.create_chat(&[id(&alice.account)]).unwrap();
    alice.sync_chat(&chat).unwrap();

    let mut alice2 = s.client();
    alice2.adapter = adapter.into();
    sign_in(&mut alice2, alice.email.as_str().unwrap(), PASSWORD).unwrap();
    // Two free packages, so both can claim one.
    alice2.enrol_pending(&[chat.clone(), chat.clone()]).unwrap();

    let bob = std::rc::Rc::new(std::cell::RefCell::new(bob));
    let (other, at) = (bob.clone(), chat.clone());
    alice.transport.after_path = Some((
        "/key-packages/".into(),
        Box::new(move |_| {
            let mut bob = other.borrow_mut();
            assert_eq!(bob.maintain_group(&at)?["changed"], true);
            Ok(())
        }),
    ));
    // Refused, never a second commit on the same epoch.
    let _ = alice.maintain_group(&chat);
    assert!(alice.transport.after_path.is_none(), "the race did not run");
    let mut bob = bob.borrow_mut();

    bob.send_chat(&chat, "hello").unwrap();
    assert_eq!(texts(&mut alice, &chat), ["hello"]);
    alice.send_chat(&chat, "welcome").unwrap();
    assert_eq!(texts(&mut bob, &chat), ["hello", "welcome"]);
    // The second device is in, and everyone still agrees on the next commit.
    assert_eq!(alice2.sync_chat(&chat).unwrap()["live_state"], "ready");
    alice2.send_chat(&chat, "from my laptop").unwrap();
    for c in [&mut alice, &mut *bob] {
        assert!(texts(c, &chat).contains(&"from my laptop".to_string()));
        c.maintain_group(&chat).unwrap();
    }
}

#[test]
fn two_devices_adding_the_same_one_never_split_the_chat() {
    two_devices_add_the_same_one("openmls-pq");
    two_devices_add_the_same_one("mls-rs");
}

/// How long a group of fifty takes (Guest and Plus); prints the times.
/// `cargo test -p socialhub-server --test group_chats fifty -- --ignored --nocapture`
#[test]
#[ignore = "a measurement, not a check"]
fn a_group_of_fifty() {
    use std::time::Instant;
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.promo.slots = 0;
        let many = socialhub_server::limits::Window::new(None, None, None);
        s.limits.account.qr_codes = many;
        s.limits.account.connection_requests = many;
        s.limits.group_members_by_plan =
            Some(socialhub_server::limits::GroupMembersByPlan { guest: 5, paid: 50 });
    });
    let mut alice = s.user("alice", false);
    alice.publish_device().unwrap();
    s.sql("UPDATE accounts SET plan='plus'");
    let mut people: Vec<_> = (0..49)
        .map(|n| member(&s, &format!("person{n:02}"), "openmls", &mut alice))
        .collect();
    let ids: Vec<String> = people.iter().map(|p| id(&p.account)).collect();
    for size in [5, 20, 48] {
        let start = Instant::now();
        let chat = alice.create_group("Big", &ids[..size], None).unwrap();
        println!("SIZE {} start {:?}", size + 1, start.elapsed());
        let start = Instant::now();
        people[0].sync_chat(&chat).unwrap();
        println!("SIZE {} join {:?}", size + 1, start.elapsed());
        let start = Instant::now();
        alice.send_chat(&chat, "hello").unwrap();
        println!("SIZE {} send {:?}", size + 1, start.elapsed());
        let start = Instant::now();
        people[0].sync_chat(&chat).unwrap();
        println!("SIZE {} receive {:?}", size + 1, start.elapsed());
        for person in &mut people[1..] {
            person.publish_device().unwrap();
        }
        people[0].publish_device().unwrap();
        if size == 48 {
            let start = Instant::now();
            alice.group_add(&chat, &ids[48..]).unwrap();
            println!("SIZE 50 add one {:?}", start.elapsed());
            let start = Instant::now();
            people[0].send_chat(&chat, "hi").unwrap();
            println!("SIZE 50 somebody else writes {:?}", start.elapsed());
        }
    }
}
