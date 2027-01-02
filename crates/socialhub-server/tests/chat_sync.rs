//! History consistency across two people and several devices each (docs/specs/chat-history.md
//! "Consistency"), through the bridge ops the Apple and web apps call: mixed history, a device
//! that stayed online, one that was offline, one added later and a cold restart must all hold the
//! same messages in the same order, reachable page by page down to the first one, with media.
//! All content is generated here.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;
use std::collections::BTreeMap;

fn system(early: bool) -> System {
    System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        // Whole histories are written in one go; a fast machine ran into the limit per minute (1 Jan 2027).
        s.limits.account.messages = socialhub_server::limits::Window::default();
        s.chat_relay_early_delete = early;
        // Long histories are seeded in one go: a fast machine would hit the per-minute limit.
        s.limits.account.messages = socialhub_server::limits::Window::new(None, None, None);
    })
}

fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    core.call(op, &args, None)
        .unwrap_or_else(|e| panic!("{op}: {e:#}"))
}

/// A core that reports itself as the iPhone app, like the app does at launch (without it a
/// device counts as unknown, which is treated like a browser).
fn iphone(s: &System) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    ok(&mut core, "device_platform", json!({"platform":"iphone"}));
    core
}

fn account(s: &System, name: &str) -> AppleCore {
    let mut core = iphone(s);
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

fn account_id(core: &mut AppleCore) -> String {
    ok(core, "status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned()
}

/// `peer` scans `owner`'s code, `owner` accepts; returns `peer`'s account id.
fn connect(owner: &mut AppleCore, peer: &mut AppleCore) -> String {
    let code = ok(owner, "connection_code", json!({}));
    ok(peer, "connection_scan", json!({"token":code["token"]}));
    let requests = ok(owner, "connection_requests", json!({}));
    let request = requests
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["direction"] == "incoming")
        .unwrap()
        .clone();
    ok(owner, "connection_accept", json!({"id":request["id"]}));
    ok(peer, "peer_cards_sync", json!({}));
    account_id(peer)
}

/// A new device of `phone`'s account, paired by QR.
fn pair(s: &System, phone: &mut AppleCore) -> AppleCore {
    let mut device = iphone(s);
    let started = ok(&mut device, "pairing_start", json!({}));
    let url = started["url"].as_str().unwrap();
    let fragment = url.split_once('#').unwrap().1;
    let field = |name: &str| -> String {
        fragment
            .split('&')
            .find_map(|kv| kv.strip_prefix(&format!("{name}=")))
            .unwrap()
            .replace("%3A", ":")
    };
    let link =
        json!({"pair_id":field("pair_id"),"receiving_public_key":field("receiving_public_key")});
    ok(phone, "pairing_approve", link);
    assert_eq!(ok(&mut device, "pairing_poll", json!({}))["approved"], true);
    ok(
        &mut device,
        "pairing_finish",
        json!({"password":"second device password 2026 long enough"}),
    );
    device
}

/// Ari and Bo with a 1:1 chat; returns (ari, bo, chat).
fn pair_of_friends(s: &System, tag: &str) -> (AppleCore, AppleCore, String) {
    let mut ari = account(s, &format!("ari_{tag}"));
    let mut bo = account(s, &format!("bo_{tag}"));
    let bo_id = connect(&mut ari, &mut bo);
    let chat = ok(&mut ari, "chat_create", json!({"peer_id":bo_id}))["id"]
        .as_str()
        .unwrap()
        .to_owned();
    (ari, bo, chat)
}

fn send(core: &mut AppleCore, chat: &str, text: &str) -> String {
    ok(core, "chat_send", json!({"id":chat,"text":text}))["id"]
        .as_str()
        .unwrap()
        .to_owned()
}

const PAGE: usize = 40;

/// One chat refresh as the open chat does it: newest page, one server page at a time.
fn refresh(core: &mut AppleCore, chat: &str) {
    ok(core, "chat_messages", json!({"id":chat,"limit":PAGE}));
}

/// Refresh until the device stops learning anything; returns how many refreshes it took.
fn catch_up(core: &mut AppleCore, chat: &str) -> usize {
    let (mut last, mut still, mut rounds) = (Vec::new(), 0, 0);
    while still < 3 {
        refresh(core, chat);
        let now = paged(core, chat);
        still = if now == last { still + 1 } else { 0 };
        last = now;
        rounds += 1;
        assert!(rounds < 400, "never settled");
    }
    rounds - 3
}

/// A new device joins the chat as in the apps: it offers key packages, a device already in the
/// chat adds it on its next upkeep, and it takes the welcome with its next refresh.
fn enrol(new: &mut AppleCore, old: &mut AppleCore, chat: &str) {
    ok(new, "chats_enrol", json!({"ids":[chat]}));
    ok(old, "group_maintain", json!({"id":chat,"limit":40}));
    refresh(new, chat);
}

/// What a row shows, for comparing devices.
fn shown(row: &Value) -> String {
    let media: Vec<&str> = row["media"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|m| m["kind"].as_str())
        .collect();
    format!(
        "{} {} {:?} {:?} {} edited={} {}",
        row["id"].as_str().unwrap(),
        row["sender_id"].as_str().unwrap_or(""),
        row["text"].as_str().unwrap_or(""),
        media,
        row["call"]["outcome"].as_str().unwrap_or(""),
        !row["edited_at"].is_null(),
        row["message_summary"]["text"].as_str().unwrap_or(""),
    )
}

/// The whole local history, read as the chat scrolls up: pages of 40, each before the last.
fn paged(core: &mut AppleCore, chat: &str) -> Vec<String> {
    let mut all: Vec<Value> = Vec::new();
    let mut before = Value::Null;
    loop {
        let mut args = json!({"id":chat,"local":true,"limit":PAGE});
        if !before.is_null() {
            args["before"] = before.clone();
        }
        let page = ok(core, "chat_messages", args);
        let page = page.as_array().unwrap();
        if page.is_empty() {
            break;
        }
        before = page[0]["id"].clone();
        all.splice(0..0, page.iter().cloned());
        assert!(all.len() < 5_000, "paging does not end");
    }
    all.iter().map(shown).collect()
}

/// Kill the app: a new core opened from the last committed journal record.
fn cold_start(s: &System, core: AppleCore) -> AppleCore {
    let mut record = None;
    while let Some(next) = core.take_journal() {
        record = Some(next);
    }
    let master = core.master().unwrap();
    let record = record.expect("journal record");
    drop(core);
    let mut again = AppleCore::new(&s.base).unwrap();
    again.restore(&record, &master).unwrap();
    again
}

fn upload(core: &mut AppleCore, chat: &str, bytes: &[u8], file: bool, mut item: Value) -> String {
    let mut args = json!({"chat":chat});
    if file {
        args["file"] = json!(true);
    }
    let begun = core
        .call("media_begin", &args, Some(bytes))
        .unwrap_or_else(|e| panic!("media_begin: {e:#}"));
    let handle = begun["handle"].as_str().unwrap().to_owned();
    // Photos carry a small preview, as the apps make it.
    if !file {
        core.call("media_preview", &json!({"handle":handle}), Some(bytes))
            .unwrap_or_else(|e| panic!("media_preview: {e:#}"));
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
    item["handle"] = json!(handle);
    let args = json!({"id":chat,"text":"","reply_to":null,"media":[item]});
    core.call("chat_send_media", &args, None)
        .unwrap_or_else(|e| panic!("chat_send_media {args}: {e:#}"))["id"]
        .as_str()
        .unwrap()
        .to_owned()
}

fn call_line(core: &mut AppleCore, chat: &str, n: usize, outcome: &str) {
    ok(
        core,
        "call_record",
        json!({"chat_id":chat,"call_id":uuid::Uuid::from_u128(n as u128 + 1).to_string(),
            "media":"audio","outcome":outcome,"seconds":if outcome == "completed" { 45 } else { 0 }}),
    );
}

/// Several days of both people writing: text, photos, a PDF, voice, calls (cancelled ones too),
/// edits and AI summaries. Returns the media messages.
fn seed(s: &System, a: &mut AppleCore, b: &mut AppleCore, chat: &str) -> Vec<String> {
    let mut png = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(96, 64, image::Rgb([54, 129, 122]))
        .write_to(&mut png, image::ImageFormat::Png)
        .unwrap();
    let png = png.into_inner();
    let mut audio = b"\x00\x00\x00\x1cftypM4A \x00\x00\x00\x00M4A mp42isom".to_vec();
    audio.extend((0..20_000u32).map(|i| (i.wrapping_mul(2_654_435_761) >> 13) as u8));
    let pdf = b"%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n".to_vec();
    let mut media = Vec::new();
    let mut n = 0;
    for day in 0..4 {
        for turn in 0..30 {
            let core: &mut AppleCore = if turn % 2 == 0 { a } else { b };
            // Each sender reads what arrived before answering, as an open chat does.
            refresh(core, chat);
            n += 1;
            match turn {
                3 => media.push(upload(
                    core,
                    chat,
                    &png,
                    false,
                    json!({"kind":"image","width":96,"height":64}),
                )),
                7 => media.push(upload(
                    core,
                    chat,
                    &pdf,
                    true,
                    json!({"kind":"file","mime":"application/pdf","filename":"Plan.pdf","pages":1}),
                )),
                11 => {
                    let voice = upload(
                        core,
                        chat,
                        &audio,
                        true,
                        json!({"kind":"audio","duration":4.0,
                        "waveform":vec![64; 64],"mime":"audio/mp4","filename":"Voice message.m4a"}),
                    );
                    ok(
                        core,
                        "message_summary_record",
                        json!({"chat_id":chat,"target":voice,
                        "part":"voice-0","text":format!("Summary of day {day}"),"model":"gemma-4-e2b"}),
                    );
                    media.push(voice);
                }
                13..=15 => call_line(core, chat, n, "cancelled"),
                17 => call_line(core, chat, n, "started"),
                18 => call_line(core, chat, n, "completed"),
                21 => {
                    let id = send(core, chat, &format!("day {day} typo"));
                    ok(
                        core,
                        "chat_message_action",
                        json!({"id":chat,"action":
                        {"kind":"edit","message":id,"text":format!("day {day} fixed")}}),
                    );
                }
                _ => {
                    send(core, chat, &format!("day {day} message {turn}"));
                }
            }
        }
        s.sql("UPDATE chat_messages SET created_at=created_at-interval '1 day'");
    }
    media
}

#[test]
fn every_device_of_both_people_holds_the_same_history() {
    let s = system(false);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "sync");
    // The history is seeded in one run: well past the free plan's daily message limit.
    s.sql("UPDATE accounts SET plan='pro'");
    send(&mut ari, &chat, "the very first message");
    refresh(&mut bo, &chat);
    // Second devices of both, added before the history: one stays online, one stays offline.
    let mut ari_mac = pair(&s, &mut ari);
    let mut bo_web = pair(&s, &mut bo);
    enrol(&mut ari_mac, &mut ari, &chat);
    enrol(&mut bo_web, &mut bo, &chat);

    let media = seed(&s, &mut ari, &mut bo, &chat);
    // A device added after all of it (the history comes from the account's archive or a phone).
    let mut ari_late = pair(&s, &mut ari);
    enrol(&mut ari_late, &mut ari, &chat);

    let mut devices: BTreeMap<&str, AppleCore> = BTreeMap::from([
        ("ari phone", ari),
        ("ari mac (was offline)", ari_mac),
        ("ari new device", ari_late),
        ("bo phone", bo),
        ("bo web (was offline)", bo_web),
    ]);
    for (name, core) in &mut devices {
        println!("{name}: {} refreshes to settle", catch_up(core, &chat));
    }
    let expected = paged(devices.get_mut("ari phone").unwrap(), &chat);
    assert!(expected.len() > 110, "seeded {}", expected.len());
    assert!(
        expected[0].contains("the very first message"),
        "{}",
        expected[0]
    );

    let mut failures = Vec::new();
    let names: Vec<&str> = devices.keys().copied().collect();
    for name in names {
        let core = devices.remove(name).unwrap();
        {
            let (state, mut core) = ("cold start", cold_start(&s, core));
            refresh(&mut core, &chat);
            // Switching away and back reads the newest page again: nothing may disappear.
            let got = paged(&mut core, &chat);
            let again = paged(&mut core, &chat);
            assert_eq!(got, again, "{name}: a second read differs");
            if got != expected {
                let missing: Vec<&String> = expected.iter().filter(|r| !got.contains(r)).collect();
                let extra: Vec<&String> = got.iter().filter(|r| !expected.contains(r)).collect();
                failures.push(format!(
                    "{name} ({state}): {} of {} rows; {} missing (first {:?}), {} unexpected (first {:?})",
                    got.len(), expected.len(), missing.len(), missing.first(), extra.len(), extra.first()
                ));
            }
            let lost = media
                .iter()
                .filter(|id| core.chat_media(&chat, id, 0, "full").is_err())
                .count();
            if lost > 0 {
                failures.push(format!(
                    "{name}: {lost} of {} media do not load",
                    media.len()
                ));
            }
        }
    }
    assert!(failures.is_empty(), "\n{}", failures.join("\n"));
}

/// Incoming rows this device has not read, as the apps count them.
fn unread(core: &mut AppleCore, chat: &str) -> usize {
    let me = account_id(core);
    let receipts = ok(core, "chat_receipts", json!({"id":chat}));
    let through = receipts["device_read_through"].as_u64().unwrap_or(0);
    let rows = ok(
        core,
        "chat_messages",
        json!({"id":chat,"local":true,"limit":200}),
    );
    rows.as_array()
        .unwrap()
        .iter()
        .filter(|row| row["sender_id"] != me.as_str() && row["sequence"].as_u64() > Some(through))
        .filter(|row| row["message_summary"].is_null() && row["call_summary"].is_null())
        .count()
}

fn latest(core: &mut AppleCore, chat: &str) -> u64 {
    let rows = ok(
        core,
        "chat_messages",
        json!({"id":chat,"local":true,"limit":1}),
    );
    rows[0]["sequence"].as_u64().unwrap()
}

/// When the chat list says one of the account's devices wrote a receipt.
fn own_receipt_at(core: &mut AppleCore, chat: &str) -> Value {
    let overview = ok(core, "chat_overview", json!({}));
    overview["chats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == chat)
        .unwrap()["own_receipt_at"]
        .clone()
}

/// Reading on one device reads the chat on the account's others, at once and after being
/// offline, with read receipts off (the default).
#[test]
fn reading_on_one_device_reads_it_on_the_others() {
    let s = system(false);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "read");
    send(&mut ari, &chat, "hello");
    refresh(&mut bo, &chat);
    let mut bo_mac = pair(&s, &mut bo);
    let mut bo_offline = pair(&s, &mut bo);
    enrol(&mut bo_mac, &mut bo, &chat);
    // Stays outside the chat's group: it reads the archive only.
    refresh(&mut bo_offline, &chat);
    for i in 0..3 {
        send(&mut ari, &chat, &format!("unread {i}"));
    }
    catch_up(&mut bo, &chat);
    catch_up(&mut bo_mac, &chat);
    assert!(unread(&mut bo_mac, &chat) >= 3);
    let before = own_receipt_at(&mut bo_mac, &chat);

    let through = latest(&mut bo, &chat);
    ok(
        &mut bo,
        "chat_mark_read",
        json!({"id":chat,"through":through}),
    );
    assert_ne!(
        own_receipt_at(&mut bo_mac, &chat),
        before,
        "the list must show it"
    );
    refresh(&mut bo_mac, &chat);
    assert_eq!(unread(&mut bo_mac, &chat), 0, "online device");
    catch_up(&mut bo_offline, &chat);
    assert_eq!(unread(&mut bo_offline, &chat), 0, "device that was offline");

    // Neither the other person nor their view of receipts changes while receipts are off.
    refresh(&mut ari, &chat);
    let seen = ok(&mut ari, "chat_receipts", json!({"id":chat}));
    assert!(seen["others"][0]["read"].is_null(), "{seen}");
}

/// Rows an open chat shows: no summary, no call line folded elsewhere.
fn visible(core: &mut AppleCore, chat: &str) -> Vec<Value> {
    let rows = ok(
        core,
        "chat_messages",
        json!({"id":chat,"local":true,"limit":200}),
    );
    rows.as_array()
        .unwrap()
        .iter()
        .filter(|row| row["message_summary"].is_null() && row["call_summary"].is_null())
        .cloned()
        .collect()
}

/// A summary is an update of its message, never a message: the other person's chat has the same
/// messages as before, the summary belongs to the voice message, a second one (first wins) is
/// not even sent, and nothing in it can notify.
#[test]
fn a_summary_updates_its_message_and_is_never_a_message() {
    let s = system(false);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "summary");
    send(&mut ari, &chat, "hello");
    let mut audio = b"\x00\x00\x00\x1cftypM4A \x00\x00\x00\x00M4A mp42isom".to_vec();
    audio.extend((0..6_000u32).map(|i| (i.wrapping_mul(2_654_435_761) >> 13) as u8));
    let voice = upload(
        &mut ari,
        &chat,
        &audio,
        true,
        json!({"kind":"audio","duration":4.0,"waveform":vec![64; 64],"mime":"audio/mp4",
            "filename":"Voice message.m4a"}),
    );
    refresh(&mut bo, &chat);
    let before = visible(&mut bo, &chat).len();
    let sent_before = s.count("SELECT count(*) FROM chat_messages");

    let record = |core: &mut AppleCore, text: &str, again: bool| {
        ok(
            core,
            "message_summary_record",
            json!({"chat_id":chat,"target":voice,"part":"voice-0","text":text,
                "model":"gemma-4-e2b","again":again}),
        )
    };
    record(&mut ari, "Ari summarises the voice message.", false);
    refresh(&mut bo, &chat);
    refresh(&mut ari, &chat);
    // Bo's device that sees it holds the first one: a second is not sent.
    let skipped = record(&mut bo, "Bo's own summary.", false);
    assert_eq!(skipped["skipped"], "already_summarized", "{skipped}");
    // "Summarize again" is the one deliberate replacement.
    record(&mut bo, "Again, by Bo.", true);
    refresh(&mut ari, &chat);
    refresh(&mut bo, &chat);

    for core in [&mut ari, &mut bo] {
        let rows = ok(
            core,
            "chat_messages",
            json!({"id":chat,"local":true,"limit":200}),
        );
        let summaries: Vec<&Value> = rows
            .as_array()
            .unwrap()
            .iter()
            .filter(|row| !row["message_summary"].is_null())
            .collect();
        assert_eq!(
            summaries.len(),
            2,
            "the first and the deliberate one: {rows}"
        );
        assert!(summaries
            .iter()
            .all(|row| row["message_summary"]["target"] == voice.as_str()));
        assert_eq!(
            visible(core, &chat).len(),
            before,
            "the message count is unchanged"
        );
    }
    // Two summaries, two hidden packets; no new chat message, and none that says "AI summary".
    assert_eq!(
        s.count("SELECT count(*) FROM chat_messages") - sent_before,
        2
    );
    // Bo has two unread messages ("hello" and the voice message), never a summary.
    assert_eq!(unread(&mut bo, &chat), 2);
    let rows = visible(&mut bo, &chat);
    assert!(
        rows.iter().all(|row| row["text"] != "AI summary"),
        "{rows:?}"
    );
}

