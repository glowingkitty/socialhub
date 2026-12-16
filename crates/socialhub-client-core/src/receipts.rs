//! Delivered and read receipts, end-to-end encrypted (owner decisions, 6 Dec 2026;
//! docs/specs/chat-receipts.md).
//!
//! Each device keeps one record per chat on the server: how far it has the chat (`delivered`)
//! and, only while read receipts are on for the chat, how far it has read it (`read`), as
//! sequence numbers. The record is signed with the account's key and sealed with the chat's
//! epoch key, so the server sees only when a device updated it. It is not a chat message: it
//! never counts as a reply, an unread message or a notification.
//!
//! - Delivered is always on.
//! - Read receipts in a one-to-one chat are reciprocal: each side's choice (its global default
//!   or its choice for this chat) travels in its record, and a device publishes `read` only
//!   while both choices are on. Either side turning them off stops them for both.
//! - Groups have one setting for everyone, in the admins' signed group record.
//! - Off by default (docs/reports/read-receipts-default.md).
use crate::{
    canonical, crypto, decode_json, digest, encoded, purpose, text, verify_packet, Client,
    Transport,
};
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;

/// Read receipts are off until someone turns them on (docs/reports/read-receipts-default.md).
pub const READ_RECEIPTS_DEFAULT: bool = false;
/// The account-wide default in the synced private settings (preferences.rs).
pub const SETTING: &str = "read_receipts";
/// One-to-one chats with their own choice: `{chat id: bool}`.
pub const CHAT_SETTING: &str = "read_receipts_chats";
const MAX_CHAT_SETTINGS: usize = 2000;
/// The synced settings are read again after this long (another device may have changed them).
const PREFS_TTL_MS: u64 = 120_000;

fn context(chat: &str, epoch: &str) -> Value {
    purpose(
        "chat-receipt",
        json!({"conversation_id":chat,"epoch_id":epoch}),
    )
}

/// `read_receipts_chats`: at most 2000 chat ids, each with true or false.
pub fn valid_chat_settings(value: &Value) -> bool {
    value.is_null()
        || value.as_object().is_some_and(|chats| {
            chats.len() <= MAX_CHAT_SETTINGS
                && chats
                    .iter()
                    .all(|(id, on)| !id.is_empty() && id.len() <= 80 && on.is_boolean())
        })
}

fn max_seq(a: &Value, b: &Value) -> Value {
    match (a.as_u64(), b.as_u64()) {
        (Some(x), Some(y)) => json!(x.max(y)),
        (Some(x), None) | (None, Some(x)) => json!(x),
        _ => Value::Null,
    }
}

impl<T: Transport> Client<T> {
    fn is_group_chat(&self, chat: &str) -> bool {
        self.receipts
            .get(chat)
            .is_some_and(|c| c["info"]["kind"] == "group")
    }

    /// After a sync: the chat's sealed receipts as the server returned them, then this device's
    /// own record when something changed (new messages from others, a changed choice).
    pub(crate) fn note_receipts(&mut self, chat: &str, info: &Value, raw: &Value) {
        if !raw.is_array() {
            return; // an older server
        }
        self.receipts
            .insert(chat.to_owned(), json!({"info":info,"raw":raw}));
        // An admin may have changed the group's setting: the record is opened again only when
        // it changed (its digest).
        if info["kind"] == "group" {
            let _ = self.current_record(chat, info);
        }
        self.merge_own_reads(chat);
        let _ = self.publish_receipt(chat);
        // Last seen (last_seen.rs): what the other person shows, after this device's record.
        self.note_last_seen(chat, info);
    }

    fn own_read_context(&self, chat: &str) -> Value {
        purpose(
            "own-read",
            json!({"account_id":self.account["id"],"conversation_id":chat}),
        )
    }

