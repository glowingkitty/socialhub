//! Media sync between devices (docs/specs/media-sync.md). The server only relays chat media:
//! devices download on arrival, keep the files, and acknowledge them, after which the server
//! deletes its copy. This module is the shared, platform-free part:
//!
//! - `media_policy`: whether an item downloads by itself (per type, network and size; never for
//!   unknown senders).
//! - `media_device_seen` / `media_devices`: this device registers itself (native or browser).
//! - `media_items` / `media_ack`: the media items of the local history, and acknowledging one once
//!   the platform stored it.
//! - Own-device requests and refills (`media_request`, `media_requests`, `media_refill`,
//!   `media_refills_apply`): a device that lacks a file asks the account's other devices; one that
//!   has it uploads a fresh encrypted copy for that device only. The records are sealed with the
//!   account master key.
//! - New-device transfer (`media_transfer_start`, `media_transfer_status`) on top of requests. The
//!   messages themselves move only through an approved history transfer (`chat_history.rs`);
//!   `history_import` still merges history an older app version sent before that.
use crate::{media::MemorySource, text, uid, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};

/// Larger files always wait for a tap.
pub const BIG_FILE: u64 = 100 * 1024 * 1024;
/// Items per `media_request` record (a record stays far below the 512 KB envelope limit).
pub const REQUEST_BATCH: usize = 50;
/// Requests and refills nobody answered are dropped after this long (the server's maximum
/// retention; nothing can still be fetched from it after that).
pub const REQUEST_MAX_AGE_MS: u64 = 30 * 24 * 3600 * 1000;
/// Sizes of one item a refill carries, in this order.
pub const PARTS: [&str; 4] = ["thumb", "feed", "poster", "full"];

/// The defaults (WhatsApp-like): `{type: {wifi, cellular}}`, `true` = download by itself.
pub fn default_settings() -> Value {
    json!({
        "voice": {"wifi": true, "cellular": true},
        "photo": {"wifi": true, "cellular": true},
        "video": {"wifi": true, "cellular": false},
        "file": {"wifi": true, "cellular": false},
    })
}

/// The settings type of a chat media item kind.
pub fn setting_type(kind: &str) -> &'static str {
    match kind {
        "audio" => "voice",
        "image" => "photo",
        "video" => "video",
        _ => "file",
    }
}

/// Whether an item downloads when it arrives: `"auto"` or `"tap"`.
/// `network` is `"wifi"`, `"cellular"` or `"offline"`; `settings` overrides `default_settings`
/// per type and network; `known` is false for unknown senders (message requests, link chats),
/// which never download by themselves.
pub fn media_policy(
    kind: &str,
    size: u64,
    network: &str,
    settings: &Value,
    known: bool,
) -> &'static str {
    if !known || network == "offline" || size > BIG_FILE {
        return "tap";
    }
    if kind == "pdf_preview" {
        return "auto";
    }
    let kind = setting_type(kind);
    let network = if network == "wifi" {
        "wifi"
    } else {
        "cellular"
    };
    let defaults = default_settings();
    let on = settings[kind][network]
        .as_bool()
        .or_else(|| defaults[kind][network].as_bool())
        .unwrap_or(false);
    if on {
        "auto"
    } else {
        "tap"
    }
}

/// Every encrypted object id of one item's file manifest (full, thumb, feed, poster).
pub fn manifest_objects(file: &Value) -> Vec<String> {
    [file, &file["preview"], &file["feed"], &file["poster"]]
        .into_iter()
        .filter_map(|m| m["object_id"].as_str().map(str::to_owned))
        .collect::<BTreeSet<_>>()
        .into_iter()
        .collect()
}

fn opaque_device(id: &str) -> Result<()> {
    uuid::Uuid::parse_str(id)
        .map(|_| ())
        .map_err(|_| anyhow::anyhow!("invalid_device"))
}

/// `chat/message/index`: how platforms and records name one item.
pub fn item_key(chat: &str, message: &str, index: usize) -> String {
    format!("{chat}/{message}/{index}")
}

