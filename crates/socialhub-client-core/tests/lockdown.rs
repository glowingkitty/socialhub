//! Lockdown mode in the client core (docs/specs/lockdown.md LD-4..LD-9, LD-12, LD-13).
use anyhow::Result;
use serde_json::{json, Value};
use socialhub_client_core::lockdown::{
    self, admin_member, app_lock_set, app_lock_verify, app_lock_wait, asks_where_met, blur_place,
    hidden_attendees, member_view, notification_text,
};
use socialhub_client_core::{crypto, Client, Request, Response, Transport};
use std::{cell::RefCell, collections::BTreeMap, rc::Rc};

/// A minimal server: owner records, discovery settings and an empty chat list. Every request
/// is logged as the server would see it.
#[derive(Default)]
struct Server {
    records: BTreeMap<String, Value>,
    discovery: Value,
    log: Vec<Request>,
}

#[derive(Clone, Default)]
struct Mock(Rc<RefCell<Server>>);

impl Transport for Mock {
    fn request(&mut self, request: Request) -> Result<Response> {
        let mut s = self.0.borrow_mut();
        s.log.push(request.clone());
        let body = request.json.clone().unwrap_or(Value::Null);
        let path = request.path.as_str();
        let ok = |v: Value| Ok(Response::json(200, v));
        match (request.method.as_str(), path) {
            ("GET", "/records") => {
                let purpose = request.query.get("purpose").cloned().unwrap_or_default();
                let list: Vec<Value> = s
                    .records
                    .iter()
                    .filter(|(_, r)| r["purpose"] == purpose.as_str())
                    .map(|(id, r)| {
                        json!({"id": id, "revision": r["revision"], "envelope": r["envelope"]})
                    })
                    .collect();
                ok(json!({ "records": list }))
            }
            ("PUT", p) if p.starts_with("/records/") => {
                let id = p.trim_start_matches("/records/").to_owned();
                let revision = body["expected_revision"].as_u64().unwrap_or(0) + 1;
                s.records.insert(
                    id.clone(),
                    json!({"purpose": body["purpose"], "revision": revision,
                        "envelope": body["envelope"]}),
                );
                ok(json!({"id": id, "revision": revision}))
            }
            ("GET", "/settings/discovery") => {
                let d = s.discovery.clone();
                ok(d)
            }
            ("PUT", "/settings/discovery") => {
                for (k, v) in body.as_object().into_iter().flatten() {
                    s.discovery[k] = v.clone();
                }
                let d = s.discovery.clone();
                ok(d)
            }
            ("GET", "/chats") => ok(json!({"chats": []})),
            ("GET", "/posts/open") => ok(
                json!({"id": "open", "root_id": "open", "body_access": "available", "header": {"visibility": "public"}}),
            ),
            ("GET", "/posts/sealed") => {
                ok(json!({"id": "sealed", "header": {"visibility": "private"}}))
            }
            ("POST" | "DELETE", p) if p.ends_with("/like") => ok(json!({"liked": true})),
            _ => Ok(Response::json(404, json!({"detail": "not_found"}))),
        }
    }
}

fn client() -> (Client<Mock>, Mock) {
    let mock = Mock::default();
    mock.0.borrow_mut().discovery = json!({"listed": true, "message_requests": true});
    let mut c = Client::new("http://localhost", mock.clone()).unwrap();
    c.account = json!({"id": "acct-1"});
    c.token = json!("token");
    c.master = crypto(json!({}), "random_key").unwrap()["key"].clone();
    c.wall_clock = || 1_766_000_000_000;
    (c, mock)
}

/// Everything the server received, as text.
fn seen_by_server(mock: &Mock) -> String {
    mock.0
        .borrow()
        .log
        .iter()
        .map(|r| format!("{} {} {:?} {:?}", r.method, r.path, r.query, r.json))
        .collect::<Vec<_>>()
        .join("\n")
}

fn last_record_put(mock: &Mock) -> Value {
    mock.0
        .borrow()
        .log
        .iter()
        .rev()
        .find(|r| r.method == "PUT" && r.path.starts_with("/records/"))
        .and_then(|r| r.json.clone())
        .expect("a record write")
}

