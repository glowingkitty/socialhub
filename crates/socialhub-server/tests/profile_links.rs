//! Profile links (docs/specs/profile-links.md): one stable secret code per account; anyone
//! holding it, guests included, opens the public profile and starts a normal 1:1 chat.
mod common;
use common::*;
use serde_json::{json, Value};

fn system() -> System {
    System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}
fn guest(s: &System, name: &str) -> Sdk {
    let mut g = s.client();
    g.prepare_anonymous(PASSWORD).unwrap();
    g.register_anonymous("web").unwrap();
    g.set_private_name(name).unwrap();
    g.publish_device().unwrap();
    g
}
/// An account whose device has published its key packages (as every signed-in client does).
fn member(s: &System, name: &str) -> Sdk {
    let mut c = s.user(name, false);
    c.publish_device().unwrap();
    c
}
fn inspect(s: &System, token: &str, owner: Option<&str>) -> (u16, Value) {
    let mut body = json!({"token": token});
    if let Some(o) = owner {
        body["owner_id"] = json!(o);
    }
    let r = s.request("POST", "/profile-links/inspect", None, body);
    let status = r.status().as_u16();
    (status, r.json().unwrap_or(Value::Null))
}
fn listed_link(c: &mut Sdk, chat: &str) -> Value {
    c.get("/chats").unwrap()["chats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|x| x["id"] == chat)
        .map(|x| x["link"].clone())
        .unwrap_or(Value::Null)
}

#[test]
fn the_code_is_stable_never_expires_and_a_reset_stops_old_links() {
    let s = system();
    let mut owner = member(&s, "pl_owner");
    let owner_id = id(&owner.account);
    let link = owner.profile_link(false).unwrap();
    let code = field(&link, "code");
    assert_eq!(code.len(), 43);
    assert_eq!(link["id"], owner_id.as_str());
    assert_eq!(field(&link, "fingerprint").len(), 64);
    // The same code on every call (every device derives it from the master key).
    assert_eq!(owner.profile_link(false).unwrap()["code"], code.as_str());
    // The server keeps the hash only, with no expiry.
    let stored = s.json("SELECT row_to_json(l) FROM invite_links l");
    assert!(!stored.to_string().contains(&code));
    assert!(stored["expires_at"].is_null());

    // No session needed to open it; the profile carries the keys a chat needs.
    let (status, opened) = inspect(&s, &code, Some(&owner_id));
    assert_eq!(status, 200);
    assert_eq!(opened["owner_id"], owner_id.as_str());
    assert_eq!(opened["own"], false);
    assert!(opened["profile"]["receiving_public_key"].is_string());
    // Old `/i/<code>` links name no owner and still lead to the profile.
    assert_eq!(inspect(&s, &code, None).0, 200);
    // A code with someone else's id is no link at all.
    let other = member(&s, "pl_other");
    assert_eq!(inspect(&s, &code, Some(&id(&other.account))).0, 404);

    // Hidden from People discovery: the link still works (sharing it is the owner's choice).
    put(
        &mut owner,
        "/settings/discovery",
        json!({"listed": false, "message_requests": true}),
    )
    .unwrap();
    assert_eq!(inspect(&s, &code, Some(&owner_id)).0, 200);

    // Reset: the old code stops at once, the new one works.
    let fresh = owner.profile_link(true).unwrap();
    assert_ne!(fresh["code"], code.as_str());
    let (status, body) = inspect(&s, &code, Some(&owner_id));
    assert_eq!(
        (status, body["detail"].as_str()),
        (404, Some("profile_link_unavailable"))
    );
    assert_eq!(inspect(&s, &field(&fresh, "code"), Some(&owner_id)).0, 200);
    let mut g = guest(&s, "Latecomer");
    fail(
        g.profile_link_chat(&code, Some(&owner_id), None, None),
        "profile_link_unavailable",
    );
}

#[test]
fn a_guest_with_the_code_chats_without_meeting_and_without_an_account() {
    let s = system();
    let mut owner = member(&s, "pl_chat_owner");
    owner
        .set_private_profile(&json!({"name":"Marcoprivate"}))
        .unwrap();
    let owner_id = id(&owner.account);
    let link = owner.profile_link(false).unwrap();
    let (code, fingerprint) = (field(&link, "code"), field(&link, "fingerprint"));

    // Without the code a guest can't start a chat with them.
    let mut stranger = guest(&s, "Stranger");
    stranger.pin(&json!({"id": owner_id})).ok();
    fail(stranger.create_chat(std::slice::from_ref(&owner_id)), "");

    // A wrong fingerprint (the server swapped the identity) is refused before anything is sent.
    let mut wary = guest(&s, "Wary");
    fail(
        wary.profile_link_chat(&code, Some(&owner_id), Some(&"0".repeat(64)), None),
        "verification_failed",
    );

    let mut g = guest(&s, "Linkguest");
    let started = g
        .profile_link_chat(&code, Some(&owner_id), Some(&fingerprint), None)
        .unwrap();
    assert_eq!(started["new"], true);
    let chat = field(&started, "chat_id");
    g.send_chat(&chat, "Hi Marco, it's me from the party")
        .unwrap();
    owner.sync_chat(&chat).unwrap();
    assert_eq!(
        messages(&mut owner, &chat),
        ["Hi Marco, it's me from the party"]
    );
    owner.send_chat(&chat, "Hey!").unwrap();
    g.sync_chat(&chat).unwrap();
    assert!(messages(&mut g, &chat).contains(&"Hey!".to_owned()));

    // A normal chat marked by how it started, on both sides.
    assert_eq!(listed_link(&mut owner, &chat), "received");
    assert_eq!(listed_link(&mut g, &chat), "sent");
    // Not met: no connection, no connection request.
    assert_eq!(s.count("SELECT count(*) FROM connections"), 0);
    assert_eq!(s.count("SELECT count(*) FROM connection_requests"), 0);
    assert_eq!(s.count("SELECT count(*) FROM message_requests"), 0);

    // The guest's name reaches the owner; the owner's private name does not reach the guest.
    owner.sync_peer_cards().unwrap();
    g.sync_peer_cards().unwrap();
    let guest_id = id(&g.account);
    assert_eq!(owner.peer_private_names()[&guest_id], "Linkguest");
    assert!(g.peer_private_names().get(&owner_id).is_none());

    // Opening the link again changes nothing and reuses the chat.
    let again = g
        .profile_link_chat(&code, Some(&owner_id), Some(&fingerprint), Some(&chat))
        .unwrap();
    assert_eq!(
        (again["new"].clone(), field(&again, "chat_id")),
        (json!(false), chat.clone())
    );
    assert_eq!(s.count("SELECT count(*) FROM link_chats"), 1);

    // Nothing private through the link: not in the profile the link opens, not in a card, and the
    // private profile itself stays closed (owner, 6 Dec 2026).
    let (_, opened) = inspect(&s, &code, Some(&owner_id));
    assert!(!opened.to_string().contains("Marcoprivate"));
    fail(
        g.get(&format!("/profile/private/{owner_id}")),
        "private_profile_not_allowed",
    );

    // "We've met in person": the normal met request ("From your chat"); nothing until the guest
    // accepts it, then they are connected and the private name arrives.
    let asked = owner.profile_link_met(&guest_id).unwrap();
    assert_eq!(asked["state"], "pending");
    let again = owner.profile_link_met(&guest_id).unwrap();
    assert_eq!(again["id"], asked["id"]);
    assert_eq!(s.count("SELECT count(*) FROM connections"), 0);
    owner
        .call(
            "DELETE",
            &format!("/connections/requests/{}", field(&asked, "id")),
            None,
            Default::default(),
        )
        .unwrap();
    assert!(g.get("/connections/requests").unwrap()["requests"]
        .as_array()
        .unwrap()
        .iter()
        .all(|request| request["state"] != "pending"));
    owner.profile_link_met(&guest_id).unwrap();
    let requests = g.get("/connections/requests").unwrap();
    let request = requests["requests"]
        .as_array()
        .unwrap()
        .iter()
        .find(|request| request["state"] == "pending")
        .unwrap();
    assert_eq!(request["via"], "chat");
    assert_eq!(owner.person(&guest_id).unwrap()["anonymous"], true);
    let email = "profile-link-upgrade@example.test";
    let (verification, email_code) = email_code(&mut g, email);
    g.prepare_upgrade_password(PASSWORD).unwrap();
    g.upgrade_anonymous(email, "linkguest", &verification, &email_code)
        .unwrap();
    assert_eq!(owner.person(&guest_id).unwrap()["anonymous"], false);
    let request_id = field(&request, "id");
    let after_upgrade = g.get("/connections/requests").unwrap();
    assert!(after_upgrade["requests"]
        .as_array()
        .unwrap()
        .iter()
        .any(|entry| entry["id"] == request_id && entry["state"] == "pending"));
    g.accept_connection(&request_id).unwrap();
    assert_eq!(s.count("SELECT count(*) FROM connections WHERE active"), 2);
    owner.sync_peer_cards().unwrap();
    g.sync_peer_cards().unwrap();
    assert_eq!(g.peer_private_names()[&owner_id], "Marcoprivate");
    // Someone the owner never chatted with through the link: no request this way.
    let unrelated = member(&s, "pl_unrelated");
    fail(
        owner.profile_link_met(&id(&unrelated.account)),
        "not_linked",
    );

    // The owner's own link: refused.
    fail(
        owner.profile_link_chat(&code, Some(&owner_id), None, None),
        "own_profile_link",
    );
}

#[test]
fn an_account_with_the_code_chats_and_its_private_name_stays_private() {
    let s = system();
    let mut owner = member(&s, "pl_acct_owner");
    let owner_id = id(&owner.account);
    let link = owner.profile_link(false).unwrap();
    let mut friend = member(&s, "pl_acct_friend");
    friend
        .set_private_profile(&json!({"name":"Friendprivate"}))
        .unwrap();
    let started = friend
        .profile_link_chat(
            &field(&link, "code"),
            Some(&owner_id),
            Some(&field(&link, "fingerprint")),
            None,
        )
        .unwrap();
    let chat = field(&started, "chat_id");
    friend.send_chat(&chat, "hello").unwrap();
    owner.sync_chat(&chat).unwrap();
    assert_eq!(messages(&mut owner, &chat), ["hello"]);
    owner.sync_peer_cards().unwrap();
    let friend_id = id(&friend.account);
    // An account shows its username; its private name stays with connections.
    assert!(owner.peer_private_names().get(&friend_id).is_none());
    assert_eq!(s.count("SELECT count(*) FROM connections"), 0);
}

#[test]
fn new_link_chats_are_capped_per_owner_and_per_guest() {
    let s = System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.profile_links.chats_per_owner =
            socialhub_server::limits::Window::new(None, Some(2), None);
    });
    let mut owner = member(&s, "pl_cap_owner");
    let owner_id = id(&owner.account);
    let code = field(&owner.profile_link(false).unwrap(), "code");
    for name in ["Capone", "Captwo"] {
        let mut g = guest(&s, name);
        g.profile_link_chat(&code, Some(&owner_id), None, None)
            .unwrap();
    }
    let mut third = guest(&s, "Capthree");
    fail(
        third.profile_link_chat(&code, Some(&owner_id), None, None),
        "profile_link_busy",
    );

    // Per guest: a guest can't open chats through many links quickly.
    let s = System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.profile_links.guest_chats =
            socialhub_server::limits::Window::new(Some(1), None, None);
    });
    let mut g = guest(&s, "Hopper");
    for (i, name) in ["pl_hop_a", "pl_hop_b"].iter().enumerate() {
        let mut o = member(&s, name);
        let oid = id(&o.account);
        let code = field(&o.profile_link(false).unwrap(), "code");
        let r = g.profile_link_chat(&code, Some(&oid), None, None);
        if i == 0 {
            r.unwrap();
        } else {
            fail(r, "profile_link_rate_limited");
        }
    }
}

