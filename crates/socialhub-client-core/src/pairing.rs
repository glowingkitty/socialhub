//! Fresh-device pairing as resumable steps, so a CLI, TUI or app can show the link/QR and the
//! match code, poll without blocking its UI, and finish once approved in a signed-in browser.
//!
//! `start_pairing` → show `url` and `code` → `poll_pairing` until `Some(result)` →
//! `finish_pairing` (local password) → the caller attaches its journal, then `complete_pairing`.
//!
//! The new device's pairing key is an X-Wing key (X25519 + ML-KEM-768), so the master key it
//! receives is protected against "harvest now, decrypt later" (docs/reports/post-quantum.md).
//! The 1,216-byte key is stored with the pairing request; the link carries only its SHA-256
//! (`sha256:<base64url>`) to keep the QR code small. The approving device fetches the key, checks
//! it against the link, and the match code covers the full key.
use crate::{crypto, digest, text, Client, Request, Transport};
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;

/// Pending pairing. `keys` holds the new device's private receiving key: keep it in memory only.
#[derive(Clone, Debug)]
pub struct Pairing {
    pub id: String,
    pub poll_token: String,
    pub keys: Value,
    /// Link to open on a signed-in device (the fragment never reaches a server log).
    pub url: String,
    /// Short code both screens show, to catch a swapped link.
    pub code: String,
}

impl<T: Transport> Client<T> {
    /// The web app URL from `/client-config`, falling back to the API URL.
    pub fn web_url(&mut self) -> String {
        let fallback = self.api_url.clone();
        self.get("/client-config")
            .ok()
            .and_then(|v| v["web_url"].as_str().map(str::to_owned))
            .unwrap_or(fallback)
    }

    pub fn start_pairing(&mut self) -> Result<Pairing> {
        let keys = crypto(json!({"kem":"x-wing"}), "receiving_keypair")?;
        let pairing = self.post_json(
            "/pairing",
            json!({"receiving_public_key":keys["public_key"]}),
        )?;
        let id = text(&pairing["id"])?.to_owned();
        let fields =
            json!({"purpose":"device-pair","pair_id":id,"receiving_public_key":keys["public_key"]});
        let fragment = url::form_urlencoded::Serializer::new(String::new())
            .extend_pairs([
                ("purpose", "device-pair"),
                ("pair_id", id.as_str()),
                (
                    "receiving_public_key",
                    &pair_key_commitment(&keys["public_key"])?,
                ),
            ])
            .finish();
        let web = self.web_url();
        Ok(Pairing {
            poll_token: text(&pairing["poll_token"])?.to_owned(),
            url: format!("{}/#{}", web.trim_end_matches('/'), fragment),
            code: digest(&fields)?[..12].to_owned(),
            id,
            keys,
        })
    }

    fn pair_request(&mut self, method: &str, path: String, token: &str) -> Result<Value> {
        let response = self.request(Request {
            method: method.into(),
            path,
            headers: BTreeMap::from([("X-Pair-Token".into(), token.into())]),
            ..Default::default()
        })?;
        Ok(response.json.unwrap_or(Value::Null))
    }

    /// One poll: `Some(approval)` once a signed-in device approved, `None` while waiting.
    pub fn poll_pairing(&mut self, pairing: &Pairing) -> Result<Option<Value>> {
        let response = self.pair_request(
            "GET",
            format!("/pairing/{}", pairing.id),
            &pairing.poll_token.clone(),
        )?;
        Ok((response["state"] == "approved").then_some(response))
    }

    /// Unlock the approved account on this device under a new local password.
    pub fn finish_pairing(
        &mut self,
        pairing: &Pairing,
        approval: &Value,
        local_password: &str,
    ) -> Result<Value> {
        crate::recovery::check_password(local_password)?;
        // The sign-in that finishes the link proves it (docs/specs/account-security.md).
        self.pair_proof = Some((pairing.id.clone(), pairing.poll_token.clone()));
        let result = self
            .accept_pairing(&pairing.id, &pairing.keys, approval, local_password)
            .context("pairing_failed");
        self.pair_proof = None;
        result
    }

    /// After the journal is attached and the device published: close the pairing request.
    pub fn complete_pairing(&mut self, pairing: &Pairing) -> Result<()> {
        self.pair_request(
            "POST",
            format!("/pairing/{}/complete", pairing.id),
            &pairing.poll_token.clone(),
        )?;
        Ok(())
    }
}

/// The link form of a pairing key: `sha256:` and the base64url SHA-256 of the key bytes.
pub fn pair_key_commitment(key: &Value) -> Result<String> {
    let raw = base64::engine::general_purpose::STANDARD
        .decode(text(key)?)
        .context("invalid_base64")?;
    Ok(format!(
        "sha256:{}",
        URL_SAFE_NO_PAD.encode(Sha256::digest(raw))
    ))
}

impl<T: Transport> Client<T> {
    /// The full pairing key for a link value: a legacy key as is, a `sha256:` commitment by
    /// fetching the key stored with the pairing request and checking it against the link.
    pub fn resolve_pair_key(&mut self, pair_id: &str, value: &str) -> Result<String> {
        if !value.starts_with("sha256:") {
            return Ok(value.to_owned());
        }
        let found = self.post_json("/pairing/lookup", json!({"pair_id":pair_id}))?;
        ensure!(found["pair_id"] == pair_id, "invalid_pairing");
        let key = found["receiving_public_key"].clone();
        ensure!(pair_key_commitment(&key)? == value, "invalid_pairing");
        Ok(text(&key)?.to_owned())
    }

    /// Find a pairing request by the match code typed from the new device's screen. The key
    /// comes from the server here, so it is checked: it must be an X-Wing key (current devices;
    /// a device from before PQ pairing must use its link) and the code must be the one computed
    /// over it. Returns the link form (`pair_id` and the key's `sha256:` commitment).
    pub fn lookup_pairing(&mut self, code: &str) -> Result<Value> {
        let typed: String = code
            .chars()
            .filter(char::is_ascii_alphanumeric)
            .collect::<String>()
            .to_ascii_lowercase();
        let found = self.post_json("/pairing/lookup", json!({"code":code}))?;
        let pair_id = text(&found["pair_id"])?.to_owned();
        let key = found["receiving_public_key"].clone();
        let raw = base64::engine::general_purpose::STANDARD
            .decode(text(&key)?)
            .context("invalid_pairing")?;
        ensure!(
            raw.len() == socialhub_crypto::pq::XWING_PUBLIC,
            "pairing_needs_link"
        );
        let fields = json!({"purpose":"device-pair","pair_id":pair_id,"receiving_public_key":key});
        ensure!(digest(&fields)?[..12] == typed, "invalid_pairing");
        Ok(json!({"pair_id":pair_id,"receiving_public_key":pair_key_commitment(&key)?}))
    }

    /// The match code for a pairing link (`receiving_public_key` may be a commitment).
    pub fn pairing_code(&mut self, pair_id: &str, value: &str) -> Result<String> {
        let key = self.resolve_pair_key(pair_id, value)?;
        let fields = json!({"purpose":"device-pair","pair_id":pair_id,"receiving_public_key":key});
        Ok(digest(&fields)?[..12].to_owned())
    }
}
