//! Throwaway accounts (owner, 6 Dec 2026; docs/reports/misuse-threat-assessment.md fix 3): the
//! test-account header needs the server's secret, signups are limited per client address,
//! guest proof-of-work rises during a registration spike, and a suspension's email hold lasts as
//! long as the suspension. (No disposable-domain block and no plus-address rules: privacy.)
mod common;
use axum::http::HeaderMap;
use common::*;
use serde_json::{json, Value};
use socialhub_server::{limits::Window, test_accounts as t};

const SECRET: &str = "test-account-secret-for-rust-tests-only-0123456789";

fn day(n: u32) -> Window {
    Window::new(None, None, Some(n))
}

fn with_header(value: &str) -> HeaderMap {
    let mut h = HeaderMap::new();
    h.insert(t::TEST_ACCOUNT_HEADER, value.parse().unwrap());
    h
}

/// Sign up from `ip` (and with `test_header`), returning the error text if refused.
fn signup_from(s: &System, name: &str, ip: &str, test_header: Option<&str>) -> Result<Sdk, String> {
    let mut c = s.client();
    c.transport
        .headers
        .insert("X-Forwarded-For".into(), ip.into());
    if let Some(value) = test_header {
        c.transport
            .headers
            .insert("X-SocialHub-Test-Account".into(), value.into());
    }
    let address = email(s, name);
    let (verification, code) = email_code(&mut c, &address);
    c.signup(&address, name, PASSWORD, &verification, &code)
        .map(|_| ())
        .map_err(|e| format!("{e:#}"))?;
    Ok(c)
}

#[test]
fn the_test_account_header_is_ignored_without_the_secret() {
    let s = System::configured(|s| s.test_account_secret = Some(SECRET.into()));
    // As on staging and production: the same server state outside development.
    let mut production = s.state.clone();
    production.settings.development = false;
    assert!(!t::requested(&production, &HeaderMap::new()));
    assert!(
        !t::requested(&production, &with_header("1")),
        "1 is development only"
    );
    assert!(!t::requested(
        &production,
        &with_header("wrong-secret-of-the-same-length-000000000000000")
    ));
    assert!(t::requested(&production, &with_header(SECRET)));
    // An address alone no longer makes a self-erasing account, unless it can't receive mail.
    assert!(!t::at_creation(
        &production,
        &HeaderMap::new(),
        Some("socialhub-check-1a2b@x.dev")
    ));
    assert!(!t::at_creation(
        &production,
        &HeaderMap::new(),
        Some("x+socialhub-smoke-1@x.dev")
    ));
    assert!(t::at_creation(
        &production,
        &HeaderMap::new(),
        Some("robin@example.test")
    ));
    assert!(t::at_creation(
        &production,
        &with_header(SECRET),
        Some("socialhub-check-1a2b@x.dev")
    ));
    // Without a configured secret nothing is honoured outside development.
    production.settings.test_account_secret = None;
    assert!(!t::requested(&production, &with_header(SECRET)));

    // End to end on this (development) server: the secret marks the account.
    signup_from(&s, "ta_secret", "198.51.100.7", Some(SECRET)).unwrap();
    signup_from(&s, "ta_wrong", "198.51.100.7", Some("not-the-secret")).unwrap();
    assert_eq!(
        s.count("SELECT count(*) FROM accounts WHERE synthetic AND username IN ('ta_secret','ta_wrong')"),
        1
    );
    assert_eq!(
        s.count("SELECT count(*) FROM accounts WHERE synthetic AND username='ta_secret'"),
        1
    );

    // The secret has to be long enough to guess.
    let mut weak = socialhub_server::Settings {
        development: true,
        ..Default::default()
    };
    weak.test_account_secret = Some("short".into());
    assert!(weak.validate().is_err());
}

