//! Application messages that change the presentation of prior messages. Their authority
//! comes from the signed MLS packet, never from an actor named in the payload.
use crate::{array, disappearing, text, Client, Transport};
use anyhow::{ensure, Context, Result};
use chrono::DateTime;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::BTreeMap;

const DAY_MS: u64 = 86_400_000;

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
pub enum MessageAction {
    Edit {
        message: String,
        text: String,
    },
    Delete {
        message: String,
    },
    Hide {
        messages: Vec<String>,
    },
    Clear {
        through: u64,
    },
    Pin {
        message: String,
        pinned: bool,
    },
    React {
        message: String,
        emoji: String,
        active: bool,
    },
    OpenMedia {
        message: String,
    },
    CloseMedia {
        message: String,
    },
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
pub enum MediaExpiry {
    Once,
    Timed { seconds: u64 },
}

impl MediaExpiry {
    pub fn validate(self) -> Result<()> {
        ensure!(
            matches!(
                self,
                Self::Once
                    | Self::Timed {
                        seconds: 10 | 60 | 3600 | 86400
                    }
            ),
            "invalid_media_expiry"
        );
        Ok(())
    }
}

pub(crate) fn timestamp(message: &Value) -> Option<u64> {
    let ms = DateTime::parse_from_rfc3339(message["created_at"].as_str()?)
        .ok()?
        .timestamp_millis();
    ms.try_into().ok()
}

fn editable(message: &Value) -> bool {
    let body = &message["body"];
    body["text"]
        .as_str()
        .is_some_and(|text| !text.trim().is_empty())
        && [
            "sticker",
            "place",
            "system",
            "call",
            "call_transcript",
            "call_summary",
            "message_summary",
            "media",
            "attachment",
            "media_expiry",
        ]
        .iter()
        .all(|key| body[key].is_null())
}

fn within_window(message: &Value, at: u64) -> bool {
    timestamp(message).is_some_and(|sent| at.checked_sub(sent).is_some_and(|ms| ms <= DAY_MS))
}

fn expiry(message: &Value) -> Option<MediaExpiry> {
    let policy: MediaExpiry =
        serde_json::from_value(message["body"]["media_expiry"].clone()).ok()?;
    policy.validate().ok()?;
    Some(policy)
}

#[derive(Default)]
struct MessageState {
    edited_at: Option<u64>,
    deleted: bool,
    pinned: Option<u64>,
    hidden: bool,
    reactions: BTreeMap<String, BTreeMap<String, String>>,
    opened: Option<(u64, String)>,
    closed: bool,
}

/// `roles`: who may change the chat's disappearing timer (`disappearing::may_change`).
fn project<'a>(
    history: impl IntoIterator<Item = &'a Value>,
    account: &str,
    device: &str,
    open_message: Option<&str>,
    now: u64,
    roles: &Value,
) -> Vec<Value> {
    let mut messages: Vec<(&Value, Value, MessageState)> = Vec::new();
    let mut indexes = BTreeMap::new();
    let mut cleared = 0;
    for event in history {
        let body = &event["body"];
        // Disappearing messages: gone once their time is up (controls aimed at them are then
        // ignored, as their target is missing), and a timer change by someone who may not
        // change it is no line at all.
        if disappearing::expired(event, now)
            || (disappearing::timer_change(event).is_some()
                && !disappearing::may_change(roles, event["sender_id"].as_str().unwrap_or("")))
        {
            continue;
        }
        if body["control"].is_null() {
            if let Some(id) = event["id"].as_str() {
                indexes.insert(id, messages.len());
                messages.push((
                    event,
                    crate::franking::without_key(body),
                    MessageState::default(),
                ));
            }
            continue;
        }
        if body["control"]["kind"] == "voice_transcript" {
            if let Some(control) = crate::transcripts::Companion::read(body) {
                if let Some(&index) = indexes.get(control.message.as_str()) {
                    let (original, current, state) = &mut messages[index];
                    if !state.deleted
                        && expiry(original).is_none()
                        && control
                            .item(current)
                            .is_some_and(|item| !crate::transcripts::has_text(item))
                    {
                        current["media"][control.index]["transcript"] = control.descriptor();
                    }
                }
            }
            continue;
        }
        let Ok(action) = serde_json::from_value::<MessageAction>(body["control"].clone()) else {
            continue;
        };
        let Some(actor) = event["sender_id"].as_str() else {
            continue;
        };
        let target = match &action {
            MessageAction::Hide { messages: ids } if actor == account => {
                for id in ids {
                    if let Some(&index) = indexes.get(id.as_str()) {
                        messages[index].2.hidden = true;
                    }
                }
                continue;
            }
            MessageAction::Clear { through } if actor == account => {
                if event["sequence"]
                    .as_u64()
                    .is_some_and(|sequence| *through < sequence)
                {
                    cleared = cleared.max(*through);
                }
                continue;
            }
            MessageAction::Hide { .. } | MessageAction::Clear { .. } => continue,
            MessageAction::Edit { message, .. }
            | MessageAction::Delete { message }
            | MessageAction::Pin { message, .. }
            | MessageAction::React { message, .. }
            | MessageAction::OpenMedia { message }
            | MessageAction::CloseMedia { message } => message,
        };
        let Some(&index) = indexes.get(target.as_str()) else {
            continue;
        };
        let (original, current, state) = &mut messages[index];
        if state.deleted {
            continue;
        }
        let at = timestamp(event).unwrap_or(0);
        let owns = original["sender_id"] == actor;
        match action {
            MessageAction::Edit { text, .. }
                if owns
                    && !crate::copies::is_notice(&original["body"])
                    && within_window(original, at)
                    && editable(original)
                    && !text.trim().is_empty() =>
            {
                current["text"] = json!(text);
                if let Some(fields) = current.as_object_mut() {
                    fields.remove("link_preview");
                }
                state.edited_at = Some(at);
            }
            MessageAction::Delete { .. } if owns && within_window(original, at) => {
                state.deleted = true
            }
            MessageAction::Pin { pinned, .. } => {
                state.pinned = if pinned && expiry(original).is_none() {
                    event["sequence"].as_u64()
                } else {
                    None
                };
            }
            MessageAction::React { emoji, active, .. } if valid_reaction(&emoji) => {
                // One reaction per person and message: a new one replaces their earlier one,
                // which also collapses histories written before this rule to the latest pick.
                if active {
                    for people in state.reactions.values_mut() {
                        people.remove(actor);
                    }
                }
                let reactions = state.reactions.entry(emoji).or_default();
                if active {
                    reactions.insert(
                        actor.to_owned(),
                        event["sender"].as_str().unwrap_or(actor).to_owned(),
                    );
                } else {
                    reactions.remove(actor);
                }
            }
            MessageAction::OpenMedia { .. }
                if actor == account && expiry(original).is_some() && state.opened.is_none() =>
            {
                if let Some(device) = event["sender_device_id"].as_str() {
                    state.opened = Some((at, device.to_owned()));
                }
            }
            MessageAction::CloseMedia { .. }
                if actor == account
                    && matches!(expiry(original), Some(MediaExpiry::Once))
                    && state
                        .opened
                        .as_ref()
                        .is_some_and(|(_, device)| event["sender_device_id"] == *device) =>
            {
                state.closed = true;
            }
            _ => {}
        }
    }
    messages
        .into_iter()
        .filter_map(|(original, mut body, state)| {
            if state.hidden
                || original["sequence"]
                    .as_u64()
                    .is_some_and(|seq| seq <= cleared && cleared != 0)
            {
                return None;
            }
            let mut message = original.clone();
            if let Some(end) = disappearing::expires_at_ms(original) {
                message["expires_at"] = disappearing::rfc3339(end);
            }
            let hidden_media = if let Some(policy) = expiry(original) {
                let ends_at = state.opened.as_ref().map(|(at, _)| match policy {
                    MediaExpiry::Timed { seconds } => at + seconds * 1000,
                    MediaExpiry::Once => at + 3_600_000,
                });
                let status = match (&state.opened, policy) {
                    _ if state.closed || ends_at.is_some_and(|end| now >= end) => "expired",
                    (None, _) if original["sender_id"] == account => "sent",
                    (None, _) => "unopened",
                    (Some((_, opener)), MediaExpiry::Once)
                        if opener != device || original["id"].as_str() != open_message =>
                    {
                        "expired"
                    }
                    _ => "opened",
                };
                message["media_expiry"] =
                    json!({"policy":policy,"status":status,"ends_at":ends_at});
                status == "expired"
            } else {
                false
            };
            if state.deleted {
                body = json!({"text":"This message was deleted"});
                message["deleted"] = json!(true);
                message.as_object_mut()?.remove("media_expiry");
            } else if !message["media_expiry"].is_null() {
                if hidden_media {
                    body["media"] = Value::Null;
                } else if let Some(items) = body["media"].as_array_mut() {
                    for item in items {
                        if let Some(fields) = item.as_object_mut() {
                            fields.remove("file");
                        }
                    }
                }
                if message["media_expiry"]["status"] != "opened" {
                    body["text"] = json!("");
                }
                body.as_object_mut()?.remove("media_retirement");
            }
            if !state.deleted {
                message["edited"] = json!(state.edited_at.is_some());
                message["edited_at"] = json!(state.edited_at);
                message["pinned_at"] = json!(state.pinned);
                message["reactions"] = json!(state
                    .reactions
                    .into_iter()
                    .filter_map(|(emoji, people)| {
                        if people.is_empty() {
                            return None;
                        }
                        let mine = people.contains_key(account);
                        let people: Vec<Value> = people
                            .into_iter()
                            .map(|(id, name)| json!({"id":id,"name":name}))
                            .collect();
                        Some(json!({"emoji":emoji,"people":people,"mine":mine}))
                    })
                    .collect::<Vec<_>>());
                message["can_edit"] = json!(
                    original["sender_id"] == account
                        && editable(original)
                        && within_window(original, now)
                );
                message["can_delete"] =
                    json!(original["sender_id"] == account && within_window(original, now));
            }
            // Shown like a deleted message, with its own words: nothing to quote, edit, copy or
            // react to. It can still be reported.
            if crate::copies::is_notice(&body) {
                message["deleted"] = json!(true);
                message["copies_differ"] = json!(true);
                message["can_edit"] = json!(false);
            }
            message["body"] = body;
            Some(message)
        })
        .collect()
}

