//! Multi-device contact sync. Local edits are queued durably in the encrypted device journal
//! before any network call, so they survive offline use and crashes; `sync_contacts` pulls the
//! server change feed, merges per field and pushes queued edits with optimistic concurrency and
//! idempotent write ids. See docs/specs/contact-sync.md.
use crate::{
    canonical, contact_model as model, crypto, decode_json, digest, encoded, purpose, text, uid,
    Client, Request, Transport,
};
use anyhow::{bail, ensure, Context, Result};
use model::{Clock, ContactDoc, Edit};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};

pub const PHOTO_LIMIT: usize = 4 * 1024 * 1024;
const PAGE: usize = 200;
const PUSH_ROUNDS: usize = 5;
/// Writes per `POST /records/batch` request.
pub const BATCH: usize = 100;

/// Wall clock in Unix milliseconds. Web bindings must supply their own (`Client::wall_clock`).
pub fn system_ms() -> u64 {
    #[cfg(not(target_arch = "wasm32"))]
    {
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis() as u64)
            .unwrap_or(0)
    }
    #[cfg(target_arch = "wasm32")]
    {
        0
    }
}

fn doc_of(v: &Value) -> Result<ContactDoc> {
    if v.is_null() {
        return Ok(ContactDoc::new());
    }
    // Deserialize from the borrowed value: no copy of the stored document.
    use serde::Deserialize;
    Ok(ContactDoc::deserialize(v)?)
}
fn as_value(d: &ContactDoc) -> Value {
    serde_json::to_value(d).expect("contact document serializes")
}
fn record_context(owner: &Value, id: &str, revision: u64) -> Value {
    purpose(
        "owner-record",
        json!({"owner_id":owner,"record_id":id,"revision":revision,"record_purpose":"contact"}),
    )
}
fn is(e: &anyhow::Error, code: &str) -> bool {
    e.to_string() == code
}

impl<T: Transport> Client<T> {
    pub(crate) fn contacts(&mut self) -> &mut Value {
        let s = &mut self.state["contacts"];
        if s.is_null() {
            *s = json!({"cursor":0,"clock":Clock::default(),"known":{},"pending":{},"uploads":{},"conflicts":[]});
        }
        s
    }
    fn clock_now(&mut self) -> Result<Clock> {
        let wall = (self.wall_clock)();
        let device = self.device_id.clone();
        let last: Clock = serde_json::from_value(self.contacts()["clock"].clone())?;
        let next = Clock::tick(&last, wall, &device);
        self.contacts()["clock"] = serde_json::to_value(&next)?;
        Ok(next)
    }
    fn observe_clock(&mut self, seen: Clock) -> Result<()> {
        let last: Clock = serde_json::from_value(self.contacts()["clock"].clone())?;
        if seen > last {
            self.contacts()["clock"] = serde_json::to_value(seen)?;
        }
        Ok(())
    }
    /// Local view of one contact: last synced server copy merged with queued edits.
    pub(crate) fn contact_doc(&mut self, id: &str) -> Result<Option<ContactDoc>> {
        let s = self.contacts();
        let known = &s["known"][id];
        let pending = &s["pending"][id];
        let local = &s["device_only"][id];
        if known["deleted"] == true || pending["delete"] == true {
            return Ok(None);
        }
        if known.is_null() && pending.is_null() && local.is_null() {
            return Ok(None);
        }
        Ok(Some(
            doc_of(&known["doc"])?
                .merge(&doc_of(&pending["doc"])?)
                .merge(&doc_of(local)?),
        ))
    }
    pub(crate) fn visible_ids(&mut self) -> Vec<String> {
        let s = self.contacts();
        let mut ids: BTreeSet<String> = BTreeSet::new();
        for k in ["known", "pending", "device_only"] {
            if let Some(o) = s[k].as_object() {
                ids.extend(o.keys().cloned());
            }
        }
        ids.into_iter()
            .filter(|id| s["known"][id]["deleted"] != true && s["pending"][id]["delete"] != true)
            .collect()
    }
    /// Resolve a full id or a unique prefix of a visible contact.
    pub fn resolve_contact(&mut self, prefix: &str) -> Result<String> {
        ensure!(!prefix.is_empty(), "contact_not_found");
        let ids: Vec<String> = self
            .visible_ids()
            .into_iter()
            .filter(|id| id.starts_with(prefix))
            .collect();
        match ids.as_slice() {
            [one] => Ok(one.clone()),
            [] => bail!("contact_not_found"),
            _ => bail!("ambiguous_contact_id"),
        }
    }
    pub fn contacts_list(&mut self) -> Result<Value> {
        let mut out = vec![];
        for id in self.visible_ids() {
            if let Some(doc) = self.contact_doc(&id)? {
                out.push(self.contact_view(&id, &doc));
            }
        }
        out.sort_by(|a, b| {
            a["name"]
                .as_str()
                .unwrap_or("")
                .to_lowercase()
                .cmp(&b["name"].as_str().unwrap_or("").to_lowercase())
                .then(a["id"].as_str().cmp(&b["id"].as_str()))
        });
        Ok(json!(out))
    }
    fn contact_view(&mut self, id: &str, doc: &ContactDoc) -> Value {
        let mut v = model::view(id, doc);
        v["background"] = self.state["contact_backgrounds"][id]["id"].clone();
        let s = self.contacts();
        v["revision"] = s["known"][id]["revision"].clone();
        v["imported"] = json!(!s["device_only"][id].is_null());
        v["sync"] = json!(if s["pending"][id].is_null() {
            "synced"
        } else {
            "pending"
        });
        v
    }
    pub fn contact_show(&mut self, id: &str) -> Result<Value> {
        let id = self.resolve_contact(id)?;
        let doc = self.contact_doc(&id)?.context("contact_not_found")?;
        Ok(self.contact_view(&id, &doc))
    }

