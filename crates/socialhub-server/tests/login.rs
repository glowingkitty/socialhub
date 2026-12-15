//! Email + password login with a second step on new devices (docs/specs/login.md): no account
//! enumeration, email code by default, authenticator app instead, or off after a fresh
//! confirmation; recovery-key login; legacy accounts without a stored login proof.
mod common;
use common::*;
use openssl::{hash::MessageDigest, pkey::PKey, sign::Signer};
use serde_json::{json, Value};
use std::time::{Duration, Instant};

fn totp(secret: &str, offset: i64) -> String {
    let seed = data_encoding::BASE32_NOPAD
        .decode(secret.as_bytes())
        .unwrap();
    let step = chrono::Utc::now().timestamp() / 30 + offset;
    let key = PKey::hmac(&seed).unwrap();
    let mut signer = Signer::new(MessageDigest::sha1(), &key).unwrap();
    signer.update(&step.to_be_bytes()).unwrap();
    let mac = signer.sign_to_vec().unwrap();
    let i = (mac[19] & 15) as usize;
    let bin = u32::from_be_bytes(mac[i..i + 4].try_into().unwrap()) & 0x7fff_ffff;
    format!("{:06}", bin % 1_000_000)
}

fn address(client: &Sdk) -> String {
    client.email.as_str().unwrap().to_owned()
}

fn latest_code(s: &System, account_email: &str) -> String {
    let id = s.json(&format!(
        "SELECT to_jsonb(id) FROM email_verifications WHERE email='{account_email}' AND NOT used ORDER BY expires_at DESC LIMIT 1"
    ));
    mailbox_code(id.as_str().unwrap())
}

fn timed<T>(f: impl FnOnce() -> T) -> (T, Duration) {
    let started = Instant::now();
    let out = f();
    (out, started.elapsed())
}

#[test]
fn unknown_and_real_addresses_get_the_same_answers() {
    let s = System::new();
    let owner = s.user("enum_owner", false);
    let real = address(&owner);
    let fake = email(&s, "nobody_here");
    let mut c = s.client();

    let (a, ta) = timed(|| {
        c.post_json("/auth/login/start", json!({"email":real}))
            .unwrap()
    });
    let (b, tb) = timed(|| {
        c.post_json("/auth/login/start", json!({"email":fake}))
            .unwrap()
    });
    let keys = |v: &Value| v.as_object().unwrap().keys().cloned().collect::<Vec<_>>();
    assert_eq!(keys(&a), keys(&b));
    assert_eq!(a["kdf"], b["kdf"]);
    for v in [&a, &b] {
        let salt = socialhub_client_core::decoded(&v["salt"]).unwrap();
        assert_eq!(salt.len(), 16);
    }
    assert_eq!(a["salt"], owner.bundle["master_wrapper"]["salt"]);
    // The decoy is stable per address, like a real salt.
    assert_eq!(
        b["salt"],
        c.post_json("/auth/login/start", json!({"email":fake}))
            .unwrap()["salt"]
    );
    for t in [ta, tb] {
        assert!(t >= socialhub_server::login::FLOOR, "{t:?}");
    }

    // Wrong password for a real address and any password for an unknown one: same error.
    let wrong = |c: &mut Sdk, who: &str| {
        let (r, t) = timed(|| c.password_login(who, "definitely the wrong password"));
        (format!("{:#}", r.unwrap_err()), t)
    };
    let (ea, ta) = wrong(&mut c, &real);
    let (eb, tb) = wrong(&mut c, &fake);
    assert_eq!(ea, eb);
    assert!(ea.contains("401: invalid_credentials"), "{ea}");
    assert!(ta >= socialhub_server::login::FLOOR && tb >= socialhub_server::login::FLOOR);
    // A password that could never be valid looks the same too.
    let short = format!("{:#}", c.password_login(&real, "short").unwrap_err());
    assert_eq!(short, ea);

    // Session renewal answers only a device that already holds the account's key.
    for body in [
        json!({"email":fake,"auth_public_key":owner.bundle["auth_public_key"]}),
        json!({"email":real,"auth_public_key":"AAAA"}),
        json!({"email":real}),
    ] {
        fail(
            c.post_json("/auth/challenge", body),
            "401: authentication_required",
        );
    }

    // Signup: an existing address gets the same answer as a new one (a notice by email).
    let s2 = System::configured(|settings| settings.allow_development_fixtures = false);
    let taken = address(&s2.user("enum_signup", false));
    let mut c2 = s2.client();
    let x = c2
        .post_json("/auth/email/request", json!({"email":taken}))
        .unwrap();
    let y = c2
        .post_json(
            "/auth/email/request",
            json!({"email":email(&s2, "brand_new")}),
        )
        .unwrap();
    assert_eq!(keys(&x), keys(&y));
    assert_eq!(x["delivery"], y["delivery"]);
}

