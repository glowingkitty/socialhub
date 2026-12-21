//! Public People directory and message requests (docs/specs/message-requests.md).
mod common;
use common::*;
use serde_json::{json, Value};

fn guest(s: &System) -> Sdk {
    let mut c = s.client();
    c.prepare_anonymous(PASSWORD).unwrap();
    c.register_anonymous("cli").unwrap();
    c
}
fn city(c: &mut Sdk, name: &str, point: [f64; 2]) {
    c.set_public_profile(json!({"name":null,"city":name,"city_point":point}))
        .unwrap();
}
fn ids(page: &Value) -> Vec<String> {
    page["people"]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| field(p, "username"))
        .collect()
}
fn system() -> System {
    System::configured(|settings| settings.anonymous_pow_bits = 0)
}
const BERLIN: [f64; 2] = [52.52, 13.405];
const POTSDAM: [f64; 2] = [52.39, 13.064];
const MUNICH: [f64; 2] = [48.137, 11.575];

#[test]
fn the_directory_lists_signed_up_people_by_city_distance_with_public_fields_only() {
    let s = system();
    let mut viewer = s.user("dir_viewer", false);
    city(&mut viewer, "Berlin", BERLIN);
    let mut munich = s.user("dir_munich", false);
    city(&mut munich, "Munich", MUNICH);
    let mut potsdam = s.user("dir_potsdam", false);
    city(&mut potsdam, "Potsdam", POTSDAM);
    let mut berlin = s.user("dir_berlin", false);
    berlin
        .set_public_profile(json!({"name":"Bea Public","city":"Berlin","city_point":BERLIN}))
        .unwrap();
    let _nowhere = s.user("dir_nowhere", false);
    let _guest = guest(&s);

    // A signed-out visitor near Berlin: same city first, then by distance, then no city.
    let page: Value = s
        .request("GET", "/public/people?near=52.5,13.4", None, json!(null))
        .json()
        .unwrap();
    let order = ids(&page);
    assert_eq!(
        order,
        [
            "dir_viewer",
            "dir_berlin",
            "dir_potsdam",
            "dir_munich",
            "dir_nowhere"
        ],
        "{page}"
    );
    let bea = &page["people"][1];
    assert_eq!(bea["name"], "Bea Public");
    assert_eq!(bea["city"], "Berlin");
    assert!(bea["distance_km"].as_i64().unwrap() < 5);
    let mut keys: Vec<&String> = bea.as_object().unwrap().keys().collect();
    keys.sort();
    assert_eq!(
        keys,
        [
            "background_crop",
            "background_version",
            "city",
            "distance_km",
            "filter_profile",
            "id",
            "interests",
            "message_requests",
            "name",
            "photo_version",
            "signing_public_key",
            "username"
        ]
    );
    let text = page.to_string();
    for private in [
        "example.test",
        "receiving_public_key",
        "city_point",
        "52.52",
    ] {
        assert!(!text.contains(private), "{private} leaked: {text}");
    }
    assert!(page["people"][4]["city"].is_null());

    // A signed-in viewer: their own city, never themselves.
    let mine = viewer.directory(None, 0).unwrap();
    assert_eq!(
        ids(&mine),
        ["dir_berlin", "dir_potsdam", "dir_munich", "dir_nowhere"]
    );

    // Pages.
    let first: Value = s
        .request(
            "GET",
            "/public/people?near=52.5,13.4&limit=2",
            None,
            json!(null),
        )
        .json()
        .unwrap();
    assert_eq!(first["people"].as_array().unwrap().len(), 2);
    assert_eq!(first["next_offset"], 2);
    let rest: Value = s
        .request(
            "GET",
            "/public/people?near=52.5,13.4&limit=24&offset=2",
            None,
            json!(null),
        )
        .json()
        .unwrap();
    assert_eq!(ids(&rest), ["dir_potsdam", "dir_munich", "dir_nowhere"]);
    assert!(rest["next_offset"].is_null());
    assert_eq!(
        s.request("GET", "/public/people?limit=500", None, json!(null))
            .status(),
        422
    );
    assert_eq!(
        s.request("GET", "/public/people?offset=5000", None, json!(null))
            .status(),
        422
    );
    assert_eq!(
        s.request("GET", "/public/people?near=500,1", None, json!(null))
            .status(),
        422
    );
}

