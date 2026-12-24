//! Shared encrypted account/device workflows. Platform adapters provide HTTP and durable storage.
//! The core performs no filesystem or network I/O unless the optional `native` feature is used.
use anyhow::{bail, ensure, Context, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;

pub mod about_story;
pub mod account_security;
pub mod anonymous;
pub mod audience;
pub mod avatar;
pub mod birthday;
pub mod calls;
pub mod chat_backup;
pub mod chat_clear;
pub mod chat_history;
mod chat_journal;
pub mod chat_messages;
pub mod chat_place;
pub mod checkins;
pub mod community;
pub mod contact_discovery;
pub mod contact_form;
pub mod contact_model;
pub mod contact_sync;
pub mod contacts;
pub mod crosspost;
pub mod disappearing;
pub mod event_marks;
pub mod group_links;
pub mod grouping;
pub mod groups;
pub mod home_address;
pub mod import;
pub mod instrument;
pub mod interests;
pub mod invite_links;
pub mod items;
pub mod link_preview;
pub mod links;
pub mod login;
pub mod media;
pub mod media_sync;
pub mod meeting_places;
pub mod mentions;
pub mod message_requests;
pub mod message_summaries;
pub mod notifications;
pub mod qr_codes;
mod scheduled_messages;
pub mod shared_items;
/// Metadata removal and the AI marker for photos and videos (`socialhub-media-meta`).
pub use socialhub_media_meta as media_meta;
pub mod last_seen;
#[cfg(feature = "native")]
pub mod native;
pub mod pairing;
pub mod passkeys;
pub mod peer_cards;
pub mod places;
pub mod post_drafts;
pub mod posting;
pub mod pq;
pub mod preferences;
pub mod privacy;
pub mod private_profile;
pub mod profile_image;
pub mod profile_image_backfill;
pub mod profile_links;
pub mod profile_pictures;
pub mod receipts;
pub mod reconcile;
pub mod recovery;
pub mod relations;
pub mod reminders;
pub mod stickers;
pub mod timeline;
pub mod transcripts;
pub mod verification;

pub fn uid() -> String {
    uuid::Uuid::new_v4().to_string()
}
pub fn encoded(data: impl AsRef<[u8]>) -> String {
    STANDARD.encode(data)
}
pub fn decoded(data: &Value) -> Result<Vec<u8>> {
    Ok(STANDARD.decode(data.as_str().context("invalid_base64")?)?)
}
pub fn canonical(value: &Value) -> Result<Vec<u8>> {
    socialhub_crypto::canonical(value)
}
/// Characters per post (owner decision, 29 Nov 2026: Instagram's caption limit).
pub const MAX_POST_TEXT: usize = 2200;
pub fn digest(value: &Value) -> Result<String> {
    Ok(format!("{:x}", Sha256::digest(canonical(value)?)))
}
pub fn crypto(mut request: Value, op: &str) -> Result<Value> {
    request["op"] = json!(op);
    socialhub_crypto::request(&request)
}
/// A private post's key commitment (docs/specs/report-evidence.md) must match the content key
/// that opens it. A post whose author committed to a different key is refused like a broken
/// signature, so nobody is shown a post they could not report with verifiable evidence. Posts
/// sealed before commitments existed have none.
pub(crate) fn check_key_commitment(header: &Value, key: &Value) -> Result<()> {
    if let Some(commitment) = header["key_commitment"].as_str() {
        ensure!(
            socialhub_crypto::verify_post_key_commitment(
                &decoded(key)?,
                text(&header["post_id"])?,
                commitment
            ),
            "key_commitment_mismatch"
        );
    }
    Ok(())
}
pub fn decode_json(value: &Value) -> Result<Value> {
    Ok(serde_json::from_slice(&decoded(value)?)?)
}
/// The identity a peer pins and a fingerprint covers: the classical public keys and, once the
/// person has one, the signed PQ identity (`pq.rs`).
pub fn identity_fields(person: &Value) -> Value {
    let mut fields = pq::classical_fields(person);
    if person["pq"].is_object() {
        fields["pq"] = person["pq"].clone();
    }
    fields
}
pub fn text(value: &Value) -> Result<&str> {
    value.as_str().context("invalid_record")
}
fn array(value: &Value) -> Result<&Vec<Value>> {
    value.as_array().context("invalid_record")
}
fn number(value: &Value) -> Result<u64> {
    value.as_u64().context("invalid_record")
}
fn purpose(name: &str, mut fields: Value) -> Value {
    fields["purpose"] = json!(name);
    fields
}

/// What a private post version is sealed for (see `Client::seal_post`).
pub(crate) struct Seal {
    pub(crate) epoch_id: Value,
    pub(crate) epoch_key: Value,
    pub(crate) content_key: Option<Value>,
}

#[derive(Clone, Debug, Default)]
pub struct Request {
    pub method: String,
    pub path: String,
    pub headers: BTreeMap<String, String>,
    pub query: BTreeMap<String, String>,
    pub json: Option<Value>,
    pub body: Option<Vec<u8>>,
}
#[derive(Clone, Debug)]
pub struct Response {
    pub status: u16,
    pub json: Option<Value>,
    pub body: Vec<u8>,
}
impl Response {
    pub fn json(status: u16, value: Value) -> Self {
        Self {
            status,
            json: Some(value),
            body: vec![],
        }
    }
}
pub trait Transport {
    fn request(&mut self, request: Request) -> Result<Response>;
    /// Send independent requests, up to `parallel` at a time; results keep the input order.
    /// The default sends them one after another (platforms without threads, WASM).
    fn request_many(&mut self, requests: Vec<Request>, parallel: usize) -> Vec<Result<Response>> {
        let _ = parallel;
        requests.into_iter().map(|r| self.request(r)).collect()
    }
}
/// Largest MLS message a guest may send (the server's `guest_message_bytes`).
pub const GUEST_MESSAGE_BYTES: usize = 16 * 1024;
/// Requests in flight at once for media chunks and contact photos (bounded memory:
/// at most this many 1 MiB chunks are held).
pub const PARALLEL_TRANSFERS: usize = 8;
/// Implementations must atomically replace and durably commit the encrypted record.
/// A platform must hold its exclusive device writer lease for the entire client lifetime.
pub trait Journal {
    fn save(&mut self, record: &Value) -> Result<()>;
}

#[derive(Serialize, Deserialize)]
pub struct Session {
    pub token: Value,
    pub account: Value,
    pub revision: Value,
    pub email: Value,
    pub adapter: String,
    pub state: Value,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    page_directory: Option<chat_journal::Directory>,
}

pub struct Client<T: Transport> {
    pub api_url: String,
    pub transport: T,
    pub token: Value,
    pub account: Value,
    pub bundle: Value,
    pub master: Value,
    pub vault: Value,
    pub device_id: String,
    pub state: Value,
    pub adapter: String,
    pub revision: Value,
    pub email: Value,
    pub journal: Option<Box<dyn Journal>>,
    /// Unix milliseconds for contact edit clocks; platforms without `SystemTime` replace it.
    pub wall_clock: fn() -> u64,
    /// Optional check of private media before encryption. Unset: no analysis happens (the
    /// policy is an open decision, docs/specs/media.md).
    pub media_check: Option<fn(&Value) -> Result<()>>,
    /// Push contact changes in batches (`POST /records/batch`); `false` sends one request each.
    pub contact_batch: bool,
    sealed_history: Option<chat_journal::SealedHistory>,
    pub(crate) history_indexes: BTreeMap<String, chat_messages::HistoryIndex>,
    /// Syncs since the last reconcile, per chat (not persisted: one pass per launch).
    pub(crate) reconcile_ticks: BTreeMap<String, u32>,
    audience_cache: BTreeMap<String, Value>,
    /// Recipient notification keys by `chat:<id>` / `post:<id>`, with when they were fetched
    /// (wall clock ms); reused for `notifications::KEY_CACHE_MS`.
    notify_keys: BTreeMap<String, (u64, Value)>,
    view_once_open: Option<(String, String)>,
    poisoned: bool,
    /// A sync can change membership or accept packets before a later request fails.
    sync_write_pending: bool,
    /// The id the next sent message takes (`chat_send`'s `message_id`): the app shows the bubble
    /// under it at once and the server's copy replaces it in place (docs/specs/chat-sending.md).
    next_message_id: Option<String>,
    /// While set, uploaded chat objects are an own-device copy for this device only
    /// (`media_sync::media_refill`; the server waits for that device's acknowledgement alone).
    pub media_for_device: Option<String>,
    /// Per chat: the last `GET /chats/{id}` and its sealed receipts (receipts.rs).
    receipts: BTreeMap<String, Value>,
    /// Opened receipts by `chat/account/device`: the sealed digest and the verified body.
    opened_receipt: BTreeMap<String, (String, Value)>,
    /// The synced read-receipt settings and when they were read.
    receipt_prefs: Option<(u64, Value)>,
    /// Archive keys by `chat/epoch` (a grant never changes).
    archive_keys: BTreeMap<String, Value>,
    /// Whether this process already checked the met/close audience grants once (self-heal on
    /// app open, `sync_peer_cards`).
    pub(crate) audiences_checked: bool,
    /// Whether this process already ran the once-per-start device heal (`heal_device`).
    pub(crate) device_healed: bool,
    /// What this installation is, sent as `X-SocialHub-Platform` (`web`, `iphone`, `ipad`,
    /// `mac`, `watch`, `cli`, `tui`; empty: not sent). docs/specs/account-security.md.
    pub device_platform: String,
    /// The app's UI language (`de`; empty: not sent), sent as `Accept-Language` so emails and
    /// answers before sign-in use it, and stored on the account (`set_language`). docs/i18n.md.
    pub language: String,
    /// A device link approved by a signed-in device (`pair id`, `poll token`): sent with the
    /// sign-in that finishes the link, so the server counts it as a strong sign-in.
    pub(crate) pair_proof: Option<(String, String)>,
    /// The login proof of a password this device just set (signup, password change, guest
    /// upgrade, recovery): sent with that change, never persisted. docs/specs/login.md.
    pub(crate) password_proof: Option<String>,
    /// A password login waiting for its second step (`login::password_login`).
    pub(crate) pending_login: Option<Value>,
}
impl<T: Transport> Client<T> {
    pub fn new(api_url: &str, transport: T) -> Result<Self> {
        let url = url::Url::parse(api_url)?;
        ensure!(
            url.scheme() == "https"
                || (url.scheme() == "http"
                    && matches!(
                        url.host_str(),
                        Some("localhost" | "127.0.0.1" | "testserver")
                    )),
            "HTTPS is required outside local development"
        );
        ensure!(
            url.username().is_empty() && url.password().is_none(),
            "credentials_in_api_url"
        );
        Ok(Self {
            api_url: api_url.trim_end_matches('/').into(),
            transport,
            token: Value::Null,
            account: Value::Null,
            bundle: Value::Null,
            master: Value::Null,
            vault: Value::Null,
            device_id: uid(),
            state: json!({"groups":{},"history":{},"packages":{},"package_state":null,"cursor":{},"outbox":null,"peers":{}}),
            // New chats use the hybrid post-quantum MLS suite (docs/reports/post-quantum.md).
            adapter: "openmls-pq".into(),
            revision: Value::Null,
            email: Value::Null,
            journal: None,
            wall_clock: contact_sync::system_ms,
            media_check: None,
            contact_batch: true,
            sealed_history: None,
            history_indexes: BTreeMap::new(),
            reconcile_ticks: BTreeMap::new(),
            audience_cache: BTreeMap::new(),
            notify_keys: BTreeMap::new(),
            view_once_open: None,
            next_message_id: None,
            media_for_device: None,
            receipts: BTreeMap::new(),
            opened_receipt: BTreeMap::new(),
            receipt_prefs: None,
            archive_keys: BTreeMap::new(),
            poisoned: false,
            sync_write_pending: false,
            audiences_checked: false,
            device_healed: false,
            device_platform: String::new(),
            language: String::new(),
            pair_proof: None,
            password_proof: None,
            pending_login: None,
        })
    }
    fn healthy(&self) -> Result<()> {
        ensure!(!self.poisoned, "journal_write_failed_reload_required");
        Ok(())
    }
    /// Seal device state with a v1/v2 header, or v3 when a chat needs indexed event pages.
    pub fn encrypted_record(&self) -> Result<Value> {
        self.healthy()?;
        let mut payload = json!({"token":self.token,"account":self.account,"revision":self.revision,"email":self.email,"adapter":self.adapter});
        let mut state = serde_json::Map::new();
        for (key, value) in self.state.as_object().context("invalid_device_state")? {
            if key != "history" || !value.is_object() {
                state.insert(key.clone(), value.clone());
            } else {
                state.insert(key.clone(), Value::Object(serde_json::Map::new()));
            }
        }
        payload["state"] = Value::Object(state);
        let mut context = purpose(
            "device-journal",
            json!({"account_id":self.account["id"],"device_id":self.device_id}),
        );
        // Byte API: a journal with thousands of contacts exceeds the JSON API's 8 MiB guard.
        let key = socialhub_crypto::stream::Zeroizing::new(decoded(&self.master)?);
        let (directory, pages, page_bytes) = self.pack_chat_pages(&mut payload["state"], &key)?;
        if let Some(directory) = directory {
            context["format"] = json!(3);
            payload["page_directory"] = serde_json::to_value(directory)?;
        }
        let plain = socialhub_crypto::stream::Zeroizing::new(canonical(&payload)?);
        // Device-owned history grows past one envelope (docs/specs/chat-history.md "Storage"):
        // refuse before anything is overwritten (the platform then keeps its last journal and
        // sends no acknowledgements) rather than write a journal nobody can open again.
        ensure!(
            plain.len() + page_bytes <= JOURNAL_MAX_BYTES,
            "journal_too_large"
        );
        let mut record =
            json!({"v":1,"api_url":self.api_url,"device_id":self.device_id,"bundle":self.bundle});
        if plain.len() <= JOURNAL_PART_BYTES {
            record["envelope"] = socialhub_crypto::seal_bytes(&key, &plain, &context)?;
        } else {
            let write = uid();
            let parts: Vec<_> = plain.chunks(JOURNAL_PART_BYTES).collect();
            let envelopes = parts
                .iter()
                .enumerate()
                .map(|(index, part)| {
                    socialhub_crypto::seal_bytes(
                        &key,
                        part,
                        &journal_part_context(&context, &write, index, parts.len()),
                    )
                })
                .collect::<Result<Vec<_>>>()?;
            record["v"] = json!(2);
            record["write"] = json!(write);
            record["envelopes"] = Value::Array(envelopes);
        }
        if !pages.is_empty() {
            record["v"] = json!(3);
            record["pages"] = Value::Array(pages);
        }
        Ok(record)
    }
    pub fn from_record(record: &Value, password: &str, transport: T) -> Result<Self> {
        Self::restore(record, Some(password), None, transport)
    }
    /// Open a journal with the password or with an already unwrapped master key (a platform
    /// that keeps the master key under a non-extractable device key, e.g. the browser).
    pub fn restore(
        record: &Value,
        password: Option<&str>,
        master: Option<&Value>,
        transport: T,
    ) -> Result<Self> {
        Self::open_journal(record, password, master, transport, false)
    }

    pub fn restore_chat_reader(record: &Value, master: &Value, transport: T) -> Result<Self> {
        Self::open_journal(record, None, Some(master), transport, true)
    }

    pub fn supply_chat_page(&mut self, slot: usize, envelope: &Value) -> Result<()> {
        let reader = self.sealed_history.as_mut().context("not_a_chat_reader")?;
        let result = reader.supply(slot, envelope);
        if result.is_err() {
            reader.release_supplied();
        }
        result
    }

    fn open_journal(
        record: &Value,
        password: Option<&str>,
        master: Option<&Value>,
        transport: T,
        reader: bool,
    ) -> Result<Self> {
        ensure!(
            matches!(record["v"].as_u64(), Some(1..=3)),
            "unsupported journal"
        );
        let mut c = Self::new(text(&record["api_url"])?, transport)?;
        c.unlock(&record["bundle"], password, master)?;
        c.device_id = text(&record["device_id"])?.into();
        let mut context = purpose(
            "device-journal",
            json!({"account_id":c.bundle["account_id"],"device_id":c.device_id}),
        );
        let key = socialhub_crypto::stream::Zeroizing::new(decoded(&c.master)?);
        let paged = record["v"] == 3;
        if paged {
            context["format"] = json!(3)
        }
        let plain = if record["v"] == 1 || (paged && !record["envelope"].is_null()) {
            socialhub_crypto::open_bytes(&key, &record["envelope"], &context)?
        } else {
            let write = text(&record["write"])?;
            let envelopes = record["envelopes"].as_array().context("invalid_journal")?;
            ensure!(
                envelopes.len() >= 2
                    && envelopes.len() <= JOURNAL_MAX_BYTES / JOURNAL_PART_BYTES + 1,
                "invalid_journal"
            );
            let mut plain = socialhub_crypto::stream::Zeroizing::new(Vec::new());
            for (index, envelope) in envelopes.iter().enumerate() {
                let part = socialhub_crypto::open_bytes(
                    &key,
                    envelope,
                    &journal_part_context(&context, write, index, envelopes.len()),
                )?;
                plain.extend_from_slice(&part);
            }
            plain
        };
        let payload: Session = serde_json::from_slice(&plain)?;
        ensure!(
            payload.account["id"] == c.bundle["account_id"],
            "vault_identity_mismatch"
        );
        c.token = payload.token;
        c.account = payload.account;
        c.revision = payload.revision;
        c.email = payload.email;
        // Sessions saved before the hybrid MLS suite move to it; `mls-rs` stays a test choice.
        c.adapter = if payload.adapter == "openmls" {
            "openmls-pq".into()
        } else {
            payload.adapter
        };
        c.state = payload.state;
        if paged {
            let mut sealed = chat_journal::SealedHistory::new(
                payload.page_directory.context("missing_journal_index")?,
                if reader && record["detached_pages"] == true {
                    None
                } else {
                    Some(
                        record["pages"]
                            .as_array()
                            .context("missing_journal_pages")?,
                    )
                },
                &mut c.history_indexes,
            )?;
            if reader {
                c.sealed_history = Some(sealed);
            } else {
                sealed.restore_all(&c.device_id, &c.master, &mut c.state["history"])?;
            }
        }
        if let Some(history) = c.state.get_mut("history").and_then(Value::as_object_mut) {
            for (id, value) in history.iter_mut() {
                if let Some(chat) = value.as_array_mut() {
                    let before = chat.len();
                    chat.retain(|message| !message_summaries::is_retired_summary(message));
                    if chat.len() != before {
                        c.history_indexes.remove(id);
                    }
                }
            }
        }
        Ok(c)
    }
    pub fn persist(&mut self) -> Result<()> {
        self.healthy()?;
        if let Some(mut journal) = self.journal.take() {
            // The local journal retains the writer lease throughout encryption and commit.
            let result = self
                .encrypted_record()
                .and_then(|record| journal.save(&record));
            self.journal = Some(journal);
            if let Err(error) = result {
                self.poisoned = true;
                return Err(error.context("journal_write_failed_reload_required"));
            }
        }
        self.sync_write_pending = false;
        Ok(())
    }
    pub fn request(&mut self, mut request: Request) -> Result<Response> {
        self.healthy()?;
        if let Some(token) = self.token.as_str() {
            request
                .headers
                .insert("Authorization".into(), format!("Bearer {token}"));
        }
        self.device_headers(&mut request.headers);
        if request.path == "/auth/finish" {
            if let Some((id, token)) = &self.pair_proof {
                request.headers.insert("X-Pair-Id".into(), id.clone());
                request.headers.insert("X-Pair-Token".into(), token.clone());
            }
        }
        let response = self.transport.request(request)?;
        if response.status >= 400 {
            bail!(refusal(&response));
        }
        Ok(response)
    }
    /// Several independent requests, sent in parallel where the transport supports it. Fails
    /// with the first error (in input order) after all have finished.
    pub fn request_many(&mut self, mut requests: Vec<Request>) -> Result<Vec<Response>> {
        self.healthy()?;
        if let Some(token) = self.token.as_str() {
            for r in &mut requests {
                r.headers
                    .insert("Authorization".into(), format!("Bearer {token}"));
            }
        }
        let mut device = BTreeMap::new();
        self.device_headers(&mut device);
        for r in &mut requests {
            r.headers.extend(device.clone());
        }
        let mut out = Vec::with_capacity(requests.len());
        for response in self.transport.request_many(requests, PARALLEL_TRANSFERS) {
            let response = response?;
            if response.status >= 400 {
                bail!(refusal(&response));
            }
            out.push(response);
        }
        Ok(out)
    }
    pub fn call(
        &mut self,
        method: &str,
        path: &str,
        body: Option<Value>,
        query: BTreeMap<String, String>,
    ) -> Result<Value> {
        let r = self.request(Request {
            method: method.into(),
            path: path.into(),
            json: body,
            query,
            ..Default::default()
        })?;
        r.json.context("expected_json_response")
    }
    pub fn get(&mut self, path: &str) -> Result<Value> {
        self.call("GET", path, None, BTreeMap::new())
    }
    /// User-reviewed reports work even when account state or sync cannot be opened.
    pub fn submit_diagnostic_report(&mut self, report: &Value) -> Result<Value> {
        let response = self.transport.request(Request {
            method: "POST".into(),
            path: "/diagnostic-reports".into(),
            json: Some(report.clone()),
            ..Default::default()
        })?;
        anyhow::ensure!(
            (200..300).contains(&response.status),
            "diagnostic_report_rejected"
        );
        let receipt = response.json.context("diagnostic_receipt_invalid")?;
        anyhow::ensure!(
            report["id"].as_str().is_some() && receipt["id"] == report["id"],
            "diagnostic_receipt_invalid"
        );
        Ok(receipt)
    }
    pub fn post_json(&mut self, path: &str, body: Value) -> Result<Value> {
        self.call("POST", path, Some(body), BTreeMap::new())
    }
    pub fn query(&mut self, path: &str, name: &str, value: &str) -> Result<Value> {
        self.call(
            "GET",
            path,
            None,
            BTreeMap::from([(name.into(), value.into())]),
        )
    }
    pub fn sign(&self, message: &Value, auth: bool) -> Result<Value> {
        Ok(crypto(json!({"private_key":self.vault[if auth {"auth"} else {"signing"}]["private_key"],"message":message}),"sign")?["signature"].clone())
    }
    pub fn packet(&self, message: Value, auth: bool) -> Result<Value> {
        let signature = self.sign(&message, auth)?;
        Ok(json!({"message":message,"signature":signature}))
    }
    /// Pin `person`'s identity on first sight and refuse a changed one. A PQ identity is
    /// accepted only with a valid binding to the pinned classical keys; once pinned it is never
    /// dropped (a response without it gets the pinned one) or replaced (`identity_changed`).
    pub fn pin(&mut self, person: &Value) -> Result<Value> {
        let id = text(&person["id"])?.to_owned();
        let known = self.state["peers"][&id].clone();
        let classical = pq::classical_fields(person);
        ensure!(
            known.is_null() || pq::classical_fields(&known) == classical,
            "identity_changed"
        );
        let mut person = person.clone();
        if person["pq"].is_object() {
            ensure!(
                !known["pq"].is_object() || known["pq"] == person["pq"],
                "identity_changed"
            );
            if !known["pq"].is_object() {
                pq::verify_person(&person).map_err(|_| anyhow::anyhow!("identity_changed"))?;
            }
        } else if known["pq"].is_object() {
            person["pq"] = known["pq"].clone();
        }
        self.state["peers"][&id] = identity_fields(&person);
        Ok(person)
    }
    pub fn person(&mut self, id: &str) -> Result<Value> {
        let p = match self.get(&format!("/peers/{id}")) {
            Err(e) if e.to_string() == "404: unavailable" && !self.is_anonymous() => {
                self.get(&format!("/people/{id}"))?
            }
            other => other?,
        };
        self.pin(&p)
    }
    pub fn create_bundle(&mut self, password: &str, account_id: Option<&str>) -> Result<Value> {
        let id = account_id.map(str::to_owned).unwrap_or_else(uid);
        let master = crypto(json!({}), "random_key")?["key"].clone();
        let mut vault = json!({"v":1,"account_id":id,"auth":crypto(json!({}),"signing_keypair")?,"signing":crypto(json!({}),"signing_keypair")?,"receiving":crypto(json!({}),"receiving_keypair")?});
        let mut bundle = json!({"v":1,"account_id":id,"auth_public_key":vault["auth"]["public_key"],"signing_public_key":vault["signing"]["public_key"],"receiving_public_key":vault["receiving"]["public_key"],"prf_wrappers":{}});
        // Post-quantum identity from the start (docs/reports/post-quantum.md).
        bundle["pq"] = self.add_pq_keys(&bundle, &mut vault)?;
        let wrapped = crypto(
            json!({"key":master,"password":password,"context":purpose("master",json!({"account_id":id}))}),
            "password_wrap_with_proof",
        )?;
        bundle["master_wrapper"] = wrapped["wrapper"].clone();
        self.password_proof = wrapped["proof"].as_str().map(str::to_owned);
        bundle["encrypted_vault"] = crypto(
            json!({"key":master,"plaintext":encoded(canonical(&vault)?),"context":purpose("account-vault",json!({"account_id":id}))}),
            "seal",
        )?;
        self.master = master;
        self.vault = vault;
        self.bundle = bundle.clone();
        Ok(bundle)
    }
    pub fn unlock(
        &mut self,
        bundle: &Value,
        password: Option<&str>,
        master: Option<&Value>,
    ) -> Result<()> {
        let master=match master { Some(v)=>v.clone(),None=>crypto(json!({"wrapper":bundle["master_wrapper"],"password":password.context("password_required")?,"context":purpose("master",json!({"account_id":bundle["account_id"]}))}),"password_unwrap")?["key"].clone() };
        let vault = decode_json(
            &crypto(
                json!({"key":master,"envelope":bundle["encrypted_vault"],"context":purpose("account-vault",json!({"account_id":bundle["account_id"]}))}),
                "open",
            )?["plaintext"],
        )?;
        ensure!(
            vault["account_id"] == bundle["account_id"]
                && ["auth", "signing", "receiving"]
                    .iter()
                    .all(|k| vault[k]["public_key"] == bundle[format!("{k}_public_key")])
                // The PQ keys in the vault and the published PQ identity belong together.
                && vault["receiving_pq"].is_object() == bundle["pq"].is_object()
                && (!bundle["pq"].is_object()
                    || (vault["receiving_pq"]["public_key"] == bundle["pq"]["receiving_public_key"]
                        && vault["signing_pq"]["public_key"] == bundle["pq"]["signing_public_key"])),
            "vault_identity_mismatch"
        );
        self.master = master;
        self.bundle = bundle.clone();
        self.vault = vault;
        Ok(())
    }
    fn accept_login(&mut self, result: &Value, email: &str) -> Result<Value> {
        self.token = result["token"].clone();
        self.account = result["account"].clone();
        self.revision = result["revision"].clone();
        self.email = json!(email);
        self.sync_profile_with_account();
        // Accounts from before PQ identities get theirs now. Never block a sign-in on it: a
        // failure (offline, a race) is retried at the next sign-in.
        match self.ensure_pq_identity() {
            Ok(true) => {
                if let Some(state) = self.state.as_object_mut() {
                    state.remove("pq_migration_pending");
                }
            }
            _ => self.state["pq_migration_pending"] = json!(true),
        }
        Ok(self.account.clone())
    }
    pub fn signup(
        &mut self,
        email: &str,
        username: &str,
        password: &str,
        verification_id: &str,
        code: &str,
    ) -> Result<Value> {
        self.signup_with_contact_discovery(email, username, password, verification_id, code, false)
    }

    pub fn signup_with_contact_discovery(
        &mut self,
        email: &str,
        username: &str,
        password: &str,
        verification_id: &str,
        code: &str,
        contact_discovery: bool,
    ) -> Result<Value> {
        recovery::check_password(password)?;
        let bundle = self.create_bundle(password, None)?;
        let proof = self.password_proof.take();
        let mut body = json!({"email":email,"username":username,"verification_id":verification_id,"code":code,"bundle":bundle,"password_verifier":proof});
        if contact_discovery {
            body["contact_discovery"] = json!(true);
        }
        let result = self.post_json("/auth/signup", body)?;
        self.accept_login(&result, email)
    }
    /// Send a one-time code to the address (signup, or a new device's key material).
    pub fn request_email_code(&mut self, email: &str) -> Result<Value> {
        self.post_json("/auth/email/request", json!({"email":email}))
    }
    /// A new device: exchange the emailed code for the account's key material (the bundle with
    /// its wrappers) and a login challenge. The server releases the wrappers only this way, by
    /// passkey, or through pairing, so knowing the email address alone is not enough to try
    /// passwords offline. Keep the result to retry a mistyped password without a new code.
    pub fn fetch_key_material(
        &mut self,
        email: &str,
        verification_id: &str,
        code: &str,
    ) -> Result<Value> {
        self.post_json(
            "/auth/key-material",
            json!({"email":email,"verification_id":verification_id,"code":code}),
        )
    }
    pub fn fetch_authenticator_material(&mut self, email: &str, code: &str) -> Result<Value> {
        self.post_json(
            "/auth/authenticator/key-material",
            json!({"email":email,"code":code}),
        )
    }
    pub fn authenticator_status(&mut self) -> Result<Value> {
        self.get("/me/authenticator")
    }
    pub fn authenticator_start(&mut self) -> Result<Value> {
        self.post_json("/me/authenticator/start", json!({}))
    }
    pub fn authenticator_confirm(&mut self, code: &str) -> Result<Value> {
        self.post_json("/me/authenticator/confirm", json!({"code":code}))
    }
    /// Unlock fetched key material with the password and sign in.
    pub fn login_with_material(
        &mut self,
        email: &str,
        material: &Value,
        password: &str,
    ) -> Result<Value> {
        self.unlock(&material["bundle"], Some(password), None)
            .context("wrong_password")?;
        self.finish_challenge(email, &material["challenge"])
    }
    /// Password login on a new device with an email code (`request_email_code`).
    pub fn login(
        &mut self,
        email: &str,
        password: &str,
        verification_id: &str,
        code: &str,
    ) -> Result<Value> {
        let material = self.fetch_key_material(email, verification_id, code)?;
        self.login_with_material(email, &material, password)
    }
    /// Recent releases (and refused attempts) of this account's key material to new devices.
    pub fn key_releases(&mut self) -> Result<Value> {
        Ok(self.get("/me/key-releases")?["releases"].clone())
    }
    fn complete_login(&mut self, challenge: &Value) -> Result<Value> {
        ensure!(
            challenge["account_id"] == self.bundle["account_id"] && challenge["purpose"] == "login",
            "wrong_challenge"
        );
        self.post_json("/auth/finish",json!({"challenge_id":challenge["challenge_id"],"signature":self.sign(challenge,true)?}))
    }
    pub fn finish_challenge(&mut self, email: &str, challenge: &Value) -> Result<Value> {
        let result = self.complete_login(challenge)?;
        self.accept_login(&result, email)
    }
    pub fn refresh_session(&mut self) -> Result<Value> {
        if self.is_anonymous() {
            return self.refresh_anonymous();
        }
        let email = text(&self.email)?.to_owned();
        let response = match self.post_json(
            "/auth/challenge",
            json!({"email":email,"auth_public_key":self.bundle["auth_public_key"]}),
        ) {
            Err(e)
                if e.to_string().starts_with("401:")
                    && self.identity_deleted().unwrap_or(false) =>
            {
                bail!("410: account_deleted")
            }
            r => r?,
        };
        ensure!(
            response["bundle"]["auth_public_key"] == self.bundle["auth_public_key"],
            "credential_changed"
        );
        self.finish_challenge(&email, &response["challenge"])?;
        self.persist()?;
        Ok(json!({"token":self.token,"account":self.account,"revision":self.revision}))
    }
    pub fn change_password(&mut self, new_password: &str) -> Result<Value> {
        recovery::check_password(new_password)?;
        let mut bundle = self.bundle.clone();
        let wrapped = crypto(
            json!({"key":self.master,"password":new_password,"context":purpose("master",json!({"account_id":self.account["id"]}))}),
            "password_wrap_with_proof",
        )?;
        bundle["master_wrapper"] = wrapped["wrapper"].clone();
        let message = purpose(
            "bundle-update",
            json!({"account_id":self.account["id"],"expected_revision":self.revision,"bundle":bundle}),
        );
        let result=self.call("PUT","/me/bundle",Some(json!({"expected_revision":self.revision,"bundle":bundle,"signature":self.sign(&message,true)?,"password_verifier":wrapped["proof"]})),BTreeMap::new())?;
        self.bundle = bundle;
        self.revision = result["revision"].clone();
        self.persist()?;
        Ok(result)
    }
    pub fn save_record(
        &mut self,
        payload: &Value,
        record_purpose: &str,
        record_id: Option<&str>,
        expected_revision: u64,
    ) -> Result<String> {
        let id = record_id.map(str::to_owned).unwrap_or_else(uid);
        let context = purpose(
            "owner-record",
            json!({"owner_id":self.account["id"],"record_id":id,"revision":expected_revision+1,"record_purpose":record_purpose}),
        );
        let envelope = crypto(
            json!({"key":self.master,"plaintext":encoded(canonical(payload)?),"context":context}),
            "seal",
        )?;
        self.call("PUT",&format!("/records/{id}"),Some(json!({"purpose":record_purpose,"expected_revision":expected_revision,"envelope":envelope})),BTreeMap::new())?;
        Ok(id)
    }
    pub fn records(&mut self, record_purpose: &str) -> Result<Value> {
        let response = self.query("/records", "purpose", record_purpose)?;
        let mut result = vec![];
        for r in array(&response["records"])? {
            let context = purpose(
                "owner-record",
                json!({"owner_id":self.account["id"],"record_id":r["id"],"revision":r["revision"],"record_purpose":record_purpose}),
            );
            let plain = crypto(
                json!({"key":self.master,"envelope":r["envelope"],"context":context}),
                "open",
            )?;
            result.push(json!({"id":r["id"],"revision":r["revision"],"data":decode_json(&plain["plaintext"])?}));
        }
        Ok(json!(result))
    }
    pub fn request_connection(
        &mut self,
        recipient_id: &str,
        expected_fingerprint: Option<&str>,
    ) -> Result<Value> {
        let person = self.person(recipient_id)?;
        if let Some(expected) = expected_fingerprint {
            ensure!(
                crate::pq::fingerprint_matches(&person, expected)?,
                "verification_failed"
            );
        }
        self.post_json(
            "/connections/request",
            self.connection_request_packet(&person, uid())?,
        )
    }
    pub(crate) fn connection_request_packet(
        &self,
        person: &Value,
        request_id: String,
    ) -> Result<Value> {
        let message = purpose(
            "met-request",
            json!({"v":1,"request_id":request_id,"sender_id":self.account["id"],"recipient_id":person["id"],"recipient_key":person["receiving_public_key"]}),
        );
        self.packet(message, false)
    }
    pub fn accept_connection(&mut self, request_id: &str) -> Result<Value> {
        let requests = self.get("/connections/requests")?;
        let request = array(&requests["requests"])?
            .iter()
            .find(|r| r["id"] == request_id)
            .context("request_not_found")?;
        ensure!(
            request["recipient_id"] == self.account["id"],
            "request_not_incoming"
        );
        let sender = self.person(text(&request["sender_id"])?)?;
        let packet = &request["request"];
        verify_packet(&sender, packet)?;
        ensure!(
            packet["message"]["recipient_key"] == self.bundle["receiving_public_key"],
            "identity_changed"
        );
        let message = purpose(
            "met-accept",
            json!({"v":1,"request_id":request_id,"sender_id":sender["id"],"recipient_id":self.account["id"],"request_digest":digest(packet)?}),
        );
        let result = self.post_json(
            &format!("/connections/{request_id}/accept"),
            self.packet(message, false)?,
        )?;
        self.persist()?;
        if !self.is_anonymous() {
            self.state["audiences_due"] = json!(true);
            self.persist()?;
            let _ = self.share_audiences();
        }
        let _ = self.sync_peer_cards();
        Ok(result)
    }
    pub fn grant_packet(&self, key: &Value, recipient: &Value, context: Value) -> Result<Value> {
        let grant = self.wrap_for(recipient, key, &context)?;
        self.packet(json!({"context":context,"grant":grant}), false)
    }
    pub fn own_epoch_key(&mut self, epoch: &Value) -> Result<Value> {
        let id = text(&epoch["id"])?;
        if let Some(key) = self.audience_cache.get(id) {
            return Ok(key.clone());
        }
        verify_packet(&self.bundle, &epoch["manifest"])?;
        let context = purpose(
            "audience-owner",
            json!({"owner_id":self.account["id"],"epoch_id":epoch["id"],"kind":epoch["kind"]}),
        );
        let key = crypto(
            json!({"key":self.master,"envelope":epoch["owner_envelope"],"context":context}),
            "open",
        )?["plaintext"]
            .clone();
        self.audience_cache.insert(id.into(), key.clone());
        Ok(key)
    }
    /// The account's active connections, kept in the device state and refreshed incrementally
    /// (`GET /connections?since=<revision>`): only rows changed since the last call travel, not
    /// the whole list with every peer's keys. Peer identities are pinned as usual.
    pub fn connections_synced(&mut self) -> Result<Vec<Value>> {
        let connections = &self.state["connections"];
        // Older journals only retained the pinned keys. Reload those rows once to recover names.
        let cached = connections["revision"].as_u64().filter(|_| {
            connections["rows"].as_object().is_some_and(|rows| {
                rows.values().all(|row| {
                    row["username"].is_string()
                        && row.get("connected_at").is_some()
                        && row["anonymous"].is_boolean()
                })
            })
        });
        let response = match cached {
            Some(r) => self.query("/connections", "since", &r.to_string())?,
            None => self.get("/connections")?,
        };
        if cached.is_none() {
            self.state["connections"] = json!({"revision":0,"rows":{}});
        }
        // People who deleted their account: drop their rows and keys, remember them.
        self.record_removed_peers(&response["removed"]);
        for row in array(&response["connections"])? {
            let peer = self.pin(&row["peer"])?;
            let id = text(&peer["id"])?.to_owned();
            let rows = self.state["connections"]["rows"]
                .as_object_mut()
                .context("invalid_state")?;
            if row["active"] == false {
                rows.remove(&id);
            } else {
                let mut cached = json!({"username":peer["username"],"anonymous":peer["anonymous"] == true,"min_met_version":row["min_met_version"],"min_close_version":row["min_close_version"],"connected_at":row["connected_at"]});
                // Public interests (docs/specs/interests.md); a change bumps the row's revision.
                if peer["interests"].is_object() {
                    cached["interests"] = peer["interests"].clone();
                }
                rows.insert(id, cached);
            }
        }
        self.state["connections"]["revision"] = response["revision"].clone();
        let count = self.state["connections"]["rows"]
            .as_object()
            .map(|o| o.len())
            .unwrap_or(0);
        if cached.is_some() && response["active_count"].as_u64() != Some(count as u64) {
            // Rows vanished without a revision (an account was deleted): rebuild once.
            self.state["connections"] = Value::Null;
            return self.connections_synced();
        }
        let mut out = Vec::with_capacity(count);
        let close = self.cached_close_friends();
        for (id, row) in self.state["connections"]["rows"]
            .as_object()
            .into_iter()
            .flatten()
        {
            let mut c = row.clone();
            let username = c
                .as_object_mut()
                .context("invalid_state")?
                .remove("username");
            let interests = c.as_object_mut().and_then(|o| o.remove("interests"));
            let anonymous = c.as_object_mut().and_then(|o| o.remove("anonymous"));
            c["peer"] = self.state["peers"][id].clone();
            c["peer"]["username"] = username.unwrap_or(Value::Null);
            c["peer"]["anonymous"] = anonymous.unwrap_or(json!(false));
            if let Some(interests) = interests {
                c["peer"]["interests"] = interests;
            }
            // Close-friend status is private to this account (encrypted record).
            c["close"] = json!(close.contains(id));
            out.push(c);
        }
        Ok(out)
    }
    /// Share audience keys: rotate to a new epoch where the server requires it (after a
    /// removal or demotion), and grant every eligible connection the epochs it still lacks.
    pub fn share_audiences(&mut self) -> Result<Value> {
        self.share_audiences_with(true)
    }
    /// `rotate = false` only fills in missing grants and leaves a required rotation to the next
    /// private post (lazy rotation; the server refuses posts on a stale audience version).
    pub fn share_audiences_with(&mut self, rotate: bool) -> Result<Value> {
        // Compact: no per-epoch recipient lists; the server names the grants still missing.
        let response = self.query("/audiences/own", "compact", "true")?;
        let mut epochs: Vec<Value> = array(&response["epochs"])?.clone();
        let missing: Vec<(String, String)> = array(&response["missing"])?
            .iter()
            .filter_map(|x| {
                Some((
                    x["epoch_id"].as_str()?.to_owned(),
                    x["recipient_id"].as_str()?.to_owned(),
                ))
            })
            .collect();
        let mut needs_rotation = vec![];
        for kind in ["met", "close"] {
            let current = epochs
                .iter()
                .filter(|e| e["kind"] == kind)
                .map(|e| e["version"].as_u64().unwrap_or(0))
                .max();
            if current.unwrap_or(0) < number(&response["minimum_versions"][kind])? {
                needs_rotation.push((kind, current.unwrap_or(0)));
            }
        }
        // Post-quantum catch-up (docs/reports/post-quantum.md §4.9): a current version whose
        // keys went out in any X25519-only grant is rotated once, as soon as every connection
        // has a PQ identity, so new posts no longer depend on a recordable classical grant.
        let mut peers_cache = None;
        if rotate {
            let pending = self.pq_catch_up(&epochs, &needs_rotation);
            if !pending.is_empty() {
                let peers = self.connections_synced()?;
                if peers.iter().all(|c| self.peer_has_pq(&c["peer"])) {
                    needs_rotation.extend(pending);
                }
                peers_cache = Some(peers);
            }
        }
        if missing.is_empty() && (needs_rotation.is_empty() || !rotate) {
            return Ok(json!(epochs));
        }
        let peers = match peers_cache {
            Some(p) => p,
            None => self.connections_synced()?,
        };
        let members = self.close_friends()?;
        if rotate {
            for (kind, old) in needs_rotation {
                let previous = epochs
                    .iter()
                    .find(|e| e["kind"] == kind && e["version"].as_u64() == Some(old))
                    .cloned();
                let created = self.create_epoch(
                    kind,
                    old,
                    previous.as_ref().filter(|_| kind == "close"),
                    &peers,
                    &members,
                )?;
                epochs.push(created);
            }
        }
        // Missing grants (a newly met person; close friends: a decoy unless a member) in
        // batches.
        let latest_close = epochs
            .iter()
            .filter(|e| e["kind"] == "close")
            .max_by_key(|e| e["version"].as_u64().unwrap_or(0))
            .and_then(|e| e["id"].as_str().map(str::to_owned));
        let by_id: BTreeMap<String, Value> = epochs
            .iter()
            .filter_map(|e| Some((e["id"].as_str()?.to_owned(), e.clone())))
            .collect();
        let current: std::collections::BTreeSet<String> = ["met", "close"]
            .iter()
            .filter_map(|kind| {
                epochs
                    .iter()
                    .filter(|e| e["kind"] == *kind)
                    .max_by_key(|e| e["version"].as_u64().unwrap_or(0))
                    .and_then(|e| e["id"].as_str().map(str::to_owned))
            })
            .collect();
        self.ensure_links(&peers)?;
        let mut items = Vec::with_capacity(missing.len());
        // Kinds whose current, all-hybrid version would need an X25519 grant (a connection on
        // an older client): the server refuses that, so the version is rotated instead.
        let mut demoted: Vec<(&'static str, u64)> = vec![];
        for (epoch_id, recipient) in &missing {
            let epoch = by_id.get(epoch_id).context("audience_epoch_unknown")?;
            let peer = self.state["peers"][recipient].clone();
            ensure!(!peer.is_null(), "connection_unknown");
            let key = self.grant_key_for(epoch, latest_close.as_deref(), recipient, &members)?;
            let (packet, pq) = self.audience_packet(&peer,&key,purpose("audience-grant",json!({"author_id":self.account["id"],"recipient_id":recipient,"epoch_id":epoch_id})))?;
            if !pq {
                if current.contains(epoch_id) && epoch["manifest"]["message"]["pq"] == true {
                    let kind = if epoch["kind"] == "close" {
                        "close"
                    } else {
                        "met"
                    };
                    let version = epoch["version"].as_u64().unwrap_or(0);
                    if !demoted.contains(&(kind, version)) {
                        demoted.push((kind, version));
                    }
                    continue;
                }
                self.state["audience_pq"][epoch_id] = json!(false);
            }
            items.push(json!({"epoch_id":epoch_id,"packet":packet}));
        }
        let demoted_ids: std::collections::BTreeSet<String> = demoted
            .iter()
            .filter_map(|(kind, version)| {
                epochs
                    .iter()
                    .find(|e| e["kind"] == *kind && e["version"].as_u64() == Some(*version))
                    .and_then(|e| e["id"].as_str().map(str::to_owned))
            })
            .collect();
        // Grants for a version that is about to be replaced are not needed.
        items.retain(|i| !demoted_ids.contains(i["epoch_id"].as_str().unwrap_or_default()));
        for chunk in items.chunks(2000) {
            self.post_json("/audiences/grants/batch", json!({"grants":chunk}))?;
        }
        if rotate {
            for (kind, old) in demoted {
                let previous = epochs
                    .iter()
                    .find(|e| e["kind"] == kind && e["version"].as_u64() == Some(old))
                    .cloned();
                let created = self.create_epoch(
                    kind,
                    old,
                    previous.as_ref().filter(|_| kind == "close"),
                    &peers,
                    &members,
                )?;
                epochs.push(created);
            }
        }
        Ok(json!(epochs))
    }
    fn open_audience_grant(&mut self, entry: &Value, author_id: &Value) -> Result<Value> {
        let author = self.pin(&entry["author"])?;
        let packet = &entry["packet"];
        ensure!(author["id"] == *author_id, "wrong_grant");
        let expected = purpose(
            "audience-grant",
            json!({"author_id":author_id,"recipient_id":self.account["id"],"epoch_id":entry["epoch_id"]}),
        );
        ensure!(packet["message"]["context"] == expected, "wrong_grant");
        let grant = &packet["message"]["grant"];
        let key = if grant["v"] == 3 {
            // Sealed under this reader's link key (`audience.rs`): the AEAD, bound to author,
            // reader and version, authenticates it.
            let link = self.link_key(&author, &entry["link"], text(&grant["link"])?)?;
            crypto(
                json!({"key":link,"envelope":{"v":1,"nonce":grant["nonce"],"ciphertext":grant["ciphertext"]},"context":expected}),
                "open",
            )?["plaintext"]
                .clone()
        } else {
            verify_packet(&author, packet)?;
            self.open_grant(grant, &expected)?
        };
        // Close friends: a packet holds the real key or a decoy; the signed key check tells.
        let manifest = self.epoch_manifest(&author, entry)?;
        let epoch_id = text(&entry["epoch_id"])?.to_owned();
        let key = match manifest["key_check"].as_str() {
            Some(check) if audience::key_check(&epoch_id, &key)? != check => Value::Null,
            _ => key,
        };
        self.audience_cache.insert(epoch_id, key.clone());
        Ok(key)
    }
    pub fn audience_key(&mut self, epoch_id: &str, author_id: &str) -> Result<Value> {
        let key = self.audience_key_or_decoy(epoch_id, author_id)?;
        if key.is_null() {
            // A decoy: not a close friend for this version, unless history reaches it.
            return self.chained_key(author_id, epoch_id);
        }
        Ok(key)
    }
    fn audience_key_or_decoy(&mut self, epoch_id: &str, author_id: &str) -> Result<Value> {
        if let Some(k) = self.audience_cache.get(epoch_id) {
            return Ok(k.clone());
        }
        if self.account["id"] == author_id {
            let response = self.query("/audiences/own", "snapshot", epoch_id)?;
            let epoch = array(&response["epochs"])?
                .first()
                .filter(|e| e["id"] == epoch_id)
                .context("audience_key_unavailable")?;
            return self.own_epoch_key(epoch);
        }
        let response = self.query("/audiences/grants", "epoch_ids", epoch_id)?;
        let entry = array(&response["grants"])?
            .first()
            .context("audience_key_unavailable")?;
        ensure!(entry["epoch_id"] == epoch_id, "wrong_grant");
        self.open_audience_grant(entry, &json!(author_id))
    }
    /// Forget decrypted audience keys (benchmarks: measure a cold cache).
    pub fn audience_cache_clear(&mut self) {
        self.audience_cache.clear();
    }
    pub fn prefetch_audiences(&mut self, records: &Value) -> Result<()> {
        let ids: std::collections::BTreeSet<String> = array(records)?
            .iter()
            .filter(|p| {
                p["body_access"] == "available"
                    && p["header"]["visibility"] == "private"
                    && p["header"]["author_id"] != self.account["id"]
            })
            .filter_map(|p| p["header"]["epoch_id"].as_str())
            .filter(|id| !self.audience_cache.contains_key(*id))
            .map(str::to_owned)
            .collect();
        for chunk in ids.into_iter().collect::<Vec<_>>().chunks(100) {
            let response = self.query("/audiences/grants", "epoch_ids", &chunk.join(","))?;
            for entry in array(&response["grants"])? {
                self.open_audience_grant(entry, &entry["author"]["id"])?;
            }
        }
        Ok(())
    }
    pub fn feed(&mut self) -> Result<Value> {
        let records = self.get("/feed")?["posts"].clone();
        self.prefetch_audiences(&records)?;
        let mut result = vec![];
        for p in array(&records)? {
            result.push(self.read_post(p)?);
        }
        Ok(json!(result))
    }
    pub fn post(&mut self, text_body: &str, audience: &str, parent: Option<&str>) -> Result<Value> {
        self.post_with_media(text_body, audience, parent, &[])
    }
    /// A post whose body also carries media manifests: encrypted for private audiences, in the
    /// clear for public posts (whose media the server checks before publishing).
    pub fn post_with_media(
        &mut self,
        text_body: &str,
        audience: &str,
        parent: Option<&str>,
        media: &[Value],
    ) -> Result<Value> {
        let mut payload = json!({"text": text_body});
        if !media.is_empty() {
            payload["media"] = json!(media);
        }
        self.post_payload(payload, audience, parent)
    }
    /// Publish a post whose payload object (`{"text", "media"?, "location"?}`) is encrypted
    /// for private audiences and signed in every case.
    pub fn post_payload(
        &mut self,
        payload: Value,
        audience: &str,
        parent: Option<&str>,
    ) -> Result<Value> {
        self.post_payload_counted(payload, audience, parent, None)
    }
    /// Like `post_payload`, with the post's video minutes (rounded up per video) for the plan
    /// quotas. The server cannot see them in an encrypted body; without them a public video
    /// counts one minute and a private one none.
    pub fn post_payload_counted(
        &mut self,
        payload: Value,
        audience: &str,
        parent: Option<&str>,
        video_minutes: Option<u64>,
    ) -> Result<Value> {
        self.post_payload_with_schedule(payload, audience, parent, video_minutes, None)
    }

    pub fn post_payload_with_schedule(
        &mut self,
        payload: Value,
        audience: &str,
        parent: Option<&str>,
        video_minutes: Option<u64>,
        schedule_at: Option<&str>,
    ) -> Result<Value> {
        ensure!(
            payload["text"].is_string()
                && payload.as_object().is_some_and(|o| o.keys().all(|k| [
                    "text",
                    "media",
                    "location",
                    "paid_partnership",
                    "poll"
                ]
                .contains(&k.as_str())))
                && (payload["paid_partnership"].is_null()
                    || payload["paid_partnership"].is_boolean()),
            "invalid_post"
        );
        ensure!(
            payload["poll"].is_null() || (audience == "public" && parent.is_none()),
            "public_poll_required"
        );
        if let Some(p) = parent {
            ensure!(schedule_at.is_none(), "invalid_scheduled_post");
            return self.comment(payload, p);
        }
        // 2,200 characters per post (owner decision, 29 Nov 2026); the server checks public text,
        // the core checks every post (a private one is encrypted before it leaves).
        ensure!(
            payload["text"].as_str().map_or(0, |t| t.chars().count()) <= MAX_POST_TEXT,
            "post_text_too_long"
        );
        let mut payload = payload;
        let media_owned: Vec<Value> = payload["media"].as_array().cloned().unwrap_or_default();
        let media = media_owned.as_slice();
        for m in media {
            media::validate_manifest(m)?;
            ensure!(m["scope"] == "post", "invalid_media_scope");
        }
        let audio = media.iter().filter(|m| m["mime"] == "audio/wav").count();
        // One clip per post. A public clip is readable by anyone; the server checks what it says
        // with its own transcription (docs/specs/posting.md "Audio clips").
        ensure!(audio <= 1, "invalid_post_audio");
        let id = uid();
        let parent_record = match parent {
            Some(p) => Some(self.get(&format!("/posts/{p}"))?),
            None => None,
        };
        if let Some(p) = &parent_record {
            ensure!(p["body_access"] == "available", "parent_unreadable");
        }
        let root = parent_record
            .as_ref()
            .map(|p| p["root_id"].clone())
            .unwrap_or_else(|| json!(id));
        let epoch = self.current_epoch(audience)?;
        // A public post's paid partnership label is shown by the server; a private post keeps
        // it inside its encrypted body.
        let paid = if epoch.is_none() {
            payload
                .as_object_mut()
                .and_then(|o| o.remove("paid_partnership"))
        } else {
            None
        };
        let mut request = if let (Some(_), Some(epoch)) = (schedule_at, &epoch) {
            let peers = self.connections_synced()?;
            let members = if audience == "close" {
                self.close_friends()?
            } else {
                Default::default()
            };
            let (snapshot, key, frozen) = self.prepare_audience_epoch(
                audience,
                number(&epoch["version"])?,
                None,
                &peers,
                &members,
                Some(&id),
            )?;
            let mut request = self.seal_post(
                &id,
                None,
                &root,
                &payload,
                Some(Seal {
                    epoch_id: frozen["id"].clone(),
                    epoch_key: key,
                    content_key: None,
                }),
                0,
            )?;
            request["schedule_audience"] = snapshot;
            request
        } else {
            self.signed_post(&id, parent, &root, &payload, epoch.as_ref())?
        };
        if let Some(at) = schedule_at {
            request["schedule_at"] = json!(at);
        }
        if let Some(paid) = paid {
            request["paid_partnership"] = paid;
        }
        let refs: Vec<String> = media.iter().flat_map(media::object_ids).collect();
        if !refs.is_empty() {
            request["media_refs"] = json!(refs);
        }
        let mut usage = serde_json::Map::new();
        if !media.is_empty() {
            usage.insert("media_items".into(), json!(media.len()));
        }
        if let Some(minutes) = video_minutes {
            usage.insert("video_minutes".into(), json!(minutes));
        }
        // Videos have their own allowance; the server cannot see a private post's media types.
        let videos = media
            .iter()
            .filter(|m| m["mime"].as_str().is_some_and(|t| t.starts_with("video/")))
            .count();
        if videos > 0 {
            usage.insert("videos".into(), json!(videos));
        }
        if !usage.is_empty() {
            request["usage"] = Value::Object(usage);
        }
        self.post_json("/posts", request)
    }
    /// The audience epoch a new private post is encrypted for (`None` for public).
    pub(crate) fn current_epoch(&mut self, audience: &str) -> Result<Option<Value>> {
        if audience == "public" {
            return Ok(None);
        }
        let response = self.get(&format!("/audiences/current/{audience}"))?;
        Ok(Some(if response["ready"] == true {
            response["epoch"].clone()
        } else {
            array(&self.share_audiences()?)?
                .iter()
                .filter(|e| e["kind"] == audience)
                .max_by_key(|e| e["version"].as_u64().unwrap_or(0))
                .context("audience_key_unavailable")?
                .clone()
        }))
    }
    /// The signed request of a post version: the header binds the body and the key wrapper,
    /// the body is sealed with a fresh content key for a private audience (wrapped with the
    /// epoch key), or plaintext for public. Also used to re-seal a post (posting.rs).
    pub(crate) fn signed_post(
        &mut self,
        id: &str,
        parent: Option<&str>,
        root: &Value,
        payload: &Value,
        epoch: Option<&Value>,
    ) -> Result<Value> {
        let seal = match epoch {
            Some(e) => Some(Seal {
                epoch_id: e["id"].clone(),
                epoch_key: self.own_epoch_key(e)?,
                content_key: None,
            }),
            None => None,
        };
        self.seal_post(id, parent, root, payload, seal, 0)
    }
    /// Sign one post version. `seal`: the audience version to seal it for (the author's own,
    /// or for a comment the post's), with the content key to keep (an edit keeps it, so share
    /// links still open the post) or a fresh one. `revision` 0 is the original (no `revision`
    /// in the header); an edit counts up.
    pub(crate) fn seal_post(
        &mut self,
        id: &str,
        parent: Option<&str>,
        root: &Value,
        payload: &Value,
        seal: Option<Seal>,
        revision: u64,
    ) -> Result<Value> {
        let mut context = json!({"v":1,"post_id":id,"author_id":self.account["id"],"parent_id":parent,"root_id":root,"visibility":if seal.is_some(){"private"}else{"public"},"epoch_id":seal.as_ref().map(|e|e.epoch_id.clone())});
        if revision > 0 {
            context["revision"] = json!(revision);
        }
        let (body, wrapper) = if let Some(seal) = seal {
            let key = match seal.content_key {
                Some(k) => k,
                None => crypto(json!({}), "random_key")?["key"].clone(),
            };
            // The key commitment ("seal"): signed in the header and bound into the encryption
            // context, so a report's disclosed key can be checked (docs/specs/report-evidence.md).
            context["key_commitment"] =
                crypto(json!({"key":key,"post_id":id}), "post_key_commitment")?["commitment"]
                    .clone();
            let body = crypto(
                json!({"key":key,"plaintext":encoded(canonical(payload)?),"context":purpose("post-body",context.clone())}),
                "seal",
            )?;
            let epoch_key = seal.epoch_key;
            let wrapper = crypto(
                json!({"key":epoch_key,"plaintext":key,"context":purpose("post-key",context.clone())}),
                "seal",
            )?;
            (body, wrapper)
        } else {
            let mut public = payload.clone();
            media::seal_public_drawings(&mut public, &self.master, &self.account["id"], id)?;
            (public, Value::Null)
        };
        let mut header = context;
        header["payload_digest"] = json!(digest(&body)?);
        header["key_digest"] = json!(digest(&wrapper)?);
        let notice = purpose(
            "reply-notice",
            json!({"v":1,"post_id":id,"author_id":self.account["id"],"parent_id":parent,"root_id":root,"header_digest":digest(&header)?}),
        );
        Ok(
            json!({"header":header,"signature":self.sign(&header,false)?,"notice_signature":self.sign(&notice,false)?,"payload":body,"wrapped_key":wrapper}),
        )
    }
    /// What is left of the account's posting quotas (`GET /me/quota`).
    pub fn post_quota(&mut self) -> Result<Value> {
        self.get("/me/quota")
    }
    pub fn read_post(&mut self, record: &Value) -> Result<Value> {
        if record["body_access"] == "restricted" {
            crypto(
                json!({"public_key":record["signing_public_key"],"message":record["notice_header"],"signature":record["signature"]}),
                "verify",
            )?;
            return Ok(
                json!({"id":record["id"],"notice":format!("{} has replied",text(&record["author"]["username"])?),"created_at":record["created_at"],"body_access":"restricted"}),
            );
        }
        let header = &record["header"];
        let author = self.pin(&record["author"])?;
        crypto(
            json!({"public_key":author["signing_public_key"],"message":header,"signature":record["signature"]}),
            "verify",
        )?;
        ensure!(
            header["payload_digest"] == digest(&record["payload"])?
                && header["key_digest"] == digest(&record["wrapped_key"])?,
            "payload_binding_failed"
        );
        let body = if header["visibility"] == "public" {
            let mut public = record["payload"].clone();
            let master = (header["author_id"] == self.account["id"]).then_some(&self.master);
            media::open_public_drawings(
                &mut public,
                master,
                &header["author_id"],
                text(&header["post_id"])?,
            );
            public
        } else {
            let mut context = header.clone();
            context
                .as_object_mut()
                .context("invalid_record")?
                .remove("payload_digest");
            context.as_object_mut().unwrap().remove("key_digest");
            let key = self.post_key(record)?;
            decode_json(
                &crypto(
                    json!({"key":key,"envelope":record["payload"],"context":purpose("post-body",context)}),
                    "open",
                )?["plaintext"],
            )?
        };
        Ok(
            json!({"id":record["id"],"author":author["username"],"body":body,"body_access":"available","created_at":record["created_at"]}),
        )
    }
    pub fn mls(&self, action: &str, state: Option<&Value>, fields: Value) -> Result<Value> {
        self.mls_with(&self.adapter.clone(), action, state, fields)
    }
    pub fn mls_with(
        &self,
        adapter: &str,
        action: &str,
        state: Option<&Value>,
        mut fields: Value,
    ) -> Result<Value> {
        self.healthy()?;
        fields["adapter"] = json!(adapter);
        fields["action"] = json!(action);
        if let Some(state) = state {
            fields["state"] = state.clone();
        }
        crypto(fields, "mls")
    }
    /// Publish a fresh key package for this device. With the hybrid adapter the device also
    /// publishes a classical one, so chats created before the PQ suite can still add it; new
    /// chats only ever claim hybrid packages (docs/reports/post-quantum.md §4.5).
    ///
    /// A device still on the classical adapter whose account has a PQ identity publishes a
    /// hybrid package too: joining reads the suite from the welcome, so it can be added to hybrid
    /// chats, which only claim hybrid packages from anyone with a PQ identity.
    pub fn publish_device(&mut self) -> Result<Value> {
        let adapter = self.adapter.clone();
        let result = self.publish_package(&adapter)?;
        if adapter == "openmls-pq" {
            self.publish_package("openmls")?;
        } else if adapter == "openmls" && self.bundle["pq"].is_object() {
            self.publish_package("openmls-pq")?;
        }
        Ok(result)
    }
    fn publish_package(&mut self, adapter: &str) -> Result<Value> {
        let mut result = self.mls_with(
            adapter,
            "new",
            None,
            json!({"identity":format!("{}:{}",text(&self.account["id"])?,self.device_id)}),
        )?;
        let id = uid();
        self.state["packages"][&id] = result["state"].clone();
        self.persist()?;
        let message = purpose(
            "mls-key-package",
            json!({"account_id":self.account["id"],"device_id":self.device_id,"package_id":id,"adapter":adapter,"key_package":result["key_package"]}),
        );
        let stored = self.call(
            "PUT",
            &format!("/devices/{}/key-package", self.device_id),
            Some(json!({"adapter":adapter,"packet":self.packet(message,false)?})),
            BTreeMap::new(),
        )?;
        if stored["stored"] == false {
            // Enough spare classical packages on the server: forget this one's private state.
            if let Some(packages) = self.state["packages"].as_object_mut() {
                packages.remove(&id);
            }
            self.persist()?;
        }
        // Whether the server kept it (`enrol_pending` tops up until it doesn't).
        result["stored"] = json!(stored["stored"] != false);
        Ok(result)
    }
    // These fields mirror the versioned chat wire record and its optional delivery targets.
    #[allow(clippy::too_many_arguments)]
    pub fn chat_message(
        &self,
        chat_id: &str,
        kind: &str,
        mls_message: &Value,
        epoch_id: Option<&Value>,
        archive: Option<&Value>,
        destination: Option<&str>,
        destination_device: Option<&str>,
    ) -> Result<Value> {
        self.packet(purpose("chat-message",json!({"v":1,"message_id":uid(),"conversation_id":chat_id,"sender_id":self.account["id"],"sender_device_id":self.device_id,"destination_device_id":destination_device,"kind":kind,"epoch_id":epoch_id,"destination_id":destination,"mls_message":mls_message,"archive":archive})),false)
    }
    pub fn archive_epoch(
        &mut self,
        chat_id: &str,
        state: &Value,
        previous: &Value,
        members: &Value,
    ) -> Result<(Value, Value)> {
        let id = uid();
        let key = self.mls("export", Some(state), json!({"context":chat_id}))?["key"].clone();
        let manifest = purpose(
            "chat-archive-epoch",
            json!({"conversation_id":chat_id,"epoch_id":id,"previous_epoch_id":previous,"author_id":self.account["id"]}),
        );
        let epoch = json!({"id":id,"previous_epoch_id":previous,"manifest":manifest,"signature":self.sign(&manifest,false)?});
        let mut packets = vec![];
        for p in array(members)? {
            let person = self.pin(p)?;
            packets.push(self.grant_packet(&key,&person,purpose("chat-archive-grant",json!({"conversation_id":chat_id,"epoch_id":id,"recipient_id":p["id"],"author_id":self.account["id"]})))?);
        }
        Ok((epoch, json!(packets)))
    }
    pub fn publish_transition(
        &mut self,
        chat_id: &str,
        data: Value,
        next_state: Value,
        followup: Option<Value>,
        body: Option<Value>,
    ) -> Result<Value> {
        ensure!(
            self.state["outbox"].is_null(),
            "pending_outbox_requires_retry"
        );
        self.state["outbox"] = json!({"chat_id":chat_id,"request":data,"next_state":next_state,"followup":followup,"body":body});
        self.persist()?;
        self.retry_outbox()
    }
    fn refresh_pending_epoch(&mut self) -> Result<()> {
        let mut pending = self.state["outbox"].clone();
        ensure!(
            !pending["body"].is_null(),
            "pending_message_requires_epoch_recovery"
        );
        let chat_id = text(&pending["chat_id"])?.to_owned();
        if pending["phase"] != "epoch_refresh" {
            self.state["groups"][&chat_id] = pending["next_state"].clone();
            pending["phase"] = json!("epoch_refresh");
            self.state["outbox"] = pending.clone();
            self.persist()?;
        }
        self.sync_chat(&chat_id)?;
        let info = self.get(&format!("/chats/{chat_id}"))?;
        let state = &self.state["groups"][&chat_id];
        ensure!(!state.is_null(), "device_enrollment_pending");
        let result = self.mls(
            "send",
            Some(state),
            json!({"plaintext":encoded(canonical(&pending["body"])?) }),
        )?;
        let message = &mut pending["request"]["packet"]["message"];
        message["epoch_id"] = info["epoch_id"].clone();
        message["mls_message"] = result["message"].clone();
        let context = purpose(
            "chat-archive-message",
            json!({"conversation_id":chat_id,"message_id":message["message_id"],"epoch_id":info["epoch_id"],"sender_id":self.account["id"]}),
        );
        let key = self.archive_key(&chat_id, text(&info["epoch_id"])?)?;
        let archive = crypto(
            json!({"key":key,"plaintext":encoded(canonical(&pending["body"])?),"context":context}),
            "seal",
        )?;
        pending["request"]["packet"]["message"]["archive"] = archive;
        pending["request"]["packet"]["signature"] =
            self.sign(&pending["request"]["packet"]["message"], false)?;
        pending["request"]["expected_sequence"] = info["sequence"].clone();
        pending["next_state"] = result["state"].clone();
        pending.as_object_mut().unwrap().remove("phase");
        self.state["outbox"] = pending;
        self.persist()
    }
    /// Drop an application message from this device's durable outbox without a network call.
    /// The ciphertext may already have reached the server, so its ratchet key must stay spent.
    /// Returns false if this device already has a server receipt for the message.
    pub fn cancel_chat_send(&mut self, chat_id: &str, message_id: &str) -> Result<bool> {
        self.healthy()?;
        let pending = &self.state["outbox"];
        let packet = &pending["request"]["packet"]["message"];
        if pending["chat_id"] == chat_id
            && packet["kind"] == "application"
            && packet["message_id"] == message_id
        {
            if pending["phase"] != "epoch_refresh" {
                self.state["groups"][chat_id] = pending["next_state"].clone();
            }
            self.state["outbox"] = Value::Null;
            self.persist()?;
        }
        let accepted = self.state["history"][chat_id]
            .as_array()
            .into_iter()
            .flatten()
            .any(|message| {
                message["id"] == message_id && message["sender_id"] == self.account["id"]
            });
        Ok(!accepted)
    }

    pub fn retry_outbox(&mut self) -> Result<Value> {
        self.healthy()?;
        // A message held while this device committed a due removal or cutover (below) and the
        // app stopped in between: it goes out again, re-encrypted for the current epoch.
        if self.state["outbox"].is_null() && !self.state["outbox_held"].is_null() {
            let mut held = std::mem::take(&mut self.state["outbox_held"]);
            held["phase"] = json!("epoch_refresh");
            self.state["outbox"] = held;
            self.persist()?;
        }
        if self.state["outbox"].is_null() {
            return Ok(Value::Null);
        }
        // Bound retries to avoid spinning on a server that never accepts the current epoch.
        let mut refreshes = 0;
        loop {
            if self.state["outbox"]["phase"] == "epoch_refresh" {
                self.refresh_pending_epoch()?;
            }
            let mut pending = self.state["outbox"].clone();
            let chat_id = text(&pending["chat_id"])?.to_owned();
            let response = match self.post_json(
                &format!("/chats/{chat_id}/messages"),
                pending["request"].clone(),
            ) {
                Ok(r) => r,
                Err(e) => {
                    let refused = [
                        "429: message_rate_limited",
                        "429: community_message_limit",
                        "429: community_media_limit",
                        "403: community_media_wait",
                        "409: community_cloud_acknowledgment_required",
                        "409: community_cloud_receipt_required",
                        "413: message_too_large",
                        "403: blocked",
                    ]
                    .contains(&e.to_string().as_str());
                    if refused && pending["request"]["packet"]["message"]["kind"] == "application" {
                        // Not sent: drop it, but keep the ratchet moving so the refused
                        // ciphertext's key is never used again.
                        self.state["groups"][&chat_id] = pending["next_state"].clone();
                        self.state["outbox"] = Value::Null;
                        self.persist()?;
                        return Err(e);
                    }
                    // Someone left or was removed, or was admitted under History from join
                    // date, after this message was encrypted: commit that first (the server
                    // takes nothing else until then), then re-encrypt the message for the new
                    // epoch. The live state never spent the old epoch's generation, so the
                    // commit starts from it.
                    let due = ["409: pending_group_removal", "409: pending_epoch_cutover"]
                        .contains(&e.to_string().as_str());
                    if due
                        && pending["request"]["packet"]["message"]["kind"] == "application"
                        && !pending["body"].is_null()
                        && pending["phase"] != "epoch_refresh"
                        && refreshes < 8
                    {
                        refreshes += 1;
                        let mut held = std::mem::take(&mut self.state["outbox"]);
                        self.state["outbox_held"] = held.clone();
                        self.persist()?;
                        let committed = self
                            .get(&format!("/chats/{chat_id}"))
                            .and_then(|info| self.remove_leavers(&chat_id, &info))
                            .and_then(|_| self.get(&format!("/chats/{chat_id}")))
                            .and_then(|info| self.community_cutover(&chat_id, &info));
                        // A commit still on its way (no answer yet) stays first in the outbox;
                        // the held message follows once it is through (end of this loop).
                        if !self.state["outbox"].is_null() {
                            committed?;
                            continue;
                        }
                        held["phase"] = json!("epoch_refresh");
                        self.state["outbox"] = held;
                        self.state["outbox_held"] = Value::Null;
                        self.persist()?;
                        committed?;
                        continue;
                    }
                    if !["409: stale_chat_sequence", "409: stale_archive_epoch"]
                        .contains(&e.to_string().as_str())
                    {
                        return Err(e);
                    }
                    // A media claim was based on a specific view of this chat. Replaying it
                    // after another device's claim could give both devices a view-once session.
                    if pending["body"]["control"]["kind"] == "open_media" {
                        self.state["groups"][&chat_id] = pending["next_state"].clone();
                        self.state["outbox"] = Value::Null;
                        self.persist()?;
                        bail!("media_open_changed");
                    }
                    // Recheck the target before retrying against a newer sequence. The
                    // competing event may already have supplied the transcript.
                    if pending["body"]["control"]["kind"] == "voice_transcript" {
                        self.state["groups"][&chat_id] = pending["next_state"].clone();
                        self.state["outbox"] = Value::Null;
                        self.persist()?;
                        bail!("voice_transcript_changed");
                    }
                    let info = self.get(&format!("/chats/{chat_id}"))?;
                    let message = &pending["request"]["packet"]["message"];
                    let expected_epoch = if pending["request"]["epoch"].is_null() {
                        &message["epoch_id"]
                    } else {
                        &pending["request"]["epoch"]["previous_epoch_id"]
                    };
                    if message["kind"] == "application" && info["epoch_id"] != *expected_epoch {
                        ensure!(refreshes < 8, "pending_message_requires_epoch_recovery");
                        refreshes += 1;
                        self.refresh_pending_epoch()?;
                        continue;
                    }
                    ensure!(
                        message["kind"] == "welcome" || info["epoch_id"] == *expected_epoch,
                        "pending_commit_requires_rebuild"
                    );
                    pending["request"]["expected_sequence"] = info["sequence"].clone();
                    if !pending["followup"].is_null() {
                        pending["followup"]["request"]["expected_sequence"] =
                            json!(number(&info["sequence"])? + 1);
                    }
                    self.state["outbox"] = pending.clone();
                    self.persist()?;
                    self.post_json(
                        &format!("/chats/{chat_id}/messages"),
                        pending["request"].clone(),
                    )?
                }
            };
            let message = &pending["request"]["packet"]["message"];
            if message["kind"] == "application" {
                let context = purpose(
                    "chat-archive-message",
                    json!({"conversation_id":chat_id,"message_id":message["message_id"],"epoch_id":message["epoch_id"],"sender_id":self.account["id"]}),
                );
                let key = self.archive_key(&chat_id, text(&message["epoch_id"])?)?;
                let body = decode_json(
                    &crypto(
                        json!({"key":key,"envelope":message["archive"],"context":context}),
                        "open",
                    )?["plaintext"],
                )?;
                let packet = pending["request"]["packet"].clone();
                self.keep_community_record(
                    &chat_id,
                    &packet,
                    &response["sequence"],
                    &response["created_at"],
                );
                self.remember_message(&chat_id,json!({"id":message["message_id"],"sequence":response["sequence"],"sender":self.account["username"],"sender_id":self.account["id"],"sender_device_id":message["sender_device_id"],"created_at":response["created_at"],"body":message_summaries::localize(body)}))?;
            }
            self.state["groups"][&chat_id] = pending["next_state"].clone();
            self.state["outbox"] = pending["followup"].clone();
            if self.state["outbox"].is_null() && !self.state["outbox_held"].is_null() {
                // The commit that was due is through: now the message held for it.
                let mut held = std::mem::take(&mut self.state["outbox_held"]);
                held["phase"] = json!("epoch_refresh");
                self.state["outbox"] = held;
            }
            self.persist()?;
            if self.state["outbox"].is_null() {
                return Ok(response);
            }
        }
    }
    pub fn create_chat(&mut self, peer_ids: &[String]) -> Result<String> {
        ensure!(
            self.state["outbox"].is_null(),
            "pending_outbox_requires_retry"
        );
        let id = uid();
        // Hybrid unless someone in the chat has no PQ identity yet (an older client).
        let adapter = self.chat_adapter(peer_ids)?;
        self.post_json(
            "/chats",
            json!({"id":id,"adapter":adapter,"members":peer_ids}),
        )?;
        self.remember_suite(&id, &adapter);
        let own = self.mls_with(
            &adapter,
            "new",
            None,
            json!({"identity":format!("{}:{}",text(&self.account["id"])?,self.device_id)}),
        )?;
        let mut group = self.mls_with(
            &adapter,
            "create",
            Some(&own["state"]),
            json!({"group_id":id}),
        )?;
        self.state["groups"][&id] = group["state"].clone();
        let mut seq = 0;
        let mut previous = Value::Null;
        for peer_id in peer_ids {
            let response = self.post_json(
                &format!("/chats/{id}/key-packages/{peer_id}/claim"),
                json!({}),
            )?;
            let peer = self.pin(&response["account"])?;
            let package = &response["package"];
            verify_packet(&peer, package)?;
            group = self.mls(
                "add",
                Some(&group["state"]),
                json!({"key_package":package["message"]["key_package"]}),
            )?;
            let expected = format!("{}:{}", peer_id, text(&package["message"]["device_id"])?);
            ensure!(
                array(&group["members"])?
                    .iter()
                    .any(|m| m["identity"] == expected),
                "package_identity_mismatch"
            );
            let mut all_members = vec![];
            for peer in peer_ids {
                all_members.push(self.person(peer)?);
            }
            all_members.push(self.account.clone());
            let (ep, grants) =
                self.archive_epoch(&id, &group["state"], &previous, &json!(all_members))?;
            let packet =
                self.chat_message(&id, "commit", &group["message"], None, None, None, None)?;
            let welcome = self.chat_message(
                &id,
                "welcome",
                &group["welcome"],
                None,
                None,
                Some(peer_id),
                Some(text(&package["message"]["device_id"])?),
            )?;
            let followup = json!({"chat_id":id,"request":{"expected_sequence":seq+1,"packet":welcome},"next_state":group["state"],"followup":null});
            let result = self.publish_transition(
                &id,
                json!({"expected_sequence":seq,"packet":packet,"epoch":ep,"grants":grants}),
                group["state"].clone(),
                Some(followup),
                None,
            )?;
            seq = number(&result["sequence"])?;
            previous = ep["id"].clone();
        }
        self.state["cursor"][&id] = json!(seq);
        self.persist()?;
        // The claims above take one free key package per person, from any of their devices
        // (perhaps one that is rarely online). Every other device of both people joins now, so
        // none waits for a device already in the chat to come online and add it. Best effort:
        // maintenance adds whatever is still missing later.
        let _ = self.maintain_group(&id);
        Ok(id)
    }
    pub fn change_chat_members(
        &mut self,
        chat_id: &str,
        account_id: &str,
        remove: bool,
        device_id: Option<&str>,
    ) -> Result<Value> {
        ensure!(
            self.state["outbox"].is_null(),
            "pending_outbox_requires_retry"
        );
        self.sync_chat(chat_id)?;
        let info = self.get(&format!("/chats/{chat_id}"))?;
        // Groups keep their sealed name/photo record through every change (groups.rs).
        if info["kind"] == "group" {
            return if remove {
                self.group_remove(chat_id, account_id)
            } else {
                self.group_add(chat_id, &[account_id.to_owned()])
            };
        }
        ensure!(
            info["admins"]
                .as_array()
                .is_some_and(|a| a.contains(&self.account["id"]))
                || info["owner_id"] == self.account["id"],
            "owner_required"
        );
        let state = self.state["groups"][chat_id].clone();
        ensure!(!state.is_null(), "device_enrollment_pending");
        let existing = array(&info["members"])?
            .iter()
            .any(|p| p["id"] == account_id);
        let (group, members, package) = if remove {
            let roster = self.mls("members", Some(&state), json!({}))?;
            let indices: Vec<Value> = array(&roster["members"])?
                .iter()
                .filter(|m| {
                    m["identity"]
                        .as_str()
                        .is_some_and(|s| s.starts_with(&format!("{account_id}:")))
                })
                .map(|m| m["index"].clone())
                .collect();
            ensure!(!indices.is_empty(), "member_not_in_live_roster");
            (
                self.mls("remove", Some(&state), json!({"indices":indices}))?,
                json!(array(&info["members"])?
                    .iter()
                    .filter(|p| p["id"] != account_id)
                    .cloned()
                    .collect::<Vec<_>>()),
                Value::Null,
            )
        } else {
            let query = device_id
                .map(|d| BTreeMap::from([("device_id".into(), d.into())]))
                .unwrap_or_default();
            let response = self.call(
                "POST",
                &format!("/chats/{chat_id}/key-packages/{account_id}/claim"),
                None,
                query,
            )?;
            let person = self.pin(&response["account"])?;
            let package = response["package"].clone();
            verify_packet(&person, &package)?;
            let group = self.mls(
                "add",
                Some(&state),
                json!({"key_package":package["message"]["key_package"]}),
            )?;
            let expected = format!("{}:{}", account_id, text(&package["message"]["device_id"])?);
            ensure!(
                array(&group["members"])?
                    .iter()
                    .any(|m| m["identity"] == expected),
                "package_identity_mismatch"
            );
            let mut members = info["members"].clone();
            if !existing {
                members.as_array_mut().unwrap().push(person);
            }
            (group, members, package)
        };
        let (ep, grants) =
            self.archive_epoch(chat_id, &group["state"], &info["epoch_id"], &members)?;
        let mut data = json!({"expected_sequence":info["sequence"],"packet":self.chat_message(chat_id,"commit",&group["message"],None,None,None,None)?,"epoch":ep,"grants":grants});
        if remove {
            data["remove_member"] = json!(account_id);
        } else if !existing {
            data["add_member"] = json!(account_id);
        }
        let followup = if remove {
            None
        } else {
            let welcome = self.chat_message(
                chat_id,
                "welcome",
                &group["welcome"],
                None,
                None,
                Some(account_id),
                Some(text(&package["message"]["device_id"])?),
            )?;
            Some(
                json!({"chat_id":chat_id,"request":{"expected_sequence":number(&info["sequence"])?+1,"packet":welcome},"next_state":group["state"],"followup":null}),
            )
        };
        self.publish_transition(chat_id, data, group["state"].clone(), followup, None)
    }
    pub fn recover_chat(&mut self, chat_id: &str) -> Result<Value> {
        ensure!(
            self.state["outbox"].is_null(),
            "pending_outbox_requires_retry"
        );
        let info = self.get(&format!("/chats/{chat_id}"))?;
        ensure!(info["owner_id"] == self.account["id"], "owner_required");
        // Re-establishing a chat is when it moves to the hybrid post-quantum suite.
        let adapter = self.recovery_adapter(chat_id, &info)?;
        self.remember_suite(chat_id, &adapter);
        let group = self.mls_with(
            &adapter,
            "new",
            None,
            json!({"identity":format!("{}:{}",text(&self.account["id"])?,self.device_id)}),
        )?;
        let group = self.mls_with(
            &adapter,
            "create",
            Some(&group["state"]),
            json!({"group_id":chat_id}),
        )?;
        let (ep, grants) = self.archive_epoch(
            chat_id,
            &group["state"],
            &info["epoch_id"],
            &info["members"],
        )?;
        let reset = self.chat_message(chat_id, "reset", &json!(""), None, None, None, None)?;
        let mut data =
            json!({"expected_sequence":info["sequence"],"packet":reset,"epoch":ep,"grants":grants});
        if let Some(record) = self.current_record(chat_id, &info)? {
            let key = self.mls("export", Some(&group["state"]), json!({"context":chat_id}))?["key"]
                .clone();
            data["info"] = self.seal_record(chat_id, &key, text(&ep["id"])?, &record)?;
        }
        let result = self.publish_transition(chat_id, data, group["state"].clone(), None, None)?;
        self.state["cursor"][chat_id] = result["sequence"].clone();
        self.persist()?;
        for member in array(&info["members"])? {
            if member["id"] != self.account["id"] {
                self.change_chat_members(chat_id, text(&member["id"])?, false, None)?;
            }
        }
        Ok(
            json!({"id":chat_id,"live_state":"ready","previous_archives_preserved":true,"adapter":adapter}),
        )
    }
    pub fn remember_message(&mut self, chat_id: &str, message: Value) -> Result<()> {
        if message_summaries::is_retired_summary(&message) {
            return Ok(());
        }
        // Deleted on one of this account's devices: never kept again.
        if message["sequence"]
            .as_u64()
            .is_some_and(|seq| seq <= self.deleted_through(chat_id))
        {
            return Ok(());
        }
        // Someone cleared the chat for everyone: this device drops what came before, for good.
        // A clear of messages this device already deleted is no news (no line either).
        let cleared = chat_clear::cleared_through(&message);
        if cleared.is_some_and(|through| through <= self.deleted_through(chat_id)) {
            return Ok(());
        }
        let id = text(&message["id"])?;
        let seq = message["sequence"].as_u64().unwrap_or(0);
        let history = &mut self.state["history"][chat_id];
        if history.is_null() {
            *history = Value::Array(Vec::new());
        }
        let rows = history.as_array_mut().context("invalid_history")?;
        let index = self
            .history_indexes
            .entry(chat_id.into())
            .or_insert_with(|| chat_messages::HistoryIndex::build(rows));
        if cleared.is_none()
            && !index.contains(id)
            && rows
                .last()
                .is_none_or(|m| m["sequence"].as_u64().unwrap_or(0) < seq)
        {
            index.append(rows.len(), &message);
            rows.push(message);
        } else {
            let existing = rows.iter().position(|row| row["id"] == id);
            if existing.is_some_and(|i| rows[i] == message) && cleared.is_none() {
                self.prune_expired(chat_id);
                return Ok(());
            }
            if let Some(i) = existing {
                rows.remove(i);
            }
            let at = rows.partition_point(|other| {
                (
                    other["sequence"].as_u64().unwrap_or(0),
                    other["id"].as_str().unwrap_or(""),
                ) < (seq, id)
            });
            rows.insert(at, message);
            if let Some(through) = cleared {
                rows.retain(|m| m["sequence"].as_u64().is_some_and(|seq| seq > through));
                self.state["deleted_chats"][chat_id] = json!(through);
            }
            self.history_indexes.remove(chat_id);
        }
        // Disappearing messages: one whose time is up is never kept.
        self.prune_expired(chat_id);
        Ok(())
    }
    pub fn sync_chat(&mut self, chat_id: &str) -> Result<Value> {
        self.sync_chat_pages(chat_id, false)
    }

    /// One server page per interactive refresh; background sync can continue from its durable cursor.
    pub fn sync_chat_pages(&mut self, chat_id: &str, single_page: bool) -> Result<Value> {
        let mut after = self.state["cursor"][chat_id].as_u64().unwrap_or(0);
        let mut replenish = false;
        let info = self.get(&format!("/chats/{chat_id}"))?;
        self.sync_write_pending |= self.remember_chat_roles(chat_id, &info);
        self.sync_write_pending |= self.note_community_chat(chat_id, &info);
        // Removed (or left) and later added again: the server shows a newer join, so the old
        // MLS state is obsolete and the new welcome joins from scratch. Only the server's own
        // membership record can trigger this, never a member's packet.
        if let Some(joined) = info["joined_at"].as_str() {
            let known = self.state["chat_joined"][chat_id].clone();
            if known.as_str().is_some_and(|k| k != joined) {
                if let Some(groups) = self.state["groups"].as_object_mut() {
                    groups.remove(chat_id);
                }
            }
            if known.as_str() != Some(joined) {
                self.state["chat_joined"][chat_id] = json!(joined);
                self.sync_write_pending = true;
            }
        }
        // A backup restored offline still owes the account's current deletions and clears.
        self.sync_write_pending |= self.state["history_floors_pending"] == true;
        self.apply_pending_history_floors();
        self.sync_write_pending |= self.prune_expired(chat_id);
        let (receipts, has_more) = loop {
            let response = self.query(
                &format!("/chats/{chat_id}/messages"),
                "after",
                &after.to_string(),
            )?;
            let batch = array(&response["messages"])?;
            self.sync_write_pending |= !batch.is_empty();
            for item in batch {
                let packet = &item["packet"];
                let sender = self.pin(&item["sender"])?;
                let m = &packet["message"];
                verify_packet(&sender, packet)?;
                ensure!(m["conversation_id"] == chat_id, "wrong_conversation");
                if m["sender_id"] == self.account["id"] && m["sender_device_id"] == self.device_id {
                    if item["scheduled"] == true && m["kind"] == "application" {
                        // This device spent the generation when it scheduled the message.
                        let body = self.archived_body(chat_id, m)?;
                        self.keep_community_record(
                            chat_id,
                            packet,
                            &item["sequence"],
                            &item["created_at"],
                        );
                        self.remember_message(chat_id, json!({"id":m["message_id"],"sequence":item["sequence"],
                            "sender":sender["username"],"sender_id":sender["id"],"sender_device_id":m["sender_device_id"],
                            "created_at":item["created_at"],"body":message_summaries::localize(body)}))?;
                        self.note_stored(&item["id"]);
                    }
                    continue;
                }
                if m["kind"] == "welcome" && m["destination_device_id"] != self.device_id {
                    continue;
                }
                if m["kind"] == "reset" {
                    ensure!(sender["id"] == info["owner_id"], "unauthorized_live_reset");
                    self.state["groups"]
                        .as_object_mut()
                        .context("invalid_record")?
                        .remove(chat_id);
                    self.note_stored(&item["id"]);
                    continue;
                }
                let state = self.state["groups"][chat_id].clone();
                if m["kind"] == "welcome"
                    && m["destination_id"] == self.account["id"]
                    && state.is_null()
                {
                    let packages = self.state["packages"]
                        .as_object()
                        .context("invalid_record")?
                        .clone();
                    let mut joined = None;
                    for (id, package) in packages {
                        if let Ok(result) = self.mls(
                            "join",
                            Some(&package),
                            json!({"message":m["mls_message"],"group_id":chat_id}),
                        ) {
                            joined = Some(result);
                            self.state["packages"].as_object_mut().unwrap().remove(&id);
                            break;
                        }
                    }
                    self.state["groups"][chat_id] =
                        joined.context("device_enrollment_pending")?["state"].clone();
                    replenish = true;
                    self.note_stored(&item["id"]);
                } else if !state.is_null() && m["kind"] != "welcome" {
                    let body = match self.mls(
                        "receive",
                        Some(&state),
                        json!({"message":m["mls_message"]}),
                    ) {
                        Ok(received) => {
                            self.state["groups"][chat_id] = received["state"].clone();
                            if received["plaintext"].is_null() {
                                None
                            } else {
                                Some(decode_json(&received["plaintext"])?)
                            }
                        }
                        // A device that was offline while the chat was cleared for everyone
                        // can be too far behind a sender's ratchet (the server deleted the
                        // messages in between). The signed archive copy has the same body.
                        Err(error) if m["kind"] == "application" => {
                            Some(self.archived_body(chat_id, m).map_err(|_| error)?)
                        }
                        Err(error) => return Err(error),
                    };
                    if let Some(body) = body {
                        if m["kind"] == "application" {
                            self.keep_community_record(
                                chat_id,
                                packet,
                                &item["sequence"],
                                &item["created_at"],
                            );
                        }
                        self.remember_message(chat_id,json!({"id":m["message_id"],"sequence":item["sequence"],"sender":sender["username"],"sender_id":sender["id"],"sender_device_id":m["sender_device_id"],"created_at":item["created_at"],"body":message_summaries::localize(body)}))?;
                    }
                    // Stored in `state` (history or MLS state); the platform acknowledges it
                    // after its durable commit (`flush_relay_acks`).
                    self.note_stored(&item["id"]);
                } else if m["kind"] == "application" && state.is_null() {
                    // This device can receive its MLS welcome on a subsequent page. Keep
                    // the backlog cursor until its granted archive has caught up.
                    if let Some(sequence) = item["sequence"].as_u64() {
                        self.state["archive_gap_through"][chat_id] = json!(sequence);
                    }
                }
            }
            let next = number(&response["next_cursor"])?;
            ensure!(next >= after, "invalid_sync_cursor");
            ensure!(
                response["has_more"] != true || next > after,
                "invalid_sync_cursor"
            );
            after = next;
            // An unchanged poll must leave the durable journal revision and cached pages valid.
            if self.sync_write_pending || self.state["cursor"][chat_id].as_u64() != Some(after) {
                self.state["cursor"][chat_id] = json!(after);
                self.persist()?;
            }
            if single_page || response["has_more"] != true {
                break (response["receipts"].clone(), response["has_more"] == true);
            }
        };
        if replenish {
            self.publish_device()?;
        }
        // Delivered (and read, while on) receipts: never in the way of the sync itself.
        // Also on a device not yet added to the chat's group: it reads the account's archive and
        // must know how far the account has read.
        self.note_receipts(chat_id, &info, &receipts);
        // Heal gaps below the cursor (a failure here never fails the sync itself).
        if !has_more && !self.state["groups"][chat_id].is_null() && self.reconcile_due(chat_id) {
            let _ = self.reconcile_chat(chat_id);
        }
        Ok(
            json!({"sequence":after,"has_more":has_more,"live_state":if self.state["groups"][chat_id].is_null(){"device_enrollment_pending"}else{"ready"}}),
        )
    }
    /// The body of a verified application packet, from its archive copy.
    fn archived_body(&mut self, chat_id: &str, m: &Value) -> Result<Value> {
        let epoch_id = text(&m["epoch_id"])?;
        let key = self.archive_key(chat_id, epoch_id)?;
        let context = purpose(
            "chat-archive-message",
            json!({"conversation_id":chat_id,"message_id":m["message_id"],"epoch_id":epoch_id,"sender_id":m["sender_id"]}),
        );
        decode_json(
            &crypto(
                json!({"key":key,"envelope":m["archive"],"context":context}),
                "open",
            )?["plaintext"],
        )
    }
    pub fn archive_key(&mut self, chat_id: &str, epoch_id: &str) -> Result<Value> {
        let memo = format!("{chat_id}/{epoch_id}");
        if let Some(key) = self.archive_keys.get(&memo) {
            return Ok(key.clone());
        }
        let key = self.fetch_archive_key(chat_id, epoch_id)?;
        self.archive_keys.insert(memo, key.clone());
        Ok(key)
    }
    fn fetch_archive_key(&mut self, chat_id: &str, epoch_id: &str) -> Result<Value> {
        let response = self.get(&format!("/chats/{chat_id}/archive-grants"))?;
        let entry = array(&response["grants"])?
            .iter()
            .find(|g| g["epoch_id"] == epoch_id)
            .context("archive_key_unavailable")?;
        let author = self.pin(&entry["author"])?;
        let packet = &entry["packet"];
        let expected = purpose(
            "chat-archive-grant",
            json!({"conversation_id":chat_id,"epoch_id":epoch_id,"recipient_id":self.account["id"],"author_id":author["id"]}),
        );
        ensure!(packet["message"]["context"] == expected, "wrong_grant");
        verify_packet(&author, packet)?;
        self.open_grant(&packet["message"]["grant"], &expected)
    }
    pub fn send_chat(&mut self, chat_id: &str, text_body: &str) -> Result<Value> {
        self.send_chat_body(chat_id, json!({"text":text_body}))
    }

    /// A sticker: its id in the app's sticker packs (`pack/name`) and its description, inside the
    /// encrypted message; `text` ("Sticker: …") is what older clients and previews show. The
    /// artwork is never sent: each client draws it from its own packs by id. Guests may send them.
    pub fn send_chat_sticker(
        &mut self,
        chat_id: &str,
        sticker_id: &str,
        alt: &str,
    ) -> Result<Value> {
        // `own/…` is reserved for library stickers (below), never a built-in pack.
        let valid_id = sticker_id.len() <= 64
            && !sticker_id.starts_with("own/")
            && sticker_id.split('/').count() == 2
            && sticker_id.split('/').all(|part| {
                !part.is_empty()
                    && part
                        .chars()
                        .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-')
            });
        let alt = alt.trim();
        // A sticker from the sender's own or imported packs (docs/specs/stickers.md): `own/<id>`
        // of a library sticker; its artwork travels re-encrypted for this chat.
        let own = sticker_id
            .strip_prefix("own/")
            .filter(|id| uuid::Uuid::parse_str(id).is_ok());
        ensure!(
            (valid_id || own.is_some()) && !alt.is_empty() && alt.chars().count() <= 100,
            "invalid_sticker"
        );
        let mut sticker = json!({"id":sticker_id,"alt":alt});
        if let Some(own) = own {
            let parts = self.sticker_message_parts(chat_id, own)?;
            for (k, v) in parts.as_object().context("invalid_sticker")? {
                sticker[k] = v.clone();
            }
        }
        self.send_chat_body(
            chat_id,
            json!({"text":format!("Sticker: {alt}"),"sticker":sticker}),
        )
    }

    pub fn send_chat_file(
        &mut self,
        chat_id: &str,
        caption: &str,
        data: &[u8],
        filename: &str,
    ) -> Result<Value> {
        // Guests receive files but cannot send any; the server refuses the upload too.
        ensure!(!self.is_anonymous(), "account_required");
        ensure!(
            self.state["outbox"].is_null(),
            "pending_outbox_requires_retry"
        );
        let manifest = self.upload_file(data, Some(chat_id), "chat", filename)?;
        self.send_chat_body(chat_id, json!({"text":caption,"attachment":manifest}))
    }

    /// Photos and videos in a chat (docs/specs/chat-media.md): up to `MAX_CHAT_MEDIA` items, each
    /// `{kind, width, height, duration_ms?, blur?, filename?, file}` where `file` is a chat media
    /// manifest (scope `chat`, this conversation) with its `preview` (≈480 px), `feed` (≈1280 px)
    /// and, for videos, `poster` variants, every object under its own key. The manifests travel
    /// inside the MLS-encrypted message; the server stores only ciphertext chunks.
    pub fn send_chat_media(
        &mut self,
        chat_id: &str,
        caption: &str,
        items: Vec<Value>,
    ) -> Result<Value> {
        self.send_chat_media_options(chat_id, caption, items, None, None)
    }

    pub fn send_chat_media_options(
        &mut self,
        chat_id: &str,
        caption: &str,
        items: Vec<Value>,
        reply: Option<&str>,
        expiry: Option<chat_messages::MediaExpiry>,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        ensure!(
            !items.is_empty() && items.len() <= MAX_CHAT_MEDIA,
            "invalid_chat_media"
        );
        for item in &items {
            check_chat_media(chat_id, item)?;
            check_document_send_size(item)?;
        }
        let mut body = json!({"text":caption,"media":items});
        let retirement = if let Some(policy) = expiry {
            policy.validate()?;
            ensure!(
                items
                    .iter()
                    .all(|item| matches!(item["kind"].as_str(), Some("image" | "video"))),
                "invalid_media_expiry"
            );
            let id = uid();
            let objects: Vec<&str> = items
                .iter()
                .flat_map(|item| {
                    let file = &item["file"];
                    [file, &file["preview"], &file["feed"], &file["poster"]]
                        .into_iter()
                        .filter_map(|variant| variant["object_id"].as_str())
                })
                .collect();
            body["media_expiry"] = json!(policy);
            body["media_retirement"] = json!(id);
            Some(json!({"op":"register","id":id,"objects":objects}))
        } else {
            None
        };
        if let Some(reply) = reply {
            let history = self.history(chat_id)?;
            chat_messages::check_reply(&history, reply)?;
            body["reply_to"] = json!(reply);
        }
        self.send_chat_body_with_retirement(chat_id, body, retirement)
    }

    /// One size of a chat media item, decrypted: `part` is `thumb` (≈480 px), `feed`
    /// (≈1280 px), `poster` (a video's full-size frame) or `full` (the photo up to 2560 px or the
    /// video). Older messages are looked up in the account's archive (a new device). Expired
    /// media fail with `410`.
    pub fn chat_media(
        &mut self,
        chat_id: &str,
        message_id: &str,
        index: usize,
        part: &str,
    ) -> Result<Vec<u8>> {
        let local = self.chat_page(chat_id, &json!({"around":message_id,"limit":1}))?;
        let history = if chat_messages::find(&local, message_id).is_ok() {
            local
        } else {
            self.history(chat_id)?
        };
        let message = chat_messages::find(&history, message_id)?;
        ensure!(message["deleted"] != true, "410: expired");
        let body = if message["media_expiry"].is_null() {
            &message["body"]
        } else {
            ensure!(
                message["media_expiry"]["status"] == "opened",
                "410: expired"
            );
            &chat_messages::find(&self.state["history"][chat_id], message_id)?["body"]
        };
        let mut item = body["media"][index].clone();
        ensure!(!item.is_null(), "message_not_found");
        // An own-device refill (docs/specs/media-sync.md) replaces the expired original here.
        if let Some(file) = self.media_override(chat_id, message_id, index) {
            item["file"] = file;
        }
        let item = &item;
        check_chat_media(chat_id, item)?;
        let file = &item["file"];
        let manifest = match part {
            "thumb" => &file["preview"],
            "feed" if !file["feed"].is_null() => &file["feed"],
            "poster" if !file["poster"].is_null() => &file["poster"],
            "feed" | "poster" if item["kind"] == "image" => file,
            "feed" | "poster" => &file["preview"],
            "full" => file,
            _ => anyhow::bail!("invalid_media_part"),
        };
        // A document preview is a separate encrypted object. Its full file is never a fallback
        // for the preview request.
        if item["kind"] == "audio" || item["kind"] == "file" {
            ensure!(
                part == "full" || (item["kind"] == "file" && part == "thumb"),
                "invalid_media_part"
            );
        }
        ensure!(!manifest.is_null(), "404: media_part_unavailable");
        let manifest = manifest.clone();
        let mut out = vec![];
        self.download_media(
            &manifest,
            &mut |b| {
                out.extend_from_slice(b);
                Ok(())
            },
            &mut crate::media::NoCache,
        )?;
        if item["kind"] == "file" && part == "thumb" {
            ensure!(
                crate::media::media_mime(&out)? == "image/jpeg",
                "invalid_media_preview"
            );
        }
        Ok(out)
    }

    pub fn download_chat_file(&mut self, chat_id: &str, message_id: &str) -> Result<Vec<u8>> {
        let history = self.history(chat_id)?;
        let message = array(&history)?
            .iter()
            .find(|m| m["id"] == message_id)
            .context("message_not_found")?;
        let attachment = &message["body"]["attachment"];
        ensure!(
            attachment["context"]["conversation_id"] == chat_id,
            "invalid_attachment"
        );
        self.download_file(attachment)
    }

    pub fn local_chat_history(&self, chat_id: &str) -> Value {
        self.projected_chat_history(chat_id)
    }

    fn send_chat_body(&mut self, chat_id: &str, body: Value) -> Result<Value> {
        self.send_chat_body_with_retirement(chat_id, body, None)
    }

    /// The next sent message takes this id (a UUID v4 the app chose for its local bubble).
    /// `None` clears it. Consumed by the next message send, whether it succeeds or not.
    pub fn set_next_message_id(&mut self, id: Option<&str>) -> Result<()> {
        if let Some(id) = id {
            let parsed =
                uuid::Uuid::parse_str(id).map_err(|_| anyhow::anyhow!("invalid_message_id"))?;
            ensure!(
                parsed.get_version_num() == 4 && parsed.to_string() == id,
                "invalid_message_id"
            );
        }
        self.next_message_id = id.map(str::to_owned);
        Ok(())
    }

    fn send_chat_body_with_retirement(
        &mut self,
        chat_id: &str,
        body: Value,
        retirement: Option<Value>,
    ) -> Result<Value> {
        let hints = match retirement {
            Some(retirement) => json!({"media_retirement": retirement}),
            None => json!({}),
        };
        self.send_chat_body_with_hints(chat_id, body, hints)
    }

    /// Sends `body`; `hints` go next to the packet, outside the encryption, for the server's
    /// storage routing (`media_retirement`, `clear`).
    pub(crate) fn send_chat_body_with_hints(
        &mut self,
        chat_id: &str,
        mut body: Value,
        hints: Value,
    ) -> Result<Value> {
        ensure!(
            !self.is_anonymous()
                || (body["attachment"].is_null()
                    && body["media"].is_null()
                    && ["media", "still", "anim"]
                        .iter()
                        .all(|part| body["sticker"][part].is_null())),
            "account_required"
        );
        let chosen = self.next_message_id.take();
        if !self.state["outbox"].is_null() || !self.state["outbox_held"].is_null() {
            // A message that failed on the way (offline, a lost response) is still waiting:
            // sending it again is finishing that one; anything new goes after it, in order.
            let waiting =
                self.state["outbox"]["request"]["packet"]["message"]["message_id"].clone();
            let sent = self.retry_outbox()?;
            if chosen.is_some() && waiting.as_str() == chosen.as_deref() {
                return Ok(sent);
            }
        }
        let synced = self.sync_chat(chat_id)?;
        // Already on the server: a background outbox retry (maintain_group) finished it after the
        // app showed "Not sent". Encrypting it again would be a second ciphertext under the same
        // id, which the server refuses (409 idempotency_conflict).
        if let Some(id) = chosen.as_deref() {
            let mine = &self.account["id"];
            if let Some(sent) = self.state["history"][chat_id].as_array().and_then(|all| {
                all.iter()
                    .find(|m| m["id"] == id && m["sender_id"] == *mine)
            }) {
                return Ok(
                    json!({"id":id,"sequence":sent["sequence"],"created_at":sent["created_at"]}),
                );
            }
        }
        let state = self.state["groups"][chat_id].clone();
        ensure!(!state.is_null(), "device_enrollment_pending");
        let mut info = self.get(&format!("/chats/{chat_id}"))?;
        // Someone left a group: commit their removal before encrypting anything new.
        if self.remove_leavers(chat_id, &info)? {
            info = self.get(&format!("/chats/{chat_id}"))?;
        }
        // History from join date: a fresh epoch after someone's admission comes first.
        if self.community_cutover(chat_id, &info)? {
            info = self.get(&format!("/chats/{chat_id}"))?;
        }
        if body["control"]["kind"] == "open_media" {
            ensure!(synced["sequence"] == info["sequence"], "media_open_changed");
            let history = self.local_chat_history(chat_id);
            let target = chat_messages::find(&history, text(&body["control"]["message"])?)?;
            ensure!(
                target["media_expiry"]["status"] == "unopened",
                "media_open_unavailable"
            );
        }
        if body["control"]["kind"] == "voice_transcript" {
            ensure!(
                synced["sequence"] == info["sequence"],
                "voice_transcript_changed"
            );
            if let Some(transcript) = self.check_transcript_target(chat_id, &body)? {
                return Ok(json!({"transcript": transcript, "duplicate": true}));
            }
        }
        self.remember_chat_roles(chat_id, &info);
        let id = chosen.unwrap_or_else(uid);
        // The relay timer and its encrypted counterpart have the same duration.
        let expires_in = self.apply_timer(chat_id, &mut body)?;
        let (mut request, next_state) =
            self.prepare_chat_application(chat_id, &id, &info, &body, expires_in, hints)?;
        if let Some(receipt) =
            self.review_community_message(chat_id, &info, &body, &request["packet"])?
        {
            request["community_review_receipt"] = receipt;
        }
        self.publish_transition(chat_id, request, next_state, None, Some(body))
    }

    fn prepare_chat_application(
        &mut self,
        chat_id: &str,
        id: &str,
        info: &Value,
        body: &Value,
        expires_in: Option<u64>,
        hints: Value,
    ) -> Result<(Value, Value)> {
        let state = self.state["groups"][chat_id].clone();
        ensure!(!state.is_null(), "device_enrollment_pending");
        let result = self.mls(
            "send",
            Some(&state),
            json!({"plaintext":encoded(canonical(body)?)}),
        )?;
        // The server's guest cap (docs/specs/rate-limits.md); refuse before anything is queued.
        if self.is_anonymous() {
            ensure!(
                decoded(&result["message"])?.len() <= GUEST_MESSAGE_BYTES,
                "413: message_too_large"
            );
        }
        let context = purpose(
            "chat-archive-message",
            json!({"conversation_id":chat_id,"message_id":id,"epoch_id":info["epoch_id"],"sender_id":self.account["id"]}),
        );
        let key = self.archive_key(chat_id, text(&info["epoch_id"])?)?;
        let archive = crypto(
            json!({"key":key,"plaintext":encoded(canonical(body)?),"context":context}),
            "seal",
        )?;
        let mut packet = self.chat_message(
            chat_id,
            "application",
            &result["message"],
            Some(&info["epoch_id"]),
            Some(&archive),
            None,
            None,
        )?;
        packet["message"]["message_id"] = json!(id);
        packet["signature"] = self.sign(&packet["message"], false)?;
        let mut request = json!({"expected_sequence":info["sequence"],"packet":packet});
        if info["community_id"].is_string() {
            let count = body["media"].as_array().map_or(0, Vec::len)
                + usize::from(body["sticker"].is_object())
                + usize::from(body["attachment"].is_object());
            if count > 0 {
                request["community_media_items"] = json!(count);
            }
        }

        if let Some(hints) = hints.as_object() {
            for (key, value) in hints {
                request[key] = value.clone();
            }
        }
        if let Some(seconds) = expires_in {
            request["expires_in"] = json!(seconds);
        }
        // Content notifications: a preview sealed to each recipient device; messages that
        // should not notify (controls, group events, call records) carry none.
        if let Some(previews) = self.message_previews(chat_id, info, body) {
            request["previews"] = previews;
        }
        Ok((request, result["state"].clone()))
    }
    pub fn history(&mut self, chat_id: &str) -> Result<Value> {
        self.import_archive(chat_id, false)?;
        Ok(self.local_chat_history(chat_id))
    }

    pub fn archive_page_due(&self, chat: &str) -> bool {
        self.state["archive_gap_through"][chat]
            .as_u64()
            .unwrap_or(0)
            > self.state["archive_cursor"][chat].as_u64().unwrap_or(0)
    }

    pub fn import_archive_page(&mut self, chat_id: &str) -> Result<()> {
        self.import_archive(chat_id, true)
    }

    fn import_archive(&mut self, chat_id: &str, single_page: bool) -> Result<()> {
        let mut after = if single_page {
            self.state["archive_cursor"][chat_id].as_u64().unwrap_or(0)
        } else {
            0
        };
        let mut keys = BTreeMap::new();
        let mut messages = vec![];
        loop {
            let response = self.query(
                &format!("/chats/{chat_id}/messages"),
                "after",
                &after.to_string(),
            )?;
            for item in array(&response["messages"])? {
                let m = &item["packet"]["message"];
                if m["kind"] != "application" {
                    continue;
                }
                let sender = self.pin(&item["sender"])?;
                verify_packet(&sender, &item["packet"])?;
                ensure!(m["conversation_id"] == chat_id, "wrong_conversation");
                let epoch_id = text(&m["epoch_id"])?;
                if !keys.contains_key(epoch_id) {
                    keys.insert(epoch_id.to_owned(), self.archive_key(chat_id, epoch_id)?);
                }
                let context = purpose(
                    "chat-archive-message",
                    json!({"conversation_id":chat_id,"message_id":m["message_id"],"epoch_id":epoch_id,"sender_id":m["sender_id"]}),
                );
                let body = decode_json(
                    &crypto(
                        json!({"key":keys[epoch_id],"envelope":m["archive"],"context":context}),
                        "open",
                    )?["plaintext"],
                )?;
                messages.push(json!({"id":m["message_id"],"sequence":item["sequence"],"sender":sender["username"],"sender_id":sender["id"],"sender_device_id":m["sender_device_id"],"created_at":item["created_at"],"body":message_summaries::localize(body)}));
            }
            let next = number(&response["next_cursor"])?;
            ensure!(
                next >= after && (response["has_more"] != true || next > after),
                "invalid_sync_cursor"
            );
            after = next;
            if single_page || response["has_more"] != true {
                break;
            }
        }
        for message in messages {
            self.remember_message(chat_id, message)?;
        }
        if self.state["history"][chat_id].is_null() {
            self.state["history"][chat_id] = json!([]);
        }
        self.prune_expired(chat_id);
        self.state["archive_cursor"][chat_id] = json!(after);
        self.persist()
    }
    pub fn upload_file(
        &mut self,
        data: &[u8],
        chat_id: Option<&str>,
        scope: &str,
        filename: &str,
    ) -> Result<Value> {
        ensure!(data.len() <= 4 * 1024 * 1024, "prototype_file_limit_4_mib");
        let id = uid();
        let key = crypto(json!({}), "random_key")?["key"].clone();
        let context = purpose(
            "attachment",
            json!({"object_id":id,"purpose_scope":scope,"conversation_id":chat_id}),
        );
        let encrypted = crypto(
            json!({"key":key,"plaintext":encoded(data),"context":context}),
            "seal",
        )?;
        let blob = canonical(&encrypted)?;
        let digest = format!("{:x}", Sha256::digest(&blob));
        let mut create = json!({"id":id,"purpose":scope,"conversation_id":chat_id,"size":blob.len(),"digest":digest});
        // A file sent while the chat's disappearing timer is on expires with its message.
        if let Some(seconds) = self.attachment_expiry(chat_id, scope) {
            create["expires_in"] = json!(seconds);
        }
        self.post_json("/attachments", create)?;
        self.request(Request {
            method: "PUT".into(),
            path: format!("/attachments/{id}/bytes"),
            body: Some(blob),
            headers: BTreeMap::from([("Content-Type".into(), "application/octet-stream".into())]),
            ..Default::default()
        })?;
        Ok(json!({"object_id":id,"key":key,"filename":filename,"context":context,"digest":digest}))
    }
    pub fn download_file(&mut self, manifest: &Value) -> Result<Vec<u8>> {
        let blob = self
            .request(Request {
                method: "GET".into(),
                path: format!("/attachments/{}/bytes", text(&manifest["object_id"])?),
                ..Default::default()
            })?
            .body;
        ensure!(
            manifest["digest"] == format!("{:x}", Sha256::digest(&blob)),
            "object_integrity_failed"
        );
        decoded(
            &crypto(
                json!({"key":manifest["key"],"envelope":serde_json::from_slice::<Value>(&blob)?,"context":manifest["context"]}),
                "open",
            )?["plaintext"],
        )
    }
    /// Approve a new device: seal the master key to its pairing key. `receiving_public_key` is
    /// the link value (a key, or a `sha256:` commitment that is resolved and checked first).
    /// An X-Wing pairing key always gets a hybrid grant.
    pub fn approve_pairing(&mut self, pair_id: &str, receiving_public_key: &str) -> Result<Value> {
        let resolved = self.resolve_pair_key(pair_id, receiving_public_key)?;
        let receiving_public_key = resolved.as_str();
        let context = purpose(
            "device-pair-approval",
            json!({"pair_id":pair_id,"account_id":self.account["id"],"receiving_public_key":receiving_public_key}),
        );
        let payload = json!({"master":self.master,"bundle":self.bundle,"email":self.email,"account_id":self.account["id"]});
        let encrypted = crypto(
            json!({"public_key":receiving_public_key,"key":encoded(canonical(&payload)?),"context":context,
                "require_pq":receiving_public_key.len() > 44}),
            "grant_wrap",
        )?;
        self.post_json(
            &format!("/pairing/{pair_id}/approve"),
            self.packet(json!({"context":context,"envelope":encrypted}), false)?,
        )
    }
    pub fn accept_pairing(
        &mut self,
        pair_id: &str,
        keys: &Value,
        result: &Value,
        local_password: &str,
    ) -> Result<Value> {
        let account = &result["account"];
        let packet = &result["packet"];
        let context = purpose(
            "device-pair-approval",
            json!({"pair_id":pair_id,"account_id":account["id"],"receiving_public_key":keys["public_key"]}),
        );
        ensure!(
            packet["message"]["context"] == context,
            "wrong_pair_context"
        );
        verify_packet(account, packet)?;
        let payload = decode_json(
            &crypto(
                json!({"private_key":keys["private_key"],"pq_private_key":keys["private_key"],
                    "grant":packet["message"]["envelope"],"context":context,
                    "require_pq":keys["kem"] == "x-wing"}),
                "grant_open",
            )?["key"],
        )?;
        ensure!(
            payload["account_id"] == account["id"]
                && payload["bundle"]["account_id"] == account["id"],
            "wrong_pair_context"
        );
        self.unlock(&payload["bundle"], None, Some(&payload["master"]))?;
        let mut own = json!({"id":self.bundle["account_id"],"auth_public_key":self.bundle["auth_public_key"],"signing_public_key":self.bundle["signing_public_key"],"receiving_public_key":self.bundle["receiving_public_key"]});
        if self.bundle["pq"].is_object() {
            own["pq"] = self.bundle["pq"].clone();
        }
        ensure!(
            identity_fields(account) == identity_fields(&own),
            "identity_changed"
        );
        let email = text(&payload["email"])?;
        let response = self.post_json(
            "/auth/challenge",
            json!({"email":email,"auth_public_key":self.bundle["auth_public_key"]}),
        )?;
        self.finish_challenge(email, &response["challenge"])?;
        self.bundle["master_wrapper"] = crypto(
            json!({"key":self.master,"password":local_password,"context":purpose("master",json!({"account_id":account["id"]}))}),
            "password_wrap",
        )?;
        Ok(self.account.clone())
    }
    pub fn export_history(&mut self, chat_id: &str) -> Result<Value> {
        let messages = self.history(chat_id)?;
        let mut chunks = vec![];
        let mut batch = vec![];
        let mut size = 0;
        for message in array(&messages)? {
            let len = canonical(message)?.len();
            if !batch.is_empty() && size + len > 1024 * 1024 {
                chunks.push(self.upload_file(
                    &canonical(&json!(batch))?,
                    Some(chat_id),
                    "history_relay",
                    "file",
                )?);
                batch.clear();
                size = 0;
            }
            batch.push(message.clone());
            size += len;
        }
        if !batch.is_empty() {
            chunks.push(self.upload_file(
                &canonical(&json!(batch))?,
                Some(chat_id),
                "history_relay",
                "file",
            )?);
        }
        let context = purpose(
            "history-transfer",
            json!({"transfer_id":uid(),"owner_id":self.account["id"],"chat_id":chat_id}),
        );
        let envelope = crypto(
            json!({"key":self.master,"plaintext":encoded(canonical(&json!({"chunks":chunks}))?),"context":context}),
            "seal",
        )?;
        self.packet(json!({"context":context,"envelope":envelope}), false)
    }
    pub fn import_history(&mut self, packet: &Value) -> Result<Value> {
        let message = &packet["message"];
        let context = &message["context"];
        ensure!(
            context["purpose"] == "history-transfer" && context["owner_id"] == self.account["id"],
            "wrong_transfer_owner"
        );
        verify_packet(&self.bundle, packet)?;
        let manifest = decode_json(
            &crypto(
                json!({"key":self.master,"envelope":message["envelope"],"context":context}),
                "open",
            )?["plaintext"],
        )?;
        let chat_id = text(&context["chat_id"])?;
        self.get(&format!("/chats/{chat_id}"))?;
        for chunk in array(&manifest["chunks"])? {
            let messages: Value = serde_json::from_slice(&self.download_file(chunk)?)?;
            for item in array(&messages)? {
                self.remember_message(chat_id, item.clone())?;
            }
            self.persist()?;
        }
        Ok(
            json!({"imported_messages":self.state["history"][chat_id].as_array().map(Vec::len).unwrap_or(0),"live_state_copied":false}),
        )
    }
}
/// Most photos and videos in one chat message.
pub const MAX_CHAT_MEDIA: usize = 10;
/// Largest file or voice message in a chat (server `limits.chat_file_bytes`).
pub const MAX_CHAT_FILE: u64 = 100 * 1024 * 1024;
/// Most waveform bars in a voice message (each 0…255, computed on the sender's device).
pub const MAX_WAVEFORM: usize = 128;
/// Longest transcript sent with a voice message (made on the sender's device, encrypted with it).
pub const MAX_TRANSCRIPT_CHARS: usize = 20_000;
/// A voice message's optional transcript. It can arrive with the audio or be attached
/// during projection from an encrypted companion. Browser transcripts carry a rough flag.
/// A voice message's optional mark that long pauses were shortened on the sender's device before
/// sending (docs/specs/chat-files.md "Pauses"): absent or `true`.
fn pauses_removed_ok(v: &Value) -> bool {
    v.is_null() || *v == true
}

fn transcript_ok(v: &Value) -> bool {
    v.is_null()
        || (v["text"]
            .as_str()
            .is_some_and(|t| t.chars().count() <= MAX_TRANSCRIPT_CHARS)
            && v["lang"].as_str().map_or(v["lang"].is_null(), |l| {
                l.len() <= 16 && l.chars().all(|c| c.is_ascii_alphanumeric() || c == '-')
            })
            && v.as_object().is_some_and(|o| {
                o.iter().all(|(key, value)| match key.as_str() {
                    "text" | "lang" => true,
                    "rough" => value.is_boolean(),
                    _ => false,
                })
            }))
}
/// A chat media item names this conversation's media and gives a plausible size. Photos and
/// videos (`chat` objects with sizes) or a voice message / any file (`chat_file`, one object).
fn check_document_send_size(item: &Value) -> Result<()> {
    use crate::media_meta::files::{is_document, MAX_DOCUMENT_BYTES};
    ensure!(
        item["kind"] != "file"
            || item["file"]["size"].as_u64().unwrap_or_default() <= MAX_DOCUMENT_BYTES
            || !is_document(
                item["filename"].as_str().unwrap_or_default(),
                item["mime"].as_str().unwrap_or_default(),
                &[],
            ),
        "413: document_too_large"
    );
    Ok(())
}

/// Longest voice message: the apps stop recording at 10:00 (docs/specs/chat-files.md); one
/// second of rounding in the recorded length is allowed. The server only sees ciphertext, so the
/// limit is enforced here, on the way out and again on the way in.
pub const MAX_VOICE_MS: u64 = 10 * 60 * 1000 + 1000;

fn voice_duration_ok(ms: u64) -> bool {
    ms > 0 && ms <= MAX_VOICE_MS
}

fn check_chat_media(chat_id: &str, item: &Value) -> Result<()> {
    let file = &item["file"];
    crate::media::validate_manifest(file)?;
    let name_ok = |v: &Value| v.as_str().map_or(v.is_null(), |f| f.chars().count() <= 200);
    let mime_ok = |v: &Value| {
        v.as_str().map_or(v.is_null(), |m| {
            m.len() <= 120 && !m.contains(char::is_whitespace)
        })
    };
    match item["kind"].as_str() {
        Some("audio") => {
            let waveform = item["waveform"].as_array();
            ensure!(
                file["scope"] == "chat_file"
                    && file["conversation_id"] == chat_id
                    && item["duration_ms"].as_u64().is_some_and(voice_duration_ok)
                    && waveform.is_some_and(|w| w.len() <= MAX_WAVEFORM
                        && w.iter().all(|v| v.as_u64().is_some_and(|n| n <= 255)))
                    && mime_ok(&item["mime"])
                    && name_ok(&item["filename"])
                    && transcript_ok(&item["transcript"])
                    && pauses_removed_ok(&item["pauses_removed"]),
                "invalid_chat_media"
            );
            return Ok(());
        }
        Some("file") => {
            ensure!(
                file["scope"] == "chat_file"
                    && file["conversation_id"] == chat_id
                    && item["filename"]
                        .as_str()
                        .is_some_and(|f| !f.trim().is_empty())
                    && name_ok(&item["filename"])
                    && mime_ok(&item["mime"])
                    && item["size"].as_u64() == file["size"].as_u64()
                    && (item["pages"].is_null() || item["pages"].as_u64().is_some_and(|n| n > 0))
                    && (item["summary"].is_null()
                        || item["summary"].as_array().is_some_and(|bullets| {
                            !bullets.is_empty()
                                && bullets.len() <= 4
                                && bullets.iter().all(|bullet| {
                                    bullet.as_str().is_some_and(|text| {
                                        !text.trim().is_empty() && text.chars().count() <= 500
                                    })
                                })
                        }))
                    && (file["preview"].is_null()
                        || (file["preview"]["scope"] == "chat_file"
                            && file["preview"]["conversation_id"] == chat_id
                            && file["preview"]["mime"] == "image/jpeg"
                            && file["preview"]["size"]
                                .as_u64()
                                .is_some_and(|n| n <= crate::media::MAX_PREVIEW))),
                "invalid_chat_media"
            );
            return Ok(());
        }
        _ => {}
    }
    let dimension = |v: &Value| v.as_u64().is_some_and(|n| (1..=20_000).contains(&n));
    ensure!(
        file["scope"] == "chat"
            && file["conversation_id"] == chat_id
            && matches!(item["kind"].as_str(), Some("image" | "video"))
            && dimension(&item["width"])
            && dimension(&item["height"])
            && (item["duration_ms"].is_null() || item["duration_ms"].is_u64())
            && !file["preview"].is_null()
            && item["blur"]
                .as_str()
                .map_or(item["blur"].is_null(), |b| b.len() <= 4096)
            && item["filename"]
                .as_str()
                .map_or(item["filename"].is_null(), |f| f.chars().count() <= 200),
        "invalid_chat_media"
    );
    for field in ["preview", "feed", "poster"] {
        if !file[field].is_null() {
            ensure!(
                file[field]["scope"] == "chat" && file[field]["conversation_id"] == chat_id,
                "invalid_chat_media"
            );
        }
    }
    Ok(())
}
pub fn verify_packet(person: &Value, packet: &Value) -> Result<()> {
    crypto(
        json!({"public_key":person["signing_public_key"],"message":packet["message"],"signature":packet["signature"]}),
        "verify",
    )?;
    Ok(())
}

/// One journal part's plaintext: well under the 96 MiB open cap once sealed and encoded.
const JOURNAL_PART_BYTES: usize = 32 * 1024 * 1024;
/// The largest journal a device writes (memory, not format, is the limit).
#[cfg(not(test))]
const JOURNAL_MAX_BYTES: usize = 1024 * 1024 * 1024;
#[cfg(test)]
const JOURNAL_MAX_BYTES: usize = 128 * 1024 * 1024;

fn journal_part_context(base: &Value, write: &str, index: usize, parts: usize) -> Value {
    let mut context = base.clone();
    context["journal_part"] = json!({"write": write, "index": index, "parts": parts});
    context
}

/// "<status>: <code>" for a refused request. A posting limit also keeps what the server says about
/// it (`429: scheduled_day_full {"day":"2026-12-26","limit":10}`), so the apps can name the limit
/// and when posting works again. Every other code stays bare: callers compare those.
fn refusal(response: &Response) -> String {
    let body = response.json.as_ref();
    let code = body
        .and_then(|v| v.get("detail"))
        .and_then(Value::as_str)
        .unwrap_or("request_failed");
    let limit = response.status == 429
        && (code.starts_with("quota_")
            || code.starts_with("scheduled_")
            || ["post_rate_limited", "daily_upload_limit"].contains(&code));
    let mut facts = serde_json::Map::new();
    if limit {
        for key in [
            "day",
            "limit",
            "period",
            "quota",
            "resets_at",
            "retry_after",
        ] {
            if let Some(value) = body.and_then(|v| v.get(key)).filter(|v| !v.is_null()) {
                facts.insert(key.into(), value.clone());
            }
        }
    }
    if facts.is_empty() {
        return format!("{}: {code}", response.status);
    }
    format!("{}: {code} {}", response.status, Value::Object(facts))
}

#[cfg(test)]
mod refusal_tests {
    use super::*;

    fn refused(status: u16, json: Value) -> String {
        refusal(&Response {
            status,
            json: Some(json),
            body: vec![],
        })
    }

    #[test]
    fn posting_limits_keep_their_facts_and_other_codes_stay_bare() {
        assert_eq!(
            refused(
                429,
                json!({"detail": "scheduled_day_full", "day": "2026-12-26", "limit": 10, "plan": "plus"})
            ),
            r#"429: scheduled_day_full {"day":"2026-12-26","limit":10}"#
        );
        assert_eq!(
            refused(
                429,
                json!({"detail": "post_rate_limited", "retry_after": 42})
            ),
            r#"429: post_rate_limited {"retry_after":42}"#
        );
        assert_eq!(
            refused(429, json!({"detail": "scheduled_post_limit"})),
            "429: scheduled_post_limit"
        );
        assert_eq!(
            refused(
                429,
                json!({"detail": "message_rate_limited", "retry_after": 42})
            ),
            "429: message_rate_limited"
        );
        assert_eq!(refused(500, json!({})), "500: request_failed");
    }
}
#[cfg(test)]
mod tests {
    #[test]
    fn voice_messages_are_capped_at_ten_minutes() {
        assert!(super::voice_duration_ok(1));
        assert!(super::voice_duration_ok(600_000));
        assert!(super::voice_duration_ok(601_000));
        assert!(!super::voice_duration_ok(601_001));
        assert!(!super::voice_duration_ok(0));
        assert!(!super::voice_duration_ok(4 * 3600 * 1000));
    }

    use super::*;
    use std::sync::{Arc, Mutex};

    #[test]
    fn a_post_whose_author_committed_to_another_key_is_refused() {
        let key = json!(encoded([5u8; 32]));
        let good = socialhub_crypto::post_key_commitment(&[5u8; 32], "p1");
        assert!(check_key_commitment(&json!({"post_id":"p1","key_commitment":good}), &key).is_ok());
        assert!(
            check_key_commitment(&json!({"post_id":"p1"}), &key).is_ok(),
            "legacy post"
        );
        let wrong = socialhub_crypto::post_key_commitment(&[6u8; 32], "p1");
        let err = check_key_commitment(&json!({"post_id":"p1","key_commitment":wrong}), &key)
            .unwrap_err()
            .to_string();
        assert!(err.contains("key_commitment_mismatch"), "{err}");
        assert!(
            check_key_commitment(&json!({"post_id":"p2","key_commitment":good}), &key).is_err(),
            "another post's commitment"
        );
    }

    #[test]
    fn voice_transcripts_are_bounded_and_optional() {
        assert!(transcript_ok(&Value::Null));
        assert!(transcript_ok(&json!({"text": "Bis gleich!", "lang": "de"})));
        assert!(transcript_ok(&json!({"text": "Hi"})));
        assert!(transcript_ok(&json!({"text": "Hi", "rough": true})));
        assert!(!transcript_ok(
            &json!({"text": "x".repeat(MAX_TRANSCRIPT_CHARS + 1)})
        ));
        assert!(!transcript_ok(&json!({"text": "Hi", "lang": "de; drop"})));
        assert!(!transcript_ok(&json!({"text": "Hi", "audio": "…"})));
        assert!(!transcript_ok(&json!({"text": "Hi", "rough": "yes"})));
        assert!(!transcript_ok(&json!({"lang": "de"})));
    }

    #[test]
    fn the_pauses_removed_mark_is_optional_and_only_true() {
        assert!(pauses_removed_ok(&Value::Null));
        assert!(pauses_removed_ok(&json!(true)));
        assert!(!pauses_removed_ok(&json!(false)));
        assert!(!pauses_removed_ok(&json!("yes")));
        assert!(!pauses_removed_ok(&json!(1)));
    }
    #[derive(Default)]
    struct Mock {
        requests: Arc<Mutex<Vec<Request>>>,
        fail: bool,
    }
    impl Transport for Mock {
        fn request(&mut self, r: Request) -> Result<Response> {
            self.requests.lock().unwrap().push(r);
            if self.fail {
                self.fail = false;
                bail!("connection_lost_after_acceptance");
            }
            Ok(Response::json(200, json!({"sequence":1,"created_at":123})))
        }
    }
    struct RecordingJournal(Arc<Mutex<Vec<Value>>>);
    impl Journal for RecordingJournal {
        fn save(&mut self, record: &Value) -> Result<()> {
            self.0.lock().unwrap().push(record.clone());
            Ok(())
        }
    }
    struct FailedJournal;
    impl Journal for FailedJournal {
        fn save(&mut self, _: &Value) -> Result<()> {
            bail!("disk_full")
        }
    }
    fn unlocked() -> Client<Mock> {
        let mut c = Client::new("http://localhost:8017", Mock::default()).unwrap();
        c.create_bundle("sufficiently long password", None).unwrap();
        c.account = json!({"id":c.bundle["account_id"],"username":"alice","auth_public_key":c.bundle["auth_public_key"],"signing_public_key":c.bundle["signing_public_key"],"receiving_public_key":c.bundle["receiving_public_key"]});
        c.revision = json!(1);
        c.email = json!("alice@example.test");
        c
    }

    #[test]
    fn private_profile_check_is_paused_without_network_requests() {
        let mut client = unlocked();
        let photo = b"synthetic private photo";
        let two_sizes = client.set_profile_image("private", photo, photo);
        let three_sizes = client.set_profile_image_sizes("private", photo, photo, photo);
        let same_person = client.set_private_image_same_person(
            photo,
            photo,
            photo,
            crate::verification::METHODS[0],
        );
        for result in [two_sizes, three_sizes, same_person] {
            assert_eq!(result.unwrap_err().to_string(), "503: image_check_paused");
        }
        assert!(client.transport.requests.lock().unwrap().is_empty());
    }

    #[test]
    fn imports_and_later_edits_stay_out_of_the_sync_queue() {
        let mut c = unlocked();
        let imported = c
            .contact_import_form(
                None,
                &json!({"name":"Private person","phone":"+12025550101"}),
                None,
            )
            .unwrap();
        assert_eq!(
            c.contact_show(&imported).unwrap()["relationship"],
            "contact"
        );
        assert_eq!(c.contacts_pending(), 0);
        assert_eq!(c.contact_show(&imported).unwrap()["imported"], true);

        let existing = c
            .contact_save_form(None, &json!({"name":"Existing person"}), None, false)
            .unwrap();
        assert_eq!(c.contact_show(&existing).unwrap()["imported"], false);
        c.contact_import_form(Some(&existing), &json!({"phone":"+12025550102"}), None)
            .unwrap();
        c.contact_save_form(
            Some(&existing),
            &json!({"notes":"Private edit"}),
            None,
            false,
        )
        .unwrap();
        assert_eq!(c.contact_show(&existing).unwrap()["phone"], "+12025550102");
        assert_eq!(c.contact_show(&existing).unwrap()["imported"], true);
        assert_eq!(c.contact_show(&existing).unwrap()["notes"], "Private edit");
        let pending = c.contacts()["pending"].to_string();
        assert!(!pending.contains("+1202555010"));
        assert!(!pending.contains("Private edit"));
        assert_eq!(c.contacts_pending(), 1);
    }

    #[test]
    fn encrypted_journal_roundtrip_preserves_device_and_ratchets() {
        let mut c = unlocked();
        c.state["groups"]["retained"] = json!({"sensitive":"sending state"});
        c.state["history"]["retained"] = json!([{"body":{"text":"secret phrase"}}]);
        let record = c.encrypted_record().unwrap();
        let serialized = serde_json::to_string(&record).unwrap();
        assert!(!serialized.contains("secret phrase"));
        assert!(!serialized.contains("sending state"));
        assert!(!serialized.contains("sufficiently long password"));
        let restored =
            Client::from_record(&record, "sufficiently long password", Mock::default()).unwrap();
        assert_eq!(restored.device_id, c.device_id);
        assert_eq!(restored.state, c.state);
        assert_eq!(restored.master, c.master);
        assert!(Client::from_record(&record, "different long password", Mock::default()).is_err());
        let mut tampered = record;
        tampered["device_id"] = json!(uid());
        assert!(
            Client::from_record(&tampered, "sufficiently long password", Mock::default()).is_err()
        );
    }
    #[test]
    fn encrypted_chat_pages_reopen_and_verify_only_referenced_pages_on_read() {
        let mut c = unlocked();
        c.state["receipts_read"]["long"] = json!(120);
        c.state["history"]["long"] = Value::Array(
            (1..=201)
                .map(|id| {
                    json!({"id":id.to_string(),
            "sequence":id,"sender_id":"peer","body":{"text":format!("private line {id}")}})
                })
                .collect(),
        );
        let record = c.encrypted_record().unwrap();
        assert_eq!(record["v"], 3);
        assert_eq!(record["pages"].as_array().unwrap().len(), 6);
        assert!(!record.to_string().contains("private line"));
        let full = Client::restore(&record, None, Some(&c.master), Mock::default()).unwrap();
        assert_eq!(full.state, c.state);
        let mut header = record.clone();
        let pages = header.as_object_mut().unwrap().remove("pages").unwrap();
        header["detached_pages"] = json!(true);
        assert!(Client::restore(&header, None, Some(&c.master), Mock::default()).is_err());
        let mut sparse = Client::restore_chat_reader(&header, &c.master, Mock::default()).unwrap();
        let latest = json!({"limit":1});
        assert_eq!(
            sparse.chat_page("long", &latest).unwrap_err().to_string(),
            "chat_journal_page_needed:5"
        );
        sparse.supply_chat_page(5, &pages[5]).unwrap();
        assert_eq!(
            sparse.chat_page("long", &latest).unwrap()[0]["sequence"],
            201
        );
        let mut corrupted = record;
        corrupted["pages"].as_array_mut().unwrap().swap(0, 1);
        assert!(Client::restore(&corrupted, None, Some(&c.master), Mock::default()).is_err());
        let mut reader =
            Client::restore_chat_reader(&corrupted, &c.master, Mock::default()).unwrap();
        assert_eq!(reader.state["history"]["long"], json!([]));
        assert_eq!(
            reader.chat_page("long", &json!({"limit":40})).unwrap()[0]["sequence"],
            162
        );
        assert_eq!(
            reader
                .chat_page("long", &json!({"limit":1,"unreadAfter":120}))
                .unwrap()[0]["sequence"],
            121
        );
        assert_eq!(
            reader
                .chat_page("long", &json!({"limit":1,"unreadFromDevice":true}))
                .unwrap()[0]["sequence"],
            121
        );
        assert!(reader
            .chat_page("long", &json!({"limit":1,"around":"10"}))
            .is_err());
        assert!(reader.encrypted_record().is_err());
    }

    #[test]
    fn detached_chat_projection_releases_ciphertext_after_distant_controls_and_validation_errors() {
        let mut c = unlocked();
        c.state["history"]["long"] = Value::Array(
            (1..=281)
                .map(|id| {
                    let body = if id > 1 && id % 40 == 1 {
                        json!({"control":{"kind":"pin","message":"1","pinned":true}})
                    } else {
                        json!({"text":"test message"})
                    };
                    json!({"id":id.to_string(),"sequence":id,"sender_id":"peer","body":body})
                })
                .collect(),
        );
        let record = c.encrypted_record().unwrap();
        let mut header = record.clone();
        let pages = header.as_object_mut().unwrap().remove("pages").unwrap();
        header["detached_pages"] = json!(true);
        let mut reader = Client::restore_chat_reader(&header, &c.master, Mock::default()).unwrap();
        let query = json!({"limit":1,"around":"1"});
        // Eight distinct slots must remain available until the single result is complete.
        for slot in 0..8 {
            assert_eq!(
                reader.chat_page("long", &query).unwrap_err().to_string(),
                format!("chat_journal_page_needed:{slot}")
            );
            reader.supply_chat_page(slot, &pages[slot]).unwrap();
        }
        assert_eq!(reader.chat_page("long", &query).unwrap()[0]["id"], "1");
        // A decoded recent page remains warm. The evicted oldest slot must come from disk.
        assert_eq!(
            reader
                .chat_page("long", &json!({"limit":1,"around":"280"}))
                .unwrap()[0]["id"],
            "280"
        );
        assert_eq!(
            reader.chat_page("long", &query).unwrap_err().to_string(),
            "chat_journal_page_needed:0"
        );
        reader.supply_chat_page(0, &pages[1]).unwrap();
        assert!(reader.chat_page("long", &query).is_err());
        // A rejected envelope must not poison replacement with the correct one.
        reader.supply_chat_page(0, &pages[0]).unwrap();
        assert_eq!(
            reader.chat_page("long", &query).unwrap_err().to_string(),
            "chat_journal_page_needed:1"
        );
        let mut inline = Client::restore_chat_reader(&record, &c.master, Mock::default()).unwrap();
        for _ in 0..2 {
            assert_eq!(inline.chat_page("long", &query).unwrap()[0]["id"], "1");
        }
    }

    #[test]
    fn journal_larger_than_the_json_api_limit_roundtrips() {
        let mut c = unlocked();
        // Thousands of contacts make a journal of many MiB (the request API stops at 8 MiB).
        c.state["contacts"] = json!({"big": "x".repeat(12 * 1024 * 1024)});
        let record = c.encrypted_record().unwrap();
        let restored =
            Client::from_record(&record, "sufficiently long password", Mock::default()).unwrap();
        assert_eq!(restored.state, c.state);
    }
    #[test]
    fn journal_past_the_open_cap_is_written_in_parts_and_reopens() {
        let mut c = unlocked();
        // Device-owned history: more than one envelope's 96 MiB once sealed and encoded.
        c.state["history"]["long"] = json!("h".repeat(80 * 1024 * 1024));
        let record = c.encrypted_record().unwrap();
        assert_eq!(record["v"], 2);
        let parts = record["envelopes"].as_array().unwrap().len();
        assert_eq!(parts, 3);
        let restored =
            Client::from_record(&record, "sufficiently long password", Mock::default()).unwrap();
        assert_eq!(restored.state, c.state);
        // Reordered, dropped or mixed parts don't open.
        let mut swapped = record.clone();
        swapped["envelopes"].as_array_mut().unwrap().swap(0, 1);
        assert!(
            Client::from_record(&swapped, "sufficiently long password", Mock::default()).is_err()
        );
        let mut dropped = record.clone();
        dropped["envelopes"].as_array_mut().unwrap().pop();
        assert!(
            Client::from_record(&dropped, "sufficiently long password", Mock::default()).is_err()
        );
        let other = c.encrypted_record().unwrap();
        let mut mixed = record.clone();
        mixed["envelopes"][1] = other["envelopes"][1].clone();
        assert!(
            Client::from_record(&mixed, "sufficiently long password", Mock::default()).is_err()
        );
        // A small journal stays v1, readable by older versions.
        c.state["history"]["long"] = json!("short");
        assert_eq!(c.encrypted_record().unwrap()["v"], 1);
    }
    #[test]
    fn a_journal_past_the_ceiling_is_refused_before_anything_is_written() {
        let mut c = unlocked();
        c.state["history"]["huge"] = json!("h".repeat(JOURNAL_MAX_BYTES));
        let refused = c.encrypted_record().unwrap_err().to_string();
        assert!(refused.contains("journal_too_large"), "{refused}");
    }
    #[test]
    fn idle_chat_poll_keeps_its_page_revision_and_commits_membership_after_a_failed_fetch() {
        struct EmptyChat {
            joined: &'static str,
            offline: bool,
        }
        impl Transport for EmptyChat {
            fn request(&mut self, request: Request) -> Result<Response> {
                let body = if request.path == "/chats/chat" {
                    json!({"kind":"group", "joined_at":self.joined})
                } else {
                    ensure!(!self.offline, "offline");
                    json!({"messages":[], "next_cursor":0, "has_more":false})
                };
                Ok(Response::json(200, body))
            }
        }
        let transport = EmptyChat {
            joined: "first",
            offline: false,
        };
        let device = unlocked();
        let mut client = Client::restore(
            &device.encrypted_record().unwrap(),
            None,
            Some(&device.master),
            transport,
        )
        .unwrap();
        let saves = Arc::new(Mutex::new(Vec::new()));
        client.journal = Some(Box::new(RecordingJournal(saves.clone())));
        client.sync_chat_pages("chat", true).unwrap();
        client.sync_chat_pages("chat", true).unwrap();
        assert_eq!(saves.lock().unwrap().len(), 1);
        client.transport.joined = "second";
        client.transport.offline = true;
        assert!(client.sync_chat_pages("chat", true).is_err());
        client.transport.offline = false;
        client.sync_chat_pages("chat", true).unwrap();
        client.sync_chat_pages("chat", true).unwrap();
        assert_eq!(saves.lock().unwrap().len(), 2);
    }

    #[test]
    fn outbox_is_durable_before_send_and_retries_the_same_ciphertext() {
        let mut c = unlocked();
        c.transport.fail = true;
        let records = Arc::new(Mutex::new(vec![]));
        c.journal = Some(Box::new(RecordingJournal(records.clone())));
        let packet = c
            .chat_message(
                "chat",
                "welcome",
                &json!("accepted ciphertext"),
                None,
                None,
                Some("peer"),
                Some("device"),
            )
            .unwrap();
        assert!(c
            .publish_transition(
                "chat",
                json!({"expected_sequence":0,"packet":packet}),
                json!({"ratchet":"after"}),
                None,
                None
            )
            .is_err());
        assert_eq!(records.lock().unwrap().len(), 1);
        let record = records.lock().unwrap()[0].clone();
        let mut restored =
            Client::from_record(&record, "sufficiently long password", Mock::default()).unwrap();
        let pending = restored.state["outbox"]["request"].clone();
        assert_eq!(
            pending,
            c.transport.requests.lock().unwrap()[0]
                .json
                .clone()
                .unwrap()
        );
        restored.retry_outbox().unwrap();
        assert_eq!(
            restored.transport.requests.lock().unwrap()[0]
                .json
                .as_ref()
                .unwrap(),
            &pending
        );
        assert!(restored.state["outbox"].is_null());
        assert_eq!(restored.state["groups"]["chat"], json!({"ratchet":"after"}));
    }
    #[test]
    fn cancelled_send_stays_out_of_the_durable_queue() {
        let mut c = unlocked();
        c.transport.fail = true;
        let records = Arc::new(Mutex::new(vec![]));
        c.journal = Some(Box::new(RecordingJournal(records.clone())));
        let packet = c
            .chat_message(
                "chat",
                "application",
                &json!("encrypted"),
                None,
                None,
                None,
                None,
            )
            .unwrap();
        let id = packet["message"]["message_id"].as_str().unwrap().to_owned();
        assert!(c
            .publish_transition(
                "chat",
                json!({"packet":packet}),
                json!({"ratchet":"after"}),
                None,
                Some(json!({"text":"draft"}))
            )
            .is_err());
        assert!(c.cancel_chat_send("other", &id).unwrap());
        assert_eq!(
            c.state["outbox"]["request"]["packet"]["message"]["message_id"],
            id
        );
        assert!(c.cancel_chat_send("chat", &id).unwrap());
        let record = records.lock().unwrap().last().unwrap().clone();
        let mut restored =
            Client::from_record(&record, "sufficiently long password", Mock::default()).unwrap();
        assert!(restored.retry_outbox().unwrap().is_null());
        assert!(restored.transport.requests.lock().unwrap().is_empty());
        assert_eq!(restored.state["groups"]["chat"], json!({"ratchet":"after"}));
    }

    #[test]
    fn persistence_failure_prevents_use_of_mutated_live_state() {
        let mut c = unlocked();
        c.journal = Some(Box::new(FailedJournal));
        let packet = c
            .chat_message(
                "chat",
                "welcome",
                &json!("ciphertext"),
                None,
                None,
                None,
                None,
            )
            .unwrap();
        assert!(c
            .publish_transition(
                "chat",
                json!({"packet":packet}),
                json!({"ratchet":"after"}),
                None,
                None
            )
            .is_err());
        assert!(c.transport.requests.lock().unwrap().is_empty());
        assert_eq!(
            c.retry_outbox().unwrap_err().to_string(),
            "journal_write_failed_reload_required"
        );
        assert!(c.encrypted_record().is_err());
        assert!(c.get("/me").is_err());
    }
    #[test]
    fn identity_pin_rejects_substitution() {
        let mut c = unlocked();
        let person = c.account.clone();
        c.pin(&person).unwrap();
        let mut changed = person;
        changed["receiving_public_key"] = json!("attacker key");
        assert_eq!(c.pin(&changed).unwrap_err().to_string(), "identity_changed");
    }
    #[test]
    fn remote_http_is_rejected() {
        assert!(Client::new("http://example.com", Mock::default()).is_err());
        assert!(Client::new("https://example.com", Mock::default()).is_ok());
        assert!(Client::new("ftp://localhost", Mock::default()).is_err());
    }
    #[test]
    fn both_mls_adapters_exchange_messages_in_process() {
        let mut c = Client::new("http://localhost", Mock::default()).unwrap();
        for adapter in ["openmls", "mls-rs"] {
            c.adapter = adapter.into();
            let alice = c
                .mls("new", None, json!({"identity":"alice:device"}))
                .unwrap();
            let bob = c
                .mls("new", None, json!({"identity":"bob:device"}))
                .unwrap();
            let group = c
                .mls(
                    "create",
                    Some(&alice["state"]),
                    json!({"group_id":"test-chat"}),
                )
                .unwrap();
            let added = c
                .mls(
                    "add",
                    Some(&group["state"]),
                    json!({"key_package":bob["key_package"]}),
                )
                .unwrap();
            let joined = c
                .mls(
                    "join",
                    Some(&bob["state"]),
                    json!({"message":added["welcome"],"group_id":"test-chat"}),
                )
                .unwrap();
            let sent = c
                .mls(
                    "send",
                    Some(&added["state"]),
                    json!({"plaintext":encoded(b"private message")}),
                )
                .unwrap();
            let received = c
                .mls(
                    "receive",
                    Some(&joined["state"]),
                    json!({"message":sent["message"]}),
                )
                .unwrap();
            assert_eq!(decoded(&received["plaintext"]).unwrap(), b"private message");
        }
    }
}
