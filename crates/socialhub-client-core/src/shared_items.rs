//! Posts, events, spaces and projects shared into a chat (docs/specs/chat-shared-items.md).
//!
//! Sharing a post (or an event, space or project) sends its link as the message text and a
//! reference inside the encrypted message body: `{"shared": {"kind", "id", …snapshot}}`. The
//! server stores and relays the sealed message as before and never learns what was shared.
//!
//! The recipient's device builds the card from the item itself (`post_get` for posts, which the
//! server answers only for readers who may see the post). The snapshot is only what the card
//! shows while that request is on its way or the device is offline, so it is kept minimal:
//! for a met or close-friends post it holds no content at all (author and audience only), so a
//! recipient who isn't in the audience learns nothing of the post from the message.

use serde_json::{json, Map, Value};

pub const MAX_ID: usize = 128;
pub const MAX_NAME: usize = 120;
pub const MAX_EXCERPT: usize = 280;
pub const MAX_DETAIL: usize = 80;
pub const MAX_MEDIA: u64 = 50;

fn clean(value: &Value, max: usize) -> Option<String> {
    let text: String = value
        .as_str()?
        .chars()
        .filter(|c| !c.is_control() || *c == '\n')
        .collect::<String>()
        .lines()
        .map(|line| line.split_whitespace().collect::<Vec<_>>().join(" "))
        .collect::<Vec<_>>()
        .join("\n")
        .trim()
        .chars()
        .take(max)
        .collect();
    (!text.is_empty()).then_some(text)
}