#[test]
fn hidden_suspended_blocked_and_connected_people_are_left_out() {
    let s = system();
    let mut viewer = s.user("ex_viewer", false);
    let mut hidden = s.user("ex_hidden", false);
    let suspended = s.user("ex_suspended", false);
    let mut blocker = s.user("ex_blocker", false);
    let mut friend = s.user("ex_friend", false);
    let _shown = s.user("ex_shown", false);
    hidden
        .set_discovery_settings(json!({"listed": false}))
        .unwrap();
    s.sql(&format!(
        "INSERT INTO account_restrictions(account_id,review_required) VALUES('{}',true)",
        field(&suspended.account, "id")
    ));
    blocker
        .block_account(&field(&viewer.account, "id"))
        .unwrap();
    connect(&mut viewer, &mut friend);

    let public: Value = s
        .request("GET", "/public/people", None, json!(null))
        .json()
        .unwrap();
    let all = ids(&public);
    assert!(!all.contains(&"ex_hidden".into()) && !all.contains(&"ex_suspended".into()));
    assert!(all.contains(&"ex_blocker".into()) && all.contains(&"ex_friend".into()));

    let seen = ids(&viewer.directory(None, 0).unwrap());
    assert_eq!(seen, ["ex_shown"], "blocked either way, connected or self");
    let theirs = ids(&blocker.directory(None, 0).unwrap());
    assert!(!theirs.contains(&"ex_viewer".into()));
    fail(
        viewer.directory_person(&field(&hidden.account, "id")),
        "404",
    );
    fail(
        viewer.directory_person(&field(&blocker.account, "id")),
        "404",
    );
    hidden
        .set_discovery_settings(json!({"listed": true}))
        .unwrap();
    assert!(ids(&viewer.directory(None, 0).unwrap()).contains(&"ex_hidden".into()));
}

#[test]
fn synthetic_test_accounts_show_only_to_other_synthetic_accounts() {
    let s = system();
    let mut viewer = s.user("sy_viewer", false);
    let mut smoke = s.user("sy_smoke", false);
    let mut checker = s.user("sy_checker", false);
    let _real = s.user("sy_real", false);
    city(&mut smoke, "Berlin", BERLIN);
    // As migration 0039 backfills them and signup flags them outside development.
    s.sql(&format!(
        "UPDATE accounts SET synthetic=true WHERE id IN ('{}','{}')",
        field(&smoke.account, "id"),
        field(&checker.account, "id")
    ));
    let public: Value = s
        .request("GET", "/public/people", None, json!(null))
        .json()
        .unwrap();
    assert!(!ids(&public).contains(&"sy_smoke".into()) && ids(&public).contains(&"sy_real".into()));
    let seen = ids(&viewer.directory(None, 0).unwrap());
    assert!(!seen.contains(&"sy_smoke".into()) && !seen.contains(&"sy_checker".into()));
    fail(viewer.directory_person(&field(&smoke.account, "id")), "404");
    // Test automation still finds its own accounts.
    let checks = ids(&checker.directory(None, 0).unwrap());
    assert!(checks.contains(&"sy_smoke".into()) && checks.contains(&"sy_real".into()));
}

#[test]
fn synthetic_test_addresses_are_recognised_and_development_signups_stay_unflagged() {
    // Outside development signup sets `synthetic` for these (the server needs Vault secrets
    // there, so the rule itself is checked here); in development nothing is flagged, so the
    // real-backend browser tests still see each other.
    use socialhub_server::directory::synthetic_test_address as synthetic;
    assert!(synthetic("socialhub-check-1a2b@x.dev"));
    assert!(synthetic("Me+SocialHub-Smoke-9@x.dev"));
    assert!(synthetic("robin@example.test") && synthetic("robin@example.org"));
    assert!(!synthetic("marco@x.dev") && !synthetic("not-an-address"));
    let s = system();
    let _test = s.user("sy_dev", false);
    assert_eq!(
        s.count("SELECT count(*) FROM accounts WHERE username='sy_dev' AND synthetic"),
        0
    );
}

