//! Device-local identity, account upgrade and in-person exchange.
use crate::{identity_fields, recovery, text, uid, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};

pub const NO_BACKUP: &str =
    "There is no backup or sync without an account. Create an account to protect your contacts and chats.";

/// The server has no place for another guest (`403`, docs/specs/guest-limit-and-numbers.md). The
/// identity stays on the device; signing up works without becoming a guest first.
pub const GUESTS_FULL: &str = "guest_signup_full";
pub fn is_guests_full(error: &anyhow::Error) -> bool {
    error.to_string().contains(GUESTS_FULL)
}

impl<T: Transport> Client<T> {
    pub fn is_anonymous(&self) -> bool {
        self.account["anonymous"] == true
    }

    /// Save the journal before making the first network request, so a lost response never loses
    /// the only copy of the identity. Platforms can wrap the master under a local unlock method.
    pub fn prepare_anonymous(&mut self, password: &str) -> Result<()> {
        ensure!(self.account.is_null(), "identity_already_initialized");
        recovery::check_password(password)?;
        let device = self.device_id.clone();
        self.create_bundle(password, Some(&device))?;
        self.account = json!({
            "id":device, "username":"", "anonymous":true,
            "auth_public_key":self.bundle["auth_public_key"],
            "signing_public_key":self.bundle["signing_public_key"],
            "receiving_public_key":self.bundle["receiving_public_key"],
            "pq":self.bundle["pq"]
        });
        self.revision = json!(1);
        self.persist()
    }

    pub fn register_anonymous(&mut self, platform: &str) -> Result<Value> {
        ensure!(self.is_anonymous(), "anonymous_identity_required");
        let identity = identity_fields(&self.account);
        let mut proposed = identity.clone();
        proposed["platform"] = json!(platform);
        let challenge = match self.post_json("/auth/device/registration-challenge", proposed) {
            Ok(challenge) => challenge,
            Err(e) if e.to_string() == "409: registration_conflict" => {
                self.refresh_anonymous()?;
                return Ok(self.account.clone());
            }
            Err(e) => return Err(e),
        };
        ensure!(
            challenge["purpose"] == "device-registration"
                && challenge["id"] == self.account["id"]
                && challenge["identity"] == identity
                && challenge["platform"] == platform,
            "wrong_challenge"
        );
        let id = text(&challenge["id"])?;
        let nonce = text(&challenge["nonce"])?;
        let bits = challenge["bits"]
            .as_u64()
            .filter(|n| *n <= 24)
            .context("invalid_registration_difficulty")? as u8;
        let counter = (0..(1 << 29))
            .find(|n| socialhub_crypto::registration_work(id, nonce, *n, bits))
            .context("registration_work_budget_exhausted")?;
        let signature = self.sign(&json!({"challenge":challenge,"counter":counter}), true)?;
        let result = match self.post_json(
            "/auth/device/register",
            json!({"id":id,"counter":counter,"signature":signature}),
        ) {
            Ok(result) => result,
            Err(e) if e.to_string() == "409: conflict" || e.to_string() == "404: unavailable" => {
                self.refresh_anonymous()?;
                return Ok(self.account.clone());
            }
            Err(e) => return Err(e),
        };
        self.install_device_login(&result, Value::Null)?;
        self.persist()?;
        Ok(self.account.clone())
    }

    fn install_device_login(&mut self, login: &Value, email: Value) -> Result<()> {
        ensure!(
            identity_fields(&login["account"]) == identity_fields(&self.account),
            "identity_changed"
        );
        self.token = login["token"].clone();
        self.account = login["account"].clone();
        self.revision = login["revision"].clone();
        self.email = email;
        self.sync_profile_with_account();
        Ok(())
    }

