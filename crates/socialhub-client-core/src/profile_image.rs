//! Profile images (docs/specs/profile-images.md): accounts only. Public images are checked by
//! the server before saving (`POST /images/check`). For private images the UI must run the
//! on-device check first. Private images are encrypted, one key per variant, with keys
//! shared in peer cards to active connections and in the owner's encrypted record.
use crate::{encoded, text, Client, Request, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;

const PRIVATE_PROFILE: &str = "private_profile";

/// Sizes of a profile picture (docs/specs/profile-images.md "Sizes"), smallest first, as the
/// device prepares them: small ≈160 px (list and post avatars), medium ≈640 px (the profile
/// circle, chat header), large ≈2048 px (full screen). Pictures saved before 5 Dec 2026 have two:
/// a ≈480 px thumb and a ≈1280 px large one.
pub const PROFILE_IMAGE_SIZES: [&str; 3] = ["small", "medium", "large"];

/// The manifest field of a private picture that serves `size` (`small`/`thumb`, `medium`,
/// `large`). Private pictures keep the field names older clients read: `thumb` holds the small
/// variant (≈160 px, or ≈480 px in a legacy picture), `large` the largest; `medium` exists only
/// in three-size pictures, and a legacy one serves medium from its large variant.
pub(crate) fn private_size_field(image: &Value, size: &str) -> &'static str {
    match size {
        "small" | "thumb" => "thumb",
        "medium" if image["medium"].is_object() => "medium",
        _ => "large",
    }
}

/// How many sizes a private picture record or card carries (3, or 2 for a legacy one).
pub(crate) fn private_image_sizes(image: &Value) -> usize {
    if image["medium"].is_object() {
        3
    } else {
        2
    }
}

/// A private picture as a peer card or the owner's record carries it: the check id and the
/// `thumb` and `large` manifests, plus `medium` in a three-size picture (older cards have none).
pub(crate) fn valid_private_image(image: &Value) -> bool {
    image.is_object()
        && image["check_id"].is_string()
        && crate::media::validate_manifest(&image["thumb"]).is_ok()
        && crate::media::validate_manifest(&image["large"]).is_ok()
        && (image["medium"].is_null() || crate::media::validate_manifest(&image["medium"]).is_ok())
}

/// The check id of a valid private picture or background (`field` `image`/`background`), else
/// None: what the server's `private_check` / `private_background_check` is compared with.
fn private_check_of(field: &str, value: &Value) -> Option<String> {
    let valid = match field {
        "image" => valid_private_image(value),
        _ => valid_private_background(value),
    };
    valid
        .then(|| value["check_id"].as_str().map(str::to_owned))
        .flatten()
}

/// The own private media fields and the meta keys naming the server's current check of each.
const OWN_MEDIA: [(&str, &str); 2] = [
    ("image", "private_check"),
    ("background", "private_background_check"),
];

/// Which own private media this device cannot show yet: the server has a newer picture or
/// background than this device holds and the owner's record does not carry its keys yet (the
/// uploading device saves the record right after the server). Never a reason to show the
/// public picture instead: the platforms show a loading state and ask again.
#[derive(Debug, Default, Clone, Copy, PartialEq, Eq)]
pub struct OwnMediaPending {
    pub image: bool,
    pub background: bool,
}

