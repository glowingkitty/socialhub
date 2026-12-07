//! Cross-posting public posts to the author's other social media through Buffer
//! (docs/specs/crossposting.md), shared by the web app (WASM), the CLI and the Apple apps.
//!
//! * The Buffer connection is one entry (`buffer`) in the end-to-end encrypted settings record
//!   (`preferences.rs`): the author's personal API key, the channels it can post to, the default
//!   channels (the composer remembers the last choice there) and "post now" or "add to queue".
//!   The key never leaves this core towards the UI: views get a short hint instead.
//! * Buffer can't be called from a browser (no CORS) and asks for server-side calls, so the
//!   server forwards each request with the key this core sends in the request body
//!   (`buffer_key`); it never stores or logs it (`socialhub-server/src/crosspost.rs`).
//! * [`check`] says before posting what each platform would refuse: text length counted the way
//!   Buffer counts it, media count and types.
//! * Only public posts: met and close-friends posts are end-to-end encrypted and private, and
//!   cross-posting would make them public.
use crate::{Client, Request, Transport};
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// Entry in the private settings record.
pub const SETTING: &str = "buffer";
/// Channels per post.
pub const MAX_TARGETS: usize = 10;
const MAX_CHANNELS: usize = 60;
const MODES: [&str; 2] = ["now", "queue"];

/// What one platform accepts, as Buffer checks it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Rules {
    pub service: &'static str,
    /// Platform name for messages.
    pub name: &'static str,
    pub max_text: usize,
    /// Most photos in one post.
    pub max_images: usize,
    /// Videos per post (0: none).
    pub max_videos: usize,
    /// Photos and a video together in one post.
    pub mixed: bool,
    /// A photo or video is required.
    pub needs_media: bool,
    /// Text above `max_text` is only a warning (X Premium allows 25,000 characters).
    pub soft_text: bool,
}

const fn rules(
    service: &'static str,
    name: &'static str,
    max_text: usize,
    max_images: usize,
    max_videos: usize,
    mixed: bool,
    needs_media: bool,
) -> Rules {
    Rules {
        service,
        name,
        max_text,
        max_images,
        max_videos,
        mixed,
        needs_media,
        soft_text: false,
    }
}

/// The platforms SocialHub posts to through Buffer (its `Service` values).
pub const PLATFORMS: [Rules; 7] = [
    rules("bluesky", "Bluesky", 300, 4, 1, false, false),
    rules("facebook", "Facebook", 5000, 10, 1, false, false),
    rules("instagram", "Instagram", 2196, 10, 1, true, true),
    rules("linkedin", "LinkedIn", 3000, 9, 1, false, false),
    rules("mastodon", "Mastodon", 500, 4, 1, false, false),
    rules("threads", "Threads", 500, 10, 1, true, false),
    Rules {
        soft_text: true,
        ..rules("twitter", "X", 280, 4, 1, false, false)
    },
];

pub fn platform(service: &str) -> Option<&'static Rules> {
    PLATFORMS.iter().find(|r| r.service == service)
}

fn url_end(text: &[char], start: usize) -> usize {
    let mut end = start;
    while end < text.len() && !text[end].is_whitespace() {
        end += 1;
    }
    // Trailing punctuation is not part of the link.
    while end > start && matches!(text[end - 1], '.' | ',' | ')' | '!' | '?' | ';' | ':') {
        end -= 1;
    }
    end
}

fn starts_url(text: &[char], at: usize) -> Option<usize> {
    for scheme in ["https://", "http://"] {
        let s: Vec<char> = scheme.chars().collect();
        if text.len() >= at + s.len() && text[at..at + s.len()] == s[..] {
            return Some(s.len());
        }
    }
    None
}

/// A character that joins the one before it into one visible character.
fn joins(c: char) -> bool {
    matches!(c as u32,
        0x0300..=0x036F | 0x1AB0..=0x1AFF | 0x1DC0..=0x1DFF | 0x20D0..=0x20FF | 0xFE20..=0xFE2F
        | 0xFE00..=0xFE0F | 0x1F3FB..=0x1F3FF | 0xE0020..=0xE007F | 0x200D)
}