#[test]
fn repeated_wrong_passwords_lock_real_and_unknown_addresses_alike() {
    let s = System::new();
    let real = address(&s.user("lock_owner", false));
    let fake = email(&s, "lock_nobody");
    let mut c = s.client();
    for who in [&real, &fake] {
        for _ in 0..6 {
            let _ = c.password_login(who, "wrong password number one");
        }
        fail(
            c.password_login(who, PASSWORD),
            "429: too_many_attempts_retry_in_",
        );
    }
}

#[test]
fn email_code_is_the_default_second_step() {
    let s = System::new();
    let mut owner = s.user("factor_email", false);
    let who = address(&owner);
    assert_eq!(owner.second_factor_status().unwrap()["method"], "email");
    let mut fresh = s.client();
    let step = fresh.password_login(&who, PASSWORD).unwrap();
    assert_eq!(step, json!({"step":"email_code"}));
    fail(fresh.password_login_code("000000"), "403");
    // A new code replaces the first one; the right code signs in.
    fresh.password_login_resend().unwrap();
    let code = latest_code(&s, &who);
    let done = fresh.password_login_code(&code).unwrap();
    assert_eq!(done["step"], "done");
    assert_eq!(fresh.account["id"], owner.account["id"]);
    let audit = s.count(&format!(
        "SELECT count(*) FROM key_material_audit WHERE account_id='{}' AND method='email_code' AND outcome='released'",
        field(&owner.account, "id")
    ));
    assert_eq!(audit, 1);
    // The ticket is single use.
    fail(fresh.password_login_code(&code), "login_expired");
}

#[test]
fn authenticator_app_replaces_the_email_code() {
    let s = System::new();
    let mut owner = s.user("factor_totp", false);
    let who = address(&owner);
    fail(
        owner.second_factor_set("authenticator", None),
        "409: authenticator_not_enrolled",
    );
    let setup = owner.authenticator_start().unwrap();
    let secret = setup["secret"].as_str().unwrap().to_owned();
    assert!(setup["uri"]
        .as_str()
        .unwrap()
        .starts_with("otpauth://totp/"));
    owner.authenticator_confirm(&totp(&secret, -1)).unwrap();
    let state = owner.second_factor_set("authenticator", None).unwrap();
    assert_eq!(state["method"], "authenticator");

    let mut fresh = s.client();
    assert_eq!(
        fresh.password_login(&who, PASSWORD).unwrap(),
        json!({"step":"authenticator"})
    );
    fail(
        fresh.password_login_code("123456"),
        "invalid_authenticator_code",
    );
    assert_eq!(
        fresh.password_login_code(&totp(&secret, 0)).unwrap()["step"],
        "done"
    );
    // Wrong password still gets nothing about the second step.
    let mut other = s.client();
    fail(
        other.password_login(&who, "a wrong password here"),
        "401: invalid_credentials",
    );
}

