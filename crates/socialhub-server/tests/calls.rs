//! One-to-one voice calls (docs/specs/calls.md) against the real server: who may call whom
//! (only people marked as met), sealed signals that the server cannot read, relay rules for people not met in person, TURN
//! credentials, answered elsewhere, missed calls with content-free pushes, history lines, and
//! that nothing SDP-like is ever stored.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_server::webpush;
use std::{
    io::{BufRead, BufReader, Read, Write},
    net::TcpListener,
    sync::{Arc, Mutex},
};

const TURN_SECRET: &str = "test-turn-secret";

fn system(turn: bool) -> System {
    System::configured(|s| {
        if turn {
            s.turn_secret = Some(TURN_SECRET.into());
            s.calls.turn_urls = vec!["turn:127.0.0.1:3478?transport=udp".into()];
            s.calls.stun_urls = vec!["stun:127.0.0.1:3478".into()];
        }
    })
}

/// A user on the hybrid post-quantum MLS suite, as every current app is (calls need it).
fn user(s: &System, name: &str, paid: bool) -> Sdk {
    s.user_adapter(name, paid, "openmls-pq")
}

/// A QR-connected pair with a direct chat both have joined.
fn pair(s: &System, a: &str, b: &str) -> (Sdk, Sdk, String) {
    let mut alice = user(s, a, false);
    let mut bob = user(s, b, false);
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    (alice, bob, chat)
}

/// Everything the server keeps about calls, as one string.
fn stored(s: &System) -> String {
    [
        "SELECT coalesce(json_agg(c),'[]'::json) FROM calls c",
        "SELECT coalesce(json_agg(g),'[]'::json) FROM call_signals g",
    ]
    .iter()
    .map(|q| s.json(q).to_string())
    .collect::<Vec<_>>()
    .join("\n")
}
const SDP: &str = "v=0\r\no=- 4611731400430051336 2 IN IP4 127.0.0.1\r\na=ice-ufrag:F7gI\r\na=fingerprint:sha-256 AA:BB:CC\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n";
const CANDIDATE: &str =
    "candidate:842163049 1 udp 1677729535 203.0.113.7 46154 typ srflx raddr 10.0.0.2 rport 46154";

fn signals(c: &mut Sdk, after: i64) -> (i64, Vec<Value>, Vec<Value>) {
    let r = c.call_poll(after, 0).unwrap();
    assert_eq!(r["dropped"], 0, "{r}");
    (
        r["cursor"].as_i64().unwrap(),
        r["signals"].as_array().unwrap().clone(),
        r["calls"].as_array().unwrap().clone(),
    )
}

