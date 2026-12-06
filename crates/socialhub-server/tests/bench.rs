//! Scale and media benchmarks for the shared client core against the real server stack
//! (PostgreSQL, Dragonfly, Garage S3). Run only in the `bench` CI workflow, never on the dev
//! server:
//!   cargo test --release --locked -p socialhub-server --test bench -- --ignored --nocapture
//! Settings: BENCH_SCALES (default "1000,5000"), BENCH_AUTHORS (300), BENCH_MEDIA_MB (64),
//! BENCH_OUT (target/bench). Results: results.json and summary.md (also $GITHUB_STEP_SUMMARY).
//!
//! Large graphs are seeded directly in SQL (accounts with real keys, accepted connections)
//! instead of thousands of signups; every measured operation goes through the real client
//! core and HTTP API.
#![allow(clippy::too_many_arguments)]
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{
    contact_model::Edit,
    crypto, encoded,
    media::{MemorySource, NoCache},
    uid,
};
use socialhub_crypto::stream::{self, StreamKey, CHUNK_SIZE};
use std::{
    collections::HashSet,
    time::{Duration, Instant},
};

#[derive(Default)]
struct Report {
    rows: Vec<Value>,
}
impl Report {
    /// One measured row. `target` is the agreed goal (same unit), when one exists.
    fn add(
        &mut self,
        scenario: &str,
        scale: u64,
        metric: &str,
        value: f64,
        unit: &str,
        target: Option<f64>,
        note: &str,
    ) {
        let pass = target.map(|t| value <= t);
        println!(
            "{scenario:<28} n={scale:<6} {metric:<44} {value:>12.2} {unit:<6} {}",
            match pass {
                Some(true) => "ok",
                Some(false) => "OVER TARGET",
                None => "",
            }
        );
        self.rows.push(json!({"scenario":scenario,"scale":scale,"metric":metric,"value":(value*100.0).round()/100.0,"unit":unit,"target":target,"pass":pass,"note":note}));
    }
    fn net(
        &mut self,
        scenario: &str,
        scale: u64,
        metric: &str,
        d: Delta,
        ms: f64,
        target_ms: Option<f64>,
    ) {
        self.add(
            scenario,
            scale,
            &format!("{metric}: time"),
            ms,
            "ms",
            target_ms,
            "",
        );
        self.add(
            scenario,
            scale,
            &format!("{metric}: requests"),
            d.requests as f64,
            "req",
            None,
            "",
        );
        self.add(
            scenario,
            scale,
            &format!("{metric}: upload"),
            d.up as f64 / 1024.0,
            "KiB",
            None,
            "",
        );
        self.add(
            scenario,
            scale,
            &format!("{metric}: download"),
            d.down as f64 / 1024.0,
            "KiB",
            None,
            "",
        );
    }
}
#[derive(Clone, Copy, Default)]
struct Delta {
    requests: u64,
    up: u64,
    down: u64,
}
fn counters(c: &Sdk) -> Delta {
    Delta {
        requests: c.transport.requests,
        up: c.transport.bytes_up,
        down: c.transport.bytes_down,
    }
}
fn since(c: &Sdk, before: Delta) -> Delta {
    let now = counters(c);
    Delta {
        requests: now.requests - before.requests,
        up: now.up - before.up,
        down: now.down - before.down,
    }
}
fn ms(d: Duration) -> f64 {
    d.as_secs_f64() * 1000.0
}
fn measure<T>(c: &mut Sdk, f: impl FnOnce(&mut Sdk) -> T) -> (T, f64, Delta) {
    let before = counters(c);
    let start = Instant::now();
    let out = f(c);
    let elapsed = ms(start.elapsed());
    (out, elapsed, since(c, before))
}
fn env_list(name: &str, default: &str) -> Vec<u64> {
    std::env::var(name)
        .unwrap_or_else(|_| default.into())
        .split(',')
        .filter_map(|v| v.trim().parse().ok())
        .collect()
}
fn env_num(name: &str, default: u64) -> u64 {
    std::env::var(name)
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(default)
}

// ---------- seeding ----------

