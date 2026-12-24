//! Cross-posting through Buffer (docs/specs/crossposting.md) against a local mock of Buffer's
//! GraphQL API and tus upload service: key check and channel list, the key kept only in the
//! end-to-end encrypted settings, sending a public post with its full-quality photo to two
//! channels (queued and failed), retry, a held post sent once it is published, met posts
//! refused, and the key never stored by the server or echoed in a result.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;
use std::{
    io::{BufRead, BufReader, Read, Write},
    net::TcpListener,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

const STUDIO_KEY: &str = "buf_test_studio_abcdef";
const KEY: &str = "buf_test_key_0123456789abcdef";

#[derive(Clone, Debug)]
struct Seen {
    path: String,
    authorization: String,
    metadata: String,
    body: Vec<u8>,
}

/// How the mock treats the next createPost requests, and what it accepted.
#[derive(Default)]
struct Buffered {
    faults: std::collections::VecDeque<Fault>,
    accepted: Vec<Value>,
    upload_delay: Duration,
    unlisted: bool,
}
#[derive(Clone, Copy, PartialEq)]
enum Fault {
    /// Buffer takes the post but answers too late.
    Late,
    /// Buffer takes the post, then answers 502.
    ErrorAfter,
    /// 502 without taking the post.
    ErrorBefore,
    /// A status this server doesn't know.
    OddStatus,
}

/// A stand-in for api.buffer.com (`POST /`) and uploads.buffer.com (`POST /uploads`).
struct BufferApi {
    base: String,
    seen: Arc<Mutex<Vec<Seen>>>,
    state: Arc<Mutex<Buffered>>,
}
impl BufferApi {
    fn start() -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port());
        let seen: Arc<Mutex<Vec<Seen>>> = Arc::default();
        let log = seen.clone();
        let state: Arc<Mutex<Buffered>> = Arc::default();
        let shared = state.clone();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { continue };
                let log = log.clone();
                let state = shared.clone();
                std::thread::spawn(move || {
                    let mut reader = BufReader::new(stream.try_clone().unwrap());
                    let mut line = String::new();
                    reader.read_line(&mut line).unwrap();
                    let (mut length, mut authorization, mut metadata) =
                        (0usize, String::new(), String::new());
                    loop {
                        let mut h = String::new();
                        reader.read_line(&mut h).unwrap();
                        if h.trim().is_empty() {
                            break;
                        }
                        let (name, value) = h.split_once(':').unwrap_or((&h, ""));
                        match name.to_ascii_lowercase().as_str() {
                            "content-length" => length = value.trim().parse().unwrap_or(0),
                            "authorization" => authorization = value.trim().into(),
                            "upload-metadata" => metadata = value.trim().into(),
                            _ => {}
                        }
                    }
                    let mut body = vec![0; length];
                    reader.read_exact(&mut body).unwrap();
                    let path = line.split_whitespace().nth(1).unwrap_or("").to_owned();
                    let request = Seen {
                        path,
                        authorization,
                        metadata,
                        body,
                    };
                    if request.path == "/uploads" {
                        let delay = state.lock().unwrap().upload_delay;
                        std::thread::sleep(delay);
                    }
                    let (status, answer) = {
                        let mut log = log.lock().unwrap();
                        log.push(request.clone());
                        answer(&request, &log, &mut state.lock().unwrap())
                    };
                    if status == "late" {
                        std::thread::sleep(Duration::from_secs(3));
                        return;
                    }
                    let _ = write!(
                        stream,
                        "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                        answer.len()
                    );
                    let _ = stream.write_all(answer.as_bytes());
                });
            }
        });
        Self { base, seen, state }
    }
    fn seen(&self, path: &str) -> Vec<Seen> {
        self.seen
            .lock()
            .unwrap()
            .iter()
            .filter(|s| s.path == path)
            .cloned()
            .collect()
    }
    fn posts(&self) -> Vec<Value> {
        self.seen("/")
            .iter()
            .filter_map(|s| serde_json::from_slice::<Value>(&s.body).ok())
            .filter(|b| b["query"].as_str().unwrap_or("").contains("createPost"))
            .map(|b| b["variables"]["input"].clone())
            .collect()
    }
}