#[test]
fn a_voice_call_rings_connects_with_sealed_signals_and_leaves_a_history_line() {
    let s = system(true);
    let (mut alice, mut bob, chat) = pair(&s, "alice", "bobby");
    let mut bob_phone = s.client();
    sign_in(&mut bob_phone, &email(&s, "bobby"), PASSWORD).unwrap();

    let call = alice.call_start(&chat, "audio").unwrap();
    let call_id = field(&call, "id");
    let epoch = field(&call, "epoch_id");
    // Met in person (QR): not forced through the relay; TURN credentials come with the call.
    assert_eq!(call["relay_required"], false);
    assert_eq!(call["video_allowed"], true);
    let servers = call["ice_servers"].as_array().unwrap();
    let turn = servers.iter().find(|s| s["username"].is_string()).unwrap();
    let user = field(turn, "username");
    assert!(!user.contains(&id(&alice.account)), "TURN names no account");
    let (expiry, _) = user.split_once(':').unwrap();
    assert!(expiry.parse::<i64>().unwrap() > chrono::Utc::now().timestamp());

    // Bob's devices see the ringing call.
    let (_, _, calls) = signals(&mut bob, 0);
    assert_eq!(calls.len(), 1);
    assert_eq!(calls[0]["state"], "ringing");
    assert_eq!(calls[0]["caller_id"], json!(id(&alice.account)));
    assert_eq!(calls[0]["media"], "audio");

    // The offer travels sealed; both of Bob's devices open it, Alice's own device sees it too.
    let from = alice.call_participant();
    alice
        .call_signal(
            &chat,
            &call_id,
            &epoch,
            &json!({"kind":"offer","from":from,"sdp":SDP}),
        )
        .unwrap();
    alice
        .call_signal(
            &chat,
            &call_id,
            &epoch,
            &json!({"kind":"candidate","from":from,"candidate":CANDIDATE}),
        )
        .unwrap();
    let (cursor, got, _) = signals(&mut bob, 0);
    assert_eq!(got.len(), 2);
    assert_eq!(got[0]["signal"]["sdp"], SDP);
    assert_eq!(got[0]["sender_id"], json!(id(&alice.account)));
    assert_eq!(got[1]["signal"]["candidate"], CANDIDATE);
    assert_eq!(signals(&mut bob_phone, 0).1.len(), 2);
    assert!(
        signals(&mut bob, cursor).1.is_empty(),
        "the cursor moves on"
    );

    // The server never holds SDP, candidates, fingerprints or addresses in the clear.
    let kept = stored(&s);
    for marker in [
        "v=0",
        "a=fingerprint",
        "candidate:",
        "a=ice-ufrag",
        "203.0.113.7",
        "typ srflx",
        "IN IP4",
    ] {
        assert!(!kept.contains(marker), "server stored {marker}");
    }

    // Bob answers on one device; the other learns it from the server's call state.
    let bob_from = bob.call_participant();
    bob.call_signal(
        &chat,
        &call_id,
        &epoch,
        &json!({"kind":"accept","from":bob_from}),
    )
    .unwrap();
    let answered = bob.call_state(&call_id, "answered", None).unwrap();
    assert_eq!(answered["state"], "answered");
    fail(bob_phone.call_state(&call_id, "answered", None), "409");
    let (_, phone_signals, phone_calls) = signals(&mut bob_phone, 0);
    assert!(phone_signals
        .iter()
        .any(|g| g["signal"]["kind"] == "accept"));
    assert_eq!(phone_calls[0]["answered_by"], json!(id(&bob.account)));
    fail(
        alice.call_state(&call_id, "answered", None),
        "caller_cannot_answer",
    );

    // Both sides derive the same media keys and security code; other calls differ.
    let parts = vec![from.clone(), bob_from.clone()];
    let fps = vec!["AA:BB".to_owned(), "CC:DD".to_owned()];
    let a_keys = alice
        .call_keys(&chat, &call_id, &epoch, &parts, Some(&fps))
        .unwrap();
    let b_keys = bob
        .call_keys(&chat, &call_id, &epoch, &parts, Some(&fps))
        .unwrap();
    assert_eq!(a_keys, b_keys);
    assert!(
        a_keys.get("signal_key").is_none(),
        "the signal key stays in the core"
    );
    assert_eq!(
        a_keys["post_quantum"], true,
        "calls only run on the hybrid suite"
    );
    assert_eq!(a_keys["code"]["emoji"].as_array().unwrap().len(), 4);
    assert_ne!(a_keys["media"][&from], a_keys["media"][&bob_from]);

    // Fresh TURN credentials mid-call; none after the end.
    assert!(alice.call_turn(&call_id).unwrap()["ice_servers"].is_array());
    alice
        .call_signal(
            &chat,
            &call_id,
            &epoch,
            &json!({"kind":"hangup","from":from}),
        )
        .unwrap();
    let ended = alice
        .call_state(&call_id, "ended", Some("completed"))
        .unwrap();
    assert_eq!(ended["state"], "ended");
    fail(alice.call_turn(&call_id), "410");
    assert!(
        signals(&mut bob, 0).2.is_empty(),
        "no live calls after the end"
    );

    // The history lines (started, then ended with its length) are ordinary end-to-end encrypted
    // messages, one after the other.
    alice
        .call_record(&chat, &call_id, "audio", "started", 0)
        .unwrap();
    alice
        .call_record(&chat, &call_id, "audio", "completed", 252)
        .unwrap();
    let history = bob.history(&chat).unwrap();
    let lines = history.as_array().unwrap();
    let started = lines[lines.len() - 2].clone();
    assert_eq!(started["body"]["text"], "Voice call started");
    assert_eq!(started["body"]["call"]["outcome"], "started");
    let line = lines.last().unwrap().clone();
    fail(
        alice.call_record(&chat, &call_id, "audio", "ringing", 0),
        "invalid_reason",
    );
    assert_eq!(line["body"]["text"], "Voice call · 4 min 12 s");
    assert_eq!(line["body"]["call"]["outcome"], "completed");
    assert_eq!(line["body"]["call"]["seconds"], 252);
    assert!(!stored(&s).contains("Voice call ·"));
}