impl<T: Transport> Client<T> {
    /// `POST /media/devices`: register this device (at most once a UTC day unless `force`).
    /// Returns `{native, native_devices, devices, retention_days}` for the account.
    pub fn media_device_seen(&mut self, native: bool, force: bool) -> Result<Value> {
        let day = (self.wall_clock)() / 86_400_000;
        let cached = &self.state["media_sync"]["seen"];
        if !force
            && cached["day"] == day
            && cached["native"] == native
            && cached["devices"].is_object()
        {
            return Ok(cached["devices"].clone());
        }
        let devices = self.post_json(
            "/media/devices",
            json!({"device_id": self.device_id, "native": native}),
        )?;
        self.state["media_sync"]["seen"] =
            json!({"day": day, "native": native, "devices": devices});
        self.persist()?;
        Ok(devices)
    }

    /// `GET /media/devices`: whether this account has a native app (web-only line).
    pub fn media_devices(&mut self) -> Result<Value> {
        self.get("/media/devices")
    }

    /// The file manifest this device reads for an item: an own-device refill if one arrived,
    /// else the message's own.
    pub(crate) fn media_override(&self, chat: &str, message: &str, index: usize) -> Option<Value> {
        let file = &self.state["media_overrides"][item_key(chat, message, index)];
        (!file.is_null()).then(|| file.clone())
    }

    /// Every media item in this device's history (all chats, or one), newest first:
    /// `[{chat, message, index, kind, size, mime, filename, at, mine, objects}]`. View-once and
    /// timed media are left out (they are never kept).
    pub fn media_items(&self, only_chat: Option<&str>) -> Result<Value> {
        let mut out = vec![];
        let me = self.account["id"].clone();
        let chats: Vec<String> = match only_chat {
            Some(chat) => vec![chat.to_owned()],
            None => self.state["history"]
                .as_object()
                .map(|o| o.keys().cloned().collect())
                .unwrap_or_default(),
        };
        for chat in chats {
            for m in self
                .local_chat_history(&chat)
                .as_array()
                .into_iter()
                .flatten()
            {
                if m["deleted"] == true
                    || !m["media_expiry"].is_null()
                    || !m["body"]["media_expiry"].is_null()
                {
                    continue;
                }
                let Some(message) = m["id"].as_str() else {
                    continue;
                };
                for (index, item) in m["body"]["media"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .enumerate()
                {
                    let file = self
                        .media_override(&chat, message, index)
                        .unwrap_or_else(|| item["file"].clone());
                    if file["object_id"].is_null() {
                        continue;
                    }
                    out.push(json!({
                        "chat": chat, "message": message, "index": index,
                        "kind": item["kind"], "size": file["size"], "mime": file["mime"],
                        "filename": item["filename"],
                        "thumbnail": item["kind"] == "file" && !file["preview"].is_null(),
                        "at": crate::chat_messages::timestamp(m),
                        "mine": m["sender_id"] == me,
                        "objects": manifest_objects(&file),
                    }));
                }
            }
        }
        out.sort_by(|a, b| b["at"].as_u64().cmp(&a["at"].as_u64()));
        Ok(json!(out))
    }

    /// `POST /media/acks` for one stored item (all its sizes). Only native devices call this.
    pub fn media_ack(&mut self, chat: &str, message: &str, index: usize) -> Result<Value> {
        let objects = self.item_objects(chat, message, index)?;
        ensure!(!objects.is_empty(), "media_not_found");
        self.post_json(
            "/media/acks",
            json!({"device_id": self.device_id, "objects": objects}),
        )
    }

    fn item_objects(&mut self, chat: &str, message: &str, index: usize) -> Result<Vec<String>> {
        if let Some(file) = self.media_override(chat, message, index) {
            return Ok(manifest_objects(&file));
        }
        let local = self.local_chat_history(chat);
        let history = if crate::chat_messages::find(&local, message).is_ok() {
            local
        } else {
            self.history(chat)?
        };
        let m = crate::chat_messages::find(&history, message)?;
        Ok(manifest_objects(&m["body"]["media"][index]["file"]))
    }

    /// Ask this account's other devices for items this device lacks. One record per 50 items;
    /// returns the record ids. `transfer` tags a new-device transfer.
    pub fn media_request(
        &mut self,
        items: &[(String, String, usize)],
        transfer: Option<&str>,
    ) -> Result<Vec<String>> {
        ensure!(!items.is_empty(), "invalid_request");
        let now = (self.wall_clock)();
        let mut ids = vec![];
        for batch in items.chunks(REQUEST_BATCH) {
            let payload = json!({
                "from_device": self.device_id,
                "transfer": transfer,
                "created_at": now,
                "items": batch.iter().map(|(c, m, i)| json!({"chat": c, "message": m, "index": i})).collect::<Vec<_>>(),
            });
            ids.push(self.save_record(&payload, "media_request", None, 0)?);
        }
        for (c, m, i) in items {
            self.state["media_sync"]["requested"][item_key(c, m, *i)] = json!(now);
        }
        self.persist()?;
        Ok(ids)
    }

    /// Whether this device asked for an item and is still waiting ("Requested · waiting for your
    /// other device").
    pub fn media_requested(&self, chat: &str, message: &str, index: usize) -> bool {
        self.state["media_sync"]["requested"][item_key(chat, message, index)].is_u64()
            && self.media_override(chat, message, index).is_none()
    }

    /// Requests from this account's *other* devices that still need an answer:
    /// `[{request, from_device, transfer, chat, message, index, kind}]`. Items already refilled
    /// (by any device) are left out; stale requests (30 days) are deleted.
    pub fn media_requests(&mut self) -> Result<Value> {
        let records = self.records("media_request")?;
        let refilled: BTreeSet<String> = self
            .records("media_refill")?
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|r| {
                let d = &r["data"];
                Some(format!(
                    "{}@{}",
                    item_key(
                        d["chat"].as_str()?,
                        d["message"].as_str()?,
                        d["index"].as_u64()? as usize
                    ),
                    d["to_device"].as_str()?
                ))
            })
            .collect();
        let now = (self.wall_clock)();
        let mut out = vec![];
        for r in records.as_array().into_iter().flatten() {
            let d = &r["data"];
            let id = text(&r["id"])?.to_owned();
            if d["created_at"]
                .as_u64()
                .is_some_and(|at| now.saturating_sub(at) > REQUEST_MAX_AGE_MS)
            {
                let _ = self.delete_record(&id);
                continue;
            }
            if d["from_device"] == self.device_id.as_str() {
                continue;
            }
            for item in d["items"].as_array().into_iter().flatten() {
                let (Some(chat), Some(message), Some(index)) = (
                    item["chat"].as_str(),
                    item["message"].as_str(),
                    item["index"].as_u64(),
                ) else {
                    continue;
                };
                let to = d["from_device"].as_str().unwrap_or_default();
                if refilled.contains(&format!("{}@{to}", item_key(chat, message, index as usize))) {
                    continue;
                }
                let kind = self
                    .local_chat_history(chat)
                    .as_array()
                    .and_then(|h| h.iter().find(|m| m["id"] == message).cloned())
                    .map(|m| m["body"]["media"][index as usize]["kind"].clone())
                    .unwrap_or(Value::Null);
                out.push(
                    json!({"request": id, "from_device": to, "transfer": d["transfer"],
                                "chat": chat, "message": message, "index": index, "kind": kind}),
                );
            }
        }
        Ok(json!(out))
    }

