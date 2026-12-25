//! Privacy dump test (docs/specs/privacy-architecture.md PA-21, also PA-1, PA-2, PA-5, PA-8,
//! PA-9, PA-10, PA-11). A realistic scenario runs against the real server with local stand-ins for
//! APNs and a browser push service. Then the test reads EVERY row of EVERY table and every push the
//! push services received, and tries to recover who knows whom, who messages whom, who goes to which
//! private event and who checked in where.
//!
//! Two accounts count as linked when one row holds both, or when two rows hold one each plus the
//! same non-public identifier (a chat, event or request id). Every recovered link must be explained
//! by a table on the temporary exception list in privacy/allowlist.json; that list can only shrink
//! (scripts/privacy/guard.mjs), so this test tightens with every privacy stage. A push that carries
//! an account, chat or message id in clear must likewise be a listed push-field exception.
//!
//! The report (every link and the tables that reveal it) is written to
//! `target/privacy-dump-report.json` for review. Server log lines are checked statically by the
//! guard (PA-18); Dragonfly keys are rate-limit counters under a keyed hash and are not dumped here.
mod common;
use common::*;
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, BTreeSet},
    io::{BufRead, BufReader, Read, Write},
    net::TcpListener,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

/// One received push request: path, headers, body.
type Hit = (String, Vec<(String, String)>, Vec<u8>);

/// Records every request a push service would receive (APNs answers 200, web push 201).
struct Stub {
    base: String,
    hits: Arc<Mutex<Vec<Hit>>>,
}
impl Stub {
    fn start() -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port());
        let hits = Arc::new(Mutex::new(vec![]));
        let sink = hits.clone();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { continue };
                let mut reader = BufReader::new(stream.try_clone().unwrap());
                let mut line = String::new();
                if reader.read_line(&mut line).is_err() {
                    continue;
                }
                let path = line.split_whitespace().nth(1).unwrap_or("").to_owned();
                let mut headers = vec![];
                loop {
                    let mut header = String::new();
                    if reader.read_line(&mut header).is_err() {
                        break;
                    }
                    let header = header.trim_end();
                    if header.is_empty() {
                        break;
                    }
                    if let Some((name, value)) = header.split_once(':') {
                        headers.push((name.trim().to_lowercase(), value.trim().to_owned()));
                    }
                }
                let length: usize = headers
                    .iter()
                    .find(|(n, _)| n == "content-length")
                    .and_then(|(_, v)| v.parse().ok())
                    .unwrap_or(0);
                let mut body = vec![0; length];
                let _ = reader.read_exact(&mut body);
                let status = if path.starts_with("/push/") {
                    "201 Created"
                } else {
                    "200 OK"
                };
                sink.lock().unwrap().push((path, headers, body));
                let _ = stream.write_all(
                    format!("HTTP/1.1 {status}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                        .as_bytes(),
                );
            }
        });
        Self { base, hits }
    }
    fn settle(&self) -> Vec<Hit> {
        // Pushes go out in the background: wait until nothing new arrived for a moment.
        let start = Instant::now();
        let mut last = usize::MAX;
        loop {
            let n = self.hits.lock().unwrap().len();
            if n == last || start.elapsed() > Duration::from_secs(8) {
                return self.hits.lock().unwrap().clone();
            }
            last = n;
            std::thread::sleep(Duration::from_millis(700));
        }
    }
}

fn apns_key() -> String {
    let group = openssl::ec::EcGroup::from_curve_name(openssl::nid::Nid::X9_62_PRIME256V1).unwrap();
    let key = openssl::ec::EcKey::generate(&group).unwrap();
    String::from_utf8(
        openssl::pkey::PKey::from_ec_key(key)
            .unwrap()
            .private_key_to_pem_pkcs8()
            .unwrap(),
    )
    .unwrap()
}

