//! Contact model (v2) and its conflict-free merge. Pure logic: no I/O, no clock reads.
//!
//! A contact is a map of last-writer-wins registers. Each register carries a hybrid logical
//! clock (wall milliseconds, counter, device id), so an edit made after seeing another edit
//! always wins, and concurrent edits resolve the same way on every device. Linked accounts are
//! a keyed map of registers (a removed account keeps a `null` register), so two devices can add
//! different accounts offline without losing either. The whole document is end-to-end
//! encrypted; the server never sees fields or clocks. See docs/specs/contact-sync.md.
use crate::links;
use anyhow::{bail, ensure, Context, Result};
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;

pub const VERSION: u64 = 2;
pub const FIELDS: [&str; 12] = [
    "birthday",
    "name",
    "phone",
    "email",
    "notes",
    "relationship",
    "photo",
    "home_cities",
    "home_address",
    "met",
    "created_at",
    "messenger_order",
];
pub const RELATIONSHIPS: [&str; 3] = ["met", "close_friend", "contact"];
const MAX_ACCOUNTS: usize = 50;
const MAX_CITIES: usize = 20;

/// Hybrid logical clock. Ordering: wall ms, then counter, then device id (deterministic tie).
#[derive(Clone, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub struct Clock {
    pub ms: u64,
    pub n: u32,
    pub d: String,
}
impl Clock {
    /// The next local clock: later than both the wall clock and anything seen before.
    pub fn tick(last: &Clock, wall_ms: u64, device: &str) -> Clock {
        if wall_ms > last.ms {
            Clock {
                ms: wall_ms,
                n: 0,
                d: device.into(),
            }
        } else {
            Clock {
                ms: last.ms,
                n: last.n + 1,
                d: device.into(),
            }
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Register {
    pub value: Value,
    pub clock: Clock,
}
impl Register {
    fn wins_over(&self, other: &Register) -> bool {
        match self.clock.cmp(&other.clock) {
            std::cmp::Ordering::Greater => true,
            std::cmp::Ordering::Less => false,
            // Same clock only arises from a replayed edit; compare values for determinism.
            std::cmp::Ordering::Equal => {
                serde_json::to_string(&self.value).unwrap_or_default()
                    > serde_json::to_string(&other.value).unwrap_or_default()
            }
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct ContactDoc {
    pub v: u64,
    #[serde(default)]
    pub fields: BTreeMap<String, Register>,
    #[serde(default)]
    pub accounts: BTreeMap<String, Register>,
}

fn merge_map(into: &mut BTreeMap<String, Register>, other: &BTreeMap<String, Register>) {
    for (k, r) in other {
        match into.get(k) {
            Some(mine) if !r.wins_over(mine) => {}
            _ => {
                into.insert(k.clone(), r.clone());
            }
        }
    }
}
impl ContactDoc {
    pub fn new() -> Self {
        Self {
            v: VERSION,
            ..Default::default()
        }
    }
    /// Commutative, associative and idempotent: merge order never changes the result.
    pub fn merge(&self, other: &ContactDoc) -> ContactDoc {
        let mut out = self.clone();
        out.v = VERSION;
        merge_map(&mut out.fields, &other.fields);
        merge_map(&mut out.accounts, &other.accounts);
        out
    }
    pub fn max_clock(&self) -> Clock {
        self.fields
            .values()
            .chain(self.accounts.values())
            .map(|r| r.clock.clone())
            .max()
            .unwrap_or_default()
    }
    pub fn is_empty(&self) -> bool {
        self.fields.is_empty() && self.accounts.is_empty()
    }
    pub fn field(&self, name: &str) -> &Value {
        self.fields
            .get(name)
            .map(|r| &r.value)
            .unwrap_or(&Value::Null)
    }
    /// Live linked accounts in the order they were added.
    pub fn live_accounts(&self) -> Vec<Value> {
        let mut list: Vec<(&Clock, Value)> = self
            .accounts
            .iter()
            .filter(|(_, r)| !r.value.is_null())
            .map(|(id, r)| {
                let mut v = r.value.clone();
                v["id"] = json!(id);
                (&r.clock, v)
            })
            .collect();
        list.sort_by(|a, b| {
            a.1["added_at"]
                .as_u64()
                .cmp(&b.1["added_at"].as_u64())
                .then(a.0.cmp(b.0))
        });
        list.into_iter().map(|(_, v)| v).collect()
    }
    /// Fields in `self` that lost to a newer register in `other` (local edits overwritten).
    pub fn overwritten_by(&self, other: &ContactDoc) -> Vec<String> {
        let mut out = vec![];
        for (k, r) in &self.fields {
            if other
                .fields
                .get(k)
                .is_some_and(|o| o.wins_over(r) && o.value != r.value)
            {
                out.push(k.clone());
            }
        }
        for (k, r) in &self.accounts {
            if other
                .accounts
                .get(k)
                .is_some_and(|o| o.wins_over(r) && o.value != r.value)
            {
                out.push(format!("accounts.{k}"));
            }
        }
        out
    }
}

fn text(v: &Value, name: &str, max: usize) -> Result<()> {
    let s = v.as_str().with_context(|| format!("invalid_{name}"))?;
    ensure!(
        s.chars().count() <= max && !s.contains('\0'),
        "invalid_{name}"
    );
    Ok(())
}
fn optional_text(o: &Map<String, Value>, key: &str, max: usize) -> Result<()> {
    match o.get(key) {
        None | Some(Value::Null) => Ok(()),
        Some(v) => text(v, key, max),
    }
}
/// Coordinates are stored as integer micro-degrees (canonical JSON has no floats).
fn coordinates(o: &Map<String, Value>) -> Result<()> {
    let lat = o.get("lat_e6");
    let lon = o.get("lon_e6");
    ensure!(lat.is_some() == lon.is_some(), "invalid_coordinates");
    if let (Some(lat), Some(lon)) = (lat, lon) {
        let lat = lat.as_i64().context("invalid_coordinates")?;
        let lon = lon.as_i64().context("invalid_coordinates")?;
        ensure!(
            (-90_000_000..=90_000_000).contains(&lat)
                && (-180_000_000..=180_000_000).contains(&lon),
            "invalid_coordinates"
        );
    }
    Ok(())
}
fn only(o: &Map<String, Value>, keys: &[&str], name: &str) -> Result<()> {
    ensure!(
        o.keys().all(|k| keys.contains(&k.as_str())),
        "invalid_{name}"
    );
    Ok(())
}
pub fn valid_date(v: &str) -> bool {
    match v.len() {
        4 => v.bytes().all(|byte| byte.is_ascii_digit()) && v != "0000",
        7 => {
            v.as_bytes().get(4) == Some(&b'-')
                && v.get(..4).is_some_and(valid_date)
                && matches!(
                    v.get(5..),
                    Some(
                        "01" | "02"
                            | "03"
                            | "04"
                            | "05"
                            | "06"
                            | "07"
                            | "08"
                            | "09"
                            | "10"
                            | "11"
                            | "12"
                    )
                )
        }
        10 => chrono::NaiveDate::parse_from_str(v, "%Y-%m-%d").is_ok(),
        _ => v.len() <= 40 && chrono::DateTime::parse_from_rfc3339(v).is_ok(),
    }
}
fn place(v: &Value, name: &str, required: &str, extra: &[&str]) -> Result<()> {
    if v.is_null() {
        return Ok(());
    }
    let o = v.as_object().with_context(|| format!("invalid_{name}"))?;
    let mut keys = vec![required, "lat_e6", "lon_e6", "source"];
    keys.extend_from_slice(extra);
    only(o, &keys, name)?;
    text(
        o.get(required).with_context(|| format!("invalid_{name}"))?,
        name,
        500,
    )?;
    for k in extra.iter().chain(["source"].iter()) {
        if *k != "date" {
            optional_text(o, k, 200)?;
        }
    }
    if let Some(d) = o.get("date").filter(|d| !d.is_null()) {
        ensure!(d.as_str().is_some_and(valid_date), "invalid_met_date");
    }
    coordinates(o)
}

/// Validate one field value before it is written or after it is decrypted.
pub fn validate_field(name: &str, v: &Value) -> Result<()> {
    match name {
        "name" => text(v, name, 200),
        "phone" => {
            text(v, name, 40)?;
            ensure!(
                v.as_str()
                    .unwrap()
                    .chars()
                    .all(|c| c.is_ascii_digit() || " +-().".contains(c)),
                "invalid_phone"
            );
            Ok(())
        }
        "email" => text(v, name, 254),
        "notes" => text(v, name, 10_000),
        "relationship" => {
            ensure!(
                v.as_str().is_some_and(|r| RELATIONSHIPS.contains(&r)),
                "invalid_relationship"
            );
            Ok(())
        }
        // The owner's order of ways to reach this contact (first = used for "Message").
        "messenger_order" => {
            let a = v.as_array().context("invalid_messenger_order")?;
            ensure!(a.len() <= 12, "invalid_messenger_order");
            for k in a {
                ensure!(
                    k.as_str().is_some_and(|k| links::REACH_KEYS.contains(&k)),
                    "invalid_messenger_order"
                );
            }
            Ok(())
        }
        "created_at" => {
            v.as_u64().context("invalid_created_at")?;
            Ok(())
        }
        "photo" => {
            if v.is_null() {
                return Ok(());
            }
            let o = v.as_object().context("invalid_photo")?;
            only(
                o,
                &["object_id", "key", "context", "digest", "size", "mime"],
                "photo",
            )?;
            text(o.get("object_id").context("invalid_photo")?, "photo", 36)?;
            text(o.get("key").context("invalid_photo")?, "photo", 64)?;
            text(o.get("digest").context("invalid_photo")?, "photo", 64)?;
            text(o.get("mime").context("invalid_photo")?, "photo", 64)?;
            o.get("size")
                .and_then(Value::as_u64)
                .context("invalid_photo")?;
            ensure!(
                o.get("context").is_some_and(Value::is_object),
                "invalid_photo"
            );
            Ok(())
        }
        "home_cities" => {
            let a = v.as_array().context("invalid_home_cities")?;
            ensure!(a.len() <= MAX_CITIES, "too_many_home_cities");
            for c in a {
                place(c, "home_cities", "name", &[])?;
                ensure!(!c.is_null(), "invalid_home_cities");
            }
            Ok(())
        }
        "home_address" => place(
            v,
            "home_address",
            "label",
            &["street", "housenumber", "postcode", "city", "country"],
        ),
        "met" => place(
            v,
            "met",
            "name",
            &["address", "city", "country", "date", "space_id", "event_id"],
        ),
        "birthday" => crate::birthday::validate_day(v),
        _ => bail!("unknown_contact_field"),
    }
}
pub fn validate_account(v: &Value) -> Result<()> {
    if v.is_null() {
        return Ok(());
    }
    let o = v.as_object().context("invalid_account")?;
    only(
        o,
        &[
            "platform", "kind", "raw", "href", "label", "handle", "phone", "note", "added_at",
            "via",
        ],
        "account",
    )?;
    ensure!(
        o.get("platform")
            .and_then(Value::as_str)
            .is_some_and(|p| links::PLATFORMS.contains(&p)),
        "invalid_account"
    );
    text(
        o.get("raw").context("invalid_account")?,
        "account",
        links::MAX_LINK_LENGTH,
    )?;
    for k in ["kind", "label", "handle", "phone", "via"] {
        optional_text(o, k, 200)?;
    }
    optional_text(o, "note", 500)?;
    optional_text(o, "href", links::MAX_LINK_LENGTH + 100)?;
    if let Some(h) = o.get("href").and_then(Value::as_str) {
        ensure!(
            ["https:", "http:", "tel:", "mailto:", "sms:"]
                .iter()
                .any(|s| h.starts_with(s)),
            "unsafe_account_href"
        );
    }
    Ok(())
}
pub fn validate(doc: &ContactDoc) -> Result<()> {
    ensure!(doc.v == VERSION, "unsupported_contact_version");
    for (k, r) in &doc.fields {
        validate_field(k, &r.value)?;
    }
    ensure!(
        doc.accounts.values().filter(|r| !r.value.is_null()).count() <= MAX_ACCOUNTS,
        "too_many_accounts"
    );
    for (k, r) in &doc.accounts {
        ensure!(!k.is_empty() && k.len() <= 64, "invalid_account");
        validate_account(&r.value)?;
    }
    Ok(())
}

/// Turn a decrypted payload into a v2 document. Version-1 payloads (`add-contact`, imports,
/// Signal links, the browser harness) become registers with a zero clock, so any later edit
/// on any device wins over them.
pub fn from_payload(payload: &Value) -> Result<ContactDoc> {
    if payload["v"] == VERSION {
        let doc: ContactDoc = serde_json::from_value(payload.clone()).context("invalid_contact")?;
        validate(&doc)?;
        return Ok(doc);
    }
    let zero = Clock::default();
    let mut doc = ContactDoc::new();
    let mut set = |k: &str, v: Value| {
        if validate_field(k, &v).is_ok() {
            doc.fields.insert(
                k.into(),
                Register {
                    value: v,
                    clock: zero.clone(),
                },
            );
        }
    };
    if let Some(name) = payload["name"].as_str() {
        set("name", json!(name));
    }
    let phone = payload["phone"]
        .as_str()
        .or_else(|| payload["phones"][0].as_str())
        .or_else(|| payload["signal_number"].as_str());
    if let Some(phone) = phone {
        set("phone", json!(phone));
    }
    if let Some(email) = payload["emails"][0].as_str() {
        set("email", json!(email));
    }
    let mut raws: Vec<String> = vec![];
    for k in ["signal", "signal_link"] {
        if let Some(s) = payload[k].as_str() {
            raws.push(s.into());
        }
    }
    for l in payload["links"].as_array().into_iter().flatten() {
        if let Some(s) = l.as_str() {
            raws.push(s.into());
        }
    }
    for (i, raw) in raws.iter().enumerate() {
        if let Some(parsed) = links::parse_contact_link(raw) {
            let mut a = Value::Object(links::sanitize_account(&parsed).unwrap_or_default());
            a["added_at"] = json!(i);
            a["via"] = json!("import");
            if validate_account(&a).is_ok() {
                doc.accounts.insert(
                    format!("legacy-{i}"),
                    Register {
                        value: a,
                        clock: zero.clone(),
                    },
                );
            }
        }
    }
    Ok(doc)
}

/// A local edit: each named field becomes a register stamped with `clock`.
#[derive(Default, Debug, Clone)]
pub struct Edit {
    pub fields: BTreeMap<String, Value>,
    pub add_accounts: Vec<Value>,
    pub remove_accounts: Vec<String>,
}
impl Edit {
    pub fn is_empty(&self) -> bool {
        self.fields.is_empty() && self.add_accounts.is_empty() && self.remove_accounts.is_empty()
    }
    /// Build the partial document for this edit against the current view `base`.
    pub fn apply(
        &self,
        base: &ContactDoc,
        clock: &Clock,
        new_id: &mut dyn FnMut() -> String,
    ) -> Result<ContactDoc> {
        let mut doc = ContactDoc::new();
        for (k, v) in &self.fields {
            ensure!(
                FIELDS.contains(&k.as_str()) && k != "created_at",
                "unknown_contact_field"
            );
            validate_field(k, v)?;
            doc.fields.insert(
                k.clone(),
                Register {
                    value: v.clone(),
                    clock: clock.clone(),
                },
            );
        }
        let live = base.live_accounts();
        for a in &self.add_accounts {
            // Re-scanning the same link is not a second account.
            if live.iter().any(|x| links::same_account(x, a)) {
                continue;
            }
            let mut a = a.clone();
            a["added_at"] = json!(clock.ms);
            validate_account(&a)?;
            doc.accounts.insert(
                new_id(),
                Register {
                    value: a,
                    clock: clock.clone(),
                },
            );
        }
        for id in &self.remove_accounts {
            let found = base.accounts.get(id).is_some_and(|r| !r.value.is_null())
                || live
                    .iter()
                    .any(|a| a["id"].as_str().is_some_and(|x| x.starts_with(id.as_str())));
            ensure!(found, "account_not_found");
            let full = live
                .iter()
                .filter_map(|a| a["id"].as_str())
                .find(|x| *x == id || x.starts_with(id.as_str()))
                .unwrap_or(id)
                .to_owned();
            doc.accounts.insert(
                full,
                Register {
                    value: Value::Null,
                    clock: clock.clone(),
                },
            );
        }
        let merged = base.merge(&doc);
        ensure!(
            merged
                .accounts
                .values()
                .filter(|r| !r.value.is_null())
                .count()
                <= MAX_ACCOUNTS,
            "too_many_accounts"
        );
        Ok(doc)
    }
}

fn days_to_civil(z: i64) -> (i64, u32, u32) {
    // Howard Hinnant's civil_from_days.
    let z = z + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (if m <= 2 { y + 1 } else { y }, m, d)
}
/// RFC 3339 UTC timestamp from Unix milliseconds.
pub fn iso(ms: u64) -> String {
    let secs = (ms / 1000) as i64;
    let (y, m, d) = days_to_civil(secs.div_euclid(86_400));
    let t = secs.rem_euclid(86_400);
    format!(
        "{y:04}-{m:02}-{d:02}T{:02}:{:02}:{:02}.{:03}Z",
        t / 3600,
        t % 3600 / 60,
        t % 60,
        ms % 1000
    )
}
fn degrees(v: &Value) -> Value {
    v.as_i64()
        .map(|x| json!(x as f64 / 1e6))
        .unwrap_or(Value::Null)
}
/// Replace stored micro-degree coordinates with decimal `latitude`/`longitude` for display.
pub(crate) fn place_view(v: &Value) -> Value {
    let Some(o) = v.as_object() else {
        return v.clone();
    };
    let mut out: Map<String, Value> = o
        .iter()
        .filter(|(k, _)| !k.ends_with("_e6"))
        .map(|(k, v)| (k.clone(), v.clone()))
        .collect();
    if o.contains_key("lat_e6") {
        out.insert("latitude".into(), degrees(&o["lat_e6"]));
        out.insert("longitude".into(), degrees(&o["lon_e6"]));
    }
    Value::Object(out)
}
/// Parse `LAT,LON` decimal degrees into stored micro-degrees.
pub fn parse_coordinates(text: &str) -> Result<(i64, i64)> {
    let (lat, lon) = text.split_once(',').context("invalid_coordinates")?;
    let lat: f64 = lat.trim().parse().context("invalid_coordinates")?;
    let lon: f64 = lon.trim().parse().context("invalid_coordinates")?;
    ensure!(
        lat.is_finite() && lon.is_finite() && lat.abs() <= 90.0 && lon.abs() <= 180.0,
        "invalid_coordinates"
    );
    Ok(((lat * 1e6).round() as i64, (lon * 1e6).round() as i64))
}

/// Display/API projection: plain fields, decimal coordinates, preferred messenger, timestamps.
/// Photo keys stay inside the core; the view only says whether a photo exists.
pub fn view(id: &str, doc: &ContactDoc) -> Value {
    let accounts = doc.live_accounts();
    let max = doc.max_clock();
    let created = doc
        .field("created_at")
        .as_u64()
        .filter(|v| *v > 0)
        .or_else(|| {
            doc.fields
                .values()
                .map(|r| r.clock.ms)
                .filter(|m| *m > 0)
                .min()
        });
    let photo = doc.field("photo");
    json!({
        "id": id,
        "name": doc.field("name").as_str().unwrap_or(""),
        "phone": doc.field("phone"),
        "email": doc.field("email"),
        "notes": doc.field("notes"),
        "birthday": doc.field("birthday"),
        "relationship": doc.field("relationship").as_str().unwrap_or("met"),
        "photo": if photo.is_null() { Value::Null } else { json!({"object_id":photo["object_id"],"size":photo["size"],"mime":photo["mime"]}) },
        "accounts": accounts,
        "messenger_order": doc.field("messenger_order").as_array().cloned().unwrap_or_default(),
        "preferred_messenger": links::preferred_messenger_ordered(&accounts, doc.field("messenger_order")).map(|a| json!({"platform":a["platform"],"label":a["label"],"href":a["href"]})),
        "home_cities": doc.field("home_cities").as_array().map(|a| a.iter().map(place_view).collect::<Vec<_>>()).unwrap_or_default(),
        "home_address": place_view(doc.field("home_address")),
        "met": place_view(doc.field("met")),
        "created_at": created.map(iso),
        "updated_at": (max.ms > 0).then(|| iso(max.ms)),
    })
}

/// Sniff the photo type from its first bytes; anything else is rejected.
pub fn photo_mime(data: &[u8]) -> Result<&'static str> {
    Ok(if data.starts_with(&[0xFF, 0xD8, 0xFF]) {
        "image/jpeg"
    } else if data.starts_with(b"\x89PNG\r\n\x1a\n") {
        "image/png"
    } else if data.len() > 12 && &data[..4] == b"RIFF" && &data[8..12] == b"WEBP" {
        "image/webp"
    } else if data.len() > 12
        && &data[4..8] == b"ftyp"
        && [b"heic", b"heix", b"mif1", b"avif"]
            .iter()
            .any(|b| &data[8..12] == *b)
    {
        if &data[8..12] == b"avif" {
            "image/avif"
        } else {
            "image/heic"
        }
    } else if data.starts_with(b"GIF8") {
        "image/gif"
    } else {
        bail!("unsupported_photo_type")
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    fn clock(ms: u64, d: &str) -> Clock {
        Clock {
            ms,
            n: 0,
            d: d.into(),
        }
    }
    fn doc(pairs: &[(&str, Value, Clock)]) -> ContactDoc {
        let mut d = ContactDoc::new();
        for (k, v, c) in pairs {
            d.fields.insert(
                (*k).into(),
                Register {
                    value: v.clone(),
                    clock: c.clone(),
                },
            );
        }
        d
    }
    #[test]
    fn merge_is_commutative_associative_and_idempotent() {
        let a = doc(&[
            ("name", json!("Robin"), clock(10, "a")),
            ("phone", json!("+49 1"), clock(30, "a")),
        ]);
        let b = doc(&[
            ("name", json!("Rob"), clock(20, "b")),
            ("notes", json!("x"), clock(5, "b")),
        ]);
        let c = doc(&[
            ("name", json!("R"), clock(20, "c")),
            ("phone", json!("+49 2"), clock(1, "c")),
        ]);
        assert_eq!(a.merge(&b), b.merge(&a));
        assert_eq!(a.merge(&b).merge(&c), a.merge(&b.merge(&c)));
        assert_eq!(a.merge(&a), a);
        let m = a.merge(&b).merge(&c);
        // Same ms: the device id breaks the tie deterministically ("c" > "b").
        assert_eq!(m.field("name"), "R");
        assert_eq!(m.field("phone"), "+49 1");
        assert_eq!(m.field("notes"), "x");
        assert_eq!(a.overwritten_by(&m), vec!["name".to_string()]);
    }
    #[test]
    fn clock_ticks_past_skewed_peers() {
        let seen = clock(5_000, "fast-device");
        let next = Clock::tick(&seen, 1_000, "slow-device");
        assert!(next > seen);
        assert_eq!(Clock::tick(&next, 9_000, "slow-device").ms, 9_000);
    }
    #[test]
    fn concurrent_account_additions_both_survive() {
        let base = ContactDoc::new();
        let mut n = 0;
        let mut ids = || {
            n += 1;
            format!("acc-{n}")
        };
        let signal = links::parse_contact_link("https://signal.me/#p/+491234567").unwrap();
        let wa = links::parse_contact_link("https://wa.me/4915123456789").unwrap();
        let on_a = Edit {
            add_accounts: vec![signal],
            ..Default::default()
        }
        .apply(&base, &clock(1, "a"), &mut ids)
        .unwrap();
        let on_b = Edit {
            add_accounts: vec![wa],
            ..Default::default()
        }
        .apply(&base, &clock(1, "b"), &mut ids)
        .unwrap();
        let merged = on_a.merge(&on_b);
        let v = view("id", &merged);
        assert_eq!(v["accounts"].as_array().unwrap().len(), 2);
        assert_eq!(v["preferred_messenger"]["platform"], "signal");
        let removed = Edit {
            remove_accounts: vec!["acc-1".into()],
            ..Default::default()
        }
        .apply(&merged, &clock(2, "b"), &mut ids)
        .unwrap();
        assert_eq!(
            view("id", &merged.merge(&removed))["accounts"]
                .as_array()
                .unwrap()
                .len(),
            1
        );
    }
    #[test]
    fn validation_rejects_bad_fields_and_legacy_payloads_migrate() {
        assert!(validate_field("relationship", &json!("enemy")).is_err());
        assert!(validate_field("phone", &json!("call me")).is_err());
        assert!(validate_field("met", &json!({"name":"Cafe","date":"2026-13-01"})).is_err());
        assert!(validate_field(
            "met",
            &json!({"name":"Cafe","lat_e6":91_000_000,"lon_e6":0})
        )
        .is_err());
        validate_field(
            "met",
            &json!({"name":"Cafe","lat_e6":52_513_200,"lon_e6":13_453_700,"date":"2026-11-21"}),
        )
        .unwrap();
        assert!(validate_account(
            &json!({"platform":"link","raw":"x","href":"javascript:alert(1)"})
        )
        .is_err());
        let legacy = from_payload(&json!({"name":"Old friend","signal":"https://signal.me/#p/+4912345","phone":"+4912345"})).unwrap();
        let v = view("id", &legacy);
        assert_eq!(v["name"], "Old friend");
        assert_eq!(v["preferred_messenger"]["platform"], "signal");
        assert_eq!(v["relationship"], "met");
        let vcard = from_payload(
            &json!({"name":"Card","phones":["+49000123"],"emails":["c@example.test"],"links":[]}),
        )
        .unwrap();
        assert_eq!(view("id", &vcard)["phone"], "+49000123");
        assert_eq!(
            parse_coordinates("52.5132, 13.4537").unwrap(),
            (52_513_200, 13_453_700)
        );
        assert!(parse_coordinates("100,0").is_err());
    }
    #[test]
    fn meeting_dates_preserve_partial_precision() {
        for date in ["2024", "2024-06", "2024-06-15", "2024-06-15T12:30:00Z"] {
            assert!(validate_field("met", &json!({"name":"Cafe","date":date})).is_ok());
        }
        for date in ["0000", "2024-6", "2024-13", "2024-00"] {
            assert!(validate_field("met", &json!({"name":"Cafe","date":date})).is_err());
        }
    }
    #[test]
    fn iso_and_photo_types() {
        assert_eq!(iso(0), "1970-01-01T00:00:00.000Z");
        assert_eq!(iso(1_795_349_400_123), "2026-11-22T12:10:00.123Z");
        assert_eq!(photo_mime(&[0xFF, 0xD8, 0xFF, 0xE0]).unwrap(), "image/jpeg");
        assert!(photo_mime(b"#!/bin/sh").is_err());
    }
}
