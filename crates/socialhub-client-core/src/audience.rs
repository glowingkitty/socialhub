//! Private close friends and audience keys (docs/specs/posting.md).
//!
//! Each author has two audiences with independently random, versioned keys: everyone they
//! have met, and close friends. The close-friends list is end-to-end encrypted in the
//! author's own records (`close_friends`, padded to a fixed size bucket), never told to the
//! server. Every met connection receives an equally sized packet for every close-friends
//! version: close friends get the real key, everyone else a random decoy. The signed epoch
//! manifest carries a SHA-256 key check, so a recipient can tell which one it holds, and
//! optionally the previous version's key sealed under the new one (history for a newly
//! promoted friend). Changing the list rotates the close-friends key for every met
//! connection at once (one packet each, ≈ 0.3 s for 1,000 people), so neither a promotion nor
//! a demotion stands out.
//!
//! Link keys (docs/reports/post-quantum.md §7): each connection gets one random link key, sent
//! once in a signed grant (a hybrid X-Wing grant when they have a PQ identity) and kept by the
//! author sealed with the master key. A version's key then goes to each reader sealed under
//! that reader's link key (grant v3, XChaCha20-Poly1305 bound to author, reader and version),
//! about 400 bytes instead of 2 KB and no per-reader KEM or signature. The protection is the
//! same: only the author and that reader hold the link key, a removed reader gets no grant
//! for any later version, and anyone who could open the link could already open every grant to
//! that reader.
use crate::{array, crypto, digest, purpose, text, uid, Client, Transport};
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};

pub const CLOSE_FRIENDS: &str = "close_friends";
/// The encrypted close-friends record is padded to a multiple of this many bytes, so its
/// size does not reveal how many close friends someone has.
const PAD: usize = 4096;
/// Error for a close-friends post the reader is not a close friend for (it is hidden).
pub const NOT_IN_AUDIENCE: &str = "not_in_audience";

/// The key check stored in an epoch manifest: a SHA-256 commitment to the epoch's key.
pub fn key_check(epoch_id: &str, key: &Value) -> Result<String> {
    digest(&json!({"purpose":"audience-key-check","epoch_id":epoch_id,"key":key}))
}
fn chain_context(owner: &Value, epoch_id: &str, previous_id: &str) -> Value {
    purpose(
        "audience-chain",
        json!({"owner_id":owner,"epoch_id":epoch_id,"previous_epoch_id":previous_id}),
    )
}

impl<T: Transport> Client<T> {
    /// The close-friends list from the encrypted record (fetched fresh from the server).
    pub fn close_friends(&mut self) -> Result<BTreeSet<String>> {
        // Guests have no account records and no audiences of their own.
        if self.is_anonymous() {
            return Ok(BTreeSet::new());
        }
        let records = self.records(CLOSE_FRIENDS)?;
        let first = array(&records)?.first().cloned();
        let members: BTreeSet<String> = first
            .as_ref()
            .and_then(|r| r["data"]["members"].as_array())
            .into_iter()
            .flatten()
            .filter_map(|m| m.as_str().map(str::to_owned))
            .collect();
        self.state["close_friends"] = json!({
            "record_id": first.as_ref().map(|r| r["id"].clone()),
            "revision": first.as_ref().map(|r| r["revision"].clone()).unwrap_or(json!(0)),
            "members": members,
        });
        Ok(members)
    }
    /// The last known list without a request (for labels; mutations always refetch).
    pub fn cached_close_friends(&self) -> BTreeSet<String> {
        self.state["close_friends"]["members"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|m| m.as_str().map(str::to_owned))
            .collect()
    }
    fn save_close_friends(&mut self, members: &BTreeSet<String>) -> Result<()> {
        let mut payload = json!({"v":1,"members":members,"pad":""});
        let size = crate::canonical(&payload)?.len();
        payload["pad"] = json!("=".repeat(PAD - size % PAD));
        let id = self.state["close_friends"]["record_id"]
            .as_str()
            .map(str::to_owned);
        let revision = self.state["close_friends"]["revision"]
            .as_u64()
            .unwrap_or(0);
        let id = self.save_record(&payload, CLOSE_FRIENDS, id.as_deref(), revision)?;
        self.state["close_friends"] =
            json!({"record_id":id,"revision":revision+1,"members":members});
        Ok(())
    }

