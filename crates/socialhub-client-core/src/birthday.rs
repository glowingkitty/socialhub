//! Birthdays (docs/specs/birthdays.md).
//!
//! - **Own birthday**: one end-to-end encrypted owner record (`birthday`), synced across the
//!   owner's devices, holding day and month, an optional year, whether to show the year, the
//!   audience (`nobody`, `close`, `met`; default `close`) and the "Birthday reminders" switch.
//! - **Sharing**: the birthday travels only inside the peer card (already sealed per
//!   connection). A card carries it only for peers in the audience: every active connection
//!   for `met`, the close-friends list for `close`, nobody for `nobody`. The year is included
//!   only when the owner opted in. The server sees neither the record nor the card plaintext.
//! - **Received**: `peer_birthdays` (`{peer_id: {"m","d","y"?}}`), kept on the device.
//! - **Imported contacts**: a contact field `birthday` (`{"m","d","y"?}`), private to the owner.
use crate::{Client, Transport};
use anyhow::{bail, ensure, Result};
use serde_json::{json, Map, Value};

pub const RECORD: &str = "birthday";
pub const AUDIENCES: [&str; 3] = ["nobody", "close", "met"];
pub const DEFAULT_AUDIENCE: &str = "close";
const ATTEMPTS: usize = 4;

/// Days per month; February has 29 because a leap-day birthday is valid.
const DAYS: [u64; 12] = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];

/// A day and month with an optional year: `{"m":1–12,"d":1–31,"y"?:1900–2200}`. Unknown keys
/// are refused; `null` is allowed (the field is cleared).
pub fn validate_day(v: &Value) -> Result<()> {
    if v.is_null() {
        return Ok(());
    }
    let o = v
        .as_object()
        .ok_or_else(|| anyhow::anyhow!("invalid_birthday"))?;
    ensure!(
        o.keys().all(|k| ["m", "d", "y"].contains(&k.as_str())),
        "invalid_birthday"
    );
    let m = o.get("m").and_then(Value::as_u64).unwrap_or(0);
    let d = o.get("d").and_then(Value::as_u64).unwrap_or(0);
    ensure!(
        (1..=12).contains(&m) && d >= 1 && d <= DAYS[(m - 1) as usize],
        "invalid_birthday"
    );
    if let Some(y) = o.get("y") {
        let y = y.as_u64().unwrap_or(0);
        ensure!((1900..=2200).contains(&y), "invalid_birthday");
        // 29 Feb only exists in a leap year.
        ensure!(!(m == 2 && d == 29) || is_leap(y), "invalid_birthday");
    }
    Ok(())
}

pub fn is_leap(y: u64) -> bool {
    (y.is_multiple_of(4) && !y.is_multiple_of(100)) || y.is_multiple_of(400)
}

/// The own settings record, validated: `{"day":{m,d,y?}|null,"show_year":bool,
/// "audience":…,"reminders":bool}`.
fn normalize(v: &Value) -> Result<Value> {
    let o = v
        .as_object()
        .ok_or_else(|| anyhow::anyhow!("invalid_birthday"))?;
    ensure!(
        o.keys()
            .all(|k| ["day", "show_year", "audience", "reminders"].contains(&k.as_str())),
        "invalid_birthday"
    );
    let day = o.get("day").cloned().unwrap_or(Value::Null);
    validate_day(&day)?;
    let audience = o
        .get("audience")
        .and_then(Value::as_str)
        .unwrap_or(DEFAULT_AUDIENCE);
    ensure!(AUDIENCES.contains(&audience), "invalid_birthday_audience");
    Ok(json!({
        "day": day,
        "show_year": o.get("show_year").and_then(Value::as_bool).unwrap_or(false),
        "audience": audience,
        "reminders": o.get("reminders").and_then(Value::as_bool).unwrap_or(true),
    }))
}

fn defaults() -> Value {
    json!({"day":null,"show_year":false,"audience":DEFAULT_AUDIENCE,"reminders":true})
}

/// What a peer may see: day and month, and the year only when the owner opted in.
fn shared_day(settings: &Value) -> Option<Value> {
    let day = settings["day"].as_object()?;
    let mut out = Map::new();
    out.insert("m".into(), day["m"].clone());
    out.insert("d".into(), day["d"].clone());
    if settings["show_year"] == true {
        if let Some(y) = day.get("y") {
            out.insert("y".into(), y.clone());
        }
    }
    Some(Value::Object(out))
}

/// Whether a peer is in the audience (pure; the close-friends list comes from the caller).
pub fn in_audience(audience: &str, peer_is_close: bool) -> bool {
    match audience {
        "met" => true,
        "close" => peer_is_close,
        _ => false,
    }
}

impl<T: Transport> Client<T> {
    fn birthday_record(&mut self) -> Result<(Option<String>, u64, Value)> {
        let records = crate::array(&self.records(RECORD)?)?.clone();
        let first = records.first();
        let id = first.and_then(|r| r["id"].as_str().map(str::to_owned));
        let revision = first.and_then(|r| r["revision"].as_u64()).unwrap_or(0);
        let settings = first
            .and_then(|r| normalize(&r["data"]["settings"]).ok())
            .unwrap_or_else(defaults);
        Ok((id, revision, settings))
    }

