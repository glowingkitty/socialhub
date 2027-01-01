//! The guest limit and the operator's numbers and warnings
//! (docs/specs/guest-limit-and-numbers.md).
mod common;
use chrono::{DateTime, Duration, Utc};
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;
use socialhub_server::{audit::Operator, guest_limit, limits::Window, numbers};
use std::{
    io::{Read, Write},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Barrier, Mutex,
    },
};

const FULL: &str = "403: guest_signup_full";
const GUESTS: &str = "SELECT count(*) FROM accounts WHERE email IS NULL AND NOT synthetic";

fn system(configure: impl FnOnce(&mut socialhub_server::Settings)) -> System {
    System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.limits.per_ip.guest_registrations = Window::default();
        configure(settings);
    })
}
/// Guests that are simply there.
fn seed(s: &System, n: i64, created: &str) {
    s.sql(&format!(
        "INSERT INTO accounts(id,auth_public_key,signing_public_key,receiving_public_key,device_origin,share_met_history,created_at)
         SELECT gen_random_uuid()::text, gen_random_uuid()::text, gen_random_uuid()::text, gen_random_uuid()::text, true, false, {created}
           FROM generate_series(1,{n})"
    ));
}
fn set_limit(s: &System, n: u32) -> Value {
    let op = Operator::new("test owner").unwrap();
    s.runtime
        .block_on(guest_limit::set(&s.state, &op, n, "more room"))
        .unwrap()
}
fn prepared(s: &System, address: &str) -> Sdk {
    prepared_on(s, Http::network(), address)
}
fn prepared_on(s: &System, network: reqwest::blocking::Client, address: &str) -> Sdk {
    let mut c = Sdk::new(&s.base, Http::on(&s.base, network)).unwrap();
    c.transport
        .headers
        .insert("X-Forwarded-For".into(), address.into());
    c.prepare_anonymous(PASSWORD).unwrap();
    c
}

#[test]
fn two_hundred_at_once_from_many_addresses_fill_exactly_the_last_place() {
    let s = system(|_| {});
    assert_eq!(
        s.count("SELECT value FROM server_limits WHERE name='guests'"),
        500
    );
    seed(&s, 499, "now() - interval '2 days'");
    const PEOPLE: usize = 200;
    // Everyone has a phone of their own. Making an identity is heavy, so a few at a time; then
    // all register at the same moment, and the refused ones again once the limit is raised.
    let heavy: Vec<Mutex<()>> = (0..8).map(|_| Mutex::new(())).collect();
    let (start, done, again) = (
        Barrier::new(PEOPLE),
        Barrier::new(PEOPLE + 1),
        Barrier::new(PEOPLE + 1),
    );
    let network = Http::network();
    let (first, second) = std::thread::scope(|scope| {
        let people: Vec<_> = (0..PEOPLE)
            .map(|i| {
                let (s, heavy, start, done, again) = (&s, &heavy, &start, &done, &again);
                let network = network.clone();
                scope.spawn(move || {
                    let mut c = {
                        let _turn = heavy[i % heavy.len()].lock().unwrap();
                        prepared_on(s, network, &format!("198.51.100.{}", i + 1))
                    };
                    let register = |c: &mut Sdk| {
                        c.register_anonymous("cli")
                            .map(|_| ())
                            .map_err(|e| e.to_string())
                    };
                    start.wait();
                    let first = register(&mut c);
                    done.wait();
                    again.wait();
                    let second = first.is_err().then(|| register(&mut c));
                    (first, second)
                })
            })
            .collect();
        done.wait();
        let full = s.count(GUESTS);
        // Raised while it runs, without a restart: exactly the new places are given.
        set_limit(&s, 530);
        again.wait();
        assert_eq!(full, 500);
        people
            .into_iter()
            .map(|t| t.join().unwrap())
            .unzip::<_, _, Vec<_>, Vec<_>>()
    });
    assert_eq!(first.iter().filter(|a| a.is_ok()).count(), 1);
    assert_eq!(second.iter().flatten().filter(|a| a.is_ok()).count(), 30);
    for refused in first
        .iter()
        .chain(second.iter().flatten())
        .filter_map(|a| a.as_ref().err())
    {
        assert!(refused.starts_with(FULL), "{refused}");
    }
    assert_eq!(s.count(GUESTS), 530);
}

