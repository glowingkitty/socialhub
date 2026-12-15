//! Operator-reviewed photographs. Uploaded bytes are kept in the object store;
//! only the provenance and the reference live in the catalog.
use crate::{
    error::{ApiError, Result},
    security::{hash, opaque_id},
    AppState,
};
use anyhow::{ensure, Context};
use axum::{
    extract::{Path, State},
    http::header,
    response::IntoResponse,
    routing::get,
    Router,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::Deserialize;

pub const MAX_IMPORT_BYTES: u64 = 12 * 1024 * 1024;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Photo {
    id: String,
    space_id: String,
    source_url: String,
    author: String,
    licence: String,
    licence_url: Option<String>,
    attribution: String,
    #[serde(default)]
    position: i32,
    data: String,
}

fn public_https(value: &str) -> Option<url::Url> {
    url::Url::parse(value).ok().filter(|url| {
        value.len() <= 2_000
            && url.scheme() == "https"
            && url.host_str().is_some()
            && url.username().is_empty()
            && url.password().is_none()
    })
}

fn bounded(value: &str, max: usize) -> bool {
    !value.trim().is_empty() && value.chars().count() <= max && !value.chars().any(char::is_control)
}

fn licence_valid(photo: &Photo, source: &url::Url) -> bool {
    match photo.licence.as_str() {
        "CC0-1.0" => {
            photo.licence_url.as_deref()
                == Some("https://creativecommons.org/publicdomain/zero/1.0/")
        }
        "CC-BY-2.0" | "CC-BY-2.5" | "CC-BY-3.0" | "CC-BY-4.0" | "CC-BY-SA-2.0" | "CC-BY-SA-2.5"
        | "CC-BY-SA-3.0" | "CC-BY-SA-4.0" => {
            let (kind, version) = photo.licence[3..]
                .rsplit_once('-')
                .expect("allowed licence");
            let expected = format!(
                "https://creativecommons.org/licenses/{}/{version}/",
                kind.to_ascii_lowercase()
            );
            photo.licence_url.as_deref() == Some(expected.as_str())
        }
        // The source is the permission or ownership record reviewed by the operator.
        "SocialHub original" | "Used with permission" => {
            source.host_str() != Some("commons.wikimedia.org")
                && photo
                    .licence_url
                    .as_deref()
                    .is_none_or(|url| public_https(url).is_some())
        }
        _ => false,
    }
}

pub async fn import(state: &AppState, input: &[u8]) -> anyhow::Result<()> {
    ensure!(
        input.len() as u64 <= MAX_IMPORT_BYTES,
        "photo import is too large"
    );
    let photo: Photo = serde_json::from_slice(input)?;
    opaque_id(&photo.id).map_err(|_| anyhow::anyhow!("invalid photo ID"))?;
    opaque_id(&photo.space_id).map_err(|_| anyhow::anyhow!("invalid space ID"))?;
    let source = public_https(&photo.source_url).context("invalid photo source")?;
    ensure!(
        bounded(&photo.author, 300)
            && bounded(&photo.attribution, 1000)
            && licence_valid(&photo, &source)
            && (0..1000).contains(&photo.position),
        "invalid photo attribution or licence"
    );
    let data = STANDARD.decode(&photo.data)?;
    ensure!(
        !data.is_empty() && data.len() <= 8 * 1024 * 1024,
        "invalid photo size"
    );
    let reader = image::ImageReader::new(std::io::Cursor::new(&data)).with_guessed_format()?;
    let mime = match reader.format() {
        Some(image::ImageFormat::Jpeg) => "image/jpeg",
        Some(image::ImageFormat::Png) => "image/png",
        Some(image::ImageFormat::WebP) => "image/webp",
        _ => anyhow::bail!("photo must be JPEG, PNG or WebP"),
    };
    let (width, height) = reader.into_dimensions()?;
    ensure!(
        width > 0 && height > 0 && u64::from(width) * u64::from(height) <= 32_000_000,
        "invalid photo dimensions"
    );
    let key = format!("catalog/spaces/{}/{}", photo.id, hash(&data));
    let mut tx = state.pool.begin().await?;
    ensure!(
        sqlx::query_scalar::<_, String>("SELECT id FROM spaces WHERE id=$1 FOR KEY SHARE")
            .bind(&photo.space_id)
            .fetch_optional(&mut *tx)
            .await?
            .is_some(),
        "unknown space"
    );
    // Make same-source imports idempotent and preserve operator hides on repetition.
    let inserted = sqlx::query(
        "INSERT INTO space_photos
        (id,space_id,object_key,mime,source_url,author,licence,licence_url,attribution,position)
        VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) ON CONFLICT (space_id,source_url) DO NOTHING",
    )
    .bind(&photo.id)
    .bind(&photo.space_id)
    .bind(&key)
    .bind(mime)
    .bind(&photo.source_url)
    .bind(&photo.author)
    .bind(&photo.licence)
    .bind(&photo.licence_url)
    .bind(&photo.attribution)
    .bind(photo.position)
    .execute(&mut *tx)
    .await?;
    if inserted.rows_affected() > 0 {
        state
            .objects
            .put(&key, &data)
            .await
            .map_err(|error| anyhow::anyhow!(error.detail))?;
    }
    tx.commit().await?;
    Ok(())
}

pub fn router() -> Router<AppState> {
    Router::new().route("/public/space-photos/{id}", get(photo))
}

async fn photo(State(state): State<AppState>, Path(id): Path<String>) -> Result<impl IntoResponse> {
    opaque_id(&id)?;
    let (key, mime): (String, String) = sqlx::query_as(
        "SELECT p.object_key,p.mime FROM space_photos p JOIN spaces s ON s.id=p.space_id
         WHERE p.id=$1 AND p.hidden_at IS NULL AND s.hidden_at IS NULL",
    )
    .bind(id)
    .fetch_optional(&state.pool)
    .await?
    .ok_or_else(ApiError::unavailable)?;
    let body = state.objects.get(&key).await?;
    Ok((
        [
            (header::CONTENT_TYPE, mime),
            (header::CACHE_CONTROL, "public, max-age=60".into()),
        ],
        body,
    ))
}
