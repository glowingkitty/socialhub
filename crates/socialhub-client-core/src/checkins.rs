//! Check-ins (docs/specs/check-ins.md).
//!
//! - **Event check-in**: "I'm here" at an event (its parent for a sub-event), on the server
//!   (`PUT /events/{id}/checkin`), seen only by people checked in there too.
//! - **Space check-in**: never on the server. The own check-in is in the encrypted `preferences`
//!   record (`space_checkin`: `{"s": space id, "u": until ms, "a": audience, "n": notify}`), and
//!   travels only inside the peer cards (sealed per connection) of the chosen audience as
//!   `{"s","u"}`. A recipient shows it only when it saved that space itself (the apps decide, with
//!   their own saved list). The opt-in notification is a preview sealed to each audience device.
//! - **Settings**: `checkin_settings` in the same record: `{"enabled", "audience", "notify",
//!   "asked", "nearby", "muted": [space ids]}`.
use crate::{Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;

pub const SPACE_CHECKIN: &str = "space_checkin";
pub const SETTINGS: &str = "checkin_settings";
pub const AUDIENCES: [&str; 3] = ["nobody", "met", "close"];
/// The settings' audience before anyone chose one (owner: People I've met, no pushes).
pub const DEFAULT_AUDIENCE: &str = "met";
/// The first ask preselects the strongest privacy.
pub const FIRST_ASK_AUDIENCE: &str = "nobody";
/// A space check-in lasts at most this long.
pub const SPACE_HOURS: u64 = 3;
pub const SPACE_MS: u64 = SPACE_HOURS * 3600 * 1000;
/// At most this many spaces muted for suggestions.
pub const MAX_MUTED: usize = 200;
const MAX_ID: usize = 80;

/// An event id as the server accepts it: lower-case letters, digits and dashes (UUIDs and ids
/// bundled in the apps such as `40c3`), so it is always one path segment.
pub fn valid_event_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= MAX_ID
        && id
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
}

fn valid_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= MAX_ID && !id.chars().any(char::is_control)
}

/// `checkin_settings`: an object with known keys only.
pub fn valid_settings(value: &Value) -> bool {
    let Some(map) = value.as_object() else {
        return value.is_null();
    };
    map.iter().all(|(k, v)| match k.as_str() {
        "enabled" | "notify" | "asked" | "nearby" => v.is_boolean(),
        "audience" => v.as_str().is_some_and(|a| AUDIENCES.contains(&a)),
        "muted" => v.as_array().is_some_and(|all| {
            all.len() <= MAX_MUTED && all.iter().all(|s| s.as_str().is_some_and(valid_id))
        }),
        _ => false,
    })
}

/// `space_checkin`: `{"s","u","a","n"}` or null.
pub fn valid_space_checkin(value: &Value) -> bool {
    value.is_null()
        || (value["s"].as_str().is_some_and(valid_id)
            && value["u"].is_u64()
            && value["a"].as_str().is_some_and(|a| AUDIENCES.contains(&a))
            && value["n"].is_boolean()
            && value.as_object().is_some_and(|m| m.len() == 4))
}

/// The settings with defaults filled in.
pub fn settings_of(stored: &Value) -> Value {
    let audience = stored["audience"]
        .as_str()
        .filter(|a| AUDIENCES.contains(a))
        .unwrap_or(DEFAULT_AUDIENCE);
    json!({
        "enabled": stored["enabled"].as_bool().unwrap_or(true),
        "audience": audience,
        "notify": stored["notify"].as_bool().unwrap_or(false),
        "asked": stored["asked"].as_bool().unwrap_or(false),
        "nearby": stored["nearby"].as_bool().unwrap_or(false),
        "muted": stored["muted"].as_array().cloned().unwrap_or_default(),
    })
}

/// The own space check-in when it is still running at `now`.
pub fn running(value: &Value, now: u64) -> Option<&Value> {
    (valid_space_checkin(value) && !value.is_null() && value["u"].as_u64()? > now).then_some(value)
}

/// What a peer's card carries for a peer in the audience: `{"s","u"}`.
pub fn card_entry(own: &Value, now: u64, peer_is_close: bool) -> Option<Value> {
    let own = running(own, now)?;
    crate::event_marks::in_audience(own["a"].as_str()?, peer_is_close)
        .then(|| json!({"s": own["s"], "u": own["u"]}))
}