#[test]
fn flag_is_only_in_the_encrypted_record() {
    let (mut c, mock) = client();
    // Any preferences write carries the flag (false when unset).
    c.set_preference("hide_ai_media", json!(true)).unwrap();
    let record = c.records("preferences").unwrap();
    assert_eq!(record[0]["data"]["settings"][lockdown::SETTING], false);
    let unset = last_record_put(&mock);

    c.set_lockdown(true, "keep").unwrap();
    assert_eq!(c.lockdown().unwrap(), json!({"on": true}));
    let on = last_record_put(&mock);
    c.set_lockdown(false, "keep").unwrap();
    assert_eq!(c.lockdown().unwrap(), json!({"on": false}));
    let off = last_record_put(&mock);

    // The body holds the purpose, the revision and ciphertext only.
    for body in [&unset, &on, &off] {
        let mut keys: Vec<&String> = body.as_object().unwrap().keys().collect();
        keys.sort();
        assert_eq!(keys, ["envelope", "expected_revision", "purpose"]);
        assert_eq!(body["purpose"], "preferences");
    }
    // Same size on and off (and as an account that never touched it).
    let size = |b: &Value| b["envelope"].to_string().len();
    assert_eq!(size(&on), size(&off));
    assert_eq!(size(&on), size(&unset));
    // No request, path, query or body names lockdown.
    let seen = seen_by_server(&mock);
    assert!(!seen.contains("lockdown"), "{seen}");
    // No lockdown endpoint: only records and discovery reads.
    for r in &mock.0.borrow().log {
        assert!(
            r.path.starts_with("/records") || r.path == "/settings/discovery",
            "{} {}",
            r.method,
            r.path
        );
        if r.path == "/settings/discovery" {
            assert_eq!(r.method, "GET");
        }
    }
}

#[test]
fn either_in_lockdown_asks_neither() {
    assert!(asks_where_met(true, Some(true)));
    assert!(asks_where_met(true, None), "older peer cards count as on");
    assert!(!asks_where_met(false, Some(true)));
    assert!(!asks_where_met(true, Some(false)));
    assert!(!asks_where_met(false, Some(false)));
    assert!(!asks_where_met(false, None));

    let (mut c, _) = client();
    assert_eq!(c.lockdown_where_met(Some(true)).unwrap()["ask"], true);
    assert_eq!(c.lockdown_where_met(Some(false)).unwrap()["ask"], false);
    c.set_lockdown(true, "keep").unwrap();
    assert!(c.lockdown_cached(), "contact sync skips automatic dates");
    assert_eq!(c.lockdown_where_met(Some(true)).unwrap()["ask"], false);
    assert_eq!(c.lockdown_where_met(None).unwrap()["ask"], false);
}

#[test]
fn blur_keeps_city_and_month() {
    let place = json!({"name": "Café Kotti", "address": "Adalbertstr. 96", "city": "Berlin",
        "country": "DE", "date": "2026-12-03", "lat_e6": 52_499_000, "lon_e6": 13_418_000,
        "source": "here", "space_id": "sp1", "event_id": "ev1"});
    let blurred = blur_place(&place);
    assert_eq!(
        blurred,
        json!({"name": "Berlin", "city": "Berlin", "country": "DE", "date": "2026-12"})
    );
    socialhub_client_core::contact_model::validate_field("met", &blurred).unwrap();
    assert_eq!(lockdown::apply_place_choice(&place, "delete"), Value::Null);
    assert_eq!(lockdown::apply_place_choice(&place, "keep"), place);
    // A year stays a year; no city or country leaves nothing coarse to keep.
    assert_eq!(
        blur_place(&json!({"name": "Park", "city": "Leipzig", "date": "2025"}))["date"],
        "2025"
    );
    assert_eq!(
        blur_place(&json!({"name": "Park", "date": "2025-01"})),
        Value::Null
    );

    // Applied to a saved contact.
    let (mut c, _) = client();
    let mut edit = socialhub_client_core::contact_model::Edit::default();
    edit.fields.insert("name".into(), json!("Ana"));
    edit.fields.insert("met".into(), place.clone());
    let id = c.contact_edit(None, edit, None, false).unwrap();
    let out = c.set_lockdown(true, "blur").unwrap();
    assert_eq!(out["places_changed"], 1);
    let shown = c.contacts_list().unwrap().to_string();
    assert!(
        shown.contains("2026-12") && !shown.contains("2026-12-03"),
        "{shown}"
    );
    assert!(
        !shown.contains("Adalbertstr") && !shown.contains("Kotti"),
        "{shown}"
    );
    let _ = id;
}

