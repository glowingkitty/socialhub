mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{crypto, decode_json, Request};
use std::{cell::RefCell, collections::BTreeMap, rc::Rc};

#[test]
fn credentials_contacts_isolation_and_password_revision() {
    let s = System::new();
    let mut a = s.user("alice", false);
    let mut b = s.user("bobby", false);
    let marker = "secret imported contact +491234567 Signal";
    let record = a
        .save_record(
            &json!({"name":marker,"signal":"+491234567"}),
            "contact",
            None,
            0,
        )
        .unwrap();
    assert_eq!(a.records("contact").unwrap()[0]["data"]["name"], marker);
    assert_eq!(b.get("/records").unwrap()["records"], json!([]));
    let stored = s
        .json(&format!(
            "SELECT envelope FROM encrypted_records WHERE id='{record}'"
        ))
        .to_string();
    assert!(!stored.contains(marker));
    let bundle = s
        .json(&format!(
            "SELECT bundle FROM accounts WHERE id='{}'",
            id(&a.account)
        ))
        .to_string();
    assert!(!bundle.contains(a.master.as_str().unwrap()));
    let email = a.email.as_str().unwrap().to_string();
    let mut fresh = s.client();
    sign_in(&mut fresh, &email, PASSWORD).unwrap();
    assert!(fresh.master == a.master, "recovery replaced master");
    assert_eq!(
        fresh.records("contact").unwrap()[0]["data"]["signal"],
        "+491234567"
    );
    fresh
        .change_password(&format!("{PASSWORD} updated"))
        .unwrap();
    assert!(fresh.master == a.master);
    assert!(sign_in(&mut a, &email, PASSWORD).is_err());
    sign_in(&mut a, &email, &format!("{PASSWORD} updated")).unwrap();
    let encrypted_vault = a.bundle["encrypted_vault"].clone();
    a.change_password(&format!("{PASSWORD} final")).unwrap();
    fail(fresh.change_password(&format!("{PASSWORD} second")), "409");
    assert_eq!(encrypted_vault, a.bundle["encrypted_vault"]);
}

#[test]
fn independent_post_audiences_inherited_comments_and_constant_grants() {
    let s = System::new();
    let mut a = s.user("alice", true);
    let mut b = s.user("bobby", true);
    let mut j = s.user("james", true);
    let mut e = s.user("elisa", true);
    connect(&mut a, &mut b);
    connect(&mut a, &mut j);
    connect(&mut b, &mut e);
    let parent = id(&a.post("Alice private parent", "met", None).unwrap());
    let reply = id(&b.post("Bob private reply", "met", Some(&parent)).unwrap());
    assert_eq!(post_body(&mut j, &parent)["text"], "Alice private parent");
    // Comments inherit the post's audience (docs/specs/posting.md "Comments"): Bob's comment
    // is sealed for Alice's met audience, so James (Alice's connection, not Bob's) reads it.
    let comments = j.get(&format!("/posts/{parent}/replies")).unwrap()["replies"].clone();
    assert_eq!(comments.as_array().unwrap().len(), 1);
    assert_eq!(comments[0]["body_access"], "available");
    assert_eq!(
        comments[0]["header"]["epoch_id"],
        j.get(&format!("/posts/{parent}")).unwrap()["header"]["epoch_id"]
    );
    assert_eq!(
        j.read_post(&comments[0]).unwrap()["body"]["text"],
        "Bob private reply"
    );
    let page = j.replies_page(&parent, None, 50).unwrap();
    assert_eq!(page["posts"][0]["text"], "Bob private reply");
    assert_eq!(page["posts"][0]["met_author"], true);
    // Elisa (Bob's connection, not Alice's) sees neither the post nor the comment.
    fail(e.get(&format!("/posts/{parent}")), "404");
    fail(e.get(&format!("/posts/{parent}/replies")), "404");
    fail(e.get(&format!("/posts/{reply}")), "404");
    // The audience argument is ignored for comments: it stays the post's.
    let second = id(&b.post("Bob public reply", "public", Some(&parent)).unwrap());
    assert_eq!(post_body(&mut j, &second)["text"], "Bob public reply");
    assert_eq!(
        b.get(&format!("/posts/{second}")).unwrap()["header"]["visibility"],
        "private"
    );
    let root = j.get(&format!("/posts/{parent}")).unwrap();
    let record = b.get(&format!("/posts/{reply}")).unwrap();
    let key = j
        .audience_key(
            root["header"]["epoch_id"].as_str().unwrap(),
            &id(&a.account),
        )
        .unwrap();
    let mut context = record["header"].clone();
    context.as_object_mut().unwrap().remove("payload_digest");
    context.as_object_mut().unwrap().remove("key_digest");
    context["purpose"] = json!("post-key");
    assert!(crypto(
        json!({"key":key,"envelope":record["wrapped_key"],"context":context}),
        "open"
    )
    .is_ok());
    let before = s.count("SELECT count(*) FROM audience_grants");
    for n in 0..12 {
        a.post(&format!("private {n}"), "met", None).unwrap();
    }
    assert_eq!(s.count("SELECT count(*) FROM audience_grants"), before);
    assert_eq!(s.count("SELECT count(*) FROM posts"), 15);
    a.set_close(&id(&j.account), true, true).unwrap();
    let close = id(&a.post("close only", "close", None).unwrap());
    assert_eq!(post_body(&mut j, &close)["text"], "close only");
    // Bob is met but not a close friend: the server cannot tell, so he receives the record,
    // but his packet is a decoy and the body stays closed to him.
    let record = b.get(&format!("/posts/{close}")).unwrap();
    assert!(b
        .read_post(&record)
        .unwrap_err()
        .to_string()
        .contains("not_in_audience"));
}

