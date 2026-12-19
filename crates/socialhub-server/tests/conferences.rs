//! Conferences end to end (docs/specs/conference-schedules.md): the venue space that shows only
//! while something happens, one parent event with imported sub-events that never reach the map or
//! the lists, deterministic imports (idempotent, stable ids, cancellations, truncated feeds),
//! search, the ticket flag, moderation of imported text and Congress-scale performance.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_server::conference_feeds::{self as feeds, Config, Item, Parsed};
use std::time::Instant;

const VENUE: &str = "0d0e0f10-1112-4314-9516-171819202122";

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn at(days: i64, hour: u32) -> String {
    let d = chrono::Utc::now().date_naive() + chrono::Duration::days(days);
    format!("{}T{hour:02}:00:00+01:00", d.format("%Y-%m-%d"))
}

fn config(feed_url: &str) -> Config {
    Config::parse(
        &serde_json::to_vec(&json!({
            "id": "demo-con", "name": "Demo Con", "short_name": "DC", "description": "A test conference.",
            "timezone": "Europe/Berlin", "starts_at": at(4, 0), "ends_at": at(8, 0), "ticket_required": true,
            "venue": {"id": VENUE, "title": "Demo Hall", "address": "Example Street 1, Hamburg", "city": "Hamburg",
                      "country": "DE", "lat_e6": 53_562_300, "lon_e6": 9_975_600, "map_days_around": 1},
            "source": {"name": "Demo Org", "url": "https://example.org/schedule/", "licence": "CC BY 4.0",
                       "attribution": "Schedule data: Demo Org"},
            "feeds": [
                {"id": "official", "format": "frab_json", "url": feed_url, "kind": "official",
                 "page_url": "https://example.org/event/{slug}/", "moderation": "trusted"},
                {"id": "sessions", "format": "ical", "url": "http://127.0.0.1:9/sessions.ics", "kind": "self_organised"}
            ]
        }))
        .unwrap(),
    )
    .unwrap()
}

fn item(guid: &str, title: &str, day: i64, hour: u32, room: Option<&str>) -> Item {
    let start = chrono::DateTime::parse_from_rfc3339(&at(day, hour))
        .unwrap()
        .to_utc();
    Item {
        external_id: guid.into(),
        title: title.into(),
        text: format!("About {title}."),
        starts_at: Some(start),
        ends_at: Some(start + chrono::Duration::minutes(45)),
        room: room.map(Into::into),
        slug: Some(guid.into()),
        speakers: vec!["Ada Example".into()],
        ..Item::default()
    }
}

fn parsed(items: Vec<Item>) -> Parsed {
    Parsed { items, skipped: 0 }
}

fn setup() -> (System, Config) {
    let s = system();
    let conf = config("https://example.org/schedule.json");
    s.runtime
        .block_on(feeds::sync_config(s.state.pool.clone(), conf.clone()))
        .unwrap();
    (s, conf)
}

fn apply(s: &System, conf: &Config, feed: usize, items: Vec<Item>) -> feeds::Stats {
    s.runtime
        .block_on(feeds::apply(
            &s.state,
            conf,
            &conf.feeds[feed],
            parsed(items),
        ))
        .unwrap()
}

fn schedule(c: &mut Sdk, conf: &Config) -> Vec<Value> {
    c.get(&format!("/public/events/{}/schedule", conf.event_id()))
        .unwrap()["sessions"]
        .as_array()
        .unwrap()
        .clone()
}

fn search(c: &mut Sdk, q: &str) -> Vec<Value> {
    c.get(&format!("/public/events/search?q={q}")).unwrap()["results"]
        .as_array()
        .unwrap()
        .clone()
}

