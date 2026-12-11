//! Voice message transcripts (docs/specs/chat-files.md). Only the receiver makes one, on their
//! own device and only when they ask (the native app's on-device model); nothing is sent with the
//! audio. A transcript is saved for the account as one end-to-end encrypted owner record
//! (`transcript`, padded) so it is there next time and on the account's other devices; the
//! server stores ciphertext only. Guests keep theirs in this device's state.
//!
//! A `rough` transcript was made by the web's smaller in-browser model (Whistle; docs/specs/
//! voice-transcription.md "Web"): every client marks it as such, and a native app replaces it
//! with its own when it next shows the voice message.
use crate::{Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Value};

pub const TRANSCRIPT: &str = "transcript";
/// Longest saved transcript (characters); about four hours of speech.
pub const MAX_TRANSCRIPT: usize = 60_000;
/// Records are padded to a multiple of this, so their size hardly tells the length.
const PAD: usize = 1024;

fn key(chat_id: &str, message_id: &str, index: usize) -> String {
    format!("{chat_id}/{message_id}/{index}")
}

impl<T: Transport> Client<T> {
    /// Saves this account's transcript of voice message `index` in `message_id`.
    pub fn save_transcript(
        &mut self,
        chat_id: &str,
        message_id: &str,
        index: usize,
        text: &str,
        language: Option<&str>,
    ) -> Result<Value> {
        self.save_transcript_as(chat_id, message_id, index, text, language, false)
    }

    /// [`Self::save_transcript`], marked `rough` when the browser's smaller model made it.
    pub fn save_transcript_as(
        &mut self,
        chat_id: &str,
        message_id: &str,
        index: usize,
        text: &str,
        language: Option<&str>,
        rough: bool,
    ) -> Result<Value> {
        let text = text.trim();
        ensure!(
            !text.is_empty() && text.chars().count() <= MAX_TRANSCRIPT,
            "invalid_transcript"
        );
        ensure!(
            language.is_none_or(
                |l| l.len() <= 16 && l.chars().all(|c| c.is_ascii_alphanumeric() || c == '-')
            ),
            "invalid_transcript"
        );
        let id = key(chat_id, message_id, index);
        let mut entry = json!({"text": text, "language": language});
        if rough {
            entry["rough"] = json!(true);
        }
        if self.is_anonymous() {
            self.state["transcripts"][&id] = entry.clone();
            self.persist()?;
            return Ok(entry);
        }
        // One record per voice message; an existing one is replaced.
        let existing = self.transcript_records()?;
        let found = existing.iter().find(|r| r["data"]["key"] == id.as_str());
        let mut payload = json!({"v": 1, "key": id, "text": text, "language": language, "pad": ""});
        if rough {
            payload["rough"] = json!(true);
        }
        let size = crate::canonical(&payload)?.len();
        payload["pad"] = json!("=".repeat(PAD - size % PAD));
        let record_id = found.and_then(|r| r["id"].as_str()).map(str::to_owned);
        let revision = found.and_then(|r| r["revision"].as_u64()).unwrap_or(0);
        self.save_record(&payload, TRANSCRIPT, record_id.as_deref(), revision)?;
        self.state["transcripts"][&id] = entry.clone();
        self.persist()?;
        Ok(entry)
    }

    /// This account's transcripts of one chat: `{"<message id>/<index>": {text, language, rough?}}`.
    pub fn transcripts(&mut self, chat_id: &str) -> Result<Value> {
        if !self.is_anonymous() {
            let records = self.transcript_records()?;
            let mut all = serde_json::Map::new();
            for r in records {
                if let (Some(k), Some(text)) =
                    (r["data"]["key"].as_str(), r["data"]["text"].as_str())
                {
                    let mut entry = json!({"text": text, "language": r["data"]["language"]});
                    if r["data"]["rough"] == true {
                        entry["rough"] = json!(true);
                    }
                    all.insert(k.to_owned(), entry);
                }
            }
            self.state["transcripts"] = Value::Object(all);
            self.persist()?;
        }
        let prefix = format!("{chat_id}/");
        let mut out = serde_json::Map::new();
        if let Some(all) = self.state["transcripts"].as_object() {
            for (k, v) in all {
                if let Some(rest) = k.strip_prefix(&prefix) {
                    out.insert(rest.to_owned(), v.clone());
                }
            }
        }
        Ok(Value::Object(out))
    }

    fn transcript_records(&mut self) -> Result<Vec<Value>> {
        Ok(self
            .records(TRANSCRIPT)?
            .as_array()
            .cloned()
            .unwrap_or_default())
    }
}
