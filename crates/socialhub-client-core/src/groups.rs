//! Group chats (docs/specs/group-chats.md), on top of the MLS conversations in `lib.rs`.
//!
//! - Membership: the creator is an admin; admins add, remove and promote. Every add or removal
//!   is one MLS commit with a fresh archive epoch whose keys go only to the members after the
//!   change: someone removed cannot read later messages (no MLS leaf, no archive grant), someone
//!   added cannot read earlier ones (no grant for earlier epochs). Leaving: the server stops
//!   delivery at once and the next remaining member's device commits the removal before it sends.
//! - Name and photo: a record signed by the admin who set it, sealed with the current epoch's
//!   archive key and re-sealed (unchanged) on every epoch change. The server stores ciphertext.
//!   The name is checked once by the guidelines model (`POST /chats/group-name/check`) and the
//!   photo by the image check (`kind: group`) before anything is sealed.
//! - Multi-device: creating or adding a person adds each of their devices that has a key
//!   package; a member's device adds that member's newer devices (`maintain_group`).
//! - System messages (created, added, removed, left, renamed, photo, admin) are ordinary
//!   encrypted messages with a `system` body.
use crate::{
    array, canonical, crypto, decode_json, encoded, number, purpose, text, uid, verify_packet,
    Client, Transport,
};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};

/// Longest group name (the server checks the same).
pub const GROUP_NAME_CHARS: usize = 60;
/// Most members any group may have, you included; the server knows each group's own size
/// (`limits.group_members`, `group_members_by_plan`).
pub const GROUP_MEMBERS: usize = 50;

fn info_context(chat: &str, epoch: &str) -> Value {
    purpose(
        "chat-group-info",
        json!({"conversation_id":chat,"epoch_id":epoch}),
    )
}
fn ids(list: &Value) -> Vec<String> {
    list.as_array()
        .map(|l| {
            l.iter()
                .filter_map(|v| v.as_str().or_else(|| v["id"].as_str()))
                .map(str::to_owned)
                .collect()
        })
        .unwrap_or_default()
}
/// One added device: account, device and its signed key package.
type Add = (String, String, Value);

impl<T: Transport> Client<T> {
    fn me(&self) -> Result<String> {
        Ok(text(&self.account["id"])?.to_owned())
    }

    /// The guideline check of a group name; returns the normalized name.
    pub fn check_group_name(&mut self, name: &str) -> Result<String> {
        ensure!(!self.is_anonymous(), "account_required");
        let name = name.split_whitespace().collect::<Vec<_>>().join(" ");
        ensure!(
            !name.is_empty() && name.chars().count() <= GROUP_NAME_CHARS,
            "invalid_group_name"
        );
        let r = self.post_json("/chats/group-name/check", json!({"name":name}))?;
        Ok(text(&r["name"])?.to_owned())
    }

    /// Devices of `account` with a free key package for `adapter` (the conversation's MLS
    /// adapter) that are not in `present` (`account:device`).
    pub(crate) fn devices_of(
        &mut self,
        account: &str,
        adapter: &str,
        present: &BTreeSet<String>,
    ) -> Result<Vec<String>> {
        let r = self.call(
            "GET",
            &format!("/people/{account}/key-packages"),
            None,
            BTreeMap::from([("adapter".into(), adapter.to_owned())]),
        )?;
        let mut out = BTreeSet::new();
        for p in array(&r["packages"])? {
            let d = text(&p["device_id"])?;
            if !present.contains(&format!("{account}:{d}")) {
                out.insert(d.to_owned());
            }
        }
        Ok(out.into_iter().collect())
    }

    pub(crate) fn claim(&mut self, chat: &str, account: &str, device: &str) -> Result<Add> {
        let r = self.call(
            "POST",
            &format!("/chats/{chat}/key-packages/{account}/claim"),
            None,
            BTreeMap::from([("device_id".into(), device.into())]),
        )?;
        let person = self.pin(&r["account"])?;
        let package = r["package"].clone();
        verify_packet(&person, &package)?;
        ensure!(
            package["message"]["account_id"] == account
                && package["message"]["device_id"] == device,
            "package_identity_mismatch"
        );
        Ok((
            account.into(),
            device.into(),
            package["message"]["key_package"].clone(),
        ))
    }

    /// Claim one key package for each of `account`'s devices not yet in the group.
    fn claim_devices(
        &mut self,
        chat: &str,
        account: &str,
        present: &BTreeSet<String>,
    ) -> Result<Vec<Add>> {
        let mut out = vec![];
        // An older chat may still use the classical suite: its packages come from that pool.
        let adapter = self.get(&format!("/chats/{chat}"))?["adapter"]
            .as_str()
            .unwrap_or(&self.adapter)
            .to_owned();
        for device in self.devices_of(account, &adapter, present)? {
            if device == self.device_id && account == self.me()? {
                continue;
            }
            // A package claimed meanwhile by someone else: that device is added by them.
            if let Ok(add) = self.claim(chat, account, &device) {
                out.push(add);
            }
        }
        Ok(out)
    }

