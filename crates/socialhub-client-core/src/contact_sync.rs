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
    Ok(serde_json::from_value(v.clone())?)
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
    fn contacts(&mut self) -> &mut Value {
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
    fn contact_doc(&mut self, id: &str) -> Result<Option<ContactDoc>> {
        let s = self.contacts().clone();
        let known = &s["known"][id];
        let pending = &s["pending"][id];
        if known["deleted"] == true || pending["delete"] == true {
            return Ok(None);
        }
        if known.is_null() && pending.is_null() {
            return Ok(None);
        }
        Ok(Some(
            doc_of(&known["doc"])?.merge(&doc_of(&pending["doc"])?),
        ))
    }
    fn visible_ids(&mut self) -> Vec<String> {
        let s = self.contacts();
        let mut ids: BTreeSet<String> = BTreeSet::new();
        for k in ["known", "pending"] {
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
        let s = self.contacts();
        let mut v = model::view(id, doc);
        v["revision"] = s["known"][id]["revision"].clone();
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
        mut edit: Edit,
        photo: Option<&[u8]>,
        remove_photo: bool,
    ) -> Result<String> {
        let (id, base, creating) = match id {
            Some(prefix) => {
                let id = self.resolve_contact(prefix)?;
                let base = self.contact_doc(&id)?.context("contact_not_found")?;
                (id, base, false)
            }
            None => (uid(), ContactDoc::new(), true),
        };
        if let Some(data) = photo {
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
        let pending = self.contacts()["pending"][&id].clone();
        let merged = doc_of(&pending["doc"])?.merge(&partial);
        self.contacts()["pending"][&id] = json!({"doc":as_value(&merged),"delete":false});
        self.drop_unreferenced_uploads()?;
        self.persist()?;
        Ok(id)
    }
    pub fn contact_delete(&mut self, prefix: &str) -> Result<String> {
        let id = self.resolve_contact(prefix)?;
        let never_uploaded = self.contacts()["known"][&id].is_null();
        if never_uploaded {
            self.contacts()["pending"]
                .as_object_mut()
                .context("invalid_state")?
                .remove(&id);
        } else {
            self.contacts()["pending"][&id] = json!({"delete":true});
        }
        self.drop_unreferenced_uploads()?;
        self.persist()?;
        Ok(id)
    }
    /// Queued photo blobs that no pending edit references any more are never uploaded.
    fn drop_unreferenced_uploads(&mut self) -> Result<()> {
        let s = self.contacts().clone();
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

    pub fn contact_photo(&mut self, prefix: &str) -> Result<Vec<u8>> {
        let id = self.resolve_contact(prefix)?;
        let doc = self.contact_doc(&id)?.context("contact_not_found")?;
        let photo = doc.field("photo").clone();
        ensure!(!photo.is_null(), "no_photo");
        let object_id = text(&photo["object_id"])?.to_owned();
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

    fn upload_queued(&mut self, object_id: &str) -> Result<()> {
        let queued = self.contacts()["uploads"][object_id].clone();
        if queued.is_null() {
            return Ok(());
        }
        self.post_json(
            "/attachments",
            json!({"id":object_id,"purpose":"contact","size":queued["size"],"digest":queued["digest"]}),
        )?;
        self.request(Request {
            method: "PUT".into(),
            path: format!("/attachments/{object_id}/bytes"),
            body: Some(crate::decoded(&queued["blob"])?),
            headers: BTreeMap::from([("Content-Type".into(), "application/octet-stream".into())]),
            ..Default::default()
        })?;
        if let Some(u) = self.contacts()["uploads"].as_object_mut() {
            u.remove(object_id);
        }
        self.persist()
    }
    fn conflict(&mut self, entry: Value) {
        if let Some(c) = self.contacts()["conflicts"].as_array_mut() {
            c.push(entry);
        }
    }
    fn finish_pending(&mut self, id: &str) -> Result<()> {
        self.contacts()["pending"]
            .as_object_mut()
            .context("invalid_state")?
            .remove(id);
        self.drop_unreferenced_uploads()?;
        self.persist()
    }
    /// Push one queued change. `Ok(false)` means the server copy moved on: pull and retry.
    fn push_contact(&mut self, id: &str) -> Result<bool> {
        let s = self.contacts().clone();
        let pending = s["pending"][id].clone();
        let known = s["known"][id].clone();
        if known["deleted"] == true {
            // Deletion wins: an edit of a contact deleted elsewhere is dropped and reported.
            if pending["delete"] != true {
                let fields: Vec<String> = doc_of(&pending["doc"])?.fields.keys().cloned().collect();
                self.conflict(json!({"id":id,"kind":"deleted_elsewhere","dropped_fields":fields}));
            }
            self.finish_pending(id)?;
            return Ok(true);
        }
        if pending["delete"] == true {
            let write_id = match pending["write_id"].as_str() {
                Some(w) => w.to_owned(),
                None => {
                    let w = uid();
                    self.contacts()["pending"][id]["write_id"] = json!(w);
                    self.persist()?;
                    w
                }
            };
            let result = self.call(
                "DELETE",
                &format!("/records/{id}"),
                None,
                BTreeMap::from([("write_id".into(), write_id)]),
            );
            match result {
                Ok(r) => {
                    self.contacts()["known"][id] =
                        json!({"revision":r["revision"],"deleted":true,"doc":null})
                }
                Err(e) if is(&e, "404: unavailable") => {}
                Err(e) => return Err(e),
            }
            self.finish_pending(id)?;
            return Ok(true);
        }
        let server = doc_of(&known["doc"])?;
        let local = doc_of(&pending["doc"])?;
        let merged = server.merge(&local);
        let expected = known["revision"].as_u64().unwrap_or(0);
        let lost = local.overwritten_by(&server);
        if !lost.is_empty() {
            self.conflict(json!({"id":id,"kind":"overwritten_by_newer_edit","fields":lost}));
        }
        if expected > 0 && merged == server {
            // Nothing left to write: already applied (a retried write whose response was lost)
            // or every local change lost to a newer edit from another device.
            self.finish_pending(id)?;
            return Ok(true);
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
            let body = json!({"purpose":"contact","expected_revision":expected,"envelope":envelope,"write_id":uid(),"object_refs":refs});
            self.contacts()["pending"][id]["inflight"] =
                json!({"expected_revision":expected,"doc_digest":local_digest,"body":body});
            // Durable before sending: a crash or lost response retries the same write id.
            self.persist()?;
            body
        };
        if let Some(object_id) = merged.field("photo")["object_id"].as_str() {
            self.upload_queued(object_id)?;
        }
        match self.call(
            "PUT",
            &format!("/records/{id}"),
            Some(body),
            BTreeMap::new(),
        ) {
            Ok(r) => {
                self.contacts()["known"][id] =
                    json!({"revision":r["revision"],"doc":as_value(&merged)});
                self.finish_pending(id)?;
                Ok(true)
            }
            Err(e) if is(&e, "409: stale_revision") => Ok(false),
            Err(e) if is(&e, "410: record_deleted") => {
                self.contacts()["known"][id] =
                    json!({"revision":known["revision"],"deleted":true,"doc":null});
                self.push_contact(id)
            }
            Err(e) => Err(e),
        }
    }

    /// Pull, merge and push until every queued edit is on the server. Returns counts and the
    /// conflicts resolved in this run (edits overwritten by newer ones, edits of deleted contacts).
    pub fn sync_contacts(&mut self) -> Result<Value> {
        self.contacts()["conflicts"] = json!([]);
        let mut pulled = self.pull_contacts()?;
        let mut pushed = 0;
        for _ in 0..PUSH_ROUNDS {
            let ids: Vec<String> = self.contacts()["pending"]
                .as_object()
                .map(|o| o.keys().cloned().collect())
                .unwrap_or_default();
            if ids.is_empty() {
                break;
            }
            let mut stale = false;
            for id in ids {
                if self.push_contact(&id)? {
                    pushed += 1;
                } else {
                    stale = true;
                }
            }
            if !stale {
                break;
            }
            pulled += self.pull_contacts()?;
        }
        pulled += self.pull_contacts()?;
        let pending = self.contacts()["pending"]
            .as_object()
            .map(|o| o.len())
            .unwrap_or(0);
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