    /// Mark a connection as close friend (or back to met). `share_history` lets a new close
    /// friend read earlier close-friends posts. Rotates the close-friends key for everyone met
    /// (equal packets), so the server cannot tell who changed. Returns the audience epochs.
    pub fn set_close(&mut self, peer_id: &str, close: bool, share_history: bool) -> Result<Value> {
        self.set_close_many(&[(peer_id.to_owned(), close, share_history)])
    }

    /// Many close-friend changes at once: one record write and one rotation for all of them.
    /// History is shared unless a newly promoted person was added without it.
    pub fn set_close_many(&mut self, changes: &[(String, bool, bool)]) -> Result<Value> {
        let peers: BTreeSet<String> = self
            .connections_synced()?
            .iter()
            .filter_map(|c| c["peer"]["id"].as_str().map(str::to_owned))
            .collect();
        let mut members = self.close_friends()?;
        let before = members.clone();
        let mut history = true;
        for (peer, close, share) in changes {
            ensure!(peers.contains(peer), "connection_unknown");
            if *close {
                if members.insert(peer.clone()) && !share {
                    history = false;
                }
            } else {
                members.remove(peer);
            }
        }
        if members == before {
            return self.share_audiences_with(false);
        }
        // A promotion adds someone and a demotion must exclude someone: both rotate, the same
        // way. The chain only helps current members (a demoted friend never gets the new key).
        self.save_close_friends(&members)?;
        // A home address for close friends only: every connection gets a new card.
        self.home_card_changed()?;
        self.birthday_audience_changed();
        self.event_marks_audience_changed();
        self.rotate(&["close"], history)?;
        self.share_audiences_with(false)
    }

    /// Create a fresh version of the given audiences now, with one packet per active
    /// connection (close friends: the real key or a decoy). `history` chains the previous
    /// close-friends key into the new version.
    pub fn rotate(&mut self, kinds: &[&str], history: bool) -> Result<Vec<Value>> {
        let own = self.query("/audiences/own", "compact", "true")?;
        let epochs: Vec<Value> = array(&own["epochs"])?.clone();
        let peers = self.connections_synced()?;
        let members = if kinds.contains(&"close") {
            self.close_friends()?
        } else {
            BTreeSet::new()
        };
        let mut created = vec![];
        for kind in kinds {
            let previous = epochs
                .iter()
                .filter(|e| e["kind"] == *kind)
                .max_by_key(|e| e["version"].as_u64().unwrap_or(0))
                .cloned();
            let old = previous
                .as_ref()
                .and_then(|e| e["version"].as_u64())
                .unwrap_or(0);
            created.push(self.create_epoch(
                kind,
                old,
                previous.as_ref().filter(|_| history && *kind == "close"),
                &peers,
                &members,
            )?);
        }
        Ok(created)
    }

    /// One new audience version: owner envelope, key check, optional chain and packets.
    pub(crate) fn create_epoch(
        &mut self,
        kind: &str,
        old: u64,
        previous: Option<&Value>,
        peers: &[Value],
        members: &BTreeSet<String>,
    ) -> Result<Value> {
        let (body, key, epoch) =
            self.prepare_audience_epoch(kind, old, previous, peers, members, None)?;
        self.post_json("/audiences", body)?;
        let id = text(&epoch["id"])?;
        self.state["audience_pq"][id] = json!(epoch["manifest"]["message"]["pq"] == true);
        self.audience_cache.insert(id.to_owned(), key);
        Ok(epoch)
    }

