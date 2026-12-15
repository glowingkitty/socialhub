//! Single-tile card snapshots. Only already-public map locations are eligible for rendering.
use crate::{
    community_catalog,
    error::{ApiError, Result},
    security::opaque_id,
    AppState,
};
use axum::{
    extract::{Path, State},
    http::header,
    response::IntoResponse,
    routing::get,
    Router,
};
use serde::Deserialize;
use std::{sync::OnceLock, time::Duration};
use tokio::sync::Semaphore;

const TILE_BYTES: usize = 512 * 1024;
static COLD_REQUESTS: Semaphore = Semaphore::const_new(4);
static TILE_CLIENT: OnceLock<reqwest::Client> = OnceLock::new();

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Kind {
    Event,
    Space,
}

pub(crate) fn router() -> Router<AppState> {
    Router::new().route("/public/map-images/{kind}/{id}", get(map_image))
}

/// Return the location the public catalog may show. The hidden-address branch can only read
/// the persisted randomized area columns. The exact address table column is never selected.
async fn point(s: &AppState, kind: Kind, id: &str) -> Result<(i64, i64, bool)> {
    let point = match kind {
        Kind::Space => {
            sqlx::query_as(
                "SELECT lat_e6, lon_e6, false FROM spaces WHERE id=$1 AND hidden_at IS NULL",
            )
            .bind(id)
            .fetch_optional(&s.pool)
            .await?
        }
        Kind::Event if community_catalog::is_event_id(id) => {
            sqlx::query_as(
                "SELECT (payload->'place'->>'lat_e6')::bigint,
                        (payload->'place'->>'lon_e6')::bigint, false
                 FROM community_events WHERE id=$1 AND hidden_at IS NULL
                   AND payload->'place'->>'visibility' IS DISTINCT FROM 'attendees'",
            )
            .bind(id)
            .fetch_optional(&s.pool)
            .await?
        }
        Kind::Event => {
            sqlx::query_as(
                "SELECT
                    CASE WHEN p.payload->'place'->>'visibility' = 'attendees'
                         THEN e.area_lat_e6 ELSE i.lat_e6 END::bigint,
                    CASE WHEN p.payload->'place'->>'visibility' = 'attendees'
                         THEN e.area_lon_e6 ELSE i.lon_e6 END::bigint,
                    COALESCE(p.payload->'place'->>'visibility' = 'attendees', false)
                 FROM posts p
                 JOIN event_index i ON i.post_id=p.id
                 JOIN accounts a ON a.id=p.author_id
                 LEFT JOIN event_settings e ON e.post_id=p.id
                 WHERE p.id=$1 AND p.kind='event' AND p.parent_id IS NULL
                   AND p.visibility='public' AND p.status='published'
                   AND a.username IS NOT NULL AND NOT a.synthetic",
            )
            .bind(id)
            .fetch_optional(&s.pool)
            .await?
        }
    };
    match point {
        Some((Some(lat), Some(lon), approximate)) => Ok((lat, lon, approximate)),
        _ => Err(ApiError::unavailable()),
    }
}

/// A broad neighborhood for a public venue, and a wider area for a hidden venue.
fn tile(lat_e6: i64, lon_e6: i64, approximate: bool) -> (u32, u32, u32) {
    let zoom = if approximate { 12 } else { 14 };
    let count = 1 << zoom;
    let lat = (lat_e6 as f64 / 1e6)
        .clamp(-85.051_129, 85.051_129)
        .to_radians();
    let x = ((lon_e6 as f64 / 1e6 + 180.0) / 360.0 * f64::from(count)) as u32;
    let y = ((1.0 - lat.tan().asinh() / std::f64::consts::PI) / 2.0 * f64::from(count)) as u32;
    (zoom, x.min(count - 1), y.min(count - 1))
}

