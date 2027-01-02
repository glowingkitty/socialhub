//! Account security on the client (docs/specs/account-security.md): this device's secret and
//! platform headers, the device list and remote sign-out, re-authentication, and the app-lock
//! PIN rules shared by the web app.
use crate::{decoded, encoded, Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// Wrong PINs allowed before the app lock makes each further try wait.
pub const FREE_PIN_TRIES: u32 = 5;
/// Seconds added per wrong PIN after the free tries.
pub const PIN_STEP_SECONDS: u32 = 30;

/// `true` when an error means this device was signed out (here or remotely) and must sign in
/// again with an email code, a passkey or a device link; the platform clears it like after a
/// deletion.
pub fn is_device_signed_out(error: &anyhow::Error) -> bool {
    let text = error.to_string();
    text.contains("device_signed_out") || text.contains("device_verification_required")
}

/// A PIN is 6 to 12 digits.
pub fn check_pin(pin: &str) -> Result<()> {
    ensure!(
        (6..=12).contains(&pin.len()) && pin.bytes().all(|b| b.is_ascii_digit()),
        "invalid_pin"
    );
    Ok(())
}

/// `{salt, hash}` (base64) for a new PIN.
pub fn pin_hash(pin: &str) -> Result<Value> {
    check_pin(pin)?;
    let salt = decoded(&crate::crypto(json!({}), "random_key")?["key"])?;
    let salt = &salt[..16];
    let hash = socialhub_crypto::pin_hash(pin, salt)?;
    Ok(json!({"salt": encoded(salt), "hash": encoded(hash)}))
}

/// Whether `pin` matches a stored `{salt, hash}`.
pub fn pin_verify(pin: &str, salt: &str, hash: &str) -> Result<bool> {
    if check_pin(pin).is_err() {
        return Ok(false);
    }
    let salt = decoded(&json!(salt))?;
    let expected = decoded(&json!(hash))?;
    let actual = socialhub_crypto::pin_hash(pin, &salt)?;
    Ok(expected.len() == actual.len()
        && expected
            .iter()
            .zip(actual.iter())
            .fold(0u8, |acc, (a, b)| acc | (a ^ b))
            == 0)
}

/// Seconds to wait before the next try after `failures` wrong PINs.
pub fn retry_delay(failures: u32) -> u32 {
    failures
        .saturating_sub(FREE_PIN_TRIES - 1)
        .saturating_mul(PIN_STEP_SECONDS)
        .min(3600)
}

impl<T: Transport> Client<T> {
    /// The random secret that tells this installation apart (kept in the encrypted journal).
    fn device_secret(&mut self) -> Option<String> {
        if let Some(secret) = self.state["session_device"].as_str() {
            return Some(secret.to_owned());
        }
        let state = self.state.as_object_mut()?;
        let bytes = decoded(&crate::crypto(json!({}), "random_key").ok()?["key"]).ok()?;
        use base64::Engine;
        let secret = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(bytes);
        state.insert("session_device".into(), json!(secret));
        Some(secret)
    }
    /// `X-SocialHub-Device`, `X-SocialHub-Platform` and `Accept-Language` for every request.
    pub(crate) fn device_headers(&mut self, headers: &mut BTreeMap<String, String>) {
        if let Some(secret) = self.device_secret() {
            headers.insert(
                "X-SocialHub-Device".into(),
                format!("{}.{secret}", self.device_id),
            );
        }
        if !self.device_platform.is_empty() {
            headers.insert("X-SocialHub-Platform".into(), self.device_platform.clone());
        }
        if !self.language.is_empty() {
            headers.insert("Accept-Language".into(), self.language.clone());
        }
    }
    /// The app's UI language (`de`, `pt-BR`): sent with every request from now on, and stored on
    /// the account when signed in (or an online guest) so emails and pushes use it
    /// (`PUT /settings/language`). Returns `{language, languages}` or `{}` when not signed in.
    pub fn set_language(&mut self, language: &str) -> Result<Value> {
        ensure!(valid_language(language), "invalid_language");
        let result = if self.token.is_null() {
            json!({})
        } else {
            self.call(
                "PUT",
                "/settings/language",
                Some(json!({"language": language})),
                BTreeMap::new(),
            )?
        };
        self.language = language.to_owned();
        Ok(result)
    }
    /// `{devices:[{id,label,platform,created_at,last_seen_at,current}], reauth_until}`.
    pub fn security_devices(&mut self) -> Result<Value> {
        self.get("/me/devices")
    }
    /// Sign another device out (not this one: use sign-out).
    pub fn sign_out_device(&mut self, id: &str) -> Result<Value> {
        ensure!(uuid::Uuid::parse_str(id).is_ok(), "invalid_device");
        self.post_json(&format!("/me/devices/{id}/sign-out"), json!({}))
    }
    pub fn sign_out_other_devices(&mut self) -> Result<Value> {
        self.post_json("/me/devices/sign-out-others", json!({}))
    }
    /// Change the account's username (docs/specs/account-changes.md): once every 30 days; nobody
    /// else can take the old one for 90 days. Returns `{account, next_change_at}`.
    pub fn change_username(&mut self, username: &str) -> Result<Value> {
        ensure!(
            crate::peer_cards::valid_username(username),
            "invalid_username"
        );
        let result = self.call(
            "PUT",
            "/me/username",
            Some(json!({"username": username})),
            BTreeMap::new(),
        )?;
        self.account = result["account"].clone();
        self.sync_profile_with_account();
        self.persist()?;
        Ok(result)
    }

    /// After a fresh login check ([`Self::reauthenticate`]): a code to the new email address.
    pub fn email_change_code(&mut self, email: &str) -> Result<Value> {
        self.post_json("/me/email/code", json!({"email": email}))
    }

    /// Use the new email address, with the code sent to it. The old address gets a note.
    pub fn change_email(
        &mut self,
        email: &str,
        verification_id: &str,
        code: &str,
    ) -> Result<Value> {
        let result = self.call(
            "PUT",
            "/me/email",
            Some(json!({"email": email, "verification_id": verification_id, "code": code})),
            BTreeMap::new(),
        )?;
        self.email = result["email"].clone();
        self.persist()?;
        Ok(result)
    }

    /// What the plan in force allows, guests included; empty while limits don't follow the plan.
    pub fn my_limits(&mut self) -> Result<Value> {
        self.get("/me/limits")
    }
    /// Guests send files only where the server allows it (Guest and Plus); it also checks every upload.
    pub(crate) fn ensure_sends_files(&mut self) -> Result<()> {
        ensure!(
            !self.is_anonymous() || self.my_limits()?["file_bytes"].is_u64(),
            "account_required"
        );
        Ok(())
    }
    /// Without a paid plan: go on with one device (`None`: this one) and pause the others. They
    /// keep everything.
    pub fn use_only_device(&mut self, id: Option<&str>) -> Result<Value> {
        self.post_json("/me/devices/use-only", json!({ "id": id }))
    }
    /// How to confirm a security change: `{methods, passkey?, email?}`.
    pub fn reauth_options(&mut self) -> Result<Value> {
        self.post_json("/me/security/reauth/options", json!({}))
    }
    pub fn reauth_email_code(&mut self) -> Result<Value> {
        self.post_json("/me/security/reauth/email-code", json!({}))
    }
    /// `{method:"passkey", passkey}`, `{method:"authenticator", code}` or
    /// `{method:"email", verification_id, code}` → `{reauth_until}`.
    pub fn reauthenticate(&mut self, proof: &Value) -> Result<Value> {
        let mut body = json!({});
        for key in ["method", "code", "verification_id", "passkey"] {
            if !proof[key].is_null() {
                body[key] = proof[key].clone();
            }
        }
        ensure!(body["method"].is_string(), "invalid_method");
        self.post_json("/me/security/reauth", body)
    }
}

/// A BCP 47 language tag the apps use: `de`, `pt-BR`, `zh-Hant`.
pub fn valid_language(tag: &str) -> bool {
    let mut parts = tag.split('-');
    let primary = parts.next().unwrap_or("");
    (2..=3).contains(&primary.len())
        && primary.chars().all(|c| c.is_ascii_lowercase())
        && parts.all(|p| (2..=4).contains(&p.len()) && p.chars().all(|c| c.is_ascii_alphanumeric()))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn pin_rules() {
        assert!(check_pin("12345").is_err());
        assert!(check_pin("12345a").is_err());
        check_pin("123456").unwrap();
        assert!(check_pin("1234567890123").is_err());
        let stored = pin_hash("246810").unwrap();
        let (salt, hash) = (
            stored["salt"].as_str().unwrap(),
            stored["hash"].as_str().unwrap(),
        );
        assert!(pin_verify("246810", salt, hash).unwrap());
        assert!(!pin_verify("246811", salt, hash).unwrap());
        assert!(!pin_verify("x", salt, hash).unwrap());
        assert_eq!(retry_delay(0), 0);
        assert_eq!(retry_delay(4), 0);
        assert_eq!(retry_delay(5), 30);
        assert_eq!(retry_delay(6), 60);
        assert_eq!(retry_delay(1000), 3600);
    }
}