impl<T: Transport> Client<T> {
    /// Keep this device's own private picture and background on the server's current ones
    /// (docs/specs/profile-images.md "Own devices"). Another own device may have replaced
    /// them; the server deletes the replaced encrypted blobs at once, so older keys can never
    /// be shown. When the server's check (`meta` from `/people/{me}/profile-image/meta`)
    /// differs from what this device holds, the keys come from the owner's encrypted record;
    /// a new card version then carries them to connections. With `repair`, a record that lags
    /// behind this device (the upload finished here but the record was not saved) is written
    /// again, so the other devices find the keys. Servers without the check ids: the earlier
    /// restore of a missing picture.
    pub(crate) fn sync_own_private_media(
        &mut self,
        meta: &Value,
        repair: bool,
    ) -> Result<OwnMediaPending> {
        let mut pending = OwnMediaPending::default();
        if OWN_MEDIA.iter().all(|(_, key)| meta.get(*key).is_none()) {
            if (meta["private"] == true && self.state["profile"]["image"].is_null())
                || (meta["private_background"] == true
                    && self.state["profile"]["background"].is_null())
            {
                self.restore_profile_image()?;
            }
            return Ok(pending);
        }
        let stale: Vec<(&str, Option<String>)> = OWN_MEDIA
            .iter()
            .filter(|(_, key)| meta.get(*key).is_some())
            .map(|(field, key)| (*field, meta[*key].as_str().map(str::to_owned)))
            .filter(|(field, server)| {
                repair || private_check_of(field, &self.state["profile"][*field]) != *server
            })
            .collect();
        if stale.is_empty() {
            return Ok(pending);
        }
        let record = self.records(PRIVATE_PROFILE)?;
        let data = record
            .as_array()
            .and_then(|r| r.first())
            .map(|r| r["data"].clone())
            .unwrap_or(json!({}));
        let mut adopted = false;
        for (field, server) in stale {
            let local = private_check_of(field, &self.state["profile"][field]);
            let saved = private_check_of(field, &data[field]);
            if local == server {
                // This device is current; the record lags behind it (repair only).
                if saved != server {
                    let value = self.state["profile"][field].clone();
                    self.store_private_field(field, value)?;
                }
            } else if saved == server {
                self.state["profile"][field] = if server.is_some() {
                    data[field].clone()
                } else {
                    Value::Null
                };
                if field == "image" {
                    self.state["profile"]["previous_image"] = data["previous_image"].clone();
                }
                adopted = true;
            } else if server.is_some() {
                match field {
                    "image" => pending.image = true,
                    _ => pending.background = true,
                }
            }
        }
        if adopted {
            // Connections get the current keys with the next peer cards.
            self.bump_card_version();
            self.persist()?;
        }
        Ok(pending)
    }

    /// The own private media check before peer cards go out: once per card version, so a
    /// device that missed a change on another own device never sends the replaced keys.
    pub(crate) fn check_own_media_before_cards(&mut self) {
        if self.is_anonymous() || self.token.is_null() {
            return;
        }
        let version = self.state["profile"]["version"].clone();
        if version.is_null() || self.state["own_media_checked"] == version {
            return;
        }
        let me = self.account["id"].as_str().unwrap_or("").to_owned();
        let Ok(meta) = self.get(&format!("/people/{me}/profile-image/meta")) else {
            return;
        };
        if self.sync_own_private_media(&meta, false).is_ok() {
            self.state["own_media_checked"] = self.state["profile"]["version"].clone();
        }
    }

    /// Check and save a profile picture in the three sizes (small ≈160, medium ≈1024, large
    /// ≈2048 px), all already processed on the device. A rejected picture fails with the
    /// server's reason (`422: image_too_large`, `image_variants_mismatch`, `image_not_allowed`, …).
    pub fn set_profile_image_sizes(
        &mut self,
        kind: &str,
        small: &[u8],
        medium: &[u8],
        large: &[u8],
    ) -> Result<Value> {
        self.set_profile_image_variants(kind, &[small, medium, large], false, None)
    }

    /// Reposition the public picture: the same picture in a new crop. It stays the same picture
    /// (no past picture, likes kept; docs/specs/profile-picture-history.md). The private one
    /// uses `reposition_private_profile_image_checked`.
    pub fn reposition_profile_image(
        &mut self,
        kind: &str,
        small: &[u8],
        medium: &[u8],
        large: &[u8],
    ) -> Result<Value> {
        self.set_profile_image_variants(kind, &[small, medium, large], true, None)
    }

    /// A verified person's new private picture that this device found to clearly show the same
    /// person as the verified one (`method`: the on-device engine that compared them). The upload
    /// carries a signed "same person" result, so the badge moves to the new picture. Without it
    /// (`set_profile_image_sizes`) the badge is removed and the verified picture is kept 30 days
    /// for `restore_previous_profile_image`.
    pub fn set_private_image_same_person(
        &mut self,
        small: &[u8],
        medium: &[u8],
        large: &[u8],
        method: &str,
    ) -> Result<Value> {
        ensure!(
            crate::verification::METHODS.contains(&method),
            "invalid_verification"
        );
        self.set_profile_image_variants("private", &[small, medium, large], false, None)
    }

