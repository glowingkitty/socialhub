//! Disappearing messages for whole chats (docs/specs/disappearing-messages.md).
//!
//! A timer change is an ordinary encrypted application message with the body
//! `{"text":"","system":{"type":"timer","seconds":N}}`. Its authority comes from the signed
//! packet: in a group only a change sent by an admin counts (the chat's `admins` and owner, as
//! last seen in `GET /chats/{id}`); in a one-to-one chat both members' changes count. The current
//! setting is that of the newest accepted change; without one, the timer of the newest message
//! (every timed message carries `"expires_in": N` in its encrypted body); without that, Off.
//!
//! While the setting is on, the core adds `expires_in` to every timed body and the same hint
//! next to the packet, and to the upload hint of chat attachments. An edit carries the remaining
//! time of the message it edits. Expired messages leave the projection and the stored history.
use crate::{chat_messages, Client, Transport};
use anyhow::{ensure, Result};
use chrono::{DateTime, Utc};
use serde_json::{json, Value};

/// The timer choices in seconds: 30 s, 5 min, 1 h, 8 h, 1 day, 1 week, 4 weeks (0 is Off).
pub const TIMER_OPTIONS: [u64; 7] = [30, 300, 3600, 28_800, 86_400, 604_800, 2_419_200];
/// Longest `expires_in` a message may carry (the server's limit, 30 days).
pub const MAX_EXPIRES_IN: u64 = 2_592_000;

/// `seconds` is Off or one of the choices.
pub fn valid_timer(seconds: u64) -> bool {
    seconds == 0 || TIMER_OPTIONS.contains(&seconds)
}

/// When a timed message disappears (unix ms): its server time plus its `expires_in`.
pub(crate) fn expires_at_ms(message: &Value) -> Option<u64> {
    let seconds = message["body"]["expires_in"]
        .as_u64()
        .filter(|s| (1..=MAX_EXPIRES_IN).contains(s))?;
    Some(chat_messages::timestamp(message)? + seconds * 1000)
}

/// Whether a stored message's time is up at `now` (unix ms).
pub(crate) fn expired(message: &Value, now: u64) -> bool {
    expires_at_ms(message).is_some_and(|end| now >= end)
}

/// RFC 3339 form of a unix-ms instant.
pub(crate) fn rfc3339(ms: u64) -> Value {
    i64::try_from(ms)
        .ok()
        .and_then(DateTime::<Utc>::from_timestamp_millis)
        .map_or(Value::Null, |t| json!(t.to_rfc3339()))
}

/// The seconds of a timer change event, if it is one.
pub(crate) fn timer_change(event: &Value) -> Option<u64> {
    let system = &event["body"]["system"];
    if system["type"] != "timer" || !event["body"]["control"].is_null() {
        return None;
    }
    system["seconds"].as_u64().filter(|s| valid_timer(*s))
}

/// Whether `sender` may change the timer of a chat with these roles
/// (`{"group":bool,"admins":[ids],"owner_id":id}`, from `GET /chats/{id}`). One-to-one chats and
/// chats whose roles this device has not seen yet: everyone.
pub(crate) fn may_change(roles: &Value, sender: &str) -> bool {
    if roles["group"] != true {
        return true;
    }
    roles["owner_id"] == sender
        || roles["admins"]
            .as_array()
            .into_iter()
            .flatten()
            .any(|a| a == sender || a["id"] == sender)
}

/// The chat's current setting from its (stored) history, oldest first.
pub(crate) fn setting(history: &[Value], roles: &Value) -> u64 {
    let changes = history.iter().rev().find_map(|event| {
        let seconds = timer_change(event)?;
        may_change(roles, event["sender_id"].as_str()?).then_some(seconds)
    });
    if let Some(seconds) = changes {
        return seconds;
    }
    history
        .iter()
        .rev()
        .find(|m| m["body"]["control"].is_null() && m["body"]["system"].is_null())
        .and_then(|m| m["body"]["expires_in"].as_u64())
        .filter(|s| TIMER_OPTIONS.contains(s))
        .unwrap_or(0)
}

/// Remaining whole seconds (at least 1) until `end` (unix ms).
fn remaining(end: u64, now: u64) -> u64 {
    end.saturating_sub(now).div_ceil(1000).max(1)
}

impl<T: Transport> Client<T> {
    /// Remember who may change a chat's timer, from its `GET /chats/{id}` metadata.
    pub(crate) fn remember_chat_roles(&mut self, chat: &str, info: &Value) -> bool {
        if info["kind"].is_string() {
            let roles = json!({
                "group": info["kind"] == "group",
                "admins": info["admins"],
                "owner_id": info["owner_id"],
            });
            if self.state["chat_roles"][chat] != roles {
                self.state["chat_roles"][chat] = roles;
                return true;
            }
        }
        false
    }

    /// Leave out stored messages whose time is up.
    pub(crate) fn prune_expired(&mut self, chat: &str) -> bool {
        let now = (self.wall_clock)();
        if self
            .history_indexes
            .get(chat)
            .is_some_and(|index| index.earliest_expiry.is_none_or(|end| end > now))
        {
            return false;
        }
        if let Some(messages) = self.state["history"][chat].as_array_mut() {
            let previous = messages.len();
            messages.retain(|m| !expired(m, now));
            if previous != messages.len() {
                self.history_indexes.remove(chat);
                return true;
            }
        }
        false
    }

    /// The setting of a chat from this device's stored history (no network).
    pub fn disappearing_seconds(&self, chat: &str) -> u64 {
        let history = self.state["history"][chat]
            .as_array()
            .map(Vec::as_slice)
            .unwrap_or(&[]);
        setting(history, &self.state["chat_roles"][chat])
    }