#[test]
fn switching_on_uses_ordinary_settings() {
    let (mut c, mock) = client();
    c.set_lockdown(true, "keep").unwrap();
    // Switching on wrote only the flag: no ordinary setting changed yet.
    let prefs = c.preferences().unwrap();
    assert!(prefs.get("last_seen").is_none());
    assert!(prefs.get("checkin_settings").is_none());
    assert!(prefs.get("event_audience").is_none());
    assert_eq!(mock.0.borrow().discovery["listed"], true);

    let plan = c.lockdown_plan(true).unwrap();
    let steps: Vec<(String, Value, String)> = plan
        .as_array()
        .unwrap()
        .iter()
        .map(|s| {
            (
                s["setting"].as_str().unwrap().to_owned(),
                s["value"].clone(),
                s["command"].as_str().unwrap().to_owned(),
            )
        })
        .collect();
    assert_eq!(
        steps,
        [
            ("last_seen".into(), json!(false), "last_seen_set".into()),
            (
                "checkins".into(),
                json!(false),
                "checkin_settings_set".into()
            ),
            (
                "directory".into(),
                json!(false),
                "discovery_settings_set".into()
            ),
            (
                "message_requests".into(),
                json!(false),
                "discovery_settings_set".into()
            ),
            (
                "event_audience".into(),
                json!("nobody"),
                "event_audience".into()
            ),
        ]
    );

    // The apps send each step through the usual call.
    c.set_last_seen(false).unwrap();
    c.set_checkin_settings(&json!({"enabled": false})).unwrap();
    c.set_discovery_settings(json!({"listed": false})).unwrap();
    c.set_discovery_settings(json!({"message_requests": false}))
        .unwrap();
    c.set_event_audience("nobody").unwrap();
    assert_eq!(c.lockdown_plan(true).unwrap(), json!([]));

    // Switching off changes nothing by itself; the restore plan brings back the earlier values.
    c.set_lockdown(false, "keep").unwrap();
    assert_eq!(c.preferences().unwrap()["last_seen"], false);
    assert_eq!(mock.0.borrow().discovery["listed"], false);
    assert_eq!(mock.0.borrow().discovery["message_requests"], false);
    let restore = c.lockdown_plan(false).unwrap();
    let values: BTreeMap<String, Value> = restore
        .as_array()
        .unwrap()
        .iter()
        .map(|s| {
            (
                s["setting"].as_str().unwrap().to_owned(),
                s["value"].clone(),
            )
        })
        .collect();
    assert_eq!(
        values,
        BTreeMap::from([
            ("checkins".into(), json!(true)),
            ("directory".into(), json!(true)),
            ("event_audience".into(), json!("met")),
            ("last_seen".into(), json!(true)),
            ("message_requests".into(), json!(true)),
        ])
    );
    // The earlier values are on this device, not in the synced record.
    assert!(c.state["lockdown_restore"].is_object());
    assert!(!seen_by_server(&mock).contains("restore"));
}

#[test]
fn hidden_attendee_is_counted_not_named() {
    let attendees = [
        json!({"id": "a", "username": "ana"}),
        json!({"id": "b", "username": "ben_private", "hidden": true}),
        json!({"id": "c", "username": "cem", "hidden": true}),
    ];
    let view = hidden_attendees(&attendees, |a| a["hidden"] == true);
    assert_eq!(view["shown"], json!([attendees[0]]));
    assert_eq!(view["someone"], 2);
    assert_eq!(view["label"], lockdown::SOMEONE);
    let text = view.to_string();
    assert!(!text.contains("ben_private") && !text.contains("cem"));
}