/// A received entry, checked again.
pub fn valid_card_entry(value: &Value) -> bool {
    value["s"].as_str().is_some_and(valid_id)
        && value["u"].is_u64()
        && value.as_object().is_some_and(|m| m.len() == 2)
}

/// Received check-ins that a device should show: running, at a space it saved, not muted.
/// `received` is `{peer: {"s","u"}}`; answers `{peer: {"s","u"}}`.
pub fn visible(received: &Value, saved: &[String], muted: &[String], now: u64) -> Value {
    let map: Map<String, Value> = received
        .as_object()
        .into_iter()
        .flatten()
        .filter(|(_, e)| {
            valid_card_entry(e)
                && e["u"].as_u64().is_some_and(|u| u > now)
                && e["s"]
                    .as_str()
                    .is_some_and(|s| saved.iter().any(|k| k == s) && !muted.iter().any(|k| k == s))
        })
        .map(|(k, v)| (k.clone(), v.clone()))
        .collect();
    Value::Object(map)
}

/// The sealed preview's plaintext for a space check-in notification (≤ 512 bytes).
pub fn notify_plaintext(from: &str, space: &str, title: &str, until: u64) -> Vec<u8> {
    let cut = |text: &str, max: usize| text.chars().take(max).collect::<String>();
    crate::canonical(&json!({
        "v": 1, "from": cut(from, 60), "checkin": {"s": space, "t": cut(title, 80), "u": until},
    }))
    .unwrap_or_default()
}

impl<T: Transport> Client<T> {
    // ---- event check-ins ---------------------------------------------------------------------

    /// "I'm here" at an event. `window` (ISO times) only for events the server can't read the
    /// time of. Answers `{"event_id","ends_at"}` (the parent for a sub-event).
    pub fn event_checkin(&mut self, id: &str, window: Option<(&str, &str)>) -> Result<Value> {
        ensure!(valid_event_id(id), "invalid_event");
        let body = match window {
            Some((starts, ends)) => json!({"starts_at": starts, "ends_at": ends}),
            None => json!({}),
        };
        let out = self.call(
            "PUT",
            &format!("/events/{id}/checkin"),
            Some(body),
            BTreeMap::new(),
        )?;
        self.state["own_event_checkin"] = out.clone();
        self.persist()?;
        Ok(out)
    }

    /// "I left".
    pub fn event_checkout(&mut self, id: &str) -> Result<Value> {
        ensure!(valid_event_id(id), "invalid_event");
        let out = self.call(
            "DELETE",
            &format!("/events/{id}/checkin"),
            None,
            BTreeMap::new(),
        )?;
        self.state["own_event_checkin"] = Value::Null;
        self.persist()?;
        Ok(out)
    }

    /// The active event check-in: `{"checkin": {"event_id","ends_at"} | null}`.
    pub fn own_event_checkin(&mut self) -> Result<Value> {
        let out = self.get("/me/checkin")?;
        self.state["own_event_checkin"] = out["checkin"].clone();
        Ok(out)
    }

    /// Who else is here (only while checked in here).
    pub fn event_checkins(&mut self, id: &str) -> Result<Value> {
        ensure!(valid_event_id(id), "invalid_event");
        self.get(&format!("/events/{id}/checkins"))
    }

    // ---- settings ----------------------------------------------------------------------------

    /// The check-in settings with defaults.
    pub fn checkin_settings(&mut self) -> Result<Value> {
        let settings = self.preferences()?;
        Ok(settings_of(&settings[SETTINGS]))
    }

    /// Changes the given settings keys; the others stay. Answers the full settings.
    pub fn set_checkin_settings(&mut self, change: &Value) -> Result<Value> {
        ensure!(
            change.is_object() && valid_settings(change),
            "invalid_preference"
        );
        let settings = self.update_preference(SETTINGS, |current| {
            let mut next = current.as_object().cloned().unwrap_or_default();
            for (k, v) in change.as_object().into_iter().flatten() {
                next.insert(k.clone(), v.clone());
            }
            Ok(Value::Object(next))
        })?;
        Ok(settings_of(&settings[SETTINGS]))
    }

    // ---- space check-ins ---------------------------------------------------------------------

