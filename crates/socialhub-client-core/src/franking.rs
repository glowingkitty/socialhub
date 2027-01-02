//! Message franking, the sender's and the recipient's side (docs/specs/report-evidence.md
//! "Chats"): a report of a chat message or message request can prove what was written and by
//! whom, without anyone but the people in the chat reading anything.
//!
//! - The sender puts a random key inside the encrypted body (`franking`) and sends the server a
//!   commitment to the body under that key. It says nothing about the content.
//! - The server keeps the commitment and delivers it with a tag only it can make, over the
//!   commitment, the chat, the sender, the message and the time.
//! - The recipient checks the commitment against what it decrypted. A message whose commitment
//!   doesn't match is dropped, so nobody can send something that can't be reported.
//! - Only a report discloses the key, for that one message.
use crate::{decoded, encoded};
use anyhow::Result;
use serde_json::{json, Value};

/// The body field that carries the key.
pub const FIELD: &str = "franking";

/// What people write or send, so what can be reported: everything but controls, call records, system lines and
/// summaries. An edit counts, since its text replaces the message.
fn reportable(body: &Value) -> bool {
    (body["control"].is_null() || body["control"]["kind"] == "edit")
        && [
            "system",
            "call",
            "call_transcript",
            "call_summary",
            "message_summary",
        ]
        .iter()
        .all(|field| body[*field].is_null())
}
/// The body without its key: what the commitment covers.
pub fn without_key(body: &Value) -> Value {
    let mut body = body.clone();
    if let Some(fields) = body.as_object_mut() {
        fields.remove(FIELD);
    }
    body
}
/// The body to encrypt, with a fresh key, and its commitment. Everything sent in a chat gets one,
/// so reactions and calls can't differ between readers either and the server can't tell them
/// apart. A key already in it (a retry, a forwarded message) is replaced.
pub fn seal(body: &Value, scope: &str, sender: &str) -> Result<(Value, String)> {
    let mut body = without_key(body);
    let key = socialhub_crypto::stream::random_bytes::<32>();
    let commitment = socialhub_crypto::message_commitment(&key, scope, sender, &body)?;
    body[FIELD] = json!({"v":1,"key":encoded(key)});
    Ok((body, commitment))
}
/// Whether a received body and the commitment delivered with it belong together. Messages from
/// before franking have neither; they stay readable and unverified.
pub fn matches(body: &Value, commitment: &Value, scope: &str, sender: &Value) -> bool {
    if body[FIELD].is_null() && commitment.is_null() {
        return true;
    }
    let (Some(key), Some(commitment), Some(sender)) = (
        body[FIELD]["key"].as_str(),
        commitment.as_str(),
        sender.as_str(),
    ) else {
        return false;
    };
    body[FIELD]["v"] == 1
        && decoded(&json!(key)).is_ok_and(|key| {
            socialhub_crypto::verify_message_commitment(
                &key,
                scope,
                sender,
                &without_key(body),
                commitment,
            )
        })
}

/// One kept event (a message or an edit) as evidence, or none when it can't be proven.
fn evidence(event: &Value) -> Option<Value> {
    (reportable(&event["body"]) && event["body"][FIELD].is_object() && event["tag"].is_object())
        .then(|| {
            json!({"message_id":event["id"],"sender_id":event["sender_id"],
               "created_at":event["created_at"],"key":event["body"][FIELD]["key"],
               "body":without_key(&event["body"]),"tag":event["tag"]})
        })
}
/// The evidence for a reported message: the message and, if its author edited it, the newest
/// edit. Empty when the message itself can't be proven (older app, restored from a backup).
pub fn report_evidence(history: &Value, message: &str) -> Vec<Value> {
    let rows = || history.as_array().into_iter().flatten();
    let Some(original) = rows().find(|event| event["id"] == message) else {
        return vec![];
    };
    let Some(first) = evidence(original) else {
        return vec![];
    };
    let edit = rows()
        .filter(|event| {
            event["body"]["control"]["kind"] == "edit"
                && event["body"]["control"]["message"] == message
                && event["sender_id"] == original["sender_id"]
        })
        .max_by_key(|event| event["sequence"].as_u64())
        .and_then(evidence);
    std::iter::once(first).chain(edit).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_body_matches_only_its_own_commitment_chat_and_sender() {
        let body = json!({"text":"See you at six","reply_to":"m0"});
        let (sealed, commitment) = seal(&body, "chat", "alice").unwrap();
        let commitment = json!(commitment);
        assert_eq!(without_key(&sealed), body);
        assert!(matches(&sealed, &commitment, "chat", &json!("alice")));
        assert!(!matches(&sealed, &commitment, "other", &json!("alice")));
        assert!(!matches(&sealed, &commitment, "chat", &json!("bob")));
        let mut forged = sealed.clone();
        forged["text"] = json!("I will kill you");
        assert!(!matches(&forged, &commitment, "chat", &json!("alice")));
        let (again, other) = seal(&sealed, "chat", "alice").unwrap();
        assert_ne!(again[FIELD], sealed[FIELD], "never the same key twice");
        assert!(!matches(&sealed, &json!(other), "chat", &json!("alice")));
        // One without the other: a sender avoiding the proof. Neither: an older app.
        assert!(!matches(&sealed, &Value::Null, "chat", &json!("alice")));
        assert!(!matches(&body, &commitment, "chat", &json!("alice")));
        assert!(matches(&body, &Value::Null, "chat", &json!("alice")));
    }

    #[test]
    fn controls_and_call_records_are_bound_but_only_content_is_evidence() {
        for body in [
            json!({"control":{"kind":"react","message":"m","emoji":"❤️"}}),
            json!({"text":"Call","call":{"id":"c"}}),
        ] {
            let (sealed, commitment) = seal(&body, "chat", "alice").unwrap();
            assert!(matches(
                &sealed,
                &json!(commitment),
                "chat",
                &json!("alice")
            ));
            let event = json!([{"id":"m","sender_id":"alice","body":sealed,"tag":{"v":1}}]);
            assert!(report_evidence(&event, "m").is_empty());
        }
    }

    #[test]
    fn evidence_holds_the_message_and_its_authors_newest_edit() {
        let event = |id: &str, seq: u64, who: &str, body: Value| {
            let (body, _) = seal(&body, "chat", who).unwrap();
            json!({"id":id,"sequence":seq,"sender_id":who,"created_at":"t","body":body,
                   "tag":{"v":1,"key":"i1","tag":"x"}})
        };
        let edit = |text: &str| json!({"control":{"kind":"edit","message":"m","text":text}});
        let mut history = json!([
            event("m", 1, "alice", json!({"text":"first"})),
            event("e1", 2, "alice", edit("second")),
            event("e2", 3, "alice", edit("third")),
            event("e3", 4, "mallory", edit("framed"))
        ]);
        let found = report_evidence(&history, "m");
        assert_eq!(found.len(), 2);
        assert_eq!(found[0]["body"], json!({"text":"first"}));
        assert_eq!(found[1]["message_id"], "e2");
        history[0]["tag"] = Value::Null;
        assert!(report_evidence(&history, "m").is_empty());
    }
}
