//! Changing a post's audience afterwards and share links for single posts
//! (docs/specs/posting.md "Changing the audience" and "Share links"), against the real server
//! with the deterministic moderation mock. Images are generated here (solid colours).
mod common;
use common::*;
use serde_json::Value;
use socialhub_client_core::media::MemorySource;

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn png(w: u32, h: u32, rgb: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(w, h, image::Rgb(rgb))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

/// A photo with its feed and thumbnail variants (the same picture, as the apps make them).
fn photo(c: &mut Sdk, rgb: [u8; 3]) -> (Value, Vec<u8>) {
    let full = png(1600, 1200, rgb);
    let mut m = c
        .prepare_media(&mut MemorySource(&full), "post", None, None)
        .unwrap();
    c.upload_media(&m, &mut MemorySource(&full)).unwrap();
    c.add_variant(&mut m, "feed", &png(1280, 960, rgb)).unwrap();
    c.add_preview(&mut m, &png(480, 360, rgb)).unwrap();
    (m, full)
}

fn readable(c: &mut Sdk, post: &str) -> Option<String> {
    let record = c.get(&format!("/posts/{post}")).ok()?;
    let view = c.post_view(&record);
    (view["body_access"] == "available").then(|| view["text"].as_str().unwrap().to_owned())
}

fn media_ids(s: &System, post: &str) -> Vec<String> {
    let v = s.json(&format!(
        "SELECT coalesce(json_agg(object_id ORDER BY object_id),'[]') FROM post_media WHERE post_id='{post}'"
    ));
    v.as_array()
        .unwrap()
        .iter()
        .map(|i| i.as_str().unwrap().to_owned())
        .collect()
}

#[test]
fn the_author_changes_a_posts_audience_in_every_direction() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    let mut dave = s.user("dave", true);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    let carol_id = id(&carol.account);
    alice.set_close(&carol_id, true, true).unwrap();

    let (m, full) = photo(&mut alice, [40, 120, 200]);
    let post = id(&alice
        .post_with_media("Workshop evening", "met", None, std::slice::from_ref(&m))
        .unwrap());
    bob.like(&post, true).unwrap();
    assert_eq!(
        readable(&mut bob, &post).as_deref(),
        Some("Workshop evening")
    );

    // Met → close friends: the content key is wrapped for the other audience; same media.
    let before = media_ids(&s, &post);
    let r = alice.change_post_audience(&post, "close").unwrap();
    assert_eq!(r["visibility"], "private");
    assert_eq!(readable(&mut bob, &post), None, "Bob is met, not close");
    assert_eq!(
        readable(&mut carol, &post).as_deref(),
        Some("Workshop evening")
    );
    assert_eq!(media_ids(&s, &post), before);

    // Close → public: checked first, then plaintext for everyone; likes stay.
    let r = alice.change_post_audience(&post, "public").unwrap();
    assert_eq!(r["status"], "published");
    assert_eq!(r["visibility"], "public");
    assert_eq!(
        readable(&mut dave, &post).as_deref(),
        Some("Workshop evening")
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM post_likes WHERE post_id='{post}'"
        )),
        1
    );
    assert_eq!(
        s.json(&format!(
            "SELECT to_json(payload->>'text') FROM posts WHERE id='{post}'"
        )),
        "Workshop evening"
    );

    // Public → met: the plaintext copy goes, the body is encrypted again and the media get
    // fresh keys (the server knew the old ones); the old objects are purged at once.
    let public_media = media_ids(&s, &post);
    let r = alice.change_post_audience(&post, "met").unwrap();
    assert_eq!(r["visibility"], "private");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id='{post}' AND payload->>'text' IS NULL"
        )),
        1
    );
    let private_media = media_ids(&s, &post);
    assert_eq!(private_media.len(), public_media.len());
    assert!(private_media.iter().all(|i| !public_media.contains(i)));
    for old in &public_media {
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM media_objects WHERE id='{old}' AND status='expired'"
            )),
            1
        );
    }
    assert_eq!(readable(&mut dave, &post), None);
    assert_eq!(
        readable(&mut bob, &post).as_deref(),
        Some("Workshop evening")
    );
    let record = bob.get(&format!("/posts/{post}")).unwrap();
    let body = bob.read_post(&record).unwrap()["body"].clone();
    let mut got = vec![];
    bob.download_media(
        &body["media"][0],
        &mut |b| {
            got.extend_from_slice(b);
            Ok(())
        },
        &mut socialhub_client_core::media::NoCache,
    )
    .unwrap();
    assert_eq!(got, full, "the re-keyed photo is the same picture");
}

#[test]
fn a_blocked_change_to_public_keeps_the_post_private_and_counts_a_strike() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);
    let post = id(&alice.post("I know where you live.", "met", None).unwrap());
    let r = alice.change_post_audience(&post, "public").unwrap();
    assert_eq!(r["status"], "blocked");
    assert_eq!(r["visibility"], "private");
    assert_eq!(
        readable(&mut bob, &post).as_deref(),
        Some("I know where you live.")
    );
    assert_eq!(
        s.json(&format!(
            "SELECT to_json(visibility) FROM posts WHERE id='{post}'"
        )),
        "private"
    );
    let me = id(&alice.account);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM strikes WHERE account_id='{me}'"
        )),
        1
    );
    // Replies cannot change audience on their own.
    let reply = id(&bob.post("Are you ok?", "met", Some(&post)).unwrap());
    fail(
        bob.change_post_audience(&reply, "public"),
        "reply_audience_fixed",
    );
    fail(bob.change_post_audience(&post, "public"), "not_your_post");
}

