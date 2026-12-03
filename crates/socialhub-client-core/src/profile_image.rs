//! Profile images (docs/specs/profile-images.md): accounts only. Both images are checked once by
//! the server before they are saved (`POST /images/check`). The public image is uploaded in
//! plaintext; the private one is encrypted on the device (one key per variant) and its keys
//! travel only in peer cards to active connections and in the owner's encrypted record.
use crate::{encoded, text, Client, Request, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

const PRIVATE_PROFILE: &str = "private_profile";

impl<T: Transport> Client<T> {
    /// Check and save a profile image: `kind` is `public` or `private`, `thumb` ≈480 px and
    /// `large` ≈1280 px, both already processed on the device. A rejected image fails with the
    /// server's reason (`422: image_no_face`, `image_ai_generated`, `image_explicit`, …).
    pub fn set_profile_image(&mut self, kind: &str, thumb: &[u8], large: &[u8]) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        ensure!(matches!(kind, "public" | "private"), "invalid_image_kind");
        let check = self.post_json(
            "/images/check",
            json!({"kind":kind,"variants":[encoded(thumb),encoded(large)]}),
        )?;
        let check_id = text(&check["check_id"])?.to_owned();
        if kind == "public" {
            let r = self.call(
                "PUT",
                "/me/profile-image/public",
                Some(json!({"check_id":check_id,"variants":[encoded(thumb),encoded(large)]})),
                BTreeMap::new(),
            )?;
            self.state["profile"]["public_image"] = json!({"version":r["version"],"ai":r["ai"]});
            self.persist()?;
            return Ok(json!({"kind":"public","ai":r["ai"],"version":r["version"]}));
        }
        let mut manifests = vec![];
        for bytes in [thumb, large] {
            let mut source = crate::media::MemorySource(bytes);
            let m = self.prepare_media(&mut source, "profile", None, None)?;
            self.upload_media(&m, &mut crate::media::MemorySource(bytes))?;
            manifests.push(m);
        }
        let ids: Vec<Value> = manifests.iter().map(|m| m["object_id"].clone()).collect();
        self.call(
            "PUT",
            "/me/profile-image/private",
            Some(json!({"check_id":check_id,"object_ids":ids})),
            BTreeMap::new(),
        )?;
        let image = json!({"check_id":check_id,"thumb":manifests[0],"large":manifests[1]});
        self.store_private_image(image)?;
        self.publish_qr_photo(Some(thumb))?;
        Ok(json!({"kind":"private"}))
    }

    /// Remember the private image locally, in the owner's encrypted record (other devices) and
    /// in the next peer cards (a new profile version).
    fn store_private_image(&mut self, image: Value) -> Result<()> {
        self.store_private_field("image", image)
    }

    /// Set one field (`image`, `background`) of the owner's private-profile media record and
    /// the next peer cards (a new profile version).
    fn store_private_field(&mut self, field: &str, value: Value) -> Result<()> {
        let existing = self.records(PRIVATE_PROFILE)?;
        let first = existing.as_array().and_then(|r| r.first()).cloned();
        let mut data = first
            .as_ref()
            .map(|r| r["data"].clone())
            .unwrap_or(json!({}));
        data[field] = value.clone();
        self.save_record(
            &data,
            PRIVATE_PROFILE,
            first.as_ref().and_then(|r| r["id"].as_str()),
            first
                .as_ref()
                .and_then(|r| r["revision"].as_u64())
                .unwrap_or(0),
        )?;
        self.state["profile"][field] = value;
        let previous = self.state["profile"]["version"].as_u64().unwrap_or(0);
        self.state["profile"]["version"] = json!((previous + 1).max((self.wall_clock)()));
        self.persist()
    }

    /// Remove a profile image.
    pub fn remove_profile_image(&mut self, kind: &str) -> Result<Value> {
        ensure!(matches!(kind, "public" | "private"), "invalid_image_kind");
        self.call(
            "DELETE",
            &format!("/me/profile-image/{kind}"),
            None,
            BTreeMap::new(),
        )?;
        if kind == "private" {
            self.store_private_image(Value::Null)?;
            self.publish_qr_photo(None)?;
        } else {
            self.state["profile"]["public_image"] = Value::Null;
            self.persist()?;
        }
        Ok(json!({"removed":kind}))
    }

    /// A new device: take the private image from the owner's record (best effort).
    pub fn restore_profile_image(&mut self) -> Result<()> {
        if self.is_anonymous() {
            return Ok(());
        }
        let records = self.records(PRIVATE_PROFILE)?;
        if let Some(data) = records
            .as_array()
            .and_then(|r| r.first())
            .map(|r| r["data"].clone())
        {
            let mut changed = false;
            for field in ["image", "background"] {
                if self.state["profile"][field] != data[field] {
                    self.state["profile"][field] = data[field].clone();
                    changed = true;
                }
            }
            if changed {
                self.persist()?;
            }
        }
        Ok(())
    }

    /// Match older uploaded photos to the profile envelope when the owner next opens Share.
    /// The full image stays in the existing personal-media store. QR recipients receive a
    /// small, encrypted JPEG that can be opened locally before registering a guest device.
    pub(crate) fn sync_qr_photo(&mut self) -> Result<()> {
        let photo = self.card_image();
        let id = &photo["thumb"]["object_id"];
        if id.is_string() && self.state["qr_photo_source"] != *id {
            let bytes = self.profile_image("me", "private", "thumb")?;
            self.publish_qr_photo(Some(&bytes))?;
        } else if id.is_null() && self.state["qr_photo_source"].is_string() {
            self.publish_qr_photo(None)?;
        }
        Ok(())
    }

    fn publish_qr_photo(&mut self, data: Option<&[u8]>) -> Result<()> {
        let thumbnail = data.map(qr_thumbnail).transpose()?;
        self.set_shared_profile_photo(thumbnail.as_deref())?;
        self.state["qr_photo_source"] = self.card_image()["thumb"]["object_id"].clone();
        self.persist()
    }

    /// The private image a peer card carries (manifests and check id), for cards.
    pub(crate) fn card_image(&self) -> Value {
        self.state["profile"]["image"].clone()
    }

    /// The private background a peer card carries (manifests with keys, crops, check id).
    pub(crate) fn card_background(&self) -> Value {
        self.state["profile"]["background"].clone()
    }

    /// Bytes of a profile image: `person` is `me` or an account id, `kind` `public`/`private`,
    /// `size` `thumb`/`large`. A peer's private image is verified against the server's check
    /// (it passed, and these exact bytes were checked) before it is returned.
    pub fn profile_image(&mut self, person: &str, kind: &str, size: &str) -> Result<Vec<u8>> {
        let me = self.account["id"].as_str().unwrap_or("").to_owned();
        let id = if person == "me" {
            me.clone()
        } else {
            person.to_owned()
        };
        if kind == "public" {
            let r = self.request(Request {
                method: "GET".into(),
                path: format!("/people/{id}/profile-image"),
                query: BTreeMap::from([("size".into(), size.into())]),
                ..Default::default()
            })?;
            ensure!(r.status == 200, "{}: profile_image_unavailable", r.status);
            return Ok(r.body);
        }
        let image = if id == me {
            self.state["profile"]["image"].clone()
        } else {
            self.state["peer_images"][&id].clone()
        };
        ensure!(!image.is_null(), "404: profile_image_unavailable");
        let manifest = image[if size == "thumb" { "thumb" } else { "large" }].clone();
        crate::media::validate_manifest(&manifest)?;
        let check = self.get(&format!("/images/checks/{}", text(&image["check_id"])?))?;
        ensure!(
            check["ok"] == true
                && check["kind"] == "private"
                && check["account_id"] == id.as_str()
                && check["sha256s"]
                    .as_array()
                    .context("invalid_check")?
                    .contains(&manifest["sha256"]),
            "profile_image_not_checked"
        );
        let mut out = vec![];
        self.download_media(
            &manifest,
            &mut |b| {
                out.extend_from_slice(b);
                Ok(())
            },
            &mut crate::media::NoCache,
        )?;
        Ok(out)
    }

    /// Revisions of the private thumbnails already received in encrypted peer cards.
    pub fn peer_private_image_versions(&self) -> Value {
        let map: serde_json::Map<String, Value> = self.state["peer_images"]
            .as_object()
            .into_iter()
            .flatten()
            .filter_map(|(id, image)| {
                let object = image["thumb"]["object_id"].as_str()?;
                Some((id.clone(), json!(object)))
            })
            .collect();
        Value::Object(map)
    }

    /// Which images exist: own private image locally, public image metadata from the server.
    pub fn profile_image_status(&mut self, person: &str) -> Result<Value> {
        let id = if person == "me" {
            self.account["id"].as_str().unwrap_or("").to_owned()
        } else {
            person.to_owned()
        };
        let meta = self.get(&format!("/people/{id}/profile-image/meta"))?;
        let own = person == "me";
        let private_local = if own {
            !self.state["profile"]["image"].is_null()
        } else {
            !self.state["peer_images"][&id].is_null()
        };
        // Profile verification: only for the private image this device shows (see verification.rs).
        let verified = self.verified_for(&id, own, &meta);
        Ok(json!({"public":meta["public"],"private":private_local,"verified":verified}))
    }
}

