//! Rate limits and payload caps (docs/specs/rate-limits.md) at their boundaries: N allowed,
//! N+1 refused with the scope's code, guests below accounts, guest limits per client IP, and
//! the guest file rule. Tests use day windows with small numbers so a run never straddles a
//! window boundary in practice.
mod common;
use common::*;
use serde_json::json;
use socialhub_server::limits::Window;

fn day(n: u32) -> Window {
    Window::new(None, None, Some(n))
}

fn guest(s: &System, ip: Option<&str>) -> Sdk {
    let mut c = s.client();
    if let Some(ip) = ip {
        c.transport
            .headers
            .insert("X-Forwarded-For".into(), ip.into());
    }
    c.prepare_anonymous(PASSWORD).unwrap();
    c.register_anonymous("cli").unwrap();
    c
}

/// `scanner` scans `issuer`'s current code and returns the request id.
fn scan(scanner: &mut Sdk, issuer: &mut Sdk) -> anyhow::Result<String> {
    let code = issuer.connection_code()?;
    Ok(id(
        &scanner.scan_connection_code(code["token"].as_str().unwrap())?
    ))
}

/// A guest and an account, connected, in a one-to-one chat both have joined.
fn guest_chat(s: &System, name: &str) -> (Sdk, Sdk, String) {
    let mut g = guest(s, None);
    let mut a = s.user(name, false);
    g.publish_device().unwrap();
    a.publish_device().unwrap();
    let r = scan(&mut g, &mut a).unwrap();
    a.accept_connection(&r).unwrap();
    let chat = g.create_chat(&[id(&a.account)]).unwrap();
    a.sync_chat(&chat).unwrap();
    (g, a, chat)
}

#[test]
fn chat_messages_are_limited_per_tier_and_guests_cannot_send_files_or_large_messages() {
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.limits.guest.messages = day(3);
        settings.limits.account.messages = day(5);
    });
    let (mut g, mut a, chat) = guest_chat(&s, "limit_account");
    // Guests: a 16 KiB cap so files cannot travel inline (checked before the rate limit).
    let big = "x".repeat(17 * 1024);
    fail(g.send_chat(&chat, &big), "413: message_too_large");
    assert!(g.state["outbox"].is_null());
    // The server enforces it too (skip the core's own check): the refused message is dropped.
    g.account["anonymous"] = json!(false);
    fail(g.send_chat(&chat, &big), "413: message_too_large");
    g.account["anonymous"] = json!(true);
    assert!(g.state["outbox"].is_null());
    for n in 0..3 {
        g.send_chat(&chat, &format!("guest {n}")).unwrap();
    }
    fail(g.send_chat(&chat, "guest 3"), "429: message_rate_limited");
    assert!(g.state["outbox"].is_null());
    assert_eq!(messages(&mut a, &chat), ["guest 0", "guest 1", "guest 2"]);
    // The account is allowed more, and its larger messages pass.
    a.send_chat(&chat, &"y".repeat(17 * 1024)).unwrap();
    for n in 1..5 {
        a.send_chat(&chat, &format!("account {n}")).unwrap();
    }
    fail(a.send_chat(&chat, "account 5"), "429: message_rate_limited");

    // Guests receive files from accounts but cannot send any, for any purpose.
    let mut b = s.user("limit_files", false);
    b.publish_device().unwrap();
    let mut g2 = guest(&s, None);
    g2.publish_device().unwrap();
    let r = scan(&mut g2, &mut b).unwrap();
    b.accept_connection(&r).unwrap();
    let files = b.create_chat(&[id(&g2.account)]).unwrap();
    g2.sync_chat(&files).unwrap();
    let sent = b
        .send_chat_file(&files, "a file", b"hello guest", "hi.txt")
        .unwrap();
    assert_eq!(
        g2.download_chat_file(&files, &id(&sent)).unwrap(),
        b"hello guest"
    );
    fail(
        g2.send_chat_file(&files, "no", b"guest file", "g.txt"),
        "account_required",
    );
    for purpose in ["chat", "history_relay", "contact"] {
        fail(
            g2.post_json(
                "/attachments",
                json!({"id":socialhub_client_core::uid(),"purpose":purpose,"conversation_id":files,"size":64,"digest":"0".repeat(64)}),
            ),
            "403: account_required",
        );
    }
    fail(
        g2.post_json(
            "/media",
            json!({"id":socialhub_client_core::uid(),"purpose":"chat","conversation_id":files,"size":64,"chunk_count":1}),
        ),
        "403: account_required",
    );
}

