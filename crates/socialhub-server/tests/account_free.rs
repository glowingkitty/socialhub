mod common;
use common::*;
use serde_json::json;
use socialhub_client_core::{contact_model::Edit, identity_fields, native::SessionStore, uid};

fn anonymous(s: &System) -> Sdk {
    let mut c = s.client();
    c.prepare_anonymous(PASSWORD).unwrap();
    c.register_anonymous("cli").unwrap();
    c
}

fn scan(scanner: &mut Sdk, issuer: &mut Sdk) -> String {
    let code = issuer.connection_code().unwrap();
    id(&scanner
        .scan_connection_code(code["token"].as_str().unwrap())
        .unwrap())
}

#[test]
fn guest_preview_excludes_private_accounts_and_posts() {
    let s = System::new();
    let mut author = s.user("guest_author", true);
    let other = s.user("guest_hidden", false);
    let public = id(&author.post("Published for guests", "public", None).unwrap());
    let private = id(&author.post("Private post", "met", None).unwrap());
    let public_reply = id(&author
        .post("Published reply", "public", Some(&public))
        .unwrap());
    let pending = id(&author
        .post("Unmoderated reply", "public", Some(&public))
        .unwrap());
    s.runtime.block_on(async {
        sqlx::query(
            "UPDATE accounts SET profile_status='validated', public_profile=$1 WHERE id = $2",
        )
        .bind(json!({"guest_visible":true,"name":"Public Name","city":"Berlin","address":"hidden"}))
        .bind(id(&author.account))
        .execute(&s.state.pool)
        .await
        .unwrap();
        sqlx::query("UPDATE accounts SET profile_status='validated' WHERE id = $1")
            .bind(id(&other.account))
            .execute(&s.state.pool)
            .await
            .unwrap();
        sqlx::query("UPDATE posts SET status='published' WHERE author_id = $1 AND id <> $2")
            .bind(id(&author.account))
            .bind(pending)
            .execute(&s.state.pool)
            .await
            .unwrap();
    });
    let preview: serde_json::Value = s
        .request("GET", "/public/preview", None, json!(null))
        .json()
        .unwrap();
    assert_eq!(
        preview["people"],
        // The public signing key draws the generated avatar (docs/specs/generated-avatars.md).
        json!([{"id":id(&author.account),"username":"guest_author","name":"Public Name","city":"Berlin",
            "signing_public_key":author.account["signing_public_key"],"photo_version":null}])
    );
    assert_eq!(
        preview["posts"][0]["signing_public_key"],
        author.account["signing_public_key"]
    );
    assert_eq!(preview["posts"].as_array().unwrap().len(), 1);
    assert_eq!(preview["posts"][0]["text"], "Published for guests");
    let read_replies = |post: &str| -> serde_json::Value {
        s.request(
            "GET",
            &format!("/public/posts/{post}/replies"),
            None,
            json!(null),
        )
        .json()
        .unwrap()
    };
    assert_eq!(
        read_replies(&public),
        json!({"replies": [{"id": public_reply, "author": "guest_author", "text": "Published reply"}]})
    );
    assert_eq!(read_replies(&private), json!({"replies": []}));
}

#[test]
fn staging_email_domain_controls_code_requests_signup_and_guest_upgrade() {
    let s = System::configured(|settings| {
        settings.signup_email_domain = Some("allowed.example".into());
        settings.anonymous_pow_bits = 0;
    });
    let mut guest = anonymous(&s);
    for address in [
        "person@example.test",
        "person@sub.allowed.example",
        "person@allowed.example.test",
    ] {
        fail(
            guest.request_email_code(address),
            "signup_email_domain_not_allowed",
        );
    }
    assert_eq!(s.count("SELECT count(*) FROM email_verifications"), 0);
    fail(
        guest.upgrade_anonymous("guest@example.test", "guest", "unused", "123456"),
        "signup_email_domain_not_allowed",
    );

    let mut client = s.client();
    fail(
        client.signup(
            "person@example.test",
            "test_user",
            PASSWORD,
            "unused",
            "123456",
        ),
        "signup_email_domain_not_allowed",
    );
    let (verification, code) = email_code(&mut client, "  person@ALLOWED.EXAMPLE  ");
    client
        .signup(
            "person@allowed.example",
            "test_user",
            PASSWORD,
            &verification,
            &code,
        )
        .unwrap();
    let (verification, code) = email_code(&mut guest, "guest@allowed.example");
    guest
        .upgrade_anonymous("guest@allowed.example", "guest", &verification, &code)
        .unwrap();
}