    /// Answer a request with this device's copy: each size in `parts` (`thumb`, `feed`, `poster`,
    /// `full`) is encrypted with a fresh key and uploaded as a chat object of that conversation
    /// for the requesting device only; then a sealed `media_refill` record carries the new
    /// manifest to it. `full` is required.
    pub fn media_refill(
        &mut self,
        to_device: &str,
        chat: &str,
        message: &str,
        index: usize,
        parts: &BTreeMap<String, Vec<u8>>,
    ) -> Result<Value> {
        let full = parts.get("full").context("media_part_unavailable")?;
        opaque_device(to_device)?;
        let original = self.local_chat_history(chat);
        let m = crate::chat_messages::find(&original, message)?;
        let item = &m["body"]["media"][index];
        ensure!(!item.is_null(), "message_not_found");
        let scope = item["file"]["scope"].as_str().unwrap_or("chat").to_owned();
        ensure!(
            matches!(scope.as_str(), "chat" | "chat_file"),
            "invalid_media_scope"
        );
        self.media_for_device = Some(to_device.to_owned());
        let result = (|| -> Result<Value> {
            let filename = item["file"]["filename"].as_str().map(str::to_owned);
            let mut file = self.prepare_media(
                &mut MemorySource(full),
                &scope,
                Some(chat),
                filename.as_deref(),
            )?;
            self.upload_media(&file, &mut MemorySource(full))?;
            if let Some(thumb) = parts.get("thumb") {
                self.add_preview(&mut file, thumb)?;
            }
            for variant in ["feed", "poster"] {
                if let Some(bytes) = parts.get(variant) {
                    self.add_variant(&mut file, variant, bytes)?;
                }
            }
            Ok(file)
        })();
        self.media_for_device = None;
        let file = result?;
        let record = json!({
            "to_device": to_device, "chat": chat, "message": message, "index": index,
            "file": file, "created_at": (self.wall_clock)(),
        });
        let id = self.save_record(&record, "media_refill", None, 0)?;
        Ok(json!({"refill": id, "objects": manifest_objects(&file)}))
    }