    pub fn refresh_anonymous(&mut self) -> Result<Value> {
        let result = self.post_json("/auth/device/challenge", json!({"id":self.account["id"]}))?;
        let login = self.complete_login(&result["challenge"])?;
        self.token = login["token"].clone();
        // An upgrade may have committed even if its response or the journal write failed.
        let me = self.get("/me")?;
        if me["account"]["anonymous"] != true {
            ensure!(me["bundle"] == self.bundle, "credential_changed");
        }
        self.install_device_login(&login, me["email"].clone())?;
        self.persist()?;
        Ok(login)
    }

    /// Choose the account password without replacing the guest master or identity.
    pub fn prepare_upgrade_password(&mut self, password: &str) -> Result<()> {
        ensure!(self.is_anonymous(), "anonymous_identity_required");
        recovery::check_password(password)?;
        let wrapped = crate::crypto(
            json!({"key":self.master,"password":password,"context":crate::purpose("master",json!({"account_id":self.account["id"]}))}),
            "password_wrap_with_proof",
        )?;
        self.bundle["master_wrapper"] = wrapped["wrapper"].clone();
        self.password_proof = wrapped["proof"].as_str().map(str::to_owned);
        self.persist()
    }

    pub fn upgrade_anonymous(
        &mut self,
        email: &str,
        username: &str,
        verification_id: &str,
        code: &str,
    ) -> Result<Value> {
        self.upgrade_with_contact_discovery(email, username, verification_id, code, false)
    }

    pub fn upgrade_with_contact_discovery(
        &mut self,
        email: &str,
        username: &str,
        verification_id: &str,
        code: &str,
        contact_discovery: bool,
    ) -> Result<Value> {
        ensure!(self.is_anonymous(), "anonymous_identity_required");
        let mut signup = json!({
            "email":email, "username":username, "verification_id":verification_id,
            "code":code, "bundle":self.bundle
        });
        if let Some(proof) = &self.password_proof {
            signup["password_verifier"] = json!(proof);
        }
        if contact_discovery {
            signup["contact_discovery"] = json!(true);
        }
        let signature = self.sign(&json!({"purpose":"device-upgrade","signup":signup}), true)?;
        let result = self.post_json(
            "/auth/device/upgrade",
            json!({"signup":signup,"signature":signature}),
        )?;
        self.install_device_login(&result, json!(email.trim().to_lowercase()))?;
        self.persist()?;
        Ok(self.account.clone())
    }

    /// Sign up with the identity this device made while the server had no guest place for it: the
    /// same keys, id and local data, only never registered as a guest. Call
    /// `prepare_upgrade_password` first.
    pub fn signup_unregistered(
        &mut self,
        email: &str,
        username: &str,
        verification_id: &str,
        code: &str,
        contact_discovery: bool,
    ) -> Result<Value> {
        ensure!(
            self.is_anonymous() && self.token.is_null(),
            "unregistered_identity_required"
        );
        let email = email.trim().to_lowercase();
        let mut body = json!({
            "email":email, "username":username, "verification_id":verification_id,
            "code":code, "bundle":self.bundle
        });
        if let Some(proof) = &self.password_proof {
            body["password_verifier"] = json!(proof);
        }
        if contact_discovery {
            body["contact_discovery"] = json!(true);
        }
        match self.post_json("/auth/signup", body) {
            Ok(result) => self.install_device_login(&result, json!(email))?,
            Err(error) => {
                // The account may exist although its answer was lost: these keys open it then.
                let challenge = self
                    .post_json(
                        "/auth/challenge",
                        json!({"email":email,"auth_public_key":self.bundle["auth_public_key"]}),
                    )
                    .ok()
                    .filter(|r| r["bundle"]["auth_public_key"] == self.bundle["auth_public_key"]);
                let Some(response) = challenge else {
                    return Err(error);
                };
                let login = self.complete_login(&response["challenge"])?;
                self.install_device_login(&login, json!(email))?;
            }
        }
        self.persist()?;
        Ok(self.account.clone())
    }