#[test]
fn a_full_server_keeps_its_guests_and_frees_places() {
    let s = system(|_| {});
    set_limit(&s, 3);
    let mut first = prepared(&s, "203.0.113.1");
    first.register_anonymous("cli").unwrap();
    let mut second = prepared(&s, "203.0.113.2");
    second.register_anonymous("cli").unwrap();
    let mut third = prepared(&s, "203.0.113.3");
    third.register_anonymous("cli").unwrap();
    let mut waiting = prepared(&s, "203.0.113.4");

    // The answer is the code and nothing else: no number of guests, no limit.
    let keys = json!({"id":waiting.account["id"],"auth_public_key":waiting.account["auth_public_key"],
        "signing_public_key":waiting.account["signing_public_key"],"receiving_public_key":waiting.account["receiving_public_key"],"platform":"cli"});
    let refused = s.request(
        "POST",
        "/auth/device/registration-challenge",
        None,
        keys.clone(),
    );
    assert_eq!(refused.status(), 403);
    assert_eq!(
        refused.json::<Value>().unwrap(),
        json!({"detail": guest_limit::FULL_CODE})
    );
    // Apps from before the limit find codes they have a sentence for.
    assert!(guest_limit::FULL_CODE.contains("signup_full"));
    assert!(guest_limit::FULL_CODE.contains("registration_rate_limited"));

    // Everyone who is in goes on working, also far above a lowered limit; they can renew their
    // session and connect.
    set_limit(&s, 1);
    first.refresh_anonymous().unwrap();
    let code = second.connection_code().unwrap();
    let request = first
        .scan_connection_code(code["token"].as_str().unwrap())
        .unwrap();
    second.accept_connection(&id(&request)).unwrap();
    fail(waiting.register_anonymous("cli"), FULL);
    // A device repeating its registration because the answer got lost is not turned away.
    assert!(!second.token.is_null());
    second.token = Value::Null;
    second.register_anonymous("cli").unwrap();

    // A guest who signs up frees the place at once, and so does one who is deleted.
    set_limit(&s, 3);
    let address = email(&s, "third");
    let (vid, code) = email_code(&mut third, &address);
    third.prepare_upgrade_password(PASSWORD).unwrap();
    third
        .upgrade_anonymous(&address, "third", &vid, &code)
        .unwrap();
    waiting.register_anonymous("cli").unwrap();
    let mut fifth = prepared(&s, "203.0.113.5");
    fail(fifth.register_anonymous("cli"), FULL);
    s.runtime
        .block_on(socialhub_server::privacy::erase(
            &s.state,
            &id(&waiting.account),
        ))
        .unwrap();
    fifth.register_anonymous("cli").unwrap();
    assert_eq!(s.count(GUESTS), 3);

    // Our own test runs take no place and need none.
    let mut test_run = prepared(&s, "203.0.113.6");
    test_run
        .transport
        .headers
        .insert("X-SocialHub-Test-Account".into(), "1".into());
    test_run.register_anonymous("cli").unwrap();
    assert_eq!(s.count(GUESTS), 3);

    // Accounts are never limited by it, and every change is on record.
    s.user("plus_person", true);
    let shown = s.runtime.block_on(guest_limit::show(&s.state)).unwrap();
    assert_eq!(shown, json!({"limit":3,"guests":3,"free":0}));
    assert_eq!(
        s.json("SELECT json_agg(json_build_object('by',operator,'why',reason,'d',detail) ORDER BY id) FROM moderator_audit WHERE action='guest_limit_set'"),
        json!([{"by":"test owner","why":"more room","d":{"from":500,"to":3}},
               {"by":"test owner","why":"more room","d":{"from":3,"to":1}},
               {"by":"test owner","why":"more room","d":{"from":1,"to":3}}])
    );
    let op = Operator::new("test owner").unwrap();
    assert!(s
        .runtime
        .block_on(guest_limit::set(&s.state, &op, 9, "  "))
        .is_err());
}

fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    core.call(op, &args, None)
        .unwrap_or_else(|e| panic!("{op}: {e:#}"))
}

