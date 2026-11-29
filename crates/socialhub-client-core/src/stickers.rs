//! The private sticker library (docs/specs/stickers.md).
//!
//! Every account has its own library: the built-in packs that ship with the apps plus the
//! packs it creates or imports. Own packs are end-to-end encrypted owner records, synced
//! between the account's devices through the record feed like contacts:
//!
//! - `sticker_pack` records: `{v, title, order, source, share}`. `source` is
//!   `{kind:"own"}` or `{kind:"telegram", name, title, link, sticker_type}` (attribution).
//! - `sticker` records: `{v, pack, order, emoji, format, mime, width, height, size, main,
//!   still?, anim?}`. `main`, `still` (first frame) and `anim` (an animation for players without
//!   the main format, such as APNG for video stickers on Safari) are manifests of owner-only
//!   `sticker` objects encrypted with their own keys; the record lists them as `object_refs`.
//!
//! The server sees only ciphertext, sizes and counts. Images are decoded, cropped and converted
//! by the platform (canvas/WebCodecs on the web, ImageIO/AVFoundation on Apple); the core only
//! checks types and sizes, encrypts, stores and syncs. Guests have only the built-in packs:
//! creating and importing packs needs an account, like sending files.
use crate::{array, text, uid, Client, Transport};
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;

pub const PACK_RECORDS: &str = "sticker_pack";
pub const STICKER_RECORDS: &str = "sticker";
/// Stickers per pack unless the server's `/client-config` says otherwise (limits.rs).
pub const PER_PACK: usize = 120;
/// Largest stored object (artwork, first frame or converted animation), in plaintext bytes.
/// Converted animations are the largest; Telegram's own files stay under 512 KB.
pub const MAX_OBJECT: usize = 2 * 1024 * 1024 - 4096;
pub const TITLE_CHARS: usize = 64;

/// Sticker file types, detected from their first bytes.
pub fn sniff(data: &[u8]) -> Option<(&'static str, &'static str)> {
    if data.len() >= 12 && &data[..4] == b"RIFF" && &data[8..12] == b"WEBP" {
        Some(("webp", "image/webp"))
    } else if data.starts_with(b"\x89PNG\r\n\x1a\n") {
        // An acTL chunk before the image data makes it an animated PNG.
        let animated = data.windows(4).take(4096).any(|w| w == b"acTL");
        Some(if animated {
            ("apng", "image/apng")
        } else {
            ("png", "image/png")
        })
    } else if data.starts_with(b"GIF87a") || data.starts_with(b"GIF89a") {
        Some(("gif", "image/gif"))
    } else if data.starts_with(&[0x1f, 0x8b]) {
        Some(("tgs", "application/x-tgsticker"))
    } else if data.starts_with(&[0x1a, 0x45, 0xdf, 0xa3]) {
        Some(("webm", "video/webm"))
    } else {
        None
    }
}

/// The Telegram pack name from what the user pasted: `t.me/addstickers/<name>` (with or without
/// `https://`, also `telegram.me`, `addemoji`), `tg://addstickers?set=<name>`, or the bare name.
/// Other Telegram links (channels, private `+` or `joinchat` invites) are not sticker packs.
pub fn telegram_pack_name(input: &str) -> Result<String> {
    let raw = input.trim();
    let lower = raw.to_ascii_lowercase();
    let name = if let Some(rest) = lower
        .strip_prefix("tg://addstickers?set=")
        .or_else(|| lower.strip_prefix("tg://addemoji?set="))
    {
        &raw[raw.len() - rest.len()..]
    } else if lower.contains("t.me/") || lower.contains("telegram.me/") || lower.contains("://") {
        let path = raw.split_once("://").map(|(_, p)| p).unwrap_or(raw);
        let mut parts = path.split(['/', '?', '#']);
        let host = parts.next().unwrap_or("").to_ascii_lowercase();
        ensure!(
            matches!(
                host.as_str(),
                "t.me" | "www.t.me" | "telegram.me" | "www.telegram.me"
            ),
            "invalid_sticker_link"
        );
        match parts.next().map(str::to_ascii_lowercase).as_deref() {
            Some("addstickers" | "addemoji") => parts.next().unwrap_or(""),
            _ => bail!("not_a_sticker_link"),
        }
    } else {
        raw
    };
    ensure!(
        (1..=64).contains(&name.len())
            && name.starts_with(|c: char| c.is_ascii_alphabetic())
            && name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_'),
        "invalid_sticker_link"
    );
    Ok(name.to_owned())
}