    pub(crate) fn roster(&self, chat: &str) -> Result<BTreeSet<String>> {
        let state = &self.state["groups"][chat];
        ensure!(!state.is_null(), "device_enrollment_pending");
        let r = self.mls("members", Some(state), json!({}))?;
        Ok(array(&r["members"])?
            .iter()
            .filter_map(|m| m["identity"].as_str().map(str::to_owned))
            .collect())
    }

    pub(crate) fn group_record(
        &self,
        chat: &str,
        name: &str,
        photo: &Value,
        version: u64,
        invite: &Value,
    ) -> Result<Value> {
        let mut body = json!({"v":1,"conversation_id":chat,"name":name,"photo":photo,"updated_by":self.account["id"],"version":version});
        // The invite link's token and secret (docs/specs/group-invite-links.md): members only.
        if !invite.is_null() {
            body["invite"] = invite.clone();
        }
        // Read receipts for everyone in the group (receipts.rs): kept from the current record.
        let read = &self.state["group_records"][chat]["record"]["body"]["read_receipts"];
        if read.is_boolean() {
            body["read_receipts"] = read.clone();
        }
        Ok(json!({"body":body,"signature":self.sign(&body,false)?}))
    }

    pub(crate) fn seal_record(
        &self,
        chat: &str,
        key: &Value,
        epoch: &str,
        record: &Value,
    ) -> Result<Value> {
        let envelope = crypto(
            json!({"key":key,"plaintext":encoded(canonical(record)?),"context":info_context(chat,epoch)}),
            "seal",
        )?;
        Ok(json!({"epoch_id":epoch,"envelope":envelope}))
    }

    /// The group's signed name/photo record from `GET /chats/{id}`, opened and verified; `None`
    /// before one exists. A record signed by a current member who is not an admin is refused
    /// (a member may only re-seal an admin's record, never write their own).
    pub(crate) fn current_record(&mut self, chat: &str, info: &Value) -> Result<Option<Value>> {
        let sealed = &info["info"];
        if sealed.is_null() {
            return Ok(None);
        }
        let digest = crate::digest(&json!({"sealed":sealed,"admins":info["admins"]}))?;
        let cached = &self.state["group_records"][chat];
        if cached["digest"] == digest.as_str() {
            return Ok(Some(cached["record"].clone()));
        }
        let epoch = text(&sealed["epoch_id"])?.to_owned();
        let key = self.archive_key(chat, &epoch)?;
        let opened = crypto(
            json!({"key":key,"envelope":sealed["envelope"],"context":info_context(chat,&epoch)}),
            "open",
        )?;
        let record = decode_json(&opened["plaintext"])?;
        let body = &record["body"];
        ensure!(
            body["v"] == 1 && body["conversation_id"] == chat,
            "wrong_group_info"
        );
        let author_id = text(&body["updated_by"])?.to_owned();
        let admins = ids(&info["admins"]);
        let member = array(&info["members"])?
            .iter()
            .find(|m| m["id"] == author_id.as_str())
            .cloned();
        ensure!(
            member.is_none() || admins.contains(&author_id),
            "group_info_not_by_admin"
        );
        let author = match member {
            Some(m) => self.pin(&m)?,
            None => self.person(&author_id)?,
        };
        verify_packet(
            &author,
            &json!({"message":body,"signature":record["signature"]}),
        )?;
        self.state["group_records"][chat] = json!({"digest":digest,"record":record});
        Ok(Some(record))
    }