struct Keys {
    id: String,
    auth: Value,
    signing: Value,
    receiving: Value,
    /// The signed post-quantum identity (`accounts.pq_identity`), as every current client has.
    pq: Option<Value>,
}
fn keys() -> Keys {
    Keys {
        id: uid(),
        auth: crypto(json!({}), "signing_keypair").unwrap(),
        signing: crypto(json!({}), "signing_keypair").unwrap(),
        receiving: crypto(json!({}), "receiving_keypair").unwrap(),
        pq: None,
    }
}
/// Keys with a PQ identity: an X-Wing receiving key and an ML-DSA-65 key, bound to the classical
/// keys by both signatures (docs/reports/post-quantum.md §4).
fn pq_keys() -> Keys {
    let mut k = keys();
    let receiving = crypto(json!({"kem":"x-wing"}), "receiving_keypair").unwrap();
    let signing = crypto(json!({}), "pq_signing_keypair").unwrap();
    let mut pq = json!({"v":1,"kem":"x-wing","receiving_public_key":receiving["public_key"],
        "sig":"ml-dsa-65","signing_public_key":signing["public_key"]});
    let classical = json!({"auth_public_key":k.auth["public_key"],"signing_public_key":k.signing["public_key"],
        "receiving_public_key":k.receiving["public_key"]});
    let message = socialhub_crypto::pq::identity_message(&json!(k.id), &classical, &pq);
    pq["signature"] = crypto(
        json!({"private_key":k.signing["private_key"],"message":message}),
        "sign",
    )
    .unwrap()["signature"]
        .clone();
    pq["pq_signature"] = crypto(
        json!({"private_key":signing["private_key"],"message":message}),
        "pq_sign",
    )
    .unwrap()["signature"]
        .clone();
    k.pq = Some(pq);
    k
}
fn insert_accounts(system: &System, accounts: &[&Keys], plan: &str) {
    let ids: Vec<String> = accounts.iter().map(|k| k.id.clone()).collect();
    let names: Vec<String> = accounts
        .iter()
        .map(|k| format!("b{}", &k.id.replace('-', "")[..30]))
        .collect();
    let pk = |f: fn(&Keys) -> &Value| -> Vec<String> {
        accounts
            .iter()
            .map(|k| f(k)["public_key"].as_str().unwrap().to_owned())
            .collect()
    };
    let (auth, sign, recv) = (pk(|k| &k.auth), pk(|k| &k.signing), pk(|k| &k.receiving));
    let pq: Vec<Option<String>> = accounts
        .iter()
        .map(|k| k.pq.as_ref().map(|p| p.to_string()))
        .collect();
    for chunk in (0..ids.len()).collect::<Vec<_>>().chunks(2000) {
        let r = chunk[0]..chunk[chunk.len() - 1] + 1;
        system.runtime.block_on(
            sqlx::query("INSERT INTO accounts(id,email,username,bundle,auth_public_key,signing_public_key,receiving_public_key,plan,profile_status,pq_identity) SELECT id, id||'@bench.example', u, '{}'::json, a, s, r, $6, 'development_fixture', q::jsonb FROM unnest($1::text[],$2::text[],$3::text[],$4::text[],$5::text[],$7::text[]) AS t(id,u,a,s,r,q)")
                .bind(&ids[r.clone()]).bind(&names[r.clone()]).bind(&auth[r.clone()]).bind(&sign[r.clone()]).bind(&recv[r.clone()]).bind(plan).bind(&pq[r.clone()])
                .execute(&system.state.pool),
        ).unwrap();
    }
}
/// Accepted, mutual "we've met" connections between `owner` and every peer.
fn connect_all(system: &System, owner: &str, peers: &[String], close: &HashSet<String>) {
    for chunk in peers.chunks(2000) {
        let requests: Vec<String> = chunk.iter().map(|_| uid()).collect();
        let owners: Vec<String> = chunk.iter().map(|_| owner.to_owned()).collect();
        let closes: Vec<bool> = chunk.iter().map(|p| close.contains(p)).collect();
        system.runtime.block_on(async {
            sqlx::query("INSERT INTO connection_requests(id,sender_id,recipient_id,state,signed_request) SELECT r,o,p,'accepted','{}'::json FROM unnest($1::text[],$2::text[],$3::text[]) AS t(r,o,p)")
                .bind(&requests).bind(&owners).bind(chunk).execute(&system.state.pool).await.unwrap();
            sqlx::query("INSERT INTO connections(owner_id,peer_id,active,close,min_met_version,min_close_version,request_id) SELECT o,p,true,false AND c,1,1,r FROM unnest($1::text[],$2::text[],$3::bool[],$4::text[]) AS t(o,p,c,r) UNION ALL SELECT p,o,true,false AND c,1,1,r FROM unnest($1::text[],$2::text[],$3::bool[],$4::text[]) AS t(o,p,c,r)")
                .bind(&owners).bind(chunk).bind(&closes).bind(&requests).execute(&system.state.pool).await.unwrap();
        });
    }
}
/// A real client (own keys, session token) without a password signup (no Argon2 per account).
fn synthetic(system: &System, plan: &str) -> Sdk {
    let k = keys();
    insert_accounts(system, &[&k], plan);
    let mut c = system.client();
    let master = crypto(json!({}), "random_key").unwrap()["key"].clone();
    c.vault =
        json!({"v":1,"account_id":k.id,"auth":k.auth,"signing":k.signing,"receiving":k.receiving});
    c.bundle = json!({"v":1,"account_id":k.id,"auth_public_key":k.auth["public_key"],"signing_public_key":k.signing["public_key"],"receiving_public_key":k.receiving["public_key"]});
    c.master = master;
    c.account = json!({"id":k.id,"username":format!("b{}", &k.id.replace('-', "")[..30]),"auth_public_key":k.auth["public_key"],"signing_public_key":k.signing["public_key"],"receiving_public_key":k.receiving["public_key"]});
    c.revision = json!(1);
    let token = uid() + &uid();
    use sha2::Digest;
    let hash = hex::encode(sha2::Sha256::digest(token.as_bytes()));
    system.runtime.block_on(sqlx::query("INSERT INTO login_sessions(token_hash,account_id,expires_at)VALUES($1,$2,now()+interval '1 day')").bind(hash).bind(&k.id).execute(&system.state.pool)).unwrap();
    c.token = json!(token);
    c
}
fn fresh_login(system: &System, name: &str) -> (Sdk, f64) {
    let mut d = system.client();
    let start = Instant::now();
    sign_in(&mut d, &email(system, name), PASSWORD).unwrap();
    (d, ms(start.elapsed()))
}

// ---------- chat list (docs/specs/chat-list.md) ----------

/// A small solid JPEG (group photos).
fn jpeg(w: u32, h: u32, rgb: [u8; 3]) -> Vec<u8> {
    let img = image::RgbImage::from_pixel(w, h, image::Rgb(rgb));
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(img)
        .write_to(&mut out, image::ImageFormat::Jpeg)
        .unwrap();
    out.into_inner()
}

