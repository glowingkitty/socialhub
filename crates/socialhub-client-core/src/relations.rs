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

    /// End a connection; future private posts use a rotated key the peer never receives.
    pub fn disconnect(&mut self, peer_id: &str) -> Result<Value> {
        self.call(
            "DELETE",
            &format!("/connections/{peer_id}"),
            None,
            BTreeMap::new(),
        )?;
        // Guests have no audience keys (as in `accept_connection`): the server refuses the rotation.
        if self.is_anonymous() {
            return Ok(json!([]));
        }
        self.share_audiences()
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
