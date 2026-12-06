//! Profile links (docs/specs/profile-links.md, owner decision 6 Dec 2026).
//!
//! `<web>/u/<account id>#c=<code>&f=<fingerprint>`: the account's public profile with one stable
//! secret code. The code is [`link_token`] of the master key and the version; the server stores
//! only its hash. It never expires; [`Client::profile_link`] with `reset` moves to the next
//! version and the old link stops working. The fingerprint (the identity fingerprint the QR code
//! also carries) lets the opener check the identity the server returns before sealing anything.
//!
//! Anyone holding the code, guests included, may start a normal 1:1 chat with the owner
//! ([`Client::profile_link_chat`]). That never makes them connected ("met"). The sender's peer
//! card (the name they introduced themselves with) goes to the owner; the owner's card, with the
//! private name and the private profile key, goes to the sender only when the owner taps "Share
//! my private profile" ([`Client::share_private_profile`]).
use crate::{
    decoded,
    invite_links::{link_token, token_hash},
    text, Client, Transport,
};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};

/// Free key packages a device keeps while it has a profile link (each new link chat claims one;
/// the account pool holds 64).
pub const LINK_PACKAGES: usize = 8;

impl<T: Transport> Client<T> {
    /// The profile link: `{"id","code","version","fingerprint"}`. Creates the first code, and
    /// with `reset` replaces it (old links stop working).
    pub fn profile_link(&mut self, reset: bool) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        let master = decoded(&self.master).context("locked")?;
        let current = self.get("/profile-link")?;
        let mut version = current["link"]["version"].as_u64().unwrap_or(0);
        if reset || current["link"].is_null() {
            let mut attempt = 0;
            loop {
                let next = version + 1;
                let created = self.post_json(
                    "/profile-link",
                    json!({"version":next,"token_hash":token_hash(&link_token(&master, next))}),
                );
                match created {
                    Ok(_) => {
                        version = next;
                        break;
                    }
                    // Another device made or reset it at the same moment: take theirs.
                    Err(e) if e.to_string().contains("profile_link_version") && attempt == 0 => {
                        attempt += 1;
                        version = self.get("/profile-link")?["link"]["version"]
                            .as_u64()
                            .unwrap_or(0);
                        if !reset && version > 0 {
                            break;
                        }
                    }
                    Err(e) => return Err(e),
                }
            }
        }
        Ok(json!({
            "id": self.account["id"],
            "code": link_token(&master, version),
            "version": version,
            "fingerprint": self.own_fingerprint()?,
        }))
        .map(|link| {
            // Several people may write through the link before this device is online again:
            // keep spare key packages so each of their chats can add it (best effort).
            // New chats use the hybrid suite with anyone who has a PQ identity, so keep those too.
            let mut adapters = vec![self.adapter.clone()];
            if self.adapter != "openmls-pq" && self.bundle["pq"].is_object() {
                adapters.push("openmls-pq".into());
            }
            for adapter in adapters {
                let _ = self.top_up_packages(&adapter, LINK_PACKAGES);
            }
            link
        })
    }

    /// Start (or reopen) the chat with a profile link's owner: `{"chat_id","owner","new"}`.
    /// The server allows the pair's chat for this code; the owner's identity is checked against
    /// the link's fingerprint (when the link has one) and pinned. `existing` is a 1:1 chat with
    /// the owner this device already has: it is reused instead of making a second one.
    pub fn profile_link_chat(
        &mut self,
        code: &str,
        owner_id: Option<&str>,
        fingerprint: Option<&str>,
        existing: Option<&str>,
    ) -> Result<Value> {
        let mut body = json!({"token": code});
        if let Some(owner) = owner_id {
            body["owner_id"] = json!(owner);
        }
        let fingerprint = fingerprint.filter(|f| !f.is_empty());
        // Check the identity before the server records anything for this pair.
        if let Some(fp) = fingerprint {
            let opened = self.post_json("/profile-links/inspect", body.clone())?;
            ensure!(
                crate::pq::fingerprint_matches(&opened["owner"], fp)?,
                "verification_failed"
            );
        }
        let allowed = self.post_json("/profile-links/chat", body)?;
        let owner = allowed["owner"].clone();
        if let Some(fp) = fingerprint {
            ensure!(
                crate::pq::fingerprint_matches(&owner, fp)?,
                "verification_failed"
            );
        }
        self.pin(&owner)?;
        let owner_id = text(&owner["id"])?.to_owned();
        let chat_id = match existing.filter(|c| !c.is_empty()) {
            Some(chat) => chat.to_owned(),
            None => self.create_chat(std::slice::from_ref(&owner_id))?,
        };
        // The name this person introduced themselves with, so the owner sees who writes.
        if self.state["profile"]["username"].is_string() || self.own_private_name().is_some() {
            if !self.state["profile"]["version"].is_u64() {
                self.bump_card_version();
            }
            let _ = self.publish_peer_card(&owner_id);
        }
        self.persist()?;
        Ok(json!({"chat_id": chat_id, "owner": owner, "new": allowed["new"]}))
    }

    /// The owner of a profile link chat shares their private profile (private name, photo,
    /// background and the private profile key) with the person who wrote through the link.
    /// Nothing happens on its own: this is the owner's explicit choice.
    pub fn share_private_profile(&mut self, peer_id: &str) -> Result<Value> {
        let chats = self.get("/profile-links/chats")?;
        let linked = chats["received"]
            .as_array()
            .is_some_and(|r| r.iter().any(|id| id == peer_id));
        ensure!(
            linked || self.active_connection_ids().iter().any(|id| id == peer_id),
            "not_linked"
        );
        if !self.state["profile_shared"].is_object() {
            self.state["profile_shared"] = json!({});
        }
        self.state["profile_shared"][peer_id] = json!(true);
        if !self.state["profile"]["version"].is_u64() {
            self.bump_card_version();
        }
        // Send the card again even if this version went out before (without the profile).
        if let Some(sent) = self.state["cards_sent"].as_object_mut() {
            sent.remove(peer_id);
        }
        let published = self.publish_peer_card(peer_id)?;
        self.persist()?;
        Ok(json!({"shared": true, "published": published}))
    }

    /// Whether this account chose to share its private profile with `peer_id` through a link
    /// chat.
    pub(crate) fn profile_shared_with(&self, peer_id: &str) -> bool {
        self.state["profile_shared"][peer_id] == true
    }

    /// Peers that get this device's card because of profile link chats: owners whose link this
    /// account used, and senders this account shared its private profile with.
    pub(crate) fn link_card_peers(&mut self) -> Result<Vec<String>> {
        let chats = self.get("/profile-links/chats")?;
        let mut peers: Vec<String> = chats["sent"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|v| v.as_str().map(str::to_owned))
            .collect();
        for id in chats["received"].as_array().into_iter().flatten() {
            if let Some(id) = id.as_str().filter(|id| self.profile_shared_with(id)) {
                peers.push(id.to_owned());
            }
        }
        Ok(peers)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_code_is_stable_per_version_and_changes_on_reset() {
        let master = [7u8; 32];
        assert_eq!(link_token(&master, 1), link_token(&master, 1));
        assert_ne!(link_token(&master, 1), link_token(&master, 2));
        assert_eq!(link_token(&master, 1).len(), 43);
        assert_eq!(token_hash(&link_token(&master, 1)).len(), 64);
    }
}
