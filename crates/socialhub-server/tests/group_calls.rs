//! Group calls (docs/specs/calls.md "Group calls") against the real server: a mesh of the members'
//! devices. Any member may start or join (no "met in person" rule), the seats (video and total),
//! "join audio only" when video is full, one running call per group, signals addressed to one
//! device and still sealed, relay for members who haven't met, the last one out ending the call,
//! removed members dropping out, the post-quantum flag following the group's suite, and the group
//! history line.
mod common;
use common::*;
use serde_json::{json, Value};

const TURN_SECRET: &str = "test-turn-secret";

/// TURN configured (members who haven't met are relayed); small seats so a few users fill them.
fn system(video_seats: usize, seats: usize) -> System {
    System::configured(|s| {
        s.turn_secret = Some(TURN_SECRET.into());
        s.calls.turn_urls = vec!["turn:127.0.0.1:3478?transport=udp".into()];
        s.limits.calls.group_video = video_seats;
        s.limits.calls.group_audio = seats;
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        // Group names go through the moderation check (as in group_chats.rs).
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
    })
}

/// Alice (the group's creator) is connected in person to everyone; the others only share the
/// group, so they never met each other.
fn group(s: &System, adapter: &str, names: &[&str]) -> (Vec<Sdk>, String) {
    let mut alice = s.user_adapter("alice", false, adapter);
    alice.publish_device().unwrap();
    let mut members = vec![];
    for name in names {
        let mut c = s.user_adapter(name, false, adapter);
        connect(&mut alice, &mut c);
        c.publish_device().unwrap();
        members.push(c);
    }
    let ids: Vec<String> = members.iter().map(|m| id(&m.account)).collect();
    let chat = alice.create_group("Climbing", &ids, None).unwrap();
    for m in members.iter_mut() {
        m.sync_chat(&chat).unwrap();
    }
    members.insert(0, alice);
    (members, chat)
}

fn poll(c: &mut Sdk) -> (Vec<Value>, Vec<Value>) {
    let r = c.call_poll(0, 0).unwrap();
    assert_eq!(r["dropped"], 0, "{r}");
    (
        r["signals"].as_array().unwrap().clone(),
        r["calls"].as_array().unwrap().clone(),
    )
}
fn accounts(call: &Value) -> Vec<String> {
    call["participants"]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| field(p, "account_id"))
        .collect()
}