fn chat_recovery(adapter: &str) {
    let s = System::new();
    let mut a = s.user_adapter("alice", true, adapter);
    let mut b = s.user_adapter("bobby", true, adapter);
    let mut c = s.user_adapter("carol", true, adapter);
    b.publish_device().unwrap();
    c.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account), id(&c.account)]).unwrap();
    assert_eq!(b.sync_chat(&chat).unwrap()["live_state"], "ready");
    assert_eq!(c.sync_chat(&chat).unwrap()["live_state"], "ready");
    a.send_chat(&chat, "hi both, privately").unwrap();
    b.send_chat(&chat, "hello Alice").unwrap();
    c.send_chat(&chat, "hello group").unwrap();
    assert_eq!(
        messages(&mut b, &chat),
        ["hi both, privately", "hello Alice", "hello group"]
    );
    let mut fresh = s.client();
    fresh.adapter = adapter.into();
    sign_in(&mut fresh, b.email.as_str().unwrap(), PASSWORD).unwrap();
    assert_eq!(messages(&mut fresh, &chat).len(), 3);
    fail(
        fresh.send_chat(&chat, "unsafe stale ratchet"),
        "device_enrollment_pending",
    );
    let packets = s
        .json("SELECT coalesce(json_agg(packet),'[]'::json) FROM chat_messages")
        .to_string();
    assert!(!packets.contains("hi both, privately"));
    let manifest = a
        .upload_file(
            b"private attachment contents",
            Some(&chat),
            "chat",
            "private-name.txt",
        )
        .unwrap();
    assert_eq!(
        b.download_file(&manifest).unwrap(),
        b"private attachment contents"
    );
    let object = s.object(manifest["object_id"].as_str().unwrap());
    assert!(!String::from_utf8_lossy(&object).contains("private attachment contents"));
    assert!(!String::from_utf8_lossy(&object).contains("private-name.txt"));
    let mut outsider = s.user("outsider", false);
    fail(outsider.download_file(&manifest), "404");
}
#[test]
fn chat_credential_recovery_openmls() {
    chat_recovery("openmls")
}
#[test]
fn chat_credential_recovery_mls_rs() {
    chat_recovery("mls-rs")
}

