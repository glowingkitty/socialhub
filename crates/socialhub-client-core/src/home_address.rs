//! The own home address and who sees it (docs/specs/private-profile.md, "Home address and who
//! sees it"; owner decision, 7 Dec 2026).
//!
//! The address is never part of the private profile (whose key travels in the QR code and to
//! every connection) and never public. It lives in one owner record (`home_address`, sealed
//! with the master key, padded to a fixed size) together with its visibility:
//! `close_friends` (the default) or `met` ("Everyone I've met"). Other devices of the account
//! read the same record.
//!
//! Connections get it in their end-to-end encrypted peer card: every active connection's card
//! carries a `home` field of the same padded size, holding the address when that connection
//! may see it and nothing otherwise, so the server cannot tell close friends from the size.
//! Pending requests and profile-link peers never get the field. Changing the address, its
//! visibility or the close-friends list bumps the card version, so every connection gets a new
//! card and a demoted friend loses the address with the next one.
use crate::{array, canonical, contact_model, digest, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Map, Value};

/// Owner record purpose (allowlisted by the server).
pub const HOME_ADDRESS: &str = "home_address";
/// The record plaintext is padded to exactly this many bytes.
const RECORD_BYTES: usize = 1024;
/// The `home` field of a card is padded to exactly this many bytes (canonical JSON).
pub const CARD_HOME_BYTES: usize = 1024;
/// Largest address (canonical JSON of the stored place), so it fits both pads.
const ADDRESS_BYTES: usize = 900;
/// How long the own record is trusted before a card sync checks it again (another device may
/// have changed it).
pub const SYNC_INTERVAL_MS: u64 = 60_000;
/// A card is sealed only from a record and close-friends list checked this recently.
pub const CARD_CHECK_MS: u64 = 5_000;

pub const CLOSE_FRIENDS: &str = "close_friends";
pub const MET: &str = "met";

/// Validate a home address place: `null`, or the contact model's `home_address` place in its
/// stored form. Decimal `latitude`/`longitude` (the display form) are accepted and stored as
/// micro-degrees. Empty text values are dropped.
pub fn normalize_address(v: &Value) -> Result<Value> {
    if v.is_null() {
        return Ok(Value::Null);
    }
    let o = v.as_object().context("invalid_home_address")?;
    let mut out = Map::new();
    for (k, value) in o {
        match k.as_str() {
            "latitude" | "longitude" => continue,
            _ if value.is_null() || value.as_str().is_some_and(|s| s.trim().is_empty()) => continue,
            _ => {
                let value = match value.as_str() {
                    Some(s) => json!(s.trim()),
                    None => value.clone(),
                };
                out.insert(k.clone(), value);
            }
        }
    }
    if !out.contains_key("lat_e6") {
        if let (Some(lat), Some(lon)) = (o.get("latitude"), o.get("longitude")) {
            let (lat, lon) = (
                lat.as_f64().context("invalid_coordinates")?,
                lon.as_f64().context("invalid_coordinates")?,
            );
            let (lat, lon) = contact_model::parse_coordinates(&format!("{lat},{lon}"))?;
            out.insert("lat_e6".into(), json!(lat));
            out.insert("lon_e6".into(), json!(lon));
        }
    }
    if out.is_empty() {
        return Ok(Value::Null);
    }
    let place = Value::Object(out);
    contact_model::validate_field("home_address", &place)?;
    ensure!(place.get("label").is_some(), "invalid_home_address");
    ensure!(
        canonical(&place)?.len() <= ADDRESS_BYTES,
        "home_address_too_large"
    );
    Ok(place)
}

/// `close_friends` (also for a missing value) or `met`.
pub fn parse_visibility(v: &Value) -> Result<&'static str> {
    match v.as_str() {
        None if v.is_null() => Ok(CLOSE_FRIENDS),
        Some(CLOSE_FRIENDS) => Ok(CLOSE_FRIENDS),
        Some(MET) => Ok(MET),
        _ => anyhow::bail!("invalid_home_address_visibility"),
    }
}

/// `value` with `pad` spaces filling its canonical JSON to exactly `size` bytes.
fn padded(mut value: Value, size: usize) -> Result<Value> {
    value["pad"] = json!("");
    let base = canonical(&value)?.len();
    ensure!(base <= size, "home_address_too_large");
    value["pad"] = json!(" ".repeat(size - base));
    Ok(value)
}

/// The record plaintext.
fn record_payload(address: &Value, visibility: &str) -> Result<Value> {
    padded(
        json!({"v":1,"address":address,"visibility":visibility}),
        RECORD_BYTES,
    )
}

/// The `home` field of one card: the address when the recipient may see it, else `null`,
/// always exactly [`CARD_HOME_BYTES`] long.
pub fn card_home(address: Option<&Value>) -> Result<Value> {
    padded(
        json!({"address":address.cloned().unwrap_or(Value::Null)}),
        CARD_HOME_BYTES,
    )
}

/// The address in a received card's `home` field, checked; anything else is no address.
pub fn open_card_home(home: &Value) -> Option<Value> {
    normalize_address(&home["address"])
        .ok()
        .filter(|a| !a.is_null())
}

