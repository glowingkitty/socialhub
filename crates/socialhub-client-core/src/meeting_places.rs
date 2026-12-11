//! "Where we met" between two connected people (Marco, 6 Dec 2026): either side may set or edit
//! it, and both end up with the latest edit. The place travels end to end in the peer card
//! (`meeting_place` with `meeting_place_at`, the edit time; peer_cards.rs merges by last edit).
//! This module keeps the contact entry linked to that connection (the private record with a
//! `socialhub-profile` account) in step with it, in both directions: an edit of the contact's
//! `met` field is shared with the person, and a newer edit from the person updates the contact.
use crate::contact_model::Edit;
use crate::{Client, Transport};
use anyhow::Result;
use serde_json::{json, Value};

/// The account kind that links a private contact record to a SocialHub person (`acct:<id>`).
const PROFILE_LINK: &str = "socialhub-profile";
const PERSON_PREFIX: &str = "acct:";

impl<T: Transport> Client<T> {
    /// Reconcile every active connection's linked contact with the agreed place (best effort per
    /// contact). `only` limits it to one contact id (after a save).
    pub fn reconcile_meeting_places(&mut self, only: Option<&str>) -> Result<()> {
        if self.is_anonymous() && self.token.is_null() {
            return Ok(());
        }
        let active: std::collections::BTreeSet<String> =
            self.active_connection_ids().into_iter().collect();
        if active.is_empty() {
            return Ok(());
        }
        // Contact places saved before this device knew that "where we met" is shared stay
        // private notes: only edits after that moment go to the person.
        let since = match self.state["meeting_places_since"].as_u64() {
            Some(ms) => ms,
            None => {
                let now = (self.wall_clock)();
                self.state["meeting_places_since"] = json!(now);
                now
            }
        };
        let ids = match only {
            Some(id) => vec![id.to_owned()],
            None => self.visible_ids(),
        };
        for id in ids {
            if self.contact_is_device_only(&id) {
                continue;
            }
            let Some(doc) = self.contact_doc(&id)? else {
                continue;
            };
            let Some(peer) = doc.live_accounts().iter().find_map(|a| {
                (a["kind"] == PROFILE_LINK)
                    .then(|| {
                        a["raw"]
                            .as_str()?
                            .strip_prefix(PERSON_PREFIX)
                            .map(str::to_owned)
                    })
                    .flatten()
            }) else {
                continue;
            };
            if !active.contains(&peer) {
                continue;
            }
            let contact_met = doc.field("met").clone();
            let contact_ms = doc.fields.get("met").map(|r| r.clock.ms).unwrap_or(0);
            let agreed_at = self.state["meeting_places_at"][&peer].as_u64();
            let agreed = self.state["shared_meeting_places"][&peer].clone();
            if agreed_at.is_some() && contact_met == agreed {
                continue;
            }
            match agreed_at {
                // The contact was edited after the last agreed edit (or, with nothing shared
                // yet, after "where we met" became shared): share it.
                Some(at) if contact_ms > at.max(since) => {
                    let _ = self.share_meeting_place(&peer, contact_met);
                }
                None if contact_met.is_object() && contact_ms > since => {
                    let _ = self.share_meeting_place(&peer, contact_met);
                }
                // The person's edit (or an older share) is newer: the contact shows it.
                Some(_) => {
                    let mut edit = Edit::default();
                    edit.fields.insert("met".into(), agreed);
                    let _ = self.contact_edit(Some(&id), edit, None, false);
                }
                None => {}
            }
        }
        Ok(())
    }

    /// The agreed place for a peer in the stored (core) form, or null.
    pub fn meeting_place_of(&self, peer_id: &str) -> Value {
        if self.state["meeting_places_at"][peer_id].is_u64() {
            self.state["shared_meeting_places"][peer_id].clone()
        } else {
            json!(null)
        }
    }
}
