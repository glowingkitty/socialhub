//! A rough "last seen" for people met in person (owner decision, 14 Dec 2026;
//! docs/specs/last-seen.md).
//!
//! The apps show "Active today", "Active this week" or "Active over a week ago" in a one-to-one
//! chat with someone met in person, and on their profile; never an exact time, never in groups.
//!
//! - It rides in the chat's sealed, signed receipt record (receipts.rs), never in a chat
//!   message: two fields, `active` (this account's latest local day of activity as five digits,
//!   `00000` when hidden) and `last_seen` (`1` on, `0` off). Every one-to-one record carries both,
//!   with the same length, so the server can't tell who shows it to whom.
//! - A device announces a new day only when it changes (the first activity of a local day), per
//!   chat after a random delay of 10 to 120 minutes, so the time of the update says little.
//! - Only to people met in person (the server's `met_in_person`, from how the connection was
//!   made), only while this account has it on and the other person's newest record doesn't say
//!   off. Turning it off announces `00000` at once and shows nobody's (mutual).
//! - Receivers keep the newest day per person with when they learned it, and decay it locally
//!   against their own calendar: today, the last 7 days, older.
use crate::{Client, Transport};
use anyhow::Result;
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// Shown to people met in person unless turned off.
pub const LAST_SEEN_DEFAULT: bool = true;
/// The account-wide switch in the synced private settings (preferences.rs).
pub const SETTING: &str = "last_seen";
/// `active` when nothing is shown.
pub const HIDDEN: &str = "00000";
const DAY_MS: i64 = 86_400_000;
// Short enough that the new day still goes out during an ordinary visit: a delay that outlives
// the visit leaves contacts on yesterday's label.
const JITTER_MIN_MS: u64 = 60_000;
const JITTER_MAX_MS: u64 = 10 * 60_000;
/// Time zone offsets the apps may pass (minutes east of UTC).
const MAX_OFFSET_MIN: i64 = 14 * 60;

/// The local calendar day (days since 1970-01-01) of `now_ms` at `offset_min` east of UTC.
pub fn local_day(now_ms: u64, offset_min: i64) -> i64 {
    let offset = offset_min.clamp(-MAX_OFFSET_MIN, MAX_OFFSET_MIN) * 60_000;
    (now_ms as i64 + offset).div_euclid(DAY_MS)
}

/// What a receiver shows for a day, against its own `today`: `today` (the same day, or a
/// sender ahead in time zone), `week` (the last 7 days: today and the 6 days before it, whatever
/// the weekday) or `older`.
pub fn bucket(day: i64, today: i64) -> &'static str {
    if day >= today {
        "today"
    } else if day > today - 7 {
        "week"
    } else {
        "older"
    }
}

/// Whether a moment can belong to the sender's local day `day`, in any time zone.
fn within_day(at_ms: u64, day: i64) -> bool {
    let margin = MAX_OFFSET_MIN * 60_000;
    (day * DAY_MS - margin..(day + 1) * DAY_MS + margin).contains(&(at_ms as i64))
}

/// The newest day a kept entry shows on the viewer's calendar: the announced day, and the
/// moments the viewer already knows (when that day was announced, their last message).
fn seen_day(entry: &Value, offset_min: i64) -> Option<i64> {
    ["announced_at", "messaged_at"]
        .iter()
        .filter_map(|key| entry[*key].as_u64().map(|at| local_day(at, offset_min)))
        .chain(entry["day"].as_i64())
        .max()
}

/// `active` on the wire: always five digits.
pub fn encode(day: Option<i64>) -> String {
    match day {
        Some(d) if (1..=99_999).contains(&d) => format!("{d:05}"),
        _ => HIDDEN.to_owned(),
    }
}

/// `Some(None)`: hidden; `None`: not a valid value (an older app writes no field).
pub fn decode(value: &Value) -> Option<Option<i64>> {
    let s = value.as_str().filter(|s| s.len() == 5)?;
    let day: i64 = s.parse().ok()?;
    Some((day > 0).then_some(day))
}

fn jitter() -> u64 {
    JITTER_MIN_MS
        + (uuid::Uuid::new_v4().as_u128() % u128::from(JITTER_MAX_MS - JITTER_MIN_MS)) as u64
}

