//! Everyone in a chat reads the same message (docs/specs/chat-same-message.md).
//!
//! A chat message travels encrypted twice in one signed packet: for the devices in the chat now,
//! and for the account's archive (new devices, long absences). Apps write the same body into
//! both. A device that can read both compares them, and every reader compares what it opened
//! with the commitment in the signed packet (franking.rs). What doesn't match is kept as a
//! neutral notice, on every path a message can arrive.
use crate::{crypto, decode_json, digest, franking, purpose, text, Client, Transport};
use anyhow::Result;
use serde_json::{json, Value};

/// The body field that marks a message whose copies don't match.
pub const FIELD: &str = "copies_differ";

/// What a surface without its own words for it shows.
const TEXT: &str = "This message can't be shown, because its two copies don't match.";

/// The body kept instead.
pub fn notice() -> Value {
    json!({"text":TEXT,FIELD:true})
}
pub fn is_notice(body: &Value) -> bool {
    body[FIELD] == true
}
/// The same body, whatever the order of its fields. What can't be read never matches.
fn same(a: &Value, b: &Value) -> bool {
    matches!((crate::canonical(a), crate::canonical(b)), (Ok(a), Ok(b)) if a == b)
}

/// The archive copy of a packet, as far as this device can tell.
enum Archive {
    Body(Value),
    /// The epoch's key is known to be right and the copy doesn't open with it.
    Broken,
    /// No key yet, or an older epoch whose key can't be checked.
    Unknown {
        later: bool,
    },
}

impl<T: Transport> Client<T> {
    fn archive_copy(&mut self, chat: &str, m: &Value) -> Archive {
        let Ok(epoch) = text(&m["epoch_id"]).map(str::to_owned) else {
            return Archive::Broken;
        };
        let memo = format!("{chat}/{epoch}");
        // One failed request per sync is enough, however many messages wait for the key.
        if self.archive_key_misses.contains(&memo) {
            return Archive::Unknown { later: true };
        }
        let Ok(key) = self.archive_key(chat, &epoch) else {
            self.archive_key_misses.insert(memo);
            return Archive::Unknown { later: true };
        };
        let context = purpose(
            "chat-archive-message",
            json!({"conversation_id":chat,"message_id":m["message_id"],"epoch_id":epoch,"sender_id":m["sender_id"]}),
        );
        let opened = crypto(
            json!({"key":key,"envelope":m["archive"],"context":context}),
            "open",
        )
        .and_then(|opened| decode_json(&opened["plaintext"]));
        match opened {
            Ok(body) => Archive::Body(body),
            Err(_) if self.checked_archive_keys.contains(&memo) => Archive::Broken,
            Err(_) => Archive::Unknown { later: false },
        }
    }

    /// The body to keep for a packet of which only the archive copy can be read here.
    pub(crate) fn archived_message(&mut self, chat: &str, m: &Value) -> Result<Value> {
        match self.archive_copy(chat, m) {
            Archive::Body(body)
                if franking::matches(&body, &m["commitment"], chat, &m["sender_id"]) =>
            {
                Ok(body)
            }
            Archive::Body(_) | Archive::Broken => Ok(notice()),
            Archive::Unknown { .. } => anyhow::bail!("archive_key_unavailable"),
        }
    }

    /// The body to keep for a packet whose live copy was decrypted (`None`: to no message).
    /// Without the archive key the comparison is noted and made on a later sync.
    pub(crate) fn live_message(&mut self, chat: &str, m: &Value, live: Option<Value>) -> Value {
        let Some(live) =
            live.filter(|b| franking::matches(b, &m["commitment"], chat, &m["sender_id"]))
        else {
            return notice();
        };
        match self.archive_copy(chat, m) {
            Archive::Body(archived) if same(&live, &archived) => live,
            Archive::Body(_) | Archive::Broken => notice(),
            Archive::Unknown { later } => {
                if let (true, Ok(check)) = (later, digest(&live)) {
                    let id = m["message_id"].as_str().unwrap_or("");
                    self.state["copy_checks"][chat][id] = json!({"digest":check,"packet":{
                        "message_id":m["message_id"],"epoch_id":m["epoch_id"],
                        "sender_id":m["sender_id"],"archive":m["archive"]}});
                }
                live
            }
        }
    }

    /// The comparisons that waited for an archive key. True when something changed.
    pub(crate) fn finish_copy_checks(&mut self, chat: &str) -> Result<bool> {
        let waiting = match self.state["copy_checks"][chat].as_object() {
            Some(waiting) if !waiting.is_empty() => waiting.clone(),
            _ => return Ok(false),
        };
        let mut changed = false;
        for (id, check) in waiting {
            let row = self.state["history"][chat]
                .as_array()
                .and_then(|rows| rows.iter().find(|row| row["id"] == id.as_str()))
                .cloned();
            if let Some(mut row) = row {
                let fits = match self.archive_copy(chat, &check["packet"]) {
                    Archive::Unknown { later: true } => continue,
                    Archive::Unknown { later: false } => true,
                    Archive::Broken => false,
                    Archive::Body(body) => digest(&body).is_ok_and(|d| check["digest"] == d),
                };
                if !fits {
                    row["body"] = notice();
                    self.remember_message(chat, row)?;
                }
            }
            if let Some(waiting) = self.state["copy_checks"][chat].as_object_mut() {
                waiting.remove(&id);
            }
            changed = true;
        }
        if self.state["copy_checks"][chat]
            .as_object()
            .is_some_and(serde_json::Map::is_empty)
        {
            if let Some(all) = self.state["copy_checks"].as_object_mut() {
                all.remove(chat);
            }
        }
        Ok(changed)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bodies_are_compared_by_content_not_by_order() {
        let a: Value = serde_json::from_str(r#"{"text":"Hi","reply_to":"m"}"#).unwrap();
        let b: Value = serde_json::from_str(r#"{"reply_to":"m","text":"Hi"}"#).unwrap();
        assert!(same(&a, &b));
        assert!(!same(&a, &json!({"text":"Hi"})));
        assert!(!same(&a, &json!({"text":"Hi","reply_to":"other"})));
        assert!(is_notice(&notice()));
        assert!(!is_notice(&a));
    }
}
