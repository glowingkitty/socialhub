//! Voice and video calls (docs/specs/calls.md): starting a call, end-to-end encrypted
//! signalling and the media keys, on top of the chat's MLS group.
//!
//! - Keys: everything comes from the chat's archive key of one epoch (an MLS exporter secret
//!   only that epoch's members hold) via `socialhub_crypto::calls`; the server never has it.
//!   Calls only use keys of chats whose MLS group (on this device) uses the hybrid
//!   post-quantum suite: a classical chat is first moved to it (when this device owns it and
//!   every member can), otherwise the call is refused (`call_needs_update`). A classical
//!   archive key never becomes a call key, on the calling or the answering side.
//! - Signals (offer, answer, ICE candidates, ringing, accept, decline, busy, hang up): signed by
//!   the sender's account key like chat packets, then sealed with the call's signal key. The
//!   server stores `{v, epoch_id, sealed}` as opaque base64 for two minutes.
//! - Media: the platforms' frame cryptors get one key material per participant
//!   (`account id:join id`) and derive their AES-256 frame keys from it.
//! - History: the caller's device sends a normal encrypted chat message with a `call` body
//!   when the call ends ("Voice call · 4 min", "Missed voice call").
use crate::{
    canonical, crypto, decoded, encoded, purpose, text, uid, verify_packet, Client, Transport,
};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::sync::Mutex;

/// Archive keys of the epochs calls use, kept in memory only (never in the device journal).
static ARCHIVE_KEYS: Mutex<BTreeMap<(String, String), Value>> = Mutex::new(BTreeMap::new());

/// Signal kinds the apps exchange. Anything else is dropped on receipt.
pub const SIGNAL_KINDS: &[&str] = &[
    "offer",
    "answer",
    "candidate",
    "ringing",
    "accept",
    "decline",
    "busy",
    "hangup",
    "media",
    "restart",
    "transcribe",
    // Group calls (mesh): a device announces itself (`join`) and goes (`leave`); a device already
    // in the call answers a `join` with an `offer` or, when the newcomer is the one to offer
    // (the smaller participant id offers), with `hello`.
    "join",
    "hello",
    "leave",
];
/// The states a `transcribe` signal carries (docs/specs/voice-transcription.md "D. Calls"):
/// someone asks (`request`), the others `allow` or `decline`, the transcribing device says it
/// runs (`active`) or waits for someone who joined (`paused`), and anyone can `stop` it. Every
/// device also tells the others what it can do (`cap`: `level`, `power`), so all of them elect the
/// same transcribing device (voice-transcription.md "Which device transcribes").
pub const TRANSCRIBE_STATES: &[&str] = &[
    "request", "allow", "decline", "active", "paused", "stop", "cap",
];
/// Capability levels a `cap` signal carries: 0 none, 1 rough browser transcription, 2 native
/// transcription, 3 native with a downloaded offline summary model, 4 native with Apple
/// Intelligence. Power: 0 low battery, 1 on battery, 2 a Mac or charging.
pub const MAX_TRANSCRIBE_LEVEL: u64 = 4;
pub const MAX_TRANSCRIBE_POWER: u64 = 2;
/// Most bullets in a call summary, and characters per bullet. Since 14 Dec 2026 a summary is one
/// paragraph of 2–4 sentences in its first "bullet"; older ones had several short bullets.
pub const MAX_SUMMARY_BULLETS: usize = 8;
pub const MAX_SUMMARY_BULLET_CHARS: usize = 1_200;
/// Who made a summary: Apple Intelligence, a downloaded offline model or the browser's built-in
/// model, always on a participant's device.
pub const SUMMARY_MODELS: &[&str] = &[
    "apple",
    "offline",
    "browser",
    "gemma-4-e2b",
    "afm-core-advanced",
    // No longer offered (16 Dec 2026); summaries already made with them stay readable.
    "qwen3.5-2b",
    "qwen3.5-0.8b",
];
/// Most sections in one call transcript, lines per section and characters per line.
pub const MAX_TRANSCRIPT_SECTIONS: usize = 20;
pub const MAX_TRANSCRIPT_LINES: usize = 2000;
pub const MAX_TRANSCRIPT_LINE_CHARS: usize = 2000;
/// Most transcript text (UTF-8 bytes) in one message: accounts may send 256 kB, guests 16 kB.
pub const MAX_TRANSCRIPT_BYTES: usize = 120_000;
pub const GUEST_TRANSCRIPT_BYTES: usize = 10_000;

fn short_id(v: &Value, max: usize) -> bool {
    v.as_str().is_some_and(|s| {
        !s.is_empty()
            && s.len() <= max
            && s.chars()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | ':'))
    })
}