fn clean_title(title: &str) -> Result<String> {
    let t: String = title.trim().chars().filter(|c| !c.is_control()).collect();
    ensure!(!t.is_empty(), "invalid_pack_title");
    Ok(t.chars().take(TITLE_CHARS).collect())
}
fn clean_emoji(emoji: Option<&str>) -> String {
    emoji
        .unwrap_or("")
        .trim()
        .chars()
        .filter(|c| !c.is_ascii() && !c.is_control())
        .take(8)
        .collect()
}

/// One part of a sticker the platform hands over: bytes plus pixel size.
pub struct Part<'a> {
    pub data: &'a [u8],
    pub width: u32,
    pub height: u32,
}

impl<T: Transport> Client<T> {
    fn account_only(&self) -> Result<()> {
        if self.is_anonymous() {
            bail!("403: account_required");
        }
        Ok(())
    }

    /// Stickers allowed in one pack (the server's number, else the default).
    pub fn stickers_per_pack(&mut self) -> usize {
        if let Some(n) = self.state["sticker_limits"]["per_pack"].as_u64() {
            return n as usize;
        }
        let config = self.get("/client-config").ok();
        let limits = config
            .as_ref()
            .map(|c| c["stickers"].clone())
            .unwrap_or(Value::Null);
        if limits.is_object() {
            self.state["sticker_limits"] = limits.clone();
        }
        limits["per_pack"]
            .as_u64()
            .map(|n| n as usize)
            .unwrap_or(PER_PACK)
    }

    /// The account's own packs with their stickers, freshly read from the server and decrypted:
    /// `{packs: [{id, revision, title, order, source, share, stickers: [...]}]}`,
    /// sorted by `order`. Guests get no packs (their library is the built-in packs).
    pub fn sticker_library(&mut self) -> Result<Value> {
        if self.is_anonymous() {
            return Ok(json!({"packs": []}));
        }
        let packs = self.records(PACK_RECORDS)?;
        let stickers = self.records(STICKER_RECORDS)?;
        let mut by_pack: BTreeMap<String, Vec<Value>> = BTreeMap::new();
        for s in array(&stickers)? {
            let mut item = s["data"].clone();
            item["id"] = s["id"].clone();
            item["revision"] = s["revision"].clone();
            if let Some(p) = item["pack"].as_str() {
                by_pack.entry(p.to_owned()).or_default().push(item);
            }
        }
        let mut out = vec![];
        for p in array(&packs)? {
            let id = text(&p["id"])?.to_owned();
            let mut pack = p["data"].clone();
            pack["id"] = json!(id);
            pack["revision"] = p["revision"].clone();
            let mut items = by_pack.remove(&id).unwrap_or_default();
            items.sort_by_key(order);
            pack["stickers"] = json!(items);
            out.push(pack);
        }
        out.sort_by_key(order);
        let library = json!({"packs": out});
        self.state["sticker_library"] = library.clone();
        Ok(library)
    }

    fn cached_pack(&mut self, pack_id: &str) -> Result<Value> {
        let find = |l: &Value| {
            l["packs"]
                .as_array()
                .and_then(|p| p.iter().find(|p| p["id"] == pack_id).cloned())
        };
        if let Some(p) = find(&self.state["sticker_library"]) {
            return Ok(p);
        }
        let library = self.sticker_library()?;
        find(&library).context("404: sticker_pack_not_found")
    }

    /// Stores an owner record with object references (the record feed checks that they are this
    /// account's own sticker objects).
    fn put_sticker_record(
        &mut self,
        record_purpose: &str,
        id: &str,
        revision: u64,
        payload: &Value,
        refs: &[String],
    ) -> Result<u64> {
        let context = crate::purpose(
            "owner-record",
            json!({"owner_id":self.account["id"],"record_id":id,"revision":revision+1,"record_purpose":record_purpose}),
        );
        let envelope = crate::crypto(
            json!({"key":self.master,"plaintext":crate::encoded(crate::canonical(payload)?),"context":context}),
            "seal",
        )?;
        self.call(
            "PUT",
            &format!("/records/{id}"),
            Some(json!({"purpose":record_purpose,"expected_revision":revision,"envelope":envelope,"object_refs":refs})),
            BTreeMap::new(),
        )?;
        Ok(revision + 1)
    }

