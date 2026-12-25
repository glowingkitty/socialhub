//! End-to-end encrypted private profile (docs/specs/private-profile.md): the details a person
//! chooses to share with people they meet (photo, name, messengers, phone, email, home city,
//! home address, a note). They are sealed with a random 32-byte profile key `K` that only
//! travels in the connection QR code (`token#u=name&k=<K>`) and, to active connections, inside
//! the end-to-end encrypted peer card. The server stores the signed, opaque envelope and never
//! sees `K`. The owner's other devices get `K` from the same row, sealed with the account
//! master key (which the login method protects); a guest keeps it in the device journal.
use crate::{canonical, contact_model, decoded, encoded, purpose, text, Client, Transport};
use anyhow::{bail, ensure, Context, Result};
use base64::{
    engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD},
    Engine,
};
use serde_json::{json, Map, Value};
use socialhub_crypto::stream::Zeroizing;
use std::collections::BTreeMap;

/// Largest shared photo (decoded bytes).
pub const PHOTO_BYTES: usize = 48 * 1024;
/// Largest plaintext (canonical JSON, after padding). The server's `private_profile_bytes`
/// (112 KiB for the whole signed packet) leaves room for base64 and the envelope fields.
pub const PLAIN_BYTES: usize = 72 * 1024;
/// The plaintext is padded to a multiple of this, so the server learns a size bucket only.
pub const PAD_BLOCK: usize = 1024;
/// Shared messengers and links at most (the contact model's cap).
pub const MAX_ACCOUNTS: usize = 50;
/// How long the own row is trusted before `connection_code` checks for a newer key.
pub const SYNC_INTERVAL_MS: u64 = 60_000;
/// The fields a person may share. The home address is not one of them (7 Dec 2026): everyone
/// with the profile key (the QR code, every connection) could read it. It has its own record
/// and travels in peer cards to the connections allowed to see it (`crate::home_address`).
pub const SHARED_FIELDS: [&str; 12] = [
    "name",
    "username",
    "photo",
    "accounts",
    "phone",
    "email",
    "home_city",
    "note",
    "interests",
    "story",
    "filter_profile",
    "location",
];
/// Shared fields kept beside `shared` in the envelope plaintext, so older clients (which refuse
/// unknown shared fields) still open every other field.
const ENVELOPE_EXTENSIONS: [&str; 2] = ["filter_profile", "location"];
/// Longest city, area or country name in a shared location.
pub const LOCATION_NAME_CHARS: usize = 80;

fn envelope_context(owner_id: &str, version: u64) -> Value {
    purpose(
        "private-profile",
        json!({"owner_id":owner_id,"version":version}),
    )
}
fn owner_key_context(owner_id: &str, version: u64) -> Value {
    purpose(
        "private-profile-key",
        json!({"owner_id":owner_id,"version":version}),
    )
}

/// A new random profile key.
pub fn random_key() -> Result<Zeroizing<Vec<u8>>> {
    Ok(Zeroizing::new(decoded(
        &crate::crypto(json!({}), "random_key")?["key"],
    )?))
}

/// A profile key as printed in the QR code: unpadded base64url of the 32 bytes.
pub fn qr_key(key: &[u8]) -> String {
    URL_SAFE_NO_PAD.encode(key)
}

/// Parse a profile key from the QR code (base64url without padding; standard base64 is
/// accepted too).
pub fn parse_key(text: &str) -> Result<Zeroizing<Vec<u8>>> {
    let text = text.trim();
    let bytes = URL_SAFE_NO_PAD
        .decode(text.trim_end_matches('='))
        .or_else(|_| STANDARD.decode(text))
        .ok()
        .filter(|b| b.len() == 32)
        .context("invalid_profile_key")?;
    Ok(Zeroizing::new(bytes))
}

fn limited(v: &Value, name: &str, max: usize) -> Result<String> {
    let s = v
        .as_str()
        .with_context(|| format!("invalid_{name}"))?
        .trim();
    ensure!(
        s.chars().count() <= max && !s.contains('\0'),
        "invalid_{name}"
    );
    Ok(s.to_owned())
}

/// Validate and normalize shared fields: unknown keys are refused, empty values are dropped,
/// the photo is decoded, size-checked and its type sniffed. Run on input and again on every
/// decrypted profile, so a scanner never trusts what it opens.
pub fn normalize_shared(input: &Value) -> Result<Value> {
    let o = input.as_object().context("invalid_shared")?;
    let mut out = Map::new();
    for (k, v) in o {
        ensure!(SHARED_FIELDS.contains(&k.as_str()), "unknown_shared_field");
        if v.is_null() || v.as_str().is_some_and(|s| s.trim().is_empty()) {
            continue;
        }
        let value = match k.as_str() {
            "name" => {
                let name = limited(v, "name", 200)?;
                contact_model::validate_field("name", &json!(name))?;
                json!(name)
            }
            "username" => {
                let name = limited(v, "username", 40)?;
                ensure!(crate::peer_cards::valid_username(&name), "invalid_username");
                json!(name)
            }
            "note" => json!(limited(v, "note", 2000)?),
            "phone" | "email" => {
                let s = json!(limited(v, k, if k == "phone" { 40 } else { 254 })?);
                contact_model::validate_field(k, &s)?;
                s
            }
            "photo" => {
                let data = match v {
                    Value::String(s) => s.as_str(),
                    Value::Object(p) => {
                        ensure!(
                            p.keys().all(|k| k == "data" || k == "mime"),
                            "invalid_photo"
                        );
                        p.get("data")
                            .and_then(Value::as_str)
                            .context("invalid_photo")?
                    }
                    _ => bail!("invalid_photo"),
                };
                // A data URL from a file input is accepted as well.
                let data = data.split_once(";base64,").map_or(data, |(_, d)| d).trim();
                ensure!(
                    data.len() <= PHOTO_BYTES.div_ceil(3) * 4 + 4,
                    "photo_too_large"
                );
                let bytes = STANDARD.decode(data).context("invalid_photo")?;
                ensure!(bytes.len() <= PHOTO_BYTES, "photo_too_large");
                let mime = contact_model::photo_mime(&bytes)?;
                json!({"mime":mime,"data":encoded(&bytes)})
            }
            "accounts" => {
                let a = v.as_array().context("invalid_accounts")?;
                ensure!(a.len() <= MAX_ACCOUNTS, "too_many_accounts");
                for account in a {
                    ensure!(account.is_object(), "invalid_account");
                    contact_model::validate_account(account)?;
                }
                if a.is_empty() {
                    continue;
                }
                v.clone()
            }
            "home_city" => {
                ensure!(v.is_object(), "invalid_home_city");
                contact_model::validate_field("home_cities", &json!([v]))?;
                v.clone()
            }
            // Private interests: `{"ids":[…],"custom":[…]}` (docs/specs/interests.md).
            "interests" => match crate::interests::normalize_set(v)? {
                Some(set) => set,
                None => continue,
            },
            "filter_profile" => normalize_filter_profile(v)?,
            "location" => normalize_location(v)?,
            // The About me story's private items (`crate::about_story`).
            "story" => match crate::about_story::normalize(v)? {
                Some(list) => list,
                None => continue,
            },
            _ => unreachable!(),
        };
        out.insert(k.clone(), value);
    }
    Ok(Value::Object(out))
}

