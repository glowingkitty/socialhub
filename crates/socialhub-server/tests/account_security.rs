//! Account security (docs/specs/account-security.md), through the ops the web and Apple apps
//! send: the device list, signing out one device and all others, the device gate, security
//! alerts and their rate limit, re-authentication for credential changes, and the recovery key
//! that is replaced after use.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;

fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    core.call(op, &args, None)
        .unwrap_or_else(|e| panic!("{op}: {e:#}"))
}
fn err(core: &mut AppleCore, op: &str, args: Value) -> String {
    match core.call(op, &args, None) {
        Ok(v) => panic!("{op} should fail, got {v}"),
        Err(e) => format!("{e:#}"),
    }
}

fn code_for(core: &mut AppleCore, address: &str) -> (String, String) {
    let sent = ok(core, "email_code", json!({"email":address}));
    let id = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&id);
    (id, code)
}

fn signup(s: &System, name: &str, platform: &str) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    ok(&mut core, "device_platform", json!({"platform":platform}));
    let address = email(s, name);
    let (id, code) = code_for(&mut core, &address);
    ok(
        &mut core,
        "signup",
        json!({"email":address,"username":name,"password":PASSWORD,"verification_id":id,"code":code}),
    );
    core
}

/// A new device signs in with the password and an email code (a strong sign-in).
fn login(s: &System, name: &str, platform: &str) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    ok(&mut core, "device_platform", json!({"platform":platform}));
    let address = email(s, name);
    let (id, code) = code_for(&mut core, &address);
    ok(
        &mut core,
        "login",
        json!({"email":address,"password":PASSWORD,"verification_id":id,"code":code}),
    );
    core
}

fn devices(core: &mut AppleCore) -> Vec<Value> {
    ok(core, "security_devices", json!({}))["devices"]
        .as_array()
        .unwrap()
        .clone()
}

fn current(list: &[Value]) -> String {
    let mine: Vec<&Value> = list.iter().filter(|d| d["current"] == true).collect();
    assert_eq!(mine.len(), 1, "{list:?}");
    mine[0]["id"].as_str().unwrap().to_owned()
}

fn account_id(s: &System, name: &str) -> String {
    s.json(&format!(
        "SELECT to_json(id) FROM accounts WHERE username='{name}'"
    ))
    .as_str()
    .unwrap()
    .to_owned()
}

fn events(s: &System, account: &str, kind: &str) -> (i64, i64) {
    (
        s.count(&format!(
            "SELECT count(*) FROM security_events WHERE account_id='{account}' AND kind='{kind}'"
        )),
        s.count(&format!(
            "SELECT count(*) FROM security_events WHERE account_id='{account}' AND kind='{kind}' AND notified"
        )),
    )
}

/// The alert email of the newest notified event of `kind` (development mailbox).
fn alert_mail(s: &System, account: &str, kind: &str) -> Value {
    let id = s.count(&format!(
        "SELECT max(id) FROM security_events WHERE account_id='{account}' AND kind='{kind}' AND notified"
    ));
    let path = [
        std::path::PathBuf::from("../../.local/development-mailbox"),
        std::path::PathBuf::from(".local/development-mailbox"),
    ]
    .into_iter()
    .map(|p| p.join(format!("security-{account}-{id}")))
    .find(|p| p.is_file())
    .expect("security alert in the development mailbox");
    serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap()
}

/// Make the session forget any recent re-authentication (as if 10 minutes had passed).
fn age_reauth(s: &System, account: &str) {
    s.sql(&format!(
        "UPDATE login_sessions SET reauth_until=NULL WHERE account_id='{account}';
         UPDATE account_devices SET reauth_until=NULL WHERE account_id='{account}'"
    ));
}

