//! Device-owned chat history (docs/specs/chat-history.md), the shared platform-free part:
//!
//! - Relay acknowledgements: `sync_chat` notes each packet it stored (`note_stored`); the
//!   platform calls `flush_relay_acks` only after its own durable journal commit (the web worker's
//!   fenced IndexedDB transaction, the Apple journal file), so an ack never precedes the write.
//! - Deletion floors (`apply_history_floors`): the account's current deletions and clears, applied
//!   before any restore or transfer merges older messages.
//! - Cloud backup: the local backup file (`chat_backup.rs`) uploaded as resumable, digest-checked
//!   chunks; the server publishes it as the current backup only once complete.
//! - Cloud backup media (opt-in): each photo or file is its own blob, sealed with a subkey of the
//!   backup key (STREAM, no base64); which message it belongs to is sealed inside it.
//! - New-device transfer: the new device publishes a signed request with an ephemeral X-Wing key;
//!   the user approves it on one signed-in device, which seals its local journal to that key; only
//!   the requesting device can download it, and the blob is deleted after a durable import.
use crate::{chat_backup::MAX_CHAT_BACKUP_BYTES, text, uid, Client, Request, Transport};
use anyhow::{bail, ensure, Context, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};

/// Pending acknowledgements kept at most (the oldest are dropped: an unacknowledged packet only
/// stays on the server until its ordinary expiry).
const MAX_PENDING_ACKS: usize = 5000;
const ACK_BATCH: usize = 500;
/// Chunk size of uploaded backups and transfers.
pub const HISTORY_CHUNK: usize = 1024 * 1024;
/// Largest transfer plaintext (messages and media manifests; files follow by media sync).
const MAX_TRANSFER_PLAIN: usize = 64 * 1024 * 1024;
/// Largest photo or file in a cloud backup; bigger ones stay on the devices only.
pub const MAX_BACKUP_MEDIA_ITEM: usize = 100 * 1024 * 1024;
const MEDIA_SUBKEY: &str = "chat-backup-media";
const MEDIA_HEADER: usize = 4096;

fn media_context(account: &Value, blob: &str) -> Value {
    json!({"purpose":"chat-backup-media","account_id":account,"blob":blob})
}

/// `prefix ‖ STREAM chunks` of `len(header) u32 BE ‖ header JSON ‖ file`.
fn seal_media(key: &[u8], context: &Value, header: &Value, data: &[u8]) -> Result<Vec<u8>> {
    use socialhub_crypto::stream::{random_bytes, StreamKey, CHUNK_SIZE, PREFIX};
    let header = serde_json::to_vec(header)?;
    ensure!(header.len() <= MEDIA_HEADER, "invalid_backup_media");
    let mut plain = Vec::with_capacity(4 + header.len() + data.len());
    plain.extend_from_slice(&(header.len() as u32).to_be_bytes());
    plain.extend_from_slice(&header);
    plain.extend_from_slice(data);
    let prefix = random_bytes::<PREFIX>();
    let stream = StreamKey::new(key, &prefix, context)?;
    let chunks: Vec<&[u8]> = plain.chunks(CHUNK_SIZE).collect();
    let mut out = prefix.to_vec();
    for (index, chunk) in chunks.iter().enumerate() {
        out.extend(stream.seal(index as u64, index + 1 == chunks.len(), chunk)?);
    }
    Ok(out)
}

fn open_media(key: &[u8], context: &Value, sealed: &[u8]) -> Result<(Value, Vec<u8>)> {
    use socialhub_crypto::stream::{StreamKey, CHUNK_SIZE, PREFIX, TAG};
    ensure!(sealed.len() > PREFIX + TAG, "invalid_backup_media");
    let stream = StreamKey::new(key, &sealed[..PREFIX], context)?;
    let chunks: Vec<&[u8]> = sealed[PREFIX..].chunks(CHUNK_SIZE + TAG).collect();
    let mut plain = Vec::with_capacity(sealed.len());
    for (index, chunk) in chunks.iter().enumerate() {
        let opened = stream
            .open(index as u64, index + 1 == chunks.len(), chunk)
            .map_err(|_| anyhow::anyhow!("invalid_backup_key"))?;
        plain.extend_from_slice(&opened);
    }
    ensure!(plain.len() >= 4, "invalid_backup_media");
    let length = u32::from_be_bytes([plain[0], plain[1], plain[2], plain[3]]) as usize;
    ensure!(
        length <= MEDIA_HEADER && plain.len() >= 4 + length,
        "invalid_backup_media"
    );
    let header: Value =
        serde_json::from_slice(&plain[4..4 + length]).context("invalid_backup_media")?;
    Ok((header, plain[4 + length..].to_vec()))
}

