//! Events this account is going to or interested in, and who may see that
//! (docs/specs/events-projects.md "Interested and who sees it").
//!
//! - **Own marks**: a list in the end-to-end encrypted `preferences` record, one entry per event,
//!   `g:<event id>` (going) or `i:<event id>` (interested). Interested never reaches the server;
//!   going on a member event is also a sign-up (the server needs that to let the host count it),
//!   going on a community listing is only this list. The server never learns who is interested.
//! - **Audience** (`event_audience`): `nobody` (only me), `close` (close friends) or `met`
//!   (people met in person, the default).
//! - **Sharing**: the marks travel only inside the peer card, which is already sealed per
//!   connection, for the peers in the audience, like the birthday (`crate::birthday`).
//! - **Received**: `peer_event_marks` (`{peer_id: [{"i": id, "s": "g"|"i"}]}`), kept on the device.
use crate::preferences::{joined_ids, JOINED_LISTINGS};
use crate::{Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Map, Value};

pub const MARKS: &str = "event_marks";
pub const AUDIENCE: &str = "event_audience";
pub const AUDIENCES: [&str; 3] = ["nobody", "close", "met"];
pub const DEFAULT_AUDIENCE: &str = "met";
/// At most this many events are marked; marking one more drops the oldest.
pub const MAX_MARKS: usize = 200;
/// A card carries at most this many (the newest).
pub const MAX_SHARED: usize = 40;
const MAX_ID: usize = 80;

/// An entry is `g:` or `i:` and an event id.
fn entry(value: &Value) -> Option<(char, &str)> {
    let text = value.as_str()?;
    let (kind, id) = if let Some(id) = text.strip_prefix("g:") {
        ('g', id)
    } else {
        ('i', text.strip_prefix("i:")?)
    };
    (!id.is_empty() && id.len() <= MAX_ID).then_some((kind, id))
}

pub fn valid_marks(value: &Value) -> bool {
    value.is_null()
        || value
            .as_array()
            .is_some_and(|all| all.len() <= MAX_MARKS && all.iter().all(|e| entry(e).is_some()))
}

pub fn valid_audience(value: &Value) -> bool {
    value.is_null() || value.as_str().is_some_and(|a| AUDIENCES.contains(&a))
}

/// `(kind, id)` in the order marked.
pub fn parse(value: &Value) -> Vec<(char, String)> {
    value
        .as_array()
        .map(|all| {
            all.iter()
                .filter_map(|e| entry(e).map(|(k, id)| (k, id.to_owned())))
                .collect()
        })
        .unwrap_or_default()
}

/// The list after marking `id` (`going`, `interested`, or `None` to clear); null when empty.
pub fn with_mark(value: &Value, id: &str, mark: Option<&str>) -> Value {
    let mut all = parse(value);
    all.retain(|(_, known)| known != id);
    match mark {
        Some("going") => all.push(('g', id.to_owned())),
        Some("interested") => all.push(('i', id.to_owned())),
        _ => {}
    }
    let extra = all.len().saturating_sub(MAX_MARKS);
    all.drain(..extra);
    if all.is_empty() {
        Value::Null
    } else {
        Value::from(
            all.into_iter()
                .map(|(k, id)| format!("{k}:{id}"))
                .collect::<Vec<_>>(),
        )
    }
}

/// What a card carries: the newest marks, going ones from joined listings included.
pub fn shared(settings: &Map<String, Value>) -> Vec<Value> {
    let mut all = parse(settings.get(MARKS).unwrap_or(&Value::Null));
    for id in joined_ids(settings.get(JOINED_LISTINGS).unwrap_or(&Value::Null)) {
        if !all.iter().any(|(_, known)| *known == id) {
            all.push(('g', id));
        }
    }
    all.iter()
        .rev()
        .take(MAX_SHARED)
        .map(|(k, id)| json!({"i": id, "s": k.to_string()}))
        .collect()
}

/// Whether a peer is in the audience (pure; the close-friends list comes from the caller).
pub fn in_audience(audience: &str, peer_is_close: bool) -> bool {
    match audience {
        "met" => true,
        "close" => peer_is_close,
        _ => false,
    }
}

/// A received list, checked again.
pub fn valid_shared(value: &Value) -> bool {
    value.as_array().is_some_and(|all| {
        all.len() <= MAX_SHARED
            && all.iter().all(|e| {
                e["i"]
                    .as_str()
                    .is_some_and(|id| !id.is_empty() && id.len() <= MAX_ID)
                    && matches!(e["s"].as_str(), Some("g" | "i"))
            })
    })
}

impl<T: Transport> Client<T> {
    /// Mark an event `going`, `interested` or clear it, on every device. Peers in the audience
    /// get the new card with the next card sync.
    pub fn set_event_mark(&mut self, id: &str, mark: Option<&str>) -> Result<Value> {
        ensure!(!id.is_empty() && id.len() <= MAX_ID, "invalid_preference");
        ensure!(
            matches!(mark, None | Some("going" | "interested")),
            "invalid_preference"
        );
        let mut settings =
            self.update_preference(MARKS, |current| Ok(with_mark(current, id, mark)))?;
        // Interested replaces going on a community listing, which is only a private list.
        let listed = joined_ids(&settings[JOINED_LISTINGS])
            .iter()
            .any(|known| known == id);
        if mark == Some("interested") && listed {
            settings = self.update_preference(JOINED_LISTINGS, |current| {
                Ok(crate::preferences::with_joined(current, id, false))
            })?;
        }
        self.cache_settings(&settings);
        self.persist()?;
        Ok(settings)
    }