    /// Reading on any of the account's devices reads it here (docs/specs/chat-receipts.md
    /// "Read on your devices"). The furthest position wins; it never moves back.
    fn merge_own_reads(&mut self, chat: &str) {
        let me = self.account["id"].clone();
        let context = self.own_read_context(chat);
        let mut through = self.state["receipts_read"][chat].clone();
        eprintln!("DBG merge raw={:?}", self.receipts.get(chat).map(|c| c["raw"].as_array().map(|a| a.iter().map(|i| (i["account_id"].clone(), i["device_id"].clone(), i["epoch_id"].clone())).collect::<Vec<_>>())));
        for body in self.opened_receipts(chat) {
            eprintln!("DBG opened {} {} own={}", body["account_id"], body["device_id"], !body["own_read"].is_null());
            if body["account_id"] != me || body["device_id"] == self.device_id.as_str() {
                continue;
            }
            let opened = crypto(
                json!({"key":self.master,"envelope":body["own_read"],"context":context}),
                "open",
            )
            .and_then(|plain| decode_json(&plain["plaintext"]));
            if let Ok(value) = opened {
                through = max_seq(&through, &value["through"]);
            }
        }
        if through != self.state["receipts_read"][chat] {
            self.state["receipts_read"][chat] = through;
            self.sync_write_pending = true;
        }
    }

    /// The private settings (account: synced; guest: this device).
    pub(crate) fn receipt_settings(&mut self) -> Value {
        if self.is_anonymous() {
            return self.state["receipt_settings"].clone();
        }
        let now = (self.wall_clock)();
        if let Some((at, value)) = &self.receipt_prefs {
            if now.saturating_sub(*at) < PREFS_TTL_MS {
                return value.clone();
            }
        }
        let value = self.preferences().unwrap_or(Value::Null);
        self.receipt_prefs = Some((now, value.clone()));
        value
    }

    /// This account's choice for a one-to-one chat: its own choice, else the default.
    fn own_choice(&mut self, chat: &str) -> (bool, Option<bool>, bool) {
        let settings = self.receipt_settings();
        let default = settings[SETTING].as_bool().unwrap_or(READ_RECEIPTS_DEFAULT);
        let chosen = settings[CHAT_SETTING][chat].as_bool();
        (chosen.unwrap_or(default), chosen, default)
    }

    /// The group's setting from its signed record (off when the record doesn't say).
    fn group_choice(&mut self, chat: &str) -> bool {
        if self.state["group_records"][chat].is_null() {
            if let Some(info) = self.receipts.get(chat).map(|c| c["info"].clone()) {
                let _ = self.current_record(chat, &info);
            }
        }
        self.state["group_records"][chat]["record"]["body"]["read_receipts"]
            .as_bool()
            .unwrap_or(READ_RECEIPTS_DEFAULT)
    }

    /// The chat's receipts, opened and verified (a record that fails is left out).
    pub(crate) fn opened_receipts(&mut self, chat: &str) -> Vec<Value> {
        let Some(cached) = self.receipts.get(chat).cloned() else {
            return vec![];
        };
        let members = cached["info"]["members"]
            .as_array()
            .cloned()
            .unwrap_or_default();
        let mut out = vec![];
        for item in cached["raw"].as_array().cloned().unwrap_or_default() {
            let (Some(account), Some(device), Some(epoch)) = (
                item["account_id"].as_str(),
                item["device_id"].as_str(),
                item["epoch_id"].as_str(),
            ) else {
                continue;
            };
            let key = format!("{chat}/{account}/{device}");
            let Ok(sealed) = digest(&item["envelope"]) else {
                continue;
            };
            if let Some((seen, body)) = self.opened_receipt.get(&key) {
                if *seen == sealed {
                    out.push(body.clone());
                    continue;
                }
            }
            let opened = (|| -> Result<Value> {
                let epoch_key = self.archive_key(chat, epoch)?;
                let plain = crypto(
                    json!({"key":epoch_key,"envelope":item["envelope"],"context":context(chat,epoch)}),
                    "open",
                )?;
                let record = decode_json(&plain["plaintext"])?;
                let body = record["body"].clone();
                ensure!(
                    body["v"] == 1
                        && body["conversation_id"] == chat
                        && body["account_id"] == account
                        && body["device_id"] == device,
                    "wrong_receipt"
                );
                let member = members
                    .iter()
                    .find(|m| m["id"] == account)
                    .context("receipt_not_by_member")?;
                let author = self.pin(member)?;
                verify_packet(
                    &author,
                    &json!({"message":body,"signature":record["signature"]}),
                )?;
                Ok(body)
            })();
            if let Ok(body) = opened {
                self.opened_receipt.insert(key, (sealed, body.clone()));
                out.push(body);
            }
        }
        out
    }

