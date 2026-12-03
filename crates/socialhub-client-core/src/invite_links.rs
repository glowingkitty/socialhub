//! Personal invite links and sealed introductions (docs/specs/invite-links.md).
//!
//! Link: `<web>/i/<token>#f=<fingerprint>&n=<private name>`.
//! - `token` = base64url(SHA-256("socialhub/invite-link/v1" ‖ master key ‖ version)), so every
//!   device of the owner shows the same link without syncing it, and the server, which stores
//!   only SHA-256(token), cannot produce it. Reset = the next version.
//! - `f` (fragment, never sent to a server) is the owner's identity fingerprint, the same one the
//!   rotating QR code carries. The requester checks the identity the server returns against it
//!   before sealing anything to the owner's receiving key.
//! - `n` (fragment, optional) is the owner's private name, so the requester sees who they are
//!   asking. The private profile key is never in the link.
//!
//! Introduction: the requester's private name and photo, sealed (HPKE, `grant_wrap`) to the
//! owner's receiving key with the request's ids as context, padded to 1 KiB steps. It travels
//! with link requests and QR scans; the server stores the ciphertext only.
use crate::{
    crypto, decoded, digest, encoded, identity_fields, purpose, text, uid, Client, Transport,
};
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
        json!({"id":self.account["id"],"auth_public_key":self.bundle["auth_public_key"],"signing_public_key":self.bundle["signing_public_key"],"receiving_public_key":self.bundle["receiving_public_key"]})
    }
    /// This account's identity fingerprint (what the QR code and the link carry).
    pub fn own_fingerprint(&self) -> Result<String> {
        digest(&identity_fields(&self.own_identity()))
    }

    /// The current link: `{"token","version","expires_at","fingerprint","name"}`. Creates the first
    /// one, renews an expired one, and with `reset` replaces it (the old one stops working).
    pub fn invite_link(&mut self, reset: bool) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        let master = decoded(&self.master).context("locked")?;
        let current = self.get("/invite-link")?;
        let link = &current["link"];
        let mut version = link["version"].as_u64().unwrap_or(0);
        let mut expires = link["expires_at"].clone();
        if reset || link.is_null() || link["active"] != true {
            let mut attempt = 0;
            loop {
                let next = version + 1;
                let created = self.post_json(
                    "/invite-link",
                    json!({"version":next,"token_hash":token_hash(&link_token(&master, next))}),
                );
                match created {
                    Ok(r) => {
                        version = next;
                        expires = r["link"]["expires_at"].clone();
                        break;
                    }
                    // Another device created or reset it at the same moment: take theirs.
                    Err(e) if e.to_string().contains("invite_link_version") && attempt == 0 => {
                        attempt += 1;
                        let fresh = self.get("/invite-link")?;
                        version = fresh["link"]["version"].as_u64().unwrap_or(0);
                        expires = fresh["link"]["expires_at"].clone();
                        if !reset && fresh["link"]["active"] == true {
                            break;
                        }
                    }
                    Err(e) => return Err(e),
                }
            }
        }
        Ok(json!({
            "token": link_token(&master, version),
            "version": version,
            "expires_at": expires,
            "fingerprint": self.own_fingerprint()?,
            "name": self.own_private_name(),
        }))
    }

    /// The link's owner, checked against the fingerprint from the link:
    /// `{"peer","connected","pending"}`.
    pub fn invite_link_inspect(&mut self, token: &str, fingerprint: &str) -> Result<Value> {
        let response = self.post_json("/invite-links/inspect", json!({"token":token}))?;
        ensure!(
            digest(&identity_fields(&response["peer"]))? == fingerprint,
            "verification_failed"
        );
        self.pin(&response["peer"])?;
        Ok(response)
    }

    /// Send a connection request through a link, with this account's sealed introduction.
    /// Returns `{"id","state":"pending","peer"}` (also when they asked before).
    pub fn invite_link_request(&mut self, token: &str, fingerprint: &str) -> Result<Value> {
        let inspected = self.invite_link_inspect(token, fingerprint)?;
        let peer = inspected["peer"].clone();
        ensure!(inspected["connected"] != true, "already_connected");
        let request_id = uid();
        let request = self.connection_request_packet(&peer, request_id.clone())?;
        let intro = self.seal_intro(&peer, &request_id)?;
        let mut result = self.post_json(
            "/invite-links/request",
            json!({"token":token,"request":request,"intro":intro}),
        )?;
        self.persist()?;
        result["peer"] = peer;
        Ok(result)
    }

    /// One transferable, single-use signup link for a particular encrypted contact entry.
    pub fn create_contact_invite(&mut self, contact: &str) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        let entry = self.contact_show(contact)?;
        let key = crate::private_profile::random_key()?;
        let token = crate::private_profile::qr_key(&key);
        let hash = token_hash(&token);
        self.save_record(
            &json!({"token_hash":hash,"contact_id":entry["id"]}),
            "contact_invite",
            None,
            0,
        )?;
        let server = self.post_json("/contact-invites", json!({"token_hash":hash}))?;
        Ok(
            json!({"token":token,"expires_at":server["expires_at"],"fingerprint":self.own_fingerprint()?,"name":self.own_private_name()}),
        )
    }

    pub fn redeem_contact_invite(&mut self, token: &str, fingerprint: &str) -> Result<Value> {
        let found = self.post_json("/contact-invites/inspect", json!({"token":token}))?;
        ensure!(
            digest(&identity_fields(&found["peer"]))? == fingerprint,
            "verification_failed"
        );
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
        let mut outstanding = Vec::new();
        for row in crate::array(&response["claims"])? {
            let hash = text(&row["token_hash"])?;
            if self.state["contact_invite_claims"][hash] != true {
                outstanding.push(row);
            }
        }
        if outstanding.is_empty() {
            return Ok(false);
        }
        let records = self.records("contact_invite")?;
        let mut changed = false;
        for claim in outstanding {
            let hash = text(&claim["token_hash"])?;
            let Some(record) = crate::array(&records)?
                .iter()
                .find(|r| r["data"]["token_hash"] == hash)
            else {
                continue;
            };
            let contact_id = text(&record["data"]["contact_id"])?;
            let peer_id = format!("acct:{}", text(&claim["peer_id"])?);
            if let Ok(contact) = self.contact_show(contact_id) {
                let accounts = crate::array(&contact["accounts"])?;
                if !accounts.iter().any(|a| a["kind"] == "socialhub-profile") {
                    let mut edit = crate::contact_model::Edit::default();
                    edit.add_accounts.push(json!({"platform":"text","kind":"socialhub-profile","raw":peer_id,"label":"SocialHub profile","via":"typed"}));
                    self.contact_edit(Some(contact_id), edit, None, false)?;
                    changed = true;
                }
            } else {
                // A cold device may not have synchronized the contact yet.
                continue;
            }
            if !self.state["contact_invite_claims"].is_object() {
                self.state["contact_invite_claims"] = json!({});
            }
            self.state["contact_invite_claims"][hash] = json!(true);
        }
        self.persist()?;
        Ok(changed)
    }

    /// This device's introduction (private name and photo) sealed to `peer` for one request.
    pub fn seal_intro(&self, peer: &Value, request_id: &str) -> Result<Value> {
        let shared = &self.private_profile_view()["shared"];
        let plain = intro_plaintext(shared["name"].as_str(), Some(&shared["photo"]))?;
        crypto(
            json!({"public_key":peer["receiving_public_key"],"key":encoded(plain),
                "context":intro_context(request_id, &self.account["id"], &peer["id"])}),
            "grant_wrap",
        )
    }

    /// Open the introduction of an incoming request row (`intro`, `id`, `sender_id`).
    pub fn open_intro(&self, row: &Value) -> Result<Value> {
        ensure!(row["intro"].is_object(), "no_intro");
        ensure!(
            row["recipient_id"] == self.account["id"],
            "request_not_incoming"
        );
        let key = crypto(
            json!({"private_key":self.vault["receiving"]["private_key"],"grant":row["intro"],
                "context":intro_context(text(&row["id"])?, &row["sender_id"], &row["recipient_id"])}),
            "grant_open",
        )?;
        parse_intro(&decoded(&key["key"])?)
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
