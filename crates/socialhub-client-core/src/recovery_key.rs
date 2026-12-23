//! The key backup without a password wrap (privacy stage e, PA-14).
//!
//! Before: the server stores the master key wrapped by Argon2id(password) (`master_wrapper`),
//! so anyone holding the database can guess passwords offline and open the account's keys.
//! After: the master is wrapped only by high-entropy secrets: a random 256-bit recovery key
//! (`recovery_wrapper`), passkey PRF (`prf_wrappers`) and other signed-in devices (pairing).
//! The password still signs in (its login proof), it no longer unlocks anything.
//!
//! The upgrade never loses access:
//!
//! 1. [`Client::recovery_upgrade_start`] makes a new random recovery key and stores its wrap as
//!    `recovery_pending`. The password wrap and any older recovery key stay as they are.
//! 2. The user writes the key down and types it back ([`Client::recovery_upgrade_confirm`]),
//!    or uses it to sign in on another device ([`Client::unlock_with_recovery_key`]). Only once
//!    it opened the master on a device does the pending wrap become `recovery_wrapper`, and the
//!    password wrap is replaced by `password_login` (its salt and KDF, no envelope: the login
//!    proof keeps working, nothing it derives opens the master).
//!
//! The server refuses a password wrap on an upgraded account (`password_wrap_retired`), and
//! accepts the upgrade only with `privacy_e_on` (`SOCIALHUB_PRIVACY_E_ON`).
use crate::{crypto, decoded, encoded, recovery, Client, Transport};
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Value};

/// The same KDF as the password wrap, so the stored login proof stays valid.
pub fn kdf() -> Value {
    json!({"name":"argon2id","memory_kib":65536,"iterations":3,"parallelism":4})
}

/// The account keeps no password-derived wrap.
pub fn is_upgraded(bundle: &Value) -> bool {
    bundle["password_login"].is_object() && bundle["master_wrapper"].is_null()
}

/// `legacy` (password wrap only), `pending` (a new key is waiting for its confirmation; the
/// password wrap is still there) or `done`.
pub fn phase(bundle: &Value) -> &'static str {
    if is_upgraded(bundle) {
        "done"
    } else if bundle["recovery_pending"].is_object() {
        "pending"
    } else {
        "legacy"
    }
}

/// The password's login-only record and its login proof, from one Argon2id run with a fresh
/// salt: `{v:1, kind:"password_login", salt, kdf}` (no envelope).
pub fn login_record(password: &str) -> Result<(Value, String)> {
    recovery::check_password(password)?;
    let random = decoded(&crypto(json!({}), "random_key")?["key"])?;
    let salt = encoded(&random[..16]);
    let derived = crypto(
        json!({"password":password,"salt":salt}),
        "password_login_proof",
    )?;
    let proof = derived["proof"].as_str().context("kdf_failed")?.to_owned();
    Ok((
        json!({"v":1,"kind":"password_login","salt":salt,"kdf":kdf()}),
        proof,
    ))
}

/// The upgraded bundle: `wrapper` (opened by the confirmed key) becomes the recovery wrapper,
/// the password wrap becomes its login-only record with the same salt.
fn upgraded(bundle: &Value, wrapper: &Value) -> Result<Value> {
    let mut next = bundle.clone();
    let fields = next.as_object_mut().context("invalid_bundle")?;
    if let Some(old) = fields.remove("master_wrapper").filter(Value::is_object) {
        fields.insert(
            "password_login".into(),
            json!({"v":1,"kind":"password_login","salt":old["salt"],"kdf":old["kdf"]}),
        );
    }
    ensure!(fields.contains_key("password_login"), "password_required");
    fields.remove("recovery_pending");
    fields.insert("recovery_wrapper".into(), wrapper.clone());
    Ok(next)
}

/// Which wrapper the key opens: `recovery_wrapper` or `recovery_pending`, and the master.
pub(crate) fn open_with(bundle: &Value, key: &[u8]) -> Result<(&'static str, Value)> {
    for field in ["recovery_pending", "recovery_wrapper"] {
        if bundle[field].is_object() {
            if let Ok(master) = recovery::unwrap(&bundle[field], key, &bundle["account_id"]) {
                return Ok((field, master));
            }
        }
    }
    bail!("wrong_recovery_key")
}

impl<T: Transport> Client<T> {
    fn server_bundle(&mut self) -> Result<Value> {
        let me = self.get("/me")?;
        ensure!(
            me["bundle"]["auth_public_key"] == self.bundle["auth_public_key"],
            "credential_changed"
        );
        self.revision = me["revision"].clone();
        Ok(me["bundle"].clone())
    }