/// A background's visible areas (`{"header":{x,y,zoom},"card":{x,y,zoom}}`), as the server checks.
fn valid_crop(crop: &Value) -> bool {
    crop.as_object().is_some_and(|m| m.len() == 2)
        && ["header", "card"].iter().all(|shape| {
            let c = &crop[*shape];
            c.as_object().is_some_and(|o| o.len() == 3)
                && ["x", "y"]
                    .iter()
                    .all(|k| c[*k].as_u64().is_some_and(|v| v <= 1000))
                && c["zoom"].as_u64().is_some_and(|v| (100..=400).contains(&v))
        })
}

/// A private background as a peer card or the owner's record carries it.
pub(crate) fn valid_private_background(b: &Value) -> bool {
    b.is_object()
        && crate::media::validate_manifest(&b["card"]).is_ok()
        && crate::media::validate_manifest(&b["header"]).is_ok()
        && b["check_id"].is_string()
        && valid_crop(&b["crop"])
}

/// Profile backgrounds (docs/specs/profile-images.md "Backgrounds"): the same check as the
/// profile images, without the face rule; an AI-generated background is allowed and labelled,
/// the private one too. Variants: `card` ≈640 px and `header` ≈1600 px of the same picture.
impl<T: Transport> Client<T> {
    pub fn set_profile_background(
        &mut self,
        kind: &str,
        card: &[u8],
        header: &[u8],
        crop: &Value,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        ensure!(matches!(kind, "public" | "private"), "invalid_image_kind");
        ensure!(valid_crop(crop), "invalid_crop");
        let check_kind = if kind == "public" {
            "background"
        } else {
            "private_background"
        };
        let check = self.post_json(
            "/images/check",
            json!({"kind":check_kind,"variants":[encoded(card),encoded(header)]}),
        )?;
        let check_id = text(&check["check_id"])?.to_owned();
        let ai = check["ai"] == true;
        if kind == "public" {
            let r = self.call(
                "PUT",
                "/me/profile-background/public",
                Some(json!({"check_id":check_id,"variants":[encoded(card),encoded(header)],"crop":crop})),
                BTreeMap::new(),
            )?;
            return Ok(json!({"kind":"public","ai":r["ai"],"version":r["version"],"crop":crop}));
        }
        let mut manifests = vec![];
        for bytes in [card, header] {
            let mut source = crate::media::MemorySource(bytes);
            let m = self.prepare_media(&mut source, "profile", None, None)?;
            self.upload_media(&m, &mut crate::media::MemorySource(bytes))?;
            manifests.push(m);
        }
        let ids: Vec<Value> = manifests.iter().map(|m| m["object_id"].clone()).collect();
        self.call(
            "PUT",
            "/me/profile-background/private",
            Some(json!({"check_id":check_id,"object_ids":ids})),
            BTreeMap::new(),
        )?;
        let background = json!({"check_id":check_id,"card":manifests[0],"header":manifests[1],"crop":crop,"ai":ai});
        self.store_private_field("background", background)?;
        Ok(json!({"kind":"private","ai":ai,"crop":crop}))
    }

