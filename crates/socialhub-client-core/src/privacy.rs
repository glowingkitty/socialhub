//! Data subject rights on the device: export what the server holds (decrypted here, where the
//! keys are) and delete the identity. Platforms add their own device data and media files and
//! build the archive (docs/specs/privacy.md).
use crate::{text, Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Value};

/// Schema of the device-side export document (`export.json` in the archive).
pub const EXPORT_SCHEMA: &str = "socialhub.export";
pub const EXPORT_VERSION: u32 = 1;
/// Pages of own posts read for an export (30 per page): at most 3,000 posts.
const MAX_POST_PAGES: usize = 100;

/// `true` when an error means this identity was deleted (on this or another device): the
/// platform wipes all local data.
pub fn is_account_deleted(error: &anyhow::Error) -> bool {
    error.to_string().contains("account_deleted")
}

impl<T: Transport> Client<T> {
    /// Everything the server holds for this identity, with the end-to-end encrypted parts
    /// opened: contacts, the names connected people shared, own posts, events and
    /// projects (media as manifests).
    pub fn export_server(&mut self) -> Result<Value> {
        let server = self.get("/me/export")?;
        let contacts = self.contacts_list().unwrap_or_else(|_| json!([]));
        let peer_names = self.peer_names();
        let peer_private_names = self.peer_private_names();
        let peer_home_addresses = self.peer_home_addresses();
        let home_address = self.home_address_view();
        let mut posts = vec![];
        let (mut events, mut projects) = (json!([]), json!([]));
        if !self.is_anonymous() {
            let me = text(&self.account["id"])?.to_owned();
            let mut before = None;
            for _ in 0..MAX_POST_PAGES {
                let page = self.author_page(&me, before, 30)?;
                posts.extend(page["posts"].as_array().cloned().unwrap_or_default());
                match page["next_cursor"].as_i64() {
                    Some(next) if Some(next) != before => before = Some(next),
                    _ => break,
                }
            }
            // Own events and projects, opened (private ones are end-to-end encrypted).
            events = self
                .author_items(&me, "event")
                .unwrap_or_else(|_| json!([]));
            projects = self
                .author_items(&me, "project")
                .unwrap_or_else(|_| json!([]));
        }
        // What is still waiting to be sent. An export that can't read it fails instead of
        // leaving it out without a word.
        let scheduled_messages = self.scheduled_messages(None)?["items"].clone();
        let scheduled_posts = if self.is_anonymous() {
            vec![]
        } else {
            let listing = self.get("/scheduled-posts")?;
            self.open_posts(&listing["items"])?
        };
        let mut chats = serde_json::Map::new();
        for (id, history) in self.state["history"].as_object().into_iter().flatten() {
            chats.insert(id.clone(), history.clone());
        }
        Ok(json!({
            "server": server,
            "decrypted": {"contacts": contacts, "peer_names": peer_names, "peer_private_names": peer_private_names, "peer_home_addresses": peer_home_addresses, "home_address": home_address, "posts": posts, "events": events, "projects": projects, "scheduled_messages": scheduled_messages, "scheduled_posts": scheduled_posts, "chats": chats},
            "deleted_peers": self.state["deleted_peers"].clone(),
        }))
    }
    /// How to confirm a deletion: `{kind, methods, passkey?, email?}`.
    pub fn delete_options(&mut self) -> Result<Value> {
        self.post_json("/me/delete/options", json!({}))
    }
    /// Email a deletion code to the account (when it has no passkey or authenticator app).
    pub fn delete_email_code(&mut self) -> Result<Value> {
        self.post_json("/me/delete/email-code", json!({}))
    }
    /// Delete this identity on the server. `reauth` is `{}` for a guest, otherwise
    /// `{method:"passkey", passkey:{challenge_id, credential}}`, `{method:"authenticator", code}`
    /// or `{method:"email", verification_id, code}`. On success the session is forgotten; the
    /// platform then wipes the device.
    pub fn delete_account(&mut self, reauth: &Value) -> Result<Value> {
        let mut body = json!({"confirm":"DELETE"});
        for key in ["method", "code", "verification_id", "passkey"] {
            if !reauth[key].is_null() {
                body[key] = reauth[key].clone();
            }
        }
        let result = self.post_json("/me/delete", body)?;
        ensure!(result["deleted"] == true, "delete_failed");
        self.forget_identity();
        Ok(result)
    }
    /// Whether the server says this identity was deleted (asked after a failed sign-in).
    pub fn identity_deleted(&mut self) -> Result<bool> {
        let id = text(&self.account["id"])?.to_owned();
        Ok(self.get(&format!("/accounts/{id}/deleted"))?["deleted"] == true)
    }
    /// Drop the session and everything the journal holds (keys stay with the platform, which
    /// deletes its own storage).
    pub fn forget_identity(&mut self) {
        self.token = Value::Null;
        self.account = Value::Null;
        self.email = Value::Null;
        self.revision = Value::Null;
        self.history_indexes.clear();
        self.state = json!({"groups":{},"history":{},"packages":{},"package_state":null,"cursor":{},"outbox":null,"peers":{}});
        self.audience_cache_clear();
    }
    /// Connected people who deleted their account (from connection sync): shown as
    /// "deleted account"; their keys are dropped.
    pub fn record_removed_peers(&mut self, removed: &Value) {
        let mut any = false;
        for row in removed.as_array().into_iter().flatten() {
            let Some(id) = row["peer_id"].as_str() else {
                continue;
            };
            if !self.state["deleted_peers"].is_object() {
                self.state["deleted_peers"] = json!({});
            }
            self.state["deleted_peers"][id] = json!({"reason": row["reason"]});
            if let Some(rows) = self.state["connections"]["rows"].as_object_mut() {
                rows.remove(id);
            }
            if let Some(peers) = self.state["peers"].as_object_mut() {
                peers.remove(id);
            }
            for key in ["peer_names", "peer_private_names", "peer_home_addresses"] {
                if let Some(names) = self.state[key].as_object_mut() {
                    names.remove(id);
                }
            }
            any = true;
        }
        if any {
            self.audience_cache_clear();
        }
    }
    /// Ids of connected people who deleted their account.
    pub fn deleted_peers(&self) -> Vec<String> {
        self.state["deleted_peers"]
            .as_object()
            .map(|o| o.keys().cloned().collect())
            .unwrap_or_default()
    }
}