    /// One commit: add `adds` or remove every device of `remove`, with a fresh archive epoch
    /// for `members` (after the change) and the group record re-sealed for it; then one
    /// welcome per added device. `flag` is the server's `add_member`/`remove_member`.
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn group_commit(
        &mut self,
        chat: &str,
        info: &Value,
        adds: &[Add],
        remove: Option<&str>,
        flag: Option<(&str, &str)>,
        members: &Value,
        record: Option<&Value>,
        join_request: Option<&str>,
    ) -> Result<Value> {
        ensure!(
            self.state["outbox"].is_null(),
            "pending_outbox_requires_retry"
        );
        // `info` names the epoch and position this commit goes on top of, and the server accepts
        // it when they are current. The callers ask other things in between (claiming packages takes
        // several round trips), so someone else's commit may be in `info` and not yet in this
        // device's state: the commit would then be built on an older epoch and split the chat for
        // good. Reading up to here first closes that; a commit made after `info` is refused by
        // the server (`stale_chat_sequence`) and dropped below.
        self.sync_chat(chat)?;
        let state = self.state["groups"][chat].clone();
        ensure!(!state.is_null(), "device_enrollment_pending");
        // Another device was quicker with the same person's device.
        let present = self.roster(chat)?;
        ensure!(
            !adds
                .iter()
                .any(|(account, device, _)| present.contains(&format!("{account}:{device}"))),
            "409: stale_chat_sequence"
        );
        let group = if let Some(account) = remove {
            let prefix = format!("{account}:");
            let roster = self.mls("members", Some(&state), json!({}))?;
            let indices: Vec<Value> = array(&roster["members"])?
                .iter()
                .filter(|m| {
                    m["identity"]
                        .as_str()
                        .is_some_and(|s| s.starts_with(&prefix))
                })
                .map(|m| m["index"].clone())
                .collect();
            if indices.is_empty() {
                // Never joined with a device: a fresh epoch is enough.
                self.mls("update", Some(&state), json!({}))?
            } else {
                self.mls("remove", Some(&state), json!({"indices":indices}))?
            }
        } else if adds.is_empty() {
            // A group with only its creator's device (people join later by link): a fresh epoch.
            ensure!(record.is_some(), "invalid_request");
            self.mls("update", Some(&state), json!({}))?
        } else {
            let packages: Vec<Value> = adds.iter().map(|a| a.2.clone()).collect();
            let group = self.mls("add", Some(&state), json!({"key_packages":packages}))?;
            for (account, device, _) in adds {
                let expected = format!("{account}:{device}");
                ensure!(
                    array(&group["members"])?
                        .iter()
                        .any(|m| m["identity"] == expected.as_str()),
                    "package_identity_mismatch"
                );
            }
            group
        };
        let (ep, grants) = self.archive_epoch(chat, &group["state"], &info["epoch_id"], members)?;
        let mut data = json!({"expected_sequence":info["sequence"],"packet":self.chat_message(chat,"commit",&group["message"],None,None,None,None)?,"epoch":ep,"grants":grants});
        if let Some((name, id)) = flag {
            data[name] = json!(id);
        }
        if let Some(request) = join_request {
            data["join_request"] = json!(request);
        }
        if let Some(record) = record {
            let key =
                self.mls("export", Some(&group["state"]), json!({"context":chat}))?["key"].clone();
            data["info"] = self.seal_record(chat, &key, text(&ep["id"])?, record)?;
        }
        let start = number(&info["sequence"])? + 1;
        let mut followup = Value::Null;
        for (i, (account, device, _)) in adds.iter().enumerate().rev() {
            let welcome = self.chat_message(
                chat,
                "welcome",
                &group["welcome"],
                None,
                None,
                Some(account),
                Some(device),
            )?;
            followup = json!({"chat_id":chat,"request":{"expected_sequence":start + i as u64,"packet":welcome},"next_state":group["state"],"followup":followup});
        }
        let followup = (!followup.is_null()).then_some(followup);
        match self.publish_transition(chat, data, group["state"].clone(), followup, None) {
            Ok(r) => Ok(r),
            Err(e) => {
                // A commit the server never accepted (someone else changed the group first):
                // drop it; the live state was not advanced and the caller may try again.
                let refused = e.to_string();
                let not_accepted = refused == "pending_commit_requires_rebuild"
                    || (refused.starts_with('4') && refused.as_bytes().get(3) == Some(&b':'));
                if not_accepted
                    && self.state["outbox"]["request"]["packet"]["message"]["kind"] == "commit"
                {
                    self.state["outbox"] = Value::Null;
                    self.persist()?;
                }
                Err(e)
            }
        }
    }

    pub(crate) fn admin_info(&mut self, chat: &str) -> Result<Value> {
        let info = self.get(&format!("/chats/{chat}"))?;
        ensure!(info["kind"] == "group", "409: not_a_group");
        ensure!(
            ids(&info["admins"]).contains(&self.me()?),
            "403: admin_required"
        );
        Ok(info)
    }

    /// Send a system message (who joined, left, renamed …). They are ordinary encrypted
    /// messages; a failure (a rate limit) does not undo the change itself.
    pub(crate) fn send_system(&mut self, chat: &str, event: Value) -> Result<()> {
        self.send_chat_body(chat, json!({"text":"","system":event}))
            .map(|_| ())
    }

    /// Create a group with `members` (account ids of your connections), a checked `name` and
    /// an optional photo (`thumb` ≈480 px, `large` ≈1280 px, processed on the device). The photo
    /// must already have passed the device's own nudity check; it is registered as two digests
    /// without App Attest proof ("unverified"), see `create_group_checked`.
    pub fn create_group(
        &mut self,
        name: &str,
        members: &[String],
        photo: Option<(&[u8], &[u8])>,
    ) -> Result<String> {
        self.create_group_with_community(name, members, photo, None, None, None)
    }

    /// `create_group` with the App Attest `evidence` of the official Apple apps for the photo
    /// (purpose `socialhub-group-photo-v1`).
    pub fn create_group_checked(
        &mut self,
        name: &str,
        members: &[String],
        photo: Option<(&[u8], &[u8])>,
        evidence: Option<&Value>,
    ) -> Result<String> {
        self.create_group_with_community(name, members, photo, None, evidence, None)
    }

    pub fn create_community_channel(
        &mut self,
        community_id: &str,
        name: &str,
        members: &[String],
    ) -> Result<String> {
        self.create_group_with_community(name, members, None, Some(community_id), None, None)
    }

