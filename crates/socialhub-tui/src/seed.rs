//! `socialhub-tui seed`: build a large, realistic, end-to-end encrypted dataset on a LOCAL
//! development server through the real core (signup, connections, audience grants, encrypted
//! posts, key rotation, encrypted contact book, MLS chats), and `socialhub-tui bench`: page
//! through the whole feed headlessly and report load/decrypt timings as JSON.
//!
//! Development only: verification codes are read from the server's development mailbox, and
//! accounts get the development entitlement. It refuses non-local servers.
use crate::worker::{counting, stats_of};
use anyhow::{bail, ensure, Context, Result};
use rayon::prelude::*;
use serde_json::{json, Value};
use socialhub_client_core::{
    contact_model::Edit,
    native::{NativeTransport, SessionStore},
    timeline, Client,
};
use std::{
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicUsize, Ordering},
        Mutex,
    },
    time::Instant,
};

const FIRST: &[&str] = &[
    "Amina",
    "Marco",
    "Jakob",
    "Matteo",
    "Karim",
    "Ada",
    "Lena",
    "Christopher",
    "Sofia",
    "Noah",
    "Mia",
    "Elias",
    "Hanna",
    "Yusuf",
    "Lea",
    "Mateo",
    "Aylin",
    "Jonas",
    "Ines",
    "Tariq",
    "Greta",
    "Luca",
    "Nora",
    "Felix",
    "Emre",
    "Clara",
    "Omar",
    "Paula",
    "Ravi",
    "Selin",
    "Theo",
    "Zoe",
    "Bruno",
    "Ida",
    "Kenji",
    "Lotte",
    "Mehmet",
    "Nadia",
    "Oskar",
    "Priya",
];
const LAST: &[&str] = &[
    "Okafor", "Rossi", "Schmidt", "Bianchi", "Haddad", "Lovelace", "Wagner", "Nolan", "Petrova",
    "Becker", "Yilmaz", "Costa", "Novak", "Meyer", "Fischer", "Kowalski", "Silva", "Hoffmann",
    "Larsen", "Moreau", "Tanaka", "Nguyen", "Weber", "Jansen",
];
const CITIES: &[&str] = &[
    "Berlin",
    "Berlin",
    "Berlin",
    "Berlin",
    "Potsdam",
    "Leipzig",
    "Hamburg",
    "Dresden",
    "Munich",
    "Cologne",
    "Copenhagen",
    "Lisbon",
];
const PLACES: &[(&str, f64, f64)] = &[
    ("xHain Hack & Makespace", 52.5126, 13.4208),
    ("Neighbourhood Garden", 52.4874, 13.4251),
    ("Tempelhofer Feld", 52.4731, 13.4039),
    ("Café Fincan", 52.4881, 13.4302),
    ("Spinnerei", 51.3290, 12.3266),
    ("Elbstrand", 53.5450, 9.8700),
];
const POSTS: &[&str] = &[
    "A table full of half-finished ideas and really good company. Who's joining again on Friday?",
    "We have two spots left for Saturday's garden afternoon. Bring yourself; we'll bring the tea.",
    "Finally fixed the old radio. It only plays one station, but it's a good one.",
    "Sunset from the roof tonight. Worth the five flights of stairs.",
    "Anyone up for a slow bike ride along the canal on Sunday morning?",
    "Made too much soup again. Knock if you're hungry.",
    "First try at screen printing: wobbly, colourful, very happy with it.",
    "The library has a seed exchange now. Took tomatoes, left basil.",
    "Thanks to everyone who helped move the workbench. You're the best.",
    "Quiet corner, warm drinks, a stack of sketchbooks. Come draw with us.",
];
const COMMENTS: &[&str] = &[
    "Count me in!",
    "This is lovely.",
    "See you there 🙂",
    "Saving this for later.",
    "Wish I could come!",
];

pub struct SeedOptions {
    pub api_url: String,
    pub mailbox: PathBuf,
    pub session: PathBuf,
    pub contacts: usize,
    pub address_book: usize,
    pub posts_per_contact: usize,
    pub close_every: usize,
    pub rotations: usize,
    pub chats: usize,
    pub events: usize,
    pub threads: usize,
    pub password: String,
    pub prefix: String,
}

type Plain = Client<NativeTransport>;