    /// A new, empty pack at the end of the library. `source` is the Telegram attribution of an
    /// imported pack (`None` for an own pack).
    pub fn sticker_pack_create(&mut self, title: &str, source: Option<Value>) -> Result<Value> {
        self.account_only()?;
        let title = clean_title(title)?;
        let library = self.sticker_library()?;
        let last = library["packs"]
            .as_array()
            .map(|p| p.iter().map(order).max().unwrap_or(0))
            .unwrap_or(0);
        let source = match source {
            None => json!({"kind": "own"}),
            Some(s) => {
                let name = telegram_pack_name(s["name"].as_str().unwrap_or(""))?;
                json!({"kind":"telegram","name":name,"title":clean_title(s["title"].as_str().unwrap_or(&name))?,"link":format!("https://t.me/addstickers/{name}"),"sticker_type":s["sticker_type"].as_str().unwrap_or("regular")})
            }
        };
        let id = uid();
        let payload = json!({"v":1,"title":title,"order":last+1,"source":source,"share":false});
        let revision = self.put_sticker_record(PACK_RECORDS, &id, 0, &payload, &[])?;
        let mut pack = payload;
        pack["id"] = json!(id);
        pack["revision"] = json!(revision);
        pack["stickers"] = json!([]);
        if let Some(p) = self.state["sticker_library"]["packs"].as_array_mut() {
            p.push(pack.clone());
        }
        Ok(pack)
    }

    /// Renames a pack, moves it (`order`) or changes whether its Telegram link goes along with
    /// sent stickers (`share`, opt-in). Fields not given stay.
    pub fn sticker_pack_update(&mut self, pack_id: &str, changes: &Value) -> Result<Value> {
        self.account_only()?;
        let mut pack = self.cached_pack(pack_id)?;
        if let Some(t) = changes["title"].as_str() {
            pack["title"] = json!(clean_title(t)?);
        }
        if let Some(o) = changes["order"].as_u64() {
            pack["order"] = json!(o);
        }
        if let Some(s) = changes["share"].as_bool() {
            pack["share"] = json!(s);
        }
        let revision = pack["revision"].as_u64().unwrap_or(0);
        let mut payload = pack.clone();
        for k in ["id", "revision", "stickers"] {
            payload.as_object_mut().map(|o| o.remove(k));
        }
        let stored = match self.put_sticker_record(PACK_RECORDS, pack_id, revision, &payload, &[]) {
            Err(e) if e.to_string().starts_with("409") => {
                // Another device changed it: apply this change to the fresh version once.
                self.state["sticker_library"] = Value::Null;
                return self.sticker_pack_update(pack_id, changes);
            }
            other => other?,
        };
        pack["revision"] = json!(stored);
        self.sticker_library()?;
        Ok(pack)
    }

    /// Puts the packs in this order (ids first to last); packs not named keep their place after.
    pub fn sticker_packs_reorder(&mut self, ids: &[String]) -> Result<Value> {
        self.account_only()?;
        let library = self.sticker_library()?;
        for (index, id) in ids.iter().enumerate() {
            let current = library["packs"]
                .as_array()
                .and_then(|p| p.iter().find(|p| p["id"] == id.as_str()))
                .context("404: sticker_pack_not_found")?;
            let wanted = (index + 1) as u64;
            if order(current) != wanted {
                self.sticker_pack_update(id, &json!({"order": wanted}))?;
            }
        }
        self.sticker_library()
    }

    /// Deletes a pack and all its stickers on every device; their artwork is freed at once.
    pub fn sticker_pack_delete(&mut self, pack_id: &str) -> Result<()> {
        self.account_only()?;
        let pack = self.cached_pack(pack_id)?;
        let mut ids: Vec<String> = pack["stickers"]
            .as_array()
            .map(|s| {
                s.iter()
                    .filter_map(|s| s["id"].as_str().map(str::to_owned))
                    .collect()
            })
            .unwrap_or_default();
        ids.push(pack_id.to_owned());
        for chunk in ids.chunks(100) {
            let writes: Vec<Value> = chunk
                .iter()
                .map(|id| json!({"op":"delete","id":id}))
                .collect();
            // Every sticker id belongs to the sticker purpose except the pack itself.
            let (packs, stickers): (Vec<Value>, Vec<Value>) =
                writes.into_iter().partition(|w| w["id"] == pack_id);
            for (purpose, w) in [(STICKER_RECORDS, stickers), (PACK_RECORDS, packs)] {
                if !w.is_empty() {
                    self.post_json("/records/batch", json!({"purpose":purpose,"writes":w}))?;
                }
            }
        }
        self.state["sticker_library"] = Value::Null;
        Ok(())
    }