/// Optional People attributes. These stay in the profile envelope and outside contact cards.
fn normalize_filter_profile(input: &Value) -> Result<Value> {
    let fields = input.as_object().context("invalid_filter_profile")?;
    let mut profile = Map::new();
    for (field, value) in fields {
        if value.is_null() {
            continue;
        }
        let normalized = match field.as_str() {
            "birthYear" => {
                let year = value.as_u64().context("invalid_birth_year")?;
                ensure!((1900..=9999).contains(&year), "invalid_birth_year");
                json!(year)
            }
            "city" => json!(limited(value, "city", 80)?),
            "languages" => {
                let list = value.as_array().context("invalid_languages")?;
                ensure!(list.len() <= 20, "invalid_languages");
                let languages = list
                    .iter()
                    .map(|name| limited(name, "language", 40))
                    .collect::<Result<Vec<_>>>()?;
                json!(languages)
            }
            "gender" => {
                let kind = value["kind"].as_str().context("invalid_gender")?;
                ensure!(
                    matches!(
                        kind,
                        "woman" | "man" | "nonBinary" | "selfDescribe" | "preferNotToSay"
                    ),
                    "invalid_gender"
                );
                if kind == "selfDescribe" {
                    let description = limited(&value["description"], "gender", 80)?;
                    ensure!(!description.is_empty(), "invalid_gender");
                    json!({ "kind": kind, "description": description })
                } else {
                    json!({ "kind": kind })
                }
            }
            _ => bail!("invalid_filter_profile"),
        };
        profile.insert(field.clone(), normalized);
    }
    Ok(Value::Object(profile))
}

/// Where the owner is shown to people they've met (docs/specs/people-location.md): names only,
/// `{"city","area"?,"country"?,"source":"home"|"device"|"manual","at"?}`. Coordinates are refused,
/// so even inside the encrypted envelope nothing finer than a city area can be shared.
pub fn normalize_location(input: &Value) -> Result<Value> {
    let fields = input.as_object().context("invalid_location")?;
    let mut out = Map::new();
    for (field, value) in fields {
        if value.is_null() {
            continue;
        }
        let normalized = match field.as_str() {
            "city" | "area" | "country" => {
                let name = limited(value, "location", LOCATION_NAME_CHARS)?;
                if name.is_empty() {
                    continue;
                }
                json!(name)
            }
            "source" => {
                let source = value.as_str().context("invalid_location")?;
                ensure!(
                    matches!(source, "home" | "device" | "manual"),
                    "invalid_location"
                );
                json!(source)
            }
            "at" => json!(value.as_u64().context("invalid_location")?),
            _ => bail!("invalid_location"),
        };
        out.insert(field.clone(), normalized);
    }
    ensure!(
        out.get("city").is_some_and(Value::is_string),
        "invalid_location"
    );
    Ok(Value::Object(out))
}

/// The padded canonical plaintext of one version.
fn plaintext(owner_id: &str, version: u64, shared: &Value, media: &Value) -> Result<Vec<u8>> {
    // Extensions sit beside `shared`; older clients read only `shared` and ignore them.
    let mut shared = shared.clone();
    let mut extensions = Map::new();
    if let Some(fields) = shared.as_object_mut() {
        for name in ENVELOPE_EXTENSIONS {
            if let Some(value) = fields.remove(name) {
                extensions.insert(name.to_owned(), value);
            }
        }
    }
    let mut plain = json!({"v":1,"owner_id":owner_id,"version":version,"shared":shared,"pad":""});
    for (name, value) in extensions {
        plain[name] = value;
    }
    // The private picture and background manifests (keys included) beside `shared`: whoever
    // scans the QR can show them the moment the connection is redeemed, before the owner's peer
    // card arrives (Marco, 6 Dec 2026). Older clients read only `shared` and ignore this.
    if media.as_object().is_some_and(|m| !m.is_empty()) {
        plain["media"] = media.clone();
    }
    let base = canonical(&plain)?.len();
    let padded = base.div_ceil(PAD_BLOCK).max(1) * PAD_BLOCK;
    plain["pad"] = json!(" ".repeat(padded - base));
    let bytes = canonical(&plain)?;
    ensure!(bytes.len() <= PLAIN_BYTES, "private_profile_too_large");
    Ok(bytes)
}

