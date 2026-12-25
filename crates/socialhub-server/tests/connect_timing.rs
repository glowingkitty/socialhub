//! How long the in-person QR connect takes, step by step (Marco, 6 Dec 2026: the "Connecting"
//! screen after a scan was slow). Runs the exact ops the iOS app sends, in the app's order, for a
//! brand-new guest scanning an account with a private picture, background and About me. Every
//! HTTP round trip is counted; the report adds a phone round trip (`PHONE_RTT_MS`) per sequential
//! request, which is what dominates on a mobile network. Run with `--nocapture` (and `--release`
//! for realistic crypto times) to see the table.
mod common;
use anyhow::Result;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{native::NativeTransport, Request, Response, Transport};
use socialhub_web_core::Session;
use std::{
    sync::{Arc, Mutex},
    time::Instant,
};

/// A typical mobile round trip (LTE/5G to the EU server).
const PHONE_RTT_MS: u64 = 120;

#[derive(Default)]
struct Log {
    /// Sequential round trips (a parallel batch counts once) and requests.
    rounds: u64,
    requests: u64,
    paths: Vec<String>,
}
#[derive(Clone)]
struct Counted {
    inner: NativeTransport,
    log: Arc<Mutex<Log>>,
}
impl Transport for Counted {
    fn request(&mut self, request: Request) -> Result<Response> {
        {
            let mut log = self.log.lock().unwrap();
            log.rounds += 1;
            log.requests += 1;
            log.paths
                .push(format!("{} {}", request.method, request.path));
        }
        self.inner.request(request)
    }
    fn request_many(&mut self, requests: Vec<Request>, parallel: usize) -> Vec<Result<Response>> {
        {
            let mut log = self.log.lock().unwrap();
            if !requests.is_empty() {
                log.rounds += requests.len().div_ceil(parallel.max(1)) as u64;
            }
            log.requests += requests.len() as u64;
            for r in &requests {
                log.paths
                    .push(format!("{} {} (parallel)", r.method, r.path));
            }
        }
        self.inner.request_many(requests, parallel)
    }
}

fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_millis() as u64
}

struct Device {
    core: Session<Counted>,
    log: Arc<Mutex<Log>>,
}
fn device(s: &System) -> Device {
    let log = Arc::new(Mutex::new(Log::default()));
    let transport = Counted {
        inner: NativeTransport::new(&s.base).unwrap(),
        log: log.clone(),
    };
    let core = Session::new(&s.base, transport, now_ms)
        .unwrap()
        .with_platform("non_attested");
    Device { core, log }
}
impl Device {
    fn ok(&mut self, op: &str, args: Value) -> Value {
        self.core
            .call(op, &args, None)
            .unwrap_or_else(|e| panic!("{op}: {e:#}"))
    }
    fn ok_bytes(&mut self, op: &str, args: Value, bytes: &[u8]) -> Value {
        self.core
            .call(op, &args, Some(bytes))
            .unwrap_or_else(|e| panic!("{op}: {e:#}"))
    }
    fn reset(&self) {
        *self.log.lock().unwrap() = Log::default();
    }
}

