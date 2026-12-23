//! Optional user-held recovery key. A random 256-bit key wraps the same account master locally,
//! so someone who forgot the password (and has no surviving device or PRF passkey) can still
//! unlock the account. The server stores only the wrapper ciphertext. It is opt-in; whether to
//! offer it during signup is an open product decision (docs/specs/account-recovery.md).
use crate::{crypto, decoded, encoded, purpose, text, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;

const ALPHABET: &[u8; 32] = b"0123456789ABCDEFGHJKMNPQRSTVWXYZ";

/// Crockford base32 in groups of four, e.g. `7K2Q-…` (52 characters for 32 bytes).
pub fn format_key(bytes: &[u8]) -> String {
    let mut out = String::new();
    let (mut buffer, mut bits) = (0u32, 0);
    for b in bytes {
        buffer = (buffer << 8) | *b as u32;
        bits += 8;
        while bits >= 5 {
            bits -= 5;
            out.push(ALPHABET[((buffer >> bits) & 31) as usize] as char);
        }
    }
    if bits > 0 {
        out.push(ALPHABET[((buffer << (5 - bits)) & 31) as usize] as char);
    }
    out.as_bytes()
        .chunks(4)
        .map(|c| std::str::from_utf8(c).unwrap())
        .collect::<Vec<_>>()
        .join("-")
}
/// Accepts any case, spaces/dashes, and the usual Crockford look-alikes (O→0, I/L→1).
pub fn parse_key(text: &str) -> Result<Vec<u8>> {
    let mut out = vec![];
    let (mut buffer, mut bits) = (0u32, 0);
    for c in text.chars().filter(|c| !matches!(c, '-' | ' ' | '\t')) {
        let c = match c.to_ascii_uppercase() {
            'O' => '0',
            'I' | 'L' => '1',
            c => c,
        };
        let v = ALPHABET
            .iter()
            .position(|a| *a as char == c)
            .context("invalid_recovery_key")? as u32;
        buffer = (buffer << 5) | v;
        bits += 5;
        if bits >= 8 {
            bits -= 8;
            out.push((buffer >> bits) as u8);
        }
    }
    ensure!(out.len() == 32, "invalid_recovery_key");
    Ok(out)
}
fn context(account_id: &Value) -> Value {
    purpose("master-recovery", json!({"account_id":account_id}))
}
pub fn wrap(master: &Value, key: &[u8], account_id: &Value) -> Result<Value> {
    Ok(
        json!({"v":1,"kind":"recovery","envelope":crypto(json!({"key":encoded(key),"plaintext":master,"context":context(account_id)}),"seal")?}),
    )
}
pub fn unwrap(wrapper: &Value, key: &[u8], account_id: &Value) -> Result<Value> {
    ensure!(
        wrapper["v"] == 1 && wrapper["kind"] == "recovery",
        "no_recovery_key"
    );
    let plain = crypto(
        json!({"key":encoded(key),"envelope":wrapper["envelope"],"context":context(account_id)}),
        "open",
    )
    .map_err(|_| anyhow::anyhow!("wrong_recovery_key"))?;
    Ok(plain["plaintext"].clone())
}
/// The password is also the secret that unwraps the local master key. Check it on-device
/// before deriving or replacing a wrapper. Existing passwords can still unlock their wrappers.
pub fn password_problem(password: &str) -> Option<&'static str> {
    if password.chars().count() < 12 {
        return Some("password_too_short");
    }
    if password.len() > 1024 {
        return Some("password_too_long");
    }
    let lower = password.trim().to_ascii_lowercase();
    let stem = lower.trim_end_matches(|c: char| c.is_ascii_digit() || c.is_ascii_punctuation());
    let common = [
        "password",
        "passwordpassword",
        "mypassword",
        "password123password",
        "administrator",
        "letmein",
        "changeme",
        "iloveyou",
        "qwerty",
        "qwertyuiop",
        "welcome",
        "veryweakpassword",
        "123456789012",
        "123456789012345",
        "123456789123",
        "111111111111",
        "abc123abc123",
        "123123123123",
        "qwerty123456",
        "qwertyuiopasdf",
        "asdfghjkl",
        "correcthorsebatterystaple",
        "passwort",
        "motdepasse",
        "contraseña",
        "socialhub",
    ];
    let repeated = lower.chars().all(|c| lower.starts_with(c));
    if lower.is_empty() || repeated || common.contains(&lower.as_str()) || common.contains(&stem) {
        return Some("password_too_common");
    }
    None
}