#[test]
fn expiry_preserves_persistent_contacts_posts_and_local_history() {
    let s = System::new();
    let mut a = s.user("alice", true);
    let mut b = s.user("bobby", false);
    connect(&mut a, &mut b);
    let contact = a
        .save_record(&json!({"name":"permanent friend"}), "contact", None, 0)
        .unwrap();
    let post = id(&a.post("permanent private post", "met", None).unwrap());
    b.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    a.send_chat(&chat, "expires").unwrap();
    let chat_file = a
        .upload_file(b"temporary", Some(&chat), "chat", "file")
        .unwrap();
    let contact_file = a
        .upload_file(b"permanent", None, "contact", "file")
        .unwrap();
    s.sql(&format!("UPDATE chat_messages SET expires_at=now()-interval '1 second'; UPDATE attachments SET expires_at=now()-interval '1 second' WHERE id='{}'",chat_file["object_id"].as_str().unwrap()));
    assert_eq!(s.maintain()["expired_objects"], 1);
    assert_eq!(s.maintain()["expired_objects"], 0);
    assert_eq!(messages(&mut a, &chat), ["expires"]);
    assert_eq!(s.count("SELECT count(*) FROM chat_messages"), 0);
    assert_eq!(a.records("contact").unwrap()[0]["id"], contact);
    assert_eq!(post_body(&mut a, &post)["text"], "permanent private post");
    assert_eq!(a.download_file(&contact_file).unwrap(), b"permanent");
    fail(a.download_file(&chat_file), "410");
}
fn membership(adapter: &str) {
    let s = System::new();
    let mut a = s.user_adapter("alice", true, adapter);
    let mut b = s.user_adapter("bobby", true, adapter);
    let mut c = s.user_adapter("carol", true, adapter);
    b.publish_device().unwrap();
    c.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&chat).unwrap();
    a.send_chat(&chat, "before Carol joins").unwrap();
    a.change_chat_members(&chat, &id(&c.account), false, None)
        .unwrap();
    c.sync_chat(&chat).unwrap();
    assert!(messages(&mut c, &chat).is_empty());
    a.send_chat(&chat, "after Carol joins").unwrap();
    assert_eq!(messages(&mut c, &chat), ["after Carol joins"]);
    // The original membership must still allow an existing participant to add a device
    // after their subscription lapses, even if the pair never established a connection.
    s.sql(&format!(
        "UPDATE accounts SET plan='free' WHERE id='{}'",
        id(&b.account)
    ));
    let mut fresh = s.client();
    fresh.adapter = adapter.into();
    sign_in(&mut fresh, b.email.as_str().unwrap(), PASSWORD).unwrap();
    fresh.publish_device().unwrap();
    a.change_chat_members(&chat, &id(&b.account), false, Some(&fresh.device_id))
        .unwrap();
    assert_eq!(fresh.sync_chat(&chat).unwrap()["live_state"], "ready");
    fresh.send_chat(&chat, "new Bob device").unwrap();
    b.sync_chat(&chat).unwrap();
    assert_eq!(messages(&mut b, &chat).last().unwrap(), "new Bob device");
    a.change_chat_members(&chat, &id(&c.account), true, None)
        .unwrap();
    a.send_chat(&chat, "after Carol removal").unwrap();
    fail(c.history(&chat), "404");
    assert_eq!(s.count("SELECT count(*) FROM audience_grants"), 0);
}
#[test]
fn membership_devices_openmls() {
    membership("openmls")
}
#[test]
fn membership_devices_mls_rs() {
    membership("mls-rs")
}

#[test]
fn history_admission_rotation_and_free_entitlements() {
    let s = System::new();
    let mut a = s.user("alice", true);
    let mut b = s.user("bobby", false);
    let mut j = s.user("james", false);
    connect(&mut a, &mut b);
    let old = id(&a.post("old audience", "met", None).unwrap());
    put(&mut a, "/me/history", json!({"share_met_history":false})).unwrap();
    connect(&mut a, &mut j);
    fail(j.get(&format!("/posts/{old}")), "404");
    let new = id(&a.post("new audience", "met", None).unwrap());
    assert_eq!(post_body(&mut j, &new)["text"], "new audience");
    assert_eq!(post_body(&mut b, &old)["text"], "old audience");
    // Posting is open to every signed-up account (free too); guests cannot post.
    b.post("free accounts may publish", "public", None).unwrap();
    delete(&mut a, &format!("/connections/{}", id(&b.account))).unwrap();
    let future = id(&a.post("after disconnect", "met", None).unwrap());
    fail(b.get(&format!("/posts/{future}")), "404");
    assert_eq!(post_body(&mut j, &future)["text"], "after disconnect");
}
fn owner_recovery(adapter: &str) {
    let s = System::new();
    let mut a = s.user_adapter("alice", true, adapter);
    let mut b = s.user_adapter("bobby", true, adapter);
    b.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&chat).unwrap();
    a.send_chat(&chat, "before owner loses devices").unwrap();
    let mut fresh = s.client();
    fresh.adapter = adapter.into();
    sign_in(&mut fresh, a.email.as_str().unwrap(), PASSWORD).unwrap();
    assert_eq!(messages(&mut fresh, &chat), ["before owner loses devices"]);
    assert_eq!(
        fresh.recover_chat(&chat).unwrap()["previous_archives_preserved"],
        true
    );
    assert_eq!(b.sync_chat(&chat).unwrap()["live_state"], "ready");
    fresh
        .send_chat(&chat, "after owner credential recovery")
        .unwrap();
    b.send_chat(&chat, "peer continues in new group").unwrap();
    assert_eq!(messages(&mut fresh, &chat).len(), 3);
}
#[test]
fn owner_recovery_openmls() {
    owner_recovery("openmls")
}
#[test]
fn owner_recovery_mls_rs() {
    owner_recovery("mls-rs")
}