    /// The encrypted device journal is the only destination for private imports and their edits.
    pub fn contact_is_device_only(&mut self, id: &str) -> bool {
        !self.contacts()["device_only"][id].is_null()
    }

    /// Encrypt a photo locally and queue it for upload with the record that references it.
    fn queue_photo(&mut self, data: &[u8]) -> Result<Value> {
        ensure!(data.len() <= PHOTO_LIMIT, "photo_limit_4_mib");
        let mime = model::photo_mime(data)?;
        let object_id = uid();
        let key = crypto(json!({}), "random_key")?["key"].clone();
        let context = purpose(
            "attachment",
            json!({"object_id":object_id,"purpose_scope":"contact","conversation_id":null}),
        );
        let sealed = crypto(
            json!({"key":key,"plaintext":encoded(data),"context":context}),
            "seal",
        )?;
        let blob = canonical(&sealed)?;
        let hash = format!("{:x}", Sha256::digest(&blob));
        self.contacts()["uploads"][&object_id] =
            json!({"blob":encoded(&blob),"digest":hash,"size":blob.len()});
        Ok(
            json!({"object_id":object_id,"key":key,"context":context,"digest":hash,"size":blob.len(),"mime":mime}),
        )
    }

    /// Create (`id = None`) or edit a contact locally. The edit is durable in the journal before
    /// this returns; call `sync_contacts` (or let the CLI do it) to upload it.
    pub fn contact_edit(
        &mut self,
        id: Option<&str>,
        edit: Edit,
        photo: Option<&[u8]>,
        remove_photo: bool,
    ) -> Result<String> {
        let id = self.contact_edit_unsaved(id, edit, photo, remove_photo, false)?;
        self.persist()?;
        Ok(id)
    }
    /// Create many contacts (an import) with one journal write instead of one per contact.
    pub fn contacts_create_many(&mut self, edits: Vec<Edit>) -> Result<Vec<String>> {
        self.contacts_import(edits.into_iter().map(|e| (e, None)).collect())
    }
    /// Import new contacts, each with an optional photo, with one journal write. Use this (not
    /// `contact_edit` in a loop) for an address-book import: every `contact_edit` rewrites the
    /// whole encrypted journal, so N single edits cost O(N²) bytes written.
    pub fn contacts_import(&mut self, items: Vec<(Edit, Option<Vec<u8>>)>) -> Result<Vec<String>> {
        let mut ids = Vec::with_capacity(items.len());
        for (e, photo) in items {
            ids.push(self.contact_edit_unsaved(None, e, photo.as_deref(), false, false)?);
        }
        self.persist()?;
        Ok(ids)
    }
    pub(crate) fn contact_edit_device_only(
        &mut self,
        id: Option<&str>,
        edit: Edit,
        photo: Option<&[u8]>,
        remove_photo: bool,
    ) -> Result<String> {
        let id = self.contact_edit_unsaved(id, edit, photo, remove_photo, true)?;
        self.state["contact_discovery"]["import_pending"] = json!(true);
        self.persist()?;
        Ok(id)
    }

