//! Projects at a space (privacy-architecture.md PA-34; moves to privacy_dump_d.rs with stage d).
//! A met project linked to a space is visible on the space page of a met person (from the project
//! the device opened) and of nobody else, and the server data holds no link between the project
//! (or its author) and the space. Public projects are listed for the space, without a session.
mod common;
use common::*;
use serde_json::{json, Value};

fn system() -> System {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    s.seed_space();
    s
}

fn project(title: &str) -> Value {
    json!({"title":title,"text":"A fun team project at @Test Hall",
        "space":{"id":SPACE,"name":"Test Hall"},
        "mentions":[{"kind":"space","id":SPACE,"name":"Test Hall","area":"Berlin"}]})
}

/// What the space page shows for `space` on this device: the public list plus the projects the
/// device already opened whose body links them here (Apple `ProjectsAtSpace.list`, web
/// `projectsAtSpace`).
fn space_page(c: &mut Sdk, author: &str, space: &str) -> Vec<String> {
    let mut titles = vec![];
    let public = c.public_projects_at_space(space).unwrap();
    let mut known = c.projects_feed().unwrap();
    // A person's profile tab gives the same projects (the device may hold them from there too).
    let tab = c.author_items(author, "project").unwrap();
    known
        .as_array_mut()
        .unwrap()
        .extend(tab.as_array().unwrap().iter().cloned());
    for v in public
        .as_array()
        .unwrap()
        .iter()
        .chain(known.as_array().unwrap())
    {
        let title = v["item"]["title"].as_str().unwrap_or_default().to_owned();
        if v["body_access"] == "available"
            && v["item"]["space"]["id"] == space
            && !titles.contains(&title)
        {
            titles.push(title);
        }
    }
    titles.sort();
    titles
}

/// Every row of every table in this test's schema except the public space catalogue itself,
/// per table.
fn server_data(s: &System) -> std::collections::BTreeMap<String, String> {
    let tables = s.json(
        "SELECT coalesce(json_agg(table_name),'[]'::json) FROM information_schema.tables
         WHERE table_schema=current_schema() AND table_type='BASE TABLE'",
    );
    let mut out = std::collections::BTreeMap::new();
    for table in tables.as_array().unwrap() {
        let table = table.as_str().unwrap();
        if table.starts_with("space") {
            continue;
        }
        let rows = s.json(&format!(
            "SELECT coalesce(json_agg(t)::json,'[]'::json) FROM \"{table}\" t"
        ));
        out.insert(table.to_owned(), rows.to_string());
    }
    out
}

/// The tables where `needle` appears more often than in `baseline` (taken before the project).
fn grew(
    baseline: &std::collections::BTreeMap<String, String>,
    now: &std::collections::BTreeMap<String, String>,
    needle: &str,
) -> Vec<String> {
    now.iter()
        .filter(|(table, rows)| {
            rows.matches(needle).count()
                > baseline
                    .get(*table)
                    .map_or(0, |b| b.matches(needle).count())
        })
        .map(|(table, _)| table.clone())
        .collect()
}

