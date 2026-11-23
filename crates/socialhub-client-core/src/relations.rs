//! Relationship changes on SocialHub connections. Changing who is a close friend, or ending a
//! connection, raises the server's minimum audience versions; `share_audiences` then rotates
//! to a fresh epoch key and grants it only to the remaining members (key rotation).
use crate::{Client, Transport};
use anyhow::Result;
use serde_json::{json, Value};
use std::collections::BTreeMap;

impl<T: Transport> Client<T> {
    pub fn follow(&mut self, account_id: &str) -> Result<Value> {
        self.post_json(&format!("/people/{account_id}/follow"), json!({}))
    }

    /// Mark a connection as close friend (or back to met). `share_history` decides whether
    /// they may read earlier close-friends posts. Returns the current audience epochs.
    ///
    /// Incremental: only the grants this change makes missing are sent (with history: the
    /// earlier close epochs for this one person). A change that needs a new close key (a
    /// demotion, or a new friend without history) rotates lazily, before the next close-friends
    /// post; the server refuses that post until it has happened.
    pub fn set_close(&mut self, peer_id: &str, close: bool, share_history: bool) -> Result<Value> {
        self.call(
            "PUT",
            &format!("/connections/{peer_id}/close"),
            Some(json!({"close":close,"share_history":share_history})),
            BTreeMap::new(),
        )?;
        self.share_audiences_with(false)
    }

    /// Many close-friend changes at once (`(peer_id, close, share_history)`, e.g. an import or a
    /// settings screen with many toggles): one request, one transaction, and at most one key
    /// rotation for all of them (lazy, as in `set_close`), instead of one per change.
    pub fn set_close_many(&mut self, changes: &[(String, bool, bool)]) -> Result<Value> {
        for chunk in changes.chunks(1000) {
            let body: Vec<Value> = chunk
                .iter()
                .map(|(peer, close, history)| {
                    json!({"peer_id":peer,"close":close,"share_history":history})
                })
                .collect();
            self.call(
                "PUT",
                "/connections/close",
                Some(json!({"changes":body})),
                BTreeMap::new(),
            )?;
        }
        self.share_audiences_with(false)
    }

    /// End a connection; future private posts use a rotated key the peer never receives.
    pub fn disconnect(&mut self, peer_id: &str) -> Result<Value> {
        self.call(
            "DELETE",
            &format!("/connections/{peer_id}"),
            None,
            BTreeMap::new(),
        )?;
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
