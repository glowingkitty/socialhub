//! Real posting end to end (docs/specs/posting.md): two and three people connect, met and
//! close-friends posts reach exactly their audience, close friends stay private from the
//! server, removal and demotion rotate keys, newcomers after a rotation, history for a newly
//! promoted friend, deletion, public moderation (text and images), reports, author pages and
//! the post rate limit. The moderation provider is the deterministic mock.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn feed_texts(c: &mut Sdk) -> Vec<String> {
    c.feed_page(None, 100).unwrap()["posts"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|p| p["body_access"] == "available")
        .map(|p| p["text"].as_str().unwrap().to_owned())
        .collect()
}

/// A generated image (never external media): solid colour, `w`×`h`.
fn png(w: u32, h: u32, rgb: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(w, h, image::Rgb(rgb))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

fn upload(c: &mut Sdk, bytes: &[u8]) -> Value {
    let m = c
        .prepare_media(&mut MemorySource(bytes), "post", None, None)
        .unwrap();
    c.upload_media(&m, &mut MemorySource(bytes)).unwrap();
    m
}

#[test]
fn met_and_close_friends_posts_reach_exactly_their_audience() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    let mut outsider = s.user("outsider", true);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    let (bob_id, carol_id) = (id(&bob.account), id(&carol.account));

    // Met: both connections read it, the outsider never receives it.
    let met = id(&alice.post("met hello", "met", None).unwrap());
    assert!(feed_texts(&mut bob).contains(&"met hello".to_string()));
    assert!(feed_texts(&mut carol).contains(&"met hello".to_string()));
    assert!(feed_texts(&mut outsider).is_empty());
    fail(outsider.get(&format!("/posts/{met}")), "404");

    // Close friends: Carol only. The server stores no close flag and gives Bob and Carol
    // equally sized packets for the close-friends version.
    alice.set_close(&carol_id, true, true).unwrap();
    assert_eq!(s.count("SELECT count(*) FROM connections WHERE close"), 0);
    let close = id(&alice.post("close only", "close", None).unwrap());
    assert_eq!(post_body(&mut carol, &close)["text"], "close only");
    assert!(feed_texts(&mut carol).contains(&"close only".to_string()));
    assert!(!feed_texts(&mut bob).contains(&"close only".to_string()));
    let bob_view = bob.feed_page(None, 100).unwrap()["posts"]
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"] == close.as_str())
        .cloned()
        .unwrap();
    assert_eq!(bob_view["body_access"], "hidden");
    let sizes = s.json(&format!(
        "SELECT json_agg(length(g.packet::text)) FROM audience_grants g JOIN audience_epochs e ON e.id=g.epoch_id WHERE e.owner_id='{}' AND e.kind='close' AND e.version=(SELECT max(version) FROM audience_epochs WHERE owner_id='{}' AND kind='close')",
        id(&alice.account),
        id(&alice.account)
    ));
    let sizes = sizes.as_array().unwrap();
    assert_eq!(sizes.len(), 2, "every met connection gets a close packet");
    assert_eq!(sizes[0], sizes[1], "real and decoy packets look alike");
    // The connections API no longer carries a close flag; the author's own list does.
    let rows = alice.get("/connections").unwrap();
    assert!(rows["connections"][0].get("close").is_none());
    assert_eq!(
        alice
            .close_friends()
            .unwrap()
            .into_iter()
            .collect::<Vec<_>>(),
        vec![carol_id.clone()]
    );
    fail(
        put(
            &mut alice,
            &format!("/connections/{bob_id}/close"),
            json!({"close":true,"share_history":true}),
        ),
        "410",
    );

    // Demotion: a fresh close key Carol never receives; Alice's old close post stays as it was.
    alice.set_close(&carol_id, false, false).unwrap();
    let after = id(&alice.post("close after demotion", "close", None).unwrap());
    let record = carol.get(&format!("/posts/{after}")).unwrap();
    assert!(carol
        .read_post(&record)
        .unwrap_err()
        .to_string()
        .contains("not_in_audience"));
    assert_eq!(post_body(&mut carol, &close)["text"], "close only");

    // Removal: Bob is disconnected, the met key rotates, Carol still reads new met posts.
    alice.disconnect(&bob_id).unwrap();
    let rotated = id(&alice.post("met after removal", "met", None).unwrap());
    fail(bob.get(&format!("/posts/{rotated}")), "404");
    assert!(feed_texts(&mut carol).contains(&"met after removal".to_string()));
    assert!(!feed_texts(&mut bob).contains(&"met after removal".to_string()));

    // A newcomer after the rotation reads current met posts (history shared by default).
    let mut dave = s.user("dave", true);
    connect(&mut alice, &mut dave);
    assert!(feed_texts(&mut dave).contains(&"met after removal".to_string()));
    let dave_id = id(&dave.account);
    // A close post Dave cannot read yet; promoted with history he can, through the chain.
    let early = id(&alice.post("close before promotion", "close", None).unwrap());
    assert!(!feed_texts(&mut dave).contains(&"close before promotion".to_string()));
    alice.set_close(&dave_id, true, true).unwrap();
    dave.audience_cache_clear();
    assert_eq!(
        post_body(&mut dave, &early)["text"],
        "close before promotion"
    );
    let later = id(&alice.post("close after promotion", "close", None).unwrap());
    assert_eq!(
        post_body(&mut dave, &later)["text"],
        "close after promotion"
    );
    let record = carol.get(&format!("/posts/{later}")).unwrap();
    assert!(carol.read_post(&record).is_err());

    // Author page: Dave sees Alice's posts he may read, newest first.
    let page = dave.author_page(&id(&alice.account), None, 50).unwrap();
    let texts: Vec<_> = page["posts"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|p| p["body_access"] == "available")
        .map(|p| p["text"].as_str().unwrap().to_owned())
        .collect();
    assert_eq!(texts[0], "close after promotion");
    assert!(texts.contains(&"met after removal".to_string()));

    // Deletion: gone for everyone, including the media references.
    alice.delete_post(&later).unwrap();
    fail(dave.get(&format!("/posts/{later}")), "404");
    assert!(!feed_texts(&mut dave).contains(&"close after promotion".to_string()));
    assert!(!feed_texts(&mut alice).contains(&"close after promotion".to_string()));
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id='{later}' AND status='deleted' AND wrapped_key IS NULL"
        )),
        1
    );
    fail(dave.delete_post(&met), "404");
}