    pub(crate) fn create_community_general(
        &mut self,
        community_id: &str,
        channel: &str,
        photo: Option<(&[u8], &[u8])>,
        evidence: Option<&Value>,
    ) -> Result<String> {
        self.create_group_with_community(
            "General",
            &[],
            photo,
            Some(community_id),
            evidence,
            Some(channel),
        )
    }

    fn create_group_with_community(
        &mut self,
        name: &str,
        members: &[String],
        photo: Option<(&[u8], &[u8])>,
        community_id: Option<&str>,
        evidence: Option<&Value>,
        requested_id: Option<&str>,
    ) -> Result<String> {
        // A guest starts a small group where the server allows it (Guest and Plus).
        ensure!(
            !self.is_anonymous()
                || (community_id.is_none() && self.my_limits()?["group_members"].is_u64()),
            "account_required"
        );
        ensure!(
            self.state["outbox"].is_null(),
            "pending_outbox_requires_retry"
        );
        let me = self.me()?;
        let people: BTreeSet<String> = members.iter().filter(|m| **m != me).cloned().collect();
        // Empty: a group with only you, people join later by link (owner, 5 Dec 2026).
        ensure!(people.len() < GROUP_MEMBERS, "invalid_group_members");
        let name = self.check_group_name(name)?;
        // The photo is checked before anything exists, so a refused one creates no group.
        let photo_check = match photo {
            Some((thumb, large)) => Some(self.check_group_photo(thumb, large, evidence)?),
            None => None,
        };
        // Hybrid unless a member has no PQ identity yet (an older client).
        let adapter = self.chat_adapter(&people.iter().cloned().collect::<Vec<_>>())?;
        // Every member needs a device to join with before anything is created.
        for id in &people {
            ensure!(
                !self.devices_of(id, &adapter, &BTreeSet::new())?.is_empty(),
                "409: peer_key_package_pending"
            );
        }
        let chat = requested_id.map(str::to_owned).unwrap_or_else(uid);
        let mut request = json!({"id":chat,"adapter":adapter,"members":people,"kind":"group"});
        if let Some(community_id) = community_id {
            request["community_id"] = json!(community_id);
        }
        self.post_json("/chats", request)?;
        self.remember_suite(&chat, &adapter);
        let own = self.mls_with(
            &adapter,
            "new",
            None,
            json!({"identity":format!("{me}:{}",self.device_id)}),
        )?;
        let group = self.mls_with(
            &adapter,
            "create",
            Some(&own["state"]),
            json!({"group_id":chat}),
        )?;
        self.state["groups"][&chat] = group["state"].clone();
        self.state["cursor"][&chat] = json!(0);
        self.persist()?;
        let present = self.roster(&chat)?;
        let mut adds = vec![];
        for id in people.iter().chain(std::iter::once(&me)) {
            adds.extend(self.claim_devices(&chat, id, &present)?);
        }
        ensure!(
            !adds.is_empty() || people.is_empty(),
            "409: peer_key_package_pending"
        );
        let info = self.get(&format!("/chats/{chat}"))?;
        // A new group starts with its creator's read-receipt default (docs/specs/chat-receipts.md).
        let default = self.receipt_settings()[crate::receipts::SETTING]
            .as_bool()
            .unwrap_or(crate::receipts::READ_RECEIPTS_DEFAULT);
        self.state["group_records"][&chat] = json!({"record":{"body":{"read_receipts":default}}});
        let record = self.group_record(&chat, &name, &Value::Null, 1, &Value::Null)?;
        self.state["group_records"][&chat] = Value::Null;
        self.group_commit(
            &chat,
            &info,
            &adds,
            None,
            None,
            &info["members"],
            Some(&record),
            None,
        )?;
        let _ = self.send_system(&chat, json!({"type":"created","name":name}));
        if let (Some((thumb, large)), Some(check)) = (photo, photo_check) {
            let info = self.get(&format!("/chats/{chat}"))?;
            let value = self.upload_group_photo(&chat, thumb, large, &check)?;
            self.put_record(&chat, &info, &name, &value, 2)?;
        }
        Ok(chat)
    }

    /// The group for display: decrypted name, whether it has a photo, members, admins and
    /// whether you are one. Direct chats return `kind: direct` and no name.
    pub fn group_info(&mut self, chat: &str) -> Result<Value> {
        let info = self.get(&format!("/chats/{chat}"))?;
        self.group_view(chat, &info)
    }

