//! The drawing someone in lockdown mode has instead of a picture (docs/specs/drawn-pictures.md).
//!
//! A choice is a few small words, never an image: `{"thing","background"}` for an animal or a
//! thing, or `{"person":{…}}` for a drawn person. The apps turn it into a picture themselves
//! (`frontend/src/lib/drawn-pictures/drawings.json`), so nothing is uploaded, checked or stored
//! as media. The core only checks the form: an app that doesn't know a word shows the automatic
//! picture.
//!
//! **What the server can see.** Nothing of the choice, and not that there is one: it is sealed in
//! a field of one fixed size ([`SLOT_BYTES`]) that everybody's records and cards carry, with a
//! choice or without. A face photo that a drawing stands in for stays stored; where it is left
//! out, a filler keeps the length it had.
use crate::{Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Map, Value};
use sha2::{Digest, Sha256};

/// Size of the sealed field (canonical JSON), chosen or not.
pub const SLOT_BYTES: usize = 512;
const MAX_WORD: usize = 24;
const MAX_EXTRAS: usize = 12;

/// Version 2 of the automatic avatar: an animal or a thing from the public identity key.
pub const AUTOMATIC_DOMAIN: &[u8] = b"socialhub/generated-avatar/v2\0";
const THINGS: u32 = 50;
const BACKGROUNDS: u32 = 5;

/// Which drawing (its place in the shared list) on which of its five backgrounds an identity
/// without a picture has. The list's order is therefore fixed for good.
pub fn automatic(key: &[u8]) -> (usize, usize) {
    let digest = Sha256::new()
        .chain_update(AUTOMATIC_DOMAIN)
        .chain_update(key)
        .finalize();
    let n =
        u32::from_le_bytes([digest[0], digest[1], digest[2], digest[3]]) % (THINGS * BACKGROUNDS);
    ((n % THINGS) as usize, (n / THINGS) as usize)
}

fn word(value: &Value) -> Result<&str> {
    value
        .as_str()
        .filter(|w| {
            (1..=MAX_WORD).contains(&w.len()) && w.bytes().all(|b| b.is_ascii_alphanumeric())
        })
        .context("invalid_drawn_picture")
}

fn colour(value: &Value) -> Result<&str> {
    value
        .as_str()
        .filter(|c| {
            c.len() == 7
                && c.starts_with('#')
                && c[1..]
                    .bytes()
                    .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
        })
        .context("invalid_drawn_picture")
}

/// A choice in its stored form; `null` stays `null` (no drawing). Anything else is refused, so
/// no free text can travel in it.
pub fn normalize(input: &Value) -> Result<Value> {
    if input.is_null() {
        return Ok(Value::Null);
    }
    let fields = input.as_object().context("invalid_drawn_picture")?;
    if let Some(thing) = fields.get("thing") {
        ensure!(fields.len() == 2, "invalid_drawn_picture");
        return Ok(json!({"thing": word(thing)?, "background": word(&input["background"])?}));
    }
    ensure!(fields.len() == 1, "invalid_drawn_picture");
    let person = input["person"]
        .as_object()
        .context("invalid_drawn_picture")?;
    let mut out = Map::new();
    for (key, value) in person {
        let value = match key.as_str() {
            "style" | "skin" | "background" | "wear" => json!(word(value)?),
            "hair" if value.is_null() => continue,
            "hair" => json!(word(value)?),
            "cloth" | "wrap" | "frame" => json!(colour(value)?),
            "extras" => {
                let list = value.as_array().context("invalid_drawn_picture")?;
                let mut extras: Vec<&str> = vec![];
                for extra in list {
                    let extra = word(extra)?;
                    if !extras.contains(&extra) {
                        extras.push(extra);
                    }
                }
                ensure!(extras.len() <= MAX_EXTRAS, "invalid_drawn_picture");
                json!(extras)
            }
            _ => anyhow::bail!("invalid_drawn_picture"),
        };
        out.insert(key.clone(), value);
    }
    for key in [
        "style",
        "skin",
        "background",
        "wear",
        "cloth",
        "wrap",
        "frame",
        "extras",
    ] {
        ensure!(out.contains_key(key), "invalid_drawn_picture");
    }
    Ok(json!({ "person": out }))
}

/// The sealed field: the choice, or `null`, always exactly [`SLOT_BYTES`] long.
pub fn slot(choice: &Value) -> Result<Value> {
    let mut out = json!({"choice": normalize(choice)?, "pad": ""});
    let size = crate::canonical(&out)?.len();
    ensure!(size <= SLOT_BYTES, "invalid_drawn_picture");
    out["pad"] = json!(" ".repeat(SLOT_BYTES - size));
    Ok(out)
}

/// The choice in a received field; anything not understood is no drawing.
pub fn open_slot(slot: &Value) -> Value {
    normalize(&slot["choice"]).unwrap_or(Value::Null)
}

