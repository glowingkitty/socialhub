//! Everyone in a chat reads the same message (docs/specs/chat-same-message.md): a
//! changed app can't show different people different things, and an epoch has one key for all.
//! Synthetic local accounts only.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{
    canonical, chat_messages::MessageAction, copies, crypto, encoded, franking, uid,
};

const YES: &str = "Meet at the north gate";
const NO: &str = "Meet at the south gate";

/// A chat of three. `reader` reads only the archive, like a new or long absent device.
struct Group {
    sender: Sdk,
    member: Sdk,
    reader: Sdk,
    chat: String,
}
fn group(s: &System) -> Group {
    let mut g = new_group(s);
    g.member.sync_chat(&g.chat).unwrap();
    g.reader.sync_chat(&g.chat).unwrap();
    g.reader.state["groups"][&g.chat] = Value::Null;
    g
}
/// The same before the others opened it: they have read no archive key yet.
fn new_group(s: &System) -> Group {
    let mut sender = s.user("om_sender", true);
    let mut member = s.user("om_member", true);
    let mut reader = s.user("om_reader", true);
    for other in [&mut member, &mut reader] {
        connect(&mut sender, other);
        other.publish_device().unwrap();
    }
    let chat = sender
        .create_chat(&[id(&member.account), id(&reader.account)])
        .unwrap();
    Group {
        sender,
        member,
        reader,
        chat,
    }
}

/// Whose commitment a changed app signs.
#[derive(Clone, Copy, Debug)]
enum Commits {
    Live,
    Archived,
    Nothing,
}
/// What a changed app could send: one body for the devices in the chat, another in the archive.
fn send(c: &mut Sdk, chat: &str, live: &[u8], archived: &[u8], commitment: Option<&str>) -> String {
    c.sync_chat(chat).unwrap();
    let info = c.get(&format!("/chats/{chat}")).unwrap();
    let sent = c
        .mls(
            "send",
            Some(&c.state["groups"][chat]),
            json!({"plaintext":encoded(live)}),
        )
        .unwrap();
    let message = uid();
    let epoch = info["epoch_id"].as_str().unwrap();
    let key = c.archive_key(chat, epoch).unwrap();
    let context = json!({"purpose":"chat-archive-message","conversation_id":chat,"message_id":message,"epoch_id":epoch,"sender_id":c.account["id"]});
    let archive = crypto(
        json!({"key":key,"plaintext":encoded(archived),"context":context}),
        "seal",
    )
    .unwrap();
    let mut packet = c
        .chat_message(
            chat,
            "application",
            &sent["message"],
            Some(&info["epoch_id"]),
            Some(&archive),
            None,
            None,
        )
        .unwrap();
    packet["message"]["message_id"] = json!(message);
    if let Some(commitment) = commitment {
        packet["message"]["commitment"] = json!(commitment);
    }
    packet["signature"] = c.sign(&packet["message"], false).unwrap();
    c.post_json(
        &format!("/chats/{chat}/messages"),
        json!({"expected_sequence":info["sequence"],"packet":packet}),
    )
    .unwrap();
    c.state["groups"][chat] = sent["state"].clone();
    message
}
fn send_two(c: &mut Sdk, chat: &str, live: &Value, archived: &Value, commits: Commits) -> String {
    let me = id(&c.account);
    let (live, of_live) = franking::seal(live, chat, &me).unwrap();
    let (archived, of_archived) = franking::seal(archived, chat, &me).unwrap();
    let (live, archived, commitment) = match commits {
        Commits::Live => (live, archived, Some(of_live)),
        Commits::Archived => (live, archived, Some(of_archived)),
        Commits::Nothing => (
            franking::without_key(&live),
            franking::without_key(&archived),
            None,
        ),
    };
    send(
        c,
        chat,
        &canonical(&live).unwrap(),
        &canonical(&archived).unwrap(),
        commitment.as_deref(),
    )
}
fn row(c: &Sdk, chat: &str, message: &str) -> Value {
    c.local_chat_history(chat)
        .as_array()
        .unwrap()
        .iter()
        .find(|m| m["id"] == message)
        .cloned()
        .unwrap_or_default()
}