    fn contact_edit_unsaved(
        &mut self,
        id: Option<&str>,
        mut edit: Edit,
        photo: Option<&[u8]>,
        remove_photo: bool,
        device_only: bool,
    ) -> Result<String> {
        let (id, base, creating) = match id {
            Some(prefix) => {
                let id = self.resolve_contact(prefix)?;
                let base = self.contact_doc(&id)?.context("contact_not_found")?;
                (id, base, false)
            }
            None => (uid(), ContactDoc::new(), true),
        };
        let device_only = device_only || self.contact_is_device_only(&id);
        let private_photo = photo.filter(|_| device_only);
        if let Some(data) = private_photo {
            ensure!(data.len() <= PHOTO_LIMIT, "photo_limit_4_mib");
            edit.fields.insert("photo".into(), json!({
                "object_id": uid(), "key": "device-only", "context": {}, "mime": model::photo_mime(data)?,
                "digest": format!("{:x}", Sha256::digest(data)), "size": data.len(),
            }));
        } else if let Some(data) = photo {
            let manifest = self.queue_photo(data)?;
            edit.fields.insert("photo".into(), manifest);
        } else if remove_photo {
            edit.fields.insert("photo".into(), Value::Null);
        }
        ensure!(creating || !edit.is_empty(), "nothing_to_change");
        let clock = self.clock_now()?;
        if creating {
            edit.fields
                .entry("relationship".into())
                .or_insert(json!("met"));
            edit.fields.entry("name".into()).or_insert(json!(""));
        }
        let mut partial = edit.apply(&base, &clock, &mut uid)?;
        if creating {
            partial.fields.insert(
                "created_at".into(),
                model::Register {
                    value: json!(clock.ms),
                    clock: clock.clone(),
                },
            );
        }
        if device_only {
            let local = doc_of(&self.contacts()["device_only"][&id])?.merge(&partial);
            self.contacts()["device_only"][&id] = as_value(&local);
            if let Some(data) = private_photo {
                self.contacts()["device_photos"][&id] = json!(encoded(data));
            } else if remove_photo {
                if let Some(photos) = self.contacts()["device_photos"].as_object_mut() {
                    photos.remove(&id);
                }
            }
            return Ok(id);
        }
        let pending = self.contacts()["pending"][&id].clone();
        let merged = doc_of(&pending["doc"])?.merge(&partial);
        self.contacts()["pending"][&id] = json!({"doc":as_value(&merged),"delete":false});
        if !creating {
            // Only an edit can replace a queued photo (a new contact references its own).
            self.drop_unreferenced_uploads()?;
        }
        Ok(id)
    }
    pub fn contact_delete(&mut self, prefix: &str) -> Result<String> {
        let id = self.resolve_contact(prefix)?;
        for key in ["device_only", "device_photos"] {
            if let Some(entries) = self.contacts()[key].as_object_mut() {
                entries.remove(&id);
            }
        }
        let never_uploaded = self.contacts()["known"][&id].is_null();
        if never_uploaded {
            self.contacts()["pending"]
                .as_object_mut()
                .context("invalid_state")?
                .remove(&id);
        } else {
            self.contacts()["pending"][&id] = json!({"delete":true});
        }
        if let Some(backgrounds) = self.state["contact_backgrounds"].as_object_mut() {
            backgrounds.remove(&id);
        }
        self.drop_unreferenced_uploads()?;
        self.persist()?;
        Ok(id)
    }
    /// Queued photo blobs that no pending edit references any more are never uploaded.
    fn drop_unreferenced_uploads(&mut self) -> Result<()> {
        if self.contacts()["uploads"]
            .as_object()
            .is_none_or(|u| u.is_empty())
        {
            return Ok(());
        }
        let s = &self.contacts();
        let mut referenced = BTreeSet::new();
        for p in s["pending"]
            .as_object()
            .into_iter()
            .flat_map(|o| o.values())
        {
            if let Some(id) = p["doc"]["fields"]["photo"]["value"]["object_id"].as_str() {
                referenced.insert(id.to_owned());
            }
        }
        if let Some(uploads) = self.contacts()["uploads"].as_object_mut() {
            uploads.retain(|k, _| referenced.contains(k));
        }
        Ok(())
    }

