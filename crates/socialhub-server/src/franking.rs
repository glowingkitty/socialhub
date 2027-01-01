//! Message franking, the server's side (docs/specs/report-evidence.md "Chats").
//!
//! The server never reads a chat. With each message it stores the sender's commitment and
//! delivers it with a tag only it can make: an HMAC over the commitment, the chat, the sender,
//! the message and the time. A report brings the message, its key and the tag back. Then the
//! tag proves that this sender sent this commitment in this chat at this time, and the key proves
//! that the commitment is to exactly this content. Nothing about the message has to be kept for it.
//!
//! Tag keys (`SOCIALHUB_FRANKING_KEYS`, `id:secret` pairs, the first one signs, the others still
//! verify) allow rotation. Without them one is derived from the identifier key, as `i1`.
use crate::{
    error::{ApiError, Result},
    security::keyed,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::sync::RwLock;

static KEYS: RwLock<Vec<(String, String)>> = RwLock::new(Vec::new());
const DERIVED: &str = "i1";

/// `id:secret` pairs, comma separated.
pub fn parse_keys(value: &str) -> anyhow::Result<Vec<(String, String)>> {
    value
        .split(',')
        .map(str::trim)
        .filter(|pair| !pair.is_empty())
        .map(|pair| {
            let (id, secret) = pair.split_once(':').unwrap_or_default();
            anyhow::ensure!(
                (1..=16).contains(&id.len())
                    && id.bytes().all(|b| b.is_ascii_alphanumeric())
                    && id != DERIVED
                    && secret.len() >= 32,
                "SOCIALHUB_FRANKING_KEYS: id:secret pairs, the secret at least 32 characters"
            );
            Ok((id.to_owned(), secret.to_owned()))
        })
        .collect()
}
pub fn set_keys(keys: Vec<(String, String)>) {
    *KEYS.write().unwrap_or_else(|e| e.into_inner()) = keys;
}

/// The mac under key `id`, or none for a key this server doesn't have.
fn mac(id: &str, message: &str) -> Option<String> {
    if id == DERIVED {
        return Some(keyed("message-franking-tag", message));
    }
    let keys = KEYS.read().unwrap_or_else(|e| e.into_inner());
    let (_, secret) = keys.iter().find(|(known, _)| known == id)?;
    Some(keyed(&format!("message-franking-tag\n{secret}"), message))
}
fn covered(commitment: &str, chat: &str, sender: &str, message: &str, at: DateTime<Utc>) -> String {
    format!(
        "v1\n{commitment}\n{chat}\n{sender}\n{message}\n{}",
        at.timestamp_micros()
    )
}
/// The tag delivered with a message.
pub fn tag(commitment: &str, chat: &str, sender: &str, message: &str, at: DateTime<Utc>) -> Value {
    let id = KEYS
        .read()
        .unwrap_or_else(|e| e.into_inner())
        .first()
        .map_or(DERIVED.to_owned(), |(id, _)| id.clone());
    let tag = mac(&id, &covered(commitment, chat, sender, message, at));
    json!({"v":1,"key":id,"tag":tag})
}
/// A commitment as it is stored: 32 bytes in base64.
pub fn valid_commitment(value: &str) -> bool {
    value.len() == 44 && STANDARD.decode(value).is_ok_and(|raw| raw.len() == 32)
}

#[derive(Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub struct Tag {
    v: u8,
    key: String,
    tag: String,
}
/// A disclosed chat message (or the newest edit of one).
#[derive(Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub struct Message {
    pub message_id: String,
    pub sender_id: String,
    created_at: DateTime<Utc>,
    key: String,
    pub body: Value,
    tag: Tag,
}
/// A disclosed message request.
#[derive(Deserialize, Serialize, Clone)]
#[serde(deny_unknown_fields)]
pub struct Request {
    key: String,
    pub body: Value,
}
/// Largest disclosed body: a long text with its media descriptions.
const BODY_BYTES: usize = 64 * 1024;