/// Seal shared fields under `key`, bound to the owner and version.
pub fn seal(key: &[u8], owner_id: &str, version: u64, shared: &Value) -> Result<Value> {
    seal_with_media(key, owner_id, version, shared, &Value::Null)
}

/// `seal` plus the private picture and background manifests (`{"image","background"}`).
pub fn seal_with_media(
    key: &[u8],
    owner_id: &str,
    version: u64,
    shared: &Value,
    media: &Value,
) -> Result<Value> {
    let shared = normalize_shared(shared)?;
    socialhub_crypto::seal_bytes(
        key,
        &plaintext(owner_id, version, &shared, media)?,
        &envelope_context(owner_id, version),
    )
}

/// Open an envelope with `key` and check that it belongs to `owner_id` at `version`.
/// A wrong key, a tampered envelope or one moved to another owner or version fails with
/// `private_profile_undecryptable`.
pub fn open(key: &[u8], owner_id: &str, version: u64, envelope: &Value) -> Result<Value> {
    Ok(open_with_media(key, owner_id, version, envelope)?.0)
}

/// `open` plus the valid private picture and background manifests the record carries
/// (`{"image"?, "background"?}`; invalid entries are dropped).
pub fn open_with_media(
    key: &[u8],
    owner_id: &str,
    version: u64,
    envelope: &Value,
) -> Result<(Value, Value)> {
    let (shared, media, _) = open_full(key, owner_id, version, envelope)?;
    Ok((shared, media))
}

/// `open_with_media` plus the home address a version from before 7 Dec 2026 may still carry
/// (`null` when none). It is never part of the returned shared fields: only the owner's own
/// sync reads it, to move it into its record.
fn open_full(
    key: &[u8],
    owner_id: &str,
    version: u64,
    envelope: &Value,
) -> Result<(Value, Value, Value)> {
    let plain = socialhub_crypto::open_bytes(key, envelope, &envelope_context(owner_id, version))
        .map_err(|_| anyhow::anyhow!("private_profile_undecryptable"))?;
    let mut plain: Value =
        serde_json::from_slice(&plain).map_err(|_| anyhow::anyhow!("invalid_private_profile"))?;
    let legacy_home = plain["shared"]
        .as_object_mut()
        .and_then(|o| o.remove("home_address"))
        .unwrap_or(Value::Null);
    ensure!(
        plain["v"] == 1 && plain["owner_id"] == owner_id && plain["version"] == version,
        "invalid_private_profile"
    );
    let mut media = Map::new();
    if crate::profile_image::valid_private_image(&plain["media"]["image"]) {
        media.insert("image".into(), plain["media"]["image"].clone());
    }
    if crate::profile_image::valid_private_background(&plain["media"]["background"]) {
        media.insert("background".into(), plain["media"]["background"].clone());
    }
    let mut shared = normalize_shared(&plain["shared"])?;
    if let Ok(profile) = normalize_filter_profile(&plain["filter_profile"]) {
        shared["filter_profile"] = profile;
    }
    // A newer client's extension that this one cannot read is dropped, not fatal.
    if let Ok(location) = normalize_location(&plain["location"]) {
        shared["location"] = location;
    }
    Ok((shared, Value::Object(media), legacy_home))
}

pub(crate) fn key_bytes(v: &Value) -> Option<Zeroizing<Vec<u8>>> {
    decoded(v)
        .ok()
        .filter(|k| k.len() == 32)
        .map(Zeroizing::new)
}

impl<T: Transport> Client<T> {
    pub(crate) fn own_private(&self) -> &Value {
        &self.state["private_profile"]
    }

    /// The private picture and background manifests the QR record carries (what connections
    /// get in the peer card).
    fn qr_media(&self) -> Value {
        let mut media = Map::new();
        for (field, value) in [
            ("image", self.card_image()),
            ("background", self.card_background()),
        ] {
            if !value.is_null() {
                media.insert(field.into(), value);
            }
        }
        Value::Object(media)
    }

    /// Republish the QR record when the private picture or background changed since it was
    /// sealed (checked before every code; a no-op otherwise).
    pub(crate) fn sync_qr_media(&mut self) -> Result<()> {
        let p = self.own_private();
        let sealed = if p["media"].is_object() {
            p["media"].clone()
        } else {
            json!({})
        };
        if p["key"].is_null() || sealed == self.qr_media() {
            return Ok(());
        }
        self.change_shared(Ok)?;
        Ok(())
    }

    /// The owner's shared fields (no key): `{"shared":{…},"shared_version":n|null,
    /// "shared_published":bool}`.
    /// `home_address` is the own address and who sees it (`{"address","visibility"}`, see
    /// `crate::home_address`); for apps written before it left the shared fields, the address
    /// is also shown as `shared.home_address` (stored form). It is never published with them.
    pub fn private_profile_view(&self) -> Value {
        let p = self.own_private();
        let mut shared = if p["shared"].is_object() {
            p["shared"].clone()
        } else {
            json!({})
        };
        if let Some(o) = shared.as_object_mut() {
            o.remove("home_address");
            let (address, _) = self.own_home();
            if !address.is_null() {
                o.insert("home_address".into(), address);
            }
        }
        json!({
            "shared": shared,
            "shared_version": p["version"],
            "shared_published": p["published"] == true,
            "home_address": self.home_address_view(),
        })
    }

    /// A new key reaches active connections in the next peer card: bump the card version (the
    /// first one for a guest that has only a private name).
    pub(crate) fn bump_card_version(&mut self) {
        let previous = self.state["profile"]["version"].as_u64().unwrap_or(0);
        if !self.state["profile"].is_object() {
            self.state["profile"] = json!({});
        }
        self.state["profile"]["version"] = json!((previous + 1).max((self.wall_clock)()));
    }

