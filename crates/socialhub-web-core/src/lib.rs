//! The shared client core for the browser. It runs in a dedicated Web Worker
//! (`frontend/src/lib/backend/core.worker.ts`), so the core's synchronous `Transport` is a
//! synchronous `XMLHttpRequest` (allowed in workers) and the UI thread never blocks.
//!
//! Durability: the core writes its encrypted journal record through [`BufferJournal`]; the
//! worker commits that record to IndexedDB before it answers the call, so the UI only sees an
//! operation as done once it is durable ("commit before reply"). One tab holds the device
//! (Web Lock in the worker), matching the native exclusive writer lease.
//!
//! The boundary is one JSON call: `call(op, args, bytes)`. Ops are listed in [`Session::call`]
//! and typed on the TypeScript side in `frontend/src/lib/backend/types.ts`.
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Value};
use socialhub_client_core::{pairing::Pairing, Client, Journal, Transport};
use std::{
    cell::RefCell,
    collections::{BTreeMap, BTreeSet},
    rc::Rc,
};

/// Photos and videos leave the device without metadata (location, camera, dates, profiles); with
/// `ai` they carry the one AI marker (docs/specs/posting.md "Media metadata"). Runs before
/// anything is encrypted, so the stored bytes, every viewer's copy and the author's download
/// are the same.
#[cfg(not(target_os = "watchos"))]
pub use socialhub_media_meta::provenance::declared_ai;

fn clean_media(data: &[u8], ai: bool) -> Result<Vec<u8>> {
    socialhub_client_core::media_meta::clean(data, ai).map_err(|e| anyhow::anyhow!(e.0))
}
/// A group photo's thumbnail (base64 `thumb`). Group photos are used as given, like the private
/// profile media: the apps re-encode them from pixels (no metadata), checked them for nudity on
/// the device and may have attested exactly these bytes (`evidence`), so nothing may change them.
fn group_photo_thumb(args: &Value) -> Result<Option<Vec<u8>>> {
    match args["thumb"].as_str() {
        Some(_) => Ok(Some(socialhub_client_core::decoded(&args["thumb"])?)),
        None => Ok(None),
    }
}
/// Sticker parts: pictures are cleaned; WebM animations lose their title, tags and
/// attachments in place; Telegram's TGS animations (gzip-compressed Lottie) pass as they are.
fn clean_sticker(data: Vec<u8>) -> Result<Vec<u8>> {
    use socialhub_client_core::media_meta::{kind, Kind};
    match kind(&data) {
        Some(Kind::Jpeg | Kind::Png | Kind::Webp | Kind::Gif) => clean_media(&data, false),
        _ if data.starts_with(&[0x1A, 0x45, 0xDF, 0xA3]) => {
            Ok(socialhub_client_core::media_meta::clean_file(&data).bytes)
        }
        _ => Ok(data),
    }
}

#[cfg(target_arch = "wasm32")]
mod bindings;

/// Holds the latest encrypted record until the worker has committed it.
#[derive(Clone, Default)]
pub struct BufferJournal(pub Rc<RefCell<Option<Value>>>);
impl Journal for BufferJournal {
    fn save(&mut self, record: &Value) -> Result<()> {
        *self.0.borrow_mut() = Some(record.clone());
        Ok(())
    }
}

pub struct Session<T: Transport + Clone> {
    api_url: String,
    transport: T,
    clock: fn() -> u64,
    client: Client<T>,
    signed_in: bool,
    chat_reader: Option<Box<Session<T>>>,
    pairing: Option<Pairing>,
    /// Key material released for an emailed code, kept so a mistyped password can be retried
    /// without a new code: `(email, verification_id, material)`.
    material: Option<(String, String, Value)>,
    journal: BufferJournal,
    /// Device platform for guest registration: "web" (browser) or "non_attested" (native apps
    /// until App Attest is verified by the server).
    platform: &'static str,
    /// Uploaded media waiting for its post, by handle. Manifests hold the file keys and stay in
    /// the core; the UI only sees handles.
    pending_media: BTreeMap<String, Value>,
    /// Plaintext of media still uploading in steps (`media_begin` → `media_upload_part`).
    pending_bytes: BTreeMap<String, Vec<u8>>,
    /// Handles of post media that carry the AI marker (`media_begin` with `ai: true`): their
    /// variants get it too.
    ai_media: BTreeSet<String>,
    /// Media manifests of posts opened on this device, by post id (the UI asks by index).
    post_media: BTreeMap<String, Vec<Value>>,
    /// Posts opened by share link on this device: post id → link token (their media come from
    /// the link's route; the content key stays in the core like every other key).
    shared_links: BTreeMap<String, String>,
    /// Sizes of an own-device refill collected until its `full` size arrives
    /// (`(to_device@chat/message/index, part)` → plaintext).
    refill_parts: BTreeMap<(String, String), Vec<u8>>,
    /// What this installation is for the device list (`web`, `iphone`, `ipad`, `mac`,
    /// `watch`): set on every client this session makes (docs/specs/account-security.md).
    device_platform: String,
    /// The app's UI language (`language` op): sent by every client this session makes.
    language: String,
    /// This account's synced drafts as last listed (`post_drafts`), manifests included; they
    /// stay in the core. Used to open a draft and to find exact media to reuse.
    drafts: Value,
    /// Handles of media that came from a stored draft (opened or reused): a post may already
    /// use their objects, so posting checks before using them as they are.
    draft_media: BTreeSet<String>,
    /// Object ids whose key went to the server (the public upload-time check, or a public draft
    /// opened from its record): a post that is not public gets a copy under fresh keys.
    disclosed_media: BTreeSet<String>,
}

/// A draft as the UI sees it: the record's fields with each media manifest replaced by a
/// handle (`handles`: object id of the item's file → handle) or dropped.
fn draft_view(draft: &Value, handles: &BTreeMap<String, String>) -> Value {
    let mut view = draft.clone();
    let strip = |item: &mut Value| {
        let object = item["manifest"]["object_id"]
            .as_str()
            .unwrap_or_default()
            .to_owned();
        if let Some(o) = item.as_object_mut() {
            o.remove("manifest");
            o.remove("disclosed");
            if let Some(h) = handles.get(&object) {
                o.insert("handle".into(), json!(h));
            }
        }
    };
    for item in view["media"].as_array_mut().into_iter().flatten() {
        strip(item);
    }
    if view["audio"].is_object() {
        strip(&mut view["audio"]);
    }
    view
}

/// Replace the manifests (with keys) of every post in a page by plain descriptors and keep
/// the manifests in `store`.
fn strip_media(store: &mut BTreeMap<String, Vec<Value>>, page: &mut Value) {
    for group in ["posts", "pinned_posts"] {
        for post in page
            .get_mut(group)
            .and_then(Value::as_array_mut)
            .into_iter()
            .flatten()
        {
            let Some(media) = post["media"].as_array().cloned() else {
                continue;
            };
            let id = post["id"].as_str().unwrap_or("").to_owned();
            post["media"] = json!(media
                .iter()
                .enumerate()
                .map(|(i, m)| {
                    let mut descriptor = json!({"index":i,"mime":m["mime"],"size":m["size"],"preview":!m["preview"].is_null(),"feed":!m["feed"].is_null(),"poster":!m["poster"].is_null(),"document": document_descriptor(m)});
                    if m["mime"] == "audio/wav" {
                        descriptor["duration"] = json!(m["duration_ms"].as_u64().map(|ms| ms as f64 / 1_000.0));
                        descriptor["transcript"] = socialhub_client_core::media::post_audio_display_transcript(m);
                    }
                    descriptor
                })
                .collect::<Vec<_>>());
            if let Some(body) = post.get_mut("body") {
                body["media"] = Value::Null;
            }
            // Events and projects: the manifests (with keys) stay in the core here as well.
            if let Some(item) = post.get_mut("item").filter(|i| i.is_object()) {
                item.as_object_mut().map(|o| o.remove("media"));
            }
            store.insert(id, media);
        }
    }
}

fn document_descriptor(manifest: &Value) -> Value {
    let document = &manifest["document"];
    if document.is_null() {
        return Value::Null;
    }
    json!({"filename":document["filename"],"size":document["size"],"mime":document["mime"],"pages":document["pages"]})
}

fn text_of(v: &Value) -> Result<String> {
    Ok(v.as_str().context("not_signed_in")?.to_owned())
}
fn arg<'a>(args: &'a Value, key: &str) -> Result<&'a str> {
    args[key].as_str().with_context(|| format!("missing_{key}"))
}
/// The strings of a JSON array (other values skipped).
fn strings(values: &[Value]) -> Vec<String> {
    values
        .iter()
        .filter_map(|v| v.as_str().map(str::to_owned))
        .collect()
}
/// `{chat, message, index}` of one media item.
fn media_item_args(args: &Value) -> Result<(String, String, usize)> {
    Ok((
        arg(args, "chat")?.to_owned(),
        arg(args, "message")?.to_owned(),
        args["index"].as_u64().context("missing_index")? as usize,
    ))
}
/// `{have: [...]}` item keys a platform already stores.
fn have_args(args: &Value) -> BTreeSet<String> {
    args["have"]
        .as_array()
        .map(|v| strings(v).into_iter().collect())
        .unwrap_or_default()
}
fn opt<'a>(args: &'a Value, key: &str) -> Option<&'a str> {
    args[key].as_str().filter(|s| !s.is_empty())
}

impl<T: Transport + Clone> Session<T> {
    pub fn new(api_url: &str, transport: T, clock: fn() -> u64) -> Result<Self> {
        let mut client = Client::new(api_url, transport.clone())?;
        client.wall_clock = clock;
        client.device_platform = "web".into();
        Ok(Self {
            api_url: api_url.into(),
            transport,
            clock,
            client,
            signed_in: false,
            chat_reader: None,
            pairing: None,
            material: None,
            journal: BufferJournal::default(),
            platform: "web",
            pending_media: BTreeMap::new(),
            pending_bytes: BTreeMap::new(),
            ai_media: BTreeSet::new(),
            post_media: BTreeMap::new(),
            shared_links: BTreeMap::new(),
            refill_parts: BTreeMap::new(),
            device_platform: "web".into(),
            language: String::new(),
            drafts: json!([]),
            draft_media: BTreeSet::new(),
            disclosed_media: BTreeSet::new(),
        })
    }
    /// The platform guests register with (see `platform`).
    pub fn with_platform(mut self, platform: &'static str) -> Self {
        self.platform = platform;
        self
    }
    /// Reopen this device from its journal record with the unwrapped master key.
    pub fn restore(&mut self, record: &Value, master: &Value) -> Result<Value> {
        ensure!(
            record["api_url"] == json!(self.api_url),
            "journal_for_other_server"
        );
        let mut client = Client::restore(record, None, Some(master), self.transport.clone())?;
        client.wall_clock = self.clock;
        client.device_platform = self.device_platform.clone();
        client.language = self.language.clone();
        client.journal = Some(Box::new(self.journal.clone()));
        self.client = client;
        self.signed_in = true;
        // The QR key exists before Share is opened (made here, no network; registered later).
        let _ = self.client.qr_key_prepare();
        Ok(self.status())
    }
    /// The encrypted record the core asked to persist since the last take, if any.
    pub fn take_journal(&self) -> Option<Value> {
        self.journal.0.borrow_mut().take()
    }
    /// The master key, so the worker can wrap it under its non-extractable device key.
    pub fn master(&self) -> Value {
        self.client.master.clone()
    }
    fn status(&self) -> Value {
        let c = &self.client;
        json!({"signed_in":self.signed_in,"anonymous":c.is_anonymous(),"guest_online":c.is_anonymous() && !c.token.is_null(),"account":if self.signed_in {c.account.clone()} else {Value::Null},
            "email":if self.signed_in {c.email.clone()} else {Value::Null},"device_id":c.device_id})
    }
    fn prepare_guest(&mut self) -> Result<()> {
        if !self.signed_in {
            self.client.journal = Some(Box::new(self.journal.clone()));
            let password = format!(
                "{}{}",
                socialhub_client_core::uid(),
                socialhub_client_core::uid()
            );
            self.client.prepare_anonymous(&password)?;
            self.signed_in = true;
        }
        Ok(())
    }
    fn online_guest(&mut self) -> Result<()> {
        self.prepare_guest()?;
        if self.client.is_anonymous() && self.client.token.is_null() {
            self.client.register_anonymous(self.platform)?;
            // Make the QR key and register it while online.
            let _ = self.client.qr_key_ensure();
        }
        Ok(())
    }
    fn fresh(&mut self) -> Result<()> {
        ensure!(!self.client.is_anonymous(), "guest_data_requires_signup");
        let mut client = Client::new(&self.api_url, self.transport.clone())?;
        client.wall_clock = self.clock;
        client.device_platform = self.device_platform.clone();
        client.language = self.language.clone();
        self.client = client;
        self.signed_in = false;
        self.pairing = None;
        self.drafts = json!([]);
        self.draft_media.clear();
        self.disclosed_media.clear();
        Ok(())
    }
    /// After signup/login/pairing: attach the journal, publish this device, restore contacts.
    fn finish_device(&mut self) -> Result<Value> {
        self.client.journal = Some(Box::new(self.journal.clone()));
        self.signed_in = true;
        self.client.publish_device()?;
        self.client.persist()?;
        // A new device restores the whole contact book right away (as the CLI does).
        self.client.sync_contacts()?;
        // The private profile image lives in the owner's encrypted record, the private name and
        // profile key in the private profile (Marco's paired watch showed the username and an
        // initial, and its QR code needs the key).
        let _ = self.client.restore_profile_image();
        let _ = self.client.sync_private_profile(true);
        // This device's own QR key, registered now while it is online (a paired watch gets it
        // during pairing, so it can show its code without the phone: docs/specs/offline-qr.md).
        let _ = self.client.qr_key_ensure();
        self.client.persist()?;
        Ok(self.status())
    }
    fn signed_in(&self) -> Result<()> {
        ensure!(self.signed_in, "signed_out");
        Ok(())
    }
    /// Signed in: like `authed`; otherwise on this device's client (lockdown before sign-in).
    fn local_or_authed<R>(&mut self, f: impl Fn(&mut Client<T>) -> Result<R>) -> Result<R> {
        if self.signed_in {
            self.authed(f)
        } else {
            f(&mut self.client)
        }
    }
    /// Retry once with a refreshed session when the server token expired.
    fn authed<R>(&mut self, f: impl Fn(&mut Client<T>) -> Result<R>) -> Result<R> {
        self.signed_in()?;
        let result = match f(&mut self.client) {
            Err(e) if e.to_string().starts_with("401:") => self
                .client
                .refresh_session()
                .and_then(|_| self.client.persist())
                .and_then(|_| f(&mut self.client)),
            r => r,
        };
        // This identity was deleted (here or on another device): forget it. The platform sees
        // `account_deleted` and wipes its own storage.
        // This device was signed out remotely (or can't renew without a strong sign-in): the
        // same, the platform clears it and shows sign-in.
        if let Err(e) = &result {
            if socialhub_client_core::privacy::is_account_deleted(e)
                || socialhub_client_core::account_security::is_device_signed_out(e)
            {
                let _ = self.fresh();
            }
        }
        result
    }

    /// Native-only share transfer support. The extension gets short-lived session credentials,
    /// never the MLS state or its journal key.
    #[cfg(all(not(target_arch = "wasm32"), not(target_os = "watchos")))]
    pub fn share_upload_identity(&mut self, args: &Value) -> Result<Value> {
        let ids = args["chats"].as_array().context("missing_share_chats")?;
        self.authed(|client| client.share_upload_identity(ids))
    }

    /// The app is the only sender. Import the extension's sealed upload descriptors, finish
    /// any missing chunks under the live credentials, and use the normal chat send operation.
    #[cfg(all(not(target_arch = "wasm32"), not(target_os = "watchos")))]
    pub fn send_staged_share(&mut self, args: &Value) -> Result<Value> {
        let chat = arg(args, "id")?;
        let directory = std::path::Path::new(arg(args, "directory")?);
        let files = args["files"].as_array().context("missing_share_files")?;
        ensure!(
            !files.is_empty() && files.len() <= 10,
            "invalid_share_files"
        );
        let mut entries = Vec::new();
        for file in files {
            let manifest = &file["manifest"];
            ensure!(manifest["conversation_id"] == chat, "invalid_media_scope");
            let filename = arg(file, "filename")?;
            self.authed(|c| c.finish_share_file(manifest, directory))?;
            entries.push(json!({"kind":"file","filename":filename,"mime":file["mime"],"size":manifest["size"],"pages":file["pages"],"file":manifest}));
        }
        let text = args["text"].as_str().unwrap_or_default();
        let id = args["message_id"].as_str().context("missing_message_id")?;
        let sent = self.authed(|c| {
            c.set_next_message_id(Some(id))?;
            c.send_chat_media_options(chat, text, entries.clone(), None, None)
        });
        let _ = self.client.set_next_message_id(None);
        sent
    }