    /// Who sees which events this account is going to or interested in.
    pub fn set_event_audience(&mut self, audience: &str) -> Result<Value> {
        ensure!(AUDIENCES.contains(&audience), "invalid_preference");
        let settings = self.update_preference(AUDIENCE, |_| Ok(json!(audience)))?;
        self.cache_settings(&settings);
        self.persist()?;
        Ok(settings)
    }

    /// Re-read the marks and the audience (another device may have changed them).
    pub fn refresh_own_event_marks(&mut self) {
        if self.is_anonymous() {
            return;
        }
        if let Ok(settings) = self.preferences() {
            self.cache_settings(&settings);
        }
    }

    fn cache_settings(&mut self, settings: &Value) {
        if let Value::Object(map) = settings {
            self.cache_event_marks(map);
        }
        self.cache_space_checkin(settings);
    }

    /// Remember what peers may see; a change bumps the card version.
    fn cache_event_marks(&mut self, settings: &Map<String, Value>) {
        let audience = settings
            .get(AUDIENCE)
            .and_then(Value::as_str)
            .filter(|a| AUDIENCES.contains(a))
            .unwrap_or(DEFAULT_AUDIENCE);
        let shared = json!({"audience": audience, "marks": shared(settings)});
        if self.state["own_event_marks"] != shared {
            self.state["own_event_marks"] = shared;
            self.bump_card_version();
        }
    }

    /// The close-friends list changed: if the marks go to close friends, cards change.
    pub(crate) fn event_marks_audience_changed(&mut self) {
        if self.state["own_event_marks"]["audience"] == "close" {
            self.bump_card_version();
        }
    }

    /// The marks for one peer's card, or `None` when they are not in the audience or there
    /// is nothing to share.
    pub(crate) fn event_marks_for_peer(&self, peer_id: &str) -> Option<Value> {
        let own = &self.state["own_event_marks"];
        let marks = own["marks"].as_array().filter(|m| !m.is_empty())?;
        let close = self.cached_close_friends().contains(peer_id);
        in_audience(own["audience"].as_str()?, close).then(|| Value::Array(marks.clone()))
    }

    /// A received card's marks; anything invalid (or none) removes the entry.
    pub(crate) fn store_peer_event_marks(&mut self, from: &str, marks: &Value) {
        if !self.state["peer_event_marks"].is_object() {
            self.state["peer_event_marks"] = json!({});
        }
        if valid_shared(marks) {
            self.state["peer_event_marks"][from] = marks.clone();
        } else if let Some(map) = self.state["peer_event_marks"].as_object_mut() {
            map.remove(from);
        }
    }

    /// Marks received in cards from active connections: `{peer_id: [{"i","s"}]}`.
    pub fn peer_event_marks(&self) -> Value {
        let map: Map<String, Value> = self
            .active_connection_ids()
            .into_iter()
            .filter_map(|id| {
                let marks = &self.state["peer_event_marks"][&id];
                marks
                    .as_array()
                    .is_some_and(|m| !m.is_empty())
                    .then(|| (id, marks.clone()))
            })
            .collect();
        Value::Object(map)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn marking_replaces_the_older_mark_and_clearing_removes_it() {
        let none = Value::Null;
        let interested = with_mark(&none, "e1", Some("interested"));
        assert_eq!(interested, json!(["i:e1"]));
        let going = with_mark(&interested, "e1", Some("going"));
        assert_eq!(going, json!(["g:e1"]));
        assert_eq!(with_mark(&going, "e1", None), Value::Null);
        assert_eq!(
            with_mark(&going, "e2", Some("interested")),
            json!(["g:e1", "i:e2"])
        );
    }

    #[test]
    fn the_oldest_mark_is_dropped_at_the_limit() {
        let mut value = Value::Null;
        for n in 0..=MAX_MARKS {
            value = with_mark(&value, &format!("e{n}"), Some("interested"));
        }
        assert_eq!(parse(&value).len(), MAX_MARKS);
        assert_eq!(parse(&value)[0].1, "e1");
        assert!(valid_marks(&value));
        assert!(!valid_marks(&json!(["x:e1"])));
        assert!(!valid_marks(&json!([""])));
    }

    #[test]
    fn a_card_carries_the_newest_marks_and_joined_listings_as_going() {
        let mut settings = Map::new();
        settings.insert(MARKS.into(), json!(["i:a", "g:b"]));
        settings.insert(JOINED_LISTINGS.into(), json!(["c", "b"]));
        let out = shared(&settings);
        assert_eq!(out.len(), 3);
        assert_eq!(out[0], json!({"i": "c", "s": "g"}));
        assert!(valid_shared(&Value::Array(out)));
        assert!(!valid_shared(&json!([{"i": "a", "s": "x"}])));
    }

    #[test]
    fn the_audience_decides_who_gets_the_marks() {
        assert!(in_audience("met", false));
        assert!(in_audience("close", true));
        assert!(!in_audience("close", false));
        assert!(!in_audience("nobody", true));
        assert!(valid_audience(&json!("met")) && !valid_audience(&json!("everyone")));
    }
}