#[test]
fn a_member_who_can_compare_gets_a_notice_and_nobody_the_hidden_text() {
    let s = System::new();
    let mut g = group(&s);
    for commits in [Commits::Live, Commits::Archived, Commits::Nothing] {
        let sent = send_two(
            &mut g.sender,
            &g.chat,
            &json!({"text":YES}),
            &json!({"text":NO}),
            commits,
        );
        g.member.sync_chat(&g.chat).unwrap();
        let seen = row(&g.member, &g.chat, &sent);
        assert!(copies::is_notice(&seen["body"]), "{commits:?}: {seen}");
        assert!(seen["body"]["text"]
            .as_str()
            .unwrap()
            .starts_with("This message can't be shown"));
        assert_eq!(seen["deleted"], true);
        // Reading the archive later doesn't put one of the two texts in its place.
        g.member.history(&g.chat).unwrap();
        assert!(copies::is_notice(&row(&g.member, &g.chat, &sent)["body"]));
        // Who has only the archive gets the notice as soon as the signed commitment tells.
        g.reader.history(&g.chat).unwrap();
        let archived = row(&g.reader, &g.chat, &sent)["body"].clone();
        match commits {
            Commits::Live => assert!(copies::is_notice(&archived), "{archived}"),
            _ => assert_eq!(archived["text"], NO),
        }
    }
    // The chat goes on for everyone, and honest messages are the same for all.
    let good = id(&g.sender.send_chat(&g.chat, YES).unwrap());
    g.member.sync_chat(&g.chat).unwrap();
    g.reader.history(&g.chat).unwrap();
    for c in [&g.member, &g.reader] {
        assert_eq!(row(c, &g.chat, &good)["body"], json!({"text":YES}));
    }
}

#[test]
fn what_cannot_be_read_is_a_notice_and_never_stops_the_chat() {
    let s = System::new();
    let mut g = group(&s);
    let me = id(&g.sender.account);
    let (body, commitment) = franking::seal(&json!({"text":YES}), &g.chat, &me).unwrap();
    let good = canonical(&body).unwrap();
    let live = send(&mut g.sender, &g.chat, b"no json", &good, Some(&commitment));
    let archive = send(&mut g.sender, &g.chat, &good, b"no json", Some(&commitment));
    let after = id(&g.sender.send_chat(&g.chat, "Still here").unwrap());
    g.member.sync_chat(&g.chat).unwrap();
    assert!(copies::is_notice(&row(&g.member, &g.chat, &live)["body"]));
    assert!(copies::is_notice(
        &row(&g.member, &g.chat, &archive)["body"]
    ));
    assert_eq!(
        row(&g.member, &g.chat, &after)["body"]["text"],
        "Still here"
    );
    g.reader.history(&g.chat).unwrap();
    assert!(copies::is_notice(
        &row(&g.reader, &g.chat, &archive)["body"]
    ));
    assert_eq!(
        row(&g.reader, &g.chat, &after)["body"]["text"],
        "Still here"
    );
}

#[test]
fn edits_reactions_and_deletions_that_differ_change_nothing() {
    let s = System::new();
    let mut g = group(&s);
    let first = id(&g.sender.send_chat(&g.chat, YES).unwrap());
    g.member.sync_chat(&g.chat).unwrap();
    let harmless = json!({"control":{"kind":"react","message":first,"emoji":"👍","active":true}});
    for control in [
        json!({"kind":"edit","message":first,"text":NO}),
        json!({"kind":"delete","message":first}),
        json!({"kind":"react","message":first,"emoji":"❤️","active":true}),
        json!({"kind":"pin","message":first,"pinned":true}),
    ] {
        let sent = send_two(
            &mut g.sender,
            &g.chat,
            &json!({"control":control}),
            &harmless,
            Commits::Live,
        );
        for c in [&mut g.member, &mut g.reader] {
            c.sync_chat(&g.chat).unwrap();
            c.history(&g.chat).unwrap();
            assert!(
                copies::is_notice(&row(c, &g.chat, &sent)["body"]),
                "{control}"
            );
            let target = row(c, &g.chat, &first);
            assert_eq!(target["body"]["text"], YES, "{control}");
            assert_eq!(target["reactions"], json!([]), "{control}");
            assert!(target["deleted"].is_null() && target["pinned_at"].is_null());
        }
    }
    // Honest ones work for both, however they read them.
    g.sender
        .message_action(
            &g.chat,
            MessageAction::Edit {
                message: first.clone(),
                text: NO.into(),
            },
        )
        .unwrap();
    for c in [&mut g.member, &mut g.reader] {
        c.sync_chat(&g.chat).unwrap();
        c.history(&g.chat).unwrap();
        assert_eq!(row(c, &g.chat, &first)["body"]["text"], NO);
    }
}