    /// The private name (how the owner introduces themselves, `shared.name`): connections see
    /// it instead of the username, in the end-to-end encrypted peer card.
    pub fn own_private_name(&self) -> Option<String> {
        self.own_private()["shared"]["name"]
            .as_str()
            .map(str::to_owned)
    }

    /// The profile key, for peer cards to active connections.
    pub(crate) fn own_profile_key(&self) -> Option<String> {
        self.own_private()["key"].as_str().map(str::to_owned)
    }

    /// Fetch the own row (other devices may have changed the shared fields or rotated the
    /// key) unless it was checked within [`SYNC_INTERVAL_MS`] and `force` is false.
    pub fn sync_private_profile(&mut self, force: bool) -> Result<()> {
        if self.token.is_null() {
            return Ok(());
        }
        let now = (self.wall_clock)();
        let checked = self.own_private()["synced_at"].as_u64().unwrap_or(0);
        if !force && checked + SYNC_INTERVAL_MS > now && checked <= now {
            return Ok(());
        }
        let known = self.own_private()["remote_version"].as_u64().unwrap_or(0);
        let query = BTreeMap::from([("known".to_owned(), known.to_string())]);
        let response = match self.call("GET", "/profile/private/own", None, query) {
            Ok(r) => r,
            Err(e) if e.to_string() == "404: private_profile_missing" => {
                if !self.own_private().is_object() {
                    self.state["private_profile"] = json!({});
                }
                self.state["private_profile"]["remote_version"] = json!(0);
                self.state["private_profile"]["synced_at"] = json!(now);
                if self.own_private()["key"].is_string() {
                    // Nothing on the server (yet): publish again with the next code.
                    self.state["private_profile"]["published"] = json!(false);
                }
                return Ok(());
            }
            Err(e) => return Err(e),
        };
        let remote = response["version"].as_u64().context("invalid_record")?;
        if remote != known {
            let m = &response["packet"]["message"];
            let me = text(&self.account["id"])?.to_owned();
            ensure!(
                m["owner_id"] == me.as_str() && m["version"] == remote,
                "invalid_private_profile"
            );
            let master = Zeroizing::new(decoded(&self.master)?);
            let key = socialhub_crypto::open_bytes(
                &master,
                &m["owner_key"],
                &owner_key_context(&me, remote),
            )
            .map_err(|_| anyhow::anyhow!("private_profile_undecryptable"))?;
            ensure!(key.len() == 32, "invalid_private_profile");
            let (shared, media, legacy_home) = open_full(&key, &me, remote, &m["envelope"])?;
            let key = encoded(&*key);
            let local = self.own_private().clone();
            let key_changed = local["key"] != key.as_str();
            if local["published"] == false && local["shared"].is_object() {
                // An edit made offline is kept and published on top of the remote version.
                self.state["private_profile"]["key"] = json!(key);
            } else {
                self.state["private_profile"] = json!({
                    "key":key,"shared":shared,"version":remote,"published":true,"media":media
                });
            }
            self.state["private_profile"]["remote_version"] = json!(remote);
            if !legacy_home.is_null() {
                // Published before the home address left the shared fields (or by an older
                // app): `migrate_home_address` moves it and republishes without it.
                self.state["private_profile"]["legacy_home"] = legacy_home;
            }
            // A key or a private name changed on another device: connections get a new card.
            if key_changed || local["shared"]["name"] != self.own_private()["shared"]["name"] {
                self.bump_card_version();
            }
        }
        self.state["private_profile"]["synced_at"] = json!(now);
        Ok(())
    }

    /// Store a new version (key and shared fields) and publish it when online. Fails with
    /// `409: private_profile_conflict` when another device published first.
    fn commit_private_profile(&mut self, key: &str, shared: Value) -> Result<()> {
        let p = self.own_private();
        let remote = p["remote_version"].as_u64().unwrap_or(0);
        let local = p["version"].as_u64().unwrap_or(0);
        let version = (local.max(remote) + 1).max((self.wall_clock)());
        let media = self.qr_media();
        let next = json!({"key":key,"shared":shared,"version":version,"published":false,
            "remote_version":remote,"synced_at":p["synced_at"],"media":media});
        if self.token.is_null() {
            self.state["private_profile"] = next;
            return Ok(());
        }
        let me = text(&self.account["id"])?.to_owned();
        let k = key_bytes(&json!(key)).context("invalid_profile_key")?;
        let master = Zeroizing::new(decoded(&self.master)?);
        let message = json!({
            "v":1, "purpose":"private-profile", "owner_id":me, "version":version,
            "previous":remote,
            "envelope":seal_with_media(&k, &me, version, &shared, &media)?,
            "owner_key":socialhub_crypto::seal_bytes(&master, &k, &owner_key_context(&me, version))?,
        });
        let packet = self.packet(message, false)?;
        self.call("PUT", "/profile/private", Some(packet), BTreeMap::new())?;
        self.state["private_profile"] = next;
        self.state["private_profile"]["published"] = json!(true);
        self.state["private_profile"]["remote_version"] = json!(version);
        self.state["private_profile"]["synced_at"] = json!((self.wall_clock)());
        Ok(())
    }

    /// Run `change(key, shared)` on the latest state and commit; on a conflict with another
    /// device, fetch its version and try once more.
    fn update_private_profile(
        &mut self,
        change: impl Fn(Option<String>, Value) -> Result<(String, Value)>,
    ) -> Result<()> {
        for attempt in 0..2 {
            self.sync_private_profile(true)?;
            let p = self.own_private();
            let mut shared = if p["shared"].is_object() {
                p["shared"].clone()
            } else {
                json!({})
            };
            // Never published again (an older local copy may still hold it).
            if let Some(o) = shared.as_object_mut() {
                o.remove("home_address");
            }
            let (key, shared) = change(p["key"].as_str().map(str::to_owned), shared)?;
            match self.commit_private_profile(&key, shared) {
                Err(e) if attempt == 0 && e.to_string() == "409: private_profile_conflict" => {}
                other => return other,
            }
        }
        unreachable!()
    }