pub fn check_password(password: &str) -> Result<()> {
    match password_problem(password) {
        Some("password_too_short") => anyhow::bail!("password_too_short_min_12"),
        Some(problem) => anyhow::bail!(problem),
        None => Ok(()),
    }
}

const BACKUP_CODE_PREFIX: &str = "B-";
const BACKUP_BATCH_SIZE: usize = 5;

fn backup_secret(key: &[u8], purpose: &[u8]) -> [u8; 32] {
    let mut hash = Sha256::new();
    hash.update(purpose);
    hash.update(key);
    hash.finalize().into()
}

struct BackupSecrets {
    id: String,
    proof: String,
    wrapping_key: [u8; 32],
}

fn backup_secrets(key: &[u8]) -> BackupSecrets {
    let id = backup_secret(key, b"socialhub backup code id v1");
    BackupSecrets {
        id: id[..16].iter().map(|byte| format!("{byte:02x}")).collect(),
        proof: encoded(backup_secret(key, b"socialhub backup code proof v1")),
        wrapping_key: backup_secret(key, b"socialhub backup code wrapping key v1"),
    }
}

pub fn is_backup_code(code: &str) -> bool {
    code.trim()
        .get(..2)
        .is_some_and(|prefix| prefix.eq_ignore_ascii_case(BACKUP_CODE_PREFIX))
}

impl<T: Transport> Client<T> {
    /// Replace the bundle (signed by this device). Credential changes need a recent
    /// re-authentication on the server (`403: reauthentication_required`).
    pub(crate) fn update_bundle(
        &mut self,
        mut bundle: Value,
        reason: Option<&str>,
    ) -> Result<Value> {
        // An account without a password wrap never gets one back (PA-14), not even a local
        // one from pairing.
        if bundle["password_login"].is_object() {
            if let Some(fields) = bundle.as_object_mut() {
                fields.remove("master_wrapper");
            }
        }
        let message = purpose(
            "bundle-update",
            json!({"account_id":self.account["id"],"expected_revision":self.revision,"bundle":bundle}),
        );
        let mut body = json!({"expected_revision":self.revision,"bundle":bundle,"signature":self.sign(&message,true)?});
        if let Some(reason) = reason {
            body["reason"] = json!(reason);
        }
        if let Some(proof) = self.password_proof.take() {
            body["password_verifier"] = json!(proof);
        }
        let result = self.call("PUT", "/me/bundle", Some(body), BTreeMap::new())?;
        self.bundle = bundle;
        self.revision = result["revision"].clone();
        self.persist()?;
        Ok(result)
    }
    pub fn claim_recovery_prompt(&mut self) -> Result<Value> {
        self.post_json("/me/security/recovery-prompt", json!({}))
    }

    pub fn backup_code_count(&mut self) -> Result<Value> {
        self.get("/me/security/backup-codes")
    }

    /// The five clear codes live only in this response to the device that generated them.
    pub fn replace_backup_codes(&mut self) -> Result<Value> {
        let mut clear = Vec::with_capacity(BACKUP_BATCH_SIZE);
        let mut sealed = Vec::with_capacity(BACKUP_BATCH_SIZE);
        for _ in 0..BACKUP_BATCH_SIZE {
            let code = decoded(&crypto(json!({}), "random_key")?["key"])?;
            let secrets = backup_secrets(&code);
            sealed.push(json!({
                "id":secrets.id,
                "verifier":secrets.proof,
                "wrapper":wrap(&self.master, &secrets.wrapping_key, &self.account["id"])?,
            }));
            clear.push(format!("{BACKUP_CODE_PREFIX}{}", format_key(&code)));
        }
        let result = self.call(
            "PUT",
            "/me/security/backup-codes",
            Some(json!({"codes":sealed})),
            BTreeMap::new(),
        )?;
        Ok(json!({"codes":clear,"count":result["count"]}))
    }

    pub fn recover_with_backup_code(
        &mut self,
        email: &str,
        verification_id: &str,
        email_code: &str,
        backup_code: &str,
        new_password: &str,
    ) -> Result<Value> {
        check_password(new_password)?;
        ensure!(is_backup_code(backup_code), "invalid_backup_code");
        let key = parse_key(&backup_code.trim()[2..]).context("invalid_backup_code")?;
        let secrets = backup_secrets(&key);
        let material = self.post_json(
            "/auth/recovery/backup",
            json!({
                "email":email, "verification_id":verification_id, "code":email_code,
                "backup_id":secrets.id,"proof":secrets.proof,
            }),
        )?;
        let master = unwrap(
            &material["wrapper"],
            &secrets.wrapping_key,
            &material["bundle"]["account_id"],
        )?;
        self.finish_password_reset(email, &material, &master, new_password)
    }

