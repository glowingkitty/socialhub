//! Key material reaches a new device only after an email code, a passkey or a pairing approval;
//! failed attempts are throttled with backoff and every release is audited
//! (docs/specs/account-recovery.md).
mod common;
use common::*;
use serde_json::json;

#[test]
fn challenge_reveals_only_public_keys_and_email_code_releases_the_bundle() {
    let s = System::new();
    let a = s.user("owner", false);
    let address = a.email.as_str().unwrap().to_owned();
    let mut stranger = s.client();
    // Only a device that already holds the account's key gets a renewal challenge
    // (docs/specs/login.md); a stranger gets the same 401 as for an unknown address.
    fail(
        stranger.post_json("/auth/challenge", json!({"email":address})),
        "401: authentication_required",
    );
    let challenge = stranger
        .post_json(
            "/auth/challenge",
            json!({"email":address,"auth_public_key":a.bundle["auth_public_key"]}),
        )
        .unwrap();
    let bundle = &challenge["bundle"];
    assert_eq!(bundle["auth_public_key"], a.bundle["auth_public_key"]);
    for secret in [
        "master_wrapper",
        "encrypted_vault",
        "prf_wrappers",
        "recovery_wrapper",
    ] {
        assert!(
            bundle.get(secret).is_none(),
            "{secret} leaked to a stranger"
        );
    }
    assert_eq!(challenge["key_material"], "verification_required");
    // Without the vault the stranger cannot sign the challenge, so a password guess has
    // nothing to be checked against.
    fail(stranger.unlock(bundle, Some(PASSWORD), None), "");

    // Wrong code: refused and audited; the right code releases the full bundle once.
    let (id, code) = email_code(&mut stranger, &address);
    let wrong = if code == "000000" { "111111" } else { "000000" };
    fail(
        stranger.fetch_key_material(&address, &id, wrong),
        "403: invalid_verification",
    );
    let material = stranger.fetch_key_material(&address, &id, &code).unwrap();
    assert!(material["bundle"]["master_wrapper"].is_object());
    fail(
        stranger.fetch_key_material(&address, &id, &code),
        "403: invalid_verification",
    );
    let mut device = s.client();
    device
        .login_with_material(&address, &material, PASSWORD)
        .unwrap();
    assert_eq!(device.master, a.master);
    // A mistyped password is retried on the same material without a new code.
    let mut retry = s.client();
    let (id, code) = email_code(&mut retry, &address);
    let material = retry.fetch_key_material(&address, &id, &code).unwrap();
    fail(
        retry.login_with_material(&address, &material, "wrong password 1234"),
        "wrong_password",
    );
    retry
        .login_with_material(&address, &material, PASSWORD)
        .unwrap();

    let log = device.key_releases().unwrap();
    let outcomes: Vec<(String, String)> = log
        .as_array()
        .unwrap()
        .iter()
        .map(|r| {
            (
                r["method"].as_str().unwrap().into(),
                r["outcome"].as_str().unwrap().into(),
            )
        })
        .collect();
    // Newest first: retry released, reused code refused, first release, wrong code refused.
    assert_eq!(
        outcomes,
        [
            ("email_code", "released"),
            ("email_code", "denied"),
            ("email_code", "released"),
            ("email_code", "denied"),
        ]
        .map(|(m, o)| (m.to_owned(), o.to_owned()))
    );
    // An unknown address with a valid code learns nothing it could not see in its own inbox.
    let mut other = s.client();
    let (id, code) = email_code(&mut other, "nobody@example.test");
    fail(
        other.fetch_key_material("nobody@example.test", &id, &code),
        "404: account_not_found",
    );
    // Existing devices keep refreshing their session from the public challenge.
    let mut a = a;
    a.refresh_session().unwrap();
}