#[test]
fn no_private_project_space() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut stranger = s.user("stranger", true);
    connect(&mut alice, &mut bob);
    let alice_id = id(&alice.account);
    let mut guest = s.client();
    let lookup = |c: &mut Sdk| c.query("/public/projects", "space", SPACE).unwrap();
    let before = lookup(&mut guest);
    let baseline = server_data(&s);
    assert_eq!(before, json!({"posts": []}));

    let r = alice
        .item_write(
            "project",
            project("Remote controlled ball pit"),
            "met",
            &[],
            None,
        )
        .unwrap();
    let met = id(&r);

    // A met person sees it on the space page; a stranger sees nothing, not even a hint.
    assert_eq!(
        space_page(&mut bob, &alice_id, SPACE),
        vec!["Remote controlled ball pit"]
    );
    assert!(space_page(&mut stranger, &alice_id, SPACE).is_empty());
    assert_eq!(stranger.public_projects_at_space(SPACE).unwrap(), json!([]));
    assert_eq!(bob.public_projects_at_space(SPACE).unwrap(), json!([]));
    // The public lookup answers exactly the same as before the met project existed.
    assert_eq!(lookup(&mut guest), before);
    assert_eq!(lookup(&mut stranger), before);

    // The server data: no space id, space name or title next to the project or its author.
    let data = server_data(&s);
    for needle in [SPACE, "Test Hall", "Remote controlled ball pit"] {
        let tables = grew(&baseline, &data, needle);
        assert!(
            tables.is_empty(),
            "{needle} appears on the server in {tables:?}"
        );
    }
    assert!(
        data.values().any(|rows| rows.contains(&met)),
        "the sealed project itself is stored"
    );

    // A public project at the same space is listed for everyone, signed in or not.
    let public = id(&alice
        .item_write(
            "project",
            project("Open soldering table"),
            "public",
            &[],
            None,
        )
        .unwrap());
    assert_eq!(
        space_page(&mut stranger, &alice_id, SPACE),
        vec!["Open soldering table"]
    );
    assert_eq!(
        space_page(&mut bob, &alice_id, SPACE),
        vec!["Open soldering table", "Remote controlled ball pit"]
    );
    let listed = guest.public_projects_at_space(SPACE).unwrap();
    assert_eq!(listed.as_array().unwrap().len(), 1);
    assert_eq!(listed[0]["item"]["space"]["id"], SPACE);

    // Editing the met project to another place: the old link is gone from what bob opens too.
    let mut moved = project("Remote controlled ball pit");
    moved.as_object_mut().unwrap().remove("space");
    moved["mentions"] = json!([]);
    moved["location"] = json!("Garage behind the bakery");
    alice
        .item_write("project", moved, "met", &[], Some(&met))
        .unwrap();
    assert_eq!(
        space_page(&mut bob, &alice_id, SPACE),
        vec!["Open soldering table"]
    );

    // A project's audience can't change by an edit: a public project's readable space link is
    // never left behind under a sealed version. Deleting it removes the readable payload.
    assert!(alice
        .item_write(
            "project",
            project("Open soldering table"),
            "met",
            &[],
            Some(&public)
        )
        .is_err());
    alice.delete_post(&public).unwrap();
    assert_eq!(lookup(&mut guest), before);
    let data = server_data(&s);
    for needle in [SPACE, "Open soldering table"] {
        let tables = grew(&baseline, &data, needle);
        assert!(
            tables.is_empty(),
            "{needle} stays on the server in {tables:?}"
        );
    }

    // A space that is hidden lists nothing.
    alice
        .item_write(
            "project",
            project("Open soldering table"),
            "public",
            &[],
            None,
        )
        .unwrap();
    assert_eq!(
        guest
            .public_projects_at_space(SPACE)
            .unwrap()
            .as_array()
            .unwrap()
            .len(),
        1
    );
    s.sql(&format!(
        "UPDATE spaces SET hidden_at=now() WHERE id='{SPACE}'"
    ));
    assert_eq!(guest.public_projects_at_space(SPACE).unwrap(), json!([]));
}

#[test]
fn a_public_project_space_must_be_well_formed() {
    let s = system();
    let mut alice = s.user("alice", true);
    for bad in [
        json!({"title":"A","text":"","space":{"id":SPACE,"owner":"me"}}),
        json!({"title":"A","text":"","mentions":[{"kind":"person","id":"p1","name":"Noa"}]}),
    ] {
        assert!(alice
            .item_write("project", bad, "public", &[], None)
            .is_err());
    }
}

fn at(days: i64, hour: u32) -> String {
    let d = chrono::Utc::now().date_naive() + chrono::Duration::days(days);
    format!("{}T{hour:02}:00:00+01:00", d.format("%Y-%m-%d"))
}

fn event(title: &str) -> Value {
    json!({"title":title,"text":"Build things together.","starts_at":at(4,10),"ends_at":at(5,18),"timezone":"Europe/Berlin",
        "place":{"address":"Tempelhofer Feld, Berlin","space_id":SPACE,"lat_e6":52_473_000,"lon_e6":13_401_000}})
}

fn at_event(title: &str, event: &str, name: Option<&str>) -> Value {
    let mut link = json!({"id":event});
    if let Some(name) = name {
        link["name"] = json!(name);
    }
    json!({"title":title,"text":"Made at the hackathon.","event":link})
}

/// The event page's Projects section on this device (Apple `ProjectsAt.list(.event…)`, web
/// `projectsAt("event", …)`).
fn event_page(c: &mut Sdk, event: &str) -> Vec<String> {
    let mut titles = vec![];
    let public = c.public_projects_at("event", event).unwrap();
    let known = c.projects_feed().unwrap();
    for v in public
        .as_array()
        .unwrap()
        .iter()
        .chain(known.as_array().unwrap())
    {
        let title = v["item"]["title"].as_str().unwrap_or_default().to_owned();
        if v["body_access"] == "available"
            && v["item"]["event"]["id"] == event
            && !titles.contains(&title)
        {
            titles.push(title);
        }
    }
    titles.sort();
    titles
}