fn valid_reaction(emoji: &str) -> bool {
    !emoji.trim().is_empty() && emoji.len() <= 96 && !emoji.chars().any(|c| c.is_ascii())
}

/// Positions in the ordered journal. Control events are indexed separately so an edit,
/// deletion or pin affects its target even when it arrived outside the requested page.
#[derive(Default, Serialize, Deserialize)]
pub(crate) struct HistoryIndex {
    rows: Vec<usize>,
    sequences: Vec<u64>,
    #[serde(default)]
    summaries: BTreeMap<String, Vec<usize>>,
    #[serde(default)]
    call_members: BTreeMap<String, Vec<usize>>,
    #[serde(default)]
    message_calls: BTreeMap<String, String>,
    pin_targets: std::collections::BTreeSet<String>,
    ids: BTreeMap<String, usize>,
    controls: BTreeMap<String, Vec<usize>>,
    clears: Vec<usize>,
    has_timed_controls: bool,
    pub(crate) earliest_expiry: Option<u64>,
    // IDs of controls are also needed to deduplicate replayed packets.
    control_ids: std::collections::BTreeSet<String>,
}

impl HistoryIndex {
    pub(crate) fn build(history: &[Value]) -> Self {
        let mut index = Self::default();
        for (offset, event) in history.iter().enumerate() {
            index.append(offset, event);
        }
        index
    }