fn sha256_hex(data: &[u8]) -> String {
    Sha256::digest(data)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

/// Six digits both devices show for a transfer, derived from the requester's ephemeral key: a
/// person compares them before approving.
pub fn transfer_code(public_key: &str) -> String {
    let digest = Sha256::digest(public_key.as_bytes());
    let n = u32::from_be_bytes([digest[0], digest[1], digest[2], digest[3]]) % 1_000_000;
    format!("{:03} {:03}", n / 1000, n % 1000)
}

fn transfer_context(account: &Value, transfer: &str, to_device: &Value) -> Value {
    json!({"purpose":"history-transfer","account_id":account,"transfer_id":transfer,"to_device":to_device})
}

impl<T: Transport> Client<T> {
    // ---- relay acknowledgements ------------------------------------------------------------

    /// `sync_chat` stored this packet (or applied it to the MLS state) in `state`; the next
    /// durable commit makes the acknowledgement safe to send.
    pub(crate) fn note_stored(&mut self, message_id: &Value) {
        let Some(id) = message_id.as_str() else {
            return;
        };
        if !self.state["relay_acks"].is_array() {
            self.state["relay_acks"] = json!([]);
        }
        let acks = self.state["relay_acks"].as_array_mut().expect("array");
        if !acks.iter().any(|a| a == id) {
            acks.push(json!(id));
        }
        if acks.len() > MAX_PENDING_ACKS {
            let extra = acks.len() - MAX_PENDING_ACKS;
            acks.drain(..extra);
        }
    }

    pub fn relay_ack_pending(&self) -> bool {
        self.state["relay_acks"]
            .as_array()
            .is_some_and(|a| !a.is_empty())
    }

    /// Send the acknowledgements of packets already in the durable journal. Call only after the
    /// platform committed the journal; a failure keeps them for the next call.
    pub fn flush_relay_acks(&mut self) -> Result<Value> {
        let pending: Vec<Value> = self.state["relay_acks"]
            .as_array()
            .cloned()
            .unwrap_or_default();
        if pending.is_empty() || self.token.is_null() {
            return Ok(json!({"acked": 0}));
        }
        let mut sent = 0;
        let mut result = Ok(());
        for batch in pending.chunks(ACK_BATCH) {
            match self.post_json("/chats/deliveries/ack", json!({"messages": batch})) {
                Ok(_) => sent += batch.len(),
                // A server or session without per-device delivery: nothing to acknowledge.
                Err(e)
                    if e.to_string().starts_with("404:")
                        || e.to_string().contains("device_unknown") =>
                {
                    sent += batch.len()
                }
                Err(e) => {
                    result = Err(e);
                    break;
                }
            }
        }
        let done: BTreeSet<&str> = pending[..sent].iter().filter_map(Value::as_str).collect();
        if let Some(acks) = self.state["relay_acks"].as_array_mut() {
            acks.retain(|a| a.as_str().is_some_and(|a| !done.contains(a)));
        }
        self.persist()?;
        result?;
        Ok(json!({"acked": sent}))
    }

    // ---- deletion floors -------------------------------------------------------------------

    /// Apply the account's current deletions and clears to this device (`{chat: through}`), so an
    /// older backup or transfer can't bring back what was deleted since.
    pub fn apply_history_floors(&mut self) -> Result<usize> {
        let floors = self.get("/me/history-floors")?;
        let mut applied = 0;
        for (chat, through) in floors["floors"].as_object().into_iter().flatten() {
            let through = through.as_u64().context("invalid_history_floors")?;
            if through > self.deleted_through(chat) {
                self.forget_chat_through(chat, through)?;
                applied += 1;
            }
        }
        Ok(applied)
    }

    /// Apply the floors a restore couldn't fetch (offline). Kept pending until they arrive, so
    /// a deleted or cleared chat can't stay back on this device.
    pub(crate) fn apply_pending_history_floors(&mut self) {
        if self.state["history_floors_pending"] != true {
            return;
        }
        if self.apply_history_floors().is_ok() {
            if let Some(state) = self.state.as_object_mut() {
                state.remove("history_floors_pending");
            }
            let _ = self.persist();
        }
    }

    /// Floors before merging older messages; when the server can't answer, the merge goes ahead
    /// and the floors follow at the next sync (`apply_pending_history_floors`).
    fn floors_before_merge(&mut self) -> bool {
        if self.apply_history_floors().is_ok() {
            return true;
        }
        self.state["history_floors_pending"] = json!(true);
        false
    }

    // ---- chunked blobs ---------------------------------------------------------------------

    fn upload_blob(&mut self, purpose: &str, data: &[u8]) -> Result<String> {
        self.upload_blob_as(purpose, &uid(), data, false)
    }

    fn upload_blob_as(
        &mut self,
        purpose: &str,
        id: &str,
        data: &[u8],
        with_media: bool,
    ) -> Result<String> {
        let chunks: Vec<&[u8]> = data.chunks(HISTORY_CHUNK).collect();
        let digests: Vec<String> = chunks.iter().map(|c| sha256_hex(c)).collect();
        let id = id.to_owned();
        let blob = self.post_json(
            "/me/chat-blobs",
            json!({"id": id, "purpose": purpose, "size": data.len(), "chunk_size": HISTORY_CHUNK,
                   "digest": sha256_hex(data), "chunk_digests": digests, "with_media": with_media}),
        )?;
        let received: BTreeSet<u64> = blob["received"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_u64)
            .collect();
        for (index, chunk) in chunks.iter().enumerate() {
            if received.contains(&(index as u64)) {
                continue;
            }
            self.request(Request {
                method: "PUT".into(),
                path: format!("/me/chat-blobs/{id}/chunks/{index}"),
                body: Some(chunk.to_vec()),
                ..Default::default()
            })?;
        }
        Ok(id)
    }

    /// Download a blob described by `blob` (`{id, size, digest, chunk_digests}`), checking every
    /// chunk and the whole against the digests.
    fn download_blob(&mut self, blob: &Value, max: usize) -> Result<Vec<u8>> {
        let id = text(&blob["id"])?.to_owned();
        let size = blob["size"].as_u64().context("invalid_blob")? as usize;
        ensure!(size <= max, "backup_too_large");
        let digests = blob["chunk_digests"].as_array().context("invalid_blob")?;
        let mut data = Vec::with_capacity(size);
        for (index, digest) in digests.iter().enumerate() {
            let response = self.request(Request {
                method: "GET".into(),
                path: format!("/me/chat-blobs/{id}/chunks/{index}"),
                ..Default::default()
            })?;
            ensure!(
                Some(sha256_hex(&response.body).as_str()) == digest.as_str(),
                "history_integrity_failed"
            );
            data.extend_from_slice(&response.body);
            ensure!(data.len() <= size, "history_integrity_failed");
        }
        ensure!(
            data.len() == size && Some(sha256_hex(&data).as_str()) == blob["digest"].as_str(),
            "history_integrity_failed"
        );
        Ok(data)
    }

    // ---- backups ---------------------------------------------------------------------------

    /// The recovery key this device uses for backups. It stays in the encrypted device journal
    /// (so later backups need no typing) and is never sent; the user keeps their own copy.
    pub fn chat_backup_key(&mut self, create: bool) -> Result<Value> {
        if self.state["chat_backup"]["key"].is_string() {
            return Ok(json!({"key": self.state["chat_backup"]["key"], "created": false}));
        }
        ensure!(create, "no_backup_key");
        ensure!(!self.is_anonymous(), "account_required");
        let key = crate::chat_backup::new_chat_backup_key();
        self.state["chat_backup"]["key"] = json!(key);
        self.persist()?;
        Ok(json!({"key": key, "created": true}))
    }

    fn stored_backup_key(&self) -> Result<String> {
        Ok(text(&self.state["chat_backup"]["key"])
            .map_err(|_| anyhow::anyhow!("no_backup_key"))?
            .to_owned())
    }

    /// A local backup file with this device's recovery key, and when it was made (ms).
    pub fn chat_backup_file(&mut self) -> Result<(Vec<u8>, u64)> {
        let key = self.stored_backup_key()?;
        let at = (self.wall_clock)();
        let file = self.export_chat_backup(&key)?;
        self.state["chat_backup"]["export_at"] = json!(at);
        self.persist()?;
        Ok((file, at))
    }

    /// The user saved the last backup file (`chat_backup_file`). Counts as their own copy of
    /// everything before it, so the server's copies may end early for this account.
    pub fn chat_backup_saved(&mut self) -> Result<Value> {
        let created_at = self.state["chat_backup"]["export_at"]
            .as_u64()
            .context("no_backup_file")?;
        self.state["chat_backup"]["local_at"] = json!(created_at);
        self.persist()?;
        self.post_json(
            "/me/chat-backup/local",
            json!({"covered_through": crate::contact_model::iso(created_at)}),
        )
    }

    /// The account's cloud backup (or null), this device's last local backup and the caps.
    pub fn chat_backup_status(&mut self) -> Result<Value> {
        let mut status = self.get("/me/chat-backup")?;
        status["has_key"] = json!(self.state["chat_backup"]["key"].is_string());
        status["local_at"] = self.state["chat_backup"]["local_at"].clone();
        status["cloud_on"] = json!(self.state["chat_backup"]["cloud"] == true);
        Ok(status)
    }

    /// Upload a fresh encrypted backup and make it the current one. The previous backup stays
    /// until this one is complete. `with_media` (absent: as the current backup) includes the
    /// photos and files this device added (`chat_backup_media_put`); a device that added none
    /// keeps the current backup's media.
    pub fn chat_backup_upload(&mut self, with_media: Option<bool>) -> Result<Value> {
        let (file, at) = self.chat_backup_file()?;
        let status = self.get("/me/chat-backup")?;
        let with_media = with_media.unwrap_or(status["backup"]["with_media"] == true);
        let limit = status["limits"][if with_media { "media" } else { "messages" }]
            .as_u64()
            .unwrap_or(u64::MAX);
        if file.len() as u64 > limit {
            bail!("413: history_quota_exceeded");
        }
        let blob = self.upload_blob_as("backup", &uid(), &file, with_media)?;
        let mut publish = json!({"blob_id": blob, "covered_through": crate::contact_model::iso(at),
                                 "with_media": with_media});
        let added: Vec<String> = self.state["chat_backup"]["media"]
            .as_object()
            .into_iter()
            .flatten()
            .filter_map(|(_, item)| item["blob"].as_str().map(str::to_owned))
            .collect();
        if with_media && !added.is_empty() {
            publish["media"] = json!(added);
        }
        let published = self.call("PUT", "/me/chat-backup", Some(publish), BTreeMap::new())?;
        // Media the server no longer has (expired before publishing) is added again next time.
        let dropped: BTreeSet<&str> = published["dropped"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
            .collect();
        if let Some(media) = self.state["chat_backup"]["media"].as_object_mut() {
            media.retain(|_, item| {
                with_media && !item["blob"].as_str().is_some_and(|b| dropped.contains(b))
            });
        }
        self.state["chat_backup"]["cloud"] = json!(true);
        self.state["chat_backup"]["cloud_at"] = json!(at);
        self.persist()?;
        Ok(published)
    }

    /// Whether this message's photo or file may go into a cloud backup: a message this device
    /// keeps, not deleted, not timed or view-limited, with a media item at `index`.
    fn backup_media_eligible(&self, chat: &str, message: &str, index: usize) -> bool {
        let raw = self.state["history"][chat]
            .as_array()
            .into_iter()
            .flatten()
            .find(|m| m["id"] == message);
        let Some(raw) = raw else { return false };
        let body = &raw["body"];
        if !body["expires_in"].is_null() || !body["media_expiry"].is_null() {
            return false;
        }
        let projected = self.local_chat_history(chat);
        let visible = projected
            .as_array()
            .into_iter()
            .flatten()
            .find(|m| m["id"] == message);
        visible.is_some_and(|m| m["deleted"] != true && !m["body"]["media"][index].is_null())
    }

    /// Add one photo or file (decrypted bytes from this device's storage) to the next cloud
    /// backup. Sealed here with a subkey of the backup key; nothing readable leaves the device.
    /// An item already added is not uploaded again.
    pub fn chat_backup_media_put(
        &mut self,
        chat: &str,
        message: &str,
        index: usize,
        data: &[u8],
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        uuid::Uuid::parse_str(chat).context("invalid_backup_media")?;
        ensure!(!data.is_empty(), "invalid_backup_media");
        ensure!(data.len() <= MAX_BACKUP_MEDIA_ITEM, "media_too_large");
        ensure!(
            self.backup_media_eligible(chat, message, index),
            "media_not_backed_up"
        );
        let item = format!("{chat}/{message}/{index}");
        let known = &self.state["chat_backup"]["media"][&item];
        if known["blob"].is_string() && known["plain"] == data.len() {
            return Ok(json!({"blob": known["blob"], "skipped": true}));
        }
        let key = crate::chat_backup::backup_key(&self.stored_backup_key()?)?;
        let key = socialhub_crypto::subkey(&key, MEDIA_SUBKEY)?;
        let id = uid();
        let context = media_context(&self.account["id"], &id);
        let described = self.state["history"][chat]
            .as_array()
            .into_iter()
            .flatten()
            .find(|m| m["id"] == message)
            .map(|m| m["body"]["media"][index].clone())
            .unwrap_or_default();
        let header = json!({"chat": chat, "message": message, "index": index,
                            "kind": described["kind"],
                            // The item's own type (a voice message is audio/mp4); the file
                            // manifest's is only the fallback.
                            "mime": if described["mime"].is_string() { &described["mime"] } else { &described["file"]["mime"] },
                            "filename": described["filename"]});
        let sealed = seal_media(key.as_ref(), &context, &header, data)?;
        self.upload_blob_as("backup-media", &id, &sealed, false)?;
        self.state["chat_backup"]["media"][&item] =
            json!({"blob": id, "size": sealed.len(), "plain": data.len()});
        self.persist()?;
        Ok(json!({"blob": id, "size": sealed.len()}))
    }

    /// The photos and files of the current cloud backup, to fetch after a restore.
    pub fn chat_backup_media_list(&mut self) -> Result<Value> {
        Ok(self.get("/me/chat-backup/media")?["media"].clone())
    }

    /// One photo or file of the cloud backup (`blob` from `chat_backup_media_list`), opened with
    /// the backup key: `{chat, message, index, data}` (base64). Only for a message this device
    /// now has (restored) that may hold backed-up media; anything else is refused.
    pub fn chat_backup_media_get(&mut self, blob: &Value, key: &str) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        let id = text(&blob["id"])?.to_owned();
        let sealed = self.download_blob(blob, MAX_BACKUP_MEDIA_ITEM + MEDIA_HEADER + 64 * 1024)?;
        let root = crate::chat_backup::backup_key(key)?;
        let subkey = socialhub_crypto::subkey(&root, MEDIA_SUBKEY)?;
        let (header, data) = open_media(
            subkey.as_ref(),
            &media_context(&self.account["id"], &id),
            &sealed,
        )?;
        let chat = text(&header["chat"])?;
        let message = text(&header["message"])?;
        let index = header["index"].as_u64().context("invalid_backup_media")? as usize;
        ensure!(
            self.backup_media_eligible(chat, message, index),
            "media_not_backed_up"
        );
        Ok(json!({"chat": chat, "message": message, "index": index,
                  "kind": header["kind"], "mime": header["mime"], "filename": header["filename"],
                  "data": STANDARD.encode(&data)}))
    }

    /// Turn cloud backup off: the server deletes it.
    pub fn chat_backup_cloud_off(&mut self) -> Result<Value> {
        let out = self.call("DELETE", "/me/chat-backup", None, BTreeMap::new())?;
        self.state["chat_backup"]["cloud"] = json!(false);
        if let Some(backup) = self.state["chat_backup"].as_object_mut() {
            backup.remove("media");
        }
        self.persist()?;
        Ok(out)
    }

    /// Restore from a backup file with the user's recovery key. Current deletions are applied
    /// first when the server is reachable. The key is kept for later backups.
    pub fn chat_backup_restore(&mut self, data: &[u8], key: &str) -> Result<Value> {
        let floors = self.floors_before_merge();
        let restored = self.restore_chat_backup(data, key)?;
        if !self.state["chat_backup"]["key"].is_string() {
            self.state["chat_backup"]["key"] = json!(key);
            self.persist()?;
        }
        Ok(json!({"restored": restored, "floors_applied": floors}))
    }

    /// Restore the account's current cloud backup with the user's recovery key.
    pub fn chat_backup_restore_cloud(&mut self, key: &str) -> Result<Value> {
        let status = self.get("/me/chat-backup")?;
        ensure!(status["backup"].is_object(), "no_cloud_backup");
        let data = self.download_blob(&status["backup"], MAX_CHAT_BACKUP_BYTES)?;
        // Online by definition: the floors must arrive before anything merges.
        self.apply_history_floors()?;
        self.chat_backup_restore(&data, key)
    }

    // ---- new-device transfer ---------------------------------------------------------------

    /// On the new device: ask the account's other devices for history. Idempotent while open.
    pub fn history_transfer_request(&mut self) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        if self.state["history_transfer"]["id"].is_string() {
            let status = self.history_transfer_status()?;
            // A declined request can be asked again; an open or finished one is returned.
            if status["status"] != "declined" {
                return Ok(status);
            }
            self.state["history_transfer"] = Value::Null;
        }
        let (private, public) = socialhub_crypto::pq::xwing_keypair()?;
        let id = uid();
        let public = STANDARD.encode(public);
        let platform = if self.device_platform.is_empty() {
            "unknown".to_owned()
        } else {
            self.device_platform.chars().take(24).collect()
        };
        let request = self.packet(
            json!({"purpose":"history-transfer-request","account_id":self.account["id"],"transfer_id":id,
                   "device_id":self.device_id,"platform":platform,"public_key":public,
                   "created_at":crate::contact_model::iso((self.wall_clock)())}),
            false,
        )?;
        self.state["history_transfer"] = json!({"id": id, "private_key": STANDARD.encode(&*private),
            "public_key": public, "request": request, "status": "requested"});
        // The key is in the journal before the server learns about the request.
        self.persist()?;
        self.post_json("/me/history-transfers", json!({"packet": request}))?;
        self.history_transfer_status()
    }

    /// On the new device: this device's own request, `{id, code, status}` (status `none`,
    /// `requested`, `approved`, `declined`, `imported`).
    pub fn history_transfer_status(&mut self) -> Result<Value> {
        let t = self.state["history_transfer"].clone();
        let Some(id) = t["id"].as_str() else {
            return Ok(json!({"status": "none"}));
        };
        let code = transfer_code(text(&t["public_key"])?);
        if t["status"] == "imported" {
            return Ok(
                json!({"id": id, "code": code, "status": "imported", "messages": t["messages"]}),
            );
        }
        let remote = match self.get(&format!("/me/history-transfers/{id}")) {
            Ok(r) => r,
            Err(e) if e.to_string().starts_with("404:") => {
                // Expired or turned down and collected.
                self.state["history_transfer"] = Value::Null;
                self.persist()?;
                return Ok(json!({"status": "expired"}));
            }
            Err(e) => return Err(e),
        };
        Ok(
            json!({"id": id, "code": code, "status": remote["status"], "platform": remote["platform"]}),
        )
    }

    /// On the new device: stop waiting.
    pub fn history_transfer_cancel(&mut self) -> Result<()> {
        if let Some(id) = self.state["history_transfer"]["id"]
            .as_str()
            .map(str::to_owned)
        {
            let _ = self.call(
                "PUT",
                &format!("/me/history-transfers/{id}/decline"),
                None,
                BTreeMap::new(),
            );
        }
        self.state["history_transfer"] = Value::Null;
        self.persist()
    }

    /// On a signed-in device: requests from this account's other devices waiting for approval,
    /// each `{id, platform, code, created_at}`. Requests with an invalid signature are left out.
    pub fn history_transfer_requests(&mut self) -> Result<Value> {
        let list = self.get("/me/history-transfers")?;
        let mut out = vec![];
        for t in list["transfers"].as_array().into_iter().flatten() {
            if t["mine"] == true || t["status"] != "requested" {
                continue;
            }
            if self.verified_request(t).is_err() {
                continue;
            }
            out.push(json!({"id": t["id"], "platform": t["platform"], "created_at": t["created_at"],
                            "code": transfer_code(t["request"]["message"]["public_key"].as_str().unwrap_or(""))}));
        }
        Ok(json!(out))
    }

    fn verified_request(&self, t: &Value) -> Result<Value> {
        let request = &t["request"];
        let m = &request["message"];
        ensure!(
            m["purpose"] == "history-transfer-request"
                && m["account_id"] == self.account["id"]
                && m["transfer_id"] == t["id"]
                && m["device_id"] == t["to_device"]
                && m["device_id"] != self.device_id.as_str(),
            "invalid_transfer"
        );
        crate::verify_packet(&self.account, request)?;
        Ok(request.clone())
    }

    /// On the approving device: seal this device's local history to the requester's key and
    /// hand it over. Works offline-first: the request waits on the server until this runs.
    pub fn history_transfer_approve(&mut self, transfer: &str) -> Result<Value> {
        let t = self.get(&format!("/me/history-transfers/{transfer}"))?;
        ensure!(t["status"] == "requested", "transfer_closed");
        let request = self.verified_request(&t)?;
        let m = &request["message"];
        let public = STANDARD
            .decode(text(&m["public_key"])?)
            .context("invalid_transfer")?;
        let mut chats = serde_json::Map::new();
        for (chat, history) in self.state["history"].as_object().into_iter().flatten() {
            let overrides: serde_json::Map<String, Value> = self.state["media_overrides"]
                .as_object()
                .into_iter()
                .flatten()
                .filter(|(k, _)| k.starts_with(&format!("{chat}/")))
                .map(|(k, v)| (k.clone(), v.clone()))
                .collect();
            chats.insert(
                chat.clone(),
                json!({"messages": history, "overrides": overrides}),
            );
        }
        let plain = serde_json::to_vec(
            &json!({"v": 1, "chats": chats, "deleted_chats": self.state["deleted_chats"]}),
        )?;
        ensure!(plain.len() <= MAX_TRANSFER_PLAIN, "history_too_large");
        let key = socialhub_crypto::stream::random_bytes::<32>();
        let context = transfer_context(&self.account["id"], transfer, &m["device_id"]);
        let sealed = serde_json::to_vec(&socialhub_crypto::seal_bytes(&key, &plain, &context)?)?;
        let grant = socialhub_crypto::pq::grant_seal(
            &public,
            &key,
            &socialhub_crypto::canonical(&context)?,
        )?;
        let blob = self.upload_blob("transfer", &sealed)?;
        let offer = self.packet(
            json!({"purpose":"history-transfer-offer","account_id":self.account["id"],"transfer_id":transfer,
                   "from_device":self.device_id,"to_device":m["device_id"],
                   "request_digest":digest_value(&request)?,"blob_id":blob,"grant":grant,
                   "created_at":crate::contact_model::iso((self.wall_clock)())}),
            false,
        )?;
        self.call(
            "PUT",
            &format!("/me/history-transfers/{transfer}/offer"),
            Some(json!({"packet": offer})),
            BTreeMap::new(),
        )?;
        Ok(json!({"approved": true, "chats": chats.len()}))
    }

    pub fn history_transfer_decline(&mut self, transfer: &str) -> Result<()> {
        self.call(
            "PUT",
            &format!("/me/history-transfers/{transfer}/decline"),
            None,
            BTreeMap::new(),
        )?;
        Ok(())
    }

    /// On the new device: when approved, download, check and merge the history into the local
    /// journal. Nothing already here changes; deleted and cleared messages stay gone. Returns
    /// `{status, messages}`; the platform commits its journal and then calls
    /// `history_transfer_complete`.
    pub fn history_transfer_import(&mut self) -> Result<Value> {
        let status = self.history_transfer_status()?;
        if status["status"] != "approved" {
            return Ok(status);
        }
        let mine = self.state["history_transfer"].clone();
        let id = text(&mine["id"])?.to_owned();
        let t = self.get(&format!("/me/history-transfers/{id}"))?;
        let offer = &t["offer"];
        let m = &offer["message"];
        ensure!(
            m["purpose"] == "history-transfer-offer"
                && m["account_id"] == self.account["id"]
                && m["transfer_id"] == id.as_str()
                && m["to_device"] == self.device_id.as_str()
                && m["from_device"] != self.device_id.as_str()
                && m["request_digest"] == digest_value(&mine["request"])?,
            "invalid_transfer"
        );
        crate::verify_packet(&self.account, offer)?;
        let blob_id = text(&m["blob_id"])?;
        let blob = self.get(&format!("/me/chat-blobs/{blob_id}"))?;
        let sealed = self.download_blob(&blob, MAX_TRANSFER_PLAIN * 2)?;
        let context = transfer_context(&self.account["id"], &id, &json!(self.device_id));
        let private = STANDARD.decode(text(&mine["private_key"])?)?;
        let key = socialhub_crypto::pq::grant_open(
            &private,
            &m["grant"],
            &socialhub_crypto::canonical(&context)?,
        )?;
        let envelope: Value = serde_json::from_slice(&sealed).context("invalid_transfer")?;
        let plain = socialhub_crypto::open_bytes(&key, &envelope, &context)?;
        let export: Value = serde_json::from_slice(&plain).context("invalid_transfer")?;
        ensure!(export["v"] == 1, "unsupported_transfer");
        self.apply_history_floors()?;
        for (chat, through) in export["deleted_chats"].as_object().into_iter().flatten() {
            if let Some(through) = through.as_u64() {
                if uuid::Uuid::parse_str(chat).is_ok() && through > self.deleted_through(chat) {
                    self.forget_chat_through(chat, through)?;
                }
            }
        }
        let mut merged = 0;
        for (chat, data) in export["chats"].as_object().into_iter().flatten() {
            ensure!(uuid::Uuid::parse_str(chat).is_ok(), "invalid_transfer");
            let known: BTreeSet<String> = self.state["history"][chat]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|m| m["id"].as_str().map(str::to_owned))
                .collect();
            for message in data["messages"].as_array().into_iter().flatten() {
                if message["id"].as_str().is_some_and(|id| !known.contains(id))
                    && message["sequence"].is_u64()
                    && message["body"].is_object()
                {
                    self.remember_message(chat, message.clone())?;
                    merged += 1;
                }
            }
            for (key, value) in data["overrides"].as_object().into_iter().flatten() {
                if key.starts_with(&format!("{chat}/"))
                    && self.state["media_overrides"][key].is_null()
                    && crate::media::validate_manifest(value).is_ok()
                {
                    self.state["media_overrides"][key] = value.clone();
                }
            }
        }
        self.state["history_transfer"]["status"] = json!("imported");
        self.state["history_transfer"]["messages"] = json!(merged);
        self.state["history_transfer"]["private_key"] = Value::Null;
        self.persist()?;
        Ok(json!({"id": id, "status": "imported", "messages": merged}))
    }

    /// After the platform committed the imported history: the server deletes the transfer.
    pub fn history_transfer_complete(&mut self) -> Result<Value> {
        let t = self.state["history_transfer"].clone();
        let Some(id) = t["id"].as_str() else {
            return Ok(json!({"status": "none"}));
        };
        ensure!(t["status"] == "imported", "transfer_not_imported");
        match self.post_json(&format!("/me/history-transfers/{id}/complete"), json!({})) {
            Ok(_) => {}
            Err(e) if e.to_string().starts_with("404:") => {}
            Err(e) => return Err(e),
        }
        let messages = t["messages"].clone();
        self.state["history_transfer"] = Value::Null;
        self.persist()?;
        Ok(json!({"status": "complete", "messages": messages}))
    }
}

