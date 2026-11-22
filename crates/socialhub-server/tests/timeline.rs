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
    let list = a.get("/connections").unwrap();
    let close: Vec<_> = list["connections"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|x| x["close"] == true)
        .collect();
    assert_eq!(close.len(), 1);
    assert_eq!(close[0]["peer"]["username"], "bravo");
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
