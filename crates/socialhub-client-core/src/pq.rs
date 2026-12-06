//! Post-quantum identity, grants and migration (docs/reports/post-quantum.md §4).
//!
//! Every account has, next to its classical keys, a **PQ identity** (`bundle.pq`, published in
//! `person.pq`): an X-Wing receiving key (X25519 + ML-KEM-768) and an ML-DSA-65 signing key,
//! bound to the account id and all classical keys by an Ed25519 *and* an ML-DSA-65 signature.
//!
//! - Grants to a person with a PQ identity are hybrid (grant v2) and sealed with `require_pq`, so
//!   nothing can make this client fall back to an X25519-only grant for them.
//! - Peers pin the PQ identity like the classical keys. A pinned identity may gain a PQ identity
//!   only when its binding verifies against the already pinned classical signing key; once pinned,
//!   a missing PQ identity in a later response is filled in from the pin (never a downgrade) and a
//!   different one is `identity_changed`.
//! - Older accounts get their PQ identity on the next sign-in or unlock
//!   ([`Client::ensure_pq_identity`]); the server keeps it immutable once set.
use crate::{crypto, encoded, purpose, Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// The classical identity fields (what peers pinned before PQ identities existed).
pub fn classical_fields(person: &Value) -> Value {
    json!({"id":person["id"],"auth_public_key":person["auth_public_key"],"signing_public_key":person["signing_public_key"],"receiving_public_key":person["receiving_public_key"]})
}

/// Verify `person.pq` against the person's own classical keys.
pub fn verify_person(person: &Value) -> Result<()> {
    socialhub_crypto::pq::verify_identity(&person["id"], person, &person["pq"])
}

/// Does `fingerprint` (from an invite link or QR) name this person? New fingerprints cover the
/// PQ identity; a fingerprint made before the person had one still matches its classical keys,
/// but only if the PQ identity is bound to exactly those keys.
pub fn fingerprint_matches(person: &Value, fingerprint: &str) -> Result<bool> {
    if crate::digest(&crate::identity_fields(person))? == fingerprint {
        if person["pq"].is_object() {
            verify_person(person)?;
        }
        return Ok(true);
    }
    if person["pq"].is_object() && crate::digest(&classical_fields(person))? == fingerprint {
        verify_person(person)?;
        return Ok(true);
    }
    Ok(false)
}

impl<T: Transport> Client<T> {
    /// The signed PQ identity for `vault` (which holds `signing`, `receiving_pq`, `signing_pq`).
    pub(crate) fn pq_identity_for(&self, bundle: &Value, vault: &Value) -> Result<Value> {
        let mut pq = json!({"v":1,"kem":socialhub_crypto::pq::GRANT_KEM,
            "receiving_public_key":vault["receiving_pq"]["public_key"],
            "sig":"ml-dsa-65","signing_public_key":vault["signing_pq"]["public_key"]});
        let message = socialhub_crypto::pq::identity_message(&bundle["account_id"], bundle, &pq);
        pq["signature"] = crypto(
            json!({"private_key":vault["signing"]["private_key"],"message":message}),
            "sign",
        )?["signature"]
            .clone();
        pq["pq_signature"] = crypto(
            json!({"private_key":vault["signing_pq"]["private_key"],"message":message}),
            "pq_sign",
        )?["signature"]
            .clone();
        Ok(pq)
    }

    /// Add fresh PQ keys to `vault` (if missing) and return the signed identity.
    pub(crate) fn add_pq_keys(&self, bundle: &Value, vault: &mut Value) -> Result<Value> {
        if !vault["receiving_pq"].is_object() || !vault["signing_pq"].is_object() {
            vault["receiving_pq"] = crypto(json!({"kem":"x-wing"}), "receiving_keypair")?;
            vault["signing_pq"] = crypto(json!({}), "pq_signing_keypair")?;
        }
        self.pq_identity_for(bundle, vault)
    }

    /// Give an account created before PQ identities its PQ keys: they go into the encrypted
    /// vault and the signed public part into the bundle, uploaded with the usual signed bundle
    /// update. Safe to call on every sign-in: it does nothing once the bundle has `pq`. When
    /// another device of the account won the race, this device adopts that device's keys.
    /// Returns whether the account has a PQ identity afterwards.
    pub fn ensure_pq_identity(&mut self) -> Result<bool> {
        if self.bundle["pq"].is_object() {
            return Ok(true);
        }
        if self.master.is_null() || self.token.is_null() || self.is_anonymous() {
            return Ok(false);
        }
        for attempt in 0..2 {
            let mut vault = self.vault.clone();
            let mut bundle = self.bundle.clone();
            bundle["pq"] = self.add_pq_keys(&bundle, &mut vault)?;
            bundle["encrypted_vault"] = crypto(
                json!({"key":self.master,"plaintext":encoded(crate::canonical(&vault)?),
                    "context":purpose("account-vault",json!({"account_id":bundle["account_id"]}))}),
                "seal",
            )?;
            let message = purpose(
                "bundle-update",
                json!({"account_id":self.account["id"],"expected_revision":self.revision,"bundle":bundle}),
            );
            let body = json!({"expected_revision":self.revision,"bundle":bundle,"signature":self.sign(&message,true)?});
            match self.call("PUT", "/me/bundle", Some(body), BTreeMap::new()) {
                Ok(result) => {
                    self.bundle = bundle;
                    self.vault = vault;
                    self.revision = result["revision"].clone();
                    self.account["pq"] = self.bundle["pq"].clone();
                    self.persist()?;
                    return Ok(true);
                }
                Err(e) if attempt == 0 && e.to_string() == "409: stale_revision" => {
                    // Another device changed the bundle (perhaps adding its own PQ keys first):
                    // take the current one and try again.
                    let me = self.get("/me")?;
                    let master = self.master.clone();
                    self.unlock(&me["bundle"], None, Some(&master))?;
                    self.revision = me["revision"].clone();
                    if self.bundle["pq"].is_object() {
                        self.account["pq"] = self.bundle["pq"].clone();
                        self.persist()?;
                        return Ok(true);
                    }
                }
                Err(e) => return Err(e),
            }
        }
        Ok(false)
    }

    /// Self-heal for a device whose saved vault is older than the account's PQ identity (Marco,
    /// 6 Dec 2026): another device (or a sign-in) gave the account its PQ keys, but this device
    /// keeps opening its journal with the old vault, so it can't open any hybrid (v2) grant sent
    /// to the account — peer cards, audience keys — and silently shows "Someone …". Re-read the
    /// bundle and reopen the vault with the master key; an account still without a PQ identity
    /// gets one now instead of at the next sign-in. Returns whether the vault holds PQ keys.
    pub fn refresh_pq_vault(&mut self) -> Result<bool> {
        if self.is_anonymous() || self.master.is_null() || self.token.is_null() {
            return Ok(self.vault["receiving_pq"].is_object());
        }
        if self.vault["receiving_pq"].is_object() && self.bundle["pq"].is_object() {
            return Ok(true);
        }
        let me = self.get("/me")?;
        if me["bundle"]["pq"].is_object() {
            let master = self.master.clone();
            self.unlock(&me["bundle"], None, Some(&master))?;
            self.revision = me["revision"].clone();
            self.account["pq"] = self.bundle["pq"].clone();
            if let Some(state) = self.state.as_object_mut() {
                state.remove("pq_migration_pending");
            }
            self.persist()?;
            return Ok(true);
        }
        self.ensure_pq_identity()
    }

    /// The key to seal to `person` and whether it must be post-quantum: the pinned PQ key, a
    /// verified PQ key from `person`, or (only for someone without a PQ identity) the classical
    /// key. For the account itself it is the own bundle's key.
    pub fn recipient_key(&self, person: &Value) -> Result<(Value, bool)> {
        let own = person["id"] == self.account["id"]
            || person["receiving_public_key"] == self.bundle["receiving_public_key"];
        let pq = if own {
            self.bundle["pq"].clone()
        } else {
            let pinned = &self.state["peers"][person["id"].as_str().unwrap_or_default()];
            if pinned["pq"].is_object() {
                ensure!(
                    pinned["receiving_public_key"] == person["receiving_public_key"],
                    "identity_changed"
                );
                pinned["pq"].clone()
            } else if person["pq"].is_object() {
                verify_person(person)?;
                person["pq"].clone()
            } else {
                Value::Null
            }
        };
        if pq.is_object() {
            Ok((pq["receiving_public_key"].clone(), true))
        } else {
            let key = if own {
                self.bundle["receiving_public_key"].clone()
            } else {
                person["receiving_public_key"].clone()
            };
            ensure!(key.is_string(), "unavailable");
            Ok((key, false))
        }
    }

    /// Seal `key` (base64) to `person` for `context`: hybrid when they have a PQ identity.
    pub fn wrap_for(&self, person: &Value, key: &Value, context: &Value) -> Result<Value> {
        let (public_key, require_pq) = self.recipient_key(person)?;
        crypto(
            json!({"public_key":public_key,"key":key,"context":context,"require_pq":require_pq}),
            "grant_wrap",
        )
    }

    /// Open a grant sealed to this account (v1 with the X25519 key, v2 with the X-Wing key).
    pub fn open_grant(&self, grant: &Value, context: &Value) -> Result<Value> {
        let mut request = json!({"private_key":self.vault["receiving"]["private_key"],"grant":grant,"context":context});
        if self.vault["receiving_pq"].is_object() {
            request["pq_private_key"] = self.vault["receiving_pq"]["private_key"].clone();
        }
        Ok(crypto(request, "grant_open")?["key"].clone())
    }

    /// The MLS adapter to re-establish an existing chat with (`recover_chat`). A classical chat
    /// moves to the hybrid suite when this client uses it and every member device (other than
    /// this one, which re-creates the group) has a hybrid key package; the server records the
    /// one-way upgrade first, so the re-add claims hybrid packages. Otherwise the chat keeps its
    /// adapter, so a recovery never fails just because someone has not updated yet.
    ///
    /// A chat this device knows to be hybrid (it created, recovered or upgraded it) never goes
    /// back: a server reporting `openmls` for it is corrected instead of followed.
    pub(crate) fn recovery_adapter(&mut self, chat_id: &str, info: &Value) -> Result<String> {
        let current = info["adapter"].as_str().unwrap_or("openmls").to_owned();
        let known_hybrid = self.state["chat_suites"][chat_id] == "openmls-pq";
        if current == "openmls-pq" || (known_hybrid && current == "openmls") {
            if current != "openmls-pq" {
                self.upgrade_chat(chat_id)?;
            }
            return Ok("openmls-pq".into());
        }
        if current != "openmls" || self.adapter != "openmls-pq" || !self.can_upgrade(info)? {
            return Ok(current);
        }
        self.upgrade_chat(chat_id)?;
        Ok("openmls-pq".into())
    }

    /// Can this classical chat move to the hybrid suite: does every member device (other than
    /// this one, which re-creates the group) have a hybrid key package?
    pub(crate) fn can_upgrade(&mut self, info: &Value) -> Result<bool> {
        for member in crate::array(&info["members"])? {
            let account = crate::text(&member["id"])?;
            let devices =
                |c: &mut Self, adapter: &str| -> Result<std::collections::BTreeSet<String>> {
                    let r = c.call(
                        "GET",
                        &format!("/people/{account}/key-packages"),
                        None,
                        BTreeMap::from([("adapter".into(), adapter.into())]),
                    )?;
                    Ok(crate::array(&r["packages"])?
                        .iter()
                        .filter_map(|p| p["device_id"].as_str().map(str::to_owned))
                        .filter(|d| member["id"] != c.account["id"] || *d != c.device_id)
                        .collect())
                };
            let hybrid = devices(self, "openmls-pq")?;
            let classical = devices(self, "openmls")?;
            if (hybrid.is_empty() && member["id"] != self.account["id"])
                || !classical.is_subset(&hybrid)
            {
                return Ok(false);
            }
        }
        Ok(true)
    }

    /// Does this device's MLS group of the chat use the hybrid suite? The device's own group
    /// state decides, not what the server reports. Without a group (enrolment pending) the
    /// device can't tell and answers no.
    pub(crate) fn hybrid_chat(&self, chat_id: &str) -> bool {
        let state = &self.state["groups"][chat_id];
        state.is_object()
            && self
                .mls_with("openmls-pq", "members", Some(state), json!({}))
                .is_ok_and(|r| r["suite"] == "openmls-pq")
    }

    /// Is this chat post-quantum end-to-end encrypted (docs/reports/post-quantum.md §8 "Showing the
    /// state")? The device's own MLS group decides: an MLS group has a single ciphersuite, so a
    /// hybrid group means every member device joined with a hybrid (X25519 + ML-KEM-768) key
    /// package. A chat this device created, recovered or upgraded as hybrid stays hybrid (the
    /// upgrade is one-way). A device without the group yet (enrolment pending; it can't read the
    /// chat either) follows the server's one-way adapter, like `hybrid_call_chat`.
    pub(crate) fn chat_post_quantum(&mut self, chat_id: &str, server_adapter: &str) -> bool {
        if self.state["chat_suites"][chat_id] == "openmls-pq" {
            return true;
        }
        if self.state["groups"][chat_id].is_object() {
            let hybrid = self.hybrid_chat(chat_id);
            if hybrid {
                self.remember_suite(chat_id, "openmls-pq");
            }
            return hybrid;
        }
        server_adapter == "openmls-pq"
    }

    fn upgrade_chat(&mut self, chat_id: &str) -> Result<()> {
        let r = self.call(
            "PUT",
            &format!("/chats/{chat_id}/adapter"),
            Some(json!({"adapter":"openmls-pq"})),
            BTreeMap::new(),
        )?;
        ensure!(r["adapter"] == "openmls-pq", "invalid_adapter");
        Ok(())
    }

    /// Remember that a chat uses the hybrid suite (recovery never moves it back).
    pub(crate) fn remember_suite(&mut self, chat_id: &str, adapter: &str) {
        if adapter == "openmls-pq" {
            self.state["chat_suites"][chat_id] = json!(adapter);
        }
    }

    /// The MLS adapter for a new chat with `people`: the hybrid suite when this client uses it
    /// and every member has a PQ identity, otherwise the classical suite, so a person still on
    /// an older client can be reached (they publish no hybrid key packages).
    pub(crate) fn chat_adapter(&mut self, people: &[String]) -> Result<String> {
        if self.adapter != "openmls-pq" {
            return Ok(self.adapter.clone());
        }
        for id in people {
            let pinned = self.state["peers"][id].clone();
            // Someone not pinned and not visible (e.g. a guest account asking) can't be in a
            // chat with us anyway: keep the hybrid suite and let the server give its answer.
            let person = if pinned.is_object() {
                pinned
            } else {
                match self.person(id) {
                    Ok(p) => p,
                    Err(_) => continue,
                }
            };
            if !self.peer_has_pq(&person) {
                return Ok("openmls".into());
            }
        }
        Ok(self.adapter.clone())
    }

    /// Does this connection have a PQ identity (pinned, or verified in the given object)?
    pub(crate) fn peer_has_pq(&self, peer: &Value) -> bool {
        let pinned = &self.state["peers"][peer["id"].as_str().unwrap_or_default()];
        pinned["pq"].is_object() || (peer["pq"].is_object() && verify_person(peer).is_ok())
    }

    /// Current audience versions (`met`, `close`) not known to be fully hybrid and not already
    /// due for rotation: candidates for the one-time PQ catch-up rotation.
    pub(crate) fn pq_catch_up(
        &self,
        epochs: &[Value],
        due: &[(&'static str, u64)],
    ) -> Vec<(&'static str, u64)> {
        let mut out = vec![];
        if !self.bundle["pq"].is_object() {
            return out;
        }
        for kind in ["met", "close"] {
            if due.iter().any(|(k, _)| *k == kind) {
                continue;
            }
            let current = epochs
                .iter()
                .filter(|e| e["kind"] == kind)
                .max_by_key(|e| e["version"].as_u64().unwrap_or(0));
            if let Some(e) = current {
                let id = e["id"].as_str().unwrap_or_default();
                // This device's own knowledge wins (a later X25519 grant it made sets `false`).
                // Otherwise only a manifest signed by this account counts: a version without
                // the signed `pq` flag is rotated; one whose signature doesn't verify (a server
                // that edited it) is left alone, so a server can't make devices rotate forever.
                let known = &self.state["audience_pq"][id];
                let hybrid = if known.is_boolean() {
                    *known == true
                } else {
                    let manifest = &e["manifest"];
                    let signed = crypto(
                        json!({"public_key":self.bundle["signing_public_key"],
                            "message":manifest["message"],"signature":manifest["signature"]}),
                        "verify",
                    )
                    .is_ok()
                        && manifest["message"]["epoch_id"] == e["id"];
                    !signed || manifest["message"]["pq"] == true
                };
                if !hybrid {
                    out.push((kind, e["version"].as_u64().unwrap_or(0)));
                }
            }
        }
        out
    }
}