    pub fn call(&mut self, op: &str, args: &Value, bytes: Option<&[u8]>) -> Result<Value> {
        if op == "chat_reader_restore" {
            let record = &args["record"];
            ensure!(
                !self.signed_in && record["api_url"] == self.api_url,
                "invalid_chat_reader"
            );
            let mut reader = Self::new(&self.api_url, self.transport.clone(), self.clock)?;
            reader.client =
                Client::restore_chat_reader(record, &args["master"], self.transport.clone())?;
            reader.client.wall_clock = self.clock;
            reader.signed_in = true;
            let status = reader.status();
            self.chat_reader = Some(Box::new(reader));
            return Ok(status);
        }
        if let Some(reader) = self.chat_reader.as_mut() {
            if op == "chat_reader_supply" {
                let slot = usize::try_from(args["slot"].as_u64().context("missing_slot")?)?;
                reader.client.supply_chat_page(slot, &args["envelope"])?;
                return Ok(Value::Null);
            }
            ensure!(
                op == "chat_messages" && args["local"] == true && args["limit"].is_u64(),
                "read_only_chat_journal"
            );
            return reader.call(op, args, None);
        }
        Ok(match op {
            "status" => self.status(),
            "diagnostic_report" => self.client.submit_diagnostic_report(args)?,
            // `{"name"}`: a guest's private name (how they introduce themselves), stored in the
            // end-to-end encrypted private profile; guests have no username (30 Nov 2026).
            // `{"username"}` is still accepted from clients that predate that.
            "guest_start" => {
                self.prepare_guest()?;
                if let Some(name) = opt(args, "name") {
                    self.client.set_private_name(name)?;
                }
                if let Some(name) = opt(args, "username") {
                    self.client.set_profile_username(name)?;
                }
                self.status()
            }
            // The name peers see (end-to-end encrypted peer cards).
            // `{"username","shared":{…},"shared_version","shared_published","shared_loaded","home_address"}`; the
            // shared fields form the end-to-end encrypted private profile
            // (docs/specs/private-profile.md). `home_address` is `{"address","visibility"}` as
            // from the `home_address` op; it is not a shared field (`shared.home_address` mirrors
            // the address, stored form, for apps written before 7 Dec 2026).
            "profile" => {
                self.signed_in()?;
                // The private name and key come from the account's encrypted record: a newly
                // paired device (a watch) has them only after this (at most once a minute).
                if !self.client.token.is_null()
                    && self.authed(|c| c.sync_private_profile(false)).is_ok()
                {
                    let _ = self.client.persist();
                }
                // The home address record too (at most once a minute; another device may
                // have changed it): `home_address` below.
                if !self.client.token.is_null()
                    && self
                        .authed(|c| {
                            c.refresh_home_card(socialhub_client_core::home_address::SYNC_INTERVAL_MS)
                        })
                        .is_ok()
                {
                    let _ = self.client.persist();
                }
                let mut profile = self.client.profile();
                let private = self.client.private_profile_view();
                for (k, v) in private.as_object().into_iter().flatten() {
                    profile[k] = v.clone();
                }
                profile
            }
            "profile_shared_set" => {
                self.signed_in()?;
                let shared = args["shared"].clone();
                if self.client.token.is_null() {
                    self.client.set_private_profile(&shared)?;
                } else {
                    self.authed(|c| c.set_private_profile(&shared))?;
                }
                self.call("profile", &json!({}), None)?
            }
            "profile_private_filter_set" => {
                self.signed_in()?;
                let field = arg(args, "field")?;
                let value = &args["value"];
                if self.client.token.is_null() {
                    self.client.set_private_filter_field(field, value)?;
                } else {
                    self.authed(|c| c.set_private_filter_field(field, value))?;
                }
                self.call("profile", &json!({}), None)?
            }
            // Only the private interests (`{"interests":{ids,custom}|null}`). Same result as `profile`.
            "profile_private_interests_set" => {
                self.signed_in()?;
                let interests = &args["interests"];
                if self.client.token.is_null() {
                    self.client.set_private_interests(interests)?;
                } else {
                    self.authed(|c| c.set_private_interests(interests))?;
                }
                self.call("profile", &json!({}), None)?
            }
            // Where you are shown to people you've met (`{"location":{city,area?,country?,source,at?}|null}`;
            // names only, docs/specs/people-location.md). Same result as `profile`.
            "profile_location_set" => {
                self.signed_in()?;
                let location = &args["location"];
                if self.client.token.is_null() {
                    self.client.set_private_location(location)?;
                } else {
                    self.authed(|c| c.set_private_location(location))?;
                }
                self.call("profile", &json!({}), None)?
            }
            // The private name only (`{"name"}`, empty clears it), part of the encrypted private
            // profile; connections get it in their next peer card. Same result as `profile`.
            "profile_private_name_set" => {
                self.signed_in()?;
                let name = args["name"].as_str().unwrap_or("");
                if self.client.token.is_null() {
                    self.client.set_private_name(name)?;
                } else {
                    self.authed(|c| c.set_private_name(name))?;
                    let _ = self.authed(|c| c.sync_peer_cards());
                }
                self.call("profile", &json!({}), None)?
            }
            // The own home address and who sees it (docs/specs/private-profile.md, "Home address
            // and who sees it"): `{"address": place | null, "visibility": "close_friends" |
            // "met"}`, the place in display form (decimal `latitude`/`longitude`). Fetched
            // fresh from the account's encrypted record.
            "home_address" => {
                self.signed_in()?;
                if !self.client.token.is_null() {
                    self.authed(|c| c.sync_home_address())?;
                    self.client.persist()?;
                }
                self.client.home_address_view()
            }
            // `{"address": place | null, "visibility"?: "close_friends" (default) | "met"}`;
            // never public, never in the private profile or QR code. Connections allowed to see
            // it get it with their next peer card (sent right away). Same result as
            // `home_address`. Accounts only (`account_required` for a guest's address).
            "home_address_set" => {
                self.signed_in()?;
                let (address, visibility) = (args["address"].clone(), args["visibility"].clone());
                let view = self.authed(|c| c.set_home_address(&address, Some(&visibility)))?;
                if !self.client.token.is_null() {
                    let _ = self.authed(|c| c.sync_peer_cards());
                }
                view
            }
            // A new profile key: new QR codes carry it, active connections get it by card.
            "profile_key_rotate" => {
                let rotated = self.authed(|c| c.rotate_profile_key())?;
                let _ = self.authed(|c| c.sync_peer_cards());
                rotated
            }
            // After scanning `token#u=…&k=<key>`: `{"owner_id","version","shared":{…}}`.
            "private_profile_fetch" => {
                let (token, key) = (arg(args, "token")?, arg(args, "key")?);
                self.authed(|c| c.private_profile_fetch(token, key))?
            }
            "private_profile_refresh" => {
                let peer = arg(args, "peer_id")?;
                self.authed(|c| c.private_profile_refresh(peer))?
            }
            "profile_set" => {
                self.signed_in()?;
                let profile = self.client.set_profile_username(arg(args, "username")?)?;
                if !self.client.token.is_null() {
                    let _ = self.authed(|c| c.sync_peer_cards());
                }
                profile
            }
            // `{"names":{peer_id: username}, "private_names":{peer_id: name},
            // "mutuals":{peer_id: [account_id]}, "home_addresses":{peer_id: place}}`; private
            // names come from connections only, home addresses from the connections that let
            // this account see theirs (display form).
            "peer_cards_sync" => {
                let mut synced = self.authed(|c| c.sync_peer_cards())?;
                // Register or rotate the QR key when due (no request otherwise).
                let _ = self.authed(|c| c.qr_key_ensure());
                synced["private_names"] = self.client.peer_private_names();
                synced["home_addresses"] = self.client.peer_home_addresses();
                synced["meeting_places"] = self.client.peer_meeting_places();
                synced["birthdays"] = self.client.peer_birthdays();
                synced["event_marks"] = self.client.peer_event_marks();
                // Running space check-ins `{peer_id: {"s","u"}}`; the app shows only the ones at
                // spaces it saved (docs/specs/check-ins.md).
                synced["space_checkins"] = self.client.peer_space_checkins();
                synced["private_image_versions"] = self.client.peer_private_image_versions();
                synced
            }
            // Mutual connections from the cards received so far (no network).
            "mutual_connections" => {
                self.signed_in()?;
                self.client.mutual_connections()
            }
            "password_problem" => json!(socialhub_client_core::recovery::password_problem(arg(args, "password")?)),
            "username_check" => self.client.username_check(arg(args, "username")?)?,
            // Generated default avatar (docs/specs/generated-avatars.md): `{"key":<base64 signing
            // public key>}` or `{"person_id"}` for a person without a known key. No I/O.
            "generated_avatar" => {
                use socialhub_client_core::avatar;
                let key = match opt(args, "key") {
                    Some(_) => socialhub_client_core::decoded(&args["key"])?,
                    None => avatar::fallback_key(arg(args, "person_id")?),
                };
                let generated = avatar::generate(&key);
                let mut view = json!(generated);
                view["svg"] = json!(avatar::svg(&generated));
                view
            }
            "guest_connect" => {
                self.online_guest()?;
                self.authed(|c| c.publish_device())?;
                self.status()
            }
            // `{token, expires_at, refresh_in_ms, grace_seconds, profile_key}`: the QR text is
            // `token#u=<name>&k=<profile_key>`. A failure to publish the private profile never
            // blocks the code: `profile_key` is then null and `profile_error` says why.
            "connection_code" => self.authed(|c| c.connection_code_with_profile())?,
            // The QR made on this device, instantly and offline (docs/specs/offline-qr.md):
            // `{token, slot, expires_at, refresh_in_ms, clock_offset_ms, profile_key}`;
            // The key is made here when missing (no network) and registered later.
            "qr_code_local" => {
                let _ = self.client.qr_key_prepare();
                self.client
                    .qr_code_local(args["count"].as_u64().unwrap_or(8) as usize)?
            }
            // What the app keeps in memory to make codes outside this queue (`qr_codes` /
            // `sh_qr_codes`): key, fingerprint, clock offset and the QR's profile key.
            "qr_material" => {
                let _ = self.client.qr_key_prepare();
                self.client.qr_material_shown()?
            }
            // Register this device's QR key if missing or due for rotation (network).
            "qr_key_ensure" => self.authed(|c| c.qr_key_ensure())?,
            "meeting_place_share" => {
                let mut place = args["place"].clone();
                if let Some(fields) = place.as_object_mut() {
                    for (decimal, micro) in [("latitude", "lat_e6"), ("longitude", "lon_e6")] {
                        if let Some(coord) = fields.remove(decimal).and_then(|v| v.as_f64()) {
                            fields.insert(micro.into(), json!((coord * 1e6).round() as i64));
                        }
                    }
                }
                self.authed(|c| c.share_meeting_place(arg(args, "peer_id")?, place.clone()))?;
                json!({})
            }
            "connection_preview" if args["claimed"].is_object() => self.client.open_code_preview(
                arg(args, "token")?, args["key"].as_str(), &args["claimed"],
            )?,
            "connection_preview" => self.client.preview_connection_code(
                arg(args, "token")?, args["key"].as_str(),
            )?,
            "connection_redeem" => {
                let result = self.authed(|c| c.redeem_connection_code(
                    arg(args, "ticket")?, arg(args, "token")?, &args["peer"],
                ))?;
                // Only the new connection's card here (one round trip); the next card sync
                // grants this account's audience keys and republishes to everyone else (the
                // server accepted the scan; no `accept` runs on either device).
                if let Some(peer) = args["peer"]["id"].as_str() {
                    let _ = self.authed(|c| c.publish_new_connection_card(peer));
                }
                result
            }
            "connection_scan" => {
                let (request, peer) =
                    self.authed(|c| c.scan_connection_code_with_peer(arg(args, "token")?))?;
                self.publish_card(&peer["id"]);
                let peer_id = peer["id"].as_str().unwrap_or("");
                json!({"state":request["state"],"id":request["id"],"peer":{"id":peer["id"],"username":peer["username"],"card_name":self.client.peer_names()[peer_id],"private_name":self.client.peer_private_names()[peer_id]}})
            }
            // Account
            "email_code" => self
                .client
                .post_json("/auth/email/request", json!({"email":arg(args,"email")?}))?,
            "signup_prepare" => {
                if self.client.is_anonymous() {
                    if self.client.token.is_null() {
                        match self.online_guest() {
                            // No guest place left: `signup` uses this identity directly.
                            Err(e) if socialhub_client_core::anonymous::is_guests_full(&e) => {}
                            r => r?,
                        }
                    } else {
                        // Recover a previously committed upgrade before changing the stored wrapper.
                        self.client.refresh_anonymous()?;
                    }
                    if self.client.is_anonymous() {
                        self.client
                            .prepare_upgrade_password(arg(args, "password")?)?;
                    } else {
                        self.finish_device()?;
                    }
                }
                self.status()
            }
            "signup" => {
                let email = arg(args, "email")?;
                let username = arg(args, "username")?;
                let password = arg(args, "password")?;
                let verification_id = arg(args, "verification_id")?;
                let code = arg(args, "code")?;
                let contact_discovery = args["contact_discovery"].as_bool().unwrap_or(false);
                if self.client.is_anonymous() && self.client.token.is_null() {
                    ensure!(!self.client.bundle.is_null(), "guest_signup_not_prepared");
                    self.client.signup_unregistered(
                        email,
                        username,
                        verification_id,
                        code,
                        contact_discovery,
                    )?;
                } else if self.client.is_anonymous() {
                    if let Err(error) =
                        self.client
                            .upgrade_with_contact_discovery(email, username, verification_id, code, contact_discovery)
                    {
                        // If the request committed but the response was lost, the already
                        // persisted password wrapper lets this device recover the same master.
                        self.client
                            .refresh_anonymous()
                            .map_err(|_| anyhow::anyhow!("{error}"))?;
                        if self.client.is_anonymous() {
                            if !error.to_string().starts_with("401:") {
                                return Err(error);
                            }
                            self.client.upgrade_with_contact_discovery(
                                email,
                                username,
                                verification_id,
                                code,
                                contact_discovery,
                            )?;
                        }
                    }
                } else {
                    self.fresh()?;
                    self.client
                        .signup_with_contact_discovery(email, username, password, verification_id, code, contact_discovery)?;
                }
                self.finish_device()?
            }
            // A new device: `email_code` first, then the code releases the key material.
            "login" => {
                let (email, vid) = (
                    arg(args, "email")?.to_owned(),
                    arg(args, "verification_id")?.to_owned(),
                );
                let cached = self
                    .material
                    .take()
                    .filter(|(e, v, _)| *e == email && *v == vid);
                self.fresh()?;
                let material = match cached {
                    Some((_, _, m)) => m,
                    None => self
                        .client
                        .fetch_key_material(&email, &vid, arg(args, "code")?)?,
                };
                if let Err(e) =
                    self.client
                        .login_with_material(&email, &material, arg(args, "password")?)
                {
                    self.material = Some((email, vid, material));
                    return Err(e);
                }
                self.finish_device()?
            }
            "authenticator_login" => {
                let email = arg(args, "email")?.to_owned();
                let code = arg(args, "code")?.to_owned();
                let cached = self
                    .material
                    .take()
                    .filter(|(e, v, _)| *e == email && *v == code);
                self.fresh()?;
                let material = match cached {
                    Some((_, _, material)) => material,
                    None => self.client.fetch_authenticator_material(&email, &code)?,
                };
                if let Err(error) =
                    self.client
                        .login_with_material(&email, &material, arg(args, "password")?)
                {
                    self.material = Some((email, code, material));
                    return Err(error);
                }
                self.finish_device()?
            }
            // Email + password on a new device (docs/specs/login.md): `password_login` returns
            // the status when no second step is needed, else `{step}`; then
            // `password_login_code` with the emailed or authenticator code.
            "password_login" => {
                self.fresh()?;
                let result = self
                    .client
                    .password_login(arg(args, "email")?, arg(args, "password")?)?;
                if result["step"] == "done" {
                    self.finish_device()?
                } else {
                    json!({"step":result["step"]})
                }
            }
            "password_login_migrate" => {
                self.fresh()?;
                self.client.password_login_migrate(
                    arg(args, "email")?,
                    arg(args, "password")?,
                    arg(args, "method")?,
                )?
            }
            "password_login_code" => {
                self.client.password_login_code(arg(args, "code")?)?;
                self.finish_device()?
            }
            "password_login_resend" => self.client.password_login_resend()?,
            "second_factor_status" => self.authed(|c| c.second_factor_status())?,
            "second_factor_set" => {
                let method = arg(args, "method")?.to_owned();
                let password = args["password"].as_str().map(str::to_owned);
                self.authed(|c| c.second_factor_set(&method, password.as_deref()))?
            }
            "account_protection" => self.authed(|c| c.account_protection())?,
            // Forgotten password with the recovery key: a code to the address (sent only when
            // the account has a recovery key; same answer either way), then the key, a new
            // password and the code. Returns the status plus the new recovery key (shown once).
            "recover_email_code" => self.client.post_json(
                "/auth/recovery/email-code",
                json!({"email":arg(args,"email")?}),
            )?,
            "recover_authenticator" => {
                self.authed(|client| client.recover_with_authenticator(
                    arg(args,"verification_id")?, arg(args,"code")?, arg(args,"authenticator_code")?, arg(args,"password")?,
                ))?;
                self.status()
            }
            "recover_passkey_options" => self.client.reset_passkey_options(
                arg(args, "email")?, arg(args, "verification_id")?, arg(args, "code")?,
            )?,
            "recover_passkey_finish" => {
                let email = arg(args, "email")?.trim().to_lowercase();
                self.fresh()?;
                self.client.recover_with_passkey(
                    &email, arg(args, "challenge_id")?, &args["credential"],
                    arg(args, "prf")?, arg(args, "password")?,
                )?;
                self.finish_device()?
            }
            "recover" => {
                let email = arg(args, "email")?.trim().to_lowercase();
                self.fresh()?;
                let recovery_key = arg(args, "recovery_key")?;
                if socialhub_client_core::recovery::is_backup_code(recovery_key) {
                    self.client.recover_with_backup_code(
                        &email, arg(args, "verification_id")?, arg(args, "code")?,
                        recovery_key, arg(args, "password")?,
                    )?;
                    return self.finish_device();
                }
                let material = self.client.fetch_key_material(
                    &email,
                    arg(args, "verification_id")?,
                    arg(args, "code")?,
                )?;
                let result = self.client.recover_with_key(
                    &email,
                    &material,
                    arg(args, "recovery_key")?,
                    arg(args, "password")?,
                )?;
                let mut status = self.finish_device()?;
                status["recovery_key"] = result["recovery_key"].clone();
                status
            }
            "authenticator_status" => self.authed(|c| c.authenticator_status())?,
            "authenticator_start" => self.authed(|c| c.authenticator_start())?,
            "authenticator_confirm" => {
                self.authed(|c| c.authenticator_confirm(arg(args, "code")?))?
            }
            "passkey_login_options" => {
                self.fresh()?;
                self.client
                    .passkey_login_options(args["email"].as_str().unwrap_or(""))?
            }
            "passkey_login_discover" => self
                .client
                .passkey_discover(arg(args, "challenge_id")?, &args["credential"])?,
            "passkey_login_finish" => {
                self.client.passkey_login_finish(
                    args["email"].as_str().unwrap_or(""),
                    arg(args, "challenge_id")?,
                    &args["credential"],
                    arg(args, "prf")?,
                )?;
                self.finish_device()?
            }
            "passkeys" => self.authed(|c| c.passkeys())?,
            "passkey_rename" => self.authed(|c| c.rename_passkey(arg(args, "id")?, arg(args, "name")?))?,
            "passkey_remove" => self.authed(|c| c.remove_passkey(arg(args, "id")?))?,
            "passkey_register_options" => self.authed(|c| c.passkey_register_options())?,
            "passkey_register_finish" => {
                self.signed_in()?;
                self.client
                    .passkey_register_finish(arg(args, "challenge_id")?, &args["credential"])?
            }
            "passkey_enroll" => {
                self.signed_in()?;
                self.client.passkey_enroll(
                    arg(args, "challenge_id")?,
                    arg(args, "credential_id")?,
                    &args["credential"],
                    arg(args, "prf")?,
                )?
            }
            "me" => self.authed(|c| c.get("/me"))?,
            // Account security (docs/specs/account-security.md).
            "device_platform" => {
                let platform = arg(args, "platform")?;
                anyhow::ensure!(
                    matches!(platform, "web" | "iphone" | "ipad" | "mac" | "watch"),
                    "invalid_platform"
                );
                self.device_platform = platform.to_owned();
                self.client.device_platform = platform.to_owned();
                json!({})
            }
            // The UI language (docs/i18n.md): sent with every request, and stored on the account
            // when signed in so emails and pushes use it. Sent on start and on every change.
            "language" => {
                let language = arg(args, "language")?.to_owned();
                let result = self.client.set_language(&language)?;
                self.language = language;
                result
            }
            "security_devices" => self.authed(|c| c.security_devices())?,
            "security_device_sign_out" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.sign_out_device(&id))?
            }
            "security_sign_out_others" => self.authed(|c| c.sign_out_other_devices())?,
            "security_use_only" => {
                let id = args["id"].as_str().map(str::to_owned);
                self.authed(|c| c.use_only_device(id.as_deref()))?
            }
            "security_reauth_options" => self.authed(|c| c.reauth_options())?,
            "security_reauth_email_code" => self.authed(|c| c.reauth_email_code())?,
            "security_reauth" => self.authed(|c| c.reauthenticate(args))?,
            // "Object, pause or ask" (docs/specs/data-requests-in-app.md); `email` for guests only.
            "data_request" => {
                let body = json!({"kind": arg(args, "kind")?, "message": arg(args, "message")?, "email": args["email"]});
                self.authed(|c| c.post_json("/me/data-requests", body.clone()))?
            }
            "username_change" => {
                let username = arg(args, "username")?.to_owned();
                self.authed(|c| c.change_username(&username))?
            }
            "email_change_code" => {
                let email = arg(args, "email")?.to_owned();
                self.authed(|c| c.email_change_code(&email))?
            }
            "email_change" => {
                let (email, id, code) = (
                    arg(args, "email")?.to_owned(),
                    arg(args, "verification_id")?.to_owned(),
                    arg(args, "code")?.to_owned(),
                );
                self.authed(|c| c.change_email(&email, &id, &code))?
            }
            "change_password" => {
                let password = arg(args, "password")?.to_owned();
                self.authed(|c| c.change_password(&password))?
            }
            "recovery_prompt_claim" => self.authed(|c| c.claim_recovery_prompt())?,
            "backup_code_count" => self.authed(|c| c.backup_code_count())?,
            "backup_codes_replace" => self.authed(|c| c.replace_backup_codes())?,
            "recovery_status" => {
                self.signed_in()?;
                self.client.recovery_status()
            }
            "recovery_key_create" => {
                json!({"recovery_key": self.authed(|c| c.create_recovery_key())?})
            }
            "recovery_key_remove" => {
                self.authed(|c| c.remove_recovery_key())?;
                self.client.recovery_status()
            }
            "app_lock_pin_hash" => {
                socialhub_client_core::account_security::pin_hash(arg(args, "pin")?)?
            }
            "app_lock_pin_verify" => json!({"ok": socialhub_client_core::account_security::pin_verify(
                arg(args, "pin")?,
                arg(args, "salt")?,
                arg(args, "hash")?,
            )?}),
            "app_lock_retry_delay" => json!({"seconds": socialhub_client_core::account_security::retry_delay(
                args["failures"].as_u64().unwrap_or(0).min(u32::MAX as u64) as u32,
            )}),
            // GDPR export (docs/specs/privacy.md): server data, decrypted here. Post media are
            // returned as handles for `post_media`.
            "export_server" => {
                let mut r = self.authed(|c| c.export_server())?;
                strip_media(&mut self.post_media, &mut r["decrypted"]);
                r
            }
            "delete_options" => self.authed(|c| c.delete_options())?,
            "delete_email_code" => self.authed(|c| c.delete_email_code())?,
            "delete_account" => {
                let r = self.authed(|c| c.delete_account(args))?;
                self.fresh()?;
                r
            }
            "deleted_peers" => json!(self.client.deleted_peers()),
            "sign_out" => {
                if self.signed_in {
                    self.client.qr_key_forget();
                    let _ = self.client.post_json("/auth/logout", json!({}));
                }
                self.fresh()?;
                json!({"signed_in":false})
            }
            // Pairing: this (new) device shows the link/QR and code, then polls.
            "pairing_start" => {
                self.fresh()?;
                let p = self.client.start_pairing()?;
                let out = json!({"pair_id":p.id,"url":p.url,"code":p.code});
                self.pairing = Some(p);
                out
            }
            "pairing_poll" => {
                let p = self.pairing.clone().context("no_pairing")?;
                let approved = self.client.poll_pairing(&p)?;
                json!({"approved":approved.is_some(),"approval":approved})
            }
            "pairing_finish" => {
                let p = self.pairing.clone().context("no_pairing")?;
                let approval = self
                    .client
                    .poll_pairing(&p)?
                    .context("pairing_not_approved")?;
                self.client
                    .finish_pairing(&p, &approval, arg(args, "password")?)?;
                let status = self.finish_device()?;
                self.client.complete_pairing(&p)?;
                self.pairing = None;
                status
            }
            // …and the signed-in device approves the link it scanned.
            // The link may carry a `sha256:` commitment to an X-Wing pairing key: the core
            // fetches and checks the key before computing the code over it.
            "pairing_code" => {
                let (id, key) = (
                    arg(args, "pair_id")?.to_owned(),
                    arg(args, "receiving_public_key")?.to_owned(),
                );
                json!({"code":self.authed(|c| c.pairing_code(&id, &key))?})
            }
            "pairing_lookup" => {
                let code = arg(args, "code")?.to_owned();
                self.authed(|c| c.lookup_pairing(&code))?
            }
            "pairing_approve" => {
                let (id, key) = (
                    arg(args, "pair_id")?.to_owned(),
                    arg(args, "receiving_public_key")?.to_owned(),
                );
                self.authed(|c| c.approve_pairing(&id, &key))?
            }
            // Contacts
            "contacts" => {
                self.signed_in()?;
                self.client.contacts_list()?
            }
            "contact_background_set" => {
                self.signed_in()?;
                let id = self.client.contact_set_background(arg(args, "id")?, bytes)?;
                self.client.contact_show(&id)?
            }
            "contact_import" => {
                self.signed_in()?;
                let photo = bytes.map(|b| clean_media(b, false)).transpose()?;
                let id = self.client.contact_import_form(
                    opt(args, "id"),
                    &args["form"],
                    photo.as_deref(),
                )?;
                self.client.contact_show(&id)?
            }
            "contact_save" => {
                self.signed_in()?;
                let photo = bytes.map(|b| clean_media(b, false)).transpose()?;
                let id = self.client.contact_save_form(
                    opt(args, "id"),
                    &args["form"],
                    photo.as_deref(),
                    args["remove_photo"] == true,
                )?;
                // A contact linked to a connection shares an edited "where we met" with them.
                if !self.client.token.is_null() {
                    let _ = self.client.reconcile_meeting_places(Some(&id));
                    let _ = self.client.persist();
                }
                self.client.contact_show(&id)?
            }
            "contact_refresh_shared" => {
                self.signed_in()?;
                let accounts = args["accounts"].as_array().context("invalid_contact")?;
                self.client.contact_refresh_shared(arg(args, "id")?, accounts)?
            }
            "contact_delete" => {
                self.signed_in()?;
                json!({"id":self.client.contact_delete(arg(args, "id")?)?})
            }
            "contacts_sync" => {
                let r = self.authed(|c| c.sync_contacts())?;
                self.client.persist()?;
                r
            }
            "contacts_pending" => json!({"pending":self.client.contacts_pending()}),
            // Account relationships and chat
            "people" => self.authed(|c| c.query("/people", "q", arg(args, "query")?))?,
            "connections" => {
                // Refresh the private close-friends list (one record) before labelling rows.
                self.authed(|c| c.close_friends())?;
                let mut rows = self.authed(|c| c.connections_synced())?;
                self.client.persist()?;
                let names = self.client.peer_names();
                let private_names = self.client.peer_private_names();
                let homes = self.client.peer_home_addresses();
                for row in &mut rows {
                    let id = row["peer"]["id"].as_str().unwrap_or("").to_owned();
                    row["peer"]["card_name"] = names[&id].clone();
                    // How the connection introduces themselves (end-to-end encrypted card).
                    row["peer"]["private_name"] = private_names[&id].clone();
                    // Their home address, only when they let this account see it (card).
                    row["peer"]["home_address"] = homes[&id].clone();
                }
                json!(rows)
            }
            "connection_requests" | "connection_acceptance_notices" => {
                let notices = op == "connection_acceptance_notices";
                let path = if notices { "/connections/acceptance-notices" } else { "/connections/requests" };
                let data = self.authed(|c| c.get(path))?;
                let account_id = self.client.account["id"].clone();
                let names = self.client.peer_names();
                // A guest's card names the request by its private name (guests have no
                // username); accounts send theirs to connections only.
                let private_names = self.client.peer_private_names();
                let mut requests = Vec::new();
                // `{"rejected":true}`: the incoming requests this account silently rejected
                // (Settings, to review or undo); otherwise the pending ones.
                let scanned = args["scanned"] == true;
                let wanted = if scanned || notices { "accepted" } else if args["rejected"] == true { "rejected" } else { "pending" };
                for row in data["requests"].as_array().context("invalid_requests")? {
                    if row["state"] != wanted {
                        continue;
                    }
                    let incoming = row["recipient_id"] == account_id;
                    if scanned && (!incoming || (!matches!(row["via"].as_str(), Some("qr" | "contact"))) || !row["acceptance"].is_null()) {
                        continue;
                    }
                    if wanted == "rejected" && !incoming {
                        continue;
                    }
                    let other = if incoming {
                        arg(row, "sender_id")?
                    } else {
                        arg(row, "recipient_id")?
                    };
                    let peer = self.authed(|c| c.person(other))?;
                    let name = if private_names[other].is_string() {
                        &private_names[other]
                    } else {
                        &names[other]
                    };
                    // The sealed introduction (private name and photo) of incoming requests.
                    let intro = if incoming && row["intro"].is_object() {
                        self.client.open_intro(row).unwrap_or(Value::Null)
                    } else {
                        Value::Null
                    };
                    let name = if intro["name"].is_string() { &intro["name"] } else { name };
                    let mut item = json!({"id":row["id"],"peer":peer,"name":name,
                        "direction":if incoming {"incoming"} else {"outgoing"},
                        "via":row["via"],"created_at":row["created_at"],"intro":intro});
                    item[if incoming { "sender" } else { "recipient" }] = peer;
                    requests.push(item);
                }
                self.client.persist()?;
                json!(requests)
            }
            "connection_acceptance_notice_claim" => {
                let path = format!("/connections/{}/acceptance-notice/seen", arg(args, "id")?);
                let receipt = self.authed(|c| c.post_json(&path, json!({})))?;
                receipt["claimed"].clone()
            }
            "connection_request_cancel" | "connection_request_remind" => {
                let id = arg(args, "id")?;
                ensure!(id.len() <= 64 && id.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_'), "invalid_request");
                self.authed(|c| if op == "connection_request_cancel" {
                    c.call("DELETE", &format!("/connections/requests/{id}"), None, BTreeMap::new())
                } else {
                    c.post_json(&format!("/connections/requests/{id}/remind"), json!({}))
                })?
            }
            "connection_decline" => self.authed(|c| c.decline_connection(arg(args, "id")?))?,
            // Invite links and silent rejects (docs/specs/invite-links.md).
            "contact_invite_create" => self.authed(|c| c.create_contact_invite(arg(args, "contact_id")?))?,
            "contact_invite_inspect" => self.authed(|c| c.inspect_contact_invite(arg(args, "token")?, arg(args, "fingerprint")?))?,
            "contact_invite_revoke" => {
                self.authed(|c| c.revoke_contact_invite(arg(args, "token")?))?;
                Value::Null
            }
            "contact_invite_revoke_for_contact" => {
                self.authed(|c| c.revoke_contact_invites_for_contact(arg(args, "contact_id")?))?;
                Value::Null
            }
            "contact_invite_redeem" => {
                let peer = self.authed(|c| c.redeem_contact_invite(arg(args, "token")?, arg(args, "fingerprint")?))?;
                let _ = self.authed(|c| c.sync_peer_cards());
                peer
            }
            "contact_invites_sync" => json!(self.authed(|c| c.sync_contact_invites())?),
            // Profile links (docs/specs/profile-links.md).
            "profile_link" => self.authed(|c| c.profile_link(args["reset"] == true))?,
            "profile_link_chat" => {
                let opt = |k: &str| args[k].as_str().filter(|v| !v.is_empty());
                self.authed(|c| {
                    c.profile_link_chat(
                        arg(args, "code")?,
                        opt("owner_id"),
                        opt("fingerprint"),
                        opt("existing"),
                    )
                })?
            }
            // "We've met in person" in a profile link chat: the normal met request.
            "profile_link_met" => self.authed(|c| c.profile_link_met(arg(args, "peer_id")?))?,
            "connection_reject" => self.authed(|c| c.reject_connection(arg(args, "id")?))?,
            "connection_restore" => self.authed(|c| c.restore_connection(arg(args, "id")?))?,
            "email_settings" => self.authed(|c| c.get("/settings/email"))?,
            "email_settings_set" => {
                // Only the settings the caller names (`connection_requests`, `message_requests`).
                let mut body = json!({});
                for key in ["connection_requests", "message_requests"] {
                    if let Some(on) = args[key].as_bool() {
                        body[key] = json!(on);
                    }
                }
                self.authed(|c| c.call("PUT", "/settings/email", Some(body.clone()), BTreeMap::new()))?
            }
            // The public People directory and message requests (docs/specs/message-requests.md).
            "directory" => {
                let near = args["near"].as_str().map(str::to_owned);
                let offset = args["offset"].as_u64().unwrap_or(0);
                self.authed(|c| c.directory(near.as_deref(), offset))?
            }
            "directory_person" => self.authed(|c| c.directory_person(arg(args, "id")?))?,
            "public_profile" => self.authed(|c| c.public_profile())?,
            "public_profile_set" => {
                // Only the fields sent change (name, city, its centre, "about me", public links,
                // the About me story's public items).
                let mut body = json!({});
                for key in ["name", "city", "city_point", "about", "links", "story", "filter_profile"] {
                    if let Some(v) = args.get(key) {
                        body[key] = v.clone();
                    }
                }
                self.authed(|c| c.set_public_profile(body.clone()))?
            }
            "contact_discovery_settings" => self.authed(|c| c.contact_discovery_settings())?,
            "contact_discovery_set" => {
                let enabled = args["enabled"].as_bool().context("invalid_setting")?;
                self.authed(|c| c.set_contact_discovery(enabled))?
            }
            "discovery_settings" => self.authed(|c| c.discovery_settings())?,
            "discovery_settings_set" => {
                let mut body = json!({});
                for key in ["listed", "message_requests"] {
                    if let Some(on) = args[key].as_bool() {
                        body[key] = json!(on);
                    }
                }
                self.authed(|c| c.set_discovery_settings(body.clone()))?
            }
            "message_request_send" => self.authed(|c| {
                c.send_message_request_introduced(arg(args, "recipient_id")?, arg(args, "text")?, &args["picture_reply"], args["introduce"] == true)
            })?,
            "message_requests" => self.authed(|c| c.message_requests(args["declined"] == true))?,
            // The sender's private name and picture (base64 JPEG) that came with a request.
            "message_request_intro" => self.authed(|c| c.message_request_intro(arg(args, "id")?))?,
            "message_request_accept" => self.authed(|c| c.accept_message_request(arg(args, "id")?))?,
            "message_request_decline" => self.authed(|c| c.decline_message_request(arg(args, "id")?))?,
            "message_request_restore" => self.authed(|c| c.restore_message_request(arg(args, "id")?))?,
            "block" => self.authed(|c| c.block_account(arg(args, "id")?))?,
            "unblock" => self.authed(|c| c.unblock_account(arg(args, "id")?))?,
            "alert_token" => self.authed(|c| {
                let device = c.device_id.clone();
                c.call(
                    "PUT",
                    "/push/apns-alert",
                    Some(json!({"token":arg(args,"token")?,"platform":arg(args,"platform")?,"environment":arg(args,"environment")?,"device_id":device})),
                    BTreeMap::new(),
                )
            })?,
            // Content notifications (docs/specs/push-notifications.md): this device's
            // notification public key (b64url X25519; the platform keeps the private key), the
            // per-type switches and server-side chat mutes.
            "notification_key_register" => {
                self.authed(|c| c.notification_key_register(arg(args, "public_key")?))?
            }
            "notification_settings" => self.authed(|c| c.notification_settings())?,
            "notification_settings_set" => self.authed(|c| c.notification_settings_set(args))?,
            "chat_mute" => {
                let id = arg(args, "id").or_else(|_| arg(args, "chat_id"))?;
                self.authed(|c| c.chat_mute(id, &args["until"]))?
            }
            // "Send test notification" (docs/specs/push-notifications.md): one push to every
            // registered device; `apns_token` / `endpoint` mark the calling device.
            "push_test" => {
                let mut body = json!({});
                for key in ["apns_token", "endpoint"] {
                    if let Some(v) = args[key].as_str().filter(|v| !v.is_empty()) {
                        body[key] = json!(v);
                    }
                }
                self.authed(|c| c.call("POST", "/push/test", Some(body.clone()), BTreeMap::new()))?
            }
            "following" => self.authed(|c| c.get("/following"))?,
            "follow" => {
                let id = arg(args, "id")?;
                if args["following"] == true {
                    self.authed(|c| c.follow(id))?
                } else {
                    self.authed(|c| {
                        c.call(
                            "DELETE",
                            &format!("/people/{id}/follow"),
                            None,
                            BTreeMap::new(),
                        )
                    })?
                }
            }
            "disconnect" => self.authed(|c| c.disconnect(arg(args, "id")?))?,
            "connection_request" => {
                self.authed(|c| c.request_connection(arg(args, "id")?, None))?
            }
            "connection_accept" => {
                let id = arg(args, "id")?;
                let result = self.authed(|c| c.accept_connection(id))?;
                // The accepted request's sender gets this device's card right away.
                let sender = self.client.get("/connections/requests").ok().and_then(|r| {
                    r["requests"]
                        .as_array()?
                        .iter()
                        .find(|row| row["id"] == id)
                        .map(|row| row["sender_id"].clone())
                });
                if let Some(sender) = sender {
                    self.publish_card(&sender);
                }
                result
            }
            "connection_close" => self.authed(|c| {
                c.set_close(
                    arg(args, "id")?,
                    args["close"] == true,
                    args["share_history"] != false,
                )
            })?,
            "history_setting" => self.authed(|c| {
                c.call(
                    "PUT",
                    "/me/history",
                    Some(json!({"share_met_history":args["share_met_history"]})),
                    BTreeMap::new(),
                )
            })?,
            "chats" => self.authed(|c| c.chat_list())?,
            // The chat list with every chat's `group_info` under `info`, in one request.
            "chat_overview" => self.authed(|c| c.chat_overview())?,
            "chat_delete" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.delete_chat(&id))?
            }
            // "Clear chat" for everyone in it, on all their devices (docs/specs/chat-clear.md).
            "chat_clear" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.clear_chat_for_everyone(&id))?
            }
            "chat_info" => self.authed(|c| c.get(&format!("/chats/{}", arg(args, "id")?)))?,
            "chat_create" => {
                let peer = arg(args, "peer_id")?.to_owned();
                json!({"id":self.authed(|c| c.create_chat(std::slice::from_ref(&peer)))?})
            }
            // Whether this device can send in a chat yet: a newly signed-in device reads the
            // chat from the archive but is only in its MLS group once an enrolled device (the
            // partner's or one of the account's own) has added it ("device_enrollment_pending").
            // Syncs first, so a welcome waiting for this device is taken.
            "chat_live_state" => {
                let id = arg(args, "id")?;
                let synced = self.authed(|c| c.sync_chat_pages(id, args["limit"].is_u64()))?;
                json!({"id":id,"live_state":synced["live_state"]})
            }
            "chat_messages" => {
                let id = arg(args, "id")?;
                // `local`: only what this device already decrypted and keeps in its encrypted
                // journal, without the network (the chat opens at once and offline; the
                // network read follows; docs/specs/offline.md).
                let local = args["local"] == true;
                let paged = !args["limit"].is_null();
                if paged && !local {
                    let synced = self.authed(|c| c.sync_chat_pages(id, true))?;
                    // An unenrolled device can still read its granted archive. Import one
                    // bounded page per refresh and retain its cursor across opens.
                    if synced["live_state"] == "device_enrollment_pending" || self.client.archive_page_due(id) {
                        self.authed(|c| c.import_archive_page(id))?;
                    }
                }
                // A chat opened by an accepted message request starts with the request text
                // (docs/specs/message-requests.md). Look the requests up once per chat; only a
                // lookup that reached the server may record "none".
                if !local && !self.client.request_chat_known(id) && !self.client.is_anonymous() {
                    let looked = self.authed(|c| c.message_requests(false)).is_ok();
                    if looked && !self.client.request_chat_known(id) {
                        self.client.state["request_chats"][id] = json!({"none": true});
                        let _ = self.client.persist();
                    }
                }
                let mut messages = if paged {
                    self.signed_in()?;
                    self.client.chat_page(id, args)?
                } else if local {
                    self.signed_in()?;
                    self.client.local_chat_history(id)
                } else {
                    let synced = self.authed(|c| c.sync_chat(id))?;
                    if args["archive"] == true || synced["live_state"] == "device_enrollment_pending" {
                        self.authed(|c| c.history(id))?
                    } else {
                        self.client.local_chat_history(id)
                    }
                };
                // A deleted chat that came back starts fresh, without the request text.
                if let Some(first) = self
                    .client
                    .request_chat_message(id)
                    .filter(|_| !paged && self.client.deleted_through(id) == 0)
                {
                    let list = messages.as_array_mut().context("invalid_history")?;
                    if !list.iter().any(|m| m["id"] == first["id"]) {
                        list.insert(0, first);
                    }
                }
                let mut names_changed = false;
                for message in messages.as_array_mut().context("invalid_history")? {
                    // Photos and videos: what the bubble needs to lay them out at once (kind,
                    // size, duration, the tiny blurred preview, file name), never the keys.
                    let media: Vec<Value> = message["body"]["media"]
                        .as_array()
                        .into_iter()
                        .flatten()
                        // Voice messages add their waveform; files their name, type and size.
                        .map(|m| json!({"kind":m["kind"],"width":m["width"],"height":m["height"],"duration":m["duration_ms"].as_u64().map(|ms| ms as f64 / 1000.0),"blur":m["blur"],"filename":m["filename"],"mime":m["mime"].as_str().map(|_| m["mime"].clone()).unwrap_or_else(|| m["file"]["mime"].clone()),"size":m["file"]["size"],"thumbnail":m["kind"] == "file" && !m["file"]["preview"].is_null(),"pages":m["pages"],"summary":m["summary"],"waveform":m["waveform"],"pauses_removed":m["pauses_removed"],"transcript":m["transcript"]}))
                        .collect();
                    message["media"] = json!(media);
                    message["attachment"] = message["body"]["attachment"]["filename"].clone();
                    message["text"] = message["body"]["text"].clone();
                    message["link_preview"] = json!(socialhub_client_core::link_preview::attached_to(
                        message["text"].as_str().unwrap_or_default(), &message["body"]["link_preview"],
                    ));
                    // Space and event mentions (docs/specs/chat-mentions.md): only those still
                    // named in the (possibly edited) text.
                    let mentions = socialhub_client_core::mentions::attached_to(
                        message["text"].as_str().unwrap_or_default(), &message["body"]["mentions"],
                    );
                    message["mentions"] = if mentions.is_empty() { Value::Null } else { json!(mentions) };
                    // A shared post, event, space or project (docs/specs/chat-shared-items.md).
                    message["shared"] = socialhub_client_core::shared_items::attached(&message["body"]["shared"])
                        .unwrap_or(Value::Null);
                    message["place"] = socialhub_client_core::chat_place::ChatPlace::from_body(&message["body"]["place"])
                        .map(|place| place.to_wire()).unwrap_or(Value::Null);
                    message["reply_to"] = message["body"]["reply_to"].clone();
                    // A reply to a profile picture: its reference only (docs/specs/profile-picture-history.md).
                    let picture = &message["body"]["picture_reply"];
                    message["picture_reply"] = socialhub_client_core::profile_pictures::picture_reference(
                        picture["owner"].as_str().unwrap_or_default(), picture["picture"].as_str().unwrap_or_default(),
                    ).unwrap_or(Value::Null);
                    message["forwarded"] = message["body"]["forwarded"].clone();
                    message["message_request"] = message["body"]["message_request"].clone();
                    message.as_object_mut().context("invalid_message")?.remove("sender_device_id");
                    // Group events (joined, left, renamed …), shown as system lines.
                    message["system"] = message["body"]["system"].clone();
                    // Someone who joined through the invite link named themselves in that line:
                    // members who aren't connected with them show that name.
                    if (!local || !paged) && message["system"]["type"] == "joined" {
                        if let (Some(sender), Some(name)) = (message["sender_id"].as_str(), message["system"]["name"].as_str()) {
                            let name: String = name.trim().chars().take(60).collect();
                            if !name.is_empty() && self.client.state["group_names"][id][sender] != name.as_str() {
                                self.client.state["group_names"][id][sender] = json!(name);
                                names_changed = true;
                            }
                        }
                    }
                    // A call's history line (docs/specs/calls.md): media, outcome, seconds, caller.
                    message["call"] = message["body"]["call"].clone();
                    // A call's transcript sections, only when they fit the limits (anything else
                    // shows as its plain line).
                    let transcript = &message["body"]["call_transcript"];
                    message["call_transcript"] = if socialhub_client_core::calls::call_transcript_ok(transcript) {
                        transcript.clone()
                    } else {
                        Value::Null
                    };
                    // A call's summary (bullets made on a participant's device), same rule.
                    let summary = &message["body"]["call_summary"];
                    message["call_summary"] = if socialhub_client_core::calls::call_summary_ok(summary) {
                        summary.clone()
                    } else {
                        Value::Null
                    };
                    // A message's AI summary (shown on its target message), same rule.
                    let summary = &message["body"]["message_summary"];
                    message["message_summary"] =
                        if socialhub_client_core::message_summaries::message_summary_ok(summary) {
                            summary.clone()
                        } else {
                            Value::Null
                        };
                    // A sticker: its id and description; the app draws a built-in one from its own
                    // packs. An own-pack sticker carries its artwork as chat attachments: the app
                    // gets which parts exist (bytes via `chatSticker`), never the keys.
                    let sticker = &message["body"]["sticker"];
                    message["sticker"] = if sticker["media"].is_object() {
                        let format = sticker["format"].as_str().filter(|f| {
                            matches!(*f, "webp" | "png" | "apng" | "gif" | "tgs" | "webm")
                        });
                        json!({"id":sticker["id"],"alt":sticker["alt"],"format":format,"emoji":sticker["emoji"],"width":sticker["width"],"height":sticker["height"],"media":true,"still":sticker["still"].is_object(),"anim":sticker["anim"].is_object(),"pack":sticker["pack"]})
                    } else {
                        sticker.clone()
                    };
                    message
                        .as_object_mut()
                        .context("invalid_message")?
                        .remove("body");
                }
                if names_changed && !local {
                    let _ = self.client.persist();
                }
                if paged && args["cache_projection"] == true {
                    let deadline = self.client.chat_page_cache_deadline(id, &messages);
                    json!({"rows":messages,"account":self.client.account["id"],"validUntil":deadline})
                } else {
                    messages
                }
            }
            // Calls (docs/specs/calls.md): start, sealed signals, media keys, history line.
            "call_start" => {
                self.authed(|c| c.call_start(arg(args, "chat_id")?, arg(args, "media")?))?
            }
            "call_participant" => json!({"participant": self.client.call_participant()}),
            "call_keys" => {
                let participants: Vec<String> =
                    serde_json::from_value(args["participants"].clone())
                        .context("invalid_request")?;
                let fingerprints: Option<Vec<String>> = match &args["fingerprints"] {
                    Value::Null => None,
                    v => Some(serde_json::from_value(v.clone()).context("invalid_request")?),
                };
                self.authed(|c| {
                    c.call_keys(
                        arg(args, "chat_id")?,
                        arg(args, "call_id")?,
                        arg(args, "epoch_id")?,
                        &participants,
                        fingerprints.as_deref(),
                    )
                })?
            }
            "call_signal" => self.authed(|c| {
                c.call_signal_to(
                    arg(args, "chat_id")?,
                    arg(args, "call_id")?,
                    arg(args, "epoch_id")?,
                    &args["signal"],
                    opt(args, "to_account"),
                )
            })?,
            // Group calls (mesh): join or check in, and leave.
            "call_join" => self.authed(|c| {
                c.call_join(
                    arg(args, "call_id")?,
                    arg(args, "participant")?,
                    arg(args, "media")?,
                )
            })?,
            "call_leave" => self.authed(|c| c.call_leave(arg(args, "call_id")?))?,
            "call_poll" => self.authed(|c| {
                c.call_poll(
                    args["after"].as_i64().unwrap_or(0),
                    args["wait"].as_u64().unwrap_or(0),
                )
            })?,
            "call_state" => self.authed(|c| {
                c.call_state(
                    arg(args, "call_id")?,
                    arg(args, "state")?,
                    opt(args, "reason"),
                )
            })?,
            "call_turn" => self.authed(|c| c.call_turn(arg(args, "call_id")?))?,
            "call_record" => self.authed(|c| {
                c.call_record(
                    arg(args, "chat_id")?,
                    arg(args, "call_id")?,
                    arg(args, "media")?,
                    arg(args, "outcome")?,
                    args["seconds"].as_u64().unwrap_or(0),
                )
            })?,
            // A call's transcript sections (docs/specs/voice-transcription.md "D. Calls"), sent
            // by the device that transcribed them once the call ends.
            "call_transcript_record" => self.authed(|c| {
                c.call_transcript_record(
                    arg(args, "chat_id")?,
                    arg(args, "call_id")?,
                    arg(args, "media")?,
                    &args["sections"],
                    args["rough"].as_bool().unwrap_or(false),
                )
            })?,
            // A call's summary (docs/specs/voice-transcription.md "Summaries"), made on device.
            "call_summary_record" => self.authed(|c| {
                c.call_summary_record(
                    arg(args, "chat_id")?,
                    arg(args, "call_id")?,
                    &args["bullets"],
                    arg(args, "model")?,
                    args["again"] == true,
                )
            })?,
            // A message's AI summary (voice, text or PDF), made on device and shared with the chat.
            "message_summary_record" => self.authed(|c| {
                c.message_summary_record(
                    arg(args, "chat_id")?,
                    arg(args, "target")?,
                    arg(args, "part")?,
                    arg(args, "text")?,
                    arg(args, "model")?,
                    args["again"] == true,
                )
            })?,
            "voip_token" => self.authed(|c| {
                c.voip_token(
                    arg(args, "token")?,
                    arg(args, "platform")?,
                    arg(args, "environment")?,
                )
            })?,
            // Group chats (docs/specs/group-chats.md). `group_create`/`group_photo_set`: `bytes`
            // = the large photo variant, `thumb` = base64 of the ≈480 px one (optional).
            "group_name_check" => {
                json!({"name":self.authed(|c| c.check_group_name(arg(args, "name")?))?})
            }
            "group_create" => {
                let members: Vec<String> =
                    serde_json::from_value(args["members"].clone()).context("invalid_request")?;
                let thumb = group_photo_thumb(args)?;
                let photo = match (&thumb, bytes) {
                    (Some(t), Some(l)) => Some((t.as_slice(), l)),
                    _ => None,
                };
                let name = arg(args, "name")?.to_owned();
                let evidence = args.get("evidence");
                json!({"id":self.authed(|c| c.create_group_checked(&name, &members, photo, evidence))?})
            }
            "group_info" => self.authed(|c| c.group_info(arg(args, "id")?))?,
            // Disappearing messages (docs/specs/disappearing-messages.md): the chat's timer
            // `{seconds, can_change}`, and changing it (0 = Off; admins only in groups).
            "chat_disappearing" if args["local"] == true => { self.signed_in()?; self.client.local_chat_disappearing(arg(args,"chat")?) }
            "chat_disappearing" => self.authed(|c| c.chat_disappearing(arg(args, "chat")?))?,
            "set_chat_disappearing" => {
                let seconds = args["seconds"]
                    .as_u64()
                    .context("invalid_disappearing_timer")?;
                self.authed(|c| c.set_chat_disappearing(arg(args, "chat")?, seconds))?
            }
            // Group invite links (docs/specs/group-invite-links.md). `group_link_create` and
            // `group_link_preview` take the preview's small JPEG as `bytes` (optional).
            "group_link" => self.authed(|c| c.group_link(arg(args, "id")?))?,
            "group_link_create" => {
                let (days, max) = (args["expires_in_days"].as_i64(), args["max_joins"].as_i64());
                let (reset, approval) = (args["reset"] == true, args["approval"].as_bool());
                self.authed(|c| {
                    c.group_link_create(arg(args, "id")?, reset, bytes, days, max, approval)
                })?
            }
            "group_link_settings" => {
                let (days, max) = (args["expires_in_days"].as_i64(), args["max_joins"].as_i64());
                let approval = args["approval"].as_bool();
                self.authed(|c| c.group_link_settings(arg(args, "id")?, days, max, approval))?
            }
            // Admins: the open requests with the names people gave; Accept and Decline.
            "group_link_requests" => self.authed(|c| c.group_link_requests(arg(args, "id")?))?,
            "group_link_approve" => {
                self.authed(|c| c.group_link_approve(arg(args, "id")?, arg(args, "request")?))?
            }
            "group_link_decline" => {
                self.authed(|c| c.group_link_decline(arg(args, "id")?, arg(args, "request")?))?
            }
            "group_link_preview" => {
                let photo = if args["remove_photo"] == true { Some(None) } else { bytes.map(Some) };
                self.authed(|c| c.group_link_refresh_preview(arg(args, "id")?, photo))?
            }
            "group_link_revoke" => self.authed(|c| c.group_link_revoke(arg(args, "id")?))?,
            // Opening a link needs no identity yet: the preview first, the name sheet after.
            "group_link_inspect" => {
                let (token, key) = (arg(args, "token")?, arg(args, "key")?);
                if self.signed_in && !self.client.token.is_null() {
                    self.authed(|c| c.group_link_inspect(token, key))?
                } else {
                    self.client.group_link_inspect(token, key)?
                }
            }
            "group_link_join" => {
                let (token, key) = (arg(args, "token")?, arg(args, "key")?);
                self.authed(|c| c.group_link_join(token, key))?
            }
            "group_link_request" => {
                self.authed(|c| c.group_link_request_state(arg(args, "id")?))?
            }
            "group_link_announce" => self.authed(|c| c.group_link_announce(arg(args, "id")?))?,
            "group_maintain" => self.authed(|c| c.maintain_group_pages(arg(args, "id")?, args["limit"].is_u64()))?,
            // A new device (a paired watch, a second phone): joins every chat it was added to
            // and keeps a key package free per chat it still waits for (`{joined, pending}`).
            "chats_enrol" => {
                let ids: Vec<String> =
                    serde_json::from_value(args["ids"].clone()).context("invalid_request")?;
                self.authed(|c| c.enrol_pending(&ids))?
            }
            "group_add" => {
                let members: Vec<String> =
                    serde_json::from_value(args["members"].clone()).context("invalid_request")?;
                self.authed(|c| c.group_add(arg(args, "id")?, &members))?
            }
            "group_remove" => {
                self.authed(|c| c.group_remove(arg(args, "id")?, arg(args, "member")?))?
            }
            "group_leave" => self.authed(|c| c.group_leave(arg(args, "id")?))?,
            // Communities (docs/specs/community-spaces-and-membership.md).
            "community_create" => self.authed(|c| {
                Ok(json!({"id": c.community_create(arg(args, "title")?, args["space_id"].as_str())?}))
            })?,
            "community_create_with_general" => {
                let thumb = group_photo_thumb(args)?;
                let photo = thumb.as_deref().zip(bytes);
                let details = &args["details"];
                self.authed(|c| c.create_community_with_general(details, photo, args.get("evidence")))?
            }
            "space_communities" => self.authed(|c| {
                c.get(&format!("/public/spaces/{}/communities", arg(args, "space")?))
            })?,
            "space_community_links" => self.authed(|c| {
                c.get(&format!("/spaces/{}/community-links", arg(args, "space")?))
            })?,
            "space_community_approve" => self.authed(|c| {
                c.post_json(&format!("/spaces/{}/community-links/{}/approve",
                    arg(args,"space")?, arg(args,"id")?), json!({}))
            })?,
            "community_spaces" => self.authed(|c| {
                c.get(&format!("/communities/{}/spaces", arg(args, "id")?))
            })?,
            "community_space_link" => self.authed(|c| {
                let method = if args["remove"] == true { "DELETE" } else { "PUT" };
                c.call(method, &format!("/communities/{}/spaces/{}", arg(args,"id")?, arg(args,"space")?),
                    None, BTreeMap::new())
            })?,
            "community_channel_create" => {
                let members: Vec<String> = serde_json::from_value(args["members"].clone())
                    .unwrap_or_default();
                self.authed(|c| {
                    Ok(json!({"id": c.create_community_channel(arg(args, "community_id")?, arg(args, "name")?, &members)?}))
                })?
            }
            "community_get" => self.authed(|c| c.community(arg(args, "id")?))?,
            "community_join" => {
                let answers: Vec<String> = serde_json::from_value(args["answers"].clone())
                    .unwrap_or_default();
                self.authed(|c| c.community_join_with_review(arg(args, "id")?, &answers, args["cloud_review_version"].as_i64()))?
            }
            "community_review_policy" => self.authed(|c| c.community_review_policy(arg(args, "id")?, &args["policy"]))?,
            "community_review_acknowledge" => self.authed(|c| c.acknowledge_community_review(arg(args, "id")?,
                args["version"].as_i64().context("invalid_request")?))?,
            "community_leave" => self.authed(|c| c.community_leave(arg(args, "id")?))?,
            "community_set_hidden" => self.authed(|c| {
                c.community_set_hidden(arg(args, "id")?, args["hidden"].as_bool().context("invalid_request")?)
            })?,
            "community_settings" => {
                let questions: Vec<String> = serde_json::from_value(args["questions"].clone())
                    .unwrap_or_default();
                self.authed(|c| {
                    c.community_settings(
                        arg(args, "id")?,
                        arg(args, "join_mode")?,
                        &questions,
                        arg(args, "history_policy")?,
                    )
                })?
            }
            "community_members" => self.authed(|c| c.community_members(arg(args, "id")?))?,
            "community_requests" => self.authed(|c| c.community_requests(arg(args, "id")?))?,
            "community_approve" => {
                self.authed(|c| c.community_approve(arg(args, "id")?, arg(args, "request")?))?
            }
            "community_decline" => {
                self.authed(|c| c.community_decline(arg(args, "id")?, arg(args, "request")?))?
            }
            "community_remove" => self.authed(|c| {
                c.community_remove(arg(args, "id")?, arg(args, "member")?, args["ban"].as_bool().unwrap_or(false))
            })?,
            "community_unban" => {
                self.authed(|c| c.community_unban(arg(args, "id")?, arg(args, "member")?))?
            }
            "community_set_role" => self.authed(|c| {
                c.community_set_role(arg(args, "id")?, arg(args, "member")?, args["admin"].as_bool().unwrap_or(false))
            })?,
            "communities_mine" => self.authed(|c| c.my_communities())?,
            "person_communities" => self.authed(|c| c.person_communities(arg(args, "id")?))?,
            // History handover: the new member's device publishes its key and imports (an import
            // is acknowledged by the next call, after the platform's durable commit); member
            // devices serve open handovers. Both are safe to call on every maintenance pass.
            "community_history_sync" => self.authed(|c| c.community_history_sync())?,
            "community_history_serve" => self.authed(|c| c.community_history_serve())?,
            // Delivered and read receipts (docs/specs/chat-receipts.md).
            "chat_receipts" => self.authed(|c| c.chat_receipts(arg(args, "id")?))?,
            "chat_mark_read" => self.authed(|c| {
                c.chat_mark_read(arg(args, "id")?, args["through"].as_u64().context("invalid_through")?)
            })?,
            "read_receipts_settings" => self.authed(|c| Ok(c.read_receipt_settings()))?,
            // Rough last seen for people met in person (docs/specs/last-seen.md). `offset`: the
            // device's time zone, minutes east of UTC.
            "last_seen" => self.authed(|c| Ok(c.last_seen(args["offset"].as_i64().unwrap_or(0))))?,
            "last_seen_activity" => {
                self.authed(|c| c.last_seen_activity(args["offset"].as_i64().unwrap_or(0)))?
            }
            "last_seen_set" => {
                self.authed(|c| c.set_last_seen(args["on"].as_bool().context("invalid_setting")?))?
            }
            // Lockdown mode (docs/specs/lockdown.md). The flag lives only in the encrypted
            // preferences record (guests: this device); the ordinary settings change through
            // `lockdown_plan`, whose steps the apps send one by one with their usual commands.
            "lockdown" => self.local_or_authed(|c| c.lockdown())?,
            "lockdown_set" => {
                let on = args["on"].as_bool().context("invalid_setting")?;
                let places = args["places"].as_str().unwrap_or("keep").to_owned();
                self.local_or_authed(|c| c.set_lockdown(on, &places))?
            }
            "lockdown_plan" => {
                let on = args["on"].as_bool().context("invalid_setting")?;
                self.local_or_authed(|c| c.lockdown_plan(on))?
            }
            "lockdown_where_met" => {
                let theirs = args["theirs"].as_bool();
                self.local_or_authed(|c| c.lockdown_where_met(theirs))?
            }
            // The local app lock: the app keeps `state` on the device; nothing is sent.
            "app_lock_set" => socialhub_client_core::lockdown::app_lock_set(arg(args, "code")?)?,
            "app_lock_verify" => {
                let now = args["now"].as_u64().unwrap_or_else(|| (self.clock)());
                socialhub_client_core::lockdown::app_lock_verify(&args["state"], arg(args, "code")?, now)?
            }
            "read_receipts_set" => self.authed(|c| {
                c.set_read_receipts(arg(args, "scope")?, args["id"].as_str(), args["on"].as_bool())
            })?,
            "group_rename" => {
                self.authed(|c| c.group_rename(arg(args, "id")?, arg(args, "name")?))?
            }
            "group_role" => self.authed(|c| {
                c.group_set_role(
                    arg(args, "id")?,
                    arg(args, "member")?,
                    args["admin"] == true,
                )
            })?,
            "group_photo_set" => {
                let thumb = group_photo_thumb(args)?;
                let photo = match (&thumb, bytes) {
                    (Some(t), Some(l)) => Some((t.as_slice(), l)),
                    _ => None,
                };
                let evidence = args.get("evidence");
                self.authed(|c| c.group_set_photo_checked(arg(args, "id")?, photo, evidence))?
            }
            // Photos and videos (docs/specs/chat-media.md): `media` lists `{handle, kind, width,
            // height, duration?, blur?, filename?}`; each handle was uploaded with `media_begin`
            // (`chat`) and got its `media_preview`/`media_feed`/`media_poster` sizes.
            // Voice transcripts shared with the chat using an encrypted companion event.
            "chat_transcripts" => self.authed(|c| c.transcripts(arg(args, "id")?))?,
            "chat_transcript_save" => {
                let index = args["index"].as_u64().context("invalid_transcript")? as usize;
                self.authed(|c| {
                    c.save_transcript_as(
                        arg(args, "id")?,
                        arg(args, "message")?,
                        index,
                        arg(args, "text")?,
                        args["language"].as_str(),
                        args["rough"].as_bool().unwrap_or(false),
                    )
                })?
            }
            "chat_send_media" => {
                let id = arg(args, "id")?.to_owned();
                let mut items = vec![];
                let mut used = vec![];
                for m in args["media"].as_array().context("invalid_chat_media")? {
                    let handle = m["handle"].as_str().context("unknown_media")?;
                    let mut file = self
                        .pending_media
                        .get(handle)
                        .cloned()
                        .context("unknown_media")?;
                    if m["kind"] == "image" {
                        socialhub_client_core::media::attach_drawing(&mut file, &m["drawing"])?;
                    }
                    // Signed canonical JSON holds integers only: whole pixels, milliseconds.
                    let whole = |v: &Value| v.as_f64().map(|n| n.round().max(1.0) as u64);
                    let duration_ms = m["duration"].as_f64().map(|d| (d * 1000.0).round() as u64);
                    // Voice messages and other files (`chat_file` uploads): a waveform of 0…255
                    // bars, or the file's name, type and size; no picture sizes.
                    let item = match m["kind"].as_str() {
                        Some("audio") => {
                            let bars: Vec<u64> = m["waveform"]
                                .as_array()
                                .into_iter()
                                .flatten()
                                .filter_map(|v| v.as_f64())
                                .map(|v| v.round().clamp(0.0, 255.0) as u64)
                                .collect();
                            let mut item = json!({"kind":"audio","duration_ms":duration_ms,"waveform":bars,"mime":m["mime"],"filename":m["filename"],"file":file});
                            // The sender's on-device transcript, sent encrypted with the audio.
                            if let Some(text) = m["transcript"]["text"].as_str().filter(|t| !t.trim().is_empty()) {
                                item["transcript"] = json!({"text": text, "lang": m["transcript"]["lang"]});
                            }
                            // Long pauses were shortened on this device before sending.
                            if m["pauses_removed"] == true {
                                item["pauses_removed"] = json!(true);
                            }
                            item
                        }
                        Some("file") => {
                            let mut item = json!({"kind":"file","filename":m["filename"],"mime":m["mime"],"size":file["size"],"pages":m["pages"],"file":file});
                            if !m["summary"].is_null() {
                                item["summary"] = m["summary"].clone();
                            }
                            item
                        }
                        _ => {
                            json!({"kind":m["kind"],"width":whole(&m["width"]),"height":whole(&m["height"]),"duration_ms":duration_ms,"blur":m["blur"],"filename":m["filename"],"file":file})
                        }
                    };
                    items.push(item);
                    used.push(handle.to_owned());
                }
                let caption = args["text"].as_str().unwrap_or("").to_owned();
                let policy = if args["expiry"].is_null() { None } else {
                    Some(serde_json::from_value(args["expiry"].clone())?)
                };
                let mid = args["message_id"].as_str();
                let result = self.authed(|c| { c.set_next_message_id(mid)?; c.send_chat_media_options(&id, &caption, items.clone(), args["reply_to"].as_str(), policy) });
                let _ = self.client.set_next_message_id(None);
                let sent = result?;
                for h in used {
                    self.pending_media.remove(&h);
                    self.pending_bytes.remove(&h);
                }
                let _ = self.authed(|c| c.reminder_after_reply(&id));
                sent
            }
            "scheduled_messages" => self.authed(|c| c.scheduled_messages(args["chat_id"].as_str()))?,
            "message_schedule_prepare" => self.authed(|c| c.prepare_message_schedule(args))?,
            "message_schedule_commit" => self.authed(|c| c.commit_message_schedule(arg(args, "id")?))?,
            "message_schedule_cancel" => self.authed(|c| c.cancel_message_schedule(arg(args, "id")?))?,
            "chat_cancel_send" => {
                let cancelled = self.client.cancel_chat_send(arg(args, "id")?, arg(args, "message")?)?;
                json!({"cancelled":cancelled})
            }
            "chat_send" => {
                let id = arg(args, "id")?;
                let body = arg(args, "text")?;
                // The app's local bubble id (docs/specs/chat-sending.md); set again on a 401 retry.
                let mid = args["message_id"].as_str();
                let result = if let Some(id_alt) = args["sticker"].as_object() {
                    let sticker_id = id_alt
                        .get("id")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_owned();
                    let alt = id_alt
                        .get("alt")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_owned();
                    self.authed(|c| { c.set_next_message_id(mid)?; c.send_chat_sticker(id, &sticker_id, &alt) })
                } else if let Some(bytes) = bytes {
                    self.authed(|c| { c.set_next_message_id(mid)?; c.send_chat_file(id, body, bytes, arg(args, "filename")?) })
                } else if !args["place"].is_null() {
                    self.authed(|c| { c.set_next_message_id(mid)?; c.send_chat_place(id, &args["place"], args["reply_to"].as_str()) })
                } else if let Some(r) = args["picture_reply"].as_object() {
                    // A reply to a profile picture (docs/specs/profile-picture-history.md).
                    let owner = r.get("owner").and_then(Value::as_str).unwrap_or("").to_owned();
                    let picture = r.get("picture").and_then(Value::as_str).unwrap_or("").to_owned();
                    self.authed(|c| { c.set_next_message_id(mid)?; c.send_chat_picture_reply(id, body, &owner, &picture) })
                } else if args["mentions"].is_array() || args["shared"].is_object() {
                    // Mentions and shared posts, events, spaces or projects travel only inside
                    // the encrypted body (docs/specs/chat-mentions.md, chat-shared-items.md).
                    self.authed(|c| { c.set_next_message_id(mid)?; c.send_chat_text_shared(id, body, args["reply_to"].as_str(), &args["link_preview"], &args["mentions"], &args["shared"]) })
                } else if !args["link_preview"].is_null() {
                    self.authed(|c| { c.set_next_message_id(mid)?; c.send_chat_link(id, body, args["reply_to"].as_str(), &args["link_preview"]) })
                } else if let Some(reply) = args["reply_to"].as_str() {
                    self.authed(|c| { c.set_next_message_id(mid)?; c.send_chat_reply(id, body, reply) })
                } else {
                    self.authed(|c| { c.set_next_message_id(mid)?; c.send_chat(id, body) })
                };
                // Never left for another message, whatever happened above.
                let _ = self.client.set_next_message_id(None);
                let sent = result?;
                // A reply ends the chat's manual reminder on every device. The message is sent
                // either way; a failure here leaves the reminder for the next sync to clear.
                let _ = self.authed(|c| c.reminder_after_reply(id));
                sent
            }
            "chat_message_action" => {
                let action: socialhub_client_core::chat_messages::MessageAction = serde_json::from_value(args["action"].clone())?;
                let mid = args["message_id"].as_str();
                let result = self.authed(|c| {
                    c.set_next_message_id(mid)?;
                    c.message_action(arg(args, "id")?, action.clone())
                });
                let _ = self.client.set_next_message_id(None);
                result?
            }
            "chat_forward_message" => self.authed(|c| c.forward_chat_message(
                arg(args, "id")?, arg(args, "message")?, arg(args, "destination")?,
            ))?,
            // Chat reminders (docs/specs/chat-reminders.md): manual ones in the encrypted
            // `chat_reminders` record, reply reminder delay, browser push subscriptions.
            "chat_reminders" => self.authed(|c| c.chat_reminders())?,
            // The private sticker library (docs/specs/stickers.md). `sticker_add`: `bytes` = the
            // sticker as stored (512 px for own stickers), `still`/`anim` = optional base64 parts
            // with `still_width`… sizes. Artwork bytes come back through `stickerBytes`.
            "sticker_library" => self.authed(|c| c.sticker_library())?,
            "sticker_limits" => {
                let config = self.client.get("/client-config")?;
                config["stickers"].clone()
            }
            "sticker_pack_create" => {
                let title = arg(args, "title")?.to_owned();
                let source = Some(args["source"].clone()).filter(|v| v.is_object());
                self.authed(|c| c.sticker_pack_create(&title, source.clone()))?
            }
            "sticker_pack_update" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.sticker_pack_update(&id, &args["changes"]))?
            }
            "sticker_packs_reorder" => {
                let ids: Vec<String> = args["ids"]
                    .as_array()
                    .context("invalid_ids")?
                    .iter()
                    .filter_map(|v| v.as_str().map(str::to_owned))
                    .collect();
                self.authed(|c| c.sticker_packs_reorder(&ids))?
            }
            "sticker_pack_delete" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.sticker_pack_delete(&id))?;
                json!({})
            }
            "sticker_add" | "sticker_update" => {
                let part = |key: &str| -> Result<Option<(Vec<u8>, u32, u32)>> {
                    if !args[key].is_string() {
                        return Ok(None);
                    }
                    Ok(Some((
                        clean_sticker(socialhub_client_core::decoded(&args[key])?)?,
                        args[format!("{key}_width")].as_u64().unwrap_or(512) as u32,
                        args[format!("{key}_height")].as_u64().unwrap_or(512) as u32,
                    )))
                };
                let (still, anim) = (part("still")?, part("anim")?);
                let emoji = args["emoji"].as_str().map(str::to_owned);
                use socialhub_client_core::stickers::Part;
                if op == "sticker_update" {
                    let id = arg(args, "id")?.to_owned();
                    self.authed(|c| c.sticker_update(&id, emoji.as_deref(), sticker_part(&anim)))?
                } else {
                    let pack = arg(args, "pack")?.to_owned();
                    let data = clean_sticker(bytes.context("missing_bytes")?.to_vec())?;
                    let (width, height) = (
                        args["width"].as_u64().unwrap_or(512) as u32,
                        args["height"].as_u64().unwrap_or(512) as u32,
                    );
                    self.authed(|c| {
                        c.sticker_add(
                            &pack,
                            Part {
                                data: &data,
                                width,
                                height,
                            },
                            emoji.as_deref(),
                            sticker_part(&still),
                            sticker_part(&anim),
                        )
                    })?
                }
            }
            "sticker_remove" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.sticker_remove(&id))?;
                json!({})
            }
            "telegram_sticker_set" => {
                let link = arg(args, "link")?.to_owned();
                self.authed(|c| c.telegram_sticker_set(&link))?
            }
            "telegram_pack_name" => {
                json!({"name": socialhub_client_core::stickers::telegram_pack_name(arg(args, "link")?)?})
            }
            "chat_reminder_set" => {
                let id = arg(args, "id")?;
                let removal = if args["done"] == true {
                    socialhub_client_core::reminders::Removal::Done
                } else {
                    socialhub_client_core::reminders::Removal::Cancel
                };
                self.authed(|c| c.set_chat_reminder(id, args["at"].as_str(), removal))?
            }
            // Private account settings, end-to-end encrypted (e.g. hide posts with AI media).
            // Birthdays (docs/specs/birthdays.md): the own settings and the ones received in cards.
            "birthday" => {
                let mut own = self.authed(|c| c.refresh_own_birthday())?;
                own["peers"] = self.client.peer_birthdays();
                own
            }
            "birthday_set" => {
                let change = args["change"].clone();
                self.authed(|c| c.set_own_birthday(&change))?
            }
            "preferences" => self.authed(|c| c.preferences())?,
            "preference_set" => {
                let key = arg(args, "key")?.to_owned();
                let value = args["value"].clone();
                self.authed(|c| c.set_preference(&key, value.clone()))?
            }
            // `{id, mark}`: going, interested or cleared, for any event (private, synced; the
            // audience sees it in the peer cards). `{audience}`: who sees it.
            "event_mark" => {
                let id = arg(args, "id")?.to_owned();
                let mark = args["mark"].as_str().map(str::to_owned);
                self.authed(|c| c.set_event_mark(&id, mark.as_deref()))?
            }
            // Check-ins (docs/specs/check-ins.md). `{id, starts_at?, ends_at?}`: "I'm here" at an
            // event (the window only for events the server can't read the time of).
            "event_checkin" => {
                let id = arg(args, "id")?.to_owned();
                let window = match (args["starts_at"].as_str(), args["ends_at"].as_str()) {
                    (Some(a), Some(b)) => Some((a.to_owned(), b.to_owned())),
                    _ => None,
                };
                self.authed(|c| {
                    c.event_checkin(&id, window.as_ref().map(|(a, b)| (a.as_str(), b.as_str())))
                })?
            }
            "event_checkout" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.event_checkout(&id))?
            }
            "event_checkin_own" => self.authed(|c| c.own_event_checkin())?,
            "event_checkins" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.event_checkins(&id))?
            }
            // `{space, title, audience, notify}`: "I'm here" at a saved space (peer cards only).
            "space_checkin" => {
                let space = arg(args, "space")?.to_owned();
                let title = args["title"].as_str().unwrap_or("").to_owned();
                let audience = arg(args, "audience")?.to_owned();
                let notify = args["notify"] == true;
                self.authed(|c| c.space_checkin(&space, &title, &audience, notify))?
            }
            "space_checkout" => self.authed(|c| c.space_checkout())?,
            "space_checkin_own" => self.authed(|c| c.own_space_checkin())?,
            "checkin_settings" => self.authed(|c| c.checkin_settings())?,
            "checkin_settings_set" => {
                let change = args["change"].clone();
                self.authed(|c| c.set_checkin_settings(&change))?
            }
            // Switching to another account: only the active one can be checked in.
            "checkins_end_all" => self.authed(|c| c.end_all_checkins())?,
            "event_audience" => {
                let audience = arg(args, "audience")?.to_owned();
                self.authed(|c| c.set_event_audience(&audience))?
            }
            // `{id, joined}`: join or leave a community listing (private, synced).
            "listing_join" => {
                let id = arg(args, "id")?.to_owned();
                let joined = args["joined"].as_bool().unwrap_or(false);
                self.authed(|c| c.join_listing(&id, joined))?
            }
            // Cross-posting public posts through the author's Buffer (crosspost.rs in the
            // client core). The key goes in once and never comes back out of the core.
            "buffer" => self.authed(|c| c.buffer())?,
            "buffer_connect" => {
                let key = arg(args, "key")?.to_owned();
                self.authed(|c| c.crosspost_connect(&key, opt(args, "provider").unwrap_or("buffer"), opt(args, "target").unwrap_or("")))?
            }
            "buffer_refresh" => self.authed(|c| c.buffer_refresh_account(opt(args, "id")))?,
            "buffer_choose" => {
                let defaults = args["defaults"].as_array().map(|ids| strings(ids));
                let mode = opt(args, "mode").map(str::to_owned);
                self.authed(|c| c.buffer_choose(defaults.as_deref(), mode.as_deref()))?
            }
            "buffer_disconnect" => self.authed(|c| c.buffer_disconnect_account(opt(args, "id")))?,
            "crosspost_check" => {
                let ids = strings(args["channels"].as_array().map(Vec::as_slice).unwrap_or(&[]));
                let text = opt(args, "text").unwrap_or("").to_owned();
                let media = args["media"].as_array().map(Vec::as_slice).unwrap_or(&[]);
                self.authed(|c| c.crosspost_check_prepared(&ids, &text, media))?
            }
            "crosspost" => {
                let id = arg(args, "post_id")?.to_owned();
                let ids = strings(args["channels"].as_array().map(Vec::as_slice).unwrap_or(&[]));
                let mode = arg(args, "mode")?.to_owned();
                self.authed(|c| c.crosspost(&id, &ids, &mode))?
            }
            "crosspost_retry" => {
                let id = arg(args, "post_id")?.to_owned();
                let ids = strings(args["channels"].as_array().map(Vec::as_slice).unwrap_or(&[]));
                self.authed(|c| c.crosspost_retry(&id, &ids))?
            }
            "crosspost_resume" => self.authed(|c| c.crosspost_resume())?,
            "crossposts" => {
                let id = arg(args, "post_id")?.to_owned();
                self.authed(|c| c.crossposts(&id))?
            }
            "reply_reminders" => self.authed(|c| c.get("/reply-reminders"))?,
            "reply_reminders_set" => self.authed(|c| {
                c.call(
                    "PUT",
                    "/reply-reminders",
                    Some(json!({"delay_minutes": args["delay_minutes"]})),
                    BTreeMap::new(),
                )
            })?,
            "push_key" => self.authed(|c| c.get("/push/key"))?,
            "push_subscribe" => {
                let id = arg(args, "id")?;
                let mut body = json!({"endpoint": arg(args, "endpoint")?, "p256dh": arg(args, "p256dh")?, "auth": arg(args, "auth")?});
                body["device_id"] = json!(self.client.device_id);
                self.authed(|c| {
                    c.call(
                        "PUT",
                        &format!("/push/subscriptions/{id}"),
                        Some(body.clone()),
                        BTreeMap::new(),
                    )
                })?
            }
            "push_unsubscribe" => {
                let id = arg(args, "id")?;
                self.authed(|c| {
                    c.call(
                        "DELETE",
                        &format!("/push/subscriptions/{id}"),
                        None,
                        BTreeMap::new(),
                    )
                })?
            }
            // Events and projects (docs/specs/events-projects.md). Views carry `item` (the body
            // without media manifests), `rsvp` and `audience_kind`; media go through
            // `post_media(id, index, part)` like posts.
            "events" => {
                let interests = opt(args, "interests").map(str::to_owned);
                let list = self.authed(|c| c.events_list(interests.as_deref()))?;
                self.item_page(list)?
            }
            "events_at_space" => {
                let space = arg(args, "space")?;
                let list = self.authed(|c| c.events_at_space(space))?;
                self.item_page(list)?
            }
            // `{title, starts_at?, lat_e6?, lon_e6?}`: "Is it one of these?" suggestions while
            // creating an event (at most five public events of other people).
            "events_similar" => {
                let title = arg(args, "title")?.to_owned();
                let starts = opt(args, "starts_at").map(str::to_owned);
                let point = match (args["lat_e6"].as_i64(), args["lon_e6"].as_i64()) {
                    (Some(lat), Some(lon)) => Some((lat, lon)),
                    _ => None,
                };
                let list = self.authed(|c| c.similar_events(&title, starts.as_deref(), point))?;
                self.item_page(list)?
            }
            // `{id}`: a conference's programme `{conference, sessions, generated_at}`.
            "event_schedule" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.event_schedule(&id))?
            }
            // `{q, limit?}`: upcoming events matching every word (sessions of conferences included).
            "events_search" => {
                let q = arg(args, "q")?.to_owned();
                let limit = args["limit"].as_u64().map(|n| n as u32);
                let list = self.authed(|c| c.events_search(&q, limit))?;
                self.item_page(list)?
            }
            "event_get" => {
                let id = arg(args, "id")?.to_owned();
                let view = self.authed(|c| c.event_get(&id))?;
                self.item_one(view)?
            }
            "item_get" => {
                let id = arg(args, "id")?.to_owned();
                let view = self.authed(|c| c.item_get(&id))?;
                self.item_one(view)?
            }
            // `{id, kind}`: a person's events or projects (profile tabs); `id` "me" for one's own.
            "author_items" => {
                let kind = arg(args, "kind")?.to_owned();
                let id = match arg(args, "id")? {
                    "me" => text_of(&self.client.account["id"])?,
                    other => other.to_owned(),
                };
                let list = self.authed(|c| c.author_items(&id, &kind))?;
                self.item_page(list)?
            }
            // `{kind, item, audience, invitees?, media?: [handle | {"keep": index}], id?}`:
            // create, or with `id` edit (a new signed revision).
            "item_create" | "item_update" => {
                let kind = arg(args, "kind")?.to_owned();
                let audience = arg(args, "audience")?.to_owned();
                let existing = if op == "item_update" {
                    Some(arg(args, "id")?.to_owned())
                } else {
                    None
                };
                let mut item = args["item"].clone();
                ensure!(item.is_object(), "invalid_item");
                let kept = existing
                    .as_ref()
                    .and_then(|id| self.post_media.get(id).cloned())
                    .unwrap_or_default();
                let mut media = vec![];
                let mut used = vec![];
                for h in args["media"].as_array().into_iter().flatten() {
                    if let Some(i) = h["keep"].as_u64() {
                        media.push(kept.get(i as usize).cloned().context("unknown_media")?);
                    } else {
                        let h = h.as_str().context("unknown_media")?;
                        media.push(
                            self.pending_media
                                .get(h)
                                .cloned()
                                .context("unknown_media")?,
                        );
                        used.push(h.to_owned());
                    }
                }
                if let Some(o) = item.as_object_mut() {
                    o.remove("media");
                }
                if !media.is_empty() {
                    item["media"] = json!(media);
                }
                let invitees: Vec<String> = args["invitees"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(|v| v.as_str().map(str::to_owned))
                    .collect();
                let r = self.authed(|c| {
                    c.item_write(
                        &kind,
                        item.clone(),
                        &audience,
                        &invitees,
                        existing.as_deref(),
                    )
                })?;
                for h in used {
                    self.pending_media.remove(&h);
                }
                self.client.persist()?;
                r
            }
            "item_delete" => {
                let id = arg(args, "id")?;
                let r = self.authed(|c| c.delete_post(id))?;
                self.post_media.remove(id);
                r
            }
            "event_rsvp" => {
                let (id, status) = (arg(args, "id")?, arg(args, "status")?);
                self.authed(|c| c.rsvp(id, status))?
            }
            // `{id, answers?: {question id: text}}`: sign up ("going") with the event's form;
            // the answers are sealed to the host here. Returns the `rsvp` state.
            "event_signup" => {
                let id = arg(args, "id")?.to_owned();
                let answers = args["answers"].clone();
                self.authed(|c| c.event_signup(&id, &answers))?
            }
            "event_leave" => self.authed(|c| c.leave_event(arg(args, "id")?))?,
            // The host's list, with each sign-up's answers opened on this device.
            "event_attendees" => {
                json!({"attendees":self.authed(|c| c.attendees(arg(args, "id")?))?})
            }
            // `{id, account, decision: accepted | declined}`: the host decides a sign-up.
            "event_decide" => {
                let (id, account, decision) = (
                    arg(args, "id")?.to_owned(),
                    arg(args, "account")?.to_owned(),
                    arg(args, "decision")?.to_owned(),
                );
                self.authed(|c| c.decide_signup(&id, &account, &decision))?
            }
            // `{id, accounts: [id…], decision, who?}`: accept or decline the requests the host saw,
            // and change who can join in the same step.
            "event_decide_all" => {
                let (id, decision) = (arg(args, "id")?.to_owned(), arg(args, "decision")?.to_owned());
                let accounts: Vec<String> = args["accounts"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(|v| v.as_str().map(str::to_owned))
                    .collect();
                let who = args["who"].as_str().map(str::to_owned);
                self.authed(|c| c.decide_signups(&id, &accounts, &decision, who.as_deref()))?
            }
            // The host's settings; `{id, who?}`: with `who`, changed first.
            "event_joining" => {
                let id = arg(args, "id")?.to_owned();
                let who = args["who"].as_str().map(str::to_owned);
                self.authed(|c| match &who {
                    Some(who) => c.set_event_joining(&id, who),
                    None => c.event_joining(&id),
                })?
            }
            "item_notices" => json!({"notices":self.authed(|c| c.item_notices())?}),
            "item_notices_seen" => {
                let ids: Vec<String> = args["ids"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(|v| v.as_str().map(str::to_owned))
                    .collect();
                self.authed(|c| c.item_notices_seen(&ids))?
            }
            // `{id}` → `{ics, filename}`: the calendar file of a readable event (no network
            // beyond reading the event itself).
            "event_ics" => {
                let id = arg(args, "id")?.to_owned();
                let view = self.authed(|c| c.event_get(&id))?;
                let ics = socialhub_client_core::items::event_ics(&view)?;
                let title: String = view["item"]["title"]
                    .as_str()
                    .unwrap_or("event")
                    .chars()
                    .map(|c| if c.is_alphanumeric() { c } else { '-' })
                    .take(60)
                    .collect();
                json!({"ics":ics,"filename":format!("{}.ics", title.trim_matches('-').to_lowercase())})
            }
            // "lu.ma" for "https://www.lu.ma/x": the label of an external link (no fetch).
            "link_host" => {
                json!({"host":socialhub_client_core::items::link_host(arg(args, "url")?)})
            }
            // `{lat?, lon?, limit?}`: nearest first around the reader's city (docs/reports/community-spaces-europe.md).
            "spaces" => {
                let near = args["lat"].as_f64().zip(args["lon"].as_f64());
                let limit = args["limit"].as_u64().unwrap_or(500) as u32;
                self.authed(|c| c.spaces_near(near, limit))?
            }
            "space_create" => self.authed(|c| c.write_space(None, args.clone()))?,
            "space_update" => {
                let id = arg(args, "id")?;
                self.authed(|c| c.write_space(Some(id), args["space"].clone()))?
            }
            "space_save" => self.authed(|c| c.save_space(arg(args, "id")?, args["saved"] == true))?,
            // Posts
            "shared_post" => {
                // A post shared into a chat: available, deleted or unavailable for this reader.
                let id = arg(args, "id")?;
                let mut r = self.authed(|c| c.shared_post(id))?;
                self.client.persist()?;
                if !r["post"].is_null() {
                    let mut found = json!({"posts":[r["post"].take()]});
                    strip_media(&mut self.post_media, &mut found);
                    r["post"] = found["posts"][0].take();
                }
                r
            }
            "post_get" => {
                let id = arg(args, "id")?;
                let mut r = self.authed(|c| c.post_get(id))?;
                self.client.persist()?;
                strip_media(&mut self.post_media, &mut r);
                r
            }
            "feed_page" => {
                let before = args["before"].as_i64();
                let limit = args["limit"].as_u64().unwrap_or(30) as u32;
                let mut r = self.authed(|c| c.feed_page(before, limit))?;
                self.client.persist()?;
                strip_media(&mut self.post_media, &mut r);
                r
            }
            // One person's posts (profile Posts tab); own posts carry their moderation state.
            "author_page" => {
                let id = arg(args, "id")?;
                let limit = args["limit"].as_u64().unwrap_or(30) as u32;
                let mut r = self.authed(|c| c.author_page(id, args["before"].as_i64(), limit))?;
                self.client.persist()?;
                strip_media(&mut self.post_media, &mut r);
                r
            }
            "post_profile_pin" => {
                let id = arg(args, "id")?;
                self.authed(|c| c.set_profile_pin(id, args["pinned"] == true))?
            }
            // Media for a post: encrypt and upload a file, then its preview/keyframes.
            "media_prepare" => {
                let data = &clean_media(bytes.context("missing_bytes")?, false)?;
                let manifest = self.authed(|c| {
                    let mut source = socialhub_client_core::media::MemorySource(data);
                    let m = c.prepare_media(&mut source, "post", None, None)?;
                    c.upload_media(&m, &mut socialhub_client_core::media::MemorySource(data))?;
                    Ok(m)
                })?;
                let handle = socialhub_client_core::uid();
                let out = json!({"handle":handle,"mime":manifest["mime"],"size":manifest["size"]});
                self.pending_media.insert(handle, manifest);
                out
            }
            "media_document" => {
                let handle = arg(args, "handle")?.to_owned();
                let filename = arg(args, "filename")?;
                let data = bytes.context("missing_bytes")?;
                let base = self.pending_media.get(&handle).cloned().context("unknown_media")?;
                let manifest = self.authed(|client| {
                    let mut manifest = base.clone();
                    client.add_post_document(&mut manifest, filename, data)?;
                    if let Some(pages) = args["pages"].as_u64().filter(|n| (1..=1_000_000).contains(n)) {
                        manifest["document"]["pages"] = json!(pages);
                    }
                    Ok(manifest)
                })?;
                self.pending_media.insert(handle, manifest);
                json!({})
            }
            "media_preview" | "media_keyframe" | "media_feed" | "media_poster" => {
                let handle = arg(args, "handle")?.to_owned();
                let data = clean_media(
                    bytes.context("missing_bytes")?,
                    self.ai_media.contains(&handle),
                )?;
                let base = self
                    .pending_media
                    .get(&handle)
                    .cloned()
                    .context("unknown_media")?;
                let manifest = self.authed(|c| {
                    let mut m = base.clone();
                    match op {
                        "media_preview" => c.add_preview(&mut m, &data)?,
                        "media_feed" => c.add_variant(&mut m, "feed", &data)?,
                        "media_poster" => c.add_variant(&mut m, "poster", &data)?,
                        _ => c.add_keyframes(&mut m, std::slice::from_ref(&data))?,
                    }
                    Ok(m)
                })?;
                self.pending_media.insert(handle.clone(), manifest);
                json!({"handle":handle})
            }
            // Stepwise upload with progress: `media_begin` (bytes = the processed file) returns
            // a handle and the chunk count; `media_upload_part` sends the next chunks and
            // reports `{done, total, complete}`; it resumes where the server left off.
            "post_audio_begin" => {
                let data = bytes.context("missing_bytes")?;
                let manifest = self.authed(|c| c.prepare_post_audio(data))?;
                let handle = socialhub_client_core::uid();
                let out = json!({"handle":handle,"chunks":manifest["chunk_count"]});
                self.pending_media.insert(handle.clone(), manifest);
                self.pending_bytes.insert(handle, data.to_vec());
                out
            }
            "media_begin" => {
                // `chat` (a conversation id): chat media, members only, expiring with chat media;
                // with `file: true` a voice message or any file (`chat_file`, up to 100 MB).
                let chat = args["chat"].as_str().map(str::to_owned);
                let scope = match (chat.is_some(), args["file"].as_bool() == Some(true)) {
                    (true, true) => "chat_file",
                    (true, false) => "chat",
                    _ => "post",
                };
                // Photos and videos lose their metadata here; `ai: true` (a public post's item
                // that the check found AI-generated) adds the marker to it and its variants.
                // Files and voice messages lose the metadata of every format the cleaner knows
                // (docs/specs/chat-files.md "Metadata"); any other file is sent unchanged.
                let ai = scope == "post" && args["ai"] == true;
                let raw = bytes.context("missing_bytes")?;
                let (data, metadata) = if scope == "chat_file" {
                    use socialhub_client_core::media_meta::files::{is_document, MAX_DOCUMENT_BYTES};
                    ensure!(
                        raw.len() as u64 <= MAX_DOCUMENT_BYTES || !is_document(
                            args["filename"].as_str().unwrap_or_default(),
                            args["mime"].as_str().unwrap_or_default(),
                            raw,
                        ),
                        "413: document_too_large"
                    );
                    let c = socialhub_client_core::media_meta::clean_file(raw);
                    (c.bytes, if c.removed { "removed" } else { "unchanged" })
                } else {
                    (clean_media(raw, ai)?, "removed")
                };
                // Exact media reuse (docs/specs/posting.md "Drafts"): the same processed file in
                // one of this account's drafts is used again instead of a second upload. The
                // fingerprint is the SHA-256 the sealed draft records carry; it never leaves the
                // core.
                if scope == "post" {
                    let sha = socialhub_client_core::post_drafts::media_sha256(&data);
                    let found = socialhub_client_core::post_drafts::find_draft_media(&self.drafts, &sha, data.len() as u64);
                    let provenance = args["ai_provenance"].as_str();
                    if let Some(found) = found.filter(|f| f["item"]["manifest"]["ai_provenance"]["source"].as_str() == provenance) {
                        let manifest = found["item"]["manifest"].clone();
                        let handle = socialhub_client_core::uid();
                        if found["item"]["disclosed"] == true {
                            for id in socialhub_client_core::media::object_ids(&manifest) {
                                self.disclosed_media.insert(id);
                            }
                        }
                        let out = json!({"handle":handle,"mime":manifest["mime"],"size":manifest["size"],"chunks":manifest["chunk_count"],"metadata":metadata,"reused":true});
                        self.draft_media.insert(handle.clone());
                        if ai {
                            self.ai_media.insert(handle.clone());
                        }
                        self.pending_media.insert(handle, manifest);
                        return Ok(out);
                    }
                }
                let mut manifest = self.authed(|c| {
                    c.prepare_media(
                        &mut socialhub_client_core::media::MemorySource(&data),
                        scope,
                        chat.as_deref(),
                        None,
                    )
                })?;
                let handle = socialhub_client_core::uid();
                let out = json!({"handle":handle,"mime":manifest["mime"],"size":manifest["size"],"chunks":manifest["chunk_count"],"metadata":metadata});
                if ai {
                    self.ai_media.insert(handle.clone());
                }
                if scope == "post" && matches!(args["ai_provenance"].as_str(), Some("c2pa" | "iptc")) {
                    manifest["ai_provenance"] = json!({"version":1,"source":args["ai_provenance"]});
                }
                self.pending_media.insert(handle.clone(), manifest);
                self.pending_bytes.insert(handle, data);
                out
            }
            "media_upload_part" => {
                let handle = arg(args, "handle")?.to_owned();
                let first = args["first"].as_u64().unwrap_or(0);
                let count = args["count"].as_u64().unwrap_or(8).clamp(1, 64);
                let manifest = self
                    .pending_media
                    .get(&handle)
                    .cloned()
                    .context("unknown_media")?;
                let data = self
                    .pending_bytes
                    .get(&handle)
                    .cloned()
                    .context("unknown_media")?;
                let (done, total, complete) = self.authed(|c| {
                    c.upload_media_part(
                        &manifest,
                        &mut socialhub_client_core::media::MemorySource(&data),
                        first,
                        count,
                    )
                })?;
                if complete {
                    self.pending_bytes.remove(&handle);
                }
                json!({"handle":handle,"done":done,"total":total,"complete":complete})
            }
            // The AI-generated check of an uploaded item of a public draft (the composer shows the
            // label before posting); the manifest with its key stays in the core.
            "media_ai_check" => {
                let handle = arg(args, "handle")?;
                let manifest = self
                    .pending_media
                    .get(handle)
                    .cloned()
                    .context("unknown_media")?;
                // The check sends the manifest with its keys: a post that is not public later
                // gets a copy under fresh keys.
                for id in socialhub_client_core::media::object_ids(&manifest) {
                    self.disclosed_media.insert(id);
                }
                self.authed(|c| c.media_ai_check(&manifest))?
            }
            "media_discard" | "media_forget" => {
                let handle = arg(args, "handle")?;
                self.pending_bytes.remove(handle);
                self.ai_media.remove(handle);
                self.draft_media.remove(handle);
                if let Some(manifest) = self.pending_media.remove(handle).filter(|_| op == "media_discard") {
                    let _ = self.authed(|c| c.discard_media(&manifest));
                }
                json!({})
            }
            // Profile images (accounts only, docs/specs/profile-images.md "Sizes"): `bytes` = the
            // large variant (≈2048 px), `small` (≈160) and `medium` (≈640) base64; all are
            // checked by the server before they are saved. Older apps send `thumb` (≈480) and a
            // ≈1280 px large one instead: that two-size picture is still saved.
            "private_profile_image_set_checked" => {
                let large = bytes.context("missing_bytes")?;
                let small = socialhub_client_core::decoded(&args["small"])?;
                let medium = socialhub_client_core::decoded(&args["medium"])?;
                // `same_picture`: Reposition, the same picture in a new crop (no past picture,
                // likes kept; docs/specs/profile-picture-history.md).
                if args["same_picture"] == true {
                    self.authed(|client| client.reposition_private_profile_image_checked(
                        &small, &medium, large, args.get("evidence"),
                    ))?
                } else {
                    self.authed(|client| client.set_private_profile_image_after_check(
                        &small, &medium, large, args.get("evidence"),
                    ))?
                }
            }
            "private_photo_attest_challenge" => {
                let key = arg(args, "key_id")?.to_owned();
                self.authed(|client| client.private_photo_attest_challenge(&key))?
            }
            "profile_image_set" => {
                let kind = arg(args, "kind")?.to_owned();
                let large = clean_media(bytes.context("missing_bytes")?, false)?;
                let variant =
                    |field: &str| clean_media(&socialhub_client_core::decoded(&args[field])?, false);
                // `same_person`: the on-device engine found the new private picture clearly shows
                // the verified person (docs/specs/profile-verification.md "Changing the picture").
                let same_person = args["same_person"].as_str().map(str::to_owned);
                let r = if let (Some(method), true) = (&same_person, kind == "private" && args["medium"].is_string()) {
                    let (small, medium) = (variant("small")?, variant("medium")?);
                    self.authed(|c| c.set_private_image_same_person(&small, &medium, &large, method))?
                } else if args["medium"].is_string() {
                    let (small, medium) = (variant("small")?, variant("medium")?);
                    self.authed(|c| c.set_profile_image_variants(
                        &kind, &[&small, &medium, &large], args["same_picture"] == true,
                        args["ai_provenance"].as_str(),
                    ))?
                } else {
                    let thumb = variant("thumb")?;
                    self.authed(|c| c.set_profile_image(&kind, &thumb, &large))?
                };
                if kind == "private" {
                    let _ = self.authed(|c| c.sync_peer_cards());
                }
                self.client.persist()?;
                r
            }
            // Profile picture likes and history (docs/specs/profile-picture-history.md). The bytes
            // of a listed picture come from `profile_image` with kind `picture:<id>`.
            "profile_pictures" => {
                let person = args["person"].as_str().unwrap_or("me").to_owned();
                self.authed(|c| c.profile_pictures(&person))?
            }
            "profile_picture_visibility" => {
                let (id, visibility) = (arg(args, "id")?.to_owned(), arg(args, "visibility")?.to_owned());
                let r = self.authed(|c| c.set_profile_picture_visibility(&id, &visibility))?;
                let _ = self.authed(|c| c.sync_peer_cards());
                self.client.persist()?;
                r
            }
            "profile_picture_delete" => {
                let id = arg(args, "id")?.to_owned();
                let r = self.authed(|c| c.delete_profile_picture(&id))?;
                let _ = self.authed(|c| c.sync_peer_cards());
                self.client.persist()?;
                r
            }
            "profile_picture_like" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.like_profile_picture(&id, args["liked"] != false))?
            }
            "profile_picture_likes" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.profile_picture_likes(&id))?
            }
            "profile_image_restore_previous" => {
                let r = self.authed(|c| c.restore_previous_profile_image())?;
                self.client.persist()?;
                r
            }
            "profile_image_remove" => {
                let kind = arg(args, "kind")?.to_owned();
                let r = self.authed(|c| c.remove_profile_image(&kind))?;
                if kind == "private" {
                    let _ = self.authed(|c| c.sync_peer_cards());
                }
                r
            }
            // Profile backgrounds (docs/specs/profile-images.md "Backgrounds"): card ≈640 px in
            // `card` (base64), header ≈1600 px as the bytes, and the visible areas (`crop`).
            "profile_background_set" => {
                let kind = arg(args, "kind")?.to_owned();
                let card = clean_media(&socialhub_client_core::decoded(&args["card"])?, false)?;
                let header = clean_media(bytes.context("missing_bytes")?, false)?;
                let crop = args["crop"].clone();
                let r = self.authed(|c| c.set_profile_background_with_provenance(&kind, &card, &header, &crop, args["ai_provenance"].as_str()))?;
                if kind == "private" {
                    let _ = self.authed(|c| c.sync_peer_cards());
                }
                self.client.persist()?;
                r
            }
            // The private background after the device's own nudity check (web worker, Apple
            // model): the core sends digests (plus App Attest `evidence` from the official Apple
            // apps) and the encrypted variants, never the picture.
            "private_profile_background_set_checked" => {
                // As given: the device checked (and an Apple app attested) exactly these bytes,
                // already stripped of metadata when they were prepared.
                let card = socialhub_client_core::decoded(&args["card"])?;
                let header = bytes.context("missing_bytes")?;
                let crop = args["crop"].clone();
                let r = self.authed(|c| {
                    c.set_private_profile_background_checked(&card, header, &crop, args.get("evidence"))
                })?;
                let _ = self.authed(|c| c.sync_peer_cards());
                self.client.persist()?;
                r
            }
            "profile_background_crop" => {
                let kind = arg(args, "kind")?.to_owned();
                let crop = args["crop"].clone();
                let r = self.authed(|c| c.set_profile_background_crop(&kind, &crop))?;
                if kind == "private" {
                    let _ = self.authed(|c| c.sync_peer_cards());
                }
                r
            }
            "profile_background_remove" => {
                let kind = arg(args, "kind")?.to_owned();
                let r = self.authed(|c| c.remove_profile_background(&kind))?;
                if kind == "private" {
                    let _ = self.authed(|c| c.sync_peer_cards());
                }
                r
            }
            "profile_background_status" => {
                let person = args["person"].as_str().unwrap_or("me").to_owned();
                self.authed(|c| c.profile_background_status(&person))?
            }
            // Profile verification: the app runs the check on this device and sends only the
            // signed result (docs/specs/profile-verification.md).
            "verification_status" => self.authed(|c| c.verification_status())?,
            "verification_submit" => {
                let sha = arg(args, "image_sha256")?.to_owned();
                let method = arg(args, "method")?.to_owned();
                let n = args["challenges"]
                    .as_u64()
                    .context("invalid_verification")? as u32;
                self.authed(|c| c.submit_verification(&sha, &method, n))?
            }
            "verification_remove" => self.authed(|c| c.remove_verification())?,
            "profile_image_status" => {
                let person = args["person"].as_str().unwrap_or("me").to_owned();
                self.authed(|c| c.profile_image_status(&person))?
            }
            "profile_photo_confirm" => {
                let person = arg(args, "person")?.to_owned();
                let check = arg(args, "check_id")?.to_owned();
                // `answer`: yes, no or unsure; older callers send `looks_like_them`.
                let answer = match (args["answer"].as_str(), args["looks_like_them"].as_bool()) {
                    (Some(a), _) => a.to_owned(),
                    (None, Some(yes)) => if yes { "yes" } else { "no" }.to_owned(),
                    _ => bail!("missing_answer"),
                };
                self.authed(|c| c.answer_photo_question(&person, &check, &answer))?
            }
            "photo_questions" => self.authed(|c| c.photo_questions())?,
            // Interests (docs/specs/interests.md): check a custom tag before saving it, and
            // replace the public interests. Private interests are the shared field `interests`.
            "interest_check" => {
                let (tag, kind) = (arg(args, "tag")?.to_owned(), arg(args, "kind")?.to_owned());
                self.authed(|c| c.interest_check(&tag, &kind))?
            }
            "public_interests_set" => {
                let (ids, custom) = (args["ids"].clone(), args["custom"].clone());
                self.authed(|c| c.public_interests_set(&ids, &custom))?
            }
            // Strikes, restrictions and hidden-post notices (Settings → Moderation status; the
            // composer uses only the restriction dates).
            "moderation_status" => self.authed(|c| c.get("/me/moderation"))?,
            // "This is wrong": one request per freeze for a human review: `{note}`.
            "moderation_freeze_review" => {
                let note = args["note"].as_str().unwrap_or_default();
                self.authed(|c| c.post_json("/me/moderation/freeze/review", json!({"note":note})))?
            }
            // The author has seen these hidden-post notices: `{ids}`.
            "moderation_notices_seen" => {
                let ids = args["ids"].clone();
                ensure!(ids.is_array(), "invalid_ids");
                self.authed(|c| c.post_json("/me/moderation/notices/seen", json!({"ids":ids})))?
            }
            // What is left of the plan's posting quotas, for the composer's quota line.
            "post_quota" => self.authed(|c| c.post_quota())?,
            // Paid plans (docs/specs/subscriptions.md "Payments"): the plan, its subscription and
            // the catalog; every client may read them.
            "my_limits" => self.authed(|c| c.my_limits())?,
            "billing_status" => self.authed(|c| c.get("/me/billing"))?,
            // Stripe (Checkout, the portal) only from the web app; the Apple apps sell through
            // In-App Purchase instead (owner decision, 14 Dec 2026).
            "billing_checkout" | "billing_portal" | "billing_return" if self.platform != "web" => {
                bail!("billing_not_in_app")
            }
            "billing_apple_transaction" if self.platform == "web" => bail!("billing_not_on_web"),
            // A StoreKit 2 transaction (JWS) after a purchase, a restore or an update: the
            // server verifies it with Apple and applies the plan; returns the billing status.
            "billing_apple_transaction" => {
                let jws = arg(args, "signed_transaction")?.to_owned();
                ensure!(jws.len() <= 64 * 1024 && jws.split('.').count() == 3, "invalid_transaction");
                let body = json!({"signed_transaction": jws});
                self.authed(|c| c.post_json("/billing/apple/transactions", body.clone()))?
            }
            // The launch promo's welcome note was shown (once, for every device).
            "billing_welcome_seen" => {
                self.authed(|c| c.post_json("/me/billing/welcome-seen", json!({})))?
            }
            "billing_checkout" => {
                let body = json!({"plan": arg(args, "plan")?, "interval": arg(args, "interval")?});
                self.authed(|c| c.post_json("/billing/checkout", body.clone()))?
            }
            "billing_portal" => self.authed(|c| c.post_json("/billing/portal", json!({})))?,
            // Back from Checkout (`session_id` in the return URL).
            "billing_return" => {
                let session = arg(args, "session")?.to_owned();
                ensure!(
                    session.starts_with("cs_") && session.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_'),
                    "invalid_session"
                );
                self.authed(|c| c.get(&format!("/billing/checkout/{session}")))?
            }
            "post" => {
                let text = arg(args, "text")?.to_owned();
                let audience = arg(args, "audience")?.to_owned();
                let place = (!args["location"].is_null()).then(|| args["location"].clone());
                let parent = opt(args, "parent");
                let video_minutes = args["video_minutes"].as_u64();
                // Paid partnership label (public: shown by the server; private: in the body).
                let paid = args["paid_partnership"].as_bool();
                // A post from a synced draft (docs/specs/posting.md "Drafts"): its objects are
                // used as they are unless another draft shares them, a post already uses them or
                // their key was disclosed and this post is not public; then it posts copies.
                let draft = args["draft"].as_str().map(str::to_owned);
                let mut items = vec![];
                for h in args["media"].as_array().into_iter().flatten() {
                    let h = h.as_str().context("unknown_media")?;
                    let manifest = self.pending_media.get(h).cloned().context("unknown_media")?;
                    let disclosed = socialhub_client_core::media::object_ids(&manifest)
                        .iter()
                        .any(|id| self.disclosed_media.contains(id));
                    items.push((manifest, disclosed, self.draft_media.contains(h)));
                }
                let needs_check = draft.is_some() || items.iter().any(|(_, d, k)| *d || *k);
                let manifests = if needs_check && !items.is_empty() {
                    let shared = if self.client.is_anonymous() { Default::default() } else {
                        self.authed(|c| c.draft_shared_objects(draft.as_deref()))?
                    };
                    self.authed(|c| c.media_for_post(&items, &audience, &shared).map(|(m, _)| m))?
                } else {
                    items.into_iter().map(|(m, _, _)| m).collect()
                };
                let mut media = vec![];
                for (index, mut manifest) in manifests.into_iter().enumerate() {
                    socialhub_client_core::media::attach_drawing(&mut manifest, &args["drawings"][index])?;
                    if manifest["mime"] == "audio/wav" {
                        let transcript = &args["audio_transcript"];
                        socialhub_client_core::media::attach_post_transcript(&mut manifest, transcript)?;
                    }
                    media.push(manifest);
                }
                let r = self.authed(|c| {
                    let mut payload = json!({"text":text});
                    if let Some(place) = &place {
                        payload["location"] = socialhub_client_core::timeline::location(
                            arg(place, "precision")?,
                            arg(place, "label")?,
                            place["lat_e6"].as_i64().context("invalid_coordinates")?,
                            place["lon_e6"].as_i64().context("invalid_coordinates")?,
                        )?;
                    }
                    if !media.is_empty() {
                        payload["media"] = json!(media);
                    }
                    if !args["poll"].is_null() {
                        payload["poll"] = args["poll"].clone();
                    }
                    if let Some(paid) = paid {
                        payload["paid_partnership"] = json!(paid);
                    }
                    c.post_payload_with_schedule(payload.clone(), &audience, parent, video_minutes, args["schedule_at"].as_str())
                })?;
                for h in args["media"].as_array().into_iter().flatten() {
                    if let Some(h) = h.as_str() {
                        self.pending_media.remove(h);
                        self.draft_media.remove(h);
                    }
                }
                self.client.persist()?;
                // Posted (or waiting for an answer): the draft is done on every device. A
                // blocked post keeps it, so the author can edit and try again.
                if let Some(id) = draft.filter(|_| r["status"] != "blocked") {
                    let _ = self.authed(|c| c.delete_post_draft(&id, true));
                    self.forget_draft(&id);
                }
                r
            }
            // Synced drafts (docs/specs/posting.md "Drafts"). The UI sees each draft without its
            // keys: media items carry a `handle` once the draft is opened.
            "post_drafts" => {
                let list = self.authed(|c| c.post_drafts())?;
                self.drafts = list.clone();
                json!(list
                    .as_array()
                    .into_iter()
                    .flatten()
                    .map(|d| json!({"id":d["id"],"revision":d["revision"],"draft":draft_view(&d["draft"], &BTreeMap::new())}))
                    .collect::<Vec<_>>())
            }
            "post_draft_open" => {
                let id = arg(args, "id")?;
                let found = |l: &Value| l.as_array().and_then(|l| l.iter().find(|d| d["id"] == id)).cloned();
                let entry = match found(&self.drafts) {
                    Some(d) => d,
                    None => {
                        self.drafts = self.authed(|c| c.post_drafts())?;
                        found(&self.drafts).context("404: draft_not_found")?
                    }
                };
                let draft = &entry["draft"];
                let mut handles = BTreeMap::new();
                let items = draft["media"]
                    .as_array()
                    .cloned()
                    .unwrap_or_default()
                    .into_iter()
                    .chain(draft["audio"].is_object().then(|| draft["audio"].clone()));
                for item in items {
                    let manifest = item["manifest"].clone();
                    let Some(object) = manifest["object_id"].as_str().map(str::to_owned) else { continue };
                    let handle = socialhub_client_core::uid();
                    if item["disclosed"] == true {
                        for id in socialhub_client_core::media::object_ids(&manifest) {
                            self.disclosed_media.insert(id);
                        }
                    }
                    self.draft_media.insert(handle.clone());
                    self.pending_media.insert(handle.clone(), manifest);
                    handles.insert(object, handle);
                }
                json!({"id":entry["id"],"revision":entry["revision"],"draft":draft_view(draft, &handles)})
            }
            "post_draft_save" => {
                let id = args["id"].as_str().map(str::to_owned);
                let revision = args["revision"].as_u64().unwrap_or(0);
                let mut draft = args["draft"].clone();
                let resolve = |item: &mut Value, s: &Self| -> Result<()> {
                    let handle = item["handle"].as_str().context("unknown_media")?.to_owned();
                    let manifest = s.pending_media.get(&handle).cloned().context("unknown_media")?;
                    let disclosed = socialhub_client_core::media::object_ids(&manifest)
                        .iter()
                        .any(|id| s.disclosed_media.contains(id));
                    let o = item.as_object_mut().context("invalid_draft")?;
                    o.remove("handle");
                    o.insert("manifest".into(), manifest);
                    if disclosed {
                        o.insert("disclosed".into(), json!(true));
                    }
                    Ok(())
                };
                for item in draft["media"].as_array_mut().into_iter().flatten() {
                    resolve(item, self)?;
                }
                if draft["audio"].is_object() {
                    resolve(&mut draft["audio"], self)?;
                }
                let mut saved = self.authed(|c| c.save_post_draft(id.as_deref(), revision, &draft))?;
                // Media left out because their objects are gone: named by the handles the UI used.
                let gone: BTreeSet<String> = saved["dropped_objects"].as_array().into_iter().flatten().filter_map(|v| v.as_str().map(str::to_owned)).collect();
                let handles: Vec<String> = self.pending_media.iter()
                    .filter(|(_, m)| m["object_id"].as_str().is_some_and(|o| gone.contains(o)))
                    .map(|(h, _)| h.clone())
                    .collect();
                if let Some(o) = saved.as_object_mut() {
                    o.remove("dropped_objects");
                    o.insert("dropped_handles".into(), json!(handles));
                }
                // The listing keeps what was stored (without the dropped media).
                if !gone.is_empty() {
                    if let Some(items) = draft["media"].as_array_mut() {
                        items.retain(|i| !i["manifest"]["object_id"].as_str().is_some_and(|o| gone.contains(o)));
                    }
                    if draft["audio"]["manifest"]["object_id"].as_str().is_some_and(|o| gone.contains(o)) {
                        draft["audio"] = Value::Null;
                    }
                }
                // Keep the listing current, so reuse finds what was just saved.
                if let Some(list) = self.drafts.as_array_mut() {
                    list.retain(|d| d["id"] != saved["id"]);
                    let mut stored = draft.clone();
                    stored["v"] = json!(1);
                    list.insert(0, json!({"id":saved["id"],"revision":saved["revision"],"draft":stored}));
                }
                saved
            }
            "post_draft_delete" => {
                let id = arg(args, "id")?.to_owned();
                // Objects an open composer still holds (by handle) are kept for it.
                let held: BTreeSet<String> = self
                    .pending_media
                    .values()
                    .flat_map(socialhub_client_core::media::object_ids)
                    .collect();
                let refs = self
                    .drafts
                    .as_array()
                    .and_then(|l| l.iter().find(|d| d["id"] == id.as_str()))
                    .map(|d| socialhub_client_core::post_drafts::draft_object_refs(&d["draft"]))
                    .unwrap_or_default();
                self.authed(|c| c.delete_post_draft(&id, false))?;
                for object in refs.iter().filter(|o| !held.contains(*o)) {
                    let path = format!("/media/{object}");
                    let _ = self.authed(|c| c.call("DELETE", &path, None, std::collections::BTreeMap::new()));
                }
                self.forget_draft(&id);
                json!({"deleted":true})
            }
            "post_poll" => {
                let id = arg(args, "id")?;
                if self.signed_in {
                    self.authed(|c| c.post_poll(id))?
                } else {
                    self.client.post_poll(id)?
                }
            }
            "post_poll_vote" => {
                let answers: Vec<i32> = serde_json::from_value(args["answers"].clone())?;
                self.authed(|c| c.vote_in_post_poll(arg(args, "id")?, &answers))?
            }
            "scheduled_posts" => self.authed(|c| c.scheduled_posts())?,
            "post_reschedule" => self.authed(|c| c.update_scheduled_post(arg(args, "id")?, arg(args, "scheduled_at")?, args["text"].as_str()))?,
            "post_schedule_cancel" => self.authed(|c| c.cancel_scheduled_post(arg(args, "id")?))?,
            "post_delete" => {
                let id = arg(args, "id")?;
                let r = self.authed(|c| c.delete_post(id))?;
                self.post_media.remove(id);
                r
            }
            // Report a post (a private post discloses only its own content key), a profile or
            // a chat message (the text the reporter sees).
            "report" => {
                let kind = arg(args, "kind")?;
                let id = arg(args, "id")?;
                let reason = args["reason"]
                    .as_str()
                    .or(args["category"].as_str())
                    .context("missing_reason")?;
                let note = args["note"].as_str().unwrap_or("");
                if kind == "post" {
                    // `category` (harassment, hate, violence, sexual, spam, other) gets the
                    // answer at once; `hide: false` keeps the post in the reporter's feed.
                    match args["category"].as_str() {
                        Some(category) => {
                            let hide = args["hide"] != false;
                            self.authed(|c| c.report_post_as(id, category, note, hide))?
                        }
                        None => self.authed(|c| c.report_post(id, reason, note))?,
                    }
                } else {
                    // Message reports may carry the reporter's decrypted images (a sticker's
                    // still frame), base64 PNG/JPEG/WebP, at most four.
                    let images: Vec<Value> = args["images"]
                        .as_array()
                        .map(|a| a.iter().take(4).cloned().collect())
                        .unwrap_or_default();
                    let evidence =
                        json!({"text":args["text"],"chat_id":args["chat_id"],"images":images});
                    // What this device can prove (message franking) is added here.
                    self.authed(|c| match kind {
                        "message" | "message_request" => {
                            c.report_message(kind, id, reason, note, evidence.clone())
                        }
                        _ => c.report(kind, id, reason, note, evidence.clone()),
                    })?
                }
            }
            "post_hide" => {
                let id = arg(args, "id")?;
                self.authed(|c| c.hide_post(id))?
            }
            "post_report_receipt" => {
                let id = arg(args, "id")?;
                self.authed(|c| c.post_report_receipt(id))?
            }
            "post_replies" => {
                let id = arg(args, "id")?;
                let mut r = self.authed(|c| c.replies_page(id, args["before"].as_i64(), 50))?;
                self.client.persist()?;
                strip_media(&mut self.post_media, &mut r);
                r
            }
            // A removal request (DSA Art. 16 notice): open to anyone, no account needed.
            "removal_request" => self.client.removal_request(
                arg(args, "about")?,
                arg(args, "reason")?,
                arg(args, "explanation")?,
                arg(args, "email")?,
                args["good_faith"] == true,
            )?,
            "catalog_removal_request" => self.client.post_json("/notices", json!({
                "target": args["target"], "reason": arg(args,"reason")?,
                "explanation": arg(args,"explanation")?, "email": args["email"], "good_faith": args["good_faith"],
            }))?,
            // The reporter disagrees with the answer: a person reviews the report.
            "report_human_review" => {
                let (id, note) = (arg(args, "id")?, args["note"].as_str().unwrap_or(""));
                self.authed(|c| c.report_human_review(id, note))?
            }
            // The author appeals a strike or removal of a post or comment.
            "post_appeal" => {
                let (id, note) = (arg(args, "id")?, args["note"].as_str().unwrap_or(""));
                self.authed(|c| c.appeal_post(id, note))?
            }
            "post_edit_history" => {
                let id = arg(args, "id")?;
                if self.signed_in {
                    self.authed(|c| c.post_edit_history(id))?
                } else {
                    self.client.post_edit_history(id)?
                }
            }
            // Edit one's post or comment: `{id, text?, location? (null removes),
            // paid_partnership?}`; media stay.
            "post_edit" => {
                let id = arg(args, "id")?.to_owned();
                let mut changes = serde_json::Map::new();
                for k in ["text", "location", "paid_partnership"] {
                    if let Some(v) = args.get(k) {
                        changes.insert(k.into(), v.clone());
                    }
                }
                let changes = Value::Object(changes);
                let r = self.authed(|c| c.edit_post(&id, &changes))?;
                self.post_media.remove(&id);
                r
            }
            // Set or clear the paid partnership label (answers `needs_paid_promotion_answer`).
            "post_paid_partnership" => {
                let id = arg(args, "id")?.to_owned();
                let paid = args["paid_partnership"]
                    .as_bool()
                    .context("missing_paid_partnership")?;
                self.authed(|c| c.set_paid_partnership(&id, paid))?
            }
            // The post's author deletes any comment under it: `{post, id}`.
            "comment_delete" => {
                let (post, id) = (arg(args, "post")?, arg(args, "id")?);
                self.authed(|c| c.delete_comment(post, id))?
            }
            "post_like" => self.authed(|c| c.like(arg(args, "id")?, args["like"] == true))?,
            // Change who can see one's own post (public, met, close; any direction).
            "post_audience" => {
                let id = arg(args, "id")?.to_owned();
                let audience = arg(args, "audience")?.to_owned();
                let r = self.authed(|c| c.change_post_audience(&id, &audience))?;
                self.post_media.remove(&id);
                r
            }
            // A share link: `{url_path, key?}`; the UI puts the key only into the fragment.
            "post_share_link" => self.authed(|c| c.post_share_link(arg(args, "id")?))?,
            "post_stop_sharing" => {
                let id = arg(args, "id")?.to_owned();
                let r = self.authed(|c| c.stop_sharing_post(&id))?;
                self.post_media.remove(&id);
                r
            }
            // Stable short links (docs/specs/short-links.md): `{code}`, and `{kind, id}` for a code
            // (no sign-in needed to open one).
            "short_link_create" => {
                let (kind, id) = (arg(args, "kind")?.to_owned(), arg(args, "id")?.to_owned());
                let code = self.authed(|c| c.short_link(&kind, &id))?;
                json!({"code": code})
            }
            "short_link_resolve" => self.client.resolve_short_link(arg(args, "code")?)?,
            // Open a post shared by link; works without an account (no session needed).
            "shared_post_open" => {
                let token = arg(args, "token")?.to_owned();
                let key = args["key"].clone();
                let view = self.client.open_shared_post(&token, &key)?;
                let id = view["id"].as_str().unwrap_or("").to_owned();
                let mut page = json!({"posts":[view]});
                page["posts"][0]["media"] = page["posts"][0]["body"]["media"].clone();
                page["posts"][0]["text"] = page["posts"][0]["body"]["text"].clone();
                page["posts"][0]["location"] = page["posts"][0]["body"]["location"].clone();
                strip_media(&mut self.post_media, &mut page);
                self.shared_links.insert(id, token);
                page["posts"][0].take()
            }
            // ---- Media sync (docs/specs/media-sync.md) ----------------------------------------
            // `{kind, size, network, settings, known}` → `{policy: "auto"|"tap"}` (no sign-in).
            "media_policy" => {
                let size = args["size"].as_u64().unwrap_or(0);
                let policy = socialhub_client_core::media_sync::media_policy(
                    args["kind"].as_str().unwrap_or("file"),
                    size,
                    args["network"].as_str().unwrap_or("wifi"),
                    &args["settings"],
                    args["known"].as_bool().unwrap_or(false),
                );
                json!({"policy": policy, "defaults": socialhub_client_core::media_sync::default_settings()})
            }
            // `{native, force?}`: register this device; `{native, native_devices, devices}`.
            "media_device_seen" => {
                let native = args["native"].as_bool().unwrap_or(false);
                let force = args["force"].as_bool().unwrap_or(false);
                self.authed(|c| c.media_device_seen(native, force))?
            }
            "media_devices" => self.authed(|c| c.media_devices())?,
            // `{chat?}`: every media item of the local history, newest first.
            "media_items" => {
                self.signed_in()?;
                self.client.media_items(opt(args, "chat"))?
            }
            // `{chat, message, index}`: this native device stored the item.
            "media_ack" => {
                let (chat, message, index) = media_item_args(args)?;
                self.authed(|c| c.media_ack(&chat, &message, index))?
            }
            // `{items: [{chat, message, index}]}`: ask the account's other devices.
            "media_request" => {
                let mut items = vec![];
                for item in args["items"].as_array().context("missing_items")? {
                    items.push(media_item_args(item)?);
                }
                json!({"requests": self.authed(|c| c.media_request(&items, None))?})
            }
            "media_requested" => {
                self.signed_in()?;
                let (chat, message, index) = media_item_args(args)?;
                json!({"requested": self.client.media_requested(&chat, &message, index)})
            }
            "media_requests" => self.authed(|c| c.media_requests())?,
            // `{to_device, chat, message, index, part}` with the bytes of one size; sizes other
            // than `full` are kept until `full` arrives, which uploads them all.
            "media_refill" => {
                let (chat, message, index) = media_item_args(args)?;
                let to = arg(args, "to_device")?.to_owned();
                let part = arg(args, "part")?.to_owned();
                ensure!(socialhub_client_core::media_sync::PARTS.contains(&part.as_str()), "invalid_media_part");
                let key = format!("{to}@{chat}/{message}/{index}");
                let data = bytes.context("missing_bytes")?.to_vec();
                if self.refill_parts.keys().any(|(k, _)| k != &key) {
                    self.refill_parts.retain(|(k, _), _| k == &key);
                }
                self.refill_parts.insert((key.clone(), part.clone()), data);
                if part != "full" {
                    json!({"pending": true})
                } else {
                    let parts: BTreeMap<String, Vec<u8>> = std::mem::take(&mut self.refill_parts)
                        .into_iter()
                        .filter(|((k, _), _)| k == &key)
                        .map(|((_, p), v)| (p, v))
                        .collect();
                    self.authed(|c| c.media_refill(&to, &chat, &message, index, &parts))?
                }
            }
            "media_refills_apply" => self.authed(|c| c.media_refills_apply())?,
            // `{have: ["chat/message/index", …]}`: items this device already stores.
            "media_transfer_start" => {
                let have = have_args(args);
                self.authed(|c| c.media_transfer_start(&have))?
            }
            "media_transfer_status" => {
                let have = have_args(args);
                self.authed(|c| c.media_transfer_status(&have))?
            }
            "media_transfer_finish" => {
                self.authed(|c| c.media_transfer_finish())?;
                json!({})
            }
            // History an older app version sent here; new transfers need approval
            // (`history_transfer_*`). The unapproved `history_export` is no longer an op.
            "history_import" => self.authed(|c| c.history_import())?,
            // Device-owned history (docs/specs/chat-history.md). The platform calls `relay_ack`
            // only after it committed the journal of the call that stored the packets.
            "relay_ack_pending" => json!(self.signed_in && self.client.relay_ack_pending()),
            "relay_ack" => {
                if !self.signed_in || !self.client.relay_ack_pending() {
                    json!({"acked": 0})
                } else {
                    self.authed(|c| c.flush_relay_acks())?
                }
            }
            // `{create}`: the recovery key (shown once to save; it never leaves the device).
            "chat_backup_key" => {
                let create = args["create"] == true;
                self.authed(|c| c.chat_backup_key(create))?
            }
            "chat_backup_status" => self.authed(|c| c.chat_backup_status())?,
            // The user saved the last file from `chat_backup_file`.
            "chat_backup_saved" => self.authed(|c| c.chat_backup_saved())?,
            "chat_backup_upload" => {
                let with_media = args["with_media"].as_bool();
                self.authed(|c| c.chat_backup_upload(with_media))?
            }
            "chat_backup_media_put" => {
                let chat = arg(args, "chat")?.to_owned();
                let message = arg(args, "message")?.to_owned();
                let index = args["index"].as_u64().context("invalid_backup_media")? as usize;
                let data = bytes.context("media_required")?.to_vec();
                self.authed(|c| c.chat_backup_media_put(&chat, &message, index, &data))?
            }
            "chat_backup_media_list" => self.authed(|c| c.chat_backup_media_list())?,
            "chat_backup_media_get" => {
                let key = arg(args, "key")?.to_owned();
                let blob = args["blob"].clone();
                self.authed(|c| c.chat_backup_media_get(&blob, &key))?
            }
            "chat_backup_cloud_off" => self.authed(|c| c.chat_backup_cloud_off())?,
            // `{key}` with the file's bytes.
            "chat_backup_restore" => {
                let key = arg(args, "key")?.to_owned();
                let data = bytes.context("backup_file_required")?.to_vec();
                self.authed(|c| c.chat_backup_restore(&data, &key))?
            }
            "chat_backup_restore_cloud" => {
                let key = arg(args, "key")?.to_owned();
                self.authed(|c| c.chat_backup_restore_cloud(&key))?
            }
            "history_transfer_request" => self.authed(|c| c.history_transfer_request())?,
            "history_transfer_status" => self.authed(|c| c.history_transfer_status())?,
            "history_transfer_cancel" => {
                self.authed(|c| c.history_transfer_cancel())?;
                json!({})
            }
            "history_transfer_requests" => self.authed(|c| c.history_transfer_requests())?,
            "history_transfer_approve" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.history_transfer_approve(&id))?
            }
            "history_transfer_decline" => {
                let id = arg(args, "id")?.to_owned();
                self.authed(|c| c.history_transfer_decline(&id))?;
                json!({})
            }
            // Merges into the journal; the platform commits, then calls `..._complete`.
            "history_transfer_import" => self.authed(|c| c.history_transfer_import())?,
            "history_transfer_complete" => self.authed(|c| c.history_transfer_complete())?,
            _ => bail!("unknown_op"),
        })
    }
    fn item_page(&mut self, list: Value) -> Result<Value> {
        self.client.persist()?;
        let mut page = json!({"posts":list});
        strip_media(&mut self.post_media, &mut page);
        Ok(json!({"items":page["posts"].take()}))
    }
    fn item_one(&mut self, view: Value) -> Result<Value> {
        let mut page = self.item_page(json!([view]))?;
        Ok(page["items"][0].take())
    }
    /// Best effort: publish this device's peer card to one peer.
    fn publish_card(&mut self, peer: &Value) {
        if let Some(peer) = peer.as_str() {
            if self.client.publish_peer_card(peer).unwrap_or(false) {
                let _ = self.client.persist();
            }
        }
    }
    /// A profile image's bytes (`person` "me" or an account id; `kind` public/private;
    /// `size` small/medium/large, `thumb` = small). A private image is verified against its
    /// server check.
    pub fn profile_image(&mut self, person: &str, kind: &str, size: &str) -> Result<Vec<u8>> {
        // `picture:<id>`: any listed picture, past ones included (profile-picture-history.md).
        if let Some(picture) = kind.strip_prefix("picture:") {
            return self.authed(|c| c.profile_picture_image(person, picture, size));
        }
        self.authed(|c| c.profile_image(person, kind, size))
    }
    /// Bytes of a profile background (`size`: "card" or "header"); a private one is decrypted.
    pub fn profile_background(&mut self, person: &str, kind: &str, size: &str) -> Result<Vec<u8>> {
        self.authed(|c| c.profile_background(person, kind, size))
    }
    /// Decrypted bytes of a post's media item (`part`: "full" or "preview").
    pub fn post_media(&mut self, post: &str, index: usize, part: &str) -> Result<Vec<u8>> {
        // A restored feed can draw its cached preview before this session has fetched manifests.
        if !self.post_media.contains_key(post) && !self.shared_links.contains_key(post) {
            self.call("post_get", &json!({"id": post}), None)?;
        }
        let manifest = self
            .post_media
            .get(post)
            .and_then(|m| m.get(index))
            .cloned()
            .context("unknown_media")?;
        // "thumb" (≈480, alias "preview"), "feed" (≈1280), "poster" (a video's full poster),
        // "full" (the file itself); a missing variant falls back to the next larger one.
        let pick = |field: &str| (!manifest[field].is_null()).then(|| manifest[field].clone());
        let target = match part {
            "document" => Some(pick("document").context("document_not_found")?),
            "thumb" | "preview" => pick("preview").or_else(|| pick("feed")),
            "feed" => pick("feed").or_else(|| pick("poster")),
            "poster" => pick("poster").or_else(|| pick("feed")),
            _ => None,
        }
        .unwrap_or(manifest);
        if let Some(token) = self.shared_links.get(post).cloned() {
            let mut out = vec![];
            self.client.shared_post_media(&token, &target, &mut |b| {
                out.extend_from_slice(b);
                Ok(())
            })?;
            return Ok(out);
        }
        self.authed(|c| {
            let mut out = vec![];
            c.download_media(
                &target,
                &mut |b| {
                    out.extend_from_slice(b);
                    Ok(())
                },
                &mut socialhub_client_core::media::NoCache,
            )?;
            Ok(out)
        })
    }
    /// A group photo's bytes (`size` thumb/large), verified against its image check.
    pub fn group_photo(&mut self, chat: &str, size: &str) -> Result<Vec<u8>> {
        self.authed(|c| c.group_photo(chat, size))
    }
    /// One size of a chat photo or video (`part`: thumb, feed, poster, full), decrypted.
    pub fn chat_media(
        &mut self,
        chat: &str,
        message: &str,
        index: usize,
        part: &str,
    ) -> Result<Vec<u8>> {
        self.authed(|c| c.chat_media(chat, message, index, part))
    }
    pub fn chat_file(&mut self, chat: &str, message: &str) -> Result<Vec<u8>> {
        self.authed(|c| c.download_chat_file(chat, message))
    }

    /// An encrypted backup file of this device's history (docs/specs/chat-history.md), sealed
    /// with the device's recovery key; works offline.
    pub fn chat_backup_file(&mut self) -> Result<Vec<u8>> {
        self.signed_in()?;
        Ok(self.client.chat_backup_file()?.0)
    }

    /// Decrypted part of a received own-pack sticker (`part`: media, still or anim).
    pub fn chat_sticker(&mut self, chat: &str, message: &str, part: &str) -> Result<Vec<u8>> {
        self.authed(|c| c.chat_sticker_bytes(chat, message, part))
    }

    /// Decrypted artwork of a library sticker (`part`: main, still or anim).
    pub fn sticker_bytes(&mut self, id: &str, part: &str) -> Result<Vec<u8>> {
        self.authed(|c| c.sticker_bytes(id, part))
    }

    /// One part of an opened draft's media item (`part`: `file`, `preview`, `feed`, `poster` or
    /// `document`), decrypted here, for a device that has no copy of its own
    /// (docs/specs/posting.md "Drafts").
    pub fn draft_media(&mut self, handle: &str, part: &str) -> Result<Vec<u8>> {
        let manifest = self
            .pending_media
            .get(handle)
            .cloned()
            .context("unknown_media")?;
        let part = match part {
            "file" => manifest,
            p @ ("preview" | "feed" | "poster" | "document") => manifest[p].clone(),
            _ => anyhow::bail!("invalid_part"),
        };
        ensure!(part.is_object(), "404: media_part_missing");
        self.authed(|c| {
            let mut bytes = Vec::with_capacity(part["size"].as_u64().unwrap_or(0) as usize);
            c.download_media(
                &part,
                &mut |b| {
                    bytes.extend_from_slice(b);
                    Ok(())
                },
                &mut socialhub_client_core::media::NoCache,
            )?;
            Ok(bytes)
        })
    }

    /// Drops a deleted or posted draft from the listing this session keeps.
    fn forget_draft(&mut self, id: &str) {
        if let Some(list) = self.drafts.as_array_mut() {
            list.retain(|d| d["id"] != id);
        }
    }

    /// One file of a looked-up Telegram pack (`{file_id, ticket}` from `telegram_sticker_set`).
    pub fn telegram_sticker_file(&mut self, file_id: &str, ticket: &str) -> Result<Vec<u8>> {
        let file = json!({"file_id": file_id, "ticket": ticket});
        self.authed(|c| c.telegram_sticker_file(&file))
    }

    /// The decrypted photo of a contact (fetched and opened in the core).
    pub fn contact_photo(&mut self, id: &str) -> Result<Vec<u8>> {
        self.signed_in()?;
        match id.strip_prefix("background:") {
            Some(id) => self.client.contact_background(id),
            None => self.authed(|client| client.contact_photo(id)),
        }
    }
}