#[test]
fn pairing_explicit_approval_recipient_binding_and_claim() {
    let s = System::new();
    let mut a = s.user("alice", false);
    let mut unapproved = s.client();
    let keys = crypto(json!({}), "receiving_keypair").unwrap();
    let pair = unapproved
        .post_json(
            "/pairing",
            json!({"receiving_public_key":keys["public_key"]}),
        )
        .unwrap();
    let path = format!("/pairing/{}", id(&pair));
    let mut headers = BTreeMap::from([("X-Pair-Token".into(), field(&pair, "poll_token"))]);
    let poll = |client: &mut Sdk, headers: BTreeMap<String, String>| {
        client.request(Request {
            method: "GET".into(),
            path: path.clone(),
            headers,
            ..Default::default()
        })
    };
    assert_eq!(
        poll(&mut unapproved, headers.clone())
            .unwrap()
            .json
            .unwrap()["state"],
        "pending"
    );
    headers.insert("X-Pair-Token".into(), "wrong".into());
    fail(poll(&mut unapproved, headers.clone()), "404");
    headers.insert("X-Pair-Token".into(), field(&pair, "poll_token"));
    a.approve_pairing(&id(&pair), keys["public_key"].as_str().unwrap())
        .unwrap();
    let response = poll(&mut unapproved, headers.clone())
        .unwrap()
        .json
        .unwrap();
    assert_eq!(
        poll(&mut unapproved, headers.clone())
            .unwrap()
            .json
            .unwrap(),
        response
    );
    let context = json!({"purpose":"device-pair-approval","pair_id":pair["id"],"account_id":a.account["id"],"receiving_public_key":keys["public_key"]});
    crypto(json!({"public_key":a.bundle["signing_public_key"],"message":response["packet"]["message"],"signature":response["packet"]["signature"]}),"verify").unwrap();
    let opened=crypto(json!({"private_key":keys["private_key"],"grant":response["packet"]["message"]["envelope"],"context":context}),"grant_open").unwrap();
    let payload = decode_json(&opened["key"]).unwrap();
    assert!(payload["master"] == a.master);
    assert!(payload.get("token").is_none() && payload.get("state").is_none());
    let stored = s
        .json(&format!(
            "SELECT approved_packet FROM device_pairs WHERE id='{}'",
            id(&pair)
        ))
        .to_string();
    assert!(!stored.contains(a.master.as_str().unwrap()));
    unapproved
        .unlock(&payload["bundle"], None, Some(&payload["master"]))
        .unwrap();
    assert!(unapproved.vault == a.vault);
    unapproved
        .request(Request {
            method: "POST".into(),
            path: format!("{path}/complete"),
            headers: headers.clone(),
            ..Default::default()
        })
        .unwrap();
    fail(poll(&mut unapproved, headers), "404");
}