/// What opening Chats costs: the app's first poll before the list (names, connections,
/// requests, contact and invite sync, message requests), then the list itself the old way
/// (`chats` + one `group_info` per chat) and with `chat_overview` (one
/// request), with and without the group records cached. BENCH_RTT_MS (default 60) is added to
/// every request, like a phone on a mobile network; the `rtt 0` rows are the local work alone.
fn chat_list(r: &mut Report, direct: u64, groups: u64) {
    let system = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        // Seeding makes many groups at once.
        s.limits.account.groups = socialhub_server::limits::Window::new(None, None, None);
    });
    let s = "chat_list";
    let n = direct + groups;
    let mut owner = system.user("bench_owner", false);
    owner.publish_device().unwrap();
    let mut peers: Vec<Sdk> = (0..direct.max(3))
        .map(|i| {
            let mut p = system.user(&format!("bench_peer{i}"), false);
            connect(&mut owner, &mut p);
            p.publish_device().unwrap();
            p
        })
        .collect();
    let peer_ids: Vec<String> = peers.iter().map(|p| id(&p.account)).collect();
    for (i, peer) in peer_ids.iter().take(direct as usize).enumerate() {
        let chat = owner.create_chat(std::slice::from_ref(peer)).unwrap();
        owner.send_chat(&chat, &format!("hello {i}")).unwrap();
    }
    let (thumb, large) = (
        jpeg(480, 360, [90, 150, 210]),
        jpeg(1280, 960, [235, 215, 180]),
    );
    let mut photos = vec![];
    for g in 0..groups as usize {
        let picked: Vec<usize> = (0..3).map(|k| (g + k) % peer_ids.len()).collect();
        // Each chat takes one key package per member device: publish a fresh one first.
        for &k in &picked {
            peers[k].publish_device().unwrap();
        }
        let members: Vec<String> = picked.iter().map(|&k| peer_ids[k].clone()).collect();
        let photo = (g % 2 == 0).then_some((thumb.as_slice(), large.as_slice()));
        let chat = owner
            .create_group(&format!("Group {g}"), &members, photo)
            .unwrap();
        owner.send_chat(&chat, "hi all").unwrap();
        if photo.is_some() {
            photos.push(chat);
        }
    }
    drop(peers);
    let rtt = env_num("BENCH_RTT_MS", 60);
    for latency in [0, rtt] {
        owner.transport.latency = Duration::from_millis(latency);
        let tag = |m: &str| format!("{m} (rtt {latency} ms)");
        let (_, t, d) = measure(&mut owner, |c| {
            c.sync_peer_cards().unwrap();
            c.close_friends().unwrap();
            c.connections_synced().unwrap();
            c.get("/connections/requests").unwrap();
            c.get("/connections/requests").unwrap();
            c.sync_contacts().unwrap();
            c.sync_contact_invites().unwrap();
            c.message_requests(false).unwrap();
        });
        r.net(s, n, &tag("app poll before the list"), d, t, None);
        let legacy = |c: &mut Sdk| {
            let list = c.chat_list().unwrap();
            assert_eq!(list["chats"].as_array().unwrap().len() as u64, n);
            for chat in list["chats"].as_array().unwrap() {
                c.group_info(chat["id"].as_str().unwrap()).unwrap();
            }
        };
        // Group photo thumbnails: before, every launch; now after the rows show, cached by version.
        let (_, t, d) = measure(&mut owner, |c| {
            for chat in &photos {
                c.group_photo(chat, "thumb").unwrap();
            }
        });
        r.net(s, n, &tag("group photo thumbnails"), d, t, None);
        let overview = |c: &mut Sdk| {
            let list = c.chat_overview().unwrap();
            let rows = list["chats"].as_array().unwrap();
            assert_eq!(rows.len() as u64, n);
            assert!(rows.iter().all(|row| row["info"]["kind"].is_string()));
            assert_eq!(
                rows.iter()
                    .filter(|row| row["info"]["name"].is_string())
                    .count() as u64,
                groups
            );
        };
        for cached in [false, true] {
            let label = if cached {
                "records cached"
            } else {
                "records not cached"
            };
            if !cached {
                owner.state["group_records"] = Value::Null;
            }
            let (_, t, d) = measure(&mut owner, legacy);
            r.net(
                s,
                n,
                &tag(&format!("before: list + group_info each, {label}")),
                d,
                t,
                None,
            );
            if !cached {
                owner.state["group_records"] = Value::Null;
            }
            let (_, t, d) = measure(&mut owner, overview);
            r.net(
                s,
                n,
                &tag(&format!("after: chat_overview, {label}")),
                d,
                t,
                None,
            );
        }
    }
    // The overview matches the per-chat details exactly.
    owner.transport.latency = Duration::ZERO;
    let list = owner.chat_overview().unwrap();
    for row in list["chats"].as_array().unwrap() {
        let mut one = owner.group_info(row["id"].as_str().unwrap()).unwrap();
        let mut many = row["info"].clone();
        // Not in the list rows: the invite link is read when the group's details open.
        one["invite_link"] = Value::Null;
        many["invite_link"] = Value::Null;
        assert_eq!(one, many, "chat_overview differs from group_info");
    }
}

// ---------- scenarios ----------