#[test]
fn member_view_shows_met_only() {
    let members = [
        json!({"id": "a", "username": "ana", "picture": "p-a"}),
        json!({"id": "b", "username": "ben", "picture": "p-b", "hidden": true}),
        json!({"id": "c", "username": "cem", "picture": "p-c", "hidden": true,
            "name": "Cem Private"}),
    ];
    let hides = |m: &Value| m["hidden"] == true;
    let view = member_view(&members, &["c".to_owned()], hides);
    let ids: Vec<&str> = view["shown"]
        .as_array()
        .unwrap()
        .iter()
        .map(|m| m["id"].as_str().unwrap())
        .collect();
    assert_eq!(ids, ["a", "c"]);
    assert_eq!(view["others"], 1);
    assert!(!view.to_string().contains("ben"));
    // A stranger sees a count for both hidden members.
    let stranger = member_view(&members, &[], hides);
    assert_eq!(stranger["shown"].as_array().unwrap().len(), 1);
    assert_eq!(stranger["others"], 2);
    // An admin sees the public username and picture only.
    assert_eq!(
        admin_member(&members[2]),
        json!({"id": "c", "username": "cem", "picture": "p-c"})
    );
    // Notifications say only "New message" in lockdown.
    assert_eq!(notification_text(true, "Ana: see you at 8"), "New message");
    assert_eq!(notification_text(false, "Ana: hi"), "Ana: hi");
}

#[test]
fn app_code_rate_limit() {
    assert!(app_lock_set("12").is_err());
    let mut state = app_lock_set("2468").unwrap();
    assert!(!state.to_string().contains("2468"));
    let mut now = 1_000_000u64;
    for _ in 0..4 {
        let r = app_lock_verify(&state, "0000", now).unwrap();
        assert_eq!(
            (r["ok"].clone(), r["wait_ms"].clone()),
            (json!(false), json!(0))
        );
        state = r["state"].clone();
    }
    // The fifth wrong code starts the first wait.
    let r = app_lock_verify(&state, "0000", now).unwrap();
    assert_eq!(r["wait_ms"], 30_000);
    state = r["state"].clone();
    // While waiting, even the right code is not checked.
    now += 10_000;
    let r = app_lock_verify(&state, "2468", now).unwrap();
    assert_eq!(
        (r["ok"].clone(), r["wait_ms"].clone()),
        (json!(false), json!(20_000))
    );
    // The next wrong code waits longer.
    now += 20_000;
    let r = app_lock_verify(&state, "0000", now).unwrap();
    assert_eq!(r["wait_ms"], 60_000);
    state = r["state"].clone();
    // The right code after the wait opens and resets the count.
    now += 60_000;
    let r = app_lock_verify(&state, "2468", now).unwrap();
    assert_eq!(r["ok"], true);
    assert_eq!(r["state"]["failures"], 0);
    // Growing waits, capped at one hour.
    let waits: Vec<u64> = (0..12).map(app_lock_wait).collect();
    assert_eq!(&waits[..5], [0, 0, 0, 0, 0]);
    assert_eq!(&waits[5..10], [30_000, 60_000, 300_000, 900_000, 3_600_000]);
    assert!(waits[10..].iter().all(|w| *w == 3_600_000));
    // A forgotten code: a new one after sign-in replaces the state; nothing else is touched.
    let fresh = app_lock_set("1357").unwrap();
    assert_eq!(app_lock_verify(&fresh, "1357", now).unwrap()["ok"], true);
}

#[test]
fn rules_unchanged() {
    // Lockdown plans only these ordinary privacy settings, never limits, bans, reports or
    // public posting.
    assert_eq!(
        lockdown::PLAN_SETTINGS,
        [
            "last_seen",
            "checkins",
            "directory",
            "message_requests",
            "event_audience"
        ]
    );
    let (mut c, mock) = client();
    c.set_preference("blocked_people", json!(["x1"])).unwrap();
    c.set_lockdown(true, "delete").unwrap();
    for step in c.lockdown_plan(true).unwrap().as_array().unwrap() {
        assert!(matches!(
            step["command"].as_str().unwrap(),
            "last_seen_set" | "checkin_settings_set" | "discovery_settings_set" | "event_audience"
        ));
        // One step changes one setting, never two at once.
        assert_eq!(step["args"].as_object().unwrap().len(), 1);
    }
    // Switching touched no other route and kept the other private settings.
    for r in &mock.0.borrow().log {
        assert!(
            r.path.starts_with("/records") || r.path == "/settings/discovery",
            "{}",
            r.path
        );
    }
    assert_eq!(c.preferences().unwrap()["blocked_people"], json!(["x1"]));
    assert_eq!(mock.0.borrow().discovery["message_requests"], true);
}

