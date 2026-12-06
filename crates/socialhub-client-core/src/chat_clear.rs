//! "Clear chat" for everyone (docs/specs/chat-clear.md). The clear is an ordinary end-to-end
//! encrypted message, a system line `{"type":"cleared","through":N}`: every device of every
//! member that reads it (now, or when it comes back online) drops its copies of the messages up
//! to `N`, with their media keys, and keeps them out for good (the same floor as a deleted chat,
//! so neither a sync nor the archive brings them back). Messages after `N` stay. Next to the
//! packet a hint lets the server delete the ciphertext and the media it still holds for them.
use crate::{array, Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Value};
use std::collections::BTreeSet;

/// The newest message a clear line removes, when `message` is one (`None` otherwise). Only a
/// line after the messages it clears counts.
pub(crate) fn cleared_through(message: &Value) -> Option<u64> {
    let system = &message["body"]["system"];
    if system["type"] != "cleared" || !message["body"]["control"].is_null() {
        return None;
    }
    let through = system["through"].as_u64()?;
    let sequence = message["sequence"].as_u64()?;
    (through >= 1 && through < sequence).then_some(through)
}

/// Every stored media or file object a message body refers to (`object_id`, at any depth).
fn objects(value: &Value, out: &mut BTreeSet<String>) {
    match value {
        Value::Object(fields) => {
            for (key, value) in fields {
                match (key.as_str(), value) {
                    ("object_id", Value::String(id)) => {
                        out.insert(id.clone());
                    }
                    _ => objects(value, out),
                }
            }
        }
        Value::Array(items) => items.iter().for_each(|item| objects(item, out)),
        _ => {}
    }
}

impl<T: Transport> Client<T> {
    /// Clears a chat for everyone in it, on all their devices: up to the newest message this
    /// device has. Returns `{"cleared": bool, "through": N}`.
    pub fn clear_chat_for_everyone(&mut self, chat: &str) -> Result<Value> {
        ensure!(uuid::Uuid::parse_str(chat).is_ok(), "invalid_chat_id");
        self.sync_chat(chat)?;
        self.history(chat)?;
        let floor = self.deleted_through(chat);
        let stored = self.state["history"][chat].clone();
        let messages = array(&stored).map(|m| m.as_slice()).unwrap_or(&[]);
        let through = messages
            .iter()
            .filter_map(|m| m["sequence"].as_u64())
            .max()
            .unwrap_or(0);
        if through <= floor {
            return Ok(json!({"cleared": false, "through": floor}));
        }
        let mut ids = BTreeSet::new();
        for message in messages {
            if message["sequence"]
                .as_u64()
                .is_some_and(|seq| seq <= through)
            {
                objects(&message["body"], &mut ids);
            }
        }
        let ids: Vec<String> = ids.into_iter().take(5000).collect();
        self.send_chat_body_with_hints(
            chat,
            json!({"text":"","system":{"type":"cleared","through":through}}),
            json!({"clear":{"through":through,"objects":ids}}),
        )?;
        self.forget_chat_through(chat, through)?;
        Ok(json!({"cleared": true, "through": through}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_clear_line_counts_only_after_the_messages_it_clears() {
        let line = |through: u64, sequence: u64| json!({"sequence":sequence,"body":{"text":"","system":{"type":"cleared","through":through}}});
        assert_eq!(cleared_through(&line(4, 5)), Some(4));
        assert_eq!(cleared_through(&line(5, 5)), None);
        assert_eq!(cleared_through(&line(0, 5)), None);
        assert_eq!(
            cleared_through(&json!({"sequence":5,"body":{"text":"hi"}})),
            None
        );
    }

    #[test]
    fn media_and_file_objects_are_found_at_any_depth() {
        let mut out = BTreeSet::new();
        objects(
            &json!({"media":[{"file":{"object_id":"a","preview":{"object_id":"b"}}}],"attachment":{"object_id":"c"},"text":"object_id"}),
            &mut out,
        );
        assert_eq!(out.into_iter().collect::<Vec<_>>(), ["a", "b", "c"]);
    }
}