fn crypto_micro(r: &mut Report) {
    let n = 2000;
    let receiving = crypto(json!({}), "receiving_keypair").unwrap();
    let signing = crypto(json!({}), "signing_keypair").unwrap();
    let key = crypto(json!({}), "random_key").unwrap()["key"].clone();
    let ctx =
        json!({"purpose":"audience-grant","author_id":uid(),"recipient_id":uid(),"epoch_id":uid()});
    let start = Instant::now();
    let mut grant = Value::Null;
    for _ in 0..n {
        grant = crypto(
            json!({"public_key":receiving["public_key"],"key":key,"context":ctx}),
            "grant_wrap",
        )
        .unwrap();
    }
    r.add(
        "crypto (native)",
        n,
        "grant wrap (HPKE) per recipient",
        ms(start.elapsed()) * 1000.0 / n as f64,
        "µs",
        None,
        "",
    );
    let start = Instant::now();
    for _ in 0..n {
        crypto(
            json!({"private_key":receiving["private_key"],"grant":grant,"context":ctx}),
            "grant_open",
        )
        .unwrap();
    }
    r.add(
        "crypto (native)",
        n,
        "grant open (HPKE)",
        ms(start.elapsed()) * 1000.0 / n as f64,
        "µs",
        None,
        "",
    );
    // Post-quantum: the hybrid X-Wing grant (v2) every PQ recipient gets, and the ML-DSA-65
    // identity signature (docs/reports/post-quantum.md §6).
    let hybrid = crypto(json!({"kem":"x-wing"}), "receiving_keypair").unwrap();
    let start = Instant::now();
    let mut grant_v2 = Value::Null;
    for _ in 0..n {
        grant_v2 = crypto(
            json!({"public_key":hybrid["public_key"],"key":key,"context":ctx,"require_pq":true}),
            "grant_wrap",
        )
        .unwrap();
    }
    r.add(
        "crypto (native)",
        n,
        "hybrid grant wrap (X-Wing) per recipient",
        ms(start.elapsed()) * 1000.0 / n as f64,
        "µs",
        None,
        "",
    );
    let start = Instant::now();
    for _ in 0..n {
        crypto(
            json!({"pq_private_key":hybrid["private_key"],"grant":grant_v2,"context":ctx,"require_pq":true}),
            "grant_open",
        )
        .unwrap();
    }
    r.add(
        "crypto (native)",
        n,
        "hybrid grant open (X-Wing)",
        ms(start.elapsed()) * 1000.0 / n as f64,
        "µs",
        None,
        "",
    );
    for (label, g) in [
        ("grant v1 (X25519) size", &grant),
        ("grant v2 (X-Wing) size", &grant_v2),
    ] {
        r.add(
            "crypto (native)",
            1,
            label,
            serde_json::to_vec(g).unwrap().len() as f64,
            "B",
            None,
            "JSON as stored",
        );
    }
    let pq_signing = crypto(json!({}), "pq_signing_keypair").unwrap();
    let pq_message = json!({"context":ctx});
    let start = Instant::now();
    let mut pq_sig = Value::Null;
    for _ in 0..n / 10 {
        pq_sig = crypto(
            json!({"private_key":pq_signing["private_key"],"message":pq_message}),
            "pq_sign",
        )
        .unwrap();
    }
    r.add(
        "crypto (native)",
        n / 10,
        "ML-DSA-65 sign",
        ms(start.elapsed()) * 1000.0 / (n / 10) as f64,
        "µs",
        None,
        "",
    );
    let start = Instant::now();
    for _ in 0..n / 10 {
        crypto(
            json!({"public_key":pq_signing["public_key"],"message":pq_message,"signature":pq_sig["signature"]}),
            "pq_verify",
        )
        .unwrap();
    }
    r.add(
        "crypto (native)",
        n / 10,
        "ML-DSA-65 verify",
        ms(start.elapsed()) * 1000.0 / (n / 10) as f64,
        "µs",
        None,
        "",
    );
    let message = json!({"context":ctx,"grant":grant});
    let start = Instant::now();
    let mut sig = Value::Null;
    for _ in 0..n {
        sig = crypto(
            json!({"private_key":signing["private_key"],"message":message}),
            "sign",
        )
        .unwrap()["signature"]
            .clone();
    }
    r.add(
        "crypto (native)",
        n,
        "Ed25519 sign grant packet",
        ms(start.elapsed()) * 1000.0 / n as f64,
        "µs",
        None,
        "",
    );
    let start = Instant::now();
    for _ in 0..n {
        crypto(
            json!({"public_key":signing["public_key"],"message":message,"signature":sig}),
            "verify",
        )
        .unwrap();
    }
    r.add(
        "crypto (native)",
        n,
        "Ed25519 verify grant packet",
        ms(start.elapsed()) * 1000.0 / n as f64,
        "µs",
        None,
        "",
    );
    for len in [100usize, 2_000, 16_000, 1_048_576] {
        let plain = encoded(vec![b'x'; len]);
        let iters = if len > 100_000 { 20 } else { 1000 };
        let start = Instant::now();
        let mut env = Value::Null;
        for _ in 0..iters {
            env = crypto(json!({"key":key,"plaintext":plain,"context":ctx}), "seal").unwrap();
        }
        let seal = ms(start.elapsed()) * 1000.0 / iters as f64;
        let start = Instant::now();
        for _ in 0..iters {
            crypto(json!({"key":key,"envelope":env,"context":ctx}), "open").unwrap();
        }
        r.add(
            "crypto (native)",
            len as u64,
            "seal via JSON/base64 API",
            seal,
            "µs",
            None,
            "bytes = scale",
        );
        r.add(
            "crypto (native)",
            len as u64,
            "open via JSON/base64 API",
            ms(start.elapsed()) * 1000.0 / iters as f64,
            "µs",
            None,
            "bytes = scale",
        );
    }
    let sk = StreamKey::new(
        &stream::random_bytes::<32>(),
        &stream::random_bytes::<15>(),
        &ctx,
    )
    .unwrap();
    let chunk = vec![7u8; CHUNK_SIZE];
    let start = Instant::now();
    let mut c = vec![];
    for i in 0..20 {
        c = sk.seal(i, false, &chunk).unwrap();
    }
    r.add(
        "crypto (native)",
        CHUNK_SIZE as u64,
        "seal 1 MiB via stream byte API",
        ms(start.elapsed()) * 1000.0 / 20.0,
        "µs",
        None,
        "optimization: no base64/JSON",
    );
    let start = Instant::now();
    for _ in 0..20 {
        sk.open(19, false, &c).unwrap();
    }
    r.add(
        "crypto (native)",
        CHUNK_SIZE as u64,
        "open 1 MiB via stream byte API",
        ms(start.elapsed()) * 1000.0 / 20.0,
        "µs",
        None,
        "",
    );
}