    /// The older two-size upload (`thumb` ≈480 px, `large` ≈1280 px), still accepted so older
    /// apps keep working; such a picture is backfilled to three sizes later (server for the
    /// public one, the owner's device for the private one; profile_image_backfill.rs).
    pub fn set_profile_image(&mut self, kind: &str, thumb: &[u8], large: &[u8]) -> Result<Value> {
        self.set_profile_image_variants(kind, &[thumb, large], false, None)
    }

    pub fn set_profile_image_variants(
        &mut self,
        kind: &str,
        variants: &[&[u8]],
        same_picture: bool,
        ai_provenance: Option<&str>,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        ensure!(matches!(kind, "public" | "private"), "invalid_image_kind");
        ensure!(matches!(variants.len(), 2 | 3), "invalid_image");
        // The legacy check uploads plaintext. Pause private changes until a local check is available.
        ensure!(kind != "private", "503: image_check_paused");
        let wire: Vec<String> = variants.iter().map(encoded).collect();
        let check = self.post_json(
            "/images/check",
            image_check_request(kind, &wire, ai_provenance),
        )?;
        let check_id = text(&check["check_id"])?.to_owned();
        let r = self.call(
            "PUT",
            "/me/profile-image/public",
            Some(json!({"check_id":check_id,"variants":wire,"same_picture":same_picture})),
            BTreeMap::new(),
        )?;
        self.state["profile"]["public_image"] = json!({"version":r["version"],"ai":r["ai"]});
        self.persist()?;
        Ok(
            json!({"kind":"public","ai":r["ai"],"version":r["version"],"sizes":variants.len(),
            "picture":r["picture"],"retired":r["retired"]}),
        )
    }

    /// Save a private image after the browser's local check. The server sees digests and ciphertext.
    pub fn set_private_profile_image_checked(
        &mut self,
        small: &[u8],
        medium: &[u8],
        large: &[u8],
    ) -> Result<Value> {
        self.set_private_profile_image_after_check(small, medium, large, None)
    }

    /// Reposition the private picture after the local check: the same picture in a new crop
    /// (no past picture, likes kept; docs/specs/profile-picture-history.md).
    pub fn reposition_private_profile_image_checked(
        &mut self,
        small: &[u8],
        medium: &[u8],
        large: &[u8],
        evidence: Option<&Value>,
    ) -> Result<Value> {
        self.save_private_profile_image(small, medium, large, evidence, true)
    }

    pub fn private_photo_attest_challenge(&mut self, key_id: &str) -> Result<Value> {
        self.post_json(
            "/images/private-attestation-challenge",
            json!({"key_id":key_id}),
        )
    }

    pub fn set_private_profile_image_after_check(
        &mut self,
        small: &[u8],
        medium: &[u8],
        large: &[u8],
        evidence: Option<&Value>,
    ) -> Result<Value> {
        self.save_private_profile_image(small, medium, large, evidence, false)
    }

    fn save_private_profile_image(
        &mut self,
        small: &[u8],
        medium: &[u8],
        large: &[u8],
        evidence: Option<&Value>,
        same_picture: bool,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        let variants = [small, medium, large];
        let digests: Vec<_> = variants
            .iter()
            .map(|bytes| format!("{:x}", Sha256::digest(bytes)))
            .collect();
        let check = self.post_json(
            "/images/private-check",
            json!({"sha256s":digests,"evidence":evidence}),
        )?;
        let check_id = text(&check["check_id"])?.to_owned();
        let mut manifests = vec![];
        for bytes in variants.iter().copied() {
            let mut source = crate::media::MemorySource(bytes);
            let m = self.prepare_media(&mut source, "profile", None, None)?;
            self.upload_media(&m, &mut crate::media::MemorySource(bytes))?;
            manifests.push(m);
        }
        let ids: Vec<Value> = manifests.iter().map(|m| m["object_id"].clone()).collect();
        let body = json!({"check_id":check_id,"object_ids":ids,"same_picture":same_picture});
        let replaced = self.card_image();
        let r = self.call(
            "PUT",
            "/me/profile-image/private",
            Some(body),
            BTreeMap::new(),
        )?;
        // A verified picture the device couldn't confirm: the server keeps it 30 days, and its
        // keys stay in the owner's record so "Restore previous picture" can show it again.
        if r["previous"] == true && valid_private_image(&replaced) {
            self.store_private_field("previous_image", replaced.clone())?;
        }
        // The replaced picture became a past picture: keep its large variant's key (only the
        // owner sees it until they choose otherwise; docs/specs/profile-picture-history.md).
        self.private_picture_retired(&r["retired"], &replaced)?;
        let mut image = json!({"check_id":check_id,
            "thumb":manifests[0], "medium":manifests[1], "large":manifests[2]});
        if let Some(edge) = crate::profile_image_backfill::current_medium_edge(medium, large) {
            image["medium_edge"] = json!(edge);
        }
        self.store_private_image(image)?;
        if !same_picture {
            // A new photo of the face takes the place of a drawing.
            self.state["profile"]["drawing"] = Value::Null;
        }
        // Current contacts get the new manifests as soon as the checked image is saved.
        // If a publish fails, the new card version keeps it due on the next sync.
        let _ = self.sync_peer_cards();
        // The QR photo is cut from the medium size (larger than the QR photo; a legacy
        // picture's ≈480 px thumb is too).
        self.publish_qr_photo(Some(medium))?;
        Ok(json!({
            "kind": "private",
            "local_check": check["local_check"],
            "sizes": variants.len(),
            // kept | moved | removed | none (crate::verification docs on the server).
            "verification": r["verification"].as_str().unwrap_or("none"),
            "previous": r["previous"] == true,
            "picture": r["picture"],
            "retired": r["retired"],
        }))
    }