    /// Backgrounds stay in this device's encrypted journal so existing contact-sync clients
    /// can continue to read and update the underlying contact record.
    pub fn contact_set_background(&mut self, prefix: &str, data: Option<&[u8]>) -> Result<String> {
        let id = self.resolve_contact(prefix)?;
        if let Some(data) = data {
            ensure!(data.len() <= PHOTO_LIMIT, "photo_limit_4_mib");
            model::photo_mime(data)?;
            if !self.state["contact_backgrounds"].is_object() {
                self.state["contact_backgrounds"] = json!({});
            }
            self.state["contact_backgrounds"][&id] = json!({"id":uid(),"bytes":encoded(data)});
        } else if let Some(backgrounds) = self.state["contact_backgrounds"].as_object_mut() {
            backgrounds.remove(&id);
        }
        self.persist()?;
        Ok(id)
    }

    pub fn contact_background(&mut self, prefix: &str) -> Result<Vec<u8>> {
        let id = self.resolve_contact(prefix)?;
        crate::decoded(&self.state["contact_backgrounds"][id]["bytes"])
    }

    pub fn contact_photo(&mut self, prefix: &str) -> Result<Vec<u8>> {
        let id = self.resolve_contact(prefix)?;
        let doc = self.contact_doc(&id)?.context("contact_not_found")?;
        let photo = doc.field("photo").clone();
        ensure!(!photo.is_null(), "no_photo");
        let object_id = text(&photo["object_id"])?.to_owned();
        if photo["key"] == "device-only" {
            return crate::decoded(&self.contacts()["device_photos"][&id]);
        }
        let queued = self.contacts()["uploads"][&object_id]["blob"].clone();
        if queued.is_string() {
            let blob = crate::decoded(&queued)?;
            return crate::decoded(
                &crypto(
                    json!({"key":photo["key"],"envelope":serde_json::from_slice::<Value>(&blob)?,"context":photo["context"]}),
                    "open",
                )?["plaintext"],
            );
        }
        self.download_file(&photo)
    }

    /// Pull the change feed after the local cursor; verify and decrypt every change.
    fn pull_contacts(&mut self) -> Result<usize> {
        let mut pulled = 0;
        let mut full = false;
        let mut seen = BTreeSet::new();
        loop {
            let cursor = self.contacts()["cursor"].as_u64().unwrap_or(0);
            let query = BTreeMap::from([
                ("purpose".to_string(), "contact".to_string()),
                ("after".to_string(), cursor.to_string()),
                ("limit".to_string(), PAGE.to_string()),
            ]);
            let response = match self.call("GET", "/records/changes", None, query) {
                Err(e) if is(&e, "410: full_resync_required") && !full => {
                    // Tombstones this device never saw were pruned: rebuild from the start.
                    full = true;
                    self.contacts()["cursor"] = json!(0);
                    continue;
                }
                other => other?,
            };
            let owner = self.account["id"].clone();
            for change in response["changes"].as_array().context("invalid_changes")? {
                let id = text(&change["id"])?.to_owned();
                let revision = change["revision"].as_u64().context("invalid_changes")?;
                seen.insert(id.clone());
                let known = self.contacts()["known"][&id]["revision"]
                    .as_u64()
                    .unwrap_or(0);
                // The feed only carries each record's latest revision; an older one is a replay.
                ensure!(revision >= known, "rollback_detected");
                if revision == known {
                    continue;
                }
                pulled += 1;
                if change["deleted"] == true {
                    self.contacts()["known"][&id] =
                        json!({"revision":revision,"deleted":true,"doc":null});
                    continue;
                }
                let plain = crypto(
                    json!({"key":self.master,"envelope":change["envelope"],"context":record_context(&owner,&id,revision)}),
                    "open",
                )
                .context("record_integrity_failed")?;
                let doc = model::from_payload(&decode_json(&plain["plaintext"])?)?;
                self.observe_clock(doc.max_clock())?;
                self.contacts()["known"][&id] = json!({"revision":revision,"doc":as_value(&doc)});
            }
            let next = response["next_cursor"]
                .as_u64()
                .context("invalid_changes")?;
            ensure!(next >= cursor, "invalid_sync_cursor");
            self.contacts()["cursor"] = json!(next);
            if response["has_more"] != true {
                break;
            }
        }
        if full {
            let gone: Vec<String> = self.contacts()["known"]
                .as_object()
                .map(|o| o.keys().filter(|k| !seen.contains(*k)).cloned().collect())
                .unwrap_or_default();
            for id in gone {
                let revision = self.contacts()["known"][&id]["revision"].clone();
                self.contacts()["known"][&id] =
                    json!({"revision":revision,"deleted":true,"doc":null});
            }
        }
        self.persist()?;
        Ok(pulled)
    }