/// Audience key rotation for an author with `n` met contacts, 10 % of them close friends.
/// `pq`: every reader has a PQ identity, so each grant is a hybrid X-Wing (v2) grant; without it
/// the readers are pre-PQ accounts with X25519 (v1) grants, for comparison.
fn rotation(r: &mut Report, n: u64, pq: bool) {
    let system = System::new();
    let mut owner = synthetic(&system, "basic");
    let peers: Vec<Keys> = (0..n + 1)
        .map(|_| if pq { pq_keys() } else { keys() })
        .collect();
    insert_accounts(&system, &peers.iter().collect::<Vec<_>>(), "free");
    let ids: Vec<String> = peers.iter().map(|k| k.id.clone()).collect();
    let close: HashSet<String> = ids.iter().take((n / 10) as usize).cloned().collect();
    let owner_id = id(&owner.account);
    connect_all(&system, &owner_id, &ids[..n as usize], &close);
    let s = if pq {
        "audience rotation (PQ readers)"
    } else {
        "audience rotation (pre-PQ readers)"
    };
    // Close friends are an encrypted list of the owner's (the server never stores them).
    let picked: Vec<(String, bool, bool)> = close.iter().map(|p| (p.clone(), true, true)).collect();
    let (_, t, d) = measure(&mut owner, |c| c.set_close_many(&picked).unwrap());
    r.net(
        s,
        n,
        "mark 10 % as close friends (one rotation)",
        d,
        t,
        None,
    );

    let (_, t, d) = measure(&mut owner, |c| c.share_audiences().unwrap());
    r.net(s, n, "initial grants (met + close)", d, t, None);
    // Pure client crypto for one recipient set: HPKE wrap + Ed25519 signature per recipient.
    let key = crypto(json!({}), "random_key").unwrap()["key"].clone();
    let people: Vec<Value> = peers
        .iter()
        .take(n as usize)
        .map(|k| json!({"id":k.id,"receiving_public_key":k.receiving["public_key"]}))
        .collect();
    let start = Instant::now();
    for p in &people {
        owner.grant_packet(&key, p, json!({"purpose":"audience-grant","author_id":owner_id,"recipient_id":p["id"],"epoch_id":"e"})).unwrap();
    }
    let crypto_ms = ms(start.elapsed());
    r.add(
        s,
        n,
        "client crypto only: wrap + sign all recipients",
        crypto_ms,
        "ms",
        None,
        "",
    );
    r.add(
        s,
        n,
        "client crypto per recipient",
        crypto_ms * 1000.0 / n as f64,
        "µs",
        None,
        "",
    );

    // With link keys (docs/reports/post-quantum.md §7) a rotation only seals the key per reader.
    let link = crypto(json!({}), "random_key").unwrap()["key"].clone();
    let start = Instant::now();
    for p in &people {
        crypto(json!({"key":link,"plaintext":key,"context":{"purpose":"audience-grant","author_id":owner_id,"recipient_id":p["id"],"epoch_id":"e"}}), "seal").unwrap();
    }
    r.add(
        s,
        n,
        "client crypto per recipient (link key)",
        ms(start.elapsed()) * 1000.0 / n as f64,
        "µs",
        None,
        "",
    );
    // Eager: remove one person, rotate immediately.
    delete(&mut owner, &format!("/connections/{}", ids[n as usize - 1])).unwrap();
    let (_, t, d) = measure(&mut owner, |c| c.share_audiences().unwrap());
    r.net(
        s,
        n,
        "eager rotation after removal (met)",
        d,
        t,
        Some(2000.0),
    );
    // Lazy: remove another person; the next private post performs the rotation.
    delete(&mut owner, &format!("/connections/{}", ids[n as usize - 2])).unwrap();
    let (_, t, d) = measure(&mut owner, |c| {
        c.post("first post after a removal", "met", None).unwrap()
    });
    r.net(s, n, "lazy: next post incl. rotation", d, t, None);
    let (_, t, d) = measure(&mut owner, |c| {
        c.post("an ordinary post", "met", None).unwrap()
    });
    r.net(s, n, "post without rotation", d, t, None);
    // Demote a close friend: the close-friends key rotates with an equal-size packet for every
    // met person (so the server cannot see who changed); the met key stays.
    let demoted = close.iter().next().unwrap().clone();
    let (_, t, d) = measure(&mut owner, |c| c.set_close(&demoted, false, false).unwrap());
    r.net(
        s,
        n,
        "demote close friend (close rotation)",
        d,
        t,
        Some(2000.0),
    );
    // "We've met" confirmed with one more person: one new grant per existing epoch.
    connect_all(&system, &owner_id, &ids[n as usize..], &HashSet::new());
    let (_, t, d) = measure(&mut owner, |c| c.share_audiences().unwrap());
    r.net(s, n, "grant keys to a newly met person", d, t, Some(500.0));
    // Steady state: nothing changed since the last key share.
    let (_, t, d) = measure(&mut owner, |c| c.share_audiences().unwrap());
    r.net(s, n, "key share with nothing to do", d, t, None);
    close_friends(r, &mut owner, &ids, n);
}

/// Mark `CLOSE_CHANGES` met people as close friends (with history), one change at a time, the
/// way the TUI seed and a settings screen with many toggles do it.
const CLOSE_CHANGES: usize = 50;
fn close_friends(r: &mut Report, owner: &mut Sdk, ids: &[String], n: u64) {
    let s = "close friends";
    let picked = &ids[n as usize / 2..n as usize / 2 + CLOSE_CHANGES];
    let (_, t, d) = measure(owner, |c| {
        for p in picked {
            c.set_close(p, true, true).unwrap();
        }
    });
    r.net(s, n, "50 changes, one at a time", d, t, None);
    r.add(
        s,
        n,
        "per change, one at a time",
        t / CLOSE_CHANGES as f64,
        "ms",
        None,
        "",
    );
    // The same number of changes as one batch (`set_close_many`), with history.
    let batch: Vec<(String, bool, bool)> = ids
        [n as usize / 2 + CLOSE_CHANGES..n as usize / 2 + 2 * CLOSE_CHANGES]
        .iter()
        .map(|p| (p.clone(), true, true))
        .collect();
    let (_, t, d) = measure(owner, |c| c.set_close_many(&batch).unwrap());
    r.net(s, n, "50 changes in one batch", d, t, Some(2000.0));
    // Without history every change needs a fresh close key: one rotation for the whole batch,
    // paid by the next close-friends post.
    let batch: Vec<(String, bool, bool)> = ids
        [n as usize / 2 + 2 * CLOSE_CHANGES..n as usize / 2 + 3 * CLOSE_CHANGES]
        .iter()
        .map(|p| (p.clone(), true, false))
        .collect();
    let (_, t, d) = measure(owner, |c| c.set_close_many(&batch).unwrap());
    r.net(s, n, "50 changes, no history, one batch", d, t, None);
    let (_, t, d) = measure(owner, |c| {
        c.post("close friends after the batch", "close", None)
            .unwrap()
    });
    r.net(s, n, "next close post incl. one rotation", d, t, None);
}