impl<T: Transport> Client<T> {
    /// This account's switch (guests: never; they have nobody met in person).
    pub fn last_seen_enabled(&mut self) -> bool {
        !self.is_anonymous()
            && self.receipt_settings()[SETTING]
                .as_bool()
                .unwrap_or(LAST_SEEN_DEFAULT)
    }

    /// The other member's newest record in a one-to-one chat that has the fields: their switch
    /// and their newest announced day (`None`: hidden).
    pub(crate) fn peer_last_seen(&mut self, chat: &str) -> Option<(bool, Option<i64>)> {
        let me = self.account["id"].clone();
        let mut records: Vec<Value> = self
            .opened_receipts(chat)
            .into_iter()
            .filter(|b| b["account_id"] != me && decode(&b["active"]).is_some())
            .collect();
        records.sort_by_key(|b| b["at"].as_u64().unwrap_or(0));
        let newest = records.last()?;
        if newest["last_seen"] != 1 {
            return Some((false, None));
        }
        // Their newest day on any device (a device that has none yet writes `00000`).
        let day = records
            .iter()
            .filter_map(|b| decode(&b["active"]).flatten())
            .max();
        Some((true, day))
    }

    /// When the other member's records first showed `day` (the signed time of the record).
    fn peer_announced_at(&mut self, chat: &str, day: i64) -> Option<u64> {
        let me = self.account["id"].clone();
        self.opened_receipts(chat)
            .into_iter()
            .filter(|b| b["account_id"] != me && decode(&b["active"]) == Some(Some(day)))
            .filter_map(|b| b["at"].as_u64())
            .min()
    }

    /// The two fields this device's record carries in a one-to-one chat: `(active, last_seen)`.
    /// A new day waits for this chat's random delay; hiding is at once.
    pub(crate) fn announced_last_seen(&mut self, chat: &str, info: &Value) -> (String, u8) {
        let on = self.last_seen_enabled();
        let switch = u8::from(on && info["met_in_person"] == true);
        let peer_off = self
            .peer_last_seen(chat)
            .is_some_and(|(peer_on, _)| !peer_on);
        if switch == 0 || peer_off {
            self.clear_due(chat);
            return (HIDDEN.to_owned(), switch);
        }
        let previous = decode(&self.state["receipts_sent"][chat]["active"]).flatten();
        // A device that never reported activity (the CLI) keeps what it announced.
        let Some(own) = self.state["last_seen"]["day"].as_i64() else {
            return (encode(previous), switch);
        };
        let active = match previous {
            Some(day) if day >= own => {
                self.clear_due(chat);
                encode(Some(day))
            }
            // Shown again (switched on, met, first record): at once.
            None => {
                self.clear_due(chat);
                encode(Some(own))
            }
            Some(day) => {
                let now = (self.wall_clock)();
                let due = self.state["last_seen"]["due"][chat].as_u64();
                match due {
                    Some(due) if now >= due => {
                        self.clear_due(chat);
                        encode(Some(own))
                    }
                    Some(_) => encode(Some(day)),
                    None => {
                        self.state["last_seen"]["due"][chat] = json!(now + jitter());
                        encode(Some(day))
                    }
                }
            }
        };
        (active, switch)
    }

    fn clear_due(&mut self, chat: &str) {
        if let Some(due) = self.state["last_seen"]["due"].as_object_mut() {
            due.remove(chat);
        }
    }

