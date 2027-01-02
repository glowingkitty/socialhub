//! Communities (docs/specs/community-spaces-and-membership.md): joining and admin actions, the
//! channel maintenance a member's device does for the community (adding admitted members, the
//! epoch cutover for History from join date), and the end-to-end encrypted history handover.
//!
//! Handover: the new member's device publishes a one-time X-Wing key, signed with its account
//! key and bound to the grant, its device and the policy version. A member device that holds the
//! history verifies that key, then seals to it, signed by itself: the archive keys of the epochs
//! the server permits and the original sender-signed records of the permitted messages it still
//! keeps. The new member verifies every record against its sender and decrypts it with the
//! handed key, so a holder can leave records out but cannot forge or alter one. For History from
//! join date the server permits only epochs that began after the admission (the cutover makes
//! one), so no handed key opens anything earlier.
use crate::{array, canonical, decode_json, purpose, text, uid, verify_packet, Client, Transport};
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};

/// Largest sealed handover plaintext; the newest records that fit are handed over.
/// Base64 and the record list in the context add about a third, under the server's 8 MiB cap.
const MAX_HANDOVER_PLAIN: usize = 4 * 1024 * 1024;
/// Handovers one maintenance pass serves at most.
const SERVE_PER_PASS: usize = 5;

fn handover_context(grant: &Value, holder: &Value, records: &Value, epochs: &Value) -> Value {
    json!({"purpose":"community-history-handover","grant_id":grant["id"],
        "conversation_id":grant["conversation_id"],"account_id":grant["account_id"],
        "destination_device_id":grant["destination_device_id"],"policy":grant["policy"],
        "policy_version":grant["policy_version"],"admitted_at":grant["admitted_at"],
        "before_sequence":grant["before_sequence"],"holder_id":holder,
        "record_ids":records,"epoch_ids":epochs})
}

/// `at` is an RFC 3339 time at or after `floor` (both from the server's clock).
fn not_before(at: &Value, floor: &str) -> bool {
    let parse = |v: &str| chrono::DateTime::parse_from_rfc3339(v).ok();
    match (at.as_str().and_then(parse), parse(floor)) {
        (Some(at), Some(floor)) => at >= floor,
        _ => false,
    }
}

fn key_message(grant: &Value, account: &Value, device: &str, public_key: &str) -> Value {
    json!({"purpose":"community-history-key","grant_id":grant["id"],
        "conversation_id":grant["conversation_id"],"account_id":account,
        "destination_device_id":device,"policy_version":grant["policy_version"],
        "public_key":public_key})
}

impl<T: Transport> Client<T> {
    // ---- membership and admin actions --------------------------------------------------------

    /// Start a community; you are its owner and first member. Optionally linked to a Space.
    pub fn community_create(&mut self, title: &str, space_id: Option<&str>) -> Result<String> {
        ensure!(!self.is_anonymous(), "account_required");
        let id = uid();
        let mut body = json!({"id":id,"title":title});
        if let Some(space) = space_id {
            body["space_id"] = json!(space);
        }
        self.post_json("/communities", body)?;
        Ok(id)
    }
    pub fn create_community_with_general(
        &mut self,
        details: &Value,
        photo: Option<(&[u8], &[u8])>,
        evidence: Option<&Value>,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        let id = text(&details["id"])?;
        let title = self.check_group_name(text(&details["title"])?)?;
        let mut body = details.clone();
        body["title"] = json!(title);
        self.post_json("/communities", body)?;

        // The community id is randomly generated. Derive a stable, different UUID for
        // General so retries after an incomplete MLS startup reuse the same channel.
        let digest = Sha256::digest(format!("socialhub-community-general-v1:{id}").as_bytes());
        let mut bytes = [0; 16];
        bytes.copy_from_slice(&digest[..16]);
        let channel = uuid::Builder::from_random_bytes(bytes)
            .into_uuid()
            .to_string();
        if self.state["outbox"]["chat_id"].as_str() == Some(channel.as_str()) {
            self.retry_outbox()?;
        }
        let chats = self.chat_list()?;
        let existing = array(&chats["chats"])?.iter().any(|chat| {
            chat["id"] == channel
                && chat["community_id"] == id
                && chat["sequence"].as_u64().unwrap_or(0) > 0
        });
        if existing {
            // A response or the photo upload can be lost after the first MLS commit.
            if photo.is_some() && self.group_info(&channel)?["photo"] != true {
                self.group_set_photo_checked(&channel, photo, evidence)?;
            }
        } else {
            self.create_community_general(id, &channel, photo, evidence)?;
        }
        Ok(json!({"id":id,"channel_id":channel}))
    }