    /// Upload queued photo blobs, `PARALLEL_TRANSFERS` at a time (create, then bytes), and
    /// forget them locally. The journal write is left to the caller (one per push round): a
    /// photo uploaded again after a crash is harmless.
    fn upload_queued(&mut self, object_ids: &[String]) -> Result<()> {
        let queued: Vec<(String, Value)> = object_ids
            .iter()
            .filter_map(|id| {
                let q = self.contacts()["uploads"][id].clone();
                (!q.is_null()).then(|| (id.clone(), q))
            })
            .collect();
        for window in queued.chunks(crate::PARALLEL_TRANSFERS * 4) {
            self.request_many(
                window
                    .iter()
                    .map(|(id, q)| Request {
                        method: "POST".into(),
                        path: "/attachments".into(),
                        json: Some(json!({"id":id,"purpose":"contact","size":q["size"],"digest":q["digest"]})),
                        ..Default::default()
                    })
                    .collect(),
            )?;
            let mut bytes = Vec::with_capacity(window.len());
            for (id, q) in window {
                bytes.push(Request {
                    method: "PUT".into(),
                    path: format!("/attachments/{id}/bytes"),
                    body: Some(crate::decoded(&q["blob"])?),
                    headers: BTreeMap::from([(
                        "Content-Type".into(),
                        "application/octet-stream".into(),
                    )]),
                    ..Default::default()
                });
            }
            self.request_many(bytes)?;
            if let Some(u) = self.contacts()["uploads"].as_object_mut() {
                for (id, _) in window {
                    u.remove(id);
                }
            }
        }
        Ok(())
    }
    fn conflict(&mut self, entry: Value) {
        if let Some(c) = self.contacts()["conflicts"].as_array_mut() {
            c.push(entry);
        }
    }
    /// Drop a queued change once applied. Callers run `drop_unreferenced_uploads` once afterwards
    /// (per round, not per contact: it scans every pending edit).
    fn finish_pending(&mut self, id: &str) -> Result<()> {
        self.contacts()["pending"]
            .as_object_mut()
            .context("invalid_state")?
            .remove(id);
        Ok(())
    }
    /// Decide what one queued change needs. `None`: resolved locally (dropped or already
    /// applied). Otherwise the write to send and, for edits, the merged document it stores.
    fn prepare_push(&mut self, id: &str) -> Result<Option<(Value, Option<ContactDoc>)>> {
        let s = self.contacts();
        let pending = s["pending"][id].clone();
        let known_deleted = s["known"][id]["deleted"] == true;
        let expected = s["known"][id]["revision"].as_u64().unwrap_or(0);
        let server = doc_of(&s["known"][id]["doc"])?;
        if known_deleted {
            // Deletion wins: an edit of a contact deleted elsewhere is dropped and reported.
            if pending["delete"] != true {
                let fields: Vec<String> = doc_of(&pending["doc"])?.fields.keys().cloned().collect();
                self.conflict(json!({"id":id,"kind":"deleted_elsewhere","dropped_fields":fields}));
            }
            self.finish_pending(id)?;
            return Ok(None);
        }
        if pending["delete"] == true {
            let write_id = match pending["write_id"].as_str() {
                Some(w) => w.to_owned(),
                None => {
                    let w = uid();
                    self.contacts()["pending"][id]["write_id"] = json!(w);
                    w
                }
            };
            return Ok(Some((
                json!({"op":"delete","id":id,"write_id":write_id}),
                None,
            )));
        }
        let local = doc_of(&pending["doc"])?;
        let merged = server.merge(&local);
        let lost = local.overwritten_by(&server);
        if !lost.is_empty() {
            self.conflict(json!({"id":id,"kind":"overwritten_by_newer_edit","fields":lost}));
        }
        if expected > 0 && merged == server {
            // Nothing left to write: already applied (a retried write whose response was lost)
            // or every local change lost to a newer edit from another device.
            self.finish_pending(id)?;
            return Ok(None);
        }
        let local_digest = digest(&pending["doc"])?;
        let inflight = &pending["inflight"];
        let body = if inflight["expected_revision"] == expected
            && inflight["doc_digest"] == local_digest
        {
            // Resend the identical request so the server can recognise the retry.
            inflight["body"].clone()
        } else {
            let envelope = crypto(
                json!({"key":self.master,"plaintext":encoded(canonical(&as_value(&merged))?),"context":record_context(&self.account["id"],id,expected+1)}),
                "seal",
            )?;
            let refs: Vec<Value> = merged.field("photo")["object_id"]
                .as_str()
                .map(|o| vec![json!(o)])
                .unwrap_or_default();
            let body = json!({"op":"put","id":id,"purpose":"contact","expected_revision":expected,"envelope":envelope,"write_id":uid(),"object_refs":refs});
            // Kept with the queued edit (and saved with the next journal write) so a retry
            // after a lost response sends the same write id.
            self.contacts()["pending"][id]["inflight"] =
                json!({"expected_revision":expected,"doc_digest":local_digest,"body":body});
            body
        };
        Ok(Some((body, Some(merged))))
    }
    /// Send prepared writes: batches of up to 100 in one request (default) or one request each.
    fn send_writes(&mut self, writes: &[Value]) -> Result<Vec<Result<Value, String>>> {
        let mut out = Vec::with_capacity(writes.len());
        if self.contact_batch {
            for chunk in writes.chunks(BATCH) {
                let r = self.post_json(
                    "/records/batch",
                    json!({"purpose":"contact","writes":chunk}),
                )?;
                for item in r["results"].as_array().context("invalid_batch")? {
                    out.push(match item["error"].as_str() {
                        Some(e) => Err(e.to_owned()),
                        None => Ok(item.clone()),
                    });
                }
            }
            ensure!(out.len() == writes.len(), "invalid_batch");
            return Ok(out);
        }
        for w in writes {
            let id = text(&w["id"])?.to_owned();
            let result = if w["op"] == "delete" {
                self.call(
                    "DELETE",
                    &format!("/records/{id}"),
                    None,
                    BTreeMap::from([("write_id".into(), text(&w["write_id"])?.to_owned())]),
                )
            } else {
                let mut body = w.clone();
                let o = body.as_object_mut().context("invalid_state")?;
                o.remove("op");
                o.remove("id");
                self.call(
                    "PUT",
                    &format!("/records/{id}"),
                    Some(body),
                    BTreeMap::new(),
                )
            };
            out.push(match result {
                Ok(v) => Ok(v),
                Err(e) => {
                    let text = e.to_string();
                    match text.split_once(": ") {
                        Some(("404" | "409" | "410" | "422", detail)) => Err(detail.to_owned()),
                        _ => return Err(e),
                    }
                }
            });
        }
        Ok(out)
    }
    /// One push round over every queued change. Returns (pushed, needs another round).
    fn push_round(&mut self) -> Result<(usize, bool)> {
        let ids: Vec<String> = self.contacts()["pending"]
            .as_object()
            .map(|o| o.keys().cloned().collect())
            .unwrap_or_default();
        let mut pushed = 0;
        let mut writes = vec![];
        let mut docs = vec![];
        for id in ids {
            match self.prepare_push(&id)? {
                None => pushed += 1,
                Some((w, d)) => {
                    writes.push(w);
                    docs.push((id, d));
                }
            }
        }
        // One journal write before sending: queued write ids survive a crash.
        self.persist()?;
        // Photos first (records may reference only uploaded objects), in parallel.
        let photos: Vec<String> = docs
            .iter()
            .filter_map(|(_, d)| {
                d.as_ref()?.field("photo")["object_id"]
                    .as_str()
                    .map(str::to_owned)
            })
            .collect();
        self.upload_queued(&photos)?;
        let mut again = false;
        for (chunk, chunk_docs) in writes.chunks(BATCH).zip(docs.chunks(BATCH)) {
            let results = self.send_writes(chunk)?;
            for (result, (id, doc)) in results.into_iter().zip(chunk_docs) {
                match (result, doc) {
                    (Ok(r), Some(doc)) => {
                        self.contacts()["known"][id] =
                            json!({"revision":r["revision"],"doc":as_value(doc)});
                        self.finish_pending(id)?;
                        pushed += 1;
                    }
                    (Ok(r), None) => {
                        self.contacts()["known"][id] =
                            json!({"revision":r["revision"],"deleted":true,"doc":null});
                        self.finish_pending(id)?;
                        pushed += 1;
                    }
                    (Err(e), None) if e == "unavailable" => {
                        self.finish_pending(id)?;
                        pushed += 1;
                    }
                    (Err(e), _) if e == "stale_revision" => again = true,
                    (Err(e), _) if e == "record_deleted" => {
                        // Deleted on another device meanwhile: the next round reports and drops it.
                        self.contacts()["known"][id]["deleted"] = json!(true);
                        again = true;
                    }
                    (Err(e), _) => bail!("contact_sync_rejected: {e}"),
                }
            }
        }
        // One journal write per round. A crash before it only repeats acknowledged writes,
        // which the server recognises by their write ids.
        self.drop_unreferenced_uploads()?;
        self.persist()?;
        Ok((pushed, again))
    }

