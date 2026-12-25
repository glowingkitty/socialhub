//! The offline in-person QR (docs/specs/offline-qr.md): this device's QR signing key and the
//! codes made from it, without the network.
//!
//! - [`Client::qr_key_prepare`] (no network; at sign-up, sign-in and launch) makes the key on
//!   this device under a random opaque key id and keeps it in the encrypted journal.
//! - [`Client::qr_key_ensure`] (online, lazily, then about monthly) registers its public half
//!   and keeps the server's clock offset.
//! - [`codes_from_material`] makes codes from [`Client::qr_material`] outside the core's queue.
//! - [`Client::qr_code_offline`] makes the code for the current 25-second slot. No I/O apart
//!   from the journal write of a first offset; it never waits for the server.
//! - Scanners check a v2 code's identity commitment with [`commits_to_person`].
use crate::{decoded, encoded, identity_fields, text, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use socialhub_crypto::qr;

const STATE: &str = "qr_key";
/// A key's life and when the device replaces it (the server's `KEY_DAYS`, `ROTATE_DAYS`).
const KEY_DAYS: i64 = 90;
const ROTATE_DAYS: i64 = 30;

/// Codes from [`Client::qr_material`] without a client: `{token, refresh_in_ms, profile_key,
/// upcoming}` like `qr_code_local`. Pure and fast (a few signatures), so the app calls it
/// directly instead of queueing behind the core's network calls.
pub fn codes_from_material(material: &Value, local_ms: i64, count: usize) -> Result<Value> {
    let upcoming = codes_ahead(material, local_ms, count)?;
    let mut code = upcoming[0].clone();
    code["profile_key"] = material["profile_key"].clone();
    code["upcoming"] = json!(upcoming);
    Ok(code)
}

fn code_at(m: &Value, local_ms: i64) -> Result<Value> {
    let offset = m["offset_ms"].as_i64().unwrap_or(0);
    let now = local_ms + offset;
    ensure!(
        now < m["expires_ms"].as_i64().unwrap_or(0),
        "qr_key_expired"
    );
    let private: [u8; 32] = decoded(&m["private_key"])?
        .try_into()
        .ok()
        .context("invalid_qr_key")?;
    let private = socialhub_crypto::stream::Zeroizing::new(private);
    let slot = qr::slot_at(now.div_euclid(1000));
    let token = qr::payload(
        &private,
        text(&m["key_id"])?,
        text(&m["fingerprint"])?,
        slot,
        None,
    );
    let next = qr::slot_end(slot) * 1000;
    Ok(json!({
        "token": token,
        "slot": slot,
        "expires_at": qr::slot_end(slot + 1),
        "refresh_in_ms": next - now,
        "clock_offset_ms": offset,
    }))
}

fn codes_ahead(m: &Value, local: i64, count: usize) -> Result<Vec<Value>> {
    let offset = m["offset_ms"].as_i64().unwrap_or(0);
    let slot_ms = qr::SLOT_SECONDS * 1000;
    let first = qr::slot_at((local + offset).div_euclid(1000));
    (0..count.clamp(1, 16) as i64)
        .map(|i| {
            let start = (first + i) * slot_ms - offset;
            let mut code = code_at(m, start.max(local))?;
            // PA-29 (Marco's decision B): a fresh random one-time key per code, from the OS, never
            // derived from anything; it goes into the QR text only (`&o=`).
            code["once"] = json!(crate::private_profile::qr_key(
                &crate::private_profile::random_key()?
            ));
            code["starts_at_ms"] = json!(start);
            code["ends_at_ms"] = json!(start + slot_ms);
            Ok(code)
        })
        .collect()
}

/// The context a one-time copy is sealed in: bound to the code's nonce, so a copy opens only
/// for its own code.
pub(crate) fn once_context(nonce: &str) -> Value {
    json!({"purpose":"qr-once","v":1,"nonce":nonce})
}

impl<T: Transport> Client<T> {
    /// Leave one sealed profile-key copy per shown code (`qr_copies_publish`, PA-29): sealed with
    /// the code's one-time key, which never leaves this device except in the QR. Nothing in
    /// lockdown mode (PA-31: strict variant), before the private profile exists, or for a guest
    /// without a profile. Background work: the codes show at once without it, and without a copy
    /// a scan uses the strict path (PA-32).
    pub fn qr_copies_publish(&mut self, codes: &Value) -> Result<Value> {
        ensure!(!self.token.is_null(), "offline");
        if !self.qr_private() {
            return Ok(json!({"stored":0,"reason":"off"}));
        }
        if !self.is_anonymous() && {
            let l = &self.preferences()?["lockdown"];
            *l == true || l["on"] == true
        } {
            return Ok(json!({"stored":0,"reason":"lockdown"}));
        }
        let Some(key) = crate::private_profile::key_bytes(&self.own_private()["key"])
            .filter(|_| self.own_private()["published"] == true)
        else {
            return Ok(json!({"stored":0,"reason":"no_profile"}));
        };
        let key_id = text(&self.state[STATE]["key_id"])?.to_owned();
        let mut copies = vec![];
        for code in codes.as_array().context("invalid_codes")?.iter().take(16) {
            let (Some(token), Some(once)) = (code["token"].as_str(), code["once"].as_str()) else {
                continue;
            };
            let parsed = qr::parse(token)?;
            let nonce = parsed.nonce_text();
            let once = crate::private_profile::parse_key(once)?;
            let sealed = socialhub_crypto::seal_bytes(&once, &key, &once_context(&nonce))?;
            // The slot lets the server drop the copy when the code expires (review S2).
            copies.push(
                json!({"nonce":nonce,"copy":serde_json::to_string(&sealed)?,"slot":parsed.slot}),
            );
        }
        if copies.is_empty() {
            return Ok(json!({"stored":0}));
        }
        self.call(
            "PUT",
            "/connections/qr-copies",
            Some(json!({"key_id":key_id,"copies":copies})),
            std::collections::BTreeMap::new(),
        )
    }

    /// Start watching for scans of this account's codes (`connection_code_watch`): the
    /// long-poll URL answers `{count}` the moment one is redeemed (speed, Marco 23 Dec).
    pub fn connection_code_watch(&mut self) -> Result<Value> {
        let mut out = self.post_json("/connections/code/watch", json!({}))?;
        let id = text(&out["watch_id"])?.to_owned();
        out["url"] = json!(format!(
            "{}/connections/code/wait/{id}",
            self.api_url.trim_end_matches('/')
        ));
        Ok(out)
    }

    /// The scanner's side (PA-29): open the copy the redemption returned with the code's
    /// one-time key and keep the owner's profile key, so About me opens at once.
    pub(crate) fn take_once_copy(
        &mut self,
        token: &str,
        once: &str,
        peer_id: &str,
        copy: &str,
    ) -> Result<socialhub_crypto::stream::Zeroizing<Vec<u8>>> {
        let nonce = qr::parse(token)?.nonce_text();
        let once = crate::private_profile::parse_key(once)?;
        let sealed: Value = serde_json::from_str(copy)?;
        let key = socialhub_crypto::open_bytes(&once, &sealed, &once_context(&nonce))?;
        ensure!(key.len() == 32, "invalid_profile_key");
        self.remember_peer_profile_key(peer_id, &key);
        Ok(key)
    }
}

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
    pub(crate) fn qr_now(&self) -> i64 {
        self.qr_now_ms()
    }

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

    /// Make this device's QR key here if it has none: no network, so the QR can be shown at
    /// once after sign-up, sign-in or launch. The key gets a random id now and is registered
    /// later by [`Self::qr_key_ensure`]. Returns whether a key was made.
    pub fn qr_key_prepare(&mut self) -> Result<bool> {
        if self.qr_key().is_some() || !self.account["id"].is_string() {
            return Ok(false);
        }
        let (private, _, _) = qr::new_key();
        let now = self.qr_now_ms() / 1000;
        self.state[STATE] = json!({
            "account_id": self.account["id"],
            "key_id": qr::new_key_id(),
            "private_key": encoded(private.as_ref()),
            "expires_at": now + KEY_DAYS * 86_400,
            "rotate_after": now + ROTATE_DAYS * 86_400,
            "registered": false,
        });
        self.persist()?;
        Ok(true)
    }

    /// Register this device's QR key if it isn't yet, and replace it when due (about monthly).
    /// Needs the network; returns `{key_id, registered}` and never removes a working key on
    /// failure. Codes made before registration count once it is registered.
    pub fn qr_key_ensure(&mut self) -> Result<Value> {
        ensure!(!self.token.is_null(), "offline");
        self.qr_key_prepare()?;
        let now = self.qr_now_ms();
        let k = self.qr_key().context("qr_key_missing")?.clone();
        // Older records (registered by the server) have no flag.
        let registered = k["registered"].as_bool().unwrap_or(true);
        let due = now >= k["rotate_after"].as_i64().unwrap_or(0) * 1000;
        if registered && !due {
            return Ok(json!({"key_id":k["key_id"],"registered":false}));
        }
        let (private, key_id, previous) = if registered {
            let (private, _, _) = qr::new_key();
            (
                private,
                qr::new_key_id(),
                k["key_id"].as_str().map(str::to_owned),
            )
        } else {
            let private: [u8; 32] = decoded(&k["private_key"])?
                .try_into()
                .ok()
                .context("invalid_qr_key")?;
            (
                socialhub_crypto::stream::Zeroizing::new(private),
                text(&k["key_id"])?.to_owned(),
                None,
            )
        };
        let sent = self.qr_now_ms();
        let result = match self.post_json(
            "/connections/qr-keys",
            json!({
                "public_key": encoded(qr::public_key(&private)),
                "tag_secret": encoded(qr::tag_secret(&private).as_ref()),
                "key_id": key_id,
            }),
        ) {
            Err(e) if format!("{e:#}").contains("qr_key_conflict") => {
                // Another key already has this id (practically never): start over with a new one.
                if let Some(state) = self.state.as_object_mut() {
                    state.remove(STATE);
                }
                self.qr_key_prepare()?;
                return Err(e);
            }
            other => other?,
        };
        let received = self.qr_now_ms();
        self.state[STATE] = json!({
            "account_id": self.account["id"],
            "key_id": key_id,
            "private_key": encoded(private.as_ref()),
            "expires_at": result["expires_at"],
            "rotate_after": result["rotate_after"],
            "registered": true,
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

    /// What the app needs to make codes by itself, outside the core's queue: the key, the
    /// identity fingerprint, the clock offset and the QR's profile key. Kept in memory only
    /// ([`codes_from_material`]).
    pub fn qr_material(&self, profile_key: Value) -> Result<Value> {
        let k = self.qr_key().context("qr_key_missing")?;
        Ok(json!({
            "key_id": k["key_id"],
            "private_key": k["private_key"],
            "fingerprint": crate::digest(&identity_fields(&self.account))?,
            "offset_ms": self.state["qr_clock_offset_ms"].as_i64().unwrap_or(0),
            "expires_ms": k["expires_at"].as_i64().unwrap_or(0) * 1000,
            "profile_key": profile_key,
        }))
    }

    /// The code for the current slot, made on this device. `{token, slot, expires_at,
    /// refresh_in_ms, clock_offset_ms}`; `refresh_in_ms` is the time to the next slot.
    /// `qr_key_missing` until [`Self::qr_key_prepare`] ran once.
    pub fn qr_code_offline(&self) -> Result<Value> {
        self.qr_code_at(self.qr_now_ms())
    }

    /// [`Self::qr_code_offline`] at a given local time (tests, skew checks).
    pub fn qr_code_at(&self, local_ms: i64) -> Result<Value> {
        code_at(&self.qr_material(Value::Null)?, local_ms)
    }

    /// The current code and the next `count - 1`, each with the local times it is shown
    /// (`starts_at_ms`, `ends_at_ms` on this device's clock). The app rotates through them by
    /// itself, so the QR keeps changing even while the core is busy with a slow network call.
    /// Codes of future slots exist only in memory until shown.
    pub fn qr_codes_ahead(&self, count: usize) -> Result<Vec<Value>> {
        codes_ahead(&self.qr_material(Value::Null)?, self.qr_now_ms(), count)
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
        let _ = self.qr_key_prepare();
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
