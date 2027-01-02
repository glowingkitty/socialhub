//! The public People directory and message requests (docs/specs/message-requests.md).
//!
//! A message request is a short first message (text only, 1–500 characters) to someone the
//! sender hasn't met. It is sealed (HPKE, `grant_wrap`) to the recipient's receiving key and a
//! copy to the sender's own, both with the request's ids as context and padded to 256-byte
//! steps; the server stores the ciphertext only. Accepting opens an ordinary end-to-end
//! encrypted 1:1 chat whose first message is the request text ([`Client::request_chat_message`]);
//! it does not connect the two people.
use crate::{decoded, encoded, purpose, text, uid, Client, Transport};
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

const BLOCK: usize = 256;
/// Longest first message (characters).
pub const TEXT_CHARS: usize = 500;

fn context(request_id: &str, sender: &Value, recipient: &Value) -> Value {
    purpose(
        "message-request",
        json!({"v":1,"request_id":request_id,"sender_id":sender,"recipient_id":recipient}),
    )
}

/// The trimmed first message, or an error for empty, too long or control characters.
pub fn checked_text(text: &str) -> Result<String> {
    let text = text.trim();
    ensure!(!text.is_empty(), "message_request_empty");
    ensure!(
        text.chars().count() <= TEXT_CHARS,
        "message_request_too_long"
    );
    ensure!(
        !text
            .chars()
            .any(|c| c.is_control() && c != '\n' && c != '\t'),
        "message_request_invalid"
    );
    Ok(text.to_owned())
}
/// The sealed plaintext: `{"v":1,"text","pad"}`, padded to whole blocks.
pub fn plaintext(text: &str) -> Result<Vec<u8>> {
    plaintext_with(text, &Value::Null)
}
/// A request that replies to a profile picture carries its reference (`{owner, picture}`).
pub fn plaintext_with(text: &str, picture_reply: &Value) -> Result<Vec<u8>> {
    padded(content(text, picture_reply)?)
}
/// What a request says, without key and padding: what its commitment covers.
fn content(text: &str, picture_reply: &Value) -> Result<Value> {
    let text = checked_text(text)?;
    let mut body = json!({"v":1,"text":text});
    if !picture_reply.is_null() {
        let r = crate::profile_pictures::picture_reference(
            picture_reply["owner"].as_str().unwrap_or(""),
            picture_reply["picture"].as_str().unwrap_or(""),
        )
        .context("invalid_picture_reply")?;
        body["picture_reply"] = r;
    }
    Ok(body)
}
/// The plaintext with its franking key (`crate::franking`), and the commitment for the server.
fn franked_plaintext(
    text: &str,
    picture_reply: &Value,
    request_id: &str,
    sender: &str,
) -> Result<(Vec<u8>, String)> {
    let (body, commitment) =
        crate::franking::seal(&content(text, picture_reply)?, request_id, sender)?;
    Ok((padded(body)?, commitment))
}
/// What the commitment covers, from an opened plaintext, with the key.
fn opened_body(plain: &[u8]) -> Value {
    let mut body: Value = serde_json::from_slice(plain).unwrap_or_default();
    if let Some(fields) = body.as_object_mut() {
        fields.remove("pad");
    }
    body
}
fn padded(mut body: Value) -> Result<Vec<u8>> {
    body["pad"] = json!("");
    let size = serde_json::to_vec(&body)?.len();
    let padded = size.div_ceil(BLOCK).max(1) * BLOCK;
    body["pad"] = json!(" ".repeat(padded - size));
    Ok(serde_json::to_vec(&body)?)
}
/// The profile picture an opened request replies to (null for none).
pub fn parse_picture(plain: &[u8]) -> Value {
    let v: Value = serde_json::from_slice(plain).unwrap_or_default();
    let r = &v["picture_reply"];
    crate::profile_pictures::picture_reference(
        r["owner"].as_str().unwrap_or(""),
        r["picture"].as_str().unwrap_or(""),
    )
    .unwrap_or(Value::Null)
}
/// The text of an opened request.
pub fn parse(plain: &[u8]) -> Result<String> {
    let v: Value = serde_json::from_slice(plain).context("invalid_message_request")?;
    ensure!(v["v"] == 1, "invalid_message_request");
    checked_text(v["text"].as_str().context("invalid_message_request")?)
}