    /// `{phase, recovery_key, passkeys}` for the upgrade card in Settings → Security.
    pub fn recovery_upgrade_status(&self) -> Value {
        json!({
            "phase": phase(&self.bundle),
            "recovery_key": self.bundle["recovery_wrapper"].is_object(),
            "passkeys": self.bundle["prf_wrappers"].as_object().map(|o| o.len()).unwrap_or(0),
        })
    }

    /// Step 1: a new random recovery key, shown once. Its wrap waits as `recovery_pending`;
    /// the password wrap is kept until the key is confirmed. Calling it again replaces the
    /// pending key (the previous one was never confirmed).
    pub fn recovery_upgrade_start(&mut self) -> Result<String> {
        let mut bundle = self.server_bundle()?;
        let key = decoded(&crypto(json!({}), "random_key")?["key"])?;
        bundle["recovery_pending"] = recovery::wrap(&self.master, &key, &self.account["id"])?;
        self.update_bundle(bundle, None)?;
        Ok(recovery::format_key(&key))
    }

    /// Step 2: the user typed the key back. It must open the master on this device; then the
    /// password wrap is removed. An older recovery key the user still has is accepted too.
    pub fn recovery_upgrade_confirm(&mut self, recovery_key: &str) -> Result<Value> {
        let key = recovery::parse_key(recovery_key)?;
        let bundle = self.server_bundle()?;
        let (field, master) = open_with(&bundle, &key)?;
        ensure!(master == self.master, "vault_identity_mismatch");
        let wrapper = bundle[field].clone();
        let next = upgraded(&bundle, &wrapper)?;
        self.update_bundle(next, Some("recovery_upgrade"))
    }

    /// Sign in on a new device whose account has no password wrap (`password_login` answered
    /// `{step:"unlock"}`, or key material from an email code): the recovery key opens the
    /// master. A pending key used here counts as confirmed and finishes the upgrade.
    pub fn unlock_with_recovery_key(
        &mut self,
        email: &str,
        material: &Value,
        recovery_key: &str,
    ) -> Result<Value> {
        let key = recovery::parse_key(recovery_key)?;
        let bundle = &material["bundle"];
        let (field, master) = open_with(bundle, &key)?;
        self.unlock(bundle, None, Some(&master))?;
        let login = self.finish_challenge(email, &material["challenge"])?;
        if field == "recovery_pending" {
            let current = self.server_bundle()?;
            if current["recovery_pending"] == bundle["recovery_pending"] {
                let next = upgraded(&current, &current["recovery_pending"])?;
                self.update_bundle(next, Some("recovery_upgrade"))?;
            }
        }
        self.persist()?;
        Ok(json!({"step":"done","account":login}))
    }

    /// A password change on an upgraded account: a new login-only record and proof, never a
    /// wrap.
    pub(crate) fn change_login_password(&mut self, new_password: &str) -> Result<Value> {
        let (record, proof) = login_record(new_password)?;
        let mut bundle = self.server_bundle()?;
        ensure!(is_upgraded(&bundle), "invalid_bundle");
        bundle["password_login"] = record;
        self.password_proof = Some(proof);
        self.update_bundle(bundle, None)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_upgrade_keeps_the_salt_and_drops_every_password_wrap() {
        let bundle = json!({
            "v":1,"account_id":"a","prf_wrappers":{},
            "master_wrapper":{"kind":"password","v":1,"salt":"c2FsdHNhbHRzYWx0c2FsdA==","kdf":kdf(),"envelope":{"x":1}},
            "recovery_pending":{"v":1,"kind":"recovery","envelope":{"p":1}},
        });
        assert_eq!(phase(&bundle), "pending");
        let next = upgraded(&bundle, &bundle["recovery_pending"]).unwrap();
        assert!(is_upgraded(&next));
        assert_eq!(phase(&next), "done");
        assert!(next["master_wrapper"].is_null() && next["recovery_pending"].is_null());
        assert_eq!(
            next["password_login"]["salt"],
            bundle["master_wrapper"]["salt"]
        );
        assert!(next["password_login"]["envelope"].is_null());
        assert_eq!(next["recovery_wrapper"]["envelope"], json!({"p":1}));
    }

    #[test]
    fn a_login_record_holds_nothing_that_opens_a_key() {
        let (record, proof) = login_record("Quiet otters snorkel in April").unwrap();
        assert_eq!(
            record.as_object().unwrap().keys().collect::<Vec<_>>(),
            ["kdf", "kind", "salt", "v"]
        );
        assert_eq!(decoded(&record["salt"]).unwrap().len(), 16);
        assert_eq!(decoded(&json!(proof)).unwrap().len(), 32);
        assert!(login_record("short").is_err());
    }
}