    pub(crate) fn contains(&self, id: &str) -> bool {
        self.ids.contains_key(id) || self.control_ids.contains(id)
    }

    pub(crate) fn append(&mut self, offset: usize, event: &Value) {
        let control = &event["body"]["control"];
        if let Some(end) = disappearing::expires_at_ms(event) {
            self.earliest_expiry = Some(self.earliest_expiry.map_or(end, |old| old.min(end)));
        }
        if !control.is_null() {
            if let Some(id) = event["id"].as_str() {
                self.control_ids.insert(id.to_owned());
            }
        }
        self.has_timed_controls |=
            !control.is_null() && disappearing::expires_at_ms(event).is_some();
        if control.is_null() {
            if let Some(id) = event["id"].as_str() {
                let position = self.rows.len();
                let body = &event["body"];
                if let Some(target) = body["message_summary"]["target"].as_str() {
                    self.summaries
                        .entry(target.to_owned())
                        .or_default()
                        .push(position);
                }
                let call = body["call"]["id"]
                    .as_str()
                    .or_else(|| body["call_transcript"]["call"].as_str())
                    .or_else(|| body["call_summary"]["call"].as_str());
                if let Some(call) = call {
                    self.call_members
                        .entry(call.to_owned())
                        .or_default()
                        .push(position);
                    self.message_calls.insert(id.to_owned(), call.to_owned());
                }
                self.ids.insert(id.to_owned(), self.rows.len());
                self.rows.push(offset);
                self.sequences.push(event["sequence"].as_u64().unwrap_or(0));
            }
        } else if control["kind"] == "clear" {
            self.clears.push(offset);
        } else if let Some(id) = control["message"].as_str() {
            if control["kind"] == "pin" {
                self.pin_targets.insert(id.to_owned());
            }
            self.controls.entry(id.to_owned()).or_default().push(offset);
        } else if control["kind"] == "hide" {
            for id in control["messages"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(Value::as_str)
            {
                self.controls.entry(id.to_owned()).or_default().push(offset);
            }
        }
    }
}

impl<T: Transport> Client<T> {
    /// Last safe time for reusing this projected page from the same durable journal revision.
    /// Volatile media and expiring control packets always require a fresh projection.
    pub fn chat_page_cache_deadline(&self, chat: &str, rows: &Value) -> Option<u64> {
        if self.sealed_history.is_some() || self.history_indexes.get(chat)?.has_timed_controls {
            return None;
        }
        let now = (self.wall_clock)();
        let mut deadline = now + DAY_MS;
        for row in rows.as_array()? {
            if !row["media_expiry"].is_null() || !row["expires_at"].is_null() {
                return None;
            }
            if row["sender_id"] == self.account["id"] {
                if let Some(sent) = timestamp(row) {
                    let end = sent.saturating_add(DAY_MS + 1);
                    if sent > now {
                        deadline = deadline.min(sent);
                    } else if end > now {
                        deadline = deadline.min(end);
                    }
                }
            }
        }
        Some(deadline)
    }

    /// Return a chronological window from the local journal. Cursors name messages and stay
    /// valid when sync inserts an earlier packet. Control packets never consume a row.
    pub fn chat_page(&mut self, chat: &str, args: &Value) -> Result<Value> {
        let result = self.project_chat_page(chat, args);
        // Keep envelopes across the retries of one sparse projection, including controls
        // spread across more than four pages. Only decoded pages survive the query.
        if !result
            .as_ref()
            .is_err_and(|e| e.is::<crate::chat_journal::NeededPage>())
        {
            if let Some(reader) = self.sealed_history.as_mut() {
                reader.release_supplied();
            }
        }
        result
    }