#[test]
fn devices_are_listed_and_signed_out_one_by_one_or_all_at_once() {
    let s = System::new();
    let mut phone = signup(&s, "sec_devices", "iphone");
    let account = account_id(&s, "sec_devices");
    let mut laptop = login(&s, "sec_devices", "mac");
    let mut browser = login(&s, "sec_devices", "web");

    let list = devices(&mut phone);
    assert_eq!(list.len(), 3, "{list:?}");
    let labels: Vec<&str> = list.iter().map(|d| d["label"].as_str().unwrap()).collect();
    assert!(
        labels.contains(&"iPhone") && labels.contains(&"Mac"),
        "{labels:?}"
    );
    assert!(
        labels.iter().any(|l| l.starts_with("Browser")),
        "{labels:?}"
    );
    for device in &list {
        // Only what the spec lists: no IP, location or user agent.
        let mut keys: Vec<&String> = device.as_object().unwrap().keys().collect();
        keys.sort();
        assert_eq!(
            keys,
            [
                "created_at",
                "current",
                "id",
                "label",
                "last_seen_at",
                "platform"
            ]
        );
    }
    let phone_id = current(&list);
    let laptop_id = current(&devices(&mut laptop));
    let browser_id = current(&devices(&mut browser));
    assert_ne!(phone_id, laptop_id);
    // Nothing in the device table can identify a network or browser.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM account_devices WHERE account_id='{account}' AND platform NOT IN ('iphone','mac') AND platform NOT LIKE 'web/%'"
        )),
        0
    );

    // Two sign-ins with email codes: both recorded, one alert (the same kind waits 10 minutes).
    assert_eq!(events(&s, &account, "key_release"), (2, 1));
    let mail = alert_mail(&s, &account, "key_release");
    let body = mail["body"].as_str().unwrap();
    assert!(body.starts_with("New device signed in\n\nMac, "), "{body}");
    assert!(
        body.contains("UTC\nSigned in with an email code.\n")
            && body.contains("/?settings=security"),
        "{body}"
    );
    assert_eq!(mail["subject"], "SocialHub: security alert");
    // The key-release alert covers the device that followed it.
    assert_eq!(events(&s, &account, "new_device").1, 0);

    // The current device can't sign itself out here (that is Log out).
    assert!(err(
        &mut phone,
        "security_device_sign_out",
        json!({"id":phone_id})
    )
    .contains("current_device"));
    // Sign out the laptop: its session ends, and it can't come back with its keys alone.
    assert_eq!(
        ok(
            &mut phone,
            "security_device_sign_out",
            json!({"id":laptop_id})
        )["signed_out"],
        1
    );
    let gone = err(&mut laptop, "me", json!({}));
    assert!(gone.contains("device_signed_out"), "{gone}");
    // The core forgot the identity; the app clears the device and shows sign-in.
    assert_eq!(ok(&mut laptop, "status", json!({}))["signed_in"], false);
    let list = devices(&mut phone);
    assert_eq!(list.len(), 2);
    assert!(list.iter().all(|d| d["id"] != laptop_id.as_str()));

    // Sign out of all other devices.
    assert_eq!(
        ok(&mut phone, "security_sign_out_others", json!({}))["signed_out"],
        1
    );
    assert!(err(&mut browser, "me", json!({})).contains("device_signed_out"));
    let list = devices(&mut phone);
    assert_eq!(list.len(), 1);
    assert_eq!(list[0]["id"], phone_id.as_str());
    assert!(err(
        &mut phone,
        "security_device_sign_out",
        json!({"id":browser_id})
    )
    .contains("unavailable"));

    // The phone keeps renewing its daily session with its keys.
    s.sql(&format!(
        "UPDATE login_sessions SET expires_at=now()-interval '1 minute' WHERE account_id='{account}'"
    ));
    assert_eq!(devices(&mut phone).len(), 1);

    // A strong sign-in (email code) brings a device in again, and it is listed.
    let mut again = login(&s, "sec_devices", "ipad");
    assert_eq!(devices(&mut again).len(), 2);
    assert!(devices(&mut phone)
        .iter()
        .any(|d| d["label"] == "iPad" && d["current"] == false));
}