#[test]
fn signups_are_limited_per_client_address() {
    let s = System::configured(|s| {
        s.limits.signups_per_ip = day(2);
        s.test_account_secret = Some(SECRET.into());
    });
    signup_from(&s, "ip_one", "203.0.113.20", None).unwrap();
    signup_from(&s, "ip_two", "10.0.0.9, 203.0.113.20", None).unwrap();
    let refused = signup_from(&s, "ip_three", "203.0.113.20", None)
        .err()
        .unwrap();
    assert!(refused.contains("429: signup_rate_limited"), "{refused}");
    // Another address is not affected, and test runs with the secret are not counted.
    signup_from(&s, "ip_other", "203.0.113.21", None).unwrap();
    signup_from(&s, "ip_test", "203.0.113.20", Some(SECRET)).unwrap();
    // Only keyed hashes, only in Dragonfly: nothing about the address is stored.
    for table in ["accounts", "email_verifications", "login_sessions"] {
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM {table} t WHERE row_to_json(t)::text LIKE '%203.0.113.2%'"
            )),
            0,
            "{table}"
        );
    }
}

/// The challenge the server gives a fresh guest identity.
fn challenge(s: &System) -> Value {
    let mut c = s.client();
    c.prepare_anonymous(PASSWORD).unwrap();
    let a = &c.account;
    let mut proposed = json!({
        "id": a["id"], "auth_public_key": a["auth_public_key"],
        "signing_public_key": a["signing_public_key"],
        "receiving_public_key": a["receiving_public_key"], "platform": "cli",
    });
    if a["pq"].is_object() {
        proposed["pq"] = a["pq"].clone();
    }
    c.post_json("/auth/device/registration-challenge", proposed)
        .unwrap()
}

#[test]
fn guest_proof_of_work_rises_during_a_registration_spike() {
    let s = System::configured(|s| {
        s.anonymous_pow_bits = 4;
        s.limits.per_ip.guest_registrations = Window::default();
        s.limits.guest_pow.per_minute = 3;
        s.limits.guest_pow.step_bits = 4;
        s.limits.guest_pow.max_bits = 12;
    });
    let bits: Vec<u64> = (0..8)
        .map(|_| challenge(&s)["bits"].as_u64().unwrap())
        .collect();
    // A minute boundary can split the run; the rise shows either way, within the bounds.
    assert_eq!(bits[0], 4, "{bits:?}");
    assert!(bits.iter().any(|b| *b == 8), "raised by one step: {bits:?}");
    assert!(bits.iter().all(|b| (4..=12).contains(b)), "{bits:?}");
    // A guest still registers at the raised level (the client reads `bits`).
    let mut g = s.client();
    g.prepare_anonymous(PASSWORD).unwrap();
    g.register_anonymous("cli").unwrap();
    assert!(s.state.local.pow.lock().unwrap().extra() > 0);
}

#[test]
fn a_suspensions_email_hold_lasts_as_long_as_the_suspension() {
    let s = System::new();
    let c = s.user("held_user", false);
    let me = field(&c.account, "id");
    let address = email(&s, "held_user");
    // A CSAM match suspends for ten years.
    s.sql(&format!(
        "INSERT INTO account_restrictions(account_id,suspended_until,note,updated_at,review_required)
         VALUES('{me}', now()+interval '3650 days', 'csam match', now(), true)"
    ));
    s.runtime
        .block_on(socialhub_server::privacy::erase(&s.state, &me))
        .unwrap();
    let hold = s.json(
        "SELECT json_build_object('suspended',suspended_until > now()+interval '3600 days','kept',retain_until >= suspended_until) FROM moderation_holds",
    );
    assert_eq!(hold, json!({"suspended":true,"kept":true}));
    // Years later (well past the old 90 days) the email still can't sign up again.
    s.sql("UPDATE moderation_holds SET suspended_until=suspended_until-interval '400 days', retain_until=retain_until-interval '400 days'");
    s.maintain();
    assert_eq!(s.count("SELECT count(*) FROM moderation_holds"), 1);
    let mut again = s.client();
    let (verification, code) = email_code(&mut again, &address);
    fail(
        again.signup(&address, "held_again", PASSWORD, &verification, &code),
        "403: account_suspended",
    );
    // When the suspension ends, the hold goes with it.
    s.sql("UPDATE moderation_holds SET suspended_until=now()-interval '1 minute', retain_until=now()-interval '1 minute'");
    s.maintain();
    assert_eq!(s.count("SELECT count(*) FROM moderation_holds"), 0);
}