    /// The own birthday settings (`{"day","show_year","audience","reminders"}`), fetched from
    /// the encrypted record and cached for the peer cards. Guests have none.
    pub fn refresh_own_birthday(&mut self) -> Result<Value> {
        if self.is_anonymous() {
            return Ok(defaults());
        }
        let (_, _, settings) = self.birthday_record()?;
        self.cache_birthday(&settings);
        Ok(settings)
    }

    /// Change some own settings (`day`, `show_year`, `audience`, `reminders`; absent keys stay).
    /// Peers in the audience get the new card with the next card sync.
    pub fn set_own_birthday(&mut self, change: &Value) -> Result<Value> {
        if self.is_anonymous() {
            bail!("403: account_required");
        }
        let change = change
            .as_object()
            .ok_or_else(|| anyhow::anyhow!("invalid_birthday"))?;
        let mut last = None;
        for _ in 0..ATTEMPTS {
            let (id, revision, mut settings) = self.birthday_record()?;
            for (k, v) in change {
                settings[k.as_str()] = v.clone();
            }
            let settings = normalize(&settings)?;
            match self.save_record(
                &json!({"v":1,"settings":settings}),
                RECORD,
                id.as_deref(),
                revision,
            ) {
                Ok(_) => {
                    self.cache_birthday(&settings);
                    self.persist()?;
                    return Ok(settings);
                }
                // Another device saved first: read again and merge.
                Err(e) if e.to_string().starts_with("409") => last = Some(e),
                Err(e) => return Err(e),
            }
        }
        Err(last.unwrap_or_else(|| anyhow::anyhow!("birthday_conflict")))
    }

    /// Remember what peers may see; a change bumps the card version.
    fn cache_birthday(&mut self, settings: &Value) {
        let shared = json!({
            "audience": settings["audience"],
            "day": shared_day(settings),
        });
        if self.state["own_birthday"] != shared {
            self.state["own_birthday"] = shared;
            self.bump_card_version();
        }
    }

    /// The close-friends list changed: if the birthday goes to close friends, cards change.
    pub(crate) fn birthday_audience_changed(&mut self) {
        if self.state["own_birthday"]["audience"] == "close" {
            self.bump_card_version();
        }
    }

    /// The birthday for one peer's card, or `None` when they are not in the audience.
    pub(crate) fn birthday_for_peer(&self, peer_id: &str) -> Option<Value> {
        let own = &self.state["own_birthday"];
        let day = own["day"].as_object()?;
        let close = self.cached_close_friends().contains(peer_id);
        in_audience(own["audience"].as_str()?, close).then(|| Value::Object(day.clone()))
    }

    /// A received card's birthday, checked again; anything invalid removes the entry.
    pub(crate) fn store_peer_birthday(&mut self, from: &str, birthday: &Value) {
        if !self.state["peer_birthdays"].is_object() {
            self.state["peer_birthdays"] = json!({});
        }
        let valid = birthday.is_object() && validate_day(birthday).is_ok();
        if valid {
            self.state["peer_birthdays"][from] = birthday.clone();
        } else if let Some(map) = self.state["peer_birthdays"].as_object_mut() {
            map.remove(from);
        }
    }

    /// Birthdays received in cards from active connections: `{peer_id: {"m","d","y"?}}`.
    pub fn peer_birthdays(&self) -> Value {
        let map: Map<String, Value> = self
            .active_connection_ids()
            .into_iter()
            .filter_map(|id| {
                let b = &self.state["peer_birthdays"][&id];
                b.is_object().then(|| (id, b.clone()))
            })
            .collect();
        Value::Object(map)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn days_are_validated_with_leap_days() {
        for ok in [
            json!({"m":3,"d":14}),
            json!({"m":2,"d":29}),
            json!({"m":2,"d":29,"y":2000}),
            json!({"m":12,"d":31,"y":1990}),
            Value::Null,
        ] {
            assert!(validate_day(&ok).is_ok(), "{ok}");
        }
        for bad in [
            json!({"m":2,"d":30}),
            json!({"m":4,"d":31}),
            json!({"m":13,"d":1}),
            json!({"m":0,"d":1}),
            json!({"m":1,"d":0}),
            json!({"m":2,"d":29,"y":2001}),
            json!({"m":1,"d":1,"y":1800}),
            json!({"m":1,"d":1,"x":1}),
            json!("1 Jan"),
        ] {
            assert!(validate_day(&bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn year_is_shared_only_on_opt_in() {
        let mut s = normalize(&json!({"day":{"m":5,"d":6,"y":1990}})).unwrap();
        assert_eq!(s["audience"], "close", "default audience");
        assert_eq!(s["reminders"], true, "reminders are on by default");
        assert_eq!(shared_day(&s), Some(json!({"m":5,"d":6})));
        s["show_year"] = json!(true);
        assert_eq!(shared_day(&s), Some(json!({"m":5,"d":6,"y":1990})));
        assert_eq!(shared_day(&defaults()), None);
    }

    #[test]
    fn audience_decides_who_gets_it() {
        assert!(!in_audience("nobody", true));
        assert!(in_audience("close", true));
        assert!(!in_audience("close", false));
        assert!(in_audience("met", false));
        assert!(normalize(&json!({"audience":"everyone"})).is_err());
    }
}
