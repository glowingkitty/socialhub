//! Chat reminders across devices (docs/specs/chat-reminders.md).
//!
//! Manual reminders (swipe → Remind) live in one end-to-end encrypted owner record
//! (`chat_reminders`, padded to a fixed size): `{chat id: {at, wake}}`. `wake` is a random id
//! whose due time the server keeps so it can wake this account's browsers with a push that
//! names nothing; which chat it belongs to only the account's devices can read. Setting a
//! reminder also pauses reply reminders for that chat on the server until the next reply.
//!
//! Every device reads the same record: the web app shows the chip and its service worker maps
//! a wake id to the chat; the Apple app schedules a local notification on every device and
//! withdraws it when the reminder is gone from the record (done, edited, cancelled or replied).
use crate::{array, uid, Client, Transport};
use anyhow::{bail, Result};
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;

pub const CHAT_REMINDERS: &str = "chat_reminders";
/// The record is padded to a multiple of this many bytes, so its size does not tell how many
/// reminders someone has.
const PAD: usize = 4096;
const ATTEMPTS: usize = 4;

/// What happens to the chat's reply reminders when its manual reminder goes away.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Removal {
    /// Cancelled by the user: reply reminders apply again.
    Cancel,
    /// Fired (done) or replied: stays paused until the next reply.
    Done,
}

impl<T: Transport> Client<T> {
    fn reminder_record(&mut self) -> Result<(Option<String>, u64, Map<String, Value>)> {
        let records = self.records(CHAT_REMINDERS)?;
        let first = array(&records)?.first().cloned();
        let reminders = first
            .as_ref()
            .and_then(|r| r["data"]["reminders"].as_object().cloned())
            .unwrap_or_default();
        let id = first
            .as_ref()
            .and_then(|r| r["id"].as_str().map(str::to_owned));
        let revision = first
            .as_ref()
            .and_then(|r| r["revision"].as_u64())
            .unwrap_or(0);
        self.state["chat_reminders"] =
            json!({"record_id": id, "revision": revision, "reminders": reminders});
        Ok((id, revision, reminders))
    }

    /// Manual reminders of this account: `{chat id: {"at": ISO time, "wake": id}}`, fresh.
    pub fn chat_reminders(&mut self) -> Result<Value> {
        if self.is_anonymous() {
            bail!("403: account_required");
        }
        Ok(Value::Object(self.reminder_record()?.2))
    }

    /// The last known reminders without a request.
    pub fn cached_chat_reminders(&self) -> Map<String, Value> {
        self.state["chat_reminders"]["reminders"]
            .as_object()
            .cloned()
            .unwrap_or_default()
    }

    /// Sets, moves (`at`) or removes (`None`) a chat's manual reminder on every device.
    /// Concurrent edits from other devices are merged by retrying on a revision conflict.
    pub fn set_chat_reminder(
        &mut self,
        chat_id: &str,
        at: Option<&str>,
        removal: Removal,
    ) -> Result<Value> {
        if self.is_anonymous() {
            bail!("403: account_required");
        }
        if uuid::Uuid::parse_str(chat_id).is_err() {
            bail!("invalid_chat_id");
        }
        let mut last = None;
        for _ in 0..ATTEMPTS {
            let (record_id, revision, mut reminders) = self.reminder_record()?;
            let old_wake = reminders
                .get(chat_id)
                .and_then(|r| r["wake"].as_str())
                .map(str::to_owned);
            if at.is_none() && old_wake.is_none() && !reminders.contains_key(chat_id) {
                if removal == Removal::Cancel {
                    let _ = self.call(
                        "DELETE",
                        &format!("/reply-reminders/holds/{chat_id}"),
                        None,
                        BTreeMap::new(),
                    );
                }
                return Ok(Value::Object(reminders));
            }
            let hold = format!("/reply-reminders/holds/{chat_id}");
            let wake = match at {
                Some(at) => {
                    // Pause reply reminders first: it also checks this is one of our chats.
                    self.call("PUT", &hold, Some(json!({})), BTreeMap::new())?;
                    let wake = old_wake.clone().unwrap_or_else(uid);
                    self.call(
                        "PUT",
                        &format!("/reminder-wakes/{wake}"),
                        Some(json!({"due_at": at})),
                        BTreeMap::new(),
                    )?;
                    reminders.insert(chat_id.into(), json!({"at": at, "wake": wake}));
                    Some(wake)
                }
                None => {
                    reminders.remove(chat_id);
                    None
                }
            };
            let mut payload = json!({"v": 1, "reminders": reminders, "pad": ""});
            let size = crate::canonical(&payload)?.len();
            payload["pad"] = json!("=".repeat(PAD - size % PAD));
            match self.save_record(&payload, CHAT_REMINDERS, record_id.as_deref(), revision) {
                Ok(id) => {
                    self.state["chat_reminders"] =
                        json!({"record_id": id, "revision": revision + 1, "reminders": reminders});
                    if let (Some(old), None) = (&old_wake, &wake) {
                        let _ = self.call(
                            "DELETE",
                            &format!("/reminder-wakes/{old}"),
                            None,
                            BTreeMap::new(),
                        );
                    }
                    if at.is_none() && removal == Removal::Cancel {
                        self.call("DELETE", &hold, None, BTreeMap::new())?;
                    }
                    return Ok(Value::Object(reminders));
                }
                // Another device wrote first: read its version and apply this change again.
                Err(e) if e.to_string().starts_with("409") => {
                    if let (Some(new), None) = (&wake, &old_wake) {
                        let _ = self.call(
                            "DELETE",
                            &format!("/reminder-wakes/{new}"),
                            None,
                            BTreeMap::new(),
                        );
                    }
                    last = Some(e);
                }
                Err(e) => return Err(e),
            }
        }
        Err(last.unwrap_or_else(|| anyhow::anyhow!("409: reminder_conflict")))
    }