    /// Reposition a background: only the visible areas change, the picture stays checked.
    pub fn set_profile_background_crop(&mut self, kind: &str, crop: &Value) -> Result<Value> {
        ensure!(valid_crop(crop), "invalid_crop");
        match kind {
            "public" => {
                let r = self.call(
                    "PUT",
                    "/me/profile-background/public/crop",
                    Some(json!({"crop":crop})),
                    BTreeMap::new(),
                )?;
                Ok(json!({"kind":"public","version":r["version"],"crop":crop}))
            }
            "private" => {
                let mut b = self.state["profile"]["background"].clone();
                ensure!(b.is_object(), "404: profile_background_unavailable");
                b["crop"] = crop.clone();
                self.store_private_field("background", b)?;
                Ok(json!({"kind":"private","crop":crop}))
            }
            _ => anyhow::bail!("invalid_image_kind"),
        }
    }

    /// Remove a background: the server deletes its blobs at once; connections get a new card.
    pub fn remove_profile_background(&mut self, kind: &str) -> Result<Value> {
        ensure!(matches!(kind, "public" | "private"), "invalid_image_kind");
        self.call(
            "DELETE",
            &format!("/me/profile-background/{kind}"),
            None,
            BTreeMap::new(),
        )?;
        if kind == "private" {
            self.store_private_field("background", Value::Null)?;
        }
        Ok(json!({"removed":kind}))
    }