#[test]
fn any_member_starts_a_group_call_and_members_join_within_the_seats() {
    let s = system(3, 4);
    let (mut people, chat) = group(&s, "openmls-pq", &["bobby", "carol", "david", "erika"]);
    let ids: Vec<String> = people.iter().map(|p| id(&p.account)).collect();

    // Bob (never met Carol, David or Erika) starts a video call: no "met in person" rule.
    let started = people[1].call_start(&chat, "video").unwrap();
    let call = field(&started, "id");
    let epoch = field(&started, "epoch_id");
    assert_eq!(started["kind"], "group");
    assert_eq!(started["transport"], "mesh");
    assert_eq!(started["post_quantum"], true);
    assert_eq!(started["video_seats"], 3);
    assert_eq!(started["max_participants"], 4);
    assert_eq!(accounts(&started), [ids[1].clone()]);
    // Bob met only Alice: the others are reached through the relay.
    assert_eq!(started["direct"], json!([ids[0]]));
    assert_eq!(started["relay_required"], true);
    assert!(started["ice_servers"]
        .as_array()
        .unwrap()
        .iter()
        .any(|s| s["username"].is_string()));
    let bob_p = field(&started, "participant");

    // Everyone else sees it ringing.
    for p in [0, 2, 3, 4] {
        let (_, calls) = poll(&mut people[p]);
        assert_eq!(calls.len(), 1, "member {p}");
        assert_eq!(calls[0]["kind"], "group");
        assert_eq!(calls[0]["state"], "ringing");
        assert_eq!(calls[0]["joined"], false);
        assert_eq!(calls[0]["epoch_id"], json!(epoch));
    }
    // A second call in the same group is refused with the running call's id.
    let again = people[2]
        .call_start(&chat, "audio")
        .unwrap_err()
        .to_string();
    assert!(again.contains("group_call_running"), "{again}");

    // Alice and Carol join with video: three video senders, the seats for video are full.
    let alice_p = people[0].call_participant();
    let joined = people[0].call_join(&call, &alice_p, "video").unwrap();
    assert_eq!(joined["joined"], true);
    assert_eq!(joined["post_quantum"], true);
    let carol_p = people[2].call_participant();
    people[2].call_join(&call, &carol_p, "video").unwrap();
    // David wants video too: full for video, audio only still fits.
    let david_p = people[3].call_participant();
    let full = people[3]
        .call_join(&call, &david_p, "video")
        .unwrap_err()
        .to_string();
    assert!(full.contains("video_full"), "{full}");
    let joined = people[3].call_join(&call, &david_p, "audio").unwrap();
    assert_eq!(accounts(&joined).len(), 4);
    let videos = joined["participants"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|p| p["video"] == true)
        .count();
    assert_eq!(videos, 3);
    // Four seats in all: Erika can't join any more.
    let erika_p = people[4].call_participant();
    let full = people[4]
        .call_join(&call, &erika_p, "audio")
        .unwrap_err()
        .to_string();
    assert!(full.contains("call_full"), "{full}");
    // Carol turns her camera off: her video seat frees up and David may take it.
    people[2].call_join(&call, &carol_p, "audio").unwrap();
    people[3].call_join(&call, &david_p, "video").unwrap();
    // Checking in again with the same seat always works.
    people[3].call_join(&call, &david_p, "video").unwrap();

    // An offer for one device goes to that account only, sealed.
    const SDP: &str = "v=0\r\na=fingerprint:sha-256 AA:BB\r\na=ice-ufrag:x\r\n";
    people[0]
        .call_signal_to(
            &chat,
            &call,
            &epoch,
            &json!({"kind":"offer","from":alice_p,"to":bob_p,"sdp":SDP}),
            Some(&ids[1]),
        )
        .unwrap();
    let (got, _) = poll(&mut people[1]);
    assert!(got.iter().any(|g| g["signal"]["sdp"] == SDP));
    let (got, _) = poll(&mut people[2]);
    assert!(
        !got.iter().any(|g| g["signal"]["kind"] == "offer"),
        "Carol never gets Bob's offer"
    );
    // A join announcement goes to everyone.
    people[2]
        .call_signal(&chat, &call, &epoch, &json!({"kind":"join","from":carol_p}))
        .unwrap();
    let (got, _) = poll(&mut people[4]);
    assert!(got
        .iter()
        .any(|g| g["signal"]["kind"] == "join" && g["sender_id"] == json!(ids[2])));
    // Signals can't be addressed to someone outside the group.
    let outsider = s.user_adapter("zelda", false, "openmls-pq");
    let wrong = people[0]
        .call_signal_to(
            &chat,
            &call,
            &epoch,
            &json!({"kind":"hello","from":alice_p}),
            Some(&id(&outsider.account)),
        )
        .unwrap_err()
        .to_string();
    assert!(wrong.contains("not_a_member"), "{wrong}");
    let kept = s
        .json("SELECT coalesce(json_agg(g),'[]'::json) FROM call_signals g")
        .to_string()
        + &s.json("SELECT coalesce(json_agg(p),'[]'::json) FROM call_participants p")
            .to_string();
    for marker in ["v=0", "a=fingerprint", "ice-ufrag"] {
        assert!(!kept.contains(marker), "server stored {marker}");
    }

    // Keys for every participant; the security code is the same for everyone with the same
    // fingerprints in any order.
    let everyone = vec![
        alice_p.clone(),
        bob_p.clone(),
        carol_p.clone(),
        david_p.clone(),
    ];
    let fingerprints = vec![
        "AA:01".to_owned(),
        "BB:02".to_owned(),
        "CC:03".to_owned(),
        "DD:04".to_owned(),
    ];
    let mut reversed = fingerprints.clone();
    reversed.reverse();
    let k0 = people[0]
        .call_keys(&chat, &call, &epoch, &everyone, Some(&fingerprints))
        .unwrap();
    let k3 = people[3]
        .call_keys(&chat, &call, &epoch, &everyone, Some(&reversed))
        .unwrap();
    assert_eq!(k0["media"], k3["media"]);
    assert_eq!(k0["code"], k3["code"]);
    assert_eq!(k0["post_quantum"], true);

    // Leaving: the call runs on while anyone is in it; the last one out ends it.
    for p in [1, 2, 3] {
        let left = people[p].call_leave(&call).unwrap();
        assert_eq!(left["ended"], false);
    }
    let (_, calls) = poll(&mut people[4]);
    assert_eq!(accounts(&calls[0]), [ids[0].clone()]);
    let left = people[0].call_leave(&call).unwrap();
    assert_eq!(left["ended"], true);
    assert_eq!(left["answered"], true);
    assert_eq!(left["reason"], "completed");
    let (_, calls) = poll(&mut people[4]);
    assert!(calls.is_empty());
    let gone = people[4]
        .call_join(&call, &erika_p, "audio")
        .unwrap_err()
        .to_string();
    assert!(gone.contains("call_ended"), "{gone}");

    // The history line says it was a group call; every member reads it.
    people[0]
        .call_record(&chat, &call, "video", "completed", 252)
        .unwrap();
    let history = people[4].history(&chat).unwrap();
    let line = history
        .as_array()
        .unwrap()
        .iter()
        .find(|m| m["body"]["call"].is_object())
        .unwrap();
    assert_eq!(line["body"]["text"], "Group video call · 4 min 12 s");
    assert_eq!(line["body"]["call"]["group"], true);

    // A new call can start now.
    people[2].call_start(&chat, "audio").unwrap();
}

