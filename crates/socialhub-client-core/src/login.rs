//! Email + password login on a new device (docs/specs/login.md).
//!
//! The password never leaves the device: it runs Argon2id with the salt from
//! `/auth/login/start` and sends only the login proof. The same derived key then unwraps the
//! master key, so a login costs one Argon2id run. The second step (email code or
//! authenticator) is only revealed after a correct password; with the second step off the
//! server releases the key material right away.
use crate::{crypto, purpose, text, Client, Transport};
use anyhow::{bail, Context, Result};
use serde_json::{json, Value};

/// The one error for an unknown address, a wrong password or a password that can't be valid.
pub const INVALID: &str = "401: invalid_credentials";

impl<T: Transport> Client<T> {
    /// Steps 1 and 2. Returns `{step:"done", account}` when no second step is needed, else
    /// `{step:"email_code"|"authenticator"}`; finish with [`Self::password_login_code`].
    pub fn password_login(&mut self, email: &str, password: &str) -> Result<Value> {
        let email = email.trim().to_lowercase();
        self.pending_login = None;
        let derived = self.derive_login_proof(&email, password)?;
        let result = self.post_json(
            "/auth/login/password",
            json!({"email":email,"proof":derived["proof"]}),
        )?;
        if derived["key"].is_null() {
            bail!(INVALID);
        }
        self.pending_login = Some(json!({
            "email":email, "key":derived["key"], "proof":derived["proof"],
            "ticket":result["ticket"], "step":result["step"],
        }));
        if result["step"] == "done" {
            return self.finish_password_login(&result);
        }
        Ok(json!({"step":result["step"]}))
    }

    fn derive_login_proof(&mut self, email: &str, password: &str) -> Result<Value> {
        let start = self.post_json("/auth/login/start", json!({"email":email}))?;
        // A password the server could never have accepted (too short or too long) gets the
        // same answer as a wrong one, after the same request.
        Ok(crypto(
            json!({"password":password,"salt":start["salt"]}),
            "password_login_proof",
        )
        .unwrap_or_else(|_| json!({"proof":crate::encoded([0u8; 32]),"key":Value::Null})))
    }

    /// One-time sign-in for an account whose password predates login proofs.
    pub fn password_login_migrate(
        &mut self,
        email: &str,
        password: &str,
        method: &str,
    ) -> Result<Value> {
        let email = email.trim().to_lowercase();
        self.pending_login = None;
        let derived = self.derive_login_proof(&email, password)?;
        let result = self.post_json(
            "/auth/login/migration",
            json!({"email":email,"method":method}),
        )?;
        let step = if method == "email" {
            "email_code"
        } else {
            "authenticator"
        };
        self.pending_login = Some(json!({
            "email":email, "key":derived["key"], "proof":derived["proof"],
            "ticket":result["ticket"], "step":step, "migration":true,
        }));
        Ok(json!({"step":step}))
    }

    /// The second step: the emailed code or the authenticator code.
    pub fn password_login_code(&mut self, code: &str) -> Result<Value> {
        let pending = self.pending_login.clone().context("403: login_expired")?;
        let route = if pending["migration"] == true {
            "/auth/login/migration/verify"
        } else {
            "/auth/login/second-factor"
        };
        let result = self.post_json(
            route,
            json!({"ticket":pending["ticket"],"code":code.trim()}),
        )?;
        self.finish_password_login(&result)
    }

    /// Email a new code for the waiting login.
    pub fn password_login_resend(&mut self) -> Result<Value> {
        let pending = self.pending_login.clone().context("403: login_expired")?;
        if pending["migration"] == true {
            anyhow::ensure!(pending["step"] == "email_code", "invalid_request");
            let result = self.post_json(
                "/auth/login/migration",
                json!({"email":pending["email"],"method":"email"}),
            )?;
            self.pending_login.as_mut().expect("pending login")["ticket"] =
                result["ticket"].clone();
            return Ok(json!({"sent":true}));
        }
        self.post_json(
            "/auth/login/email-code",
            json!({"ticket":pending["ticket"]}),
        )
    }

    fn finish_password_login(&mut self, material: &Value) -> Result<Value> {
        let pending = self.pending_login.take().context("403: login_expired")?;
        let email = text(&pending["email"])?.to_owned();
        let bundle = &material["bundle"];
        // No password wrap (PA-14): the password signed in, a recovery key (or a passkey or
        // another device) unlocks; finish with `unlock_with_recovery_key(email, material, …)`.
        if crate::recovery_key::is_upgraded(bundle) {
            return Ok(json!({"step":"unlock","email":email,"material":material}));
        }
        // An older account without a stored proof: the password is first checked here.
        let master = crypto(
            json!({"wrapper":bundle["master_wrapper"],"derived_key":pending["key"],
                "context":purpose("master",json!({"account_id":bundle["account_id"]}))}),
            "password_unwrap",
        )
        .map_err(|_| anyhow::anyhow!(INVALID))?["key"]
            .clone();
        self.unlock(bundle, None, Some(&master))?;
        self.finish_challenge(&email, &material["challenge"])?;
        if material["password_verifier"] == false {
            // Best effort: the next login checks the password on the server.
            let _ = self.post_json("/me/password-verifier", json!({"proof":pending["proof"]}));
        }
        Ok(json!({"step":"done","account":self.account}))
    }

    /// `{method:"email"|"authenticator"|"off", authenticator_enrolled, password_verifier}`.
    pub fn second_factor_status(&mut self) -> Result<Value> {
        self.get("/me/second-factor")
    }

    /// Choose the second step for new devices. Turning it off needs a recent re-authentication
    /// and, when given, checks `password` against this device's wrapper first and stores its
    /// login proof (so only that password logs in).
    pub fn second_factor_set(&mut self, method: &str, password: Option<&str>) -> Result<Value> {
        let mut body = json!({"method":method});
        // Without a password wrap the stored login proof is already the password's (PA-14).
        let wrapped = self.bundle["master_wrapper"].is_object();
        if let Some(password) = password.filter(|p| !p.is_empty() && wrapped) {
            let wrapper = self.bundle["master_wrapper"].clone();
            let derived = crypto(
                json!({"password":password,"salt":wrapper["salt"]}),
                "password_login_proof",
            )
            .map_err(|_| anyhow::anyhow!("wrong_password"))?;
            crypto(
                json!({"wrapper":wrapper,"derived_key":derived["key"],
                    "context":purpose("master",json!({"account_id":self.bundle["account_id"]}))}),
                "password_unwrap",
            )
            .map_err(|_| anyhow::anyhow!("wrong_password"))?;
            body["password_proof"] = derived["proof"].clone();
        }
        self.call("PUT", "/me/second-factor", Some(body), Default::default())
    }

    /// Account protection at a glance (Settings → Security and the protect-your-account card):
    /// the second step, passkeys and recovery key.
    pub fn account_protection(&mut self) -> Result<Value> {
        let factor = self.second_factor_status()?;
        let recovery = self.recovery_status();
        let passkeys = factor["passkeys"].as_u64().unwrap_or(0);
        Ok(json!({
            "second_factor":factor["method"],
            "authenticator_enrolled":factor["authenticator_enrolled"],
            "passkeys":passkeys,
            "recovery_key":recovery["recovery_key"],
            "created_at":factor["created_at"],
            "has_connections":factor["has_connections"],
            "email":self.email,
            "protected": recovery["recovery_key"] == true || passkeys > 0,
        }))
    }
}