/// A signal's fields fit its kind. `transcribe` carries only `{kind, from, to?, state, section,
/// requester?, level?, power?}`: a state from `TRANSCRIBE_STATES`, short ids and two small
/// numbers, nothing else (no audio, no text). A `cap` needs `level` and may omit `section`.
pub fn signal_ok(signal: &Value) -> bool {
    let Some(kind) = signal["kind"].as_str() else {
        return false;
    };
    if !SIGNAL_KINDS.contains(&kind) {
        return false;
    }
    if kind != "transcribe" {
        return true;
    }
    let optional = |key: &str| signal[key].is_null() || short_id(&signal[key], 128);
    let cap = signal["state"] == "cap";
    signal.as_object().is_some_and(|o| {
        o.keys().all(|k| {
            matches!(
                k.as_str(),
                "kind" | "from" | "to" | "state" | "section" | "requester" | "level" | "power"
            )
        })
    }) && signal["state"]
        .as_str()
        .is_some_and(|s| TRANSCRIBE_STATES.contains(&s))
        && if cap {
            signal["level"]
                .as_u64()
                .is_some_and(|l| l <= MAX_TRANSCRIBE_LEVEL)
                && (signal["power"].is_null()
                    || signal["power"]
                        .as_u64()
                        .is_some_and(|p| p <= MAX_TRANSCRIBE_POWER))
                && (signal["section"].is_null() || short_id(&signal["section"], 64))
        } else {
            signal["level"].is_null()
                && signal["power"].is_null()
                && short_id(&signal["section"], 64)
        }
        && short_id(&signal["from"], 128)
        && optional("to")
        && optional("requester")
}

/// A call transcript message's `call_transcript` body: `{call, media, sections: [{started_at,
/// seconds, lines: [{speaker, at, text}]}], truncated?, rough?}`, within the limits above. Made on
/// the transcribing device and sent only inside the end-to-end encrypted chat message. `rough`:
/// made in a browser (Whistle), shown with a "Rough transcript" mark.
pub fn call_transcript_ok(v: &Value) -> bool {
    let Some(sections) = v["sections"].as_array() else {
        return false;
    };
    let mut bytes = 0usize;
    let mut line_ok = |line: &Value| {
        let text = line["text"].as_str().unwrap_or_default();
        bytes += text.len();
        line.as_object().is_some_and(|o| {
            o.keys()
                .all(|k| matches!(k.as_str(), "speaker" | "at" | "text"))
        }) && short_id(&line["speaker"], 128)
            && line["at"].as_u64().is_some_and(|a| a <= 24 * 3600)
            && line["text"].is_string()
            && text.chars().count() <= MAX_TRANSCRIPT_LINE_CHARS
    };
    let shape = v.as_object().is_some_and(|o| {
        o.keys().all(|k| {
            matches!(
                k.as_str(),
                "call" | "media" | "sections" | "truncated" | "rough"
            )
        })
    }) && short_id(&v["call"], 64)
        && matches!(v["media"].as_str(), Some("audio" | "video"))
        && (v["truncated"].is_null() || v["truncated"].is_boolean())
        && (v["rough"].is_null() || v["rough"].is_boolean())
        && !sections.is_empty()
        && sections.len() <= MAX_TRANSCRIPT_SECTIONS;
    shape
        && sections.iter().all(|section| {
            section.as_object().is_some_and(|o| {
                o.keys()
                    .all(|k| matches!(k.as_str(), "started_at" | "seconds" | "lines"))
            }) && section["started_at"].as_u64().is_some()
                && section["seconds"].as_u64().is_some_and(|s| s <= 24 * 3600)
                && section["lines"].as_array().is_some_and(|lines| {
                    lines.len() <= MAX_TRANSCRIPT_LINES && lines.iter().all(&mut line_ok)
                })
        })
        && bytes <= MAX_TRANSCRIPT_BYTES
}

/// The transcript message's line ("Call transcript"), also what older apps show. One continuous
/// transcript: pauses in transcription no longer show as sections (`sections` kept for callers).
pub fn call_transcript_line(_sections: usize) -> String {
    "Call transcript".to_owned()
}

/// A call summary message's `call_summary` body: `{call, bullets: [text], model, again?}`, made on
/// a participant's device from the call's transcript (Apple Intelligence or an offline model) and
/// sent only inside the end-to-end encrypted chat message. Shown with the AI sparkle. `again`:
/// made with "Summarize again", it replaces the earlier summary for everyone (the latest wins);
/// otherwise the first summary of a call wins when several devices raced.
pub fn call_summary_ok(v: &Value) -> bool {
    v.as_object().is_some_and(|o| {
        o.keys()
            .all(|k| matches!(k.as_str(), "call" | "bullets" | "model" | "again"))
    }) && (v["again"].is_null() || v["again"].is_boolean())
        && short_id(&v["call"], 64)
        && v["model"]
            .as_str()
            .is_some_and(|m| SUMMARY_MODELS.contains(&m))
        && v["bullets"].as_array().is_some_and(|b| {
            !b.is_empty()
                && b.len() <= MAX_SUMMARY_BULLETS
                && b.iter().all(|x| {
                    x.as_str().is_some_and(|t| {
                        !t.trim().is_empty() && t.chars().count() <= MAX_SUMMARY_BULLET_CHARS
                    })
                })
        })
}