/// Length of `text` as the platform counts it (Buffer's character-limits guide):
/// UTF-16 units on most networks; links count 23 on Mastodon and X and 24 on LinkedIn;
/// Instagram counts a line break as 2; Bluesky counts visible characters and a link as its
/// host plus up to 16 characters; X counts emoji as 2.
pub fn length(service: &str, text: &str) -> usize {
    let chars: Vec<char> = text.chars().collect();
    let mut total = 0;
    let mut i = 0;
    let mut after_joiner = false;
    while i < chars.len() {
        if let Some(scheme) = starts_url(&chars, i) {
            let end = url_end(&chars, i);
            if end > i + scheme {
                let link: String = chars[i..end].iter().collect();
                total += match service {
                    "mastodon" | "twitter" => 23,
                    "linkedin" => 24,
                    "bluesky" => {
                        let rest = &chars[i + scheme..end];
                        let host = rest.iter().take_while(|c| **c != '/').count();
                        (host + 16).min(rest.len())
                    }
                    _ => link.encode_utf16().count(),
                };
                i = end;
                after_joiner = false;
                continue;
            }
        }
        let c = chars[i];
        total += match service {
            "bluesky" => {
                // Visible characters: marks, variation selectors, skin tones and everything
                // joined by a zero-width joiner belong to the character before.
                let counted = !(joins(c) || after_joiner);
                after_joiner = c == '\u{200D}';
                usize::from(counted)
            }
            "instagram" if c == '\n' => 2,
            _ => c.len_utf16(),
        };
        i += 1;
    }
    total
}

/// Problems one channel would have with this post: `[{level: block|warn, text}]`.
/// `media` lists the attachments' kinds (`image`, `video`, `gif`).
pub fn problems(channel: &Value, text: &str, media: &[&str]) -> Vec<Value> {
    let service = channel["service"].as_str().unwrap_or("");
    let mut out = Vec::new();
    let block = |out: &mut Vec<Value>, t: String| out.push(json!({"level":"block","text":t}));
    let Some(rules) = platform(service) else {
        block(
            &mut out,
            "SocialHub can’t post to this kind of channel yet.".into(),
        );
        return out;
    };
    if channel["disconnected"] == true {
        block(
            &mut out,
            format!(
                "This {} channel is disconnected in Buffer. Reconnect it there.",
                rules.name
            ),
        );
    }
    if channel["locked"] == true {
        block(
            &mut out,
            "This channel is locked in Buffer (over your plan’s channel limit).".into(),
        );
    }
    let max = channel["max_characters"]
        .as_u64()
        .filter(|m| service == "mastodon" && *m > 0)
        .map(|m| (m as usize).min(20_000))
        .unwrap_or(rules.max_text);
    let used = length(service, text);
    if used > max {
        let t = format!(
            "{} allows {} characters; this post has {}.",
            rules.name,
            group(max),
            group(used)
        );
        if rules.soft_text {
            out.push(
                json!({"level":"warn","text":format!("{t} Only X Premium accounts can post it."),"constraint":"text","strict_text":t}),
            );
        } else {
            out.push(json!({"level":"block","text":t,"constraint":"text"}));
        }
    }
    let videos = media.iter().filter(|k| **k == "video").count();
    let images = media.len() - videos;
    if rules.needs_media && media.is_empty() {
        out.push(json!({"level":"block","text":format!("{} needs a photo or video.", rules.name),"constraint":"needs_media"}));
    }
    if videos > rules.max_videos {
        block(
            &mut out,
            format!("{} takes one video per post.", rules.name),
        );
    }
    if images > rules.max_images {
        block(
            &mut out,
            format!(
                "{} takes up to {} photos per post.",
                rules.name, rules.max_images
            ),
        );
    }
    if videos > 0 && images > 0 && !rules.mixed {
        block(
            &mut out,
            format!("{} can’t mix photos and a video in one post.", rules.name),
        );
    }
    if channel["notification_only"] == true {
        out.push(json!({"level":"warn","text":"Buffer will remind you in its app to publish this one yourself."}));
    }
    if channel["paused"] == true {
        out.push(json!({"level":"warn","text":"This channel’s queue is paused in Buffer."}));
    }
    out
}

