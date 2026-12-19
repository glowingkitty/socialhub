//! Conferences: an event venue space, one parent event and sub-events imported from schedule
//! feeds (Frab/Pretalx JSON or XML, iCal). Deterministic and generic: a conference is one config
//! file (`catalog/conferences/*.json`). See docs/specs/conference-schedules.md.
use crate::{
    api::ApiQuery as Query,
    error::{ApiError, Result},
    gatherings,
    security::{current, opaque_id},
    state::AppState,
};
use anyhow::{bail, ensure, Context};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::get,
    Json, Router,
};
use chrono::{DateTime, Duration, Utc};
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use sha2::{Digest, Sha256};
use sqlx::{PgConnection, PgPool, Row};
use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicBool, Ordering};

pub const EVENT_FOOTER_DAYS: i64 = 14;
const MAX_FEED_BYTES: usize = 25 * 1024 * 1024;
const MAX_MODERATION_PER_RUN: usize = 600;
const MODERATION_PARALLEL: usize = 6;

// ───────────────────────────── config ─────────────────────────────

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq)]
#[serde(deny_unknown_fields)]
pub struct Source {
    pub name: String,
    pub url: String,
    #[serde(default)]
    pub licence: Option<String>,
    /// The credit line shown with the schedule ("Schedule data: …").
    #[serde(default)]
    pub attribution: Option<String>,
}

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq)]
#[serde(deny_unknown_fields)]
pub struct Venue {
    pub id: String,
    pub title: String,
    #[serde(default = "venue_category")]
    pub category: String,
    pub address: String,
    pub city: String,
    #[serde(default)]
    pub country: Option<String>,
    pub lat_e6: i64,
    pub lon_e6: i64,
    #[serde(default)]
    pub website: Option<String>,
    /// The venue shows on the Spaces map from this many days before the conference to as many after.
    #[serde(default = "one")]
    pub map_days_around: i64,
}
fn venue_category() -> String {
    "Event venue".into()
}
fn one() -> i64 {
    1
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq)]
#[serde(rename_all = "snake_case")]
pub enum Format {
    /// Frab/Pretalx `schedule.json` (v1 days/rooms, or the flat v2 `events` list).
    FrabJson,
    FrabXml,
    Ical,
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq)]
#[serde(rename_all = "snake_case")]
pub enum FeedKind {
    Official,
    SelfOrganised,
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Default)]
#[serde(rename_all = "snake_case")]
pub enum Moderation {
    /// Changed text goes through the moderation pipeline; anything but "allow" is held.
    #[default]
    Check,
    /// The operator reviewed this feed; no model call.
    Trusted,
}

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq)]
#[serde(deny_unknown_fields)]
pub struct Feed {
    pub id: String,
    pub format: Format,
    pub url: String,
    pub kind: FeedKind,
    /// The event's own page in the source: `{slug}`, `{guid}` (stable id), `{id}`.
    #[serde(default)]
    pub page_url: Option<String>,
    #[serde(default)]
    pub moderation: Moderation,
}

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq)]
#[serde(deny_unknown_fields)]
pub struct Config {
    pub id: String,
    pub name: String,
    pub short_name: String,
    #[serde(default)]
    pub description: String,
    pub timezone: String,
    pub starts_at: DateTime<chrono::FixedOffset>,
    pub ends_at: DateTime<chrono::FixedOffset>,
    #[serde(default)]
    pub ticket_required: bool,
    pub venue: Venue,
    pub source: Source,
    pub feeds: Vec<Feed>,
    #[serde(default)]
    pub interests: Vec<String>,
    #[serde(default = "sixty")]
    pub interval_before_minutes: i64,
    #[serde(default = "fifteen")]
    pub interval_during_minutes: i64,
}
fn sixty() -> i64 {
    60
}
fn fifteen() -> i64 {
    15
}

fn bounded(text: &str, max: usize) -> bool {
    !text.trim().is_empty() && text.chars().count() <= max && !text.chars().any(char::is_control)
}

pub fn https_url(url: &str) -> bool {
    url.len() <= 2000
        && url::Url::parse(url).is_ok_and(|u| {
            u.scheme() == "https"
                && u.host_str().is_some()
                && u.username().is_empty()
                && u.password().is_none()
        })
}

fn feed_url_ok(url: &str) -> bool {
    https_url(url)
        || url::Url::parse(url).is_ok_and(|u| {
            u.scheme() == "http" && matches!(u.host_str(), Some("127.0.0.1" | "localhost"))
        })
}

impl Config {
    pub fn parse(input: &[u8]) -> anyhow::Result<Config> {
        let config: Config = serde_json::from_slice(input).context("invalid conference config")?;
        config.validate()?;
        Ok(config)
    }

    pub fn validate(&self) -> anyhow::Result<()> {
        let id_ok = |id: &str| {
            (2..=40).contains(&id.len())
                && id
                    .bytes()
                    .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
        };
        ensure!(id_ok(&self.id), "invalid conference id");
        ensure!(
            bounded(&self.name, 120) && bounded(&self.short_name, 24),
            "invalid conference name"
        );
        ensure!(
            self.description.chars().count() <= 4000,
            "description too long"
        );
        ensure!(
            self.timezone.len() <= 64
                && self
                    .timezone
                    .chars()
                    .all(|c| c.is_ascii_alphanumeric() || "_/+-".contains(c))
                && !self.timezone.is_empty(),
            "invalid timezone"
        );
        ensure!(
            self.ends_at > self.starts_at && self.ends_at - self.starts_at <= Duration::days(31),
            "invalid conference dates"
        );
        opaque_id(&self.venue.id).map_err(|_| anyhow::anyhow!("invalid venue id"))?;
        ensure!(
            bounded(&self.venue.title, 200)
                && bounded(&self.venue.category, 80)
                && bounded(&self.venue.address, 300)
                && bounded(&self.venue.city, 120)
                && (-90_000_000..=90_000_000).contains(&self.venue.lat_e6)
                && (-180_000_000..=180_000_000).contains(&self.venue.lon_e6)
                && self.venue.website.as_deref().is_none_or(https_url)
                && self
                    .venue
                    .country
                    .as_deref()
                    .is_none_or(|c| c.len() == 2 && c.bytes().all(|b| b.is_ascii_uppercase()))
                && (0..=30).contains(&self.venue.map_days_around),
            "invalid venue"
        );
        ensure!(
            bounded(&self.source.name, 120)
                && https_url(&self.source.url)
                && self
                    .source
                    .licence
                    .as_deref()
                    .is_none_or(|l| bounded(l, 120))
                && self
                    .source
                    .attribution
                    .as_deref()
                    .is_none_or(|l| bounded(l, 300)),
            "invalid source"
        );
        ensure!(
            !self.feeds.is_empty() && self.feeds.len() <= 8,
            "a conference needs one to eight feeds"
        );
        let mut ids = HashSet::new();
        for feed in &self.feeds {
            ensure!(
                id_ok(&feed.id) && ids.insert(&feed.id),
                "invalid or duplicate feed id"
            );
            ensure!(feed_url_ok(&feed.url), "invalid feed URL {}", feed.id);
            ensure!(
                feed.page_url
                    .as_deref()
                    .is_none_or(|p| p.starts_with("https://") && p.len() <= 500),
                "invalid page_url {}",
                feed.id
            );
        }
        ensure!(
            (5..=1440).contains(&self.interval_during_minutes)
                && (5..=1440).contains(&self.interval_before_minutes),
            "invalid interval"
        );
        crate::interests::valid_place_ids(&self.interests)
            .map_err(|_| anyhow::anyhow!("invalid interests"))?;
        Ok(())
    }

    /// The parent event's id: the same for the same conference, always.
    pub fn event_id(&self) -> String {
        uuid_v5(&format!("conference:{}", self.id))
    }

    pub fn session_id(&self, feed: &str, external_id: &str) -> String {
        uuid_v5(&format!("conference:{}/{}/{}", self.id, feed, external_id))
    }

    /// How often feeds are fetched now; `None` once the conference is over (a day after the end).
    pub fn interval(&self, now: DateTime<Utc>) -> Option<Duration> {
        let (start, end) = (
            self.starts_at.with_timezone(&Utc) - Duration::days(1),
            self.ends_at.with_timezone(&Utc) + Duration::days(1),
        );
        if now > end {
            None
        } else if now >= start {
            Some(Duration::minutes(self.interval_during_minutes))
        } else {
            Some(Duration::minutes(self.interval_before_minutes))
        }
    }