    /// The community as anyone sees it, with your membership or request.
    pub fn community(&mut self, id: &str) -> Result<Value> {
        self.get(&format!("/communities/{id}"))
    }
    /// Join: `{state: "member"}` at once in an open community, else `{state: "pending",
    /// request_id}`. `409 community_full` when it is full; a member gets `member` even then.
    pub fn community_join(&mut self, id: &str, answers: &[String]) -> Result<Value> {
        self.community_join_with_review(id, answers, None)
    }

    pub fn community_join_with_review(
        &mut self,
        id: &str,
        answers: &[String],
        version: Option<i64>,
    ) -> Result<Value> {
        self.post_json(
            &format!("/communities/{id}/join"),
            json!({"answers":answers,"cloud_review_version":version}),
        )
    }

    pub fn community_review_policy(&mut self, id: &str, policy: &Value) -> Result<Value> {
        self.call(
            "PUT",
            &format!("/communities/{id}/moderation"),
            Some(policy.clone()),
            BTreeMap::new(),
        )
    }

    pub fn acknowledge_community_review(&mut self, id: &str, version: i64) -> Result<Value> {
        self.post_json(
            &format!("/communities/{id}/moderation/acknowledge"),
            json!({"version":version}),
        )
    }

    pub(crate) fn review_community_message(
        &mut self,
        chat: &str,
        info: &Value,
        body: &Value,
        packet: &Value,
    ) -> Result<Option<Value>> {
        let policy = &info["community_moderation"];
        if policy["tier"] != "cloud_review" {
            return Ok(None);
        }
        ensure!(
            policy["acknowledged"] == true,
            "409: community_cloud_acknowledgment_required"
        );
        ensure!(
            policy["cloud_available"] == true,
            "503: community_cloud_unavailable"
        );
        let text_context = body["media"]
            .as_array()
            .is_none_or(|media| media.iter().all(|item| item["kind"] == "image"));
        let text = if text_context
            && policy["scope"] == "images_and_text"
            && [
                "sticker",
                "system",
                "call",
                "call_summary",
                "call_transcript",
                "message_summary",
                "attachment",
            ]
            .iter()
            .all(|key| body[*key].is_null())
        {
            if body["control"]["kind"] == "edit" {
                body["control"]["text"].as_str()
            } else if body["control"].is_null() {
                body["text"].as_str()
            } else {
                None
            }
            .filter(|value| !value.trim().is_empty())
        } else {
            None
        };
        let mut images = Vec::new();
        if let Some(media) = body["media"].as_array() {
            for item in media.iter().filter(|item| item["kind"] == "image") {
                let manifest = &item["file"];
                ensure!(
                    manifest["size"]
                        .as_u64()
                        .is_some_and(|size| size <= 8_000_000),
                    "invalid_community_cloud_image"
                );
                let mut bytes = Vec::new();
                self.download_media(
                    manifest,
                    &mut |chunk| {
                        bytes.extend_from_slice(chunk);
                        Ok(())
                    },
                    &mut crate::media::NoCache,
                )?;
                let reader =
                    image::ImageReader::new(std::io::Cursor::new(&bytes)).with_guessed_format()?;
                ensure!(
                    matches!(
                        reader.format(),
                        Some(
                            image::ImageFormat::Jpeg
                                | image::ImageFormat::Png
                                | image::ImageFormat::WebP
                        )
                    ),
                    "invalid_community_cloud_image"
                );
                let (w, h) = reader.into_dimensions()?;
                ensure!(w.max(h) <= 2560, "invalid_community_cloud_image");
                let reduced = image::load_from_memory(&bytes)?
                    .thumbnail(1280, 1280)
                    .to_rgba8();
                let mut flat = image::RgbaImage::from_pixel(
                    reduced.width(),
                    reduced.height(),
                    image::Rgba([127, 127, 127, 255]),
                );
                image::imageops::overlay(&mut flat, &reduced, 0, 0);
                let mut jpeg = Vec::new();
                image::codecs::jpeg::JpegEncoder::new_with_quality(&mut jpeg, 83)
                    .encode_image(&image::DynamicImage::ImageRgba8(flat).to_rgb8())?;
                images.push(STANDARD.encode(jpeg));
            }
        }
        let response = self.post_json(&format!("/chats/{chat}/community-cloud-check"), json!({
            "version":policy["version"],"packet_digest":crate::digest(packet)?,"text":text,"images":images
        }))?;
        ensure!(
            response["receipt"].is_string(),
            "invalid_community_review_receipt"
        );
        Ok(Some(response["receipt"].clone()))
    }
    pub fn community_leave(&mut self, id: &str) -> Result<Value> {
        self.post_json(&format!("/communities/{id}/leave"), json!({}))
    }
    /// Privacy: hide this membership from the public listing and your profile.
    pub fn community_set_hidden(&mut self, id: &str, hidden: bool) -> Result<Value> {
        self.call(
            "PUT",
            &format!("/communities/{id}/membership"),
            Some(json!({"hidden":hidden})),
            BTreeMap::new(),
        )
    }
    /// Admins: `join_mode` (`open`, `approval`), up to five questions, and `history_policy`
    /// (`full`, `from_join`, `none`).
    pub fn community_settings(
        &mut self,
        id: &str,
        join_mode: &str,
        questions: &[String],
        history_policy: &str,
    ) -> Result<Value> {
        self.call(
            "PUT",
            &format!("/communities/{id}/settings"),
            Some(json!({"join_mode":join_mode,"questions":questions,"history_policy":history_policy})),
            BTreeMap::new(),
        )
    }
    pub fn community_members(&mut self, id: &str) -> Result<Value> {
        self.get(&format!("/communities/{id}/members"))
    }
    pub fn community_requests(&mut self, id: &str) -> Result<Value> {
        self.get(&format!("/communities/{id}/join-requests"))
    }
    pub fn community_approve(&mut self, id: &str, request: &str) -> Result<Value> {
        self.post_json(
            &format!("/communities/{id}/join-requests/{request}/approve"),
            json!({}),
        )
    }
    pub fn community_decline(&mut self, id: &str, request: &str) -> Result<Value> {
        self.post_json(
            &format!("/communities/{id}/join-requests/{request}/decline"),
            json!({}),
        )
    }
    /// Admins remove someone (or ban them: no rejoining until unbanned). Each channel commits
    /// their MLS removal with a fresh epoch before anything new is sent in it.
    pub fn community_remove(&mut self, id: &str, account: &str, ban: bool) -> Result<Value> {
        self.post_json(
            &format!("/communities/{id}/members/{account}/remove"),
            json!({"ban":ban}),
        )
    }
    pub fn community_unban(&mut self, id: &str, account: &str) -> Result<Value> {
        self.post_json(
            &format!("/communities/{id}/members/{account}/unban"),
            json!({}),
        )
    }
    pub fn community_set_role(&mut self, id: &str, account: &str, admin: bool) -> Result<Value> {
        self.call(
            "PUT",
            &format!("/communities/{id}/members/{account}/role"),
            Some(json!({"role":if admin {"admin"} else {"member"}})),
            BTreeMap::new(),
        )
    }
    /// Your memberships (hidden ones too) and requests.
    pub fn my_communities(&mut self) -> Result<Value> {
        self.get("/me/communities")
    }
    /// What someone's profile shows: the memberships they did not hide.
    pub fn person_communities(&mut self, account: &str) -> Result<Value> {
        self.get(&format!("/people/{account}/communities"))
    }