#[test]
fn turning_the_second_step_off_needs_a_fresh_confirmation() {
    let s = System::new();
    let mut owner = s.user("factor_off", false);
    let who = address(&owner);
    let account = field(&owner.account, "id");
    s.sql(&format!(
        "UPDATE login_sessions SET reauth_until=NULL WHERE account_id='{account}';
         UPDATE account_devices SET reauth_until=NULL WHERE account_id='{account}'"
    ));
    fail(
        owner.second_factor_set("off", None),
        "403: reauthentication_required",
    );
    // Confirm with an email code, then turn it off.
    let sent = owner
        .post_json("/me/security/reauth/email-code", json!({}))
        .unwrap();
    let id = sent["verification_id"].as_str().unwrap().to_owned();
    owner
        .post_json(
            "/me/security/reauth",
            json!({"method":"email","verification_id":id,"code":mailbox_code(&id)}),
        )
        .unwrap();
    fail(
        owner.second_factor_set("off", Some("not my password at all")),
        "wrong_password",
    );
    assert_eq!(
        owner.second_factor_set("off", Some(PASSWORD)).unwrap()["method"],
        "off"
    );
    let alerts = s.count(&format!(
        "SELECT count(*) FROM security_events WHERE account_id='{account}' AND kind='second_factor_off'"
    ));
    assert_eq!(alerts, 1);

    // Password only now; a wrong password is still refused.
    let mut fresh = s.client();
    fail(
        fresh.password_login(&who, "not my password at all"),
        "401: invalid_credentials",
    );
    assert_eq!(
        fresh.password_login(&who, PASSWORD).unwrap()["step"],
        "done"
    );
    assert_eq!(fresh.account["id"], owner.account["id"]);

    // Turning it back on needs nothing extra.
    s.sql(&format!(
        "UPDATE login_sessions SET reauth_until=NULL WHERE account_id='{account}'"
    ));
    assert_eq!(
        owner.second_factor_set("email", None).unwrap()["method"],
        "email"
    );
    fail(
        fresh.second_factor_set("off", Some(PASSWORD)),
        "403: reauthentication_required",
    );
    let mut again = s.client();
    assert_eq!(
        again.password_login(&who, PASSWORD).unwrap()["step"],
        "email_code"
    );
}

#[test]
fn changing_the_password_replaces_the_login_proof() {
    let s = System::new();
    let mut owner = s.user("proof_change", false);
    let who = address(&owner);
    owner.change_password("a brand new long password").unwrap();
    let mut fresh = s.client();
    fail(
        fresh.password_login(&who, PASSWORD),
        "401: invalid_credentials",
    );
    assert_eq!(
        fresh
            .password_login(&who, "a brand new long password")
            .unwrap()["step"],
        "email_code"
    );
}

#[test]
fn accounts_without_a_login_proof_get_one_at_their_next_login() {
    let s = System::new();
    let owner = s.user("legacy_proof", false);
    let who = address(&owner);
    let account = field(&owner.account, "id");
    s.sql(&format!(
        "UPDATE accounts SET password_verifier=NULL, second_factor='off' WHERE id='{account}'"
    ));
    let mut wrong = s.client();
    let unknown = email(&s, "no_legacy_account");
    let existing_err = wrong
        .password_login(&who, "a wrong legacy password")
        .unwrap_err();
    let unknown_err = wrong
        .password_login(&unknown, "a wrong legacy password")
        .unwrap_err();
    assert_eq!(existing_err.to_string(), unknown_err.to_string());
    assert!(existing_err
        .to_string()
        .contains("401: invalid_credentials"));
    fail(
        wrong.password_login(&who, PASSWORD),
        "401: invalid_credentials",
    );

    // The chosen factor is shown even for a decoy address; a wrong code gives the same error.
    let mut decoy = s.client();
    for (client, email) in [(&mut wrong, &who), (&mut decoy, &unknown)] {
        assert_eq!(
            client
                .password_login_migrate(email, "a wrong legacy password", "email")
                .unwrap(),
            json!({"step":"email_code"})
        );
    }
    let code = latest_code(&s, &who);
    let incorrect = if code == "123456" { "654321" } else { "123456" };
    for client in [&mut wrong, &mut decoy] {
        fail(
            client.password_login_code(incorrect),
            "403: invalid_migration_code",
        );
    }
    fail(wrong.password_login_code(&code), "401: invalid_credentials");
    let mut right = s.client();
    right
        .password_login_migrate(&who, PASSWORD, "email")
        .unwrap();
    right.password_login_code(&latest_code(&s, &who)).unwrap();
    let stored = s.count(&format!(
        "SELECT count(*) FROM accounts WHERE id='{account}' AND password_verifier IS NOT NULL"
    ));
    assert_eq!(stored, 1);
    // Now the setting applies: password only.
    assert_eq!(
        s.client().password_login(&who, PASSWORD).unwrap()["step"],
        "done"
    );
}