#[test]
fn public_posts_are_checked_before_anyone_sees_them() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);

    let ok = alice
        .post("Lovely morning at the market.", "public", None)
        .unwrap();
    assert_eq!(ok["status"], "published");
    let threat = alice
        .post("I know where you live.", "public", None)
        .unwrap();
    assert_eq!(threat["status"], "blocked");
    assert_eq!(threat["moderation"]["category"], "threat");
    assert!(threat["moderation"]["reason"]
        .as_str()
        .unwrap()
        .contains("threat"));
    let toxic = alice.post("Shut up, idiot.", "public", None).unwrap();
    assert_eq!(toxic["status"], "held");
    let bob_feed = feed_texts(&mut bob);
    assert!(bob_feed.contains(&"Lovely morning at the market.".to_string()));
    assert!(!bob_feed.contains(&"I know where you live.".to_string()));
    assert!(!bob_feed.contains(&"Shut up, idiot.".to_string()));
    fail(bob.get(&format!("/posts/{}", id(&threat))), "404");
    // The author sees their own blocked post with the reason.
    let own = alice.feed_page(None, 100).unwrap();
    let blocked = own["posts"]
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"] == threat["id"])
        .unwrap()
        .clone();
    assert_eq!(blocked["status"], "blocked");
    assert_eq!(blocked["moderation"]["category"], "threat");

    // Images: a generated marker image (mock "violating") is blocked, a plain one is published
    // and readable by others.
    let bad = upload(&mut alice, &png(320, 320, [255, 0, 255]));
    let r = alice
        .post_with_media("evening sky", "public", None, &[bad])
        .unwrap();
    assert_eq!(r["status"], "blocked");
    let fine = upload(&mut alice, &png(320, 320, [30, 120, 200]));
    let r = alice
        .post_with_media("evening sky", "public", None, std::slice::from_ref(&fine))
        .unwrap();
    assert_eq!(r["status"], "published");
    let bytes = bob
        .download_file(&fine)
        .or_else(|_| {
            let mut out = vec![];
            bob.download_media(
                &fine,
                &mut |b| {
                    out.extend_from_slice(b);
                    Ok(())
                },
                &mut socialhub_client_core::media::NoCache,
            )
            .map(|_| out)
        })
        .unwrap();
    assert_eq!(bytes, png(320, 320, [30, 120, 200]));

    // A person reviews the held post and publishes it.
    let queue = s
        .runtime
        .block_on(socialhub_server::reports::queue(&s.state))
        .unwrap();
    assert!(queue.iter().any(|q| q["id"] == toxic["id"]));
    s.runtime
        .block_on(socialhub_server::reports::decide(
            &s.state,
            toxic["id"].as_str().unwrap(),
            "allow",
            "",
        ))
        .unwrap();
    assert!(feed_texts(&mut bob).contains(&"Shut up, idiot.".to_string()));
}