    /// After this account replied in a chat: its manual reminder is done on every device.
    ///
    /// Reads the record fresh: the copy in `state` is persisted in the device journal and can be
    /// older than the record (set on another device since the last pull, or restored from an
    /// earlier visit), and a stale copy without this chat would leave the reminder everywhere.
    /// Without a reminder for the chat this is a single read and nothing is written.
    pub fn reminder_after_reply(&mut self, chat_id: &str) -> Result<()> {
        if self.is_anonymous() {
            return Ok(());
        }
        self.set_chat_reminder(chat_id, None, Removal::Done)?;
        Ok(())
    }
}

/// Deleting a chat (docs/specs/chat-reminders.md "Deleting a chat"): gone from every device of
/// the account until someone else writes again, then back with only the new messages.
impl<T: Transport> Client<T> {
    /// Messages up to this sequence were deleted on one of this account's devices (0: none).
    pub fn deleted_through(&self, chat_id: &str) -> u64 {
        self.state["deleted_chats"][chat_id].as_u64().unwrap_or(0)
    }

    /// Drops this device's copies of a chat's messages up to `through`, for good.
    pub fn forget_chat_through(&mut self, chat_id: &str, through: u64) -> Result<()> {
        if through <= self.deleted_through(chat_id) {
            return Ok(());
        }
        self.history_indexes.remove(chat_id);
        self.state["deleted_chats"][chat_id] = json!(through);
        if let Some(messages) = self.state["history"][chat_id].as_array_mut() {
            messages.retain(|m| m["sequence"].as_u64().is_some_and(|seq| seq > through));
        }
        self.persist()
    }

    /// Deletes a chat for this account on all its devices: the server leaves it out of the chat
    /// list and stops reply reminders for it; its manual reminder and this device's copies of
    /// its messages go too. Someone else's next message brings it back as a fresh chat.
    pub fn delete_chat(&mut self, chat_id: &str) -> Result<Value> {
        if uuid::Uuid::parse_str(chat_id).is_err() {
            bail!("invalid_chat_id");
        }
        let response = self.call(
            "PUT",
            &format!("/chats/{chat_id}/deletion"),
            Some(json!({})),
            BTreeMap::new(),
        )?;
        let through = response["through"].as_u64().unwrap_or(0);
        self.forget_chat_through(chat_id, through)?;
        if !self.is_anonymous() {
            // Fresh, not the journal's copy (see `reminder_after_reply`).
            self.set_chat_reminder(chat_id, None, Removal::Done)?;
        }
        Ok(json!({"deleted": true, "through": through}))
    }

    /// The chat list; chats that were deleted and came back drop the old messages here too.
    /// Each chat carries `post_quantum`, derived from this device's MLS group
    /// (`chat_post_quantum`), never from a hard-coded label.
    pub fn chat_list(&mut self) -> Result<Value> {
        let mut list = self.get("/chats")?;
        self.annotate_chats(&mut list)?;
        Ok(list)
    }

    /// The chat list with each chat's display details (`group_info`'s shape, under `info`) in
    /// one request: what a device needs to draw its whole chat list (docs/specs/chat-list.md).
    /// A server without `details` answers the plain list; the details then come per chat.
    pub fn chat_overview(&mut self) -> Result<Value> {
        let mut list = self.query("/chats", "details", "true")?;
        self.annotate_chats(&mut list)?;
        for chat in list["chats"].as_array_mut().into_iter().flatten() {
            let Some(id) = chat["id"].as_str().map(str::to_owned) else {
                continue;
            };
            let info = if chat["members"].is_array() {
                self.group_view(&id, chat)
            } else {
                self.group_info(&id)
            };
            // One unreadable chat never hides the others: the app loads it on its own later.
            if let Ok(info) = info {
                chat["info"] = info;
            }
        }
        Ok(list)
    }

    fn annotate_chats(&mut self, list: &mut Value) -> Result<()> {
        for chat in list["chats"].as_array_mut().into_iter().flatten() {
            let Some(id) = chat["id"].as_str().map(str::to_owned) else {
                continue;
            };
            if let Some(through) = chat["deleted_through"].as_u64() {
                self.forget_chat_through(&id, through)?;
            }
            let adapter = chat["adapter"].as_str().unwrap_or("openmls").to_owned();
            chat["post_quantum"] = json!(self.chat_post_quantum(&id, &adapter));
        }
        Ok(())
    }
}
