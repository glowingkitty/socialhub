//! Display models: the core's JSON views turned into typed rows for rendering. Parsing only;
//! every decision about keys, sync and trust stays in `socialhub-client-core`.
use serde_json::Value;
use socialhub_client_core::grouping::{Placed, Point, Tier};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Relation {
    You,
    Close,
    Met,
    /// A SocialHub member you follow or found, not met yet.
    None,
}
impl Relation {
    pub fn tier(self) -> Tier {
        match self {
            Relation::You => Tier::You,
            Relation::Close => Tier::Close,
            Relation::Met | Relation::None => Tier::Met,
        }
    }
    pub fn label(self) -> &'static str {
        match self {
            Relation::You => "You",
            Relation::Close => "Close friend",
            Relation::Met => "Met",
            Relation::None => "Not met yet",
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct LinkedAccount {
    pub platform: String,
    pub label: String,
    pub href: Option<String>,
    pub note: Option<String>,
}

/// A row of the People list: a saved (encrypted) contact, a SocialHub connection, or both
/// when a saved contact links to the member.
#[derive(Clone, Debug, PartialEq)]
pub struct Person {
    /// Stable key: `contact:<id>` or `member:<account id>`.
    pub key: String,
    pub name: String,
    pub username: Option<String>,
    pub contact_id: Option<String>,
    pub account_id: Option<String>,
    pub relation: Relation,
    pub city: Option<String>,
    pub point: Option<Point>,
    pub home_cities: Vec<String>,
    pub met_at: Option<String>,
    pub met_date: Option<String>,
    pub phone: Option<String>,
    pub email: Option<String>,
    pub notes: Option<String>,
    pub accounts: Vec<LinkedAccount>,
    pub preferred: Option<String>,
    pub following: bool,
    pub pending_request: bool,
    /// Contact sync state: "synced" or "pending".
    pub sync: Option<String>,
}
impl Person {
    pub fn placed(&self) -> Placed {
        Placed {
            city: self.city.clone(),
            point: self.point,
        }
    }
    pub fn is_contact(&self) -> bool {
        self.contact_id.is_some()
    }
    pub fn is_member(&self) -> bool {
        self.account_id.is_some()
    }
}

pub fn initials(name: &str) -> String {
    let mut out: String = name
        .split_whitespace()
        .filter_map(|w| w.chars().next())
        .take(2)
        .collect();
    if out.is_empty() {
        out.push('?');
    }
    out.to_uppercase()
}

fn s(v: &Value) -> Option<String> {
    v.as_str()
        .map(str::trim)
        .filter(|x| !x.is_empty())
        .map(String::from)
}

fn place_point(v: &Value) -> Option<Point> {
    let lat = v["latitude"]
        .as_f64()
        .or_else(|| v["lat_e6"].as_i64().map(|x| x as f64 / 1e6))?;
    let lon = v["longitude"]
        .as_f64()
        .or_else(|| v["lon_e6"].as_i64().map(|x| x as f64 / 1e6))?;
    Some(Point {
        latitude: lat,
        longitude: lon,
    })
}

/// A saved contact from `Client::contacts_list` / `contact_show` (contact_model::view shape).
pub fn person_from_contact(v: &Value) -> Person {
    let home: Vec<String> = v["home_cities"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|c| s(&c["name"]))
        .collect();
    let first_home = &v["home_cities"][0];
    let met = &v["met"];
    let city = home
        .first()
        .cloned()
        .or_else(|| s(&v["home_address"]["city"]))
        .or_else(|| s(&met["city"]));
    let point = place_point(first_home)
        .or_else(|| place_point(&v["home_address"]))
        .or_else(|| place_point(met));
    let accounts = v["accounts"]
        .as_array()
        .into_iter()
        .flatten()
        .map(|a| LinkedAccount {
            platform: s(&a["platform"]).unwrap_or_else(|| "link".into()),
            label: s(&a["label"]).unwrap_or_default(),
            href: s(&a["href"]),
            note: s(&a["note"]),
        })
        .collect();
    let met_at = s(&met["name"]).map(|n| match s(&met["city"]) {
        Some(c) if !n.contains(&c) => format!("{n}, {c}"),
        _ => n,
    });
    let id = s(&v["id"]).unwrap_or_default();
    Person {
        key: format!("contact:{id}"),
        name: s(&v["name"]).unwrap_or_else(|| "Unnamed contact".into()),
        username: None,
        contact_id: Some(id),
        account_id: None,
        relation: if v["relationship"] == "close_friend" {
            Relation::Close
        } else {
            Relation::Met
        },
        city,
        point,
        home_cities: home,
        met_at,
        met_date: s(&met["date"]),
        phone: s(&v["phone"]),
        email: s(&v["email"]),
        notes: s(&v["notes"]),
        accounts,
        preferred: s(&v["preferred_messenger"]["label"]).map(|l| {
            format!(
                "{} {l}",
                s(&v["preferred_messenger"]["platform"]).unwrap_or_default()
            )
        }),
        following: false,
        pending_request: false,
        sync: s(&v["sync"]),
    }
}

/// A SocialHub connection from `/connections` (`{peer, close, …}`).
pub fn person_from_connection(v: &Value) -> Person {
    let peer = &v["peer"];
    let id = s(&peer["id"]).unwrap_or_default();
    let username = s(&peer["username"]);
    Person {
        key: format!("member:{id}"),
        name: username.clone().unwrap_or_else(|| "Member".into()),
        username,
        contact_id: None,
        account_id: Some(id),
        relation: if v["close"] == true {
            Relation::Close
        } else {
            Relation::Met
        },
        city: None,
        point: None,
        home_cities: vec![],
        met_at: None,
        met_date: None,
        phone: None,
        email: None,
        notes: None,
        accounts: vec![],
        preferred: None,
        following: false,
        pending_request: false,
        sync: None,
    }
}

/// Merge saved contacts and connections. A contact whose linked accounts include a SocialHub
/// handle matching a connection's username shows as one person.
pub fn merge_people(contacts: Vec<Person>, members: Vec<Person>) -> Vec<Person> {
    let mut out = contacts;
    for m in members {
        let handle = m.username.clone().unwrap_or_default().to_lowercase();
        let found = out.iter_mut().find(|c| {
            !handle.is_empty()
                && c.accounts.iter().any(|a| {
                    (a.platform == "socialhub"
                        && a.label.trim_start_matches('@').to_lowercase() == handle)
                        || a.href.as_deref().is_some_and(|h| {
                            h.to_lowercase()
                                .trim_end_matches('/')
                                .ends_with(&format!("/@{handle}"))
                        })
                })
        });
        match found {
            Some(c) => {
                c.account_id = m.account_id;
                c.username = m.username;
                if m.relation == Relation::Close {
                    c.relation = Relation::Close;
                }
            }
            None => out.push(m),
        }
    }
    out
}

#[derive(Clone, Debug, PartialEq)]
pub struct Comment {
    pub id: String,
    pub author: String,
    pub author_id: String,
    pub text: String,
    pub created_at: Option<i64>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Post {
    pub id: String,
    pub author: String,
    pub author_id: String,
    pub text: String,
    pub created_at: Option<i64>,
    /// "public", "met" or "close" (from the audience epoch), "restricted" or "unreadable".
    pub audience: String,
    pub readable: bool,
    pub error: Option<String>,
    pub location: Option<String>,
    pub point: Option<Point>,
    pub likes: u32,
    pub liked: bool,
    pub comments: Vec<Comment>,
    pub comments_loaded: bool,
}

/// A `Client::post_view` value. `audience_of` maps an epoch id to "met"/"close" when known.
pub fn post_from_view(v: &Value, audience_of: &dyn Fn(&str) -> Option<String>) -> Post {
    let access = v["body_access"].as_str().unwrap_or("unreadable");
    let readable = access == "available";
    let audience = if !readable {
        access.to_string()
    } else if v["visibility"] == "public" {
        "public".into()
    } else {
        v["epoch_id"]
            .as_str()
            .and_then(audience_of)
            .unwrap_or_else(|| "met".into())
    };
    let loc = &v["location"];
    Post {
        id: s(&v["id"]).unwrap_or_default(),
        author: s(&v["author"]).unwrap_or_else(|| "Someone".into()),
        author_id: s(&v["author_id"]).unwrap_or_default(),
        text: if readable {
            s(&v["text"]).unwrap_or_default()
        } else if access == "restricted" {
            s(&v["notice"]).unwrap_or_else(|| "Restricted reply".into())
        } else {
            "This post couldn't be decrypted on this device.".into()
        },
        created_at: v["created_at"].as_str().and_then(parse_rfc3339),
        audience,
        readable,
        error: s(&v["error"]),
        location: s(&loc["label"]),
        point: place_point(loc),
        likes: v["likes"].as_u64().unwrap_or(0) as u32,
        liked: v["liked"] == true,
        comments: vec![],
        comments_loaded: false,
    }
}

pub fn comment_from_view(v: &Value) -> Comment {
    let p = post_from_view(v, &|_| None);
    Comment {
        id: p.id,
        author: p.author,
        author_id: p.author_id,
        text: p.text,
        created_at: p.created_at,
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Event {
    pub id: String,
    pub title: String,
    pub description: String,
    pub venue: Option<String>,
    pub city: Option<String>,
    pub point: Option<Point>,
    pub starts_at: Option<i64>,
    pub ends_at: Option<i64>,
    pub url: Option<String>,
    pub going: Vec<String>,
    pub joined: bool,
}

pub fn event_from_api(v: &Value) -> Event {
    Event {
        id: s(&v["id"]).unwrap_or_default(),
        title: s(&v["title"]).unwrap_or_else(|| "Untitled event".into()),
        description: s(&v["description"]).unwrap_or_default(),
        venue: s(&v["venue"]),
        city: s(&v["city"]),
        point: place_point(v),
        starts_at: v["starts_at"].as_str().and_then(parse_rfc3339),
        ends_at: v["ends_at"].as_str().and_then(parse_rfc3339),
        url: s(&v["external_url"]),
        going: v["going"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(s)
            .collect(),
        joined: v["joined"] == true,
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Space {
    pub id: String,
    pub title: String,
    pub category: String,
    pub description: String,
    pub address: Option<String>,
    pub hours: Option<String>,
    pub city: Option<String>,
    pub point: Option<Point>,
    pub saved: bool,
    pub saves: u32,
}

pub fn space_from_api(v: &Value) -> Space {
    Space {
        id: s(&v["id"]).unwrap_or_default(),
        title: s(&v["title"]).unwrap_or_else(|| "Untitled space".into()),
        category: s(&v["category"]).unwrap_or_default(),
        description: s(&v["description"]).unwrap_or_default(),
        address: s(&v["address"]),
        hours: s(&v["hours"]),
        city: s(&v["city"]),
        point: place_point(v),
        saved: v["saved"] == true,
        saves: v["saves"].as_u64().unwrap_or(0) as u32,
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Message {
    pub id: String,
    pub author: String,
    pub mine: bool,
    pub text: String,
    pub created_at: Option<i64>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Chat {
    pub id: String,
    pub title: String,
    pub members: Vec<String>,
    pub unread: u32,
    pub messages: Vec<Message>,
    pub last_at: Option<i64>,
}
impl Chat {
    pub fn preview(&self) -> String {
        self.messages
            .last()
            .map(|m| {
                if m.mine {
                    format!("You: {}", m.text)
                } else {
                    m.text.clone()
                }
            })
            .unwrap_or_else(|| "No messages yet".into())
    }
}

/// A message from `Client::history` (`{id, sequence, sender, created_at, body:{text}}`).
pub fn message_from_history(v: &Value, me: &str) -> Message {
    let author = s(&v["sender"]).unwrap_or_default();
    let raw = v["body"]["text"].as_str().unwrap_or("");
    // Attachments travel as a JSON text body; show their file name.
    let text = serde_json::from_str::<Value>(raw)
        .ok()
        .and_then(|j| s(&j["attachment"]["filename"]).map(|f| format!("📎 {f}")))
        .unwrap_or_else(|| raw.to_string());
    Message {
        id: s(&v["id"]).unwrap_or_default(),
        mine: author == me,
        author,
        text,
        created_at: v["created_at"].as_str().and_then(parse_rfc3339),
    }
}

/// RFC 3339 → Unix seconds (UTC). Accepts `Z` or `±hh:mm` and fractional seconds.
pub fn parse_rfc3339(v: &str) -> Option<i64> {
    let b = v.as_bytes();
    if b.len() < 19 || b[4] != b'-' || b[7] != b'-' || !(b[10] == b'T' || b[10] == b' ') {
        return None;
    }
    let num = |r: std::ops::Range<usize>| v.get(r)?.parse::<i64>().ok();
    let (y, mo, d) = (num(0..4)?, num(5..7)?, num(8..10)?);
    let (h, mi, se) = (num(11..13)?, num(14..16)?, num(17..19)?);
    let mut rest = &v[19..];
    if let Some(r) = rest.strip_prefix('.') {
        let digits = r.chars().take_while(char::is_ascii_digit).count();
        rest = &r[digits..];
    }
    let offset = match rest {
        "" | "Z" | "z" => 0,
        o if o.len() == 6 => {
            let sign = if o.starts_with('-') { -1 } else { 1 };
            sign * (o[1..3].parse::<i64>().ok()? * 3600 + o[4..6].parse::<i64>().ok()? * 60)
        }
        _ => return None,
    };
    Some(days_from_civil(y, mo, d) * 86_400 + h * 3600 + mi * 60 + se - offset)
}

/// Howard Hinnant's days-from-civil.
pub fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let doy = (153 * (m + if m > 2 { -3 } else { 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

pub fn civil_from_days(z: i64) -> (i64, i64, i64) {
    let z = z + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    (if m <= 2 { y + 1 } else { y }, m, d)
}

const MONTHS: [&str; 12] = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
];
const WEEKDAYS: [&str; 7] = [
    "Monday",
    "Tuesday",
    "Wednesday",
    "Thursday",
    "Friday",
    "Saturday",
    "Sunday",
];

fn hm(t: i64) -> String {
    let s = t.rem_euclid(86_400);
    format!("{:02}:{:02}", s / 3600, s % 3600 / 60)
}

/// The web demo's post time wording: "2 min ago", "3 hours ago", "Yesterday, 11:40",
/// "Monday, 10:00", "Oct 12". `offset_s` is the local UTC offset.
pub fn relative_time(t: i64, now: i64, offset_s: i64) -> String {
    let age = now - t;
    if age < 60 {
        return "Just now".into();
    }
    if age < 3600 {
        return format!("{} min ago", age / 60);
    }
    if age < 6 * 3600 {
        let h = age / 3600;
        return format!("{h} hour{} ago", if h == 1 { "" } else { "s" });
    }
    let (lt, ln) = (t + offset_s, now + offset_s);
    let (day, today) = (lt.div_euclid(86_400), ln.div_euclid(86_400));
    if day == today {
        return format!("Today, {}", hm(lt));
    }
    if day == today - 1 {
        return format!("Yesterday, {}", hm(lt));
    }
    if day > today - 7 {
        return format!("{}, {}", WEEKDAYS[(day + 3).rem_euclid(7) as usize], hm(lt));
    }
    let (_, m, d) = civil_from_days(day);
    format!("{} {d}", MONTHS[(m - 1) as usize])
}

/// Event wording: "Fri, Oct 23" and "18:00–21:00".
pub fn event_when(start: i64, end: Option<i64>, offset_s: i64) -> (String, String) {
    let ls = start + offset_s;
    let day = ls.div_euclid(86_400);
    let (_, m, d) = civil_from_days(day);
    let wd = &WEEKDAYS[(day + 3).rem_euclid(7) as usize][..3];
    let date = format!("{wd}, {} {d}", MONTHS[(m - 1) as usize]);
    let time = match end {
        Some(e) => format!("{}–{}", hm(ls), hm(e + offset_s)),
        None => hm(ls),
    };
    (date, time)
}

/// Chat list time: "10:28" today, "Yesterday", weekday, or "Oct 12".
pub fn chat_time(t: i64, now: i64, offset_s: i64) -> String {
    let (lt, ln) = (t + offset_s, now + offset_s);
    let (day, today) = (lt.div_euclid(86_400), ln.div_euclid(86_400));
    if day == today {
        hm(lt)
    } else if day == today - 1 {
        "Yesterday".into()
    } else if day > today - 7 {
        WEEKDAYS[(day + 3).rem_euclid(7) as usize].into()
    } else {
        let (_, m, d) = civil_from_days(day);
        format!("{} {d}", MONTHS[(m - 1) as usize])
    }
}

pub fn now_unix() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn rfc3339() {
        assert_eq!(parse_rfc3339("1970-01-01T00:00:00Z"), Some(0));
        assert_eq!(
            parse_rfc3339("2026-10-23T12:00:00.123456+02:00"),
            Some(1_792_749_600)
        );
        assert_eq!(parse_rfc3339("nope"), None);
    }

    #[test]
    fn web_time_wording() {
        let now = 1_792_756_800; // Fri 2026-10-23 12:00 UTC
        assert_eq!(relative_time(now - 120, now, 0), "2 min ago");
        assert_eq!(relative_time(now - 3 * 3600, now, 0), "3 hours ago");
        assert_eq!(
            relative_time(now - 86_400 - 1800, now, 0),
            "Yesterday, 11:30"
        );
        assert_eq!(
            relative_time(now - 4 * 86_400 - 7200, now, 0),
            "Monday, 10:00"
        );
        assert_eq!(relative_time(now - 11 * 86_400, now, 0), "Oct 12");
        let (d, t) = event_when(now + 6 * 3600, Some(now + 9 * 3600), 0);
        assert_eq!((d.as_str(), t.as_str()), ("Fri, Oct 23", "18:00–21:00"));
    }

    #[test]
    fn contacts_and_members_merge() {
        let contact = person_from_contact(&json!({
            "id":"c1","name":"Amina Okafor","relationship":"close_friend",
            "home_cities":[{"name":"Berlin","latitude":52.52,"longitude":13.405}],
            "met":{"name":"Neighbourhood Garden","city":"Berlin","date":"2026-09-12"},
            "accounts":[{"platform":"link","label":"example.org/@amina","href":"https://example.org/@amina"}],
            "sync":"synced"
        }));
        assert_eq!(contact.relation, Relation::Close);
        assert_eq!(contact.city.as_deref(), Some("Berlin"));
        assert_eq!(
            contact.met_at.as_deref(),
            Some("Neighbourhood Garden, Berlin")
        );
        let member =
            person_from_connection(&json!({"peer":{"id":"a1","username":"amina"},"close":false}));
        let other =
            person_from_connection(&json!({"peer":{"id":"a2","username":"lena"},"close":true}));
        let people = merge_people(vec![contact], vec![member, other]);
        assert_eq!(people.len(), 2);
        assert_eq!(people[0].account_id.as_deref(), Some("a1"));
        assert_eq!(people[1].relation, Relation::Close);
        assert_eq!(initials("Amina Okafor"), "AO");
    }

    #[test]
    fn unreadable_posts_stay_visible() {
        let p = post_from_view(
            &json!({"id":"p","author":"x","body_access":"unreadable","error":"audience_key_unavailable"}),
            &|_| None,
        );
        assert!(!p.readable);
        assert_eq!(p.audience, "unreadable");
        assert!(p.text.contains("couldn't be decrypted"));
    }
}