#[test]
fn test_accounts_are_marked_swept_after_a_day_and_permanent_ones_stay() {
    use axum::http::HeaderMap;
    use socialhub_server::test_accounts as t;
    let mut marked = HeaderMap::new();
    assert!(t::is_permanent(" IPAD-device-check@example.org"));
    let s = system();
    // Development servers take `1` (production needs the secret: tests/throwaway_accounts.rs).
    assert!(!t::requested(&s.state, &marked));
    marked.insert(t::TEST_ACCOUNT_HEADER, "1".parse().unwrap());
    assert!(t::requested(&s.state, &marked));
    // The header marks guests and signups; in development test addresses stay unflagged,
    // permanent test accounts never do.
    assert!(t::at_creation(&s.state, &marked, None));
    assert!(!t::at_creation(
        &s.state,
        &HeaderMap::new(),
        Some("x@example.test")
    ));
    assert!(t::at_creation(
        &s.state,
        &HeaderMap::new(),
        Some("ipad-device-check@example.org")
    ));
    let old = field(&s.user("ta_old", false).account, "id");
    let fresh = field(&s.user("ta_fresh", false).account, "id");
    let real = field(&s.user("ta_real", false).account, "id");
    let permanent = field(&s.user("ta_perm", false).account, "id");
    s.sql(&format!(
        "UPDATE accounts SET created_at=now()-interval '2 days' WHERE id IN ('{old}','{real}','{permanent}');
         UPDATE accounts SET synthetic=true WHERE id IN ('{old}','{fresh}');
         UPDATE accounts SET email='ipad-device-check@example.org' WHERE id='{permanent}'"
    ));
    // The worker leaves development servers alone.
    assert_eq!(s.maintain()["swept_test_accounts"], 0);
    let dry = s
        .runtime
        .block_on(t::sweep(&s.state, t::SWEEP_AFTER_HOURS, 100, true))
        .unwrap();
    assert_eq!(dry.len(), 1);
    assert_eq!(dry[0]["id"], old.as_str());
    let swept = s
        .runtime
        .block_on(t::sweep(&s.state, t::SWEEP_AFTER_HOURS, 100, false))
        .unwrap();
    assert_eq!(swept.len(), 1);
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM accounts WHERE id='{old}'")),
        0
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM accounts WHERE id IN ('{fresh}','{real}','{permanent}')"
        )),
        3
    );
    // The permanent account is flagged (hidden) and stays.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM accounts WHERE id='{permanent}' AND synthetic"
        )),
        1
    );
}

#[test]
fn a_request_is_sealed_accepted_into_a_chat_and_does_not_connect() {
    let s = system();
    let mut sender = s.user("mr_sender", false);
    let mut recipient = s.user("mr_recipient", false);
    let recipient_id = field(&recipient.account, "id");
    let sent = sender
        .send_message_request(&recipient_id, "Hi! Loved your pottery post.")
        .unwrap();
    assert_eq!(sent["state"], "pending");
    let request = field(&sent, "id");

    // The server holds ciphertext and routing data only.
    let row = s.json(&format!(
        "SELECT row_to_json(r)::jsonb FROM message_requests r WHERE id='{request}'"
    ));
    assert!(!row.to_string().contains("pottery"), "{row}");
    // Sealed with the hybrid post-quantum grant (X-Wing) to the recipient's PQ identity.
    assert_eq!(row["message"]["v"], 2);
    assert_eq!(row["message"]["kem"], "x-wing");

    let list = recipient.message_requests(false).unwrap();
    let card = &list["incoming"][0];
    assert_eq!(card["text"], "Hi! Loved your pottery post.");
    assert_eq!(card["person"]["username"], "mr_sender");
    assert_eq!(
        sender.message_requests(false).unwrap()["outgoing"][0]["text"],
        "Hi! Loved your pottery post."
    );

    // Free accounts can't chat without a connection, until the request is accepted.
    fail(
        sender.create_chat(std::slice::from_ref(&recipient_id)),
        "in_person_connection_required",
    );
    // Signing in publishes each device's key package (the apps do it; the test SDK doesn't).
    sender.publish_device().unwrap();
    recipient.publish_device().unwrap();
    let accepted = recipient.accept_message_request(&request).unwrap();
    let chat = field(&accepted, "chat_id");
    assert_eq!(
        sender.message_requests(false).unwrap()["outgoing"][0]["chat_id"],
        chat.as_str()
    );
    assert_eq!(
        recipient.request_chat_message(&chat).unwrap()["body"]["text"],
        "Hi! Loved your pottery post."
    );
    assert_eq!(
        sender.request_chat_message(&chat).unwrap()["sender"],
        "mr_sender"
    );
    sender.sync_chat(&chat).unwrap();
    sender.send_chat(&chat, "Thanks for accepting").unwrap();
    assert_eq!(messages(&mut recipient, &chat), ["Thanks for accepting"]);
    // Not met: no connection either way.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM connections WHERE owner_id='{recipient_id}' OR peer_id='{recipient_id}'"
        )),
        0
    );
    // Accepting twice returns the same chat.
    assert_eq!(
        field(
            &recipient.accept_message_request(&request).unwrap(),
            "chat_id"
        ),
        chat
    );
}

