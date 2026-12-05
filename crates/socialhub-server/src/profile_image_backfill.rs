//! Silent backfill of profile pictures saved before the three sizes (docs/specs/profile-images.md
//! "Sizes", owner decision of 5 Dec 2026: no "upload again" prompt).
//!
//! A public picture saved before 5 Dec 2026 has two stored variants, a ≈480 px thumb and a
//! ≈1280 px large one, in plaintext. The worker derives small (≈160 px short edge) and medium
//! (≈640 px short edge) from the stored large one with the same sizing rules the devices use
//! (web `profilePictureSize`, Apple `ProfileImageLimits.pictureSize`); the large one stays as it
//! is (nothing is upscaled). The objects keep the upload layout (`public-image-{account}-{i}`),
//! the existing check stays (same picture, same outcome) and records the new variant hashes.
//!
//! It is idempotent and safe to rerun or interrupt:
//! 1. the large bytes are copied to the third slot and the row points at `[thumb, slot 3]` (still
//!    two sizes, still served the same), so a rerun always reads the original large picture;
//! 2. small and medium are written to slots 1 and 2 and the row switches to three objects and a
//!    new version in one transaction, only while it still names that check and those objects.
//!
//! A picture the owner replaced meanwhile is left alone. The private picture is end-to-end
//! encrypted, so its sizes are backfilled on the owner's device by the shared core
//! (`socialhub-client-core/src/profile_image_backfill.rs`); [`verification_follows_picture`] keeps
//! a profile verification when that re-registration carries the same large picture.
use crate::{error::Result, state::AppState};
use image::{imageops::FilterType, DynamicImage};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::sync::Mutex;

/// Short edge of the small and medium sizes, and how far a very wide or tall picture's long edge
/// may reach (times the edge), as on the devices.
pub const SMALL_EDGE: u32 = 160;
pub const MEDIUM_EDGE: u32 = 640;
const LONG_EDGE_FACTOR: u32 = 4;
/// Byte ceilings of small and medium (JPEG quality steps down until it fits).
pub const SMALL_MAX_BYTES: usize = 256 * 1024;
pub const MEDIUM_MAX_BYTES: usize = 1024 * 1024;
const QUALITIES: [u8; 6] = [90, 82, 74, 66, 58, 50];
/// Pictures handled per worker tick.
pub const BATCH: i64 = 20;

/// Where the next batch starts (account id order), so a picture that can't be backfilled (a
/// broken object) never holds up the others; it wraps around after the last one.
static CURSOR: Mutex<String> = Mutex::new(String::new());

/// Same layout as uploads (`profile_images::object_key`).
fn object_key(account: &str, i: usize) -> String {
    format!("public-image-{account}-{i}")
}

