//! AI summaries of chat messages (Marco, 14 Dec 2026; docs/specs/voice-transcription.md "Summaries").
//!
//! A summary of a voice message, a text message or a PDF is made on a participant's device
//! (Apple Intelligence, a downloaded offline model or the browser's built-in model) and sent as an
//! ordinary end-to-end encrypted chat message beside the original:
//! `{"text": "AI summary", "message_summary": {target, part, text, model, again?}}`. Every device of
//! every participant shows it on the original (also devices without a model, and new devices through
//! history sync); the server only sees ciphertext. Which one shows: the latest made with
//! "Summarize again" (`again`), else the first one (several devices may race; later ones are not shown).

use crate::calls::SUMMARY_MODELS;
use crate::{Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Value};

/// Retired Apple Intelligence output is never kept in a device journal.
pub(crate) fn is_retired_summary(message: &Value) -> bool {
    let body = &message["body"];
    ["message_summary", "call_summary"]
        .iter()
        .any(|kind| body[*kind]["model"] == "apple")
}

/// Characters in one summary paragraph (1–3 sentences; a few hundred characters in practice).
pub const MAX_MESSAGE_SUMMARY_CHARS: usize = 1_200;

/// The summarised part: `text`, or a voice message or PDF by its media index (`voice-0`, `pdf-1`).
pub fn summary_part_ok(part: &str) -> bool {
    part == "text"
        || ["voice-", "pdf-"].iter().any(|prefix| {
            part.strip_prefix(prefix).is_some_and(|n| {
                !n.is_empty() && n.len() <= 2 && n.bytes().all(|b| b.is_ascii_digit())
            })
        })
}

/// A `message_summary` body: `{target: message id, part, text, model, again?}`.
pub fn message_summary_ok(v: &Value) -> bool {
    v.as_object().is_some_and(|o| {
        o.keys()
            .all(|k| matches!(k.as_str(), "target" | "part" | "text" | "model" | "again"))
    }) && v["target"].as_str().is_some_and(|t| {
        !t.is_empty()
            && t.len() <= 64
            && t.chars()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | ':'))
    }) && v["part"].as_str().is_some_and(summary_part_ok)
        && v["text"]
            .as_str()
            .is_some_and(|t| !t.trim().is_empty() && t.chars().count() <= MAX_MESSAGE_SUMMARY_CHARS)
        && v["model"]
            .as_str()
            .is_some_and(|m| SUMMARY_MODELS.contains(&m))
        && (v["again"].is_null() || v["again"].is_boolean())
}

impl<T: Transport> Client<T> {
    /// Sends a summary of message `target`'s `part` into its chat, end-to-end encrypted like any message.
    pub fn message_summary_record(
        &mut self,
        chat_id: &str,
        target: &str,
        part: &str,
        text: &str,
        model: &str,
        again: bool,
    ) -> Result<Value> {
        let mut summary =
            json!({"target": target, "part": part, "text": text.trim(), "model": model});
        if again {
            summary["again"] = json!(true);
        }
        ensure!(
            model != "apple" && message_summary_ok(&summary),
            "invalid_message_summary"
        );
        self.send_chat_body(
            chat_id,
            json!({"text": "AI summary", "message_summary": summary}),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_legacy_companions_are_retired() {
        for kind in ["message_summary", "call_summary"] {
            let mut message = json!({"body": {"text": "AI summary"}});
            assert!(!is_retired_summary(&message));
            message["body"][kind] = json!({"model": "apple"});
            assert!(is_retired_summary(&message));
            message["body"][kind]["model"] = json!("gemma-4-e2b");
            assert!(!is_retired_summary(&message));
        }
    }

    #[test]
    fn parts() {
        for ok in ["text", "voice-0", "pdf-12"] {
            assert!(summary_part_ok(ok), "{ok}");
        }
        for bad in [
            "", "voice-", "voice-x", "pdf-123", "call", "image-0", "TEXT",
        ] {
            assert!(!summary_part_ok(bad), "{bad}");
        }
    }

    #[test]
    fn summaries() {
        let ok = json!({"target":"0b1f6f0e-5a2c-4d7e-9c51-3b2f1a0e9d77","part":"voice-0",
            "text":"Arriving around 17:00; please pick me up at the north entrance.","model":"apple"});
        assert!(message_summary_ok(&ok));
        let mut again = ok.clone();
        again["again"] = json!(true);
        again["model"] = json!("browser");
        assert!(message_summary_ok(&again));
        type Change = Box<dyn Fn(&mut Value)>;
        let broken: Vec<Change> = vec![
            Box::new(|v| v["text"] = json!("  ")),
            Box::new(|v| v["text"] = json!("x".repeat(MAX_MESSAGE_SUMMARY_CHARS + 1))),
            Box::new(|v| v["model"] = json!("cloud")),
            Box::new(|v| v["part"] = json!("image-0")),
            Box::new(|v| v["target"] = json!("a b")),
            Box::new(|v| v["target"] = json!("x".repeat(65))),
            Box::new(|v| v["again"] = json!(1)),
            Box::new(|v| v["bullets"] = json!(["x"])),
        ];
        for change in broken {
            let mut bad = ok.clone();
            change(&mut bad);
            assert!(!message_summary_ok(&bad), "{bad}");
        }
    }
}