    pub fn summary(&self, sessions: i64) -> Value {
        let day = |t: &DateTime<chrono::FixedOffset>| t.format("%Y-%m-%d").to_string();
        let mut source = json!({"name": self.source.name, "url": self.source.url});
        if let Some(l) = &self.source.licence {
            source["licence"] = json!(l);
        }
        source["attribution"] = json!(self
            .source
            .attribution
            .clone()
            .unwrap_or_else(|| format!("Schedule data: {}", self.source.name)));
        json!({"id": self.id, "name": self.name, "short_name": self.short_name,
            "parent_event_id": self.event_id(), "ticket_required": self.ticket_required,
            "timezone": self.timezone, "starts_on": day(&self.starts_at), "ends_on": day(&self.ends_at),
            "session_count": sessions, "source": source})
    }
}

pub fn load_dir(dir: &std::path::Path) -> anyhow::Result<Vec<Config>> {
    let mut configs = vec![];
    let mut files: Vec<_> = std::fs::read_dir(dir)
        .with_context(|| format!("conference config folder {}", dir.display()))?
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| p.extension().is_some_and(|e| e == "json"))
        .collect();
    files.sort();
    let mut ids = HashSet::new();
    for file in files {
        let config =
            Config::parse(&std::fs::read(&file)?).with_context(|| file.display().to_string())?;
        ensure!(
            ids.insert(config.id.clone()),
            "duplicate conference {}",
            config.id
        );
        configs.push(config);
    }
    Ok(configs)
}

pub fn config_dir() -> std::path::PathBuf {
    std::env::var("SOCIALHUB_CONFERENCE_DIR")
        .map(Into::into)
        .unwrap_or_else(|_| "catalog/conferences".into())
}

/// Version 5 style UUID over a fixed name space: the id of a feed item is a pure function of
/// (conference, feed, stable feed id).
pub fn uuid_v5(name: &str) -> String {
    let mut hash = sha1::Sha1::new();
    sha1::Digest::update(&mut hash, b"socialhub:");
    sha1::Digest::update(&mut hash, name.as_bytes());
    let digest = sha1::Digest::finalize(hash);
    let mut bytes = [0u8; 16];
    bytes.copy_from_slice(&digest[..16]);
    bytes[6] = (bytes[6] & 0x0f) | 0x50;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    uuid::Uuid::from_bytes(bytes).to_string()
}

// ───────────────────────────── parsing ─────────────────────────────

/// One schedule entry as the feed describes it.
#[derive(Clone, Debug, PartialEq, Default)]
pub struct Item {
    pub external_id: String,
    pub title: String,
    pub subtitle: Option<String>,
    pub text: String,
    pub starts_at: Option<DateTime<Utc>>,
    pub ends_at: Option<DateTime<Utc>>,
    pub room: Option<String>,
    pub track: Option<String>,
    pub session_type: Option<String>,
    pub speakers: Vec<String>,
    pub slug: Option<String>,
    pub url: Option<String>,
    pub cancelled: bool,
}

#[derive(Debug, Default, PartialEq)]
pub struct Parsed {
    pub items: Vec<Item>,
    /// Entries left out because they had no stable id or no title.
    pub skipped: usize,
}

fn clean(text: &str, max: usize) -> String {
    let text: String = text
        .replace("\r\n", "\n")
        .chars()
        .filter(|c| !c.is_control() || *c == '\n')
        .collect();
    let text = text.trim();
    text.chars().take(max).collect()
}

fn room_name(room: &str) -> Option<String> {
    let room = clean(room, 120).replace('\n', " ");
    let lower = room.to_lowercase();
    if room.is_empty()
        || matches!(
            lower.as_str(),
            "tbd" | "tba" | "n/a" | "-" | "?" | "to be announced" | "to be determined"
        )
    {
        None
    } else {
        Some(room)
    }
}

/// A string, or the first string of a language map `{"en": "…"}`.
fn text_of(v: &Value) -> Option<String> {
    match v {
        Value::String(s) => Some(s.clone()),
        Value::Number(n) => Some(n.to_string()),
        Value::Object(m) => ["en", "de", "name", "slug"]
            .iter()
            .find_map(|k| m.get(*k).and_then(text_of))
            .or_else(|| m.values().find_map(text_of)),
        _ => None,
    }
}

fn time(v: &Value) -> Option<DateTime<Utc>> {
    DateTime::parse_from_rfc3339(v.as_str()?)
        .ok()
        .map(|t| t.with_timezone(&Utc))
}

fn parse_duration(text: &str) -> Option<Duration> {
    let text = text.trim();
    let (days, rest) = match text.split_once('.') {
        Some((d, r)) if d.bytes().all(|b| b.is_ascii_digit()) && r.contains(':') => {
            (d.parse::<i64>().ok()?, r)
        }
        _ => (0, text),
    };
    let mut parts = rest.split(':');
    let hours: i64 = parts.next()?.parse().ok()?;
    let minutes: i64 = parts.next().unwrap_or("0").parse().ok()?;
    let seconds: i64 = parts.next().unwrap_or("0").parse().ok()?;
    Some(Duration::seconds(
        ((days * 24 + hours) * 60 + minutes) * 60 + seconds,
    ))
}

pub fn parse_frab_json(input: &[u8]) -> anyhow::Result<Parsed> {
    let root: Value = serde_json::from_slice(input).context("the schedule is not JSON")?;
    let schedule = root
        .get("schedule")
        .context("not a Frab/Pretalx schedule")?;
    let mut parsed = Parsed::default();
    let mut push = |item: Option<Item>| match item {
        Some(i) => parsed.items.push(i),
        None => parsed.skipped += 1,
    };
    if let Some(days) = schedule["conference"]["days"].as_array() {
        for day in days {
            let Some(rooms) = day["rooms"].as_object() else {
                continue;
            };
            for (room, events) in rooms {
                for event in events.as_array().into_iter().flatten() {
                    push(frab_event(event, Some(room)));
                }
            }
        }
    } else if let Some(events) = schedule["events"].as_array() {
        for event in events {
            push(frab_event(event, None));
        }
    } else {
        bail!("the schedule has no days or events");
    }
    Ok(parsed)
}

fn frab_event(e: &Value, room: Option<&str>) -> Option<Item> {
    let external_id = e["guid"]
        .as_str()
        .filter(|g| !g.is_empty())
        .map(str::to_owned)
        .or_else(|| text_of(&e["id"]))?;
    let title = text_of(&e["title"]).map(|t| clean(&t, 200))?;
    if title.is_empty() {
        return None;
    }
    let starts_at = time(&e["date"]).or_else(|| time(&e["start"]));
    let ends_at = time(&e["end"]).or_else(|| {
        let d = parse_duration(e["duration"].as_str()?)?;
        Some(starts_at? + d)
    });
    let abstract_ = text_of(&e["abstract"]).unwrap_or_default();
    let description = text_of(&e["description"]).unwrap_or_default();
    let text = match (abstract_.trim(), description.trim()) {
        ("", d) => d.to_owned(),
        (a, "") => a.to_owned(),
        (a, d) if a == d => a.to_owned(),
        (a, d) => format!("{a}\n\n{d}"),
    };
    let room = text_of(&e["room"])
        .or_else(|| text_of(&e["location"]))
        .or_else(|| room.map(str::to_owned))
        .as_deref()
        .and_then(room_name);
    let speakers = ["persons", "participants"]
        .iter()
        .filter_map(|k| e[*k].as_array())
        .flatten()
        .filter_map(|p| text_of(&p["public_name"]).or_else(|| text_of(&p["name"])))
        .map(|n| clean(&n, 120))
        .filter(|n| !n.is_empty())
        .take(12)
        .collect();
    Some(Item {
        external_id,
        title,
        subtitle: text_of(&e["subtitle"])
            .map(|s| clean(&s, 200))
            .filter(|s| !s.is_empty()),
        text: clean(&text, 4000),
        starts_at,
        ends_at,
        room,
        track: text_of(&e["track"])
            .map(|s| clean(&s, 80))
            .filter(|s| !s.is_empty()),
        session_type: text_of(&e["type"])
            .map(|s| clean(&s, 80))
            .filter(|s| !s.is_empty()),
        speakers,
        slug: text_of(&e["slug"]).filter(|s| !s.is_empty()),
        url: text_of(&e["url"]).filter(|u| https_url(u)),
        cancelled: false,
    })
}

// A small, tolerant XML reader: enough for Frab's regular `schedule.xml`.
#[derive(Debug, PartialEq)]
enum Token {
    Start(String, Vec<(String, String)>, bool),
    End(String),
    Text(String),
}

fn unescape_xml(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(i) = rest.find('&') {
        out.push_str(&rest[..i]);
        rest = &rest[i..];
        let Some(end) = rest.find(';').filter(|e| *e <= 10) else {
            out.push('&');
            rest = &rest[1..];
            continue;
        };
        let entity = &rest[1..end];
        let ch = match entity {
            "amp" => Some('&'),
            "lt" => Some('<'),
            "gt" => Some('>'),
            "quot" => Some('"'),
            "apos" => Some('\''),
            e if e.starts_with("#x") => u32::from_str_radix(&e[2..], 16)
                .ok()
                .and_then(char::from_u32),
            e if e.starts_with('#') => e[1..].parse().ok().and_then(char::from_u32),
            _ => None,
        };
        match ch {
            Some(c) => {
                out.push(c);
                rest = &rest[end + 1..];
            }
            None => {
                out.push('&');
                rest = &rest[1..];
            }
        }
    }
    out.push_str(rest);
    out
}