fn contact_edit(i: u64) -> Edit {
    let mut e = Edit::default();
    let f = &mut e.fields;
    f.insert("name".into(), json!(format!("Friend {i}")));
    f.insert("phone".into(), json!(format!("+49 151 {:07}", i)));
    f.insert(
        "notes".into(),
        json!("Met at the repair café; likes long walks and old synthesizers. ".repeat(3)),
    );
    f.insert(
        "home_cities".into(),
        json!([{"name":"Berlin, Germany","lat_e6":52_520_000,"lon_e6":13_405_000}]),
    );
    f.insert(
        "met".into(),
        json!({"name":"Makespace","lat_e6":52_513_200,"lon_e6":13_453_700,"date":"2026-11-21"}),
    );
    e.add_accounts.push(
        socialhub_client_core::links::parse_contact_link(&format!(
            "https://signal.me/#p/+49151{:07}",
            i
        ))
        .unwrap(),
    );
    e.add_accounts.push(
        socialhub_client_core::links::parse_contact_link(&format!(
            "https://www.instagram.com/friend_{i}"
        ))
        .unwrap(),
    );
    e
}
/// A small JPEG-typed photo (the core checks magic bytes only).
fn photo(i: u64) -> Vec<u8> {
    let mut p = vec![0xFF, 0xD8, 0xFF, 0xE0];
    p.extend((0..30 * 1024u64).map(|j| (j.wrapping_mul(31) ^ i) as u8));
    p
}
/// The TUI seed's contact book (docs/reports/tui-real-data.md): 1,200 new contacts, every 20th
/// with a photo, on a device with a real file journal, then the first upload.
const IMPORT: u64 = 1200;
fn contact_import(r: &mut Report) {
    let system = System::new();
    let s = "contact import";
    let store = socialhub_client_core::native::SessionStore::new(
        system.scratch.path().join("import.journal"),
    );
    let guard = store.locked().unwrap();
    let mut user = system.user("bench_import", false);
    guard.attach(&mut user);
    let start = Instant::now();
    for i in 0..IMPORT {
        let p = (i % 20 == 0).then(|| photo(i));
        user.contact_edit(None, contact_edit(i), p.as_deref(), false)
            .unwrap();
    }
    let local = ms(start.elapsed());
    r.add(
        s,
        IMPORT,
        "one at a time (contact_edit), file journal",
        local,
        "ms",
        None,
        "60 with a 30 KiB photo",
    );
    let (_, t, d) = measure(&mut user, |c| c.sync_contacts().unwrap());
    r.net(s, IMPORT, "first upload", d, t, None);
    r.add(
        s,
        IMPORT,
        "total: create + first upload",
        local + t,
        "ms",
        None,
        "TUI seed took 48 s",
    );
    // The import API the seed now uses: one journal write for all, photos in parallel.
    let store = socialhub_client_core::native::SessionStore::new(
        system.scratch.path().join("import-bulk.journal"),
    );
    let guard = store.locked().unwrap();
    let mut bulk = system.user("bench_import_bulk", false);
    guard.attach(&mut bulk);
    let start = Instant::now();
    bulk.contacts_import(
        (0..IMPORT)
            .map(|i| (contact_edit(i), (i % 20 == 0).then(|| photo(i))))
            .collect(),
    )
    .unwrap();
    let local = ms(start.elapsed());
    r.add(
        s,
        IMPORT,
        "bulk (contacts_import), file journal",
        local,
        "ms",
        None,
        "60 with a 30 KiB photo",
    );
    let (_, t, d) = measure(&mut bulk, |c| c.sync_contacts().unwrap());
    r.net(s, IMPORT, "bulk: first upload", d, t, None);
    r.add(
        s,
        IMPORT,
        "bulk total: create + first upload",
        local + t,
        "ms",
        Some(5000.0),
        "target: a few seconds",
    );
}

/// Contact book with `n` contacts: bulk upload, fresh-device restore, three devices with
/// overlapping offline edits.
fn contacts(r: &mut Report, n: u64) {
    let system = System::new();
    let s = "contact sync";
    let mut user = system.user("bench_contacts", false);
    let start = Instant::now();
    user.contacts_create_many((0..n).map(contact_edit).collect())
        .unwrap();
    r.add(
        s,
        n,
        "create locally (encrypted journal)",
        ms(start.elapsed()),
        "ms",
        None,
        "",
    );
    let (_, t, d) = measure(&mut user, |c| c.sync_contacts().unwrap());
    r.net(s, n, "upload all (batched, 100/request)", d, t, None);
    let journal = serde_json::to_vec(&user.encrypted_record().unwrap())
        .unwrap()
        .len();
    r.add(
        s,
        n,
        "encrypted device journal size",
        journal as f64 / 1024.0,
        "KiB",
        None,
        "",
    );
    if n <= 1000 {
        // Baseline without the batch endpoint (one request + journal write per contact).
        let mut solo = system.user("bench_contacts_solo", false);
        solo.contact_batch = false;
        solo.contacts_create_many((0..n).map(contact_edit).collect())
            .unwrap();
        let (_, t, d) = measure(&mut solo, |c| c.sync_contacts().unwrap());
        r.net(s, n, "upload all (unbatched baseline)", d, t, None);
    }

    let (mut fresh, login) = fresh_login(&system, "bench_contacts");
    r.add(
        s,
        n,
        "fresh device: password login (Argon2id)",
        login,
        "ms",
        None,
        "",
    );
    let (_, t, d) = measure(&mut fresh, |c| c.sync_contacts().unwrap());
    r.net(
        s,
        n,
        "fresh device: restore all contacts",
        d,
        t,
        Some(if n <= 1000 { 3000.0 } else { 15000.0 }),
    );
    let start = Instant::now();
    let list = fresh.contacts_list().unwrap();
    assert_eq!(list.as_array().unwrap().len() as u64, n);
    r.add(
        s,
        n,
        "fresh device: build contact list view",
        ms(start.elapsed()),
        "ms",
        Some(300.0),
        "",
    );

    // Three devices, overlapping offline edits, then sync in turn.
    let (mut d2, _) = fresh_login(&system, "bench_contacts");
    d2.sync_contacts().unwrap();
    let ids: Vec<String> = list
        .as_array()
        .unwrap()
        .iter()
        .map(|c| c["id"].as_str().unwrap().to_owned())
        .collect();
    let mut rename = Edit::default();
    rename
        .fields
        .insert("name".into(), json!("Renamed on phone"));
    let mut phone = Edit::default();
    phone
        .fields
        .insert("phone".into(), json!("+49 170 0000000"));
    phone
        .fields
        .insert("name".into(), json!("Renamed on laptop"));
    // Device 2 edits first (older clocks), device 1 later; device 1 syncs first, so device 2's
    // overlapping name edits lose and are reported as conflicts.
    for id in &ids[50..150] {
        d2.contact_edit(Some(id), phone.clone(), None, false)
            .unwrap();
    }
    std::thread::sleep(Duration::from_millis(5));
    for id in &ids[..100] {
        user.contact_edit(Some(id), rename.clone(), None, false)
            .unwrap();
    }
    for id in &ids[140..150] {
        fresh.contact_delete(id).unwrap();
    }
    let (a, t, d) = measure(&mut user, |c| c.sync_contacts().unwrap());
    r.net(s, n, "device 1 syncs 100 offline edits", d, t, None);
    let (b, t, d) = measure(&mut d2, |c| c.sync_contacts().unwrap());
    r.net(s, n, "device 2 syncs 100 overlapping edits", d, t, None);
    let (c3, t, d) = measure(&mut fresh, |c| c.sync_contacts().unwrap());
    r.net(s, n, "device 3 syncs 10 deletions", d, t, None);
    let (_, t, d) = measure(&mut user, |c| c.sync_contacts().unwrap());
    r.net(s, n, "device 1 catches up", d, t, None);
    d2.sync_contacts().unwrap();
    let conflicts = [a, b, c3]
        .iter()
        .map(|x| x["conflicts"].as_array().unwrap().len())
        .sum::<usize>();
    r.add(
        s,
        n,
        "conflicts reported (all devices)",
        conflicts as f64,
        "count",
        None,
        "",
    );
    let views: Vec<Value> = [&mut user, &mut d2, &mut fresh]
        .into_iter()
        .map(|c| {
            let mut l = c.contacts_list().unwrap();
            for v in l.as_array_mut().unwrap() {
                v.as_object_mut().unwrap().remove("revision");
            }
            l
        })
        .collect();
    assert!(
        views[0] == views[1] && views[1] == views[2],
        "devices did not converge"
    );
    assert_eq!(views[0].as_array().unwrap().len() as u64, n - 10);
    r.add(
        s,
        n,
        "devices converged",
        1.0,
        "yes",
        None,
        "identical lists on 3 devices",
    );
}