    // ---- channel maintenance -----------------------------------------------------------------

    /// History from join date: someone was admitted since this channel's epoch began, so a fresh
    /// epoch comes first (the server takes no message until then).
    pub(crate) fn community_cutover(&mut self, chat: &str, info: &Value) -> Result<bool> {
        if info["epoch_cutover"] != true || self.state["groups"][chat].is_null() {
            return Ok(false);
        }
        let record = self.current_record(chat, info).ok().flatten();
        match self.group_commit(
            chat,
            info,
            &[],
            None,
            None,
            &info["members"],
            record.as_ref(),
            None,
        ) {
            Ok(_) => Ok(true),
            // Another member's device was quicker.
            Err(e) if e.to_string().starts_with("409") => {
                self.sync_chat(chat)?;
                Ok(true)
            }
            Err(e) => Err(e),
        }
    }

    /// Add everyone the community admitted who isn't in this channel yet (any member's device;
    /// the server allows exactly these adds). Someone without a key package is added later.
    pub(crate) fn process_community_adds(&mut self, chat: &str) -> Result<usize> {
        let info = self.get(&format!("/chats/{chat}"))?;
        let waiting = info["community_adds"]
            .as_array()
            .cloned()
            .unwrap_or_default();
        if waiting.is_empty() || self.state["groups"][chat].is_null() {
            return Ok(0);
        }
        let mut added = 0;
        for person in waiting {
            let joiner = text(&person["id"])?.to_owned();
            if self
                .post_json(
                    &format!("/chats/{chat}/community-adds/{joiner}/lease"),
                    json!({"device_id":self.device_id}),
                )
                .is_err()
            {
                continue;
            }
            let info = self.get(&format!("/chats/{chat}"))?;
            if array(&info["members"])?
                .iter()
                .any(|m| m["id"] == joiner.as_str())
            {
                continue;
            }
            if self.community_cutover(chat, &info)? {
                continue;
            }
            let present = self.roster(chat)?;
            let adapter = info["adapter"].as_str().unwrap_or(&self.adapter).to_owned();
            let mut adds = vec![];
            for device in self.devices_of(&joiner, &adapter, &BTreeSet::new())? {
                if present.contains(&format!("{joiner}:{device}")) {
                    continue;
                }
                if let Ok(add) = self.claim(chat, &joiner, &device) {
                    adds.push(add);
                }
            }
            if adds.is_empty() {
                continue;
            }
            let pinned = self.pin(&person)?;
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
                None,
            ) {
                Ok(_) => added += 1,
                Err(e) if e.to_string().starts_with("409") || e.to_string().starts_with("403") => {
                    self.sync_chat(chat)?;
                }
                Err(e) => return Err(e),
            }
        }
        Ok(added)
    }

    /// Community channels keep each message's sender-signed packet beside the history, so this
    /// device can hand verifiable records to a new member later.
    pub(crate) fn keep_community_record(
        &mut self,
        chat: &str,
        packet: &Value,
        sequence: &Value,
        created_at: &Value,
    ) {
        if self.state["community_chats"][chat].is_null() {
            return;
        }
        let Some(id) = packet["message"]["message_id"].as_str() else {
            return;
        };
        self.state["community_records"][chat][id] = json!({"packet":packet,
            "sequence":sequence,"created_at":created_at});
    }

    /// Note which chats are community channels (from `GET /chats/{id}`), and drop kept records
    /// whose message is no longer in this device's history (deleted, cleared or expired).
    pub(crate) fn note_community_chat(&mut self, chat: &str, info: &Value) -> bool {
        if !info["community_id"].is_string() {
            return false;
        }
        let changed = self.state["community_chats"][chat] != info["community_id"];
        if changed {
            self.state["community_chats"][chat] = info["community_id"].clone();
        }
        if self.state["community_records"][chat]
            .as_object()
            .is_none_or(|records| records.is_empty())
        {
            return changed;
        }
        let kept: BTreeSet<String> = self.state["history"][chat]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|m| m["id"].as_str().map(str::to_owned))
            .collect();
        if let Some(records) = self.state["community_records"][chat].as_object_mut() {
            let original = records.len();
            records.retain(|id, _| kept.contains(id));
            return changed || records.len() != original;
        }
        changed
    }

    // ---- history handover --------------------------------------------------------------------

    /// The new member's device: publish a one-time key for each open handover addressed to it,
    /// import sealed ones, and acknowledge what the previous call imported (the platform has
    /// committed it durably since). Returns `{keys, imported, acknowledged}`.
    pub fn community_history_sync(&mut self) -> Result<Value> {
        if self.is_anonymous() || self.account.is_null() {
            return Ok(json!({"keys":0,"imported":0,"acknowledged":0}));
        }
        let mut acknowledged = 0;
        let pending: Vec<String> = self.state["community_history_acks"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|v| v.as_str().map(str::to_owned))
            .collect();
        for gid in &pending {
            self.post_json(&format!("/communities/history/{gid}/ack"), json!({}))?;
            acknowledged += 1;
        }
        if !pending.is_empty() {
            self.state["community_history_acks"] = json!([]);
            self.persist()?;
        }
        let inbox = self.get("/communities/history")?;
        let (mut keys, mut imported) = (0, 0);
        for g in array(&inbox["grants"])?.clone() {
            let gid = text(&g["id"])?.to_owned();
            if g["needs_key"] == true {
                let (private, public) = socialhub_crypto::pq::xwing_keypair()?;
                let public = STANDARD.encode(public);
                // The key is in the journal before the server learns about it.
                self.state["community_history"][&gid] =
                    json!({"private_key":STANDARD.encode(&*private),"public_key":public});
                self.persist()?;
                let packet = self.packet(
                    key_message(&g, &self.account["id"], &self.device_id, &public),
                    false,
                )?;
                self.call(
                    "PUT",
                    &format!("/communities/history/{gid}/key"),
                    Some(json!({"packet":packet})),
                    BTreeMap::new(),
                )?;
                keys += 1;
            } else if g["state"] == "sealed" {
                // One handover that can't be opened here never holds up the others.
                imported += self.community_history_import(&gid).unwrap_or(0);
            }
        }
        Ok(json!({"keys":keys,"imported":imported,"acknowledged":acknowledged}))
    }

    /// Open, check and keep one sealed handover. Returns how many messages were added.
    fn community_history_import(&mut self, gid: &str) -> Result<usize> {
        let mine = self.state["community_history"][gid].clone();
        // A key this device no longer has (reinstalled): the handover can't be opened here.
        let Some(private) = mine["private_key"].as_str() else {
            return Ok(0);
        };
        let h = self.get(&format!("/communities/history/{gid}"))?;
        let g = &h["grant"];
        let key_packet = &g["destination_key"];
        ensure!(
            key_packet["message"]
                == key_message(
                    g,
                    &self.account["id"],
                    &self.device_id,
                    text(&mine["public_key"])?
                )
                && g["account_id"] == self.account["id"],
            "invalid_handover"
        );
        let holder = self.pin(&h["holder"])?;
        let chat = text(&g["conversation_id"])?.to_owned();
        let context = handover_context(g, &holder["id"], &g["record_ids"], &g["epoch_ids"]);
        let private = STANDARD.decode(private).context("invalid_handover")?;
        let key = socialhub_crypto::pq::grant_open(
            &private,
            &h["sealed"]["grant"],
            &socialhub_crypto::canonical(&context)?,
        )?;
        let plain = socialhub_crypto::open_bytes(&key, &h["sealed"]["envelope"], &context)?;
        let payload: Value = serde_json::from_slice(&plain).context("invalid_handover")?;
        verify_packet(&holder, &payload)?;
        let p = &payload["message"];
        ensure!(
            p["purpose"] == "community-history-payload" && p["context"] == context,
            "invalid_handover"
        );
        let named: BTreeSet<&str> = array(&g["record_ids"])?
            .iter()
            .filter_map(Value::as_str)
            .collect();
        let epochs: BTreeSet<&str> = array(&g["epoch_ids"])?
            .iter()
            .filter_map(Value::as_str)
            .collect();
        let before = g["before_sequence"].as_u64().context("invalid_handover")?;
        let from_join = g["policy"] == "from_join";
        let admitted = text(&g["admitted_at"])?.to_owned();
        let mut added = 0;
        let mut senders: BTreeMap<String, Option<Value>> = BTreeMap::new();
        for record in array(&p["records"])? {
            let packet = &record["packet"];
            let m = &packet["message"];
            let id = text(&m["message_id"])?;
            let sequence = record["sequence"].as_u64().context("invalid_handover")?;
            let epoch = text(&m["epoch_id"])?;
            if !named.contains(id)
                || !epochs.contains(epoch)
                || sequence >= before
                || m["kind"] != "application"
                || m["conversation_id"] != chat.as_str()
            {
                continue;
            }
            if from_join && !not_before(&record["created_at"], &admitted) {
                continue;
            }
            // The sender's identity comes from the directory (pinned like any chat sender),
            // never from the holder, who could otherwise sign records in someone else's name.
            let sender_id = text(&m["sender_id"])?.to_owned();
            if !senders.contains_key(&sender_id) {
                let found = self.person(&sender_id).ok();
                senders.insert(sender_id.clone(), found);
            }
            let Some(sender) = senders[&sender_id].clone() else {
                continue;
            };
            if verify_packet(&sender, packet).is_err() {
                continue;
            }
            let Some(archive_key) = p["epochs"].get(epoch) else {
                continue;
            };
            let context = purpose(
                "chat-archive-message",
                json!({"conversation_id":chat,"message_id":id,"epoch_id":epoch,"sender_id":m["sender_id"]}),
            );
            let Ok(opened) = crate::crypto(
                json!({"key":archive_key,"envelope":m["archive"],"context":context}),
                "open",
            ) else {
                continue;
            };
            // Another member hands this over: only what the sender's signed packet commits to.
            let body = decode_json(&opened["plaintext"])
                .ok()
                .filter(|b| crate::franking::matches(b, &m["commitment"], &chat, &m["sender_id"]))
                .unwrap_or_else(crate::copies::notice);
            self.remember_message(
                &chat,
                json!({"id":id,"sequence":sequence,"sender":sender["username"],
                "sender_id":sender["id"],"sender_device_id":m["sender_device_id"],
                "created_at":record["created_at"],"body":body,"handover":true}),
            )?;
            added += 1;
        }
        if let Some(all) = self.state["community_history"].as_object_mut() {
            all.remove(gid);
        }
        let mut acks = self.state["community_history_acks"]
            .as_array()
            .cloned()
            .unwrap_or_default();
        acks.push(json!(gid));
        self.state["community_history_acks"] = json!(acks);
        self.persist()?;
        Ok(added)
    }

    /// A member device that holds history: serve open handovers in its channels. Returns
    /// `{served}`. Safe to call often; each handover is leased to one device at a time and taken
    /// over by another if this one goes away.
    pub fn community_history_serve(&mut self) -> Result<Value> {
        if self.is_anonymous() || self.account.is_null() {
            return Ok(json!({"served":0}));
        }
        let mut served = 0;
        for _ in 0..SERVE_PER_PASS * 2 {
            let r = self.post_json("/communities/history/lease", json!({}))?;
            if r["grant"].is_null() {
                if r["retry"] == true {
                    continue;
                }
                break;
            }
            // A handover this device can't serve stays leased until the lease ends; another
            // holder takes it then.
            if self.serve_handover(&r).is_ok() {
                served += 1;
            }
            if served >= SERVE_PER_PASS {
                break;
            }
        }
        Ok(json!({"served":served}))
    }

    fn serve_handover(&mut self, r: &Value) -> Result<()> {
        let g = &r["grant"];
        let gid = text(&g["id"])?.to_owned();
        let chat = text(&g["conversation_id"])?.to_owned();
        let destination = self.pin(&r["destination"])?;
        ensure!(destination["id"] == g["account_id"], "invalid_handover");
        let key_packet = &g["destination_key"];
        verify_packet(&destination, key_packet)?;
        let public_key = text(&key_packet["message"]["public_key"])?.to_owned();
        ensure!(
            key_packet["message"]
                == key_message(
                    g,
                    &g["account_id"],
                    text(&g["destination_device_id"])?,
                    &public_key
                ),
            "invalid_handover"
        );
        let epochs_allowed: BTreeSet<String> = array(&r["epochs"])?
            .iter()
            .filter_map(|v| v.as_str().map(str::to_owned))
            .collect();
        let in_history: BTreeSet<String> = self.state["history"][&chat]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|m| m["id"].as_str().map(str::to_owned))
            .collect();
        // Newest first (the server's order), so the most recent history fits.
        let mut records = vec![];
        let mut keys = serde_json::Map::new();
        let mut size = 0usize;
        for meta in array(&r["records"])? {
            let id = text(&meta["id"])?;
            let kept = self.state["community_records"][&chat][id].clone();
            if kept.is_null() || !in_history.contains(id) {
                continue;
            }
            let epoch = text(&kept["packet"]["message"]["epoch_id"])?.to_owned();
            if !epochs_allowed.contains(&epoch) {
                continue;
            }
            if !keys.contains_key(&epoch) {
                let Ok(key) = self.archive_key(&chat, &epoch) else {
                    continue;
                };
                keys.insert(epoch.clone(), key);
            }
            let record = json!({"packet":kept["packet"],
                "sequence":meta["sequence"],"created_at":meta["created_at"],"expires_at":meta["expires_at"]});
            size += canonical(&record)?.len();
            if size > MAX_HANDOVER_PLAIN {
                break;
            }
            records.push(record);
        }
        records.reverse();
        let record_ids: Vec<Value> = records
            .iter()
            .map(|r| r["packet"]["message"]["message_id"].clone())
            .collect();
        let used: BTreeSet<&str> = records
            .iter()
            .filter_map(|r| r["packet"]["message"]["epoch_id"].as_str())
            .collect();
        keys.retain(|epoch, _| used.contains(epoch.as_str()));
        let epoch_ids: Vec<Value> = keys.keys().map(|k| json!(k)).collect();
        let context = handover_context(
            g,
            &self.account["id"],
            &json!(record_ids),
            &json!(epoch_ids),
        );
        let payload = self.packet(
            json!({"purpose":"community-history-payload","context":context,"epochs":keys,"records":records}),
            false,
        )?;
        let key = socialhub_crypto::stream::random_bytes::<32>();
        let envelope =
            socialhub_crypto::seal_bytes(&key, &serde_json::to_vec(&payload)?, &context)?;
        let public = STANDARD.decode(&public_key).context("invalid_handover")?;
        let grant = socialhub_crypto::pq::grant_seal(
            &public,
            &key,
            &socialhub_crypto::canonical(&context)?,
        )?;
        self.post_json(
            &format!("/communities/history/{gid}/seal"),
            json!({"record_ids":record_ids,"epoch_ids":epoch_ids,"sealed":{"grant":grant,"envelope":envelope}}),
        )?;
        Ok(())
    }
}