fn tokenize(xml: &str) -> anyhow::Result<Vec<Token>> {
    let mut tokens = vec![];
    let mut rest = xml;
    while !rest.is_empty() {
        if let Some(stripped) = rest.strip_prefix("<![CDATA[") {
            let end = stripped.find("]]>").context("unterminated CDATA")?;
            tokens.push(Token::Text(stripped[..end].to_owned()));
            rest = &stripped[end + 3..];
        } else if let Some(stripped) = rest.strip_prefix("<!--") {
            let end = stripped.find("-->").context("unterminated comment")?;
            rest = &stripped[end + 3..];
        } else if rest.starts_with("<?") || rest.starts_with("<!") {
            let end = rest.find('>').context("unterminated declaration")?;
            rest = &rest[end + 1..];
        } else if let Some(stripped) = rest.strip_prefix("</") {
            let end = stripped.find('>').context("unterminated tag")?;
            tokens.push(Token::End(stripped[..end].trim().to_owned()));
            rest = &stripped[end + 1..];
        } else if let Some(stripped) = rest.strip_prefix('<') {
            let mut quote = None;
            let mut end = None;
            for (i, c) in stripped.char_indices() {
                match (quote, c) {
                    (None, '"' | '\'') => quote = Some(c),
                    (Some(q), c) if c == q => quote = None,
                    (None, '>') => {
                        end = Some(i);
                        break;
                    }
                    _ => {}
                }
            }
            let end = end.context("unterminated tag")?;
            let mut body = &stripped[..end];
            let empty = body.ends_with('/');
            if empty {
                body = &body[..body.len() - 1];
            }
            let name_end = body.find(char::is_whitespace).unwrap_or(body.len());
            let name = body[..name_end].to_owned();
            let mut attributes = vec![];
            let mut attr = body[name_end..].trim_start();
            while let Some(eq) = attr.find('=') {
                let key = attr[..eq].trim().to_owned();
                let value = attr[eq + 1..].trim_start();
                let Some(q) = value.chars().next().filter(|c| *c == '"' || *c == '\'') else {
                    break;
                };
                let Some(close) = value[1..].find(q) else {
                    break;
                };
                attributes.push((key, unescape_xml(&value[1..1 + close])));
                attr = value[close + 2..].trim_start();
            }
            tokens.push(Token::Start(name, attributes, empty));
            rest = &stripped[end + 1..];
        } else {
            let end = rest.find('<').unwrap_or(rest.len());
            tokens.push(Token::Text(unescape_xml(&rest[..end])));
            rest = &rest[end..];
        }
    }
    Ok(tokens)
}

pub fn parse_frab_xml(input: &[u8]) -> anyhow::Result<Parsed> {
    let xml = std::str::from_utf8(input).context("the schedule is not UTF-8")?;
    let tokens = tokenize(xml)?;
    ensure!(
        tokens
            .iter()
            .any(|t| matches!(t, Token::Start(n, _, _) if n == "schedule")),
        "not a Frab schedule"
    );
    struct Open {
        attributes: Vec<(String, String)>,
        fields: HashMap<String, String>,
        persons: Vec<String>,
        /// Depth of the stack when the event opened.
        base: usize,
    }
    let mut parsed = Parsed::default();
    let mut room: Option<String> = None;
    let mut stack: Vec<String> = vec![];
    let mut open: Option<Open> = None;
    for token in tokens {
        match token {
            Token::Start(name, attributes, empty) => {
                if open.is_none() && name == "event" && !empty {
                    open = Some(Open {
                        attributes,
                        fields: HashMap::new(),
                        persons: vec![],
                        base: stack.len(),
                    });
                } else if open.is_none() && name == "room" {
                    room = attributes
                        .iter()
                        .find(|a| a.0 == "name")
                        .map(|a| a.1.clone());
                }
                if !empty {
                    stack.push(name);
                }
            }
            Token::Text(text) => {
                if let Some(o) = open.as_mut() {
                    let rel: Vec<&str> = stack[o.base + 1..].iter().map(String::as_str).collect();
                    match rel.as_slice() {
                        [field] => o
                            .fields
                            .entry((*field).to_owned())
                            .or_default()
                            .push_str(&text),
                        ["persons", "person"] => o.persons.push(text),
                        _ => {}
                    }
                }
            }
            Token::End(name) => {
                stack.pop();
                if open.as_ref().is_some_and(|o| o.base == stack.len()) && name == "event" {
                    let o = open.take().unwrap();
                    let attr =
                        |k: &str| o.attributes.iter().find(|a| a.0 == k).map(|a| a.1.clone());
                    let field = |k: &str| {
                        o.fields
                            .get(k)
                            .map(|v| v.trim().to_owned())
                            .filter(|v| !v.is_empty())
                    };
                    let item = (|| {
                        let external_id = attr("guid")
                            .filter(|g| !g.is_empty())
                            .or_else(|| attr("id"))?;
                        let title = clean(&field("title")?, 200);
                        if title.is_empty() {
                            return None;
                        }
                        let starts_at = field("date").and_then(|d| time(&json!(d)));
                        let ends_at = starts_at
                            .zip(field("duration").and_then(|d| parse_duration(&d)))
                            .map(|(s, d)| s + d);
                        let abstract_ = field("abstract").unwrap_or_default();
                        let description = field("description").unwrap_or_default();
                        let text = match (abstract_.as_str(), description.as_str()) {
                            ("", d) => d.to_owned(),
                            (a, "") => a.to_owned(),
                            (a, d) if a == d => a.to_owned(),
                            (a, d) => format!("{a}\n\n{d}"),
                        };
                        Some(Item {
                            external_id,
                            title,
                            subtitle: field("subtitle")
                                .map(|s| clean(&s, 200))
                                .filter(|s| !s.is_empty()),
                            text: clean(&text, 4000),
                            starts_at,
                            ends_at,
                            room: field("room")
                                .or_else(|| room.clone())
                                .as_deref()
                                .and_then(room_name),
                            track: field("track").map(|s| clean(&s, 80)),
                            session_type: field("type").map(|s| clean(&s, 80)),
                            speakers: o
                                .persons
                                .iter()
                                .map(|p| clean(p, 120))
                                .filter(|p| !p.is_empty())
                                .take(12)
                                .collect(),
                            slug: field("slug"),
                            url: field("url").filter(|u| https_url(u)),
                            cancelled: false,
                        })
                    })();
                    match item {
                        Some(i) => parsed.items.push(i),
                        None => parsed.skipped += 1,
                    }
                } else if open.is_none() && name == "room" {
                    room = None;
                }
            }
        }
    }
    Ok(parsed)
}

fn ical_unescape(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    let mut chars = value.chars();
    while let Some(c) = chars.next() {
        if c == '\\' {
            match chars.next() {
                Some('n' | 'N') => out.push('\n'),
                Some(other) => out.push(other),
                None => {}
            }
        } else {
            out.push(c);
        }
    }
    out
}

fn ical_time(value: &str) -> Option<DateTime<Utc>> {
    let value = value.trim();
    let naive =
        chrono::NaiveDateTime::parse_from_str(value.strip_suffix('Z')?, "%Y%m%dT%H%M%S").ok()?;
    Some(naive.and_utc())
}