#[test]
fn decline_is_silent_undo_restores_and_resending_returns_the_same_request() {
    let s = system();
    let mut sender = s.user("dc_sender", false);
    let mut recipient = s.user("dc_recipient", false);
    let rid = field(&recipient.account, "id");
    let request = field(&sender.send_message_request(&rid, "Hello").unwrap(), "id");
    recipient.decline_message_request(&request).unwrap();
    assert_eq!(
        recipient.message_requests(false).unwrap()["incoming"]
            .as_array()
            .unwrap()
            .len(),
        0
    );
    let declined = recipient.message_requests(true).unwrap();
    assert_eq!(declined["incoming"][0]["id"], request.as_str());
    assert_eq!(declined["incoming"][0]["text"], "Hello");
    // The sender still sees pending, and can't send a new one.
    assert_eq!(
        sender.message_requests(false).unwrap()["outgoing"][0]["state"],
        "pending"
    );
    let again = sender.send_message_request(&rid, "Hello again").unwrap();
    assert_eq!(field(&again, "id"), request);
    assert_eq!(again["state"], "pending");
    assert_eq!(
        s.count("SELECT count(*) FROM message_requests WHERE recipient_id IS NOT NULL"),
        1
    );
    fail(recipient.accept_message_request(&request), "unavailable");
    recipient.restore_message_request(&request).unwrap();
    assert_eq!(
        recipient.message_requests(false).unwrap()["incoming"][0]["state"],
        "pending"
    );
    // The other direction waits for the open request.
    fail(
        recipient.send_message_request(&field(&sender.account, "id"), "Hi back"),
        "message_request_waiting",
    );
}

#[test]
fn guests_settings_off_blocks_and_suspended_recipients_are_refused() {
    let s = system();
    let mut sender = s.user("rf_sender", false);
    let mut closed = s.user("rf_closed", false);
    let mut blocker = s.user("rf_blocker", false);
    let mut connected = s.user("rf_connected", false);
    let suspended = s.user("rf_suspended", false);
    let mut g = guest(&s);
    fail(
        g.send_message_request(&field(&closed.account, "id"), "Hi"),
        "signup_required",
    );
    let raw = s.request(
        "POST",
        "/message-requests",
        None,
        json!({"id":"x","recipient_id":"y","message":{},"sender_copy":{}}),
    );
    assert_eq!(raw.status(), 401);

    closed
        .set_discovery_settings(json!({"message_requests": false}))
        .unwrap();
    assert_eq!(
        closed.discovery_settings().unwrap(),
        json!({"listed": true, "message_requests": false})
    );
    let entry = sender
        .directory_person(&field(&closed.account, "id"))
        .unwrap();
    assert_eq!(entry["message_requests"], false);
    assert!(entry.get("receiving_public_key").is_none());
    fail(
        sender.send_message_request(&field(&closed.account, "id"), "Hi"),
        "message_requests_off",
    );
    // The server refuses even a client that ignores the flag.
    let me = field(&sender.account, "id");
    let forged = sender.post_json(
        "/message-requests",
        json!({"id":uuid(),"recipient_id":field(&closed.account,"id"),
               "message":{"v":1,"enc":"a".repeat(43),"ciphertext":"b".repeat(100)},
               "sender_copy":{"v":1,"enc":"a".repeat(43),"ciphertext":"b".repeat(100)}}),
    );
    fail(forged, "message_requests_off");

    blocker.block_account(&me).unwrap();
    fail(
        sender.send_message_request(&field(&blocker.account, "id"), "Hi"),
        "404",
    );
    let forged = sender.post_json(
        "/message-requests",
        json!({"id":uuid(),"recipient_id":field(&blocker.account,"id"),
               "message":{"v":1,"enc":"a".repeat(43),"ciphertext":"b".repeat(100)},
               "sender_copy":{"v":1,"enc":"a".repeat(43),"ciphertext":"b".repeat(100)}}),
    );
    fail(forged, "message_requests_off");

    connect(&mut sender, &mut connected);
    fail(
        sender.send_message_request(&field(&connected.account, "id"), "Hi"),
        "already_connected",
    );

    let sid = field(&suspended.account, "id");
    s.sql(&format!(
        "INSERT INTO account_restrictions(account_id,review_required) VALUES('{sid}',true)"
    ));
    fail(sender.send_message_request(&sid, "Hi"), "404");
    assert_eq!(s.count("SELECT count(*) FROM message_requests"), 0);
}

