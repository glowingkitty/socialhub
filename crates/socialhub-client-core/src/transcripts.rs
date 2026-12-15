//! Voice transcripts travel as encrypted companion events. Projection attaches the first valid
//! event to its original audio item. Owner records from earlier releases remain readable.
use crate::{chat_messages, Client, Transport};
use anyhow::{bail, ensure, Context, Result};
use serde::Deserialize;
use serde_json::{json, Value};

const TRANSCRIPT: &str = "transcript";

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Companion {
    kind: String,
    pub message: String,
    pub index: usize,
    text: String,
    lang: Option<String>,
    rough: bool,
}

impl Companion {
    pub(crate) fn read(body: &Value) -> Option<Self> {
        let control: Self = serde_json::from_value(body["control"].clone()).ok()?;
        (control.kind == "voice_transcript"
            && !control.text.trim().is_empty()
            && control.text.chars().count() <= crate::MAX_TRANSCRIPT_CHARS
            && control.lang.as_ref().is_none_or(|lang| {
                !lang.is_empty()
                    && lang.len() <= 16
                    && lang.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-')
            }))
        .then_some(control)
    }

    pub(crate) fn item<'a>(&self, body: &'a Value) -> Option<&'a Value> {
        let item = body["media"].as_array()?.get(self.index)?;
        (item["kind"] == "audio").then_some(item)
    }

    pub(crate) fn descriptor(&self) -> Value {
        json!({"text": self.text, "lang": self.lang, "rough": self.rough})
    }
}

pub(crate) fn has_text(item: &Value) -> bool {
    item["transcript"]["text"]
        .as_str()
        .is_some_and(|text| !text.trim().is_empty())
}

impl<T: Transport> Client<T> {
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
            text.chars().count() <= crate::MAX_TRANSCRIPT_CHARS,
            "invalid_transcript"
        );
        // Preserve the actual text at ordinary voice lengths. Guests have a smaller MLS
        // ciphertext budget, so a long result is clipped at a UTF-8 character boundary.
        let text = if self.is_anonymous() && text.len() > 8_000 {
            &text[..text.floor_char_boundary(8_000)]
        } else {
            text
        };
        let body = json!({"control": {"kind": "voice_transcript", "message": message_id,
            "index": index, "text": text, "lang": language, "rough": rough}});
        ensure!(Companion::read(&body).is_some(), "invalid_transcript");
        for _ in 0..3 {
            match self.send_chat_body(chat_id, body.clone()) {
                Err(error) if error.to_string() == "voice_transcript_changed" => continue,
                result => return result,
            }
        }
        bail!("voice_transcript_changed")
    }

    pub(crate) fn check_transcript_target(
        &self,
        chat_id: &str,
        body: &Value,
    ) -> Result<Option<Value>> {
        let control = Companion::read(body).context("invalid_transcript")?;
        let history = self.local_chat_history(chat_id);
        let target = chat_messages::find(&history, &control.message)?;
        let item = control
            .item(&target["body"])
            .context("invalid_transcript_target")?;
        ensure!(
            target["deleted"] != true && target["media_expiry"].is_null(),
            "invalid_transcript_target"
        );
        Ok(has_text(item).then(|| item["transcript"].clone()))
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