#[test]
fn after_a_remote_sign_out_copied_keys_alone_cannot_sign_in() {
    let s = System::new();
    let mut owner = s.user("sec_gate", true);
    let account = id(&owner.account);
    let address = email(&s, "sec_gate");
    // Before any remote sign-out an older client without a device record still renews.
    let mut thief = s.client();
    let record = owner.encrypted_record().unwrap();
    let mut copied = socialhub_client_core::Client::restore(
        &record,
        None,
        Some(&owner.master),
        Http::new(&s.base),
    )
    .unwrap();
    copied.state["session_device"] = json!("copied-device-secret-0123456789abcdefghijklmn");
    copied.token = Value::Null;
    copied.refresh_session().unwrap();
    assert_eq!(events(&s, &account, "new_device").1, 1);
    let thief_device = s.json(&format!(
        "SELECT to_json(id) FROM account_devices WHERE account_id='{account}' ORDER BY created_at DESC LIMIT 1"
    ));

    // The owner signs out every other device.
    let mut other = s.client();
    sign_in(&mut other, &address, PASSWORD).unwrap();
    owner.security_devices().unwrap();
    owner.sign_out_other_devices().unwrap();
    // The signed-out copy can't renew, and a fresh secret on the same keys can't either.
    copied.token = Value::Null;
    fail(copied.refresh_session(), "device_signed_out");
    copied.state["session_device"] = json!("another-device-secret-0123456789abcdefghijklm");
    fail(copied.refresh_session(), "device_verification_required");
    assert!(s
        .json(&format!(
            "SELECT to_json(signed_out_at IS NOT NULL) FROM account_devices WHERE id='{}'",
            thief_device.as_str().unwrap()
        ))
        .as_bool()
        .unwrap());
    // The owner's own device renews; an email-code sign-in still works for a real new device.
    owner.token = Value::Null;
    owner.refresh_session().unwrap();
    sign_in(&mut thief, &address, PASSWORD).unwrap();
}

#[test]
fn credential_changes_need_a_recent_reauthentication() {
    let s = System::new();
    let mut core = signup(&s, "sec_reauth", "iphone");
    let account = account_id(&s, "sec_reauth");
    // Right after signup the device counts as recently authenticated.
    assert!(ok(&mut core, "security_devices", json!({}))["reauth_until"].is_string());
    age_reauth(&s, &account);
    assert!(ok(&mut core, "security_devices", json!({}))["reauth_until"].is_null());
    for (op, args) in [
        (
            "change_password",
            json!({"password":"a brand new password 2026"}),
        ),
        ("recovery_key_create", json!({})),
        ("passkey_register_options", json!({})),
    ] {
        let e = err(&mut core, op, args);
        assert!(e.contains("reauthentication_required"), "{op}: {e}");
    }
    let options = ok(&mut core, "security_reauth_options", json!({}));
    assert_eq!(options["methods"], json!(["email"]));
    assert_eq!(options["email"], email(&s, "sec_reauth"));
    let sent = ok(&mut core, "security_reauth_email_code", json!({}));
    let id = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&id);
    let wrong = if code == "000000" { "111111" } else { "000000" };
    assert!(err(
        &mut core,
        "security_reauth",
        json!({"method":"email","verification_id":id,"code":wrong})
    )
    .contains("invalid_verification"));
    let done = ok(
        &mut core,
        "security_reauth",
        json!({"method":"email","verification_id":id,"code":code}),
    );
    assert!(done["reauth_until"].is_string());
    // A used code can't confirm again.
    assert!(err(
        &mut core,
        "security_reauth",
        json!({"method":"email","verification_id":id,"code":code})
    )
    .contains("invalid_verification"));

    ok(
        &mut core,
        "change_password",
        json!({"password":"a brand new password 2026"}),
    );
    let key = ok(&mut core, "recovery_key_create", json!({}));
    assert_eq!(key["recovery_key"].as_str().unwrap().len(), 64);
    assert_eq!(
        ok(&mut core, "recovery_status", json!({}))["recovery_key"],
        true
    );
    assert_eq!(events(&s, &account, "password_changed"), (1, 1));
    assert_eq!(events(&s, &account, "recovery_key_changed"), (1, 1));
    let mail = alert_mail(&s, &account, "password_changed");
    assert!(mail["body"]
        .as_str()
        .unwrap()
        .starts_with("Your password was changed\n\niPhone, "));
    // Twice within 10 minutes: recorded, notified once.
    ok(
        &mut core,
        "change_password",
        json!({"password":"another new password 2026"}),
    );
    assert_eq!(events(&s, &account, "password_changed"), (2, 1));
    ok(&mut core, "recovery_key_remove", json!({}));
    assert_eq!(events(&s, &account, "recovery_key_removed"), (1, 1));

    // Once the window passed, a session renewal does not make the device fresh again.
    age_reauth(&s, &account);
    s.sql(&format!(
        "UPDATE login_sessions SET expires_at=now()-interval '1 minute' WHERE account_id='{account}'"
    ));
    assert!(err(&mut core, "recovery_key_create", json!({})).contains("reauthentication_required"));
}