impl<T: Transport> Client<T> {
    fn home_state(&self) -> &Value {
        &self.state["home_address"]
    }

    /// The own address (stored form) and visibility from the local copy.
    pub(crate) fn own_home(&self) -> (Value, &'static str) {
        let h = self.home_state();
        let address = normalize_address(&h["address"]).unwrap_or(Value::Null);
        (
            address,
            parse_visibility(&h["visibility"]).unwrap_or(CLOSE_FRIENDS),
        )
    }

    /// `{"address": place (display form) | null, "visibility": "close_friends" | "met"}`.
    pub fn home_address_view(&self) -> Value {
        let (address, visibility) = self.own_home();
        json!({
            "address": if address.is_null() { Value::Null } else { contact_model::place_view(&address) },
            "visibility": visibility,
        })
    }

    /// Fetch the own record (another device may have changed it).
    pub fn sync_home_address(&mut self) -> Result<()> {
        if self.is_anonymous() || self.token.is_null() {
            return Ok(());
        }
        let records = self.records(HOME_ADDRESS)?;
        // One record per account; should two devices ever create one at once, the highest
        // revision (then id) wins and the next save goes to it.
        let newest = array(&records)?
            .iter()
            .max_by_key(|r| {
                (
                    r["revision"].as_u64().unwrap_or(0),
                    r["id"].as_str().unwrap_or("").to_owned(),
                )
            })
            .cloned();
        let synced_at = (self.wall_clock)();
        self.state["home_address"] = match newest {
            Some(r) => json!({
                "record_id": r["id"],
                "revision": r["revision"],
                "address": normalize_address(&r["data"]["address"]).unwrap_or(Value::Null),
                "visibility": parse_visibility(&r["data"]["visibility"]).unwrap_or(CLOSE_FRIENDS),
                "synced_at": synced_at,
            }),
            None => {
                json!({"revision":0,"address":null,"visibility":CLOSE_FRIENDS,"synced_at":synced_at})
            }
        };
        Ok(())
    }

    /// Set or clear the own home address and who sees it (`home_address_set`). `visibility`
    /// `None` keeps the current one (`close_friends` when there is none). Connections get the
    /// change with their next card. Accounts only: guests have no owner records.
    pub fn set_home_address(
        &mut self,
        address: &Value,
        visibility: Option<&Value>,
    ) -> Result<Value> {
        let address = normalize_address(address)?;
        let visibility = visibility.map(parse_visibility).transpose()?;
        if self.is_anonymous() {
            ensure!(address.is_null(), "account_required");
            return Ok(self.home_address_view());
        }
        ensure!(!self.token.is_null(), "offline");
        for attempt in 0..2 {
            self.sync_home_address()?;
            let (current, current_visibility) = self.own_home();
            let visibility = visibility.unwrap_or(current_visibility);
            if current == address && current_visibility == visibility {
                break;
            }
            let h = self.home_state().clone();
            let revision = h["revision"].as_u64().unwrap_or(0);
            match self.save_record(
                &record_payload(&address, visibility)?,
                HOME_ADDRESS,
                h["record_id"].as_str(),
                revision,
            ) {
                Ok(id) => {
                    self.state["home_address"] = json!({
                        "record_id": id, "revision": revision + 1, "address": address,
                        "visibility": visibility, "synced_at": (self.wall_clock)(),
                    });
                    break;
                }
                // Another device saved first: read its version and apply this change on top.
                Err(e) if attempt == 0 && e.to_string().starts_with("409") => continue,
                Err(e) => return Err(e),
            }
        }
        self.home_card_changed()?;
        self.persist()?;
        Ok(self.home_address_view())
    }

    /// Whether `peer_id` (an active connection) may see the own address, from the local copies
    /// of the record and the close-friends list.
    pub(crate) fn home_for_peer(&self, peer_id: &str) -> Option<Value> {
        let (address, visibility) = self.own_home();
        if address.is_null() {
            return None;
        }
        (visibility == MET || self.cached_close_friends().contains(peer_id)).then_some(address)
    }

    /// What the cards carry, as one digest: the address, the visibility and (only when it
    /// matters) the close-friends list.
    fn home_card_digest(&self) -> Result<String> {
        let (address, visibility) = self.own_home();
        let members = if !address.is_null() && visibility == CLOSE_FRIENDS {
            json!(self.cached_close_friends())
        } else {
            json!([])
        };
        digest(&json!({"address":address,"visibility":visibility,"members":members}))
    }

    /// After a local change of the address, its visibility or the close-friends list: when
    /// what cards carry changed, bump the card version so every connection gets a new card.
    pub(crate) fn home_card_changed(&mut self) -> Result<()> {
        let digest = self.home_card_digest()?;
        if self.state["home_card_digest"] == digest.as_str() {
            return Ok(());
        }
        if self.state["profile"]["version"].is_u64() {
            self.bump_card_version();
        }
        self.state["home_card_digest"] = json!(digest);
        Ok(())
    }

