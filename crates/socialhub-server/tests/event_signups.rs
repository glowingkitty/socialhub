//! Event privacy and sign-ups (docs/specs/events-projects.md "Address and sign-ups"): a public
//! event whose address only people who signed up see never leaks the exact place to anyone else
//! (lists, detail, profile tab, duplicate check, signed-out catalog, calendar file, the public
//! index), the area circle's random offset stays put, sign-ups that need the host's approval,
//! required sign-up questions, answers sealed to the host (ciphertext on the server, deleted
//! with the event or 30 days after it), and the community-guideline check (Jev, the mock) on
//! creation and on every edit of the title or description of events and projects.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::items::event_ics;

const ADDRESS: &str = "Kastanienallee 12, 10435 Berlin";
const LAT: i64 = 52_538_100;
const LON: i64 = 13_410_200;

fn system() -> System {
    let system = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    system.seed_space();
    system
}

fn at(days: i64, hour: u32) -> String {
    let d = chrono::Utc::now().date_naive() + chrono::Duration::days(days);
    format!("{}T{hour:02}:00:00+01:00", d.format("%Y-%m-%d"))
}

/// A public house party whose address only attendees see.
fn party(title: &str, extra: Value) -> Value {
    let mut e = json!({"title":title,"text":"Bring a snack.","starts_at":at(4,19),"ends_at":at(4,23),"timezone":"Europe/Berlin",
        "place":{"space_id":SPACE,"address":ADDRESS,"label":"Hinterhof","lat_e6":LAT,"lon_e6":LON,"visibility":"attendees"}});
    for (k, v) in extra.as_object().unwrap() {
        e[k] = v.clone();
    }
    e
}

fn create(c: &mut Sdk, item: Value, audience: &str) -> String {
    let r = c.item_write("event", item, audience, &[], None).unwrap();
    assert_eq!(r["status"], "published", "{r}");
    id(&r)
}

/// Great-circle distance in metres between two e6 points.
fn metres(a: (i64, i64), b: (i64, i64)) -> f64 {
    let rad = |x: i64| (x as f64 / 1e6).to_radians();
    let (la, lb) = (rad(a.0), rad(b.0));
    let (dlat, dlon) = (lb - la, rad(b.1) - rad(a.1));
    let h = (dlat / 2.0).sin().powi(2) + la.cos() * lb.cos() * (dlon / 2.0).sin().powi(2);
    2.0 * 6_371_000.0 * h.sqrt().asin()
}

fn area_of(v: &Value) -> (i64, i64) {
    let a = &v["item"]["place"]["area"];
    (a["lat_e6"].as_i64().unwrap(), a["lon_e6"].as_i64().unwrap())
}

/// Nothing in a raw response carries the exact place.
fn no_leak(what: &str, v: &Value) {
    let s = v.to_string();
    for secret in [
        "Kastanienallee",
        &LAT.to_string(),
        &LON.to_string(),
        "Hinterhof",
    ] {
        assert!(!s.contains(secret), "{what} leaks {secret}: {s}");
    }
}