#[test]
fn outsiders_and_removed_members_are_out_and_a_lonely_call_ends_missed() {
    let s = system(3, 6);
    let (mut people, chat) = group(&s, "openmls-pq", &["bobby", "carol"]);
    let ids: Vec<String> = people.iter().map(|p| id(&p.account)).collect();
    let started = people[0].call_start(&chat, "audio").unwrap();
    let call = field(&started, "id");
    // Alice met both in person: direct connections allowed.
    assert_eq!(started["relay_required"], false);

    // Someone outside the group can't see or join it.
    let mut zelda = s.user_adapter("zelda", false, "openmls-pq");
    let z = zelda.call_participant();
    assert!(zelda.call_join(&call, &z, "audio").is_err());
    assert!(poll(&mut zelda).1.is_empty());
    // A participant id must name the joining account.
    let fake = format!("{}:abcd1234", ids[2]);
    let wrong = people[1]
        .call_join(&call, &fake, "audio")
        .unwrap_err()
        .to_string();
    assert!(wrong.contains("invalid_participant"), "{wrong}");

    // Carol joins, then is removed from the group: she drops out of the call at once.
    let carol_p = people[2].call_participant();
    people[2].call_join(&call, &carol_p, "audio").unwrap();
    assert_eq!(accounts(&poll(&mut people[1]).1[0]).len(), 2);
    people[0].group_remove(&chat, &ids[2]).unwrap();
    assert_eq!(accounts(&poll(&mut people[1]).1[0]), [ids[0].clone()]);
    assert!(people[2].call_join(&call, &carol_p, "audio").is_err());

    // Alice's device goes away without leaving: after the check-in time the call ends.
    s.sql(&format!(
        "UPDATE call_participants SET seen_at = now() - interval '5 minutes' WHERE call_id='{call}'"
    ));
    let maintained = s.maintain();
    assert_eq!(maintained["calls"]["ended_group_calls"], 1, "{maintained}");
    let reason = s.json(&format!(
        "SELECT to_json(end_reason) FROM calls WHERE id='{call}'"
    ));
    // Carol had joined before she was removed, so the call counts as answered.
    assert_eq!(reason, "completed");

    // A call nobody joins ends missed when its starter leaves.
    let started = people[1].call_start(&chat, "audio").unwrap();
    let left = people[1].call_leave(&field(&started, "id")).unwrap();
    assert_eq!(left["ended"], true);
    assert_eq!(left["answered"], false);
    assert_eq!(left["reason"], "missed");
}

#[test]
fn a_classical_group_still_calls_but_is_not_post_quantum() {
    let s = system(3, 6);
    let (mut people, chat) = group(&s, "openmls", &["bobby"]);
    let started = people[0].call_start(&chat, "audio").unwrap();
    let call = field(&started, "id");
    let epoch = field(&started, "epoch_id");
    assert_eq!(started["post_quantum"], false);
    let bob_p = people[1].call_participant();
    let joined = people[1].call_join(&call, &bob_p, "audio").unwrap();
    assert_eq!(joined["post_quantum"], false);
    let me = field(&started, "participant");
    let keys = people[1]
        .call_keys(&chat, &call, &epoch, &[me, bob_p], None)
        .unwrap();
    assert_eq!(keys["post_quantum"], false);
    assert_eq!(keys["media"].as_object().unwrap().len(), 2);
}