/// Validate the files that will actually be uploaded, alongside the existing text/count checks.
pub fn check_prepared(channels: &[Value], text: &str, media: &[Value]) -> Value {
    let kinds: Vec<&str> = media
        .iter()
        .map(|m| m.as_str().or_else(|| m["kind"].as_str()).unwrap_or("image"))
        .collect();
    let mut result = check(channels, text, &kinds);
    for channel in channels {
        let Some(id) = channel["id"].as_str() else {
            continue;
        };
        let Some(rules) = platform(channel["service"].as_str().unwrap_or("")) else {
            continue;
        };
        let Some(issues) = result[id].as_array_mut() else {
            continue;
        };
        let count = kinds.iter().filter(|kind| **kind != "video").count();
        let mut photo = 0;
        for (index, item) in media.iter().enumerate() {
            let video = kinds[index] == "video";
            photo += usize::from(!video);
            let reason = if video && count > 0 && !rules.mixed {
                Some("doesn’t support mixing video and photos".to_owned())
            } else if video
                && kinds
                    .iter()
                    .take(index + 1)
                    .filter(|kind| **kind == "video")
                    .count()
                    > rules.max_videos
            {
                Some("allows one video per post".to_owned())
            } else if !video && photo > rules.max_images {
                Some(format!("allows up to {} photos", rules.max_images))
            } else {
                attachment_problem(rules.service, video, item)
            };
            if let Some(reason) = reason {
                issues.push(json!({"level":"block", "text":reason, "attachment": index}));
            }
        }
        // X Premium can publish longer drafts, but this composer must fit every selected account.
        for issue in issues.iter_mut() {
            if issue["constraint"] == "text" {
                issue["level"] = json!("block");
                if issue["strict_text"].is_string() {
                    issue["text"] = issue["strict_text"].clone();
                }
            }
        }
    }
    result
}

fn attachment_problem(service: &str, video: bool, media: &Value) -> Option<String> {
    let mime = media["mime"].as_str().unwrap_or("");
    let bytes = media["size"].as_u64().unwrap_or(0);
    let secs = media["duration"].as_f64();
    let limit_mb = match (video, service) {
        (true, "mastodon") => 99,
        (true, _) => 300, // SocialHub's own forwarding cap
        (false, "instagram") => 8,
        (false, _) if mime == "image/gif" => 15,
        (false, _) => 10,
    };
    if bytes > limit_mb * 1024 * 1024 {
        return Some(format!(
            "allows up to {limit_mb} MB per {}",
            if video { "video" } else { "photo" }
        ));
    }
    if video {
        if !mime.is_empty()
            && !matches!(mime, "video/mp4" | "video/quicktime")
            && !(mime == "video/webm" && service == "mastodon")
        {
            return Some("requires a compatible MP4 or MOV video".into());
        }
        let (min, max) = match service {
            "instagram" => (3.0, 900.0),
            "linkedin" => (3.0, 1800.0),
            "twitter" => (0.5, 140.0),
            "threads" => (0.0, 300.0),
            "bluesky" => (0.0, 600.0),
            _ => (0.0, 180.5),
        };
        if let Some(duration) = secs {
            if duration < min {
                return Some(format!("requires a video at least {min} seconds long"));
            }
            if duration > max {
                return Some(format!("allows videos up to {max} seconds long"));
            }
        }
    } else if mime == "image/gif"
        && !matches!(
            service,
            "bluesky" | "facebook" | "linkedin" | "mastodon" | "twitter"
        )
    {
        return Some("doesn’t accept GIF attachments".into());
    }
    None
}

fn group(n: usize) -> String {
    let s = n.to_string();
    let mut out = String::new();
    for (i, c) in s.chars().enumerate() {
        if i > 0 && (s.len() - i).is_multiple_of(3) {
            out.push(',');
        }
        out.push(c);
    }
    out
}

/// [`problems`] for each of the given channels: `{channel_id: [problem…]}`.
pub fn check(channels: &[Value], text: &str, media: &[&str]) -> Value {
    let mut out = serde_json::Map::new();
    for channel in channels {
        if let Some(id) = channel["id"].as_str() {
            out.insert(id.into(), json!(problems(channel, text, media)));
        }
    }
    Value::Object(out)
}

fn short(value: &Value, max: usize) -> bool {
    value.is_null() || value.as_str().is_some_and(|s| s.chars().count() <= max)
}
fn buffer_id(value: &Value) -> bool {
    value.as_str().is_some_and(|v| {
        !v.is_empty()
            && v.len() <= 80
            && v.bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
    })
}
fn api_key(value: &Value) -> bool {
    value
        .as_str()
        .is_some_and(|k| (8..=512).contains(&k.len()) && k.bytes().all(|b| b.is_ascii_graphic()))
}