/// A gap below the cursor heals: the server lists nothing for Bo's account for a while (here its
/// archive grant is withdrawn, one of the filters that can change later), Bo's sync passes those
/// messages, and once the server can serve them again a launch-time reconcile fetches exactly the
/// missing ones, in order, without touching what Bo already has.
#[test]
fn a_gap_below_the_cursor_is_filled_from_the_server() {
    let s = system(false);
    let (mut ari, mut bo, chat) = pair_of_friends(&s, "gap");
    for n in 0..6 {
        send(&mut ari, &chat, &format!("before {n}"));
    }
    catch_up(&mut bo, &chat);
    let bo_id = account_id(&mut bo);
    s.sql(&format!(
        "CREATE TABLE grants_hold AS SELECT * FROM archive_grants WHERE recipient_id='{bo_id}';
         DELETE FROM archive_grants WHERE recipient_id='{bo_id}'"
    ));
    for n in 0..7 {
        send(&mut ari, &chat, &format!("hidden {n}"));
    }
    send(&mut ari, &chat, "after the gap");
    refresh(&mut bo, &chat);
    let with_gap = paged(&mut bo, &chat).len();
    s.sql("INSERT INTO archive_grants SELECT * FROM grants_hold; DROP TABLE grants_hold");
    let want = paged(&mut ari, &chat);
    assert!(
        with_gap < want.len(),
        "the gap was not produced ({with_gap} of {})",
        want.len()
    );
    // A new launch reconciles once; the open chat then holds the same history as Ari's device.
    let mut bo = cold_start(&s, bo);
    catch_up(&mut bo, &chat);
    assert_eq!(paged(&mut bo, &chat), want);
    // Nothing is fetched twice and nothing reorders on the next pass.
    let mut bo = cold_start(&s, bo);
    catch_up(&mut bo, &chat);
    assert_eq!(paged(&mut bo, &chat), want);
}