    pub(crate) fn prepare_audience_epoch(
        &mut self,
        kind: &str,
        old: u64,
        previous: Option<&Value>,
        peers: &[Value],
        members: &BTreeSet<String>,
        frozen_for: Option<&str>,
    ) -> Result<(Value, Value, Value)> {
        let id = uid();
        let key = crypto(json!({}), "random_key")?["key"].clone();
        let owner = crypto(
            json!({"key":self.master,"plaintext":key,"context":purpose("audience-owner",json!({"owner_id":self.account["id"],"epoch_id":id,"kind":kind}))}),
            "seal",
        )?;
        let check = key_check(&id, &key)?;
        let version = if frozen_for.is_some() { old } else { old + 1 };
        let chain = match previous {
            Some(p) => {
                let prev_key = self.own_epoch_key(p)?;
                let prev_id = text(&p["id"])?.to_owned();
                Some(crypto(
                    json!({"key":key,"plaintext":prev_key,"context":chain_context(&self.account["id"],&id,&prev_id)}),
                    "seal",
                )?)
            }
            None => None,
        };
        let mut manifest = purpose(
            "audience-epoch",
            json!({"owner_id":self.account["id"],"epoch_id":id,"kind":kind,"version":version,"owner_envelope":owner,"key_check":check}),
        );
        if let Some(c) = &chain {
            manifest["previous"] = c.clone();
        }
        if let Some(post) = frozen_for {
            manifest["frozen_for"] = json!(post);
        }
        self.ensure_links(peers)?;
        let mut packets: Vec<Value> = Vec::with_capacity(peers.len());
        let mut all_pq = true;
        for c in peers {
            let p = &c["peer"];
            let real = kind == "met" || p["id"].as_str().is_some_and(|i| members.contains(i));
            let k = if real {
                key.clone()
            } else {
                crypto(json!({}), "random_key")?["key"].clone()
            };
            let (packet, pq) = self.audience_packet(
                p,
                &k,
                purpose(
                    "audience-grant",
                    json!({"author_id":self.account["id"],"recipient_id":p["id"],"epoch_id":id}),
                ),
            )?;
            all_pq &= pq;
            packets.push(packet);
        }
        // Whether every grant of this version is post-quantum (PQ catch-up rotation, `pq.rs`).
        if all_pq {
            manifest["pq"] = json!(true);
        }
        let mut body = json!({"id":id,"kind":kind,"expected_version":old,"owner_envelope":owner,"signature":self.sign(&manifest,false)?,"grants":packets,"key_check":check});
        if all_pq {
            body["pq"] = json!(true);
        }
        if let Some(c) = chain {
            body["previous"] = c;
        }
        let epoch = json!({"id":id,"kind":kind,"version":version,"owner_envelope":owner,
                          "manifest":{"message":manifest,"signature":body["signature"]}});
        Ok((body, key, epoch))
    }

    /// Make sure every connection in `peers` has a usable link key: one exists, and it is
    /// hybrid if they have a PQ identity (a classical link is replaced once they do). Links
    /// another device of this account made are loaded first; the rest are created and sent
    /// (2,000 per request).
    pub(crate) fn ensure_links(&mut self, peers: &[Value]) -> Result<()> {
        let needs = |c: &Self, peer: &Value| {
            let link = &c.state["audience_links"][peer["id"].as_str().unwrap_or_default()];
            !(link.is_object() && (link["pq"] == true || !c.peer_has_pq(peer)))
        };
        if !peers.iter().any(|c| needs(self, &c["peer"])) {
            return Ok(());
        }
        let wanted: Vec<String> = peers
            .iter()
            .filter(|c| needs(self, &c["peer"]))
            .filter_map(|c| c["peer"]["id"].as_str().map(str::to_owned))
            .collect();
        self.load_own_links(&wanted)?;
        let missing: Vec<Value> = peers
            .iter()
            .map(|c| c["peer"].clone())
            .filter(|p| needs(self, p))
            .collect();
        let mut items = Vec::with_capacity(missing.len());
        for peer in &missing {
            let id = uid();
            let peer_id = text(&peer["id"])?.to_owned();
            let key = crypto(json!({}), "random_key")?["key"].clone();
            let context = purpose(
                "audience-link",
                json!({"author_id":self.account["id"],"recipient_id":peer_id,"link_id":id}),
            );
            let packet = self.grant_packet(&key, peer, context)?;
            let pq = packet["message"]["grant"]["v"] == 2;
            let owner_envelope = crypto(
                json!({"key":self.master,"plaintext":key,"context":self.link_owner_context(&id, &peer_id)}),
                "seal",
            )?;
            items.push((
                json!({"id":id,"peer_id":peer_id,"packet":packet,"owner_envelope":owner_envelope}),
                json!({"id":id,"key":key,"pq":pq}),
            ));
        }
        for chunk in items.chunks(2000) {
            let links: Vec<Value> = chunk.iter().map(|(l, _)| l.clone()).collect();
            self.post_json("/audiences/links", json!({ "links": links }))?;
            for (link, entry) in chunk {
                self.state["audience_links"][text(&link["peer_id"])?] = entry.clone();
            }
        }
        self.persist()
    }