#[test]
fn challenge_replay_record_compare_swap_and_owner_isolation() {
    let s = System::new();
    let mut a = s.user("alice", false);
    let mut b = s.user("bobby", false);
    let response = a
        .post_json(
            "/auth/challenge",
            json!({"email":a.email,"auth_public_key":a.bundle["auth_public_key"]}),
        )
        .unwrap();
    let payload = json!({"challenge_id":response["challenge"]["challenge_id"],"signature":a.sign(&response["challenge"],true).unwrap()});
    a.post_json("/auth/finish", payload.clone()).unwrap();
    fail(a.post_json("/auth/finish", payload), "401");
    let record = a
        .save_record(&json!({"name":"one"}), "contact", None, 0)
        .unwrap();
    a.save_record(&json!({"name":"two"}), "contact", Some(&record), 1)
        .unwrap();
    fail(
        a.save_record(&json!({"name":"stale"}), "contact", Some(&record), 1),
        "409",
    );
    assert_eq!(a.records("contact").unwrap()[0]["data"]["name"], "two");
    fail(b.get(&format!("/posts/{record}")), "404");
}
#[test]
fn malformed_inputs_fail_without_echoing_secrets_or_replacing_keys() {
    let s = System::new();
    let mut a = s.user("alice", true);
    for value in [Value::Null, json!({}), json!([]), json!(true), json!(123)] {
        let response=s.request("POST","/connections/request",a.token.as_str(),json!({"message":{"v":1,"purpose":"met-request","request_id":value,"sender_id":a.account["id"],"recipient_id":socialhub_client_core::uid(),"recipient_key":a.bundle["receiving_public_key"]},"signature":a.sign(&json!({"test":1}),false).unwrap()}));
        assert!([403, 422].contains(&response.status().as_u16()));
    }
    let response = s.request(
        "POST",
        "/auth/signup",
        None,
        json!({"code":"do not echo this invalid value"}),
    );
    assert_eq!(response.status().as_u16(), 422);
    assert!(!response.text().unwrap().contains("do not echo"));
    let mut bundle = a.bundle.clone();
    bundle["master_wrapper"] = json!([]);
    let revision = a.revision.clone();
    fail(
        put(
            &mut a,
            "/me/bundle",
            json!({"expected_revision":revision,"bundle":bundle,"signature":"bad"}),
        ),
        "422",
    );
}
#[test]
fn production_moderation_gate_and_event_entitlements() {
    let s = System::new();
    s.seed_space();
    let mut a = s.user("alice", true);
    let mut b = s.user("bobby", false);
    let fixture = id(&a.post("fixture public post", "public", None).unwrap());
    assert_eq!(
        a.get(&format!("/posts/{fixture}")).unwrap()["payload"]["text"],
        "fixture public post"
    );
    let start = chrono::Utc::now() + chrono::Duration::days(1);
    let event = id(&a.item_write("event",json!({"title":"A walk","text":"Public meetup","starts_at":start.to_rfc3339(),"ends_at":(start+chrono::Duration::hours(1)).to_rfc3339(),"timezone":"UTC","place":{"space_id":SPACE,"address":"Tiergarten, Berlin"}}),"public",&[],None).unwrap());
    assert_eq!(b.get("/events").unwrap()["events"][0]["id"], event);
    // Like posting, answering is open to every signed-up account (free too).
    b.rsvp(&event, "going").unwrap();
    a.rsvp(&event, "going").unwrap();
    // The same real database, with production policy and no development entitlement endpoint.
    let mut settings = s.state.settings.clone();
    settings.development = false;
    settings.allow_development_fixtures = false;
    s.sql(&format!(
        "UPDATE accounts SET profile_status='validated' WHERE id='{}'",
        id(&a.account)
    ));
    // Build the production-policy router directly: credentials are the isolated dev fixture.
    let mut state = s.state.clone();
    state.settings = settings;
    let (base, stop, server) = s.runtime.block_on(async {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let base = format!("http://localhost:{}", listener.local_addr().unwrap().port());
        let (stop, rx) = tokio::sync::oneshot::channel();
        let server = tokio::spawn(async move {
            axum::serve(listener, socialhub_server::app(state))
                .with_graceful_shutdown(async {
                    let _ = rx.await;
                })
                .await
                .unwrap();
        });
        (base, stop, server)
    });
    // The same device on the production-policy server (production releases key material to a
    // new device only by passkey, authenticator or pairing, not by an email code alone).
    let mut prod = socialhub_client_core::Client::new(&base, Http::new(&base)).unwrap();
    prod.token = a.token.clone();
    prod.account = a.account.clone();
    prod.bundle = a.bundle.clone();
    prod.master = a.master.clone();
    prod.vault = a.vault.clone();
    prod.revision = a.revision.clone();
    prod.email = a.email.clone();
    prod.device_id = a.device_id.clone();
    prod.state = a.state.clone();
    prod.adapter = a.adapter.clone();
    fail(prod.post_json("/development/entitlement", json!({})), "404");
    let result = prod
        .post("await a real safety processor", "public", None)
        .unwrap();
    // No moderation provider configured: held for a person, never published unchecked. Only
    // its author can open it (with its state); everyone else gets nothing.
    assert_eq!(result["status"], "held");
    assert_eq!(
        prod.get(&format!("/posts/{}", id(&result))).unwrap()["status"],
        "held"
    );
    fail(b.get(&format!("/posts/{}", id(&result))), "404");
    let _ = stop.send(());
    s.runtime.block_on(server).unwrap();
}

