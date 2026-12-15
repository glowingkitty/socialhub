//! Portable, encrypted, messages-only backups of a device's local chat history.

use crate::{chat_messages::MessageAction, purpose, text, Client, Transport};
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};

const MAX_PLAINTEXT_BYTES: usize = 64 * 1024 * 1024;
/// Upper bound to check before reading a v1 backup file into memory.
pub const MAX_CHAT_BACKUP_BYTES: usize = MAX_PLAINTEXT_BYTES.div_ceil(3) * 4 + 1024;
const FORMAT_VERSION: u8 = 1;

#[derive(Default, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct HistoryBackup {
    messages: BTreeMap<String, Vec<Value>>,
    deleted_through: BTreeMap<String, u64>,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct BackupFile {
    version: u8,
    envelope: Value,
}

/// A 256-bit recovery key. Only the user needs a copy.
pub fn new_chat_backup_key() -> String {
    URL_SAFE_NO_PAD.encode(socialhub_crypto::stream::random_bytes::<32>())
}

pub(crate) fn backup_key(value: &str) -> Result<[u8; 32]> {
    ensure!(value.len() == 43, "invalid_backup_key");
    URL_SAFE_NO_PAD
        .decode(value)
        .context("invalid_backup_key")?
        .try_into()
        .map_err(|_| anyhow::anyhow!("invalid_backup_key"))
}

impl<T: Transport> Client<T> {
    /// Encrypt the messages this device already has. Export can run offline.
    pub fn export_chat_backup(&self, recovery_key: &str) -> Result<Vec<u8>> {
        self.healthy()?;
        let key = backup_key(recovery_key)?;
        let context = self.chat_backup_context()?;
        let mut backup = HistoryBackup::default();
        for (chat, through) in self.state["deleted_chats"]
            .as_object()
            .into_iter()
            .flatten()
        {
            backup.deleted_through.insert(
                chat.clone(),
                through.as_u64().context("invalid_backup_history")?,
            );
        }
        for (chat, raw) in self.state["history"].as_object().into_iter().flatten() {
            let raw = raw.as_array().context("invalid_backup_history")?;
            let projected = self.local_chat_history(chat);
            let visible: BTreeMap<_, _> = projected
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|m| Some((m["id"].as_str()?, m)))
                .collect();
            let messages: Vec<_> = raw
                .iter()
                .filter_map(|event| backup_event(event, &visible))
                .collect();
            if !messages.is_empty() {
                backup.messages.insert(chat.clone(), messages);
            }
        }
        let plain = serde_json::to_vec(&backup)?;
        ensure!(plain.len() <= MAX_PLAINTEXT_BYTES, "backup_too_large");
        let envelope = socialhub_crypto::seal_bytes(&key, &plain, &context)?;
        Ok(serde_json::to_vec(&BackupFile {
            version: FORMAT_VERSION,
            envelope,
        })?)
    }

    /// Merge an authenticated snapshot into the local journal without importing device state.
    /// The caller can apply the account's latest deletion floors before offering older backups.
    pub fn restore_chat_backup(&mut self, data: &[u8], recovery_key: &str) -> Result<usize> {
        self.healthy()?;
        ensure!(data.len() <= MAX_CHAT_BACKUP_BYTES, "backup_too_large");
        let key = backup_key(recovery_key)?;
        let context = self.chat_backup_context()?;
        let file: BackupFile = serde_json::from_slice(data).context("invalid_chat_backup")?;
        ensure!(file.version == FORMAT_VERSION, "unsupported_chat_backup");
        let plain = socialhub_crypto::open_bytes(&key, &file.envelope, &context)
            .context("chat_backup_unlock_failed")?;
        ensure!(plain.len() <= MAX_PLAINTEXT_BYTES, "backup_too_large");
        let backup: HistoryBackup =
            serde_json::from_slice(&plain).context("invalid_chat_backup")?;
        let chats: BTreeSet<_> = backup
            .messages
            .keys()
            .chain(backup.deleted_through.keys())
            .collect();
        let mut restored = BTreeMap::new();
        let mut count = 0;
        for chat in chats {
            ensure!(uuid::Uuid::parse_str(chat).is_ok(), "invalid_backup_chat");
            let floor = backup
                .deleted_through
                .get(chat)
                .copied()
                .unwrap_or(0)
                .max(self.deleted_through(chat));
            let mut messages: BTreeMap<String, Value> = self.state["history"][chat]
                .as_array()
                .into_iter()
                .flatten()
                .map(|m| Ok((text(&m["id"])?.into(), m.clone())))
                .collect::<Result<_>>()?;
            for event in backup.messages.get(chat).into_iter().flatten() {
                let id = text(&event["id"])?;
                let sequence = event["sequence"]
                    .as_u64()
                    .context("invalid_backup_history")?;
                ensure!(event["body"].is_object(), "invalid_backup_history");
                if sequence > floor && !messages.contains_key(id) {
                    messages.insert(id.into(), event.clone());
                    count += usize::from(event["body"]["control"].is_null());
                }
            }
            let mut history: Vec<_> = messages
                .into_values()
                .filter(|m| m["sequence"].as_u64().is_some_and(|seq| seq > floor))
                .collect();
            history.sort_by_key(|m| m["sequence"].as_u64());
            restored.insert(chat, (floor, history));
        }
        for (chat, (floor, history)) in restored {
            self.history_indexes.remove(chat);
            self.state["history"][chat] = Value::Array(history);
            if floor > 0 {
                self.state["deleted_chats"][chat] = json!(floor);
            }
        }
        self.persist()?;
        Ok(count)
    }

    fn chat_backup_context(&self) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        Ok(purpose(
            "chat-backup",
            json!({"version": FORMAT_VERSION, "account_id": text(&self.account["id"])?}),
        ))
    }
}

