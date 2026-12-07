//! Group invite links (docs/specs/group-invite-links.md).
//!
//! Link: `<web>/g/<token>#k=<secret>` (both 32 random bytes, base64url). The server knows only
//! SHA-256(token). The secret is in the URL fragment (never sent to a server) and in the group's
//! signed, sealed name/photo record (`invite: {version, token, key}`), so every member's device
//! has it and anyone removed loses it with the next epoch (an admin resets the link to cut off
//! someone who saw it).
//!
//! - Preview: `{chat, name, photo}` sealed with the secret (`group-link-preview`). Opening a link
//!   shows the group before joining, without a session.
//! - Join: the joiner signs `{request_id, conversation_id, link_version, account_id, proof}`;
//!   `proof` is an AEAD envelope over the joiner's identity made with the secret, so only someone
//!   who holds the link can make it, and the server (which never sees the secret) cannot forge
//!   one. A member's device opens the proof, checks the joiner's key packages against the same
//!   identity and adds them in one MLS commit with a fresh archive epoch: the joiner reads only
//!   what is sent after that.
use crate::{array, crypto, decode_json, encoded, text, uid, verify_packet, Client, Transport};
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};

/// Largest photo in a link preview (bytes, a small JPEG made by the app).
pub const PREVIEW_PHOTO_BYTES: usize = 48 * 1024;

fn preview_context(version: u64) -> Value {
    json!({"purpose":"group-link-preview","version":version})
}
fn intro_context(chat: &str, version: u64, account: &str) -> Value {
    json!({"purpose":"group-link-join-intro","conversation_id":chat,"link_version":version,"account_id":account})
}
fn proof_context(chat: &str, version: u64, account: &str, signing_key: &Value) -> Value {
    json!({"purpose":"group-link-join-proof","conversation_id":chat,"link_version":version,"account_id":account,"signing_public_key":signing_key})
}
/// The link secret from the fragment (base64url) as a key for the crypto ops (base64).
fn link_key(fragment: &str) -> Result<String> {
    let raw = URL_SAFE_NO_PAD
        .decode(fragment.trim_end_matches('='))
        .map_err(|_| anyhow::anyhow!("invalid_group_link"))?;
    ensure!(raw.len() == 32, "invalid_group_link");
    Ok(encoded(raw))
}
fn token_hash(token: &str) -> String {
    format!("{:x}", Sha256::digest(token.as_bytes()))
}
fn random32() -> Result<String> {
    let key = crypto(json!({}), "random_key")?["key"].clone();
    Ok(URL_SAFE_NO_PAD.encode(crate::decoded(&key)?))
}

impl<T: Transport> Client<T> {
    /// The link stored in the group's sealed record (`{version, token, key}`), if any.
    fn record_invite(&mut self, chat: &str, info: &Value) -> Option<Value> {
        let record = self.current_record(chat, info).ok().flatten()?;
        let invite = record["body"]["invite"].clone();
        invite["token"].is_string().then_some(invite)
    }

    fn seal_preview(&self, key: &str, version: u64, preview: &Value) -> Result<Value> {
        crypto(
            json!({"key":link_key(key)?,"plaintext":encoded(crate::canonical(preview)?),"context":preview_context(version)}),
            "seal",
        )
    }

    /// The group's link for its members' screens: `{token, key, version, expires_at, max_joins,
    /// joins, active}`, or `null` without one (or before this device can read the record).
    pub fn group_link(&mut self, chat: &str) -> Result<Value> {
        let info = self.get(&format!("/chats/{chat}"))?;
        ensure!(info["kind"] == "group", "409: not_a_group");
        let meta = info["invite_link"].clone();
        let Some(invite) = self.record_invite(chat, &info) else {
            return Ok(Value::Null);
        };
        if meta.is_null() || meta["version"] != invite["version"] {
            return Ok(Value::Null);
        }
        let mut out = meta;
        out["token"] = invite["token"].clone();
        out["key"] = invite["key"].clone();
        Ok(out)
    }

