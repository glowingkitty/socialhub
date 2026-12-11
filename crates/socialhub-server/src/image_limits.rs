//! Decoding untrusted pictures with limits (docs/specs/profile-images.md "Upload limits").
//!
//! Every picture the server decodes (checks, moderation renditions, known-CSAM hashing, AI
//! detection, the profile picture backfill) goes through [`decode`], so a small file that
//! claims a huge size (a decompression bomb) is refused before anything is allocated. The
//! devices never send more than 2048 px (profile pictures, backgrounds) or 2560 px (post and
//! chat photos) on the long edge; small and medium profile sizes reach at most 4× their short
//! edge.
use image::{DynamicImage, ImageReader, Limits};
use std::io::Cursor;

/// Longest edge any decoded picture may have.
pub const MAX_DECODE_EDGE: u32 = 8192;
/// Most memory one decode may allocate.
pub const MAX_DECODE_ALLOC: u64 = 256 * 1024 * 1024;
/// Longest edge of a profile picture, background or group photo variant the check accepts
/// (medium ≈1024 px short edge, within 4× on the long edge).
pub const MAX_CHECK_EDGE: u32 = 4096;

fn limits() -> Limits {
    let mut limits = Limits::default();
    limits.max_image_width = Some(MAX_DECODE_EDGE);
    limits.max_image_height = Some(MAX_DECODE_EDGE);
    limits.max_alloc = Some(MAX_DECODE_ALLOC);
    limits
}

/// The picture, or `None` when it can't be read or is larger than the limits allow.
pub fn decode(bytes: &[u8]) -> Option<DynamicImage> {
    let mut reader = ImageReader::new(Cursor::new(bytes))
        .with_guessed_format()
        .ok()?;
    reader.limits(limits());
    reader.decode().ok()
}

/// Width and height from the header only (nothing decoded).
pub fn dimensions(bytes: &[u8]) -> Option<(u32, u32)> {
    ImageReader::new(Cursor::new(bytes))
        .with_guessed_format()
        .ok()?
        .into_dimensions()
        .ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn png(w: u32, h: u32) -> Vec<u8> {
        let mut out = Cursor::new(Vec::new());
        DynamicImage::new_luma8(w, h)
            .write_to(&mut out, image::ImageFormat::Png)
            .unwrap();
        out.into_inner()
    }

    #[test]
    fn huge_pictures_are_refused_before_decoding() {
        assert!(decode(&png(64, 48)).is_some());
        assert_eq!(dimensions(&png(64, 48)), Some((64, 48)));
        // A tiny PNG that claims 9000 × 10 px: over the edge limit.
        let wide = png(MAX_DECODE_EDGE + 1, 10);
        assert!(wide.len() < 64 * 1024);
        assert!(decode(&wide).is_none());
        assert!(decode(b"not a picture").is_none());
    }
}