    fn project_chat_page(&mut self, chat: &str, args: &Value) -> Result<Value> {
        let limit = args["limit"]
            .as_u64()
            .filter(|n| (1..=200).contains(n))
            .context("invalid_page_size")? as usize;
        let floor = self.deleted_through(chat);
        let first = self.request_chat_message(chat).filter(|_| floor == 0);
        let raw = self.state["history"][chat]
            .as_array()
            .map(Vec::as_slice)
            .unwrap_or_default();
        let index = self
            .history_indexes
            .entry(chat.to_owned())
            .or_insert_with(|| HistoryIndex::build(raw));
        let shift = usize::from(first.is_some());
        let count = index.rows.len() + shift;
        let cursor = |id: &str| {
            if first.as_ref().is_some_and(|m| m["id"] == id) {
                Some(0)
            } else {
                index.ids.get(id).map(|pos| pos + shift)
            }
        };
        let open = self
            .view_once_open
            .as_ref()
            .filter(|(id, _)| id == chat)
            .map(|(_, m)| m.as_str());
        let account = self.account["id"].as_str().unwrap_or("");
        let roles = &self.state["chat_roles"][chat];
        let now = (self.wall_clock)();
        let search = args["search"].as_str().map(str::to_lowercase);
        let pinned = args["pinned"] == true;
        let mut sealed = self
            .sealed_history
            .as_mut()
            .filter(|store| store.contains(chat));
        let key = if sealed.is_some() {
            Some(socialhub_crypto::stream::Zeroizing::new(crate::decoded(
                &self.master,
            )?))
        } else {
            None
        };
        let mut event = |offset: usize| -> Result<std::borrow::Cow<'_, Value>> {
            match (sealed.as_deref_mut(), key.as_deref()) {
                (Some(store), Some(key)) => Ok(std::borrow::Cow::Owned(store.event(
                    chat,
                    offset,
                    &self.device_id,
                    key,
                )?)),
                _ => Ok(std::borrow::Cow::Borrowed(
                    raw.get(offset).context("invalid_history_index")?,
                )),
            }
        };
        let mut cleared = floor;
        for &offset in &index.clears {
            let item = event(offset)?;
            if item["sender_id"] != account || disappearing::expired(&item, now) {
                continue;
            }
            if let Ok(MessageAction::Clear { through }) =
                serde_json::from_value(item["body"]["control"].clone())
            {
                if item["sequence"].as_u64().is_some_and(|seq| through < seq) {
                    cleared = cleared.max(through)
                }
            }
        }
        let unread = args["unreadAfter"].as_u64().or_else(|| {
            (args["unreadFromDevice"] == true)
                .then(|| self.state["receipts_read"][chat].as_u64().unwrap_or(0))
        });
        let mut row = |position: usize| -> Result<Option<Value>> {
            let value = if position < shift {
                first.clone()
            } else {
                let offset = index.rows[position - shift];
                if cleared != 0 && index.sequences[position - shift] <= cleared {
                    return Ok(None);
                }
                let original = event(offset)?;
                if crate::message_summaries::is_retired_summary(&original)
                    || crate::message_summaries::is_unreadable_companion(&original)
                {
                    return Ok(None);
                }
                let id = original["id"].as_str().context("invalid_message")?;
                if pinned && !index.pin_targets.contains(id) {
                    return Ok(None);
                }
                let mut events = Vec::new();
                for &i in index
                    .controls
                    .get(id)
                    .into_iter()
                    .flatten()
                    .filter(|&&i| i > offset)
                {
                    events.push(event(i)?);
                }
                let selected = std::iter::once(original.as_ref())
                    .chain(events.iter().map(|value| value.as_ref()));
                project(selected, account, &self.device_id, open, now, roles).pop()
            };
            Ok(value.filter(|v| {
                (!pinned || !v["pinned_at"].is_null())
                    && (unread.is_none()
                        || (v["sender_id"] != account
                            && v["deleted"] != true
                            && v["body"]["call"].is_null()
                            && v["body"]["call_summary"].is_null()
                            && v["body"]["message_summary"].is_null()
                            && v["body"]["system"].is_null()))
                    && search.as_ref().is_none_or(|query| {
                        v["body"]["text"]
                            .as_str()
                            .unwrap_or("")
                            .to_lowercase()
                            .contains(query)
                    })
            }))
        };
        let mut collect =
            |range: &mut dyn Iterator<Item = usize>, count: usize| -> Result<Vec<Value>> {
                range
                    .filter_map(|pos| row(pos).transpose())
                    .take(count)
                    .collect()
            };
        let rows = if let Some(ids) = args["related"].as_array() {
            ensure!(ids.len() <= 200, "invalid_related_page");
            let mut related = std::collections::BTreeSet::new();
            for id in ids {
                let id = id.as_str().context("invalid_message_id")?;
                if let Some(positions) = index.summaries.get(id) {
                    related.extend(positions.iter().map(|pos| pos + shift));
                }
                if let Some(positions) = index
                    .message_calls
                    .get(id)
                    .and_then(|call| index.call_members.get(call))
                {
                    related.extend(positions.iter().map(|pos| pos + shift));
                }
            }
            collect(&mut related.into_iter(), limit)?
        } else if pinned
            && args["before"].is_null()
            && args["after"].is_null()
            && args["around"].is_null()
        {
            let positions: std::collections::BTreeSet<_> = index
                .pin_targets
                .iter()
                .filter_map(|id| cursor(id))
                .collect();
            let mut rows = collect(&mut positions.into_iter().rev(), limit)?;
            rows.reverse();
            rows
        } else if let Some(sequence) = unread {
            let start = index.sequences.partition_point(|seq| *seq <= sequence) + shift;
            collect(&mut (start..count), limit)?
        } else if let Some(id) = args["around"].as_str() {
            let Some(center) = cursor(id) else {
                return Ok(json!([]));
            };
            let mut older = collect(&mut (0..center).rev(), limit / 2)?;
            older.reverse();
            older.extend(collect(&mut (center..count), limit - older.len())?);
            older
        } else if let Some(id) = args["after"].as_str() {
            let Some(previous) = cursor(id) else {
                return Ok(json!([]));
            };
            collect(&mut (previous + 1..count), limit)?
        } else {
            let end = match args["before"].as_str() {
                Some(id) => cursor(id).unwrap_or(0),
                None => count,
            };
            let mut rows = collect(&mut (0..end).rev(), limit)?;
            rows.reverse();
            rows
        };
        Ok(Value::Array(rows))
    }

