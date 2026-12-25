//! End-to-end encrypted peer cards: the name a person chose, sealed to each peer's receiving
//! key and signed (docs/specs/rate-limits.md "Peer cards"). Guests have no server username, so
//! this is how two people who met in person see each other's names; the server only relays
//! the sealed packets between people with a pending request or an active connection.
use crate::{crypto, decoded, encoded, purpose, text, verify_packet, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Map, Value};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};

/// Real mutual-connection hints per card; the rest of a large connection list is left out so a
/// card stays under the server's `peer_card_bytes`.
pub const MAX_MUTUAL_HINTS: usize = 224;
/// Hint lists are padded with random values to a multiple of this (at least one block), so the
/// recipient learns only a size bucket, not the exact number of connections.
pub const MUTUAL_HINT_BLOCK: usize = 32;
const MUTUAL_DOMAIN: &[u8] = b"socialhub-mutual-v1";
const MUTUAL_SALT_BYTES: usize = 16;
const MUTUAL_HINT_BYTES: usize = 8;

/// One hint: the first 8 bytes of SHA-256("socialhub-mutual-v1" || salt || account_id).
pub fn mutual_hint(salt: &[u8], account_id: &str) -> [u8; MUTUAL_HINT_BYTES] {
    let mut h = Sha256::new();
    h.update(MUTUAL_DOMAIN);
    h.update(salt);
    h.update(account_id.as_bytes());
    let mut out = [0; MUTUAL_HINT_BYTES];
    out.copy_from_slice(&h.finalize()[..MUTUAL_HINT_BYTES]);
    out
}

/// Hints for `ids` (at most [`MAX_MUTUAL_HINTS`], taken in the given order), padded with
/// `filler` values to the next multiple of [`MUTUAL_HINT_BLOCK`] and sorted.
pub fn mutual_hints<'a>(
    salt: &[u8],
    ids: impl IntoIterator<Item = &'a str>,
    mut filler: impl FnMut() -> [u8; MUTUAL_HINT_BYTES],
) -> Vec<String> {
    let mut hints: Vec<[u8; MUTUAL_HINT_BYTES]> = ids
        .into_iter()
        .take(MAX_MUTUAL_HINTS)
        .map(|id| mutual_hint(salt, id))
        .collect();
    let padded = hints.len().div_ceil(MUTUAL_HINT_BLOCK).max(1) * MUTUAL_HINT_BLOCK;
    while hints.len() < padded {
        hints.push(filler());
    }
    let mut hints: Vec<String> = hints.into_iter().map(encoded).collect();
    hints.sort_unstable();
    hints
}

/// The `mutual` field of a card for one recipient: a fresh salt and the hints of every active
/// connection except the recipient. Random bytes come from a fresh 32-byte key, expanded with
/// SHA-256 (it never leaves the device).
/// Raise to make every device send each peer one fresh card at its next start (self-heal).
/// 2 (7 Dec 2026): devices that missed a private picture replaced on another own device had
/// sent connections the replaced keys; the fresh card carries the current ones.
const CARD_HEAL: u64 = 2;

fn mutual_field<'a>(ids: impl IntoIterator<Item = &'a str>) -> Result<Value> {
    let seed = decoded(&crypto(json!({}), "random_key")?["key"])?;
    let mut counter = 0u64;
    let mut next = move || {
        counter += 1;
        Sha256::new()
            .chain_update(b"socialhub-mutual-random")
            .chain_update(&seed)
            .chain_update(counter.to_be_bytes())
            .finalize()
    };
    let salt = next()[..MUTUAL_SALT_BYTES].to_vec();
    let hints = mutual_hints(&salt, ids, || {
        let mut out = [0; MUTUAL_HINT_BYTES];
        out.copy_from_slice(&next()[..MUTUAL_HINT_BYTES]);
        out
    });
    Ok(json!({"salt":encoded(&salt),"hints":hints}))
}

/// A received `mutual` field, checked: a 16-byte salt and at most a padded maximum of 8-byte
/// hints. Anything else counts as no hints.
fn parse_mutual(v: &Value) -> Option<Value> {
    let salt = decoded(&v["salt"]).ok()?;
    let hints = v["hints"].as_array()?;
    let max = MAX_MUTUAL_HINTS.div_ceil(MUTUAL_HINT_BLOCK) * MUTUAL_HINT_BLOCK;
    (salt.len() == MUTUAL_SALT_BYTES
        && hints.len() <= max
        && hints
            .iter()
            .all(|h| decoded(h).is_ok_and(|b| b.len() == MUTUAL_HINT_BYTES)))
    .then(|| json!({"salt":v["salt"],"hints":v["hints"]}))
}