#[test]
fn an_address_for_attendees_never_reaches_anyone_else() {
    let s = system();
    let mut host = s.user("host", true);
    let mut guest = s.user("guest", true);
    let mut curious = s.user("curious", true);
    let mut visitor = s.client();
    let e = create(&mut host, party("Courtyard party", json!({})), "public");
    let host_id = id(&host.account);

    // The signed payload holds only a salted digest; the exact place is stored apart.
    let stored = s.json(&format!("SELECT payload::jsonb FROM posts WHERE id='{e}'"));
    no_leak("the stored payload", &stored);
    assert_eq!(stored["place"]["visibility"], "attendees");

    // The host sees everything, and the circle the others see.
    let mine = host.event_get(&e).unwrap();
    assert_eq!(mine["item"]["place"]["address"], ADDRESS);
    assert_eq!(mine["item"]["place"]["lat_e6"], LAT);
    assert!(mine["item"]["place"].get("nonce").is_none());

    // Everyone else: an area circle of 500 m around a randomly offset centre.
    let v = curious.event_get(&e).unwrap();
    assert_eq!(v["item"]["place"]["hidden"], true);
    assert_eq!(v["item"]["place"]["visibility"], "attendees");
    assert!(v["item"]["place"]["address"].is_null());
    assert_eq!(v["item"]["place"]["area"]["radius_m"], 500);
    let centre = area_of(&v);
    let off = metres(centre, (LAT, LON));
    assert!(off <= 501.0, "the circle contains the real point ({off} m)");
    assert_ne!(centre, (LAT, LON), "the centre is not the real point");
    // The calendar file of a non-attendee has no location.
    assert!(!event_ics(&v).unwrap().contains("LOCATION"));

    // Raw responses of every endpoint that returns events.
    let raw = [
        ("/events", curious.get("/events").unwrap()),
        (
            "/events/{id}",
            curious.get(&format!("/events/{e}")).unwrap(),
        ),
        ("/posts/{id}", curious.get(&format!("/posts/{e}")).unwrap()),
        (
            "/people/{id}/events",
            curious.get(&format!("/people/{host_id}/events")).unwrap(),
        ),
        (
            "/events/similar",
            curious
                .get(&format!(
                    "/events/similar?q=courtyard+party&lat_e6={LAT}&lon_e6={LON}"
                ))
                .unwrap(),
        ),
        ("/public/events", visitor.get("/public/events").unwrap()),
        (
            "/public/events/similar",
            visitor
                .get("/public/events/similar?q=courtyard+party")
                .unwrap(),
        ),
        ("/items/notices", curious.get("/items/notices").unwrap()),
    ];
    for (what, r) in &raw {
        no_leak(what, r);
    }
    // The similar check found it (and the signed-out catalog lists it) with the circle.
    let listed = raw[5].1["events"]
        .as_array()
        .unwrap()
        .iter()
        .find(|x| x["id"] == e)
        .cloned()
        .unwrap();
    assert_eq!(listed["area"]["radius_m"], 500);
    assert_eq!(
        (
            listed["area"]["lat_e6"].as_i64().unwrap(),
            listed["area"]["lon_e6"].as_i64().unwrap()
        ),
        centre
    );
    assert_eq!(
        raw[4].1["events"].as_array().unwrap().len(),
        1,
        "{}",
        raw[4].1
    );
    // The public index (map, distance filter) holds the circle's centre, not the point.
    let row = s.json(&format!(
        "SELECT row_to_json(i) FROM event_index i WHERE post_id='{e}'"
    ));
    assert_eq!(
        (
            row["lat_e6"].as_i64().unwrap(),
            row["lon_e6"].as_i64().unwrap()
        ),
        centre
    );

    // The offset is drawn once: asking again, or an edit that keeps the point, changes nothing.
    for _ in 0..3 {
        assert_eq!(area_of(&curious.event_get(&e).unwrap()), centre);
    }
    let r = host
        .item_write(
            "event",
            party("Courtyard party, now with music", json!({})),
            "public",
            &[],
            Some(&e),
        )
        .unwrap();
    assert_eq!(r["status"], "published");
    assert_eq!(area_of(&curious.event_get(&e).unwrap()), centre);

    // "Interested" is not a sign-up; "going" is (no approval needed here).
    curious.rsvp(&e, "interested").unwrap();
    no_leak(
        "an interested reader",
        &curious.get(&format!("/events/{e}")).unwrap(),
    );
    guest.rsvp(&e, "going").unwrap();
    let v = guest.event_get(&e).unwrap();
    assert_eq!(v["item"]["place"]["address"], ADDRESS);
    assert!(event_ics(&v)
        .unwrap()
        .contains("LOCATION:Kastanienallee 12\\, 10435 Berlin"));
    // Leaving takes it away again.
    guest.leave_event(&e).unwrap();
    no_leak(
        "after leaving",
        &guest.get(&format!("/events/{e}")).unwrap(),
    );

    // A new point gets a new offset.
    let mut moved = party("Courtyard party, now with music", json!({}));
    moved["place"]["lat_e6"] = json!(LAT + 5_000);
    host.item_write("event", moved, "public", &[], Some(&e))
        .unwrap();
    let again = area_of(&curious.event_get(&e).unwrap());
    assert_ne!(again, centre);
    assert!(metres(again, (LAT + 5_000, LON)) <= 501.0);

    // The digest must match the place the host sends (raw request with another address).
    let mut forged = party("Forged", json!({}));
    forged["place"] = json!({"visibility":"attendees","digest":"00"});
    fail(
        raw_public(
            &mut host,
            forged,
            json!({"address":ADDRESS,"lat_e6":LAT,"lon_e6":LON,"nonce":"0123456789abcdef0123"}),
        ),
        "invalid_hidden_place",
    );
    // Private events keep their place inside the ciphertext: the choice is for public ones.
    fail(
        host.item_write("event", party("Private", json!({})), "met", &[], None),
        "address_choice_public_only",
    );

    // Deleting the event deletes the stored place.
    host.delete_post(&e).unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM event_settings WHERE post_id='{e}'"
        )),
        0
    );
}