    /// Create the link, or with `reset` replace it (the old one and its open requests stop
    /// working at once). `photo`: a small JPEG for the preview (≤48 KiB); `None` keeps none.
    /// `expires_in_days` 0 = never, `max_joins` 0 = no limit; `None` keeps the current setting
    /// (a new link: 30 days, no limit). Admins.
    pub fn group_link_create(
        &mut self,
        chat: &str,
        reset: bool,
        photo: Option<&[u8]>,
        expires_in_days: Option<i64>,
        max_joins: Option<i64>,
        approval: Option<bool>,
    ) -> Result<Value> {
        let info = self.admin_info(chat)?;
        let existing = self.record_invite(chat, &info);
        let meta = info["invite_link"].clone();
        if !reset {
            if let Some(invite) = &existing {
                if !meta.is_null() && meta["version"] == invite["version"] {
                    return self.group_link_settings(chat, expires_in_days, max_joins, approval);
                }
            }
        }
        let previous = meta["version"]
            .as_u64()
            .max(existing.as_ref().and_then(|i| i["version"].as_u64()))
            .unwrap_or(0);
        let version = previous + 1;
        let invite = json!({"version":version,"token":random32()?,"key":random32()?});
        let (name, record_photo, record_version) = self.record_parts(chat, &info)?;
        // The secret goes to the members first: a link whose record isn't written yet would let
        // people ask to join while no member's device could check their proof.
        self.put_record_with(
            chat,
            &info,
            &name,
            &record_photo,
            record_version + 1,
            &invite,
        )?;
        let preview = self.preview_value(chat, &name, photo)?;
        let mut body = json!({
            "version": version,
            "token_hash": token_hash(text(&invite["token"])?),
            "preview": self.seal_preview(text(&invite["key"])?, version, &preview)?,
        });
        if let Some(days) = expires_in_days {
            body["expires_in_days"] = json!(days);
        }
        if let Some(max) = max_joins {
            body["max_joins"] = json!(max);
        }
        if let Some(approval) = approval {
            body["approval"] = json!(approval);
        }
        let stored = self.call(
            "PUT",
            &format!("/chats/{chat}/invite-link"),
            Some(body),
            BTreeMap::new(),
        )?;
        let mut out = stored["link"].clone();
        out["token"] = invite["token"].clone();
        out["key"] = invite["key"].clone();
        Ok(out)
    }

    fn preview_value(&self, chat: &str, name: &str, photo: Option<&[u8]>) -> Result<Value> {
        let photo = match photo {
            Some(bytes) => {
                ensure!(
                    !bytes.is_empty() && bytes.len() <= PREVIEW_PHOTO_BYTES,
                    "invalid_preview_photo"
                );
                json!(encoded(bytes))
            }
            None => Value::Null,
        };
        Ok(json!({"v":1,"conversation_id":chat,"name":name,"photo":photo}))
    }

    /// The current preview opened with the link's secret (to change one part of it).
    fn current_preview(&mut self, invite: &Value) -> Result<Value> {
        let token = text(&invite["token"])?.to_owned();
        let key = text(&invite["key"])?.to_owned();
        let r = self.post_json("/group-links/inspect", json!({"token":token}))?;
        let version = r["version"].as_u64().context("invalid_record")?;
        let opened = crypto(
            json!({"key":link_key(&key)?,"envelope":r["preview"],"context":preview_context(version)}),
            "open",
        )?;
        decode_json(&opened["plaintext"])
    }

    /// Change the expiry, the most joins or approval of the current link (same link). Admins.
    pub fn group_link_settings(
        &mut self,
        chat: &str,
        expires_in_days: Option<i64>,
        max_joins: Option<i64>,
        approval: Option<bool>,
    ) -> Result<Value> {
        self.write_preview(chat, None, expires_in_days, max_joins, approval)
    }