    /// "I'm here" at a saved space: lasts [`SPACE_HOURS`] (or until `until`, if sooner), seen by
    /// `audience` (`nobody`, `met`, `close`) in their peer cards; with `notify`, the audience's
    /// devices also get a sealed notification. The choice becomes the default (asked once).
    /// Answers `{"checkin": {"s","u","a","n"}, "notified": n}`.
    pub fn space_checkin(
        &mut self,
        space: &str,
        title: &str,
        audience: &str,
        notify: bool,
    ) -> Result<Value> {
        ensure!(valid_id(space), "invalid_space");
        ensure!(AUDIENCES.contains(&audience), "invalid_preference");
        let now = (self.wall_clock)();
        let entry = json!({"s": space, "u": now + SPACE_MS, "a": audience, "n": notify});
        self.update_preference(SPACE_CHECKIN, |_| Ok(entry.clone()))?;
        let settings = self.update_preference(SETTINGS, |current| {
            let mut next = current.as_object().cloned().unwrap_or_default();
            next.insert("audience".into(), json!(audience));
            next.insert("notify".into(), json!(notify));
            next.insert("asked".into(), json!(true));
            Ok(Value::Object(next))
        })?;
        self.cache_space_checkin(&settings);
        self.persist()?;
        let notified = if notify && audience != "nobody" {
            self.notify_space_checkin(space, title, audience, now + SPACE_MS)
                .unwrap_or(0)
        } else {
            0
        };
        Ok(json!({"checkin": entry, "notified": notified}))
    }

    /// "I left", the geofence was left, or the account is switched away: ends it at once.
    pub fn space_checkout(&mut self) -> Result<Value> {
        let settings = self.update_preference(SPACE_CHECKIN, |_| Ok(Value::Null))?;
        self.cache_space_checkin(&settings);
        self.persist()?;
        Ok(json!({"checkin": null}))
    }

    /// The own space check-in when it is still running.
    pub fn own_space_checkin(&mut self) -> Result<Value> {
        let settings = self.preferences()?;
        self.cache_space_checkin(&settings);
        let now = (self.wall_clock)();
        Ok(json!({"checkin": running(&settings[SPACE_CHECKIN], now).cloned()}))
    }

    /// Ends every check-in of this account (switching to another account: only the active one
    /// can be checked in). Best effort for the event check-in.
    pub fn end_all_checkins(&mut self) -> Result<Value> {
        let event = self.state["own_event_checkin"]["event_id"]
            .as_str()
            .map(str::to_owned)
            .or_else(|| {
                self.own_event_checkin()
                    .ok()
                    .and_then(|v| v["checkin"]["event_id"].as_str().map(str::to_owned))
            });
        let ended_event = match event {
            Some(id) => self.event_checkout(&id).is_ok(),
            None => true,
        };
        let ended_space = self.space_checkout().is_ok();
        Ok(json!({"event": ended_event, "space": ended_space}))
    }

    /// Remember the own entry for the cards; a change bumps the card version.
    pub(crate) fn cache_space_checkin(&mut self, settings: &Value) {
        let entry = if valid_space_checkin(&settings[SPACE_CHECKIN]) {
            settings[SPACE_CHECKIN].clone()
        } else {
            Value::Null
        };
        if self.state["own_space_checkin"] != entry {
            self.state["own_space_checkin"] = entry;
            self.bump_card_version();
        }
    }

    /// The entry for one peer's card, or `None`.
    pub(crate) fn space_checkin_for_peer(&self, peer_id: &str) -> Option<Value> {
        let close = self.cached_close_friends().contains(peer_id);
        card_entry(&self.state["own_space_checkin"], (self.wall_clock)(), close)
    }

    /// A received card's entry; none or invalid removes it.
    pub(crate) fn store_peer_space_checkin(&mut self, from: &str, entry: &Value) {
        if !self.state["peer_space_checkins"].is_object() {
            self.state["peer_space_checkins"] = json!({});
        }
        if valid_card_entry(entry) {
            self.state["peer_space_checkins"][from] = entry.clone();
        } else if let Some(map) = self.state["peer_space_checkins"].as_object_mut() {
            map.remove(from);
        }
    }

    /// Running check-ins received from active connections: `{peer_id: {"s","u"}}`. The apps
    /// filter them by their own saved spaces ([`visible`]).
    pub fn peer_space_checkins(&self) -> Value {
        let now = (self.wall_clock)();
        let map: Map<String, Value> = self
            .active_connection_ids()
            .into_iter()
            .filter_map(|id| {
                let e = &self.state["peer_space_checkins"][&id];
                (valid_card_entry(e) && e["u"].as_u64().is_some_and(|u| u > now))
                    .then(|| (id, e.clone()))
            })
            .collect();
        Value::Object(map)
    }