/// Keeps a transcript within `budget` bytes of text: the newest lines that don't fit are dropped
/// (and `truncated` set), so a long call still syncs what fits instead of failing.
pub fn fit_call_transcript(mut transcript: Value, budget: usize) -> Value {
    let mut used = 0usize;
    let mut cut = false;
    if let Some(sections) = transcript["sections"].as_array_mut() {
        for section in sections.iter_mut() {
            if let Some(lines) = section["lines"].as_array_mut() {
                let mut keep = 0;
                for line in lines.iter() {
                    let size = line["text"].as_str().map_or(0, str::len);
                    if used + size > budget {
                        break;
                    }
                    used += size;
                    keep += 1;
                }
                if keep < lines.len() {
                    cut = true;
                    lines.truncate(keep);
                }
            }
        }
    }
    if cut {
        transcript["truncated"] = json!(true);
    }
    transcript
}
/// Ways a call ends (the server's `end_reason` and the history line).
pub const END_REASONS: &[&str] = &[
    "completed",
    "declined",
    "missed",
    "cancelled",
    "busy",
    "failed",
];

fn signal_context(chat: &str, call: &str, epoch: &str) -> Value {
    purpose(
        "call-signal",
        json!({"conversation_id":chat,"call_id":call,"epoch_id":epoch}),
    )
}

/// A call's line in the history (the encrypted message's `text`, also what older apps show):
/// "Voice call started", "Voice call · 4 min 12 s", "Missed video call", "Declined voice call", …
pub fn call_line(media: &str, outcome: &str, seconds: u64) -> String {
    line(media, outcome, seconds, false)
}
/// A group call's line: "Group voice call started", "Group video call · 12 min", "Missed group
/// voice call".
pub fn group_call_line(media: &str, outcome: &str, seconds: u64) -> String {
    line(media, outcome, seconds, true)
}
fn line(media: &str, outcome: &str, seconds: u64, group: bool) -> String {
    let video = media == "video";
    let kind = match (group, video) {
        (true, true) => "group video call",
        (true, false) => "group voice call",
        (false, true) => "video call",
        (false, false) => "voice call",
    };
    let mut title = kind.to_owned();
    title[..1].make_ascii_uppercase();
    match outcome {
        "started" => format!("{title} started"),
        "completed" => format!("{title} · {}", call_duration(seconds)),
        "declined" => format!("Declined {kind}"),
        "cancelled" => format!("{title} cancelled"),
        "busy" => format!("{title} · busy"),
        "failed" => format!("{title} failed"),
        _ => format!("Missed {kind}"),
    }
}
/// A call's length for the history line: "48 s", "4 min 12 s", "4 min", "1 h 2 min".
pub fn call_duration(seconds: u64) -> String {
    if seconds < 60 {
        return format!("{seconds} s");
    }
    if seconds < 3600 {
        let (m, s) = (seconds / 60, seconds % 60);
        return if s == 0 {
            format!("{m} min")
        } else {
            format!("{m} min {s} s")
        };
    }
    let (h, m) = (seconds / 3600, seconds % 3600 / 60);
    if m == 0 {
        format!("{h} h")
    } else {
        format!("{h} h {m} min")
    }
}

impl<T: Transport> Client<T> {
    fn call_archive_key(&mut self, chat: &str, epoch: &str) -> Result<Value> {
        let index = (chat.to_owned(), epoch.to_owned());
        if let Some(key) = ARCHIVE_KEYS
            .lock()
            .ok()
            .and_then(|k| k.get(&index).cloned())
        {
            return Ok(key);
        }
        // One-to-one calls need the hybrid suite; a group call also runs in a classical group
        // (Marco, 6 Dec 2026), and then says "End-to-end encrypted" instead of "Post-quantum".
        ensure!(
            self.hybrid_call_chat(chat)? || self.group_call_chat(chat)?,
            "call_needs_update"
        );
        let key = self.archive_key(chat, epoch)?;
        if let Ok(mut keys) = ARCHIVE_KEYS.lock() {
            if keys.len() > 64 {
                keys.clear();
            }
            keys.insert(index, key.clone());
        }
        Ok(key)
    }
    /// Call keys only come from chats on the hybrid MLS suite. A device with the chat's group
    /// checks the group itself; one without it (a second device that only holds archive grants)
    /// relies on the chat's suite as the server reports it, which only ever moves up
    /// (`PUT /chats/{id}/adapter` is one-way), while the caller's device checked its own group.
    fn hybrid_call_chat(&mut self, chat: &str) -> Result<bool> {
        if self.state["groups"][chat].is_object() {
            return Ok(self.hybrid_chat(chat));
        }
        Ok(self.get(&format!("/chats/{chat}"))?["adapter"] == "openmls-pq")
    }
    /// Whether a chat is a group (its calls are group calls), from the server's chat record.
    fn group_call_chat(&mut self, chat: &str) -> Result<bool> {
        Ok(self.get(&format!("/chats/{chat}"))?["kind"] == "group")
    }
    fn signal_key(&mut self, chat: &str, call: &str, epoch: &str) -> Result<Value> {
        let key = self.call_archive_key(chat, epoch)?;
        Ok(crypto(
            json!({"key":key,"conversation_id":chat,"call_id":call,"epoch_id":epoch}),
            "call_keys",
        )?["signal_key"]
            .clone())
    }