    /// After a rename or a new photo: the preview follows (`photo`: `Some(None)` removes it).
    pub fn group_link_refresh_preview(
        &mut self,
        chat: &str,
        photo: Option<Option<&[u8]>>,
    ) -> Result<Value> {
        self.write_preview(chat, photo, None, None, None)
    }

    fn write_preview(
        &mut self,
        chat: &str,
        photo: Option<Option<&[u8]>>,
        expires_in_days: Option<i64>,
        max_joins: Option<i64>,
        approval: Option<bool>,
    ) -> Result<Value> {
        let info = self.admin_info(chat)?;
        let invite = self
            .record_invite(chat, &info)
            .context("404: group_link_unavailable")?;
        ensure!(
            info["invite_link"]["version"] == invite["version"],
            "404: group_link_unavailable"
        );
        let version = invite["version"].as_u64().context("invalid_record")?;
        let (name, _, _) = self.record_parts(chat, &info)?;
        // An expired or used-up link has no readable preview any more: start from the name.
        let old = self.current_preview(&invite).unwrap_or(Value::Null);
        let mut preview = self.preview_value(chat, &name, None)?;
        preview["photo"] = match photo {
            Some(Some(bytes)) => self.preview_value(chat, &name, Some(bytes))?["photo"].clone(),
            Some(None) => Value::Null,
            None => old["photo"].clone(),
        };
        let mut body = json!({
            "version": version,
            "token_hash": token_hash(text(&invite["token"])?),
            "preview": self.seal_preview(text(&invite["key"])?, version, &preview)?,
        });
        if let Some(days) = expires_in_days {
            body["expires_in_days"] = json!(days);
        }
        if let Some(max) = max_joins {
            body["max_joins"] = json!(max);
        }
        if let Some(approval) = approval {
            body["approval"] = json!(approval);
        }
        let stored = self.call(
            "PUT",
            &format!("/chats/{chat}/invite-link"),
            Some(body),
            BTreeMap::new(),
        )?;
        let mut out = stored["link"].clone();
        out["token"] = invite["token"].clone();
        out["key"] = invite["key"].clone();
        Ok(out)
    }

    /// Revoke the link: it stops working at once, then the secret leaves the record. Admins.
    pub fn group_link_revoke(&mut self, chat: &str) -> Result<Value> {
        self.admin_info(chat)?;
        self.call(
            "DELETE",
            &format!("/chats/{chat}/invite-link"),
            None,
            BTreeMap::new(),
        )?;
        let info = self.admin_info(chat)?;
        if self.record_invite(chat, &info).is_some() {
            let (name, photo, version) = self.record_parts(chat, &info)?;
            self.put_record_with(chat, &info, &name, &photo, version + 1, &Value::Null)?;
        }
        Ok(json!({"id":chat,"link":null}))
    }

    /// What a link shows before joining (no session needed): `{chat_id, version, name, photo
    /// (base64 or null), members, expires_at, max_joins, joins, member, pending, full}`. The
    /// preview must open with the link's secret and name the same group the server does.
    pub fn group_link_inspect(&mut self, token: &str, key: &str) -> Result<Value> {
        let r = self.post_json("/group-links/inspect", json!({"token":token}))?;
        let version = r["version"].as_u64().context("invalid_record")?;
        let opened = crypto(
            json!({"key":link_key(key)?,"envelope":r["preview"],"context":preview_context(version)}),
            "open",
        )
        .map_err(|_| anyhow::anyhow!("invalid_group_link"))?;
        let preview = decode_json(&opened["plaintext"])?;
        ensure!(
            preview["v"] == 1 && preview["conversation_id"] == r["chat_id"],
            "invalid_group_link"
        );
        Ok(json!({
            "chat_id": r["chat_id"], "version": version,
            "name": preview["name"], "photo": preview["photo"],
            "members": r["members"], "expires_at": r["expires_at"],
            "max_joins": r["max_joins"], "joins": r["joins"],
            "member": r["member"], "pending": r["pending"], "full": r["full"],
            "approval": r["approval"], "capacity": r["capacity"],
        }))
    }