fn pick<T>(list: &[T], i: usize) -> &T {
    &list[i % list.len()]
}

fn local_only(api: &str) -> Result<()> {
    let url = url_host(api);
    ensure!(
        matches!(url.as_str(), "localhost" | "127.0.0.1"),
        "seed only runs against a local development server (got {url})"
    );
    Ok(())
}
fn url_host(api: &str) -> String {
    api.split("://")
        .nth(1)
        .unwrap_or("")
        .split(['/', ':'])
        .next()
        .unwrap_or("")
        .to_string()
}

/// Read the verification code the development server wrote for this request.
fn mailbox_code(mailbox: &Path, verification_id: &str) -> Result<String> {
    let path = mailbox.join(verification_id);
    for _ in 0..50 {
        if let Ok(data) = std::fs::read(&path) {
            let v: Value = serde_json::from_slice(&data)?;
            let _ = std::fs::remove_file(&path);
            return Ok(v["code"]
                .as_str()
                .context("mailbox entry without code")?
                .to_string());
        }
        std::thread::sleep(std::time::Duration::from_millis(100));
    }
    bail!("no development mailbox entry at {} (is --mailbox the server's .local/development-mailbox?)", path.display())
}

fn signup_plain(o: &SeedOptions, email: &str, username: &str) -> Result<Plain> {
    let mut c = Client::native(&o.api_url)?;
    let r = c.post_json("/auth/email/request", json!({"email":email}))?;
    let id = r["verification_id"]
        .as_str()
        .context("verification_id")?
        .to_string();
    ensure!(
        r["delivery"] == "development_mailbox",
        "the server sends real email; seed needs the development mailbox"
    );
    let code = mailbox_code(&o.mailbox, &id)?;
    c.signup(email, username, &o.password, &id, &code)?;
    c.post_json("/development/entitlement", json!({}))?;
    Ok(c)
}

/// A member's client state without the (non-`Send`) journal, so phases can run in parallel.
/// Rebuilt with `open` (no password unwrap needed) and stored back with `keep`.
#[derive(Clone)]
struct Snap {
    token: Value,
    account: Value,
    bundle: Value,
    master: Value,
    vault: Value,
    device_id: String,
    state: Value,
    revision: Value,
    email: Value,
    adapter: String,
}
impl Snap {
    fn of(c: &Plain) -> Self {
        Self {
            token: c.token.clone(),
            account: c.account.clone(),
            bundle: c.bundle.clone(),
            master: c.master.clone(),
            vault: c.vault.clone(),
            device_id: c.device_id.clone(),
            state: c.state.clone(),
            revision: c.revision.clone(),
            email: c.email.clone(),
            adapter: c.adapter.clone(),
        }
    }
    fn open(&self, api: &str) -> Result<Plain> {
        let mut c = Client::native(api)?;
        c.token = self.token.clone();
        c.account = self.account.clone();
        c.bundle = self.bundle.clone();
        c.master = self.master.clone();
        c.vault = self.vault.clone();
        c.device_id = self.device_id.clone();
        c.state = self.state.clone();
        c.revision = self.revision.clone();
        c.email = self.email.clone();
        c.adapter = self.adapter.clone();
        Ok(c)
    }
}

struct Member {
    snap: Snap,
    id: String,
    username: String,
    name: String,
    city: &'static str,
    close: bool,
}

fn phase<T>(report: &mut Vec<Value>, name: &str, f: impl FnOnce() -> Result<T>) -> Result<T> {
    let start = Instant::now();
    eprint!("{name}… ");
    let out = f()?;
    let s = start.elapsed().as_secs_f64();
    eprintln!("{s:.1}s");
    report.push(json!({"phase":name,"seconds":(s*10.0).round()/10.0}));
    Ok(out)
}