/// The length the entries `name: value` take in a card, `null` ones left out. Whatever is left
/// out because of a drawing is replaced by a filler of this length ([`filler`]).
pub fn entries_len(entries: &[(&str, &Value)]) -> Result<usize> {
    let mut length = 0;
    for (name, value) in entries {
        if !value.is_null() {
            length += name.len() + 4 + crate::canonical(value)?.len();
        }
    }
    Ok(length)
}

/// The name of a card's filler.
pub const FILLER: &str = "fill";

/// The value of a card's [`FILLER`] entry that takes `length` bytes with its name.
pub fn filler(length: usize) -> Value {
    json!(" ".repeat(length.saturating_sub(FILLER.len() + 6)))
}

impl<T: Transport> Client<T> {
    /// The own drawing while it is in use, else `null`. Only with lockdown mode: switching it
    /// off ends it. Until this device has read the setting, a stored choice counts, so the face
    /// photo is never sent by mistake.
    pub fn own_drawing(&self) -> Value {
        if self.state["lockdown_on"] == false {
            return Value::Null;
        }
        normalize(&self.state["profile"]["drawing"]).unwrap_or(Value::Null)
    }

    /// Whether a face photo is stored that a drawing stands in for (it comes back when lockdown
    /// mode ends).
    pub fn face_photo_kept(&self) -> bool {
        !self.own_drawing().is_null() && !self.card_image().is_null()
    }

    /// Use a drawing instead of a picture (lockdown mode only), or none (`null`). It is stored in
    /// the encrypted private profile, like any other change there, and reaches connections with
    /// their next card.
    pub fn set_drawn_picture(&mut self, choice: &Value) -> Result<Value> {
        let choice = normalize(choice)?;
        ensure!(
            choice.is_null() || self.lockdown_now(),
            "409: drawn_picture_needs_lockdown"
        );
        if !self.token.is_null() {
            self.sync_private_profile(true)?;
        }
        let before = self.state["profile"]["drawing"].clone();
        if self.own_drawing().is_null() && !choice.is_null() {
            // What the record loses with the photo, filled up again (`qr_media`).
            let photo = self.state["private_profile"]["shared"]["photo"].clone();
            let image = self.card_image();
            self.state["drawing_fill"] =
                json!(entries_len(&[("photo", &photo), ("image", &image)])?);
        }
        if !self.state["profile"].is_object() {
            self.state["profile"] = json!({});
        }
        self.state["profile"]["drawing"] = choice;
        self.state["drawing_pending"] = json!(true);
        let published = self.match_record_to_drawing();
        self.state["drawing_pending"] = Value::Null;
        if let Err(e) = published {
            self.state["profile"]["drawing"] = before;
            return Err(e);
        }
        self.bump_card_version();
        self.persist()?;
        Ok(json!({"drawing": self.own_drawing()}))
    }

    fn match_record_to_drawing(&mut self) -> Result<()> {
        if self.own_drawing().is_null() {
            self.sync_qr_photo()?;
        } else {
            // Whichever device put the face photo there.
            self.set_shared_profile_photo(None)?;
            self.state["qr_photo_source"] = Value::Null;
        }
        self.sync_qr_media()
    }

    /// The own record as another device wrote it: its drawing is the newest one.
    pub(crate) fn adopt_own_drawing(&mut self, slot: &Value) {
        if !slot.is_object() || self.state["drawing_pending"] == true {
            return;
        }
        let choice = open_slot(slot);
        if choice == self.state["profile"]["drawing"] {
            return;
        }
        if !choice.is_null() && self.state["lockdown_on"] == false {
            // Lockdown mode was switched on elsewhere: read the setting again.
            self.state["lockdown_on"] = Value::Null;
        }
        if !self.state["profile"].is_object() {
            self.state["profile"] = json!({});
        }
        self.state["profile"]["drawing"] = choice;
        self.bump_card_version();
    }

    /// The drawing in the own record, for everybody the same size, and how much to fill up for
    /// the photo that is left out.
    pub(crate) fn record_drawing(&self) -> Result<(Value, Option<u64>)> {
        let drawing = self.own_drawing();
        let fill = if drawing.is_null() {
            None
        } else {
            self.state["drawing_fill"]
                .as_u64()
                .or_else(|| self.state["private_profile"]["media"][FILLER].as_u64())
                .filter(|n| *n > 0)
        };
        Ok((slot(&drawing)?, fill))
    }

    pub(crate) fn remember_peer_drawing(&mut self, peer_id: &str, drawing: &Value) {
        if !self.state["peer_drawings"].is_object() {
            self.state["peer_drawings"] = json!({});
        }
        if drawing.is_null() {
            if let Some(drawings) = self.state["peer_drawings"].as_object_mut() {
                drawings.remove(peer_id);
            }
        } else {
            self.state["peer_drawings"][peer_id] = drawing.clone();
        }
    }