    /// Ask to join through a link (guests and accounts): `{id, state, chat_id}`. `state` stays
    /// `pending` until a member's device adds this device; `member` if already in the group.
    pub fn group_link_join(&mut self, token: &str, key: &str) -> Result<Value> {
        let preview = self.group_link_inspect(token, key)?;
        let chat = text(&preview["chat_id"])?.to_owned();
        if preview["member"] == true {
            return Ok(json!({"id":null,"state":"member","chat_id":chat}));
        }
        let version = preview["version"].as_u64().context("invalid_record")?;
        let me = text(&self.account["id"])?.to_owned();
        let signing = self.account["signing_public_key"].clone();
        let proof = crypto(
            json!({"key":link_key(key)?,"plaintext":encoded(b"join"),"context":proof_context(&chat,version,&me,&signing)}),
            "seal",
        )?;
        // The name admins see when they approve, readable only with the link's secret.
        let name: String = self
            .own_private_name()
            .unwrap_or_default()
            .trim()
            .chars()
            .take(60)
            .collect();
        let mut message = json!({"v":1,"purpose":"group-link-join","request_id":uid(),"conversation_id":chat,"link_version":version,"account_id":me,"proof":proof});
        if !name.is_empty() {
            message["intro"] = crypto(
                json!({"key":link_key(key)?,"plaintext":encoded(name.as_bytes()),"context":intro_context(&chat,version,&me)}),
                "seal",
            )?;
        }
        let request = self.packet(message, false)?;
        // A device needs a key package before anyone can add it to the encrypted group.
        let _ = self.publish_device();
        let r = self.post_json(
            "/group-links/join",
            json!({"token":token,"request":request}),
        )?;
        if r["id"].is_string() {
            self.state["group_joins"][&chat] =
                json!({"request":r["id"],"name":preview["name"],"announced":false});
            self.persist()?;
        }
        Ok(r)
    }

    /// The open join requests of a group for its admins, checked (signature and proof) and with
    /// the names people gave (`[{id, account_id, name, guest, approved, created_at}]`). Requests
    /// made without this link's secret are refused on the way.
    pub fn group_link_requests(&mut self, chat: &str) -> Result<Value> {
        let info = self.get(&format!("/chats/{chat}"))?;
        let requests = info["join_requests"]
            .as_array()
            .cloned()
            .unwrap_or_default();
        let Some(invite) = self.record_invite(chat, &info) else {
            return Ok(json!([]));
        };
        let key = text(&invite["key"])?.to_owned();
        let version = invite["version"].as_u64().context("invalid_record")?;
        let mut out = vec![];
        for request in requests {
            let id = text(&request["id"])?.to_owned();
            if self
                .check_join_request(chat, &request, &invite, &key)
                .is_err()
            {
                let _ = self.post_json(
                    &format!("/chats/{chat}/join-requests/{id}/refuse"),
                    json!({"reason":"invalid_proof"}),
                );
                continue;
            }
            let account = &request["account"];
            let joiner = text(&account["id"])?;
            let intro = &request["packet"]["message"]["intro"];
            let name = if intro.is_object() {
                crypto(
                    json!({"key":link_key(&key)?,"envelope":intro,"context":intro_context(chat,version,joiner)}),
                    "open",
                )
                .ok()
                .and_then(|o| crate::decoded(&o["plaintext"]).ok())
                .and_then(|b| String::from_utf8(b).ok())
                .unwrap_or_default()
            } else {
                String::new()
            };
            out.push(json!({
                "id": id, "account_id": joiner, "name": name,
                "username": account["username"], "guest": account["anonymous"] == true,
                "approved": request["approved"], "created_at": request["created_at"],
            }));
        }
        Ok(Value::Array(out))
    }

