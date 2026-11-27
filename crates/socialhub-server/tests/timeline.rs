//! Core timeline, likes, spaces and relationship calls against the real server: paged feed
//! with locations, rotation after a removed connection, like visibility, spaces.
mod common;
use common::*;
use serde_json::json;
use socialhub_client_core::timeline;

#[test]
fn paged_feed_with_locations_likes_and_rotation() {
    let s = System::new();
    let mut viewer = s.user("viewer", true);
    let mut author = s.user("author", true);
    let mut outsider = s.user("outsider", true);
    connect(&mut author, &mut viewer);
    let berlin = timeline::location("city", "Berlin", 52_520_000, 13_405_000).unwrap();
    // Public posts may carry a validated location; private ones encrypt it with the text.
    let public = author
        .post_with_location("open workshop", "public", None, Some(berlin.clone()))
        .unwrap();
    for i in 0..5 {
        author
            .post_with_location(&format!("met post {i}"), "met", None, Some(berlin.clone()))
            .unwrap();
    }
    fail(
        author.post_payload(
            json!({"text":"x","location":{"precision":"street","label":"x","lat_e6":0,"lon_e6":0}}),
            "public",
            None,
        ),
        "invalid_public_body",
    );
    // Pages of 2 walk the whole feed without gaps or repeats.
    let (mut cursor, mut seen) = (None, vec![]);
    loop {
        let page = viewer.feed_page(cursor, 2).unwrap();
        for p in page["posts"].as_array().unwrap() {
            assert_eq!(p["body_access"], "available");
            assert_eq!(p["location"]["label"], "Berlin");
            seen.push(p["text"].as_str().unwrap().to_string());
        }
        cursor = page["next_cursor"].as_i64();
        if cursor.is_none() {
            break;
        }
    }
    assert_eq!(seen.len(), 6);
    assert_eq!(seen[0], "met post 4");
    // Rotation: ending another connection rotates the key; the viewer still reads new posts.
    connect(&mut author, &mut outsider);
    author.disconnect(&id(&outsider.account)).unwrap();
    author.post("after rotation", "met", None).unwrap();
    let page = viewer.feed_page(None, 1).unwrap();
    assert_eq!(page["posts"][0]["text"], "after rotation");
    assert_eq!(page["posts"][0]["body_access"], "available");
    // Likes: readers only. The outsider (no longer connected) learns nothing about private posts.
    let private_id = viewer.feed_page(None, 1).unwrap()["posts"][0]["id"]
        .as_str()
        .unwrap()
        .to_string();
    let public_id = id(&public);
    viewer.like(&private_id, true).unwrap();
    viewer.like(&public_id, true).unwrap();
    outsider.like(&public_id, true).unwrap();
    fail(outsider.like(&private_id, true), "404");
    let likes = viewer.likes(&[&private_id, &public_id]).unwrap();
    assert_eq!(likes[&private_id]["count"], 1);
    assert_eq!(likes[&private_id]["liked"], true);
    assert_eq!(likes[&public_id]["count"], 2);
    let theirs = outsider.likes(&[&private_id, &public_id]).unwrap();
    assert!(theirs.get(&private_id).is_none(), "private post hidden");
    assert_eq!(theirs[&public_id]["liked"], true);
    viewer.like(&public_id, false).unwrap();
    assert_eq!(viewer.likes(&[&public_id]).unwrap()[&public_id]["count"], 1);
}

#[test]
fn spaces_are_listed_saved_and_validated() {
    let s = System::new();
    let mut owner = s.user("owner", true);
    let mut visitor = s.user("visitor", false);
    let id = owner
        .create_space(
            "xHain Hack & Makespace",
            json!({"category":"Makerspace","city":"Berlin","hours":"Tue–Sun 14:00–22:00","lat_e6":52_512_600,"lon_e6":13_420_800}),
        )
        .unwrap();
    fail(visitor.create_space("Unpaid", json!({})), "403");
    fail(
        owner.create_space("Bad", json!({"lat_e6":91_000_000,"lon_e6":0})),
        "invalid_request",
    );
    visitor.save_space(&id, true).unwrap();
    let list = visitor.spaces(Some("berlin")).unwrap();
    assert_eq!(list[0]["title"], "xHain Hack & Makespace");
    assert_eq!(list[0]["saved"], true);
    assert_eq!(list[0]["saves"], 1);
    assert!((list[0]["latitude"].as_f64().unwrap() - 52.5126).abs() < 1e-9);
    assert_eq!(owner.spaces(Some("Leipzig")).unwrap(), json!([]));
    visitor.save_space(&id, false).unwrap();
    assert_eq!(visitor.spaces(None).unwrap()[0]["saved"], false);
}