#[test]
fn preview_signup_requires_exact_approval_and_checks_again_after_a_code() {
    let s = System::configured(|settings| {
        settings.signup_email_domain = Some("allowed.example".into());
        settings.signup_email_allowlist = true;
        settings.anonymous_pow_bits = 0;
    });
    let mut guest = anonymous(&s);
    let mut fresh = s.client();
    let approved = "tester@allowed.example";

    fail(
        fresh.request_email_code(approved),
        "signup_email_not_allowed",
    );
    assert_eq!(s.count("SELECT count(*) FROM email_verifications"), 0);
    s.runtime.block_on(async {
        socialhub_server::signup_access::allow(&s.state, approved)
            .await
            .unwrap();
    });
    fail(
        fresh.request_email_code("tester+extra@allowed.example"),
        "signup_email_not_allowed",
    );
    let (verification, code) = email_code(&mut fresh, "  TESTER@ALLOWED.EXAMPLE  ");
    s.runtime.block_on(async {
        socialhub_server::signup_access::remove(&s.state, approved)
            .await
            .unwrap();
    });
    fail(
        fresh.signup(approved, "preview_tester", PASSWORD, &verification, &code),
        "signup_email_not_allowed",
    );
    fail(
        guest.upgrade_anonymous(approved, "preview_tester", &verification, &code),
        "signup_email_not_allowed",
    );
    assert!(guest.connection_code().is_ok());
}

#[test]
fn account_free_registration_requires_work_and_key_proof() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 9);
    let mut client = s.client();
    client.prepare_anonymous(PASSWORD).unwrap();
    let identity = identity_fields(&client.account);
    let mut ios = identity.clone();
    ios["platform"] = json!("ios");
    fail(
        client.post_json("/auth/device/registration-challenge", ios),
        "app_attest_unavailable",
    );

    let mut registration = identity;
    registration["platform"] = json!("cli");
    let challenge = client
        .post_json("/auth/device/registration-challenge", registration)
        .unwrap();
    let device = id(&client.account);
    let nonce = field(&challenge, "nonce");
    let invalid = (0..)
        .find(|n| !socialhub_crypto::registration_work(&device, &nonce, *n, 9))
        .unwrap();
    let signature = client
        .sign(&json!({"challenge":challenge,"counter":invalid}), true)
        .unwrap();
    fail(
        client.post_json(
            "/auth/device/register",
            json!({"id":device,"counter":invalid,"signature":signature}),
        ),
        "invalid_registration_work",
    );
    let counter = (0..)
        .find(|n| socialhub_crypto::registration_work(&device, &nonce, *n, 9))
        .unwrap();
    let signature = client
        .sign(&json!({"challenge":challenge,"counter":counter}), false)
        .unwrap();
    fail(
        client.post_json(
            "/auth/device/register",
            json!({"id":device,"counter":counter,"signature":signature}),
        ),
        "invalid_signature",
    );

    client.register_anonymous("cli").unwrap();
    let signature = client
        .sign(&json!({"challenge":challenge,"counter":counter}), true)
        .unwrap();
    fail(
        client.post_json(
            "/auth/device/register",
            json!({"id":device,"counter":counter,"signature":signature}),
        ),
        "404",
    );
    assert_eq!(s.count("SELECT count(*) FROM accounts WHERE email IS NULL AND username IS NULL AND bundle IS NULL"), 1);
}