#[test]
fn blocking_hides_pending_requests_and_reports_name_the_sender() {
    let s = system();
    let mut sender = s.user("bl_sender", false);
    let mut recipient = s.user("bl_recipient", false);
    let request = field(
        &sender
            .send_message_request(&field(&recipient.account, "id"), "Buy cheap followers")
            .unwrap(),
        "id",
    );
    let report = recipient
        .post_json(
            "/reports",
            json!({"id":uuid(),"target_kind":"message_request","target_id":request,
                   "reason":"spam","evidence":{"text":"Buy cheap followers"}}),
        )
        .unwrap();
    assert!(report["id"].is_string(), "{report}");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM reports WHERE target_kind='message_request' AND subject_id='{}' AND NOT verified",
            field(&sender.account, "id")
        )),
        1
    );
    // Only the recipient can report it.
    fail(
        sender.post_json(
            "/reports",
            json!({"id":uuid(),"target_kind":"message_request","target_id":request,"reason":"spam"}),
        ),
        "404",
    );
    recipient
        .block_account(&field(&sender.account, "id"))
        .unwrap();
    assert_eq!(
        recipient.message_requests(false).unwrap()["incoming"]
            .as_array()
            .unwrap()
            .len(),
        0
    );
    assert_eq!(
        recipient.get("/blocks").unwrap()["blocked"][0],
        field(&sender.account, "id").as_str()
    );
    recipient
        .unblock_account(&field(&sender.account, "id"))
        .unwrap();
    // The block declined the pending request: unblocking shows it among the declined ones.
    assert_eq!(
        recipient.message_requests(false).unwrap()["incoming"]
            .as_array()
            .unwrap()
            .len(),
        0
    );
    assert_eq!(
        recipient.message_requests(true).unwrap()["incoming"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
}

#[test]
fn senders_are_limited_per_day() {
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.limits.message_requests =
            socialhub_server::limits::Window::new(None, None, Some(2));
    });
    let mut sender = s.user("lim_sender", false);
    let targets: Vec<Sdk> = (0..3)
        .map(|i| s.user(&format!("lim_t{i}"), false))
        .collect();
    for t in &targets[..2] {
        sender
            .send_message_request(&field(&t.account, "id"), "Hi")
            .unwrap();
    }
    fail(
        sender.send_message_request(&field(&targets[2].account, "id"), "Hi"),
        "message_request_rate_limited",
    );
    // Re-sending to the same person isn't counted.
    sender
        .send_message_request(&field(&targets[0].account, "id"), "Hi")
        .unwrap();
}

#[test]
fn public_profile_fields_are_bounded_and_backgrounds_need_no_session() {
    let s = system();
    let mut a = s.user("pp_owner", false);
    let saved = a
        .set_public_profile(
            json!({"name":"  Pat  ","city":"Berlin","city_point":[52.520008,13.404954]}),
        )
        .unwrap();
    assert_eq!(saved["name"], "Pat");
    assert_eq!(saved["city_point"], json!([52.52, 13.4]));
    fail(
        a.set_public_profile(json!({"name":"x".repeat(41),"city":null,"city_point":null})),
        "invalid_public_profile",
    );
    let cleared = a
        .set_public_profile(json!({"name":null,"city":null,"city_point":[1.0,2.0]}))
        .unwrap();
    assert!(cleared["city"].is_null() && cleared["city_point"].is_null());
    // No background yet: unavailable, but not a 401.
    let r = s.request(
        "GET",
        &format!("/people/{}/profile-background", field(&a.account, "id")),
        None,
        json!(null),
    );
    assert_eq!(r.status(), 404);
}

fn uuid() -> String {
    socialhub_client_core::uid()
}