    pub(crate) fn projected_chat_history(&self, chat: &str) -> Value {
        let floor = self.deleted_through(chat);
        let kept: Vec<Value>;
        let history = match self.state["history"][chat].as_array() {
            Some(all) if floor > 0 => {
                kept = all
                    .iter()
                    .filter(|m| m["sequence"].as_u64().is_some_and(|seq| seq > floor))
                    .cloned()
                    .collect();
                kept.as_slice()
            }
            Some(all) => all.as_slice(),
            None => &[],
        };
        let open_message = self
            .view_once_open
            .as_ref()
            .filter(|(id, _)| id == chat)
            .map(|(_, message)| message.as_str());
        json!(project(
            history,
            self.account["id"].as_str().unwrap_or(""),
            &self.device_id,
            open_message,
            (self.wall_clock)(),
            &self.state["chat_roles"][chat],
        ))
    }

    pub fn send_chat_reply(&mut self, chat: &str, body: &str, reply: &str) -> Result<Value> {
        let history = self.history(chat)?;
        check_reply(&history, reply)?;
        self.send_chat_body(chat, json!({"text":body,"reply_to":reply}))
    }

    pub fn send_chat_place(
        &mut self,
        chat: &str,
        place: &Value,
        reply: Option<&str>,
    ) -> Result<Value> {
        let place = crate::chat_place::ChatPlace::from_wire(place).context("invalid_chat_place")?;
        let mut body = json!({"text": place.fallback_text(), "place": place});
        if let Some(reply) = reply {
            check_reply(&self.history(chat)?, reply)?;
            body["reply_to"] = json!(reply);
        }
        self.send_chat_body(chat, body)
    }

    pub fn send_chat_link(
        &mut self,
        chat: &str,
        text: &str,
        reply: Option<&str>,
        preview: &Value,
    ) -> Result<Value> {
        let preview =
            crate::link_preview::attached_to(text, preview).context("invalid_link_preview")?;
        let mut body = json!({"text": text, "link_preview": preview});
        if let Some(reply) = reply {
            check_reply(&self.history(chat)?, reply)?;
            body["reply_to"] = json!(reply);
        }
        self.send_chat_body(chat, body)
    }

    /// A text message with any of: a reply, a link preview, space and event mentions
    /// (docs/specs/chat-mentions.md). Mentions travel only inside the encrypted body; the ones
    /// whose "@Name" isn't in the text are dropped.
    pub fn send_chat_text(
        &mut self,
        chat: &str,
        text: &str,
        reply: Option<&str>,
        preview: &Value,
        mentions: &Value,
    ) -> Result<Value> {
        self.send_chat_text_shared(chat, text, reply, preview, mentions, &Value::Null)
    }

    /// [`Self::send_chat_text`] with a shared post, event, space or project
    /// (docs/specs/chat-shared-items.md): its reference and minimal snapshot travel only inside
    /// the encrypted body. A malformed reference is dropped; the text (its link) stays.
    pub fn send_chat_text_shared(
        &mut self,
        chat: &str,
        text: &str,
        reply: Option<&str>,
        preview: &Value,
        mentions: &Value,
        shared: &Value,
    ) -> Result<Value> {
        let mut body = json!({"text": text});
        if let Some(shared) = crate::shared_items::attached(shared) {
            body["shared"] = shared;
        }
        if !preview.is_null() {
            let preview =
                crate::link_preview::attached_to(text, preview).context("invalid_link_preview")?;
            body["link_preview"] = json!(preview);
        }
        let mentions = crate::mentions::attached_to(text, mentions);
        if !mentions.is_empty() {
            body["mentions"] = json!(mentions);
        }
        if let Some(reply) = reply {
            check_reply(&self.history(chat)?, reply)?;
            body["reply_to"] = json!(reply);
        }
        self.send_chat_body(chat, body)
    }