#[test]
fn reports_verify_private_content_and_hide_it_at_once() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    let calm = id(&alice.post("see you at the picnic", "met", None).unwrap());
    let threat = id(&alice.post("I will hurt you, Bob.", "met", None).unwrap());

    // An ordinary report: hidden for the reporter only, verified, queued for a person.
    let r = bob.report_post(&calm, "spam", "").unwrap();
    assert_eq!(r["hidden"], true);
    assert_eq!(r["restricted"], false);
    assert!(!feed_texts(&mut bob).contains(&"see you at the picnic".to_string()));
    assert!(feed_texts(&mut carol).contains(&"see you at the picnic".to_string()));
    let stored = s.json(&format!(
        "SELECT json_build_object('verified',verified,'text',evidence->>'text') FROM reports WHERE target_id='{calm}'"
    ));
    assert_eq!(stored["verified"], true);
    assert_eq!(stored["text"], "see you at the picnic");

    // A violating private post: the disclosed post key proves the content, the model blocks
    // it, so it is restricted for everyone but its author until a person decides.
    let r = bob.report_post(&threat, "threat", "aimed at me").unwrap();
    assert_eq!(r["restricted"], true);
    assert!(!feed_texts(&mut carol).contains(&"I will hurt you, Bob.".to_string()));
    let own = alice.feed_page(None, 100).unwrap();
    assert!(own["posts"]
        .as_array()
        .unwrap()
        .iter()
        .any(|p| p["id"] == threat.as_str() && p["status"] == "restricted"));
    s.runtime
        .block_on(socialhub_server::reports::decide(
            &s.state, &threat, "remove", "",
        ))
        .unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM reports WHERE target_id='{threat}' AND status='actioned'"
        )),
        1
    );

    // A forged key is refused: evidence must match the author-signed ciphertext.
    let other = id(&alice.post("another one", "met", None).unwrap());
    fail(
        bob.report(
            "post",
            &other,
            "spam",
            "",
            json!({"post_key":socialhub_client_core::encoded([7u8; 32])}),
        ),
        "evidence_does_not_match",
    );
    // Profiles and chat messages carry the reporter's text, marked unverified.
    bob.report(
        "profile",
        &id(&alice.account),
        "harassment",
        "",
        json!({"text":"alice"}),
    )
    .unwrap();
    assert_eq!(
        s.count("SELECT count(*) FROM reports WHERE target_kind='profile' AND NOT verified"),
        1
    );
}

#[test]
fn posts_are_rate_limited_per_account() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.account.posts.minute = Some(3);
    });
    let mut alice = s.user("alice", true);
    for i in 0..3 {
        alice.post(&format!("post {i}"), "public", None).unwrap();
    }
    fail(
        alice.post("one too many", "public", None),
        "post_rate_limited",
    );
    // Guests still cannot post at all.
    let mut guest = s.client();
    assert!(guest.post("guest post", "public", None).is_err());
}