    /// Bytes of a background: `size` `card`/`header`. A private one (own or a connection's) is
    /// decrypted here after its hash is checked against the server's passed check.
    pub fn profile_background(&mut self, person: &str, kind: &str, size: &str) -> Result<Vec<u8>> {
        let me = self.account["id"].as_str().unwrap_or("").to_owned();
        let id = if person == "me" {
            me.clone()
        } else {
            person.to_owned()
        };
        if kind == "public" {
            let r = self.request(Request {
                method: "GET".into(),
                path: format!("/people/{id}/profile-background"),
                query: BTreeMap::from([("size".into(), size.into())]),
                ..Default::default()
            })?;
            ensure!(
                r.status == 200,
                "{}: profile_background_unavailable",
                r.status
            );
            return Ok(r.body);
        }
        let b = if id == me {
            self.state["profile"]["background"].clone()
        } else {
            self.state["peer_backgrounds"][&id].clone()
        };
        ensure!(b.is_object(), "404: profile_background_unavailable");
        let manifest = b[if size == "card" { "card" } else { "header" }].clone();
        crate::media::validate_manifest(&manifest)?;
        let check = self.get(&format!("/images/checks/{}", text(&b["check_id"])?))?;
        ensure!(
            check["ok"] == true
                && check["kind"] == "private_background"
                && check["account_id"] == id.as_str()
                && check["sha256s"]
                    .as_array()
                    .context("invalid_check")?
                    .contains(&manifest["sha256"]),
            "profile_background_not_checked"
        );
        let mut out = vec![];
        self.download_media(
            &manifest,
            &mut |bytes| {
                out.extend_from_slice(bytes);
                Ok(())
            },
            &mut crate::media::NoCache,
        )?;
        Ok(out)
    }

    /// Which backgrounds this device can show for `person`: the public one's version, AI label
    /// and crops (server), and the private one this device holds (own record or their card;
    /// `key` changes with the picture). The private AI label comes from the server's check.
    pub fn profile_background_status(&mut self, person: &str) -> Result<Value> {
        let own = person == "me";
        let id = if own {
            self.account["id"].as_str().unwrap_or("").to_owned()
        } else {
            person.to_owned()
        };
        let meta = self.get(&format!("/people/{id}/profile-image/meta"))?;
        // A card from someone this device is no longer connected to is not shown.
        let b = if own {
            self.state["profile"]["background"].clone()
        } else if self.active_connection_ids().contains(&id) {
            self.state["peer_backgrounds"][&id].clone()
        } else {
            Value::Null
        };
        let private = if valid_private_background(&b) {
            let ai = if own {
                b["ai"] == true
            } else {
                self.get(&format!("/images/checks/{}", text(&b["check_id"])?))
                    .map(|c| c["ai"] == true)
                    .unwrap_or(false)
            };
            json!({"key":b["header"]["sha256"],"crop":b["crop"],"ai":ai})
        } else {
            Value::Null
        };
        Ok(json!({"public":meta["background"],"private":private}))
    }
}

/// Keep the QR profile envelope within the existing shared-profile and introduction limits.
fn qr_thumbnail(bytes: &[u8]) -> Result<Vec<u8>> {
    let source = image::load_from_memory(bytes)?;
    for side in [360, 240, 160, 96] {
        let thumb = source.thumbnail(side, side).to_rgb8();
        let mut output = Vec::new();
        image::codecs::jpeg::JpegEncoder::new_with_quality(&mut output, 78).encode_image(&thumb)?;
        if output.len() <= crate::private_profile::PHOTO_BYTES {
            return Ok(output);
        }
    }
    anyhow::bail!("photo_too_large")
}