#[test]
fn without_a_guest_place_signing_up_keeps_everything_on_the_device() {
    let s = system(|_| {});
    let mut owner = s.user("code_owner", false);
    set_limit(&s, 0);
    let mut core = AppleCore::new(&s.base).unwrap();
    ok(&mut core, "guest_start", json!({"name":"Nora"}));
    let before = ok(&mut core, "status", json!({}))["account"]["id"].clone();
    let form = json!({"name":"Typed before","notes":"from the train","accounts":[]});
    ok(&mut core, "contact_save", json!({"form":form}));
    fail(core.call("guest_connect", &json!({}), None), FULL);

    // The app's usual sign-up steps, now without becoming a guest first.
    ok(&mut core, "signup_prepare", json!({"password":PASSWORD}));
    let address = email(&s, "nora");
    let sent = ok(&mut core, "email_code", json!({"email":address}));
    let vid = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&vid);
    let wrong = if code == "000000" { "111111" } else { "000000" };
    let signup = |code: &str| json!({"email":address,"username":"nora","password":PASSWORD,"verification_id":vid,"code":code});
    assert!(core.call("signup", &signup(wrong), None).is_err());
    assert_eq!(ok(&mut core, "status", json!({}))["anonymous"], true);
    let status = ok(&mut core, "signup", signup(&code));
    assert_eq!(status["anonymous"], false);
    assert_eq!(status["account"]["id"], before, "the same identity");
    let profile = ok(&mut core, "profile", json!({}));
    assert_eq!(profile["shared"]["name"], "Nora", "{profile}");
    assert!(ok(&mut core, "contacts", json!({}))
        .to_string()
        .contains("Typed before"));
    assert_eq!(s.count(GUESTS), 0);

    // What they wanted to do works now.
    let token = owner.connection_code().unwrap()["token"].clone();
    ok(&mut core, "connection_scan", json!({"token":token}));

    // The same when the server's answer gets lost: the account is there and opens.
    let mut lost = prepared(&s, "203.0.113.20");
    lost.prepare_upgrade_password(PASSWORD).unwrap();
    let address = email(&s, "lost");
    let (vid, code) = email_code(&mut lost, &address);
    lost.transport.lose_response = Some(("POST".into(), "/auth/signup".into()));
    lost.signup_unregistered(&address, "lost", &vid, &code, false)
        .unwrap();
    assert_eq!(lost.account["username"], "lost");
    let mut again = s.client();
    sign_in(&mut again, &address, PASSWORD).unwrap();
}

#[test]
fn someone_who_signed_up_is_not_deleted_like_an_inactive_guest() {
    let s = system(|_| {});
    let mut guest = prepared(&s, "203.0.113.30");
    guest.register_anonymous("cli").unwrap();
    let mut member = prepared(&s, "203.0.113.31");
    member.register_anonymous("cli").unwrap();
    let address = email(&s, "member");
    let (vid, code) = email_code(&mut member, &address);
    member.prepare_upgrade_password(PASSWORD).unwrap();
    member
        .upgrade_anonymous(&address, "member", &vid, &code)
        .unwrap();
    s.sql("UPDATE accounts SET last_seen_at=now()-interval '200 days'");
    s.maintain();
    assert_eq!(s.count(GUESTS), 0);
    assert_eq!(
        s.count("SELECT count(*) FROM accounts WHERE username='member'"),
        1
    );
}

// ---- numbers and warnings -----------------------------------------------------------------

/// A webhook on this machine that keeps what arrives; `broken` makes it refuse.
struct Webhook {
    url: String,
    got: Arc<Mutex<Vec<String>>>,
    broken: Arc<AtomicBool>,
}
fn webhook() -> Webhook {
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}/hook", listener.local_addr().unwrap());
    let (got, broken) = (
        Arc::new(Mutex::new(vec![])),
        Arc::new(AtomicBool::new(false)),
    );
    let (seen, refuse) = (got.clone(), broken.clone());
    std::thread::spawn(move || {
        for stream in listener.incoming() {
            let Ok(mut stream) = stream else { return };
            let (mut raw, mut part) = (vec![], [0u8; 4096]);
            let body = loop {
                let n = stream.read(&mut part).unwrap_or(0);
                raw.extend_from_slice(&part[..n]);
                let text = String::from_utf8_lossy(&raw).into_owned();
                if let Some((head, body)) = text.split_once("\r\n\r\n") {
                    let length = head
                        .lines()
                        .find_map(|l| {
                            l.to_lowercase()
                                .strip_prefix("content-length:")
                                .map(|v| v.trim().parse::<usize>().unwrap())
                        })
                        .unwrap_or(0);
                    if body.len() >= length {
                        break body.to_owned();
                    }
                }
                if n == 0 {
                    break String::new();
                }
            };
            let status = if refuse.load(Ordering::SeqCst) {
                "500 No"
            } else {
                let v: Value = serde_json::from_str(&body).unwrap();
                seen.lock()
                    .unwrap()
                    .push(v["content"].as_str().unwrap().to_owned());
                "204 No Content"
            };
            let _ = stream.write_all(
                format!("HTTP/1.1 {status}\r\ncontent-length: 0\r\nconnection: close\r\n\r\n")
                    .as_bytes(),
            );
        }
    });
    Webhook { url, got, broken }
}
/// The operator's emails for this test's own address.
fn mails(address: &str) -> Vec<Value> {
    std::fs::read_dir(".local/development-mailbox")
        .map(|dir| {
            dir.flatten()
                .filter_map(|f| {
                    serde_json::from_slice::<Value>(&std::fs::read(f.path()).ok()?).ok()
                })
                .filter(|m| m["email"] == address)
                .collect()
        })
        .unwrap_or_default()
}
fn observed(reports: bool) -> (System, Webhook, String) {
    let hook = webhook();
    let admin = format!("operator-{}@example.test", uuid::Uuid::new_v4().simple());
    let (url, to) = (hook.url.clone(), admin.clone());
    let s = system(move |settings| {
        settings.numbers_discord_webhook = Some(url);
        settings.moderation.admin_email = Some(to);
        settings.numbers.reports = reports;
    });
    (s, hook, admin)
}
fn tick(s: &System, at: DateTime<Utc>) {
    s.runtime.block_on(numbers::tick(&s.state, at)).unwrap();
}
/// Noon UTC today: midday in Berlin in summer and winter.
fn noon() -> DateTime<Utc> {
    Utc::now()
        .date_naive()
        .and_hms_opt(12, 0, 0)
        .unwrap()
        .and_utc()
}