    /// Start a call: `{id, epoch_id, participant, ice_servers, relay_required, ring_seconds}`.
    /// The server checks who may call whom and rings the other person's devices.
    pub fn call_start(&mut self, chat_id: &str, media: &str) -> Result<Value> {
        ensure!(matches!(media, "audio" | "video"), "invalid_media");
        if self.group_call_chat(chat_id)? {
            return self.group_call_start(chat_id, media);
        }
        self.hybrid_for_call(chat_id)?;
        let info = self.get(&format!("/chats/{chat_id}"))?;
        let epoch = text(&info["epoch_id"])?.to_owned();
        // The archive key must be readable before anyone's phone rings.
        self.call_archive_key(chat_id, &epoch)?;
        let id = uid();
        // The callee's devices show "Anna" on the incoming call (docs/specs/push-notifications.md).
        let previews = self.call_previews(chat_id, &info);
        let mut started = self.post_json(
            "/calls",
            json!({"id":id,"conversation_id":chat_id,"media":media,"previews":previews}),
        )?;
        started["epoch_id"] = json!(epoch);
        started["participant"] = json!(self.call_participant());
        started["conversation_id"] = json!(chat_id);
        started["media"] = json!(media);
        Ok(started)
    }
    /// Start a group call (docs/specs/calls.md "Group calls"): every member may; the server rings
    /// the others and returns the call as members see it (`participants`, `direct`, seats,
    /// `transport`) with relay credentials. A group that can move to the hybrid suite does so
    /// first; one that can't yet still calls, labelled "End-to-end encrypted".
    fn group_call_start(&mut self, chat_id: &str, media: &str) -> Result<Value> {
        let _ = self.hybrid_for_call(chat_id);
        let info = self.get(&format!("/chats/{chat_id}"))?;
        let epoch = text(&info["epoch_id"])?.to_owned();
        self.call_archive_key(chat_id, &epoch)?;
        let id = uid();
        let participant = self.call_participant();
        let previews = self.call_previews(chat_id, &info);
        let mut started = self.post_json(
            "/calls",
            json!({"id":id,"conversation_id":chat_id,"media":media,"previews":previews,"epoch_id":epoch,"participant":participant}),
        )?;
        started["participant"] = json!(participant);
        started["post_quantum"] = json!(self.hybrid_call_chat(chat_id)?);
        Ok(started)
    }

    /// Join a running group call with this device's participant id, or check in (every few
    /// seconds while in it) and change whether this device sends video. Errors: `call_full`,
    /// `video_full` (then audio only may still fit), `call_ended`.
    pub fn call_join(&mut self, call_id: &str, participant: &str, media: &str) -> Result<Value> {
        ensure!(matches!(media, "audio" | "video"), "invalid_media");
        let mut joined = self.post_json(
            &format!("/calls/{call_id}/join"),
            json!({"participant":participant,"media":media}),
        )?;
        let chat = text(&joined["conversation_id"])?.to_owned();
        let epoch = text(&joined["epoch_id"])?.to_owned();
        self.call_archive_key(&chat, &epoch)?;
        joined["post_quantum"] = json!(self.hybrid_call_chat(&chat)?);
        Ok(joined)
    }

    /// Leave a group call: `{ended, answered, seconds, reason}` (`ended` for the last one out).
    pub fn call_leave(&mut self, call_id: &str) -> Result<Value> {
        self.post_json(&format!("/calls/{call_id}/leave"), json!({}))
    }