fn grant(s: &System, chat: &str, who: &str) -> Value {
    s.json(&format!("SELECT jsonb_build_object('epoch',g.epoch_id,'packet',g.packet,'manifest',e.manifest) FROM archive_grants g JOIN chat_epochs e ON e.id=g.epoch_id WHERE e.conversation_id='{chat}' AND g.recipient_id='{who}' ORDER BY e.created_at DESC LIMIT 1"))
}
fn set_grant(s: &System, epoch: &str, who: &str, packet: &Value) {
    s.sql(&format!("UPDATE archive_grants SET packet='{packet}'::jsonb WHERE epoch_id='{epoch}' AND recipient_id='{who}'"));
}

#[test]
fn a_message_read_before_its_archive_key_is_compared_later() {
    let s = System::new();
    let mut g = new_group(&s);
    let who = id(&g.member.account);
    let held = grant(&s, &g.chat, &who);
    let epoch = held["epoch"].as_str().unwrap();
    // The key can't be read for now.
    let mut broken = held["packet"].clone();
    broken["signature"] = json!(encoded([0u8; 64]));
    set_grant(&s, epoch, &who, &broken);
    let honest = id(&g.sender.send_chat(&g.chat, "Good morning").unwrap());
    let differs = send_two(
        &mut g.sender,
        &g.chat,
        &json!({"text":YES}),
        &json!({"text":NO}),
        Commits::Live,
    );
    g.member.sync_chat(&g.chat).unwrap();
    assert_eq!(row(&g.member, &g.chat, &differs)["body"]["text"], YES);
    set_grant(&s, epoch, &who, &held["packet"]);
    g.member.sync_chat(&g.chat).unwrap();
    assert!(copies::is_notice(
        &row(&g.member, &g.chat, &differs)["body"]
    ));
    assert_eq!(
        row(&g.member, &g.chat, &honest)["body"]["text"],
        "Good morning"
    );
    assert!(g.member.state["copy_checks"][&g.chat].is_null());
}

#[test]
fn an_epoch_has_one_key_for_everyone() {
    let s = System::new();
    let g = new_group(&s);
    let Group {
        mut sender,
        mut member,
        chat,
        ..
    } = g;
    let who = id(&member.account);
    let held = grant(&s, &chat, &who);
    let epoch = held["epoch"].as_str().unwrap().to_owned();
    assert_eq!(
        held["manifest"]["message"]["key_check"]
            .as_str()
            .unwrap()
            .len(),
        64
    );
    // Another key for one member, properly signed by the epoch's author.
    let other = encoded([7u8; 32]);
    let person = sender.person(&who).unwrap();
    let wrong = sender
        .grant_packet(
            &json!(other),
            &person,
            held["packet"]["message"]["context"].clone(),
        )
        .unwrap();
    set_grant(&s, &epoch, &who, &wrong);
    fail(member.archive_key(&chat, &epoch), "wrong_grant");
    // An epoch from before the check is still read.
    let mut old = held["manifest"]["message"].clone();
    old.as_object_mut().unwrap().remove("key_check");
    let old = json!({"message":old,"signature":sender.sign(&old, false).unwrap()});
    let stored = held["manifest"].clone();
    let manifest = |m: &Value| {
        s.sql(&format!(
            "UPDATE chat_epochs SET manifest='{m}'::jsonb WHERE id='{epoch}'"
        ));
    };
    manifest(&old);
    set_grant(&s, &epoch, &who, &held["packet"]);
    let key = member.archive_key(&chat, &epoch).unwrap();
    assert!(key.is_string());
    manifest(&stored);
}

#[test]
fn a_notice_can_be_reported_and_goes_to_a_person() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut g = group(&s);
    let sent = send_two(
        &mut g.sender,
        &g.chat,
        &json!({"text":YES}),
        &json!({"text":NO}),
        Commits::Archived,
    );
    g.member.sync_chat(&g.chat).unwrap();
    let r = g
        .member
        .report_message(
            "message",
            &sent,
            "other",
            "",
            json!({"chat_id":g.chat,"text":""}),
        )
        .unwrap();
    assert_eq!(r["result"], "review", "{r}");
    let kept = s.json(&format!(
        "SELECT to_jsonb(r) FROM reports r WHERE target_id='{sent}'"
    ));
    assert_eq!(kept["verified"], false);
    assert_eq!(kept["evidence"]["copies_differ"], true);
    assert_eq!(s.count("SELECT count(*) FROM strikes"), 0);
}