    /// Replace the shared fields (`profile_shared_set`). Offline guests store them locally;
    /// they are published with the next connection code.
    /// A `home_address` among them (apps written before 7 Dec 2026) is not published: it is
    /// saved to the home address record (`set_home_address`), keeping its visibility.
    pub fn set_private_profile(&mut self, shared: &Value) -> Result<Value> {
        let mut shared = shared.clone();
        let home = shared
            .as_object_mut()
            .and_then(|o| o.remove("home_address"));
        let shared = normalize_shared(&shared)?;
        if let Some(home) = home {
            let home = crate::home_address::normalize_address(&home)?;
            if home != self.own_home().0 {
                self.set_home_address(&home, None)?;
            }
        }
        plaintext(
            text(&self.account["id"])?,
            u64::MAX,
            &shared,
            &self.qr_media(),
        )?;
        // Forms that replace the shared fields don't carry the People attributes or the
        // location: keep them.
        self.change_shared(|previous| {
            let mut next = shared.clone();
            for name in ENVELOPE_EXTENSIONS {
                if next.get(name).is_none() && !previous[name].is_null() {
                    next[name] = previous[name].clone();
                }
            }
            Ok(next)
        })
    }

    /// Update one People filter field on the most recent encrypted profile version.
    pub fn set_private_filter_field(&mut self, field: &str, value: &Value) -> Result<Value> {
        ensure!(
            matches!(field, "birthYear" | "city" | "gender" | "languages"),
            "invalid_filter_profile"
        );
        let patch = normalize_filter_profile(&json!({(field): value}))?;
        self.change_shared(|mut shared| {
            let fields = shared.as_object_mut().context("invalid_shared")?;
            let mut profile = fields.remove("filter_profile").unwrap_or_else(|| json!({}));
            let attributes = profile.as_object_mut().context("invalid_filter_profile")?;
            if value.is_null() {
                attributes.remove(field);
            } else {
                attributes.insert(field.to_owned(), patch[field].clone());
            }
            if !attributes.is_empty() {
                fields.insert("filter_profile".into(), profile);
            }
            Ok(shared)
        })
    }

    /// Set or clear (empty text) only the private name (`profile_private_name_set`), keeping
    /// every other shared field of the latest version.
    pub fn set_private_name(&mut self, name: &str) -> Result<Value> {
        let name = normalize_shared(&json!({ "name": name }))?["name"].clone();
        self.change_shared(|mut shared| {
            let fields = shared.as_object_mut().context("invalid_shared")?;
            if name.is_null() {
                fields.remove("name");
            } else {
                fields.insert("name".into(), name.clone());
            }
            Ok(shared)
        })
    }

    /// Set or clear (null) only where the owner is shown (`profile_location_set`), keeping every
    /// other shared field. Only people holding the profile key (people they've met) can read it.
    pub fn set_private_location(&mut self, location: &Value) -> Result<Value> {
        let location = if location.is_null() {
            Value::Null
        } else {
            normalize_location(location)?
        };
        if self.own_private()["shared"]["location"] == location {
            return Ok(self.private_profile_view());
        }
        self.change_shared(|mut shared| {
            let fields = shared.as_object_mut().context("invalid_shared")?;
            if location.is_null() {
                fields.remove("location");
            } else {
                fields.insert("location".into(), location.clone());
            }
            Ok(shared)
        })
    }

    /// Commit `change(latest shared)` under the existing key (a new one on first use). A new
    /// key or a changed private name bumps the peer-card version, so connections get both.
    fn change_shared(&mut self, change: impl Fn(Value) -> Result<Value>) -> Result<Value> {
        let created = self.own_private()["key"].is_null();
        let before = self.own_private_name();
        self.update_private_profile(|key, shared| {
            let key = match key {
                Some(k) => k,
                None => encoded(&*random_key()?),
            };
            Ok((key, change(shared)?))
        })?;
        if created || self.own_private_name() != before {
            self.bump_card_version();
        }
        self.persist()?;
        Ok(self.private_profile_view())
    }

    /// Publish the latest shared fields again under the same key (a new version).
    pub(crate) fn republish_private_profile(&mut self) -> Result<()> {
        self.change_shared(Ok)?;
        Ok(())
    }

    pub(crate) fn set_shared_profile_photo(&mut self, data: Option<&[u8]>) -> Result<()> {
        let photo = match data {
            Some(data) if data.len() <= PHOTO_BYTES => {
                normalize_shared(&json!({"photo":encoded(data)}))?["photo"].clone()
            }
            _ => Value::Null,
        };
        if self.own_private()["shared"]["photo"] == photo {
            return Ok(());
        }
        self.change_shared(|mut shared| {
            let fields = shared.as_object_mut().context("invalid_shared")?;
            if photo.is_null() {
                fields.remove("photo");
            } else {
                fields.insert("photo".into(), photo.clone());
            }
            Ok(shared)
        })?;
        Ok(())
    }

    /// The key for the QR code (base64url), creating and publishing an empty profile on first
    /// use and publishing pending offline edits.
    pub fn private_profile_qr_key(&mut self) -> Result<String> {
        let before = self.own_private().clone();
        self.sync_private_profile(false)?;
        let p = self.own_private();
        if p["key"].is_null() || p["published"] != true {
            self.update_private_profile(|key, shared| {
                let key = match key {
                    Some(k) => k,
                    None => encoded(&*random_key()?),
                };
                Ok((key, shared))
            })?;
            if before["key"].is_null() {
                self.bump_card_version();
            }
        }
        if *self.own_private() != before {
            self.persist()?;
        }
        let key = key_bytes(&self.own_private()["key"]).context("invalid_profile_key")?;
        Ok(qr_key(&key))
    }