#[test]
fn lost_ack_restarts_from_private_encrypted_journal_without_duplicate() {
    use socialhub_client_core::native::SessionStore;
    let s = System::new();
    let mut a = s.user("alice", true);
    let mut b = s.user("bobby", true);
    b.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&chat).unwrap();
    let path = s.local_path("alice.json");
    let guard = SessionStore::new(&path).locked().unwrap();
    guard.attach(&mut a);
    guard.save(&a).unwrap();
    let master = a.master.clone();
    let token = a.token.clone();
    let mut faulty = socialhub_client_core::Client::from_record(
        &a.encrypted_record().unwrap(),
        PASSWORD,
        FaultHttp {
            inner: Http::new(&s.base),
            lose_message: true,
        },
    )
    .unwrap();
    guard.attach(&mut faulty);
    fail(
        faulty.send_chat(&chat, "crash safe private text"),
        "simulated_lost_ack",
    );
    let raw = std::fs::read_to_string(&path).unwrap();
    for secret in [
        "crash safe private text",
        master.as_str().unwrap(),
        token.as_str().unwrap(),
        "outbox",
    ] {
        assert!(!raw.contains(secret));
    }
    // The recipient durably applied the first packet. Simulate relay cleanup before the
    // sender can retry its lost response.
    b.sync_chat(&chat).unwrap();
    s.sql(&format!(
        "DELETE FROM chat_messages WHERE conversation_id='{chat}' AND kind='application'"
    ));
    drop(faulty);
    drop(a);
    let mut restored = guard
        .load_with_transport(PASSWORD, Http::new(&s.base))
        .unwrap();
    assert_eq!(restored.retry_outbox().unwrap()["duplicate"], true);
    assert!(restored.state["outbox"].is_null());
    restored.send_chat(&chat, "second, after restart").unwrap();
    assert_eq!(
        messages(&mut b, &chat),
        ["crash safe private text", "second, after restart"]
    );
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        assert_eq!(
            std::fs::metadata(path).unwrap().permissions().mode() & 0o777,
            0o600
        );
    }
}

struct FaultHttp {
    inner: Http,
    lose_message: bool,
}
impl socialhub_client_core::Transport for FaultHttp {
    fn request(&mut self, request: Request) -> anyhow::Result<socialhub_client_core::Response> {
        let message = request.method == "POST" && request.path.ends_with("/messages");
        let result = socialhub_client_core::Transport::request(&mut self.inner, request)?;
        if message && self.lose_message {
            self.lose_message = false;
            anyhow::bail!("simulated_lost_ack");
        }
        Ok(result)
    }
}

