//! Content notifications (docs/specs/push-notifications.md "Content notifications").
//!
//! Before a message, like, comment or call goes out, the sender's device fetches the recipient
//! devices' notification keys (cached briefly) and seals a short preview to each
//! (`socialhub_crypto::notify`): `{"v":1,"from","group","text","post"}`. The server only passes
//! each device its own preview inside the push. Building previews never blocks the action: on
//! any failure the request carries no (or fewer) previews and those devices show a generic text.
use crate::{text, Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;

/// How long fetched recipient keys are reused.
pub const KEY_CACHE_MS: u64 = 60_000;
/// Most previews on one request (the server's limit).
pub const MAX_PREVIEWS: usize = 100;

/// What a chat message's preview says, or `None` when the message should not notify (edits,
/// reactions and other controls, group events, call records and transcripts).
/// The excerpt of an opened post view (see `post_excerpt` on the session).
pub fn post_excerpt(view: &Value) -> Option<String> {
    let text = view["text"].as_str().unwrap_or("").trim();
    if !text.is_empty() {
        return Some(text.to_owned());
    }
    for key in ["title", "name"] {
        if let Some(t) = view["item"][key]
            .as_str()
            .map(str::trim)
            .filter(|t| !t.is_empty())
        {
            return Some(t.to_owned());
        }
    }
    let first = view["media"].as_array().and_then(|m| m.first())?;
    Some(
        if first["kind"] == "video" {
            "Video"
        } else {
            "Photo"
        }
        .to_owned(),
    )
}

pub fn message_text(body: &Value) -> Option<String> {
    if !body["control"].is_null()
        || !body["system"].is_null()
        || !body["call"].is_null()
        || !body["call_transcript"].is_null()
        || !body["call_summary"].is_null()
        || !body["message_summary"].is_null()
    {
        return None;
    }
    if body["sticker"].is_object() {
        return Some("Sticker".into());
    }
    let caption = body["text"].as_str().unwrap_or("").trim();
    if caption.is_empty() {
        if let Some(voice) = body["media"]
            .as_array()
            .and_then(|m| m.iter().find(|item| item["kind"] == "audio"))
        {
            return Some(voice_preview(
                voice["duration_ms"].as_u64().unwrap_or(0),
                voice["transcript"]["text"].as_str(),
            ));
        }
    }
    let label = if let Some(first) = body["media"].as_array().and_then(|m| m.first()) {
        Some(match first["kind"].as_str() {
            Some("video") => "Video",
            Some("audio") => "Voice message",
            Some("file") => "File",
            _ => "Photo",
        })
    } else if body["attachment"].is_object() {
        Some("File")
    } else {
        None
    };
    match (caption.is_empty(), label) {
        (false, _) => Some(caption.to_owned()),
        (true, Some(label)) => Some(label.to_owned()),
        // An empty text message: nothing to show, nothing to notify.
        (true, None) => None,
    }
}

/// A voice message's preview line (chat list and notifications, docs/specs/voice-transcription.md
/// "Previews"): `🎤 0:07 · <transcript>` with the transcript made on the sender's device and sent
/// encrypted with the audio, else `Voice message · 0:07`. Web `voicePreview`, Apple
/// `ChatMediaLogic.voicePreview` say the same.
pub fn voice_preview(duration_ms: u64, transcript: Option<&str>) -> String {
    let seconds = (duration_ms + 500) / 1000;
    let clock = format!("{}:{:02}", seconds / 60, seconds % 60);
    let text = transcript
        .map(|t| t.split_whitespace().collect::<Vec<_>>().join(" "))
        .unwrap_or_default();
    if text.is_empty() {
        format!("Voice message · {clock}")
    } else {
        format!("🎤 {clock} · {text}")
    }
}

/// The sender's name in one recipient's preview. The private name is for people who may know it:
/// connections (`known`) and the members of a private group. Everyone else, such as a community's
/// members, a public post's author or someone who gets a message request, sees the username.
/// A guest has no username; whoever they write to directly knows the private name from their card.
fn preview_name(private: &str, username: Option<&str>, known: bool, direct: bool) -> String {
    match username.filter(|n| !n.is_empty()) {
        _ if known => private.to_owned(),
        Some(username) => username.to_owned(),
        None if direct => private.to_owned(),
        None => "Someone".to_owned(),
    }
}

impl<T: Transport> Client<T> {
    /// How this account names itself to people who know it: the private name, else the username.
    /// Never for others; those get [`preview_name`].
    pub fn notification_name(&self) -> String {
        self.own_private_name()
            .filter(|n| !n.trim().is_empty())
            .or_else(|| {
                self.account["username"]
                    .as_str()
                    .filter(|n| !n.is_empty())
                    .map(str::to_owned)
            })
            .unwrap_or_else(|| "Someone".into())
    }

    /// Registers this device's notification public key (b64url X25519, made and kept by the
    /// platform: Keychain on Apple, IndexedDB on the web).
    pub fn notification_key_register(&mut self, public_key: &str) -> Result<Value> {
        ensure!(
            socialhub_crypto::notify::valid_public_key(public_key),
            "invalid_public_key"
        );
        let device = self.device_id.clone();
        self.call(
            "PUT",
            "/push/notification-key",
            Some(json!({"public_key": public_key, "device_id": device})),
            BTreeMap::new(),
        )
    }

    /// The account's notification switches: `{messages, groups, calls, likes, comments}`.
    pub fn notification_settings(&mut self) -> Result<Value> {
        self.get("/settings/notifications")
    }
    /// Changes the given switches (others stay); answers all five.
    pub fn notification_settings_set(&mut self, changes: &Value) -> Result<Value> {
        let o = changes.as_object().cloned().unwrap_or_default();
        let mut body = json!({});
        for key in ["messages", "groups", "calls", "likes", "comments"] {
            if let Some(on) = o.get(key).and_then(Value::as_bool) {
                body[key] = json!(on);
            }
        }
        self.call(
            "PUT",
            "/settings/notifications",
            Some(body),
            BTreeMap::new(),
        )
    }
    /// Mutes a chat on every device of the account: `until` an ISO time, `"always"`, or null
    /// to unmute. Answers `{"muted_until"}`.
    pub fn chat_mute(&mut self, chat: &str, until: &Value) -> Result<Value> {
        ensure!(until.is_null() || until.is_string(), "invalid_until");
        self.call(
            "PUT",
            &format!("/chats/{chat}/mute"),
            Some(json!({"until": until})),
            BTreeMap::new(),
        )
    }

    /// The recipient devices' keys for `scope` (`("chat", id)` or `("post", id)`), without this
    /// device and without the account's own devices (the server never pushes the sender).
    fn recipient_keys(&mut self, scope: &str, id: &str) -> Result<Vec<(String, String, String)>> {
        let cache_key = format!("{scope}:{id}");
        let now = (self.wall_clock)();
        let cached = self
            .notify_keys
            .get(&cache_key)
            .filter(|(at, _)| now.saturating_sub(*at) < KEY_CACHE_MS)
            .map(|(_, v)| v.clone());
        let devices = match cached {
            Some(v) => v,
            None => {
                let query = BTreeMap::from([
                    (scope.to_owned(), id.to_owned()),
                    ("device".to_owned(), self.device_id.clone()),
                ]);
                let r = self.call("GET", "/push/recipient-keys", None, query)?;
                let devices = r["devices"].clone();
                if self.notify_keys.len() > 200 {
                    self.notify_keys.clear();
                }
                self.notify_keys.insert(cache_key, (now, devices.clone()));
                devices
            }
        };
        let me = self.account["id"].clone();
        Ok(devices
            .as_array()
            .into_iter()
            .flatten()
            .filter(|d| d["account_id"] != me && d["device_id"] != self.device_id.as_str())
            .filter_map(|d| {
                Some((
                    d["account_id"].as_str()?.to_owned(),
                    d["device_id"].as_str()?.to_owned(),
                    d["public_key"].as_str()?.to_owned(),
                ))
            })
            .take(MAX_PREVIEWS)
            .collect())
    }

    /// Previews sealed to every recipient device of `scope`: `{device_id: sealed}`. Empty when
    /// the keys can't be fetched (the recipients then see the generic text). `chat`: the chat's
    /// record for a message or call, `None` for a post.
    pub(crate) fn sealed_previews(
        &mut self,
        scope: &str,
        id: &str,
        chat: Option<&Value>,
        group: Option<&str>,
        text: Option<&str>,
        post: Option<&str>,
    ) -> Value {
        self.seal_named(scope, id, chat, group, text, post, false)
    }

    /// The previews of a like. In lockdown they hold no name (docs/specs/lockdown.md LD-19).
    pub(crate) fn like_previews(&mut self, post_id: &str, excerpt: Option<&str>) -> Value {
        let nameless = self.lockdown_cached();
        self.seal_named("post", post_id, None, None, None, excerpt, nameless)
    }

    /// One preview per recipient device, with the name that recipient may see ([`preview_name`]).
    /// `nameless`: that name blanked out, same size.
    #[allow(clippy::too_many_arguments)]
    fn seal_named(
        &mut self,
        scope: &str,
        id: &str,
        chat: Option<&Value>,
        group: Option<&str>,
        text: Option<&str>,
        post: Option<&str>,
        nameless: bool,
    ) -> Value {
        let private = self.notification_name();
        let username = self.account["username"].as_str().map(str::to_owned);
        let in_group = chat.is_some_and(|info| info["kind"] == "group");
        let private_group = in_group
            && chat.is_some_and(|info| !info["community_id"].is_string())
            && !self.state["community_chats"][id].is_string();
        let direct = chat.is_some() && !in_group;
        let connections = self.active_connection_ids();
        let devices = self.recipient_keys(scope, id).unwrap_or_default();
        let mut out = Map::new();
        for (account, device, key) in devices {
            let known = private_group || connections.contains(&account);
            let from = preview_name(&private, username.as_deref(), known, direct);
            let mut plaintext = socialhub_crypto::notify::preview(&from, group, text, post);
            if nameless {
                // Never the name instead: without a blanked preview the device shows its generic text.
                let Ok(blank) = crate::lockdown::without_name(&plaintext) else {
                    continue;
                };
                plaintext = blank;
            }
            if let Ok(sealed) = socialhub_crypto::notify::seal(&key, &plaintext) {
                out.insert(device, json!(sealed));
            }
        }
        Value::Object(out)
    }

    /// The previews of a chat message, or `None` when it should not notify.
    pub(crate) fn message_previews(
        &mut self,
        chat: &str,
        info: &Value,
        body: &Value,
    ) -> Option<Value> {
        let text = message_text(body)?;
        let group = if info["kind"] == "group" {
            self.current_record(chat, info)
                .ok()
                .flatten()
                .and_then(|r| r["body"]["name"].as_str().map(str::to_owned))
        } else {
            None
        };
        Some(self.sealed_previews(
            "chat",
            chat,
            Some(info),
            group.as_deref(),
            Some(&text),
            None,
        ))
    }

    /// The previews of a call start (no text; voice or video travels in the push itself).
    pub(crate) fn call_previews(&mut self, chat: &str, info: &Value) -> Value {
        self.sealed_previews("chat", chat, Some(info), None, None, None)
    }

    /// The post's short text for like and comment notifications ("Anna liked your post" /
    /// "Sunset at the lake"): its text, an event's or project's title, or "Photo"/"Video" for a
    /// post with media only. `None` when this device can't read it (the push still goes).
    pub(crate) fn post_excerpt(&mut self, record: &Value) -> Option<String> {
        let view = self.post_view(record);
        if view["body_access"] != "available" {
            return None;
        }
        post_excerpt(&view)
    }
}

/// The opened preview of a sealed string (tests and tools; the platforms open with their own
/// crypto).
pub fn open_preview(private_key: &str, sealed: &str) -> Result<Value> {
    let plain = socialhub_crypto::notify::open(private_key, sealed)?;
    let v: Value = serde_json::from_slice(&plain)?;
    ensure!(v["v"] == 1 && text(&v["from"]).is_ok(), "invalid_preview");
    Ok(v)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strangers_get_the_username_never_the_private_name() {
        let name = |username, known, direct| preview_name("Marco", username, known, direct);
        // Connections and the members of a private group.
        assert_eq!(name(Some("kitty"), true, false), "Marco");
        // A community's members, a public post's author, someone who gets a message request.
        assert_eq!(name(Some("kitty"), false, false), "kitty");
        assert_eq!(name(Some("kitty"), false, true), "kitty");
        // Guests: named only to the person they write to.
        assert_eq!(name(None, false, true), "Marco");
        assert_eq!(name(Some(""), false, false), "Someone");
    }

    #[test]
    fn post_excerpts_use_text_title_or_media() {
        assert_eq!(
            post_excerpt(&json!({"text":" Sunset "})).as_deref(),
            Some("Sunset")
        );
        assert_eq!(
            post_excerpt(&json!({"text":null,"item":{"title":"Climbing night"}})).as_deref(),
            Some("Climbing night")
        );
        assert_eq!(
            post_excerpt(&json!({"text":"","media":[{"kind":"video"}]})).as_deref(),
            Some("Video")
        );
        assert_eq!(post_excerpt(&json!({"text":"","media":[]})), None);
    }

    #[test]
    fn message_texts_follow_the_body_kind() {
        assert_eq!(message_text(&json!({"text":"Hi"})).as_deref(), Some("Hi"));
        assert_eq!(
            message_text(&json!({"text":"Sticker: cat","sticker":{"id":"a/b"}})).as_deref(),
            Some("Sticker")
        );
        assert_eq!(
            message_text(&json!({"text":"","media":[{"kind":"image"}]})).as_deref(),
            Some("Photo")
        );
        assert_eq!(
            message_text(&json!({"text":"","media":[{"kind":"video"}]})).as_deref(),
            Some("Video")
        );
        assert_eq!(
            message_text(&json!({"text":"","media":[{"kind":"audio"}]})).as_deref(),
            Some("Voice message · 0:00")
        );
        assert_eq!(
            message_text(&json!({"text":"","media":[{"kind":"audio","duration_ms":7400}]}))
                .as_deref(),
            Some("Voice message · 0:07")
        );
        assert_eq!(
            message_text(
                &json!({"text":"","media":[{"kind":"audio","duration_ms":72_600,
                "transcript":{"text":"  Hey, are we\n still meeting?","lang":"en"}}]})
            )
            .as_deref(),
            Some("🎤 1:13 · Hey, are we still meeting?")
        );
        assert_eq!(
            message_text(
                &json!({"text":"","media":[{"kind":"audio","duration_ms":3000,
                "transcript":{"text":"   "}}]})
            )
            .as_deref(),
            Some("Voice message · 0:03")
        );
        assert_eq!(
            message_text(&json!({"text":"","media":[{"kind":"file"}]})).as_deref(),
            Some("File")
        );
        assert_eq!(
            message_text(&json!({"text":"","attachment":{}})).as_deref(),
            Some("File")
        );
        assert_eq!(
            message_text(&json!({"text":"Look","media":[{"kind":"image"}]})).as_deref(),
            Some("Look")
        );
        for silent in [
            json!({"control":{"kind":"react"}}),
            json!({"text":"","system":{"kind":"joined"}}),
            json!({"text":"Voice call · 4 min","call":{}}),
            json!({"text":"Call transcript","call_transcript":{}}),
            json!({"text":"  "}),
        ] {
            assert_eq!(message_text(&silent), None, "{silent}");
        }
    }

    #[test]
    fn previews_seal_and_open() {
        let (private, public) = socialhub_crypto::notify::keypair();
        let plain = socialhub_crypto::notify::preview("Anna", Some("Crew"), Some("Hi"), None);
        let sealed = socialhub_crypto::notify::seal(&public, &plain).unwrap();
        let v = open_preview(&private, &sealed).unwrap();
        assert_eq!(
            v,
            json!({"v":1,"from":"Anna","group":"Crew","text":"Hi","post":null})
        );
    }
}
