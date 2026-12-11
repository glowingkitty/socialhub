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
//! (`socialhub-client-core/src/profile_image_backfill.rs`); `crate::verification::picture_replaced` keeps
//! a profile verification when that re-registration carries the same large picture.
use crate::{error::Result, state::AppState};
use image::{imageops::FilterType, DynamicImage};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::sync::Mutex;

/// Short edge of the small and medium sizes, and how far a very wide or tall picture's long edge
/// may reach (times the edge), as on the devices.
pub const SMALL_EDGE: u32 = 160;
pub const MEDIUM_EDGE: u32 = 1024;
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

/// Short edge in pixels of an encoded picture, read from its header only.
pub fn short_edge(bytes: &[u8]) -> Option<u32> {
    crate::image_limits::dimensions(bytes).map(|(w, h)| w.min(h))
}

/// The medium's short edge when it is at the current size (≈1024 px, or the large one's short
/// edge when that is smaller), else `None`: such a picture is backfilled.
pub fn current_medium_edge(medium: &[u8], large: &[u8]) -> Option<u32> {
    let (m, l) = (short_edge(medium)?, short_edge(large)?);
    (m >= l.min(MEDIUM_EDGE)).then_some(m)
}

/// Small and medium derived from a stored large picture.
pub fn derive(large: &[u8]) -> Option<(Vec<u8>, Vec<u8>)> {
    let img = crate::image_limits::decode(large)?;
    Some((
        encode(&img, SMALL_EDGE, SMALL_MAX_BYTES)?,
        encode(&img, MEDIUM_EDGE, MEDIUM_MAX_BYTES)?,
    ))
}

/// One worker pass: backfill up to `batch` public pictures whose medium is not measured yet
/// (two sizes, or saved while medium was ≈640 px).
/// Returns `{"backfilled": n, "failed": n}`.
pub async fn run(s: &AppState, batch: i64) -> Result<Value> {
    let after = CURSOR.lock().map(|c| c.clone()).unwrap_or_default();
    let rows: Vec<(String, String, Vec<String>)> = sqlx::query_as(
        "SELECT account_id, check_id, objects FROM profile_images
         WHERE kind='public' AND medium_edge IS NULL AND account_id > $1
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
                eprintln!(
                    "profile image backfill: {account}: public picture has the current sizes"
                );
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
    if objects.len() == 3 {
        return upgrade_medium(s, account, check, objects).await;
    }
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
        "UPDATE profile_images SET objects=$4, version=version+1, updated_at=$5, medium_edge=$7
         WHERE account_id=$1 AND kind='public' AND check_id=$2 AND objects=ARRAY[$3::text,$6::text]",
    )
    .bind(account)
    .bind(check)
    .bind(thumb)
    .bind(keys.to_vec())
    .bind(s.now())
    .bind(&keys[2])
    .bind(short_edge(&medium).map(|e| e as i32))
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

/// A three-size picture saved while medium was ≈640 px: a new medium from its large one (only
/// when the large one is bigger), the check keeps its outcome with the new medium's hash, and the
/// medium's edge is recorded either way so it isn't looked at again.
async fn upgrade_medium(
    s: &AppState,
    account: &str,
    check: &str,
    objects: &[String],
) -> std::result::Result<bool, String> {
    let read = |e: crate::error::ApiError| format!("reading a size failed: {}", e.detail);
    let db = |e: sqlx::Error| format!("database: {e}");
    let large = s.objects.get(&objects[2]).await.map_err(read)?;
    let old = s.objects.get(&objects[1]).await.map_err(read)?;
    let large_edge = short_edge(&large).ok_or("the large picture can't be read")?;
    let old_edge = short_edge(&old).ok_or("the medium picture can't be read")?;
    let guard =
        "account_id=$1 AND kind='public' AND check_id=$2 AND objects=$3 AND medium_edge IS NULL";
    if old_edge >= large_edge.min(MEDIUM_EDGE) {
        sqlx::query(&format!(
            "UPDATE profile_images SET medium_edge=$4 WHERE {guard}"
        ))
        .bind(account)
        .bind(check)
        .bind(objects)
        .bind(old_edge as i32)
        .execute(&s.pool)
        .await
        .map_err(db)?;
        return Ok(false);
    }
    let img = crate::image_limits::decode(&large).ok_or("the large picture can't be decoded")?;
    let medium =
        encode(&img, MEDIUM_EDGE, MEDIUM_MAX_BYTES).ok_or("the medium can't be encoded")?;
    let edge = short_edge(&medium).ok_or("the new medium can't be read")?;
    // Still the same picture? (a new upload meanwhile owns the objects).
    let same: Option<i64> =
        sqlx::query_scalar(&format!("SELECT version FROM profile_images WHERE {guard}"))
            .bind(account)
            .bind(check)
            .bind(objects)
            .fetch_optional(&s.pool)
            .await
            .map_err(db)?;
    if same.is_none() {
        return Ok(false);
    }
    s.objects
        .put(&objects[1], &medium)
        .await
        .map_err(|e| format!("storing the medium failed: {}", e.detail))?;
    let mut tx = s.pool.begin().await.map_err(db)?;
    let done = sqlx::query(&format!(
        "UPDATE profile_images SET medium_edge=$4, version=version+1, updated_at=$5 WHERE {guard}"
    ))
    .bind(account)
    .bind(check)
    .bind(objects)
    .bind(edge as i32)
    .bind(s.now())
    .execute(&mut *tx)
    .await
    .map_err(db)?;
    if done.rows_affected() == 0 {
        return Ok(false);
    }
    sqlx::query("UPDATE image_checks SET sha256s[2]=$2 WHERE id=$1 AND kind='public'")
        .bind(check)
        .bind(sha(&medium))
        .execute(&mut *tx)
        .await
        .map_err(db)?;
    tx.commit().await.map_err(db)?;
    Ok(true)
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
        assert_eq!(short_edge_size(1536, 2048, MEDIUM_EDGE), (1024, 1365));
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
        assert_eq!((m.width(), m.height()), (1280, 960), "never upscaled");
        assert_eq!(short_edge(&medium), Some(960));
        assert!(small.len() <= SMALL_MAX_BYTES && medium.len() <= MEDIUM_MAX_BYTES);
        assert!(derive(b"not a picture").is_none());
    }
}