impl<T: Transport> Client<T> {
    /// One page of the public People directory (`near` = `lat,lon` of the viewer's city).
    pub fn directory(&mut self, near: Option<&str>, offset: u64) -> Result<Value> {
        let mut query = BTreeMap::from([("offset".to_owned(), offset.to_string())]);
        if let Some(near) = near.filter(|n| !n.is_empty()) {
            query.insert("near".into(), near.into());
        }
        self.call("GET", "/public/people", None, query)
    }
    pub fn directory_person(&mut self, id: &str) -> Result<Value> {
        let mut person = self.get(&format!("/public/people/{id}"))?;
        // Keys are only needed for sealing; the app gets the public fields.
        if let Some(o) = person.as_object_mut() {
            for key in [
                "receiving_public_key",
                "signing_public_key",
                "auth_public_key",
            ] {
                o.remove(key);
            }
        }
        Ok(person)
    }
    pub fn public_profile(&mut self) -> Result<Value> {
        self.get("/me/public-profile")
    }
    pub fn set_public_profile(&mut self, profile: Value) -> Result<Value> {
        self.call("PUT", "/me/public-profile", Some(profile), BTreeMap::new())
    }
    pub fn discovery_settings(&mut self) -> Result<Value> {
        self.get("/settings/discovery")
    }
    pub fn set_discovery_settings(&mut self, settings: Value) -> Result<Value> {
        self.call(
            "PUT",
            "/settings/discovery",
            Some(settings),
            BTreeMap::new(),
        )
    }

    fn seal_request(&self, person: &Value, plain: &[u8], ctx: &Value) -> Result<Value> {
        self.wrap_for(person, &json!(encoded(plain)), ctx)
    }
    fn open_request(
        &self,
        sealed: &Value,
        ctx: &Value,
        commitment: &Value,
    ) -> Result<(String, Value)> {
        let plain = decoded(&self.open_grant(sealed, ctx)?)?;
        ensure!(
            crate::franking::matches(
                &opened_body(&plain),
                commitment,
                text(&ctx["request_id"])?,
                &ctx["sender_id"],
            ),
            "invalid_message_request"
        );
        Ok((parse(&plain)?, parse_picture(&plain)))
    }
    /// The proof for reporting an incoming request: what it says and its key. None for one from
    /// an older app.
    fn request_evidence(&mut self, request_id: &str) -> Result<Option<Value>> {
        let response = self.get("/message-requests")?;
        let declined = self.query("/message-requests", "declined", "true")?;
        let Some(row) = [&response["incoming"], &declined["incoming"]]
            .into_iter()
            .flat_map(|rows| rows.as_array().into_iter().flatten())
            .find(|row| row["id"] == request_id)
        else {
            return Ok(None);
        };
        let ctx = context(request_id, &row["sender"]["id"], &self.account["id"]);
        let body = opened_body(&decoded(&self.open_grant(&row["message"], &ctx)?)?);
        let key = &body[crate::franking::FIELD]["key"];
        Ok(key
            .is_string()
            .then(|| json!({"key":key,"body":crate::franking::without_key(&body)})))
    }
    /// Report a chat message or a message request with everything this device can prove about it;
    /// what it can't prove goes along as before, unverified (docs/specs/report-evidence.md).
    pub fn report_message(
        &mut self,
        kind: &str,
        id: &str,
        reason: &str,
        note: &str,
        mut evidence: Value,
    ) -> Result<Value> {
        if kind == "message" {
            if let Some(chat) = evidence["chat_id"].as_str().map(str::to_owned) {
                // A notice has no text to send along: that the copies differ is the report.
                let differs = self.state["history"][&chat].as_array().is_some_and(|rows| {
                    rows.iter()
                        .any(|row| row["id"] == id && crate::copies::is_notice(&row["body"]))
                });
                if differs {
                    evidence["copies_differ"] = json!(true);
                }
                let proof = crate::franking::report_evidence(&self.state["history"][&chat], id);
                if !proof.is_empty() {
                    evidence["messages"] = json!(proof);
                }
            }
        } else if let Some(proof) = self.request_evidence(id)? {
            evidence["request"] = proof;
        }
        self.report(kind, id, reason, note, evidence)
    }