    /// Seals the notification to every device of the audience and sends it. Returns how many
    /// pushes went out.
    fn notify_space_checkin(
        &mut self,
        space: &str,
        title: &str,
        audience: &str,
        until: u64,
    ) -> Result<u64> {
        let close = self.cached_close_friends();
        let people: Vec<String> = self
            .active_connection_ids()
            .into_iter()
            .filter(|p| crate::event_marks::in_audience(audience, close.contains(p)))
            .take(200)
            .collect();
        if people.is_empty() {
            return Ok(0);
        }
        let query = BTreeMap::from([
            ("people".to_owned(), people.join(",")),
            ("device".to_owned(), self.device_id.clone()),
        ]);
        let keys = self.call("GET", "/push/recipient-keys/people", None, query)?;
        let plaintext = notify_plaintext(&self.notification_name(), space, title, until);
        let mut previews = Map::new();
        let me = self.account["id"].clone();
        for d in keys["devices"].as_array().into_iter().flatten() {
            if d["account_id"] == me {
                continue;
            }
            let (Some(device), Some(key)) = (d["device_id"].as_str(), d["public_key"].as_str())
            else {
                continue;
            };
            if let Ok(sealed) = socialhub_crypto::notify::seal(key, &plaintext) {
                previews.insert(device.to_owned(), json!(sealed));
            }
        }
        if previews.is_empty() {
            return Ok(0);
        }
        let out = self.post_json(
            "/checkins/notify",
            json!({"people": people, "previews": previews}),
        )?;
        Ok(out["sent"].as_u64().unwrap_or(0))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn settings_default_to_met_without_pushes_and_reject_unknown_keys() {
        let s = settings_of(&Value::Null);
        assert_eq!(s["audience"], "met");
        assert_eq!(s["notify"], false);
        assert_eq!(s["enabled"], true);
        assert_eq!(s["asked"], false);
        assert!(valid_settings(
            &json!({"audience": "close", "muted": ["sp1"]})
        ));
        assert!(!valid_settings(&json!({"audience": "everyone"})));
        assert!(!valid_settings(&json!({"where": "here"})));
    }

    #[test]
    fn a_card_carries_a_running_check_in_only_for_the_audience() {
        let own = json!({"s": "sp1", "u": 10_000, "a": "close", "n": false});
        assert_eq!(
            card_entry(&own, 5_000, true),
            Some(json!({"s": "sp1", "u": 10_000}))
        );
        assert_eq!(card_entry(&own, 5_000, false), None);
        assert_eq!(card_entry(&own, 10_000, true), None, "expired");
        let nobody = json!({"s": "sp1", "u": 10_000, "a": "nobody", "n": false});
        assert_eq!(card_entry(&nobody, 5_000, true), None);
        let met = json!({"s": "sp1", "u": 10_000, "a": "met", "n": true});
        assert!(card_entry(&met, 5_000, false).is_some());
        assert!(!valid_space_checkin(
            &json!({"s": "sp1", "u": 1, "a": "met", "n": false, "lat": 1})
        ));
    }

    #[test]
    fn a_recipient_shows_only_running_check_ins_at_spaces_it_saved() {
        let received = json!({
            "anna": {"s": "xhain", "u": 10_000},
            "bo": {"s": "garden", "u": 10_000},
            "cy": {"s": "xhain", "u": 4_000},
            "di": {"s": "muted", "u": 10_000},
            "ed": {"s": "xhain", "u": 10_000, "lat": 52.5},
        });
        let saved = vec!["xhain".to_owned(), "muted".to_owned()];
        let out = visible(&received, &saved, &["muted".to_owned()], 5_000);
        assert_eq!(out, json!({"anna": {"s": "xhain", "u": 10_000}}));
    }

    #[test]
    fn the_notification_fits_a_sealed_preview() {
        let long = "x".repeat(400);
        let plain = notify_plaintext(
            &long,
            "a5c1e9a2-0000-4000-8000-000000000000",
            &long,
            u64::MAX,
        );
        assert!(
            plain.len() <= socialhub_crypto::notify::MAX_PLAINTEXT,
            "{}",
            plain.len()
        );
        let v: Value = serde_json::from_slice(&plain).unwrap();
        assert_eq!(v["checkin"]["s"], "a5c1e9a2-0000-4000-8000-000000000000");
        assert!(v.get("lat").is_none() && v["checkin"].get("lat").is_none());
    }
}