    fn store_object(&mut self, data: &[u8], name: &str) -> Result<Value> {
        ensure!(data.len() <= MAX_OBJECT, "413: sticker_too_large");
        self.upload_file(data, None, "sticker", name)
    }

    /// Adds a sticker to an own or imported pack. `main` is the sticker as stored (already made
    /// square by the platform for own stickers: 512 px), `still` an optional first frame for
    /// reduced motion and previews, `anim` an optional converted animation for players that
    /// cannot play the main format (`anim_mime`, for example `image/apng`).
    pub fn sticker_add(
        &mut self,
        pack_id: &str,
        main: Part<'_>,
        emoji: Option<&str>,
        still: Option<Part<'_>>,
        anim: Option<Part<'_>>,
    ) -> Result<Value> {
        self.account_only()?;
        let (format, mime) = sniff(main.data).context("unsupported_sticker_type")?;
        ensure!(
            (1..=1024).contains(&main.width) && (1..=1024).contains(&main.height),
            "invalid_sticker_size"
        );
        let per_pack = self.stickers_per_pack();
        let pack = self.cached_pack(pack_id)?;
        let count = pack["stickers"].as_array().map_or(0, Vec::len);
        ensure!(count < per_pack, "429: pack_full");
        let last = pack["stickers"]
            .as_array()
            .map(|s| s.iter().map(order).max().unwrap_or(0))
            .unwrap_or(0);
        let mut refs = vec![];
        let main_manifest = self.store_object(main.data, &format!("sticker.{format}"))?;
        refs.push(text(&main_manifest["object_id"])?.to_owned());
        let mut payload = json!({"v":1,"pack":pack_id,"order":last+1,"emoji":clean_emoji(emoji),"format":format,"mime":mime,"width":main.width,"height":main.height,"size":main.data.len(),"main":main_manifest});
        for (key, part) in [("still", still), ("anim", anim)] {
            if let Some(p) = part {
                let (f, m) = sniff(p.data).context("unsupported_sticker_type")?;
                ensure!(
                    matches!(f, "png" | "webp" | "apng" | "gif"),
                    "unsupported_sticker_type"
                );
                let mut manifest = self.store_object(p.data, &format!("{key}.{f}"))?;
                refs.push(text(&manifest["object_id"])?.to_owned());
                manifest["mime"] = json!(m);
                manifest["width"] = json!(p.width);
                manifest["height"] = json!(p.height);
                payload[key] = manifest;
            }
        }
        let id = uid();
        let revision = self.put_sticker_record(STICKER_RECORDS, &id, 0, &payload, &refs)?;
        let mut sticker = payload;
        sticker["id"] = json!(id);
        sticker["revision"] = json!(revision);
        if let Some(packs) = self.state["sticker_library"]["packs"].as_array_mut() {
            if let Some(p) = packs.iter_mut().find(|p| p["id"] == pack_id) {
                if let Some(s) = p["stickers"].as_array_mut() {
                    s.push(sticker.clone());
                }
            }
        }
        Ok(sticker)
    }