    pub fn scan_connection_code(&mut self, token: &str) -> Result<Value> {
        self.scan_connection_code_with_peer(token)
            .map(|(request, _)| request)
    }

    pub fn scan_connection_code_with_peer(&mut self, token: &str) -> Result<(Value, Value)> {
        let response = self.post_json("/connections/code/inspect", json!({"token":token}))?;
        ensure!(
            crate::qr_codes::code_names(token, &response["peer"])?,
            "verification_failed"
        );
        let peer = self.pin(&response["peer"])?;
        let request_id = uid();
        let request = self.connection_request_packet(&peer, request_id.clone())?;
        // The scanner's private name and photo, sealed to the code owner: they see who scanned
        // before accepting (docs/specs/invite-links.md).
        let mut body = json!({"token":token,"request":request});
        if let Ok(intro) = self.seal_intro(&peer, &request_id) {
            body["intro"] = intro;
        }
        let result = self.post_json("/connections/code/scan", body)?;
        self.persist()?;
        Ok((result, peer))
    }

    pub fn preview_connection_code(&mut self, token: &str, key: Option<&str>) -> Result<Value> {
        let response = self.post_json("/connections/code/preview", json!({"token":token}))?;
        self.open_code_preview(token, key, &response)
    }

    /// Checks and opens the server's answer to a preview. The web page asks for it before this core
    /// has loaded (frontend/src/lib/connect-claim.ts); nothing in the answer is trusted before the
    /// code itself names the same identity.
    pub fn open_code_preview(
        &mut self,
        token: &str,
        key: Option<&str>,
        response: &Value,
    ) -> Result<Value> {
        let peer = &response["peer"];
        ensure!(
            crate::qr_codes::code_names(token, peer)?,
            "verification_failed"
        );
        let profile = &response["profile"];
        let shared = if let Some(key) = key.filter(|_| !profile.is_null()) {
            ensure!(profile["owner_id"] == peer["id"], "verification_failed");
            let key = crate::private_profile::parse_key(key)?;
            let version = profile["version"].as_u64().context("invalid_record")?;
            let peer_id = text(&peer["id"])?.to_owned();
            let (shared, media) = crate::private_profile::open_with_media(
                &key,
                &peer_id,
                version,
                &profile["envelope"],
            )?;
            // Keep the QR key: About me (private profile) opens right after connecting, before
            // the owner's peer card arrives (Marco, 6 Dec 2026).
            self.remember_peer_profile_key(&peer_id, &key);
            // The private picture and background too (their bytes are readable once the scan is
            // redeemed); the owner's peer card replaces them when it arrives.
            for (field, state) in [("image", "peer_images"), ("background", "peer_backgrounds")] {
                if media[field].is_object() {
                    if !self.state[state].is_object() {
                        self.state[state] = json!({});
                    }
                    if !self.state[state][&peer_id].is_object() {
                        self.state[state][&peer_id] = media[field].clone();
                    }
                }
            }
            self.persist()?;
            shared
        } else {
            Value::Null
        };
        Ok(json!({"ticket":response["ticket"],"peer":peer,"shared":shared}))
    }

    pub fn redeem_connection_code(
        &mut self,
        ticket: &str,
        token: &str,
        peer: &Value,
    ) -> Result<Value> {
        ensure!(
            crate::qr_codes::code_names(token, peer)?,
            "verification_failed"
        );
        let peer = self.pin(peer)?;
        let request_id = uid();
        let request = self.connection_request_packet(&peer, request_id.clone())?;
        let intro = self.seal_intro(&peer, &request_id)?;
        let result = self.post_json(
            "/connections/code/redeem",
            json!({
                "ticket":ticket,"request":request,"intro":intro,
            }),
        )?;
        self.persist()?;
        Ok(result)
    }

    pub fn peer_public_card(&mut self, id: &str) -> Result<Value> {
        self.get(&format!("/peers/{id}/public-card"))
    }
}