/// The `buffer` settings entry: `{api_key, channels:[…], defaults:[ids], mode, connected_at}`.
pub fn valid_setting(value: &Value) -> bool {
    if value.is_null() {
        return true;
    }
    let Some(o) = value.as_object() else {
        return false;
    };
    let ids = |v: &Value| {
        v.as_array()
            .is_some_and(|a| a.len() <= MAX_TARGETS && a.iter().all(buffer_id))
    };
    o.keys().all(|k| {
        [
            "api_key",
            "channels",
            "defaults",
            "mode",
            "connected_at",
            "checked_at",
            "selection_saved",
        ]
        .contains(&k.as_str())
    }) && (value["selection_saved"].is_null() || value["selection_saved"].is_boolean())
        && api_key(&value["api_key"])
        && ids(&value["defaults"])
        && value["mode"].as_str().is_some_and(|m| MODES.contains(&m))
        && short(&value["connected_at"], 40)
        && short(&value["checked_at"], 40)
        && value["channels"].as_array().is_some_and(|channels| {
            channels.len() <= MAX_CHANNELS
                && channels.iter().all(|c| {
                    buffer_id(&c["id"])
                        && buffer_id(&c["organization_id"])
                        && short(&c["service"], 32)
                        && short(&c["type"], 32)
                        && short(&c["name"], 120)
                        && short(&c["handle"], 120)
                        && short(&c["avatar"], 500)
                })
        })
}

/// Keep only the channel fields the settings entry holds.
fn stored_channel(c: &Value) -> Value {
    let text = |k: &str, max: usize| {
        c[k].as_str()
            .map(|s| Value::String(s.chars().take(max).collect()))
            .unwrap_or(Value::Null)
    };
    let avatar = c["avatar"]
        .as_str()
        .filter(|a| a.starts_with("https://") && a.len() <= 500)
        .map(|a| json!(a))
        .unwrap_or(Value::Null);
    json!({
        "id": c["id"], "organization_id": c["organization_id"],
        "service": text("service", 32), "type": text("type", 32),
        "name": text("name", 120), "handle": text("handle", 120), "avatar": avatar,
        "disconnected": c["disconnected"] == true, "locked": c["locked"] == true,
        "paused": c["paused"] == true, "notification_only": c["notification_only"] == true,
        "max_characters": c["max_characters"].as_u64(),
        "supported": c["supported"] == true,
    })
}

/// The view of the settings entry for the UI: never the key, only its last four characters.
pub fn view(setting: &Value) -> Value {
    let Some(key) = setting["api_key"].as_str() else {
        return json!({"connected": false});
    };
    let hint: String = key
        .chars()
        .rev()
        .take(4)
        .collect::<Vec<_>>()
        .into_iter()
        .rev()
        .collect();
    let mut defaults = setting["defaults"].clone();
    if setting["selection_saved"] != true && defaults.as_array().is_some_and(Vec::is_empty) {
        defaults = json!(setting["channels"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|c| c["supported"] == true && c["locked"] != true && c["disconnected"] != true)
            .filter_map(|c| c["id"].as_str())
            .take(MAX_TARGETS)
            .collect::<Vec<_>>());
    }
    json!({
        "connected": true, "key_hint": hint, "channels": setting["channels"],
        "defaults": defaults, "mode": setting["mode"],
        "connected_at": setting["connected_at"], "checked_at": setting["checked_at"],
    })
}

fn stamp(ms: u64) -> Value {
    chrono::DateTime::<chrono::Utc>::from_timestamp_millis(ms as i64)
        .filter(|_| ms > 0)
        .map(|d| json!(d.to_rfc3339_opts(chrono::SecondsFormat::Secs, true)))
        .unwrap_or(Value::Null)
}

impl<T: Transport> Client<T> {
    fn buffer_setting(&mut self) -> Result<Value> {
        if self.is_anonymous() {
            bail!("403: account_required");
        }
        Ok(self.preferences()?[SETTING].clone())
    }

    fn buffer_key(&mut self) -> Result<String> {
        self.buffer_setting()?["api_key"]
            .as_str()
            .map(str::to_owned)
            .context("buffer_not_connected")
    }