fn answer(request: &Seen, log: &[Seen], state: &mut Buffered) -> (&'static str, String) {
    let studio = request.authorization == format!("Bearer {STUDIO_KEY}");
    if !studio && request.authorization != format!("Bearer {KEY}") {
        return (
            "401 Unauthorized",
            json!({"errors":[{"message":"Access token is not valid","extensions":{"code":"UNAUTHENTICATED"}}]}).to_string(),
        );
    }
    if request.path == "/uploads" {
        let n = log.iter().filter(|s| s.path == "/uploads").count();
        return (
            "201 Created",
            json!({"id": format!("asset{n}"), "type": if request.body.get(4..8) == Some(b"ftyp") { "video" } else { "image" }, "status":"ready"}).to_string(),
        );
    }
    let body: Value = serde_json::from_slice(&request.body).unwrap_or(Value::Null);
    let query = body["query"].as_str().unwrap_or("");
    if query.contains("organizations") {
        return (
            "200 OK",
            json!({"data":{"account":{"organizations":[{"id":"org1","name":"Mine"}]}}}).to_string(),
        );
    }
    if query.contains("channels(") {
        if studio {
            return ("200 OK", json!({"data":{"channels":[{"id":"c_studio","name":"studio","displayName":"Studio","service":"mastodon","type":"profile"}]}}).to_string());
        }
        return ("200 OK", json!({"data":{"channels":[
            {"id":"c_masto","name":"me","displayName":"Me on Mastodon","service":"mastodon","type":"profile","avatar":"https://example.org/a.png","isDisconnected":false,"isLocked":false,"isQueuePaused":false,"organizationId":"org1","metadata":{"maxCharacters":1000}},
            {"id":"c_sky","name":"me.example.org","displayName":null,"service":"bluesky","type":"profile","avatar":"","isDisconnected":false,"isLocked":false,"isQueuePaused":false,"organizationId":"org1","metadata":null},
            {"id":"c_ig","name":"me_ig","displayName":"Me","service":"instagram","type":"profile","avatar":"","isDisconnected":false,"isLocked":false,"isQueuePaused":false,"organizationId":"org1","metadata":{}},
            {"id":"c_pin","name":"pins","displayName":"Pins","service":"pinterest","type":"profile","avatar":"","isDisconnected":false,"isLocked":false,"isQueuePaused":false,"organizationId":"org1","metadata":{}}
        ]}}).to_string());
    }
    if query.contains("FindPosts") {
        if state.unlisted {
            return ("503 Service Unavailable", "{}".into());
        }
        let channel = &body["variables"]["input"]["filter"]["channelIds"][0];
        let edges: Vec<Value> = state
            .accepted
            .iter()
            .rev()
            .filter(|post| post["channelId"] == *channel)
            .map(|post| json!({"node": post}))
            .collect();
        return ("200 OK", json!({"data":{"posts":{"edges":edges,"pageInfo":{"hasNextPage":false,"endCursor":null}}}}).to_string());
    }
    if query.contains("deletePost") {
        return (
            "200 OK",
            json!({"data":{"deletePost":{
                "__typename":"DeletePostSuccess", "id":body["variables"]["input"]["id"]
            }}})
            .to_string(),
        );
    }
    if query.contains("GetPost") {
        return ("200 OK", json!({"data":{"post":{
            "id":body["variables"]["id"],"status":"error","error":{"message":"The destination refused this video."}
        }}}).to_string());
    }
    if query.contains("createPost") {
        let input = &body["variables"]["input"];
        let channel = input["channelId"].as_str().unwrap_or("");
        assert_eq!(
            studio,
            channel == "c_studio",
            "post must use its channel’s key"
        );
        let earlier = log
            .iter()
            .filter(|s| {
                String::from_utf8_lossy(&s.body).contains(&format!("\"channelId\":\"{channel}\""))
            })
            .count();
        // Bluesky refuses the first attempt (its message even quotes the key, which must never
        // reach the author's view), then accepts the retry.
        if channel == "c_sky" && earlier == 1 {
            return ("200 OK", json!({"data":{"createPost":{"message": format!("Bluesky refused the post ({KEY})")}}}).to_string());
        }
        let fault = state.faults.pop_front();
        if fault == Some(Fault::ErrorBefore) {
            return ("502 Bad Gateway", "{}".into());
        }
        state.accepted.push(json!({
            "id": format!("bp_{channel}_{earlier}"), "channelId": channel, "text": input["text"],
            "status": if input["mode"] == "customScheduled" { "scheduled" } else { "sent" },
            "createdAt": chrono::Utc::now().to_rfc3339(), "dueAt": input["dueAt"],
            "externalLink": format!("https://social.example/{channel}/{earlier}"),
        }));
        match fault {
            Some(Fault::Late) => return ("late", String::new()),
            Some(Fault::ErrorAfter) => return ("502 Bad Gateway", "{}".into()),
            Some(Fault::OddStatus) => {
                return ("200 OK", json!({"data":{"createPost":{"post":{"id":format!("bp_{channel}_{earlier}"),"status":"brand_new"}}}}).to_string())
            }
            _ => {}
        }
        let queued = input["mode"] == "addToQueue" || input["mode"] == "customScheduled";
        return (
            "200 OK",
            json!({"data":{"createPost":{"post":{
                "id": format!("bp_{channel}_{earlier}"),
                "status": if queued { "scheduled" } else { "sending" },
                "dueAt": if input["mode"] == "customScheduled" { input["dueAt"].clone() } else if queued { json!("2026-12-06T09:00:00.000Z") } else { Value::Null },
                "externalLink": null
            }}}})
            .to_string(),
        );
    }
    (
        "400 Bad Request",
        json!({"errors":[{"message":"unknown"}]}).to_string(),
    )
}

