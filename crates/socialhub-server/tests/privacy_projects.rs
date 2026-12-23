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
    let known = c.author_items(author, "project").unwrap();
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

/// Every row of every table in this test's schema except the public space catalogue itself.
fn server_data(s: &System) -> String {
    let tables = s.json(
        "SELECT coalesce(json_agg(table_name),'[]'::json) FROM information_schema.tables
         WHERE table_schema=current_schema() AND table_type='BASE TABLE'",
    );
    let mut out = String::new();
    for table in tables.as_array().unwrap() {
        let table = table.as_str().unwrap();
        if table.starts_with("space") {
            continue;
        }
        let rows = s.json(&format!(
            "SELECT coalesce(json_agg(t)::json,'[]'::json) FROM \"{table}\" t"
        ));
        out.push_str(table);
        out.push_str(&rows.to_string());
    }
    out
}

#[test]
fn no_private_project_space() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut stranger = s.user("stranger", true);
    connect(&mut alice, &mut bob);
    let alice_id = id(&alice.account);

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

    // The server data: no space id, space name or title next to the project or its author.
    let data = server_data(&s);
    assert!(
        !data.contains(SPACE),
        "a non-public project is linked to its space on the server"
    );
    assert!(!data.contains("Test Hall"));
    assert!(!data.contains("Remote controlled ball pit"));
    assert!(data.contains(&met), "the sealed project itself is stored");

    // A public project at the same space is listed for everyone, signed in or not.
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
        space_page(&mut stranger, &alice_id, SPACE),
        vec!["Open soldering table"]
    );
    assert_eq!(
        space_page(&mut bob, &alice_id, SPACE),
        vec!["Open soldering table", "Remote controlled ball pit"]
    );
    let mut guest = s.client();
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

    // A space that is hidden lists nothing.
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
