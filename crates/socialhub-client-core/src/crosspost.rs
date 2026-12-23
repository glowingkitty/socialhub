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
use std::collections::{BTreeMap, HashSet};

/// Entry in the private settings record.
pub const SETTING: &str = "buffer";
/// Channels per post.
pub const MAX_TARGETS: usize = 10;
const MAX_CHANNELS: usize = 60;
const MAX_ACCOUNTS: usize = 5;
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
pub const PLATFORMS: [Rules; 9] = [
    rules("discord", "Discord", 2000, 10, 10, true, false),
    rules("telegram", "Telegram", 4096, 10, 10, true, false),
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
    let mut total = 0;
    walk(service, text, |_, weight| {
        total += weight;
        true
    });
    total
}

/// Where the text stops fitting: the UTF-16 offset of the first counted piece (a character or a
/// whole link) that takes the length past `max`, or None when it fits. The composer marks the
/// text from there on (owner, 23 Dec 2026).
pub fn overflow_start(service: &str, text: &str, max: usize) -> Option<usize> {
    let mut total = 0;
    let mut found = None;
    walk(service, text, |offset, weight| {
        total += weight;
        if total > max {
            found = Some(offset);
            return false;
        }
        true
    });
    found
}

/// Walks `text` in the pieces the platform counts, calling `piece(utf16_offset, weight)` until
/// it returns false.
fn walk(service: &str, text: &str, mut piece: impl FnMut(usize, usize) -> bool) {
    let chars: Vec<char> = text.chars().collect();
    let mut i = 0;
    let mut offset = 0;
    let mut after_joiner = false;
    while i < chars.len() {
        if let Some(scheme) = starts_url(&chars, i) {
            let end = url_end(&chars, i);
            if end > i + scheme {
                let link: String = chars[i..end].iter().collect();
                let weight = match service {
                    "mastodon" | "twitter" => 23,
                    "linkedin" => 24,
                    "bluesky" => {
                        let rest = &chars[i + scheme..end];
                        let host = rest.iter().take_while(|c| **c != '/').count();
                        (host + 16).min(rest.len())
                    }
                    _ => link.encode_utf16().count(),
                };
                if !piece(offset, weight) {
                    return;
                }
                offset += link.encode_utf16().count();
                i = end;
                after_joiner = false;
                continue;
            }
        }
        let c = chars[i];
        let weight = match service {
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
        // A piece that adds nothing (a joined mark) never starts the over-limit part.
        if weight > 0 && !piece(offset, weight) {
            return;
        }
        offset += c.len_utf16();
        i += 1;
    }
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
    let max = if service == "telegram" && !media.is_empty() {
        1024
    } else {
        max
    };
    let used = length(service, text);
    if used > max {
        let t = format!(
            "{} allows {} characters; this post has {}.",
            rules.name,
            group(max),
            group(used)
        );
        let mut problem = if rules.soft_text {
            json!({"level":"warn","text":format!("{t} Only X Premium accounts can post it."),"constraint":"text","strict_text":t})
        } else {
            json!({"level":"block","text":t,"constraint":"text"})
        };
        // Where the composer marks the text that doesn't fit, and by how much it is over.
        problem["limit"] = json!(max);
        problem["over_by"] = json!(used - max);
        problem["over_from"] = json!(overflow_start(service, text, max));
        out.push(problem);
    }
    let videos = media.iter().filter(|k| **k == "video").count();
    let images = media.len() - videos;
    if rules.needs_media && media.is_empty() {
        out.push(json!({"level":"block","text":format!("{} needs a photo or video.", rules.name),"constraint":"needs_media"}));
    }
    if matches!(service, "discord" | "telegram") && media.len() > 10 {
        block(
            &mut out,
            format!("{} supports up to 10 attachments per post.", rules.name),
        );
    }
    if videos > rules.max_videos && rules.max_videos == 1 {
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
        (true, "discord") => 10,
        (true, "telegram") => 50,
        (false, "discord" | "telegram") => 10,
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
            "bluesky" | "facebook" | "linkedin" | "mastodon" | "twitter" | "discord"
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
    if let Some(accounts) = value["accounts"].as_array() {
        let mut unique = HashSet::new();
        return accounts.len() <= MAX_ACCOUNTS
            && accounts.iter().all(|account| {
                buffer_id(&account["id"])
                    && unique.insert(account["id"].as_str())
                    && valid_account(account)
            })
            && valid_choices(value);
    }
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
    }) && valid_choices(value)
        && valid_account(value)
}