/// A real second device of a member: the same answer as on the first one, for what it reads from
/// the archive and, once it is in the chat, for what it receives itself.
#[test]
fn a_second_device_shows_the_same_as_the_first() {
    let s = System::new();
    let mut g = group(&s);
    let (yes, no) = (json!({"text":YES}), json!({"text":NO}));
    let before = send_two(&mut g.sender, &g.chat, &yes, &no, Commits::Live);
    let honest = id(&g.sender.send_chat(&g.chat, "Good morning").unwrap());
    g.member.sync_chat(&g.chat).unwrap();

    let mut second = s.client();
    let pairing = second.start_pairing().unwrap();
    let fragment = pairing.url.split_once('#').unwrap().1.to_owned();
    let link: std::collections::BTreeMap<String, String> =
        url::form_urlencoded::parse(fragment.as_bytes())
            .into_owned()
            .collect();
    g.member
        .approve_pairing(&pairing.id, &link["receiving_public_key"])
        .unwrap();
    let approval = second.poll_pairing(&pairing).unwrap().unwrap();
    second
        .finish_pairing(&pairing, &approval, "local device password 2026")
        .unwrap();
    second.publish_device().unwrap();
    second.history(&g.chat).unwrap();
    for c in [&g.member, &second] {
        assert!(copies::is_notice(&row(c, &g.chat, &before)["body"]));
        assert_eq!(row(c, &g.chat, &honest)["body"]["text"], "Good morning");
    }

    second.enrol_pending(&[g.chat.clone()]).unwrap();
    g.member.maintain_group(&g.chat).unwrap();
    assert_eq!(second.sync_chat(&g.chat).unwrap()["live_state"], "ready");
    for commits in [Commits::Live, Commits::Archived, Commits::Nothing] {
        let after = send_two(&mut g.sender, &g.chat, &yes, &no, commits);
        for c in [&mut g.member, &mut second] {
            c.sync_chat(&g.chat).unwrap();
            let seen = row(c, &g.chat, &after);
            assert!(copies::is_notice(&seen["body"]), "{commits:?}: {seen}");
        }
    }
}

/// A community channel, and its history handed to someone new by another member.
#[test]
fn community_members_and_their_handed_over_history_hold_to_it_too() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut owner = s.user("om_owner", true);
    owner.publish_device().unwrap();
    let community = owner.community_create("Bike kitchen", None).unwrap();
    let chat = owner
        .create_community_channel(&community, "General", &[])
        .unwrap();
    let join = |owner: &mut Sdk, name: &str| {
        let mut c = s.user(name, false);
        c.publish_device().unwrap();
        c.community_join(&community, &[]).unwrap();
        owner.maintain_group(&chat).unwrap();
        c.sync_chat(&chat).unwrap();
        c
    };
    let mut holder = join(&mut owner, "om_holder");
    let honest = id(&owner.send_chat(&chat, "Good morning").unwrap());
    let (yes, no) = (json!({"text":YES}), json!({"text":NO}));
    let differs = send_two(&mut owner, &chat, &yes, &no, Commits::Live);
    holder.sync_chat(&chat).unwrap();
    assert!(copies::is_notice(&row(&holder, &chat, &differs)["body"]));
    // It isn't kept for handing over. An app that hands it over anyway changes nothing.
    assert!(holder.state["community_records"][&chat][&differs].is_null());
    let mut record = holder.state["community_records"][&chat][&honest].clone();
    assert!(record.is_object());
    record["packet"] = s.json(&format!(
        "SELECT packet FROM chat_messages WHERE id='{differs}'"
    ));
    holder.state["community_records"][&chat][&differs] = record;

    let mut newcomer = join(&mut owner, "om_newcomer");
    assert_eq!(newcomer.community_history_sync().unwrap()["keys"], 1);
    assert_eq!(holder.community_history_serve().unwrap()["served"], 1);
    assert_eq!(newcomer.community_history_sync().unwrap()["imported"], 2);
    assert_eq!(
        row(&newcomer, &chat, &honest)["body"]["text"],
        "Good morning"
    );
    assert!(copies::is_notice(&row(&newcomer, &chat, &differs)["body"]));
}
