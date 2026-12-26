//! Private account settings synced across devices (owner decision, 29 Nov 2026): one end-to-end
//! encrypted owner record (`preferences`) the server cannot read, e.g. `hide_ai_media` (hide
//! posts whose media carry the AI label) and `blocked_people` (people whose posts and comments
//! this account doesn't want to see). Guests keep such settings on the device only.
use crate::{array, Client, Transport};
use anyhow::{bail, ensure, Result};
use serde_json::{json, Map, Value};

pub const PREFERENCES: &str = "preferences";
const ATTEMPTS: usize = 4;
/// Settings this record may hold (small values only).
const KEYS: [&str; 16] = [
    // Catch-up nudge choices (docs/specs/catch-up-nudges.md).
    CATCH_UP,
    // The Posts connect card was closed, or Buffer got connected (docs/specs/crossposting.md).
    "buffer_connect_card_dismissed",
    "hide_ai_media",
    "blocked_people",
    // Joined community listings (docs/specs/events-projects.md "Joining").
    JOINED_LISTINGS,
    // Events this account is going to or interested in, and who sees that (event_marks.rs).
    crate::event_marks::MARKS,
    crate::event_marks::AUDIENCE,
    "post_composer_audience",
    "public_post_audio",
    crate::crosspost::SETTING,
    crate::receipts::SETTING,
    crate::receipts::CHAT_SETTING,
    crate::last_seen::SETTING,
    // Check-ins (docs/specs/check-ins.md): the running space check-in and the settings.
    crate::checkins::SPACE_CHECKIN,
    crate::checkins::SETTINGS,
    crate::lockdown::SETTING,
];
/// At most this many blocked people, each an app person id of bounded length.
const MAX_BLOCKED: usize = 500;
const MAX_ID: usize = 80;
/// The catch-up nudge choices: one object (enabled flag, device lease, a mark per person) the
/// server cannot read; the apps merge it, so it only has to stay small.
pub const CATCH_UP: &str = "catch_up";
const MAX_CATCH_UP: usize = 64 * 1024;
/// Community listings have no RSVP on the server: the ones this account joined are a list of
/// event ids in the encrypted record, so the server never learns which.
pub const JOINED_LISTINGS: &str = "joined_listings";
/// At most this many joined listings; joining one more drops the oldest.
pub const MAX_JOINED: usize = 200;

fn id_list(value: &Value, max: usize) -> bool {
    value.is_null()
        || value.as_array().is_some_and(|ids| {
            ids.len() <= max
                && ids.iter().all(|id| {
                    id.as_str()
                        .is_some_and(|id| !id.is_empty() && id.len() <= MAX_ID)
                })
        })
}

/// The joined ids in the order they were joined.
pub fn joined_ids(value: &Value) -> Vec<String> {
    value
        .as_array()
        .map(|ids| {
            ids.iter()
                .filter_map(|id| id.as_str().map(str::to_owned))
                .collect()
        })
        .unwrap_or_default()
}

/// The list after joining or leaving `id`; null when nothing is left.
pub(crate) fn with_joined(value: &Value, id: &str, joined: bool) -> Value {
    let mut ids = joined_ids(value);
    ids.retain(|known| known != id);
    if joined {
        ids.push(id.to_owned());
        let extra = ids.len().saturating_sub(MAX_JOINED);
        ids.drain(..extra);
    }
    if ids.is_empty() {
        Value::Null
    } else {
        Value::from(ids)
    }
}

fn valid(key: &str, value: &Value) -> bool {
    match key {
        CATCH_UP => {
            value.is_null()
                || (value.is_object()
                    && value.to_string().len() <= MAX_CATCH_UP
                    && value["enabled"].is_boolean())
        }
        // The Buffer connection for cross-posting (crosspost.rs), the key included.
        crate::crosspost::SETTING => crate::crosspost::valid_setting(value),
        crate::receipts::CHAT_SETTING => crate::receipts::valid_chat_settings(value),
        // The one-time public audio decision (docs/specs/posting.md "Audio clips").
        "public_post_audio" => {
            value.is_null() || matches!(value.as_str(), Some("audio" | "transcript"))
        }
        "post_composer_audience" => {
            value.is_null() || matches!(value.as_str(), Some("met" | "close" | "public"))
        }
        "blocked_people" => id_list(value, MAX_BLOCKED),
        JOINED_LISTINGS => id_list(value, MAX_JOINED),
        crate::event_marks::MARKS => crate::event_marks::valid_marks(value),
        crate::event_marks::AUDIENCE => crate::event_marks::valid_audience(value),
        crate::checkins::SPACE_CHECKIN => crate::checkins::valid_space_checkin(value),
        crate::checkins::SETTINGS => crate::checkins::valid_settings(value),
        // Always present (true or false), never removed: see `padded`.
        crate::lockdown::SETTING => value.is_boolean(),
        _ => value.is_boolean() || value.is_null(),
    }
}

/// Padding block of the preferences record.
const PAD_BLOCK: usize = 256;

/// The record payload, padded with spaces to whole [`PAD_BLOCK`]s. `true` counts as long as
/// `false`, so the ciphertext size never shows the lockdown flag.
pub(crate) fn padded(settings: &Map<String, Value>) -> Result<Value> {
    let mut payload = json!({"v": 1, "settings": settings, "pad": ""});
    let size = crate::canonical(&payload)?.len();
    let longest =
        size + usize::from(settings.get(crate::lockdown::SETTING) == Some(&Value::Bool(true)));
    let target = longest.div_ceil(PAD_BLOCK) * PAD_BLOCK;
    payload["pad"] = json!(" ".repeat(target - size));
    Ok(payload)
}