fn system(stub: &Stub, sealed_pushes: bool) -> System {
    let base = stub.base.clone();
    let s = System::configured(move |s| {
        // Stage a (docs/specs/privacy-architecture.md): every stage-a switch together.
        s.privacy_push_sealed = sealed_pushes;
        s.privacy_qr_strict = sealed_pushes;
        s.privacy_qr_once = sealed_pushes;
        s.privacy_delete_ended = sealed_pushes;
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("privacy-dump-admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.anonymous_pow_bits = 0;
        s.apns_key = Some(apns_key());
        s.apns_key_id = Some("KEY1234567".into());
        s.apns_team_id = Some("TEAM123456".into());
        s.apns_url = Some(base);
    });
    s.seed_space();
    s
}

fn register_phone(c: &mut Sdk, token: &str) {
    let (_, public) = socialhub_crypto::notify::keypair();
    c.notification_key_register(&public).unwrap();
    let device = c.device_id.clone();
    put(
        c,
        "/push/apns-alert",
        json!({"token": token, "platform": "ios", "environment": "production", "device_id": device}),
    )
    .unwrap();
}

fn at(days: i64, hour: u32) -> String {
    let d = chrono::Utc::now().date_naive() + chrono::Duration::days(days);
    format!("{}T{hour:02}:00:00+01:00", d.format("%Y-%m-%d"))
}

/// The scenario's people and the private relationships between them.
struct Scenario {
    accounts: BTreeMap<String, String>,
    /// Identifiers that are public by choice (the seeded space): sharing one links nobody.
    public: BTreeSet<String>,
    /// Identifiers whose appearance in a push payload is a leak (accounts, chats, messages, events).
    secrets: BTreeMap<String, String>,
}

fn run_scenario(s: &System) -> Scenario {
    let mut alice = s.user("pd_alice", true);
    alice.set_private_name("Alice").unwrap();
    let mut bob = s.user("pd_bob", false);
    let mut carol = s.user("pd_carol", false);
    let mut dave = s.user("pd_dave", false);
    for c in [&mut alice, &mut bob, &mut carol, &mut dave] {
        c.publish_device().unwrap();
    }
    register_phone(&mut bob, &"b1".repeat(32));
    register_phone(&mut carol, &"c1".repeat(32));
    register_phone(&mut alice, &"a1".repeat(32));

    // Met in person (QR): Alice-Bob and Alice-Carol.
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);

    // A 1:1 chat with messages both ways, then a group of three.
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    let m1 = alice.send_chat(&chat, "See you at the hall?").unwrap();
    let m2 = bob.send_chat(&chat, "Yes, at seven").unwrap();
    alice.sync_chat(&chat).unwrap();
    let group = alice
        .create_group("Picnic", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    bob.sync_chat(&group).unwrap();
    carol.sync_chat(&group).unwrap();
    let m3 = carol.send_chat(&group, "I bring bread").unwrap();

    // A private event Bob goes to and checks in at.
    let event = alice
        .item_write(
            "event",
            json!({"title":"Rooftop dinner","text":"Bring something.","starts_at":at(0,0),"ends_at":at(1,23),
                   "timezone":"Europe/Berlin","place":{"address":"Tempelhofer Feld, Berlin","space_id":SPACE,
                   "lat_e6":52_473_000,"lon_e6":13_401_000},"interests":["picnics"]}),
            "met",
            &[],
            None,
        )
        .unwrap();
    let event = id(&event);
    bob.rsvp(&event, "going").unwrap();
    let _ = bob.event_checkin(&event, Some((&at(0, 0), &at(1, 23))));

    // A stranger's message request, then Alice ends the connection with Carol.
    let _ = dave.send_message_request(&id(&alice.account), "Hi, we spoke after the talk");
    alice.disconnect(&id(&carol.account)).unwrap();

    let accounts: BTreeMap<String, String> = [
        ("alice", &alice),
        ("bob", &bob),
        ("carol", &carol),
        ("dave", &dave),
    ]
    .into_iter()
    .map(|(n, c)| (id(&c.account), n.to_owned()))
    .collect();
    let mut secrets: BTreeMap<String, String> = accounts
        .iter()
        .map(|(k, v)| (k.clone(), format!("account {v}")))
        .collect();
    secrets.insert(chat.clone(), "chat id".into());
    secrets.insert(group.clone(), "group id".into());
    secrets.insert(event.clone(), "private event id".into());
    for m in [&m1, &m2, &m3] {
        if let Some(i) = m["id"].as_str() {
            secrets.insert(i.to_owned(), "message id".into());
        }
    }
    Scenario {
        accounts,
        public: BTreeSet::from([SPACE.to_owned()]),
        secrets,
    }
}

fn strings(v: &Value, out: &mut Vec<String>) {
    match v {
        Value::String(s) => {
            out.push(s.clone());
            // JSON stored as text (packets, records): look inside as well.
            if let Ok(inner) = serde_json::from_str::<Value>(s) {
                if inner.is_object() || inner.is_array() {
                    strings(&inner, out);
                }
            }
        }
        Value::Array(a) => a.iter().for_each(|x| strings(x, out)),
        Value::Object(o) => o.values().for_each(|x| strings(x, out)),
        _ => {}
    }
}

/// Tokens that may tie rows together: ids of at least 16 characters (uuids, hex, base64url).
fn is_token(s: &str) -> bool {
    s.len() >= 16
        && s.len() <= 200
        && s.chars()
            .all(|c| c.is_ascii_alphanumeric() || "-_".contains(c))
        && !s.chars().all(|c| c.is_ascii_digit())
}

fn allowlist() -> Value {
    let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../privacy/allowlist.json");
    serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap()
}

#[test]
fn nothing_private_can_be_recovered_from_database_or_pushes() {
    let problems = dump(false).1;
    assert!(
        problems.is_empty(),
        "privacy dump found:\n  {}",
        problems.join("\n  ")
    );
}

/// PA-10 (stage a): with `privacy_push_sealed`, no push carries any account, chat, message or
/// event id in clear, in its body, path or APNs headers. No exceptions.
#[test]
fn pushes_name_nobody_with_sealed_ids() {
    let (leaks, problems, links) = dump(true);
    assert!(leaks.is_empty(), "push leaks with sealed ids: {leaks:?}");
    assert!(
        problems.is_empty(),
        "privacy dump found:\n  {}",
        problems.join("\n  ")
    );
    // PA-2: alice ended the connection with carol; nothing about it is left in the connection
    // tables (their group chat is stage c).
    let ended = links.iter().find(|(pair, _)| {
        pair.contains(&"alice".to_string()) && pair.contains(&"carol".to_string())
    });
    for (_, evidence) in ended.into_iter() {
        for tables in evidence {
            for t in ["connections", "connection_requests", "peer_cards"] {
                assert!(
                    !tables.contains(t),
                    "ended connection still visible in {t}: {tables:?}"
                );
            }
        }
    }
}

/// Runs the scenario and returns (push leaks, problems beyond the listed exceptions).
/// Pairs come back by name, so a test can name the relationship it checks.
type NamedLinks = Vec<(Vec<String>, BTreeSet<BTreeSet<String>>)>;
fn dump(sealed_pushes: bool) -> (BTreeMap<String, BTreeSet<String>>, Vec<String>, NamedLinks) {
    let stub = Stub::start();
    let s = system(&stub, sealed_pushes);
    let sc = run_scenario(&s);
    let hits = stub.settle();

    // ---- every row of every table ----
    let tables: Vec<String> = s
        .json(&format!(
            "SELECT coalesce(json_agg(table_name ORDER BY table_name), '[]') FROM information_schema.tables \
             WHERE table_schema='{}' AND table_type='BASE TABLE'",
            s.schema
        ))
        .as_array()
        .unwrap()
        .iter()
        .map(|t| t.as_str().unwrap().to_owned())
        .collect();
    let mut rows: Vec<(String, Vec<String>)> = vec![];
    for t in &tables {
        let dump = s.json(&format!(
            "SELECT coalesce(json_agg(row_to_json(x)), '[]') FROM \"{}\".\"{t}\" x",
            s.schema
        ));
        for row in dump.as_array().unwrap() {
            let mut v = vec![];
            strings(row, &mut v);
            rows.push((t.clone(), v));
        }
    }

    // ---- links between accounts ----
    let ids: Vec<&String> = sc.accounts.keys().collect();
    let in_row = |v: &[String]| -> BTreeSet<String> {
        ids.iter()
            .filter(|a| v.iter().any(|x| x.contains(a.as_str())))
            .map(|a| (*a).clone())
            .collect()
    };
    // pair -> evidence: each entry is the set of tables one recovery needs (one row, or two rows
    // joined on a shared id). Removing any one table of an entry defeats that recovery.
    let mut links: BTreeMap<(String, String), BTreeSet<BTreeSet<String>>> = BTreeMap::new();
    let mut by_token: BTreeMap<String, Vec<(String, String)>> = BTreeMap::new();
    for (table, values) in &rows {
        let people = in_row(values);
        let people: Vec<&String> = people.iter().collect();
        for (i, a) in people.iter().enumerate() {
            for b in &people[i + 1..] {
                let key = ((*a).min(*b).clone(), (*a).max(*b).clone());
                links
                    .entry(key)
                    .or_default()
                    .insert(BTreeSet::from([table.clone()]));
            }
        }
        if people.len() == 1 {
            for v in values {
                if is_token(v)
                    && !sc.public.contains(v)
                    && !ids.iter().any(|a| v.contains(a.as_str()))
                {
                    by_token
                        .entry(v.clone())
                        .or_default()
                        .push((people[0].clone(), table.clone()));
                }
            }
        }
    }
    for holders in by_token.values() {
        for (i, (a, ta)) in holders.iter().enumerate() {
            for (b, tb) in &holders[i + 1..] {
                if a != b {
                    let key = (a.min(b).clone(), a.max(b).clone());
                    links
                        .entry(key)
                        .or_default()
                        .insert(BTreeSet::from([ta.clone(), tb.clone()]));
                }
            }
        }
    }

    // ---- pushes: what Apple and the browser push services see ----
    let mut push_leaks: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
    for (path, headers, body) in &hits {
        let mut seen = vec![];
        if let Ok(v) = serde_json::from_slice::<Value>(body) {
            if let Some(o) = v.as_object() {
                let mut flat = vec![];
                for (k, x) in o.iter().filter(|(k, _)| k.as_str() != "aps") {
                    flat.push((k.clone(), x.clone()));
                }
                if let Some(aps) = o.get("aps").and_then(|a| a.as_object()) {
                    for (k, x) in aps {
                        flat.push((k.clone(), x.clone()));
                    }
                }
                for (k, x) in flat {
                    let mut v = vec![];
                    strings(&x, &mut v);
                    seen.extend(v.into_iter().map(|s| (k.clone(), s)));
                }
            }
        } else {
            // Web push bodies are encrypted to the browser (RFC 8291): the push service sees bytes.
            seen.push(("body".into(), String::from_utf8_lossy(body).into_owned()));
        }
        seen.push(("path".into(), path.clone()));
        for (name, value) in headers {
            if name.starts_with("apns-") || name == "topic" || name == "urgency" {
                seen.push((format!("header:{name}"), value.clone()));
            }
        }
        for (field, value) in seen {
            for (secret, what) in &sc.secrets {
                if value.contains(secret.as_str()) {
                    push_leaks
                        .entry(field.clone())
                        .or_default()
                        .insert(what.clone());
                }
            }
        }
    }

    // ---- report and verdict ----
    let allow = allowlist();
    let ex_tables = allow["exceptions"]["tables"]
        .as_object()
        .cloned()
        .unwrap_or_default();
    let ex_push: BTreeSet<String> = allow["exceptions"]["push_fields"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|v| v.as_str().map(str::to_owned))
        .collect();
    let name = |a: &String| sc.accounts[a].clone();
    let report = json!({
        "tables": tables.len(),
        "rows": rows.len(),
        "pushes": hits.len(),
        "links": links.iter().map(|((a, b), t)| json!({"pair": [name(a), name(b)], "evidence": t})).collect::<Vec<_>>(),
        "push_leaks": push_leaks,
    });
    let out = format!(
        "{}/../../target/privacy-dump-report{}.json",
        env!("CARGO_MANIFEST_DIR"),
        if sealed_pushes { "-sealed" } else { "" }
    );
    let _ = std::fs::create_dir_all(concat!(env!("CARGO_MANIFEST_DIR"), "/../../target"));
    std::fs::write(&out, serde_json::to_vec_pretty(&report).unwrap()).unwrap();
    println!("{}", serde_json::to_string_pretty(&report).unwrap());

    assert!(
        hits.len() >= 2,
        "the scenario must produce pushes to inspect: {hits:?}"
    );
    assert!(!rows.is_empty());
    let mut problems = vec![];
    for ((a, b), evidence) in &links {
        for tables in evidence {
            if tables.iter().all(|t| !ex_tables.contains_key(t.as_str())) {
                problems.push(format!(
                    "{} and {} are linked by {tables:?}, none of them a listed exception",
                    name(a),
                    name(b)
                ));
            }
        }
    }
    for (field, what) in &push_leaks {
        let key = field.trim_start_matches("header:");
        if !ex_push.contains(field) && !ex_push.contains(key) {
            problems.push(format!(
                "push field {field} carries {what:?} in clear and is not a listed exception"
            ));
        }
    }
    let named = links
        .iter()
        .map(|((a, b), t)| (vec![name(a), name(b)], t.clone()))
        .collect();
    (push_leaks, problems, named)
}

/// PA-30 (Marco's decision B): the owner is told at once that someone connected with their code,
/// by a push that names no one, and one call removes and blocks them and rotates the profile key,
/// so the scanner opens nothing newer.
#[test]
fn owner_is_told_and_can_remove() {
    let stub = Stub::start();
    let s = system(&stub, true);
    let mut ari = s.user("ari_told", false);
    let ari_id = id(&ari.account);
    ari.set_private_profile(&json!({"name":"Ari Told","note":"first version"}))
        .unwrap();
    register_phone(&mut ari, &"d4".repeat(32));
    ari.qr_key_ensure().unwrap();
    let codes = ari.qr_code_local(2).unwrap();
    ari.qr_copies_publish(&codes["upcoming"]).unwrap();
    let code = &codes["upcoming"][0];
    let token = code["token"].as_str().unwrap();
    let mut bo = s.user("bo_scanner_told", false);
    let bo_id = id(&bo.account);
    stub.settle();
    stub.hits.lock().unwrap().clear();
    let preview = bo.preview_connection_code(token, None).unwrap();
    let redeemed = bo
        .redeem_connection_code_once(
            preview["ticket"].as_str().unwrap(),
            token,
            &preview["peer"],
            code["once"].as_str(),
        )
        .unwrap();
    assert_eq!(
        redeemed["private_profile"]["shared"]["note"],
        "first version"
    );

    let hits = stub.settle();
    let told: Vec<&Hit> = hits
        .iter()
        .filter(|(path, _, _)| path.contains(&"d4".repeat(32)))
        .collect();
    assert!(!told.is_empty(), "the owner got no push: {hits:?}");
    for (_, headers, body) in &told {
        let text = format!("{headers:?} {}", String::from_utf8_lossy(body));
        for secret in [bo_id.as_str(), "bo_scanner_told", "Bo "] {
            assert!(!text.contains(secret), "the push names the scanner: {text}");
        }
    }

    let before = ari.private_profile_qr_key().unwrap();
    ari.remove_and_block(&bo_id).unwrap();
    let after = ari.private_profile_qr_key().unwrap();
    assert_ne!(before, after, "removing must rotate the profile key");
    ari.set_private_profile(&json!({"name":"Ari Told","note":"second version"}))
        .unwrap();
    // The scanner opens nothing newer: no connection, no key, no profile.
    let rows = bo.connections_synced().unwrap();
    assert!(!json!(rows).to_string().contains(&ari_id), "{rows:?}");
    assert!(bo.private_profile_refresh(&ari_id).is_err());
    let stored = s.json(&format!(
        "SELECT to_jsonb(count(*)) FROM connections WHERE (owner_id='{ari_id}' AND peer_id='{bo_id}') OR (owner_id='{bo_id}' AND peer_id='{ari_id}')"
    ));
    assert_eq!(stored, json!(0), "the ended connection is gone (PA-6)");
}