    /// Fill a missing date on an existing private place from the connection metadata.
    /// The new value follows the same encrypted journal and record upload as any contact edit.
    fn backfill_meeting_dates(&mut self) -> Result<()> {
        // Lockdown: no automatic place or time (docs/specs/lockdown.md LD-5).
        if self.lockdown_cached() {
            return Ok(());
        }
        for id in self.visible_ids() {
            let Some(doc) = self.contact_doc(&id)? else {
                continue;
            };
            let mut place = doc.field("met").clone();
            if !place.is_object() || !place["date"].is_null() {
                continue;
            }
            let peer = doc.live_accounts().into_iter().find_map(|account| {
                (account["kind"] == "socialhub-peer")
                    .then(|| {
                        account["raw"]
                            .as_str()?
                            .strip_prefix("acct:")
                            .map(str::to_owned)
                    })
                    .flatten()
            });
            let date = if let Some(peer) = peer {
                self.state["connections"]["rows"][&peer]["connected_at"]
                    .as_str()
                    .map(str::to_owned)
            } else {
                doc.field("created_at")
                    .as_u64()
                    .filter(|ms| *ms > 0)
                    .map(model::iso)
            };
            let Some(date) = date else { continue };
            place["date"] = json!(date);
            let mut edit = Edit::default();
            edit.fields.insert("met".into(), place);
            self.contact_edit_unsaved(Some(&id), edit, None, false, false)?;
        }
        Ok(())
    }

