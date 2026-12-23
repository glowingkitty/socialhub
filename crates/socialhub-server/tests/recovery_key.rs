//! PA-14 (docs/specs/privacy-architecture.md): the key backup is wrapped only by high-entropy
//! secrets (random recovery key, passkey PRF, other devices); no password-derived wrap is
//! stored. The upgrade for existing accounts never loses access: the password wrap stays
//! until the new recovery key opened the master on a device.
//!
//! Spec path `crates/socialhub-client-core/tests/recovery_key.rs` moved here: the proof needs
//! the real server and database (client-core has no server to test against).
mod common;
use common::*;
use serde_json::{json, Value};

fn address(client: &Sdk) -> String {
    client.email.as_str().unwrap().to_owned()
}

fn system() -> System {
    System::configured(|settings| {
        settings.allow_development_fixtures = false;
        settings.privacy_e_on = true;
    })
}

fn stored_bundle(s: &System, client: &Sdk) -> Value {
    s.json(&format!(
        "SELECT bundle FROM accounts WHERE id='{}'",
        id(&client.account)
    ))
}

/// Every object anywhere in the value, with its path.
fn objects<'a>(v: &'a Value, path: String, out: &mut Vec<(String, &'a Value)>) {
    match v {
        Value::Object(o) => {
            out.push((path.clone(), v));
            for (k, x) in o {
                objects(x, format!("{path}.{k}"), out);
            }
        }
        Value::Array(a) => {
            for (i, x) in a.iter().enumerate() {
                objects(x, format!("{path}[{i}]"), out);
            }
        }
        _ => {}
    }
}

/// What a database thief who also learned the password could try: every stored wrapper with
/// a salt, opened with the password. Returns the paths that opened.
fn opens_with_password(bundle: &Value, password: &str) -> Vec<String> {
    let context = json!({"purpose":"master","account_id":bundle["account_id"]});
    let mut found = vec![];
    let mut all = vec![];
    objects(bundle, "bundle".into(), &mut all);
    for (path, o) in all {
        if !o["salt"].is_string() {
            continue;
        }
        let mut wrapper = o.clone();
        if wrapper["envelope"].is_null() {
            continue; // a login-only record: nothing to open
        }
        wrapper["kind"] = json!("password");
        wrapper["v"] = json!(1);
        let opened = socialhub_client_core::crypto(
            json!({"wrapper":wrapper,"password":password,"context":context}),
            "password_unwrap",
        );
        if opened.is_ok() {
            found.push(path);
        }
    }
    found
}

fn no_password_wrap(bundle: &Value) {
    let mut all = vec![];
    objects(bundle, "bundle".into(), &mut all);
    for (path, o) in all {
        assert_ne!(o["kind"], "password", "password wrap at {path}");
        assert!(
            !(o["salt"].is_string() && o["envelope"].is_object()),
            "salted envelope at {path}"
        );
    }
    assert!(bundle["master_wrapper"].is_null());
    assert_eq!(bundle["password_login"]["kind"], "password_login");
}

#[test]
fn the_switch_off_refuses_the_upgrade_and_old_accounts_keep_working() {
    let s = System::configured(|settings| settings.allow_development_fixtures = false);
    let mut owner = s.user("pa14_off", false);
    fail(owner.recovery_upgrade_start(), "privacy_e_off");
    assert_eq!(owner.recovery_upgrade_status()["phase"], "legacy");
    // The optional recovery key and the password wrap work as before.
    owner.create_recovery_key().unwrap();
    let bundle = stored_bundle(&s, &owner);
    assert!(bundle["master_wrapper"].is_object());
    assert!(bundle["recovery_pending"].is_null());
    let mut fresh = s.client();
    assert_eq!(
        password_sign_in(&s, &mut fresh, &address(&owner), PASSWORD)["step"],
        "done"
    );
    assert_eq!(fresh.master, owner.master);
}