pub fn parse_ical(input: &[u8]) -> anyhow::Result<Parsed> {
    let text = std::str::from_utf8(input).context("the calendar is not UTF-8")?;
    ensure!(text.contains("BEGIN:VCALENDAR"), "not an iCalendar");
    let mut lines: Vec<String> = vec![];
    for line in text.replace("\r\n", "\n").split('\n') {
        if let Some(continued) = line.strip_prefix([' ', '\t']) {
            if let Some(last) = lines.last_mut() {
                last.push_str(continued);
                continue;
            }
        }
        lines.push(line.to_owned());
    }
    let mut parsed = Parsed::default();
    let mut current: Option<HashMap<String, String>> = None;
    for line in lines {
        if line == "BEGIN:VEVENT" {
            current = Some(HashMap::new());
        } else if line == "END:VEVENT" {
            let Some(fields) = current.take() else {
                continue;
            };
            let get = |k: &str| {
                fields
                    .get(k)
                    .map(|v| ical_unescape(v))
                    .filter(|v| !v.trim().is_empty())
            };
            let item = (|| {
                let external_id = get("UID")?;
                let title = clean(&get("SUMMARY")?, 200);
                if title.is_empty() {
                    return None;
                }
                let starts_at = get("DTSTART").and_then(|t| ical_time(&t));
                let ends_at = get("DTEND").and_then(|t| ical_time(&t));
                let track = get("CATEGORIES").and_then(|c| {
                    c.split(',')
                        .map(str::trim)
                        .find(|c| !c.is_empty() && !c.eq_ignore_ascii_case("official"))
                        .map(|c| clean(c, 80))
                });
                Some(Item {
                    external_id,
                    title,
                    subtitle: None,
                    text: clean(&get("DESCRIPTION").unwrap_or_default(), 4000),
                    starts_at,
                    ends_at,
                    room: get("LOCATION").as_deref().and_then(room_name),
                    track,
                    session_type: None,
                    speakers: vec![],
                    slug: get("URL").and_then(|u| {
                        url::Url::parse(&u)
                            .ok()?
                            .path_segments()?
                            .rfind(|s| !s.is_empty())
                            .map(str::to_owned)
                    }),
                    url: get("URL").filter(|u| https_url(u)),
                    cancelled: get("STATUS").is_some_and(|s| s.eq_ignore_ascii_case("cancelled")),
                })
            })();
            match item {
                Some(i) => parsed.items.push(i),
                None => parsed.skipped += 1,
            }
        } else if let Some(fields) = current.as_mut() {
            if let Some((name, value)) = line.split_once(':') {
                let key = name.split(';').next().unwrap_or(name).to_ascii_uppercase();
                fields.entry(key).or_insert_with(|| value.to_owned());
            }
        }
    }
    Ok(parsed)
}

pub fn parse(format: Format, input: &[u8]) -> anyhow::Result<Parsed> {
    match format {
        Format::FrabJson => parse_frab_json(input),
        Format::FrabXml => parse_frab_xml(input),
        Format::Ical => parse_ical(input),
    }
}

// ───────────────────────────── applying ─────────────────────────────

#[derive(Debug, Default, Clone, Serialize, PartialEq)]
pub struct Stats {
    pub added: usize,
    pub updated: usize,
    pub unchanged: usize,
    pub cancelled: usize,
    pub restored: usize,
    pub unscheduled: usize,
    pub skipped: usize,
    pub held: usize,
    pub pending: usize,
    /// The feed looks truncated: nothing was cancelled.
    pub suspicious: bool,
    pub locked: bool,
}

fn page_url(conf: &Config, feed: &Feed, item: &Item) -> String {
    if let Some(pattern) = &feed.page_url {
        let slug = item.slug.clone();
        if (!pattern.contains("{slug}") || slug.is_some()) && pattern.len() < 400 {
            let enc =
                |s: &str| url::form_urlencoded::byte_serialize(s.as_bytes()).collect::<String>();
            let url = pattern
                .replace("{slug}", &enc(slug.as_deref().unwrap_or("")))
                .replace("{guid}", &enc(&item.external_id))
                .replace("{id}", &enc(&item.external_id));
            if https_url(&url) {
                return url;
            }
        }
    }
    item.url
        .clone()
        .filter(|u| https_url(u))
        .unwrap_or_else(|| conf.source.url.clone())
}

fn sub_payload(conf: &Config, item: &Item, starts: DateTime<Utc>, ends: DateTime<Utc>) -> Value {
    let mut place = json!({"space_id": conf.venue.id, "address": conf.venue.address});
    if let Some(room) = &item.room {
        place["label"] = json!(room);
    }
    let mut p = json!({
        "title": item.title, "text": item.text,
        "starts_at": starts.to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
        "ends_at": ends.to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
        "timezone": conf.timezone, "place": place,
        "parent_event_id": conf.event_id(), "ticket_required": conf.ticket_required,
        "room": item.room, "speakers": item.speakers,
    });
    for (key, value) in [
        ("subtitle", &item.subtitle),
        ("track", &item.track),
        ("session_type", &item.session_type),
    ] {
        if let Some(value) = value {
            p[key] = json!(value);
        }
    }
    p
}

fn hash(parts: &[&Value]) -> String {
    let mut h = Sha256::new();
    for p in parts {
        h.update(serde_json::to_vec(p).unwrap_or_default());
        h.update([0]);
    }
    hex::encode(h.finalize())
}

fn text_hash(item: &Item) -> String {
    hash(&[&json!([
        item.title,
        item.subtitle,
        item.text,
        item.speakers,
        item.track
    ])])
}

fn search_text(conf: &Config, item: &Item) -> String {
    let mut parts = vec![
        item.title.clone(),
        conf.short_name.clone(),
        conf.name.clone(),
    ];
    parts.extend(item.subtitle.clone());
    parts.extend(item.speakers.clone());
    parts.extend(item.room.clone());
    parts.extend(item.track.clone());
    parts.extend(item.session_type.clone());
    parts.push(item.text.chars().take(600).collect());
    parts.join(" ").to_lowercase()
}

struct Existing {
    id: String,
    content_hash: Option<String>,
    starts_at: DateTime<Utc>,
    ends_at: DateTime<Utc>,
    room: Option<String>,
    cancelled_at: Option<DateTime<Utc>>,
    scheduled: bool,
    moderation_state: String,
    moderation_hash: Option<String>,
}

/// Write the parent event, venue space and conference row for a config (idempotent).
pub async fn sync_config(pool: PgPool, conf: Config) -> anyhow::Result<()> {
    let conf = &conf;
    conf.validate()?;
    let mut tx = pool.begin().await?;
    let v = &conf.venue;
    let (from, until) = (
        conf.starts_at.with_timezone(&Utc) - Duration::days(v.map_days_around),
        conf.ends_at.with_timezone(&Utc) + Duration::days(v.map_days_around),
    );
    let saved = sqlx::query("INSERT INTO spaces (id,title,category,description,address,city,lat_e6,lon_e6,source_name,source_url,
            source_licence,website,country,kind,active_from,active_until)
        VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,'venue',$14,$15) ON CONFLICT (id) DO UPDATE SET
        title=excluded.title,category=excluded.category,description=excluded.description,address=excluded.address,
        city=excluded.city,lat_e6=excluded.lat_e6,lon_e6=excluded.lon_e6,source_name=excluded.source_name,
        source_url=excluded.source_url,source_licence=excluded.source_licence,website=excluded.website,
        country=excluded.country,kind='venue',active_from=excluded.active_from,active_until=excluded.active_until
        WHERE spaces.owner_id IS NULL")
        .bind(&v.id).bind(&v.title).bind(&v.category).bind(format!("Venue of {}.", conf.name))
        .bind(&v.address).bind(&v.city).bind(v.lat_e6).bind(v.lon_e6)
        .bind(&conf.source.name).bind(&conf.source.url).bind(&conf.source.licence)
        .bind(&v.website).bind(&v.country).bind(from).bind(until)
        .execute(&mut *tx).await?;
    ensure!(
        saved.rows_affected() == 1,
        "venue ID belongs to an account: {}",
        v.id
    );

    let mut place = json!({"space_id": v.id, "label": v.title, "address": v.address, "lat_e6": v.lat_e6, "lon_e6": v.lon_e6});
    if v.title.chars().count() > 120 {
        place["label"] = json!(v.title.chars().take(120).collect::<String>());
    }
    let payload = json!({
        "title": conf.name, "text": conf.description,
        "starts_at": conf.starts_at.with_timezone(&Utc).to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
        "ends_at": conf.ends_at.with_timezone(&Utc).to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
        "timezone": conf.timezone, "place": place, "ticket_required": conf.ticket_required,
        "interests": conf.interests,
    });
    let when = gatherings::event_when(&payload, None).map_err(|e| anyhow::anyhow!(e.detail))?;
    let event_id = conf.event_id();
    sqlx::query("INSERT INTO community_events (id,source_name,source_url,starts_at,ends_at,interests,payload,space_id,conference_id,ticket_required)
        VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) ON CONFLICT (id) DO UPDATE SET
        source_name=excluded.source_name,source_url=excluded.source_url,starts_at=excluded.starts_at,ends_at=excluded.ends_at,
        interests=excluded.interests,payload=excluded.payload,space_id=excluded.space_id,conference_id=excluded.conference_id,
        ticket_required=excluded.ticket_required")
        .bind(&event_id).bind(&conf.source.name).bind(&conf.source.url).bind(when.starts_at).bind(when.ends_at)
        .bind(&conf.interests).bind(&payload).bind(&v.id).bind(&conf.id).bind(conf.ticket_required)
        .execute(&mut *tx).await?;
    sqlx::query("INSERT INTO conferences (id,config,event_id,space_id) VALUES ($1,$2,$3,$4) ON CONFLICT (id) DO UPDATE SET
        config=excluded.config,event_id=excluded.event_id,space_id=excluded.space_id,updated_at=now()")
        .bind(&conf.id).bind(serde_json::to_value(conf)?).bind(&event_id).bind(&v.id)
        .execute(&mut *tx).await?;
    for feed in &conf.feeds {
        sqlx::query("INSERT INTO conference_feeds (conference_id,feed_id) VALUES ($1,$2) ON CONFLICT DO NOTHING")
            .bind(&conf.id).bind(&feed.id).execute(&mut *tx).await?;
    }
    tx.commit().await?;
    Ok(())
}