#[test]
fn venue_shows_on_the_map_only_while_something_happens() {
    let (s, _conf) = setup();
    let mut guest = s.client();
    let listed = |g: &mut Sdk| {
        g.get("/public/spaces").unwrap()["spaces"]
            .as_array()
            .unwrap()
            .iter()
            .any(|v| v["id"] == VENUE)
    };
    // Starts in two days with one day around: shown from tomorrow, so today it is not yet.
    assert!(!listed(&mut guest));
    s.sql(&format!("UPDATE spaces SET active_from=now()-interval '1 hour', active_until=now()+interval '1 day' WHERE id='{VENUE}'"));
    assert!(listed(&mut guest));
    let space = guest.get("/public/spaces").unwrap()["spaces"]
        .as_array()
        .unwrap()
        .iter()
        .find(|v| v["id"] == VENUE)
        .unwrap()
        .clone();
    assert_eq!(space["kind"], "venue");
    assert_eq!(space["category"], "Event venue");
    s.sql(&format!("UPDATE spaces SET active_from=now()-interval '3 days', active_until=now()-interval '1 day' WHERE id='{VENUE}'"));
    assert!(!listed(&mut guest));
    // Community listings always show.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM spaces WHERE id='{VENUE}' AND kind='venue'"
        )),
        1
    );
}

#[test]
fn parent_shows_in_lists_and_sessions_only_in_the_schedule() {
    let (s, conf) = setup();
    apply(
        &s,
        &conf,
        0,
        vec![
            item("g1", "Embedded Rust", 3, 10, Some("Hall A")),
            item("g2", "Open hacking", 3, 12, None),
        ],
    );
    let mut guest = s.client();
    let mut member = s.user("conf_reader", true);
    for list in [
        guest.get("/public/events").unwrap(),
        member.get("/events").unwrap(),
    ] {
        let listed = list["community_events"].as_array().unwrap();
        assert_eq!(listed.len(), 1, "{list}");
        assert_eq!(listed[0]["id"], conf.event_id());
        assert_eq!(listed[0]["item"]["title"], "Demo Con");
        assert_eq!(listed[0]["item"]["ticket_required"], true);
        assert_eq!(listed[0]["space_id"], VENUE);
        assert_eq!(listed[0]["conference"]["short_name"], "DC");
        assert_eq!(listed[0]["conference"]["session_count"], 2);
        assert_eq!(
            listed[0]["conference"]["source"]["attribution"],
            "Schedule data: Demo Org"
        );
    }
    // Not in the space's events either: a session is never a map pin.
    let at_venue = guest.get(&format!("/public/events?space={VENUE}")).unwrap();
    assert_eq!(at_venue["community_events"].as_array().unwrap().len(), 1);

    let sessions = schedule(&mut guest, &conf);
    assert_eq!(sessions.len(), 2);
    let embedded = sessions
        .iter()
        .find(|v| v["item"]["title"] == "Embedded Rust")
        .unwrap();
    assert_eq!(embedded["item"]["room"], "Hall A");
    assert_eq!(embedded["item"]["parent_event_id"], conf.event_id());
    assert_eq!(embedded["item"]["ticket_required"], true);
    assert_eq!(
        embedded["listing_source"]["url"],
        "https://example.org/event/g1/"
    );
    assert_eq!(embedded["imported"]["feed_kind"], "official");
    assert_eq!(embedded["conference"]["name"], "Demo Con");
    let open = sessions
        .iter()
        .find(|v| v["item"]["title"] == "Open hacking")
        .unwrap();
    assert!(
        open["item"]["room"].is_null(),
        "no room is null, the apps say 'Room to be announced'"
    );

    // One session by id (members) and the schedule of something that is not a conference.
    let one = member
        .get(&format!("/events/{}", embedded["id"].as_str().unwrap()))
        .unwrap();
    assert_eq!(one["item"]["title"], "Embedded Rust");
    assert!(guest
        .get("/public/events/6f2d8a4e-3b1c-5d7e-9f01-234567890abc/schedule")
        .is_err());
}

