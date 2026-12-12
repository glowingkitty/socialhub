//! Post photos through the native Apple bridge against a real server (Marco, 12 Dec 2026:
//! "Post doesn't load" on iPhone build 202612120018, every post photo a placeholder, own posts
//! included). The same ops the iOS app sends: upload, `post`, `feed_page`, `author_page`, then
//! `post_media` for every size, on the author's device, on a connection's device and after the
//! app reopens from its journal (the feed cache draws before the first page arrives).
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;

fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    core.call(op, &args, None)
        .unwrap_or_else(|e| panic!("{op}: {e:#}"))
}

fn account(s: &System, name: &str) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    let address = email(s, name);
    let sent = ok(&mut core, "email_code", json!({"email":address}));
    let id = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&id);
    ok(
        &mut core,
        "signup",
        json!({"email":address,"username":name,"password":PASSWORD,"verification_id":id,"code":code}),
    );
    core
}

fn png(w: u32, h: u32, rgb: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(w, h, image::Rgb(rgb))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

fn upload_photo(core: &mut AppleCore, rgb: [u8; 3]) -> String {
    let full = png(1600, 1200, rgb);
    let begun = core
        .call("media_begin", &json!({}), Some(&full))
        .unwrap_or_else(|e| panic!("media_begin: {e:#}"));
    let handle = begun["handle"].as_str().unwrap().to_owned();
    for (op, bytes) in [
        ("media_preview", png(480, 360, rgb)),
        ("media_feed", png(1280, 960, rgb)),
    ] {
        core.call(op, &json!({"handle":handle}), Some(&bytes))
            .unwrap_or_else(|e| panic!("{op}: {e:#}"));
    }
    let mut done = 0;
    loop {
        let part = ok(
            core,
            "media_upload_part",
            json!({"handle":handle,"first":done,"count":2}),
        );
        done = part["done"].as_u64().unwrap();
        if part["complete"] == true {
            break;
        }
    }
    handle
}

fn check_parts(core: &mut AppleCore, who: &str, post: &str) {
    for part in ["thumb", "feed", "full"] {
        let bytes = core
            .post_media(post, 0, part)
            .unwrap_or_else(|e| panic!("{who}: post_media({post}, {part}): {e:#}"));
        image::load_from_memory(&bytes)
            .unwrap_or_else(|e| panic!("{who}: {part} of {post} is not an image: {e}"));
    }
}

fn descriptors(page: &Value, post: &str) -> Value {
    page["posts"]
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"] == post)
        .unwrap_or_else(|| panic!("{post} missing from {page}"))["media"]
        .clone()
}

#[test]
fn apple_post_photos_decrypt_for_the_author_a_connection_and_after_reopening() {
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.moderation.provider = "mock".into();
        settings.ai_detection.provider = "mock".into();
    });
    let mut ari = account(&s, "ari_photos");
    let mut bo = account(&s, "bo_photos");
    let code = ok(&mut ari, "connection_code", json!({}));
    ok(&mut bo, "connection_scan", json!({"token":code["token"]}));
    let requests = ok(&mut ari, "connection_requests", json!({}));
    let request = requests
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["direction"] == "incoming")
        .unwrap()
        .clone();
    ok(&mut ari, "connection_accept", json!({"id":request["id"]}));
    ok(&mut bo, "peer_cards_sync", json!({}));
    ok(&mut ari, "peer_cards_sync", json!({}));
    let ari_id = ok(&mut ari, "status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned();

    let mut posts = vec![];
    for (audience, rgb) in [("public", [200, 90, 60]), ("met", [60, 90, 200])] {
        let photo = upload_photo(&mut ari, rgb);
        let made = ok(
            &mut ari,
            "post",
            json!({"text":format!("{audience} photo"),"audience":audience,"location":null,
                "media":[photo],"video_minutes":0}),
        );
        let id = made["id"]
            .as_str()
            .or(made["post"]["id"].as_str())
            .unwrap_or_else(|| panic!("post id in {made}"))
            .to_owned();
        posts.push(id);
    }

    // The author's feed and own profile, as the app loads them.
    let page = ok(&mut ari, "feed_page", json!({"limit":20}));
    for post in &posts {
        let media = descriptors(&page, post);
        assert_eq!(media[0]["preview"], true, "{media}");
        assert_eq!(media[0]["feed"], true, "{media}");
        check_parts(&mut ari, "author feed", post);
    }
    ok(&mut ari, "author_page", json!({"id":ari_id,"limit":20}));
    for post in &posts {
        check_parts(&mut ari, "author profile", post);
    }

    // A connection's feed and the author's profile.
    let page = ok(&mut bo, "feed_page", json!({"limit":20}));
    for post in &posts {
        descriptors(&page, post);
        check_parts(&mut bo, "connection feed", post);
    }
    ok(&mut bo, "author_page", json!({"id":ari_id,"limit":20}));
    for post in &posts {
        check_parts(&mut bo, "connection profile", post);
    }

    // Reopen from the journal and master key; the feed cache draws before the first page.
    for (name, core) in [("author", &mut ari), ("connection", &mut bo)] {
        let mut record = None;
        while let Some(next) = core.take_journal() {
            record = Some(next);
        }
        let record = record.expect("a journal record");
        let master = core.master().unwrap();
        let mut reopened = AppleCore::new(&s.base).unwrap();
        reopened.restore(&record, &master).unwrap();
        for post in &posts {
            check_parts(
                &mut reopened,
                &format!("{name} reopened, before the feed"),
                post,
            );
        }
        ok(&mut reopened, "feed_page", json!({"limit":20}));
        for post in &posts {
            check_parts(
                &mut reopened,
                &format!("{name} reopened, after the feed"),
                post,
            );
        }
    }
}