fn system(api: &BufferApi) -> System {
    timed(api, Duration::from_secs(120), Duration::from_secs(20))
}

fn timed(api: &BufferApi, timeout: Duration, answer: Duration) -> System {
    let base = api.base.clone();
    System::configured(move |s| {
        s.crosspost_timeout = timeout;
        s.crosspost_answer = answer;
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.buffer_api_url = base.clone();
        s.buffer_upload_url = base;
    })
}

/// A generated photo (never external media) with all three variants.
fn photo(c: &mut Sdk) -> (Value, Vec<u8>) {
    let png = |w: u32, h: u32| {
        let mut out = std::io::Cursor::new(Vec::new());
        image::RgbImage::from_pixel(w, h, image::Rgb([30, 120, 200]))
            .write_to(&mut out, image::ImageFormat::Png)
            .unwrap();
        out.into_inner()
    };
    let full = png(1600, 1200);
    let mut m = c
        .prepare_media(&mut MemorySource(&full), "post", None, None)
        .unwrap();
    c.upload_media(&m, &mut MemorySource(&full)).unwrap();
    c.add_variant(&mut m, "feed", &png(1280, 960)).unwrap();
    c.add_preview(&mut m, &png(480, 360)).unwrap();
    (m, full)
}

fn row<'a>(rows: &'a Value, channel: &str) -> &'a Value {
    rows["crossposts"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["channel_id"] == channel)
        .unwrap()
}