    pub fn message_action(&mut self, chat: &str, action: MessageAction) -> Result<Value> {
        if let MessageAction::CloseMedia { message } = &action {
            ensure!(
                self.view_once_open
                    .as_ref()
                    .is_some_and(|(id, open)| id == chat && open == message),
                "media_close_unavailable"
            );
            // Releasing this view consumes the local session even if the device has gone
            // offline. The server's bounded read deadline covers an undelivered close control.
            self.view_once_open = None;
            let original = find(&self.state["history"][chat], message)?;
            let id = text(&original["body"]["media_retirement"])?;
            let routing = json!({"op":"deadline","id":id,"seconds":0});
            return self.send_chat_body_with_retirement(
                chat,
                json!({"control":action}),
                Some(routing),
            );
        }
        let history = self.history(chat)?;
        match &action {
            MessageAction::Edit { message, text } => {
                ensure!(
                    find(&history, message)?["can_edit"] == true && !text.trim().is_empty(),
                    "edit_unavailable"
                );
            }
            MessageAction::Delete { message } => {
                ensure!(
                    find(&history, message)?["can_delete"] == true,
                    "delete_unavailable"
                );
            }
            MessageAction::Hide { messages } => {
                ensure!(
                    !messages.is_empty() && messages.len() <= 100,
                    "invalid_selection"
                );
                for message in messages {
                    find(&history, message)?;
                }
            }
            MessageAction::Clear { through } => {
                ensure!(
                    array(&history)?.iter().any(|m| m["sequence"] == *through),
                    "invalid_clear_position"
                );
            }
            MessageAction::Pin { message, .. } => {
                let target = find(&history, message)?;
                ensure!(
                    target["deleted"] != true && target["media_expiry"].is_null(),
                    "message_unavailable"
                );
            }
            MessageAction::React { message, emoji, .. } => {
                ensure!(
                    find(&history, message)?["deleted"] != true && valid_reaction(emoji),
                    "invalid_reaction"
                );
            }
            MessageAction::OpenMedia { message } => {
                ensure!(
                    find(&history, message)?["media_expiry"]["status"] == "unopened",
                    "media_open_unavailable"
                );
            }
            MessageAction::CloseMedia { .. } => unreachable!("close is handled before sync"),
        }
        let route = match &action {
            MessageAction::OpenMedia { message } => {
                let original = find(&self.state["history"][chat], message)?;
                let seconds = match expiry(original).context("invalid_media_expiry")? {
                    MediaExpiry::Once => 3600,
                    MediaExpiry::Timed { seconds } => seconds,
                };
                Some(
                    json!({"op":"deadline","id":text(&original["body"]["media_retirement"])?,"seconds":seconds}),
                )
            }
            _ => None,
        };
        let result = self.send_chat_body_with_retirement(chat, json!({"control":action}), route);
        if let MessageAction::OpenMedia { message } = action {
            if result.is_ok()
                && find(&history, &message)?["media_expiry"]["policy"]["kind"] == "once"
            {
                self.view_once_open = Some((chat.to_owned(), message));
            }
        }
        result
    }

    pub fn forward_chat_message(
        &mut self,
        chat: &str,
        message: &str,
        destination: &str,
    ) -> Result<Value> {
        let history = self.history(chat)?;
        let original = find(&history, message)?;
        let mut body = original["body"].clone();
        ensure!(
            original["deleted"] != true
                && original["media_expiry"].is_null()
                && body["system"].is_null()
                && body["call"].is_null()
                && body["call_transcript"].is_null()
                && body["call_summary"].is_null()
                && body["message_summary"].is_null(),
            "forward_unavailable"
        );
        if body["attachment"].is_object() {
            body["attachment"] = self.forward_attachment(chat, destination, &body["attachment"])?;
        }
        for part in ["media", "still", "anim"] {
            if body["sticker"][part].is_object() {
                let fresh = self.forward_attachment(chat, destination, &body["sticker"][part])?;
                body["sticker"][part] = fresh;
            }
        }
        body.as_object_mut()
            .context("invalid_message")?
            .remove("reply_to");
        body["forwarded"] = json!(true);
        if body.get("link_preview").is_some() {
            body["link_preview"] = json!(crate::link_preview::attached_to(
                body["text"].as_str().unwrap_or_default(),
                &body["link_preview"],
            ));
        }
        if let Some(items) = body["media"].as_array_mut() {
            for item in items.iter() {
                super::check_document_send_size(item)?;
            }
            for item in items {
                item["file"] = self.copy_chat_media(&item["file"], destination)?;
            }
        }
        self.send_chat_body(destination, body)
    }

    fn forward_attachment(
        &mut self,
        source: &str,
        destination: &str,
        manifest: &Value,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        ensure!(
            manifest["context"]["conversation_id"] == source,
            "invalid_attachment"
        );
        let filename = text(&manifest["filename"])?;
        let bytes = self.download_file(manifest)?;
        self.upload_file(&bytes, Some(destination), "chat", filename)
    }
}

pub(crate) fn find<'a>(history: &'a Value, id: &str) -> Result<&'a Value> {
    array(history)?
        .iter()
        .find(|m| m["id"] == id)
        .context("message_not_found")
}