#[test]
fn warnings_arrive_once_by_both_ways() {
    let (s, hook, admin) = observed(false);
    let now = noon();
    let count = |cause: &str| mails(&admin).iter().filter(|m| m["cause"] == cause).count();
    seed(&s, 399, "'2026-01-01'");
    tick(&s, now);
    assert_eq!(hook.got.lock().unwrap().len(), 0, "79.8 % is fine");

    seed(&s, 1, "'2026-01-01'");
    // Two workers at the same moment, and then every minute.
    s.runtime.block_on(async {
        let (a, b) = tokio::join!(numbers::tick(&s.state, now), numbers::tick(&s.state, now));
        a.unwrap();
        b.unwrap();
    });
    for minute in 1..5 {
        tick(&s, now + Duration::minutes(minute));
    }
    assert_eq!(hook.got.lock().unwrap().len(), 1);
    assert!(hook.got.lock().unwrap()[0].contains("400 of 500"));
    assert_eq!(count("guests_80"), 1);
    // Not again every day while it stays there.
    tick(&s, now + Duration::days(1));
    assert_eq!(hook.got.lock().unwrap().len(), 1);

    seed(&s, 75, "'2026-01-01'");
    tick(&s, now + Duration::days(1));
    tick(&s, now + Duration::days(1));
    assert_eq!(hook.got.lock().unwrap().len(), 2);
    assert_eq!(count("guests_95"), 1);

    // A raised limit that fills up again is news.
    set_limit(&s, 550);
    tick(&s, now + Duration::days(2));
    assert_eq!(hook.got.lock().unwrap().len(), 3);
    assert_eq!(count("guests_80"), 2);

    // Many new guests in an hour: once a day. A webhook that refuses is tried again and the
    // message still arrives once.
    set_limit(&s, 5000);
    hook.broken.store(true, Ordering::SeqCst);
    let later = now + Duration::days(3);
    seed(
        &s,
        30,
        &format!("'{}'", (later - Duration::minutes(10)).to_rfc3339()),
    );
    tick(&s, later);
    tick(&s, later + Duration::minutes(1));
    assert_eq!(hook.got.lock().unwrap().len(), 3);
    hook.broken.store(false, Ordering::SeqCst);
    tick(&s, later + Duration::minutes(11));
    tick(&s, later + Duration::minutes(30));
    assert_eq!(hook.got.lock().unwrap().len(), 4);
    assert!(hook.got.lock().unwrap()[3].contains("30 new guests"));
    assert_eq!(count("guests_spike"), 1);
}