    /// Bring back the replaced verified picture (kept 30 days) and, if it still counts, its
    /// badge. `404: previous_image_gone` when there is none.
    pub fn restore_previous_profile_image(&mut self) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        let previous = self.state["profile"]["previous_image"].clone();
        ensure!(valid_private_image(&previous), "404: previous_image_gone");
        let r = self.call(
            "POST",
            "/me/profile-image/private/restore",
            Some(json!({})),
            BTreeMap::new(),
        )?;
        let replaced = self.card_image();
        self.store_private_field("previous_image", Value::Null)?;
        self.private_picture_restored(&previous["check_id"])?;
        self.private_picture_retired(&r["retired"], &replaced)?;
        self.store_private_image(previous)?;
        let _ = self.sync_peer_cards();
        self.sync_qr_photo()?;
        Ok(json!({"kind":"private","version":r["version"],"verified":r["verified"] == true}))
    }

    /// Forget the local keys of a kept previous picture the server no longer has (restored
    /// elsewhere, or older than 30 days).
    pub(crate) fn forget_previous_image(&mut self) -> Result<()> {
        if self.state["profile"]["previous_image"].is_null() {
            return Ok(());
        }
        self.store_private_field("previous_image", Value::Null)
    }

    /// Remember the private image locally, in the owner's encrypted record (other devices) and
    /// in the next peer cards (a new profile version).
    fn store_private_image(&mut self, image: Value) -> Result<()> {
        self.store_private_field("image", image)
    }

    /// Set one field (`image`, `background`) of the owner's private-profile media record and
    /// the next peer cards (a new profile version).
    pub(crate) fn store_private_field(&mut self, field: &str, value: Value) -> Result<()> {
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
            self.forget_previous_image()?;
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
            for field in ["image", "background", "previous_image", "history"] {
                if self.state["profile"][field] != data[field] {
                    self.state["profile"][field] = data[field].clone();
                    changed = true;
                }
            }
            if changed {
                // Connections get the picture back with the next peer cards.
                let previous = self.state["profile"]["version"].as_u64().unwrap_or(0);
                self.state["profile"]["version"] = json!((previous + 1).max((self.wall_clock)()));
                self.persist()?;
            }
        }
        Ok(())
    }

    /// Match older uploaded photos to the profile envelope when the owner next opens Share.
    /// The full image stays in the existing personal-media store. QR recipients receive a
    /// small, encrypted JPEG that can be opened locally before registering a guest device.
    pub(crate) fn sync_qr_photo(&mut self) -> Result<()> {
        let photo = self.shared_image();
        let id = &photo["thumb"]["object_id"];
        if id.is_string() && self.state["qr_photo_source"] != *id {
            // Medium (≈640 px) is larger than the QR photo; a legacy picture's thumb (≈480) too.
            let size = if photo["medium"].is_object() {
                "medium"
            } else {
                "small"
            };
            let bytes = self.profile_image("me", "private", size)?;
            self.publish_qr_photo(Some(&bytes))?;
        } else if id.is_null() && self.state["qr_photo_source"].is_string() {
            self.publish_qr_photo(None)?;
        }
        Ok(())
    }

    fn publish_qr_photo(&mut self, data: Option<&[u8]>) -> Result<()> {
        let data = data.filter(|_| self.own_drawing().is_null());
        let thumbnail = data.map(qr_thumbnail).transpose()?;
        self.set_shared_profile_photo(thumbnail.as_deref())?;
        self.state["qr_photo_source"] = self.shared_image()["thumb"]["object_id"].clone();
        self.persist()
    }

    /// The private image a peer card carries (manifests and check id), for cards.
    pub(crate) fn card_image(&self) -> Value {
        self.state["profile"]["image"].clone()
    }

    /// The private image people who met this account get: none while a drawing stands in for it.
    pub(crate) fn shared_image(&self) -> Value {
        if self.own_drawing().is_null() {
            self.card_image()
        } else {
            Value::Null
        }
    }

    /// The private background a peer card carries (manifests with keys, crops, check id).
    pub(crate) fn card_background(&self) -> Value {
        self.state["profile"]["background"].clone()
    }

    /// Bytes of a profile image: `person` is `me` or an account id, `kind` `public`/`private`,
    /// `size` `small`/`medium`/`large` (`thumb` = small, for older callers). A legacy picture
    /// (two sizes) serves medium and large from its large variant. A private image (own or a
    /// peer's) is verified against the server's check (it passed, and these exact bytes were
    /// checked) before it is returned.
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
        let manifest = image[private_size_field(&image, size)].clone();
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
    /// `sizes` says how many sizes each picture has (3, or 2 for one saved before the three
    /// sizes; null without one) and `legacy` is true when any of them has only two (until it is
    /// backfilled silently: the own private one here, public ones by the server's worker).
    pub fn profile_image_status(&mut self, person: &str) -> Result<Value> {
        let id = if person == "me" {
            self.account["id"].as_str().unwrap_or("").to_owned()
        } else {
            person.to_owned()
        };
        let meta = self.get(&format!("/people/{id}/profile-image/meta"))?;
        let own = person == "me";
        // Own: another device may have replaced the private picture (the old blobs are gone)
        // or this device lost track of it: take the current keys from the owner's encrypted
        // record. A newer picture whose keys are not there yet is `pending`.
        let mut pending = false;
        if own {
            match self.sync_own_private_media(&meta, false) {
                Ok(p) => pending = p.image,
                // Record not reachable now: pending only if this device's keys are outdated.
                Err(_) => {
                    pending = meta.get("private_check").is_some()
                        && private_check_of("image", &self.state["profile"]["image"]).as_deref()
                            != meta["private_check"].as_str()
                }
            }
        }
        let mut private_image = if own {
            self.state["profile"]["image"].clone()
        } else {
            self.state["peer_images"][&id].clone()
        };
        // A connection's card that carries a replaced picture (its blobs are gone), or no card
        // yet while they have one: their newer card is on its way. Pending, not their public
        // picture.
        if !own && meta["private_check"].is_string() {
            if private_check_of("image", &private_image).as_deref()
                != meta["private_check"].as_str()
            {
                private_image = Value::Null;
                pending = self.active_connection_ids().contains(&id);
            }
        } else if own && pending {
            private_image = Value::Null;
        }
        // A drawing stands in for the picture (docs/specs/drawn-pictures.md).
        let drawing = if own {
            self.own_drawing()
        } else {
            self.state["peer_drawings"][&id].clone()
        };
        if !drawing.is_null() {
            private_image = Value::Null;
            pending = false;
        }
        let private_local = !private_image.is_null();
        // Profile verification: only for the private image this device shows (see verification.rs).
        let verified = if drawing.is_null() {
            self.verified_for(&id, own, &meta)
        } else {
            Value::Null
        };
        let confirmation =
            if private_local && meta["confirmation"]["check_id"] == private_image["check_id"] {
                meta["confirmation"].clone()
            } else {
                Value::Null
            };
        let public_sizes = if meta["public"].is_object() {
            // Servers before the three sizes don't report it: their pictures have two.
            json!(meta["public"]["sizes"].as_u64().unwrap_or(2))
        } else {
            Value::Null
        };
        let private_sizes = if private_local {
            json!(private_image_sizes(&private_image))
        } else {
            Value::Null
        };
        let legacy = [&public_sizes, &private_sizes]
            .iter()
            .any(|n| n.as_u64().is_some_and(|n| n < 3));
        Ok(json!({
            "public":meta["public"],
            "private":private_local,
            "drawing":drawing,
            // The own face photo that comes back when lockdown mode ends.
            "face_kept":own && self.face_photo_kept(),
            "private_revision":private_image["thumb"]["object_id"],
            // The private picture exists for this viewer but this device can't show it yet
            // (keys still on their way): show a loading state, never the public picture.
            "pending":pending,
            // Changes with the private picture this device shows (platforms download it again
            // only then); null without one.
            "private_key":if private_local { private_image["thumb"]["sha256"].clone() } else { Value::Null },
            "verified":verified,
            "confirmation":confirmation,
            "sizes":{"public":public_sizes,"private":private_sizes},
            "legacy":legacy,
        }))
    }

    pub fn confirm_profile_photo(
        &mut self,
        person: &str,
        check_id: &str,
        looks_like_them: bool,
    ) -> Result<Value> {
        self.answer_photo_question(person, check_id, if looks_like_them { "yes" } else { "no" })
    }

    /// Answer a routine photo question: `yes`, `no` or `unsure` ("Not sure", no vote).
    pub fn answer_photo_question(
        &mut self,
        person: &str,
        check_id: &str,
        answer: &str,
    ) -> Result<Value> {
        anyhow::ensure!(uuid::Uuid::parse_str(person).is_ok(), "invalid_person");
        anyhow::ensure!(matches!(answer, "yes" | "no" | "unsure"), "invalid_answer");
        self.call(
            "PUT",
            &format!("/people/{person}/profile-photo-confirmation"),
            Some(json!({"check_id":check_id,"answer":answer})),
            BTreeMap::new(),
        )
    }

    /// The photo questions the server offered this account (rate-limited, routine and random):
    /// `{"questions":[{"person","check_id","offered_at"}]}`. The device words and times them.
    pub fn photo_questions(&mut self) -> Result<Value> {
        self.get("/me/photo-questions")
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

/// Profile backgrounds (docs/specs/profile-images.md "Backgrounds"). The public one gets the
/// server's check (no face rule; an AI-generated background is allowed and labelled). The private
/// one is checked for nudity on the owner's device only (`set_private_profile_background_checked`)
/// and reaches the server as digests and ciphertext. Variants: `card` ≈640 px and `header`
/// ≈1600 px of the same picture.
impl<T: Transport> Client<T> {
    pub fn set_profile_background(
        &mut self,
        kind: &str,
        card: &[u8],
        header: &[u8],
        crop: &Value,
    ) -> Result<Value> {
        self.set_profile_background_with_provenance(kind, card, header, crop, None)
    }

    pub fn set_profile_background_with_provenance(
        &mut self,
        kind: &str,
        card: &[u8],
        header: &[u8],
        crop: &Value,
        ai_provenance: Option<&str>,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        ensure!(matches!(kind, "public" | "private"), "invalid_image_kind");
        ensure!(valid_crop(crop), "invalid_crop");
        // The server check would need the plaintext. The private background goes through the
        // device's own check instead (`set_private_profile_background_checked`).
        ensure!(kind == "public", "503: image_check_paused");
        let check = self.post_json(
            "/images/check",
            image_check_request(
                "background",
                &[encoded(card), encoded(header)],
                ai_provenance,
            ),
        )?;
        let check_id = text(&check["check_id"])?.to_owned();
        let r = self.call(
            "PUT",
            "/me/profile-background/public",
            Some(
                json!({"check_id":check_id,"variants":[encoded(card),encoded(header)],"crop":crop}),
            ),
            BTreeMap::new(),
        )?;
        Ok(json!({"kind":"public","ai":r["ai"],"version":r["version"],"crop":crop}))
    }

    /// Save a private background after the device's own nudity check. The server receives the two
    /// variants' SHA-256 digests (with App Attest proof from the official Apple apps) and the
    /// end-to-end encrypted variants; never the picture. No AI label: nothing on the server can
    /// see it.
    pub fn set_private_profile_background_checked(
        &mut self,
        card: &[u8],
        header: &[u8],
        crop: &Value,
        evidence: Option<&Value>,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        ensure!(valid_crop(crop), "invalid_crop");
        let digests: Vec<_> = [card, header]
            .iter()
            .map(|bytes| format!("{:x}", Sha256::digest(bytes)))
            .collect();
        let check = self.post_json(
            "/images/private-check",
            json!({"kind":"private_background","sha256s":digests,"evidence":evidence}),
        )?;
        let check_id = text(&check["check_id"])?.to_owned();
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
        let background = json!({"check_id":check_id,"card":manifests[0],"header":manifests[1],"crop":crop,"ai":false});
        self.store_private_field("background", background)?;
        Ok(json!({"kind":"private","ai":false,"crop":crop,"local_check":check["local_check"]}))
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
        let mut pending = false;
        if own {
            match self.sync_own_private_media(&meta, false) {
                Ok(p) => pending = p.background,
                Err(_) => {
                    pending = meta.get("private_background_check").is_some()
                        && private_check_of("background", &self.state["profile"]["background"])
                            .as_deref()
                            != meta["private_background_check"].as_str()
                }
            }
        }
        let connected = !own && self.active_connection_ids().contains(&id);
        // A card from someone this device is no longer connected to is not shown.
        let mut b = if own {
            self.state["profile"]["background"].clone()
        } else if connected {
            self.state["peer_backgrounds"][&id].clone()
        } else {
            Value::Null
        };
        if !own && meta["private_background_check"].is_string() {
            // Their card carries a replaced background (or none yet): the newer card is coming.
            if private_check_of("background", &b).as_deref()
                != meta["private_background_check"].as_str()
            {
                b = Value::Null;
                pending = connected;
            }
        } else if own && pending {
            b = Value::Null;
        }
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
        Ok(json!({"public":meta["background"],"private":private,"pending":pending}))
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

/// The check request of a public picture or background. A declared AI provenance (C2PA, IPTC)
/// is no longer sent: profile pictures carry no AI label (owner, 19 Dec 2026), and nothing of a
/// profile picture goes to an outside service. The parameter stays for the bindings.
fn image_check_request(kind: &str, variants: &[String], _source: Option<&str>) -> Value {
    json!({"kind":kind,"variants":variants})
}

#[cfg(test)]
mod tests {
    use super::*;
    use socialhub_crypto::stream::{self, CHUNK_SIZE, PREFIX};

    /// A well-formed media manifest of `size` bytes (keys are zeros; only the shape matters).
    fn manifest(size: u64, n: u8) -> Value {
        let id = format!("00000000-0000-4000-8000-0000000000{n:02}");
        json!({
            "v":1,"kind":"media","object_id":id,"size":size,"chunk_size":CHUNK_SIZE,
            "chunk_count":stream::chunk_count(size),"key":encoded([0u8; 32]),
            "prefix":encoded(vec![0u8; PREFIX]),"sha256":"ab".repeat(32),
            "context":{"object_id":id,"size":size},
        })
    }
    fn three() -> Value {
        json!({"check_id":"c","thumb":manifest(10,1),"medium":manifest(20,2),"large":manifest(30,3)})
    }
    fn legacy() -> Value {
        json!({"check_id":"c","thumb":manifest(10,1),"large":manifest(30,3)})
    }

    #[test]
    fn three_size_pictures_serve_each_size() {
        let image = three();
        assert_eq!(private_size_field(&image, "small"), "thumb");
        assert_eq!(private_size_field(&image, "thumb"), "thumb");
        assert_eq!(private_size_field(&image, "medium"), "medium");
        assert_eq!(private_size_field(&image, "large"), "large");
        assert_eq!(private_image_sizes(&image), 3);
        assert!(valid_private_image(&image));
    }

    #[test]
    fn legacy_pictures_map_medium_and_large_to_their_large_variant() {
        let image = legacy();
        assert_eq!(private_size_field(&image, "small"), "thumb");
        assert_eq!(private_size_field(&image, "medium"), "large");
        assert_eq!(private_size_field(&image, "large"), "large");
        assert_eq!(private_image_sizes(&image), 2);
        assert!(valid_private_image(&image), "older cards stay valid");
    }

    #[test]
    fn broken_private_pictures_are_refused() {
        let mut bad = three();
        bad["medium"] = json!({"v":1});
        assert!(!valid_private_image(&bad));
        let mut no_check = three();
        no_check["check_id"] = Value::Null;
        assert!(!valid_private_image(&no_check));
        let mut no_large = legacy();
        no_large["large"] = Value::Null;
        assert!(!valid_private_image(&no_large));
        assert!(!valid_private_image(&Value::Null));
    }
}
