//! Gap repair (docs/specs/sync-architecture.md "Target pattern"). The sync cursor is a high-water
//! mark, so a message this device failed to store below it was never fetched again. Reconcile asks
//! the server which application packets it holds for this device (`GET /chats/{id}/messages?index=1`,
//! ids and sequences only), compares them with the local history and fetches what is missing from
//! the signed archive copy (no MLS state needed), so a device that sees 40 and then 47 ends with
//! 41 to 46 too. Anything older than the relay window comes from another device or a backup.
use crate::{array, decode_json, number, purpose, text, verify_packet, Client, Transport};
use anyhow::Result;
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};

/// Index entries per request (the server's maximum page).
const INDEX_PAGE: usize = 200;
/// Missing messages fetched per call, so one reconcile never blocks the sync for long.
const FETCH_PER_CALL: usize = 40;
/// A chat is checked once per launch and then every this many syncs.
const EVERY_SYNCS: u32 = 150;

impl<T: Transport> Client<T> {
    /// True when this chat's sync should reconcile now: first sync since launch, an unfinished
    /// pass, or every `EVERY_SYNCS` syncs.
    pub(crate) fn reconcile_due(&mut self, chat_id: &str) -> bool {
        let ticks = self
            .reconcile_ticks
            .entry(chat_id.into())
            .or_insert(u32::MAX);
        let due = *ticks >= EVERY_SYNCS
            || self.state["reconcile_cursor"][chat_id]
                .as_u64()
                .unwrap_or(0)
                > 0;
        *ticks = if due { 0 } else { ticks.saturating_add(1) };
        due
    }

    /// One bounded pass: the next index pages from the saved position, fetching up to
    /// `FETCH_PER_CALL` missing messages. The position is kept in `reconcile_cursor` until the
    /// index is exhausted, then reset to 0. Returns how many messages were recovered.
    pub fn reconcile_chat(&mut self, chat_id: &str) -> Result<usize> {
        let mut after = self.state["reconcile_cursor"][chat_id]
            .as_u64()
            .unwrap_or(0);
        let local: BTreeSet<String> = self.state["history"][chat_id]
            .as_array()
            .map(|rows| {
                rows.iter()
                    .filter_map(|m| m["id"].as_str().map(str::to_owned))
                    .collect()
            })
            .unwrap_or_default();
        let floor = self.deleted_through(chat_id);
        let mut missing: Vec<u64> = vec![];
        let mut exhausted = false;
        loop {
            let response = self.call(
                "GET",
                &format!("/chats/{chat_id}/messages"),
                None,
                BTreeMap::from([
                    ("after".to_owned(), after.to_string()),
                    ("limit".to_owned(), INDEX_PAGE.to_string()),
                    ("index".to_owned(), "true".to_owned()),
                ]),
            )?;
            for item in array(&response["messages"])? {
                if item["kind"] != "application" {
                    continue;
                }
                let (Some(id), Some(seq)) = (item["id"].as_str(), item["sequence"].as_u64()) else {
                    continue;
                };
                if seq > floor && !local.contains(id) {
                    missing.push(seq);
                }
            }
            let next = number(&response["next_cursor"])?;
            if next <= after && response["has_more"] == true {
                break; // a server that does not advance: try again on the next pass
            }
            after = next;
            if response["has_more"] != true {
                exhausted = true;
                break;
            }
            if missing.len() >= FETCH_PER_CALL {
                break;
            }
        }
        let mut recovered = 0;
        for seq in missing.iter().take(FETCH_PER_CALL) {
            if self.recover_sequence(chat_id, *seq)? {
                recovered += 1;
            }
        }
        // Resume exactly at the first message not fetched yet, or stay at the end of the index.
        let resume = if missing.len() > FETCH_PER_CALL {
            missing[FETCH_PER_CALL] - 1
        } else if exhausted {
            0
        } else {
            after
        };
        let moved = self.state["reconcile_cursor"][chat_id]
            .as_u64()
            .unwrap_or(0)
            != resume;
        self.state["reconcile_cursor"][chat_id] = json!(resume);
        if recovered > 0 || moved {
            self.persist()?;
        }
        Ok(recovered)
    }

    /// Fetches the one packet with this sequence and stores its archive copy.
    fn recover_sequence(&mut self, chat_id: &str, seq: u64) -> Result<bool> {
        let response = self.call(
            "GET",
            &format!("/chats/{chat_id}/messages"),
            None,
            BTreeMap::from([
                ("after".to_owned(), (seq - 1).to_string()),
                ("limit".to_owned(), "1".to_owned()),
            ]),
        )?;
        let Some(item) = array(&response["messages"])?.first().cloned() else {
            return Ok(false);
        };
        if item["sequence"].as_u64() != Some(seq) {
            return Ok(false);
        }
        let m = &item["packet"]["message"];
        if m["kind"] != "application" {
            return Ok(false);
        }
        let sender = self.pin(&item["sender"])?;
        verify_packet(&sender, &item["packet"])?;
        anyhow::ensure!(m["conversation_id"] == chat_id, "wrong_conversation");
        let epoch_id = text(&m["epoch_id"])?;
        let key = self.archive_key(chat_id, epoch_id)?;
        let context = purpose(
            "chat-archive-message",
            json!({"conversation_id":chat_id,"message_id":m["message_id"],"epoch_id":epoch_id,"sender_id":m["sender_id"]}),
        );
        let body = decode_json(
            &crate::crypto(
                json!({"key":key,"envelope":m["archive"],"context":context}),
                "open",
            )?["plaintext"],
        )?;
        self.remember_message(
            chat_id,
            json!({"id":m["message_id"],"sequence":item["sequence"],"sender":sender["username"],"sender_id":sender["id"],"sender_device_id":m["sender_device_id"],"created_at":item["created_at"],"body":crate::message_summaries::localize(body)}),
        )?;
        self.note_stored(&item["id"]);
        Ok(true)
    }
}
