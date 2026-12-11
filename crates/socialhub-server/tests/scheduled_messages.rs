mod common;

use chrono::{Duration, Utc};
use common::*;
use serde_json::{json, Value};

fn queue(sender: &mut Sdk, chat: &str, body: &str) -> Value {
    let at = Utc::now() + Duration::hours(1);
    let request = json!({"chat_id":chat,"text":body,"due_at":at});
    let prepared = sender.prepare_message_schedule(&request).unwrap();
    sender
        .commit_message_schedule(prepared["id"].as_str().unwrap())
        .unwrap()
}

fn due(s: &System, schedule: &Value, delay_seconds: u32) {
    let id = schedule["id"].as_str().unwrap();
    s.sql(&format!(
        "UPDATE scheduled_messages SET due_at=now()-interval '{delay_seconds} seconds',
             next_attempt_at=now()-interval '{delay_seconds} seconds' WHERE id='{id}'"
    ));
}

fn texts(client: &mut Sdk, chat: &str) -> Vec<String> {
    client.sync_chat(chat).unwrap();
    client
        .local_chat_history(chat)
        .as_array()
        .unwrap()
        .iter()
        .filter_map(|m| {
            m["body"]["text"]
                .as_str()
                .filter(|text| !text.is_empty())
                .map(str::to_owned)
        })
        .collect()
}

#[test]
fn scheduled_messages_respect_the_community_rate_across_channels() {
    let s = System::configured(|settings| settings.moderation.provider = "mock".into());
    let mut alice = s.user("alice", true);
    alice.publish_device().unwrap();
    let community = socialhub_client_core::uid();
    alice
        .post_json("/spaces", json!({"id":community,"title":"Workshop"}))
        .unwrap();
    let woodworking = alice
        .create_community_channel(&community, "Woodworking", &[])
        .unwrap();
    let sewing = alice
        .create_community_channel(&community, "Sewing", &[])
        .unwrap();
    let schedule = queue(&mut alice, &sewing, "Spare thread");
    alice
        .call(
            "PUT",
            &format!("/chats/{woodworking}/community-moderation"),
            Some(json!({"enabled":true,"moderators_only":false,"messages_per_minute":1})),
            Default::default(),
        )
        .unwrap();
    // Age the setup events so that the immediate send is the only one in the current window.
    s.sql("UPDATE chat_send_log SET created_at=now()-interval '2 minutes'");
    alice
        .send_chat(&woodworking, "Workbench available")
        .unwrap();
    due(&s, &schedule, 2);
    assert_eq!(s.maintain()["scheduled_messages"], 0);
    assert_eq!(
        alice.scheduled_messages(Some(&sewing)).unwrap()["items"][0]["status"],
        "scheduled"
    );
    assert!(texts(&mut alice, &sewing).is_empty());

    s.sql("UPDATE chat_send_log SET created_at=now()-interval '2 minutes'");
    due(&s, &schedule, 2);
    assert_eq!(s.maintain()["scheduled_messages"], 1);
    assert_eq!(texts(&mut alice, &sewing), ["Spare thread"]);
}

#[test]
fn unchanged_epoch_releases_while_sender_is_offline_and_starts_the_timer_at_delivery() {
    let s = System::new();
    let mut alice = s.user("alice", false);
    let mut bob = s.user("bobby", false);
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    alice.set_chat_disappearing(&chat, 86_400).unwrap();
    let schedule = queue(&mut alice, &chat, "Encrypted until tomorrow");
    assert_eq!(schedule["status"], "scheduled");
    assert!(!s
        .json("SELECT to_jsonb(s) FROM scheduled_messages s")
        .to_string()
        .contains("Encrypted until tomorrow"));
    alice.send_chat(&chat, "Sent immediately").unwrap();
    assert_eq!(texts(&mut bob, &chat), ["Sent immediately"]);
    assert_eq!(s.maintain()["scheduled_messages"], 0);
    due(&s, &schedule, 2);
    assert_eq!(s.maintain()["scheduled_messages"], 1);
    assert_eq!(s.maintain()["scheduled_messages"], 0);
    assert_eq!(
        texts(&mut bob, &chat),
        ["Sent immediately", "Encrypted until tomorrow"]
    );
    assert_eq!(
        texts(&mut alice, &chat),
        ["Sent immediately", "Encrypted until tomorrow"]
    );
    assert_eq!(s.count("SELECT extract(epoch FROM expires_at-created_at)::bigint FROM chat_messages WHERE scheduled"), 86_400);
}

