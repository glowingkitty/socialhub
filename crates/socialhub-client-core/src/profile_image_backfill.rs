//! Silent backfill of the own private profile picture saved before the three sizes
//! (docs/specs/profile-images.md "Sizes", owner decision of 5 Dec 2026: no "upload again"
//! prompt).
//!
//! The private picture is end-to-end encrypted, so only the owner's device can resize it. When
//! the own status shows a private picture with two sizes (≈480 thumb, ≈1280 large), the device
//! decrypts its large variant (verified against the server's check), derives small (≈160 px short
//! edge) and medium (≈640 px short edge) with the same rules as the upload path (web
//! `profilePictureSize`, Apple `ProfileImageLimits.pictureSize`), keeps the large bytes as they are
//! (never upscaled), and registers the three through the normal private upload
//! (`set_profile_image_sizes`): checked, encrypted with new keys, stored in the owner's record and
//! the next peer cards. The server keeps a profile verification for the same large picture.
//!
//! Nothing is shown to the person. A failure that may pass (checks paused or unavailable, no
//! network) is retried later with a growing pause (15 min … 24 h); a picture the check now refuses
//! is left as it is (it keeps working in two sizes) and not tried again.
use crate::{Client, Transport};
use anyhow::{Context, Result};
use image::{imageops::FilterType, DynamicImage};
use serde_json::{json, Value};

/// Short edge of small and medium, and how far a very wide or tall picture's long edge may reach.
pub const SMALL_EDGE: u32 = 160;
pub const MEDIUM_EDGE: u32 = 640;
const LONG_EDGE_FACTOR: u32 = 4;
/// Byte ceilings of small and medium (JPEG quality steps down until it fits).
pub const SMALL_MAX_BYTES: usize = 256 * 1024;
pub const MEDIUM_MAX_BYTES: usize = 1024 * 1024;
const QUALITIES: [u8; 6] = [90, 82, 74, 66, 58, 50];
/// First pause after a failure and the longest one (milliseconds).
const FIRST_PAUSE_MS: u64 = 15 * 60 * 1000;
const LONGEST_PAUSE_MS: u64 = 24 * 60 * 60 * 1000;
/// Device state key: `{"after": ms, "pause": ms, "refused": <large sha256>}`.
const STATE: &str = "image_backfill";

/// Pixel size of a small or medium picture with short edge `edge` for a `w`×`h` picture: scaled
/// by the short edge, the long edge within 4× the edge, never upscaled.
pub fn short_edge_size(w: u32, h: u32, edge: u32) -> (u32, u32) {
    let (long, short) = (w.max(h) as f64, w.min(h).max(1) as f64);
    let scale = (edge as f64 / short)
        .min((edge * LONG_EDGE_FACTOR) as f64 / long)
        .min(1.0);
    (
        ((w as f64 * scale).round() as u32).max(1),
        ((h as f64 * scale).round() as u32).max(1),
    )
}

fn encode(img: &DynamicImage, edge: u32, max: usize) -> Result<Vec<u8>> {
    let (w, h) = short_edge_size(img.width(), img.height(), edge);
    let scaled = if (w, h) == (img.width(), img.height()) {
        img.to_rgb8()
    } else {
        img.resize_exact(w, h, FilterType::Lanczos3).to_rgb8()
    };
    for q in QUALITIES {
        let mut out = Vec::new();
        image::codecs::jpeg::JpegEncoder::new_with_quality(&mut out, q).encode_image(&scaled)?;
        if out.len() <= max {
            return Ok(out);
        }
    }
    anyhow::bail!("image_too_large")
}

/// Small and medium derived from a legacy large picture.
pub fn derive_sizes(large: &[u8]) -> Result<(Vec<u8>, Vec<u8>)> {
    let img = image::load_from_memory(large).context("invalid_image")?;
    Ok((
        encode(&img, SMALL_EDGE, SMALL_MAX_BYTES)?,
        encode(&img, MEDIUM_EDGE, MEDIUM_MAX_BYTES)?,
    ))
}

