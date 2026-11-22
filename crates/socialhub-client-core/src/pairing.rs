//! Fresh-device pairing as resumable steps, so a CLI, TUI or app can show the link/QR and the
//! match code, poll without blocking its UI, and finish once approved in a signed-in browser.
//!
//! `start_pairing` → show `url` and `code` → `poll_pairing` until `Some(result)` →
//! `finish_pairing` (local password) → the caller attaches its journal, then `complete_pairing`.
use crate::{crypto, digest, text, Client, Request, Transport};
use anyhow::{Context, Result};
use serde_json::{json, Value};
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
        let keys = crypto(json!({}), "receiving_keypair")?;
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
                ("receiving_public_key", text(&keys["public_key"])?),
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
        self.accept_pairing(&pairing.id, &pairing.keys, approval, local_password)
            .context("pairing_failed")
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