    /// `group_info` from a chat's server metadata: `GET /chats/{id}` or a row of
    /// `GET /chats?details=true` (members and admins inline, `join_requests` as a count). The
    /// sealed name/photo record is opened from the journal cache while it is unchanged (digest).
    pub(crate) fn group_view(&mut self, chat: &str, info: &Value) -> Result<Value> {
        let me = self.me()?;
        self.remember_chat_roles(chat, info);
        let record = if info["kind"] == "group" {
            // Unreadable (e.g. this device still joining): shown with the members' names.
            self.current_record(chat, info).ok().flatten()
        } else {
            None
        };
        let body = record.map(|r| r["body"].clone()).unwrap_or(Value::Null);
        let admins = ids(&info["admins"]);
        // Names people gave when they joined through the invite link (end-to-end encrypted
        // system line), for members nobody here is connected with.
        let mut members = info["members"].clone();
        for m in members.as_array_mut().into_iter().flatten() {
            if let Some(id) = m["id"].as_str() {
                let name = self.state["group_names"][chat][id].clone();
                if name.is_string() {
                    m["group_name"] = name;
                }
            }
        }
        Ok(json!({
            "id": chat, "kind": info["kind"], "name": body["name"],
            "community_id": info["community_id"], "community_title": info["community_title"],
            "community_moderation": info["community_moderation"],
            "photo": !body["photo"].is_null(), "photo_ai": body["photo"]["ai"] == true,
            "version": body["version"],
            "members": members, "admins": admins, "owner_id": info["owner_id"],
            "capacity": info["capacity"],
            "invite_link": info["invite_link"],
            // A 1:1 chat started through a profile link: "received" or "sent"
            // (docs/specs/profile-links.md).
            "link": info["link"],
            // A 1:1 chat: whether the other person is marked as met (only then can you call).
            "met": info["met"],
            "join_requests": info["join_requests"].as_array().map_or_else(|| info["join_requests"].as_u64().unwrap_or(0) as usize, Vec::len),
            "admin": admins.contains(&me),
            "live_state": if self.state["groups"][chat].is_null() {"device_enrollment_pending"} else {"ready"},
        }))
    }

    pub(crate) fn record_parts(
        &mut self,
        chat: &str,
        info: &Value,
    ) -> Result<(String, Value, u64)> {
        let record = self
            .current_record(chat, info)?
            .context("group_info_unavailable")?;
        let body = &record["body"];
        Ok((
            text(&body["name"])?.to_owned(),
            body["photo"].clone(),
            number(&body["version"])?,
        ))
    }

    /// A new signed record with `name` and `photo`; the invite link (if any) is kept.
    pub(crate) fn put_record(
        &mut self,
        chat: &str,
        info: &Value,
        name: &str,
        photo: &Value,
        version: u64,
    ) -> Result<()> {
        let invite = self
            .current_record(chat, info)
            .ok()
            .flatten()
            .map(|r| r["body"]["invite"].clone())
            .unwrap_or(Value::Null);
        self.put_record_with(chat, info, name, photo, version, &invite)
    }
    pub(crate) fn put_record_with(
        &mut self,
        chat: &str,
        info: &Value,
        name: &str,
        photo: &Value,
        version: u64,
        invite: &Value,
    ) -> Result<()> {
        let record = self.group_record(chat, name, photo, version, invite)?;
        let epoch = text(&info["epoch_id"])?.to_owned();
        let key = self.archive_key(chat, &epoch)?;
        let sealed = self.seal_record(chat, &key, &epoch, &record)?;
        let objects: Vec<Value> = if photo.is_null() {
            vec![]
        } else {
            vec![
                photo["thumb"]["object_id"].clone(),
                photo["large"]["object_id"].clone(),
            ]
        };
        self.call(
            "PUT",
            &format!("/chats/{chat}/info"),
            Some(
                json!({"expected_version":info["info_version"],"info":sealed,"photo_objects":objects}),
            ),
            BTreeMap::new(),
        )?;
        Ok(())
    }

    /// Rename the group (admins). The new name is checked first.
    /// Read receipts on or off for everyone in the group (admins; docs/specs/chat-receipts.md).
    pub fn group_set_read_receipts(&mut self, chat: &str, on: bool) -> Result<Value> {
        self.maintain_group(chat)?;
        let info = self.admin_info(chat)?;
        let (name, photo, version) = self.record_parts(chat, &info)?;
        self.state["group_records"][chat]["record"]["body"]["read_receipts"] = json!(on);
        self.put_record(chat, &info, &name, &photo, version + 1)?;
        Ok(json!({"id":chat,"read_receipts":on}))
    }

    pub fn group_rename(&mut self, chat: &str, name: &str) -> Result<Value> {
        self.maintain_group(chat)?;
        let info = self.admin_info(chat)?;
        let name = self.check_group_name(name)?;
        let (_, photo, version) = self.record_parts(chat, &info)?;
        self.put_record(chat, &info, &name, &photo, version + 1)?;
        // The invite link's preview shows the new name.
        if !info["invite_link"].is_null() {
            let _ = self.group_link_refresh_preview(chat, None);
        }
        let _ = self.send_system(chat, json!({"type":"renamed","name":name}));
        Ok(json!({"id":chat,"name":name}))
    }

    /// Set (`Some`) or remove (`None`) the group photo (admins). It passes the same image
    /// check as a public profile image, then only the members get its keys.
    /// Set or remove the group photo (admins). A new photo must already have passed the
    /// device's own nudity check; it is registered as two digests without App Attest proof
    /// ("unverified"), see `group_set_photo_checked`.
    pub fn group_set_photo(&mut self, chat: &str, photo: Option<(&[u8], &[u8])>) -> Result<Value> {
        self.group_set_photo_checked(chat, photo, None)
    }