    /// Make sure the chat runs on the hybrid suite before a call: a classical chat this device
    /// owns, whose members all have hybrid key packages, is re-established on it now (the same
    /// one-way step as a recovery; earlier messages stay readable). Anything else can't call yet.
    fn hybrid_for_call(&mut self, chat_id: &str) -> Result<()> {
        if self.hybrid_call_chat(chat_id)? {
            return Ok(());
        }
        let info = self.get(&format!("/chats/{chat_id}"))?;
        if self.state["groups"][chat_id].is_object()
            && info["owner_id"] == self.account["id"]
            && self.adapter == "openmls-pq"
            && self.can_upgrade(&info)?
        {
            self.recover_chat(chat_id)?;
        }
        ensure!(self.hybrid_call_chat(chat_id)?, "call_needs_update");
        Ok(())
    }

    /// This device's participant id for a new call: `account id:random join id`.
    pub fn call_participant(&self) -> String {
        let join = uid();
        format!(
            "{}:{}",
            text(&self.account["id"]).unwrap_or_default(),
            &join[..8]
        )
    }

    /// Media key material per participant and, with both DTLS fingerprints, the security code
    /// (`{media: {participant: material}, code?: {emoji, names, indexes}}`).
    pub fn call_keys(
        &mut self,
        chat_id: &str,
        call_id: &str,
        epoch_id: &str,
        participants: &[String],
        fingerprints: Option<&[String]>,
    ) -> Result<Value> {
        for p in participants {
            let account = p.split(':').next().unwrap_or_default();
            ensure!(!account.is_empty() && p.len() <= 128, "invalid_participant");
        }
        let key = self.call_archive_key(chat_id, epoch_id)?;
        let mut request = json!({"key":key,"conversation_id":chat_id,"call_id":call_id,"epoch_id":epoch_id,"participants":participants});
        if let Some(f) = fingerprints {
            request["fingerprints"] = json!(f);
        }
        let mut keys = crypto(request, "call_keys")?;
        let post_quantum = self.hybrid_call_chat(chat_id)?;
        if let Some(map) = keys.as_object_mut() {
            map.remove("signal_key");
            // Keys of a chat on the hybrid suite, with AES-256-GCM frame keys: the call screen
            // says "This call is post-quantum end-to-end encrypted." from this, not from a fixed
            // string. A group call in a classical group (allowed for groups) says
            // "end-to-end encrypted" instead.
            map.insert("post_quantum".into(), json!(post_quantum));
        }
        Ok(keys)
    }

    /// Seal and send one signal (`{kind, from, to?, sdp?, candidate?, media?, …}`) to the call's
    /// other members (and this account's other devices).
    pub fn call_signal(
        &mut self,
        chat_id: &str,
        call_id: &str,
        epoch_id: &str,
        signal: &Value,
    ) -> Result<Value> {
        self.call_signal_to(chat_id, call_id, epoch_id, signal, None)
    }
    /// The same, delivered only to one account (`to_account`): a group call's offers, answers
    /// and candidates for one device. Still sealed with the call's key; the server learns only
    /// which member it goes to, which it knows from the call anyway.
    pub fn call_signal_to(
        &mut self,
        chat_id: &str,
        call_id: &str,
        epoch_id: &str,
        signal: &Value,
        to_account: Option<&str>,
    ) -> Result<Value> {
        ensure!(signal_ok(signal), "invalid_signal");
        let message = purpose(
            "call-signal",
            json!({"v":1,"conversation_id":chat_id,"call_id":call_id,"epoch_id":epoch_id,"sender_id":self.account["id"],"sent_at":(self.wall_clock)(),"signal":signal}),
        );
        let packet = self.packet(message, false)?;
        let key = self.signal_key(chat_id, call_id, epoch_id)?;
        let sealed = crypto(
            json!({"key":key,"plaintext":encoded(canonical(&packet)?),"context":signal_context(chat_id,call_id,epoch_id)}),
            "seal",
        )?;
        let envelope = encoded(canonical(
            &json!({"v":1,"epoch_id":epoch_id,"sealed":sealed}),
        )?);
        let mut body = json!({"envelope":envelope});
        if let Some(to) = to_account {
            body["to"] = json!(to);
        }
        self.post_json(&format!("/calls/{call_id}/signals"), body)
    }