    /// A connection that ended takes its drawing along (`before`: who was connected until now).
    /// People who were never connected keep theirs: a profile link chat sends cards too.
    pub(crate) fn forget_ended_drawings(&mut self, before: &[String]) {
        // Without a list (it is being rebuilt) nobody is known to be gone.
        if !self.state["connections"]["rows"].is_object() {
            return;
        }
        let now = self.active_connection_ids();
        for id in before.iter().filter(|id| !now.contains(id)) {
            self.remember_peer_drawing(id, &Value::Null);
        }
    }

    /// The drawings people sent in their cards, by account id.
    pub fn peer_drawings(&self) -> Value {
        match &self.state["peer_drawings"] {
            Value::Object(drawings) => json!(drawings),
            _ => json!({}),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn person() -> Value {
        json!({"person":{"style":"curls","hair":"red","skin":"1","background":"teal","wear":"hood",
            "cloth":"#fff6ee","wrap":"#d9785a","frame":"#241a15","extras":["freckles"]}})
    }

    #[test]
    fn every_drawing_of_the_apps_fits_and_all_fields_are_equally_long() {
        let art: Value = serde_json::from_str(include_str!(
            "../../../frontend/src/lib/drawn-pictures/drawings.json"
        ))
        .unwrap();
        let length = |choice: &Value| crate::canonical(&slot(choice).unwrap()).unwrap().len();
        assert_eq!(length(&Value::Null), SLOT_BYTES);
        for thing in art["things"]["all"].as_array().unwrap() {
            for background in thing["backgrounds"].as_array().unwrap() {
                let choice = json!({"thing": thing["id"], "background": background});
                assert_eq!(length(&choice), SLOT_BYTES);
                assert_eq!(open_slot(&slot(&choice).unwrap()), choice);
            }
        }
        for ready in art["people"]["all"].as_array().unwrap() {
            let mut person = ready.clone();
            person.as_object_mut().unwrap().remove("id");
            let choice = json!({ "person": person });
            assert_eq!(length(&choice), SLOT_BYTES);
            assert_eq!(open_slot(&slot(&choice).unwrap()), choice);
        }
        // The longest person the editor can make.
        let mut all = person();
        all["person"]["extras"] = art["people"]["rows"]["extras"].clone();
        all["person"]["style"] = json!("mohawk");
        all["person"]["hair"] = json!("violet");
        assert_eq!(length(&all), SLOT_BYTES);
    }

    #[test]
    fn automatic_drawings_match_the_shared_vectors() {
        let art: Value = serde_json::from_str(include_str!(
            "../../../frontend/src/lib/drawn-pictures/drawings.json"
        ))
        .unwrap();
        let file: Value = serde_json::from_str(include_str!(
            "../../../docs/specs/generated-avatars-v2.vectors.json"
        ))
        .unwrap();
        let vectors = file["vectors"].as_array().unwrap();
        assert!(vectors.len() > 15);
        for vector in vectors {
            let hex = vector["key"].as_str().unwrap();
            let key: Vec<u8> = (0..hex.len())
                .step_by(2)
                .map(|i| u8::from_str_radix(&hex[i..i + 2], 16).unwrap())
                .collect();
            let (thing, background) = automatic(&key);
            let thing = &art["things"]["all"][thing];
            assert_eq!(thing["id"], vector["thing"], "{hex}");
            assert_eq!(
                thing["backgrounds"][background], vector["background"],
                "{hex}"
            );
        }
    }

    #[test]
    fn no_free_text_gets_in() {
        for (key, value) in [
            ("style", json!("curls and more")),
            ("cloth", json!("url(x)")),
            ("cloth", json!("#FFFFFF")),
            ("extras", json!("glasses")),
            ("extras", json!([1])),
            ("note", json!("hi")),
            ("skin", Value::Null),
        ] {
            let mut bad = person();
            bad["person"][key] = value;
            assert!(normalize(&bad).is_err(), "{key}");
            assert!(open_slot(&json!({ "choice": bad })).is_null());
        }
        for bad in [
            json!("owl"),
            json!({}),
            json!({"thing":"owl"}),
            json!({"thing":"owl","background":"night","name":"x"}),
            json!({"thing":"o".repeat(25),"background":"night"}),
        ] {
            assert!(normalize(&bad).is_err(), "{bad}");
        }
        assert!(open_slot(&Value::Null).is_null());
    }

    #[test]
    fn a_card_without_the_photo_is_as_long_as_one_with_it() {
        let photo = json!({"check_id":"c","large":{"key":"k\"ey","sha256":"00"}});
        let history = json!([{"id":"h1","check_id":"c"}]);
        let with = crate::canonical(&json!({"v":1,"image":photo,"history":history})).unwrap();
        let length = entries_len(&[
            ("image", &photo),
            ("history", &history),
            ("x", &Value::Null),
        ])
        .unwrap();
        let mut card = json!({"v":1});
        card[FILLER] = filler(length);
        assert_eq!(crate::canonical(&card).unwrap().len(), with.len());
    }
}