    /// The other person's choice in a one-to-one chat (their newest record), if known.
    fn peer_choice(&mut self, chat: &str) -> Option<bool> {
        let me = self.account["id"].clone();
        self.opened_receipts(chat)
            .into_iter()
            .filter(|b| b["account_id"] != me)
            .max_by_key(|b| b["at"].as_u64().unwrap_or(0))
            .and_then(|b| b["read_receipts"].as_bool())
    }

    /// Whether read receipts are on in this chat for everyone in it.
    fn read_effective(&mut self, chat: &str) -> bool {
        if self.is_group_chat(chat) {
            self.group_choice(chat)
        } else {
            self.own_choice(chat).0 && self.peer_choice(chat) == Some(true)
        }
    }

    /// Write this device's record when it changed: delivered up to the synced position; read up
    /// to what was shown here, only while read receipts are on for everyone in the chat.
    pub(crate) fn publish_receipt(&mut self, chat: &str) -> Result<()> {
        let Some(info) = self.receipts.get(chat).map(|c| c["info"].clone()) else {
            return Ok(());
        };
        let epoch = text(&info["epoch_id"])?.to_owned();
        let group = info["kind"] == "group";
        let delivered = self.state["cursor"][chat].clone();
        let choice = if group {
            Value::Null
        } else {
            json!(self.own_choice(chat).0)
        };
        let read = if self.read_effective(chat) {
            self.state["receipts_read"][chat].clone()
        } else {
            Value::Null
        };
        // Last seen rides in every one-to-one record, the same two fields in each
        // (docs/specs/last-seen.md).
        let (active, last_seen) = if group {
            (Value::Null, Value::Null)
        } else {
            let (active, on) = self.announced_last_seen(chat, &info);
            (json!(active), json!(on))
        };
        let sent = &self.state["receipts_sent"][chat];
        if sent["epoch"] == epoch.as_str()
            && sent["delivered"] == delivered
            && sent["read"] == read
            && sent["own"] == self.state["receipts_read"][chat]
            && sent["read_receipts"] == choice
            && sent["active"] == active
            && sent["last_seen"] == last_seen
            && sent["force"] != true
        {
            return Ok(());
        }
        let mut body = json!({"v":1,"conversation_id":chat,"account_id":self.account["id"],"device_id":self.device_id,
            "delivered":delivered,"read":read,"at":(self.wall_clock)()});
        if !group {
            body["read_receipts"] = choice.clone();
            body["active"] = active.clone();
            body["last_seen"] = last_seen.clone();
        }
        // How far this account has read, for its own other devices: sealed with the account
        // key, so members and the server learn nothing, with read receipts on or off.
        let own = self.state["receipts_read"][chat].clone();
        if !own.is_null() {
            body["own_read"] = crypto(
                json!({"key":self.master,"plaintext":encoded(canonical(&json!({"through":own}))?),
                    "context":self.own_read_context(chat)}),
                "seal",
            )?;
        }
        let record = json!({"body":body,"signature":self.sign(&body,false)?});
        let key = self.archive_key(chat, &epoch)?;
        let envelope = crypto(
            json!({"key":key,"plaintext":encoded(canonical(&record)?),"context":context(chat,&epoch)}),
            "seal",
        )?;
        self.call(
            "PUT",
            &format!("/chats/{chat}/receipt"),
            Some(json!({"device_id":self.device_id,"epoch_id":epoch,"envelope":envelope})),
            BTreeMap::new(),
        )?;
        self.state["receipts_sent"][chat] = json!({"epoch":epoch,"delivered":delivered,"read":read,"read_receipts":choice,
                   "active":active,"last_seen":last_seen,"own":own});
        self.persist()
    }

    /// The chat was shown up to `through` on this device (open, in the foreground).
    pub fn chat_mark_read(&mut self, chat: &str, through: u64) -> Result<Value> {
        let read = max_seq(&self.state["receipts_read"][chat], &json!(through));
        if read != self.state["receipts_read"][chat] {
            self.state["receipts_read"][chat] = read;
            self.persist()?;
        }
        self.publish_receipt(chat)?;
        Ok(json!({"ok":true}))
    }