#[test]
fn imports_are_idempotent_and_ids_survive_time_and_room_changes() {
    let (s, conf) = setup();
    let first = apply(
        &s,
        &conf,
        0,
        vec![
            item("g1", "Talk", 3, 10, Some("A")),
            item("g2", "Other", 3, 11, Some("B")),
        ],
    );
    assert_eq!((first.added, first.unchanged), (2, 0));
    let again = apply(
        &s,
        &conf,
        0,
        vec![
            item("g1", "Talk", 3, 10, Some("A")),
            item("g2", "Other", 3, 11, Some("B")),
        ],
    );
    assert_eq!((again.added, again.updated, again.unchanged), (0, 0, 2));
    let id = conf.session_id("official", "g1");
    assert!(socialhub_server::community_catalog::is_event_id(&id));

    // Moved and in another room: same id, one revision, the previous values.
    let moved = apply(
        &s,
        &conf,
        0,
        vec![
            item("g1", "Talk", 4, 15, Some("C")),
            item("g2", "Other", 3, 11, Some("B")),
        ],
    );
    assert_eq!((moved.updated, moved.unchanged), (1, 1));
    let mut guest = s.client();
    let sessions = schedule(&mut guest, &conf);
    let talk = sessions
        .iter()
        .find(|v| v["id"] == id)
        .expect("same id after the change");
    assert_eq!(talk["item"]["room"], "C");
    assert_eq!(talk["imported"]["revision"], 1);
    assert_eq!(talk["imported"]["change"]["kind"], "time_room");
    assert_eq!(talk["imported"]["change"]["previous"]["room"], "A");
    assert_eq!(
        s.count("SELECT count(*) FROM community_events WHERE parent_id IS NOT NULL"),
        2
    );

    // A pure text change is applied without a revision.
    let mut edited = item("g2", "Other", 3, 11, Some("B"));
    edited.text = "New abstract".into();
    apply(
        &s,
        &conf,
        0,
        vec![item("g1", "Talk", 4, 15, Some("C")), edited],
    );
    let sessions = schedule(&mut guest, &conf);
    let other = sessions
        .iter()
        .find(|v| v["item"]["title"] == "Other")
        .unwrap();
    assert_eq!(other["item"]["text"], "New abstract");
    assert_eq!(other["imported"]["revision"], 0);
}

#[test]
fn a_vanished_session_is_cancelled_not_deleted_and_can_return() {
    let (s, conf) = setup();
    let items = |n: usize| -> Vec<Item> {
        (0..n)
            .map(|i| {
                item(
                    &format!("g{i}"),
                    &format!("Talk {i}"),
                    3,
                    9 + (i as u32 % 8),
                    Some("A"),
                )
            })
            .collect()
    };
    apply(&s, &conf, 0, items(12));
    let gone = apply(&s, &conf, 0, items(11));
    assert_eq!(gone.cancelled, 1);
    let mut guest = s.client();
    let sessions = schedule(&mut guest, &conf);
    assert_eq!(
        sessions.len(),
        12,
        "cancelled sessions stay in the schedule"
    );
    let cancelled = sessions
        .iter()
        .find(|v| v["item"]["title"] == "Talk 11")
        .unwrap();
    assert_eq!(cancelled["item"]["cancelled"], true);
    assert_eq!(cancelled["imported"]["change"]["kind"], "cancelled");
    assert!(
        search(&mut guest, "talk%2011").is_empty(),
        "cancelled sessions leave the search"
    );
    // Back in the feed: restored with the same id.
    let back = apply(&s, &conf, 0, items(12));
    assert_eq!(back.restored, 1);
    let sessions = schedule(&mut guest, &conf);
    let restored = sessions
        .iter()
        .find(|v| v["item"]["title"] == "Talk 11")
        .unwrap();
    assert_eq!(restored["item"]["cancelled"], false);
    assert_eq!(restored["imported"]["change"]["kind"], "restored");
    assert_eq!(restored["id"], conf.session_id("official", "g11"));
}

#[test]
fn a_truncated_or_empty_feed_cancels_nothing() {
    let (s, conf) = setup();
    let items: Vec<Item> = (0..20)
        .map(|i| item(&format!("g{i}"), &format!("Talk {i}"), 3, 10, Some("A")))
        .collect();
    apply(&s, &conf, 0, items.clone());
    let empty = apply(&s, &conf, 0, vec![]);
    assert!(empty.suspicious && empty.cancelled == 0);
    let half = apply(&s, &conf, 0, items[..5].to_vec());
    assert!(half.suspicious && half.cancelled == 0);
    assert_eq!(
        s.count("SELECT count(*) FROM community_events WHERE cancelled_at IS NOT NULL"),
        0
    );
    // An explicit STATUS:CANCELLED always counts.
    let mut one = items.clone();
    one[0].cancelled = true;
    assert_eq!(apply(&s, &conf, 0, one).cancelled, 1);
}