    /// Before cards are sealed: refresh the record and (when the address goes to close friends
    /// only) the close-friends list unless checked within `max_age` ms, so a card never
    /// carries the address to someone another device has since demoted. Card syncs about to
    /// publish use [`CARD_CHECK_MS`]; otherwise [`SYNC_INTERVAL_MS`] (picking up other
    /// devices' changes, which then bump the card version).
    pub fn refresh_home_card(&mut self, max_age: u64) -> Result<()> {
        if self.is_anonymous() || self.token.is_null() || self.master.is_null() {
            return Ok(());
        }
        let now = (self.wall_clock)();
        let checked = self.home_state()["synced_at"].as_u64().unwrap_or(0);
        if checked + max_age > now && checked <= now {
            return Ok(());
        }
        self.sync_home_address()?;
        let (address, visibility) = self.own_home();
        if !address.is_null() && visibility == CLOSE_FRIENDS {
            self.close_friends()?;
        }
        self.home_card_changed()
    }

    /// Move an address the private profile used to carry (`shared.home_address`, before
    /// 7 Dec 2026) into the record, visible to close friends, unless the record already exists;
    /// then republish the private profile without it. Runs once per app start and after a
    /// sync found one.
    pub fn migrate_home_address(&mut self) -> Result<()> {
        let local = self.state["private_profile"]["shared"]
            .as_object_mut()
            .and_then(|o| o.remove("home_address"));
        let remote = self.state["private_profile"]["legacy_home"].clone();
        let legacy = match local {
            Some(v) if !v.is_null() => v,
            _ => remote,
        };
        if legacy.is_null() {
            return Ok(());
        }
        // Kept until the published version no longer holds it.
        self.state["private_profile"]["legacy_home"] = legacy.clone();
        if self.token.is_null() {
            return Ok(());
        }
        if !self.is_anonymous() {
            self.sync_home_address()?;
            if self.home_state()["record_id"].is_null() {
                if let Ok(address) = normalize_address(&legacy) {
                    if !address.is_null() {
                        self.set_home_address(&address, Some(&json!(CLOSE_FRIENDS)))?;
                    }
                }
            }
        }
        // The published version still holds it: replace it with one that does not (guests
        // lose it, as they cannot hold an owner record).
        if self.state["private_profile"]["key"].is_string() {
            self.republish_private_profile()?;
        }
        if let Some(p) = self.state["private_profile"].as_object_mut() {
            p.remove("legacy_home");
        }
        self.persist()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn addresses_are_validated_and_take_both_coordinate_forms() {
        assert_eq!(normalize_address(&Value::Null).unwrap(), Value::Null);
        assert_eq!(
            normalize_address(&json!({"label":"  ","city":""})).unwrap(),
            Value::Null
        );
        let a = normalize_address(&json!({"label":" Example Street 1 ","city":"Berlin","latitude":52.52,"longitude":13.405})).unwrap();
        assert_eq!(
            a,
            json!({"label":"Example Street 1","city":"Berlin","lat_e6":52520000,"lon_e6":13405000})
        );
        assert_eq!(normalize_address(&a).unwrap(), a);
        for (bad, error) in [
            (json!("Berlin"), "invalid_home_address"),
            (json!({"label":"x","age":3}), "invalid_home_address"),
            (json!({"city":"Berlin"}), "invalid_home_address"),
            (json!({"label":"x","lat_e6":1}), "invalid_coordinates"),
        ] {
            assert_eq!(
                normalize_address(&bad).unwrap_err().to_string(),
                error,
                "{bad}"
            );
        }
        assert_eq!(parse_visibility(&Value::Null).unwrap(), CLOSE_FRIENDS);
        assert_eq!(parse_visibility(&json!("met")).unwrap(), MET);
        assert!(parse_visibility(&json!("public")).is_err());
    }

    #[test]
    fn card_field_and_record_have_one_size_whatever_they_hold() {
        let big = normalize_address(&json!({
            "label":"l".repeat(400),"street":"s".repeat(100),"housenumber":"h".repeat(20),
            "postcode":"p".repeat(20),"city":"c".repeat(100),"country":"k".repeat(60),
            "lat_e6":-90000000,"lon_e6":-180000000,"source":"typed"
        }))
        .unwrap();
        assert!(canonical(&big).unwrap().len() > 800);
        let small = json!({"label":"A 1"});
        for address in [None, Some(&small), Some(&big)] {
            let home = card_home(address).unwrap();
            assert_eq!(canonical(&home).unwrap().len(), CARD_HOME_BYTES);
            assert_eq!(open_card_home(&home).as_ref(), address);
            let record = record_payload(&address.cloned().unwrap_or(Value::Null), MET).unwrap();
            assert_eq!(canonical(&record).unwrap().len(), RECORD_BYTES);
        }
        // Multi-byte text counts by bytes: an address that would overflow the pad is refused.
        let wide = json!({"label":"\u{1F3E0}".repeat(500)});
        assert_eq!(
            normalize_address(&wide).unwrap_err().to_string(),
            "home_address_too_large"
        );
        assert_eq!(
            open_card_home(&json!({"address":{"label":"x","bad":1}})),
            None
        );
        assert_eq!(open_card_home(&Value::Null), None);
    }
}