    /// The upload hint for an attachment of a chat: its timer while the setting is on.
    pub(crate) fn attachment_expiry(&self, chat: Option<&str>, scope: &str) -> Option<u64> {
        let chat = chat.filter(|_| matches!(scope, "chat" | "chat_file"))?;
        Some(self.disappearing_seconds(chat)).filter(|s| *s > 0)
    }

    /// Put the timer into an outgoing body and return the matching request hint: timed
    /// messages get the chat's setting, an edit the remaining time of its target, system lines
    /// and other actions none.
    pub(crate) fn apply_timer(&self, chat: &str, body: &mut Value) -> Result<Option<u64>> {
        if let Some(fields) = body.as_object_mut() {
            // A forwarded body keeps nothing of its source's timer.
            fields.remove("expires_in");
        }
        let hint = if matches!(
            body["control"]["kind"].as_str(),
            Some("edit" | "voice_transcript")
        ) {
            let target = body["control"]["message"].as_str().unwrap_or_default();
            chat_messages::find(&self.state["history"][chat], target)
                .ok()
                .and_then(expires_at_ms)
                .map(|end| remaining(end, (self.wall_clock)()))
        } else if body["control"].is_null() && body["system"].is_null() {
            Some(self.disappearing_seconds(chat)).filter(|s| *s > 0)
        } else {
            None
        };
        if let Some(seconds) = hint {
            body["expires_in"] = json!(seconds);
        }
        Ok(hint)
    }

    /// `{"seconds":N,"can_change":bool}` for a chat, after syncing it.
    pub fn chat_disappearing(&mut self, chat: &str) -> Result<Value> {
        self.sync_chat(chat)?;
        Ok(self.local_chat_disappearing(chat))
    }

    pub fn local_chat_disappearing(&self, chat: &str) -> Value {
        let me = self.account["id"].as_str().unwrap_or_default();
        json!({
            "seconds": self.disappearing_seconds(chat),
            "can_change": may_change(&self.state["chat_roles"][chat], me),
        })
    }

    /// Change a chat's timer (`0` for Off): sends the change as a system line to everyone.
    /// Refuses unknown values and non-admins in groups. Setting the current value sends nothing.
    pub fn set_chat_disappearing(&mut self, chat: &str, seconds: u64) -> Result<Value> {
        ensure!(valid_timer(seconds), "invalid_disappearing_timer");
        let info = self.get(&format!("/chats/{chat}"))?;
        self.remember_chat_roles(chat, &info);
        let me = self.account["id"].as_str().unwrap_or_default().to_owned();
        ensure!(
            may_change(&self.state["chat_roles"][chat], &me),
            "403: admin_required"
        );
        self.sync_chat(chat)?;
        if self.disappearing_seconds(chat) == seconds {
            return Ok(json!({"seconds":seconds,"can_change":true,"changed":false}));
        }
        let sent = self.send_chat_body(
            chat,
            json!({"text":"","system":{"type":"timer","seconds":seconds}}),
        )?;
        Ok(json!({"seconds":seconds,"can_change":true,"changed":true,"message":sent}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn message(id: &str, seq: u64, sender: &str, body: Value) -> Value {
        json!({"id":id,"sequence":seq,"sender":sender,"sender_id":sender,"sender_device_id":sender,"created_at":"2026-12-03T00:00:00Z","body":body})
    }
    fn timer(id: &str, seq: u64, sender: &str, seconds: u64) -> Value {
        message(
            id,
            seq,
            sender,
            json!({"text":"","system":{"type":"timer","seconds":seconds}}),
        )
    }
    fn group() -> Value {
        json!({"group":true,"admins":["alice"],"owner_id":"alice"})
    }

    #[test]
    fn the_newest_accepted_change_sets_the_timer() {
        let history = [timer("1", 1, "alice", 3600), timer("2", 2, "bob", 30)];
        // One-to-one: both count.
        assert_eq!(setting(&history, &json!({"group":false})), 30);
        // Group: Bob is no admin, his change is ignored.
        assert_eq!(setting(&history, &group()), 3600);
        // Unknown values never count.
        assert_eq!(setting(&[timer("1", 1, "alice", 31)], &group()), 0);
        assert_eq!(setting(&[], &group()), 0);
    }

    #[test]
    fn without_a_change_line_the_newest_message_tells_the_setting() {
        let history = [
            message("1", 1, "bob", json!({"text":"old","expires_in":30})),
            message("2", 2, "bob", json!({"text":"new","expires_in":86400})),
            message(
                "3",
                3,
                "alice",
                json!({"control":{"kind":"edit","message":"2","text":"x"},"expires_in":17}),
            ),
        ];
        assert_eq!(setting(&history, &group()), 86400);
        let off = [
            history[0].clone(),
            message("4", 4, "bob", json!({"text":"plain"})),
        ];
        assert_eq!(setting(&off, &group()), 0);
    }

    #[test]
    fn expiry_counts_from_the_server_time() {
        let m = message("1", 1, "bob", json!({"text":"hi","expires_in":30}));
        let sent = chat_messages::timestamp(&m).unwrap();
        assert_eq!(expires_at_ms(&m), Some(sent + 30_000));
        assert!(!expired(&m, sent + 29_999));
        assert!(expired(&m, sent + 30_000));
        assert_eq!(rfc3339(sent + 30_000), json!("2026-12-03T00:00:30+00:00"));
        // Out-of-range timers are ignored rather than trusted.
        let bad = message("2", 2, "bob", json!({"text":"hi","expires_in":0}));
        assert_eq!(expires_at_ms(&bad), None);
        assert_eq!(remaining(sent + 30_000, sent + 100), 30);
        assert_eq!(remaining(sent, sent + 5), 1);
    }
}