impl<T: Transport> Client<T> {
    fn preference_record(&mut self) -> Result<(Option<String>, u64, Map<String, Value>)> {
        let records = self.records(PREFERENCES)?;
        let first = array(&records)?.first().cloned();
        let data = first
            .as_ref()
            .and_then(|r| r["data"]["settings"].as_object().cloned())
            .unwrap_or_default();
        let id = first
            .as_ref()
            .and_then(|r| r["id"].as_str().map(str::to_owned));
        let revision = first
            .as_ref()
            .and_then(|r| r["revision"].as_u64())
            .unwrap_or(0);
        // A cached copy for code paths that must not ask the server (contact sync).
        let on = data.get(crate::lockdown::SETTING) == Some(&Value::Bool(true));
        if self.state["lockdown_on"].as_bool() != Some(on) {
            self.state["lockdown_on"] = Value::Bool(on);
        }
        Ok((id, revision, data))
    }

    /// This account's private settings: `{key: value}`.
    pub fn preferences(&mut self) -> Result<Value> {
        if self.is_anonymous() {
            bail!("403: account_required");
        }
        let mut settings = self.preference_record()?.2;
        // The record always holds the lockdown flag; off reads as unset (`lockdown` answers it).
        if settings.get(crate::lockdown::SETTING) == Some(&Value::Bool(false)) {
            settings.remove(crate::lockdown::SETTING);
        }
        Ok(Value::Object(settings))
    }

    /// Set one private setting on every device (merged with other devices' changes).
    pub fn set_preference(&mut self, key: &str, value: Value) -> Result<Value> {
        self.update_preference(key, |_| Ok(value.clone()))
    }

    /// Join or leave a community listing on every device of this account.
    pub fn join_listing(&mut self, id: &str, joined: bool) -> Result<Value> {
        ensure!(!id.is_empty() && id.len() <= MAX_ID, "invalid_preference");
        self.update_preference(JOINED_LISTINGS, |current| {
            Ok(with_joined(current, id, joined))
        })?;
        // Joining replaces "interested"; leaving a listing leaves no mark. The settings returned
        // are the whole record, marks included.
        self.set_event_mark(id, joined.then_some("going"))
    }

    pub(crate) fn update_preference(
        &mut self,
        key: &str,
        mut update: impl FnMut(&Value) -> Result<Value>,
    ) -> Result<Value> {
        if self.is_anonymous() {
            bail!("403: account_required");
        }
        ensure!(KEYS.contains(&key), "unknown_preference");
        let mut last = None;
        for _ in 0..ATTEMPTS {
            let (id, revision, mut settings) = self.preference_record()?;
            let value = update(settings.get(key).unwrap_or(&Value::Null))?;
            ensure!(valid(key, &value), "invalid_preference");
            if value.is_null() {
                settings.remove(key);
            } else {
                settings.insert(key.into(), value.clone());
            }
            // The lockdown flag is in every write (false when unset), so the record has the
            // same keys whether or not someone uses lockdown.
            settings
                .entry(crate::lockdown::SETTING)
                .or_insert(Value::Bool(false));
            match self.save_record(&padded(&settings)?, PREFERENCES, id.as_deref(), revision) {
                Ok(_) => return Ok(Value::Object(settings)),
                // Another device wrote first: read its version and apply this change again.
                Err(e) if e.to_string().starts_with("409") => last = Some(e),
                Err(e) => return Err(e),
            }
        }
        Err(last.unwrap_or_else(|| anyhow::anyhow!("409: preferences_conflict")))
    }
}

#[cfg(test)]
mod connect_card_tests {
    use super::*;

    #[test]
    fn the_catch_up_choices_are_a_small_object_with_an_enabled_flag() {
        assert!(KEYS.contains(&CATCH_UP));
        assert!(valid(CATCH_UP, &json!({"enabled": true, "marks": {}})));
        assert!(valid(CATCH_UP, &Value::Null));
        assert!(!valid(CATCH_UP, &json!({"marks": {}})));
        assert!(!valid(CATCH_UP, &json!([1])));
        assert!(!valid(
            CATCH_UP,
            &json!({"enabled": true, "x": "a".repeat(70_000)})
        ));
    }

    #[test]
    fn the_connect_card_choice_is_an_allowed_boolean() {
        let key = "buffer_connect_card_dismissed";
        assert!(KEYS.contains(&key));
        assert!(valid(key, &json!(true)));
        assert!(!valid(key, &json!("yes")));
    }
}

#[cfg(test)]
mod joined_listing_tests {
    use super::*;

    #[test]
    fn joining_and_leaving_keeps_each_id_once() {
        let one = with_joined(&Value::Null, "a", true);
        let two = with_joined(&with_joined(&one, "b", true), "a", true);
        assert_eq!(joined_ids(&two), ["b", "a"]);
        assert_eq!(joined_ids(&with_joined(&two, "b", false)), ["a"]);
        assert!(with_joined(&one, "a", false).is_null());
        assert!(valid(JOINED_LISTINGS, &two));
        assert!(!valid(JOINED_LISTINGS, &json!([1])));
    }

    #[test]
    fn the_oldest_join_is_dropped_at_the_limit() {
        let mut list = Value::Null;
        for n in 0..=MAX_JOINED {
            list = with_joined(&list, &n.to_string(), true);
        }
        let ids = joined_ids(&list);
        assert_eq!(ids.len(), MAX_JOINED);
        assert_eq!(ids[0], "1");
    }
}