fn digest_value(v: &Value) -> Result<String> {
    Ok(sha256_hex(&socialhub_crypto::canonical(v)?))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn backup_media_opens_only_with_its_key_and_blob() {
        let root = [7u8; 32];
        let key = socialhub_crypto::subkey(&root, MEDIA_SUBKEY).unwrap();
        assert_ne!(key.as_ref(), &root, "a subkey, never the backup key itself");
        let context = media_context(&json!("acct"), "blob-1");
        let header = json!({"chat":"c","message":"m","index":0,"mime":"image/jpeg"});
        // Three chunks and a bit: chunk order and the last flag are bound.
        let file: Vec<u8> = (0..(3 * socialhub_crypto::stream::CHUNK_SIZE + 17))
            .map(|i| (i % 251) as u8)
            .collect();
        let sealed = seal_media(key.as_ref(), &context, &header, &file).unwrap();
        assert!(sealed.len() < file.len() + 1024, "raw bytes, no base64");
        let (opened, data) = open_media(key.as_ref(), &context, &sealed).unwrap();
        assert_eq!((opened, data), (header, file));
        let other = socialhub_crypto::subkey(&[8u8; 32], MEDIA_SUBKEY).unwrap();
        assert!(open_media(other.as_ref(), &context, &sealed).is_err());
        let moved = media_context(&json!("acct"), "blob-2");
        assert!(open_media(key.as_ref(), &moved, &sealed).is_err());
        let cut = &sealed[..sealed.len() - socialhub_crypto::stream::CHUNK_SIZE / 2];
        assert!(open_media(key.as_ref(), &context, cut).is_err());
    }

    #[test]
    fn transfer_codes_are_six_digits_and_stable() {
        let code = transfer_code("public key");
        assert_eq!(code.len(), 7);
        assert_eq!(code, transfer_code("public key"));
        assert_ne!(code, transfer_code("another key"));
    }
}