#[test]
fn a_used_recovery_key_is_replaced_and_stops_working() {
    let s = System::new();
    let mut owner = s.user("sec_recover", true);
    let account = id(&owner.account);
    let address = email(&s, "sec_recover");
    let old_key = owner.create_recovery_key().unwrap();

    let mut fresh = s.client();
    let (vid, code) = email_code(&mut fresh, &address);
    let material = fresh.fetch_key_material(&address, &vid, &code).unwrap();
    let recovered = fresh
        .recover_with_key(
            &address,
            &material,
            &old_key,
            "my new password after recovery",
        )
        .unwrap();
    let new_key = recovered["recovery_key"].as_str().unwrap().to_owned();
    assert_eq!(new_key.len(), 64);
    assert_ne!(new_key, old_key);
    assert_eq!(events(&s, &account, "recovery_key_used"), (1, 1));
    assert!(alert_mail(&s, &account, "recovery_key_used")["body"]
        .as_str()
        .unwrap()
        .contains("The old key no longer works."));
    // The password change in the same update raises no separate alert.
    assert_eq!(events(&s, &account, "password_changed").0, 0);

    // The old key no longer opens what the server hands out; the new one does.
    let mut again = s.client();
    let (vid, code) = email_code(&mut again, &address);
    let material = again.fetch_key_material(&address, &vid, &code).unwrap();
    fail(
        again.recover_with_key(&address, &material, &old_key, "yet another password 2026"),
        "wrong_recovery_key",
    );
    let next = again
        .recover_with_key(&address, &material, &new_key, "yet another password 2026")
        .unwrap();
    assert_ne!(next["recovery_key"].as_str().unwrap(), new_key);

    // The server refuses a "recovery" update that keeps the used key.
    let bundle = again.bundle.clone();
    let message = json!({"purpose":"bundle-update","account_id":again.account["id"],"expected_revision":again.revision,"bundle":bundle});
    let body = json!({"expected_revision":again.revision,"bundle":bundle,"signature":again.sign(&message,true).unwrap(),"reason":"recovery"});
    fail(
        put(&mut again, "/me/bundle", body),
        "recovery_key_rotation_required",
    );
}

#[test]
fn the_recovery_key_prompt_is_claimed_once_after_three_sent_messages() {
    let s = System::new();
    let mut alice = s.user("prompt_alice", false);
    let mut bob = s.user("prompt_bob", false);
    assert_eq!(alice.claim_recovery_prompt().unwrap()["show"], false);
    connect(&mut alice, &mut bob);
    alice.publish_device().unwrap();
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    alice.send_chat(&chat, "one").unwrap();
    alice.send_chat(&chat, "two").unwrap();
    assert_eq!(alice.claim_recovery_prompt().unwrap()["show"], false);
    alice.send_chat(&chat, "three").unwrap();
    assert_eq!(alice.claim_recovery_prompt().unwrap()["show"], true);
    assert_eq!(alice.claim_recovery_prompt().unwrap()["show"], false);
    assert_eq!(bob.claim_recovery_prompt().unwrap()["show"], false);
}