#[test]
fn connection_requests_are_limited_per_tier_and_per_guest_ip() {
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.limits.guest.connection_requests = day(2);
        settings.limits.account.connection_requests = day(3);
        settings.limits.per_ip.guest_connection_requests = day(3);
    });
    let mut issuers: Vec<Sdk> = (0..6)
        .map(|n| s.user(&format!("issuer_{n}"), true))
        .collect();
    // Two proxies' entries after the client address are skipped: same client IP.
    let mut g1 = guest(&s, Some("203.0.113.7, 10.0.0.1"));
    let mut g2 = guest(&s, Some("203.0.113.7"));
    scan(&mut g1, &mut issuers[0]).unwrap();
    scan(&mut g1, &mut issuers[1]).unwrap();
    fail(
        scan(&mut g1, &mut issuers[2]),
        "429: connection_rate_limited",
    );
    // A second guest behind the same address: the IP has one request left.
    scan(&mut g2, &mut issuers[2]).unwrap();
    fail(
        scan(&mut g2, &mut issuers[3]),
        "429: connection_rate_limited",
    );
    // Another address is unaffected.
    let mut g3 = guest(&s, Some("198.51.100.20"));
    scan(&mut g3, &mut issuers[3]).unwrap();

    // Accounts: QR scans and remote requests share the account's (larger) allowance.
    s.sql("DELETE FROM connection_codes"); // the guests exhausted the current slots
    let mut account = s.user("requester", true);
    scan(&mut account, &mut issuers[0]).unwrap();
    scan(&mut account, &mut issuers[1]).unwrap();
    account
        .request_connection(&id(&issuers[4].account), None)
        .unwrap();
    fail(
        account.request_connection(&id(&issuers[5].account), None),
        "429: connection_rate_limited",
    );
    // A refused attempt is not counted, and repeating an existing request is free.
    assert_eq!(
        s.count("SELECT count(*) FROM connection_requests WHERE state='pending'"),
        7
    );
}

#[test]
fn qr_connections_are_limited_at_redemption_per_tier() {
    // Codes are made on the device (docs/specs/offline-qr.md): showing one costs nothing, and
    // the per-tier limit counts connections, for whoever shows the code and whoever scans.
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.limits.guest.qr_codes = day(2);
        settings.limits.account.qr_codes = day(3);
    });
    let mut g = guest(&s, None);
    for _ in 0..30 {
        g.connection_code().unwrap();
    }
    assert_eq!(s.count("SELECT count(*) FROM connection_codes"), 0);
    // The guest showing the code: two connections a day.
    let mut scanners: Vec<Sdk> = (0..3)
        .map(|i| s.user(&format!("qr_scan_{i}"), false))
        .collect();
    scan(&mut scanners[0], &mut g).unwrap();
    scan(&mut scanners[1], &mut g).unwrap();
    let refused = scan(&mut scanners[2], &mut g);
    assert!(
        refused
            .as_ref()
            .is_err_and(|e| e.to_string() == "429: qr_rate_limited"),
        "{refused:?}"
    );
    // The account scanning: three a day, whoever shows the code.
    let mut a = s.user("qr_account", false);
    let mut issuers: Vec<Sdk> = (0..4)
        .map(|i| s.user(&format!("qr_issuer_{i}"), false))
        .collect();
    for issuer in issuers.iter_mut().take(3) {
        scan(&mut a, issuer).unwrap();
    }
    let refused = scan(&mut a, &mut issuers[3]);
    assert!(
        refused
            .as_ref()
            .is_err_and(|e| e.to_string() == "429: qr_rate_limited"),
        "{refused:?}"
    );
    // Scanning the same code again returns the same request and is not counted.
    let code = issuers[0].connection_code().unwrap();
    let mut b = s.user("qr_again", false);
    let token = code["token"].as_str().unwrap();
    let first = b.scan_connection_code(token).unwrap();
    for _ in 0..5 {
        assert_eq!(b.scan_connection_code(token).unwrap(), first);
    }
}

#[test]
fn guest_registrations_and_username_checks_are_limited_per_ip_with_retry_after() {
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.limits.per_ip.guest_registrations = day(2);
        settings.limits.per_ip.username_checks = day(3);
    });
    guest(&s, Some("192.0.2.44"));
    guest(&s, Some("10.1.1.1, 192.0.2.44"));
    let mut third = s.client();
    third
        .transport
        .headers
        .insert("X-Forwarded-For".into(), "192.0.2.44".into());
    third.prepare_anonymous(PASSWORD).unwrap();
    fail(
        third.register_anonymous("cli"),
        "429: registration_rate_limited",
    );
    guest(&s, Some("192.0.2.45"));

    let check = |ip: &str| {
        reqwest::blocking::Client::new()
            .get(format!("{}/auth/username?name=some_name", s.base))
            .header("X-Forwarded-For", ip)
            .send()
            .unwrap()
    };
    for _ in 0..3 {
        assert_eq!(check("192.0.2.50").status(), 200);
    }
    let refused = check("192.0.2.50");
    assert_eq!(refused.status(), 429);
    let retry: u64 = refused.headers()["retry-after"]
        .to_str()
        .unwrap()
        .parse()
        .unwrap();
    assert!((1..=86_400).contains(&retry));
    assert_eq!(
        refused.json::<serde_json::Value>().unwrap()["detail"],
        "rate_limited"
    );
    assert_eq!(check("192.0.2.51").status(), 200);
}