#[test]
fn a_public_post_goes_to_the_chosen_buffer_channels_and_the_key_stays_private() {
    let api = BufferApi::start();
    let s = system(&api);
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    connect(&mut alice, &mut bob);

    // An older route must never receive a direct credential for forwarding to Buffer.
    let outbound = api.seen("/").len();
    for (path, provider) in [
        ("/crosspost/buffer/channels", "discord"),
        ("/crosspost/buffer/channels", "telegram"),
        ("/crosspost/direct/channels", "buffer"),
    ] {
        fail(
            alice.call(
                "POST",
                path,
                Some(json!({"buffer_key": KEY, "provider": provider})),
                Default::default(),
            ),
            "crosspost_destination_invalid",
        );
    }
    assert_eq!(api.seen("/").len(), outbound);

    // A wrong key is refused and nothing is saved.
    fail(
        alice.buffer_connect("buf_wrong_key_000000"),
        "buffer_key_invalid",
    );
    assert_eq!(alice.buffer().unwrap(), json!({"connected": false}));

    // The right key lists the channels; the view never has the key.
    let view = alice.buffer_connect(KEY).unwrap();
    assert_eq!(view["connected"], true);
    assert_eq!(view["key_hint"], "cdef");
    assert!(!view.to_string().contains(KEY));
    let channels = view["channels"].as_array().unwrap();
    assert_eq!(channels.len(), 4);
    assert_eq!(channels[0]["name"], "Me on Mastodon");
    assert_eq!(channels[0]["max_characters"], 1000);
    assert_eq!(channels[1]["name"], "me.example.org");
    assert_eq!(channels[2]["notification_only"], true);
    assert_eq!(channels[3]["supported"], false);
    // Kept end-to-end encrypted: no plaintext key in the database.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM encrypted_records WHERE envelope::text LIKE '%{KEY}%'"
        )),
        0
    );
    // The account's other device has the connection too.
    let mut laptop = s.client();
    sign_in(&mut laptop, &email(&s, "alice"), PASSWORD).unwrap();
    assert_eq!(laptop.buffer().unwrap()["key_hint"], "cdef");

    // Defaults: only supported channels.
    let chosen = alice
        .buffer_choose(Some(&["c_masto".into(), "c_sky".into()]), Some("queue"))
        .unwrap();
    assert_eq!(chosen["defaults"], json!(["c_masto", "c_sky"]));
    assert_eq!(chosen["mode"], "queue");
    fail(
        alice.buffer_choose(Some(&["c_pin".into()]), None),
        "unknown_buffer_channel",
    );

    // Limits are checked before posting.
    let checked = alice
        .crosspost_check(&["c_sky".into(), "c_ig".into()], &"x".repeat(301), &[])
        .unwrap();
    assert_eq!(checked["c_sky"][0]["level"], "block");
    assert_eq!(
        checked["c_ig"][0]["text"],
        "Instagram needs a photo or video."
    );

    // Met posts are never cross-posted (that would make private content public).
    let met = id(&alice.post("met only", "met", None).unwrap());
    fail(
        alice.crosspost(&met, &["c_masto".into()], "now"),
        "crosspost_public_only",
    );
    assert_eq!(api.posts().len(), 0);

    // A public post with a photo: queued on Mastodon, refused by Bluesky.
    let (media, _) = photo(&mut alice);
    let published = alice
        .post_with_media("Sunny market morning", "public", None, &[media])
        .unwrap();
    assert_eq!(published["status"], "published");
    let post = id(&published);
    let result = alice
        .crosspost(&post, &["c_masto".into(), "c_sky".into()], "queue")
        .unwrap();
    let masto = row(&result, "c_masto");
    assert_eq!(masto["status"], "queued");
    assert_eq!(masto["label"], "Mastodon · me");
    assert!(masto["due_at"]
        .as_str()
        .unwrap()
        .starts_with("2026-12-06T09:00:00"));
    let sky = row(&result, "c_sky");
    assert_eq!(sky["status"], "failed");
    let message = sky["message"].as_str().unwrap();
    assert!(message.starts_with("Bluesky refused the post"));
    assert!(!message.contains(KEY), "the key is never echoed: {message}");

    // Buffer got the text, the full-quality photo once for the organization, and the key.
    let uploads = api.seen("/uploads");
    assert_eq!(uploads.len(), 1);
    let full = alice
        .request(socialhub_client_core::Request {
            method: "GET".into(),
            path: format!("/public/posts/{post}/media/0/full"),
            ..Default::default()
        })
        .unwrap()
        .body;
    assert_eq!(uploads[0].body, full);
    assert!(uploads[0].metadata.contains("organizationId"));
    let sent = api.posts();
    assert_eq!(sent.len(), 2);
    assert_eq!(sent[0]["text"], "Sunny market morning");
    assert_eq!(sent[0]["mode"], "addToQueue");
    assert_eq!(sent[0]["schedulingType"], "automatic");
    assert_eq!(sent[0]["assets"], json!([{"image":{"id":"asset1"}}]));

    // Only the author sees the results on the post.
    let me = alice_id(&mut alice);
    let own = alice.author_page(&me, None, 10).unwrap();
    let view = own["posts"]
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"] == post.as_str())
        .unwrap()
        .clone();
    assert_eq!(view["crossposts"].as_array().unwrap().len(), 2);
    let theirs = bob.feed_page(None, 20).unwrap();
    assert!(!theirs.to_string().contains("crossposts"));
    assert!(bob.crossposts(&post).is_err());

    // Retry the failed channel only: now it is queued; Mastodon is not sent twice.
    let retried = alice.crosspost_retry(&post, &["c_sky".into()]).unwrap();
    assert_eq!(row(&retried, "c_sky")["status"], "queued");
    assert_eq!(row(&retried, "c_masto")["status"], "queued");
    assert_eq!(api.posts().len(), 3);
    s.sql(&format!(
        "UPDATE crossposts SET status='sent',remote_url='https://mastodon.example/@author/post' WHERE post_id='{post}' AND channel_id='c_masto'"
    ));
    let linked = bob.post_get(&post).unwrap();
    let mine = &linked["posts"][0];
    assert!(mine["crossposts"].is_null());
    assert_eq!(
        mine["crosspost_links"],
        json!([{
            "service": "mastodon", "url": "https://mastodon.example/@author/post"
        }])
    );

    // A post held for review waits; once published, the author's device sends it.
    let held = alice.post("Shut up, idiot.", "public", None).unwrap();
    assert_eq!(held["status"], "held");
    let held = id(&held);
    let waiting = alice.crosspost(&held, &["c_masto".into()], "now").unwrap();
    assert_eq!(waiting["waiting"], true);
    assert_eq!(row(&waiting, "c_masto")["status"], "pending");
    assert_eq!(alice.crosspost_resume().unwrap()["sent"], json!([]));
    s.sql(&format!(
        "UPDATE posts SET status='published' WHERE id='{held}'"
    ));
    assert_eq!(alice.crosspost_resume().unwrap()["sent"], json!([held]));
    let rows = alice.crossposts(&held).unwrap();
    assert_eq!(row(&rows, "c_masto")["status"], "queued");
    s.sql(&format!(
        "UPDATE crossposts SET updated_at=now()-interval '2 minutes' WHERE post_id='{held}'"
    ));
    let checked = alice.crosspost_resume().unwrap();
    let failure = &checked["results"][&held][0];
    assert_eq!(failure["status"], "failed");
    assert_eq!(failure["message"], "The destination refused this video.");
    assert_eq!(api.posts().last().unwrap()["mode"], "shareNow");

    // The server never kept the key: not in the cross-post rows nor anywhere they point to.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM crossposts c WHERE to_jsonb(c)::text LIKE '%{KEY}%'"
        )),
        0
    );

    // Disconnect: the key is gone on every device; results on posts stay.
    alice.buffer_disconnect().unwrap();
    assert_eq!(laptop.buffer().unwrap(), json!({"connected": false}));
    fail(alice.crosspost_retry(&post, &[]), "buffer_not_connected");
    assert_eq!(
        alice.crossposts(&post).unwrap()["crossposts"]
            .as_array()
            .unwrap()
            .len(),
        2
    );

    // Two accounts share the composer, but each request uses its own key.
    let first = alice.buffer_connect(KEY).unwrap()["accounts"][0]["id"]
        .as_str()
        .unwrap()
        .to_owned();
    let both = alice.buffer_connect(STUDIO_KEY).unwrap();
    assert_eq!(both["accounts"].as_array().unwrap().len(), 2);
    assert!(!both.to_string().contains(STUDIO_KEY));
    let mixed = alice
        .post("Morning at the market.", "public", None)
        .unwrap();
    let result = alice
        .crosspost(&id(&mixed), &["c_masto".into(), "c_studio".into()], "queue")
        .unwrap();
    assert_eq!(row(&result, "c_masto")["status"], "queued");
    assert_eq!(row(&result, "c_studio")["status"], "queued");
    let remaining = alice.buffer_disconnect_account(Some(&first)).unwrap();
    assert_eq!(remaining["accounts"].as_array().unwrap().len(), 1);
    assert_eq!(remaining["channels"][0]["id"], "c_studio");

    // Guests have no Buffer connection.
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("web").unwrap();
    fail(guest.buffer_connect(KEY), "account_required");
}