#[test]
fn items_without_a_time_stay_hidden_until_one_is_set() {
    let (s, conf) = setup();
    let mut later = item("g1", "Time to be announced", 3, 10, None);
    later.starts_at = None;
    later.ends_at = None;
    let stats = apply(
        &s,
        &conf,
        0,
        vec![later.clone(), item("g2", "Scheduled", 3, 10, None)],
    );
    assert_eq!((stats.added, stats.skipped), (1, 1));
    let mut guest = s.client();
    assert_eq!(schedule(&mut guest, &conf).len(), 1);
    assert!(search(&mut guest, "announced").is_empty());
    apply(
        &s,
        &conf,
        0,
        vec![
            item("g1", "Time to be announced", 3, 14, None),
            item("g2", "Scheduled", 3, 10, None),
        ],
    );
    let sessions = schedule(&mut guest, &conf);
    assert_eq!(sessions.len(), 2);
    // The id the item will get is the one it always had.
    assert!(sessions
        .iter()
        .any(|v| v["id"] == conf.session_id("official", "g1")));
    // And it can lose its time again: hidden, not deleted.
    later.external_id = "g1".into();
    apply(
        &s,
        &conf,
        0,
        vec![later, item("g2", "Scheduled", 3, 10, None)],
    );
    assert_eq!(schedule(&mut guest, &conf).len(), 1);
    assert_eq!(
        s.count("SELECT count(*) FROM community_events WHERE parent_id IS NOT NULL"),
        2
    );
}

#[test]
fn search_finds_sessions_marked_with_their_conference_and_ticket() {
    let (s, conf) = setup();
    apply(
        &s,
        &conf,
        0,
        vec![
            item(
                "g1",
                "Embedded systems for the impatient",
                3,
                10,
                Some("Hall A"),
            ),
            item("g2", "Knitting", 3, 12, Some("Hall B")),
        ],
    );
    let mut guest = s.client();
    let mut member = s.user("conf_searcher", true);
    let found = search(&mut guest, "embedded");
    assert_eq!(found.len(), 1);
    assert_eq!(
        found[0]["item"]["title"],
        "Embedded systems for the impatient"
    );
    assert_eq!(found[0]["conference"]["short_name"], "DC");
    assert_eq!(found[0]["conference"]["ticket_required"], true);
    assert_eq!(found[0]["item"]["parent_event_id"], conf.event_id());
    // Speakers, rooms and conference names match too; every word must.
    assert_eq!(search(&mut guest, "ada%20knitting").len(), 1);
    assert_eq!(search(&mut guest, "embedded%20knitting").len(), 0);
    let by_name = member.get("/events/search?q=demo").unwrap()["results"]
        .as_array()
        .unwrap()
        .clone();
    assert_eq!(
        by_name[0]["id"],
        conf.event_id(),
        "the conference itself comes first"
    );
    assert!(
        guest.get("/public/events/search?q=a").is_err(),
        "one letter is not a search"
    );
    assert!(
        guest.get("/public/events/search?q=%25%25").is_ok(),
        "wildcards are plain text"
    );
}

