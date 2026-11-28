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
        Ok(json!({"kind":"private"}))
    }

    /// Remember the private image locally, in the owner's encrypted record (other devices) and
    /// in the next peer cards (a new profile version).
    fn store_private_image(&mut self, image: Value) -> Result<()> {
        let existing = self.records(PRIVATE_PROFILE)?;
        let first = existing.as_array().and_then(|r| r.first()).cloned();
        let mut data = first
            .as_ref()
            .map(|r| r["data"].clone())
            .unwrap_or(json!({}));
        data["image"] = image.clone();
        self.save_record(
            &data,
            PRIVATE_PROFILE,
            first.as_ref().and_then(|r| r["id"].as_str()),
            first
                .as_ref()
                .and_then(|r| r["revision"].as_u64())
                .unwrap_or(0),
        )?;
        self.state["profile"]["image"] = image;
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
        if let Some(image) = records
            .as_array()
            .and_then(|r| r.first())
            .map(|r| r["data"]["image"].clone())
        {
            if self.state["profile"]["image"] != image {
                self.state["profile"]["image"] = image;
                self.persist()?;
            }
        }
        Ok(())
    }

    /// The private image a peer card carries (manifests and check id), for cards.
    pub(crate) fn card_image(&self) -> Value {
        self.state["profile"]["image"].clone()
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
