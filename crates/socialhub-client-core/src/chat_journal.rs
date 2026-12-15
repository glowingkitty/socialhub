//! Indexed event pages for long device histories. The encrypted journal header contains the
//! directory. Page ciphertext is bound to the device, write and slot, and only the header
//! exposes which slots belong to a chat. Old journals migrate on their next durable write.
use crate::{
    chat_messages::HistoryIndex, decoded, purpose, Client, Transport, JOURNAL_MAX_BYTES,
    JOURNAL_PART_BYTES,
};
use anyhow::{ensure, Context, Result};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use socialhub_crypto::stream::Zeroizing;
use std::collections::{BTreeMap, VecDeque};

const PAGE_ROWS: usize = 40;

#[derive(Serialize, Deserialize)]
struct Chat {
    start: usize,
    /// Exclusive end event offset of each page, ascending.
    ends: Vec<usize>,
    index: HistoryIndex,
}

#[derive(Serialize, Deserialize)]
pub(crate) struct Directory {
    write: String,
    chats: BTreeMap<String, Chat>,
}

pub(crate) struct SealedHistory {
    write: String,
    ranges: BTreeMap<String, (usize, Vec<usize>)>,
    pages: Vec<Value>,
    /// Slots provided by disk for this projection. Inline journal snapshots own their pages.
    supplied: Vec<usize>,
    /// A read handle spans consecutive navigation requests. Keep at most four decoded pages.
    recent: VecDeque<(usize, Vec<Value>)>,
}

#[derive(Debug)]
pub(crate) struct NeededPage(usize);

impl std::fmt::Display for NeededPage {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "chat_journal_page_needed:{}", self.0)
    }
}

impl std::error::Error for NeededPage {}

fn context(device: &str, write: &str, slot: usize) -> Value {
    purpose(
        "device-chat-page",
        json!({"device":device,"write":write,"slot":slot}),
    )
}

impl SealedHistory {
    pub(crate) fn new(
        directory: Directory,
        pages: Option<&[Value]>,
        indexes: &mut BTreeMap<String, HistoryIndex>,
    ) -> Result<Self> {
        let mut ranges = BTreeMap::new();
        let mut count = 0;
        let mut chats: Vec<_> = directory.chats.into_iter().collect();
        chats.sort_by_key(|(_, info)| info.start);
        for (chat, info) in chats {
            ensure!(
                info.start == count
                    && info.ends.first().is_some_and(|end| *end > 0)
                    && info.ends.windows(2).all(|pair| pair[0] < pair[1]),
                "invalid_journal_index"
            );
            count += info.ends.len();
            indexes.insert(chat.clone(), info.index);
            ranges.insert(chat, (info.start, info.ends));
        }
        ensure!(
            pages.is_none_or(|p| p.len() == count),
            "invalid_journal_page_count"
        );
        Ok(Self {
            write: directory.write,
            ranges,
            pages: pages.map_or_else(|| vec![Value::Null; count], |p| p.to_vec()),
            supplied: Vec::new(),
            recent: VecDeque::new(),
        })
    }

    pub(crate) fn supply(&mut self, slot: usize, envelope: &Value) -> Result<()> {
        let target = self.pages.get_mut(slot).context("invalid_journal_slot")?;
        ensure!(
            (target.is_null() || target == envelope) && envelope.is_object(),
            "invalid_journal_supply"
        );
        if target.is_null() {
            *target = envelope.clone();
            self.supplied.push(slot);
        }
        Ok(())
    }

    pub(crate) fn release_supplied(&mut self) {
        for slot in self.supplied.drain(..) {
            self.pages[slot] = Value::Null;
        }
    }

    pub(crate) fn contains(&self, chat: &str) -> bool {
        self.ranges.contains_key(chat)
    }