    /// `group_set_photo` with the App Attest `evidence` of the official Apple apps.
    pub fn group_set_photo_checked(
        &mut self,
        chat: &str,
        photo: Option<(&[u8], &[u8])>,
        evidence: Option<&Value>,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        self.maintain_group(chat)?;
        let info = self.admin_info(chat)?;
        let (name, _, version) = self.record_parts(chat, &info)?;
        let value = if let Some((thumb, large)) = photo {
            let check = self.check_group_photo(thumb, large, evidence)?;
            self.upload_group_photo(chat, thumb, large, &check)?
        } else {
            Value::Null
        };
        self.put_record(chat, &info, &name, &value, version + 1)?;
        // The invite link's preview follows (a small photo only; the apps send a smaller one
        // with `group_link_preview` when the thumbnail is larger).
        if !info["invite_link"].is_null() {
            let small = photo
                .map(|(thumb, _)| thumb)
                .filter(|t| t.len() <= crate::group_links::PREVIEW_PHOTO_BYTES);
            if photo.is_none() || small.is_some() {
                let _ = self.group_link_refresh_preview(chat, Some(small));
            }
        }
        let event = if value.is_null() {
            "photo_removed"
        } else {
            "photo"
        };
        let _ = self.send_system(chat, json!({ "type": event }));
        Ok(json!({"id":chat,"photo":!value.is_null()}))
    }

    /// Register a group photo the device checked for nudity (owner decision of 12 Dec 2026):
    /// only the two variants' SHA-256 digests and optional App Attest proof go to the server,
    /// never the picture. Members verify the decrypted bytes against these digests.
    fn check_group_photo(
        &mut self,
        thumb: &[u8],
        large: &[u8],
        evidence: Option<&Value>,
    ) -> Result<Value> {
        let digests: Vec<String> = [thumb, large]
            .iter()
            .map(|bytes| format!("{:x}", <sha2::Sha256 as sha2::Digest>::digest(bytes)))
            .collect();
        self.post_json(
            "/images/private-check",
            json!({"kind":"group","sha256s":digests,"evidence":evidence}),
        )
    }
    /// Encrypt and upload both variants; their keys go only into the sealed record.
    fn upload_group_photo(
        &mut self,
        chat: &str,
        thumb: &[u8],
        large: &[u8],
        check: &Value,
    ) -> Result<Value> {
        let mut manifests = vec![];
        for bytes in [thumb, large] {
            let mut source = crate::media::MemorySource(bytes);
            let m = self.prepare_media(&mut source, "group", Some(chat), None)?;
            self.upload_media(&m, &mut crate::media::MemorySource(bytes))?;
            manifests.push(m);
        }
        Ok(
            json!({"check_id":check["check_id"],"ai":false,"thumb":manifests[0],"large":manifests[1]}),
        )
    }

    /// The group photo's bytes (`thumb` or `large`), verified against the server's check.
    pub fn group_photo(&mut self, chat: &str, size: &str) -> Result<Vec<u8>> {
        let info = self.get(&format!("/chats/{chat}"))?;
        let (_, photo, _) = self.record_parts(chat, &info)?;
        ensure!(!photo.is_null(), "404: group_photo_unavailable");
        let manifest = photo[if size == "thumb" { "thumb" } else { "large" }].clone();
        crate::media::validate_manifest(&manifest)?;
        ensure!(
            manifest["conversation_id"] == chat && manifest["scope"] == "group",
            "invalid_group_photo"
        );
        let check = self.get(&format!("/images/checks/{}", text(&photo["check_id"])?))?;
        ensure!(
            check["ok"] == true
                && check["kind"] == "group"
                && check["sha256s"]
                    .as_array()
                    .context("invalid_check")?
                    .contains(&manifest["sha256"]),
            "group_photo_not_checked"
        );
        let mut out = vec![];
        self.download_media(
            &manifest,
            &mut |b| {
                out.extend_from_slice(b);
                Ok(())
            },
            &mut crate::media::NoCache,
        )?;
        Ok(out)
    }

    /// Add people (admins): each joins with all their devices, in a fresh epoch, so they read
    /// only messages sent from now on.
    pub fn group_add(&mut self, chat: &str, people: &[String]) -> Result<Value> {
        self.maintain_group(chat)?;
        let mut added = vec![];
        for id in people {
            let info = self.admin_info(chat)?;
            let existing = ids(&info["members"]).contains(id);
            let present = self.roster(chat)?;
            let adds = self.claim_devices(chat, id, &present)?;
            ensure!(!adds.is_empty(), "409: peer_key_package_pending");
            let mut members = info["members"].clone();
            if !existing {
                let person = self.person(id)?;
                members
                    .as_array_mut()
                    .context("invalid_record")?
                    .push(person);
            }
            let record = self.current_record(chat, &info)?;
            self.group_commit(
                chat,
                &info,
                &adds,
                None,
                (!existing).then_some(("add_member", id.as_str())),
                &members,
                record.as_ref(),
                None,
            )?;
            if !existing {
                added.push(id.clone());
            }
        }
        if !added.is_empty() {
            let _ = self.send_system(chat, json!({"type":"added","ids":added}));
        }
        Ok(json!({"id":chat,"added":added}))
    }

