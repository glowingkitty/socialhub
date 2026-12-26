//! Profile picture likes, replies and history (docs/specs/profile-picture-history.md).
//!
//! The server lists the pictures a viewer may see and serves the plaintext ones. A past private
//! picture stays end-to-end encrypted and keeps only its large variant: its key is in the
//! owner's encrypted `private_profile` record (`history`, every past private picture) and, for
//! the ones set to "People I've met", in the peer cards (`history`, newest [`CARD_HISTORY`]).
use crate::{encoded, text, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// Past private pictures a peer card carries at most (newest first).
pub const CARD_HISTORY: usize = 24;
const VISIBILITIES: [&str; 3] = ["owner", "met", "everyone"];

/// A past private picture as the owner's record or a peer card carries it: its picture id,
/// check id and the large variant's manifest (with its key).
pub(crate) fn valid_history_entry(entry: &Value) -> bool {
    entry["id"]
        .as_str()
        .is_some_and(|id| !id.is_empty() && id.len() <= 64)
        && entry["check_id"].is_string()
        && crate::media::validate_manifest(&entry["large"]).is_ok()
}

/// The valid entries of a received `history` list (at most [`CARD_HISTORY`]).
pub(crate) fn card_history_of(value: &Value) -> Value {
    json!(value
        .as_array()
        .into_iter()
        .flatten()
        .filter(|e| valid_history_entry(e))
        .take(CARD_HISTORY)
        .map(|e| json!({"id": e["id"], "check_id": e["check_id"], "large": e["large"]}))
        .collect::<Vec<_>>())
}

/// A reply's reference to a profile picture (`{"owner","picture"}`), or None when invalid.
pub fn picture_reference(owner: &str, picture: &str) -> Option<Value> {
    let ok = |s: &str| {
        !s.is_empty()
            && s.len() <= 64
            && s.chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
    };
    (ok(owner) && ok(picture)).then(|| json!({"owner": owner, "picture": picture}))
}

impl<T: Transport> Client<T> {
    fn own_history(&self) -> Vec<Value> {
        self.state["profile"]["history"]
            .as_array()
            .cloned()
            .unwrap_or_default()
    }

    fn save_history(&mut self, history: Vec<Value>) -> Result<()> {
        let value = if history.is_empty() {
            Value::Null
        } else {
            json!(history)
        };
        self.store_private_field("history", value)
    }

    /// The past private pictures the next peer cards carry: the ones set to People I've met.
    pub(crate) fn card_history(&self) -> Value {
        json!(self
            .own_history()
            .iter()
            .filter(|e| e["visibility"] == "met" && valid_history_entry(e))
            .take(CARD_HISTORY)
            .map(|e| json!({"id": e["id"], "check_id": e["check_id"], "large": e["large"]}))
            .collect::<Vec<_>>())
    }

    /// The current private picture (`replaced`, its record entry) became the past picture `id`:
    /// keep its large variant's key, visible only to the owner.
    pub(crate) fn private_picture_retired(&mut self, id: &Value, replaced: &Value) -> Result<()> {
        let Some(id) = id.as_str() else {
            return Ok(());
        };
        if !crate::profile_image::valid_private_image(replaced) {
            return Ok(());
        }
        let mut history = self.own_history();
        history.retain(|e| e["id"] != id);
        history.insert(
            0,
            json!({"id": id, "check_id": replaced["check_id"], "large": replaced["large"], "visibility": "owner"}),
        );
        self.save_history(history)
    }

    /// A past private picture is current again (Restore previous picture): it leaves the history.
    pub(crate) fn private_picture_restored(&mut self, check_id: &Value) -> Result<()> {
        let mut history = self.own_history();
        let before = history.len();
        history.retain(|e| e["check_id"] != *check_id);
        if history.len() != before {
            self.save_history(history)?;
        }
        Ok(())
    }

    fn person_id(&self, person: &str) -> String {
        if person == "me" {
            self.account["id"].as_str().unwrap_or("").to_owned()
        } else {
            person.to_owned()
        }
    }

    /// The keys this device holds for a past private picture of `owner`.
    fn history_entry(&self, owner: &str, picture: &str) -> Option<Value> {
        let list = if owner == self.account["id"].as_str().unwrap_or("") {
            self.state["profile"]["history"].clone()
        } else {
            self.state["peer_history"][owner].clone()
        };
        list.as_array()?
            .iter()
            .find(|e| e["id"] == picture && valid_history_entry(e))
            .cloned()
    }

    /// The pictures of `person` this account may see, current first, then past ones newest
    /// first: `{"pictures":[{id, kind, current, encrypted, sizes, ai, set_at, retired_at,
    /// likes, liked, visibility?}]}`. Encrypted ones are listed only when this device holds
    /// their keys.
    pub fn profile_pictures(&mut self, person: &str) -> Result<Value> {
        let id = self.person_id(person);
        let me = self.account["id"].as_str().unwrap_or("").to_owned();
        let r = self.get(&format!("/people/{id}/profile-pictures"))?;
        let mut out = vec![];
        for p in r["pictures"].as_array().into_iter().flatten() {
            let mut p = p.clone();
            if p["encrypted"] == true {
                let held = if p["current"] == true {
                    let image = if id == me {
                        &self.state["profile"]["image"]
                    } else {
                        &self.state["peer_images"][&id]
                    };
                    image.is_object() && image["check_id"] == p["check_id"]
                } else {
                    self.history_entry(&id, p["id"].as_str().unwrap_or(""))
                        .is_some()
                };
                if !held {
                    continue;
                }
                // Only the large variant of a past picture is kept.
                if p["current"] != true {
                    p["sizes"] = json!(1);
                }
            }
            if let Some(o) = p.as_object_mut() {
                o.remove("check_id");
            }
            out.push(p);
        }
        Ok(json!({ "pictures": out }))
    }

    /// Bytes of one listed picture of `person` (`size`: small, medium or large; a past picture
    /// always gives its large variant, the only one kept). An encrypted one is decrypted here and
    /// verified against its check, like the current private picture.
    pub fn profile_picture_image(
        &mut self,
        person: &str,
        picture: &str,
        size: &str,
    ) -> Result<Vec<u8>> {
        let id = self.person_id(person);
        if let Some(entry) = self.history_entry(&id, picture) {
            return self.decrypt_checked(&id, &entry["check_id"], &entry["large"]);
        }
        let r = self.request(crate::Request {
            method: "GET".into(),
            path: format!("/profile-pictures/{picture}/image"),
            query: BTreeMap::from([("size".into(), size.into())]),
            ..Default::default()
        })?;
        if r.status == 200 {
            return Ok(r.body);
        }
        // The current private picture: the same bytes as `profile_image`.
        let list = self.get(&format!("/people/{id}/profile-pictures"))?;
        let current_private = list["pictures"]
            .as_array()
            .into_iter()
            .flatten()
            .any(|p| p["id"] == picture && p["current"] == true && p["kind"] == "private");
        ensure!(current_private, "404: profile_picture_unavailable");
        self.profile_image(person, "private", size)
    }

    fn decrypt_checked(
        &mut self,
        owner: &str,
        check_id: &Value,
        manifest: &Value,
    ) -> Result<Vec<u8>> {
        crate::media::validate_manifest(manifest)?;
        let check = self.get(&format!("/images/checks/{}", text(check_id)?))?;
        ensure!(
            check["ok"] == true
                && check["kind"] == "private"
                && check["account_id"] == owner
                && check["sha256s"]
                    .as_array()
                    .context("invalid_check")?
                    .contains(&manifest["sha256"]),
            "profile_image_not_checked"
        );
        let mut out = vec![];
        self.download_media(
            manifest,
            &mut |b| {
                out.extend_from_slice(b);
                Ok(())
            },
            &mut crate::media::NoCache,
        )?;
        Ok(out)
    }

    /// Who may see one of your past pictures: `owner`, `met` or `everyone`. An encrypted one set
    /// to everyone is revealed: its large variant is decrypted here and uploaded in plaintext
    /// (the server checks it is the checked picture and matches it against known CSAM again).
    pub fn set_profile_picture_visibility(
        &mut self,
        picture: &str,
        visibility: &str,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        ensure!(VISIBILITIES.contains(&visibility), "invalid_visibility");
        let me = self.account["id"].as_str().unwrap_or("").to_owned();
        let entry = self.history_entry(&me, picture);
        let mut body = json!({"visibility": visibility});
        if let (Some(entry), "everyone") = (&entry, visibility) {
            let bytes = self.decrypt_checked(&me, &entry["check_id"], &entry["large"])?;
            body["variants"] = json!([encoded(&bytes)]);
        }
        let r = self.call(
            "PUT",
            &format!("/me/profile-pictures/{picture}"),
            Some(body),
            BTreeMap::new(),
        )?;
        if entry.is_some() {
            let mut history = self.own_history();
            if r["encrypted"] == false {
                // Revealed: the server serves it now; its key isn't needed any more.
                history.retain(|e| e["id"] != picture);
            } else {
                for e in history.iter_mut().filter(|e| e["id"] == picture) {
                    e["visibility"] = json!(visibility);
                }
            }
            self.save_history(history)?;
        }
        Ok(json!({"id": picture, "visibility": visibility}))
    }

    /// Delete one of your past pictures completely (its file or encrypted media and its likes).
    pub fn delete_profile_picture(&mut self, picture: &str) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        self.call(
            "DELETE",
            &format!("/me/profile-pictures/{picture}"),
            None,
            BTreeMap::new(),
        )?;
        let mut history = self.own_history();
        let before = history.len();
        history.retain(|e| e["id"] != picture);
        if history.len() != before {
            self.save_history(history)?;
        }
        Ok(json!({"deleted": picture}))
    }

    /// Like or unlike a picture you can see (accounts; not your own).
    pub fn like_profile_picture(&mut self, picture: &str, liked: bool) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        // The owner sees who liked a picture, so not in lockdown (docs/specs/lockdown.md LD-19).
        ensure!(!liked || !self.lockdown_cached(), "lockdown_picture_like");
        let path = format!("/profile-pictures/{picture}/like");
        if liked {
            self.post_json(&path, json!({}))
        } else {
            self.call("DELETE", &path, None, BTreeMap::new())
        }
    }

    /// Who liked one of your pictures: `{"likes":[{account_id, username, at}]}`.
    pub fn profile_picture_likes(&mut self, picture: &str) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        self.get(&format!("/profile-pictures/{picture}/likes"))
    }

    /// A chat message replying to a profile picture: the text plus `picture_reply`
    /// `{owner, picture}` inside the end-to-end encrypted body (never the picture itself).
    pub fn send_chat_picture_reply(
        &mut self,
        chat: &str,
        body: &str,
        owner: &str,
        picture: &str,
    ) -> Result<Value> {
        ensure!(!body.trim().is_empty(), "invalid_message");
        let reference = picture_reference(owner, picture).context("invalid_picture_reply")?;
        self.send_chat_body(chat, json!({"text": body, "picture_reply": reference}))
    }
}
