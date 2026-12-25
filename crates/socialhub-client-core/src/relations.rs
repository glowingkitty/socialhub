//! Relationship changes on SocialHub connections. Ending a connection raises the server's
//! minimum audience versions; `share_audiences` then rotates both audience keys and grants
//! them only to the remaining people. Close friends are private (see `audience.rs`).
use crate::{Client, Transport};
use anyhow::Result;
use serde_json::{json, Value};
use std::collections::BTreeMap;

impl<T: Transport> Client<T> {
    pub fn follow(&mut self, account_id: &str) -> Result<Value> {
        self.post_json(&format!("/people/{account_id}/follow"), json!({}))
    }

    /// End a connection; future private posts use a rotated key the peer never receives, and
    /// the private-profile key is rotated too, so the former contact (and any old photo of a QR
    /// code) can't read later versions of the profile (docs/specs/privacy-architecture.md PA-3).
    pub fn disconnect(&mut self, peer_id: &str) -> Result<Value> {
        self.call(
            "DELETE",
            &format!("/connections/{peer_id}"),
            None,
            BTreeMap::new(),
        )?;
        if let Some(peers) = self.state["peer_profile_keys"].as_object_mut() {
            peers.remove(peer_id);
        }
        // Only once a profile exists; the rotation must never block ending a connection.
        if self.own_private()["published"] == true {
            let _ = self.rotate_profile_key();
        }
        self.share_audiences()
    }

    /// "Remove and block" after a QR scan (PA-30, Marco's decision B): end the connection, which
    /// rotates the profile key so the scanner opens no later version, then block them. What they
    /// already saw can't be taken back.
    pub fn remove_and_block(&mut self, peer_id: &str) -> Result<Value> {
        let removed = self.disconnect(peer_id);
        let blocked = self.block_account(peer_id)?;
        removed?;
        Ok(json!({"removed":true,"blocked":blocked}))
    }

    /// Own audience epochs by id → kind ("met"/"close"), to label one's own private posts.
    pub fn own_audience_kinds(&mut self) -> Result<BTreeMap<String, String>> {
        let own = self.get("/audiences/own")?;
        Ok(own["epochs"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|e| Some((e["id"].as_str()?.to_owned(), e["kind"].as_str()?.to_owned())))
            .collect())
    }
}