    /// Apply refills addressed to this device: the new manifest replaces the message's for
    /// reading here, the record is deleted, and this device's own requests that are now complete
    /// are deleted too. Returns the applied items `[{chat, message, index, kind}]` (the platform
    /// downloads, stores and acknowledges them).
    pub fn media_refills_apply(&mut self) -> Result<Value> {
        let mut applied = vec![];
        for r in self
            .records("media_refill")?
            .as_array()
            .cloned()
            .unwrap_or_default()
        {
            let d = &r["data"];
            if d["to_device"] != self.device_id.as_str() {
                continue;
            }
            let (Some(chat), Some(message), Some(index)) = (
                d["chat"].as_str(),
                d["message"].as_str(),
                d["index"].as_u64(),
            ) else {
                continue;
            };
            let file = &d["file"];
            if crate::media::validate_manifest(file).is_err() || file["conversation_id"] != chat {
                let _ = self.delete_record(text(&r["id"])?);
                continue;
            }
            let key = item_key(chat, message, index as usize);
            self.state["media_overrides"][&key] = file.clone();
            if let Some(map) = self.state["media_sync"]["requested"].as_object_mut() {
                map.remove(&key);
            }
            if self.state["media_sync"]["transfer"]["items"][&key].is_boolean() {
                self.state["media_sync"]["transfer"]["items"][&key] = json!(true);
            }
            applied.push(json!({"chat": chat, "message": message, "index": index}));
            let _ = self.delete_record(text(&r["id"])?);
        }
        if !applied.is_empty() {
            self.persist()?;
            self.prune_own_requests()?;
        }
        Ok(json!(applied))
    }

    /// Delete this device's request records whose items all arrived.
    fn prune_own_requests(&mut self) -> Result<()> {
        for r in self
            .records("media_request")?
            .as_array()
            .cloned()
            .unwrap_or_default()
        {
            let d = &r["data"];
            if d["from_device"] != self.device_id.as_str() {
                continue;
            }
            let done = d["items"].as_array().into_iter().flatten().all(|i| {
                match (
                    i["chat"].as_str(),
                    i["message"].as_str(),
                    i["index"].as_u64(),
                ) {
                    (Some(c), Some(m), Some(x)) => self.media_override(c, m, x as usize).is_some(),
                    _ => true,
                }
            });
            if done {
                let _ = self.delete_record(text(&r["id"])?);
            }
        }
        Ok(())
    }

    pub(crate) fn delete_record(&mut self, id: &str) -> Result<Value> {
        self.call("DELETE", &format!("/records/{id}"), None, BTreeMap::new())
    }

    /// New device or reinstall: ask the other devices for every media item in the history that
    /// this device doesn't have (`have`: item keys the platform already stores), and for the
    /// local history. Idempotent: a running transfer is returned as it is.
    pub fn media_transfer_start(&mut self, have: &BTreeSet<String>) -> Result<Value> {
        if self.state["media_sync"]["transfer"]["id"].is_string() {
            return self.media_transfer_status(have);
        }
        let transfer = uid();
        let mut wanted = vec![];
        let mut items = serde_json::Map::new();
        for item in self.media_items(None)?.as_array().into_iter().flatten() {
            // The chat downloads the lightweight preview. The original is requested when opened.
            if item["kind"] == "file"
                && (item["mime"]
                    .as_str()
                    .is_some_and(|mime| mime.eq_ignore_ascii_case("application/pdf"))
                    || item["filename"]
                        .as_str()
                        .and_then(|name| name.rsplit_once('.'))
                        .is_some_and(|(_, ext)| ext.eq_ignore_ascii_case("pdf")))
            {
                continue;
            }
            let (chat, message, index) = (
                text(&item["chat"])?,
                text(&item["message"])?,
                item["index"].as_u64().unwrap_or(0) as usize,
            );
            let key = item_key(chat, message, index);
            if have.contains(&key) {
                continue;
            }
            items.insert(key, json!(false));
            wanted.push((chat.to_owned(), message.to_owned(), index));
        }
        // Messages come through an approved history transfer (`chat_history.rs`), never from a
        // request any device answers on its own.
        self.state["media_sync"]["transfer"] = json!({
            "id": transfer, "started_at": (self.wall_clock)(), "items": items, "history": "transfer",
        });
        if !wanted.is_empty() {
            self.media_request(&wanted, Some(&transfer))?;
        }
        self.persist()?;
        self.media_transfer_status(have)
    }