#[test]
fn who_may_call_whom() {
    let s = system(true);
    let (mut alice, mut bob, chat) = pair(&s, "carla", "dario");

    // Strangers cannot use the call routes on someone else's call.
    let mut eve = user(&s, "evelyn", false);
    let call = alice.call_start(&chat, "audio").unwrap();
    let call_id = field(&call, "id");
    fail(eve.call_state(&call_id, "answered", None), "404");
    fail(
        eve.post_json(
            &format!("/calls/{call_id}/signals"),
            json!({"envelope":"AAAA"}),
        ),
        "404",
    );
    assert!(signals(&mut eve, 0).2.is_empty(), "strangers see no calls");

    // One ringing call per caller.
    fail(alice.call_start(&chat, "audio"), "call_in_progress");
    alice
        .call_state(&call_id, "ended", Some("cancelled"))
        .unwrap();

    // Only base64 envelopes, and not too large.
    fail(
        alice.post_json(
            &format!("/calls/{call_id}/signals"),
            json!({"envelope":"v=0 not base64"}),
        ),
        "invalid_envelope",
    );
    fail(
        alice.post_json(
            &format!("/calls/{call_id}/signals"),
            json!({"envelope":"A".repeat(40_000)}),
        ),
        "signal_too_large",
    );

    // Not connected any more (removed or blocked): no calls.
    bob.disconnect(&id(&alice.account)).unwrap();
    fail(alice.call_start(&chat, "audio"), "not_met");
    fail(alice.call_start(&chat, "video"), "not_met");
    fail(bob.call_start(&chat, "audio"), "not_met");
    fail(bob.call_start(&chat, "video"), "not_met");
}

