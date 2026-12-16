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
const KEYS: [&str; 9] = [
    // The Posts connect card was closed, or Buffer got connected (docs/specs/crossposting.md).
    "buffer_connect_card_dismissed",
    "hide_ai_media",
    "blocked_people",
    "post_composer_audience",
    "public_post_audio",
    crate::crosspost::SETTING,
    crate::receipts::SETTING,
    crate::receipts::CHAT_SETTING,
    crate::last_seen::SETTING,
];
/// At most this many blocked people, each an app person id of bounded length.
const MAX_BLOCKED: usize = 500;
const MAX_ID: usize = 80;

fn valid(key: &str, value: &Value) -> bool {
    match key {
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
        "blocked_people" => {
            value.is_null()
                || value.as_array().is_some_and(|ids| {
                    ids.len() <= MAX_BLOCKED
                        && ids.iter().all(|id| {
                            id.as_str()
                                .is_some_and(|id| !id.is_empty() && id.len() <= MAX_ID)
                        })
                })
        }
        _ => value.is_boolean() || value.is_null(),
    }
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
        Ok((id, revision, data))
    }

    /// This account's private settings: `{key: value}`.
    pub fn preferences(&mut self) -> Result<Value> {
        if self.is_anonymous() {
            bail!("403: account_required");
        }
        Ok(Value::Object(self.preference_record()?.2))
    }

    /// Set one private setting on every device (merged with other devices' changes).
    pub fn set_preference(&mut self, key: &str, value: Value) -> Result<Value> {
        self.update_preference(key, |_| Ok(value.clone()))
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
            match self.save_record(
                &json!({"v": 1, "settings": settings}),
                PREFERENCES,
                id.as_deref(),
                revision,
            ) {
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
    fn the_connect_card_choice_is_an_allowed_boolean() {
        let key = "buffer_connect_card_dismissed";
        assert!(KEYS.contains(&key));
        assert!(valid(key, &json!(true)));
        assert!(!valid(key, &json!("yes")));
    }
}