/// The raw create request (for checks the shared core refuses before sending).
fn raw_public(c: &mut Sdk, payload: Value, hidden: Value) -> anyhow::Result<Value> {
    let post = socialhub_client_core::uid();
    let header = json!({"v":1,"post_id":post,"author_id":c.account["id"],"parent_id":null,"root_id":post,"visibility":"public","epoch_id":null,"kind":"event","revision":0,"payload_digest":socialhub_client_core::digest(&payload)?,"key_digest":socialhub_client_core::digest(&Value::Null)?});
    let notice = json!({"v":1,"post_id":post,"author_id":c.account["id"],"parent_id":null,"root_id":post,"header_digest":socialhub_client_core::digest(&header)?,"purpose":"reply-notice"});
    let body = json!({"header":header,"signature":c.sign(&header,false)?,"notice_signature":c.sign(&notice,false)?,"payload":payload,"wrapped_key":null,"hidden_place":hidden});
    c.post_json("/posts", body)
}

fn form() -> Value {
    json!({"signup":{"approval":true,"questions":[
        {"id":"q1","text":"What will you bring?","required":true},
        {"id":"q2","text":"Anything we should know?","required":false}]}})
}

#[test]
fn sign_ups_need_approval_and_answers_are_sealed_to_the_host() {
    let s = system();
    let mut host = s.user("host", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    let e = create(&mut host, party("Supper club", form()), "public");

    // Required questions: refused by the core before sending, and by the server.
    fail(bob.event_signup(&e, &json!({})), "answers_required");
    fail(
        bob.event_signup(&e, &json!({"q1":"   "})),
        "answers_required",
    );
    fail(bob.rsvp(&e, "going"), "answers_required");
    fail(
        bob.event_signup(&e, &json!({"q1":"Bread","q9":"?"})),
        "invalid_answers",
    );

    // Signing up with answers: pending until the host decides; no address yet.
    let r = bob
        .event_signup(&e, &json!({"q1":"Sourdough bread","q2":"I'm vegetarian"}))
        .unwrap();
    assert_eq!(r["mine"], "going");
    assert_eq!(r["approval"], "pending");
    assert_eq!(r["going"], 0);
    let v = bob.event_get(&e).unwrap();
    assert_eq!(v["rsvp"]["approval"], "pending");
    assert_eq!(
        v["rsvp"]["pending"], 0,
        "only the host sees the pending count"
    );
    assert_eq!(v["signup_policy"]["approval"], true);
    no_leak(
        "a pending sign-up",
        &bob.get(&format!("/events/{e}")).unwrap(),
    );
    assert_eq!(host.event_get(&e).unwrap()["rsvp"]["pending"], 1);
    assert_eq!(host.item_notices().unwrap()[0]["kind"], "signup");

    // The server holds ciphertext only.
    let stored = s.json(&format!(
        "SELECT answers::jsonb FROM event_rsvps WHERE post_id='{e}'"
    ));
    assert!(stored["envelope"].is_object() && stored["packet"].is_object());
    assert!(!stored.to_string().contains("Sourdough"));
    assert!(!stored.to_string().contains("vegetarian"));

    // Only the host opens them.
    let list = host.attendees(&e).unwrap();
    let b = list
        .as_array()
        .unwrap()
        .iter()
        .find(|a| a["username"] == "bob")
        .unwrap();
    assert_eq!(b["approval"], "pending");
    assert_eq!(b["answers"]["q1"], "Sourdough bread");
    assert_eq!(b["answers"]["q2"], "I'm vegetarian");
    fail(bob.attendees(&e), "403: host_only");
    fail(
        bob.decide_signup(&e, &id(&carol.account), "accepted"),
        "403: host_only",
    );

    // Accepted: bob counts as going, sees the address and gets a notice.
    host.decide_signup(&e, &id(&bob.account), "accepted")
        .unwrap();
    let v = bob.event_get(&e).unwrap();
    assert_eq!(v["rsvp"]["approval"], "accepted");
    assert_eq!(v["rsvp"]["going"], 1);
    assert_eq!(v["item"]["place"]["address"], ADDRESS);
    assert_eq!(bob.item_notices().unwrap()[0]["kind"], "accepted");

    // Declined: carol is not going, can't sign up again, also not by leaving first.
    carol.event_signup(&e, &json!({"q1":"Wine"})).unwrap();
    host.decide_signup(&e, &id(&carol.account), "declined")
        .unwrap();
    let v = carol.event_get(&e).unwrap();
    assert_eq!(v["rsvp"]["mine"], "not_going");
    assert_eq!(v["rsvp"]["approval"], "declined");
    assert_eq!(carol.item_notices().unwrap()[0]["kind"], "declined");
    fail(
        carol.event_signup(&e, &json!({"q1":"Wine"})),
        "403: signup_declined",
    );
    carol.leave_event(&e).unwrap();
    fail(
        carol.event_signup(&e, &json!({"q1":"Wine"})),
        "403: signup_declined",
    );
    // Her answers went with the decline-and-leave.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM event_rsvps WHERE post_id='{e}' AND answers IS NOT NULL"
        )),
        1
    );

    // Retention: 30 days after the end, maintenance deletes the answers.
    let expire = s.json(&format!(
        "SELECT to_json(answers_expire_at - i.ends_at) FROM event_rsvps r JOIN event_index i USING(post_id) WHERE r.post_id='{e}' AND answers IS NOT NULL"
    ));
    assert!(expire.as_str().unwrap().starts_with("30 days"), "{expire}");
    s.sql(&format!(
        "UPDATE event_rsvps SET answers_expire_at=now()-interval '1 minute' WHERE post_id='{e}'"
    ));
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM event_rsvps WHERE post_id='{e}' AND answers IS NOT NULL"
        )),
        0
    );
    let after = host.attendees(&e).unwrap();
    let b = after
        .as_array()
        .unwrap()
        .iter()
        .find(|a| a["username"] == "bob")
        .unwrap();
    assert!(b["answers"].is_null());

    // Deleting the event deletes everything about the sign-ups.
    let e2 = create(&mut host, party("Second supper", form()), "public");
    bob.event_signup(&e2, &json!({"q1":"Soup"})).unwrap();
    host.delete_post(&e2).unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM event_rsvps WHERE post_id='{e2}'"
        )),
        0
    );
}