    pub fn reset_passkey_options(
        &mut self,
        email: &str,
        verification_id: &str,
        code: &str,
    ) -> Result<Value> {
        self.post_json(
            "/auth/recovery/passkey/options",
            json!({
                "email":email,"verification_id":verification_id,"code":code,
            }),
        )
    }

    pub fn recover_with_passkey(
        &mut self,
        email: &str,
        challenge_id: &str,
        credential: &Value,
        prf: &str,
        new_password: &str,
    ) -> Result<Value> {
        check_password(new_password)?;
        let material = self.post_json(
            "/auth/recovery/passkey/finish",
            json!({
                "challenge_id":challenge_id,"credential":credential,
            }),
        )?;
        let master = crypto(
            json!({
                "prf":prf,"wrapper":material["wrapper"],
                "context":purpose("master",json!({"account_id":material["bundle"]["account_id"]})),
            }),
            "prf_unwrap",
        )
        .context("passkey_prf_mismatch")?["key"]
            .clone();
        self.finish_password_reset(email, &material, &master, new_password)
    }

    pub fn recover_with_authenticator(
        &mut self,
        verification_id: &str,
        code: &str,
        authenticator_code: &str,
        new_password: &str,
    ) -> Result<Value> {
        check_password(new_password)?;
        let email = text(&self.email)?.to_owned();
        let master = self.master.clone();
        let material = self.post_json("/me/security/recover-authenticator", json!({
            "verification_id":verification_id,"code":code,"authenticator_code":authenticator_code,
        }))?;
        self.finish_password_reset(&email, &material, &master, new_password)
    }

    fn finish_password_reset(
        &mut self,
        email: &str,
        material: &Value,
        master: &Value,
        new_password: &str,
    ) -> Result<Value> {
        let bundle = &material["bundle"];
        if self.token.is_null() {
            self.unlock(bundle, None, Some(master))?;
        } else {
            // A linked or existing device is already unlocked. Keep its saved
            // bundle intact if the reset is rejected or the connection fails.
            ensure!(
                self.account["id"] == bundle["account_id"]
                    && self.bundle["auth_public_key"] == bundle["auth_public_key"]
                    && &self.master == master,
                "vault_identity_mismatch"
            );
        }
        // An account without a password wrap gets only a new login record (PA-14).
        let wrapped = if material["password_wrap"] == false {
            let (record, proof) = crate::recovery_key::login_record(new_password)?;
            json!({"wrapper":record,"proof":proof})
        } else {
            crypto(
                json!({
                    "key":master, "password":new_password,
                    "context":purpose("master",json!({"account_id":bundle["account_id"]})),
                }),
                "password_wrap_with_proof",
            )?
        };
        let signed = purpose(
            "password-reset",
            json!({
                "challenge_id":material["challenge_id"],"account_id":bundle["account_id"],
                "wrapper":wrapped["wrapper"], "password_verifier":wrapped["proof"],
            }),
        );
        let signature = self.sign(&signed, true)?;
        let result = self.post_json(
            "/auth/recovery/complete",
            json!({
                "challenge_id":signed["challenge_id"], "wrapper":signed["wrapper"],
                "password_verifier":signed["password_verifier"], "signature":signature,
            }),
        )?;
        self.bundle = result["bundle"].clone();
        self.accept_login(&result, email)?;
        self.persist()?;
        Ok(result)
    }