    /// Remove someone (admins; not the creator). Their devices leave the encrypted group in a
    /// fresh epoch, so they cannot read anything sent afterwards.
    pub fn group_remove(&mut self, chat: &str, account: &str) -> Result<Value> {
        self.maintain_group(chat)?;
        let info = self.admin_info(chat)?;
        ensure!(
            ids(&info["members"]).iter().any(|m| m == account),
            "409: invalid_membership_change"
        );
        let members = json!(array(&info["members"])?
            .iter()
            .filter(|p| p["id"] != account)
            .cloned()
            .collect::<Vec<_>>());
        let record = self.current_record(chat, &info)?;
        self.group_commit(
            chat,
            &info,
            &[],
            Some(account),
            Some(("remove_member", account)),
            &members,
            record.as_ref(),
            None,
        )?;
        let _ = self.send_system(chat, json!({"type":"removed","ids":[account]}));
        Ok(json!({"id":chat,"removed":account}))
    }

    /// Leave a group. You can no longer send or receive in it; the history stays on this
    /// device. Your devices are removed from the encrypted group by the next remaining member.
    pub fn group_leave(&mut self, chat: &str) -> Result<Value> {
        let _ = self.send_system(chat, json!({"type":"left"}));
        self.post_json(&format!("/chats/{chat}/leave"), json!({}))?;
        if let Some(groups) = self.state["groups"].as_object_mut() {
            groups.remove(chat);
        }
        self.persist()?;
        Ok(json!({"id":chat,"left":true}))
    }

    /// Make someone an admin or a member again (admins; the creator stays an admin).
    pub fn group_set_role(&mut self, chat: &str, account: &str, admin: bool) -> Result<Value> {
        let info = self.admin_info(chat)?;
        let role = if admin { "admin" } else { "member" };
        self.call(
            "PUT",
            &format!("/chats/{chat}/members/{account}/role"),
            Some(json!({ "role": role })),
            BTreeMap::new(),
        )?;
        // The name/photo record must stay signed by an admin: re-sign it when its author
        // stops being one.
        if !admin {
            if let Ok(Some(record)) = self.current_record(chat, &info) {
                if record["body"]["updated_by"] == account {
                    let info = self.admin_info(chat)?;
                    let body = &record["body"];
                    let (name, photo) = (text(&body["name"])?.to_owned(), body["photo"].clone());
                    self.put_record(chat, &info, &name, &photo, number(&body["version"])? + 1)?;
                }
            }
        }
        let _ = self.send_system(chat, json!({"type":"admin","ids":[account],"admin":admin}));
        Ok(json!({"id":chat,"account_id":account,"role":role}))
    }

    /// Before sending: commit the removal of everyone who left, so nothing new is encrypted
    /// to their devices.
    pub(crate) fn remove_leavers(&mut self, chat: &str, info: &Value) -> Result<bool> {
        let pending = ids(&info["pending_removals"]);
        if info["kind"] != "group" || pending.is_empty() || self.state["groups"][chat].is_null() {
            return Ok(false);
        }
        for leaver in pending {
            let info = self.get(&format!("/chats/{chat}"))?;
            if !ids(&info["pending_removals"]).contains(&leaver) {
                continue;
            }
            let record = self.current_record(chat, &info).ok().flatten();
            match self.group_commit(
                chat,
                &info,
                &[],
                Some(&leaver),
                Some(("remove_member", leaver.as_str())),
                &info["members"],
                record.as_ref(),
                None,
            ) {
                Ok(_) => {}
                // Another member's device removed them first.
                Err(e) if e.to_string().starts_with("409") || e.to_string().starts_with("403") => {
                    self.sync_chat(chat)?;
                }
                Err(e) => return Err(e),
            }
        }
        Ok(true)
    }

    /// Reconcile devices in an existing chat. In a direct chat either participant can enroll
    /// the other's newly registered devices. Group maintenance also handles membership and info.
    pub fn maintain_group(&mut self, chat: &str) -> Result<Value> {
        self.maintain_group_pages(chat, false)
    }