struct RaceHttp {
    inner: Http,
    action: Option<Box<dyn FnOnce() -> anyhow::Result<()>>>,
    packets: Rc<RefCell<Vec<Value>>>,
}
impl socialhub_client_core::Transport for RaceHttp {
    fn request(&mut self, request: Request) -> anyhow::Result<socialhub_client_core::Response> {
        if request.method == "POST" && request.path.ends_with("/messages") {
            self.packets
                .borrow_mut()
                .push(request.json.clone().unwrap());
            if let Some(action) = self.action.take() {
                action()?;
            }
        }
        socialhub_client_core::Transport::request(&mut self.inner, request)
    }
}
#[test]
fn concurrent_messages_rebase_sequence_without_reencrypting_or_skipping() {
    let s = System::new();
    let mut a = s.user("alice", true);
    let mut b = s.user("bobby", true);
    b.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&chat).unwrap();
    let bob = Rc::new(RefCell::new(b));
    let copy = bob.clone();
    let conversation = chat.clone();
    let packets = Rc::new(RefCell::new(vec![]));
    let mut racing = socialhub_client_core::Client::from_record(
        &a.encrypted_record().unwrap(),
        PASSWORD,
        RaceHttp {
            inner: Http::new(&s.base),
            action: Some(Box::new(move || {
                copy.borrow_mut()
                    .send_chat(&conversation, "concurrent Bob message")?;
                Ok(())
            })),
            packets: packets.clone(),
        },
    )
    .unwrap();
    racing.send_chat(&chat, "concurrent Alice message").unwrap();
    assert!(packets.borrow().len() >= 2);
    assert_eq!(
        packets.borrow()[0]["packet"],
        packets.borrow()[1]["packet"],
        "same epoch sequence retry changed ciphertext"
    );
    racing.sync_chat(&chat).unwrap();
    bob.borrow_mut().sync_chat(&chat).unwrap();
    assert_eq!(racing.history(&chat).unwrap().as_array().unwrap().len(), 2);
    bob.borrow_mut()
        .send_chat(&chat, "subsequent Bob message")
        .unwrap();
    assert_eq!(racing.history(&chat).unwrap().as_array().unwrap().len(), 3);
}
#[test]
fn pending_message_survives_membership_epoch_change() {
    let s = System::new();
    let mut a = s.user("alice", true);
    let mut b = s.user("bobby", true);
    let mut c = s.user("carol", true);
    b.publish_device().unwrap();
    c.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&chat).unwrap();
    let conversation = chat.clone();
    let carol = id(&c.account);
    let packets = Rc::new(RefCell::new(vec![]));
    let mut racing = socialhub_client_core::Client::from_record(
        &b.encrypted_record().unwrap(),
        PASSWORD,
        RaceHttp {
            inner: Http::new(&s.base),
            action: Some(Box::new(move || {
                a.change_chat_members(&conversation, &carol, false, None)?;
                Ok(())
            })),
            packets,
        },
    )
    .unwrap();
    racing
        .send_chat(&chat, "message queued while Carol joined")
        .unwrap();
    assert_eq!(
        messages(&mut c, &chat),
        ["message queued while Carol joined"]
    );
    assert!(racing.state["outbox"].is_null());
}
#[test]
fn expired_session_renews_without_replacing_device_or_ratchet() {
    let s = System::new();
    let mut a = s.user("alice", true);
    let mut b = s.user("bobby", true);
    b.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&chat).unwrap();
    let device = a.device_id.clone();
    let group = a.state["groups"][&chat].clone();
    s.sql(&format!(
        "UPDATE login_sessions SET expires_at=now()-interval '1 second' WHERE account_id='{}'",
        id(&a.account)
    ));
    a.refresh_session().unwrap();
    assert_eq!(a.device_id, device);
    assert_eq!(a.state["groups"][&chat], group);
    a.send_chat(&chat, "after auth renewal").unwrap();
    assert_eq!(messages(&mut b, &chat), ["after auth renewal"]);
}
#[test]
fn owner_only_history_relay_idempotent_expiring_and_excludes_live_ratchets() {
    let s = System::new();
    let mut a = s.user("alice", true);
    let mut b = s.user("bobby", true);
    b.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&chat).unwrap();
    a.send_chat(&chat, "old locally retained message").unwrap();
    assert_eq!(messages(&mut a, &chat), ["old locally retained message"]);
    s.sql("UPDATE chat_messages SET expires_at=now()-interval '1 second'");
    s.maintain();
    let mut fresh = s.client();
    sign_in(&mut fresh, a.email.as_str().unwrap(), PASSWORD).unwrap();
    assert!(messages(&mut fresh, &chat).is_empty());
    let transfer = a.export_history(&chat).unwrap();
    assert!(!transfer
        .to_string()
        .contains("old locally retained message"));
    assert_eq!(
        fresh.import_history(&transfer).unwrap()["imported_messages"],
        1
    );
    assert_eq!(
        fresh.import_history(&transfer).unwrap()["imported_messages"],
        1
    );
    assert_eq!(
        messages(&mut fresh, &chat),
        ["old locally retained message"]
    );
    assert!(fresh.state["groups"].get(&chat).is_none());
    fail(b.import_history(&transfer), "wrong_transfer_owner");
    s.sql(
        "UPDATE attachments SET expires_at=now()-interval '1 second' WHERE purpose='history_relay'",
    );
    s.maintain();
    fail(fresh.import_history(&transfer), "410");
}
#[test]
fn daily_quota_retains_encrypted_pending_operation() {
    let s = System::new();
    let mut a = s.user("alice", false);
    let mut b = s.user("bobby", false);
    connect(&mut a, &mut b);
    b.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&chat).unwrap();
    let first = id(&a.send_chat(&chat, "first").unwrap());
    s.sql(&format!("DELETE FROM chat_messages WHERE id='{first}'"));
    // The deleted packet must still count toward today's allowance.
    let sender = id(&a.account);
    let trigger = Rc::new(RefCell::new(false));
    let once = trigger.clone();
    let pool = s.state.pool.clone();
    let runtime = s.runtime.handle().clone();
    let action = Box::new(move || {
        runtime.block_on(async {sqlx::query("INSERT INTO chat_send_log(id,conversation_id,sequence,sender_id,kind,request_hash,created_at) SELECT gen_random_uuid()::text,conversation_id,n,$1,kind,'fixture',now() FROM chat_send_log CROSS JOIN generate_series(100,148) n WHERE kind='application' LIMIT 49").bind(sender).execute(&pool).await})?;
        *once.borrow_mut() = true;
        Ok(())
    });
    let mut quota = socialhub_client_core::Client::from_record(
        &a.encrypted_record().unwrap(),
        PASSWORD,
        RaceHttp {
            inner: Http::new(&s.base),
            action: Some(action),
            packets: Rc::new(RefCell::new(vec![])),
        },
    )
    .unwrap();
    fail(
        quota.send_chat(&chat, "pending at limit"),
        "daily_message_limit",
    );
    assert!(*trigger.borrow());
    assert!(!quota.state["outbox"].is_null());
    assert!(!quota
        .encrypted_record()
        .unwrap()
        .to_string()
        .contains("pending at limit"));
}
#[test]
fn cache_outage_preserves_authoritative_records_and_retryable_notifications() {
    let s = System::configured(|settings| settings.redis_url = "redis://127.0.0.1:1/0".into());
    let mut a = s.user("alice", false);
    a.save_record(
        &json!({"name":"safe while cache absent"}),
        "contact",
        None,
        0,
    )
    .unwrap();
    let mut fresh = s.client();
    sign_in(&mut fresh, a.email.as_str().unwrap(), PASSWORD).unwrap();
    assert_eq!(
        fresh.records("contact").unwrap()[0]["data"]["name"],
        "safe while cache absent"
    );
    s.sql("INSERT INTO outbox(topic,object_id) VALUES ('test','fixture')");
    assert_eq!(s.maintain()["notifications"], 0);
    assert_eq!(
        s.count("SELECT count(*) FROM outbox WHERE delivered_at IS NULL"),
        1
    );
}