    /// Send a first message to someone from the directory. Returns `{"id","state"}`; sending
    /// again returns the same request.
    pub fn send_message_request(&mut self, recipient_id: &str, message: &str) -> Result<Value> {
        self.send_message_request_with(recipient_id, message, &Value::Null)
    }

    /// A message request that replies to a profile picture (`picture_reply`: `{owner, picture}`).
    pub fn send_message_request_with(
        &mut self,
        recipient_id: &str,
        message: &str,
        picture_reply: &Value,
    ) -> Result<Value> {
        self.send_message_request_introduced(recipient_id, message, picture_reply, false)
    }

    /// The same with `introduce`: the sender's private name and picture travel along, sealed to
    /// the recipient (`crate::request_intro`). The apps ask for it once their screens say so.
    pub fn send_message_request_introduced(
        &mut self,
        recipient_id: &str,
        message: &str,
        picture_reply: &Value,
        introduce: bool,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "signup_required");
        // Lockdown (docs/specs/lockdown.md LD-24): a request shows its sender's username. Every
        // sender reads the encrypted setting first; a refusal sends nothing.
        ensure!(!self.lockdown_certain()?, "lockdown_message_request");
        let peer = self.get(&format!("/public/people/{recipient_id}"))?;
        ensure!(peer["id"] == recipient_id, "unavailable");
        ensure!(peer["message_requests"] != false, "message_requests_off");
        ensure!(peer["receiving_public_key"].is_string(), "unavailable");
        let id = uid();
        let ctx = context(&id, &self.account["id"], &peer["id"]);
        let (plain, commitment) =
            franked_plaintext(message, picture_reply, &id, text(&self.account["id"])?)?;
        let sealed = self.seal_request(&peer, &plain, &ctx)?;
        let copy = self.seal_request(&self.account.clone(), &plain, &ctx)?;
        let mut body = json!({"id":id,"recipient_id":recipient_id,"message":sealed,"sender_copy":copy,"commitment":commitment});
        if introduce {
            body["intro"] = self.seal_request_intro(&id, &peer)?;
        }
        self.post_json("/message-requests", body)
    }

    /// Requests with their text opened on this device: `{"incoming":[…],"outgoing":[…]}`;
    /// `declined` lists only the declined incoming ones. Accepted requests are remembered for
    /// their chat's first message.
    pub fn message_requests(&mut self, declined: bool) -> Result<Value> {
        let response = if declined {
            self.query("/message-requests", "declined", "true")?
        } else {
            self.get("/message-requests")?
        };
        let me = self.account["id"].clone();
        let mut incoming = vec![];
        let mut outgoing = vec![];
        let mut remembered = false;
        for (rows, is_incoming) in [
            (&response["incoming"], true),
            (&response["outgoing"], false),
        ] {
            for row in rows.as_array().into_iter().flatten() {
                let id = text(&row["id"])?;
                let person = if is_incoming {
                    &row["sender"]
                } else {
                    &row["recipient"]
                };
                let (sender, recipient) = if is_incoming {
                    (&person["id"], &me)
                } else {
                    (&me, &person["id"])
                };
                let sealed = if is_incoming {
                    &row["message"]
                } else {
                    &row["sender_copy"]
                };
                let ctx = context(id, sender, recipient);
                let (opened, picture) = match self.open_request(sealed, &ctx, &row["commitment"]) {
                    Ok((text, picture)) => (Some(text), picture),
                    Err(_) => (None, Value::Null),
                };
                let view = json!({
                    "id": id, "state": row["state"], "chat_id": row["chat_id"],
                    "created_at": row["created_at"], "text": opened, "unreadable": opened.is_none(),
                    "picture_reply": picture, "intro": row["intro"] == true,
                    "person": {"id": person["id"], "username": person["username"], "name": person["name"],
                               "city": person["city"], "photo_version": person["photo_version"]},
                });
                if row["state"] == "accepted" && row["chat_id"].is_string() && opened.is_some() {
                    let sender_name = if is_incoming {
                        person["username"].clone()
                    } else {
                        self.account["username"].clone()
                    };
                    remembered |= self.remember_request_chat(
                        text(&row["chat_id"])?,
                        json!({"request_id":id,"sender_id":sender,"sender":sender_name,
                               "text":opened,"created_at":row["created_at"],"picture_reply":picture}),
                    );
                }
                if is_incoming {
                    incoming.push(view);
                } else {
                    outgoing.push(view);
                }
            }
        }
        if remembered {
            self.persist()?;
        }
        Ok(json!({"incoming": incoming, "outgoing": outgoing}))
    }
    fn remember_request_chat(&mut self, chat_id: &str, entry: Value) -> bool {
        if !self.state["request_chats"].is_object() {
            self.state["request_chats"] = json!({});
        }
        if self.state["request_chats"][chat_id] == entry {
            return false;
        }
        self.state["request_chats"][chat_id] = entry;
        true
    }
    /// Whether this device already knows if `chat_id` came from a message request.
    pub fn request_chat_known(&self, chat_id: &str) -> bool {
        !self.state["request_chats"][chat_id].is_null()
    }
    /// The first message of a chat that a message request opened, in the shape of the chat
    /// history (`id`, `sequence` 0, `sender`, `sender_id`, `created_at`, `body.text`).
    pub fn request_chat_message(&self, chat_id: &str) -> Option<Value> {
        let r = &self.state["request_chats"][chat_id];
        let text = r["text"].as_str()?;
        Some(json!({
            "id": format!("request-{}", r["request_id"].as_str()?), "sequence": 0,
            "sender": r["sender"], "sender_id": r["sender_id"], "created_at": r["created_at"],
            "body": {"text": text, "message_request": true, "picture_reply": r["picture_reply"]},
        }))
    }

    /// Accept: the request becomes accepted, a 1:1 chat with the sender opens (its first message
    /// is the request) and is linked to the request. Retrying after a failure finishes the steps
    /// that are missing. Returns `{"chat_id"}`.
    pub fn accept_message_request(&mut self, request_id: &str) -> Result<Value> {
        let list = self.message_requests(false)?;
        let row = list["incoming"]
            .as_array()
            .into_iter()
            .flatten()
            .find(|r| r["id"] == request_id)
            .cloned()
            .context("unavailable")?;
        if let Some(chat) = row["chat_id"].as_str() {
            return Ok(json!({"chat_id": chat}));
        }
        let sender = text(&row["person"]["id"])?.to_owned();
        match row["state"].as_str() {
            Some("pending") => {
                self.post_json(&format!("/message-requests/{request_id}/accept"), json!({}))?;
            }
            Some("accepted") => {}
            _ => bail!("unavailable"),
        }
        let chat_id = self.create_chat(std::slice::from_ref(&sender))?;
        self.call(
            "PUT",
            &format!("/message-requests/{request_id}/chat"),
            Some(json!({"chat_id": chat_id})),
            BTreeMap::new(),
        )?;
        if let Some(text) = row["text"].as_str() {
            self.remember_request_chat(
                &chat_id,
                json!({"request_id":request_id,"sender_id":sender,"sender":row["person"]["username"],
                       "text":text,"created_at":row["created_at"]}),
            );
            self.persist()?;
        }
        Ok(json!({"chat_id": chat_id}))
    }
    /// Silent decline (the sender keeps seeing "pending"), and its undo.
    pub fn decline_message_request(&mut self, request_id: &str) -> Result<Value> {
        self.post_json(
            &format!("/message-requests/{request_id}/decline"),
            json!({}),
        )
    }
    pub fn restore_message_request(&mut self, request_id: &str) -> Result<Value> {
        self.post_json(
            &format!("/message-requests/{request_id}/restore"),
            json!({}),
        )
    }
    /// Server-side block (docs/specs/message-requests.md "Block"); the app also keeps its own
    /// list in the encrypted preferences. It ends a connection between the two like
    /// [`Client::disconnect`]: when the server answers `rotation_required`, the audience keys
    /// rotate here (`audiences` in the result), so later private posts skip the blocked person.
    pub fn block_account(&mut self, account_id: &str) -> Result<Value> {
        let mut result = self.post_json("/blocks", json!({"account_id": account_id}))?;
        if result["rotation_required"] == true {
            result["audiences"] = self.share_audiences()?;
        }
        Ok(result)
    }
    /// Removes the block only; it never reconnects the two.
    pub fn unblock_account(&mut self, account_id: &str) -> Result<Value> {
        self.call(
            "DELETE",
            &format!("/blocks/{account_id}"),
            None,
            BTreeMap::new(),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::crypto;

    #[test]
    fn texts_are_checked_and_padded() {
        assert!(checked_text("   ").is_err());
        assert!(checked_text(&"a".repeat(TEXT_CHARS + 1)).is_err());
        assert!(checked_text("hi\u{0}").is_err());
        assert_eq!(checked_text(" Hello\nthere ").unwrap(), "Hello\nthere");
        let short = plaintext("Hi").unwrap();
        let longer = plaintext(&"x".repeat(150)).unwrap();
        assert_eq!(short.len(), BLOCK);
        assert_eq!(longer.len(), BLOCK);
        assert_eq!(plaintext(&"x".repeat(TEXT_CHARS)).unwrap().len() % BLOCK, 0);
        assert_eq!(parse(&short).unwrap(), "Hi");
    }

    /// Answers `/blocks` with `rotation_required` as given and refuses everything else, so a
    /// follow-up audience rotation shows as a second request.
    struct Blocks(bool, std::sync::Arc<std::sync::Mutex<Vec<String>>>);
    impl crate::Transport for Blocks {
        fn request(&mut self, r: crate::Request) -> Result<crate::Response> {
            self.1
                .lock()
                .unwrap()
                .push(format!("{} {}", r.method, r.path));
            if r.path == "/blocks" {
                return Ok(crate::Response::json(
                    200,
                    json!({"blocked":"bob","disconnected":self.0,"rotation_required":self.0}),
                ));
            }
            bail!("offline")
        }
    }
    #[test]
    fn blocking_a_connection_rotates_audience_keys_like_a_disconnect() {
        let paths = std::sync::Arc::new(std::sync::Mutex::new(vec![]));
        let mut c = crate::Client::new("http://testserver", Blocks(false, paths.clone())).unwrap();
        assert_eq!(c.block_account("bob").unwrap()["rotation_required"], false);
        assert_eq!(*paths.lock().unwrap(), ["POST /blocks"]);

        let paths = std::sync::Arc::new(std::sync::Mutex::new(vec![]));
        let mut c = crate::Client::new("http://testserver", Blocks(true, paths.clone())).unwrap();
        // The rotation follows at once (here it fails offline, so the error surfaces).
        assert!(c.block_account("bob").is_err());
        let seen = paths.lock().unwrap().clone();
        assert_eq!(seen[0], "POST /blocks");
        assert!(seen[1].starts_with("GET /audiences/own"), "{seen:?}");
    }

    #[test]
    fn a_sealed_request_opens_only_with_its_context_and_key() {
        let recipient = crypto(json!({}), "receiving_keypair").unwrap();
        let other = crypto(json!({}), "receiving_keypair").unwrap();
        let ctx = context("r1", &json!("a"), &json!("b"));
        let sealed = crypto(
            json!({"public_key":recipient["public_key"],"key":encoded(plaintext("Hello").unwrap()),"context":ctx}),
            "grant_wrap",
        )
        .unwrap();
        let open = |key: &Value, ctx: &Value| {
            crypto(
                json!({"private_key":key["private_key"],"grant":sealed,"context":ctx}),
                "grant_open",
            )
            .and_then(|k| parse(&decoded(&k["key"])?))
        };
        assert_eq!(open(&recipient, &ctx).unwrap(), "Hello");
        assert!(open(&other, &ctx).is_err());
        assert!(open(&recipient, &context("r2", &json!("a"), &json!("b"))).is_err());
        assert!(!sealed.to_string().contains("Hello"));
    }
}
