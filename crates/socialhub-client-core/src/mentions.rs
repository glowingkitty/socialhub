//! Space and event mentions in chat messages (docs/specs/chat-mentions.md).
//!
//! Typing "@" in a chat picks a space or an event; the message text keeps "@Name" and the
//! encrypted body carries a small snapshot per mention: the public id, the name and the date
//! (events) or area (spaces) as they were when it was sent. The server only ever sees the
//! sealed message, so it never learns who mentioned what. Recipients open the space or event
//! by id; if they can't see it (a private event), the snapshot still names it.

use serde::{Deserialize, Serialize};
use serde_json::Value;

/// At most this many mentions per message.
pub const MAX_MENTIONS: usize = 10;
pub const MAX_NAME: usize = 120;
pub const MAX_ID: usize = 128;
pub const MAX_DETAIL: usize = 80;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum MentionKind {
    Space,
    Event,
    Project,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Mention {
    pub kind: MentionKind,
    pub id: String,
    pub name: String,
    /// Events: the start as an ISO 8601 date-time (or date), as the sender saw it.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub starts_at: Option<String>,
    /// Spaces: the area (city or district); events may carry their venue's area too.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub area: Option<String>,
}

fn clean(value: &Value, max: usize) -> Option<String> {
    let text: String = value
        .as_str()?
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .filter(|c| !c.is_control())
        .take(max)
        .collect();
    (!text.is_empty()).then_some(text)
}

fn valid_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= MAX_ID
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | ':' | '.'))
}

fn valid_date(date: &str) -> bool {
    date.len() <= 40
        && date
            .chars()
            .all(|c| c.is_ascii_digit() || matches!(c, '-' | ':' | 'T' | 'Z' | '+' | '.'))
        && date.chars().take(4).all(|c| c.is_ascii_digit())
}

/// The mentions of a message that still appear in its text ("@Name"), cleaned, without
/// duplicates and at most [`MAX_MENTIONS`]. Anything malformed is dropped, never an error:
/// a mention is a convenience on top of the text, which always stays readable on its own.
pub fn attached_to(text: &str, value: &Value) -> Vec<Mention> {
    let mut mentions: Vec<Mention> = Vec::new();
    for item in value.as_array().into_iter().flatten() {
        let kind = match item["kind"].as_str() {
            Some("space") => MentionKind::Space,
            Some("event") => MentionKind::Event,
            Some("project") => MentionKind::Project,
            _ => continue,
        };
        let Some(id) = item["id"].as_str().filter(|id| valid_id(id)) else {
            continue;
        };
        let Some(name) = clean(&item["name"], MAX_NAME) else {
            continue;
        };
        if !text.contains(&format!("@{name}"))
            || mentions.iter().any(|m| m.kind == kind && m.id == id)
        {
            continue;
        }
        let starts_at = (kind != MentionKind::Space)
            .then(|| clean(&item["starts_at"], 40))
            .flatten()
            .filter(|date| valid_date(date));
        let area = clean(&item["area"], MAX_DETAIL);
        mentions.push(Mention {
            kind,
            id: id.to_owned(),
            name,
            starts_at,
            area,
        });
        if mentions.len() == MAX_MENTIONS {
            break;
        }
    }
    mentions
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn keeps_mentions_named_in_the_text() {
        let mentions = attached_to(
            "Come to @Repair Café Kreuzberg on Friday, then @Night Market",
            &json!([
                {"kind":"space","id":"sp-1","name":"Repair Café Kreuzberg","area":"Kreuzberg"},
                {"kind":"event","id":"ev-9","name":"Night Market","starts_at":"2026-12-11T18:00:00Z","area":"Mitte"},
            ]),
        );
        assert_eq!(mentions.len(), 2);
        assert_eq!(mentions[0].kind, MentionKind::Space);
        assert_eq!(mentions[0].area.as_deref(), Some("Kreuzberg"));
        assert_eq!(
            mentions[1].starts_at.as_deref(),
            Some("2026-12-11T18:00:00Z")
        );
    }

    #[test]
    fn drops_removed_malformed_and_duplicate_mentions() {
        let mentions = attached_to(
            "See @Garden",
            &json!([
                {"kind":"space","id":"sp-1","name":"Garden"},
                {"kind":"space","id":"sp-1","name":"Garden"},
                {"kind":"space","id":"sp-2","name":"Library"},
                {"kind":"person","id":"p-1","name":"Garden"},
                {"kind":"event","id":"bad id/../","name":"Garden"},
                {"kind":"event","id":"ev-1","name":"Garden","starts_at":"<script>"},
                "nonsense",
            ]),
        );
        assert_eq!(mentions.len(), 2);
        assert_eq!(mentions[1].id, "ev-1");
        assert_eq!(mentions[1].starts_at, None);
        assert!(attached_to("text", &json!(null)).is_empty());
    }

    #[test]
    fn caps_the_number_of_mentions() {
        let items: Vec<Value> = (0..20)
            .map(|i| json!({"kind":"space","id":format!("s{i}"),"name":"A"}))
            .collect();
        assert_eq!(attached_to("@A", &json!(items)).len(), MAX_MENTIONS);
    }
}