fn alice_id(c: &mut Sdk) -> String {
    c.get("/me").unwrap()["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned()
}

/// The cross-posting module never writes to the server's logs (the key passes through it).
#[test]
fn the_crosspost_module_has_no_logging() {
    for source in [
        include_str!("../src/crosspost.rs"),
        include_str!("../src/crosspost/lookup.rs"),
    ] {
        for needle in ["eprintln!", "println!", "tracing::", "log::", "dbg!"] {
            assert!(!source.contains(needle), "crosspost.rs uses {needle}");
        }
    }
}

#[test]
fn instagram_video_uses_a_reel_and_tracks_delivery_after_upload() {
    let api = BufferApi::start();
    let s = system(&api);
    let mut alice = s.user("alice", true);
    let view = alice.buffer_connect(KEY).unwrap();
    assert_eq!(view["defaults"], json!(["c_masto", "c_sky", "c_ig"]));
    assert_eq!(
        alice.buffer_choose(Some(&[]), None).unwrap()["defaults"],
        json!([])
    );
    let checks = alice
        .crosspost_check_prepared(
            &["c_ig".into(), "c_masto".into()],
            "A short video",
            &[json!({"kind":"video","mime":"video/mp4","size":104857600,"duration":2.5})],
        )
        .unwrap();

    for (channel, expected) in [("c_ig", "at least 3 seconds"), ("c_masto", "99 MB")] {
        assert!(
            checks[channel]
                .as_array()
                .unwrap()
                .iter()
                .any(|issue| issue["attachment"] == 0
                    && issue["text"]
                        .as_str()
                        .is_some_and(|text| text.contains(expected))),
            "unexpected constraints for {channel}: {}",
            checks[channel]
        );
    }

    // Synthetic MP4 header and stills exercise the SocialHub transport and Buffer protocol mock.
    let bytes = [b"\0\0\0\x18ftypmp42".as_slice(), &[0u8; 4096]].concat();
    let (_, still) = photo(&mut alice);
    let mut media = alice
        .prepare_media(&mut MemorySource(&bytes), "post", None, None)
        .unwrap();
    alice
        .upload_media(&media, &mut MemorySource(&bytes))
        .unwrap();
    alice.add_preview(&mut media, &still).unwrap();
    alice.add_keyframes(&mut media, &[still]).unwrap();
    let post = alice
        .post_with_media("A video", "public", None, &[media])
        .unwrap();
    assert_eq!(post["status"], "published");
    let result = alice
        .crosspost(&id(&post), &["c_ig".into()], "now")
        .unwrap();
    assert_eq!(row(&result, "c_ig")["status"], "queued");
    assert_eq!(api.seen("/uploads")[0].body, bytes);
    let sent = api.posts();
    assert_eq!(sent[0]["assets"], json!([{"video":{"id":"asset1"}}]));
    assert_eq!(sent[0]["metadata"]["instagram"]["type"], "reel");
    assert_eq!(sent[0]["schedulingType"], "notification");
}

#[test]
fn scheduled_crossposts_use_the_due_time_and_each_device_held_account_key() {
    let mock = BufferApi::start();
    let s = system(&mock);
    let mut alice = s.user("alice", false);
    alice.buffer_connect(KEY).unwrap();
    alice.buffer_connect(STUDIO_KEY).unwrap();
    let at = (chrono::Utc::now() + chrono::Duration::days(1)).to_rfc3339();
    let result = alice
        .post_payload_with_schedule(
            json!({"text":"A post for tomorrow"}),
            "public",
            None,
            None,
            Some(&at),
        )
        .unwrap();
    assert_eq!(result["status"], "scheduled");
    let id = result["id"].as_str().unwrap();
    let channels = ["c_masto".to_owned(), "c_studio".to_owned()];
    let crossposts = alice.crosspost(id, &channels, "schedule").unwrap();
    assert_eq!(crossposts["crossposts"].as_array().unwrap().len(), 2);
    let posts = mock.posts();
    assert_eq!(posts.len(), 2);
    for post in posts {
        assert_eq!(post["mode"], "customScheduled");
        assert_eq!(
            chrono::DateTime::parse_from_rfc3339(post["dueAt"].as_str().unwrap())
                .unwrap()
                .timestamp(),
            chrono::DateTime::parse_from_rfc3339(&at)
                .unwrap()
                .timestamp(),
        );
    }
    let stored = s
        .json("SELECT jsonb_agg(to_jsonb(c)) FROM crossposts c")
        .to_string();
    assert!(!stored.contains(KEY) && !stored.contains(STUDIO_KEY));
    alice.cancel_scheduled_post(id).unwrap();
    let cancelled = mock
        .seen("/")
        .into_iter()
        .filter(|request| String::from_utf8_lossy(&request.body).contains("deletePost"))
        .count();
    assert_eq!(cancelled, 2);
}

/// Alice with a connected Buffer account and one published post.
fn published(s: &System, text: &str) -> (Sdk, String) {
    let mut alice = s.user("alice", true);
    alice.buffer_connect(KEY).unwrap();
    let post = id(&alice.post(text, "public", None).unwrap());
    (alice, post)
}

fn age(s: &System, post: &str, minutes: u32) {
    s.sql(&format!(
        "UPDATE crossposts SET updated_at=now()-interval '{minutes} minutes' WHERE post_id='{post}'"
    ));
}

const MASTO: &str = "c_masto";
fn masto() -> [String; 1] {
    [MASTO.to_owned()]
}

/// Buffer took the post but its answer came too late: never "failed", and no way to send twice.
#[test]
fn a_timeout_after_buffer_accepted_is_checked_and_never_sent_twice() {
    let api = BufferApi::start();
    let s = timed(&api, Duration::from_secs(1), Duration::from_secs(20));
    let (mut alice, post) = published(&s, "Late answer");
    api.state.lock().unwrap().faults.push_back(Fault::Late);
    let result = alice.crosspost(&post, &masto(), "now").unwrap();
    let unclear = row(&result, MASTO);
    assert_eq!(unclear["status"], "sending");
    assert_eq!(unclear["checking"], true);
    assert_eq!(unclear["message"], "Buffer took too long to answer.");

    // "Try again" and choosing the channel again change nothing meanwhile.
    alice.crosspost_retry(&post, &masto()).unwrap();
    alice.crosspost(&post, &masto(), "now").unwrap();
    assert_eq!(api.posts().len(), 1);

    age(&s, &post, 2);
    alice.crosspost_resume().unwrap();
    let rows = alice.crossposts(&post).unwrap();
    let settled = row(&rows, MASTO);
    assert_eq!(settled["status"], "sent");
    assert_eq!(settled["checking"], false);
    assert_eq!(settled["url"], "https://social.example/c_masto/1");
    alice.crosspost_retry(&post, &masto()).unwrap();
    assert_eq!(api.posts().len(), 1);
}

#[test]
fn a_server_error_is_looked_up_before_it_counts_as_sent_or_failed() {
    let api = BufferApi::start();
    let s = system(&api);
    let (mut alice, taken) = published(&s, "Taken despite the error");
    api.state
        .lock()
        .unwrap()
        .faults
        .push_back(Fault::ErrorAfter);
    let result = alice.crosspost(&taken, &masto(), "now").unwrap();
    assert_eq!(row(&result, MASTO)["checking"], true);
    age(&s, &taken, 2);
    alice.crosspost_resume().unwrap();
    assert_eq!(
        row(&alice.crossposts(&taken).unwrap(), MASTO)["status"],
        "sent"
    );
    assert_eq!(api.posts().len(), 1);

    // Same text on another post: the first one's Buffer post is not mistaken for it.
    let lost = id(&alice
        .post("Taken despite the error", "public", None)
        .unwrap());
    api.state
        .lock()
        .unwrap()
        .faults
        .push_back(Fault::ErrorBefore);
    let result = alice.crosspost(&lost, &masto(), "now").unwrap();
    assert_eq!(row(&result, MASTO)["checking"], true);
    age(&s, &lost, 2);
    alice.crosspost_resume().unwrap();
    let rows = alice.crossposts(&lost).unwrap();
    assert_eq!(row(&rows, MASTO)["status"], "failed");
    assert_eq!(
        row(&rows, MASTO)["message"],
        "Buffer doesn’t have this post, so it wasn’t sent."
    );
    assert_eq!(api.posts().len(), 2);
    let retried = alice.crosspost_retry(&lost, &masto()).unwrap();
    assert_eq!(row(&retried, MASTO)["status"], "queued");
    assert_eq!(api.posts().len(), 3);
}

#[test]
fn an_unknown_buffer_status_keeps_the_post_and_its_id() {
    let api = BufferApi::start();
    let s = system(&api);
    let (mut alice, post) = published(&s, "New status");
    api.state.lock().unwrap().faults.push_back(Fault::OddStatus);
    let result = alice.crosspost(&post, &masto(), "now").unwrap();
    assert_eq!(row(&result, MASTO)["status"], "queued");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM crossposts WHERE post_id='{post}' AND remote_id='bp_c_masto_1'"
        )),
        1
    );
    alice.crosspost_retry(&post, &masto()).unwrap();
    assert_eq!(api.posts().len(), 1);
}