struct Step {
    name: &'static str,
    ms: u128,
    rounds: u64,
    requests: u64,
    paths: Vec<String>,
}
/// Time one step and count its round trips.
fn step<R>(
    d: &mut Device,
    name: &'static str,
    steps: &mut Vec<Step>,
    f: impl FnOnce(&mut Device) -> R,
) -> R {
    d.reset();
    let started = Instant::now();
    let r = f(d);
    let ms = started.elapsed().as_millis();
    let log = std::mem::take(&mut *d.log.lock().unwrap());
    steps.push(Step {
        name,
        ms,
        rounds: log.rounds,
        requests: log.requests,
        paths: log.paths,
    });
    r
}
fn report(title: &str, steps: &[Step]) -> u64 {
    println!("\n{title}");
    println!(
        "{:<44} {:>8} {:>7} {:>9} {:>12}",
        "step", "local ms", "rounds", "requests", "phone ms"
    );
    let mut total = 0;
    for s in steps {
        let phone = s.ms as u64 + s.rounds * PHONE_RTT_MS;
        total += phone;
        println!(
            "{:<44} {:>8} {:>7} {:>9} {:>12}",
            s.name, s.ms, s.rounds, s.requests, phone
        );
        if std::env::var("CONNECT_TIMING_PATHS").is_ok() {
            for p in &s.paths {
                println!("      {p}");
            }
        }
    }
    println!(
        "{:<44} {:>8} {:>7} {:>9} {:>12}",
        "total",
        steps.iter().map(|s| s.ms).sum::<u128>(),
        steps.iter().map(|s| s.rounds).sum::<u64>(),
        steps.iter().map(|s| s.requests).sum::<u64>(),
        total
    );
    total
}

