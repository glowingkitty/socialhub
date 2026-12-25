//! Link codes and sealed introductions.
//!
//! `link_token` derives the profile link's code (docs/specs/profile-links.md, `profile_links.rs`):
//! base64url(SHA-256("socialhub/invite-link/v1" ‖ master key ‖ version)), so every device of the
//! owner shows the same link without syncing it, and the server, which stores only
//! SHA-256(code), cannot produce it. Reset = the next version. (The domain string is kept from
//! the earlier invite link, so links shared before still lead to the same profile.)
//!
//! Introduction: the requester's private name and photo, sealed (HPKE, `grant_wrap`) to the
//! owner's receiving key with the request's ids as context, padded to 1 KiB steps. It travels
//! with QR scans; the server stores the ciphertext only.
use crate::{decoded, digest, encoded, identity_fields, purpose, text, uid, Client, Transport};
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const TOKEN_DOMAIN: &[u8] = b"socialhub/invite-link/v1";
const INTRO_BLOCK: usize = 1024;
/// Largest photo in an introduction (decoded bytes), the private profile's photo limit.
pub const INTRO_PHOTO_BYTES: usize = 48 * 1024;
const NAME_CHARS: usize = 200;

/// The link token for `version` of this master key: 43 base64url characters.
pub fn link_token(master: &[u8], version: u64) -> String {
    let mut h = Sha256::new();
    h.update(TOKEN_DOMAIN);
    h.update(master);
    h.update(version.to_be_bytes());
    URL_SAFE_NO_PAD.encode(h.finalize())
}
/// What the server stores: lowercase hex SHA-256 of the token text.
pub fn token_hash(token: &str) -> String {
    hex_lower(&Sha256::digest(token.as_bytes()))
}
fn hex_lower(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn intro_context(request_id: &str, sender: &Value, recipient: &Value) -> Value {
    purpose(
        "connection-intro",
        json!({"v":1,"request_id":request_id,"sender_id":sender,"recipient_id":recipient}),
    )
}

/// The introduction plaintext: name and photo (either may be missing), padded.
pub fn intro_plaintext(name: Option<&str>, photo: Option<&Value>) -> Result<Vec<u8>> {
    let name = name.map(str::trim).filter(|n| !n.is_empty());
    let photo = photo.filter(|p| {
        p["mime"].as_str().is_some_and(|m| m.starts_with("image/"))
            && decoded(&p["data"]).is_ok_and(|d| !d.is_empty() && d.len() <= INTRO_PHOTO_BYTES)
    });
    let mut body = json!({"v":1,"name":name,"photo":photo.map(|p| json!({"mime":p["mime"],"data":p["data"]})),"pad":""});
    let size = serde_json::to_vec(&body)?.len();
    let padded = size.div_ceil(INTRO_BLOCK).max(1) * INTRO_BLOCK;
    body["pad"] = json!(" ".repeat(padded - size));
    Ok(serde_json::to_vec(&body)?)
}
/// A received introduction, checked: `{"name":…|null,"photo":{"mime","data"}|null}`.
pub fn parse_intro(plain: &[u8]) -> Result<Value> {
    let v: Value = serde_json::from_slice(plain).context("invalid_intro")?;
    ensure!(v["v"] == 1, "invalid_intro");
    let name = v["name"].as_str().map(str::trim).filter(|n| {
        !n.is_empty() && n.chars().count() <= NAME_CHARS && !n.chars().any(char::is_control)
    });
    let photo = v["photo"].as_object().and_then(|p| {
        let mime = p.get("mime")?.as_str()?;
        let ok = matches!(
            mime,
            "image/jpeg" | "image/png" | "image/webp" | "image/heic" | "image/avif" | "image/gif"
        ) && decoded(p.get("data")?)
            .is_ok_and(|d| !d.is_empty() && d.len() <= INTRO_PHOTO_BYTES);
        ok.then(|| json!({"mime":mime,"data":p["data"]}))
    });
    Ok(json!({"name":name,"photo":photo}))
}

impl<T: Transport> Client<T> {
    fn own_identity(&self) -> Value {
        let mut identity = json!({"id":self.account["id"],"auth_public_key":self.bundle["auth_public_key"],"signing_public_key":self.bundle["signing_public_key"],"receiving_public_key":self.bundle["receiving_public_key"]});
        if self.bundle["pq"].is_object() {
            identity["pq"] = self.bundle["pq"].clone();
        }
        identity
    }
    /// This account's identity fingerprint (what the QR code and the link carry).
    pub fn own_fingerprint(&self) -> Result<String> {
        digest(&identity_fields(&self.own_identity()))
    }

    /// Reuse an unclaimed invite for this contact on this device. The token and contact
    /// association are stored in the encrypted device journal. The API receives only the hash.
    pub fn create_contact_invite(&mut self, contact: &str) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        self.contact_show(contact)?;
        let status = self.get("/contact-invites")?;
        let active = crate::array(&status["active"])?;
        let fingerprint = self.own_fingerprint()?;
        if let Some(local) = self.state["local_contact_invites"].as_object() {
            if let Some((_, stored)) = local.iter().find(|(hash, stored)| {
                stored["contact_id"] == contact && active.iter().any(|id| id == hash.as_str())
            }) {
                return Ok(json!({
                    "token":stored["token"],"expires_at":stored["expires_at"],"fingerprint":fingerprint
                }));
            }
        }

        let key = crate::private_profile::random_key()?;
        let token = crate::private_profile::qr_key(&key);
        let hash = token_hash(&token);
        if !self.state["local_contact_invites"].is_object() {
            self.state["local_contact_invites"] = json!({});
        }
        // Persist the mapping before issuing a usable link.
        self.state["local_contact_invites"][&hash] = json!({"token":token,"contact_id":contact});
        self.persist()?;
        let server = self.post_json("/contact-invites", json!({"token_hash":hash}))?;
        self.state["local_contact_invites"][&hash]["expires_at"] = server["expires_at"].clone();
        self.persist()?;
        Ok(json!({"token":token,"expires_at":server["expires_at"],"fingerprint":fingerprint}))
    }

    pub fn revoke_contact_invite(&mut self, token: &str) -> Result<()> {
        ensure!(!self.is_anonymous(), "account_required");
        let hash = token_hash(token);
        self.call(
            "DELETE",
            &format!("/contact-invites/{hash}"),
            None,
            Default::default(),
        )?;
        // Keep the mapping until sync has checked for a concurrent successful claim.
        Ok(())
    }

    /// Revoke this device's unclaimed links for the contact without creating a new link.
    pub fn revoke_contact_invites_for_contact(&mut self, contact: &str) -> Result<()> {
        ensure!(!self.is_anonymous(), "account_required");
        self.contact_show(contact)?;
        let status = self.get("/contact-invites")?;
        let active = crate::array(&status["active"])?;
        let tokens: Vec<_> = self.state["local_contact_invites"]
            .as_object()
            .into_iter()
            .flatten()
            .filter(|(hash, stored)| {
                stored["contact_id"] == contact && active.iter().any(|id| id == hash.as_str())
            })
            .filter_map(|(_, stored)| stored["token"].as_str().map(str::to_owned))
            .collect();
        for token in tokens {
            self.revoke_contact_invite(&token)?;
        }
        Ok(())
    }

    fn contact_invite_peer(&mut self, token: &str, fingerprint: &str) -> Result<Value> {
        let found = self.post_json("/contact-invites/inspect", json!({"token":token}))?;
        ensure!(
            crate::pq::fingerprint_matches(&found["peer"], fingerprint)?,
            "verification_failed"
        );
        Ok(found)
    }

    /// The public name or username is available for the consent screen. The peer card and private
    /// profile remain behind the connection boundary.
    pub fn inspect_contact_invite(&mut self, token: &str, fingerprint: &str) -> Result<Value> {
        let found = self.contact_invite_peer(token, fingerprint)?;
        let name = found["name"]
            .as_str()
            .or_else(|| found["peer"]["username"].as_str());
        let photo = found["photo_version"]
            .as_i64()
            .map(|version| json!({"id":found["peer"]["id"],"version":version}));
        Ok(json!({"name":name.filter(|name| !name.is_empty()),"photo":photo}))
    }

    pub fn redeem_contact_invite(&mut self, token: &str, fingerprint: &str) -> Result<Value> {
        let found = self.contact_invite_peer(token, fingerprint)?;
        let peer = self.pin(&found["peer"])?;
        let request_id = uid();
        let request = self.connection_request_packet(&peer, request_id.clone())?;
        let intro = self.seal_intro(&peer, &request_id)?;
        self.post_json(
            "/contact-invites/redeem",
            json!({"token":token,"request":request,"intro":intro}),
        )?;
        self.persist()?;
        Ok(peer)
    }

    /// The matching contact id is decrypted exclusively on the inviter's devices.
    pub fn sync_contact_invites(&mut self) -> Result<bool> {
        let response = self.get("/contact-invites")?;
        let active = crate::array(&response["active"])?;
        let claims = crate::array(&response["claims"])?;
        let mut legacy = Value::Null;
        let mut changed = false;
        let mut dirty = false;
        for claim in claims {
            let hash = text(&claim["token_hash"])?;
            if self.state["contact_invite_claims"][hash] == true {
                continue;
            }

            let local = self.state["local_contact_invites"][hash]["contact_id"].as_str();
            let contact_id = if let Some(id) = local {
                Some(id.to_owned())
            } else {
                // Older clients wrote the encrypted association before creating the invite.
                // If there is no record, another device created this invite locally.
                if legacy.is_null() {
                    legacy = self.records("contact_invite")?;
                }
                crate::array(&legacy)?
                    .iter()
                    .find(|r| r["data"]["token_hash"] == hash)
                    .and_then(|r| r["data"]["contact_id"].as_str())
                    .map(str::to_owned)
            };

            if let Some(contact_id) = contact_id {
                let Ok(contact) = self.contact_show(&contact_id) else {
                    // A cold device may not have synchronized the contact yet.
                    continue;
                };
                let accounts = crate::array(&contact["accounts"])?;
                if !accounts.iter().any(|a| {
                    matches!(
                        a["kind"].as_str(),
                        Some("socialhub-profile" | "socialhub-peer")
                    )
                }) {
                    let mut edit = crate::contact_model::Edit::default();
                    let peer_id = format!("acct:{}", text(&claim["peer_id"])?);
                    edit.add_accounts.push(json!({"platform":"text","kind":"socialhub-profile","raw":peer_id,"label":"SocialHub profile","via":"typed"}));
                    self.contact_edit(Some(&contact_id), edit, None, false)?;
                    changed = true;
                }
            }

            if !self.state["contact_invite_claims"].is_object() {
                self.state["contact_invite_claims"] = json!({});
            }
            self.state["contact_invite_claims"][hash] = json!(true);
            dirty = true;
        }

        let applied = self.state["contact_invite_claims"].clone();
        if let Some(local) = self.state["local_contact_invites"].as_object_mut() {
            let previous = local.len();
            local.retain(|hash, _| {
                active.iter().any(|id| id == hash.as_str())
                    || (applied[hash] != true
                        && claims.iter().any(|row| row["token_hash"] == hash.as_str()))
            });
            dirty |= local.len() != previous;
        }
        if dirty {
            self.persist()?;
        }
        Ok(changed)
    }

    /// This device's introduction (private name and photo) sealed to `peer` for one request.
    pub fn seal_intro(&self, peer: &Value, request_id: &str) -> Result<Value> {
        let shared = &self.private_profile_view()["shared"];
        // A guest has no private profile: its private name, so the owner sees who connected.
        let fallback = self.own_private_name();
        let name = shared["name"].as_str().or(fallback.as_deref());
        let plain = intro_plaintext(name, Some(&shared["photo"]))?;
        self.wrap_for(
            peer,
            &json!(encoded(plain)),
            &intro_context(request_id, &self.account["id"], &peer["id"]),
        )
    }

    /// Open the introduction of an incoming request row (`intro`, `id`, `sender_id`).
    pub fn open_intro(&self, row: &Value) -> Result<Value> {
        ensure!(row["intro"].is_object(), "no_intro");
        ensure!(
            row["recipient_id"] == self.account["id"],
            "request_not_incoming"
        );
        let key = self.open_grant(
            &row["intro"],
            &intro_context(text(&row["id"])?, &row["sender_id"], &row["recipient_id"]),
        )?;
        parse_intro(&decoded(&key)?)
    }

    /// Silent reject (the requester keeps seeing "pending"), and its undo.
    pub fn reject_connection(&mut self, request_id: &str) -> Result<Value> {
        self.post_json(&format!("/connections/{request_id}/reject"), json!({}))
    }
    pub fn restore_connection(&mut self, request_id: &str) -> Result<Value> {
        self.post_json(&format!("/connections/{request_id}/restore"), json!({}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::crypto;

    #[test]
    fn tokens_depend_on_the_master_key_and_version() {
        let a = link_token(&[1; 32], 1);
        assert_eq!(a.len(), 43);
        assert_eq!(a, link_token(&[1; 32], 1));
        assert_ne!(a, link_token(&[1; 32], 2));
        assert_ne!(a, link_token(&[2; 32], 1));
        assert_eq!(token_hash(&a).len(), 64);
    }

    #[test]
    fn intros_are_padded_and_checked() {
        let photo = json!({"mime":"image/png","data":encoded([7u8; 100])});
        let plain = intro_plaintext(Some(" Marco "), Some(&photo)).unwrap();
        assert_eq!(plain.len() % INTRO_BLOCK, 0);
        let intro = parse_intro(&plain).unwrap();
        assert_eq!(intro["name"], "Marco");
        assert_eq!(intro["photo"]["mime"], "image/png");
        let none = parse_intro(&intro_plaintext(None, None).unwrap()).unwrap();
        assert!(none["name"].is_null() && none["photo"].is_null());
        let big = json!({"mime":"image/png","data":encoded(vec![1u8; INTRO_PHOTO_BYTES + 1])});
        assert!(
            parse_intro(&intro_plaintext(Some("A"), Some(&big)).unwrap()).unwrap()["photo"]
                .is_null()
        );
        let script = json!({"v":1,"name":"x","photo":{"mime":"text/html","data":encoded(b"<b>")}});
        assert!(parse_intro(&serde_json::to_vec(&script).unwrap()).unwrap()["photo"].is_null());
    }

    #[test]
    fn sealed_intros_open_only_for_the_same_request() {
        let keys = crypto(json!({}), "receiving_keypair").unwrap();
        let plain = intro_plaintext(Some("Marco"), None).unwrap();
        let context = intro_context("r1", &json!("a"), &json!("b"));
        let sealed = crypto(
            json!({"public_key":keys["public_key"],"key":encoded(&plain),"context":context}),
            "grant_wrap",
        )
        .unwrap();
        let open = |ctx: Value| {
            crypto(
                json!({"private_key":keys["private_key"],"grant":sealed,"context":ctx}),
                "grant_open",
            )
        };
        assert!(open(context.clone()).is_ok());
        assert!(open(intro_context("r2", &json!("a"), &json!("b"))).is_err());
        assert!(open(intro_context("r1", &json!("c"), &json!("b"))).is_err());
    }
}
