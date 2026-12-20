//! The offline in-person QR (docs/specs/offline-qr.md): this device's QR signing key and the
//! codes made from it, without the network.
//!
//! - [`Client::qr_key_ensure`] (online, once and then about monthly) makes the key on this
//!   device, registers its public half under an opaque key id and keeps the private half in
//!   the encrypted journal. It also keeps the server's clock offset.
//! - [`Client::qr_code_offline`] makes the code for the current 25-second slot. No I/O apart
//!   from the journal write of a first offset; it never waits for the server.
//! - Scanners check a v2 code's identity commitment with [`commits_to_person`].
use crate::{decoded, encoded, identity_fields, text, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use socialhub_crypto::qr;

const STATE: &str = "qr_key";

/// Does a scanned v2 token commit to `person` (the identity the server returned)? Like
/// [`crate::pq::fingerprint_matches`], an identity without PQ keys also matches by its
/// classical keys.
pub fn commits_to_person(token: &str, person: &Value) -> Result<bool> {
    let parsed = qr::parse(token)?;
    if parsed.commits_to(&crate::digest(&identity_fields(person))?) {
        return Ok(true);
    }
    Ok(person["pq"].is_object()
        && parsed.commits_to(&crate::digest(&crate::pq::classical_fields(person))?))
}

/// Does a scanned code (either version) name `person`?
pub fn code_names(token: &str, person: &Value) -> Result<bool> {
    if qr::is_v2(token) {
        return commits_to_person(token, person);
    }
    let fingerprint = token.split('.').nth(3).context("invalid_connection_code")?;
    crate::pq::fingerprint_matches(person, fingerprint)
}

impl<T: Transport> Client<T> {
    fn qr_now_ms(&self) -> i64 {
        (self.wall_clock)() as i64
    }

    /// This device's QR key record, if it belongs to the signed-in identity.
    fn qr_key(&self) -> Option<&Value> {
        let k = &self.state[STATE];
        (k.is_object() && k["account_id"] == self.account["id"]).then_some(k)
    }

    /// Is a QR key ready, so codes can be shown offline?
    pub fn qr_key_ready(&self) -> bool {
        self.qr_key().is_some()
    }

    /// Register a QR key if this device has none (or its key is due for rotation). Needs the
    /// network; returns `{key_id, registered}` and never removes a working key on failure.
    pub fn qr_key_ensure(&mut self) -> Result<Value> {
        ensure!(!self.token.is_null(), "offline");
        let now = self.qr_now_ms();
        if let Some(k) = self.qr_key() {
            let rotate = k["rotate_after"].as_i64().unwrap_or(0) * 1000;
            if now < rotate {
                return Ok(json!({"key_id":k["key_id"],"registered":false}));
            }
        }
        let (private, public, tag) = qr::new_key();
        let sent = self.qr_now_ms();
        let result = self.post_json(
            "/connections/qr-keys",
            json!({"public_key":encoded(public),"tag_secret":encoded(tag.as_ref())}),
        )?;
        let received = self.qr_now_ms();
        let key_id = text(&result["key_id"])?.to_owned();
        let previous = self
            .qr_key()
            .and_then(|k| k["key_id"].as_str())
            .map(str::to_owned);
        self.state[STATE] = json!({
            "account_id": self.account["id"],
            "key_id": key_id,
            "private_key": encoded(private.as_ref()),
            "expires_at": result["expires_at"],
            "rotate_after": result["rotate_after"],
        });
        if let Some(server) = result["server_time_ms"].as_i64() {
            // The server's clock minus ours, measured at the middle of the round trip.
            self.state["qr_clock_offset_ms"] = json!(server - (sent + received) / 2);
        }
        self.persist()?;
        if let Some(previous) = previous {
            // The old key stays valid on the server until it expires; revoke it now that the
            // new one is stored (best effort: it expires by itself).
            let _ = self.call(
                "DELETE",
                &format!("/connections/qr-keys/{previous}"),
                None,
                Default::default(),
            );
        }
        Ok(json!({"key_id":key_id,"registered":true}))
    }

    /// The code for the current slot, made on this device. `{token, slot, expires_at,
    /// refresh_in_ms, clock_offset_ms}`; `refresh_in_ms` is the time to the next slot.
    /// `qr_key_missing` until [`Self::qr_key_ensure`] ran once.
    pub fn qr_code_offline(&self) -> Result<Value> {
        self.qr_code_at(self.qr_now_ms())
    }

    /// [`Self::qr_code_offline`] at a given local time (tests, skew checks).
    pub fn qr_code_at(&self, local_ms: i64) -> Result<Value> {
        let k = self.qr_key().context("qr_key_missing")?;
        let expires = k["expires_at"].as_i64().unwrap_or(0) * 1000;
        let offset = self.state["qr_clock_offset_ms"].as_i64().unwrap_or(0);
        let now = local_ms + offset;
        ensure!(now < expires, "qr_key_expired");
        let private: [u8; 32] = decoded(&k["private_key"])?
            .try_into()
            .ok()
            .context("invalid_qr_key")?;
        let private = socialhub_crypto::stream::Zeroizing::new(private);
        let fingerprint = crate::digest(&identity_fields(&self.account))?;
        let slot = qr::slot_at(now.div_euclid(1000));
        let token = qr::payload(&private, text(&k["key_id"])?, &fingerprint, slot, None);
        let next = qr::slot_end(slot) * 1000;
        Ok(json!({
            "token": token,
            "slot": slot,
            "expires_at": qr::slot_end(slot + 1),
            "refresh_in_ms": next - now,
            "clock_offset_ms": offset,
        }))
    }

    /// The current code and the next `count - 1`, each with the local times it is shown
    /// (`starts_at_ms`, `ends_at_ms` on this device's clock). The app rotates through them by
    /// itself, so the QR keeps changing even while the core is busy with a slow network call.
    /// Codes of future slots exist only in memory until shown.
    pub fn qr_codes_ahead(&self, count: usize) -> Result<Vec<Value>> {
        let local = self.qr_now_ms();
        let offset = self.state["qr_clock_offset_ms"].as_i64().unwrap_or(0);
        let slot_ms = qr::SLOT_SECONDS * 1000;
        let first = qr::slot_at((local + offset).div_euclid(1000));
        (0..count.clamp(1, 16) as i64)
            .map(|i| {
                let slot = first + i;
                let start = slot * slot_ms - offset;
                let mut code = self.qr_code_at(start.max(local))?;
                code["starts_at_ms"] = json!(start);
                code["ends_at_ms"] = json!(start + slot_ms);
                Ok(code)
            })
            .collect()
    }

    /// Forget this device's QR key and revoke it on the server (sign-out; best effort, the
    /// server also revokes it with the device).
    pub fn qr_key_forget(&mut self) {
        if let Some(id) = self
            .qr_key()
            .and_then(|k| k["key_id"].as_str())
            .map(str::to_owned)
        {
            if !self.token.is_null() {
                let _ = self.call(
                    "DELETE",
                    &format!("/connections/qr-keys/{id}"),
                    None,
                    Default::default(),
                );
            }
        }
        if let Some(state) = self.state.as_object_mut() {
            state.remove(STATE);
        }
    }

    /// A code for the QR: made on this device when it has a key (registering one first if
    /// online and missing), else the old server-issued code.
    pub fn connection_code(&mut self) -> Result<Value> {
        if !self.qr_key_ready() && !self.token.is_null() {
            let _ = self.qr_key_ensure();
        }
        if self.qr_key_ready() {
            // Rotate when due; a failure keeps the current key.
            if !self.token.is_null() {
                let _ = self.qr_key_ensure();
            }
            if let Ok(code) = self.qr_code_offline() {
                return Ok(code);
            }
        }
        self.connection_code_v1()
    }

    /// The server-issued code of earlier releases (`POST /connections/code`).
    pub fn connection_code_v1(&mut self) -> Result<Value> {
        self.post_json("/connections/code", json!({}))
    }
}