    /// One request to SocialHub's server with the key in its body (never in a header or URL,
    /// which proxies may log).
    fn with_key(&mut self, key: &str, method: &str, path: &str, mut body: Value) -> Result<Value> {
        body["buffer_key"] = json!(key);
        let response = self.request(Request {
            method: method.into(),
            path: path.into(),
            json: Some(body),
            ..Default::default()
        })?;
        response.json.context("expected_json_response")
    }

    fn fetch_channels(&mut self, key: &str) -> Result<Vec<Value>> {
        let answer = self.with_key(key, "POST", "/crosspost/buffer/channels", json!({}))?;
        Ok(answer["channels"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|c| buffer_id(&c["id"]) && buffer_id(&c["organization_id"]))
            .take(MAX_CHANNELS)
            .map(stored_channel)
            .collect())
    }

    /// The Buffer connection as the UI shows it (no key).
    pub fn buffer(&mut self) -> Result<Value> {
        Ok(view(&self.buffer_setting()?))
    }

    /// Check a personal Buffer API key, list its channels and keep it in the encrypted settings.
    /// All usable channels start enabled until the author saves a selection.
    pub fn buffer_connect(&mut self, key: &str) -> Result<Value> {
        let key = key.trim();
        ensure!(api_key(&json!(key)), "buffer_key_invalid");
        let channels = self.fetch_channels(key)?;
        let at = stamp((self.wall_clock)());
        let setting = json!({"api_key": key, "channels": channels, "defaults": [], "mode": "now", "connected_at": at, "checked_at": at});
        self.set_preference(SETTING, setting.clone())?;
        Ok(view(&setting))
    }

    /// Fetch the channels again with the stored key (channels added or removed in Buffer).
    pub fn buffer_refresh(&mut self) -> Result<Value> {
        let mut setting = self.buffer_setting()?;
        let key = setting["api_key"]
            .as_str()
            .context("buffer_not_connected")?
            .to_owned();
        let channels = self.fetch_channels(&key)?;
        let ids: Vec<&str> = channels.iter().filter_map(|c| c["id"].as_str()).collect();
        let defaults: Vec<Value> = setting["defaults"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|d| d.as_str().is_some_and(|d| ids.contains(&d)))
            .cloned()
            .collect();
        setting["channels"] = json!(channels);
        setting["defaults"] = json!(defaults);
        setting["checked_at"] = stamp((self.wall_clock)());
        self.set_preference(SETTING, setting.clone())?;
        Ok(view(&setting))
    }

    /// Choose the default channels and/or the mode (`now` or `queue`). The composer saves its
    /// last choice here too.
    pub fn buffer_choose(
        &mut self,
        defaults: Option<&[String]>,
        mode: Option<&str>,
    ) -> Result<Value> {
        let mut setting = self.buffer_setting()?;
        ensure!(setting["api_key"].is_string(), "buffer_not_connected");
        if let Some(defaults) = defaults {
            ensure!(defaults.len() <= MAX_TARGETS, "invalid_crosspost");
            let known: Vec<&str> = setting["channels"]
                .as_array()
                .into_iter()
                .flatten()
                .filter(|c| c["supported"] == true)
                .filter_map(|c| c["id"].as_str())
                .collect();
            ensure!(
                defaults.iter().all(|d| known.contains(&d.as_str())),
                "unknown_buffer_channel"
            );
            setting["defaults"] = json!(defaults);
            setting["selection_saved"] = json!(true);
        }
        if let Some(mode) = mode {
            ensure!(MODES.contains(&mode), "invalid_crosspost");
            setting["mode"] = json!(mode);
        }
        self.set_preference(SETTING, setting.clone())?;
        Ok(view(&setting))
    }

    /// Forget the key and channels on every device. Earlier results on posts stay.
    pub fn buffer_disconnect(&mut self) -> Result<Value> {
        if self.is_anonymous() {
            bail!("403: account_required");
        }
        self.set_preference(SETTING, Value::Null)?;
        Ok(json!({"connected": false}))
    }

    /// What each chosen channel would refuse, before posting (see [`check`]).
    pub fn crosspost_check(
        &mut self,
        channel_ids: &[String],
        text: &str,
        media: &[&str],
    ) -> Result<Value> {
        let media: Vec<Value> = media.iter().map(|kind| json!(kind)).collect();
        self.crosspost_check_prepared(channel_ids, text, &media)
    }