async fn download(s: &AppState, zoom: u32, x: u32, y: u32) -> Result<Vec<u8>> {
    let unavailable = || ApiError::new(503, "map_image_unavailable");
    let client = TILE_CLIENT.get_or_init(|| {
        reqwest::Client::builder()
            .user_agent("SocialHub catalog map images (+https://github.com/glowingkitty/socialhub)")
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(5))
            .build()
            .expect("catalog tile client")
    });
    let base = std::env::var("SOCIALHUB_MAP_TILE_BASE_URL")
        .unwrap_or_else(|_| "https://tile.openstreetmap.org".into());
    let mut request = client.get(format!("{}/{zoom}/{x}/{y}.png", base.trim_end_matches('/')));
    // Identify the application origin without sending the reader's URL, cookies or headers.
    if let Some(origin) = s.settings.cors_origins.first() {
        request = request.header(header::REFERER, origin);
    }
    let mut response = request.send().await.map_err(|_| unavailable())?;
    if !response.status().is_success()
        || response
            .content_length()
            .is_some_and(|len| len > TILE_BYTES as u64)
        || response
            .headers()
            .get(header::CONTENT_TYPE)
            .and_then(|v| v.to_str().ok())
            != Some("image/png")
    {
        return Err(unavailable());
    }
    let mut png = Vec::new();
    while let Some(chunk) = response.chunk().await.map_err(|_| unavailable())? {
        if png.len() + chunk.len() > TILE_BYTES {
            return Err(unavailable());
        }
        png.extend_from_slice(&chunk);
    }
    // Require a valid tile at the expected raster size. The header check bounds decoded size.
    if image::ImageReader::with_format(std::io::Cursor::new(&png), image::ImageFormat::Png)
        .into_dimensions()
        .ok()
        != Some((256, 256))
    {
        return Err(unavailable());
    }
    // Render a fresh image from the tile pixels. No provider metadata reaches the card.
    tokio::task::spawn_blocking(move || {
        let tile = image::load_from_memory_with_format(&png, image::ImageFormat::Png)?;
        let mut snapshot = std::io::Cursor::new(Vec::new());
        tile.write_to(&mut snapshot, image::ImageFormat::Png)?;
        Ok::<_, image::ImageError>(snapshot.into_inner())
    })
    .await
    .map_err(|_| unavailable())?
    .map_err(|_| unavailable())
}

async fn cached(s: &AppState, zoom: u32, x: u32, y: u32) -> Result<Vec<u8>> {
    let key = (i64::from(zoom) << 32) | (i64::from(x) << 16) | i64::from(y);
    let select = "SELECT png FROM catalog_map_images WHERE tile_key=$1";
    if let Some(png) = sqlx::query_scalar(select)
        .bind(key)
        .fetch_optional(&s.pool)
        .await?
    {
        return Ok(png);
    }

    // Keep cold external work below the database pool size. Locking by key also deduplicates
    // concurrent requests on different server processes, and rolls back on timeout or failure.
    let _slot = tokio::time::timeout(Duration::from_secs(15), COLD_REQUESTS.acquire())
        .await
        .map_err(|_| ApiError::new(503, "map_image_busy"))?
        .map_err(|_| ApiError::new(503, "map_image_busy"))?;
    let mut tx = s.pool.begin().await?;
    sqlx::query("SELECT pg_advisory_xact_lock(45164, $1)")
        .bind(((zoom << 28) | (x << 14) | y) as i32)
        .execute(&mut *tx)
        .await?;
    if let Some(png) = sqlx::query_scalar(select)
        .bind(key)
        .fetch_optional(&mut *tx)
        .await?
    {
        return Ok(png);
    }
    let png = download(s, zoom, x, y).await?;
    sqlx::query("INSERT INTO catalog_map_images (tile_key, png) VALUES ($1, $2)")
        .bind(key)
        .bind(&png)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(png)
}

async fn map_image(
    State(s): State<AppState>,
    Path((kind, id)): Path<(Kind, String)>,
) -> Result<impl IntoResponse> {
    if !matches!(kind, Kind::Event) || !community_catalog::is_event_id(&id) {
        opaque_id(&id)?;
    }
    let location = point(&s, kind, &id).await?;
    let (zoom, x, y) = tile(location.0, location.1, location.2);
    let png = cached(&s, zoom, x, y).await?;
    // A cold render can take several seconds. Recheck before returning it if the venue was
    // edited, the event was taken down, or the address was restricted while rendering.
    if point(&s, kind, &id).await? != location {
        return Err(ApiError::unavailable());
    }
    // The global no-store header keeps clients from reusing an image after a listing's
    // location or visibility changes. Future requests recheck the listing before cache access.
    Ok(([(header::CONTENT_TYPE, "image/png")], png))
}

#[cfg(test)]
mod tests {
    use super::tile;

    #[test]
    fn tile_uses_wide_view_for_hidden_locations_and_clamps_edges() {
        assert_eq!(tile(0, 0, false), (14, 8192, 8192));
        assert_eq!(tile(0, 0, true), (12, 2048, 2048));
        assert_eq!(tile(90_000_000, 180_000_000, true), (12, 4095, 0));
        assert_eq!(tile(-90_000_000, -180_000_000, true), (12, 0, 4095));
    }
}