/// Large media outlasts the app's request: the job goes on without it and sends once.
#[test]
fn slow_media_is_sent_once_after_the_app_stopped_waiting() {
    let api = BufferApi::start();
    let s = timed(&api, Duration::from_secs(120), Duration::from_secs(1));
    let mut alice = s.user("alice", true);
    alice.buffer_connect(KEY).unwrap();
    let (media, _) = photo(&mut alice);
    let post = id(&alice
        .post_with_media("Slow media", "public", None, &[media])
        .unwrap());
    api.state.lock().unwrap().upload_delay = Duration::from_secs(4);
    let started = Instant::now();
    let result = alice.crosspost(&post, &masto(), "now").unwrap();
    assert!(started.elapsed() < Duration::from_secs(4));
    assert_eq!(row(&result, MASTO)["status"], "sending");
    assert_eq!(row(&result, MASTO)["checking"], false);
    alice.crosspost_retry(&post, &masto()).unwrap();
    while row(&alice.crossposts(&post).unwrap(), MASTO)["status"] == "sending" {
        assert!(
            started.elapsed() < Duration::from_secs(30),
            "never finished"
        );
        std::thread::sleep(Duration::from_millis(200));
    }
    let rows = alice.crossposts(&post).unwrap();
    assert_eq!(row(&rows, MASTO)["status"], "queued");
    assert_eq!(api.seen("/uploads").len(), 1);
    assert_eq!(api.posts().len(), 1);
}