    /// Open one envelope from `GET /calls/signals`: checks the seal, the sender's signature and
    /// that the packet names this call, chat and sender.
    fn open_signal(&mut self, item: &Value) -> Result<Value> {
        let chat = text(&item["conversation_id"])?.to_owned();
        let call = text(&item["call_id"])?.to_owned();
        let sender_id = text(&item["sender_id"])?.to_owned();
        let outer: Value = serde_json::from_slice(&decoded(&item["envelope"])?)?;
        ensure!(outer["v"] == 1, "unsupported_signal");
        let epoch = text(&outer["epoch_id"])?.to_owned();
        let key = self.signal_key(&chat, &call, &epoch)?;
        let opened = crypto(
            json!({"key":key,"envelope":outer["sealed"],"context":signal_context(&chat,&call,&epoch)}),
            "open",
        )?;
        let packet: Value = serde_json::from_slice(&decoded(&opened["plaintext"])?)?;
        let m = &packet["message"];
        ensure!(
            m["purpose"] == "call-signal"
                && m["conversation_id"] == chat.as_str()
                && m["call_id"] == call.as_str()
                && m["epoch_id"] == epoch.as_str()
                && m["sender_id"] == sender_id.as_str(),
            "wrong_signal"
        );
        let sender = if sender_id == text(&self.account["id"])? {
            json!({"id":self.account["id"],"signing_public_key":self.account["signing_public_key"]})
        } else {
            self.person(&sender_id)?
        };
        verify_packet(&sender, &packet)?;
        ensure!(signal_ok(&m["signal"]), "invalid_signal");
        Ok(json!({
            "seq": item["seq"],
            "call_id": call,
            "conversation_id": chat,
            "epoch_id": epoch,
            "sender_id": sender_id,
            "sent_at": m["sent_at"],
            "signal": m["signal"],
        }))
    }

    /// New signals after `after` (opened and verified; anything that does not open is dropped)
    /// and this account's ringing and running calls: `{cursor, signals, calls, dropped}`.
    pub fn call_poll(&mut self, after: i64, wait: u64) -> Result<Value> {
        let r = self.call(
            "GET",
            "/calls/signals",
            None,
            BTreeMap::from([
                ("after".into(), after.to_string()),
                ("wait".into(), wait.min(25).to_string()),
            ]),
        )?;
        let mut signals = vec![];
        let mut dropped = 0;
        for item in r["signals"].as_array().context("invalid_response")? {
            match self.open_signal(item) {
                Ok(s) => signals.push(s),
                Err(_) => dropped += 1,
            }
        }
        Ok(
            json!({"cursor": r["cursor"], "signals": signals, "calls": r["calls"], "dropped": dropped}),
        )
    }

    /// Mark a call answered (this device took it) or ended with a reason.
    pub fn call_state(
        &mut self,
        call_id: &str,
        state: &str,
        reason: Option<&str>,
    ) -> Result<Value> {
        ensure!(matches!(state, "answered" | "ended"), "invalid_state");
        if let Some(r) = reason {
            ensure!(END_REASONS.contains(&r), "invalid_reason");
        }
        let mut body = json!({"state":state});
        if let Some(r) = reason {
            body["reason"] = json!(r);
        }
        self.post_json(&format!("/calls/{call_id}/state"), body)
    }

    /// Fresh relay credentials for a running call (ICE restart after a network change).
    pub fn call_turn(&mut self, call_id: &str) -> Result<Value> {
        self.get(&format!("/calls/{call_id}/turn"))
    }

    /// The history line for a finished call, sent by the caller's device as an encrypted chat
    /// message: `{"text": "Voice call · 4 min", "call": {id, media, outcome, seconds, caller}}`.
    pub fn call_record(
        &mut self,
        chat_id: &str,
        call_id: &str,
        media: &str,
        outcome: &str,
        seconds: u64,
    ) -> Result<Value> {
        ensure!(
            outcome == "started" || END_REASONS.contains(&outcome),
            "invalid_reason"
        );
        ensure!(matches!(media, "audio" | "video"), "invalid_media");
        let group = self.group_call_chat(chat_id)?;
        let mut body = json!({
            "text": if group { group_call_line(media, outcome, seconds) } else { call_line(media, outcome, seconds) },
            "call": {"id": call_id, "media": media, "outcome": outcome, "seconds": seconds, "caller": self.account["id"]},
        });
        if group {
            body["call"]["group"] = json!(true);
        }
        self.send_chat_body(chat_id, body)
    }

    /// A call's transcript (docs/specs/voice-transcription.md "D. Calls"), sent by the device that
    /// transcribed it as an ordinary end-to-end encrypted chat message once the call ends:
    /// `{"text": "Call transcript", "call_transcript": {call, media, sections}}`.
    /// Lines that don't fit the message are dropped from the end (`truncated`).
    pub fn call_transcript_record(
        &mut self,
        chat_id: &str,
        call_id: &str,
        media: &str,
        sections: &Value,
        rough: bool,
    ) -> Result<Value> {
        let budget = if self.is_anonymous() {
            GUEST_TRANSCRIPT_BYTES
        } else {
            MAX_TRANSCRIPT_BYTES
        };
        let mut transcript = json!({"call": call_id, "media": media, "sections": sections});
        if rough {
            transcript["rough"] = json!(true);
        }
        let transcript = fit_call_transcript(transcript, budget);
        ensure!(call_transcript_ok(&transcript), "invalid_call_transcript");
        let count = transcript["sections"].as_array().map_or(0, Vec::len);
        let body = json!({"text": call_transcript_line(count), "call_transcript": transcript});
        self.send_chat_body(chat_id, body)
    }

