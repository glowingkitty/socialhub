//! Stable short links (docs/specs/short-links.md) against the real server: readable slugs for
//! spaces and events, random codes for posts and profiles, idempotence, no enumeration hints
//! and untouched private-post share tokens.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::uid;

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn code(c: &mut Sdk, kind: &str, id: &str) -> String {
    c.post_json("/short-links", json!({"kind":kind,"id":id}))
        .unwrap()["code"]
        .as_str()
        .unwrap()
        .to_owned()
}

fn space(c: &mut Sdk, title: &str) -> String {
    let id = uid();
    c.post_json("/spaces", json!({"id":id,"title":title}))
        .unwrap();
    id
}

#[test]
fn spaces_get_readable_stable_codes_with_clash_suffixes_and_umlaut_fold() {
    let s = system();
    let mut alice = s.user("alice", true);
    let first = space(&mut alice, "Xhain");
    let second = space(&mut alice, "Xhain");
    let third = space(&mut alice, "Xhain");
    let kueche = space(&mut alice, "Küche Nord");

    assert_eq!(code(&mut alice, "space", &first), "xhain");
    assert_eq!(code(&mut alice, "space", &second), "xhain-2");
    assert_eq!(code(&mut alice, "space", &third), "xhain-3");
    assert_eq!(code(&mut alice, "space", &kueche), "kueche-nord");

    // Idempotent, also for another account, and stable when the title changes.
    assert_eq!(code(&mut alice, "space", &first), "xhain");
    let mut bob = s.user("bob", true);
    assert_eq!(code(&mut bob, "space", &second), "xhain-2");
    alice
        .call(
            "PATCH",
            &format!("/spaces/{first}"),
            Some(json!({"title":"Renamed place"})),
            Default::default(),
        )
        .ok();
    assert_eq!(code(&mut alice, "space", &first), "xhain");

    // Open without an account.
    let mut visitor = s.client();
    assert_eq!(
        visitor.get("/short-links/xhain-2").unwrap(),
        json!({"kind":"space","id":second})
    );
}

#[test]
fn long_titles_clip_to_fifteen_characters_and_reserved_words_fall_back_to_random() {
    let s = system();
    let mut alice = s.user("alice", true);
    let long = space(&mut alice, "Community Garden Collective");
    let c = code(&mut alice, "space", &long);
    assert_eq!(c, "community-garde");
    assert!(c.len() <= 15);
    let reserved = space(&mut alice, "api");
    let r = code(&mut alice, "space", &reserved);
    assert_ne!(r, "api");
    assert_eq!(r.len(), 10);
}

#[test]
fn posts_and_profiles_get_random_codes_and_private_posts_stay_on_share_tokens() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);

    let public_post = id(&alice.post("Open to everyone", "public", None).unwrap());
    let c = code(&mut alice, "post", &public_post);
    assert_eq!(c.len(), 10);
    assert!(c
        .bytes()
        .all(|b| b"abcdefghijkmnpqrstuvwxyz23456789".contains(&b)));
    assert_eq!(code(&mut bob, "post", &public_post), c);

    let alice_id = id(&alice.account);
    let profile = code(&mut alice, "profile", &alice_id);
    assert_eq!(profile.len(), 10);
    assert_eq!(code(&mut alice, "profile", &alice_id), profile);
    assert_eq!(code(&mut bob, "profile", &alice_id), profile);
    assert_ne!(profile, c);
    let mut visitor = s.client();
    assert_eq!(
        visitor.get(&format!("/short-links/{profile}")).unwrap(),
        json!({"kind":"profile","id":alice_id})
    );

    // A met post is refused (409 for its author, unavailable for others) and keeps its token.
    let private_post = id(&alice.post("Just for people I met", "met", None).unwrap());
    fail(
        alice.post_json("/short-links", json!({"kind":"post","id":private_post})),
        "not_shareable",
    );
    fail(
        bob.post_json("/short-links", json!({"kind":"post","id":private_post})),
        "unavailable",
    );
    let link = alice.post_share_link(&private_post).unwrap();
    let token = link["url_path"]
        .as_str()
        .unwrap()
        .trim_start_matches("/s/")
        .to_owned();
    assert!(token.len() >= 16);
    let opened: Value = visitor.get(&format!("/shared/{token}")).unwrap();
    assert_eq!(opened["post"]["id"], private_post);
    // A token is never a short code.
    fail(visitor.get(&format!("/short-links/{token}")), "unavailable");
    assert_eq!(
        s.count("SELECT count(*) FROM short_links WHERE kind='post' AND target_id<>''"),
        1
    );
}

#[test]
fn unknown_and_malformed_codes_look_the_same_and_bad_requests_are_refused() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut visitor = s.client();
    for c in [
        "nothing-here",
        "ab",
        "UPPER",
        "has_underscore",
        "aaaaaaaaaaaaaaaaaaaa",
    ] {
        fail(visitor.get(&format!("/short-links/{c}")), "unavailable");
    }
    fail(
        alice.post_json("/short-links", json!({"kind":"space","id":uid()})),
        "unavailable",
    );
    fail(
        alice.post_json("/short-links", json!({"kind":"nope","id":uid()})),
        "invalid_kind",
    );
    fail(
        visitor.post_json("/short-links", json!({"kind":"space","id":uid()})),
        "",
    );
}

#[test]
fn public_events_get_a_slug_of_their_title() {
    let s = system();
    s.seed_space();
    let mut alice = s.user("alice", true);
    let start = chrono::Utc::now() + chrono::Duration::days(5);
    let item = json!({"title":"Frühlings Picknick","text":"Bring something.",
        "starts_at":start.to_rfc3339(),"ends_at":(start + chrono::Duration::hours(3)).to_rfc3339(),
        "timezone":"Europe/Berlin",
        "place":{"address":"Tempelhofer Feld, Berlin","space_id":SPACE,"lat_e6":52_473_000,"lon_e6":13_401_000},
        "interests":["picnics"]});
    let r = alice
        .item_write("event", item, "public", &[], None)
        .unwrap();
    let event = id(&r);
    assert_eq!(code(&mut alice, "event", &event), "fruehlings-pick");
}