/// Guest and Plus: a device that was paused for longer than the server keeps messages goes on and
/// takes part in its chats again, although the chat's devices changed meanwhile.
#[test]
fn a_device_paused_for_longer_than_the_server_keeps_messages_goes_on() {
    let s = System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.promo.slots = 0;
        s.free_one_device = true;
    });
    let (mut phone, mut bo, chat) = pair_of_friends(&s, "paused");
    let mut laptop = pair(&s, &mut phone);
    enrol(&mut laptop, &mut phone, &chat);
    send(&mut bo, &chat, "before the pause");
    for core in [&mut phone, &mut laptop] {
        catch_up(core, &chat);
    }
    let held = paged(&mut laptop, &chat);
    assert!(held.iter().any(|m| m.contains("before the pause")));

    ok(&mut phone, "security_use_only", json!({}));
    send(&mut bo, &chat, "during the pause");
    // Bo's new device changes the chat's keys.
    let mut tablet = pair(&s, &mut bo);
    enrol(&mut tablet, &mut bo, &chat);
    send(&mut bo, &chat, "after the keys changed");
    catch_up(&mut phone, &chat);
    // 40 days later the server has none of it any more.
    s.sql(&format!(
        "UPDATE account_devices SET last_seen_at=now()-interval '40 days' WHERE paused_at IS NOT NULL;
         DELETE FROM chat_messages WHERE conversation_id='{chat}'"
    ));

    // Before it takes over, it gets what it missed from the device in use, which approves.
    ok(&mut laptop, "history_transfer_request", json!({}));
    let asked = ok(&mut phone, "history_transfer_requests", json!({}));
    ok(
        &mut phone,
        "history_transfer_approve",
        json!({"id": asked[0]["id"]}),
    );
    ok(&mut laptop, "history_transfer_import", json!({}));
    ok(&mut laptop, "history_transfer_complete", json!({}));
    let held = paged(&mut laptop, &chat);
    for text in [
        "before the pause",
        "during the pause",
        "after the keys changed",
    ] {
        assert!(held.iter().any(|m| m.contains(text)), "{text}: {held:#?}");
    }
    // Still paused: it only fetched.
    assert!(laptop.call("me", &json!({}), None).is_err());

    // What it had is still there, and it takes part again.
    ok(&mut laptop, "security_use_only", json!({}));
    assert_eq!(paged(&mut laptop, &chat), held);
    for _ in 0..3 {
        ok(&mut laptop, "chats_enrol", json!({"ids":[chat]}));
        ok(&mut bo, "group_maintain", json!({"id":chat,"limit":40}));
        refresh(&mut laptop, &chat);
    }
    send(&mut bo, &chat, "welcome back");
    catch_up(&mut laptop, &chat);
    let now = paged(&mut laptop, &chat);
    assert!(
        now.iter().any(|m| m.contains("before the pause")),
        "{now:#?}"
    );
    assert!(now.iter().any(|m| m.contains("welcome back")), "{now:#?}");
    send(&mut laptop, &chat, "hello again");
    catch_up(&mut bo, &chat);
    let theirs = paged(&mut bo, &chat);
    assert!(
        theirs.iter().any(|m| m.contains("hello again")),
        "{theirs:#?}"
    );
}