#[test]
fn a_day_is_totals_only_and_a_missed_one_is_marked() {
    let (s, hook, admin) = observed(true);
    let mut author = s.user("author", true);
    author.post("Hello", "public", None).unwrap();
    seed(&s, 5, "now() - interval '1 day'");
    let owner = id(&author.account);
    for (object, purpose, size) in [
        ("a", "post", 1000),
        ("b", "post", 200),
        ("c", "chat_file", 30),
    ] {
        s.sql(&format!("INSERT INTO media_objects(id,owner_id,purpose,size,chunk_count,status) VALUES('{object}','{owner}','{purpose}',{size},1,'ready')"));
    }
    s.sql("INSERT INTO post_media(post_id,object_id) SELECT id,'a' FROM posts LIMIT 1");
    s.sql(&format!("INSERT INTO chat_blobs(id,owner_id,purpose,size,chunk_size,digest,chunk_digests,status,expires_at) VALUES('d','{owner}','backup',4,4,'x','{{x}}','ready',now()+interval '9 days')"));
    s.sql(&format!("INSERT INTO billing_subscriptions(subscription_id,account_id,customer_id,plan,billing_interval,status,anchor,current_period_start,current_period_end) VALUES('sub','{owner}','cus','plus','month','active',now(),now(),now()+interval '30 days')"));

    // A Monday morning, so both reports are due; the first count is for the Sunday before.
    let today = noon();
    let monday = today
        + Duration::days(
            (7 - i64::from(chrono::Datelike::weekday(&today).num_days_from_monday())) % 7,
        );
    let early = monday - Duration::hours(12);
    tick(&s, early);
    assert_eq!(
        hook.got.lock().unwrap().len(),
        0,
        "nothing at two in the morning"
    );
    let days = s.runtime.block_on(numbers::days(&s.state, 9)).unwrap();
    assert_eq!(days.len(), 1);
    assert_eq!(days[0]["late"], false);
    let t = &days[0]["totals"];
    assert_eq!(
        (
            &t["guests"],
            &t["guest_limit"],
            &t["plus_paid"],
            &t["plus_free"]
        ),
        (&json!(5), &json!(500), &json!(1), &json!(0)),
        "{t}"
    );
    assert_eq!(
        (
            &t["storage_public"],
            &t["storage_other"],
            &t["storage_chats"],
            &t["storage_backups"]
        ),
        (&json!(1000), &json!(200), &json!(30), &json!(4)),
        "{t}"
    );
    // €3 less 19 % VAT, 5.7 % and €0.25.
    assert_eq!(t["income_month_cents"], 210);
    assert_eq!(t["cost_month_cents"], 1358);
    // Numbers only, and the two tables have no column that could name someone.
    for (key, value) in t.as_object().unwrap() {
        assert!(value.is_i64(), "{key} is not a total: {value}");
    }
    assert!(!days[0].to_string().contains(&owner));

    tick(&s, monday);
    tick(&s, monday + Duration::minutes(5));
    assert_eq!(hook.got.lock().unwrap().len(), 1, "one daily message");
    let weekly = || {
        mails(&admin)
            .iter()
            .filter(|m| m["cause"] == "weekly")
            .count()
    };
    assert_eq!(weekly(), 1);

    // The worker was off for three days: they are marked, none is zero, and the message says so.
    tick(&s, monday + Duration::days(4));
    let days = s.runtime.block_on(numbers::days(&s.state, 9)).unwrap();
    let missed: Vec<bool> = days.iter().map(|d| d["missed"] == true).collect();
    assert_eq!(missed, [false, true, true, true, false]);
    assert!(days[1]["totals"]["guests"].is_null());
    assert_eq!(days[0]["late"], true);
    let got = hook.got.lock().unwrap().clone();
    assert_eq!(got.len(), 2);
    assert_eq!(got[1].matches("Not collected").count(), 3, "{}", got[1]);

    // Storage that jumps while people stay the same warns once.
    s.sql("UPDATE media_objects SET size=3221225472 WHERE id='b'");
    s.sql("UPDATE daily_totals SET missed=false, totals=(SELECT totals FROM daily_totals ORDER BY day LIMIT 1) WHERE missed");
    for day in 5..12 {
        tick(&s, monday + Duration::days(day));
    }
    let growth = mails(&admin)
        .iter()
        .filter(|m| m["cause"] == "storage_growth")
        .count();
    assert_eq!(growth, 1);

    // A daily message that can't be sent is reported by email, once.
    hook.broken.store(true, Ordering::SeqCst);
    for step in 0..9 {
        tick(
            &s,
            monday + Duration::days(12) + Duration::minutes(11 * step),
        );
    }
    let failed = mails(&admin)
        .iter()
        .filter(|m| m["cause"] == "report_failed")
        .count();
    assert_eq!(failed, 1);
}
