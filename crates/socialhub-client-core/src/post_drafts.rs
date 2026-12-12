//! Unfinished posts synced between the account's devices (docs/specs/posting.md "Drafts").
//!
//! Every draft is one end-to-end encrypted owner record (`post_draft`), sealed with the account
//! key like contacts and stickers: `{v, text, audience, ui, media: [{ui, disclosed?, manifest}],
//! audio?: {ui, disclosed?, manifest}, updated_at}`. `ui` strings are the platform's display
//! fields as JSON (location, place, poll, sizes, drawing…), the same on web and Apple. A media `manifest` is the item's ordinary post media manifest (object ids and
//! keys of the file and every variant); the record lists all those object ids as `object_refs`,
//! so the server keeps the objects while a live draft references them and refuses to discard
//! them (another device may have reused them). The server sees only ciphertext, sizes, counts and
//! which of the owner's objects a draft references.
//!
//! Exact media reuse: when the same processed bytes are attached again (in this or another draft)
//! the platform looks the item up by the SHA-256 the manifest already carries
//! ([`find_draft_media`]). Those fingerprints exist only inside the sealed records, so no
//! fingerprint ever reaches the server or another account, and a match always names one of this
//! account's own objects.
//!
//! Immutable objects, copied when needed ([`Client::media_for_post`]): an object is never
//! changed after upload. Posting a draft uses its objects as they are unless another live draft
//! shares them, a post already uses them, or their key was disclosed to the server (the public
//! upload-time check) and the post is not public: then the post gets a copy under fresh keys.
//!
//! Conflicts: a save names the revision it started from. When another device changed or deleted
//! the draft meanwhile, this device's version is kept as a new draft (`forked`), so neither
//! device's text is lost.
use crate::{media, text, uid, Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};

pub const DRAFT_RECORDS: &str = "post_draft";
/// Drafts per account (the server refuses more with `post_draft_limit`).
pub const MAX_DRAFTS: usize = 50;
/// Media items per draft, as per post.
pub const MAX_DRAFT_MEDIA: usize = 20;
/// The sealed draft (manifests included) must fit the server's envelope limit.
const MAX_DRAFT_BYTES: usize = 360_000;
const AUDIENCES: [&str; 3] = ["public", "met", "close"];

/// Every object id a draft references (the file and every variant of each item and the clip).
pub fn draft_object_refs(draft: &Value) -> Vec<String> {
    let mut refs = BTreeSet::new();
    for item in draft["media"].as_array().into_iter().flatten() {
        refs.extend(media::object_ids(&item["manifest"]));
    }
    refs.extend(media::object_ids(&draft["audio"]["manifest"]));
    refs.into_iter().collect()
}

/// Shape checks before sealing: known audience, bounded text and media, valid post manifests.
pub fn validate_draft(draft: &Value) -> Result<()> {
    ensure!(draft.is_object(), "invalid_draft");
    ensure!(
        draft["text"]
            .as_str()
            .is_some_and(|t| t.chars().count() <= crate::MAX_POST_TEXT * 4),
        "invalid_draft"
    );
    ensure!(
        draft["audience"]
            .as_str()
            .is_some_and(|a| AUDIENCES.contains(&a)),
        "invalid_draft"
    );
    // The platform's display fields (location, poll, sizes…) travel as opaque JSON strings: they
    // may hold fractions, which canonical JSON does not.
    let ui_ok = |v: &Value| v.is_null() || v.as_str().is_some_and(|s| s.len() <= 64_000);
    ensure!(ui_ok(&draft["ui"]), "invalid_draft");
    let items = draft["media"].as_array().map_or(&[][..], Vec::as_slice);
    ensure!(
        items.iter().all(|i| ui_ok(&i["ui"])) && ui_ok(&draft["audio"]["ui"]),
        "invalid_draft"
    );
    ensure!(
        draft["media"].is_null() || draft["media"].is_array(),
        "invalid_draft"
    );
    ensure!(items.len() <= MAX_DRAFT_MEDIA, "too_many_media");
    let manifests = items.iter().map(|i| &i["manifest"]).chain(
        draft["audio"]
            .is_object()
            .then(|| &draft["audio"]["manifest"]),
    );
    for m in manifests {
        media::validate_manifest(m)?;
        ensure!(m["scope"] == "post", "invalid_media_scope");
    }
    ensure!(
        crate::canonical(draft)?.len() <= MAX_DRAFT_BYTES,
        "413: draft_too_large"
    );
    Ok(())
}

/// The fingerprint a media manifest records for its file: SHA-256 of the processed bytes.
pub fn media_sha256(data: &[u8]) -> String {
    use sha2::{Digest, Sha256};
    format!("{:x}", Sha256::digest(data))
}