    /// Changes a sticker's emoji (`emoji`) or adds a converted animation later (`anim`, for
    /// example when a device that can decode the video sticker converts it for Safari).
    pub fn sticker_update(
        &mut self,
        sticker_id: &str,
        emoji: Option<&str>,
        anim: Option<Part<'_>>,
    ) -> Result<Value> {
        self.account_only()?;
        let mut sticker = self.find_sticker(sticker_id)?;
        if emoji.is_some() {
            sticker["emoji"] = json!(clean_emoji(emoji));
        }
        if let Some(p) = anim {
            let (f, m) = sniff(p.data).context("unsupported_sticker_type")?;
            ensure!(
                matches!(f, "apng" | "webp" | "gif"),
                "unsupported_sticker_type"
            );
            let mut manifest = self.store_object(p.data, &format!("anim.{f}"))?;
            manifest["mime"] = json!(m);
            manifest["width"] = json!(p.width);
            manifest["height"] = json!(p.height);
            sticker["anim"] = manifest;
        }
        let refs: Vec<String> = ["main", "still", "anim"]
            .iter()
            .filter_map(|k| sticker[*k]["object_id"].as_str().map(str::to_owned))
            .collect();
        let revision = sticker["revision"].as_u64().unwrap_or(0);
        let mut payload = sticker.clone();
        for k in ["id", "revision"] {
            payload.as_object_mut().map(|o| o.remove(k));
        }
        let stored =
            self.put_sticker_record(STICKER_RECORDS, sticker_id, revision, &payload, &refs)?;
        sticker["revision"] = json!(stored);
        self.sticker_library()?;
        Ok(sticker)
    }

    /// Removes one sticker from its pack on every device.
    pub fn sticker_remove(&mut self, sticker_id: &str) -> Result<()> {
        self.account_only()?;
        self.call(
            "DELETE",
            &format!("/records/{sticker_id}"),
            None,
            BTreeMap::new(),
        )?;
        self.state["sticker_library"] = Value::Null;
        Ok(())
    }

    pub fn find_sticker(&mut self, sticker_id: &str) -> Result<Value> {
        let find = |l: &Value| -> Option<Value> {
            l["packs"].as_array()?.iter().find_map(|p| {
                p["stickers"]
                    .as_array()?
                    .iter()
                    .find(|s| s["id"] == sticker_id)
                    .cloned()
            })
        };
        if let Some(s) = find(&self.state["sticker_library"]) {
            return Ok(s);
        }
        let library = self.sticker_library()?;
        find(&library).context("404: sticker_not_found")
    }

    /// Decrypted bytes of a library sticker: `part` is `main`, `still` or `anim`.
    pub fn sticker_bytes(&mut self, sticker_id: &str, part: &str) -> Result<Vec<u8>> {
        ensure!(matches!(part, "main" | "still" | "anim"), "invalid_part");
        let sticker = self.find_sticker(sticker_id)?;
        let manifest = &sticker[part];
        ensure!(manifest.is_object(), "404: sticker_part_missing");
        let expected = json!({"purpose":"attachment","object_id":manifest["object_id"],"purpose_scope":"sticker","conversation_id":null});
        ensure!(manifest["context"] == expected, "invalid_manifest");
        self.download_file(manifest)
    }

    /// Looks up a Telegram pack through the server's Bot API helper (accounts only).
    pub fn telegram_sticker_set(&mut self, link: &str) -> Result<Value> {
        self.account_only()?;
        let name = telegram_pack_name(link)?;
        self.get(&format!("/stickers/telegram/sets/{name}"))
    }

    /// One file of a looked-up Telegram pack (`file` = `{file_id, ticket}` from the lookup).
    pub fn telegram_sticker_file(&mut self, file: &Value) -> Result<Vec<u8>> {
        self.account_only()?;
        let id = text(&file["file_id"])?;
        let ticket = text(&file["ticket"])?;
        Ok(self
            .request(crate::Request {
                method: "GET".into(),
                path: format!("/stickers/telegram/files/{id}"),
                query: BTreeMap::from([("ticket".into(), ticket.into())]),
                ..Default::default()
            })?
            .body)
    }

    /// Decrypted part of a received own-pack sticker (`part`: `media`, `still` or `anim`), from
    /// the chat's local history when the message is there, else after a history fetch. The
    /// manifest must name this chat; it is an ordinary chat attachment (7-day server retention).
    pub fn chat_sticker_bytes(
        &mut self,
        chat_id: &str,
        message_id: &str,
        part: &str,
    ) -> Result<Vec<u8>> {
        ensure!(matches!(part, "media" | "still" | "anim"), "invalid_part");
        let find = |history: &Value| {
            history
                .as_array()
                .and_then(|h| h.iter().find(|m| m["id"] == message_id))
                .map(|m| m["body"]["sticker"][part].clone())
        };
        let manifest = match find(&self.local_chat_history(chat_id)) {
            Some(m) if m.is_object() => m,
            _ => {
                let history = self.history(chat_id)?;
                find(&history).context("message_not_found")?
            }
        };
        ensure!(manifest.is_object(), "404: sticker_part_missing");
        ensure!(
            manifest["context"]["conversation_id"] == chat_id
                && manifest["context"]["purpose_scope"] == "chat",
            "invalid_attachment"
        );
        self.download_file(&manifest)
    }