enum Check {
    Allowed,
    Held,
    Pending,
}

async fn moderate(state: &AppState, item: &Item) -> Check {
    let mut text = format!("{}\n{}", item.title, item.text);
    if let Some(s) = &item.subtitle {
        text = format!("{s}\n{text}");
    }
    if !item.speakers.is_empty() {
        text.push('\n');
        text.push_str(&item.speakers.join(", "));
    }
    match crate::moderation_flow::check(state, "public_post", &text, vec![]).await {
        Ok(v) if v.outcome == crate::moderation::Outcome::Allow => Check::Allowed,
        Ok(_) => Check::Held,
        Err(_) => Check::Pending,
    }
}

/// Apply one feed's items: upsert by stable id, detect time and room changes, cancel what vanished.
pub async fn apply(
    state: &AppState,
    conf: &Config,
    feed: &Feed,
    parsed: Parsed,
) -> anyhow::Result<Stats> {
    use futures_util::StreamExt;
    let now = state.now();
    let mut stats = Stats {
        skipped: parsed.skipped,
        ..Stats::default()
    };
    // The same stable id twice in one feed: the last entry wins.
    let mut by_id: HashMap<String, Item> = HashMap::new();
    for item in parsed.items {
        by_id.insert(item.external_id.clone(), item);
    }
    let mut items: Vec<Item> = by_id.into_values().collect();
    items.sort_by(|a, b| a.external_id.cmp(&b.external_id));

    let rows = sqlx::query("SELECT id,external_id,content_hash,starts_at,ends_at,room,cancelled_at,scheduled,moderation_state,moderation_hash,revision
        FROM community_events WHERE conference_id=$1 AND feed_id=$2")
        .bind(&conf.id).bind(&feed.id).fetch_all(&state.pool).await?;
    let mut existing: HashMap<String, Existing> = rows
        .iter()
        .map(|r| {
            (
                r.get::<String, _>("external_id"),
                Existing {
                    id: r.get("id"),
                    content_hash: r.get("content_hash"),
                    starts_at: r.get("starts_at"),
                    ends_at: r.get("ends_at"),
                    room: r.get("room"),
                    cancelled_at: r.get("cancelled_at"),
                    scheduled: r.get("scheduled"),
                    moderation_state: r.get("moderation_state"),
                    moderation_hash: r.get("moderation_hash"),
                },
            )
        })
        .collect();

    // Text that changed goes through the moderation pipeline first (outside the transaction).
    let mut verdicts: HashMap<String, Check> = HashMap::new();
    if feed.moderation == Moderation::Check {
        let todo: Vec<&Item> = items
            .iter()
            .filter(|i| {
                i.starts_at.is_some()
                    && existing
                        .get(&i.external_id)
                        .is_none_or(|e| e.moderation_hash.as_deref() != Some(&text_hash(i)))
            })
            .take(MAX_MODERATION_PER_RUN)
            .collect();
        let results: Vec<(String, Check)> = futures_util::stream::iter(todo)
            .map(|i| async move { (i.external_id.clone(), moderate(state, i).await) })
            .buffer_unordered(MODERATION_PARALLEL)
            .collect()
            .await;
        verdicts.extend(results);
    }

    let mut tx = state.pool.begin().await?;
    let lock: bool = sqlx::query_scalar("SELECT pg_try_advisory_xact_lock(hashtext($1))")
        .bind(format!("conference:{}:{}", conf.id, feed.id))
        .fetch_one(&mut *tx)
        .await?;
    if !lock {
        stats.locked = true;
        return Ok(stats);
    }
    let event_id = conf.event_id();
    let mut seen = HashSet::new();
    for item in &items {
        seen.insert(item.external_id.clone());
        let known = existing.remove(&item.external_id);
        let th = text_hash(item);
        let (state_name, mod_hash) = if feed.moderation == Moderation::Trusted {
            ("allowed", Some(th.clone()))
        } else {
            match verdicts.get(&item.external_id) {
                Some(Check::Allowed) => ("allowed", Some(th.clone())),
                Some(Check::Held) => ("held", Some(th.clone())),
                Some(Check::Pending) => ("pending", None),
                None => match &known {
                    Some(k) if k.moderation_hash.as_deref() == Some(&th) => {
                        (static_state(&k.moderation_state), Some(th.clone()))
                    }
                    _ => ("pending", None),
                },
            }
        };
        match state_name {
            "held" => stats.held += 1,
            "pending" => stats.pending += 1,
            _ => {}
        }
        let Some(starts) = item.starts_at else {
            // No time at all: hidden until the feed gives one.
            if let Some(k) = known {
                if k.scheduled {
                    sqlx::query("UPDATE community_events SET scheduled=false WHERE id=$1")
                        .bind(&k.id)
                        .execute(&mut *tx)
                        .await?;
                    stats.unscheduled += 1;
                }
            } else {
                stats.skipped += 1;
            }
            continue;
        };
        let mut ends = item
            .ends_at
            .filter(|e| *e > starts)
            .unwrap_or(starts + Duration::hours(1));
        if ends - starts > Duration::days(31) {
            ends = starts + Duration::days(31);
        }
        let payload = sub_payload(conf, item, starts, ends);
        let url = page_url(conf, feed, item);
        let content = hash(&[&payload, &json!(url), &json!(item.cancelled)]);
        let search = search_text(conf, item);
        let id = conf.session_id(&feed.id, &item.external_id);
        match known {
            None => {
                let cancelled_at = item.cancelled.then_some(now);
                sqlx::query("INSERT INTO community_events (id,source_name,source_url,starts_at,ends_at,interests,payload,space_id,parent_id,
                        conference_id,feed_id,external_id,ticket_required,room,scheduled,cancelled_at,content_hash,moderation_hash,
                        moderation_state,search_text)
                    VALUES ($1,$2,$3,$4,$5,'{}',$6,$7,$8,$9,$10,$11,$12,$13,true,$14,$15,$16,$17,$18)")
                    .bind(&id).bind(&conf.source.name).bind(&url).bind(starts).bind(ends).bind(&payload)
                    .bind(&conf.venue.id).bind(&event_id).bind(&conf.id).bind(&feed.id).bind(&item.external_id)
                    .bind(conf.ticket_required).bind(&item.room).bind(cancelled_at).bind(&content)
                    .bind(&mod_hash).bind(state_name).bind(&search)
                    .execute(&mut *tx).await?;
                stats.added += 1;
            }
            Some(k) => {
                let same = k.content_hash.as_deref() == Some(&content)
                    && k.scheduled
                    && k.cancelled_at.is_some() == item.cancelled
                    && k.moderation_state == state_name
                    && k.moderation_hash == mod_hash;
                if same {
                    stats.unchanged += 1;
                    continue;
                }
                let time_changed = k.starts_at != starts || k.ends_at != ends;
                let room_changed = k.room != item.room;
                let restored = k.cancelled_at.is_some() && !item.cancelled;
                let newly_cancelled = k.cancelled_at.is_none() && item.cancelled;
                let kind = if newly_cancelled {
                    Some("cancelled")
                } else if restored {
                    Some("restored")
                } else if k.scheduled && time_changed && room_changed {
                    Some("time_room")
                } else if k.scheduled && time_changed {
                    Some("time")
                } else if k.scheduled && room_changed {
                    Some("room")
                } else {
                    None
                };
                let cancelled_at = if item.cancelled {
                    k.cancelled_at.or(Some(now))
                } else {
                    None
                };
                let mut q = String::from("UPDATE community_events SET source_name=$2,source_url=$3,starts_at=$4,ends_at=$5,payload=$6,
                    space_id=$7,ticket_required=$8,room=$9,scheduled=true,cancelled_at=$10,content_hash=$11,moderation_hash=$12,
                    moderation_state=$13,search_text=$14");
                if kind.is_some() {
                    q.push_str(",revision=revision+1,last_change=$15,last_change_at=$16");
                }
                q.push_str(" WHERE id=$1");
                let change = json!({"kind": kind, "at": now.to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
                    "previous": {"starts_at": k.starts_at.to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
                                 "ends_at": k.ends_at.to_rfc3339_opts(chrono::SecondsFormat::Secs, true), "room": k.room}});
                let mut query = sqlx::query(&q)
                    .bind(&k.id)
                    .bind(&conf.source.name)
                    .bind(&url)
                    .bind(starts)
                    .bind(ends)
                    .bind(&payload)
                    .bind(&conf.venue.id)
                    .bind(conf.ticket_required)
                    .bind(&item.room)
                    .bind(cancelled_at)
                    .bind(&content)
                    .bind(&mod_hash)
                    .bind(state_name)
                    .bind(&search);
                if kind.is_some() {
                    query = query.bind(change).bind(now);
                }
                query.execute(&mut *tx).await?;
                if newly_cancelled {
                    stats.cancelled += 1;
                } else if restored {
                    stats.restored += 1;
                } else {
                    stats.updated += 1;
                }
            }
        }
    }

    // What the feed no longer lists is cancelled, never deleted, unless the feed looks truncated.
    let total_active_before = rows
        .iter()
        .filter(|r| {
            r.get::<Option<DateTime<Utc>>, _>("cancelled_at").is_none()
                && r.get::<bool, _>("scheduled")
        })
        .count();
    if items.is_empty() || (total_active_before >= 10 && items.len() * 2 < total_active_before) {
        stats.suspicious = !existing.is_empty();
    } else {
        for (_, k) in existing
            .iter()
            .filter(|(_, k)| k.cancelled_at.is_none() && k.scheduled)
        {
            let change = json!({"kind": "cancelled", "at": now.to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
                "previous": {"starts_at": k.starts_at.to_rfc3339_opts(chrono::SecondsFormat::Secs, true),
                             "ends_at": k.ends_at.to_rfc3339_opts(chrono::SecondsFormat::Secs, true), "room": k.room}});
            sqlx::query("UPDATE community_events SET cancelled_at=$2,revision=revision+1,last_change=$3,last_change_at=$2 WHERE id=$1")
                .bind(&k.id).bind(now).bind(change).execute(&mut *tx).await?;
            stats.cancelled += 1;
        }
    }
    tx.commit().await?;
    Ok(stats)
}

fn static_state(state: &str) -> &'static str {
    match state {
        "held" => "held",
        "pending" => "pending",
        _ => "allowed",
    }
}

// ───────────────────────────── fetching and the worker ─────────────────────────────

pub struct Fetched {
    pub body: Option<Vec<u8>>,
    pub etag: Option<String>,
    pub last_modified: Option<String>,
}

pub async fn fetch(
    url: &str,
    etag: Option<&str>,
    last_modified: Option<&str>,
) -> anyhow::Result<Fetched> {
    ensure!(feed_url_ok(url), "invalid feed URL");
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(40))
        .user_agent("SocialHub-schedule-importer/1 (public schedule feeds, conditional requests)")
        .redirect(reqwest::redirect::Policy::limited(3))
        .build()?;
    let mut request = client.get(url);
    if let Some(e) = etag {
        request = request.header("If-None-Match", e);
    }
    if let Some(m) = last_modified {
        request = request.header("If-Modified-Since", m);
    }
    let mut response = request.send().await?;
    let header = |name: &str| {
        response
            .headers()
            .get(name)
            .and_then(|v| v.to_str().ok())
            .map(str::to_owned)
    };
    let (etag, last_modified) = (header("etag"), header("last-modified"));
    if response.status() == reqwest::StatusCode::NOT_MODIFIED {
        return Ok(Fetched {
            body: None,
            etag,
            last_modified,
        });
    }
    ensure!(
        response.status().is_success(),
        "the feed answered HTTP {}",
        response.status()
    );
    let mut body = Vec::new();
    while let Some(chunk) = response.chunk().await? {
        body.extend_from_slice(&chunk);
        ensure!(
            body.len() <= MAX_FEED_BYTES,
            "the feed is larger than 25 MB"
        );
    }
    Ok(Fetched {
        body: Some(body),
        etag,
        last_modified,
    })
}