fn valid_choices(value: &Value) -> bool {
    let ids = |v: &Value| {
        v.as_array()
            .is_some_and(|a| a.len() <= MAX_TARGETS && a.iter().all(buffer_id))
    };
    (value["selection_saved"].is_null() || value["selection_saved"].is_boolean())
        && ids(&value["defaults"])
        && value["mode"].as_str().is_some_and(|m| MODES.contains(&m))
}

fn valid_account(value: &Value) -> bool {
    matches!(provider(value), "buffer" | "discord" | "telegram")
        && short(&value["target"], 80)
        && api_key(&value["api_key"])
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

/// Read the previous single-account record without requiring an upfront migration.
fn normalize(value: &Value) -> Value {
    if value["accounts"].is_array() {
        return value.clone();
    }
    let mut accounts = Vec::new();
    if value["api_key"].is_string() {
        accounts.push(
            json!({"id": "original", "api_key": value["api_key"], "channels": value["channels"],
            "connected_at": value["connected_at"], "checked_at": value["checked_at"]}),
        );
    }
    json!({"accounts": accounts, "defaults": value["defaults"].as_array().cloned().unwrap_or_default(),
        "mode": value["mode"].as_str().unwrap_or("now"), "selection_saved": value["selection_saved"] == true})
}

fn provider(account: &Value) -> &str {
    account["provider"].as_str().unwrap_or("buffer")
}

fn accounts(setting: &Value) -> &[Value] {
    setting["accounts"]
        .as_array()
        .map(Vec::as_slice)
        .unwrap_or_default()
}

fn channels(setting: &Value) -> Vec<Value> {
    let mut seen = HashSet::new();
    let mut channels = Vec::new();
    for account in accounts(setting) {
        for channel in account["channels"].as_array().into_iter().flatten() {
            if let Some(id) = channel["id"].as_str() {
                if seen.insert(id) {
                    let mut channel = channel.clone();
                    channel["account_id"] = account["id"].clone();
                    channels.push(channel);
                }
            }
        }
    }
    channels
}

pub fn view(setting: &Value) -> Value {
    let setting = normalize(setting);
    let account_views: Vec<Value> = accounts(&setting)
        .iter()
        .map(|account| {
            let hint: String = account["api_key"]
                .as_str()
                .unwrap_or_default()
                .chars()
                .rev()
                .take(4)
                .collect::<Vec<_>>()
                .into_iter()
                .rev()
                .collect();
            json!({"id": account["id"], "provider": provider(account),
                "key_hint": if provider(account) == "buffer" { hint } else { String::new() }, "name": account["channels"][0]["name"],
                "connected_at": account["connected_at"],
            "checked_at": account["checked_at"]})
        })
        .collect();
    if account_views.is_empty() {
        return json!({"connected": false});
    }
    let mut channels = channels(&setting);
    if account_views.len() > 1 {
        for channel in &mut channels {
            if let Some(account) = account_views
                .iter()
                .find(|a| a["id"] == channel["account_id"] && a["provider"] == "buffer")
            {
                channel["account_hint"] = account["key_hint"].clone();
            }
        }
    }
    let mut defaults = setting["defaults"].clone();
    if setting["selection_saved"] != true && defaults.as_array().is_some_and(Vec::is_empty) {
        defaults = json!(channels
            .iter()
            .filter(|c| c["supported"] == true && c["locked"] != true && c["disconnected"] != true)
            .filter_map(|c| c["id"].as_str())
            .take(MAX_TARGETS)
            .collect::<Vec<_>>());
    }
    json!({"connected": true, "accounts": account_views, "key_hint": account_views[0]["key_hint"],
        "channels": channels, "defaults": defaults, "mode": setting["mode"],
        "connected_at": account_views[0]["connected_at"], "checked_at": account_views[0]["checked_at"]})
}

fn prune_defaults(setting: &mut Value) {
    let channels = channels(setting);
    if let Some(defaults) = setting["defaults"].as_array_mut() {
        defaults.retain(|id| channels.iter().any(|channel| channel["id"] == *id));
    }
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
        Ok(normalize(&self.preferences()?[SETTING]))
    }

    fn update_buffer(&mut self, mut update: impl FnMut(&mut Value) -> Result<()>) -> Result<Value> {
        let updated = self.update_preference(SETTING, |current| {
            let mut setting = normalize(current);
            update(&mut setting)?;
            Ok(setting)
        })?;
        Ok(view(&updated[SETTING]))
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

    fn fetch_channels(&mut self, key: &str, provider: &str, target: &str) -> Result<Vec<Value>> {
        let path = if provider == "buffer" {
            "/crosspost/buffer/channels"
        } else {
            "/crosspost/direct/channels"
        };
        let answer = self.with_key(
            key,
            "POST",
            path,
            json!({"provider":provider,"target":target}),
        )?;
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
        self.crosspost_connect(key, "buffer", "")
    }

    pub fn crosspost_connect(&mut self, key: &str, kind: &str, target: &str) -> Result<Value> {
        let key = key.trim();
        ensure!(
            matches!(kind, "buffer" | "discord" | "telegram"),
            "crosspost_destination_invalid"
        );
        ensure!(
            api_key(&json!(key)),
            if kind == "buffer" {
                "buffer_key_invalid"
            } else {
                "crosspost_destination_invalid"
            }
        );
        let channels = self.fetch_channels(key, kind, target.trim())?;
        let target = if kind == "buffer" {
            ""
        } else {
            channels
                .first()
                .and_then(|channel| channel["organization_id"].as_str())
                .context("crosspost_destination_invalid")?
        };
        let at = stamp((self.wall_clock)());
        let id = uuid::Uuid::new_v4().to_string();
        self.update_buffer(|setting| {
            let accounts = setting["accounts"].as_array_mut().context("invalid_preference")?;
            if let Some(account) = accounts.iter_mut().find(|account| provider(account) == kind
                && if kind == "buffer" { account["api_key"] == key } else { account["target"] == target }) {
                account["api_key"] = json!(key);
                account["channels"] = json!(channels);
                account["checked_at"] = at.clone();
            } else {
                ensure!(accounts.len() < MAX_ACCOUNTS, "buffer_account_limit");
                accounts.push(json!({"id": id, "api_key": key, "provider": kind, "target": target, "channels": channels, "connected_at": at, "checked_at": at}));
            }
            prune_defaults(setting);
            Ok(())
        })
    }

    pub fn buffer_refresh(&mut self) -> Result<Value> {
        self.buffer_refresh_account(None)
    }

    pub fn buffer_refresh_account(&mut self, id: Option<&str>) -> Result<Value> {
        let setting = self.buffer_setting()?;
        let mut updates = Vec::new();
        for account in accounts(&setting)
            .iter()
            .filter(|a| id.is_none_or(|id| a["id"] == id))
        {
            let key = account["api_key"]
                .as_str()
                .context("buffer_not_connected")?;
            updates.push((
                account["id"].clone(),
                self.fetch_channels(
                    key,
                    provider(account),
                    account["target"].as_str().unwrap_or_default(),
                )?,
            ));
        }
        ensure!(!updates.is_empty(), "buffer_not_connected");
        let at = stamp((self.wall_clock)());
        self.update_buffer(|setting| {
            for account in setting["accounts"].as_array_mut().into_iter().flatten() {
                if let Some((_, channels)) = updates.iter().find(|(id, _)| *id == account["id"]) {
                    account["channels"] = json!(channels);
                    account["checked_at"] = at.clone();
                }
            }
            prune_defaults(setting);
            Ok(())
        })
    }

    pub fn buffer_choose(
        &mut self,
        defaults: Option<&[String]>,
        mode: Option<&str>,
    ) -> Result<Value> {
        self.update_buffer(|setting| {
            ensure!(!accounts(setting).is_empty(), "buffer_not_connected");
            if let Some(defaults) = defaults {
                ensure!(defaults.len() <= MAX_TARGETS, "invalid_crosspost");
                let channels = channels(setting);
                ensure!(
                    defaults
                        .iter()
                        .all(|id| channels
                            .iter()
                            .any(|channel| channel["id"] == id.as_str()
                                && channel["supported"] == true)),
                    "unknown_buffer_channel"
                );
                setting["defaults"] = json!(defaults);
                setting["selection_saved"] = json!(true);
            }
            if let Some(mode) = mode {
                ensure!(MODES.contains(&mode), "invalid_crosspost");
                setting["mode"] = json!(mode);
            }
            Ok(())
        })
    }

    pub fn buffer_disconnect(&mut self) -> Result<Value> {
        self.buffer_disconnect_account(None)
    }

    pub fn buffer_disconnect_account(&mut self, id: Option<&str>) -> Result<Value> {
        self.update_buffer(|setting| {
            if let Some(accounts) = setting["accounts"].as_array_mut() {
                accounts.retain(|account| id.is_some_and(|id| account["id"] != id));
            }
            prune_defaults(setting);
            Ok(())
        })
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
        let channels: Vec<Value> = channels(&setting)
            .into_iter()
            .filter(|channel| {
                channel["id"]
                    .as_str()
                    .is_some_and(|id| channel_ids.iter().any(|chosen| chosen == id))
            })
            .collect();
        let mut problems = check_prepared(&channels, text, media);
        if setting["mode"] == "queue" {
            for channel in &channels {
                if matches!(channel["service"].as_str(), Some("discord" | "telegram")) {
                    if let Some(issues) =
                        problems[channel["id"].as_str().unwrap_or_default()].as_array_mut()
                    {
                        issues.push(json!({"level":"block", "text":"This channel requires Post immediately in Connected accounts."}));
                    }
                }
            }
        }
        Ok(problems)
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
        ensure!(
            MODES.contains(&mode) || mode == "schedule",
            "invalid_crosspost"
        );
        let setting = self.buffer_setting()?;
        ensure!(!accounts(&setting).is_empty(), "buffer_not_connected");
        let channels = channels(&setting);
        let mut targets = Vec::new();
        for id in channel_ids {
            let channel = channels
                .iter()
                .find(|c| c["id"].as_str() == Some(id.as_str()))
                .context("unknown_buffer_channel")?;
            ensure!(channel["supported"] == true, "unknown_buffer_channel");
            ensure!(
                mode == "now"
                    || !matches!(channel["service"].as_str(), Some("discord" | "telegram")),
                "crosspost_destination_now_only"
            );
            let account = channel["handle"]
                .as_str()
                .filter(|handle| !handle.trim().is_empty())
                .or_else(|| channel["name"].as_str());
            let label = match (account, platform(channel["service"].as_str().unwrap_or(""))) {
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
        self.send_to_accounts(&setting, post_id, channel_ids, false)
    }

    /// The server claims each destination independently, using only the key for that account.
    fn send_to_accounts(
        &mut self,
        setting: &Value,
        post_id: &str,
        ids: &[String],
        pending_only: bool,
    ) -> Result<Value> {
        let channels = channels(setting);
        let mut answer = None;
        let mut failure = None;
        for account in accounts(setting) {
            let selected: Vec<&str> = channels
                .iter()
                .filter(|channel| channel["account_id"] == account["id"])
                .filter_map(|channel| channel["id"].as_str())
                .filter(|id| ids.iter().any(|chosen| chosen == id))
                .collect();
            for batch in selected.chunks(MAX_TARGETS) {
                let key = account["api_key"]
                    .as_str()
                    .context("buffer_not_connected")?;
                let operation = if provider(account) == "buffer" {
                    "send"
                } else {
                    "send-direct"
                };
                match self.with_key(
                    key,
                    "POST",
                    &format!("/posts/{post_id}/crossposts/{operation}"),
                    json!({"channels": batch, "pending_only": pending_only, "provider":provider(account), "target":account["target"].as_str().unwrap_or_default()}),
                ) {
                    Ok(result) => answer = Some(result),
                    Err(error) => failure = Some(error),
                }
            }
        }
        match (answer, failure) {
            (Some(result), _) => Ok(result),
            (None, Some(error)) => Err(error),
            (None, None) => self.crossposts(post_id),
        }
    }

    fn destination_ids(&mut self, post_id: &str, statuses: &[&str]) -> Result<Vec<String>> {
        Ok(self.crossposts(post_id)?["crossposts"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|row| {
                row["status"]
                    .as_str()
                    .is_some_and(|status| statuses.contains(&status))
            })
            .filter_map(|row| row["channel_id"].as_str().map(str::to_owned))
            .collect())
    }

    pub fn crosspost_retry(&mut self, post_id: &str, channel_ids: &[String]) -> Result<Value> {
        ensure!(channel_ids.len() <= MAX_TARGETS, "invalid_crosspost");
        let setting = self.buffer_setting()?;
        ensure!(!accounts(&setting).is_empty(), "buffer_not_connected");
        let failed;
        let ids = if channel_ids.is_empty() {
            failed = self.destination_ids(post_id, &["failed"])?;
            &failed
        } else {
            channel_ids
        };
        self.send_to_accounts(&setting, post_id, ids, false)
    }

    /// Send or check cross-posts once their SocialHub post is published.
    pub fn crosspost_resume(&mut self) -> Result<Value> {
        let setting = self.buffer_setting()?;
        if accounts(&setting).is_empty() {
            return Ok(json!({"sent": []}));
        }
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
            if let Ok(channels) = self.destination_ids(id, &["pending", "sending", "queued"]) {
                if let Ok(result) = self.send_to_accounts(&setting, id, &channels, true) {
                    sent.push(id.to_owned());
                    results.insert(id.to_owned(), result["crossposts"].clone());
                }
            }
        }
        Ok(json!({"sent": sent, "results": results}))
    }

    pub fn reset_scheduled_crossposts(&mut self, post_id: &str) -> Result<Vec<String>> {
        let listing = self.crossposts(post_id)?;
        let ids: Vec<String> = listing["crossposts"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|row| row["mode"] == "schedule")
            .filter_map(|row| row["channel_id"].as_str().map(str::to_owned))
            .collect();
        if ids.is_empty() {
            return Ok(ids);
        }
        let setting = self.buffer_setting()?;
        let channels = channels(&setting);
        let mut covered = Vec::new();
        for account in accounts(&setting)
            .iter()
            .filter(|account| provider(account) == "buffer")
        {
            let selected: Vec<&str> = channels
                .iter()
                .filter(|channel| channel["account_id"] == account["id"])
                .filter_map(|channel| channel["id"].as_str())
                .filter(|id| ids.iter().any(|selected| selected == id))
                .collect();
            if selected.is_empty() {
                continue;
            }
            let key = account["api_key"]
                .as_str()
                .context("buffer_not_connected")?;
            self.with_key(
                key,
                "POST",
                &format!("/posts/{post_id}/crossposts/cancel-schedule"),
                json!({"channels":selected}),
            )?;
            covered.extend(selected);
        }
        ensure!(covered.len() == ids.len(), "scheduled_post_has_buffer_jobs");
        Ok(ids)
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
    fn the_over_limit_part_starts_where_the_platform_stops_counting() {
        assert_eq!(overflow_start("bluesky", "abc", 3), None);
        assert_eq!(overflow_start("bluesky", "abcd", 3), Some(3));
        // Bluesky: a family emoji is one character but 8 UTF-16 units; the mark starts after it.
        assert_eq!(overflow_start("bluesky", "👨‍👩‍👧ab", 2), Some(9));
        // A link counts as a whole: it is marked from its start when it doesn't fit.
        let text = "see https://example.org/x";
        assert_eq!(overflow_start("mastodon", text, 10), Some(4));
        assert_eq!(overflow_start("mastodon", text, 27), None);
        // Instagram: a line break counts 2.
        assert_eq!(overflow_start("instagram", "a\nb", 2), Some(1));
        let long = "x".repeat(388);
        let p = problems(&json!({"id":"c1","service":"bluesky"}), &long, &[]);
        assert_eq!(p[0]["over_by"], 88);
        assert_eq!(p[0]["over_from"], 300);
        assert_eq!(p[0]["limit"], 300);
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