/// LD-19: likes count on encrypted posts only, and the preview for the author holds no name.
#[test]
fn likes_only_on_encrypted_posts_and_without_a_name() {
    let (mut c, mock) = client();
    c.like("open", true).unwrap();
    c.set_lockdown(true, "keep").unwrap();
    let sent = |mock: &Mock| {
        mock.0
            .borrow()
            .log
            .iter()
            .filter(|r| r.method == "POST" && r.path.ends_with("/like"))
            .map(|r| r.path.clone())
            .collect::<Vec<_>>()
    };
    assert_eq!(sent(&mock), ["/posts/open/like"]);
    let refused = |r: anyhow::Result<Value>| r.unwrap_err().to_string();
    assert_eq!(refused(c.like("open", true)), "lockdown_public_like");
    // A post that can't be read counts as public.
    assert_eq!(refused(c.like("gone", true)), "lockdown_public_like");
    assert_eq!(
        refused(c.like_profile_picture("pic", true)),
        "lockdown_picture_like"
    );
    c.like("sealed", true).unwrap();
    assert_eq!(sent(&mock), ["/posts/open/like", "/posts/sealed/like"]);
    // Taking an earlier like back always works.
    c.like("open", false).unwrap();
    c.like_profile_picture("pic", false).unwrap();
}

/// LD-19: the sealed size of a like never tells whether a name is inside.
#[test]
fn a_like_without_a_name_is_as_long_as_one_with_it() {
    for name in [
        "Mia",
        "Zoë Weiß",
        "Анна \"K\"",
        "李小龍",
        "Kim 🌱",
        &"Ö".repeat(64),
        &"x".repeat(90),
    ] {
        let named = socialhub_crypto::notify::preview(name, None, None, Some("Hi"));
        let blank = lockdown::without_name(&named).unwrap();
        assert_eq!(blank.len(), named.len(), "{name}");
        let fields: Value = serde_json::from_slice(&blank).unwrap();
        assert!(fields["from"].as_str().unwrap().trim().is_empty(), "{name}");
        assert_eq!(fields["post"], "Hi");
    }
}

/// LD-18: no public comments. The refusal happens here: nothing is posted.
#[test]
fn no_comment_on_a_public_post() {
    let (mut c, mock) = client();
    c.set_lockdown(true, "keep").unwrap();
    mock.0.borrow_mut().log.clear();
    let refused = c.post("Hello", "public", Some("open")).unwrap_err();
    assert_eq!(refused.to_string(), "lockdown_public_comment");
    assert!(mock.0.borrow().log.iter().all(|r| r.method != "POST"));
}

/// LD-21: no public post in lockdown, not even when another device switched it on.
#[test]
fn no_public_post() {
    let (mut c, mock) = client();
    c.set_lockdown(true, "keep").unwrap();
    // As on a device that hasn't read the encrypted settings since.
    c.state["lockdown_on"] = json!(false);
    mock.0.borrow_mut().log.clear();
    let refused = |r: anyhow::Result<Value>| r.unwrap_err().to_string();
    assert_eq!(
        refused(c.post("Hello", "public", None)),
        "lockdown_public_post"
    );
    assert_eq!(
        refused(c.change_post_audience("sealed", "public")),
        "lockdown_public_post"
    );
    assert!(mock.0.borrow().log.iter().all(|r| r.method == "GET"));
}

/// LD-24: no message request in lockdown, and nothing about it reaches the server.
#[test]
fn no_message_request() {
    let (mut c, mock) = client();
    c.set_lockdown(true, "keep").unwrap();
    // As on a device that hasn't read the encrypted settings since.
    c.state["lockdown_on"] = json!(false);
    mock.0.borrow_mut().log.clear();
    let refused = c.send_message_request("acct-2", "Hello").unwrap_err();
    assert_eq!(refused.to_string(), "lockdown_message_request");
    let mock = mock.0.borrow();
    assert!(mock.log.iter().all(|r| r.method == "GET"));
    assert!(!mock
        .log
        .iter()
        .any(|r| r.path.contains("people") || r.path.contains("message-requests")));
}