#[test]
fn recovery_key_login_releases_only_the_recovery_wrapper_and_rotates_the_key() {
    let s = System::configured(|settings| settings.allow_development_fixtures = false);
    let mut owner = s.user("recover_ui", false);
    let who = address(&owner);
    let key = owner.create_recovery_key().unwrap();
    let mut fresh = s.client();
    // Unknown addresses get a verification id too, and no email.
    let none = fresh
        .post_json(
            "/auth/recovery/email-code",
            json!({"email":email(&s, "no_such")}),
        )
        .unwrap();
    assert!(none["verification_id"].is_string());
    let sent = fresh
        .post_json("/auth/recovery/email-code", json!({"email":who}))
        .unwrap();
    let id = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&id);
    let material = fresh.fetch_key_material(&who, &id, &code).unwrap();
    assert!(material["bundle"]["master_wrapper"].is_null());
    assert!(material["bundle"]["recovery_wrapper"].is_object());
    let result = fresh
        .recover_with_key(&who, &material, &key, "my recovered password 1")
        .unwrap();
    let new_key = result["recovery_key"].as_str().unwrap();
    assert_ne!(new_key, key);
    let mut again = s.client();
    assert_eq!(
        again
            .password_login(&who, "my recovered password 1")
            .unwrap()["step"],
        "email_code"
    );
}

#[test]
fn recovery_email_codes_are_purpose_bound_even_without_a_recovery_key() {
    let s = System::configured(|settings| settings.allow_development_fixtures = false);
    let mut owner = s.user("recover_scoped", false);
    let who = address(&owner);
    let mut fresh = s.client();
    let request = |client: &mut Sdk, email: &str| {
        client
            .post_json("/auth/recovery/email-code", json!({"email":email}))
            .unwrap()["verification_id"]
            .as_str()
            .unwrap()
            .to_owned()
    };
    let known = request(&mut fresh, &who);
    let unknown = request(&mut fresh, &email(&s, "recover_unknown"));
    assert_eq!(known.len(), unknown.len());
    let code = mailbox_code(&known);
    fail(
        fresh.fetch_key_material(&who, &known, &code),
        "no_recovery_key",
    );

    owner.create_recovery_key().unwrap();
    let reauth_id = owner
        .post_json("/me/security/reauth/email-code", json!({}))
        .unwrap()["verification_id"]
        .as_str()
        .unwrap()
        .to_owned();
    fail(
        fresh.fetch_key_material(&who, &reauth_id, &mailbox_code(&reauth_id)),
        "invalid_verification",
    );
    let recovery_id = request(&mut fresh, &who);
    let recovery_code = mailbox_code(&recovery_id);
    fail(
        owner.post_json(
            "/me/security/reauth",
            json!({"method":"email","verification_id":recovery_id,"code":recovery_code}),
        ),
        "invalid_verification",
    );
    let material = fresh
        .fetch_key_material(&who, &recovery_id, &recovery_code)
        .unwrap();
    assert!(material["bundle"]["recovery_wrapper"].is_object());
    assert!(material["bundle"]["master_wrapper"].is_null());
    fail(
        fresh.fetch_key_material(&who, &recovery_id, &recovery_code),
        "invalid_verification",
    );
}