#[test]
fn group_membership_change_requires_sender_to_refresh_before_late_delivery() {
    let s = System::configured(|settings| settings.moderation.provider = "mock".into());
    let mut alice = s.user("alice", false);
    let mut bob = s.user("bobby", false);
    let mut carol = s.user("carol", false);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    alice.publish_device().unwrap();
    bob.publish_device().unwrap();
    carol.publish_device().unwrap();
    let chat = alice
        .create_group("Supper club", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    let schedule = queue(&mut alice, &chat, "Supper starts in ten minutes");
    alice.group_remove(&chat, &id(&carol.account)).unwrap();
    due(&s, &schedule, 120);
    assert_eq!(s.maintain()["scheduled_messages"], 0);
    assert!(texts(&mut bob, &chat).is_empty());
    assert_eq!(s.maintain()["scheduled_messages"], 0);
    let waiting = alice.scheduled_messages(Some(&chat)).unwrap()["items"][0].clone();
    assert_eq!(waiting["status"], "waiting_for_sender");
    assert_eq!(waiting["body"]["text"], "Supper starts in ten minutes");
    alice
        .prepare_message_schedule(
            &json!({"id":waiting["id"],"chat_id":chat,"revision":waiting["revision"]}),
        )
        .unwrap();
    alice
        .commit_message_schedule(waiting["id"].as_str().unwrap())
        .unwrap();
    assert_eq!(s.maintain()["scheduled_messages"], 1);
    assert_eq!(texts(&mut bob, &chat), ["Supper starts in ten minutes"]);
    fail(carol.sync_chat(&chat), "404");
    assert_eq!(
        alice.scheduled_messages(Some(&chat)).unwrap()["items"][0]["status"],
        "sent_late"
    );
}

#[test]
fn cancellation_clears_ciphertext_and_does_not_restore_the_creation_allowance() {
    let s = System::new();
    let mut alice = s.user("alice", false);
    let mut bob = s.user("bobby", false);
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    for _ in 0..5 {
        let item = queue(&mut alice, &chat, "Cancelled");
        alice
            .cancel_message_schedule(item["id"].as_str().unwrap())
            .unwrap();
    }
    let at = Utc::now() + Duration::hours(1);
    let prepared = alice
        .prepare_message_schedule(&json!({"chat_id":chat,"text":"Limited","due_at":at}))
        .unwrap();
    fail(
        alice.commit_message_schedule(prepared["id"].as_str().unwrap()),
        "scheduled_message_limit",
    );
    assert_eq!(s.count("SELECT count(*) FROM scheduled_messages WHERE request IS NOT NULL OR sender_copy IS NOT NULL"), 0);
    assert_eq!(s.maintain()["scheduled_messages"], 0);
}

#[test]
fn private_post_is_hidden_until_delivery_and_later_connections_cannot_get_its_key() {
    let s = System::new();
    let mut alice = s.user("alice", false);
    let mut bob = s.user("bobby", false);
    let mut carol = s.user("carol", false);
    connect(&mut alice, &mut bob);
    let at = (Utc::now() + Duration::hours(1)).to_rfc3339();
    let post = alice
        .post_payload_with_schedule(
            json!({"text":"Met-only schedule"}),
            "met",
            None,
            None,
            Some(&at),
        )
        .unwrap();
    assert_eq!(post["status"], "scheduled");
    let id = post["id"].as_str().unwrap();
    let route = format!("/posts/{id}");
    fail(bob.get(&route), "404");
    let rows = alice.scheduled_posts().unwrap();
    assert_eq!(rows["items"][0]["text"], "Met-only schedule");
    let record = alice.get(&route).unwrap();
    let epoch = record["header"]["epoch_id"].as_str().unwrap();
    connect(&mut alice, &mut carol);
    alice.share_audiences().unwrap();
    assert_eq!(
        carol
            .query("/audiences/grants", "epoch_ids", epoch)
            .unwrap()["grants"],
        json!([])
    );
    let moved =
        (Utc::now() + Duration::hours(2)).to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
    alice
        .update_scheduled_post(id, &moved, Some("Edited met-only schedule"))
        .unwrap();
    let edited = alice.get(&route).unwrap();
    let new_date = edited["scheduled_at"].as_str().unwrap();
    assert_eq!(
        chrono::DateTime::parse_from_rfc3339(new_date).unwrap(),
        chrono::DateTime::parse_from_rfc3339(&moved).unwrap()
    );
    assert_eq!(edited["header"]["epoch_id"], epoch);
    let ciphertext = s.json(&format!("SELECT payload FROM posts WHERE id='{id}'"));
    assert!(!ciphertext.to_string().contains("Edited met-only schedule"));
    s.sql(&format!(
        "UPDATE posts SET scheduled_at=now()-interval '2 seconds' WHERE id='{id}'"
    ));
    assert_eq!(s.maintain()["scheduled_posts"], 1);
    let delivered = bob.get(&route).unwrap();
    assert_eq!(
        bob.read_post(&delivered).unwrap()["body"]["text"],
        "Edited met-only schedule"
    );
    assert!(alice
        .update_scheduled_post(id, &moved, Some("Too late"))
        .is_err());
    fail(carol.get(&route), "404");
}

#[test]
fn direct_chat_reset_defers_and_refreshes_the_schedule() {
    let s = System::new();
    let mut alice = s.user("alice", false);
    let mut bob = s.user("bobby", false);
    connect(&mut alice, &mut bob);
    alice.publish_device().unwrap();
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    let schedule = queue(&mut alice, &chat, "Private at delivery");
    bob.sync_chat(&chat).unwrap();
    alice.recover_chat(&chat).unwrap();
    due(&s, &schedule, 3);

    assert_eq!(s.maintain()["scheduled_messages"], 0);
    let waiting = alice.scheduled_messages(Some(&chat)).unwrap()["items"][0].clone();
    assert_eq!(waiting["status"], "waiting_for_sender");
    alice
        .prepare_message_schedule(&json!({
            "id":waiting["id"],"chat_id":chat,"revision":waiting["revision"]
        }))
        .unwrap();
    alice
        .commit_message_schedule(waiting["id"].as_str().unwrap())
        .unwrap();
    assert_eq!(s.maintain()["scheduled_messages"], 1);
    assert_eq!(texts(&mut bob, &chat), ["Private at delivery"]);
}

#[test]
fn group_admin_rate_change_applies_at_release() {
    let s = System::configured(|settings| settings.moderation.provider = "mock".into());
    let mut alice = s.user("alice", false);
    let mut bob = s.user("bobby", false);
    let mut carol = s.user("carol", false);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    alice.publish_device().unwrap();
    bob.publish_device().unwrap();
    carol.publish_device().unwrap();
    let chat = alice
        .create_group("Supper club", &[id(&bob.account), id(&carol.account)], None)
        .unwrap();
    let item = queue(&mut alice, &chat, "Later");
    let route = format!("/chats/{chat}/message-rate");
    fail(
        put(&mut bob, &route, json!({"messages_per_minute":1})),
        "admin_required",
    );
    put(&mut alice, &route, json!({"messages_per_minute":1})).unwrap();
    due(&s, &item, 2);
    assert_eq!(s.maintain()["scheduled_messages"], 0);
    assert_eq!(
        alice.scheduled_messages(Some(&chat)).unwrap()["items"][0]["status"],
        "scheduled"
    );
    put(&mut alice, &route, json!({"messages_per_minute":null})).unwrap();
    due(&s, &item, 120);
    assert_eq!(s.maintain()["scheduled_messages"], 1);
    assert_eq!(texts(&mut bob, &chat), ["Later"]);
}

#[test]
fn canceling_posts_does_not_restore_daily_scheduling_allowance() {
    let s = System::configured(|settings| settings.moderation.provider = "mock".into());
    let mut alice = s.user("alice", false);
    let at = (Utc::now() + Duration::hours(1)).to_rfc3339();
    for _ in 0..3 {
        let post = alice
            .post_payload_with_schedule(
                json!({"text":"A post to cancel"}),
                "public",
                None,
                None,
                Some(&at),
            )
            .unwrap();
        alice
            .cancel_scheduled_post(post["id"].as_str().unwrap())
            .unwrap();
    }
    fail(
        alice.post_payload_with_schedule(
            json!({"text":"Over the scheduling allowance"}),
            "public",
            None,
            None,
            Some(&at),
        ),
        "scheduled_post_limit",
    );
}