/// The item of a live draft whose stored file is exactly these bytes (`sha256` of the processed
/// file, as the manifest records it, and its size), with the draft it was found in. Items whose
/// key was disclosed are found too: posting decides whether a copy is needed.
pub fn find_draft_media(drafts: &Value, sha256: &str, size: u64) -> Option<Value> {
    drafts.as_array()?.iter().find_map(|d| {
        let draft = &d["draft"];
        let items = draft["media"]
            .as_array()
            .into_iter()
            .flatten()
            .chain(draft["audio"].is_object().then_some(&draft["audio"]));
        items
            .into_iter()
            .find(|i| i["manifest"]["sha256"] == sha256 && i["manifest"]["size"] == size)
            .map(|i| json!({"draft": d["id"], "item": i}))
    })
}

impl<T: Transport> Client<T> {
    fn drafts_account_only(&self) -> Result<()> {
        ensure!(!self.is_anonymous(), "account_required");
        Ok(())
    }

    /// This account's drafts, most recently changed first: `[{id, revision, draft}]`.
    pub fn post_drafts(&mut self) -> Result<Value> {
        self.drafts_account_only()?;
        let mut list: Vec<Value> = self
            .records(DRAFT_RECORDS)?
            .as_array()
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .filter(|r| r["data"]["v"] == 1)
            .map(|r| json!({"id": r["id"], "revision": r["revision"], "draft": r["data"]}))
            .collect();
        list.sort_by_key(|d| std::cmp::Reverse(d["draft"]["updated_at"].as_u64().unwrap_or(0)));
        Ok(json!(list))
    }

    fn put_draft(&mut self, id: &str, revision: u64, draft: &Value) -> Result<u64> {
        let refs = draft_object_refs(draft);
        let context = crate::purpose(
            "owner-record",
            json!({"owner_id":self.account["id"],"record_id":id,"revision":revision+1,"record_purpose":DRAFT_RECORDS}),
        );
        let envelope = crate::crypto(
            json!({"key":self.master,"plaintext":crate::encoded(crate::canonical(draft)?),"context":context}),
            "seal",
        )?;
        self.call(
            "PUT",
            &format!("/records/{id}"),
            Some(json!({"purpose":DRAFT_RECORDS,"expected_revision":revision,"envelope":envelope,"object_refs":refs})),
            BTreeMap::new(),
        )?;
        Ok(revision + 1)
    }

    /// Whether the server still stores this post media object (its file and variants).
    fn media_present(&mut self, manifest: &Value) -> Result<bool> {
        for id in media::object_ids(manifest) {
            match self.get(&format!("/media/{id}")) {
                Ok(s) if s["status"] != "expired" => {}
                Ok(_) => return Ok(false),
                Err(e) if ["404", "410"].iter().any(|c| e.to_string().starts_with(c)) => {
                    return Ok(false)
                }
                Err(e) => return Err(e),
            }
        }
        Ok(true)
    }

    /// Saves a draft (`id` None: a new one) on top of `revision`, the revision it was opened at
    /// (0 for a new draft). Returns `{id, revision, forked, dropped}`:
    /// - `forked`: another device changed or deleted the draft meanwhile; this version was kept
    ///   as a new draft with a new id, the other one stays as it is.
    /// - `dropped`: media items left out because their objects no longer exist on the server
    ///   (for example a draft restored after its media expired); the rest is saved.
    pub fn save_post_draft(
        &mut self,
        id: Option<&str>,
        revision: u64,
        draft: &Value,
    ) -> Result<Value> {
        self.drafts_account_only()?;
        let mut draft = draft.clone();
        draft["v"] = json!(1);
        if !draft["updated_at"].is_u64() {
            draft["updated_at"] = json!((self.wall_clock)());
        }
        validate_draft(&draft)?;
        let (mut id, mut revision, mut forked, mut dropped) = (
            id.map(str::to_owned).unwrap_or_else(uid),
            revision,
            false,
            0,
        );
        let mut gone: Vec<Value> = vec![];
        for _ in 0..3 {
            match self.put_draft(&id, revision, &draft) {
                Ok(stored) => {
                    return Ok(
                        json!({"id":id,"revision":stored,"forked":forked,"dropped":dropped,"dropped_objects":gone}),
                    )
                }
                // Changed or deleted on another device: keep this version as its own draft.
                Err(e)
                    if !forked
                        && (e.to_string().starts_with("409")
                            || e.to_string().starts_with("410")) =>
                {
                    (id, revision, forked) = (uid(), 0, true);
                }
                // A referenced object is gone: save what is left.
                Err(e) if e.to_string().contains("invalid_object_ref") && dropped == 0 => {
                    let before = draft["media"].as_array().map_or(0, Vec::len)
                        + usize::from(draft["audio"].is_object());
                    let mut kept = vec![];
                    for item in draft["media"].as_array().cloned().unwrap_or_default() {
                        if self.media_present(&item["manifest"])? {
                            kept.push(item);
                        } else {
                            gone.push(item["manifest"]["object_id"].clone());
                        }
                    }
                    draft["media"] = json!(kept);
                    if draft["audio"].is_object()
                        && !self.media_present(&draft["audio"]["manifest"].clone())?
                    {
                        gone.push(draft["audio"]["manifest"]["object_id"].clone());
                        draft["audio"] = Value::Null;
                    }
                    let after = draft["media"].as_array().map_or(0, Vec::len)
                        + usize::from(draft["audio"].is_object());
                    dropped = before - after;
                    ensure!(dropped > 0, "invalid_object_ref");
                }
                Err(e) => return Err(e),
            }
        }
        anyhow::bail!("draft_conflict")
    }