    pub fn maintain_group_pages(&mut self, chat: &str, single_page: bool) -> Result<Value> {
        if !self.state["outbox"].is_null() {
            self.retry_outbox()?;
        }
        // An MLS membership change needs every preceding commit. If this interactive
        // refresh has more packets to consume, defer membership work to a later refresh.
        if self.sync_chat_pages(chat, single_page)?["has_more"] == true {
            return Ok(json!({"id":chat, "changed":false}));
        }
        let info = self.get(&format!("/chats/{chat}"))?;
        if self.state["groups"][chat].is_null() {
            return Ok(json!({"id":chat,"changed":false}));
        }
        let group = info["kind"] == "group";
        let mut changed = self.remove_leavers(chat, &info)?;
        let me = self.me()?;
        let present = self.roster(chat)?;
        let mut adds = self.claim_devices(chat, &me, &present)?;
        if !group {
            for member in array(&info["members"])? {
                let account = text(&member["id"])?;
                if account != me {
                    adds.extend(self.claim_devices(chat, account, &present)?);
                }
            }
        }
        if !adds.is_empty() {
            let info = self.get(&format!("/chats/{chat}"))?;
            let record = self.current_record(chat, &info).ok().flatten();
            self.group_commit(
                chat,
                &info,
                &adds,
                None,
                None,
                &info["members"],
                record.as_ref(),
                None,
            )?;
            changed = true;
        }
        if !group {
            return Ok(json!({"id":chat,"changed":changed}));
        }
        // People who asked through the invite link (docs/specs/group-invite-links.md).
        let pending_joins = self.get(&format!("/chats/{chat}"))?["join_requests"]
            .as_array()
            .is_some_and(|l| !l.is_empty());
        if pending_joins && self.process_join_requests(chat).unwrap_or(0) > 0 {
            changed = true;
        }
        // Communities: the epoch cutover, admitted members, and history handovers.
        if info["community_id"].is_string() {
            let current = self.get(&format!("/chats/{chat}"))?;
            if self.community_cutover(chat, &current)? {
                changed = true;
            }
            if self.process_community_adds(chat)? > 0 {
                changed = true;
            }
            let _ = self.community_history_serve();
        }
        let info = self.get(&format!("/chats/{chat}"))?;
        if ids(&info["admins"]).contains(&me) {
            if let Ok(Some(record)) = self.current_record(chat, &info) {
                let body = &record["body"];
                let author = text(&body["updated_by"])?.to_owned();
                if !ids(&info["admins"]).contains(&author) {
                    let (name, photo) = (text(&body["name"])?.to_owned(), body["photo"].clone());
                    self.put_record(chat, &info, &name, &photo, number(&body["version"])? + 1)?;
                    changed = true;
                }
            }
        }
        Ok(json!({"id":chat,"changed":changed}))
    }

    /// The new-device side of enrolment, for every chat at once (Marco's watch, 6 Dec 2026:
    /// "your device is still being added" on an account with many chats). A new device can't
    /// add itself; an enrolled device claims one of its key packages per chat. Until now the new
    /// device published one package and replaced it only after joining, so a maintenance pass
    /// over many chats added it to one chat and found no package for the others.
    ///
    /// For each of `chats` this device is not in yet: join from a waiting welcome; then keep
    /// enough free packages on the server (one per chat still waiting, at most
    /// [`ENROL_PACKAGES`] per adapter, within the account's pool) so the next pass of any
    /// enrolled device adds it to all of them. Returns `{joined, pending}` chat ids.
    pub fn enrol_pending(&mut self, chats: &[String]) -> Result<Value> {
        ensure!(!self.account.is_null(), "signed_out");
        let (mut joined, mut pending) = (vec![], vec![]);
        let mut need: BTreeMap<String, usize> = BTreeMap::new();
        for chat in chats {
            if !self.state["groups"][chat.as_str()].is_null() {
                continue;
            }
            // A chat that is gone or refused stays pending; the list refresh drops it.
            let _ = self.sync_chat(chat);
            if !self.state["groups"][chat.as_str()].is_null() {
                joined.push(chat.clone());
                continue;
            }
            pending.push(chat.clone());
            let adapter = self
                .get(&format!("/chats/{chat}"))
                .ok()
                .and_then(|info| info["adapter"].as_str().map(str::to_owned))
                .unwrap_or_else(|| self.adapter.clone());
            *need.entry(adapter).or_default() += 1;
        }
        if !joined.is_empty() {
            self.persist()?;
        }
        let mut published = 0;
        for (adapter, count) in need {
            published += self.top_up_packages(&adapter, count.min(ENROL_PACKAGES))?;
        }
        Ok(json!({"joined":joined,"pending":pending,"published":published}))
    }

    /// Publish packages for `adapter` until this device has `want` unclaimed ones. Stops quietly
    /// when the server keeps no more (classical spares are capped, the account pool is full).
    pub(crate) fn top_up_packages(&mut self, adapter: &str, want: usize) -> Result<usize> {
        let me = self.me()?;
        let listed = self.call(
            "GET",
            &format!("/people/{me}/key-packages"),
            None,
            BTreeMap::from([("adapter".into(), adapter.to_owned())]),
        )?;
        let free = array(&listed["packages"])?
            .iter()
            .filter(|p| p["device_id"] == self.device_id.as_str())
            .count();
        let mut published = 0;
        for _ in free..want {
            match self.publish_package(adapter) {
                Ok(stored) if stored["stored"] != false => published += 1,
                _ => break,
            }
        }
        Ok(published)
    }
}

/// Most free key packages a device keeps per adapter while it waits to be added to chats
/// (the server pool holds 64 per account, shared by all of its devices).
pub const ENROL_PACKAGES: usize = 16;