#[test]
fn close_friend_changes_rotate_and_connections_list_in_one_query() {
    let s = System::new();
    let mut a = s.user("alpha", true);
    let mut b = s.user("bravo", true);
    let mut c = s.user("charlie", true);
    connect(&mut a, &mut b);
    connect(&mut a, &mut c);
    a.set_close(&id(&b.account), true, false).unwrap();
    a.post("close only", "close", None).unwrap();
    assert_eq!(
        b.feed_page(None, 10).unwrap()["posts"][0]["text"],
        "close only"
    );
    assert!(c.feed_page(None, 10).unwrap()["posts"]
        .as_array()
        .unwrap()
        .iter()
        .all(|p| p["text"] != "close only"));
    // The close-friends list is the author's encrypted record; the server rows carry no flag.
    let list = a.get("/connections").unwrap();
    assert!(list["connections"]
        .as_array()
        .unwrap()
        .iter()
        .all(|x| x.get("close").is_none()));
    assert_eq!(
        a.close_friends().unwrap().into_iter().collect::<Vec<_>>(),
        vec![id(&b.account)]
    );
    // Back to "met": a fresh close epoch excludes bravo from future close posts.
    a.set_close(&id(&b.account), false, false).unwrap();
    a.post("close again", "close", None).unwrap();
    assert!(b.feed_page(None, 10).unwrap()["posts"]
        .as_array()
        .unwrap()
        .iter()
        .all(|p| p["text"] != "close again"));
    let kinds = a.own_audience_kinds().unwrap();
    assert!(
        kinds.values().filter(|k| *k == "close").count() >= 2,
        "close key rotated"
    );
}

#[test]
fn connections_sync_incrementally_and_close_friends_change_in_one_batch() {
    let s = System::new();
    let mut a = s.user("owner", true);
    let mut peers: Vec<Sdk> = ["bravo", "charlie", "delta", "echo"]
        .iter()
        .map(|n| s.user(n, true))
        .collect();
    for p in peers.iter_mut() {
        connect(&mut a, p);
    }
    let ids: Vec<String> = peers.iter().map(|p| id(&p.account)).collect();
    assert_eq!(a.connections_synced().unwrap().len(), 4);
    let revision = a.state["connections"]["revision"].as_u64().unwrap();
    // Nothing changed: the delta is empty.
    let delta = a
        .query("/connections", "since", &revision.to_string())
        .unwrap();
    assert_eq!(delta["connections"].as_array().unwrap().len(), 0);
    assert_eq!(delta["active_count"], 4);

    // A close-friends post before anyone is a close friend.
    a.set_close(&ids[0], true, false).unwrap();
    a.post("early close post", "close", None).unwrap();
    let epochs_before = a
        .own_audience_kinds()
        .unwrap()
        .values()
        .filter(|k| *k == "close")
        .count();

    // Two promotions with history in one batch: both read the earlier close post at once.
    a.set_close_many(&[(ids[1].clone(), true, true), (ids[2].clone(), true, true)])
        .unwrap();
    for p in &mut peers[1..3] {
        let feed = p.feed_page(None, 10).unwrap();
        assert!(feed["posts"]
            .as_array()
            .unwrap()
            .iter()
            .any(|x| x["text"] == "early close post"));
    }
    let delta = a
        .query("/connections", "since", &revision.to_string())
        .unwrap();
    let changed: Vec<String> = delta["connections"]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| c["peer"]["id"].as_str().unwrap().to_owned())
        .collect();
    // Close-friend changes never touch the server's connection rows (it cannot see them).
    assert!(changed.is_empty(), "close friends are private: {changed:?}");
    assert!(!changed.contains(&ids[3]));

    // Demote two at once: one new close key for both, created before the next close post.
    a.set_close_many(&[
        (ids[1].clone(), false, false),
        (ids[2].clone(), false, false),
    ])
    .unwrap();
    a.post("after the demotion", "close", None).unwrap();
    let epochs_after = a
        .own_audience_kinds()
        .unwrap()
        .values()
        .filter(|k| *k == "close")
        .count();
    // One rotation for the promotion batch and one for the demotion batch.
    assert_eq!(epochs_after, epochs_before + 2, "one rotation per batch");
    for p in &mut peers[1..3] {
        let feed = p.feed_page(None, 10).unwrap();
        assert!(feed["posts"]
            .as_array()
            .unwrap()
            .iter()
            .all(|x| x["text"] != "after the demotion"));
    }
    let feed = peers[0].feed_page(None, 10).unwrap();
    assert!(feed["posts"]
        .as_array()
        .unwrap()
        .iter()
        .any(|x| x["text"] == "after the demotion"));

    // Ending a connection reaches the cache as an inactive row.
    delete(&mut a, &format!("/connections/{}", ids[3])).unwrap();
    let list = a.connections_synced().unwrap();
    assert_eq!(list.len(), 3);
    assert!(list.iter().all(|c| c["peer"]["id"] != ids[3].as_str()));

    // The server no longer accepts close-friend changes, and the core refuses strangers.
    fail(
        put(
            &mut a,
            "/connections/close",
            json!({"changes":[{"peer_id":ids[0],"close":true,"share_history":true}]}),
        ),
        "close_friends_are_private",
    );
    fail(
        a.set_close_many(&[(ids[3].clone(), true, true)]),
        "connection_unknown",
    );
}