/// The 1:1 chat's row in the chat list (`met`: may they call each other).
fn listed(c: &mut Sdk, chat: &str) -> Value {
    c.get("/chats").unwrap()["chats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|x| x["id"] == chat)
        .cloned()
        .unwrap_or(Value::Null)
}

#[test]
fn only_people_marked_as_met_call_each_other() {
    // No relay configured, as on servers today: a met pair still calls (directly).
    let s = System::configured(|c| {
        c.anonymous_pow_bits = 0;
        c.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut owner = user(&s, "metcall_owner", false);
    owner.publish_device().unwrap();
    let mut friend = user(&s, "metcall_friend", false);
    friend.publish_device().unwrap();
    let (owner_id, friend_id) = (id(&owner.account), id(&friend.account));

    // A chat through a profile link: they write to each other, but neither can call.
    let link = owner.profile_link(false).unwrap();
    let started = friend
        .profile_link_chat(
            &field(&link, "code"),
            Some(&owner_id),
            Some(&field(&link, "fingerprint")),
            None,
        )
        .unwrap();
    let chat = field(&started, "chat_id");
    friend.send_chat(&chat, "hello from the party").unwrap();
    owner.sync_chat(&chat).unwrap();
    assert_eq!(listed(&mut owner, &chat)["met"], false);
    assert_eq!(listed(&mut friend, &chat)["met"], false);
    assert_eq!(owner.get(&format!("/chats/{chat}")).unwrap()["met"], false);
    fail(friend.call_start(&chat, "audio"), "not_met");
    fail(owner.call_start(&chat, "video"), "not_met");
    assert_eq!(s.count("SELECT count(*) FROM calls"), 0, "nothing rings");

    // "We've met in person", confirmed by the other person: now they can call, directly
    // (met in person, so no relay is required).
    let asked = owner.profile_link_met(&friend_id).unwrap();
    assert_eq!(asked["state"], "pending");
    fail(owner.call_start(&chat, "audio"), "not_met");
    friend.accept_connection(&field(&asked, "id")).unwrap();
    assert_eq!(listed(&mut owner, &chat)["met"], true);
    assert_eq!(friend.get(&format!("/chats/{chat}")).unwrap()["met"], true);
    let call = owner.call_start(&chat, "audio").unwrap();
    assert_eq!(call["relay_required"], false);
    let (_, _, calls) = signals(&mut friend, 0);
    assert_eq!(calls[0]["state"], "ringing");
    assert_eq!(calls[0]["relay_required"], false);
}

#[test]
fn a_garbled_or_forged_signal_is_dropped() {
    let s = system(true);
    let (mut alice, mut bob, chat) = pair(&s, "fabia", "gerdt");
    let call = alice.call_start(&chat, "audio").unwrap();
    let call_id = field(&call, "id");
    // Bytes the sender's core did not seal: posted directly, they open nowhere.
    alice
        .post_json(
            &format!("/calls/{call_id}/signals"),
            json!({"envelope": socialhub_client_core::encoded(br#"{"v":1,"epoch_id":"x","sealed":{}}"#)}),
        )
        .unwrap();
    let r = bob.call_poll(0, 0).unwrap();
    assert_eq!(r["dropped"], 1);
    assert!(r["signals"].as_array().unwrap().is_empty());
    // Unknown kinds are refused before sealing.
    fail(
        alice.call_signal(
            &chat,
            &call_id,
            &field(&call, "epoch_id"),
            &json!({"kind":"script"}),
        ),
        "invalid_signal",
    );
}

#[test]
fn people_not_met_in_person_are_always_relayed() {
    let s = system(true);
    let mut alice = user(&s, "hanna", true);
    let mut bob = user(&s, "ivano", true);
    let request = alice.request_connection(&id(&bob.account), None).unwrap();
    bob.accept_connection(&id(&request)).unwrap();
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();

    let call = alice.call_start(&chat, "audio").unwrap();
    assert_eq!(call["relay_required"], true);
    // The callee is told too, so neither side sends its own address.
    let (_, _, calls) = signals(&mut bob, 0);
    assert_eq!(calls[0]["relay_required"], true);
    alice
        .call_state(&field(&call, "id"), "ended", Some("cancelled"))
        .unwrap();

    // Without a relay configured, such calls are refused instead of leaking addresses.
    let bare = system(false);
    let mut carol = user(&bare, "jonas", true);
    let mut dave = user(&bare, "kiara", true);
    let r = carol.request_connection(&id(&dave.account), None).unwrap();
    dave.accept_connection(&id(&r)).unwrap();
    dave.publish_device().unwrap();
    let chat = carol.create_chat(&[id(&dave.account)]).unwrap();
    dave.sync_chat(&chat).unwrap();
    fail(carol.call_start(&chat, "audio"), "relay_unavailable");
    // People met in person can still call directly there.
    let (mut erin, _frank, met) = pair(&bare, "laura", "mario");
    let direct = erin.call_start(&met, "audio").unwrap();
    assert_eq!(direct["relay_required"], false);
    assert_eq!(direct["ice_servers"], json!([]));
}

#[test]
fn connected_guests_and_accounts_call_each_other_by_voice_and_video() {
    // Owner, 30 Nov 2026: voice, video and screen sharing follow one rule. A connected guest and
    // account can both start voice and video calls, in either direction; only people who are
    // not connected (or blocked, which ends the connection) are refused.
    let s = system(true);
    let mut account = user(&s, "nadia", false);
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("cli").unwrap();
    connect(&mut account, &mut guest);
    account.publish_device().unwrap();
    guest.publish_device().unwrap();
    let chat = guest.create_chat(&[id(&account.account)]).unwrap();
    account.sync_chat(&chat).unwrap();
    for media in ["audio", "video"] {
        for guest_calls in [true, false] {
            let (caller, callee) = if guest_calls {
                (&mut guest, &mut account)
            } else {
                (&mut account, &mut guest)
            };
            let call = caller
                .call_start(&chat, media)
                .unwrap_or_else(|e| panic!("{media} call (guest calls: {guest_calls}): {e}"));
            assert_eq!(
                call["video_allowed"], true,
                "camera and screen for everyone connected"
            );
            let id = call["id"].as_str().unwrap().to_string();
            let (_, _, calls) = signals(callee, 0);
            let ringing = calls
                .iter()
                .find(|c| c["id"] == id.as_str())
                .expect("the call rings");
            assert_eq!(ringing["media"], media);
            assert_eq!(ringing["video_allowed"], true);
            callee.call_state(&id, "answered", None).unwrap();
            caller.call_state(&id, "ended", Some("completed")).unwrap();
        }
    }
}

#[test]
fn rate_limits_count_call_attempts() {
    let s = System::configured(|s| {
        s.limits.calls.account = socialhub_server::limits::Window::new(Some(2), None, None);
    });
    let (mut alice, _bob, chat) = pair(&s, "olivr", "paula");
    for _ in 0..2 {
        let call = alice.call_start(&chat, "audio").unwrap();
        alice
            .call_state(&field(&call, "id"), "ended", Some("cancelled"))
            .unwrap();
    }
    fail(alice.call_start(&chat, "audio"), "call_rate_limited");
}

/// Path and body of one received push.
type Push = (String, Vec<u8>);
/// A local stand-in for a browser push service: records every push and answers 201.
struct PushService {
    base: String,
    received: Arc<Mutex<Vec<Push>>>,
}
impl PushService {
    fn start() -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port());
        let received = Arc::new(Mutex::new(vec![]));
        let sink = received.clone();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { continue };
                let mut reader = BufReader::new(stream.try_clone().unwrap());
                let mut line = String::new();
                reader.read_line(&mut line).unwrap();
                let path = line.split_whitespace().nth(1).unwrap_or("").to_owned();
                let mut length = 0;
                loop {
                    let mut header = String::new();
                    reader.read_line(&mut header).unwrap();
                    let header = header.trim_end().to_lowercase();
                    if header.is_empty() {
                        break;
                    }
                    if let Some(v) = header.strip_prefix("content-length:") {
                        length = v.trim().parse().unwrap();
                    }
                }
                let mut body = vec![0; length];
                reader.read_exact(&mut body).unwrap();
                sink.lock().unwrap().push((path, body));
                let _ = stream.write_all(
                    b"HTTP/1.1 201 Created\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                );
            }
        });
        Self { base, received }
    }
    /// Waits up to five seconds for `n` pushes (they are sent in the background).
    fn wait(&self, n: usize) -> Vec<Push> {
        for _ in 0..50 {
            if self.received.lock().unwrap().len() >= n {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(100));
        }
        std::mem::take(&mut *self.received.lock().unwrap())
    }
}

#[test]
fn ringing_and_missed_calls_push_only_ids_to_the_callees_browsers() {
    let s = system(true);
    let (mut alice, mut bob, chat) = pair(&s, "quinn", "rosie");
    let push = PushService::start();
    let (key, p256dh, auth, auth_b64) = webpush::browser_keys().unwrap();
    put(
        &mut bob,
        &format!("/push/subscriptions/{}", socialhub_client_core::uid()),
        json!({"endpoint": format!("{}/push/bob", push.base), "p256dh": p256dh, "auth": auth_b64}),
    )
    .unwrap();

    let call = alice.call_start(&chat, "audio").unwrap();
    let call_id = field(&call, "id");
    alice.call_state(&call_id, "ended", Some("missed")).unwrap();
    let pushes = push.wait(2);
    assert_eq!(pushes.len(), 2, "one ringing push and one missed push");
    let states: Vec<Value> = pushes
        .iter()
        .map(|(path, body)| {
            assert_eq!(path, "/push/bob");
            let payload: Value =
                serde_json::from_slice(&webpush::decrypt(&key, &auth, body).unwrap()).unwrap();
            // Only ids and the call's state: no names, no text.
            let mut keys: Vec<_> = payload["call"]
                .as_object()
                .unwrap()
                .keys()
                .cloned()
                .collect();
            keys.sort();
            assert_eq!(keys, ["chat", "id", "media", "state"], "{payload}");
            assert_eq!(payload["call"]["id"], json!(call_id));
            assert_eq!(payload["call"]["chat"], json!(chat));
            assert!(!payload.to_string().contains("quinn"));
            payload["call"]["state"].clone()
        })
        .collect();
    assert!(states.contains(&json!("ringing")) && states.contains(&json!("missed")));

    // A call nobody ended (the caller's device went away) rings out on the worker.
    let call = alice.call_start(&chat, "audio").unwrap();
    s.sql(&format!(
        "UPDATE calls SET created_at = now() - interval '2 minutes' WHERE id='{}'",
        field(&call, "id")
    ));
    push.wait(1);
    let maintained = s.maintain();
    assert_eq!(maintained["calls"]["missed"], 1, "{maintained}");
    let after = push.wait(1);
    assert_eq!(after.len(), 1);
    // Old signals go after two minutes, call records after 30 days.
    s.sql("UPDATE call_signals SET created_at = now() - interval '3 minutes'");
    s.sql("UPDATE calls SET created_at = now() - interval '31 days'");
    let maintained = s.maintain();
    assert_eq!(s.count("SELECT count(*) FROM calls"), 0, "{maintained}");
    assert_eq!(s.count("SELECT count(*) FROM call_signals"), 0);
}

#[test]
fn calls_only_use_keys_of_hybrid_chats_and_a_classical_chat_moves_up_first() {
    let s = system(true);
    // A chat made by an older client: the classical MLS suite.
    let mut alice = s.user_adapter("olivia", false, "openmls");
    let mut bob = user(&s, "pablo", false);
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();
    // Neither side derives call keys from it; only the owner can move the chat up.
    fail(bob.call_start(&chat, "audio"), "call_needs_update");
    let epoch = alice.get(&format!("/chats/{chat}")).unwrap()["epoch_id"].clone();
    fail(
        bob.call_keys(
            &chat,
            "call",
            epoch.as_str().unwrap(),
            &["x:1".into()],
            None,
        ),
        "call_needs_update",
    );

    // Alice updates (hybrid client): her next call re-establishes the chat on the hybrid suite
    // first, then both derive the same keys from the hybrid epoch.
    alice.adapter = "openmls-pq".into();
    alice.publish_device().unwrap();
    let call = alice.call_start(&chat, "audio").unwrap();
    assert_eq!(
        alice.get(&format!("/chats/{chat}")).unwrap()["adapter"],
        "openmls-pq"
    );
    bob.sync_chat(&chat).unwrap();
    let (call_id, epoch) = (field(&call, "id"), field(&call, "epoch_id"));
    let who = vec![field(&call, "participant")];
    let mine = alice
        .call_keys(&chat, &call_id, &epoch, &who, None)
        .unwrap();
    let theirs = bob.call_keys(&chat, &call_id, &epoch, &who, None).unwrap();
    assert_eq!(mine["media"], theirs["media"]);
    alice
        .call_state(&call_id, "ended", Some("cancelled"))
        .unwrap();
}