    /// This account's links from the server (made by any of its devices), opened with the
    /// master key. A hybrid link wins over a classical one for the same connection.
    fn load_own_links(&mut self, peers: &[String]) -> Result<()> {
        // A few new connections: ask for just their links; many (a new device): all of them.
        let r = if peers.len() <= 100 {
            self.query("/audiences/links", "peer_ids", &peers.join(","))?
        } else {
            self.get("/audiences/links")?
        };
        for l in array(&r["links"])? {
            let (id, peer) = (text(&l["id"])?, text(&l["peer_id"])?);
            let current = &self.state["audience_links"][peer];
            if current["id"] == l["id"] || (current["pq"] == true && l["pq"] != true) {
                continue;
            }
            let key = crypto(
                json!({"key":self.master,"envelope":l["owner_envelope"],"context":self.link_owner_context(id, peer)}),
                "open",
            )?["plaintext"]
                .clone();
            self.state["audience_links"][peer] = json!({"id":id,"key":key,"pq":l["pq"] == true});
        }
        Ok(())
    }
    fn link_owner_context(&self, link_id: &str, peer_id: &str) -> Value {
        purpose(
            "audience-link-owner",
            json!({"owner_id":self.account["id"],"recipient_id":peer_id,"link_id":link_id}),
        )
    }

    /// The packet that carries `key` to `peer` for an audience version, and whether it is
    /// post-quantum. With a usable link key: a v3 grant sealed under it (unsigned; the AEAD and
    /// the signed link authenticate it). Otherwise a signed grant to their receiving key.
    pub(crate) fn audience_packet(
        &self,
        peer: &Value,
        key: &Value,
        context: Value,
    ) -> Result<(Value, bool)> {
        let link = &self.state["audience_links"][text(&peer["id"])?];
        if link.is_object() && (link["pq"] == true || !self.peer_has_pq(peer)) {
            let sealed = crypto(
                json!({"key":link["key"],"plaintext":key,"context":context}),
                "seal",
            )?;
            let grant = json!({"v":3,"link":link["id"],"nonce":sealed["nonce"],"ciphertext":sealed["ciphertext"]});
            return Ok((
                json!({"message":{"context":context,"grant":grant},"signature":""}),
                link["pq"] == true,
            ));
        }
        let packet = self.grant_packet(key, peer, context)?;
        let pq = packet["message"]["grant"]["v"] == 2;
        Ok((packet, pq))
    }

    /// A reader's link key from `author`: from this device's cache, or from the signed link
    /// packet the server returns with a v3 grant (checked against its context and signature,
    /// then opened with this account's receiving key).
    pub(crate) fn link_key(
        &mut self,
        author: &Value,
        packet: &Value,
        link_id: &str,
    ) -> Result<Value> {
        if let Some(key) = self.state["link_keys"][link_id].as_str() {
            return Ok(json!(key));
        }
        let expected = purpose(
            "audience-link",
            json!({"author_id":author["id"],"recipient_id":self.account["id"],"link_id":link_id}),
        );
        ensure!(packet["message"]["context"] == expected, "wrong_grant");
        crate::verify_packet(author, packet)?;
        let key = self.open_grant(&packet["message"]["grant"], &expected)?;
        self.state["link_keys"][link_id] = key.clone();
        Ok(key)
    }