/// An existing account that never upgrades keeps every way in, with the switch off and on:
/// password login, password change, backup-code and recovery-key resets, old messages.
#[test]
fn an_old_format_account_keeps_working_with_the_switch_off_and_on() {
    for on in [false, true] {
        let s = System::configured(|settings| {
            settings.allow_development_fixtures = false;
            settings.privacy_e_on = on;
        });
        let mut owner = s.user("pa14_legacy", false);
        let who = address(&owner);
        let mut peer = s.user("pa14_legacy_peer", false);
        connect(&mut owner, &mut peer);
        owner.publish_device().unwrap();
        peer.publish_device().unwrap();
        let chat = owner.create_chat(&[id(&peer.account)]).unwrap();
        owner.send_chat(&chat, "Sent before the switch").unwrap();
        assert_eq!(
            owner.recovery_upgrade_status()["phase"],
            "legacy",
            "switch {on}"
        );

        // Five email codes per address (signup, two sign-ins, two resets): each counts.

        owner
            .change_password("legacy changed password 2026")
            .unwrap();
        let changed = stored_bundle(&s, &owner);
        assert!(changed["master_wrapper"].is_object() && changed["password_login"].is_null());
        let mut second = s.client();
        assert_eq!(
            password_sign_in(&s, &mut second, &who, "legacy changed password 2026")["step"],
            "done"
        );

        let codes = owner.replace_backup_codes().unwrap();
        let mut reset = s.client();
        let sent = reset
            .post_json("/auth/recovery/email-code", json!({"email":who}))
            .unwrap();
        let vid = sent["verification_id"].as_str().unwrap().to_owned();
        let code = mailbox_code(&vid);
        reset
            .recover_with_backup_code(
                &who,
                &vid,
                &code,
                codes["codes"][0].as_str().unwrap(),
                "legacy backup reset 2026",
            )
            .unwrap();
        assert!(stored_bundle(&s, &owner)["master_wrapper"].is_object());

        let key = reset.create_recovery_key().unwrap();
        let mut lost = s.client();
        let material = recovery_material(&mut lost, &who);
        lost.recover_with_key(&who, &material, &key, "legacy key reset 2026")
            .unwrap();
        assert_eq!(lost.master, owner.master);
        let bundle = stored_bundle(&s, &owner);
        assert!(bundle["master_wrapper"].is_object(), "switch {on}");
        assert!(bundle["password_login"].is_null() && bundle["recovery_pending"].is_null());
        assert_eq!(messages(&mut lost, &chat), ["Sent before the switch"]);
        let mut last = s.client();
        assert_eq!(
            password_sign_in(&s, &mut last, &who, "legacy key reset 2026")["step"],
            "done"
        );
    }
}

#[test]
fn the_upgrade_keeps_the_password_wrap_until_the_new_key_is_confirmed() {
    let s = system();
    let mut owner = s.user("pa14_upgrade", false);
    let who = address(&owner);
    assert_eq!(
        opens_with_password(&stored_bundle(&s, &owner), PASSWORD),
        ["bundle.master_wrapper"],
        "the old format: the database plus the password opens the master"
    );

    // Step 1: a new key is shown; nothing is removed yet.
    let key = owner.recovery_upgrade_start().unwrap();
    assert_eq!(owner.recovery_upgrade_status()["phase"], "pending");
    let pending = stored_bundle(&s, &owner);
    assert!(pending["master_wrapper"].is_object());
    assert!(pending["recovery_pending"].is_object());
    // Not confirmed yet: another device still signs in with the password alone.
    let mut before = s.client();
    assert_eq!(
        password_sign_in(&s, &mut before, &who, PASSWORD)["step"],
        "done"
    );
    assert_eq!(before.master, owner.master);

    // A mistyped key confirms nothing.
    let mut wrong = key.clone().into_bytes();
    wrong[0] = if wrong[0] == b'A' { b'B' } else { b'A' };
    let wrong = String::from_utf8(wrong).unwrap();
    fail(owner.recovery_upgrade_confirm(&wrong), "wrong_recovery_key");
    assert!(stored_bundle(&s, &owner)["master_wrapper"].is_object());

    // Step 2: the key typed back (any case, spaces) removes the password wrap.
    owner
        .recovery_upgrade_confirm(&key.to_lowercase().replace('-', " "))
        .unwrap();
    let bundle = stored_bundle(&s, &owner);
    no_password_wrap(&bundle);
    assert!(bundle["recovery_wrapper"].is_object());
    assert!(bundle["recovery_pending"].is_null());
    assert_eq!(
        bundle["password_login"]["salt"], pending["master_wrapper"]["salt"],
        "the stored login proof stays valid"
    );
    assert!(opens_with_password(&bundle, PASSWORD).is_empty());
    // The whole accounts table: no password-derived wrap for anyone who upgraded.
    let rows = s.json(&format!(
        "SELECT coalesce(jsonb_agg(bundle),'[]') FROM accounts WHERE id='{}'",
        id(&owner.account)
    ));
    no_password_wrap(&rows[0]);

    // A new device: the password signs in, the recovery key unlocks.
    let mut fresh = s.client();
    assert_eq!(
        fresh.password_login(&who, PASSWORD).unwrap()["step"],
        "email_code"
    );
    let code = latest_login_code(&s, &who);
    let step = fresh.password_login_code(&code).unwrap();
    assert_eq!(step["step"], "unlock");
    let material = step["material"].clone();
    fail(
        fresh.unlock_with_recovery_key(&who, &material, &wrong),
        "wrong_recovery_key",
    );
    fresh
        .unlock_with_recovery_key(&who, &material, &key)
        .unwrap();
    assert_eq!(fresh.master, owner.master);
    assert!(fresh.get("/me").is_ok());

    // An email code with the password: the password alone opens nothing.

    // A password wrap is never accepted again, whatever the client sends.
    let mut back = owner.get("/me").unwrap()["bundle"].clone();
    back["master_wrapper"] = socialhub_client_core::crypto(
        json!({"key":owner.master,"password":PASSWORD,
            "context":{"purpose":"master","account_id":owner.account["id"]}}),
        "password_wrap",
    )
    .unwrap();
    back.as_object_mut().unwrap().remove("password_login");
    fail(
        raw_bundle_put(&mut owner, back.clone()),
        "password_wrap_retired",
    );
    let mut both = back;
    both["password_login"] = bundle["password_login"].clone();
    fail(raw_bundle_put(&mut owner, both), "invalid_wrapper");

    // The recovery key is the last unlock method without a passkey: it cannot be removed.
    fail(owner.remove_recovery_key(), "unlock_method_required");

    // A new password: only a new login record, still no wrap.
    owner
        .change_password("my new upgraded password 2026")
        .unwrap();
    let changed = stored_bundle(&s, &owner);
    no_password_wrap(&changed);
    assert_ne!(
        changed["password_login"]["salt"],
        bundle["password_login"]["salt"]
    );
    let mut next = s.client();
    fail(next.password_login(&who, PASSWORD), "invalid_credentials");
    assert_eq!(
        next.password_login(&who, "my new upgraded password 2026")
            .unwrap()["step"],
        "email_code"
    );
}