/// Of `candidates`, those whose hint under `stored.salt` is in `stored.hints`.
pub fn mutual_matches<'a>(
    stored: &Value,
    candidates: impl IntoIterator<Item = &'a str>,
) -> Vec<String> {
    let Ok(salt) = decoded(&stored["salt"]) else {
        return Vec::new();
    };
    let hints: BTreeSet<&str> = stored["hints"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .collect();
    candidates
        .into_iter()
        .filter(|id| hints.contains(encoded(mutual_hint(&salt, id)).as_str()))
        .map(str::to_owned)
        .collect()
}

/// The server's username rule: 3–40 characters, starting with a–z, then a–z, 0–9 or `_`.
/// Local guest names follow it too but need not be unique.
pub fn valid_username(name: &str) -> bool {
    (3..=40).contains(&name.len())
        && name.as_bytes()[0].is_ascii_lowercase()
        && name
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
}

/// What an opened peer card carries.
struct OpenedCard {
    name: String,
    private_name: Option<String>,
    mutual: Option<Value>,
    image: Value,
    background: Value,
    /// Past private pictures shared with people met (docs/specs/profile-picture-history.md).
    history: Value,
    profile_key: Value,
    meeting_place: Value,
    /// When the sender last set or edited the place (ms); `None` from older apps.
    meeting_place_at: Option<u64>,
    /// The sender's home address, when they let this account see it (`crate::home_address`).
    home: Option<Value>,
    birthday: Value,
    /// Events the sender is going to or interested in, for peers in their audience.
    event_marks: Value,
    /// The sender's running space check-in `{"s","u"}`, for peers in its audience.
    space_checkin: Value,
}

/// The card plaintext without the connection-only extras: the username when the person has one
/// (accounts; guests from before 30 Nov 2026), and the private name to active connections. A
/// guest has no username and can only be reached in person (QR), so a guest's card also tells
/// pending-request peers the private name: that is who the request is from. `None` when there
/// is no name to send.
fn card_base(
    username: Option<&str>,
    private_name: Option<&str>,
    version: u64,
    active: bool,
) -> Option<Value> {
    if username.is_none() && private_name.is_none() {
        return None;
    }
    let mut plain = json!({"v":1,"version":version});
    if let Some(name) = username {
        plain["username"] = json!(name);
    }
    if let Some(name) = private_name.filter(|_| active || username.is_none()) {
        plain["private_name"] = json!(name);
    }
    Some(plain)
}

/// The names in an opened card: the display name (the username, or the private name of a
/// guest without one) and the private name. A card needs at least one valid name.
fn card_names(plain: &Value) -> Result<(String, Option<String>)> {
    let private_name = card_private_name(&plain["private_name"]);
    let username = match &plain["username"] {
        Value::Null => None,
        v => {
            let name = v.as_str().filter(|n| valid_username(n));
            Some(name.context("invalid_card")?.to_owned())
        }
    };
    let name = username.or_else(|| private_name.clone());
    Ok((name.context("invalid_card")?, private_name))
}

/// A card's private name, checked with the shared-field rule; anything else is not shown.
fn card_private_name(value: &Value) -> Option<String> {
    let name = value.as_str()?;
    crate::private_profile::normalize_shared(&json!({ "name": name }))
        .ok()?
        .get("name")?
        .as_str()
        .map(str::to_owned)
}

fn card_context(from: &Value, to: &Value) -> Value {
    purpose("peer-card", json!({"from":from,"to":to}))
}

impl<T: Transport> Client<T> {
    /// The local profile: `{"username": name or null}`.
    pub fn profile(&self) -> Value {
        json!({"username":self.state["profile"]["username"]})
    }

    /// Set the name shown to peers. The version only grows (it is at least the wall clock in
    /// milliseconds), so a card from a restored device still replaces older ones.
    pub fn set_profile_username(&mut self, name: &str) -> Result<Value> {
        ensure!(valid_username(name), "invalid_username");
        self.store_profile_username(name);
        self.persist()?;
        Ok(self.profile())
    }

    /// After signup, upgrade or login: peers see the account username (republished by the
    /// next card sync, as the version changes).
    pub(crate) fn sync_profile_with_account(&mut self) {
        if let Some(name) = self.account["username"].as_str().filter(|n| !n.is_empty()) {
            let name = name.to_owned();
            self.store_profile_username(&name);
        }
    }

    fn store_profile_username(&mut self, name: &str) {
        if self.state["profile"]["username"] == name {
            return;
        }
        let previous = self.state["profile"]["version"].as_u64().unwrap_or(0);
        let version = (previous + 1).max((self.wall_clock)());
        // Only the name and the version change: the private picture and background (their
        // keys live here) stay. Replacing the whole profile here once dropped them.
        if !self.state["profile"].is_object() {
            self.state["profile"] = json!({});
        }
        self.state["profile"]["username"] = json!(name);
        self.state["profile"]["version"] = json!(version);
    }

    /// Ids of the active connections in the local cache (sorted).
    pub(crate) fn active_connection_ids(&self) -> Vec<String> {
        self.state["connections"]["rows"]
            .as_object()
            .map(|rows| rows.keys().cloned().collect())
            .unwrap_or_default()
    }

    /// When the set of active connections changed since the last card publication, bump the
    /// profile version so every peer gets a card with fresh mutual-connection hints.
    /// Returns whether the set changed.
    fn bump_version_on_connection_change(&mut self) -> Result<bool> {
        let ids = self.active_connection_ids();
        let digest = crate::digest(&json!(ids))?;
        if self.state["profile_connections_digest"] == digest.as_str() {
            return Ok(false);
        }
        if let Some(previous) = self.state["profile"]["version"].as_u64() {
            self.state["profile"]["version"] = json!((previous + 1).max((self.wall_clock)()));
        }
        self.state["profile_connections_digest"] = json!(digest);
        Ok(true)
    }

    /// Once per app start, before cards are published or opened: repair what a device that
    /// lived through older versions may hold stale (each step best effort, never failing the
    /// sync). The PQ vault (else hybrid cards and grants to this account don't open), the own
    /// private picture and background keys (another device may have replaced them; the old
    /// objects are gone), and one fresh card to every peer per heal generation, since a peer
    /// that could not open an earlier card can't ask for a new one.
    fn heal_device(&mut self) {
        if self.device_healed || self.token.is_null() {
            return;
        }
        self.device_healed = true;
        self.state["meeting_places_due"] = json!(true);
        // An address the private profile still carries (before 7 Dec 2026) moves to its record.
        let _ = self.migrate_home_address();
        if !self.is_anonymous() {
            let _ = self.refresh_pq_vault();
            // The server's current private picture and background decide, not just whether
            // this device has one (another device replaced them); a record that lags behind
            // this device is written again for the others.
            let me = self.account["id"].as_str().unwrap_or("").to_owned();
            match self.get(&format!("/people/{me}/profile-image/meta")) {
                Ok(meta) => {
                    let _ = self.sync_own_private_media(&meta, true);
                }
                Err(_) => {
                    let _ = self.restore_profile_image();
                }
            }
        }
        if self.state["card_heal"].as_u64() != Some(CARD_HEAL) {
            if let Some(previous) = self.state["profile"]["version"].as_u64() {
                self.state["profile"]["version"] = json!((previous + 1).max((self.wall_clock)()));
            }
            self.state["card_heal"] = json!(CARD_HEAL);
        }
    }

    /// Grant the met (and close-friends decoy) keys to connections that lack them. A QR scan
    /// activates the connection on the server without an `accept` on either device, so this is
    /// where both people's apps hand out their audience keys: when the set of connections
    /// changed, once per app start (self-heal for connections made before this existed or
    /// while a grant failed), and again after a failure (backing off a minute, doubling up to an
    /// hour). Guests have no audiences of their own. Never fails the card sync.
    fn heal_audiences(&mut self) {
        if self.is_anonymous() || self.token.is_null() || self.master.is_null() {
            return;
        }
        let now = (self.wall_clock)();
        let due = self.state["audiences_due"] == true || !self.audiences_checked;
        if !due
            || self.state["audiences_retry_at"]
                .as_u64()
                .is_some_and(|at| at > now)
        {
            return;
        }
        self.audiences_checked = true;
        // Only missing grants: a required rotation stays lazy (the next private post), as for
        // close-friend changes.
        match self.share_audiences_with(false) {
            Ok(_) => {
                if let Some(o) = self.state.as_object_mut() {
                    o.remove("audiences_due");
                    o.remove("audiences_retry_at");
                    o.remove("audiences_backoff_ms");
                }
            }
            Err(_) => {
                let backoff = self.state["audiences_backoff_ms"]
                    .as_u64()
                    .map(|b| (b * 2).min(3_600_000))
                    .unwrap_or(60_000);
                self.state["audiences_due"] = json!(true);
                self.state["audiences_backoff_ms"] = json!(backoff);
                self.state["audiences_retry_at"] = json!(now + backoff);
            }
        }
    }

    /// Check a username for signup: `{"valid","available","suggestions"}`.
    pub fn username_check(&mut self, name: &str) -> Result<Value> {
        self.query("/auth/username", "name", name)
    }

    /// Decline an incoming pending connection request.
    pub fn decline_connection(&mut self, request_id: &str) -> Result<Value> {
        self.post_json(&format!("/connections/{request_id}/decline"), json!({}))
    }

    fn pinned_or_fetched(&mut self, id: &str) -> Result<Value> {
        let pinned = &self.state["peers"][id];
        if pinned["receiving_public_key"].is_string() {
            return Ok(pinned.clone());
        }
        self.person(id)
    }

    /// Seal and publish this device's card to one peer if it has not seen the current version.
    /// Right after a QR redeem (Marco, 6 Dec 2026: the Connecting screen was slow): refresh the
    /// connection rows and send this device's card to the new connection only, so it sees the
    /// private name, picture and where we met at once. Republishing to every other connection
    /// (new mutual hints), audience grants and fetching cards follow on the next card sync,
    /// which the apps run within seconds.
    pub fn publish_new_connection_card(&mut self, peer_id: &str) -> Result<bool> {
        if self.state["profile"]["username"].is_null() && self.own_private_name().is_none() {
            return Ok(false);
        }
        if !self.state["profile"]["version"].is_u64() {
            self.bump_card_version();
        }
        self.connections_synced()?;
        self.state["audiences_due"] = json!(true);
        let sent = self.publish_peer_card(peer_id)?;
        self.persist()?;
        Ok(sent)
    }

    pub fn publish_peer_card(&mut self, peer_id: &str) -> Result<bool> {
        let Some(version) = self.state["profile"]["version"].as_u64() else {
            return Ok(false);
        };
        if self.state["cards_sent"][peer_id].as_u64() == Some(version) {
            return Ok(false);
        }
        // A card about to carry the home address is sealed from a fresh record and
        // close-friends list (checked within the last few seconds), so another device's
        // demotion or narrower visibility is never undone. A fresh check may bump the version.
        let connected = self.active_connection_ids().iter().any(|id| id == peer_id);
        if connected && self.home_for_peer(peer_id).is_some() {
            self.refresh_home_card(crate::home_address::CARD_CHECK_MS)?;
        }
        let Some(version) = self.state["profile"]["version"].as_u64() else {
            return Ok(false);
        };
        let username = self.state["profile"]["username"]
            .as_str()
            .map(str::to_owned);
        let private_name = self.own_private_name();
        // Only active connections learn (hashed, padded) hints of the sender's connections;
        // pending-request peers do not. Close-friend status is never part of a card.
        let active = self.active_connection_ids();
        let connected = active.iter().any(|id| id == peer_id);
        // The private name, photo, background and profile key go to connections only: someone
        // writing through a profile link gets nothing private (docs/specs/profile-links.md).
        let shared = connected;
        let Some(mut plain) = card_base(
            username.as_deref(),
            private_name.as_deref(),
            version,
            shared,
        ) else {
            return Ok(false);
        };
        let peer = self.pinned_or_fetched(peer_id)?;
        let me = self.account["id"].clone();
        let to = json!(peer_id);
        if connected {
            plain["mutual"] = mutual_field(
                active
                    .iter()
                    .map(String::as_str)
                    .filter(|id| *id != peer_id),
            )?;
            let place = &self.state["shared_meeting_places"][peer_id];
            if place.is_object() {
                plain["meeting_place"] = place.clone();
            }
            // Also for a cleared place, so the other side clears it too.
            if let Some(at) = self.state["meeting_places_at"][peer_id].as_u64() {
                plain["meeting_place_at"] = json!(at);
            }
            // Every connection's card has this field at one size; only those allowed to see
            // the address find it inside.
            plain["home"] = crate::home_address::card_home(self.home_for_peer(peer_id).as_ref())?;
        }
        if shared {
            // Connections can refresh the private profile (docs/specs/private-profile.md).
            if let Some(key) = self.own_profile_key() {
                plain["profile_key"] =
                    json!(crate::private_profile::qr_key(&decoded(&json!(key))?));
            }
            // The private profile image (manifests with keys and the check id): connections only.
            let image = self.card_image();
            if !image.is_null() {
                plain["image"] = image;
            }
            let background = self.card_background();
            if !background.is_null() {
                plain["background"] = background;
            }
            let history = self.card_history();
            if history.as_array().is_some_and(|h| !h.is_empty()) {
                plain["history"] = history;
            }
            // The birthday, only when this person is in the chosen audience.
            if let Some(birthday) = self.birthday_for_peer(peer_id) {
                plain["birthday"] = birthday;
            }
            // Events going to or interested in, only for the chosen audience.
            if let Some(marks) = self.event_marks_for_peer(peer_id) {
                plain["event_marks"] = marks;
            }
            // A running space check-in, only for its audience (docs/specs/check-ins.md).
            if let Some(entry) = self.space_checkin_for_peer(peer_id) {
                plain["space_checkin"] = entry;
            }
        }
        let grant = self.wrap_for(
            &peer,
            &json!(encoded(crate::canonical(&plain)?)),
            &card_context(&me, &to),
        )?;
        let message =
            json!({"v":1,"purpose":"peer-card","from":me,"to":to,"version":version,"grant":grant});
        let packet = self.packet(message, false)?;
        match self.call(
            "PUT",
            &format!("/connections/cards/{peer_id}"),
            Some(packet),
            Default::default(),
        ) {
            Ok(_) => {}
            // A newer card from another device of this account is already there.
            Err(e) if e.to_string() == "409: card_version_regression" => {}
            Err(e) => return Err(e),
        }
        if !self.state["cards_sent"].is_object() {
            self.state["cards_sent"] = json!({});
        }
        self.state["cards_sent"][peer_id] = json!(version);
        Ok(true)
    }

    /// Everyone this device may send a card to: active connections and both directions of
    /// pending requests.
    fn card_peers(&mut self) -> Result<BTreeSet<String>> {
        let me = self.account["id"].clone();
        let mut peers: BTreeSet<String> = self
            .connections_synced()?
            .iter()
            .filter_map(|c| c["peer"]["id"].as_str().map(str::to_owned))
            .collect();
        let requests = self.get("/connections/requests")?;
        for r in requests["requests"]
            .as_array()
            .context("invalid_requests")?
        {
            if r["state"] != "pending" {
                continue;
            }
            let other = if r["sender_id"] == me {
                &r["recipient_id"]
            } else {
                &r["sender_id"]
            };
            peers.insert(text(other)?.to_owned());
        }
        // Profile link chats (best effort: an older server has no such list).
        if let Ok(linked) = self.link_card_peers() {
            peers.extend(linked);
        }
        Ok(peers)
    }

    /// Publish the own card where needed (best effort per peer), then fetch, verify and open
    /// incoming cards. Returns `{"names":{peer_id: username}, "mutuals":{peer_id: [account_id]}}`
    /// (see [`Self::mutual_connections`]).
    /// Right after the `connections_sync` wake (someone redeemed this account's QR): send this
    /// device's card to every connection that never got one, and nothing else, so the new
    /// contact opens the profile within a round trip or two (privacy PA-4). Returns how many
    /// cards went out.
    pub fn publish_cards_to_new_connections(&mut self) -> Result<usize> {
        if self.state["profile"]["username"].is_null() && self.own_private_name().is_none() {
            return Ok(0);
        }
        if !self.state["profile"]["version"].is_u64() {
            self.bump_card_version();
        }
        self.connections_synced()?;
        let fresh: Vec<String> = self
            .card_peers()?
            .into_iter()
            .filter(|p| self.state["cards_sent"][p].is_null())
            .collect();
        let mut sent = 0;
        for peer in &fresh {
            if self.publish_peer_card(peer).unwrap_or(false) {
                sent += 1;
            }
        }
        if sent > 0 {
            self.state["audiences_due"] = json!(true);
        }
        self.persist()?;
        Ok(sent)
    }

    pub fn sync_peer_cards(&mut self) -> Result<Value> {
        self.heal_device();
        if self.state["profile"]["username"].is_string() || self.own_private_name().is_some() {
            if !self.state["profile"]["version"].is_u64() {
                // A guest that only has a private name: its first card version.
                self.bump_card_version();
            }
            // Never send connections the keys of a picture another own device replaced.
            self.check_own_media_before_cards();
            let peers = self.card_peers()?;
            if self.bump_version_on_connection_change()? {
                self.state["audiences_due"] = json!(true);
            }
            // Cards about to go out are sealed from a fresh home address record and
            // close-friends list (another device may have changed them); otherwise they are
            // checked once a minute. Without a fresh copy, no card goes out this round.
            // A birthday or audience changed on another device reaches the cards too.
            let _ = self.refresh_own_birthday();
            self.refresh_own_event_marks();
            let version = self.state["profile"]["version"].as_u64();
            let due = peers
                .iter()
                .any(|p| self.state["cards_sent"][p].as_u64() != version);
            let max_age = if due {
                crate::home_address::CARD_CHECK_MS
            } else {
                crate::home_address::SYNC_INTERVAL_MS
            };
            if self.refresh_home_card(max_age).is_ok() {
                for peer in peers {
                    // One unreachable peer (e.g. a deleted account) must not block the others.
                    let _ = self.publish_peer_card(&peer);
                }
            }
        }
        self.heal_audiences();
        self.receive_peer_cards()
    }

    /// Fetch and open the cards waiting for this account (one request): the part of
    /// [`Self::sync_peer_cards`] a scanner needs right after a QR redeem, because the profile
    /// key now arrives in the owner's first card (privacy PA-4).
    pub fn receive_peer_cards(&mut self) -> Result<Value> {
        let me = self.account["id"].clone();
        let response = self.get("/connections/cards")?;
        for card in response["cards"].as_array().context("invalid_cards")? {
            let Some(from) = card["from"].as_str().map(str::to_owned) else {
                continue;
            };
            if let Ok(OpenedCard {
                name,
                private_name,
                mutual,
                image,
                background,
                history,
                profile_key,
                meeting_place,
                meeting_place_at,
                home,
                birthday,
                event_marks,
                space_checkin,
            }) = self.open_peer_card(&me, &from, &card["packet"])
            {
                self.peer_card_profile_key(&from, &profile_key);
                for key in [
                    "peer_names",
                    "peer_private_names",
                    "peer_mutuals",
                    "peer_images",
                    "peer_backgrounds",
                    "peer_history",
                    "peer_meeting_places",
                    "peer_home_addresses",
                ] {
                    if !self.state[key].is_object() {
                        self.state[key] = json!({});
                    }
                }
                self.state["peer_names"][&from] = json!(name);
                // The latest card decides: one without the address (demoted, cleared, or the
                // visibility narrowed) removes it.
                let homes = self.state["peer_home_addresses"]
                    .as_object_mut()
                    .context("invalid_state")?;
                match home {
                    Some(h) => homes.insert(from.clone(), h),
                    None => homes.remove(&from),
                };
                let private_names = self.state["peer_private_names"]
                    .as_object_mut()
                    .context("invalid_state")?;
                match private_name {
                    Some(n) => private_names.insert(from.clone(), json!(n)),
                    None => private_names.remove(&from),
                };
                self.store_peer_birthday(&from, &birthday);
                self.store_peer_event_marks(&from, &event_marks);
                self.store_peer_space_checkin(&from, &space_checkin);
                self.state["peer_images"][&from] = image;
                self.state["peer_backgrounds"][&from] = background;
                self.state["peer_history"][&from] = history;
                self.merge_meeting_place(&from, meeting_place, meeting_place_at);
                let stored = self.state["peer_mutuals"]
                    .as_object_mut()
                    .context("invalid_state")?;
                match mutual {
                    Some(m) => stored.insert(from, m),
                    None => stored.remove(&from),
                };
            }
        }
        // The contact entry linked to a connection follows the agreed "where we met" (and an
        // edit of it is shared), checked after a change and once per start.
        let mut contacts_changed = false;
        if self.state["meeting_places_due"] == true {
            let before = self.contacts()["pending"].clone();
            if self.reconcile_meeting_places(None).is_ok() {
                if let Some(o) = self.state.as_object_mut() {
                    o.remove("meeting_places_due");
                }
            }
            contacts_changed = self.contacts()["pending"] != before;
        }
        self.persist()?;
        let mut out = json!({
            "names": self.peer_names(),
            "mutuals": self.mutual_connections(),
            "connection_revision": self.state["connections"]["revision"],
        });
        if contacts_changed {
            out["contacts_changed"] = json!(true);
        }
        Ok(out)
    }

    pub fn share_meeting_place(&mut self, peer_id: &str, place: Value) -> Result<()> {
        self.connections_synced()?;
        ensure!(
            self.active_connection_ids().iter().any(|id| id == peer_id),
            "not_connected"
        );
        crate::contact_model::validate_field("met", &place)?;
        for key in ["shared_meeting_places", "meeting_places_at"] {
            if !self.state[key].is_object() {
                self.state[key] = json!({});
            }
        }
        if self.state["shared_meeting_places"][peer_id] != place
            || !self.state["meeting_places_at"][peer_id].is_u64()
        {
            // Last edit wins between the two people: the edit time travels with the place.
            let previous = self.state["meeting_places_at"][peer_id]
                .as_u64()
                .unwrap_or(0);
            let at = (previous + 1).max((self.wall_clock)());
            self.state["shared_meeting_places"][peer_id] = place;
            self.state["meeting_places_at"][peer_id] = json!(at);
            self.bump_card_version();
            self.persist()?;
        }
        self.publish_peer_card(peer_id)?;
        self.persist()
    }

    /// Where this device's account met each active connection: the value both people agreed
    /// on by last edit (either side may set or edit it), else what an older app sent.
    pub fn peer_meeting_places(&self) -> Value {
        let map: Map<String, Value> = self
            .active_connection_ids()
            .into_iter()
            .filter_map(|id| {
                let place = if self.state["meeting_places_at"][&id].is_u64() {
                    &self.state["shared_meeting_places"][&id]
                } else {
                    &self.state["peer_meeting_places"][&id]
                };
                place
                    .as_object()
                    .map(|_| (id.clone(), crate::contact_model::place_view(place)))
            })
            .collect();
        Value::Object(map)
    }

    /// A place from `from`'s card: newer than what this side holds (by edit time) replaces it,
    /// so both people end up with the latest edit. A card from an older app (no time) only fills
    /// in a place this side never set. Equal times keep this side's value (deterministic: both
    /// sides then already hold the same edit).
    fn merge_meeting_place(&mut self, from: &str, place: Value, at: Option<u64>) {
        for key in [
            "peer_meeting_places",
            "shared_meeting_places",
            "meeting_places_at",
        ] {
            if !self.state[key].is_object() {
                self.state[key] = json!({});
            }
        }
        if place.is_object() {
            self.state["peer_meeting_places"][from] = place.clone();
        }
        let Some(at) = at else { return };
        let local = self.state["meeting_places_at"][from].as_u64().unwrap_or(0);
        if at > local {
            self.state["shared_meeting_places"][from] = place;
            self.state["meeting_places_at"][from] = json!(at);
            self.state["meeting_places_due"] = json!(true);
        }
    }

    /// Mutual connections by peer: for every active connection that sent hints, the viewer's
    /// other active connections whose hint is in that peer's card
    /// (`{peer_id: [account_id, …]}`, sorted). Close and met connections count alike.
    pub fn mutual_connections(&self) -> Value {
        let active = self.active_connection_ids();
        let mut out = BTreeMap::new();
        for peer in &active {
            let stored = &self.state["peer_mutuals"][peer];
            if !stored.is_object() {
                continue;
            }
            let others = active.iter().map(String::as_str).filter(|id| id != peer);
            out.insert(peer.clone(), json!(mutual_matches(stored, others)));
        }
        json!(out)
    }

    fn open_peer_card(&mut self, me: &Value, from: &str, packet: &Value) -> Result<OpenedCard> {
        let m = &packet["message"];
        ensure!(
            m["v"] == 1 && m["purpose"] == "peer-card" && m["from"] == from && m["to"] == *me,
            "invalid_card"
        );
        let person = self.pinned_or_fetched(from)?;
        verify_packet(&person, packet)?;
        let opened = self.open_grant(&m["grant"], &card_context(&json!(from), me))?;
        let plain: Value = serde_json::from_slice(&decoded(&opened)?)?;
        ensure!(
            plain["v"] == 1 && plain["version"] == m["version"],
            "invalid_card"
        );
        let (name, private_name) = card_names(&plain)?;
        let image = if crate::profile_image::valid_private_image(&plain["image"]) {
            plain["image"].clone()
        } else {
            Value::Null
        };
        let background = if crate::profile_image::valid_private_background(&plain["background"]) {
            plain["background"].clone()
        } else {
            Value::Null
        };
        Ok(OpenedCard {
            name,
            private_name,
            mutual: parse_mutual(&plain["mutual"]),
            image,
            background,
            history: crate::profile_pictures::card_history_of(&plain["history"]),
            profile_key: plain["profile_key"].clone(),
            birthday: plain["birthday"].clone(),
            event_marks: plain["event_marks"].clone(),
            space_checkin: plain["space_checkin"].clone(),
            meeting_place: if crate::contact_model::validate_field("met", &plain["meeting_place"])
                .is_ok()
            {
                plain["meeting_place"].clone()
            } else {
                Value::Null
            },
            meeting_place_at: plain["meeting_place_at"].as_u64(),
            home: crate::home_address::open_card_home(&plain["home"]),
        })
    }

    /// The home address (stored form) an active connection sent in its last card, or `null`.
    pub fn peer_home_address(&self, peer_id: &str) -> Value {
        if !self.active_connection_ids().iter().any(|id| id == peer_id) {
            return Value::Null;
        }
        self.state["peer_home_addresses"][peer_id].clone()
    }

    /// Home addresses active connections let this account see, by peer id (display form:
    /// decimal `latitude`/`longitude`). Only what their latest cards carry.
    pub fn peer_home_addresses(&self) -> Value {
        let map: Map<String, Value> = self
            .active_connection_ids()
            .into_iter()
            .filter_map(|id| {
                let home = &self.state["peer_home_addresses"][&id];
                home.is_object()
                    .then(|| (id.clone(), crate::contact_model::place_view(home)))
            })
            .collect();
        Value::Object(map)
    }

    /// Private names received in peer cards (connections only), by peer id. Connected people
    /// are shown by this name, falling back to the card's username.
    pub fn peer_private_names(&self) -> Value {
        Value::Object(
            self.state["peer_private_names"]
                .as_object()
                .cloned()
                .unwrap_or_else(Map::new),
        )
    }

    /// Names received in peer cards, by peer id.
    pub fn peer_names(&self) -> Value {
        Value::Object(
            self.state["peer_names"]
                .as_object()
                .cloned()
                .unwrap_or_else(Map::new),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn counter_filler() -> impl FnMut() -> [u8; MUTUAL_HINT_BYTES] {
        let mut n = 0u64;
        move || {
            n += 1;
            let mut out = [0; MUTUAL_HINT_BYTES];
            out.copy_from_slice(&Sha256::digest(n.to_be_bytes())[..MUTUAL_HINT_BYTES]);
            out
        }
    }

    #[test]
    fn hint_is_the_domain_separated_truncated_hash() {
        let salt = [7u8; 16];
        let mut input = b"socialhub-mutual-v1".to_vec();
        input.extend_from_slice(&salt);
        input.extend_from_slice(b"acct-1");
        assert_eq!(
            mutual_hint(&salt, "acct-1")[..],
            Sha256::digest(&input)[..8]
        );
        assert_ne!(
            mutual_hint(&salt, "acct-1"),
            mutual_hint(&[8u8; 16], "acct-1")
        );
        assert_ne!(mutual_hint(&salt, "acct-1"), mutual_hint(&salt, "acct-2"));
    }

    #[test]
    fn hints_are_padded_to_blocks_sorted_and_capped() {
        let salt = [1u8; 16];
        let ids: Vec<String> = (0..300).map(|i| format!("id-{i}")).collect();
        for (count, expected) in [(0, 32), (1, 32), (32, 32), (33, 64), (224, 224), (300, 224)] {
            let hints = mutual_hints(
                &salt,
                ids[..count].iter().map(String::as_str),
                counter_filler(),
            );
            assert_eq!(hints.len(), expected, "{count}");
            let mut sorted = hints.clone();
            sorted.sort();
            assert_eq!(hints, sorted);
            assert!(hints.iter().all(|h| decoded(&json!(h)).unwrap().len() == 8));
        }
        let field = mutual_field(["a", "b"]).unwrap();
        assert_eq!(decoded(&field["salt"]).unwrap().len(), 16);
        assert_ne!(field["salt"], mutual_field(["a", "b"]).unwrap()["salt"]);
        assert!(parse_mutual(&field).is_some());
        assert!(parse_mutual(&json!({"salt":field["salt"],"hints":["eA=="]})).is_none());
        assert!(parse_mutual(&Value::Null).is_none());
    }

    #[test]
    fn matches_are_the_intersection_with_the_candidates() {
        let salt = [3u8; 16];
        let hints = mutual_hints(&salt, ["c", "d", "e"], counter_filler());
        let stored = json!({"salt":encoded(salt),"hints":hints});
        assert_eq!(
            mutual_matches(&stored, ["a", "c", "e", "z"]),
            vec!["c", "e"]
        );
        assert!(mutual_matches(&stored, ["a", "b"]).is_empty());
        let other_salt = json!({"salt":encoded([4u8; 16]),"hints":stored["hints"]});
        assert!(mutual_matches(&other_salt, ["c", "d", "e"]).is_empty());
    }

    #[test]
    fn guest_cards_carry_the_private_name_even_to_pending_peers() {
        // A guest (no username): the private name is the only name, also for a pending request.
        for active in [false, true] {
            let plain = card_base(None, Some("Marco"), 5, active).unwrap();
            assert_eq!(plain, json!({"v":1,"version":5,"private_name":"Marco"}));
            assert_eq!(
                card_names(&plain).unwrap(),
                ("Marco".to_owned(), Some("Marco".to_owned()))
            );
        }
        // An account: the username for everyone, the private name for connections only.
        let pending = card_base(Some("marco_b"), Some("Marco"), 5, false).unwrap();
        assert_eq!(pending, json!({"v":1,"version":5,"username":"marco_b"}));
        assert_eq!(card_names(&pending).unwrap(), ("marco_b".to_owned(), None));
        let active = card_base(Some("marco_b"), Some("Marco"), 5, true).unwrap();
        assert_eq!(
            card_names(&active).unwrap(),
            ("marco_b".to_owned(), Some("Marco".to_owned()))
        );
        // Nothing to say: no card. A card without a valid name is refused.
        assert!(card_base(None, None, 5, true).is_none());
        for bad in [
            json!({"v":1,"version":5}),
            json!({"v":1,"version":5,"username":"Not Valid","private_name":"Marco"}),
            json!({"v":1,"version":5,"private_name":"x".repeat(201)}),
        ] {
            assert_eq!(card_names(&bad).unwrap_err().to_string(), "invalid_card");
        }
    }

    #[test]
    fn username_rule_matches_the_server() {
        for ok in ["ari", "a_b_2", &"x".repeat(40)] {
            assert!(valid_username(ok), "{ok}");
        }
        for bad in [
            "ab",
            "2ari",
            "_ari",
            "Ari",
            "ari-b",
            "ärí",
            &"x".repeat(41),
            "",
        ] {
            assert!(!valid_username(bad), "{bad}");
        }
    }

    #[test]
    fn card_private_name_follows_the_shared_name_rule() {
        assert_eq!(
            card_private_name(&json!("  Christopher ")).as_deref(),
            Some("Christopher")
        );
        assert_eq!(
            card_private_name(&json!("Anthony")).as_deref(),
            Some("Anthony")
        );
        for missing in [
            json!(null),
            json!(""),
            json!("   "),
            json!(3),
            json!("x".repeat(201)),
        ] {
            assert_eq!(card_private_name(&missing), None, "{missing}");
        }
    }
}