#[test]
fn account_free_consent_chat_and_retryable_upgrade_keep_identity_and_data() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut a = s.client();
    let guard = SessionStore::new(s.local_path("anonymous.json"))
        .locked()
        .unwrap();
    guard.attach(&mut a);
    a.prepare_anonymous(PASSWORD).unwrap();
    a.transport.lose_response = Some(("POST".into(), "/auth/device/register".into()));
    fail(a.register_anonymous("cli"), "connection_lost_after_commit");
    a = guard
        .load_with_transport(PASSWORD, Http::new(&s.base))
        .unwrap();
    a.register_anonymous("cli").unwrap();
    let mut b = anonymous(&s);
    let mut other = anonymous(&s);
    b.publish_device().unwrap();
    let identity = identity_fields(&a.account);
    let device = a.device_id.clone();
    let mut edit = Edit::default();
    edit.fields.insert("name".into(), json!("Local contact"));
    let contact = a.contact_edit(None, edit, None, false).unwrap();
    assert_eq!(a.sync_contacts().unwrap()["local_only"], true);
    fail(a.get("/records"), "account_required");
    fail(
        a.create_chat(&[id(&b.account)]),
        "in_person_connection_required",
    );

    let code = b.connection_code().unwrap();
    let token = field(&code, "token");
    // One changed signature byte: refused, revealing nothing.
    let mut tampered = token.clone().into_bytes();
    let at = tampered.len() - 20;
    tampered[at] = if tampered[at] == b'A' { b'B' } else { b'A' };
    fail(
        a.scan_connection_code(&String::from_utf8(tampered).unwrap()),
        "404",
    );
    let request = a.scan_connection_code(&token).unwrap();
    assert_eq!(request["state"], "pending");
    assert_eq!(a.scan_connection_code(&token).unwrap(), request);
    fail(other.scan_connection_code(&token), "connection_code_used");
    fail(a.accept_connection(&id(&request)), "request_not_incoming");
    fail(
        a.post_json(
            &format!("/connections/{}/accept", id(&request)),
            json!({"message":{},"signature":""}),
        ),
        "404",
    );
    fail(
        a.create_chat(&[id(&b.account)]),
        "in_person_connection_required",
    );
    b.accept_connection(&id(&request)).unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&chat).unwrap();
    a.send_chat(&chat, "before upgrade").unwrap();
    assert_eq!(messages(&mut b, &chat), ["before upgrade"]);
    let ratchet = a.state["groups"][&chat].clone();
    let old_token = a.token.clone();

    let address = email(&s, "upgraded");
    let (verification, code) = email_code(&mut a, &address);
    a.transport.lose_response = Some(("POST".into(), "/auth/device/upgrade".into()));
    fail(
        a.upgrade_anonymous(&address, "upgraded", &verification, &code),
        "connection_lost_after_commit",
    );
    a = guard
        .load_with_transport(PASSWORD, Http::new(&s.base))
        .unwrap();
    assert_eq!(a.token, old_token);
    fail(a.get("/me"), "401");
    a.refresh_session().unwrap();
    assert!(!a.is_anonymous());
    assert_eq!(a.device_id, device);
    assert_eq!(identity_fields(&a.account), identity);
    assert_eq!(a.state["groups"][&chat], ratchet);
    assert_eq!(a.contact_show(&contact).unwrap()["name"], "Local contact");
    assert_eq!(
        a.get("/connections").unwrap()["connections"][0]["peer"]["id"],
        b.account["id"]
    );
    a.send_chat(&chat, "after upgrade").unwrap();
    assert_eq!(messages(&mut b, &chat), ["before upgrade", "after upgrade"]);

    a.sync_contacts().unwrap();
    let mut fresh = s.client();
    sign_in(&mut fresh, &address, PASSWORD).unwrap();
    fresh.sync_contacts().unwrap();
    assert_eq!(
        fresh.contact_show(&contact).unwrap()["name"],
        "Local contact"
    );
    assert_eq!(
        messages(&mut fresh, &chat),
        ["before upgrade", "after upgrade"]
    );
}