#[test]
fn a_blocked_person_can_not_use_the_link() {
    let s = system();
    let mut owner = member(&s, "pl_block_owner");
    let owner_id = id(&owner.account);
    let code = field(&owner.profile_link(false).unwrap(), "code");
    let mut g = guest(&s, "Pest");
    g.profile_link_chat(&code, Some(&owner_id), None, None)
        .unwrap();
    owner
        .post_json("/blocks", json!({"account_id": id(&g.account)}))
        .unwrap();
    // Someone the owner blocked gets the same answer as a link that doesn't work.
    let mut g3 = guest(&s, "Pest3");
    owner
        .post_json("/blocks", json!({"account_id": id(&g3.account)}))
        .unwrap();
    fail(
        g3.profile_link_chat(&code, Some(&owner_id), None, None),
        "profile_link_unavailable",
    );
    // The blocked guest's chat stays allowed only as a row; deleting accounts removes it
    // (covered with the full deletion flow in tests/privacy.rs).
    assert_eq!(s.count("SELECT count(*) FROM link_chats"), 1);
}

#[test]
fn message_requests_arrive_quietly_and_guests_can_not_send_them() {
    let s = system();
    let owner = member(&s, "pl_quiet_owner");
    let owner_id = id(&owner.account);
    let mut g = guest(&s, "Nocode");
    fail(g.send_message_request(&owner_id, "hi"), "signup_required");
    let mut sender = member(&s, "pl_quiet_sender");
    sender
        .send_message_request(&owner_id, "hello there")
        .unwrap();
    // No email goes out (the development mailbox gets nothing for the owner).
    std::thread::sleep(std::time::Duration::from_millis(1500));
    let address = email(&s, "pl_quiet_owner");
    for dir in [
        "../../.local/development-mailbox",
        ".local/development-mailbox",
    ] {
        for entry in std::fs::read_dir(dir).into_iter().flatten().flatten() {
            let text = std::fs::read_to_string(entry.path()).unwrap_or_default();
            assert!(!(text.contains(&address) && text.contains("message_request")));
        }
    }
}