    /// What a sent sticker carries for a library sticker: the artwork re-encrypted for this chat
    /// with fresh keys (`media`, plus `still` and `anim` when present), the emoji and format, and
    /// the pack's Telegram link only when the pack's `share` is on. Built-in stickers are sent by
    /// id alone and need none of this.
    pub fn sticker_message_parts(&mut self, chat_id: &str, sticker_id: &str) -> Result<Value> {
        self.account_only()?;
        let sticker = self.find_sticker(sticker_id)?;
        let pack = self.cached_pack(text(&sticker["pack"])?)?;
        let mut out = Map::new();
        for part in ["main", "still", "anim"] {
            if !sticker[part].is_object() {
                continue;
            }
            let bytes = self.sticker_bytes(sticker_id, part)?;
            let format = sticker[part]["mime"]
                .as_str()
                .or(sticker["mime"].as_str())
                .unwrap_or("application/octet-stream")
                .to_owned();
            let mut manifest =
                self.upload_file(&bytes, Some(chat_id), "chat", &format!("sticker-{part}"))?;
            manifest["mime"] = json!(format);
            out.insert(
                if part == "main" {
                    "media".into()
                } else {
                    part.into()
                },
                manifest,
            );
        }
        out.insert("format".into(), sticker["format"].clone());
        out.insert("emoji".into(), sticker["emoji"].clone());
        out.insert("width".into(), sticker["width"].clone());
        out.insert("height".into(), sticker["height"].clone());
        if pack["share"] == true && pack["source"]["kind"] == "telegram" {
            out.insert(
                "pack".into(),
                json!({"title": pack["source"]["title"], "link": pack["source"]["link"]}),
            );
        }
        Ok(Value::Object(out))
    }
}

fn order(v: &Value) -> u64 {
    v["order"].as_u64().unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pack_links() {
        for ok in [
            "https://t.me/addstickers/Animals_by_bot",
            "t.me/addstickers/Animals_by_bot",
            "http://telegram.me/addstickers/Animals_by_bot?x=1",
            "tg://addstickers?set=Animals_by_bot",
            "https://t.me/addemoji/Animals_by_bot",
            "  Animals_by_bot ",
        ] {
            assert_eq!(telegram_pack_name(ok).unwrap(), "Animals_by_bot", "{ok}");
        }
        for (bad, code) in [
            ("https://t.me/+AbCdEf", "not_a_sticker_link"),
            ("https://t.me/joinchat/AAAA", "not_a_sticker_link"),
            ("https://t.me/somechannel", "not_a_sticker_link"),
            ("https://example.org/addstickers/x", "invalid_sticker_link"),
            ("t.me/addstickers/", "invalid_sticker_link"),
            ("9lives", "invalid_sticker_link"),
            ("bad name", "invalid_sticker_link"),
        ] {
            assert_eq!(
                telegram_pack_name(bad).unwrap_err().to_string(),
                code,
                "{bad}"
            );
        }
    }

    #[test]
    fn sniffs_formats() {
        assert_eq!(sniff(b"RIFF\0\0\0\0WEBPVP8 ").unwrap().0, "webp");
        assert_eq!(sniff(b"\x89PNG\r\n\x1a\n\0\0\0\x08acTL").unwrap().0, "apng");
        assert_eq!(sniff(b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR").unwrap().0, "png");
        assert_eq!(sniff(b"GIF89a....").unwrap().0, "gif");
        assert_eq!(sniff(&[0x1f, 0x8b, 8, 0]).unwrap().0, "tgs");
        assert_eq!(sniff(&[0x1a, 0x45, 0xdf, 0xa3]).unwrap().0, "webm");
        assert!(sniff(b"\xff\xd8\xff\xe0").is_none());
    }

    #[test]
    fn emoji_and_titles() {
        assert_eq!(clean_emoji(Some(" 😀 a")), "😀");
        assert_eq!(clean_title("  My pack ").unwrap(), "My pack");
        assert!(clean_title("   ").is_err());
        assert_eq!(clean_title(&"x".repeat(80)).unwrap().len(), 64);
    }
}