#[test]
fn account_free_limits_and_paid_discovery_apply_on_the_server() {
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.limits.guest_daily_connections = 5;
    });
    let mut device = anonymous(&s);
    let mut free = s.user("free", false);
    let mut paid = s.user("paid", true);
    let mut paid_peer = s.user("paid_peer", true);
    let paid_id = id(&paid.account);
    let device_id = id(&device.account);
    fail(device.get("/people"), "403");
    fail(free.get("/people"), "403");
    fail(free.get(&format!("/people/{paid_id}")), "403");
    assert_eq!(
        paid.get("/people").unwrap()["people"]
            .as_array()
            .unwrap()
            .len(),
        2
    );
    fail(paid.get(&format!("/people/{device_id}")), "404");
    fail(paid.person(&id(&free.account)), "404");
    // A well-formed remote request to someone they share no profile link with: refused for
    // guests and free accounts (since profile links the ids are validated first, so an empty
    // packet only proves 422).
    // (Unsigned on purpose: the paid check comes before the signature check.)
    let remote_request =
        || json!({"message":{"request_id":uid(),"recipient_id":paid_id},"signature":""});
    fail(
        device.post_json("/connections/request", remote_request()),
        "403",
    );
    fail(
        free.post_json("/connections/request", remote_request()),
        "403",
    );
    let remote = paid
        .request_connection(&id(&paid_peer.account), None)
        .unwrap();
    paid_peer.accept_connection(&id(&remote)).unwrap();

    let r = scan(&mut device, &mut paid);
    paid.accept_connection(&r).unwrap();
    paid.accept_connection(&r).unwrap();
    assert_eq!(
        s.count("SELECT sum(connections)::bigint FROM anonymous_daily_usage"),
        1
    );
    for _ in 0..10 {
        assert_eq!(device.peer_public_card(&paid_id).unwrap()["id"], paid_id);
    }
    fail(
        device.peer_public_card(&paid_id),
        "daily_profile_view_limit",
    );
    assert_eq!(device.person(&paid_id).unwrap()["id"], paid_id);
    fail(device.get(&format!("/people/{paid_id}")), "403");

    let mut members = vec![paid_id.clone()];
    let recipients = [&mut free, &mut paid_peer];
    for peer in recipients {
        let r = scan(&mut device, peer);
        peer.accept_connection(&r).unwrap();
        members.push(id(&peer.account));
    }
    for n in 0..2 {
        let mut peer = s.user(&format!("extra_{n}"), false);
        let r = scan(&mut device, &mut peer);
        peer.accept_connection(&r).unwrap();
        members.push(id(&peer.account));
    }
    let request = |members| json!({"id":uid(),"adapter":"openmls","members":members});
    device.post_json("/chats", request(&members[..4])).unwrap();
    // One size for every group, guests included (20; no separate guest rule any more).
    device.post_json("/chats", request(&members[..])).unwrap();
    let mut sixth = s.user("sixth", false);
    let last = scan(&mut device, &mut sixth);
    fail(sixth.accept_connection(&last), "daily_connection_limit");
    assert_eq!(
        s.count("SELECT sum(connections)::bigint FROM anonymous_daily_usage"),
        5
    );
    assert_eq!(device.get("/connections").unwrap()["active_count"], 5);
}

/// A guest has no audience keys to rotate, so ending a connection is finished once the server
/// ended it: no error although it worked, for the person who ends it.
#[test]
fn a_guest_can_disconnect_without_an_error() {
    let s = System::new();
    let mut guest = anonymous(&s);
    let mut other = anonymous(&s);
    let request = scan(&mut other, &mut guest);
    guest.accept_connection(&request).unwrap();
    assert_eq!(guest.connections_synced().unwrap().len(), 1);
    guest.disconnect(&id(&other.account)).unwrap();
    assert_eq!(guest.connections_synced().unwrap().len(), 0);
    assert_eq!(other.connections_synced().unwrap().len(), 0);
}