    /// What the apps show: per other member how far the chat was delivered and (while on) read,
    /// and the read-receipt setting with where it comes from.
    pub fn chat_receipts(&mut self, chat: &str) -> Result<Value> {
        // This cursor is private to the device even when outgoing receipts are disabled.
        let device_read_through = self.state["receipts_read"][chat].as_u64().unwrap_or(0);
        let Some(info) = self.receipts.get(chat).map(|c| c["info"].clone()) else {
            return Ok(json!({"known":false,"device_read_through":device_read_through}));
        };
        let me = self.account["id"].clone();
        let group = info["kind"] == "group";
        let effective = self.read_effective(chat);
        let mut people: BTreeMap<String, (Value, Value)> = BTreeMap::new();
        for member in info["members"].as_array().cloned().unwrap_or_default() {
            if let Some(id) = member["id"].as_str().filter(|id| me != *id) {
                people.insert(id.to_owned(), (Value::Null, Value::Null));
            }
        }
        for body in self.opened_receipts(chat) {
            if let Some(entry) = body["account_id"]
                .as_str()
                .and_then(|id| people.get_mut(id))
            {
                entry.0 = max_seq(&entry.0, &body["delivered"]);
                if effective {
                    entry.1 = max_seq(&entry.1, &body["read"]);
                }
            }
        }
        let others: Vec<Value> = people
            .into_iter()
            .map(|(id, (delivered, read))| json!({"id":id,"delivered":delivered,"read":read}))
            .collect();
        let setting = if group {
            let admin = info["admins"]
                .as_array()
                .is_some_and(|a| a.iter().any(|x| x == &me || x["id"] == me));
            json!({"scope":"group","on":self.group_choice(chat),"can_change":admin})
        } else {
            let (mine, chosen, default) = self.own_choice(chat);
            json!({"scope":"chat","mine":mine,"chosen":chosen,"default":default,"peer":self.peer_choice(chat)})
        };
        Ok(
            json!({"known":true,"read_receipts":effective,"setting":setting,"others":others,"device_read_through":device_read_through}),
        )
    }

    /// Change a read-receipt setting. `scope`: "default" (every one-to-one chat without its own
    /// choice), "chat" (one one-to-one chat; `on: None` follows the default again) or "group"
    /// (admins: everyone in the group).
    pub fn set_read_receipts(
        &mut self,
        scope: &str,
        chat: Option<&str>,
        on: Option<bool>,
    ) -> Result<Value> {
        match scope {
            "default" => {
                let on = on.context("invalid_setting")?;
                self.store_receipt_setting(SETTING, json!(on))?;
                let chats: Vec<String> = self.receipts.keys().cloned().collect();
                for id in chats {
                    let _ = self.publish_receipt(&id);
                }
            }
            "chat" => {
                let chat = chat.context("invalid_setting")?;
                let mut chats: Map<String, Value> = self.receipt_settings()[CHAT_SETTING]
                    .as_object()
                    .cloned()
                    .unwrap_or_default();
                match on {
                    Some(on) => {
                        chats.insert(chat.to_owned(), json!(on));
                    }
                    None => {
                        chats.remove(chat);
                    }
                }
                self.store_receipt_setting(CHAT_SETTING, Value::Object(chats))?;
                self.publish_receipt(chat)?;
            }
            "group" => {
                let chat = chat.context("invalid_setting")?;
                self.group_set_read_receipts(chat, on.context("invalid_setting")?)?;
                self.opened_receipt
                    .retain(|k, _| !k.starts_with(&format!("{chat}/")));
                let _ = self.publish_receipt(chat);
            }
            _ => bail!("invalid_setting"),
        }
        Ok(json!({"ok":true}))
    }

    /// The read-receipt default and the one-to-one chats with their own choice.
    pub fn read_receipt_settings(&mut self) -> Value {
        let settings = self.receipt_settings();
        json!({"default":settings[SETTING].as_bool().unwrap_or(READ_RECEIPTS_DEFAULT),
               "chats":settings[CHAT_SETTING].as_object().cloned().unwrap_or_default()})
    }

    pub(crate) fn store_receipt_setting(&mut self, key: &str, value: Value) -> Result<()> {
        if self.is_anonymous() {
            self.state["receipt_settings"][key] = value;
            return self.persist();
        }
        self.set_preference(key, value)?;
        self.receipt_prefs = None;
        Ok(())
    }
}