#[test]
fn share_links_open_encrypted_posts_without_an_account_and_stop_on_request() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    alice.set_close(&id(&carol.account), true, true).unwrap();
    let (m, full) = photo(&mut alice, [200, 90, 40]);
    let post = id(&alice
        .post_with_media(
            "Only for close friends",
            "close",
            None,
            std::slice::from_ref(&m),
        )
        .unwrap());

    // Only the author can make a link for an encrypted post.
    fail(carol.post_share_link(&post), "only_the_author_can_share");
    fail(
        carol.post_json(&format!("/posts/{post}/share-link"), serde_json::json!({})),
        "only_the_author_can_share",
    );
    alice.transport.sent.clear();
    let link = alice.post_share_link(&post).unwrap();
    let key = link["key"].as_str().unwrap().to_owned();
    let path = link["url_path"].as_str().unwrap().to_owned();
    let token = path.strip_prefix("/s/").unwrap().to_owned();
    // The key never reaches the server; the token is stored only as a hash.
    assert!(alice.transport.sent.iter().all(|r| !r.contains(&key)));
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM post_share_links WHERE token_hash='{token}'"
        )),
        0
    );
    let own = alice.get(&format!("/posts/{post}")).unwrap();
    assert_eq!(alice.post_view(&own)["shared_by_link"], true);
    assert!(bob
        .get(&format!("/posts/{post}"))
        .map(|r| r.get("shared_by_link").is_none())
        .unwrap_or(true));

    // Someone without an account opens it: text and photo decrypt on their device, and the
    // audience is not part of what the server sends or the view.
    let mut viewer = s.client();
    let raw = viewer.get(&format!("/shared/{token}")).unwrap();
    let raw_text = raw.to_string();
    assert!(!raw_text.contains("Only for close friends"));
    assert!(raw.get("audience_kind").is_none() && raw["post"].get("audience_kind").is_none());
    assert!(raw["post"].get("wrapped_key").is_none());
    let view = viewer
        .open_shared_post(&token, &serde_json::json!(key))
        .unwrap();
    assert_eq!(view["body"]["text"], "Only for close friends");
    assert!(view.get("audience_kind").is_none() && view.get("visibility").is_none());
    let mut got = vec![];
    viewer
        .shared_post_media(&token, &view["body"]["media"][0], &mut |b| {
            got.extend_from_slice(b);
            Ok(())
        })
        .unwrap();
    assert_eq!(got, full);
    assert!(viewer.transport.sent.iter().all(|r| !r.contains(&key)));
    // A media object the post does not reference is not served through the link.
    let other = photo(&mut alice, [1, 2, 3]).0;
    fail(
        viewer.get(&format!(
            "/shared/{token}/media/{}/chunks/0",
            other["object_id"].as_str().unwrap()
        )),
        "404",
    );

    // Stop sharing: the link dies, the post is re-encrypted with a new content key and
    // fresh media keys, and Carol (close friend) still reads it.
    let before = media_ids(&s, &post);
    let r = alice.stop_sharing_post(&post).unwrap();
    assert_eq!(r["shared"], false);
    fail(
        viewer.get(&format!("/shared/{token}")),
        "share_link_expired",
    );
    assert_eq!(
        readable(&mut carol, &post).as_deref(),
        Some("Only for close friends")
    );
    assert_eq!(readable(&mut bob, &post), None);
    assert!(media_ids(&s, &post).iter().all(|i| !before.contains(i)));
    let own = alice.get(&format!("/posts/{post}")).unwrap();
    assert_eq!(alice.post_view(&own)["shared_by_link"], false);
    // A new link works with the new key; the old key opens nothing.
    let again = alice.post_share_link(&post).unwrap();
    let new_token = again["url_path"]
        .as_str()
        .unwrap()
        .strip_prefix("/s/")
        .unwrap()
        .to_owned();
    fail(
        viewer.open_shared_post(&new_token, &serde_json::json!(key)),
        "share_link_expired",
    );
    let fresh = viewer.open_shared_post(&new_token, &again["key"]).unwrap();
    assert_eq!(fresh["body"]["text"], "Only for close friends");
}

#[test]
fn anyone_can_share_a_public_post_and_it_needs_no_key() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let post = id(&alice
        .post("Lovely morning at the market.", "public", None)
        .unwrap());
    let link = bob.post_share_link(&post).unwrap();
    assert_eq!(link["url_path"], format!("/p/{post}"));
    assert!(link.get("key").is_none());
    // Public posts have no link tokens to issue.
    fail(
        alice.post_json(&format!("/posts/{post}/share-link"), serde_json::json!({})),
        "not_shareable",
    );
}

/// A post opened by share link shows its author's profile; guests get only the public posts.
#[test]
fn guests_see_only_an_authors_public_posts() {
    let s = system();
    let mut alice = s.user("alice", true);
    let public = id(&alice.post("Market morning.", "public", None).unwrap());
    alice.post("Only for people I met.", "met", None).unwrap();
    let author = alice.get("/me").unwrap()["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned();
    let page = s
        .client()
        .get(&format!("/public/authors/{author}/posts"))
        .unwrap();
    let posts = page["posts"].as_array().unwrap();
    assert_eq!(posts.len(), 1);
    assert_eq!(posts[0]["id"], public.as_str());
    assert_eq!(posts[0]["text"], "Market morning.");
    assert!(!page.to_string().contains("Only for people I met"));
    fail(s.client().get("/public/authors/not an id/posts"), "");
}