    /// Accept a join request (admins; approval on): this device adds the person right away
    /// unless the group is full (then a member device adds them once there's room).
    pub fn group_link_approve(&mut self, chat: &str, request: &str) -> Result<Value> {
        self.post_json(
            &format!("/chats/{chat}/join-requests/{request}/approve"),
            json!({}),
        )?;
        let added = self.process_join_requests(chat).unwrap_or(0);
        Ok(json!({"id":request,"approved":true,"added":added}))
    }

    /// Decline a join request (admins): the person sees that their request wasn't accepted.
    pub fn group_link_decline(&mut self, chat: &str, request: &str) -> Result<Value> {
        self.post_json(
            &format!("/chats/{chat}/join-requests/{request}/refuse"),
            json!({"reason":"declined"}),
        )
    }

    /// The state of this device's join request: `pending` (with `waiting`: `approval` or
    /// `room`), `member`, `refused`, `declined` or `gone`.
    pub fn group_link_request_state(&mut self, request: &str) -> Result<Value> {
        self.get(&format!("/group-links/requests/{request}"))
    }

    /// Once in the group through a link: say so once ("Anna joined via invite link") with the
    /// private name, so members who don't know this person see who joined.
    pub fn group_link_announce(&mut self, chat: &str) -> Result<Value> {
        let joined = self.state["group_joins"][chat].clone();
        if joined.is_null() || joined["announced"] == true {
            return Ok(json!({"id":chat,"announced":false}));
        }
        ensure!(
            !self.state["groups"][chat].is_null(),
            "device_enrollment_pending"
        );
        let name = self.own_private_name().unwrap_or_default();
        let name: String = name.trim().chars().take(60).collect();
        self.send_system(chat, json!({"type":"joined","via":"link","name":name}))?;
        self.state["group_joins"][chat]["announced"] = json!(true);
        self.persist()?;
        Ok(json!({"id":chat,"announced":true}))
    }

    /// A member's device adds people who asked through the link: it checks each request's
    /// signature and proof against the link secret from the sealed record, then adds the
    /// joiner's devices in one commit (fresh epoch). Requests with a wrong proof are refused.
    /// Returns how many were added.
    pub(crate) fn process_join_requests(&mut self, chat: &str) -> Result<usize> {
        let info = self.get(&format!("/chats/{chat}"))?;
        let requests = info["join_requests"]
            .as_array()
            .cloned()
            .unwrap_or_default();
        if requests.is_empty() || self.state["groups"][chat].is_null() {
            return Ok(0);
        }
        let Some(invite) = self.record_invite(chat, &info) else {
            return Ok(0);
        };
        let key = text(&invite["key"])?.to_owned();
        // Approval on: only requests an admin accepted (the server refuses the rest anyway).
        let approval = info["invite_link"]["approval"] == true;
        let mut added = 0;
        for request in requests {
            if approval && request["approved"] != true {
                continue;
            }
            let id = text(&request["id"])?.to_owned();
            let account = request["account"].clone();
            let joiner = text(&account["id"])?.to_owned();
            if self
                .post_json(
                    &format!("/chats/{chat}/join-requests/{id}/lease"),
                    json!({"device_id":self.device_id}),
                )
                .is_err()
            {
                continue;
            }
            match self.check_join_request(chat, &request, &invite, &key) {
                Ok(()) => {}
                Err(_) => {
                    let _ = self.post_json(
                        &format!("/chats/{chat}/join-requests/{id}/refuse"),
                        json!({"reason":"invalid_proof"}),
                    );
                    continue;
                }
            }
            let info = self.get(&format!("/chats/{chat}"))?;
            if array(&info["members"])?
                .iter()
                .any(|m| m["id"] == joiner.as_str())
            {
                continue;
            }
            let present = self.roster(chat)?;
            let mut adds = vec![];
            let adapter = info["adapter"].as_str().unwrap_or(&self.adapter).to_owned();
            for device in self.devices_of(&joiner, &adapter, &BTreeSet::new())? {
                if present.contains(&format!("{joiner}:{device}")) {
                    continue;
                }
                if let Ok(add) = self.claim(chat, &joiner, &device) {
                    adds.push(add);
                }
            }
            if adds.is_empty() {
                // Their device has no key package yet: a later pass adds them.
                continue;
            }
            // The identity the packages are signed with is the one the proof was made for.
            let pinned = self.pin(&account)?;
            let mut members = info["members"].clone();
            members
                .as_array_mut()
                .context("invalid_record")?
                .push(pinned);
            let record = self.current_record(chat, &info)?;
            match self.group_commit(
                chat,
                &info,
                &adds,
                None,
                Some(("add_member", joiner.as_str())),
                &members,
                record.as_ref(),
                Some(&id),
            ) {
                Ok(_) => added += 1,
                // Another member's device was quicker, or the link was reset meanwhile.
                Err(e) if e.to_string().starts_with("409") || e.to_string().starts_with("403") => {
                    self.sync_chat(chat)?;
                }
                Err(e) => return Err(e),
            }
        }
        Ok(added)
    }