/// A fresh device reading a feed of private posts from `authors` different people.
fn feed(r: &mut Report, authors: u64) {
    let system = System::new();
    let s = "feed";
    let reader = system.user("bench_reader", false);
    let reader_id = id(&reader.account);
    // Short, medium and the longest allowed post text (MAX_POST_TEXT, 2,200 characters).
    let lengths = [100usize, 1_000, socialhub_client_core::MAX_POST_TEXT];
    let mut writers: Vec<Sdk> = (0..authors).map(|_| synthetic(&system, "basic")).collect();
    for w in &writers {
        connect_all(
            &system,
            &id(&w.account),
            std::slice::from_ref(&reader_id),
            &HashSet::new(),
        );
    }
    for w in writers.iter_mut() {
        w.share_audiences().unwrap();
        for len in lengths {
            w.post(
                &"lorem ipsum dolor sit amet ".repeat(len / 27 + 1)[..len],
                "met",
                None,
            )
            .unwrap();
        }
    }
    let (mut d, _) = fresh_login(&system, "bench_reader");
    let page = |d: &mut Sdk, limit: u64, before: Option<i64>| -> (Value, f64, Delta) {
        let mut q = std::collections::BTreeMap::from([("limit".to_string(), limit.to_string())]);
        if let Some(b) = before {
            q.insert("before".into(), b.to_string());
        }
        measure(d, |c| c.call("GET", "/feed", None, q).unwrap())
    };
    for (label, limit, target) in [
        ("first screen (20 posts)", 20u64, Some(300.0)),
        ("full page (100 posts)", 100, Some(1500.0)),
    ] {
        d.audience_cache_clear();
        let (resp, t_fetch, df) = page(&mut d, limit, None);
        r.net(
            s,
            authors,
            &format!("{label}: fetch page"),
            df,
            t_fetch,
            None,
        );
        let posts = resp["posts"].clone();
        let (_, t_keys, dk) = measure(&mut d, |c| c.prefetch_audiences(&posts).unwrap());
        r.net(
            s,
            authors,
            &format!("{label}: fetch + open author keys"),
            dk,
            t_keys,
            None,
        );
        let start = Instant::now();
        let mut by_len = std::collections::BTreeMap::<usize, (f64, u32)>::new();
        for p in posts.as_array().unwrap() {
            let one = Instant::now();
            let read = d.read_post(p).unwrap();
            let e = by_len
                .entry(read["body"]["text"].as_str().unwrap().len())
                .or_default();
            e.0 += ms(one.elapsed());
            e.1 += 1;
        }
        let t_dec = ms(start.elapsed());
        r.add(
            s,
            authors,
            &format!("{label}: verify + decrypt"),
            t_dec,
            "ms",
            None,
            "",
        );
        r.add(
            s,
            authors,
            &format!("{label}: keys + decrypt after data arrives"),
            t_keys + t_dec,
            "ms",
            target,
            "time to first screen excludes the page download",
        );
        if limit == 100 {
            for (len, (total, count)) in by_len {
                r.add(
                    s,
                    len as u64,
                    "decrypt one post (scale = text bytes)",
                    total * 1000.0 / count as f64,
                    "µs",
                    None,
                    "",
                );
            }
            // Warm cache: the same page again needs no key requests.
            let (_, t, dk) = measure(&mut d, |c| c.prefetch_audiences(&posts).unwrap());
            r.net(
                s,
                authors,
                "re-read page: author keys (cached)",
                dk,
                t,
                None,
            );
            let next = resp["next_cursor"].as_i64();
            let (resp2, t2, d2) = page(&mut d, 100, next);
            r.net(s, authors, "next page (pagination)", d2, t2, None);
            let posts2 = resp2["posts"].clone();
            let (_, t, dk) = measure(&mut d, |c| c.prefetch_audiences(&posts2).unwrap());
            r.net(
                s,
                authors,
                "next page: author keys (partly cached)",
                dk,
                t,
                None,
            );
        }
    }
}