/// Stats (none when not modified), item count, ETag and Last-Modified.
type FeedOutcome = (Option<Stats>, usize, Option<String>, Option<String>);

/// Fetch, parse and apply one feed, and record the outcome.
pub async fn run_feed(state: &AppState, conf: &Config, feed: &Feed) -> Value {
    let started = state.now();
    let prior = sqlx::query(
        "SELECT etag,last_modified FROM conference_feeds WHERE conference_id=$1 AND feed_id=$2",
    )
    .bind(&conf.id)
    .bind(&feed.id)
    .fetch_optional(&state.pool)
    .await
    .ok()
    .flatten();
    let (etag, modified): (Option<String>, Option<String>) = prior
        .map(|r| (r.get("etag"), r.get("last_modified")))
        .unwrap_or((None, None));
    let outcome: anyhow::Result<FeedOutcome> = async {
        let fetched = fetch(&feed.url, etag.as_deref(), modified.as_deref()).await?;
        let Some(body) = fetched.body else {
            return Ok((
                None,
                0,
                fetched.etag.or(etag.clone()),
                fetched.last_modified.or(modified.clone()),
            ));
        };
        let parsed = parse(feed.format, &body)?;
        let count = parsed.items.len();
        let stats = apply(state, conf, feed, parsed).await?;
        Ok((Some(stats), count, fetched.etag, fetched.last_modified))
    }
    .await;
    let (status, error, items, stats, etag, modified) = match outcome {
        Ok((stats, count, etag, modified)) => {
            let status = match &stats {
                None => "not_modified",
                Some(s) if s.suspicious => "suspicious",
                Some(_) => "ok",
            };
            (status, None, count as i32, stats, etag, modified)
        }
        Err(e) => (
            "error",
            Some(format!("{e:#}").chars().take(500).collect::<String>()),
            0,
            None,
            etag,
            modified,
        ),
    };
    let ok = status == "ok" || status == "not_modified";
    let _ = sqlx::query("UPDATE conference_feeds SET last_attempt_at=$3,last_success_at=CASE WHEN $4 THEN $3 ELSE last_success_at END,
            etag=CASE WHEN $4 THEN $5 ELSE etag END,last_modified=CASE WHEN $4 THEN $6 ELSE last_modified END,
            last_status=$7,last_error=$8,items=CASE WHEN $4 AND $9>0 THEN $9 ELSE items END
        WHERE conference_id=$1 AND feed_id=$2")
        .bind(&conf.id).bind(&feed.id).bind(started).bind(ok).bind(etag).bind(modified)
        .bind(status).bind(&error).bind(items)
        .execute(&state.pool).await;
    json!({"conference": conf.id, "feed": feed.id, "status": status, "error": error, "items": items, "stats": stats})
}

/// One pass over every configured conference: sync changed configs, fetch the feeds that are due
/// (or all of them with `force`).
pub async fn run(state: &AppState, configs: &[Config], force: bool) -> anyhow::Result<Vec<Value>> {
    let now = state.now();
    let mut out = vec![];
    for conf in configs {
        let stored: Option<Value> =
            sqlx::query_scalar("SELECT config FROM conferences WHERE id=$1")
                .bind(&conf.id)
                .fetch_optional(&state.pool)
                .await?;
        if stored.as_ref() != Some(&serde_json::to_value(conf)?) {
            sync_config(state.pool.clone(), conf.clone()).await?;
        }
        let interval = match conf.interval(now) {
            Some(i) => i,
            None if force => Duration::minutes(0),
            None => continue,
        };
        for feed in &conf.feeds {
            let last: Option<DateTime<Utc>> = sqlx::query_scalar(
                "SELECT last_attempt_at FROM conference_feeds WHERE conference_id=$1 AND feed_id=$2",
            )
            .bind(&conf.id)
            .bind(&feed.id)
            .fetch_one(&state.pool)
            .await?;
            if force || last.is_none_or(|l| l + interval <= now) {
                out.push(run_feed(state, conf, feed).await);
            }
        }
    }
    Ok(out)
}

static RUNNING: AtomicBool = AtomicBool::new(false);

/// Called by the worker loop: starts a background pass unless one is running. Never blocks maintenance.
pub fn tick(state: &AppState) {
    let dir = config_dir();
    if !dir.is_dir() || RUNNING.swap(true, Ordering::SeqCst) {
        return;
    }
    let state = state.clone();
    let handle = tokio::runtime::Handle::current();
    // A plain thread that drives the pass: it never blocks the maintenance loop, and the pass
    // itself needs no `Send` future.
    std::thread::spawn(move || {
        handle.block_on(async {
            match load_dir(&dir) {
                Ok(configs) => match run(&state, &configs, false).await {
                    Ok(done) => {
                        for line in done
                            .iter()
                            .filter(|d| d["status"] != "ok" && d["status"] != "not_modified")
                        {
                            eprintln!("conference feed: {line}");
                        }
                    }
                    Err(e) => eprintln!("conference sync failed: {e:#}"),
                },
                Err(e) => eprintln!("conference config: {e:#}"),
            }
        });
        RUNNING.store(false, Ordering::SeqCst);
    });
}

// ───────────────────────────── views and endpoints ─────────────────────────────

const COLUMNS: &str = "e.id,e.source_name,e.source_url,e.payload,e.space_id,e.parent_id,e.conference_id,e.feed_id,e.revision,
    e.cancelled_at,e.last_change,e.last_change_at,e.room,e.ticket_required,e.starts_at";

async fn conferences(c: &mut PgConnection, ids: &[String]) -> Result<HashMap<String, Value>> {
    if ids.is_empty() {
        return Ok(HashMap::new());
    }
    let rows = sqlx::query("SELECT c.id,c.config,(SELECT count(*) FROM community_events s WHERE s.parent_id=c.event_id AND s.scheduled
            AND s.hidden_at IS NULL AND s.moderation_state='allowed') AS sessions
        FROM conferences c WHERE c.id=ANY($1)")
        .bind(ids)
        .fetch_all(&mut *c)
        .await?;
    let mut out = HashMap::new();
    for r in rows {
        if let Ok(conf) = serde_json::from_value::<Config>(r.get("config")) {
            out.insert(
                r.get::<String, _>("id"),
                json!({"conf": serde_json::to_value(&conf).unwrap_or(Value::Null),
                "summary": conf.summary(r.get("sessions"))}),
            );
        }
    }
    Ok(out)
}

fn view(r: &sqlx::postgres::PgRow, confs: &HashMap<String, Value>) -> Value {
    let mut item: Value = r.get("payload");
    let url: String = r.get("source_url");
    let conference_id: Option<String> = r.get("conference_id");
    let feed_id: Option<String> = r.get("feed_id");
    let cancelled_at: Option<DateTime<Utc>> = r.get("cancelled_at");
    item["ticket_required"] = json!(r.get::<bool, _>("ticket_required"));
    item["external"] = json!({"url": url});
    let mut v = json!({"id": r.get::<String,_>("id"), "kind": "event", "visibility": "public", "body_access": "available",
        "listing_source": {"name": r.get::<String,_>("source_name"), "url": url}, "space_id": r.get::<Option<String>,_>("space_id")});
    if let Some(feed) = &feed_id {
        item["room"] = json!(r.get::<Option<String>, _>("room"));
        item["cancelled"] = json!(cancelled_at.is_some());
        let kind = conference_id
            .as_ref()
            .and_then(|c| confs.get(c))
            .and_then(|c| c["conf"]["feeds"].as_array())
            .and_then(|f| f.iter().find(|f| f["id"] == json!(feed)))
            .map(|f| f["kind"].clone())
            .unwrap_or(Value::Null);
        let at: Option<DateTime<Utc>> = r.get("last_change_at");
        let recent = at.is_some_and(|t| t > Utc::now() - Duration::days(EVENT_FOOTER_DAYS))
            || cancelled_at.is_some();
        v["imported"] = json!({"feed_kind": kind, "revision": r.get::<i32,_>("revision"), "cancelled": cancelled_at.is_some(),
            "change": if recent { r.get::<Option<Value>,_>("last_change").unwrap_or(Value::Null) } else { Value::Null },
            "page_url": url});
    }
    v["item"] = item;
    if let Some(summary) = conference_id.as_ref().and_then(|c| confs.get(c)) {
        v["conference"] = summary["summary"].clone();
    }
    v
}

/// One imported event (a session or a conference's parent) as the API shows it, or `None` when
/// the id is not a conference event.
pub async fn event(c: &mut PgConnection, id: &str) -> Result<Option<Value>> {
    let q = format!("SELECT {COLUMNS},space_photo_list(e.space_id,1) AS photos FROM community_events e
        WHERE e.id=$1 AND e.conference_id IS NOT NULL AND e.hidden_at IS NULL AND e.scheduled AND e.moderation_state='allowed'");
    let Some(row) = sqlx::query(&q).bind(id).fetch_optional(&mut *c).await? else {
        return Ok(None);
    };
    let confs = conferences(
        c,
        &[row
            .get::<Option<String>, _>("conference_id")
            .unwrap_or_default()],
    )
    .await?;
    let mut v = view(&row, &confs);
    v["space_photos"] = row.get::<Value, _>("photos");
    Ok(Some(v))
}

/// Add the `conference` summary to parent events in a list of community listings.
pub async fn decorate(c: &mut PgConnection, views: &mut [Value]) -> Result<()> {
    let ids: Vec<String> = views
        .iter()
        .filter_map(|v| v["id"].as_str().map(str::to_owned))
        .collect();
    let rows = sqlx::query("SELECT e.id,e.conference_id FROM community_events e WHERE e.id=ANY($1) AND e.conference_id IS NOT NULL")
        .bind(&ids).fetch_all(&mut *c).await?;
    let wanted: HashMap<String, String> = rows
        .iter()
        .map(|r| (r.get("id"), r.get("conference_id")))
        .collect();
    let confs = conferences(c, &wanted.values().cloned().collect::<Vec<_>>()).await?;
    for v in views {
        if let Some(conf) = v["id"]
            .as_str()
            .and_then(|i| wanted.get(i))
            .and_then(|c| confs.get(c))
        {
            v["conference"] = conf["summary"].clone();
            v["item"]["ticket_required"] = conf["summary"]["ticket_required"].clone();
        }
    }
    Ok(())
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/events/search", get(search))
        .route("/public/events/search", get(public_search))
        .route("/events/{id}/schedule", get(schedule))
        .route("/public/events/{id}/schedule", get(public_schedule))
}

#[derive(Deserialize)]
struct SearchQuery {
    q: String,
    #[serde(default = "twenty")]
    limit: i64,
}
fn twenty() -> i64 {
    20
}

async fn search(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<SearchQuery>,
) -> Result<Json<Value>> {
    current(&s, &h).await?;
    run_search(s, q).await
}
async fn public_search(
    State(s): State<AppState>,
    Query(q): Query<SearchQuery>,
) -> Result<Json<Value>> {
    run_search(s, q).await
}

fn like_pattern(word: &str) -> String {
    let escaped: String = word
        .chars()
        .flat_map(|c| match c {
            '%' | '_' | '\\' => vec!['\\', c],
            c => vec![c],
        })
        .collect();
    format!("%{escaped}%")
}

/// Upcoming conference events (parents and sessions) and catalog listings whose text contains every word.
async fn run_search(s: AppState, q: SearchQuery) -> Result<Json<Value>> {
    if !(1..=50).contains(&q.limit) {
        return Err(ApiError::invalid("invalid_page"));
    }
    let words: Vec<String> =
        q.q.to_lowercase()
            .split_whitespace()
            .filter(|w| !w.is_empty())
            .take(6)
            .map(like_pattern)
            .collect();
    if q.q.trim().chars().count() < 2 || q.q.chars().count() > 100 || words.is_empty() {
        return Err(ApiError::invalid("invalid_query"));
    }
    let mut c = s.pool.acquire().await?;
    let sql = format!("SELECT {COLUMNS},space_photo_list(e.space_id,1) AS photos FROM community_events e
        WHERE e.hidden_at IS NULL AND e.scheduled AND e.moderation_state='allowed' AND e.cancelled_at IS NULL AND e.ends_at>now()
          AND NOT EXISTS (SELECT 1 FROM unnest($1::text[]) w WHERE e.search_text NOT LIKE w)
        ORDER BY (lower(e.payload->>'title') LIKE $2) DESC, e.parent_id IS NULL DESC, e.starts_at, e.id LIMIT $3");
    let rows = sqlx::query(&sql)
        .bind(&words)
        .bind(&words[0])
        .bind(q.limit)
        .fetch_all(&mut *c)
        .await?;
    let ids: Vec<String> = rows
        .iter()
        .filter_map(|r| r.get::<Option<String>, _>("conference_id"))
        .collect();
    let confs = conferences(&mut c, &ids).await?;
    let mut results: Vec<Value> = rows
        .iter()
        .map(|r| {
            let mut v = view(r, &confs);
            v["space_photos"] = r.get::<Value, _>("photos");
            v
        })
        .collect();
    decorate(&mut c, &mut results).await?;
    Ok(Json(json!({"results": results})))
}

async fn schedule(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    current(&s, &h).await?;
    run_schedule(s, id).await
}
async fn public_schedule(State(s): State<AppState>, Path(id): Path<String>) -> Result<Json<Value>> {
    run_schedule(s, id).await
}

/// A parent event's whole programme: sessions with a time, cancelled ones marked, held ones left out.
async fn run_schedule(s: AppState, id: String) -> Result<Json<Value>> {
    if !crate::community_catalog::is_event_id(&id) {
        return Err(ApiError::unavailable());
    }
    let mut c = s.pool.acquire().await?;
    let conference_id: Option<String> = sqlx::query_scalar(
        "SELECT conference_id FROM community_events WHERE id=$1 AND parent_id IS NULL AND hidden_at IS NULL",
    )
    .bind(&id)
    .fetch_optional(&mut *c)
    .await?
    .flatten();
    let conference_id = conference_id.ok_or_else(ApiError::unavailable)?;
    let confs = conferences(&mut c, std::slice::from_ref(&conference_id)).await?;
    let sql = format!("SELECT {COLUMNS} FROM community_events e
        WHERE e.parent_id=$1 AND e.scheduled AND e.hidden_at IS NULL AND e.moderation_state='allowed'
        ORDER BY e.starts_at, e.room NULLS LAST, e.id");
    let rows = sqlx::query(&sql).bind(&id).fetch_all(&mut *c).await?;
    let sessions: Vec<Value> = rows.iter().map(|r| view(r, &confs)).collect();
    Ok(Json(
        json!({"conference": confs.get(&conference_id).map(|c| c["summary"].clone()),
        "sessions": sessions, "generated_at": s.now().to_rfc3339_opts(chrono::SecondsFormat::Secs, true)}),
    ))
}

/// What `conference-sync` prints.
pub fn report(done: &[Value]) -> Value {
    let mut m = Map::new();
    m.insert("feeds".into(), json!(done));
    Value::Object(m)
}

// ───────────────────────────── unit tests ─────────────────────────────

#[cfg(test)]
mod tests {
    use super::*;

    const ICAL: &str = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:Opening\\, Ceremony\r\nDTSTART:20261227T100000Z\r\nDTEND:20261227T103000Z\r\nUID:67fc59ed-a487-5e7c-97bf-1a508a460e10\r\nCATEGORIES:official,Community\r\nLOCATION:access\r\nURL:https://example.org/hub/event/opening/\r\nDESCRIPTION:Line one\\nline\r\n  two\r\nEND:VEVENT\r\nBEGIN:VEVENT\r\nSUMMARY:No room\r\nDTSTART:20261227T110000Z\r\nUID:b\r\nLOCATION:TBA\r\nSTATUS:CANCELLED\r\nEND:VEVENT\r\nBEGIN:VEVENT\r\nSUMMARY:No time\r\nUID:c\r\nEND:VEVENT\r\nBEGIN:VEVENT\r\nSUMMARY:No id\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n";

    #[test]
    fn ical_parses_unfolds_and_flags() {
        let p = parse_ical(ICAL.as_bytes()).unwrap();
        assert_eq!((p.items.len(), p.skipped), (3, 1));
        let a = &p.items[0];
        assert_eq!(a.title, "Opening, Ceremony");
        assert_eq!(a.room.as_deref(), Some("access"));
        assert_eq!(a.track.as_deref(), Some("Community"));
        assert_eq!(a.slug.as_deref(), Some("opening"));
        assert_eq!(a.text, "Line one\nline two");
        assert_eq!(
            a.starts_at.unwrap().to_rfc3339(),
            "2026-12-27T10:00:00+00:00"
        );
        assert!(p.items[1].cancelled && p.items[1].room.is_none() && p.items[1].ends_at.is_none());
        assert!(p.items[2].starts_at.is_none());
    }

    #[test]
    fn frab_json_v1_and_v2() {
        let v1 = br#"{"schedule":{"conference":{"days":[{"rooms":{"Hall A":[
            {"guid":"g1","id":7,"date":"2026-12-27T11:30:00+01:00","duration":"01:00","title":"Talk","abstract":"A","description":"D",
             "persons":[{"public_name":"Ada"}],"slug":"talk","type":"Workshop","track":"Hacking"},
            {"id":8,"date":null,"title":"Later","room":"TBD"}, {"title":"No id"}]}}]}}}"#;
        let p = parse_frab_json(v1).unwrap();
        assert_eq!((p.items.len(), p.skipped), (2, 1));
        assert_eq!(p.items[0].external_id, "g1");
        assert_eq!(p.items[0].room.as_deref(), Some("Hall A"));
        assert_eq!(p.items[0].text, "A\n\nD");
        assert_eq!(
            p.items[0].ends_at.unwrap() - p.items[0].starts_at.unwrap(),
            Duration::hours(1)
        );
        assert_eq!(p.items[0].speakers, vec!["Ada"]);
        assert_eq!(p.items[1].external_id, "8");
        assert!(p.items[1].starts_at.is_none());
        let v2 = br#"{"schedule":{"events":[{"guid":"x","start":"2026-12-27T11:30:00+01:00","end":"2026-12-27T12:00:00+01:00",
            "title":"Flat","description":{"en":"Hi"},"location":{"name":"online"},"participants":[{"name":"Bo"}]}]}}"#;
        let p = parse_frab_json(v2).unwrap();
        assert_eq!(p.items[0].room.as_deref(), Some("online"));
        assert_eq!(p.items[0].text, "Hi");
        assert!(parse_frab_json(b"{}").is_err());
    }

    #[test]
    fn frab_xml_parses_entities_rooms_and_persons() {
        let xml = r#"<?xml version="1.0"?><schedule><conference><title>X</title></conference>
          <day index="1"><room name="Hall &amp; B" guid="r"><event guid="e1" id="5"><date>2026-12-27T11:30:00+01:00</date>
            <duration>00:45</duration><title>Tom &amp; Jerry</title><abstract><![CDATA[Cats <b>&</b>]]></abstract>
            <persons><person id="1">Ada</person><person id="2">Bo</person></persons><type>talk</type></event>
            <event id="6"><title>Second</title><room>Other</room></event></room></day></schedule>"#;
        let p = parse_frab_xml(xml.as_bytes()).unwrap();
        assert_eq!(p.items.len(), 2);
        let a = &p.items[0];
        assert_eq!(
            (a.external_id.as_str(), a.title.as_str()),
            ("e1", "Tom & Jerry")
        );
        assert_eq!(a.room.as_deref(), Some("Hall & B"));
        assert_eq!(a.text, "Cats <b>&</b>");
        assert_eq!(a.speakers, vec!["Ada", "Bo"]);
        assert_eq!(
            a.ends_at.unwrap() - a.starts_at.unwrap(),
            Duration::minutes(45)
        );
        assert_eq!(p.items[1].room.as_deref(), Some("Other"));
        assert!(p.items[1].starts_at.is_none());
        assert!(parse_frab_xml(b"<nope/>").is_err());
    }

    #[test]
    fn ids_are_stable_valid_event_ids_and_independent_of_time_or_room() {
        let a = uuid_v5("conference:x/f/guid-1");
        assert_eq!(a, uuid_v5("conference:x/f/guid-1"));
        assert_ne!(a, uuid_v5("conference:x/f/guid-2"));
        assert!(crate::community_catalog::is_event_id(&a));
    }

    #[test]
    fn page_url_prefers_the_pattern_then_the_item_then_the_source() {
        let conf = sample();
        let mut feed = conf.feeds[0].clone();
        let item = Item {
            external_id: "g".into(),
            slug: Some("my-talk".into()),
            url: Some("https://other.example/x".into()),
            ..Item::default()
        };
        feed.page_url = Some("https://example.org/e/{slug}/".into());
        assert_eq!(
            page_url(&conf, &feed, &item),
            "https://example.org/e/my-talk/"
        );
        feed.page_url = None;
        assert_eq!(page_url(&conf, &feed, &item), "https://other.example/x");
        let bare = Item {
            external_id: "g".into(),
            ..Item::default()
        };
        assert_eq!(page_url(&conf, &feed, &bare), conf.source.url);
    }

    #[test]
    fn config_is_validated_and_interval_follows_the_dates() {
        let conf = sample();
        conf.validate().unwrap();
        let before = "2026-12-01T00:00:00Z".parse().unwrap();
        let during = "2026-12-28T00:00:00Z".parse().unwrap();
        let after = "2027-01-05T00:00:00Z".parse().unwrap();
        assert_eq!(conf.interval(before), Some(Duration::minutes(60)));
        assert_eq!(conf.interval(during), Some(Duration::minutes(15)));
        assert_eq!(conf.interval(after), None);
        let mut bad = conf.clone();
        bad.feeds[0].url = "http://evil.example/x".into();
        assert!(bad.validate().is_err());
        let mut bad = conf;
        bad.id = "Not Valid".into();
        assert!(bad.validate().is_err());
    }

    pub(crate) fn sample() -> Config {
        Config::parse(
            br#"{"id":"demo-con","name":"Demo Con","short_name":"DC","timezone":"Europe/Berlin",
            "starts_at":"2026-12-27T00:00:00+01:00","ends_at":"2026-12-31T00:00:00+01:00","ticket_required":true,
            "venue":{"id":"3f4a5b6c-7d8e-4f90-8a1b-2c3d4e5f6a7b","title":"Demo Hall","address":"Example Street 1, Hamburg","city":"Hamburg",
                     "lat_e6":53562300,"lon_e6":9975600},
            "source":{"name":"Demo Org","url":"https://example.org/schedule/","licence":"CC BY 4.0"},
            "feeds":[{"id":"main","format":"ical","url":"https://example.org/feed.ics","kind":"official"}]}"#,
        )
        .unwrap()
    }
}
