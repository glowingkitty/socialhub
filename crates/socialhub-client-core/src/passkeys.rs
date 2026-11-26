//! Passkey (WebAuthn + PRF) enrolment and login as resumable steps. The platform runs the
//! WebAuthn ceremony itself (`navigator.credentials`, `ASAuthorization…`) between the steps and
//! hands back the credential JSON and the PRF output; every key operation stays in the core.
//!
//! Enrol: `passkey_register_options` → create credential → `passkey_register_finish` →
//! get assertion with PRF (`next.options`) → `passkey_enroll`.
//! Login: `passkey_login_options` → get assertion with PRF → `passkey_login_finish`.
use crate::{crypto, purpose, text, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};

impl<T: Transport> Client<T> {
    /// Creation options for a new passkey on the signed-in account.
    pub fn passkey_register_options(&mut self) -> Result<Value> {
        self.post_json("/passkeys/register/options", json!({}))
    }
    /// Store the new credential; returns `{credential_id, next:{challenge_id, options}}`, the
    /// assertion request that yields the PRF output for `passkey_enroll`.
    pub fn passkey_register_finish(
        &mut self,
        challenge_id: &str,
        credential: &Value,
    ) -> Result<Value> {
        self.post_json(
            "/passkeys/register/finish",
            json!({"challenge_id":challenge_id,"credential":credential}),
        )
    }
    /// Wrap the master key with the passkey's PRF output and enrol it (signed by this device).
    pub fn passkey_enroll(
        &mut self,
        challenge_id: &str,
        credential_id: &str,
        assertion: &Value,
        prf: &str,
    ) -> Result<Value> {
        ensure!(!self.master.is_null(), "signed_out");
        let wrapper = crypto(
            json!({"key":self.master,"prf":prf,"context":purpose("master",json!({"account_id":self.account["id"]}))}),
            "prf_wrap",
        )?;
        let proof = json!({"purpose":"passkey-wrapper","account_id":self.account["id"],"credential_id":credential_id,"wrapper":wrapper});
        let signature = self.sign(&proof, true)?;
        self.post_json(
            "/passkeys/enroll",
            json!({"challenge_id":challenge_id,"credential":assertion,"wrapper":wrapper,"signature":signature}),
        )
    }
    /// Request options for a passkey login of `email`: `{challenge_id, options}`.
    pub fn passkey_login_options(&mut self, email: &str) -> Result<Value> {
        let request = if email.is_empty() {
            json!({})
        } else {
            json!({"email":email})
        };
        self.post_json("/passkeys/login/options", request)
    }
    pub fn passkey_discover(&mut self, challenge_id: &str, credential: &Value) -> Result<Value> {
        self.post_json(
            "/passkeys/login/discover",
            json!({"challenge_id":challenge_id,"credential":credential}),
        )
    }
    /// Finish the login: the server checks the assertion, the PRF output unwraps the master key.
    pub fn passkey_login_finish(
        &mut self,
        email: &str,
        challenge_id: &str,
        assertion: &Value,
        prf: &str,
    ) -> Result<Value> {
        let result = self.post_json(
            "/passkeys/login/finish",
            json!({"challenge_id":challenge_id,"credential":assertion}),
        )?;
        ensure!(result["wrapper"].is_object(), "passkey_not_enrolled");
        let account_id = result["account"]["id"].clone();
        let master = crypto(
            json!({"prf":prf,"wrapper":result["wrapper"],"context":purpose("master",json!({"account_id":account_id}))}),
            "prf_unwrap",
        )
        .context("passkey_prf_mismatch")?["key"]
            .clone();
        self.unlock(&result["bundle"], None, Some(&master))?;
        ensure!(
            result["bundle"]["account_id"] == account_id,
            "vault_identity_mismatch"
        );
        text(&result["token"])?;
        self.token = result["token"].clone();
        self.account = result["account"].clone();
        self.revision = result["revision"].clone();
        self.email = json!(result["email"].as_str().unwrap_or(email));
        Ok(self.account.clone())
    }
}