fn one_line(value: &Value, max: usize) -> Option<String> {
    clean(value, max * 2).map(|text| {
        text.split_whitespace()
            .collect::<Vec<_>>()
            .join(" ")
            .chars()
            .take(max)
            .collect()
    })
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

fn date(value: &Value) -> Option<String> {
    value.as_str().filter(|d| valid_date(d)).map(str::to_owned)
}

/// The shared item of a message, cleaned; `None` when it is missing or malformed (the message
/// text, the item's link, always stays readable on its own).
///
/// - `post`: `id`, `audience` (`public`, `met` or `close`), `author` (name), `author_id`,
///   `created_at`; public posts also `text` (an excerpt), `location`, `media_count`,
///   `media_kind` (`image` or `video`) and `ai`.
/// - `event`, `space`, `project`: `id`, `name`, `starts_at` (events, projects), `area`.
pub fn attached(value: &Value) -> Option<Value> {
    let item = value.as_object()?;
    let kind = item.get("kind")?.as_str()?;
    let id = item.get("id")?.as_str().filter(|id| valid_id(id))?;
    let mut out = Map::new();
    out.insert("kind".into(), json!(kind));
    out.insert("id".into(), json!(id));
    let mut put = |key: &str, value: Option<Value>| {
        if let Some(value) = value {
            out.insert(key.into(), value);
        }
    };
    match kind {
        "post" => {
            let audience = match item.get("audience").and_then(Value::as_str) {
                Some(a @ ("public" | "met" | "close")) => a,
                _ => return None,
            };
            put("audience", Some(json!(audience)));
            put(
                "author",
                one_line(&value["author"], MAX_NAME).map(Value::from),
            );
            put(
                "author_id",
                value["author_id"]
                    .as_str()
                    .filter(|id| valid_id(id))
                    .map(Value::from),
            );
            put("created_at", date(&value["created_at"]).map(Value::from));
            if audience == "public" {
                put("text", clean(&value["text"], MAX_EXCERPT).map(Value::from));
                put(
                    "location",
                    one_line(&value["location"], MAX_DETAIL).map(Value::from),
                );
                let count = value["media_count"].as_u64().unwrap_or(0).min(MAX_MEDIA);
                if count > 0 {
                    put("media_count", Some(json!(count)));
                    put(
                        "media_kind",
                        match value["media_kind"].as_str() {
                            Some(k @ ("image" | "video")) => Some(json!(k)),
                            _ => Some(json!("image")),
                        },
                    );
                }
                if value["ai"] == true {
                    put("ai", Some(json!(true)));
                }
            }
        }
        "event" | "space" | "project" => {
            put(
                "name",
                Some(Value::from(one_line(&value["name"], MAX_NAME)?)),
            );
            if kind != "space" {
                put("starts_at", date(&value["starts_at"]).map(Value::from));
            }
            put(
                "area",
                one_line(&value["area"], MAX_DETAIL).map(Value::from),
            );
        }
        _ => return None,
    }
    Some(Value::Object(out))
}

/// The card state of a shared post, as the recipient may see it now:
/// `{"state":"available","post":…}`, `{"state":"deleted"}` (the author deleted it, said only to
/// readers who could see it) or `{"state":"unavailable"}` (not shared with this account, hidden,
/// held, or the key is missing). Network failures stay errors: the card keeps its snapshot.
pub fn post_state(result: anyhow::Result<Value>) -> anyhow::Result<Value> {
    match result {
        Ok(found) => {
            let post = &found["posts"][0];
            if post.is_null()
                || !post["error"].is_null()
                || matches!(post["body_access"].as_str(), Some("unreadable" | "hidden"))
            {
                Ok(json!({"state":"unavailable"}))
            } else {
                Ok(json!({"state":"available","post":post}))
            }
        }
        Err(error) => {
            let message = error.to_string();
            if message.starts_with("410") {
                Ok(json!({"state":"deleted"}))
            } else if message.starts_with("404")
                || message.starts_with("403")
                || message.contains("invalid_opaque_id")
            {
                Ok(json!({"state":"unavailable"}))
            } else {
                Err(error)
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_a_public_post_snapshot() {
        let item = attached(&json!({
            "kind":"post","id":"0b0c6a5e-3f53-4c55-9d6b-0e7c1d2a9f10","audience":"public",
            "author":"Ana  Lima","author_id":"acct_1","created_at":"2026-12-12T10:00:00Z",
            "text":"Sunset at the lake\n\nso calm","location":"Lisbon","media_count":3,
            "media_kind":"video","ai":true,"extra":"dropped"
        }))
        .unwrap();
        assert_eq!(item["author"], "Ana Lima");
        assert_eq!(item["text"], "Sunset at the lake\n\nso calm");
        assert_eq!(item["media_count"], 3);
        assert_eq!(item["media_kind"], "video");
        assert_eq!(item["ai"], true);
        assert!(item.get("extra").is_none());
    }

    #[test]
    fn a_private_post_carries_no_content() {
        let item = attached(&json!({
            "kind":"post","id":"p-1","audience":"close","author":"Ana",
            "text":"secret","location":"Home","media_count":2,"ai":true
        }))
        .unwrap();
        assert_eq!(item["audience"], "close");
        assert_eq!(item["author"], "Ana");
        for key in ["text", "location", "media_count", "media_kind", "ai"] {
            assert!(item.get(key).is_none(), "{key} must not travel");
        }
    }

    #[test]
    fn cleans_gatherings_and_drops_malformed_items() {
        let event = attached(&json!({"kind":"event","id":"ev-1","name":"Night  Market",
            "starts_at":"2026-12-11T18:00:00Z","area":"Mitte"}))
        .unwrap();
        assert_eq!(event["name"], "Night Market");
        let space =
            attached(&json!({"kind":"space","id":"sp-1","name":"Garden","starts_at":"2026"}))
                .unwrap();
        assert!(space.get("starts_at").is_none());
        assert!(attached(&json!({"kind":"event","id":"ev-1","starts_at":"<x>"})).is_none());
        assert!(attached(&json!({"kind":"person","id":"p","name":"x"})).is_none());
        assert!(attached(&json!({"kind":"post","id":"bad id/..","audience":"public"})).is_none());
        assert!(attached(&json!({"kind":"post","id":"p","audience":"everyone"})).is_none());
        assert!(attached(&json!(null)).is_none());
        let long = "x".repeat(1000);
        let post = attached(
            &json!({"kind":"post","id":"p","audience":"public","text":long,"media_count":900}),
        )
        .unwrap();
        assert_eq!(post["text"].as_str().unwrap().chars().count(), MAX_EXCERPT);
        assert_eq!(post["media_count"], MAX_MEDIA);
    }

    #[test]
    fn maps_post_lookups_to_card_states() {
        let ok = post_state(Ok(json!({"posts":[{"id":"p","text":"hi"}]}))).unwrap();
        assert_eq!(ok["state"], "available");
        let locked = post_state(Ok(json!({"posts":[{"id":"p","body_access":"unreadable"}]})));
        assert_eq!(locked.unwrap()["state"], "unavailable");
        let gone = post_state(Err(anyhow::anyhow!("410: deleted"))).unwrap();
        assert_eq!(gone["state"], "deleted");
        let hidden = post_state(Err(anyhow::anyhow!("404: unavailable"))).unwrap();
        assert_eq!(hidden["state"], "unavailable");
        assert!(post_state(Err(anyhow::anyhow!("network down"))).is_err());
    }
}