fn sha(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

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

/// The picture at `edge`, as JPEG within `max` bytes.
fn encode(img: &DynamicImage, edge: u32, max: usize) -> Option<Vec<u8>> {
    let (w, h) = short_edge_size(img.width(), img.height(), edge);
    let scaled = if (w, h) == (img.width(), img.height()) {
        img.to_rgb8()
    } else {
        img.resize_exact(w, h, FilterType::Lanczos3).to_rgb8()
    };
    QUALITIES.iter().find_map(|q| {
        let mut out = Vec::new();
        image::codecs::jpeg::JpegEncoder::new_with_quality(&mut out, *q)
            .encode_image(&scaled)
            .ok()?;
        (out.len() <= max).then_some(out)
    })
}

/// Small and medium derived from a stored large picture.
pub fn derive(large: &[u8]) -> Option<(Vec<u8>, Vec<u8>)> {
    let img = image::load_from_memory(large).ok()?;
    Some((
        encode(&img, SMALL_EDGE, SMALL_MAX_BYTES)?,
        encode(&img, MEDIUM_EDGE, MEDIUM_MAX_BYTES)?,
    ))
}

/// One worker pass: backfill up to `batch` public pictures that have two sizes.
/// Returns `{"backfilled": n, "failed": n}`.
pub async fn run(s: &AppState, batch: i64) -> Result<Value> {
    let after = CURSOR.lock().map(|c| c.clone()).unwrap_or_default();
    let rows: Vec<(String, String, Vec<String>)> = sqlx::query_as(
        "SELECT account_id, check_id, objects FROM profile_images
         WHERE kind='public' AND cardinality(objects)=2 AND account_id > $1
         ORDER BY account_id LIMIT $2",
    )
    .bind(&after)
    .bind(batch)
    .fetch_all(&s.pool)
    .await?;
    let next = if (rows.len() as i64) < batch {
        String::new()
    } else {
        rows.last().map(|r| r.0.clone()).unwrap_or_default()
    };
    if let Ok(mut c) = CURSOR.lock() {
        *c = next;
    }
    let (mut backfilled, mut failed) = (0, 0);
    for (account, check, objects) in rows {
        match backfill_one(s, &account, &check, &objects).await {
            Ok(true) => {
                backfilled += 1;
                eprintln!("profile image backfill: {account}: public picture now has three sizes");
            }
            Ok(false) => {}
            Err(problem) => {
                failed += 1;
                eprintln!("profile image backfill: {account}: {problem}");
            }
        }
    }
    Ok(json!({"backfilled": backfilled, "failed": failed}))
}

/// Backfill one picture. `Ok(false)`: it changed meanwhile (nothing to do).
async fn backfill_one(
    s: &AppState,
    account: &str,
    check: &str,
    objects: &[String],
) -> std::result::Result<bool, String> {
    let keys: [String; 3] = std::array::from_fn(|i| object_key(account, i));
    let [thumb, source] = objects else {
        return Ok(false);
    };
    let large = s
        .objects
        .get(source)
        .await
        .map_err(|e| format!("reading the large picture failed: {}", e.detail))?;
    let (small, medium) = derive(&large).ok_or("the large picture can't be decoded or resized")?;
    let db = |e: sqlx::Error| format!("database: {e}");
    // 1. The large picture moves to the third slot (same bytes, still two sizes).
    if *source != keys[2] {
        s.objects
            .put(&keys[2], &large)
            .await
            .map_err(|e| format!("storing the large picture failed: {}", e.detail))?;
        let moved = sqlx::query(
            "UPDATE profile_images SET objects=ARRAY[$4::text,$5::text] WHERE account_id=$1 AND kind='public' AND check_id=$2 AND objects=ARRAY[$3::text,$6::text]",
        )
        .bind(account)
        .bind(check)
        .bind(thumb)
        .bind(thumb)
        .bind(&keys[2])
        .bind(source)
        .execute(&s.pool)
        .await
        .map_err(db)?;
        if moved.rows_affected() == 0 {
            return Ok(false);
        }
    }
    // 2. Small and medium in the first two slots, then the row and the check's hashes at once.
    for (key, bytes) in [(&keys[0], &small), (&keys[1], &medium)] {
        s.objects
            .put(key, bytes)
            .await
            .map_err(|e| format!("storing a size failed: {}", e.detail))?;
    }
    let mut tx = s.pool.begin().await.map_err(db)?;
    let done = sqlx::query(
        "UPDATE profile_images SET objects=$4, version=version+1, updated_at=$5
         WHERE account_id=$1 AND kind='public' AND check_id=$2 AND objects=ARRAY[$3::text,$6::text]",
    )
    .bind(account)
    .bind(check)
    .bind(thumb)
    .bind(keys.to_vec())
    .bind(s.now())
    .bind(&keys[2])
    .execute(&mut *tx)
    .await
    .map_err(db)?;
    if done.rows_affected() == 0 {
        return Ok(false);
    }
    sqlx::query("UPDATE image_checks SET sha256s=$2 WHERE id=$1 AND kind='public'")
        .bind(check)
        .bind(vec![sha(&small), sha(&medium), sha(&large)])
        .execute(&mut *tx)
        .await
        .map_err(db)?;
    tx.commit().await.map_err(db)?;
    Ok(true)
}

/// A new private picture normally ends the profile verification. When it carries the very same
/// large picture (the device re-registered a legacy picture in three sizes), the verification
/// moves to the new check instead; otherwise it is forgotten as before.
pub async fn verification_follows_picture(
    s: &AppState,
    account: &str,
    check_id: &str,
    hashes: &[String],
) -> Result<()> {
    let kept = match hashes.last() {
        Some(large) => sqlx::query(
            "UPDATE profile_verifications SET check_id=$2 WHERE account_id=$1 AND image_sha256=$3",
        )
        .bind(account)
        .bind(check_id)
        .bind(large)
        .execute(&s.pool)
        .await?
        .rows_affected(),
        None => 0,
    };
    if kept == 0 {
        crate::verification::invalidate(s, account).await?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn jpeg(w: u32, h: u32) -> Vec<u8> {
        let img = image::RgbImage::from_fn(w, h, |x, y| {
            image::Rgb([(x % 251) as u8, (y % 241) as u8, 90])
        });
        let mut out = std::io::Cursor::new(Vec::new());
        DynamicImage::ImageRgb8(img)
            .write_to(&mut out, image::ImageFormat::Jpeg)
            .unwrap();
        out.into_inner()
    }

    #[test]
    fn sizes_follow_the_device_rules() {
        assert_eq!(short_edge_size(1280, 960, 160), (213, 160));
        assert_eq!(short_edge_size(960, 1280, 640), (640, 853));
        // Never upscaled.
        assert_eq!(short_edge_size(300, 200, 640), (300, 200));
        // A very wide picture keeps its long edge within 4× the edge.
        assert_eq!(short_edge_size(4000, 500, 160), (640, 80));
    }

    #[test]
    fn small_and_medium_come_from_the_large_picture() {
        let (small, medium) = derive(&jpeg(1280, 960)).unwrap();
        let s = image::load_from_memory(&small).unwrap();
        let m = image::load_from_memory(&medium).unwrap();
        assert_eq!((s.width(), s.height()), (213, 160));
        assert_eq!((m.width(), m.height()), (853, 640));
        assert!(small.len() <= SMALL_MAX_BYTES && medium.len() <= MEDIUM_MAX_BYTES);
        assert!(derive(b"not a picture").is_none());
    }
}