    /// Deletes a draft on every device and frees its media that nothing else uses (another
    /// draft or a post keeps what it references: the server refuses those discards).
    pub fn delete_post_draft(&mut self, id: &str, release_media: bool) -> Result<Value> {
        self.drafts_account_only()?;
        let drafts = self.post_drafts()?;
        let refs = drafts
            .as_array()
            .and_then(|l| l.iter().find(|d| d["id"] == id))
            .map(|d| draft_object_refs(&d["draft"]))
            .unwrap_or_default();
        match self.call("DELETE", &format!("/records/{id}"), None, BTreeMap::new()) {
            Ok(_) => {}
            Err(e) if e.to_string().starts_with("404") || e.to_string().starts_with("503") => {}
            Err(e) => return Err(e),
        }
        if release_media {
            for object in &refs {
                let _ = self.call("DELETE", &format!("/media/{object}"), None, BTreeMap::new());
            }
        }
        Ok(json!({"deleted": true}))
    }

    /// Whether a post (or a rejected post kept for its appeal) already uses this object.
    pub fn post_media_attached(&mut self, manifest: &Value) -> Result<bool> {
        let id = text(&manifest["object_id"])?;
        Ok(self.get(&format!("/media/{id}"))?["attached"] == true)
    }

    /// The manifests a post from a draft uses, in order. `shared`: object ids other live drafts
    /// reference; `disclosed`: the item's key went to the server (upload-time public check);
    /// `known`: the item may already be used by a post (restored or reused from a draft). An
    /// item is copied under fresh keys when another draft shares it, a post already uses it, or
    /// its key was disclosed and the post is not public; otherwise it is used as it is.
    /// Returns `(manifests, copies)`; on failure the copies made so far are discarded.
    pub fn media_for_post(
        &mut self,
        items: &[(Value, bool, bool)],
        audience: &str,
        shared: &BTreeSet<String>,
    ) -> Result<(Vec<Value>, usize)> {
        let mut out = vec![];
        let mut copies: Vec<Value> = vec![];
        let result = (|| -> Result<()> {
            for (manifest, disclosed, known) in items {
                let ids = media::object_ids(manifest);
                let copy = (*disclosed && audience != "public")
                    || ids.iter().any(|i| shared.contains(i))
                    || (*known && self.post_media_attached(manifest)?);
                if copy {
                    let fresh = self.copy_post_media(manifest, audience == "public")?;
                    copies.push(fresh.clone());
                    out.push(fresh);
                } else {
                    out.push(manifest.clone());
                }
            }
            Ok(())
        })();
        if let Err(e) = result {
            for m in &copies {
                let _ = self.discard_media(m);
            }
            return Err(e);
        }
        Ok((out, copies.len()))
    }

    /// Object ids that live drafts other than `except` reference.
    pub fn draft_shared_objects(&mut self, except: Option<&str>) -> Result<BTreeSet<String>> {
        let drafts = self.post_drafts()?;
        Ok(drafts
            .as_array()
            .into_iter()
            .flatten()
            .filter(|d| except.is_none_or(|e| d["id"] != e))
            .flat_map(|d| draft_object_refs(&d["draft"]))
            .collect())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn manifest(object: &str, sha: &str) -> Value {
        json!({"v":1,"kind":"media","object_id":object,"key":"","prefix":"","context":{},"scope":"post",
            "size":10,"chunk_size":socialhub_crypto::stream::CHUNK_SIZE,"chunk_count":1,"mime":"image/jpeg","sha256":sha,
            "preview":{"object_id":format!("{object}-p")}})
    }

    #[test]
    fn refs_cover_every_variant_once() {
        let draft = json!({"media":[{"manifest":manifest("a","1")},{"manifest":manifest("a","1")}],
            "audio":{"manifest":{"object_id":"c"}}});
        assert_eq!(draft_object_refs(&draft), vec!["a", "a-p", "c"]);
    }

    #[test]
    fn finds_exact_bytes_only() {
        let drafts =
            json!([{"id":"d1","draft":{"media":[{"id":"x","manifest":manifest("a","abc")}]}}]);
        assert_eq!(find_draft_media(&drafts, "abc", 10).unwrap()["draft"], "d1");
        assert!(find_draft_media(&drafts, "abc", 11).is_none());
        assert!(find_draft_media(&drafts, "abd", 10).is_none());
    }

    #[test]
    fn rejects_unknown_audience_and_long_text() {
        assert!(validate_draft(&json!({"text":"hi","audience":"everyone"})).is_err());
        let long = "x".repeat(crate::MAX_POST_TEXT * 4 + 1);
        assert!(validate_draft(&json!({"text":long,"audience":"met"})).is_err());
        assert!(validate_draft(&json!({"text":"hi","audience":"met","media":[]})).is_ok());
    }
}
