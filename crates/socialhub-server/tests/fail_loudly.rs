//! Fail loudly, admin only (owner, 6 Dec 2026; docs/reports/misuse-threat-assessment.md fix 2):
//! no CSAM provider means "unavailable", never "no match"; the provider state is for the admin
//! only; and the abuse-prone limits keep working in-process while Dragonfly is unreachable.
//! (The nudity "unknown" case is in tests/sightengine_outage.rs.) Generated images only.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;
use socialhub_server::limits::Window;

fn token() -> String {
    format!("SH{}", &uuid::Uuid::new_v4().simple().to_string()[..12])
}

/// The admin emails of this test of one kind.
fn mails(token: &str, kind: &str) -> Vec<Value> {
    [
        "../../.local/development-mailbox",
        ".local/development-mailbox",
    ]
    .iter()
    .filter_map(|d| std::fs::read_dir(d).ok())
    .flatten()
    .flatten()
    .filter_map(|f| std::fs::read_to_string(f.path()).ok())
    .filter_map(|t| serde_json::from_str::<Value>(&t).ok())
    .filter(|m| m["kind"] == kind && m["subject"].as_str().is_some_and(|s| s.contains(token)))
    .collect()
}

fn png(w: u32, h: u32, rgb: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(w, h, image::Rgb(rgb))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

fn post_photo(c: &mut Sdk, text: &str) -> anyhow::Result<Value> {
    post_colored_photo(c, text, [30, 120, 200])
}

fn post_colored_photo(c: &mut Sdk, text: &str, rgb: [u8; 3]) -> anyhow::Result<Value> {
    let full = png(1600, 1200, rgb);
    let mut m = c
        .prepare_media(&mut MemorySource(&full), "post", None, None)
        .unwrap();
    c.upload_media(&m, &mut MemorySource(&full)).unwrap();
    c.add_variant(&mut m, "feed", &png(1280, 960, rgb)).unwrap();
    c.add_preview(&mut m, &png(480, 360, rgb)).unwrap();
    c.post_with_media(text, "public", None, &[m])
}

#[test]
fn without_a_csam_provider_public_pictures_wait_and_the_admin_is_emailed_once() {
    let t = token();
    let s = System::configured(|s| {
        s.product_name = t.clone();
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        // A server started without SOCIALHUB_CSAM (or with a broken one).
        s.csam.hash_providers = vec![];
    });
    let mut alice = s.user("alice", true);

    let first = post_photo(&mut alice, "a picture").unwrap();
    assert_eq!(first["status"], "pending_moderation", "{first}");
    assert_eq!(first["moderation"]["cause"], "csam_unavailable");
    let second = post_photo(&mut alice, "another").unwrap();
    assert_eq!(second["status"], "pending_moderation");
    // Text needs no CSAM matching: published as usual.
    assert_eq!(
        alice.post("just words", "public", None).unwrap()["status"],
        "published"
    );
    // One urgent email for the admin, not one per post (the author sees only "pending").
    let down = mails(&t, "provider_down");
    assert_eq!(down.len(), 1, "{down:?}");
    assert_eq!(down[0]["provider"], "csam");
    assert_eq!(down[0]["problem"], "not_configured");
    assert!(down[0]["subject"].as_str().unwrap().starts_with("URGENT"));
    assert_eq!(down[0]["email"], "admin@example.test");

    // Retries never give up into a person's review queue: nobody may publish the pictures
    // unchecked, so they keep waiting (and no "waits for review" email).
    for _ in 0..10 {
        s.sql("UPDATE posts SET created_at=now()-interval '2 hours', moderation=moderation-'next_attempt_at' WHERE status='pending_moderation'");
        s.maintain();
    }
    for post in [&first, &second] {
        let row = s.json(&format!(
            "SELECT json_build_object('status',status,'cause',moderation->'cause') FROM posts WHERE id='{}'",
            id(post)
        ));
        assert_eq!(
            row,
            json!({"status":"pending_moderation","cause":"csam_unavailable"})
        );
    }
    assert!(mails(&t, "review").is_empty());
    assert_eq!(mails(&t, "provider_down").len(), 1, "deduplicated");
    assert_eq!(
        s.json("SELECT to_json(problem) FROM provider_status WHERE provider='csam'"),
        json!("not_configured")
    );
}

#[test]
fn beta_releases_wait_for_jev_and_are_logged_notified_and_rechecked() {
    let t = token();
    let mut system = System::configured(|s| {
        s.product_name = t.clone();
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.csam.hash_providers.clear();
        s.beta_public_media_without_csam = true;
        s.ai_detection.provider = "mock_quota".into();
    });
    let mut alice = system.user("alice", true);
    let first = post_photo(&mut alice, "a picture").unwrap();
    assert_eq!(first["status"], "published", "{first}");
    assert_eq!(first["moderation"]["beta_csam_deferred"], true);
    assert_eq!(first["moderation"]["ai_detection_deferred"], true);
    let unreadable = post_colored_photo(&mut alice, "another picture", [128, 128, 0]).unwrap();
    assert_eq!(unreadable["status"], "pending_moderation");
    assert_eq!(unreadable["moderation"]["cause"], "beta_jev_unavailable");
    assert_eq!(system.count("SELECT count(*) FROM beta_csam_rechecks"), 1);

    // Reproduce a pending post from before the beta config was deployed. Its old retry is
    // scheduled far into the future, but the new config should re-evaluate it now.
    let waiting = post_photo(&mut alice, "waiting for hash checks").unwrap();
    system.sql(&format!(
        "DELETE FROM beta_csam_rechecks WHERE post_id='{id}';
         UPDATE posts SET status='pending_moderation', created_at=now()-interval '2 minutes',
           moderation=jsonb_build_object('cause','csam_unavailable','next_attempt_at',(now()+interval '1 hour')::text)
           WHERE id='{id}'",
        id=id(&waiting)
    ));
    system.maintain();
    assert_eq!(system.count("SELECT count(*) FROM beta_csam_rechecks"), 2);
    system.sql("UPDATE beta_csam_rechecks SET published_at=now()-interval '2 minutes'");
    system.maintain();
    system.maintain();
    let digest = mails(&t, "beta_csam_release");
    assert_eq!(digest.len(), 1);
    assert_eq!(digest[0]["posts"].as_array().unwrap().len(), 2);

    system.state.settings.csam.hash_providers = vec!["mock".into()];
    system.maintain();
    assert_eq!(
        system.count("SELECT count(*) FROM beta_csam_rechecks WHERE result='clean'"),
        2
    );
}

#[test]
fn the_provider_state_is_for_the_admin_only() {
    let s = System::configured(|s| {
        s.moderation.admin_email = Some("admin@example.test".into());
    });
    let anyone = s.request("GET", "/health/providers", None, json!(null));
    assert_eq!(anyone.status(), 401);
    let mut user = s.user("someone", false);
    let refused = s.request("GET", "/health/providers", user.token.as_str(), json!(null));
    assert_eq!(refused.status(), 403);
    assert_eq!(refused.json::<Value>().unwrap()["detail"], "admin_required");
    // A guest is not the admin either.
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("cli").unwrap();
    let refused = s.request(
        "GET",
        "/health/providers",
        guest.token.as_str(),
        json!(null),
    );
    assert_eq!(refused.status(), 403);
    // The admin's own session sees it.
    s.sql(&format!(
        "UPDATE accounts SET email='Admin@Example.test' WHERE id='{}'",
        id(&user.account)
    ));
    let health = s.request("GET", "/health/providers", user.token.as_str(), json!(null));
    assert_eq!(health.status(), 200);
    let health: Value = health.json().unwrap();
    assert!(health["providers"].is_object() && health["configured"]["csam"] == true);
    let _ = user.get("/me");
}

#[test]
fn abuse_prone_limits_hold_in_process_while_dragonfly_is_unreachable() {
    let s = System::configured(|s| {
        // Nothing listens there: every Dragonfly call fails at once.
        s.redis_url = "redis://127.0.0.1:1/0".into();
        s.anonymous_pow_bits = 0;
        s.limits.signups_per_ip = Window::new(None, None, Some(4));
        // Counted separately for registration-challenge and register (docs/specs/rate-limits.md).
        s.limits.per_ip.guest_registrations = Window::new(None, None, Some(2));
        s.limits.account.reports = Window::new(None, None, Some(1));
        s.limits.message_requests = Window::new(None, None, Some(1));
    });
    // Signup: four accounts from this address, the fifth is refused.
    let mut alice = s.user("dfa_alice", false);
    let bob = s.user("dfa_bob", false);
    let carol = s.user("dfa_carol", false);
    let mut dave = s.user("dfa_dave", false);
    let mut fifth = s.client();
    let address = email(&s, "dfa_fifth");
    let (verification, code) = email_code(&mut fifth, &address);
    fail(
        fifth.signup(&address, "dfa_fifth", PASSWORD, &verification, &code),
        "429: signup_rate_limited",
    );
    // Guest registration: two a day for each of challenge and register; the third guest's
    // challenge is refused.
    for _ in 0..2 {
        let mut g = s.client();
        g.prepare_anonymous(PASSWORD).unwrap();
        g.register_anonymous("cli").unwrap();
    }
    let mut g = s.client();
    g.prepare_anonymous(PASSWORD).unwrap();
    fail(
        g.register_anonymous("cli"),
        "429: registration_rate_limited",
    );
    // Message requests: one a day here.
    alice
        .send_message_request(&field(&bob.account, "id"), "Hi")
        .unwrap();
    fail(
        alice.send_message_request(&field(&carol.account, "id"), "Hi"),
        "message_request_rate_limited",
    );
    // Reports: one a day here (a second report of the same target returns the first one, so
    // the refused one is about someone else).
    let bob_id = field(&bob.account, "id");
    dave.report("profile", &bob_id, "spam", "", json!({"text":"bob"}))
        .unwrap();
    let carol_id = field(&carol.account, "id");
    fail(
        dave.report(
            "profile",
            &carol_id,
            "harassment",
            "",
            json!({"text":"carol"}),
        ),
        "429: report_rate_limited",
    );
    assert!(!s.state.local.fallback.is_empty(), "counted in-process");
}

#[test]
fn shield_pdq_holds_on_errors_blocks_matches_and_rechecks_beta_posts() {
    use axum::{
        body::Bytes,
        http::{HeaderMap, StatusCode},
        routing::post,
        Router,
    };
    use base64::{engine::general_purpose::STANDARD, Engine};
    use std::sync::{
        atomic::{AtomicU8, Ordering},
        mpsc, Arc,
    };

    let mode = Arc::new(AtomicU8::new(0));
    let (observed, requests) = mpsc::channel();
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    listener.set_nonblocking(true).unwrap();
    let endpoint = format!("http://{}/v1/pdq", listener.local_addr().unwrap());
    let reply_mode = Arc::clone(&mode);
    std::thread::spawn(move || {
        tokio::runtime::Runtime::new().unwrap().block_on(async {
            let router = Router::new().route(
                "/v1/pdq",
                post(move |headers: HeaderMap, bytes: Bytes| {
                    let mode = reply_mode.load(Ordering::SeqCst);
                    let observed = observed.clone();
                    async move {
                        let request: Value = serde_json::from_slice(&bytes).unwrap();
                        observed.send((headers, bytes)).unwrap();
                        let hashes = request["hashes"].as_array().unwrap();
                        let classification = match mode {
                            1 => "harmful-abusive-material",
                            4 => "unknown",
                            _ => "no-known-match",
                        };
                        let entries: serde_json::Map<String, Value> = if mode == 3 {
                            serde_json::Map::new()
                        } else {
                            hashes.iter().map(|hash| (hash.as_str().unwrap().to_owned(), json!({
                            "classification": classification,
                            "near_match_details": [{"private_provider_detail": "discard me"}]
                        }))).collect()
                        };
                        let status = if mode == 2 {
                            StatusCode::SERVICE_UNAVAILABLE
                        } else {
                            StatusCode::OK
                        };
                        (status, axum::Json(json!({"scanned_hashes": entries})))
                    }
                }),
            );
            axum::serve(tokio::net::TcpListener::from_std(listener).unwrap(), router)
                .await
                .unwrap();
        });
    });

    let configure = |s: &mut socialhub_server::Settings| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.beta_public_media_without_csam = true;
        s.csam.arachnid_url = endpoint.clone();
        s.csam.arachnid_user = Some("test-user".into());
        s.csam.arachnid_token = Some("test-pass".into());
    };
    let mut system = System::configured(|s| {
        configure(s);
        s.csam.hash_providers.clear();
    });
    let mut alice = system.user("pdq_alice", true);
    let beta = post_photo(&mut alice, "published under the beta rule").unwrap();
    assert_eq!(beta["moderation"]["beta_csam_deferred"], true);
    assert!(requests.try_recv().is_err());

    // Enable the real adapter against the loopback mock. The beta flag remains true to test
    // that the presence of the provider disables the exception, including during an outage.
    system.state.settings.csam.hash_providers = vec!["arachnid".into()];
    system.maintain();
    assert_eq!(
        system.count("SELECT count(*) FROM beta_csam_rechecks WHERE result='clean'"),
        1
    );

    let system = System::configured(|s| {
        configure(s);
        s.csam.hash_providers = vec!["arachnid".into()];
    });
    let mut alice = system.user("pdq_alice_after", true);
    let clean = post_photo(&mut alice, "clean public photo").unwrap();
    assert_eq!(clean["status"], "published");
    assert_ne!(clean["moderation"]["beta_csam_deferred"], true);
    for failure in [2, 3, 4] {
        mode.store(failure, Ordering::SeqCst);
        let held =
            post_photo(&mut alice, &format!("waiting for the hash check {failure}")).unwrap();
        assert_eq!(held["status"], "pending_moderation");
        assert_eq!(held["moderation"]["cause"], "csam_unavailable");
    }
    mode.store(1, Ordering::SeqCst);
    fail(
        post_photo(&mut alice, "blocked public photo"),
        "media_not_allowed",
    );
    assert_eq!(
        system.count("SELECT count(*) FROM csam_reports WHERE provider='arachnid' AND objects=0"),
        1
    );
    assert_eq!(
        system.json("SELECT detail FROM csam_reports"),
        json!({"classification":"harmful-abusive-material"})
    );

    let requests: Vec<_> = requests.try_iter().collect();
    assert_eq!(requests.len(), 6);
    for (headers, body) in requests {
        assert_eq!(headers["content-type"], "application/json");
        assert_eq!(
            headers["authorization"],
            format!("Basic {}", STANDARD.encode("test-user:test-pass"))
        );
        let request: Value = serde_json::from_slice(&body).unwrap();
        let hashes = request["hashes"].as_array().unwrap();
        assert!(!hashes.is_empty());
        assert_eq!(
            body.as_ref(),
            serde_json::to_vec(&json!({"hashes": hashes})).unwrap()
        );
        for hash in hashes {
            assert_eq!(STANDARD.decode(hash.as_str().unwrap()).unwrap().len(), 32);
        }
    }
}