pub fn seed(o: SeedOptions) -> Result<Value> {
    local_only(&o.api_url)?;
    rayon::ThreadPoolBuilder::new()
        .num_threads(o.threads.max(1))
        .build_global()
        .ok();
    let store = SessionStore::new(o.session.clone());
    let guard = store.locked()?;
    ensure!(
        !guard.exists(),
        "{} already exists; choose a new --session path",
        guard.path().display()
    );
    let mut report = vec![];
    let p = &o.prefix;

    // The viewer: the account the TUI signs in as.
    let viewer_name = format!("{p}viewer");
    let mut viewer = phase(&mut report, "viewer signup", || {
        signup_plain(&o, &format!("{viewer_name}@example.org"), &viewer_name)
    })?;
    guard.attach(&mut viewer);
    viewer.publish_device()?;
    guard.save(&viewer)?;
    let viewer_id = viewer.account["id"]
        .as_str()
        .context("viewer id")?
        .to_string();

    // Members, in parallel.
    let done = AtomicUsize::new(0);
    let total = o.contacts;
    let mut members: Vec<Member> = phase(&mut report, &format!("{total} member signups"), || {
        (0..total)
            .into_par_iter()
            .map(|i| {
                let name = format!("{} {}", pick(FIRST, i), pick(LAST, i / FIRST.len() + i));
                let username = format!("{p}{}{i}", pick(FIRST, i).to_lowercase());
                let c = signup_plain(&o, &format!("{username}@example.org"), &username)?;
                let n = done.fetch_add(1, Ordering::Relaxed) + 1;
                if n.is_multiple_of(100) {
                    eprint!("{n} ");
                }
                Ok(Member {
                    id: c.account["id"].as_str().context("id")?.to_string(),
                    snap: Snap::of(&c),
                    username,
                    name,
                    city: pick(CITIES, i * 7 + i / 3),
                    close: o.close_every > 0 && i % o.close_every == 0,
                })
            })
            .collect::<Result<Vec<_>>>()
    })?;

    // Connections: the viewer asks, each member accepts (and grants its audience keys).
    let requests = phase(&mut report, "connection requests", || {
        members
            .iter()
            .map(|m| {
                Ok(viewer.request_connection(&m.id, None)?["id"]
                    .as_str()
                    .unwrap_or("")
                    .to_string())
            })
            .collect::<Result<Vec<_>>>()
    })?;
    phase(&mut report, "accept + share audiences", || {
        members
            .par_iter_mut()
            .zip(requests.par_iter())
            .try_for_each(|(m, request)| -> Result<()> {
                let mut client = m.snap.open(&o.api_url)?;
                let id = if request.is_empty() {
                    let r = client.get("/connections/requests")?;
                    r["requests"][0]["id"]
                        .as_str()
                        .context("request id")?
                        .to_string()
                } else {
                    request.clone()
                };
                client.accept_connection(&id)?;
                if m.close {
                    // They count the viewer as a close friend: their close posts become readable.
                    client.set_close(&viewer_id, true, true)?;
                }
                m.snap = Snap::of(&client);
                Ok(())
            })
    })?;
    phase(&mut report, "viewer shares audiences", || {
        viewer.share_audiences()?;
        // One batched change for all close friends (one request, one key share).
        let close: Vec<(String, bool, bool)> = members
            .iter()
            .filter(|m| m.close)
            .map(|m| (m.id.clone(), true, true))
            .collect();
        viewer.set_close_many(&close)?;
        Ok(())
    })?;

    // Posts: public / met / close, most with a city or place label inside the payload.
    let post_ids = Mutex::new(vec![]);
    phase(
        &mut report,
        &format!("{} encrypted posts", total * o.posts_per_contact),
        || {
            members
                .par_iter_mut()
                .enumerate()
                .try_for_each(|(i, m)| -> Result<()> {
                    let mut client = m.snap.open(&o.api_url)?;
                    for k in 0..o.posts_per_contact {
                        let n = i * 31 + k * 7;
                        let audience = match n % 10 {
                            0..=2 => "public",
                            3 if m.close => "close",
                            _ => "met",
                        };
                        let place = match n % 4 {
                            0 => None,
                            1 => {
                                let (label, la, lo) = *pick(PLACES, n);
                                Some(timeline::location(
                                    "exact",
                                    label,
                                    (la * 1e6) as i64,
                                    (lo * 1e6) as i64,
                                )?)
                            }
                            _ => {
                                let city = m.city;
                                let pt = socialhub_client_core::grouping::known_city(city)
                                    .context("city")?;
                                Some(timeline::location(
                                    "city",
                                    city,
                                    (pt.latitude * 1e6) as i64,
                                    (pt.longitude * 1e6) as i64,
                                )?)
                            }
                        };
                        let r = client.post_with_location(pick(POSTS, n), audience, None, place)?;
                        if k == 0 {
                            if let Some(id) = r["id"].as_str() {
                                post_ids
                                    .lock()
                                    .unwrap()
                                    .push((id.to_string(), audience.to_string()));
                            }
                        }
                    }
                    m.snap = Snap::of(&client);
                    Ok(())
                })
        },
    )?;

    // Key rotation: a member ends a connection with someone else; their next posts use a new
    // epoch that the viewer must fetch and open in addition to the old one.
    phase(
        &mut report,
        &format!("{} key rotations", o.rotations),
        || {
            members
                .par_iter_mut()
                .take(o.rotations)
                .enumerate()
                .try_for_each(|(i, m)| -> Result<()> {
                    let leaver_name = format!("{p}leaver{i}");
                    let mut leaver =
                        signup_plain(&o, &format!("{leaver_name}@example.org"), &leaver_name)?;
                    let leaver_id = leaver.account["id"].as_str().context("id")?.to_string();
                    let mut client = m.snap.open(&o.api_url)?;
                    let req = client.request_connection(&leaver_id, None)?;
                    leaver.accept_connection(req["id"].as_str().context("request id")?)?;
                    client.share_audiences()?;
                    client.disconnect(&leaver_id)?;
                    for k in 0..2 {
                        client.post(
                            &format!("{} (after rotation {k})", pick(POSTS, i + k)),
                            "met",
                            None,
                        )?;
                    }
                    m.snap = Snap::of(&client);
                    Ok(())
                })
        },
    )?;

    // Comments from the viewer on a sample of posts.
    let ids = post_ids.into_inner().unwrap();
    // A reply to a public post is public; to a private post it uses the parent's audience.
    let (comments, comment_errors) = phase(&mut report, "comments", || {
        let (mut ok, mut failed) = (0, vec![]);
        for (i, (id, audience)) in ids.iter().step_by(10).enumerate() {
            match viewer.post(pick(COMMENTS, i), audience, Some(id)) {
                Ok(_) => ok += 1,
                Err(e) => failed.push(e.to_string()),
            }
        }
        Ok((ok, failed))
    })?;

    // The viewer's encrypted contact book: every member plus address-book-only people.
    phase(
        &mut report,
        &format!("{} encrypted contacts + sync", total + o.address_book),
        || {
            // One bulk import (one journal write), not one `contact_edit` per person.
            let mut edits = Vec::with_capacity(members.len() + o.address_book);
            for (i, m) in members.iter().enumerate() {
                let mut e = Edit::default();
                e.fields.insert("name".into(), json!(m.name));
                e.fields.insert(
                    "relationship".into(),
                    json!(if m.close { "close_friend" } else { "met" }),
                );
                e.fields
                    .insert("home_cities".into(), json!([{"name":m.city}]));
                let (place, ..) = *pick(PLACES, i);
                e.fields
                    .insert("met".into(), json!({"name":place,"source":"typed"}));
                if let Some(link) = socialhub_client_core::links::parse_contact_link(&format!(
                    "https://example.org/@{}",
                    m.username
                )) {
                    let mut a = Value::Object(
                        socialhub_client_core::links::sanitize_account(&link).unwrap_or_default(),
                    );
                    a["via"] = json!("paste");
                    e.add_accounts.push(a);
                }
                edits.push((e, None));
            }
            for i in 0..o.address_book {
                let mut e = Edit::default();
                e.fields.insert(
                    "name".into(),
                    json!(format!("{} {}", pick(FIRST, i + 3), pick(LAST, i + 5))),
                );
                e.fields
                    .insert("home_cities".into(), json!([{"name":pick(CITIES, i)}]));
                e.fields
                    .insert("phone".into(), json!(format!("+49151{:07}", 1_000_000 + i)));
                if let Ok(a) = socialhub_client_core::links::typed_account(
                    "signal",
                    &format!("+49151{:07}", 1_000_000 + i),
                ) {
                    let mut a = Value::Object(
                        socialhub_client_core::links::sanitize_account(&a).unwrap_or_default(),
                    );
                    a["via"] = json!("typed");
                    e.add_accounts.push(a);
                }
                edits.push((e, None));
            }
            viewer.contacts_import(edits)?;
            for _ in 0..100 {
                viewer.sync_contacts()?;
                if viewer.contacts_pending() == 0 {
                    break;
                }
            }
            Ok(())
        },
    )?;

    // A few MLS chats with history.
    phase(&mut report, &format!("{} chats", o.chats), || {
        let mut clients = members
            .iter()
            .take(o.chats)
            .map(|m| m.snap.open(&o.api_url))
            .collect::<Result<Vec<_>>>()?;
        for c in clients.iter_mut() {
            c.publish_device()?;
        }
        for (i, (m, c)) in members.iter().zip(clients.iter_mut()).enumerate() {
            let chat = viewer.create_chat(std::slice::from_ref(&m.id))?;
            viewer.send_chat(
                &chat,
                &format!("Hi {}! Great to meet you at {}.", m.name, pick(PLACES, i).0),
            )?;
            c.sync_chat(&chat)?;
            c.send_chat(&chat, pick(COMMENTS, i))?;
        }
        Ok(())
    })?;

    let likes = phase(&mut report, "likes", || {
        let mut n = 0;
        for (id, _) in ids.iter().step_by(3) {
            if viewer.like(id, true).is_ok() {
                n += 1;
            }
        }
        Ok(n)
    })?;
    phase(&mut report, "spaces", || {
        const SPACES: &[(&str, &str, &str, &str, &str, f64, f64)] = &[
            (
                "xHain Hack & Makespace",
                "Makerspace",
                "Berlin",
                "Grünberger Str. 14",
                "Tue–Sun 14:00–22:00",
                52.5126,
                13.4208,
            ),
            (
                "Neighbourhood Garden",
                "Community garden",
                "Berlin",
                "Hasenheide 54",
                "Daily 9:00–19:00",
                52.4874,
                13.4251,
            ),
            (
                "Café Fincan",
                "Café",
                "Berlin",
                "Altenbraker Str. 26",
                "Daily 10:00–18:00",
                52.4720,
                13.4390,
            ),
            (
                "Kiezküche",
                "Shared kitchen",
                "Berlin",
                "Weserstr. 166",
                "Thu 18:00–22:00",
                52.4846,
                13.4386,
            ),
            (
                "Bibliothek am Luisenbad",
                "Library",
                "Berlin",
                "Travemünder Str. 2",
                "Mon–Sat 10:00–20:00",
                52.5528,
                13.3797,
            ),
            (
                "Freiland Potsdam",
                "Youth & culture centre",
                "Potsdam",
                "Friedrich-Engels-Str. 22",
                "Wed–Sun 16:00–24:00",
                52.3906,
                13.0645,
            ),
            (
                "Spinnerei",
                "Arts centre",
                "Leipzig",
                "Spinnereistraße 7",
                "Tue–Sat 11:00–18:00",
                51.3290,
                12.3266,
            ),
            (
                "Fab Lab Hamburg",
                "Makerspace",
                "Hamburg",
                "Bernstorffstr. 118",
                "Tue–Fri 15:00–21:00",
                53.5590,
                9.9590,
            ),
        ];
        let mut client = members
            .first()
            .context("no members")?
            .snap
            .open(&o.api_url)?;
        for (title, category, city, address, hours, la, lo) in SPACES {
            client.create_space(
                title,
                json!({"category":category,"city":city,"address":format!("{address}, {city}"),"hours":hours,"description":pick(POSTS, title.len()),"lat_e6":(la*1e6) as i64,"lon_e6":(lo*1e6) as i64}),
            )?;
        }
        Ok(())
    })?;
    phase(&mut report, &format!("{} events", o.events), || {
        let start = crate::model::now_unix();
        for (i, m) in members.iter().take(o.events).enumerate() {
            let mut client = m.snap.open(&o.api_url)?;
            let s = start + (i as i64 % 14) * 86_400 + 3600 * (2 + i as i64 % 6);
            let iso = |t: i64| {
                let (y, mo, d) = crate::model::civil_from_days(t.div_euclid(86_400));
                let r = t.rem_euclid(86_400);
                format!(
                    "{y:04}-{mo:02}-{d:02}T{:02}:{:02}:00Z",
                    r / 3600,
                    r % 3600 / 60
                )
            };
            // Every event happens at a space: the member adds the place as one.
            let space = client.create_space(
                pick(PLACES, i).0,
                json!({"category":"Community space","city":"Berlin","address":pick(PLACES,i).0,"description":pick(POSTS, i),"lat_e6":52_500_000,"lon_e6":13_400_000}),
            )?;
            client.item_write(
                "event",
                json!({"title":format!("{} at {}", ["Crafting night","Garden afternoon","Drawing circle","Shared dinner"][i%4], pick(PLACES,i).0),"text":pick(POSTS,i),"starts_at":iso(s),"ends_at":iso(s+3*3600),"timezone":"UTC","place":{"address":pick(PLACES,i).0,"space_id":space}}),
                "public",
                &[],
                None,
            )?;
        }
        Ok(())
    })?;
    guard.save(&viewer)?;
    Ok(json!({
        "viewer": {"username": viewer_name, "email": format!("{viewer_name}@example.org"), "session": o.session},
        "members": total,
        "address_book": o.address_book,
        "posts": total * o.posts_per_contact + o.rotations * 2,
        "close_friends": members.iter().filter(|m| m.close).count(),
        "rotations": o.rotations,
        "comments": comments,
        "likes": likes,
        "comment_errors": comment_errors.iter().take(5).collect::<Vec<_>>(),
        "phases": report,
    }))
}