pub(crate) fn check_reply(history: &Value, id: &str) -> Result<()> {
    let message = find(history, id)?;
    ensure!(
        message["deleted"] != true && message["media_expiry"].is_null(),
        "invalid_reply"
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn event(id: &str, seq: u64, sender: &str, device: &str, body: Value) -> Value {
        json!({"id":id,"sequence":seq,"sender":sender,"sender_id":sender,"sender_device_id":device,"created_at":"2026-12-03T00:00:00Z","body":body})
    }

    fn control(seq: u64, actor: &str, device: &str, action: MessageAction) -> Value {
        event(
            &seq.to_string(),
            seq,
            actor,
            device,
            json!({"control": action}),
        )
    }

    #[test]
    fn author_controls_and_account_visibility_are_applied_in_sequence() {
        let target = || "original".to_owned();
        let history = [
            event("original", 1, "alice", "a", json!({"text":"First"})),
            control(
                2,
                "bob",
                "b",
                MessageAction::Edit {
                    message: target(),
                    text: "forged".into(),
                },
            ),
            control(
                3,
                "alice",
                "a",
                MessageAction::Edit {
                    message: target(),
                    text: "Second".into(),
                },
            ),
            control(
                4,
                "bob",
                "b",
                MessageAction::React {
                    message: target(),
                    emoji: "❤️".into(),
                    active: true,
                },
            ),
            control(
                5,
                "bob",
                "b",
                MessageAction::Pin {
                    message: target(),
                    pinned: true,
                },
            ),
            control(
                6,
                "bob",
                "b",
                MessageAction::Hide {
                    messages: vec![target()],
                },
            ),
            control(7, "bob", "b", MessageAction::Delete { message: target() }),
            control(8, "alice", "a", MessageAction::Delete { message: target() }),
        ];
        let now = timestamp(&history[0]).unwrap();
        let alice = project(&history[..7], "alice", "a", None, now, &Value::Null);
        assert_eq!(alice.len(), 1);
        assert_eq!(alice[0]["body"]["text"], "Second");
        assert_eq!(alice[0]["edited"], true);
        assert_eq!(alice[0]["edited_at"], json!(timestamp(&history[2])));
        assert_eq!(alice[0]["pinned_at"], 5);
        assert_eq!(alice[0]["reactions"][0]["people"][0]["name"], "bob");
        assert!(project(&history, "bob", "another-device", None, now, &Value::Null).is_empty());
        let carol = project(&history, "carol", "c", None, now, &Value::Null);
        assert_eq!(carol[0]["body"]["text"], "This message was deleted");
        assert!(carol[0]["reactions"].is_null());
    }

    #[test]
    fn a_new_reaction_replaces_the_same_persons_earlier_one() {
        let react = |sequence, actor: &str, emoji: &str, active| {
            control(
                sequence,
                actor,
                actor,
                MessageAction::React {
                    message: "original".into(),
                    emoji: emoji.into(),
                    active,
                },
            )
        };
        let history = [
            event("original", 1, "alice", "a", json!({"text":"First"})),
            react(2, "bob", "❤️", true),
            react(3, "carol", "❤️", true),
            react(4, "bob", "👍", true),
            react(5, "carol", "😂", true),
            react(6, "carol", "😂", false),
        ];
        let now = timestamp(&history[0]).unwrap();
        let bob = project(&history, "bob", "bob", None, now, &Value::Null);
        let reactions = bob[0]["reactions"].as_array().unwrap();
        assert_eq!(reactions.len(), 1, "{reactions:?}");
        assert_eq!(reactions[0]["emoji"], "👍");
        assert_eq!(reactions[0]["people"][0]["id"], "bob");
        assert_eq!(reactions[0]["mine"], true);
        let carol = project(&history, "carol", "carol", None, now, &Value::Null);
        assert!(carol[0]["reactions"]
            .as_array()
            .unwrap()
            .iter()
            .all(|reaction| reaction["mine"] == false));
    }

    #[test]
    fn closing_offline_consumes_the_local_view_once_session() {
        struct Offline;
        impl Transport for Offline {
            fn request(&mut self, _: crate::Request) -> Result<crate::Response> {
                anyhow::bail!("offline");
            }
        }
        let mut client = Client::new("http://testserver", Offline).unwrap();
        client.device_id = "b".into();
        client.account = json!({"id":"bob"});
        client.wall_clock = || 1_796_256_000_000;
        client.view_once_open = Some(("chat".into(), "once".into()));
        let body = json!({"text":"private","media_expiry":MediaExpiry::Once,"media_retirement":"opaque","media":[{}]});
        client.state["history"]["chat"] = json!([
            event("once", 1, "alice", "a", body),
            control(
                2,
                "bob",
                "b",
                MessageAction::OpenMedia {
                    message: "once".into()
                }
            ),
        ]);
        assert_eq!(
            client.local_chat_history("chat")[0]["media_expiry"]["status"],
            "opened"
        );
        assert!(client
            .message_action(
                "chat",
                MessageAction::CloseMedia {
                    message: "once".into()
                }
            )
            .is_err());
        assert_eq!(
            client.local_chat_history("chat")[0]["media_expiry"]["status"],
            "expired"
        );
        assert!(client.local_chat_history("chat")[0]["body"]["media"].is_null());
    }

    #[test]
    fn once_is_device_bound_and_timed_follows_the_recipient_account() {
        let media = |id, seq, policy| {
            event(
                id,
                seq,
                "alice",
                "a",
                json!({
                    "text":"private caption","media_expiry":policy,"media":[{"file":{"key":"secret"}}]
                }),
            )
        };
        let history = [
            media("once", 1, MediaExpiry::Once),
            media("timed", 2, MediaExpiry::Timed { seconds: 10 }),
            control(
                3,
                "bob",
                "b",
                MessageAction::OpenMedia {
                    message: "once".into(),
                },
            ),
            control(
                4,
                "bob",
                "b",
                MessageAction::OpenMedia {
                    message: "timed".into(),
                },
            ),
            control(
                5,
                "bob",
                "b",
                MessageAction::CloseMedia {
                    message: "once".into(),
                },
            ),
        ];
        let now = timestamp(&history[0]).unwrap();
        let carol = project(&history, "carol", "c", None, now, &Value::Null);
        assert_eq!(carol[0]["media_expiry"]["status"], "unopened");
        assert_eq!(carol[0]["body"]["text"], "");
        assert!(carol[0]["body"]["media"][0]["file"].is_null());
        let active = project(&history[..4], "bob", "b", Some("once"), now, &Value::Null);
        assert_eq!(active[0]["media_expiry"]["status"], "opened");
        assert!(active[0]["body"]["media"][0]["file"].is_null());
        let linked = project(&history[..4], "bob", "b2", None, now, &Value::Null);
        assert_eq!(linked[0]["media_expiry"]["status"], "expired");
        assert_eq!(linked[1]["media_expiry"]["ends_at"], now + 10_000);
        let expired = project(
            &history,
            "bob",
            "b",
            Some("once"),
            now + 10_000,
            &Value::Null,
        );
        assert_eq!(expired[0]["media_expiry"]["status"], "expired");
        assert_eq!(expired[1]["media_expiry"]["status"], "expired");
        assert!(expired[1]["body"]["media"].is_null());
    }

    #[test]
    fn disappearing_messages_leave_the_projection_on_time() {
        let history = [
            event(
                "timer",
                1,
                "alice",
                "a",
                json!({"text":"","system":{"type":"timer","seconds":30}}),
            ),
            event(
                "forged",
                2,
                "bob",
                "b",
                json!({"text":"","system":{"type":"timer","seconds":0}}),
            ),
            event(
                "timed",
                3,
                "alice",
                "a",
                json!({"text":"soon gone","expires_in":30}),
            ),
            event("plain", 4, "bob", "b", json!({"text":"stays"})),
            control(
                5,
                "bob",
                "b",
                MessageAction::React {
                    message: "timed".into(),
                    emoji: "❤️".into(),
                    active: true,
                },
            ),
        ];
        let sent = timestamp(&history[0]).unwrap();
        let group = json!({"group":true,"admins":["alice"],"owner_id":"alice"});
        let ids = |v: &[Value]| -> Vec<String> {
            v.iter()
                .map(|m| m["id"].as_str().unwrap().to_owned())
                .collect()
        };
        let live = project(&history, "bob", "b", None, sent + 29_000, &group);
        // Bob is no admin: his timer change is no line at all.
        assert_eq!(ids(&live), ["timer", "timed", "plain"]);
        assert_eq!(live[1]["expires_at"], "2026-12-03T00:00:30+00:00");
        assert!(live[0]["expires_at"].is_null() && live[2]["expires_at"].is_null());
        assert_eq!(live[1]["reactions"][0]["emoji"], "❤️");
        // Time is up: gone, with no tombstone; the reaction aimed at it is ignored.
        let later = project(&history, "bob", "b", None, sent + 30_000, &group);
        assert_eq!(ids(&later), ["timer", "plain"]);
        // One-to-one: both people's changes count.
        let direct = project(&history, "bob", "b", None, sent, &json!({"group":false}));
        assert_eq!(ids(&direct), ["timer", "forged", "timed", "plain"]);
    }

    #[test]
    fn disappearing_edit_carries_the_remaining_time_and_bodies_the_setting() {
        struct Offline;
        impl Transport for Offline {
            fn request(&mut self, _: crate::Request) -> Result<crate::Response> {
                anyhow::bail!("offline");
            }
        }
        let mut client = Client::new("http://testserver", Offline).unwrap();
        client.account = json!({"id":"alice"});
        // 10.5 s after 2026-12-03T00:00:00Z, when the messages below were sent.
        client.wall_clock = || 1_796_256_010_500;
        client.state["chat_roles"]["chat"] =
            json!({"group":true,"admins":["alice"],"owner_id":"alice"});
        client.state["history"]["chat"] = json!([
            event(
                "timer",
                1,
                "alice",
                "a",
                json!({"text":"","system":{"type":"timer","seconds":3600}})
            ),
            event(
                "timed",
                2,
                "alice",
                "a",
                json!({"text":"hi","expires_in":30})
            ),
            event(
                "forged",
                3,
                "bob",
                "b",
                json!({"text":"","system":{"type":"timer","seconds":0}})
            ),
        ]);
        // Bob's change does not count in the group: the setting stays 1 hour.
        assert_eq!(client.disappearing_seconds("chat"), 3600);
        let mut edit = json!({"control":MessageAction::Edit {
            message: "timed".into(),
            text: "hey".into(),
        }});
        assert_eq!(client.apply_timer("chat", &mut edit).unwrap(), Some(20));
        assert_eq!(edit["expires_in"], 20);
        // A new (or forwarded) message takes the chat's setting, never its source's.
        let mut text = json!({"text":"new","expires_in":5});
        assert_eq!(client.apply_timer("chat", &mut text).unwrap(), Some(3600));
        assert_eq!(text["expires_in"], 3600);
        // System lines and other actions are not timed.
        let mut line = json!({"text":"","system":{"type":"timer","seconds":30}});
        assert_eq!(client.apply_timer("chat", &mut line).unwrap(), None);
        let mut react = json!({"control":MessageAction::React {
            message: "timed".into(),
            emoji: "❤️".into(),
            active: true,
        }});
        assert_eq!(client.apply_timer("chat", &mut react).unwrap(), None);
        assert!(react["expires_in"].is_null());
        // Attachments follow the setting; other scopes never.
        assert_eq!(
            client.attachment_expiry(Some("chat"), "chat_file"),
            Some(3600)
        );
        assert_eq!(client.attachment_expiry(Some("chat"), "group"), None);
        // Stored history is pruned once the time is up.
        client.wall_clock = || 1_796_256_030_000;
        client.prune_expired("chat");
        assert_eq!(client.state["history"]["chat"].as_array().unwrap().len(), 2);
    }
}
