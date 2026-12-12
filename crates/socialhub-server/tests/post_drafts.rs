//! Synced encrypted post drafts (docs/specs/posting.md "Drafts") through the shared session the
//! web and Apple apps use: drafts sealed with the account key and synced between two devices,
//! media opened on a device that never had it, exact media reused without a second upload, draft
//! media kept from expiry and discards, conflicts kept as separate drafts, media that expired
//! left out, and posting that copies shared or disclosed media under fresh keys.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;

fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    core.call(op, &args, None)
        .unwrap_or_else(|e| panic!("{op}: {e:#}"))
}

fn png(w: u32, h: u32, rgb: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(w, h, image::Rgb(rgb))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

/// Upload a photo with its preview like the composer does; returns `(handle, begin result)`.
fn upload_photo(core: &mut AppleCore, rgb: [u8; 3]) -> (String, Value) {
    let begun = core
        .call("media_begin", &json!({}), Some(&png(640, 480, rgb)))
        .unwrap_or_else(|e| panic!("media_begin: {e:#}"));
    let handle = begun["handle"].as_str().unwrap().to_owned();
    if begun["reused"] == true {
        return (handle, begun);
    }
    core.call(
        "media_preview",
        &json!({"handle":handle}),
        Some(&png(160, 120, rgb)),
    )
    .unwrap_or_else(|e| panic!("media_preview: {e:#}"));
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
    (handle, begun)
}

fn photo_item(handle: &str) -> Value {
    json!({"id":format!("item-{handle}"),"kind":"image","width":640,"height":480,"handle":handle})
}

fn drafts(core: &mut AppleCore) -> Vec<Value> {
    ok(core, "post_drafts", json!({}))
        .as_array()
        .unwrap()
        .clone()
}

#[test]
fn drafts_sync_reuse_media_survive_conflicts_and_post_copies() {
    let s = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.moderation.provider = "mock".into();
        settings.ai_detection.provider = "mock".into();
    });
    let address = email(&s, "draft_owner");
    let mut phone = AppleCore::new(&s.base).unwrap();
    let sent = ok(&mut phone, "email_code", json!({"email":address}));
    let vid = sent["verification_id"].as_str().unwrap().to_owned();
    ok(
        &mut phone,
        "signup",
        json!({"email":address,"username":"draft_owner","password":PASSWORD,"verification_id":vid,"code":mailbox_code(&vid)}),
    );
    let mut laptop = AppleCore::new(&s.base).unwrap();
    let sent = ok(&mut laptop, "email_code", json!({"email":address}));
    let vid = sent["verification_id"].as_str().unwrap().to_owned();
    ok(
        &mut laptop,
        "login",
        json!({"email":address,"password":PASSWORD,"verification_id":vid,"code":mailbox_code(&vid)}),
    );

    // The phone starts a Met draft with a photo.
    let (photo, _) = upload_photo(&mut phone, [40, 160, 90]);
    let saved = ok(
        &mut phone,
        "post_draft_save",
        json!({"revision":0,"draft":{
        "text":"Picnic by the canal","audience":"met","media":[photo_item(&photo)],"include_audio":true}}),
    );
    assert_eq!(saved["forked"], false);
    assert_eq!(saved["dropped"], 0);
    let first = saved["id"].as_str().unwrap().to_owned();
    let objects = s.json(&format!(
        "SELECT to_json(object_refs) FROM encrypted_records WHERE id='{first}'"
    ));
    let objects: Vec<String> = serde_json::from_value(objects).unwrap();
    assert_eq!(objects.len(), 2, "file and preview are referenced");
    let ids = objects
        .iter()
        .map(|o| format!("'{o}'"))
        .collect::<Vec<_>>()
        .join(",");
    let ready = |s: &System| {
        s.count(&format!(
            "SELECT count(*) FROM media_objects WHERE id IN ({ids}) AND status='ready'"
        ))
    };

    // Only ciphertext on the server: no text, no keys, no fingerprints.
    let rows = s.json("SELECT coalesce(json_agg(envelope),'[]'::json) FROM encrypted_records WHERE purpose='post_draft'");
    for marker in ["Picnic", "canal", "sha256"] {
        assert!(!rows.to_string().contains(marker), "record leaks {marker}");
    }

    // The laptop sees the draft without any manifest, opens it and reads the photo.
    let listed = drafts(&mut laptop);
    assert_eq!(listed.len(), 1);
    assert_eq!(listed[0]["draft"]["text"], "Picnic by the canal");
    let view = listed[0].to_string();
    assert!(
        !view.contains("manifest") && !view.contains("\"key\"") && !view.contains("sha256"),
        "{view}"
    );
    let opened = ok(&mut laptop, "post_draft_open", json!({"id":first}));
    let laptop_handle = opened["draft"]["media"][0]["handle"]
        .as_str()
        .unwrap()
        .to_owned();
    for part in ["file", "preview"] {
        let bytes = laptop.draft_media(&laptop_handle, part).unwrap();
        image::load_from_memory(&bytes).unwrap_or_else(|e| panic!("{part}: {e}"));
    }
    let opened_revision = opened["revision"].as_u64().unwrap();

    // The same photo in a second (public) draft is reused, not uploaded again.
    let before = s.count("SELECT count(*) FROM media_objects");
    let (again, begun) = upload_photo(&mut phone, [40, 160, 90]);
    assert_eq!(begun["reused"], true, "{begun}");
    assert_eq!(s.count("SELECT count(*) FROM media_objects"), before);
    let second = ok(
        &mut phone,
        "post_draft_save",
        json!({"revision":0,"draft":{
        "text":"Canal light","audience":"public","media":[photo_item(&again)]}}),
    );
    let second_id = second["id"].as_str().unwrap().to_owned();

    // Draft media outlive the one-day limit for unposted media and cannot be discarded while a
    // draft references them.
    s.sql(&format!(
        "UPDATE media_objects SET completed_at=now()-interval '3 days' WHERE id IN ({ids})"
    ));
    s.maintain();
    let spare = ok(&mut laptop, "post_draft_open", json!({"id":second_id}));
    let spare = spare["draft"]["media"][0]["handle"]
        .as_str()
        .unwrap()
        .to_owned();
    ok(&mut laptop, "media_discard", json!({"handle":spare}));
    assert_eq!(ready(&s), 2);

    // Both devices edit the first draft: the later save from an old revision is kept apart.
    let edited = ok(
        &mut laptop,
        "post_draft_save",
        json!({"id":first,"revision":opened_revision,"draft":{
        "text":"Picnic by the canal at noon","audience":"met","media":[photo_item(&laptop_handle)]}}),
    );
    assert_eq!(edited["forked"], false);
    assert_eq!(edited["revision"].as_u64(), Some(opened_revision + 1));
    let stale = ok(
        &mut phone,
        "post_draft_save",
        json!({"id":first,"revision":opened_revision,"draft":{
        "text":"Picnic at one","audience":"met"}}),
    );
    assert_eq!(stale["forked"], true);
    let fork = stale["id"].as_str().unwrap().to_owned();
    assert_ne!(fork, first);
    // Deleted on the laptop meanwhile: the phone's next save is kept too.
    ok(&mut laptop, "post_drafts", json!({}));
    ok(&mut laptop, "post_draft_delete", json!({"id":fork}));
    let after_delete = ok(
        &mut phone,
        "post_draft_save",
        json!({"id":fork,"revision":stale["revision"],"draft":{
        "text":"Picnic at one, again","audience":"met"}}),
    );
    assert_eq!(after_delete["forked"], true);
    let texts: Vec<String> = drafts(&mut phone)
        .iter()
        .map(|d| d["draft"]["text"].as_str().unwrap().to_owned())
        .collect();
    assert!(
        texts.contains(&"Picnic by the canal at noon".to_owned()),
        "{texts:?}"
    );
    assert!(
        texts.contains(&"Picnic at one, again".to_owned()),
        "{texts:?}"
    );
    assert!(texts.contains(&"Canal light".to_owned()), "{texts:?}");
    ok(
        &mut phone,
        "post_draft_delete",
        json!({"id":after_delete["id"]}),
    );

    // Posting the public draft: the first draft shares the photo, so the post gets a copy and
    // the draft keeps its own object. The posted draft is gone on every device.
    let posted = ok(
        &mut phone,
        "post",
        json!({"text":"Canal light","audience":"public","location":null,
        "media":[again],"video_minutes":0,"draft":second_id}),
    );
    assert_ne!(posted["status"], "blocked", "{posted}");
    let post_id = posted["id"]
        .as_str()
        .or(posted["post"]["id"].as_str())
        .unwrap()
        .to_owned();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM post_media WHERE post_id='{post_id}' AND object_id IN ({ids})"
        )),
        0
    );
    assert!(
        s.count(&format!(
            "SELECT count(*) FROM post_media WHERE post_id='{post_id}'"
        )) >= 2
    );
    let remaining: Vec<String> = drafts(&mut laptop)
        .iter()
        .map(|d| d["id"].as_str().unwrap().to_owned())
        .collect();
    assert_eq!(remaining, vec![first.clone()]);
    assert_eq!(ready(&s), 2);

    // The laptop shows the remaining draft's photo to the public check (its key reaches the
    // server), then posts it to Met: the post gets fresh keys, the old objects are freed.
    let reopened = ok(&mut laptop, "post_draft_open", json!({"id":first}));
    let handle = reopened["draft"]["media"][0]["handle"]
        .as_str()
        .unwrap()
        .to_owned();
    ok(&mut laptop, "media_ai_check", json!({"handle":handle}));
    let saved = ok(
        &mut laptop,
        "post_draft_save",
        json!({"id":first,"revision":reopened["revision"],"draft":{
        "text":"Picnic by the canal at noon","audience":"met","media":[photo_item(&handle)]}}),
    );
    let met = ok(
        &mut laptop,
        "post",
        json!({"text":"Picnic by the canal at noon","audience":"met","location":null,
        "media":[handle],"video_minutes":0,"draft":saved["id"]}),
    );
    let met_id = met["id"]
        .as_str()
        .or(met["post"]["id"].as_str())
        .unwrap()
        .to_owned();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM post_media WHERE post_id='{met_id}' AND object_id IN ({ids})"
        )),
        0
    );
    assert!(
        s.count(&format!(
            "SELECT count(*) FROM post_media WHERE post_id='{met_id}'"
        )) >= 2
    );
    assert!(drafts(&mut phone).is_empty());
    assert_eq!(ready(&s), 0, "the draft's own objects are freed");

    // A draft whose media expired is saved without it (a cold restore after the media went).
    let (gone, _) = upload_photo(&mut phone, [200, 40, 40]);
    let third = ok(
        &mut phone,
        "post_draft_save",
        json!({"revision":0,"draft":{"text":"Red","audience":"close","media":[photo_item(&gone)]}}),
    );
    s.sql(&format!("UPDATE media_objects SET status='expired' WHERE id IN (SELECT unnest(object_refs) FROM encrypted_records WHERE id='{}')", third["id"].as_str().unwrap()));
    let dropped = ok(
        &mut phone,
        "post_draft_save",
        json!({"id":third["id"],"revision":third["revision"],"draft":{"text":"Red sky","audience":"close","media":[photo_item(&gone)]}}),
    );
    assert_eq!(dropped["dropped"], 1, "{dropped}");
    let listed = drafts(&mut laptop);
    assert_eq!(listed[0]["draft"]["text"], "Red sky");
    assert_eq!(
        listed[0]["draft"]["media"].as_array().map_or(0, Vec::len),
        0
    );

    // Another account never sees these drafts.
    let mut other = AppleCore::new(&s.base).unwrap();
    let other_address = email(&s, "draft_other");
    let sent = ok(&mut other, "email_code", json!({"email":other_address}));
    let vid = sent["verification_id"].as_str().unwrap().to_owned();
    ok(
        &mut other,
        "signup",
        json!({"email":other_address,"username":"draft_other","password":PASSWORD,"verification_id":vid,"code":mailbox_code(&vid)}),
    );
    assert!(drafts(&mut other).is_empty());
}