/// Whether `key` opens the stored recovery wrapper or the pending one.
fn key_opens(bundle: &Value, key: &str) -> bool {
    let key = socialhub_client_core::recovery::parse_key(key).unwrap();
    ["recovery_wrapper", "recovery_pending"].iter().any(|f| {
        bundle[*f].is_object()
            && socialhub_client_core::recovery::unwrap(&bundle[*f], &key, &bundle["account_id"])
                .is_ok()
    })
}

#[test]
fn a_new_key_after_the_upgrade_also_waits_for_its_confirmation() {
    let s = system();
    let mut owner = s.user("pa14_rotate", false);
    let who = address(&owner);
    let first = owner.recovery_upgrade_start().unwrap();
    owner.recovery_upgrade_confirm(&first).unwrap();

    // Asking for a new key keeps the current one until the new one is confirmed.
    let second = owner.create_recovery_key().unwrap();
    let bundle = stored_bundle(&s, &owner);
    no_password_wrap(&bundle);
    assert!(key_opens(&bundle, &first) && key_opens(&bundle, &second));

    // Forgotten password: email code plus the key. The used key stays until the new one is
    // confirmed, so nothing is lost if the new key was not kept.
    let mut fresh = s.client();
    let sent = fresh
        .post_json("/auth/recovery/email-code", json!({"email":who}))
        .unwrap();
    let vid = sent["verification_id"].as_str().unwrap().to_owned();
    let material = fresh
        .fetch_key_material(&who, &vid, &mailbox_code(&vid))
        .unwrap();
    let result = fresh
        .recover_with_key(&who, &material, &first, "recovered password number 1")
        .unwrap();
    let third = result["recovery_key"].as_str().unwrap().to_owned();
    assert_eq!(fresh.master, owner.master);
    let after = stored_bundle(&s, &owner);
    no_password_wrap(&after);
    assert!(key_opens(&after, &first) && key_opens(&after, &third));
    assert!(
        !key_opens(&after, &second),
        "a never-confirmed key is replaced"
    );

    // Signing in with the new key on another device confirms it; the used key is retired.
    let mut device = s.client();
    sign_in_with_key(&s, &mut device, &who, "recovered password number 1", &third);
    assert_eq!(device.master, owner.master);
    let confirmed = stored_bundle(&s, &owner);
    no_password_wrap(&confirmed);
    assert!(confirmed["recovery_pending"].is_null());
    assert!(key_opens(&confirmed, &third) && !key_opens(&confirmed, &first));
}

