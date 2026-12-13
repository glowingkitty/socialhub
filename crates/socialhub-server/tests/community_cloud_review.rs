mod common;
use common::*;
use serde_json::json;
use socialhub_client_core::media::MemorySource;

#[test]
fn cloud_reviews_only_consented_content_and_persists_aggregates() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.community_cloud_review = true;
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut owner = s.user_adapter("cloudowner", false, "mls-rs");
    owner.publish_device().unwrap();
    let mut member = s.user_adapter("cloudmember", false, "mls-rs");
    member.publish_device().unwrap();
    let community = owner.community_create("Film club", None).unwrap();
    let channel = owner
        .create_community_channel(&community, "General", &[])
        .unwrap();
    let endpoint = format!("/chats/{channel}/community-cloud-check");
    let payload =
        json!({"version":0,"packet_digest":"a".repeat(64),"text":"transient-cloud-test-marker"});
    assert_eq!(
        owner.community(&community).unwrap()["moderation"]["tier"],
        "on_device_only"
    );
    fail(owner.post_json(&endpoint, payload.clone()), "404");
    owner.send_chat(&channel, "Local phase").unwrap();
    let off = json!({"tier":"off","version":0});
    assert_eq!(
        owner.community_review_policy(&community, &off).unwrap()["tier"],
        "off"
    );
    fail(owner.post_json(&endpoint, payload.clone()), "404");
    let rules = json!({"tier":"cloud_review","scope":"images","rules":"Follow the film club rules.","version":1});
    let policy = owner.community_review_policy(&community, &rules).unwrap();
    let version = policy["version"].as_i64().unwrap();
    fail(
        member.community_join(&community, &[]),
        "community_cloud_acknowledgment_required",
    );
    member
        .community_join_with_review(&community, &[], Some(version))
        .unwrap();
    assert_eq!(
        member.community(&community).unwrap()["moderation"]["acknowledged"],
        true
    );
    fail(
        owner.send_chat(&channel, "First ask"),
        "community_cloud_acknowledgment_required",
    );
    owner
        .acknowledge_community_review(&community, version)
        .unwrap();
    let mut payload = payload;
    payload["version"] = json!(version);
    fail(
        owner.post_json(&endpoint, payload.clone()),
        "invalid_community_cloud_submission",
    );
    owner
        .send_chat(&channel, "Image-only captions stay private")
        .unwrap();

    let mut jpeg = Vec::new();
    let pixels = image::RgbImage::from_fn(320, 320, |x, y| {
        image::Rgb([(x % 256) as u8, (y % 256) as u8, 64])
    });
    image::codecs::jpeg::JpegEncoder::new(&mut jpeg)
        .encode_image(&pixels)
        .unwrap();
    let mut file = owner
        .prepare_media(&mut MemorySource(&jpeg), "chat", Some(&channel), None)
        .unwrap();
    owner.upload_media(&file, &mut MemorySource(&jpeg)).unwrap();
    owner.add_preview(&mut file, &jpeg).unwrap();
    owner
        .send_chat_media(
            &channel,
            "Private cloud image caption marker",
            vec![json!({"kind":"image","width":320,"height":320,"file":file})],
        )
        .unwrap();
    let image_cost = s.json(&format!(
        "SELECT to_jsonb(c) FROM community_cloud_cost c WHERE community_id='{community}'"
    ));
    assert_eq!(image_cost["kind"], "image");
    assert_eq!(image_cost["images"], 1);
    assert_eq!(image_cost["checks"], 1);
    assert_eq!(
        image_cost.as_object().unwrap().len(),
        10,
        "the stored cost row contains only aggregate columns"
    );
    for manifest in [&file, &file["preview"]] {
        let object_id = manifest["object_id"].as_str().unwrap();
        let ciphertext = s.object(&format!("media-{object_id}-000000"));
        let probe = &jpeg[512..544];
        assert!(!ciphertext
            .windows(probe.len())
            .any(|window| window == probe));
    }

    let rules = json!({"tier":"cloud_review","scope":"images_and_text","rules":"Follow the film club rules.","version":version});
    let version = owner.community_review_policy(&community, &rules).unwrap()["version"]
        .as_i64()
        .unwrap();
    fail(
        owner.send_chat(&channel, "Scope changed"),
        "community_cloud_acknowledgment_required",
    );
    owner
        .acknowledge_community_review(&community, version)
        .unwrap();
    fail(
        owner.send_chat(&channel, "mock-community-block private marker"),
        "community_cloud_blocked",
    );
    owner
        .send_chat(&channel, "transient-cloud-test-marker")
        .unwrap();
    let totals = s.json(&format!("SELECT jsonb_agg(to_jsonb(c) ORDER BY category) FROM community_cloud_cost c WHERE community_id='{community}'"));
    assert_eq!(totals.as_array().unwrap().len(), 3);
    for row in totals.as_array().unwrap() {
        assert_eq!(row["checks"], 1);
        assert_eq!(row["model"], "mock");
    }
    let stored = s.json(&format!(
        "SELECT jsonb_agg(to_jsonb(m)) FROM chat_messages m WHERE conversation_id='{channel}'"
    ));
    assert!(!stored.to_string().contains("transient-cloud-test-marker"));
    assert!(!stored.to_string().contains("mock-community-block"));
    assert!(!stored
        .to_string()
        .contains("Private cloud image caption marker"));
    assert!(!totals.to_string().contains("transient-cloud-test-marker"));
    // The full allowance includes both successful and blocked billable checks.
    payload["version"] = json!(version);
    for _ in 0..7 {
        assert!(owner.post_json(&endpoint, payload.clone()).unwrap()["receipt"].is_string());
    }
    fail(
        owner.post_json(&endpoint, payload.clone()),
        "community_cloud_rate_limited",
    );
    s.sql(&format!(
        "UPDATE community_cloud_quota SET checks=100 WHERE community_id='{community}'"
    ));
    fail(
        owner.post_json(&endpoint, payload.clone()),
        "community_cloud_daily_cap",
    );
    s.sql(&format!(
        "UPDATE community_cloud_quota SET checks=250 WHERE community_id='{community}'"
    ));
    fail(
        owner.post_json(&endpoint, payload),
        "community_cloud_monthly_cap",
    );
}

#[test]
fn community_media_limits_leave_text_and_the_outbox_usable() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut owner = s.user_adapter("mediaowner", false, "mls-rs");
    owner.publish_device().unwrap();
    let mut member = s.user_adapter("mediamember", false, "mls-rs");
    member.publish_device().unwrap();
    let community = owner.community_create("Media budget", None).unwrap();
    let channel = owner
        .create_community_channel(&community, "General", &[])
        .unwrap();
    member.community_join(&community, &[]).unwrap();
    owner.maintain_group(&channel).unwrap();
    member.sync_chat(&channel).unwrap();
    fail(
        member.send_chat_sticker(&channel, "flowers/tulip", "Tulip"),
        "community_media_wait",
    );
    member
        .send_chat(&channel, "Text is available immediately")
        .unwrap();
    for _ in 0..5 {
        owner
            .send_chat_sticker(&channel, "flowers/tulip", "Tulip")
            .unwrap();
    }
    fail(
        owner.send_chat_sticker(&channel, "flowers/tulip", "Tulip"),
        "community_media_limit",
    );
    owner.send_chat(&channel, "Text still works").unwrap();
}