    /// Create (or replace) the recovery key. Returns the only copy: it is never stored locally.
    pub fn create_recovery_key(&mut self) -> Result<String> {
        // Without a password wrap the current key may be the only way back in: the new key
        // waits for its confirmation (recovery_key.rs).
        if crate::recovery_key::is_upgraded(&self.bundle) {
            return self.recovery_upgrade_start();
        }
        let key = decoded(&crypto(json!({}), "random_key")?["key"])?;
        let mut bundle = self.bundle.clone();
        bundle["recovery_wrapper"] = wrap(&self.master, &key, &self.account["id"])?;
        self.update_bundle(bundle, None)?;
        Ok(format_key(&key))
    }
    pub fn remove_recovery_key(&mut self) -> Result<Value> {
        let mut bundle = self.bundle.clone();
        ensure!(!bundle["recovery_wrapper"].is_null(), "no_recovery_key");
        bundle
            .as_object_mut()
            .context("invalid_bundle")?
            .remove("recovery_wrapper");
        self.update_bundle(bundle, None)
    }
    pub fn recovery_status(&self) -> Value {
        json!({"recovery_key":!self.bundle["recovery_wrapper"].is_null(),"password":!self.bundle["master_wrapper"].is_null(),"passkeys":self.bundle["prf_wrappers"].as_object().map(|o|o.len()).unwrap_or(0),"upgrade":crate::recovery_key::phase(&self.bundle)})
    }
    /// Forgotten password: unlock the master with the recovery key on a fresh device, sign in
    /// with the account's own authentication key, set a new password and **replace the used
    /// recovery key** in the same update (docs/specs/account-security.md). Returns
    /// `{revision, recovery_key}`: the new key, shown once. Every existing device, contact, post
    /// and grant keeps working because the master does not change.
    /// The key material comes from `fetch_key_material` (an email code), as for a password login.
    pub fn recover_with_key(
        &mut self,
        email: &str,
        material: &Value,
        recovery_key: &str,
        new_password: &str,
    ) -> Result<Value> {
        check_password(new_password)?;
        let key = parse_key(recovery_key)?;
        let response = material;
        let bundle = &response["bundle"];
        let (used, master) = crate::recovery_key::open_with(bundle, &key)?;
        self.unlock(bundle, None, Some(&master))?;
        self.finish_challenge(email, &response["challenge"])?;
        // Outside development the email code released only what the recovery key opens; the
        // signed-in device now gets the whole bundle, so the update keeps passkey wrappers.
        let me = self.get("/me")?;
        if me["bundle"]["auth_public_key"] == self.bundle["auth_public_key"] {
            self.bundle = me["bundle"].clone();
            self.revision = me["revision"].clone();
        }
        let mut next = self.bundle.clone();
        let new_key = decoded(&crypto(json!({}), "random_key")?["key"])?;
        // A pending key that opened the master is confirmed: the upgrade finishes here.
        if crate::recovery_key::is_upgraded(&next) || used == "recovery_pending" {
            // No password wrap (PA-14): a new login record; the used key stays until the new
            // one is confirmed on a device, so a key that was not written down loses nothing.
            let (record, proof) = crate::recovery_key::login_record(new_password)?;
            next["password_login"] = record;
            self.password_proof = Some(proof);
            next["recovery_wrapper"] = next[used].clone();
            next["recovery_pending"] = wrap(&self.master, &new_key, &self.account["id"])?;
        } else {
            let wrapped = crypto(
                json!({"key":self.master,"password":new_password,"context":purpose("master",json!({"account_id":self.account["id"]}))}),
                "password_wrap_with_proof",
            )?;
            next["master_wrapper"] = wrapped["wrapper"].clone();
            self.password_proof = wrapped["proof"].as_str().map(str::to_owned);
            next["recovery_wrapper"] = wrap(&self.master, &new_key, &self.account["id"])?;
        }
        let mut result = self.update_bundle(next, Some("recovery"))?;
        result["recovery_key"] = json!(format_key(&new_key));
        Ok(result)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn new_passwords_require_length_and_reject_common_choices() {
        for password in [
            "Password123!",
            "123456789012",
            "aaaaaaaaaaaa",
            "CorrectHorseBatteryStaple",
        ] {
            assert_eq!(password_problem(password), Some("password_too_common"));
        }
        assert_eq!(password_problem("short"), Some("password_too_short"));
        assert_eq!(
            password_problem(&"é".repeat(513)),
            Some("password_too_long")
        );
        assert_eq!(password_problem("Quiet otters snorkel in April"), None);
    }

    #[test]
    fn recovery_key_text_roundtrips_and_tolerates_typing() {
        let bytes: Vec<u8> = (0..32).map(|i| i * 7 + 3).collect();
        let text = format_key(&bytes);
        assert_eq!(text.len(), 52 + 12);
        assert_eq!(parse_key(&text).unwrap(), bytes);
        assert_eq!(
            parse_key(&text.to_lowercase().replace('-', " ")).unwrap(),
            bytes
        );
        assert!(parse_key("too-short").is_err());
        assert!(parse_key(&text.replace('0', "U")).is_err() || !text.contains('0'));
    }
    #[test]
    fn wrapper_opens_only_with_its_key_and_account() {
        let master = crypto(json!({}), "random_key").unwrap()["key"].clone();
        let key = [9u8; 32];
        let w = wrap(&master, &key, &json!("account-a")).unwrap();
        assert_eq!(unwrap(&w, &key, &json!("account-a")).unwrap(), master);
        assert!(unwrap(&w, &[8u8; 32], &json!("account-a")).is_err());
        assert!(unwrap(&w, &key, &json!("account-b")).is_err());
        assert!(check_password("short").is_err());
    }
}