/// A new username and a new email address (docs/specs/account-changes.md): the old name is held,
/// the old address gets the note, and contacts, chats, posts and other devices keep working.
#[test]
fn username_and_email_change_without_losing_contacts_chats_or_devices() {
    let s = System::new();
    let mut alice = s.user("rename_old", true);
    let mut bob = s.user("rename_bob", true);
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let chat = alice
        .create_chat(&[bob.account["id"].as_str().unwrap().to_owned()])
        .unwrap();
    bob.sync_chat(&chat).unwrap();
    alice.send_chat(&chat, "before").unwrap();
    let post = id(&alice.post("written as rename_old", "public", None).unwrap());
    let account = alice.account["id"].as_str().unwrap().to_owned();
    let address = email(&s, "rename_old");
    let mut tablet = s.client();
    sign_in(&mut tablet, &address, PASSWORD).unwrap();
    bob.connections_synced().unwrap();

    // The username.
    fail(alice.change_username("rename_bob"), "username_taken");
    let changed = alice.change_username("rename_new").unwrap();
    assert_eq!(changed["account"]["username"], "rename_new");
    fail(
        alice.change_username("rename_newer"),
        "username_changed_recently",
    );
    // Nobody else gets the old name, and it isn't offered either.
    fail(bob.change_username("rename_old"), "username_taken");
    let check = bob.username_check("rename_old").unwrap();
    assert_eq!(check["available"], false);
    let peers = bob.connections_synced().unwrap();
    assert_eq!(peers.len(), 1);
    assert_eq!(peers[0]["peer"]["username"], "rename_new");
    assert!(bob.post_get(&post).unwrap()["posts"][0]
        .to_string()
        .contains("written as rename_old"));
    alice.send_chat(&chat, "after").unwrap();
    bob.sync_chat(&chat).unwrap();
    assert_eq!(messages(&mut bob, &chat), ["before", "after"]);
    // After 30 days she takes her old name back; after 90 days it is free for others.
    let age = |days: i64| {
        s.sql(&format!(
            "UPDATE accounts SET username_changed_at=username_changed_at-interval '{days} days' WHERE id='{account}';
             UPDATE username_holds SET held_until=held_until-interval '{days} days'"
        ))
    };
    age(31);
    alice.change_username("rename_old").unwrap();
    fail(bob.change_username("rename_new"), "username_taken");
    age(91);
    bob.change_username("rename_new").unwrap();

    // The email address: first a fresh login check.
    let new = email(&s, "rename_mail");
    age_reauth(&s, &account);
    fail(alice.email_change_code(&new), "reauthentication_required");
    let sent = alice.reauth_email_code().unwrap();
    let proof = sent["verification_id"].as_str().unwrap();
    alice
        .reauthenticate(
            &json!({"method":"email","verification_id":proof,"code":mailbox_code(proof)}),
        )
        .unwrap();
    // An address with an account: the same answer, but no code to confirm with.
    let bobs = alice.email_change_code(&email(&s, "rename_bob")).unwrap();
    fail(
        alice.change_email(
            &email(&s, "rename_bob"),
            bobs["verification_id"].as_str().unwrap(),
            "123456",
        ),
        "invalid_verification",
    );
    let sent = alice.email_change_code(&new).unwrap();
    let verification = sent["verification_id"].as_str().unwrap();
    let code = mailbox_code(verification);
    let wrong = if code == "000000" { "111111" } else { "000000" };
    fail(
        alice.change_email(&new, verification, wrong),
        "invalid_verification",
    );
    fail(
        alice.change_email(&email(&s, "rename_else"), verification, &code),
        "invalid_verification",
    );
    alice.change_email(&new, verification, &code).unwrap();
    assert_eq!(alice.email, new);
    // The note went to the old address and doesn't name the new one.
    let note = alert_mail(&s, &account, "email_changed");
    assert_eq!(note["email"], address);
    assert!(!note.to_string().contains(&new));
    // Her other device only knows the old address: it stays signed in and learns the new one.
    tablet.refresh_session().unwrap();
    assert_eq!(tablet.email, new);
    alice.refresh_session().unwrap();
    // A new device signs in with the new address only.
    fail(s.client().password_login(&address, PASSWORD), "401");
    let login = s.client().password_login(&new, PASSWORD).unwrap();
    assert_eq!(login["step"], "email_code");
    // Someone else signs up with the old address; her tablet still means her account.
    let mut carol = s.client();
    let (id, code) = email_code(&mut carol, &address);
    carol
        .signup(&address, "rename_carol", PASSWORD, &id, &code)
        .unwrap();
    tablet.email = json!(address);
    tablet.refresh_session().unwrap();
    assert_eq!(tablet.account["id"], account.as_str());
    // A suspended account keeps its name and address.
    s.sql(&format!(
        "INSERT INTO account_restrictions(account_id,suspended_until) VALUES('{account}',now()+interval '1 day')"
    ));
    age(40);
    fail(alice.change_username("rename_third"), "account_suspended");
}