#[test]
fn private_events_declare_their_sign_up_policy_and_seal_answers_too() {
    let s = system();
    let mut host = s.user("host", true);
    let mut bob = s.user("bob", true);
    connect(&mut host, &mut bob);
    let mut item = party("Garden dinner", form());
    item["place"]["visibility"] = json!("everyone");
    let e = create(&mut host, item, "met");
    // The server knows the policy, not the questions.
    let row = s.json(&format!(
        "SELECT row_to_json(x) FROM event_settings x WHERE post_id='{e}'"
    ));
    assert_eq!(row["approval"], true);
    assert_eq!(row["answers_required"], true);
    assert!(row["place"].is_null());
    let stored = s.json(&format!("SELECT payload::jsonb FROM posts WHERE id='{e}'"));
    assert!(!stored.to_string().contains("What will you bring"));

    fail(bob.rsvp(&e, "going"), "answers_required");
    let r = bob.event_signup(&e, &json!({"q1":"Salad"})).unwrap();
    assert_eq!(r["approval"], "pending");
    // The device set the answers' expiry (30 days after the end it can read).
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM event_rsvps WHERE post_id='{e}' AND answers_expire_at > now() + interval '30 days'"
        )),
        1
    );
    let list = host.attendees(&e).unwrap();
    assert_eq!(list[0]["answers"]["q1"], "Salad");
    host.decide_signup(&e, &id(&bob.account), "accepted")
        .unwrap();
    assert_eq!(bob.event_get(&e).unwrap()["rsvp"]["going"], 1);
}