    fn check_join_request(
        &mut self,
        chat: &str,
        request: &Value,
        invite: &Value,
        key: &str,
    ) -> Result<()> {
        let account = &request["account"];
        let packet = &request["packet"];
        let m = &packet["message"];
        verify_packet(account, packet)?;
        let version = invite["version"].as_u64().context("invalid_record")?;
        ensure!(
            m["purpose"] == "group-link-join"
                && m["conversation_id"] == chat
                && m["account_id"] == account["id"]
                && m["link_version"] == version
                && m["request_id"] == request["id"],
            "invalid_join_request"
        );
        let joiner = text(&account["id"])?;
        let opened = crypto(
            json!({"key":link_key(key)?,"envelope":m["proof"],"context":proof_context(chat,version,joiner,&account["signing_public_key"])}),
            "open",
        )?;
        ensure!(
            crate::decoded(&opened["plaintext"])? == b"join",
            "invalid_join_request"
        );
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn link_keys_round_trip_and_reject_wrong_lengths() {
        let key = random32().unwrap();
        assert_eq!(key.len(), 43);
        assert_eq!(
            crate::decoded(&json!(link_key(&key).unwrap()))
                .unwrap()
                .len(),
            32
        );
        assert!(link_key("short").is_err());
        assert!(link_key("not base64 at all!!").is_err());
    }

    #[test]
    fn a_proof_opens_only_with_the_same_secret_and_identity() {
        let key = link_key(&random32().unwrap()).unwrap();
        let other = link_key(&random32().unwrap()).unwrap();
        let ctx = proof_context("chat", 1, "ari", &json!("pk"));
        let proof = crypto(
            json!({"key":key,"plaintext":encoded(b"join"),"context":ctx}),
            "seal",
        )
        .unwrap();
        assert!(crypto(json!({"key":key,"envelope":proof,"context":ctx}), "open").is_ok());
        assert!(crypto(json!({"key":other,"envelope":proof,"context":ctx}), "open").is_err());
        let forged = proof_context("chat", 1, "mallory", &json!("pk"));
        assert!(crypto(json!({"key":key,"envelope":proof,"context":forged}), "open").is_err());
        let reset = proof_context("chat", 2, "ari", &json!("pk"));
        assert!(crypto(json!({"key":key,"envelope":proof,"context":reset}), "open").is_err());
    }

    #[test]
    fn the_server_keeps_only_a_hash_of_the_token() {
        let token = random32().unwrap();
        let hash = token_hash(&token);
        assert_eq!(hash.len(), 64);
        assert!(!hash.contains(&token));
    }
}