/// 24 Dec 2026: an interrupted job left its rows on "sending" and the app's resume sent the post
/// again every time. Buffer is asked instead.
#[test]
fn an_interrupted_job_is_looked_up_and_never_sent_again() {
    let api = BufferApi::start();
    let s = system(&api);
    let (mut alice, post) = published(&s, "Interrupted");
    alice.crosspost(&post, &masto(), "now").unwrap();
    let interrupted = format!(
        "UPDATE crossposts SET status='sending', message=NULL, remote_id=NULL WHERE post_id='{post}'"
    );
    s.sql(&interrupted);
    age(&s, &post, 11);
    alice.crosspost_resume().unwrap();
    assert_eq!(
        row(&alice.crossposts(&post).unwrap(), MASTO)["status"],
        "sent"
    );
    assert_eq!(api.posts().len(), 1);

    // Never handed to Buffer: "failed", and only the author's retry sends it.
    s.sql(&interrupted);
    age(&s, &post, 11);
    let kept = std::mem::take(&mut api.state.lock().unwrap().accepted);
    alice.crosspost_resume().unwrap();
    assert_eq!(
        row(&alice.crossposts(&post).unwrap(), MASTO)["status"],
        "failed"
    );
    assert_eq!(api.posts().len(), 1);
    api.state.lock().unwrap().accepted = kept;
}

/// A row that says "failed" although Buffer has the post (stored by an older server).
#[test]
fn a_retry_after_a_false_failure_adopts_the_existing_buffer_post() {
    let api = BufferApi::start();
    let s = system(&api);
    let (mut alice, post) = published(&s, "False failure");
    alice.crosspost(&post, &masto(), "now").unwrap();
    s.sql(&format!(
        "UPDATE crossposts SET status='failed', message='x', remote_id=NULL WHERE post_id='{post}'"
    ));
    api.state.lock().unwrap().unlisted = true;
    let blocked = alice.crosspost_retry(&post, &masto()).unwrap();
    assert_eq!(row(&blocked, MASTO)["status"], "failed");
    assert!(row(&blocked, MASTO)["message"]
        .as_str()
        .unwrap()
        .contains("wasn’t sent again"));
    assert_eq!(api.posts().len(), 1);
    api.state.lock().unwrap().unlisted = false;
    let adopted = alice.crosspost_retry(&post, &masto()).unwrap();
    assert_eq!(row(&adopted, MASTO)["status"], "sent");
    assert_eq!(api.posts().len(), 1);
}