    /// The key a missing grant carries: the real key for met, and for close friends only for
    /// a member and the newest version (anyone else gets a decoy of the same size).
    pub(crate) fn grant_key_for(
        &mut self,
        epoch: &Value,
        latest_close: Option<&str>,
        recipient: &str,
        members: &BTreeSet<String>,
    ) -> Result<Value> {
        let real = epoch["kind"] == "met"
            || (members.contains(recipient) && epoch["id"].as_str() == latest_close);
        if real {
            self.own_epoch_key(epoch)
        } else {
            Ok(crypto(json!({}), "random_key")?["key"].clone())
        }
    }

    /// Verify an epoch manifest from `author` and return its message.
    pub(crate) fn epoch_manifest(&self, author: &Value, entry: &Value) -> Result<Value> {
        let m = &entry["manifest"];
        if m.is_null() {
            return Ok(Value::Null);
        }
        crate::verify_packet(author, m)?;
        let msg = &m["message"];
        ensure!(
            msg["epoch_id"] == entry["epoch_id"]
                && msg["owner_id"] == author["id"]
                && msg["purpose"] == "audience-epoch",
            "wrong_grant"
        );
        Ok(msg.clone())
    }

    /// Walk an author's close-friends chain from the newest version this account holds the
    /// real key for down to `epoch_id` (history shared with a promoted friend).
    pub(crate) fn chained_key(&mut self, author_id: &str, epoch_id: &str) -> Result<Value> {
        let r = self.query(&format!("/audiences/of/{author_id}"), "kind", "close")?;
        let author = self.person(author_id)?;
        let entries = array(&r["epochs"])?.clone();
        let mut by_version: BTreeMap<u64, (String, Value)> = BTreeMap::new();
        for e in &entries {
            let msg = self.epoch_manifest(&author, e)?;
            by_version.insert(
                e["version"].as_u64().context("invalid_record")?,
                (text(&e["epoch_id"])?.to_owned(), msg),
            );
        }
        let target = by_version
            .iter()
            .find(|(_, (id, _))| id == epoch_id)
            .map(|(v, _)| *v)
            .context(NOT_IN_AUDIENCE)?;
        // Newest real key at or above the target.
        let mut found: Option<(u64, Value)> = None;
        for e in entries.iter() {
            let v = e["version"].as_u64().unwrap_or(0);
            if v < target {
                break;
            }
            let id = text(&e["epoch_id"])?.to_owned();
            let key = match self.audience_cache.get(&id).cloned() {
                Some(k) if !k.is_null() => Some(k),
                Some(_) => None,
                None => {
                    let mut entry = e.clone();
                    entry["author"] = author.clone();
                    self.open_audience_grant(&entry, &json!(author_id))
                        .ok()
                        .filter(|k| !k.is_null())
                }
            };
            if let Some(k) = key {
                found = Some((v, k));
                break;
            }
        }
        let Some((mut version, mut key)) = found else {
            bail!(NOT_IN_AUDIENCE)
        };
        while version > target {
            let (id, msg) = by_version.get(&version).context(NOT_IN_AUDIENCE)?.clone();
            let (prev_id, prev_msg) = by_version
                .get(&(version - 1))
                .context(NOT_IN_AUDIENCE)?
                .clone();
            ensure!(!msg["previous"].is_null(), NOT_IN_AUDIENCE);
            let prev = crypto(
                json!({"key":key,"envelope":msg["previous"],"context":chain_context(&json!(author_id),&id,&prev_id)}),
                "open",
            )
            .map_err(|_| anyhow::anyhow!(NOT_IN_AUDIENCE))?["plaintext"]
                .clone();
            if let Some(check) = prev_msg["key_check"].as_str() {
                ensure!(key_check(&prev_id, &prev)? == check, "wrong_grant");
            }
            self.audience_cache.insert(prev_id, prev.clone());
            key = prev;
            version -= 1;
        }
        Ok(key)
    }
}