/// Unlock a session and page through the whole feed, like scrolling to the end in the TUI.
pub fn bench(session: &Path, password: &str, page: u32, max_pages: usize) -> Result<Value> {
    let store = SessionStore::new(session);
    let guard = store.locked()?;
    let record: Value = serde_json::from_slice(&std::fs::read(guard.path())?)?;
    let api = record["api_url"]
        .as_str()
        .context("invalid journal")?
        .to_string();
    let start = Instant::now();
    let mut c = Client::from_record(&record, password, counting(&api)?)?;
    guard.attach(&mut c);
    let unlock_ms = start.elapsed().as_secs_f64() * 1000.0;
    let t = Instant::now();
    c.sync_contacts()?;
    let contacts = c.contacts_list()?.as_array().map(Vec::len).unwrap_or(0);
    let contacts_ms = t.elapsed().as_secs_f64() * 1000.0;
    let mut pages = vec![];
    let (mut cursor, mut posts, mut unreadable) = (None, 0usize, 0usize);
    let (mut fetch_total, mut open_total) = (0.0, 0.0);
    for _ in 0..max_pages {
        let t = Instant::now();
        let raw = c.fetch_feed_page(cursor, page)?;
        let fetch = t.elapsed().as_secs_f64() * 1000.0;
        let t = Instant::now();
        let views = c.open_posts(&raw["posts"])?;
        let open = t.elapsed().as_secs_f64() * 1000.0;
        let bad = views
            .iter()
            .filter(|v| v["body_access"] != "available")
            .count();
        posts += views.len();
        unreadable += bad;
        fetch_total += fetch;
        open_total += open;
        pages.push(json!({"posts":views.len(),"fetch_ms":fetch.round(),"open_ms":open.round()}));
        cursor = raw["next_cursor"].as_i64();
        if cursor.is_none() {
            break;
        }
    }
    let net = stats_of(&c);
    let mut routes: Vec<Value> = net
        .routes
        .iter()
        .map(|(r, (n, ms))| json!({"route":r,"requests":n,"ms":ms.round()}))
        .collect();
    routes.sort_by(|a, b| {
        b["ms"]
            .as_f64()
            .unwrap_or(0.0)
            .total_cmp(&a["ms"].as_f64().unwrap_or(0.0))
    });
    Ok(json!({
        "unlock_ms": unlock_ms.round(),
        "contacts": contacts,
        "contacts_sync_ms": contacts_ms.round(),
        "feed": {
            "posts": posts, "unreadable": unreadable, "pages": pages.len(), "page_size": page,
            "fetch_ms": fetch_total.round(), "open_ms": open_total.round(),
            "open_ms_per_post": if posts > 0 { (open_total / posts as f64 * 100.0).round() / 100.0 } else { 0.0 },
        },
        "requests": net.requests, "bytes": net.bytes, "errors": net.errors, "network_ms": net.net_ms.round(),
        "routes": routes,
        "per_page": pages,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn seed_refuses_remote_servers() {
        assert!(local_only("http://localhost:8017").is_ok());
        assert!(local_only("http://127.0.0.1:8017/").is_ok());
        assert!(local_only("https://api.example.org").is_err());
    }
}