    pub fn crosspost_check_prepared(
        &mut self,
        channel_ids: &[String],
        text: &str,
        media: &[Value],
    ) -> Result<Value> {
        let setting = self.buffer_setting()?;
        let channels: Vec<Value> = setting["channels"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|channel| {
                channel["id"]
                    .as_str()
                    .is_some_and(|id| channel_ids.iter().any(|chosen| chosen == id))
            })
            .cloned()
            .collect();
        Ok(check_prepared(&channels, text, media))
    }

    /// After publishing a public post: record the chosen channels, then send at once when the
    /// post is already published (otherwise the rows wait, see [`Client::crosspost_resume`]).
    /// Returns `{crossposts:[…], waiting?}`.
    pub fn crosspost(
        &mut self,
        post_id: &str,
        channel_ids: &[String],
        mode: &str,
    ) -> Result<Value> {
        ensure!(
            !channel_ids.is_empty() && channel_ids.len() <= MAX_TARGETS,
            "invalid_crosspost"
        );
        ensure!(MODES.contains(&mode), "invalid_crosspost");
        let setting = self.buffer_setting()?;
        let key = setting["api_key"]
            .as_str()
            .context("buffer_not_connected")?
            .to_owned();
        let mut targets = Vec::new();
        for id in channel_ids {
            let channel = setting["channels"]
                .as_array()
                .into_iter()
                .flatten()
                .find(|c| c["id"].as_str() == Some(id.as_str()))
                .context("unknown_buffer_channel")?;
            ensure!(channel["supported"] == true, "unknown_buffer_channel");
            let label = match (
                channel["name"].as_str(),
                platform(channel["service"].as_str().unwrap_or("")),
            ) {
                (Some(name), Some(rules)) => format!("{} · {name}", rules.name),
                (Some(name), None) => name.to_owned(),
                _ => channel["service"].as_str().unwrap_or("").to_owned(),
            };
            targets.push(json!({
                "id": id, "organization_id": channel["organization_id"], "service": channel["service"],
                "label": label.chars().take(120).collect::<String>(),
                "notification": channel["notification_only"] == true,
            }));
        }
        self.call(
            "PUT",
            &format!("/posts/{post_id}/crossposts"),
            Some(json!({"mode": mode, "targets": targets})),
            BTreeMap::new(),
        )?;
        self.with_key(
            &key,
            "POST",
            &format!("/posts/{post_id}/crossposts/send"),
            json!({}),
        )
    }

    /// Send again: the given failed channels, or every failed one.
    pub fn crosspost_retry(&mut self, post_id: &str, channel_ids: &[String]) -> Result<Value> {
        ensure!(channel_ids.len() <= MAX_TARGETS, "invalid_crosspost");
        let key = self.buffer_key()?;
        self.with_key(
            &key,
            "POST",
            &format!("/posts/{post_id}/crossposts/send"),
            json!({"channels": channel_ids}),
        )
    }

    /// Send cross-posts that waited for their post to be published (held for review, the
    /// paid-partnership question, or the app closed meanwhile): `{sent: [post ids]}`.
    pub fn crosspost_resume(&mut self) -> Result<Value> {
        let setting = self.buffer_setting()?;
        let Some(key) = setting["api_key"].as_str().map(str::to_owned) else {
            return Ok(json!({"sent": []}));
        };
        let pending = self.get("/crossposts/pending")?;
        let mut sent = Vec::new();
        let mut results = serde_json::Map::new();
        for id in pending["post_ids"]
            .as_array()
            .into_iter()
            .flatten()
            .take(20)
        {
            let Some(id) = id.as_str() else { continue };
            if let Ok(result) = self.with_key(
                &key,
                "POST",
                &format!("/posts/{id}/crossposts/send"),
                json!({"pending_only": true}),
            ) {
                sent.push(id.to_owned());
                results.insert(id.to_owned(), result["crossposts"].clone());
            }
        }
        Ok(json!({"sent": sent, "results": results}))
    }