fn system(strict: bool) -> System {
    System::configured(|s| {
        s.privacy_qr_strict = strict;
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn jpeg(w: u32, h: u32, bg: [u8; 3], fg: [u8; 3]) -> Vec<u8> {
    let img = image::RgbImage::from_fn(w, h, |x, y| {
        image::Rgb(
            if x > w / 4 && x < 3 * w / 4 && y > h / 4 && y < 3 * h / 4 {
                fg
            } else {
                bg
            },
        )
    });
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(img)
        .write_to(&mut out, image::ImageFormat::Jpeg)
        .unwrap();
    out.into_inner()
}
const SKY: [u8; 3] = [90, 150, 210];
const SKIN: [u8; 3] = [224, 172, 105]; // the mock's "face" marker
const FIELD: [u8; 3] = [60, 140, 60];

/// Marco: an account with private name, picture, background, About me and a met post.
pub(crate) fn owner(s: &System) -> Device {
    let mut d = device(s);
    let address = email(s, "timing_owner");
    let sent = d.ok("email_code", json!({"email":address}));
    let id = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&id);
    d.ok("signup", json!({"email":address,"username":"timing_owner","password":PASSWORD,"verification_id":id,"code":code}));
    d.ok("profile_private_name_set", json!({"name":"Marco Timing"}));
    d.ok(
        "profile_shared_set",
        json!({"shared":{"name":"Marco Timing","note":"Ask me about night trains"}}),
    );
    let small = jpeg(213, 160, SKY, SKIN);
    let medium = jpeg(1365, 1024, SKY, SKIN);
    let large = jpeg(2048, 1536, SKY, SKIN);
    d.ok_bytes(
        "private_profile_image_set_checked",
        json!({"small":socialhub_client_core::encoded(&small),"medium":socialhub_client_core::encoded(&medium)}),
        &large,
    );
    let (card, header) = (jpeg(640, 400, SKY, FIELD), jpeg(1600, 1000, SKY, FIELD));
    d.ok_bytes(
        "private_profile_background_set_checked",
        json!({"card":socialhub_client_core::encoded(&card),
            "crop":{"header":{"x":500,"y":300,"zoom":100},"card":{"x":200,"y":500,"zoom":150}}}),
        &header,
    );
    d.ok(
        "post",
        json!({"text":"met post for the timing run","audience":"met"}),
    );
    d
}

/// The iOS scan flow, step by step (ConnectionScanSheet.connect, then the profile it opens).
/// Returns (scanner steps, owner steps) and whether the scanner saw each part.
pub(crate) fn scan_flow(s: &System, owner: &mut Device) -> (Vec<Step>, Vec<Step>, Value) {
    let marco = owner.ok("status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned();
    let code = owner.ok("connection_code", json!({}));
    let token = code["token"].as_str().unwrap().to_owned();
    let mut scanner = device(s);
    let mut steps = vec![];
    // The guest's name sheet (shown before the scan opens anything).
    step(&mut scanner, "guest_start (name sheet)", &mut steps, |d| {
        d.ok("guest_start", json!({"name":"Sam Timing"}))
    });
    let preview = step(&mut scanner, "connection_preview", &mut steps, |d| {
        d.ok(
            "connection_preview",
            json!({"token":token,"key":code["profile_key"]}),
        )
    });
    step(
        &mut scanner,
        "save contact (contacts + contact_save)",
        &mut steps,
        |d| {
            d.ok("contacts", json!({}));
            let link = json!({"id":"profile-link","platform":"text","kind":"socialhub-profile",
            "raw":format!("acct:{marco}"),"label":"SocialHub profile","via":"scan"});
            d.ok(
                "contact_save",
                json!({"form":{"name":"Marco Timing","accounts":[link]}}),
            )
        },
    );
    step(&mut scanner, "guest_connect", &mut steps, |d| {
        d.ok("guest_connect", json!({}))
    });
    step(&mut scanner, "connection_redeem", &mut steps, |d| {
        d.ok(
            "connection_redeem",
            json!({"ticket":preview["ticket"],"token":token,"peer":preview["peer"]}),
        )
    });
    step(
        &mut scanner,
        "connections (profile opens)",
        &mut steps,
        |d| d.ok("connections", json!({})),
    );
    // PA-4: the key comes in the owner's first card. On the wake (Apple) or the 1 s sync while
    // the QR is shown (web), the owner sends only that card; the scanner fetches only its cards.
    let mut owner_steps = vec![];
    step(
        owner,
        "peer_cards_publish_new (wake)",
        &mut owner_steps,
        |d| d.ok("peer_cards_publish_new", json!({})),
    );
    step(&mut scanner, "peer_cards_receive (wake)", &mut steps, |d| {
        d.ok("peer_cards_receive", json!({}))
    });
    let about_late = step(
        &mut scanner,
        "About me opens (after the owner's card)",
        &mut steps,
        |d| {
            d.core
                .call("private_profile_refresh", &json!({"peer_id":marco}), None)
                .unwrap_or(Value::Null)
        },
    );
    let _about_again = step(
        &mut scanner,
        "private_profile_refresh (About me)",
        &mut steps,
        |d| {
            d.core
                .call("private_profile_refresh", &json!({"peer_id":marco}), None)
                .unwrap_or(Value::Null)
        },
    );
    let picture = step(&mut scanner, "private picture (small)", &mut steps, |d| {
        d.core.profile_image(&marco, "private", "small").is_ok()
    });
    let background = step(&mut scanner, "private background (card)", &mut steps, |d| {
        d.core.profile_background(&marco, "private", "card").is_ok()
    });
    let posts = step(&mut scanner, "author_page (met posts)", &mut steps, |d| {
        d.core
            .call("author_page", &json!({"id":marco}), None)
            .map(|p| {
                p["posts"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter(|p| p["body_access"] == "available")
                    .count()
            })
            .unwrap_or(0)
    });

    // The owner's next poll, then the scanner's profile on the owner's side.
    let scanner_id = scanner.ok("status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned();
    step(owner, "peer_cards_sync (poll)", &mut owner_steps, |d| {
        d.ok("peer_cards_sync", json!({}))
    });
    let row = step(owner, "connections", &mut owner_steps, |d| {
        d.ok("connections", json!({}))
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["peer"]["id"] == scanner_id.as_str())
            .cloned()
    });
    // The scanner's next poll after that brings the owner's card (picture keys) if it was missing.
    let late = step(
        &mut scanner,
        "scanner poll: cards, picture, met posts",
        &mut steps,
        |d| {
            let synced = d.ok("peer_cards_sync", json!({}));
            let r = d.core.profile_image(&marco, "private", "small");
            if let Err(e) = &r {
                println!("picture after polls: {e:#}; sync {synced}");
            }
            let posts = d
                .core
                .call("author_page", &json!({"id":marco}), None)
                .map(|p| p.to_string().contains("met post for the timing run"))
                .unwrap_or(false);
            (r.is_ok(), posts)
        },
    );
    let seen = json!({
        "name_at_preview": preview["shared"]["name"],
        "about_at_scan": preview["shared"]["note"],
        "about": about_late["shared"]["note"],
        "picture_at_open": picture,
        "background_at_open": background,
        "picture_after_polls": late.0,
        "met_posts_after_owner_poll": late.1,
        "met_posts": posts,
        "owner_sees_name": row.map(|r| r["peer"]["private_name"].clone()),
    });
    (steps, owner_steps, seen)
}

#[test]
fn qr_connect_timing_for_a_new_guest_scanning_an_account() {
    guest_scan_timing(false);
}

#[test]
fn qr_connect_timing_with_the_strict_switch() {
    guest_scan_timing(true);
}

fn guest_scan_timing(strict: bool) {
    let s = system(strict);
    let mut marco = owner(&s);
    // Marco's app has been open for a while (the start-up heal already ran).
    marco.ok("peer_cards_sync", json!({}));
    let (steps, owner_steps, seen) = scan_flow(&s, &mut marco);
    let total = report("Scanner (new guest, iOS order)", &steps);
    report("Owner (next poll)", &owner_steps);
    println!("\nseen: {seen}");
    // Until the profile opens: the scanner's steps up to the open, plus the owner's card
    // (PA-4) and half the 1 s sync interval while the QR is shown.
    let until_open: u64 = steps
        .iter()
        .take_while(|s| s.name != "About me opens (after the owner's card)")
        .chain(owner_steps.iter().take(1))
        .map(|s| s.ms as u64 + s.rounds * PHONE_RTT_MS)
        .sum::<u64>()
        + 500;
    println!("until the profile opens (phone estimate): {until_open} ms; whole flow {total} ms");
    // PA-4: with the strict switch the scan shows nothing private; About me, picture and
    // background open once the owner's card arrived. Off, the scan shows them as before. Met
    // posts always wait until the owner's device wrapped the met key.
    assert_eq!(seen["name_at_preview"].is_null(), strict, "{seen}");
    assert_eq!(seen["about_at_scan"].is_null(), strict, "{seen}");
    assert_eq!(seen["about"], "Ask me about night trains", "{seen}");
    assert_eq!(seen["owner_sees_name"], "Sam Timing");
    assert_eq!(seen["picture_after_polls"], true, "{seen}");
    assert_eq!(seen["met_posts_after_owner_poll"], true, "{seen}");
}

// ---- Speed after a scan (Marco, 23 Dec 2026): the flow the apps run with decision B. --------

/// A mobile round trip, sampled: log-normal, median 120 ms, slowest 5 % at about 300 ms
/// (LTE/5G to the EU server). Deterministic, so a slower build fails reliably.
struct Rtt(u64);
impl Rtt {
    fn next(&mut self) -> u64 {
        // xorshift, then Box-Muller for a standard normal.
        let mut u = || {
            self.0 ^= self.0 << 13;
            self.0 ^= self.0 >> 7;
            self.0 ^= self.0 << 17;
            ((self.0 >> 11) as f64 + 0.5) / (1u64 << 53) as f64
        };
        let (a, b) = (u(), u());
        let z = (-2.0 * a.ln()).sqrt() * (2.0 * std::f64::consts::PI * b).cos();
        (120.0 * (0.557 * z).exp()) as u64
    }
    /// A phone's time for a step: its measured local time (client crypto and the server)
    /// plus a sampled round trip per sequential round.
    fn phone(&mut self, s: &Step) -> u64 {
        s.ms as u64 + (0..s.rounds).map(|_| self.next()).sum::<u64>()
    }
}

fn fast_system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.privacy_qr_strict = true;
        s.privacy_qr_once = true;
        s.privacy_push_sealed = true;
        s.privacy_delete_ended = true;
    })
}

fn percentile(mut v: Vec<u64>, p: f64) -> u64 {
    v.sort_unstable();
    v[((v.len() - 1) as f64 * p).round() as usize]
}

/// One scan, as the apps run it after the change: what each phone waits for until it shows the
/// full result. Scanner: preview, then redeem (the one-time copy and the sealed profile come in
/// the same answer), then the private picture. Owner: the long-poll answers, then one
/// `connections` call opens the scanner's introduction (name and picture). Everything else
/// (contact save, met place, cards) runs after the result shows and is not counted.
fn fast_scan(
    s: &System,
    owner: &mut Device,
    marco: &str,
    guest: bool,
) -> (Vec<Step>, Vec<Step>, Value) {
    let codes = owner.ok("qr_code_local", json!({"count":3}));
    owner.ok("qr_copies_publish", json!({"codes":codes["upcoming"]}));
    let code = codes["upcoming"][0].clone();
    let token = code["token"].as_str().unwrap().to_owned();
    let once = code["once"].as_str().unwrap().to_owned();
    let watch = owner.ok("connection_code_watch", json!({}));
    let wait_path = format!(
        "/connections/code/wait/{}",
        watch["watch_id"].as_str().unwrap()
    );
    let after = watch["count"].as_u64().unwrap();
    let base = s.base.clone();
    // The owner's phone, waiting while the QR is shown.
    let waiting = std::thread::spawn(move || {
        let mut t = NativeTransport::new(&base).unwrap();
        let r = t
            .request(Request {
                method: "GET".into(),
                path: wait_path,
                headers: Default::default(),
                query: [("after".to_string(), after.to_string())].into(),
                json: None,
                body: None,
            })
            .unwrap();
        (Instant::now(), r.json.unwrap_or(Value::Null))
    });

    let mut scanner = device(s);
    let mut steps = vec![];
    if guest {
        // The apps start this when the camera opens, before any code is found (it needs no
        // code). Reported, not counted after the scan; a code found sooner waits for the rest.
        step(
            &mut scanner,
            "guest prepare (camera opening)",
            &mut steps,
            |d| {
                d.ok("guest_start", json!({"name":"Sam Speed"}));
                d.ok("guest_connect", json!({}))
            },
        );
    } else {
        let address = email(s, &format!("speed_{}", uuid::Uuid::new_v4().simple()));
        let sent = scanner.ok("email_code", json!({"email":address}));
        let id = sent["verification_id"].as_str().unwrap().to_owned();
        let c = mailbox_code(&id);
        let name = format!("sp{}", &uuid::Uuid::new_v4().simple().to_string()[..12]);
        scanner.ok("signup", json!({"email":address,"username":name,"password":PASSWORD,"verification_id":id,"code":c}));
        scanner.ok("profile_private_name_set", json!({"name":"Sam Speed"}));
    }
    let preview = step(&mut scanner, "connection_preview", &mut steps, |d| {
        d.ok("connection_preview", json!({"token":token}))
    });
    let redeemed = step(
        &mut scanner,
        "connection_redeem (+ About me)",
        &mut steps,
        |d| {
            d.ok(
            "connection_redeem",
            json!({"ticket":preview["ticket"],"token":token,"peer":preview["peer"],"once":once,"card":false}),
        )
        },
    );
    let redeemed_at = Instant::now();
    let picture = step(&mut scanner, "private picture (small)", &mut steps, |d| {
        d.core.profile_image(marco, "private", "small").is_ok()
    });

    let (woke_at, woke) = waiting.join().unwrap();
    let mut owner_steps = vec![Step {
        name: "long-poll answers (after the redeem)",
        ms: woke_at.saturating_duration_since(redeemed_at).as_millis(),
        // The answer travels one way; half a round trip, counted as a round to stay safe.
        rounds: 1,
        requests: 1,
        paths: vec![],
    }];
    let scanner_id = scanner.ok("status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned();
    // Who connected: the scanner's sealed introduction (name and picture), one call.
    let row = step(
        owner,
        "connection_requests scanned (name, picture)",
        &mut owner_steps,
        |d| {
            d.ok("connection_requests", json!({"scanned":true,"newest":true}))
                .as_array()
                .unwrap()
                .iter()
                .find(|r| r["sender"]["id"] == scanner_id.as_str())
                .cloned()
        },
    );
    // Background on the scanner, not counted: its card to the owner.
    scanner.ok("connection_card_publish", json!({"peer_id":marco}));
    let seen = json!({
        "about": redeemed["private_profile"]["shared"]["note"],
        "name": redeemed["private_profile"]["shared"]["name"],
        "picture": picture,
        "woke": woke["count"].as_u64().map(|c| c > after),
        "owner_sees_name": row.map(|r| r["name"].clone()),
    });
    (steps, owner_steps, seen)
}

#[test]
fn scan_shows_the_full_result_fast_on_both_phones() {
    let s = fast_system();
    let mut marco = owner(&s);
    marco.ok("peer_cards_sync", json!({}));
    marco.ok("qr_key_ensure", json!({}));
    let marco_id = marco.ok("status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned();
    let mut rtt = Rtt(0x9e37_79b9_7f4a_7c15);
    let (mut scanner_ms, mut owner_ms, mut prepare_ms) = (vec![], vec![], vec![]);
    let runs = 12;
    for run in 0..runs {
        let guest = run % 2 == 0;
        let (steps, owner_steps, seen) = fast_scan(&s, &mut marco, &marco_id, guest);
        if run < 2 {
            report(
                &format!("Scanner ({})", if guest { "guest" } else { "account" }),
                &steps,
            );
            report("Owner", &owner_steps);
            println!("seen: {seen}");
        }
        // PA-28..PA-30 hold on the fast path: About me opens from the one-time copy, the
        // owner is woken and sees who connected.
        assert_eq!(seen["about"], "Ask me about night trains", "{seen}");
        assert_eq!(seen["picture"], true, "{seen}");
        assert_eq!(seen["woke"], true, "{seen}");
        assert_eq!(seen["owner_sees_name"], "Sam Speed", "{seen}");
        // Each step's phone time, with its own sampled round trips.
        let phone: Vec<(&str, u64)> = steps.iter().map(|s| (s.name, rtt.phone(s))).collect();
        let of = |name: &str| phone.iter().find(|p| p.0 == name).map_or(0, |p| p.1);
        if guest {
            prepare_ms.push(of("guest prepare (camera opening)"));
        }
        let scanner_total = of("connection_preview")
            + of("connection_redeem (+ About me)")
            + of("private picture (small)");
        // The owner's result follows the scanner's redeem.
        let owner_total = of("connection_preview")
            + of("connection_redeem (+ About me)")
            + owner_steps.iter().map(|s| rtt.phone(s)).sum::<u64>();
        scanner_ms.push(scanner_total);
        owner_ms.push(owner_total);
    }
    let line = format!(
        "scan speed: scanner median {} ms / p95 {} ms, owner median {} ms / p95 {} ms ({runs} runs)",
        percentile(scanner_ms.clone(), 0.5),
        percentile(scanner_ms.clone(), 0.95),
        percentile(owner_ms.clone(), 0.5),
        percentile(owner_ms.clone(), 0.95),
    );
    println!(
        "guest preparation while the camera opens: median {} ms / p95 {} ms",
        percentile(prepare_ms.clone(), 0.5),
        percentile(prepare_ms, 0.95)
    );
    println!("\n{line}");
    // Marco's target, held by this test: under 1.5 s median, under 3 s for the slowest 5 %.
    assert!(percentile(scanner_ms.clone(), 0.5) < 1500, "{line}");
    assert!(percentile(scanner_ms, 0.95) < 3000, "{line}");
    assert!(percentile(owner_ms.clone(), 0.5) < 1500, "{line}");
    assert!(percentile(owner_ms, 0.95) < 3000, "{line}");
}