#[test]
fn failed_codes_and_logins_lock_out_with_backoff() {
    let s = System::new();
    let a = s.user("locked", false);
    let address = a.email.as_str().unwrap().to_owned();
    let mut c = s.client();
    // Five free failures, then each further one locks (1 min, 2 min, …).
    let mut ids = vec![];
    for round in 0..2 {
        let (id, code) = email_code(&mut c, &address);
        let wrong = if code == "000000" { "111111" } else { "000000" };
        for _ in 0..(if round == 0 { 5 } else { 1 }) {
            fail(c.fetch_key_material(&address, &id, wrong), "403");
        }
        ids.push((id, code));
    }
    let (id, code) = ids.pop().unwrap();
    fail(
        c.fetch_key_material(&address, &id, &code),
        "429: too_many_attempts_retry_in_",
    );
    assert_eq!(
        s.count(
            "SELECT failures::bigint FROM auth_throttle WHERE key LIKE 'code:%' AND locked_until>now()"
        ),
        6
    );
    // After the lockout the right code works and clears the counter.
    s.sql("UPDATE auth_throttle SET locked_until=now()-interval '1 second'");
    let material = c.fetch_key_material(&address, &id, &code).unwrap();
    assert!(material["bundle"]["master_wrapper"].is_object());
    assert_eq!(s.count("SELECT count(*) FROM auth_throttle"), 0);
    let audit = s.count(&format!(
        "SELECT count(*) FROM key_material_audit WHERE account_id='{}' AND outcome='locked'",
        id_of(&a)
    ));
    assert_eq!(audit, 1);

    // Logins: bad challenge signatures count towards a per-account lockout.
    let key = a.bundle["auth_public_key"].clone();
    let impostor = socialhub_client_core::crypto(json!({}), "signing_keypair").unwrap();
    for _ in 0..6 {
        let challenge = c
            .post_json(
                "/auth/challenge",
                json!({"email":address,"auth_public_key":key}),
            )
            .unwrap();
        let bad = socialhub_client_core::crypto(
            json!({"private_key":impostor["private_key"],"message":challenge["challenge"]}),
            "sign",
        )
        .unwrap()["signature"]
            .clone();
        fail(
            c.post_json(
                "/auth/finish",
                json!({"challenge_id":challenge["challenge"]["challenge_id"],"signature":bad}),
            ),
            "403",
        );
    }
    fail(
        c.post_json(
            "/auth/challenge",
            json!({"email":address,"auth_public_key":key}),
        ),
        "429: too_many_attempts_retry_in_",
    );
}

#[test]
fn pairing_from_a_signed_in_device_needs_no_email_code_and_is_audited() {
    let s = System::new();
    let mut a = s.user("pair_owner", false);
    let mut fresh = s.client();
    let pairing = fresh.start_pairing().unwrap();
    assert!(fresh
        .post_json("/pairing/lookup", json!({"code":pairing.code}))
        .is_err());
    let code = pairing.code.to_ascii_uppercase();
    let formatted = format!("{}-{}-{}", &code[..4], &code[4..8], &code[8..]);
    let link = a
        .post_json("/pairing/lookup", json!({"code":formatted}))
        .unwrap();
    assert_eq!(link["pair_id"], pairing.id);
    assert_eq!(link["receiving_public_key"], pairing.keys["public_key"]);
    assert!(link.get("poll_token").is_none());
    a.approve_pairing(
        link["pair_id"].as_str().unwrap(),
        link["receiving_public_key"].as_str().unwrap(),
    )
    .unwrap();
    assert!(a
        .post_json("/pairing/lookup", json!({"code":pairing.code}))
        .is_err());
    let approval = fresh.poll_pairing(&pairing).unwrap().unwrap();
    fresh
        .finish_pairing(&pairing, &approval, "local device password 2026")
        .unwrap();
    assert_eq!(fresh.master, a.master);
    let log = a.key_releases().unwrap();
    assert_eq!(log[0]["method"], "pairing");
    assert_eq!(log[0]["outcome"], "released");
}

fn id_of(c: &Sdk) -> String {
    id(&c.account)
}