    pub(crate) fn event(
        &mut self,
        chat: &str,
        offset: usize,
        device: &str,
        key: &[u8],
    ) -> Result<Value> {
        let (start, ends) = self.ranges.get(chat).context("invalid_journal_chat")?;
        let i = ends.partition_point(|end| *end <= offset);
        let end = ends.get(i).context("invalid_journal_offset")?;
        let first = if i == 0 { 0 } else { ends[i - 1] };
        let slot = start + i;
        if !self.recent.iter().any(|(s, _)| *s == slot) {
            if self.pages[slot].is_null() {
                return Err(NeededPage(slot).into());
            }
            let bytes = socialhub_crypto::open_bytes(
                key,
                &self.pages[slot],
                &context(device, &self.write, slot),
            )?;
            let events: Vec<Value> = serde_json::from_slice(&bytes)?;
            ensure!(events.len() == end - first, "invalid_journal_page");
            if self.recent.len() == 4 {
                self.recent.pop_front();
            }
            self.recent.push_back((slot, events));
        }
        let (_, events) = self
            .recent
            .iter()
            .find(|(s, _)| *s == slot)
            .context("invalid_journal_page")?;
        Ok(events[offset - first].clone())
    }

    pub(crate) fn restore_all(
        &mut self,
        device: &str,
        master: &Value,
        history: &mut Value,
    ) -> Result<()> {
        let key = Zeroizing::new(decoded(master)?);
        for (chat, (start, ends)) in &self.ranges {
            let mut rows = Vec::new();
            for (i, end) in ends.iter().enumerate() {
                let slot = start + i;
                let bytes = socialhub_crypto::open_bytes(
                    &key,
                    &self.pages[slot],
                    &context(device, &self.write, slot),
                )?;
                let events: Vec<Value> = serde_json::from_slice(&bytes)?;
                rows.extend(events);
                ensure!(rows.len() == *end, "invalid_journal_page");
            }
            history[chat] = Value::Array(rows);
        }
        Ok(())
    }
}

impl<T: Transport> Client<T> {
    /// Move long histories out of the header before serializing it. Short chats and old
    /// journals keep their existing representation. Never write from a partial read handle.
    pub(crate) fn pack_chat_pages(
        &self,
        state: &mut Value,
        key: &[u8],
    ) -> Result<(Option<Directory>, Vec<Value>, usize)> {
        ensure!(self.sealed_history.is_none(), "read_only_chat_journal");
        let mut directory = Directory {
            write: crate::uid(),
            chats: BTreeMap::new(),
        };
        let mut pages = Vec::new();
        let mut total = 0;
        for (chat, data) in self
            .state
            .get("history")
            .and_then(Value::as_object)
            .into_iter()
            .flatten()
        {
            let Some(events) = data
                .as_array()
                .filter(|events| events.len() > PAGE_ROWS * 2)
            else {
                state["history"][chat] = data.clone();
                continue;
            };
            let mut info = Chat {
                start: pages.len(),
                ends: Vec::new(),
                index: HistoryIndex::build(events),
            };
            let mut first = 0;
            while first < events.len() {
                let mut end = (first + PAGE_ROWS).min(events.len());
                let bytes = loop {
                    let bytes = Zeroizing::new(serde_json::to_vec(&events[first..end])?);
                    if bytes.len() <= JOURNAL_PART_BYTES || end == first + 1 {
                        break bytes;
                    }
                    end = first + (end - first) / 2;
                };
                total += bytes.len();
                ensure!(
                    total <= JOURNAL_MAX_BYTES && bytes.len() <= JOURNAL_PART_BYTES,
                    "journal_too_large"
                );
                pages.push(socialhub_crypto::seal_bytes(
                    key,
                    &bytes,
                    &context(&self.device_id, &directory.write, pages.len()),
                )?);
                info.ends.push(end);
                first = end;
            }
            directory.chats.insert(chat.clone(), info);
            state["history"][chat] = Value::Array(Vec::new());
        }
        Ok(((!pages.is_empty()).then_some(directory), pages, total))
    }
}