/// Preserve controls needed to merge history, but project edits and removals so their old text
/// doesn't survive in the file. Timed messages and view-limited media are excluded at export.
fn backup_event(event: &Value, visible: &BTreeMap<&str, &Value>) -> Option<Value> {
    let source = &event["body"];
    if !source["expires_in"].is_null() || !source["media_expiry"].is_null() {
        return None;
    }
    let body = if source["control"].is_null() {
        let mut body = visible.get(event["id"].as_str()?)?["body"]
            .as_object()?
            .clone();
        for field in ["attachment", "media_retirement"] {
            body.remove(field);
        }
        // Media items stay as keyless descriptions (kind, size, dimensions, name): the file and
        // its keys never enter a backup; an opt-in cloud backup can bring the bytes back
        // (`chat_backup_media_put`), otherwise the message shows the item as not on this device.
        if let Some(items) = body.get_mut("media").and_then(Value::as_array_mut) {
            for item in items {
                if let Some(fields) = item.as_object_mut() {
                    fields.remove("file");
                }
            }
        }
        let mut body = Value::Object(body);
        scrub_file_keys(&mut body);
        body
    } else {
        let action: MessageAction = serde_json::from_value(source["control"].clone()).ok()?;
        match action {
            MessageAction::Edit { .. }
            | MessageAction::OpenMedia { .. }
            | MessageAction::CloseMedia { .. } => return None,
            _ => json!({"control": action}),
        }
    };
    Some(json!({
        "id": event["id"],
        "sequence": event["sequence"],
        "sender": event["sender"],
        "sender_id": event["sender_id"],
        "sender_device_id": event["sender_device_id"],
        "created_at": event["created_at"],
        "body": body
    }))
}

/// Messages only: drop every attachment manifest (an object with an `object_id` and a `key`),
/// wherever it sits (sticker artwork, link preview images, group photos), so a backup never
/// holds a file key.
fn scrub_file_keys(value: &mut Value) {
    match value {
        Value::Object(map) => {
            let manifests: Vec<String> = map
                .iter()
                .filter(|(_, v)| is_manifest(v))
                .map(|(k, _)| k.clone())
                .collect();
            for key in manifests {
                map.remove(&key);
            }
            map.values_mut().for_each(scrub_file_keys);
        }
        Value::Array(items) => {
            items.retain(|v| !is_manifest(v));
            items.iter_mut().for_each(scrub_file_keys);
        }
        _ => {}
    }
}

fn is_manifest(value: &Value) -> bool {
    value.get("object_id").is_some() && value.get("key").is_some()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Request, Response};

    struct Offline;
    impl Transport for Offline {
        fn request(&mut self, _: Request) -> Result<Response> {
            panic!("local backup used the network")
        }
    }

    fn client(account: &str) -> Client<Offline> {
        let mut client = Client::new("http://testserver", Offline).unwrap();
        client.account = json!({"id": account});
        client
    }

    #[test]
    fn file_keys_never_reach_a_backup() {
        let mut body = json!({"text":"hi","sticker":{"emoji":"🙂","still":{"object_id":"o1","key":"k1"}},
            "link_preview":{"title":"t","image":{"object_id":"o2","key":"k2"}},"list":[{"object_id":"o3","key":"k3"},1]});
        scrub_file_keys(&mut body);
        assert_eq!(
            body,
            json!({"text":"hi","sticker":{"emoji":"🙂"},"link_preview":{"title":"t"},"list":[1]})
        );
    }

    #[test]
    fn encrypted_chat_backup_merges_messages_without_copying_device_state() {
        let chat = "6a2d371c-f8fc-4ed1-ac14-b8b5e46d7730";
        let event = |id: &str, sequence: u32, body: Value| {
            json!({
                "id": id, "sequence": sequence, "sender_id": "alice", "sender": "Alice",
                "created_at": "2026-12-11T00:00:00Z", "body": body
            })
        };
        let mut source = client("alice");
        source.state["history"][chat] = json!([
            event("removed", 1, json!({"text":"removed"})),
            event(
                "keep",
                2,
                json!({"text":"hello from the old device", "attachment":{"key":"media key"}})
            ),
            event(
                "disappearing",
                3,
                json!({"text":"disappearing", "expires_in":86400})
            ),
            event(
                "once",
                4,
                json!({"text":"view once", "media_expiry":{"kind":"once"}})
            )
        ]);
        source.state["groups"][chat] = json!("live group key");
        source.state["cursor"][chat] = json!(4);
        source.state["deleted_chats"][chat] = json!(1);
        let key = new_chat_backup_key();
        let file = source.export_chat_backup(&key).unwrap();
        assert!(!String::from_utf8_lossy(&file).contains("hello from the old device"));
        let mut destination = client("alice");
        destination.state["history"][chat] =
            json!([event("new", 5, json!({"text":"already here"}))]);
        let before = destination.state.clone();
        assert!(destination
            .restore_chat_backup(&file, &new_chat_backup_key())
            .is_err());
        assert_eq!(destination.state, before);
        assert!(client("bob").restore_chat_backup(&file, &key).is_err());
        assert_eq!(destination.restore_chat_backup(&file, &key).unwrap(), 1);
        assert_eq!(destination.restore_chat_backup(&file, &key).unwrap(), 0);
        let history = destination.local_chat_history(chat);
        assert_eq!(history.as_array().unwrap().len(), 2);
        assert_eq!(history[0]["body"]["text"], "hello from the old device");
        assert!(history[0]["body"]["attachment"].is_null());
        assert_eq!(history[1]["id"], "new");
        assert_eq!(destination.deleted_through(chat), 1);
        assert!(destination.state["groups"][chat].is_null());
        assert!(destination.state["cursor"][chat].is_null());
    }
}