#[test]
fn backup_code_requires_email_preserves_the_master_and_is_consumed_on_reset() {
    let s = System::configured(|settings| settings.allow_development_fixtures = false);
    let mut owner = s.user("backup_reset", false);
    let email = address(&owner);
    let mut peer = s.user("backup_chat_peer", false);
    connect(&mut owner, &mut peer);
    owner.publish_device().unwrap();
    peer.publish_device().unwrap();
    let chat = owner.create_chat(&[id(&peer.account)]).unwrap();
    owner
        .send_chat(&chat, "Encrypted before password reset")
        .unwrap();

    let codes = owner.replace_backup_codes().unwrap();
    let code = codes["codes"][0].as_str().unwrap();
    assert_eq!(owner.backup_code_count().unwrap()["count"], 5);
    let verification = |client: &mut Sdk| {
        let issued = client
            .post_json("/auth/recovery/email-code", json!({"email":email}))
            .unwrap();
        let id = issued["verification_id"].as_str().unwrap().to_owned();
        let code = mailbox_code(&id);
        (id, code)
    };

    let mut fresh = s.client();
    let (vid, email_code) = verification(&mut fresh);
    fail(
        fresh.recover_with_backup_code(&email, &vid, "000000x", code, "new private password 2026"),
        "invalid_request",
    );
    fail(
        fresh.fetch_key_material(&email, &vid, &email_code),
        "no_recovery_key",
    );

    // A purpose-bound fresh email code and the independent saved code authorize the reset.
    let (vid, email_code) = verification(&mut fresh);
    fresh
        .recover_with_backup_code(&email, &vid, &email_code, code, "new private password 2026")
        .unwrap();
    assert_eq!(fresh.master, owner.master);
    assert_eq!(
        messages(&mut fresh, &chat),
        ["Encrypted before password reset"]
    );
    assert_eq!(
        fresh.bundle["auth_public_key"],
        owner.bundle["auth_public_key"]
    );
    assert_eq!(fresh.backup_code_count().unwrap()["count"], 4);

    let (vid, email_code) = verification(&mut fresh);
    fail(
        s.client().recover_with_backup_code(
            &email,
            &vid,
            &email_code,
            code,
            "different private password 2026",
        ),
        "invalid_backup_code",
    );
    let next = fresh.replace_backup_codes().unwrap();
    assert_eq!(next["count"], 5);
    let old_unused = codes["codes"][1].as_str().unwrap();
    fail(
        s.client().recover_with_backup_code(
            &email,
            &vid,
            &email_code,
            old_unused,
            "different private password 2026",
        ),
        "invalid_backup_code",
    );
    assert_eq!(
        s.client()
            .password_login(&email, "new private password 2026")
            .unwrap()["step"],
        "email_code"
    );
}

#[test]
fn email_and_totp_reset_the_password_on_a_device_that_holds_the_master() {
    let s = System::configured(|settings| settings.allow_development_fixtures = false);
    let mut owner = s.user("totp_reset", false);
    let email = address(&owner);
    let pending = owner.authenticator_start().unwrap();
    let secret = pending["secret"].as_str().unwrap();
    owner.authenticator_confirm(&totp(secret, 0)).unwrap();
    let master = owner.master.clone();
    let sent = owner
        .post_json("/auth/recovery/email-code", json!({"email":email}))
        .unwrap();
    let id = sent["verification_id"].as_str().unwrap();
    let code = mailbox_code(id);
    let mut anon = s.client();
    fail(
        anon.post_json(
            "/me/security/recover-authenticator",
            json!({"verification_id":id,"code":code,"authenticator_code":totp(secret, 1)}),
        ),
        "authentication_required",
    );
    fail(
        owner.recover_with_authenticator(id, &code, "invalid", "updated password via totp"),
        "invalid_authenticator_code",
    );
    owner
        .recover_with_authenticator(id, &code, &totp(secret, 1), "updated password via totp")
        .unwrap();
    assert_eq!(owner.master, master);
    fail(
        owner.recover_with_authenticator(id, &code, &totp(secret, 1), "a different new password"),
        "invalid_verification",
    );
}
