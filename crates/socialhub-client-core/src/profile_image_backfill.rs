//! Silent backfill of the own private profile picture saved before the current sizes
//! (docs/specs/profile-images.md "Sizes", owner decisions of 5 Dec 2026: no "upload again"
//! prompt, and of 7 Dec 2026: medium ≈1024 px so People grid tiles stay sharp).
//!
//! The private picture is end-to-end encrypted, so only the owner's device can resize it. When
//! the own status shows a private picture with two sizes (≈480 thumb, ≈1280 large), or three
//! sizes whose medium is not known to be at the current edge (`medium_edge` missing or smaller,
//! pictures saved while medium was ≈640 px), the device
//! decrypts its large variant (verified against the server's check), derives small (≈160 px short
//! edge) and medium (≈1024 px short edge) with the same rules as the upload path (web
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
pub const MEDIUM_EDGE: u32 = 1024;
const LONG_EDGE_FACTOR: u32 = 4;
/// Byte ceilings of small and medium (JPEG quality steps down until it fits).
pub const SMALL_MAX_BYTES: usize = 256 * 1024;
pub const MEDIUM_MAX_BYTES: usize = 1024 * 1024;
const QUALITIES: [u8; 6] = [90, 82, 74, 66, 58, 50];
/// First pause after a failure and the longest one (milliseconds).
const FIRST_PAUSE_MS: u64 = 15 * 60 * 1000;
const LONGEST_PAUSE_MS: u64 = 24 * 60 * 60 * 1000;
/// Device state key: `{"after": ms, "pause": ms, "refused": <large sha256>, "current": <large
/// sha256>}` (`current`: this picture's medium is already as large as its large one allows).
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

/// Short edge in pixels of an encoded picture, read from its header only.
pub fn short_edge(bytes: &[u8]) -> Option<u32> {
    let (w, h) = image::ImageReader::new(std::io::Cursor::new(bytes))
        .with_guessed_format()
        .ok()?
        .into_dimensions()
        .ok()?;
    Some(w.min(h))
}

/// The medium's short edge when it is at the current size (≈1024 px, or the large one's short
/// edge when that is smaller), else `None`: such a picture is backfilled.
pub fn current_medium_edge(medium: &[u8], large: &[u8]) -> Option<u32> {
    let (m, l) = (short_edge(medium)?, short_edge(large)?);
    (m >= l.min(MEDIUM_EDGE)).then_some(m)
}

/// True when a private picture (as the owner's record carries it) needs new sizes: two sizes, or
/// no `medium_edge` (recorded only for a medium at the current size; pictures saved while medium
/// was ≈640 px have none).
pub(crate) fn needs_sizes(image: &Value) -> bool {
    crate::profile_image::private_image_sizes(image) < 3 || image["medium_edge"].as_u64().is_none()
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
    /// Backfill the own private picture's sizes once, if it has two (or a medium below the current
    /// edge, `needs_sizes`) and nothing holds it back
    /// (a pause after a failure, a refusal of this picture). Never fails: the result says what
    /// happened (`done`, `waiting`, `refused`, `failed`, or `none` when there is nothing to do).
    pub fn backfill_private_image_sizes(&mut self) -> &'static str {
        let image = self.card_image();
        if self.is_anonymous()
            || !crate::profile_image::valid_private_image(&image)
            || !needs_sizes(&image)
        {
            return "none";
        }
        let large_sha = image["large"]["sha256"].clone();
        let state = self.state[STATE].clone();
        if state["refused"] == large_sha {
            return "refused";
        }
        if state["current"] == large_sha {
            return "none";
        }
        let now = (self.wall_clock)();
        if state["after"].as_u64().is_some_and(|after| now < after) {
            return "waiting";
        }
        let three = crate::profile_image::private_image_sizes(&image) >= 3;
        let outcome = self
            .profile_image("me", "private", "large")
            .and_then(|large| {
                // A three-size picture whose large one is no bigger than its medium already
                // has the best medium it can: remember that instead of a new check.
                let large_edge = short_edge(&large).context("invalid_image")?;
                let medium_edge = if three {
                    short_edge(&self.profile_image("me", "private", "medium")?)
                        .context("invalid_image")?
                } else {
                    0
                };
                if three && medium_edge >= large_edge.min(MEDIUM_EDGE) {
                    return Ok(false);
                }
                let (small, medium) = derive_sizes(&large)?;
                self.set_profile_image_sizes("private", &small, &medium, &large)?;
                Ok(true)
            });
        let (result, next) = match outcome {
            Ok(true) => ("done", Value::Null),
            Ok(false) => ("none", json!({"current": large_sha})),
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
        assert_eq!(short_edge_size(960, 1280, MEDIUM_EDGE), (960, 1280));
        assert_eq!(short_edge_size(1536, 2048, MEDIUM_EDGE), (1024, 1365));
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
        assert_eq!((m.width(), m.height()), (1280, 960), "never upscaled");
        assert_eq!(short_edge(&medium), Some(960));
        assert_eq!(current_medium_edge(&medium, large.get_ref()), Some(960));
        assert_eq!(current_medium_edge(&small, large.get_ref()), None);
        assert!(derive_sizes(b"not a picture").is_err());
    }

    #[test]
    fn pictures_with_a_small_medium_need_new_sizes() {
        let m = json!({"object_id": "x"});
        assert!(needs_sizes(&json!({"thumb": m, "large": m})));
        assert!(needs_sizes(&json!({"thumb": m, "medium": m, "large": m})));
        assert!(!needs_sizes(
            &json!({"thumb": m, "medium": m, "large": m, "medium_edge": 1024})
        ));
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