#[test]
fn hundred_readers_thousand_posts_constant_grants_and_batched_feed() {
    let s = System::new();
    let mut a = s.user("alice", true);
    let mut reader = s.user("reader", false);
    connect(&mut a, &mut reader);
    for n in 0..99 {
        let account = socialhub_client_core::uid();
        let request = socialhub_client_core::uid();
        let receiving = crypto(json!({}), "receiving_keypair").unwrap();
        let signing = crypto(json!({}), "signing_keypair").unwrap();
        s.runtime.block_on(async {
            sqlx::query("INSERT INTO accounts(id,email,username,bundle,auth_public_key,signing_public_key,receiving_public_key)VALUES($1,$2,$3,'{}',$4,$4,$5)").bind(&account).bind(format!("fixture{n}@example.test")).bind(format!("fixture{n}")).bind(signing["public_key"].as_str().unwrap()).bind(receiving["public_key"].as_str().unwrap()).execute(&s.state.pool).await.unwrap();
            sqlx::query("INSERT INTO connection_requests(id,sender_id,recipient_id,state,signed_request,signed_acceptance)VALUES($1,$2,$3,'accepted','{}','{}')").bind(&request).bind(id(&a.account)).bind(&account).execute(&s.state.pool).await.unwrap();
            sqlx::query("INSERT INTO connections(owner_id,peer_id,active,request_id,min_met_version,min_close_version)VALUES($1,$2,true,$3,1,1)").bind(id(&a.account)).bind(&account).bind(&request).execute(&s.state.pool).await.unwrap();
        });
    }
    a.share_audiences().unwrap();
    let mut timings = vec![];
    for n in 0..1000 {
        let start = std::time::Instant::now();
        a.post(&format!("scaling private post {n}"), "met", None)
            .unwrap();
        timings.push(start.elapsed().as_secs_f64() * 1000.0);
    }
    // One met and one (decoy or real) close-friends packet per reader, independent of posts.
    // Plus 2: the first versions were all hybrid (one PQ reader), so adding the 99 fixture
    // readers without a PQ identity rotated each kind once instead of adding X25519 grants to
    // them (docs/reports/post-quantum.md §4.9); the first reader keeps those 2 old grants.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM audience_grants WHERE recipient_id<>'{}'",
            id(&a.account)
        )),
        202
    );
    assert_eq!(
        s.count("SELECT count(*) FROM audience_grants g JOIN posts p ON p.epoch_id=g.epoch_id"),
        100000
    );
    assert_eq!(s.count("SELECT count(*) FROM posts"), 1000);
    let start = std::time::Instant::now();
    let page = reader.query("/feed", "limit", "100").unwrap();
    let elapsed = start.elapsed().as_secs_f64() * 1000.0;
    assert_eq!(page["posts"].as_array().unwrap().len(), 100);
    reader.transport.seen.clear();
    reader.prefetch_audiences(&page["posts"]).unwrap();
    assert_eq!(reader.transport.seen, ["/audiences/grants"]);
    for post in page["posts"].as_array().unwrap() {
        assert!(reader.read_post(post).unwrap()["body"]["text"]
            .as_str()
            .unwrap()
            .starts_with("scaling private post"));
    }
    timings.sort_by(f64::total_cmp);
    let result = json!({"readers":100,"posts":1000,"physical_grants":100,"feed_posts":100,"audience_batch_requests":1,"feed_ms":elapsed,"publish_ms":{"p50":timings[499],"p95":timings[949],"p99":timings[989]},"environment":"local Rust/Axum/native Rust SDK, PostgreSQL16/Garage; sequential fixture, not concurrent capacity proof"});
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../.local/rust-migration/scaling.json");
    std::fs::create_dir_all(path.parent().unwrap()).unwrap();
    std::fs::write(path, serde_json::to_vec_pretty(&result).unwrap()).unwrap();
}