#[test]
fn imported_text_goes_through_moderation_and_held_sessions_are_invisible() {
    let (s, conf) = setup();
    let mut bad = item("s2", "Quiet talk", 3, 11, Some("Hall B"));
    bad.text = "watch your back".into();
    let items = vec![
        item("s1", "Friendly meetup", 3, 10, Some("Hall A")),
        bad.clone(),
    ];
    // The self-organised feed checks its text (the mock model blocks threats).
    let stats = apply(&s, &conf, 1, items.clone());
    assert_eq!((stats.added, stats.held), (2, 1));
    let mut guest = s.client();
    let titles: Vec<String> = schedule(&mut guest, &conf)
        .iter()
        .map(|v| v["item"]["title"].as_str().unwrap().to_owned())
        .collect();
    assert_eq!(titles, vec!["Friendly meetup"]);
    assert!(search(&mut guest, "quiet").is_empty());
    assert!(guest
        .get(&format!(
            "/public/events/{}",
            conf.session_id("sessions", "s2")
        ))
        .is_err());
    // Unchanged text is not checked again, and a fixed text goes live.
    assert_eq!(apply(&s, &conf, 1, items).unchanged, 2);
    bad.text = "Friendly again".into();
    apply(
        &s,
        &conf,
        1,
        vec![item("s1", "Friendly meetup", 3, 10, Some("Hall A")), bad],
    );
    assert_eq!(schedule(&mut guest, &conf).len(), 2);
    // The trusted official feed skips the model.
    let mut official = item("o1", "Official", 3, 10, Some("Hall A"));
    official.text = "watch your back".into();
    assert_eq!(apply(&s, &conf, 0, vec![official]).held, 0);
}

#[test]
fn stars_survive_changes_and_reach_the_people_met() {
    let (s, conf) = setup();
    apply(&s, &conf, 0, vec![item("g1", "Talk", 3, 10, Some("A"))]);
    let session = conf.session_id("official", "g1");
    let mut ada = s.user("conf_ada", true);
    let mut bo = s.user("conf_bo", true);
    connect(&mut ada, &mut bo);
    ada.set_event_mark(&conf.event_id(), Some("going")).ok();
    ada.set_event_mark(&session, Some("interested")).unwrap();
    // The room and time change; the mark's key (the id) is the same.
    apply(&s, &conf, 0, vec![item("g1", "Talk", 4, 16, Some("Z"))]);
    for c in [&mut ada, &mut bo] {
        c.sync_peer_cards().unwrap();
    }
    let marks = bo.peer_event_marks()[id(&ada.account)]
        .as_array()
        .cloned()
        .unwrap_or_default();
    assert!(
        marks.contains(&json!({"i": session, "s": "i"})),
        "{marks:?}"
    );
    // The change is recorded on the session for each device to compare with its own marks.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM community_events WHERE id='{session}' AND revision=1"
        )),
        1
    );
}

#[test]
fn any_member_event_can_require_a_ticket() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let space = s.seed_space();
    let mut host = s.user("ticket_host", true);
    let mut item = json!({"title":"Ticketed gig","text":"Doors at 8.","starts_at":at(5,20),"ends_at":at(5,23),"timezone":"Europe/Berlin",
        "place":{"address":"Tempelhofer Feld, Berlin","space_id":space,"lat_e6":52_473_000,"lon_e6":13_401_000},"ticket_required":true});
    let created = host
        .item_write("event", item.clone(), "public", &[], None)
        .unwrap();
    let listed = host.events_list(None).unwrap();
    let found = listed
        .as_array()
        .unwrap()
        .iter()
        .find(|v| v["id"] == created["id"])
        .unwrap();
    assert_eq!(found["item"]["ticket_required"], true);
    item["ticket_required"] = json!("yes");
    assert!(host.item_write("event", item, "public", &[], None).is_err());
}