    /// Progress of this device's transfer: `{active, id, total, received, history}`.
    /// `have` lets items the platform stored by other means count as received.
    pub fn media_transfer_status(&mut self, have: &BTreeSet<String>) -> Result<Value> {
        let t = &self.state["media_sync"]["transfer"];
        if !t["id"].is_string() {
            return Ok(json!({"active": false, "total": 0, "received": 0}));
        }
        let items = t["items"].as_object().cloned().unwrap_or_default();
        let total = items.len();
        let received = items
            .iter()
            .filter(|(k, v)| v.as_bool() == Some(true) || have.contains(*k))
            .count();
        let history_done = t["history"] != "requested";
        let active = received < total || !history_done;
        Ok(
            json!({"active": active, "id": t["id"], "total": total, "received": received,
                  "history": t["history"], "started_at": t["started_at"]}),
        )
    }

    /// End a transfer (finished, or the user dismissed it); pending requests stay answerable.
    pub fn media_transfer_finish(&mut self) -> Result<()> {
        if let Some(o) = self.state["media_sync"].as_object_mut() {
            o.remove("transfer");
        }
        self.persist()
    }

    /// Transfer requests for the local history from older app versions: `[{request, from_device}]`.
    /// Apps no longer answer them on their own (they need the user's approval, `chat_history.rs`).
    pub fn history_requests(&mut self) -> Result<Value> {
        let mut out = vec![];
        for r in self
            .records("media_request")?
            .as_array()
            .cloned()
            .unwrap_or_default()
        {
            let d = &r["data"];
            if d["history"] == true && d["from_device"] != self.device_id.as_str() {
                out.push(json!({"request": r["id"], "from_device": d["from_device"], "transfer": d["transfer"]}));
            }
        }
        Ok(json!(out))
    }

    /// Answer a history request: every chat's local messages are sealed into one encrypted file
    /// per chat (a chat file object for that device only); one `media_refill` record per chat with
    /// `{history: true}` carries the manifests. The request record is deleted after.
    pub fn history_export(&mut self, request: &str, to_device: &str) -> Result<Value> {
        opaque_device(to_device)?;
        let chats: Vec<String> = self.state["history"]
            .as_object()
            .map(|o| o.keys().cloned().collect())
            .unwrap_or_default();
        let mut sent = 0;
        for chat in chats {
            let messages = self.local_chat_history(&chat);
            if messages.as_array().is_none_or(|m| m.is_empty()) {
                continue;
            }
            let bytes = serde_json::to_vec(
                &json!({"v": 1, "chat": chat, "messages": messages, "overrides": self.state["media_overrides"].as_object().map(|o| o.iter().filter(|(k, _)| k.starts_with(&format!("{chat}/"))).map(|(k, v)| (k.clone(), v.clone())).collect::<serde_json::Map<_, _>>())}),
            )?;
            if bytes.len() as u64 > crate::MAX_CHAT_FILE {
                continue;
            }
            self.media_for_device = Some(to_device.to_owned());
            let uploaded = (|| -> Result<Value> {
                let file =
                    self.prepare_media(&mut MemorySource(&bytes), "chat_file", Some(&chat), None)?;
                self.upload_media(&file, &mut MemorySource(&bytes))?;
                Ok(file)
            })();
            self.media_for_device = None;
            let Ok(file) = uploaded else { continue };
            self.save_record(
                &json!({"to_device": to_device, "history": true, "chat": chat, "message": "history", "index": 0,
                        "file": file, "created_at": (self.wall_clock)()}),
                "media_refill",
                None,
                0,
            )?;
            sent += 1;
        }
        // An empty marker tells the new device the history is complete.
        self.save_record(
            &json!({"to_device": to_device, "history": true, "done": true, "chats": sent, "created_at": (self.wall_clock)()}),
            "media_refill",
            None,
            0,
        )?;
        let _ = self.delete_record(request);
        Ok(json!({"chats": sent}))
    }