#[test]
fn no_private_project_event() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    let mut stranger = s.user("stranger", true);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    let bob_id = id(&bob.account);
    let hackathon = id(&alice
        .item_write("event", event("Winter hackathon"), "public", &[], None)
        .unwrap());
    // A private event only bob is invited to.
    let jam = id(&alice
        .item_write(
            "event",
            event("Secret jam"),
            "invited",
            std::slice::from_ref(&bob_id),
            None,
        )
        .unwrap());

    let mut guest = s.client();
    let lookup = |c: &mut Sdk, event: &str| c.query("/public/projects", "event", event).unwrap();
    let before = lookup(&mut guest, &hackathon);
    assert_eq!(before, json!({"posts": []}));
    let baseline = server_data(&s);

    // A met project made at the public hackathon: on the event page of met people only.
    alice
        .item_write(
            "project",
            at_event(
                "Remote controlled ball pit",
                &hackathon,
                Some("Winter hackathon"),
            ),
            "met",
            &[],
            None,
        )
        .unwrap();
    assert_eq!(
        event_page(&mut bob, &hackathon),
        vec!["Remote controlled ball pit"]
    );
    assert!(event_page(&mut stranger, &hackathon).is_empty());
    assert_eq!(lookup(&mut guest, &hackathon), before);
    assert_eq!(lookup(&mut stranger, &hackathon), before);

    // A met project at the private jam: carol can open the project but not the event, so she
    // gets neither its name nor anything for its id.
    alice
        .item_write(
            "project",
            at_event("Quiet synth", &jam, None),
            "met",
            &[],
            None,
        )
        .unwrap();
    let carols = carol.projects_feed().unwrap();
    let quiet = carols
        .as_array()
        .unwrap()
        .iter()
        .find(|v| v["item"]["title"] == "Quiet synth")
        .unwrap()
        .clone();
    assert!(quiet["item"]["event"].get("name").is_none());
    assert!(!quiet.to_string().contains("Secret jam"));
    assert!(
        carol.item_get(&jam).is_err(),
        "carol can't open the private event"
    );
    assert_eq!(event_page(&mut bob, &jam), vec!["Quiet synth"]);
    // A public project can't point at a private event.
    assert!(alice
        .item_write(
            "project",
            at_event("Loud synth", &jam, None),
            "public",
            &[],
            None
        )
        .is_err());

    // The server data: no link between the non-public projects and the events.
    let data = server_data(&s);
    for needle in [
        hackathon.as_str(),
        jam.as_str(),
        "Winter hackathon",
        "Secret jam",
        "Remote controlled ball pit",
        "Quiet synth",
    ] {
        let tables = grew(&baseline, &data, needle);
        assert!(
            tables.is_empty(),
            "{needle} appears on the server in {tables:?}"
        );
    }

    // A public project at the hackathon is listed for everyone, also after the event ended.
    alice
        .item_write(
            "project",
            at_event("Open soldering table", &hackathon, Some("Winter hackathon")),
            "public",
            &[],
            None,
        )
        .unwrap();
    eprintln!("DEBUG lookup {}", lookup(&mut guest, &hackathon));
    eprintln!("DEBUG event {}", alice.item_get(&hackathon).map(|v| v.to_string()).unwrap_or_default().chars().take(600).collect::<String>());
    eprintln!("DEBUG mine {}", alice.projects_feed().map(|v| v.to_string()).unwrap_or_default().chars().take(1500).collect::<String>());
    assert_eq!(
        event_page(&mut stranger, &hackathon),
        vec!["Open soldering table"]
    );
    assert_eq!(
        event_page(&mut bob, &hackathon),
        vec!["Open soldering table", "Remote controlled ball pit"]
    );
    s.sql(&format!(
        "UPDATE event_index SET starts_at=now()-interval '3 days', ends_at=now()-interval '2 days' WHERE post_id='{hackathon}'"
    ));
    assert_eq!(
        guest
            .public_projects_at("event", &hackathon)
            .unwrap()
            .as_array()
            .unwrap()
            .len(),
        1
    );
}