fn sticker_part(
    p: &Option<(Vec<u8>, u32, u32)>,
) -> Option<socialhub_client_core::stickers::Part<'_>> {
    p.as_ref().map(
        |(data, width, height)| socialhub_client_core::stickers::Part {
            data,
            width: *width,
            height: *height,
        },
    )
}

#[cfg(test)]
mod offline_tests {
    use super::*;
    use socialhub_client_core::{Request, Response};

    /// Airplane mode: every request fails before it reaches a server.
    #[derive(Clone)]
    struct Offline;
    impl Transport for Offline {
        fn request(&mut self, _: Request) -> Result<Response> {
            bail!("network_unreachable")
        }
    }

    fn signed_in_offline() -> Session<Offline> {
        let mut session =
            Session::new("http://localhost:8017", Offline, || 1_700_000_000_000).unwrap();
        session.signed_in = true;
        session.client.account = json!({"id": "me"});
        session.client.state["history"]["chat"] = json!([
            {"id":"m1","sequence":1,"sender":"ana","sender_id":"ana","created_at":"2026-12-08T01:00:00Z","body":{"text":"Hello"}},
            {"id":"m2","sequence":2,"sender":"ana","sender_id":"ana","created_at":"2026-12-08T01:01:00Z",
             "body":{"text":"","media":[{"kind":"audio","duration_ms":3000,"waveform":[1,2],"transcript":{"text":"see you at eight"}}]}},
            {"id":"m3","sequence":3,"sender":"ana","sender_id":"ana","created_at":"2026-12-08T01:02:00Z","body":{"text":"oops"}},
            {"id":"m4","sequence":4,"sender":"ana","sender_id":"ana","created_at":"2026-12-08T01:02:30Z","body":{"control":{"kind":"delete","message":"m3"}}},
        ]);
        session
    }