#[test]
fn a_feed_over_http_uses_conditional_requests_and_records_its_state() {
    use std::io::{Read, Write};
    let s = system();
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}/schedule.json", listener.local_addr().unwrap());
    let body = json!({"schedule":{"conference":{"days":[{"rooms":{"Hall A":[
        {"guid":"h1","date":at(3,10),"duration":"00:30","title":"Over the wire","slug":"wire"}]}}]}}}).to_string();
    let served = std::sync::Arc::new(std::sync::Mutex::new(vec![]));
    let log = served.clone();
    let reply = body.clone();
    std::thread::spawn(move || {
        for stream in listener.incoming().take(2) {
            let mut stream = stream.unwrap();
            let mut buf = [0u8; 4096];
            let n = stream.read(&mut buf).unwrap();
            let request = String::from_utf8_lossy(&buf[..n]).to_lowercase();
            let conditional = request.contains("if-none-match: \"v1\"");
            log.lock().unwrap().push(conditional);
            let response = if conditional {
                "HTTP/1.1 304 Not Modified\r\nETag: \"v1\"\r\nConnection: close\r\n\r\n".to_string()
            } else {
                format!("HTTP/1.1 200 OK\r\nETag: \"v1\"\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}", reply.len(), reply)
            };
            stream.write_all(response.as_bytes()).unwrap();
        }
    });
    let conf = config(&url);
    s.runtime
        .block_on(feeds::sync_config(s.state.pool.clone(), conf.clone()))
        .unwrap();
    let first = s
        .runtime
        .block_on(feeds::run_feed(&s.state, &conf, &conf.feeds[0]));
    assert_eq!(first["status"], "ok", "{first}");
    assert_eq!(first["stats"]["added"], 1);
    let second = s
        .runtime
        .block_on(feeds::run_feed(&s.state, &conf, &conf.feeds[0]));
    assert_eq!(second["status"], "not_modified", "{second}");
    assert_eq!(*served.lock().unwrap(), vec![false, true]);
    let mut guest = s.client();
    assert_eq!(
        schedule(&mut guest, &conf)[0]["item"]["title"],
        "Over the wire"
    );
    // A broken feed is recorded and changes nothing.
    let bad = config("http://127.0.0.1:9/never.json");
    let failed = s
        .runtime
        .block_on(feeds::run_feed(&s.state, &bad, &bad.feeds[0]));
    assert_eq!(failed["status"], "error");
    assert_eq!(schedule(&mut guest, &conf).len(), 1);
    // The CLI/worker pass skips feeds that are not due.
    let pass = s
        .runtime
        .block_on(feeds::run(&s.state, std::slice::from_ref(&conf), false))
        .unwrap();
    assert_eq!(pass.len(), 1, "{pass:?}");
    assert_eq!(pass[0]["feed"], "sessions");
}

#[test]
fn congress_scale_stays_fast() {
    let (s, conf) = setup();
    let items: Vec<Item> = (0..1000)
        .map(|i| {
            item(
                &format!("guid-{i}"),
                &format!("Session number {i} about topic {}", i % 37),
                2 + (i % 4) as i64,
                9 + (i % 12) as u32,
                Some(&format!("Room {}", i % 25)),
            )
        })
        .collect();
    let started = Instant::now();
    let stats = apply(&s, &conf, 0, items.clone());
    let import = started.elapsed();
    assert_eq!(stats.added, 1000);
    let started = Instant::now();
    let again = apply(&s, &conf, 0, items);
    let reimport = started.elapsed();
    assert_eq!((again.unchanged, again.added), (1000, 0));
    let mut guest = s.client();
    let started = Instant::now();
    let sessions = schedule(&mut guest, &conf);
    let read = started.elapsed();
    assert_eq!(sessions.len(), 1000);
    let started = Instant::now();
    let found = search(&mut guest, "topic%2013");
    let searched = started.elapsed();
    assert!(!found.is_empty());
    let started = Instant::now();
    let lists = guest.get("/public/events").unwrap();
    let list = started.elapsed();
    assert_eq!(lists["community_events"].as_array().unwrap().len(), 1);
    eprintln!("1000 sessions: import {import:?}, re-import {reimport:?}, schedule {read:?}, search {searched:?}, list {list:?}");
    assert!(
        import.as_secs() < 30 && reimport.as_secs() < 10,
        "{import:?} {reimport:?}"
    );
    assert!(read.as_secs() < 3 && searched.as_secs() < 2 && list.as_secs() < 2);
}

#[test]
fn a_catalog_import_never_removes_the_venue() {
    let (s, _conf) = setup();
    let data = json!({"events": [], "complete_spaces": true, "spaces": []});
    s.runtime
        .block_on(socialhub_server::community_catalog::import(
            &s.state.pool,
            &serde_json::to_vec(&data).unwrap(),
        ))
        .unwrap();
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM spaces WHERE id='{VENUE}'")),
        1
    );
}