/// Owner report (23 Dec 2026): a scheduled post with a photo, also scheduled on Buffer. The photo
/// is stored with the post, listed with it, sent to Buffer for the due time, sent again when the
/// time changes, and published with the post. Mocked Buffer API only.
#[test]
fn a_scheduled_photo_post_keeps_its_photo_here_and_on_buffer_through_a_time_change() {
    let mock = BufferApi::start();
    let s = system(&mock);
    let mut alice = s.user("alice", true);
    alice.buffer_connect(KEY).unwrap();
    let (media, _) = photo(&mut alice);
    let at = (chrono::Utc::now() + chrono::Duration::hours(3)).to_rfc3339();
    let result = alice
        .post_payload_with_schedule(
            json!({"text":"Market at 19:30", "media":[media]}),
            "public",
            None,
            None,
            Some(&at),
        )
        .unwrap();
    assert_eq!(result["status"], "scheduled");
    let post = id(&result);

    // The list carries the photo, so the Posts screen can show it.
    let listed = alice.scheduled_posts().unwrap();
    assert_eq!(
        listed["items"][0]["body"]["media"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
    assert_eq!(listed["items"][0]["audience"], "public");

    let channels = ["c_masto".to_owned()];
    alice.crosspost(&post, &channels, "schedule").unwrap();
    let first = mock.posts();
    assert_eq!(first.len(), 1);
    assert_eq!(first[0]["mode"], "customScheduled");
    assert_eq!(
        first[0]["assets"].as_array().map(Vec::len),
        Some(1),
        "the photo goes to Buffer: {}",
        first[0]
    );
    assert_eq!(mock.seen("/uploads").len(), 1);

    // A new time: the Buffer job is deleted and made again for the new time, photo included.
    let moved = (chrono::Utc::now() + chrono::Duration::hours(5))
        .to_rfc3339_opts(chrono::SecondsFormat::Secs, true);
    alice.update_scheduled_post(&post, &moved, None).unwrap();
    let deleted = mock
        .seen("/")
        .into_iter()
        .filter(|request| String::from_utf8_lossy(&request.body).contains("deletePost"))
        .count();
    assert_eq!(deleted, 1);
    let again = mock.posts();
    assert_eq!(again.len(), 2);
    let latest = &again[1];
    assert_eq!(latest["assets"].as_array().map(Vec::len), Some(1));
    assert_eq!(
        chrono::DateTime::parse_from_rfc3339(latest["dueAt"].as_str().unwrap())
            .unwrap()
            .timestamp(),
        chrono::DateTime::parse_from_rfc3339(&moved)
            .unwrap()
            .timestamp(),
    );

    // Due: published with its photo.
    s.sql(&format!(
        "UPDATE posts SET scheduled_at=now()-interval '2 seconds' WHERE id='{post}'"
    ));
    assert_eq!(s.maintain()["scheduled_posts"], 1);
    let published = alice.get(&format!("/posts/{post}")).unwrap();
    assert_eq!(published["status"], "published");
    assert_eq!(
        alice.read_post(&published).unwrap()["body"]["media"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
    assert!(alice.scheduled_posts().unwrap()["items"]
        .as_array()
        .unwrap()
        .is_empty());
}

/// "Post now" on a scheduled post: the Buffer job for the old time is deleted and the post goes
/// to the same account now; the post is published at once (mocked Buffer API).
#[test]
fn post_now_publishes_a_scheduled_post_and_sends_buffer_now() {
    let mock = BufferApi::start();
    let s = system(&mock);
    let mut alice = s.user("alice", true);
    alice.buffer_connect(KEY).unwrap();
    let at = (chrono::Utc::now() + chrono::Duration::hours(3)).to_rfc3339();
    let result = alice
        .post_payload_with_schedule(json!({"text":"Later, or now"}), "public", None, None, Some(&at))
        .unwrap();
    let post = id(&result);
    alice.crosspost(&post, &["c_masto".to_owned()], "schedule").unwrap();
    assert_eq!(mock.posts()[0]["mode"], "customScheduled");

    let published = alice.publish_scheduled_now(&post).unwrap();
    assert_eq!(published["status"], "published");
    let deleted = mock
        .seen("/")
        .into_iter()
        .filter(|request| String::from_utf8_lossy(&request.body).contains("deletePost"))
        .count();
    assert_eq!(deleted, 1);
    let posts = mock.posts();
    assert_eq!(posts.len(), 2);
    assert_ne!(posts[1]["mode"], "customScheduled", "sent now: {}", posts[1]);
    assert_eq!(alice.get(&format!("/posts/{post}")).unwrap()["status"], "published");
    assert!(alice.scheduled_posts().unwrap()["items"].as_array().unwrap().is_empty());
    // Only once: a second "Post now" finds nothing scheduled.
    assert!(alice.publish_scheduled_now(&post).is_err());
}