    /// After a sync of a one-to-one chat: what the other person shows, kept per person so the
    /// profile has it too. Only for someone met in person.
    pub(crate) fn note_last_seen(&mut self, chat: &str, info: &Value) {
        if info["kind"] == "group" || info["community_id"].is_string() {
            return;
        }
        let me = self.account["id"].clone();
        let Some(peer) = info["members"]
            .as_array()
            .and_then(|m| m.iter().find(|m| m["id"] != me))
            .and_then(|m| m["id"].as_str())
            .map(str::to_owned)
        else {
            return;
        };
        let before = self.state["last_seen"]["people"][&peer].clone();
        let after = match (info["met_in_person"] == true, self.peer_last_seen(chat)) {
            (true, Some((true, day))) => {
                let mut after = before.clone();
                if let Some(day) = day.filter(|d| *d > before["day"].as_i64().unwrap_or(0)) {
                    after["day"] = json!(day);
                    after["received_at"] = json!((self.wall_clock)());
                    after["announced_at"] = json!(self
                        .peer_announced_at(chat, day)
                        .filter(|at| within_day(*at, day)));
                }
                // A message from them is activity this device already knows about.
                let messaged = self.state["history"][chat]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter(|m| m["sender_id"] == peer.as_str() && m["body"]["system"].is_null())
                    .filter_map(crate::chat_messages::timestamp)
                    .max();
                if messaged > before["messaged_at"].as_u64() {
                    after["messaged_at"] = json!(messaged);
                }
                after
            }
            (true, None) => before.clone(),
            _ => Value::Null,
        };
        if after == before {
            return;
        }
        if after.is_null() {
            if let Some(people) = self.state["last_seen"]["people"].as_object_mut() {
                people.remove(&peer);
            }
        } else {
            self.state["last_seen"]["people"][&peer] = after;
        }
        let _ = self.persist();
    }

    /// The app was in use (opened, in the foreground; called again every few minutes while it
    /// is): remembers today's local day and, from the second call of a new day on, writes the
    /// new day into the records of chats with people met in person once their delay is over.
    pub fn last_seen_activity(&mut self, offset_min: i64) -> Result<Value> {
        if self.is_anonymous() {
            return Ok(json!({"ok":true}));
        }
        let now = (self.wall_clock)();
        let day = local_day(now, offset_min);
        if self.state["last_seen"]["day"].as_i64() != Some(day) {
            // The chats to update: one-to-one, met in person (one list request a day), each
            // after its own random delay. Also while switched off (the record then says `00000`
            // again): the server sees the same daily rewrite either way.
            let list = self.get("/chats")?;
            self.state["last_seen"]["day"] = json!(day);
            self.state["last_seen"]["due"] = json!({});
            for chat in list["chats"].as_array().into_iter().flatten() {
                if chat["kind"] != "direct" || chat["met_in_person"] != true {
                    continue;
                }
                if let Some(id) = chat["id"].as_str() {
                    self.state["last_seen"]["due"][id] = json!(now + jitter());
                }
            }
            self.persist()?;
        }
        let due: Vec<String> = self.state["last_seen"]["due"]
            .as_object()
            .into_iter()
            .flatten()
            .filter(|(_, at)| at.as_u64().is_some_and(|at| at <= now))
            .map(|(id, _)| id.clone())
            .collect();
        let mut updated = 0;
        for chat in &due {
            // Gone or unreachable: the chat's next sync or the next day tries again.
            if self.refresh_last_seen(chat).is_ok() {
                updated += 1;
                self.clear_due(chat);
            } else {
                // Not written (offline, server): the next report tries again.
                self.state["last_seen"]["due"][chat] = json!(now);
            }
        }
        if !due.is_empty() {
            self.persist()?;
        }
        Ok(json!({"ok":true,"day":day,"updated":updated}))
    }

    /// Rewrite this device's record in one chat (a synced chat at once, else after a sync).
    fn refresh_last_seen(&mut self, chat: &str) -> Result<()> {
        // Written even when nothing changed (switched off: `00000` again), sealed anew.
        if self.state["receipts_sent"][chat].is_object() {
            self.state["receipts_sent"][chat]["force"] = json!(true);
        }
        if self.receipts.contains_key(chat) {
            self.publish_receipt(chat)
        } else {
            self.sync_chat(chat).map(|_| ())
        }
    }

    /// What the apps show: per person met in person, `today`, `week` or `older`, against the
    /// device's local calendar (`offset_min` east of UTC). Empty while this account has it off.
    pub fn last_seen(&mut self, offset_min: i64) -> Value {
        let enabled = self.last_seen_enabled();
        let mut people = BTreeMap::new();
        if enabled {
            let today = local_day((self.wall_clock)(), offset_min);
            for (id, entry) in self.state["last_seen"]["people"]
                .as_object()
                .into_iter()
                .flatten()
            {
                if let Some(day) = seen_day(entry, offset_min) {
                    people.insert(id.clone(), json!(bucket(day, today)));
                }
            }
        }
        json!({"enabled":enabled,"people":people})
    }