fn media(r: &mut Report, mb: u64) {
    let s = "media";
    let size = (mb as usize) * 1024 * 1024;
    let mut data = b"\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom".to_vec();
    data.resize(size, 0);
    for (i, b) in data.iter_mut().enumerate().skip(24) {
        *b = (i as u32).wrapping_mul(2_654_435_761).to_le_bytes()[1];
    }
    let sk = StreamKey::new(
        &stream::random_bytes::<32>(),
        &stream::random_bytes::<15>(),
        &json!({"o":1}),
    )
    .unwrap();
    let chunks: Vec<&[u8]> = data.chunks(CHUNK_SIZE).collect();
    let start = Instant::now();
    let sealed: Vec<Vec<u8>> = chunks
        .iter()
        .enumerate()
        .map(|(i, c)| sk.seal(i as u64, i + 1 == chunks.len(), c).unwrap())
        .collect();
    let t = ms(start.elapsed());
    r.add(
        s,
        mb,
        "encrypt in memory (native)",
        size as f64 / 1048576.0 / (t / 1000.0),
        "MiB/s",
        None,
        "",
    );
    let start = Instant::now();
    for (i, c) in sealed.iter().enumerate() {
        sk.open(i as u64, i + 1 == sealed.len(), c).unwrap();
    }
    let t = ms(start.elapsed());
    r.add(
        s,
        mb,
        "decrypt in memory (native)",
        size as f64 / 1048576.0 / (t / 1000.0),
        "MiB/s",
        None,
        "",
    );

    let system = System::new();
    let mut a = system.user("bench_media_a", true);
    let mut b = system.user("bench_media_b", true);
    connect(&mut a, &mut b);
    a.publish_device().unwrap();
    b.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&chat).unwrap();
    let (mut manifest, t, _) = measure(&mut a, |c| {
        c.prepare_media(
            &mut MemorySource(&data),
            "chat",
            Some(&chat),
            Some("bench.mp4"),
        )
        .unwrap()
    });
    r.add(
        s,
        mb,
        "prepare (hash + type) before upload",
        t,
        "ms",
        None,
        "",
    );
    let preview = {
        let mut p = vec![0xFF, 0xD8, 0xFF, 0xE0];
        p.resize(100 * 1024, 3);
        p
    };
    a.add_preview(&mut manifest, &preview).unwrap();
    let (_, t, d) = measure(&mut a, |c| {
        c.upload_media(&manifest, &mut MemorySource(&data)).unwrap()
    });
    r.add(
        s,
        mb,
        "upload through API to S3 (8 chunks in flight)",
        size as f64 / 1048576.0 / (t / 1000.0),
        "MiB/s",
        None,
        "local Garage, loopback network",
    );
    r.add(
        s,
        mb,
        "upload: requests",
        d.requests as f64,
        "req",
        None,
        "",
    );
    let overhead = (d.up as f64 - size as f64) / size as f64 * 100.0;
    r.add(
        s,
        mb,
        "upload: bytes over plaintext",
        overhead,
        "%",
        None,
        "16-byte tag per 1 MiB chunk",
    );
    let (_, t, _) = measure(&mut b, |c| {
        c.media_preview(&manifest, &mut NoCache).unwrap()
    });
    r.add(
        s,
        mb,
        "preview (100 KiB) shown first",
        t,
        "ms",
        Some(300.0),
        "",
    );
    let (_, t, _) = measure(&mut b, |c| {
        c.read_media_range(&manifest, (size / 2) as u64, 64 * 1024, &mut NoCache)
            .unwrap()
    });
    r.add(
        s,
        mb,
        "seek: read 64 KiB from the middle",
        t,
        "ms",
        Some(300.0),
        "one chunk",
    );
    let mut total = 0;
    let (_, t, d) = measure(&mut b, |c| {
        c.download_media(
            &manifest,
            &mut |x| {
                total += x.len();
                Ok(())
            },
            &mut NoCache,
        )
        .unwrap()
    });
    assert_eq!(total, size);
    r.add(
        s,
        mb,
        "download + decrypt + verify (8 chunks in flight)",
        size as f64 / 1048576.0 / (t / 1000.0),
        "MiB/s",
        None,
        "local Garage, loopback network",
    );
    r.add(
        s,
        mb,
        "download: requests",
        d.requests as f64,
        "req",
        None,
        "",
    );
}

fn markdown(rows: &[Value]) -> String {
    let mut out = String::from("| Scenario | n | Metric | Value | Target | Status |\n| --- | ---: | --- | ---: | ---: | --- |\n");
    for r in rows {
        out.push_str(&format!(
            "| {} | {} | {} | {} {} | {} | {} |\n",
            r["scenario"].as_str().unwrap(),
            r["scale"],
            r["metric"].as_str().unwrap(),
            r["value"],
            r["unit"].as_str().unwrap(),
            r["target"]
                .as_f64()
                .map(|t| format!("≤ {t} {}", r["unit"].as_str().unwrap()))
                .unwrap_or_default(),
            match r["pass"].as_bool() {
                Some(true) => "✅",
                Some(false) => "⚠️ over",
                None => "",
            },
        ));
    }
    out
}

#[test]
#[ignore = "benchmark: run in the bench CI workflow"]
fn benchmarks() {
    let mut r = Report::default();
    let scales = env_list("BENCH_SCALES", "1000,5000");
    // BENCH_ONLY=chat_list runs just that scenario (BENCH_CHATS "direct,groups", default 30,10).
    let only = std::env::var("BENCH_ONLY").unwrap_or_default();
    let chats = env_list("BENCH_CHATS", "30,10");
    if only.is_empty() || only == "chat_list" {
        chat_list(&mut r, chats[0], chats[1]);
    }
    if only == "chat_list" {
        return write_report(&r);
    }
    crypto_micro(&mut r);
    for n in &scales {
        rotation(&mut r, *n, true);
        rotation(&mut r, *n, false);
    }
    for n in &scales {
        contacts(&mut r, *n);
    }
    contact_import(&mut r);
    feed(&mut r, env_num("BENCH_AUTHORS", 300));
    media(&mut r, env_num("BENCH_MEDIA_MB", 64));
    write_report(&r);
}
fn write_report(r: &Report) {
    let out = std::path::PathBuf::from(
        std::env::var("BENCH_OUT").unwrap_or_else(|_| "target/bench".into()),
    );
    std::fs::create_dir_all(&out).unwrap();
    std::fs::write(out.join("results.json"), serde_json::to_vec_pretty(&json!({"rows":r.rows,"cpu":std::thread::available_parallelism().map(|n|n.get()).unwrap_or(0)})).unwrap()).unwrap();
    let md = markdown(&r.rows);
    std::fs::write(out.join("summary.md"), &md).unwrap();
    if let Ok(p) = std::env::var("GITHUB_STEP_SUMMARY") {
        use std::io::Write;
        let mut f = std::fs::OpenOptions::new().append(true).open(p).unwrap();
        writeln!(f, "## Benchmarks\n\n{md}").unwrap();
    }
}