#[test]
fn a_pending_key_used_on_a_new_device_finishes_the_upgrade() {
    let s = system();
    let mut owner = s.user("pa14_pending_login", false);
    let who = address(&owner);
    let mut peer = s.user("pa14_pending_peer", false);
    connect(&mut owner, &mut peer);
    owner.publish_device().unwrap();
    peer.publish_device().unwrap();
    let chat = owner.create_chat(&[id(&peer.account)]).unwrap();
    owner.send_chat(&chat, "Sent before the upgrade").unwrap();
    let key = owner.recovery_upgrade_start().unwrap();
    let mut fresh = s.client();
    let material = recovery_material(&mut fresh, &who);
    assert!(material["bundle"]["recovery_pending"].is_object());
    fresh
        .unlock_with_recovery_key(&who, &material, &key)
        .unwrap();
    assert_eq!(fresh.master, owner.master);
    // The same master opens the history: recovering old messages works as before.
    assert_eq!(messages(&mut fresh, &chat), ["Sent before the upgrade"]);
    let bundle = stored_bundle(&s, &owner);
    no_password_wrap(&bundle);
    assert!(opens_with_password(&bundle, PASSWORD).is_empty());
}

#[test]
fn a_backup_code_reset_after_the_upgrade_stores_no_password_wrap() {
    let s = system();
    let mut owner = s.user("pa14_backup", false);
    let who = address(&owner);
    let key = owner.recovery_upgrade_start().unwrap();
    owner.recovery_upgrade_confirm(&key).unwrap();
    let codes = owner.replace_backup_codes().unwrap();
    let code = codes["codes"][0].as_str().unwrap();
    let mut fresh = s.client();
    let sent = fresh
        .post_json("/auth/recovery/email-code", json!({"email":who}))
        .unwrap();
    let vid = sent["verification_id"].as_str().unwrap().to_owned();
    let email_code = mailbox_code(&vid);
    fresh
        .recover_with_backup_code(&who, &vid, &email_code, code, "reset by backup code 2026")
        .unwrap();
    assert_eq!(fresh.master, owner.master);
    let bundle = stored_bundle(&s, &owner);
    no_password_wrap(&bundle);
    assert!(opens_with_password(&bundle, "reset by backup code 2026").is_empty());
    let mut next = s.client();
    assert_eq!(
        next.password_login(&who, "reset by backup code 2026")
            .unwrap()["step"],
        "email_code"
    );
}

fn latest_login_code(s: &System, who: &str) -> String {
    let id = s.json(&format!(
        "SELECT to_jsonb(id) FROM email_verifications WHERE email='{who}' AND NOT used ORDER BY expires_at DESC LIMIT 1"
    ));
    mailbox_code(id.as_str().unwrap())
}

fn sign_in_with_key(s: &System, client: &mut Sdk, who: &str, password: &str, key: &str) {
    assert_eq!(
        client.password_login(who, password).unwrap()["step"],
        "email_code"
    );
    let step = client
        .password_login_code(&latest_login_code(s, who))
        .unwrap();
    assert_eq!(step["step"], "unlock");
    client
        .unlock_with_recovery_key(who, &step["material"], key)
        .unwrap();
}

/// A bundle update exactly as an old or modified client would send it.
fn raw_bundle_put(client: &mut Sdk, bundle: Value) -> anyhow::Result<Value> {
    let revision = client.get("/me")?["revision"].clone();
    let message = json!({"purpose":"bundle-update","account_id":client.account["id"],
        "expected_revision":revision,"bundle":bundle});
    let signature = client.sign(&message, true)?;
    put(
        client,
        "/me/bundle",
        json!({"expected_revision":revision,"bundle":bundle,"signature":signature}),
    )
}

/// Password plus the emailed second step on a new device; `{step:"done"}` or `{step:"unlock"}`.
fn password_sign_in(s: &System, client: &mut Sdk, who: &str, password: &str) -> Value {
    assert_eq!(
        client.password_login(who, password).unwrap()["step"],
        "email_code"
    );
    client
        .password_login_code(&latest_login_code(s, who))
        .unwrap()
}

/// Key material released by a recovery email code (no password or passkey wrappers).
fn recovery_material(client: &mut Sdk, who: &str) -> Value {
    let sent = client
        .post_json("/auth/recovery/email-code", json!({"email":who}))
        .unwrap();
    let vid = sent["verification_id"].as_str().unwrap().to_owned();
    client
        .fetch_key_material(who, &vid, &mailbox_code(&vid))
        .unwrap()
}