    /// On the new device: merge history refills (messages by id; nothing already here changes,
    /// deleted and cleared messages stay gone) and acknowledge their objects.
    pub fn history_import(&mut self) -> Result<Value> {
        let mut merged = 0;
        let mut done = false;
        for r in self
            .records("media_refill")?
            .as_array()
            .cloned()
            .unwrap_or_default()
        {
            let d = &r["data"];
            if d["to_device"] != self.device_id.as_str() || d["history"] != true {
                continue;
            }
            let id = text(&r["id"])?.to_owned();
            if d["done"] == true {
                done = true;
                let _ = self.delete_record(&id);
                continue;
            }
            let file = d["file"].clone();
            let chat = text(&d["chat"])?.to_owned();
            if crate::media::validate_manifest(&file).is_err()
                || file["conversation_id"] != chat.as_str()
            {
                let _ = self.delete_record(&id);
                continue;
            }
            let mut bytes = vec![];
            self.download_media(
                &file,
                &mut |b| {
                    bytes.extend_from_slice(b);
                    Ok(())
                },
                &mut crate::media::NoCache,
            )?;
            let export: Value = serde_json::from_slice(&bytes).context("invalid_history_export")?;
            ensure!(export["chat"] == chat.as_str(), "invalid_history_export");
            let known: BTreeSet<String> = self.state["history"][&chat]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|m| m["id"].as_str().map(str::to_owned))
                .collect();
            for message in export["messages"].as_array().into_iter().flatten() {
                if message["id"].as_str().is_some_and(|id| !known.contains(id))
                    && message["sequence"].is_u64()
                {
                    self.remember_message(&chat, message.clone())?;
                    merged += 1;
                }
            }
            for (key, value) in export["overrides"].as_object().into_iter().flatten() {
                if key.starts_with(&format!("{chat}/"))
                    && self.state["media_overrides"][key].is_null()
                    && crate::media::validate_manifest(value).is_ok()
                {
                    self.state["media_overrides"][key] = value.clone();
                }
            }
            let _ = self.post_json(
                "/media/acks",
                json!({"device_id": self.device_id, "objects": manifest_objects(&file)}),
            );
            let _ = self.delete_record(&id);
        }
        if done && self.state["media_sync"]["transfer"]["id"].is_string() {
            self.state["media_sync"]["transfer"]["history"] = json!("received");
        }
        self.persist()?;
        Ok(json!({"merged": merged, "done": done}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn policy_defaults_and_overrides() {
        let none = json!({});
        assert_eq!(media_policy("audio", 10, "cellular", &none, true), "auto");
        assert_eq!(media_policy("image", 10, "cellular", &none, true), "auto");
        assert_eq!(media_policy("video", 10, "cellular", &none, true), "tap");
        assert_eq!(media_policy("video", 10, "wifi", &none, true), "auto");
        assert_eq!(media_policy("file", 10, "cellular", &none, true), "tap");
        assert_eq!(media_policy("file", 10, "wifi", &none, true), "auto");
        // Over 100 MB, offline and unknown senders always wait for a tap.
        assert_eq!(
            media_policy("video", BIG_FILE + 1, "wifi", &none, true),
            "tap"
        );
        assert_eq!(media_policy("image", 10, "offline", &none, true), "tap");
        assert_eq!(media_policy("image", 10, "wifi", &none, false), "tap");
        assert_eq!(media_policy("audio", 10, "wifi", &none, false), "tap");
        // Settings per type and network.
        let s = json!({"photo": {"cellular": false}, "video": {"cellular": true}});
        assert_eq!(media_policy("image", 10, "cellular", &s, true), "tap");
        assert_eq!(media_policy("image", 10, "wifi", &s, true), "auto");
        assert_eq!(media_policy("video", 10, "cellular", &s, true), "auto");
    }

    #[test]
    fn objects_of_a_manifest() {
        let file = json!({"object_id": "a", "preview": {"object_id": "b"}, "feed": {"object_id": "c"}, "poster": null});
        assert_eq!(manifest_objects(&file), vec!["a", "b", "c"]);
    }
}
