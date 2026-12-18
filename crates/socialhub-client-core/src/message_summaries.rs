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

/// A summary travels as a hidden control packet (Marco, 18 Dec 2026), never as a chat message:
/// `{"control": {"kind": "message_summary", target, part, text, model, again?}}` (a call's:
/// `kind: "call_summary"`, `call`, `bullets`, `model`, `again?`). It has no text, so it pushes
/// no notification, and every app that does not know the kind ignores it: an older app shows no
/// bubble. A device that does know it keeps it locally in the companion shape the apps already
/// read: `{"text": "AI summary", "message_summary": {...}}`. Summaries sent as ordinary
/// messages by older apps keep that shape on the wire.
pub(crate) fn localize(body: Value) -> Value {
    let (kind, label) = match body["control"]["kind"].as_str() {
        Some("message_summary") => ("message_summary", "AI summary"),
        Some("call_summary") => ("call_summary", "Call summary"),
        _ => return body,
    };
    let mut summary = body["control"].clone();
    if let Some(fields) = summary.as_object_mut() {
        fields.remove("kind");
    }
    let valid = if kind == "message_summary" {
        message_summary_ok(&summary)
    } else {
        crate::calls::call_summary_ok(&summary)
    };
    // One that does not read stays a control of an unknown shape: never a row.
    if !valid {
        return body;
    }
    json!({"text": label, kind: summary})
}

/// A companion of the legacy shape that this app cannot read (a model or field it does not know,
/// from a newer app): hidden, never shown as a message of its own text.
pub(crate) fn is_unreadable_companion(message: &Value) -> bool {
    let body = &message["body"];
    (!body["message_summary"].is_null() && !message_summary_ok(&body["message_summary"]))
        || (!body["call_summary"].is_null()
            && !crate::calls::call_summary_ok(&body["call_summary"]))
}

/// Whether this chat already holds a summary of `part` of `target` (or of call `target`).
pub(crate) fn has_summary(history: &Value, key: &str, target: &str, part: Option<&str>) -> bool {
    history.as_array().is_some_and(|all| {
        all.iter().any(|message| {
            let record = &message["body"][key];
            let id = if key == "call_summary" {
                "call"
            } else {
                "target"
            };
            record[id] == target
                && part.is_none_or(|part| record["part"] == part)
                && record["model"] != "apple"
        })
    })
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
        // The first one wins: a device that already holds one for this part sends none (several
        // devices racing, a retry or a restarted queue). "Summarize again" is the one exception.
        if !again
            && has_summary(
                &self.state["history"][chat_id],
                "message_summary",
                target,
                Some(part),
            )
        {
            return Ok(json!({"skipped": "already_summarized"}));
        }
        let mut control = summary;
        control["kind"] = json!("message_summary");
        self.send_chat_body(chat_id, json!({"control": control}))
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

#[cfg(test)]
mod companion_tests {
    use super::*;

    #[test]
    fn summaries_travel_as_hidden_controls_and_are_kept_in_the_companion_shape() {
        let wire = json!({"control": {"kind": "message_summary", "target": "m1", "part": "voice-0",
            "text": "Meet at nine.", "model": "gemma-4-e2b"}});
        // No text, so the sender's notification preview (`message_text`) is none.
        assert!(wire["text"].is_null());
        assert_eq!(crate::notifications::message_text(&wire), None);
        let local = localize(wire);
        assert_eq!(local["text"], "AI summary");
        assert_eq!(local["message_summary"]["target"], "m1");
        assert!(local["control"].is_null());
        let call = localize(json!({"control": {"kind": "call_summary", "call": "c1",
            "bullets": ["Agreed on Saturday."], "model": "browser"}}));
        assert_eq!(call["text"], "Call summary");
        assert_eq!(call["call_summary"]["call"], "c1");
        assert_eq!(crate::notifications::message_text(&call), None);
    }

    #[test]
    fn unreadable_summaries_never_become_messages() {
        // From a newer app: an unknown model. Stays a control nobody renders.
        let unknown = json!({"control": {"kind": "message_summary", "target": "m1",
            "part": "voice-0", "text": "x", "model": "future-model"}});
        assert_eq!(localize(unknown.clone()), unknown);
        // The old shape with a model this app does not know: hidden from every page.
        let legacy = json!({"body": {"text": "AI summary", "message_summary": {"target": "m1",
            "part": "voice-0", "text": "x", "model": "future-model"}}});
        assert!(is_unreadable_companion(&legacy));
        let fine = json!({"body": {"text": "AI summary", "message_summary": {"target": "m1",
            "part": "voice-0", "text": "x", "model": "browser"}}});
        assert!(!is_unreadable_companion(&fine));
        assert!(!is_unreadable_companion(&json!({"body": {"text": "hi"}})));
    }
}