    #[test]
    fn local_chat_history_renders_everything_without_network() {
        let mut session = signed_in_offline();
        let list = session
            .call("chat_messages", &json!({"id":"chat","local":true}), None)
            .unwrap();
        let list = list.as_array().unwrap();
        assert_eq!(
            list.len(),
            3,
            "texts, voice messages and the tombstone, not only the tombstone"
        );
        assert_eq!(list[0]["text"], "Hello");
        assert_eq!(
            list[1]["media"][0]["transcript"]["text"],
            "see you at eight"
        );
        assert_eq!(list[2]["deleted"], true);
        // The request lookup never ran offline, so it did not record "no request" for good.
        assert!(session.client.state["request_chats"]["chat"].is_null());
    }

    #[test]
    fn offline_pages_keep_cross_page_actions_and_cursor_order() {
        let mut session = signed_in_offline();
        session.client.state["history"]["chat"]
            .as_array_mut()
            .unwrap()
            .push(json!({
                "id": "p1", "sequence": 5, "sender_id": "ana",
                "body": {"control":{"kind":"pin","message":"m1","pinned":true}}
            }));
        let mut page = |query: Value| {
            let mut args = json!({"id":"chat", "local":true, "limit":2});
            args.as_object_mut()
                .unwrap()
                .extend(query.as_object().unwrap().clone());
            session.call("chat_messages", &args, None).unwrap()
        };
        let latest = page(json!({}));
        assert_eq!(latest[0]["id"], "m2");
        assert_eq!(latest[1]["deleted"], true);
        let older = page(json!({"before":"m2"}));
        assert_eq!(older.as_array().unwrap().len(), 1);
        assert_eq!(older[0]["pinned_at"], 5);
        assert_eq!(page(json!({"after":"m1"})), latest);
        assert_eq!(page(json!({"around":"m2"}))[1]["id"], "m2");
        assert_eq!(page(json!({"pinned":true})), older);
        assert_eq!(page(json!({"search":"HELLO"})), older);
        assert_eq!(page(json!({"around":"unknown"})), json!([]));
    }

    #[test]
    fn network_read_still_fails_offline_so_the_app_keeps_the_local_one() {
        let mut session = signed_in_offline();
        assert!(session
            .call("chat_messages", &json!({"id":"chat","archive":true}), None)
            .is_err());
    }
}