    /// A connection code for the QR text. While the server's `qr_private` switch is off it carries
    /// `profile_key` as before (`token#u=name&k=<profile_key>`); with it on `profile_key` is `null`
    /// (docs/specs/privacy-architecture.md PA-4): the scanner gets the key in the issuer's
    /// end-to-end encrypted peer card or the code's one-time copy, so a photo opens nothing.
    pub fn connection_code_with_profile(&mut self) -> Result<Value> {
        // The photo shown to whoever scans is a nicety: a device that can't refresh it yet (a
        // newly paired watch still receiving the account's keys) still shows its code.
        if !self.is_anonymous() {
            let _ = self.sync_qr_photo();
            let _ = self.sync_qr_media();
        }
        // Creates the key on first use, so peer cards can carry it.
        let key = self.private_profile_qr_key()?;
        if self.state["qr_private"].is_null() {
            let _ = self.connections_synced();
        }
        let mut code = self.connection_code()?;
        code["profile_key"] = if self.qr_private() {
            Value::Null
        } else {
            json!(key)
        };
        Ok(code)
    }

    /// The QR code from this device alone (`qr_code_local`): the offline code plus the
    /// profile key already stored, or `profile_key: null` before the first publish. No network
    /// (docs/specs/offline-qr.md).
    ///
    /// `upcoming` holds this and the next codes (`count`, default 8: over three minutes), each
    /// with `starts_at_ms` and `ends_at_ms` on this device's clock.
    pub fn qr_code_local(&self, count: usize) -> Result<Value> {
        crate::qr_codes::codes_from_material(&self.qr_material_shown()?, self.qr_now(), count)
    }

    /// Whether a QR code leaves the profile key out (PA-4). Unknown (nothing synced yet) counts
    /// as yes, so a key never goes into a code by mistake.
    pub(crate) fn qr_private(&self) -> bool {
        self.state["qr_private"] != false
    }

    /// [`Self::qr_material`] as shown: with the profile key (once published) only while
    /// [`Self::qr_private`] is off.
    pub fn qr_material_shown(&self) -> Result<Value> {
        let key = match key_bytes(&self.own_private()["key"]) {
            Some(key) if !self.qr_private() && self.own_private()["published"] == true => {
                json!(qr_key(&key))
            }
            _ => Value::Null,
        };
        self.qr_material(key)
    }

    /// Replace the profile key (`profile_key_rotate`). New QR codes carry the new key and
    /// active connections get it in their next peer card; anyone else who scanned before keeps
    /// only the versions they already fetched.
    pub fn rotate_profile_key(&mut self) -> Result<Value> {
        ensure!(!self.token.is_null(), "offline");
        self.update_private_profile(|_, shared| Ok((encoded(&*random_key()?), shared)))?;
        self.bump_card_version();
        self.persist()?;
        let key = key_bytes(&self.own_private()["key"]).context("invalid_profile_key")?;
        Ok(json!({"profile_key":qr_key(&key),"version":self.own_private()["version"]}))
    }

    pub(crate) fn remember_peer_profile_key(&mut self, peer_id: &str, key: &[u8]) {
        if !self.state["peer_profile_keys"].is_object() {
            self.state["peer_profile_keys"] = json!({});
        }
        self.state["peer_profile_keys"][peer_id] = json!(encoded(key));
    }

    /// Keep a profile key a connection sent in its peer card.
    pub(crate) fn peer_card_profile_key(&mut self, peer_id: &str, key: &Value) {
        if let Some(k) = key.as_str().and_then(|k| parse_key(k).ok()) {
            self.remember_peer_profile_key(peer_id, &k);
        }
    }

    /// [`Self::open_fetched`] plus the home address, as `private_profile_refresh` returns it.
    pub(crate) fn open_fetched_profile(
        &mut self,
        owner_id: &str,
        key: &[u8],
        record: &Value,
    ) -> Result<Value> {
        let mut out = self.open_fetched(owner_id, key, record)?;
        // The private picture and background manifests too, so both open at once; the owner's
        // peer card replaces them when it arrives.
        let version = record["version"].as_u64().context("invalid_record")?;
        if let Ok((_, media)) = open_with_media(key, owner_id, version, &record["envelope"]) {
            for (field, state) in [("image", "peer_images"), ("background", "peer_backgrounds")] {
                if media[field].is_object() {
                    if !self.state[state].is_object() {
                        self.state[state] = json!({});
                    }
                    self.state[state][owner_id] = media[field].clone();
                }
            }
            self.persist()?;
        }
        let home = self.peer_home_address(owner_id);
        if !home.is_null() {
            out["shared"]["home_address"] = home.clone();
            out["home_address"] = crate::contact_model::place_view(&home);
        }
        Ok(out)
    }

    fn open_fetched(&mut self, owner_id: &str, key: &[u8], response: &Value) -> Result<Value> {
        ensure!(response["owner_id"] == owner_id, "verification_failed");
        let version = response["version"].as_u64().context("invalid_record")?;
        let shared = open(key, owner_id, version, &response["envelope"])?;
        self.remember_peer_profile_key(owner_id, key);
        self.persist()?;
        Ok(json!({"owner_id":owner_id,"version":version,"shared":shared}))
    }

    /// After scanning `token#…&k=<key>`: fetch and open the issuer's private profile
    /// (`private_profile_fetch`). The code is checked like a scan but not used up.
    pub fn private_profile_fetch(&mut self, token: &str, key: &str) -> Result<Value> {
        let key = parse_key(key)?;
        let response = self.query("/profile/private", "code", token)?;
        // A v2 code names nobody (docs/specs/offline-qr.md): the owner comes from the server,
        // and the envelope, sealed with the owner id as context, opens only for the real one.
        let owner = if socialhub_crypto::qr::is_v2(token) {
            text(&response["owner_id"])?.to_owned()
        } else {
            token
                .split('.')
                .nth(1)
                .filter(|o| !o.is_empty())
                .context("invalid_connection_code")?
                .to_owned()
        };
        self.open_fetched(&owner, &key, &response)
    }