/// One account per violation, so strikes from one check never pause the next.
#[test]
fn jev_checks_events_and_projects_on_creation_and_every_title_or_description_edit() {
    let s = system();
    let mut bob = s.user("bob", true);

    // Creation: an address only attendees will see is checked too (the mock flags threats).
    let mut alice = s.user("alice", true);
    let mut threat = party("Quiet evening", json!({}));
    threat["place"]["address"] = json!("I know where you live, Berlin");
    let r = alice
        .item_write("event", threat, "public", &[], None)
        .unwrap();
    assert_eq!(r["status"], "blocked", "{r}");
    assert_eq!(s.count("SELECT count(*) FROM event_settings"), 0);

    // A sign-up question is checked like the description.
    let mut erin = s.user("erin", true);
    let r = erin
        .item_write(
            "event",
            party(
                "Book club",
                json!({"signup":{"questions":[{"id":"q1","text":"I know where you live","required":false}]}}),
            ),
            "public",
            &[],
            None,
        )
        .unwrap();
    assert_eq!(r["status"], "blocked", "{r}");

    // Event edits: a new title or description is checked again before others see it.
    let mut carol = s.user("carol", true);
    let e = create(&mut carol, party("Board games", json!({})), "public");
    bob.rsvp(&e, "going").unwrap();
    let r = carol
        .item_write(
            "event",
            party("I know where you live", json!({})),
            "public",
            &[],
            Some(&e),
        )
        .unwrap();
    assert_eq!(r["status"], "blocked");
    let v = bob.event_get(&e).unwrap();
    assert_eq!(v["item"]["title"], "Board games");
    // The restored revision keeps its place and circle.
    assert_eq!(v["item"]["place"]["address"], ADDRESS);
    thaw(&s, &mut carol);
    let r = carol
        .item_write(
            "event",
            party("Board games", json!({"text":"Shut up, idiot."})),
            "public",
            &[],
            Some(&e),
        )
        .unwrap();
    assert_eq!(r["status"], "held");
    fail(bob.event_get(&e), "404");

    // Projects: the same on creation and on title and description edits.
    let mut dave = s.user("dave", true);
    let r = dave
        .item_write(
            "project",
            json!({"title":"Repair café","text":"Fix things together."}),
            "public",
            &[],
            None,
        )
        .unwrap();
    assert_eq!(r["status"], "published");
    let p = id(&r);
    let r = dave
        .item_write(
            "project",
            json!({"title":"I know where you live","text":"Fix things together."}),
            "public",
            &[],
            Some(&p),
        )
        .unwrap();
    assert_eq!(r["status"], "blocked");
    assert_eq!(bob.item_get(&p).unwrap()["item"]["title"], "Repair café");
    thaw(&s, &mut dave);
    let r = dave
        .item_write(
            "project",
            json!({"title":"Repair café","text":"Shut up, idiot."}),
            "public",
            &[],
            Some(&p),
        )
        .unwrap();
    assert_eq!(r["status"], "held");
    fail(bob.item_get(&p), "404");
}

#[test]
fn card_image_uses_public_area_and_requires_a_published_event() {
    let s = system();
    let mut host = s.user("map_host", true);
    let event = create(
        &mut host,
        party("Private address image", json!({})),
        "public",
    );
    // Make the redacted area land on a known tile far from the exact venue, and simulate a
    // stale index. The endpoint must consult the area fields even when the index disagrees.
    s.sql(&format!(
        "UPDATE event_settings SET area_lat_e6=0,area_lon_e6=0 WHERE post_id='{event}';
         UPDATE event_index SET lat_e6={LAT},lon_e6={LON} WHERE post_id='{event}';
         INSERT INTO catalog_map_images (tile_key,png) VALUES ((12::bigint << 32) | (2048 << 16) | 2048, '\\x010203')"
    ));
    s.runtime.block_on(async {
        let client = reqwest::Client::new();
        let url = format!("{}/public/map-images/event/{event}", s.base);
        let response = client.get(&url).send().await.unwrap();
        assert_eq!(response.status(), 200);
        assert_eq!(response.headers()["content-type"], "image/png");
        assert_eq!(response.headers()["cache-control"], "no-store");
        assert_eq!(&response.bytes().await.unwrap()[..], &[1, 2, 3]);
    });
    s.sql(&format!("DELETE FROM posts WHERE id='{event}'"));
    s.runtime.block_on(async {
        let response = reqwest::get(format!("{}/public/map-images/event/{event}", s.base))
            .await
            .unwrap();
        assert_eq!(response.status(), 404);
    });
}

/// Events are free for every account: a free account answers a free host's form (the host is
/// no connection, so the answers are sealed to the identity the event carries; `/people/{id}`
/// is only for paid accounts). Only the host opens them.
#[test]
fn free_accounts_sign_up_with_answers_to_a_stranger_s_event() {
    let s = system();
    let mut host = s.user("freehost", false);
    let mut bob = s.user("freebob", false);
    let e = create(&mut host, party("Courtyard party", form()), "public");
    bob.event_get(&e).unwrap();
    let r = bob.event_signup(&e, &json!({"q1":"Lemonade"})).unwrap();
    assert_eq!(r["mine"], "going");
    assert_eq!(r["approval"], "pending");
    let list = host.attendees(&e).unwrap();
    assert_eq!(list[0]["answers"]["q1"], "Lemonade", "{list}");
}