    /// The switch in Privacy settings. Takes effect at once: every one-to-one chat with someone
    /// met in person gets the new record now (`00000` when off).
    pub fn set_last_seen(&mut self, on: bool) -> Result<Value> {
        anyhow::ensure!(!self.is_anonymous(), "account_required");
        self.store_receipt_setting(SETTING, json!(on))?;
        if let Some(due) = self.state["last_seen"]["due"].as_object_mut() {
            due.clear();
        }
        let list = self.get("/chats")?;
        let chats: Vec<String> = list["chats"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|c| c["kind"] == "direct" && c["met_in_person"] == true)
            .filter_map(|c| c["id"].as_str().map(str::to_owned))
            .collect();
        for chat in chats {
            let _ = self.refresh_last_seen(&chat);
        }
        self.persist()?;
        Ok(json!({"ok":true,"on":on}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn days_follow_the_local_calendar() {
        // 2026-12-14 23:30 UTC is already the 15th in Berlin (+60) and still the 14th in New York.
        let at = 1_765_755_000_000u64;
        assert_eq!(local_day(at, 0) + 1, local_day(at, 60));
        assert_eq!(local_day(at, -300), local_day(at, 0));
        // Offsets beyond any real time zone are clamped.
        assert_eq!(local_day(at, 100_000), local_day(at, 14 * 60));
    }

    /// Days since 1970 of Monday 2026-12-14.
    const MONDAY: i64 = 20_801;
    const HOUR: u64 = 3_600_000;

    #[test]
    fn the_week_is_the_last_seven_days_on_every_weekday() {
        for (weekday, today) in (MONDAY..MONDAY + 7).enumerate() {
            assert_eq!(bucket(today + 1, today), "today"); // a sender ahead in time zone
            assert_eq!(bucket(today, today), "today");
            for ago in 1..=6 {
                assert_eq!(
                    bucket(today - ago, today),
                    "week",
                    "weekday {weekday}, {ago} days ago"
                );
            }
            for ago in [7, 8, 30] {
                assert_eq!(
                    bucket(today - ago, today),
                    "older",
                    "weekday {weekday}, {ago} days ago"
                );
            }
        }
        // On a Friday, someone active last Saturday was not away for over a week.
        assert_eq!(bucket(MONDAY - 2, MONDAY + 4), "week");
    }

    #[test]
    fn known_moments_count_on_the_viewers_calendar() {
        // Tuesday 23:30 UTC: still Tuesday in UTC, Wednesday in Berlin (+60).
        let at = MONDAY as u64 * 24 * HOUR + 47 * HOUR + HOUR / 2;
        // Announced as Tuesday by a sender west of the viewer.
        let entry = json!({"day":MONDAY + 1,"announced_at":at});
        assert_eq!(seen_day(&entry, 0), Some(MONDAY + 1));
        assert_eq!(seen_day(&entry, 60), Some(MONDAY + 2));
        assert_eq!(seen_day(&entry, -300), Some(MONDAY + 1));
        // A message today beats an older announced day.
        let entry = json!({"day":MONDAY - 3,"messaged_at":at});
        assert_eq!(seen_day(&entry, 60), Some(MONDAY + 2));
        assert_eq!(seen_day(&Value::Null, 0), None);
        assert!(within_day(at, MONDAY + 1));
        assert!(!within_day(at, MONDAY - 1));
    }

    #[test]
    fn wire_values_have_one_length() {
        assert_eq!(encode(Some(20_436)), "20436");
        assert_eq!(encode(Some(7)), "00007");
        assert_eq!(encode(None), HIDDEN);
        assert_eq!(encode(Some(0)), HIDDEN);
        assert_eq!(decode(&json!("20436")), Some(Some(20_436)));
        assert_eq!(decode(&json!(HIDDEN)), Some(None));
        assert_eq!(decode(&json!("2043")), None);
        assert_eq!(decode(&json!(20_436)), None);
        assert_eq!(decode(&Value::Null), None);
        for _ in 0..200 {
            let j = jitter();
            assert!((JITTER_MIN_MS..JITTER_MAX_MS).contains(&j));
        }
    }
}