    /// Fetch the latest version of a peer's private profile with the key kept from a scan or
    /// a peer card (`private_profile_refresh`); allowed while connected or a request is
    /// pending.
    ///
    /// For an active connection that may see it, the home address from their last peer card is
    /// added: `home_address` (display form) and, for apps written before 7 Dec 2026,
    /// `shared.home_address` (stored form). It never comes from the private profile itself.
    pub fn private_profile_refresh(&mut self, peer_id: &str) -> Result<Value> {
        let key = key_bytes(&self.state["peer_profile_keys"][peer_id]).context("no_profile_key")?;
        let response = self.get(&format!("/profile/private/{peer_id}"))?;
        let mut out = self.open_fetched(peer_id, &key, &response)?;
        let home = self.peer_home_address(peer_id);
        if !home.is_null() {
            out["shared"]["home_address"] = home.clone();
            out["home_address"] = crate::contact_model::place_view(&home);
        }
        Ok(out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const PNG: &[u8] = b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR";

    fn shared() -> Value {
        json!({
            "name":"Ari Example","username":"ari_example","photo":encoded(PNG),
            "accounts":[{"platform":"signal","kind":"username","raw":"ari.01","label":"Signal","handle":"ari.01"},
                        {"platform":"whatsapp","kind":"phone","raw":"+49 30 1234567","phone":"+49 30 1234567","href":"https://wa.me/49301234567"}],
            "phone":"+49 30 1234567","email":"ari@example.org",
            "home_city":{"name":"Berlin","lat_e6":52520000,"lon_e6":13405000},
            "note":"Coffee any time."
        })
    }

    #[test]
    fn location_is_names_only_and_beside_shared() {
        let mut fields = shared();
        fields["location"] = json!({"city":" Lisbon ","area":"Alfama","source":"device","at":5});
        let key = random_key().unwrap();
        let envelope = seal(&key, "owner-a", 4, &fields).unwrap();
        assert!(!envelope.to_string().contains("Alfama"));
        let opened = open(&key, "owner-a", 4, &envelope).unwrap();
        assert_eq!(
            opened["location"],
            json!({"city":"Lisbon","area":"Alfama","source":"device","at":5})
        );
        // Older clients read `shared` only: the location is not inside it.
        let plain = plaintext(
            "owner-a",
            4,
            &normalize_shared(&fields).unwrap(),
            &Value::Null,
        )
        .unwrap();
        let plain: Value = serde_json::from_slice(&plain).unwrap();
        assert!(plain["shared"].get("location").is_none());
        assert_eq!(plain["location"]["city"], "Lisbon");
        // Coordinates, unknown sources and a missing city are refused.
        for bad in [
            json!({"city":"Lisbon","lat_e6":38722300}),
            json!({"city":"Lisbon","latitude":38.7}),
            json!({"city":"Lisbon","source":"gps"}),
            json!({"area":"Alfama"}),
            json!("Lisbon"),
        ] {
            assert_eq!(
                normalize_location(&bad).unwrap_err().to_string(),
                "invalid_location"
            );
        }
    }

    #[test]
    fn home_address_is_no_shared_field_and_older_versions_lose_it_on_open() {
        let home = json!({"label":"Example Street 1, Berlin","street":"Example Street","housenumber":"1","city":"Berlin"});
        let mut fields = shared();
        fields["home_address"] = home.clone();
        assert_eq!(
            normalize_shared(&fields).unwrap_err().to_string(),
            "unknown_shared_field"
        );
        assert!(!SHARED_FIELDS.contains(&"home_address"));
        // A version sealed by an older app still carries it: anyone with the key gets the
        // other fields only; the owner's own sync sees it to move it into its record.
        let key = random_key().unwrap();
        let mut plain = json!({"v":1,"owner_id":"owner-a","version":4,"shared":{"name":"Ari","home_address":home},"pad":""});
        plain["pad"] = json!(" ".repeat(100));
        let envelope = socialhub_crypto::seal_bytes(
            &key,
            &canonical(&plain).unwrap(),
            &envelope_context("owner-a", 4),
        )
        .unwrap();
        assert_eq!(
            open(&key, "owner-a", 4, &envelope).unwrap(),
            json!({"name":"Ari"})
        );
        let (shared, _, legacy) = open_full(&key, "owner-a", 4, &envelope).unwrap();
        assert_eq!(shared, json!({"name":"Ari"}));
        assert_eq!(legacy, home);
    }

    #[test]
    fn interests_are_a_shared_field() {
        let mut fields = shared();
        fields["interests"] = json!({"ids":["climbing","chess"],"custom":["  Sourdough baking"]});
        let n = normalize_shared(&fields).unwrap();
        assert_eq!(
            n["interests"],
            json!({"ids":["climbing","chess"],"custom":["Sourdough baking"]})
        );
        let key = random_key().unwrap();
        let envelope = seal(&key, "owner-a", 3, &fields).unwrap();
        assert!(!envelope.to_string().contains("Sourdough"));
        assert_eq!(
            open(&key, "owner-a", 3, &envelope).unwrap()["interests"],
            n["interests"]
        );
        // Empty sets are dropped; invalid ones refused.
        let empty = normalize_shared(&json!({"interests":{"ids":[],"custom":[]}})).unwrap();
        assert!(empty.get("interests").is_none());
        assert!(normalize_shared(&json!({"interests":{"ids":["Not An Id"]}})).is_err());
        assert!(
            normalize_shared(&json!({"interests":{"custom":["a","b","c","d","e","f"]}})).is_err()
        );
    }

    #[test]
    fn round_trip_binds_owner_and_version_and_pads() {
        let key = random_key().unwrap();
        let envelope = seal(&key, "owner-a", 7, &shared()).unwrap();
        let opened = open(&key, "owner-a", 7, &envelope).unwrap();
        assert_eq!(opened["name"], "Ari Example");
        assert_eq!(opened["photo"]["mime"], "image/png");
        assert_eq!(decoded(&opened["photo"]["data"]).unwrap(), PNG);
        assert_eq!(opened["accounts"][0]["platform"], "signal");
        // Nothing readable in the envelope.
        let text = envelope.to_string();
        // Longer than a few characters: short ones turn up in random base64 by chance.
        for secret in ["Ari Example", "ari.01", "1234567", "Berlin", "example.org"] {
            assert!(!text.contains(secret), "{secret}");
        }
        // Padded to a 1 KiB bucket: 16-byte tag on top of a multiple of PAD_BLOCK.
        let ct = decoded(&envelope["ciphertext"]).unwrap();
        assert_eq!((ct.len() - 16) % PAD_BLOCK, 0);
        let small = seal(&key, "owner-a", 7, &json!({"name":"A"})).unwrap();
        assert_eq!(decoded(&small["ciphertext"]).unwrap().len(), PAD_BLOCK + 16);
        // Context binding: another owner, another version or another key fails.
        for (owner, version) in [("owner-b", 7), ("owner-a", 8)] {
            let e = open(&key, owner, version, &envelope).unwrap_err();
            assert_eq!(e.to_string(), "private_profile_undecryptable");
        }
        let other = random_key().unwrap();
        let e = open(&other, "owner-a", 7, &envelope).unwrap_err();
        assert_eq!(e.to_string(), "private_profile_undecryptable");
        let mut tampered = envelope.clone();
        let mut bytes = decoded(&tampered["ciphertext"]).unwrap();
        bytes[3] ^= 1;
        tampered["ciphertext"] = json!(encoded(bytes));
        assert!(open(&key, "owner-a", 7, &tampered).is_err());
    }

    #[test]
    fn private_name_round_trips_alone_and_stays_sealed() {
        let key = random_key().unwrap();
        let envelope = seal(&key, "owner-a", 3, &json!({"name":"  Christopher "})).unwrap();
        assert!(!envelope.to_string().contains("Christopher"));
        assert_eq!(
            open(&key, "owner-a", 3, &envelope).unwrap(),
            json!({"name":"Christopher"})
        );
        // An emptied name drops the field; an over-long one is refused.
        assert_eq!(normalize_shared(&json!({"name":"  "})).unwrap(), json!({}));
        assert_eq!(
            normalize_shared(&json!({"name":"x".repeat(201)}))
                .unwrap_err()
                .to_string(),
            "invalid_name"
        );
    }

    #[test]
    fn qr_key_is_unpadded_base64url_and_parses_back() {
        let key = random_key().unwrap();
        let printed = qr_key(&key);
        assert_eq!(printed.len(), 43);
        assert!(printed
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_'));
        assert_eq!(*parse_key(&printed).unwrap(), *key);
        assert_eq!(*parse_key(&encoded(&*key)).unwrap(), *key);
        for bad in ["", "abc", &qr_key(&[1u8; 31])] {
            assert_eq!(
                parse_key(bad).unwrap_err().to_string(),
                "invalid_profile_key"
            );
        }
    }

    #[test]
    fn shared_fields_are_validated_and_normalized() {
        let n = normalize_shared(&json!({"name":"  Bo  ","phone":"","email":null,"accounts":[]}))
            .unwrap();
        assert_eq!(n, json!({"name":"Bo"}));
        let data_url = format!("data:image/png;base64,{}", encoded(PNG));
        let n = normalize_shared(&json!({"photo":{"data":data_url}})).unwrap();
        assert_eq!(n["photo"]["mime"], "image/png");
        let errors = [
            (json!({"age":3}), "unknown_shared_field"),
            (json!({"username":"Not Valid"}), "invalid_username"),
            (json!({"phone":"call me"}), "invalid_phone"),
            (
                json!({"photo":encoded(vec![0xFF; PHOTO_BYTES + 1])}),
                "photo_too_large",
            ),
            (
                json!({"photo":encoded(b"plain text")}),
                "unsupported_photo_type",
            ),
            (
                json!({"accounts":[{"platform":"link","raw":"x","href":"javascript:alert(1)"}]}),
                "unsafe_account_href",
            ),
            (json!({"home_city":"Berlin"}), "invalid_home_city"),
            (json!({"story":{"id":"a1b2"}}), "invalid_story"),
            (json!([]), "invalid_shared"),
        ];
        for (input, error) in errors {
            assert_eq!(
                normalize_shared(&input).unwrap_err().to_string(),
                error,
                "{input}"
            );
        }
        // The largest photo with the largest note still fits the plaintext cap.
        let mut big = shared();
        let mut jpeg = vec![0xFF, 0xD8, 0xFF];
        jpeg.resize(PHOTO_BYTES, 7);
        big["photo"] = json!(encoded(jpeg));
        big["note"] = json!("n".repeat(2000));
        let key = random_key().unwrap();
        seal(&key, "owner-a", u64::MAX, &big).unwrap();
        // …and so does a full private story of answers at the longest length.
        big["story"] = json!((0..crate::about_story::MAX_ITEMS)
            .map(
                |i| json!({"id":format!("item{i}"),"kind":"prompt","prompt":"ask_me_about",
                "answer":"a".repeat(crate::about_story::ANSWER_CHARS),"after":"abcd1234"})
            )
            .collect::<Vec<_>>());
        seal(&key, "owner-a", u64::MAX, &big).unwrap();
    }
}