/// Guest and Plus: without a paid plan one device goes on. The others are paused, not signed out,
/// so nothing on them is cleared, and any of them can take over or bring Plus back.
#[test]
fn without_a_plan_one_device_goes_on_and_the_others_keep_everything() {
    let s = System::configured(|s| {
        s.free_one_device = true;
        s.limits.promo.slots = 0;
    });
    let mut phone = signup(&s, "one_device", "iphone");
    let account = account_id(&s, "one_device");
    let mut laptop = login(&s, "one_device", "mac");
    let plan = |plan: &str| {
        s.sql(&format!(
            "UPDATE accounts SET plan='{plan}' WHERE id='{account}'"
        ))
    };
    plan("plus");
    assert!(err(&mut phone, "security_use_only", json!({})).contains("all_devices_included"));
    ok(&mut laptop, "me", json!({}));
    plan("free");
    assert_eq!(ok(&mut phone, "security_use_only", json!({}))["paused"], 1);
    ok(&mut phone, "me", json!({}));
    let refused = err(&mut laptop, "me", json!({}));
    assert!(refused.contains("device_paused"), "{refused}");
    assert!(
        !refused.contains("signed_out"),
        "the app would clear itself"
    );
    // Its session, keys and record are all still there, and it still sees plan and devices.
    assert_eq!(devices(&mut laptop).len(), 2);
    assert!(ok(&mut laptop, "billing_status", json!({}))["plan"] == "free");
    let choice =
        |core: &mut AppleCore| ok(core, "billing_status", json!({}))["device_choice"].clone();
    assert_eq!(choice(&mut laptop), "paused");
    // Questions about the person's own data don't depend on a plan.
    let asked = json!({"kind": "object", "message": "Please stop."});
    assert!(ok(&mut laptop, "data_request", asked)["id"].is_string());
    assert_eq!(choice(&mut phone), Value::Null);
    // Long unused, it is still known: a forgotten device would clear itself.
    s.sql(&format!(
        "UPDATE account_devices SET last_seen_at=now()-interval '200 days' WHERE account_id='{account}' AND paused_at IS NOT NULL"
    ));
    s.maintain();
    assert_eq!(devices(&mut laptop).len(), 2);
    assert!(err(
        &mut phone,
        "security_use_only",
        json!({"id": uuid::Uuid::new_v4().to_string()})
    )
    .contains("unavailable"));
    // Choosing the laptop instead swaps them.
    ok(&mut laptop, "security_use_only", json!({}));
    ok(&mut laptop, "me", json!({}));
    assert!(err(&mut phone, "me", json!({})).contains("device_paused"));
    // And back, chosen from the other device's list.
    let phone_id = current(&devices(&mut phone));
    ok(&mut laptop, "security_use_only", json!({"id": phone_id}));
    ok(&mut phone, "me", json!({}));
    assert!(err(&mut laptop, "me", json!({})).contains("device_paused"));
}

#[test]
fn one_device_is_off_by_default() {
    let s = System::new();
    let mut phone = signup(&s, "one_device_off", "iphone");
    let mut laptop = login(&s, "one_device_off", "mac");
    assert!(err(&mut phone, "security_use_only", json!({})).contains("unavailable"));
    ok(&mut laptop, "me", json!({}));
}