/// A failure the check gave as its final answer (`422: …`): not worth trying again.
fn refused(error: &anyhow::Error) -> bool {
    error.chain().any(|e| e.to_string().starts_with("422:"))
}

/// The pause after `previous` (0: the first failure).
fn next_pause(previous: u64) -> u64 {
    if previous == 0 {
        FIRST_PAUSE_MS
    } else {
        (previous * 2).min(LONGEST_PAUSE_MS)
    }
}

impl<T: Transport> Client<T> {
    /// Backfill the own private picture's sizes once, if it has two and nothing holds it back
    /// (a pause after a failure, a refusal of this picture). Never fails: the result says what
    /// happened (`done`, `waiting`, `refused`, `failed`, or `none` when there is nothing to do).
    pub fn backfill_private_image_sizes(&mut self) -> &'static str {
        let image = self.card_image();
        if self.is_anonymous()
            || !crate::profile_image::valid_private_image(&image)
            || crate::profile_image::private_image_sizes(&image) >= 3
        {
            return "none";
        }
        let large_sha = image["large"]["sha256"].clone();
        let state = self.state[STATE].clone();
        if state["refused"] == large_sha {
            return "refused";
        }
        let now = (self.wall_clock)();
        if state["after"].as_u64().is_some_and(|after| now < after) {
            return "waiting";
        }
        let outcome = self
            .profile_image("me", "private", "large")
            .and_then(|large| {
                let (small, medium) = derive_sizes(&large)?;
                self.set_profile_image_sizes("private", &small, &medium, &large)
            });
        let (result, next) = match outcome {
            Ok(_) => ("done", Value::Null),
            Err(e) if refused(&e) => ("refused", json!({"refused": large_sha})),
            Err(_) => {
                let pause = next_pause(state["pause"].as_u64().unwrap_or(0));
                ("failed", json!({"after": now + pause, "pause": pause}))
            }
        };
        self.state[STATE] = next;
        let _ = self.persist();
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sizes_follow_the_device_rules() {
        assert_eq!(short_edge_size(1280, 960, SMALL_EDGE), (213, 160));
        assert_eq!(short_edge_size(960, 1280, MEDIUM_EDGE), (640, 853));
        assert_eq!(
            short_edge_size(300, 200, MEDIUM_EDGE),
            (300, 200),
            "never upscaled"
        );
        assert_eq!(
            short_edge_size(4000, 500, SMALL_EDGE),
            (640, 80),
            "within 4× the edge"
        );
    }

    #[test]
    fn small_and_medium_come_from_the_large_picture() {
        let img = image::RgbImage::from_fn(1280, 960, |x, y| {
            image::Rgb([(x % 251) as u8, (y % 241) as u8, 90])
        });
        let mut large = std::io::Cursor::new(Vec::new());
        DynamicImage::ImageRgb8(img)
            .write_to(&mut large, image::ImageFormat::Jpeg)
            .unwrap();
        let (small, medium) = derive_sizes(large.get_ref()).unwrap();
        let s = image::load_from_memory(&small).unwrap();
        let m = image::load_from_memory(&medium).unwrap();
        assert_eq!((s.width(), s.height()), (213, 160));
        assert_eq!((m.width(), m.height()), (853, 640));
        assert!(derive_sizes(b"not a picture").is_err());
    }

    #[test]
    fn failures_pause_longer_and_refusals_stop() {
        assert_eq!(next_pause(0), FIRST_PAUSE_MS);
        assert_eq!(next_pause(FIRST_PAUSE_MS), 2 * FIRST_PAUSE_MS);
        assert_eq!(next_pause(LONGEST_PAUSE_MS), LONGEST_PAUSE_MS);
        assert!(refused(&anyhow::anyhow!("422: image_no_face")));
        assert!(!refused(&anyhow::anyhow!("503: image_check_paused")));
    }
}