    /// Pull, merge and push until every queued edit is on the server. Returns counts and the
    /// conflicts resolved in this run (edits overwritten by newer ones, edits of deleted contacts).
    pub fn sync_contacts(&mut self) -> Result<Value> {
        if self.is_anonymous() {
            return Ok(
                json!({"local_only":true,"warning":crate::anonymous::NO_BACKUP,"contacts":self.visible_ids().len()}),
            );
        }
        self.contacts()["conflicts"] = json!([]);
        let mut pulled = self.pull_contacts()?;
        self.backfill_meeting_dates()?;
        let mut pushed = 0;
        for _ in 0..PUSH_ROUNDS {
            if self.contacts_pending() == 0 {
                break;
            }
            let (n, again) = self.push_round()?;
            pushed += n;
            if !again {
                break;
            }
            pulled += self.pull_contacts()?;
        }
        pulled += self.pull_contacts()?;
        let pending = self.contacts_pending();
        let conflicts = self.contacts()["conflicts"].clone();
        Ok(json!({
            "pulled": pulled,
            "pushed": pushed,
            "pending": pending,
            "conflicts": conflicts,
            "cursor": self.contacts()["cursor"],
            "contacts": self.visible_ids().len(),
        }))
    }
    pub fn contacts_pending(&mut self) -> usize {
        self.contacts()["pending"]
            .as_object()
            .map(|o| o.len())
            .unwrap_or(0)
    }
}