fn mismatch() -> ApiError {
    ApiError::invalid("evidence_does_not_match")
}
fn commitment_of(key: &str, scope: &str, sender: &str, body: &Value) -> Result<String> {
    let key = STANDARD.decode(key).map_err(|_| mismatch())?;
    if key.len() != 32 || !body.is_object() || crate::security::canonical(body).len() > BODY_BYTES {
        return Err(mismatch());
    }
    socialhub_crypto::message_commitment(&key, scope, sender, body).map_err(|_| mismatch())
}
impl Message {
    /// Whether this sender sent exactly this in this chat. An error for evidence that doesn't
    /// add up; `false` when the key that made the tag is gone, so nothing can be said.
    pub fn verify(&self, chat: &str) -> Result<bool> {
        let commitment = commitment_of(&self.key, chat, &self.sender_id, &self.body)?;
        let covered = covered(
            &commitment,
            chat,
            &self.sender_id,
            &self.message_id,
            self.created_at,
        );
        let Some(expected) = mac(&self.tag.key, &covered) else {
            return Ok(false);
        };
        if self.tag.v != 1
            || expected.len() != self.tag.tag.len()
            || !openssl::memcmp::eq(expected.as_bytes(), self.tag.tag.as_bytes())
        {
            return Err(mismatch());
        }
        Ok(true)
    }
}
impl Request {
    /// The same for a message request, against the commitment stored with it.
    pub fn verify(&self, request: &str, sender: &str, stored: &str) -> Result<()> {
        let commitment = commitment_of(&self.key, request, sender, &self.body)?;
        if !openssl::memcmp::eq(commitment.as_bytes(), stored.as_bytes()) {
            return Err(mismatch());
        }
        Ok(())
    }
}
/// What a message says: its text or the text of an edit.
pub fn text_of(body: &Value) -> &str {
    body["control"]["text"]
        .as_str()
        .or(body["text"].as_str())
        .unwrap_or("")
}
/// Whether it carries a picture, video, file or sticker. Those go to a person.
pub fn has_media(body: &Value) -> bool {
    body["media"].as_array().is_some_and(|m| !m.is_empty())
        || body["attachment"].is_object()
        || body["sticker"].is_object()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_rotate_and_unknown_ones_say_nothing() {
        assert!(parse_keys("k1:short").is_err());
        assert!(parse_keys(&format!("i1:{}", "a".repeat(32))).is_err());
        let both = format!("k2:{},k1:{}", "b".repeat(32), "a".repeat(32));
        let keys = parse_keys(&both).unwrap();
        assert_eq!(keys[0].0, "k2");
        let body = json!({"text":"hi"});
        let key = STANDARD.encode([7u8; 32]);
        let commitment = commitment_of(&key, "c", "a", &body).unwrap();
        assert!(valid_commitment(&commitment));
        let at = DateTime::from_timestamp_micros(1_800_000_000_123_456).unwrap();
        let message = |tag: Value| Message {
            message_id: "m".into(),
            sender_id: "a".into(),
            created_at: at,
            key: key.clone(),
            body: body.clone(),
            tag: serde_json::from_value(tag).unwrap(),
        };
        set_keys(vec![keys[1].clone()]);
        let old = tag(&commitment, "c", "a", "m", at);
        assert_eq!(old["key"], "k1");
        // After the rotation the old tag still verifies, the new ones use the new key.
        set_keys(keys.clone());
        assert!(message(old.clone()).verify("c").unwrap());
        assert_eq!(tag(&commitment, "c", "a", "m", at)["key"], "k2");
        // Another key's id on the same tag, another chat: refused. A retired key: no statement.
        let mut wrong = old.clone();
        wrong["key"] = json!("k2");
        assert!(message(wrong).verify("c").is_err());
        assert!(message(old.clone()).verify("other").is_err());
        set_keys(vec![keys[0].clone()]);
        assert!(!message(old).verify("c").unwrap());
        set_keys(vec![]);
    }
}