    /// A call's summary (docs/specs/voice-transcription.md "Summaries"), made on a participant's
    /// device from the transcript and sent as an ordinary end-to-end encrypted chat message:
    /// `{"text": "Call summary", "call_summary": {call, bullets, model}}`.
    pub fn call_summary_record(
        &mut self,
        chat_id: &str,
        call_id: &str,
        bullets: &Value,
        model: &str,
        again: bool,
    ) -> Result<Value> {
        let mut summary = json!({"call": call_id, "bullets": bullets, "model": model});
        if again {
            summary["again"] = json!(true);
        }
        ensure!(
            model != "apple" && call_summary_ok(&summary),
            "invalid_call_summary"
        );
        // A hidden control packet, never a chat message (message_summaries.rs `localize`); the
        // first summary of a call wins unless this is "Summarize again".
        if !again
            && crate::message_summaries::has_summary(
                &self.state["history"][chat_id],
                "call_summary",
                call_id,
                None,
            )
        {
            return Ok(json!({"skipped": "already_summarized"}));
        }
        let mut control = summary;
        control["kind"] = json!("call_summary");
        self.send_chat_body(chat_id, json!({"control": control}))
    }

    /// Register this Apple device's PushKit VoIP token for incoming calls.
    pub fn voip_token(&mut self, token: &str, platform: &str, environment: &str) -> Result<Value> {
        self.call(
            "PUT",
            "/devices/voip-token",
            Some(
                json!({"token":token,"platform":platform,"environment":environment,"device_id":self.device_id}),
            ),
            BTreeMap::new(),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn history_lines() {
        assert_eq!(call_line("audio", "started", 0), "Voice call started");
        assert_eq!(call_line("video", "started", 0), "Video call started");
        assert_eq!(
            call_line("audio", "completed", 252),
            "Voice call · 4 min 12 s"
        );
        assert_eq!(call_line("audio", "completed", 240), "Voice call · 4 min");
        assert_eq!(call_line("video", "completed", 48), "Video call · 48 s");
        assert_eq!(
            call_line("audio", "completed", 3725),
            "Voice call · 1 h 2 min"
        );
        assert_eq!(call_line("audio", "completed", 3600), "Voice call · 1 h");
        assert_eq!(call_line("audio", "busy", 0), "Voice call · busy");
        assert_eq!(call_line("audio", "failed", 0), "Voice call failed");
        assert_eq!(call_line("video", "cancelled", 0), "Video call cancelled");
        assert_eq!(call_line("audio", "missed", 0), "Missed voice call");
        assert_eq!(call_line("video", "declined", 0), "Declined video call");
        assert_eq!(call_line("audio", "cancelled", 0), "Voice call cancelled");
        assert_eq!(
            group_call_line("audio", "started", 0),
            "Group voice call started"
        );
        assert_eq!(
            group_call_line("video", "completed", 720),
            "Group video call · 12 min"
        );
        assert_eq!(
            group_call_line("audio", "missed", 0),
            "Missed group voice call"
        );
        assert_eq!(
            group_call_line("video", "cancelled", 0),
            "Group video call cancelled"
        );
    }

    #[test]
    fn transcribe_signals() {
        let ok = json!({"kind":"transcribe","from":"acct1:ab12cd34","state":"request","section":"s-1","requester":"acct1:ab12cd34"});
        assert!(signal_ok(&ok));
        for state in TRANSCRIBE_STATES.iter().filter(|s| **s != "cap") {
            assert!(signal_ok(
                &json!({"kind":"transcribe","from":"a:1","to":"b:2","state":state,"section":"x"})
            ));
        }
        // Unknown state, missing section, text riding along, odd ids: dropped.
        let bad = [
            json!({"kind":"transcribe","from":"a:1","state":"start","section":"x"}),
            json!({"kind":"transcribe","from":"a:1","state":"allow"}),
            json!({"kind":"transcribe","from":"a:1","state":"allow","section":"x","text":"hello"}),
            json!({"kind":"transcribe","from":"a:1","state":"allow","section":"x y"}),
            json!({"kind":"transcribe","from":"a:1","state":"allow","section":"x".repeat(65)}),
            json!({"kind":"transcribe","state":"allow","section":"x"}),
            json!({"kind":"transcript","from":"a:1"}),
        ];
        for b in &bad {
            assert!(!signal_ok(b), "{b}");
        }
        // Capabilities: a level (and power), no section needed; never on other states.
        assert!(signal_ok(
            &json!({"kind":"transcribe","from":"a:1","state":"cap","level":4,"power":2})
        ));
        assert!(signal_ok(
            &json!({"kind":"transcribe","from":"a:1","state":"cap","level":0})
        ));
        for b in [
            json!({"kind":"transcribe","from":"a:1","state":"cap"}),
            json!({"kind":"transcribe","from":"a:1","state":"cap","level":5}),
            json!({"kind":"transcribe","from":"a:1","state":"cap","level":2,"power":3}),
            json!({"kind":"transcribe","from":"a:1","state":"cap","level":"4"}),
            json!({"kind":"transcribe","from":"a:1","state":"allow","section":"x","level":4}),
            json!({"kind":"transcribe","from":"a:1","state":"cap","level":2,"model":"x"}),
        ] {
            assert!(!signal_ok(&b), "{b}");
        }
        // Other kinds keep their fields as before.
        assert!(signal_ok(
            &json!({"kind":"media","from":"a:1","muted":true,"camera":false})
        ));
    }

    #[test]
    fn transcripts() {
        let line =
            |speaker: &str, at: u64, text: &str| json!({"speaker":speaker,"at":at,"text":text});
        let t = json!({"call":"c1","media":"audio","sections":[
            {"started_at":1764400000000u64,"seconds":42,"lines":[line("acct1",0,"Hallo Lena"),line("acct2",3,"Hi!")]},
            {"started_at":1764400100000u64,"seconds":5,"lines":[]},
        ]});
        assert!(call_transcript_ok(&t));
        assert_eq!(call_transcript_line(1), "Call transcript");
        assert_eq!(call_transcript_line(2), "Call transcript");
        type Change = Box<dyn Fn(&mut Value)>;
        let broken: Vec<Change> = vec![
            Box::new(|v| v["sections"] = json!([])),
            Box::new(|v| v["summary"] = json!("AI summary")),
            Box::new(|v| v["sections"][0]["lines"][0]["audio"] = json!("…")),
            Box::new(|v| v["media"] = json!("screen")),
            Box::new(|v| {
                v["sections"][0]["lines"][0]["text"] =
                    json!("x".repeat(MAX_TRANSCRIPT_LINE_CHARS + 1))
            }),
            Box::new(|v| {
                v["sections"] = json!((0..=MAX_TRANSCRIPT_SECTIONS)
                    .map(|_| json!({"started_at":1,"seconds":1,"lines":[]}))
                    .collect::<Vec<_>>())
            }),
        ];
        for change in broken {
            let mut bad = t.clone();
            change(&mut bad);
            assert!(!call_transcript_ok(&bad), "{bad}");
        }
        // Too much text: the newest lines go and the transcript says so.
        let long: Vec<Value> = (0..100)
            .map(|i| line("acct1", i, &"y".repeat(1500)))
            .collect();
        let big = json!({"call":"c1","media":"video","sections":[{"started_at":1,"seconds":100,"lines":long}]});
        assert!(!call_transcript_ok(&big));
        let fitted = fit_call_transcript(big, GUEST_TRANSCRIPT_BYTES);
        assert!(call_transcript_ok(&fitted));
        assert_eq!(fitted["truncated"], true);
        assert_eq!(fitted["sections"][0]["lines"].as_array().unwrap().len(), 6);
        assert_eq!(fit_call_transcript(t.clone(), MAX_TRANSCRIPT_BYTES), t);
        let mut rough = t.clone();
        rough["rough"] = json!(true);
        assert!(call_transcript_ok(&rough));
        rough["rough"] = json!("yes");
        assert!(!call_transcript_ok(&rough));
    }

    #[test]
    fn summaries() {
        let ok = json!({"call":"c1","bullets":["Workshop Saturday at ten.","Omar brings the cord."],"model":"apple"});
        assert!(call_summary_ok(&ok));
        let mut again = ok.clone();
        again["again"] = json!(true);
        again["model"] = json!("browser");
        assert!(call_summary_ok(&again));
        type Change = Box<dyn Fn(&mut Value)>;
        let broken: Vec<Change> = vec![
            Box::new(|v| v["bullets"] = json!([])),
            Box::new(|v| v["bullets"] = json!(["  "])),
            Box::new(|v| v["bullets"] = json!([1])),
            Box::new(|v| v["bullets"] = json!(vec!["x"; MAX_SUMMARY_BULLETS + 1])),
            Box::new(|v| v["bullets"][0] = json!("x".repeat(MAX_SUMMARY_BULLET_CHARS + 1))),
            Box::new(|v| v["model"] = json!("cloud")),
            Box::new(|v| v["call"] = json!("c 1")),
            Box::new(|v| v["transcript"] = json!("…")),
            Box::new(|v| v["again"] = json!("yes")),
        ];
        for change in broken {
            let mut bad = ok.clone();
            change(&mut bad);
            assert!(!call_summary_ok(&bad), "{bad}");
        }
    }
}