    /// The author's cross-posts of one post.
    pub fn crossposts(&mut self, post_id: &str) -> Result<Value> {
        self.get(&format!("/posts/{post_id}/crossposts"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lengths_follow_buffers_counting() {
        assert_eq!(length("mastodon", "hello"), 5);
        // Emoji are two UTF-16 units, one on Bluesky.
        assert_eq!(length("threads", "🚀"), 2);
        assert_eq!(length("bluesky", "🚀"), 1);
        assert_eq!(length("bluesky", "👨‍👩‍👧"), 1);
        assert_eq!(length("bluesky", "cafe\u{301}"), 4);
        // Links: 23 on Mastodon and X, 24 on LinkedIn, host + 16 on Bluesky.
        let link = "see https://example.org/a/very/long/path/that/goes/on/and/on.";
        assert_eq!(length("mastodon", link), 4 + 23 + 1);
        assert_eq!(length("twitter", link), 4 + 23 + 1);
        assert_eq!(length("linkedin", link), 4 + 24 + 1);
        assert_eq!(length("bluesky", link), 4 + 11 + 16 + 1);
        assert_eq!(length("bluesky", "https://a.io"), 4);
        // Instagram counts line breaks twice.
        assert_eq!(length("instagram", "a\nb"), 4);
    }

    #[test]
    fn problems_name_the_platforms_limits() {
        let bluesky = json!({"id":"c1","service":"bluesky"});
        assert!(problems(&bluesky, "short", &[]).is_empty());
        let long = "x".repeat(301);
        let p = problems(&bluesky, &long, &[]);
        assert_eq!(p[0]["level"], "block");
        assert_eq!(
            p[0]["text"],
            "Bluesky allows 300 characters; this post has 301."
        );
        assert_eq!(
            problems(&bluesky, "x", &["image"; 5])[0]["text"],
            "Bluesky takes up to 4 photos per post."
        );
        assert_eq!(
            problems(&bluesky, "x", &["image", "video"])[0]["text"],
            "Bluesky can’t mix photos and a video in one post."
        );
        let instagram = json!({"id":"c2","service":"instagram","notification_only":true});
        let p = problems(&instagram, "x", &[]);
        assert_eq!(p[0]["text"], "Instagram needs a photo or video.");
        assert_eq!(p[1]["level"], "warn");
        // X: long text only warns (Premium).
        let x = json!({"id":"c3","service":"twitter"});
        assert_eq!(problems(&x, &"y".repeat(281), &[])[0]["level"], "warn");
        // Mastodon: the server's own limit.
        let m = json!({"id":"c4","service":"mastodon","max_characters":1000});
        assert!(problems(&m, &"y".repeat(900), &[]).is_empty());
        assert_eq!(
            problems(&json!({"id":"c5","service":"pinterest"}), "x", &["image"])[0]["level"],
            "block"
        );
        assert_eq!(
            problems(
                &json!({"id":"c6","service":"linkedin","disconnected":true}),
                "x",
                &[]
            )[0]["text"],
            "This LinkedIn channel is disconnected in Buffer. Reconnect it there."
        );
        let all = check(&[bluesky, x], &"z".repeat(290), &[]);
        assert_eq!(all["c1"], json!([]));
        assert_eq!(all["c3"][0]["level"], "warn");
    }

    #[test]
    fn the_setting_is_validated_and_the_view_never_has_the_key() {
        let setting = json!({"api_key":"buf_test_1234abcd","channels":[{"id":"ch1","organization_id":"org1","service":"mastodon","name":"Me","handle":"me","avatar":null}],"defaults":["ch1"],"mode":"queue","connected_at":"2026-12-05T10:00:00Z"});
        assert!(valid_setting(&setting));
        let v = view(&setting);
        assert_eq!(v["key_hint"], "abcd");
        assert!(!v.to_string().contains("buf_test_1234abcd"));
        let mut bad = setting.clone();
        bad["mode"] = json!("later");
        assert!(!valid_setting(&bad));
        let mut bad = setting.clone();
        bad["api_key"] = json!("has space in it");
        assert!(!valid_setting(&bad));
        let mut bad = setting.clone();
        bad["defaults"] = json!(["../x"]);
        assert!(!valid_setting(&bad));
        let mut bad = setting;
        bad["extra"] = json!(1);
        assert!(!valid_setting(&bad));
        assert!(valid_setting(&Value::Null));
    }

    #[test]
    fn group_formats_thousands() {
        assert_eq!(group(300), "300");
        assert_eq!(group(2196), "2,196");
        assert_eq!(group(25000), "25,000");
    }
}
