//! Optional profile verification (docs/specs/profile-verification.md).
//!
//! The liveness check and the face match run in the app on this device (web: YuNet and SFace in
//! the `socialhub-face` WASM; Apple: Vision and the same crate). The core only signs and sends the result. It
//! takes no image, frame or embedding at all, so nothing biometric can reach the server through
//! it: only the account, the SHA-256 of the private image the app compared against, the time,
//! the method name and the number of completed prompts.
use crate::{Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// Method names the apps may report (`<engine>-<version>`).
/// `v2`: YuNet landmarks on the web and the packed SFace model (docs/specs/profile-verification.md
/// "Models"); `v1` stays accepted for older apps.
pub const METHODS: &[&str] = &[
    "web-yunet-sface-v2",
    "apple-vision-sface-v2",
    "web-mediapipe-sface-v1",
    "apple-vision-sface-v1",
];

impl<T: Transport> Client<T> {
    /// SHA-256 (hex) of the own private image's large variant, as the server checked it.
    pub fn own_private_image_sha(&self) -> Option<String> {
        self.state["profile"]["image"]["large"]["sha256"]
            .as_str()
            .map(str::to_owned)
    }

    /// Sign and send a passed on-device check. `image_sha256` is the hash of the image the app
    /// compared the live face with; it must still be the current private image.
    pub fn submit_verification(
        &mut self,
        image_sha256: &str,
        method: &str,
        challenges: u32,
    ) -> Result<Value> {
        ensure!(!self.is_anonymous(), "account_required");
        ensure!(METHODS.contains(&method), "invalid_verification");
        ensure!((3..=8).contains(&challenges), "invalid_verification");
        let current = self.own_private_image_sha();
        ensure!(current.is_some(), "409: verification_no_private_image");
        ensure!(
            current.as_deref() == Some(image_sha256),
            "409: verification_picture_changed"
        );
        let message = json!({
            "v": 1,
            "purpose": "profile-verification",
            "account_id": self.account["id"],
            "image_sha256": image_sha256,
            "verified_at": (self.wall_clock)(),
            "method": method,
            "challenges": challenges,
        });
        let packet = self.packet(message, false)?;
        self.call("PUT", "/me/verification", Some(packet), BTreeMap::new())
    }

    /// `{"state": "verified"|"expired"|"none", …}` for the own account.
    pub fn verification_status(&mut self) -> Result<Value> {
        if self.is_anonymous() {
            return Ok(json!({"state":"none"}));
        }
        let mut out = self.get("/me/verification")?;
        // "Restore previous picture" needs the server's kept copy and this account's keys for it.
        let kept =
            crate::profile_image::valid_private_image(&self.state["profile"]["previous_image"]);
        if out["previous"].is_object() && !kept {
            out["previous"] = Value::Null;
        } else if out["previous"].is_null() && kept {
            self.forget_previous_image()?;
        }
        Ok(out)
    }

    /// Withdraw the own verification.
    pub fn remove_verification(&mut self) -> Result<Value> {
        self.call("DELETE", "/me/verification", None, BTreeMap::new())
    }

    /// The `verified` part of an image status, kept only when it names exactly the private image
    /// this device shows for that person (so a badge never sits on another picture).
    pub(crate) fn verified_for(&self, person_id: &str, own: bool, meta: &Value) -> Value {
        let v = &meta["verified"];
        let Some(sha) = v["image_sha256"].as_str() else {
            return Value::Null;
        };
        let shown = if own {
            self.own_private_image_sha()
        } else {
            self.state["peer_images"][person_id]["large"]["sha256"]
                .as_str()
                .map(str::to_owned)
        };
        let expires = v["expires_at"].as_u64().unwrap_or(0);
        if shown.as_deref() == Some(sha) && expires > (self.wall_clock)() {
            json!({"verified_at": v["verified_at"], "expires_at": v["expires_at"]})
        } else {
            Value::Null
        }
    }
}
