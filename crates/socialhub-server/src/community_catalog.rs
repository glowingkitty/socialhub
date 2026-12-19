//! Operator-imported community listings. Source pages are linked without requesting them.
use crate::{error::Result, gatherings, security::opaque_id};
use anyhow::{ensure, Context};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sqlx::{PgConnection, PgPool};
use std::collections::HashSet;

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Source {
    name: String,
    url: String,
}

impl Source {
    fn validate(&self) -> anyhow::Result<()> {
        ensure!(bounded(&self.name, 120), "invalid source name");
        ensure!(
            gatherings::valid_url(&json!(self.url)),
            "invalid source URL"
        );
        let url = url::Url::parse(&self.url)?;
        ensure!(
            url.host_str().is_some() && url.username().is_empty() && url.password().is_none(),
            "invalid source URL"
        );
        Ok(())
    }
}

/// A source that contributed facts to a listing, shown as attribution with its licence.
#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Contribution {
    name: String,
    url: String,
    licence: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Event {
    id: String,
    source: Source,
    item: Value,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Space {
    id: String,
    source: Source,
    title: String,
    category: String,
    description: String,
    address: String,
    city: String,
    lat_e6: i64,
    lon_e6: i64,
    /// The primary source's licence ("ODbL-1.0", "CC0-1.0", "operator-published facts").
    #[serde(default)]
    licence: Option<String>,
    /// Every contributing source, the primary one included.
    #[serde(default)]
    sources: Vec<Contribution>,
    #[serde(default)]
    website: Option<String>,
    /// ISO 3166-1 alpha-2.
    #[serde(default)]
    country: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Catalog {
    spaces: Vec<Space>,
    events: Vec<Event>,
    /// The manifest holds every community space: listings missing from it (closed places) are
    /// removed, with their saves.
    #[serde(default)]
    complete_spaces: bool,
}

fn https_url(url: &str) -> bool {
    url.len() <= 2000
        && url::Url::parse(url).is_ok_and(|u| {
            u.scheme() == "https"
                && u.host_str().is_some()
                && u.username().is_empty()
                && u.password().is_none()
        })
}

fn bounded(text: &str, max: usize) -> bool {
    !text.trim().is_empty() && text.chars().count() <= max && !text.chars().any(char::is_control)
}

/// A separate ID space from the version 4 UUIDs accepted for account events.
pub fn is_event_id(id: &str) -> bool {
    uuid::Uuid::parse_str(id)
        .is_ok_and(|value| value.get_version_num() == 5 && value.to_string() == id)
}

/// Upsert a reviewed manifest atomically. An operator can repeat an import without changing
/// listing IDs or losing readers' saved spaces. Conflicts with account content abort the batch.
pub async fn import(pool: &PgPool, input: &[u8]) -> anyhow::Result<(usize, usize)> {
    let catalog: Catalog = serde_json::from_slice(input).context("invalid community catalog")?;
    let mut ids = HashSet::new();
    let mut tx = pool.begin().await?;
    for space in &catalog.spaces {
        ensure!(
            opaque_id(&space.id).is_ok() && ids.insert(&space.id),
            "invalid or duplicate ID {}",
            space.id
        );
        space
            .source
            .validate()
            .with_context(|| space.title.clone())?;
        ensure!(
            bounded(&space.title, 200)
                && bounded(&space.category, 80)
                && bounded(&space.description, 4000)
                && bounded(&space.address, 300)
                && bounded(&space.city, 120)
                && (-90_000_000..=90_000_000).contains(&space.lat_e6)
                && (-180_000_000..=180_000_000).contains(&space.lon_e6),
            "invalid space {}",
            space.title
        );
        ensure!(
            space.licence.as_deref().is_none_or(|l| bounded(l, 80))
                && space.website.as_deref().is_none_or(https_url)
                && space
                    .country
                    .as_deref()
                    .is_none_or(|c| c.len() == 2 && c.chars().all(|x| x.is_ascii_uppercase()))
                && space.sources.len() <= 8
                && space
                    .sources
                    .iter()
                    .all(|c| bounded(&c.name, 120) && bounded(&c.licence, 80) && https_url(&c.url)),
            "invalid space sources {}",
            space.title
        );
        let saved = sqlx::query("INSERT INTO spaces (id,title,category,description,address,city,lat_e6,lon_e6,source_name,source_url,
                source_licence,sources,website,country)
            VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14) ON CONFLICT (id) DO UPDATE SET
            title=excluded.title,category=excluded.category,description=excluded.description,address=excluded.address,
            city=excluded.city,lat_e6=excluded.lat_e6,lon_e6=excluded.lon_e6,source_name=excluded.source_name,source_url=excluded.source_url,
            source_licence=excluded.source_licence,sources=excluded.sources,website=excluded.website,country=excluded.country
            WHERE spaces.owner_id IS NULL")
            .bind(&space.id).bind(&space.title).bind(&space.category).bind(&space.description)
            .bind(&space.address).bind(&space.city).bind(space.lat_e6).bind(space.lon_e6)
            .bind(&space.source.name).bind(&space.source.url).bind(&space.licence)
            .bind(serde_json::to_value(&space.sources)?).bind(&space.website).bind(&space.country)
            .execute(&mut *tx).await?;
        ensure!(
            saved.rows_affected() == 1,
            "space ID belongs to an account: {}",
            space.id
        );
    }
    for event in &catalog.events {
        ensure!(
            is_event_id(&event.id) && ids.insert(&event.id),
            "invalid or duplicate ID {}",
            event.id
        );
        event.source.validate().with_context(|| event.id.clone())?;
        ensure!(
            event.item.get("media").is_none() && event.item.get("external").is_none(),
            "use only the listing source for URLs and no media: {}",
            event.id
        );
        gatherings::valid_public_at("event", &event.item, &[], None)
            .map_err(|error| anyhow::anyhow!("event {}: {}", event.id, error.detail))?;
        let when = gatherings::event_when(&event.item, None)
            .map_err(|error| anyhow::anyhow!("event {}: {}", event.id, error.detail))?;
        let interests = gatherings::interests(&event.item)
            .map_err(|error| anyhow::anyhow!("event {}: {}", event.id, error.detail))?;
        sqlx::query("INSERT INTO community_events (id,source_name,source_url,starts_at,ends_at,interests,payload)
            VALUES ($1,$2,$3,$4,$5,$6,$7) ON CONFLICT (id) DO UPDATE SET
            source_name=excluded.source_name,source_url=excluded.source_url,starts_at=excluded.starts_at,
            ends_at=excluded.ends_at,interests=excluded.interests,payload=excluded.payload")
            .bind(&event.id).bind(&event.source.name).bind(&event.source.url)
            .bind(when.starts_at).bind(when.ends_at).bind(interests).bind(&event.item).execute(&mut *tx).await?;
    }
    if catalog.complete_spaces {
        let keep = catalog
            .spaces
            .iter()
            .map(|s| s.id.clone())
            .collect::<Vec<_>>();
        sqlx::query(
            "DELETE FROM spaces WHERE owner_id IS NULL AND kind='community' AND NOT (id = ANY($1))",
        )
        .bind(&keep)
        .execute(&mut *tx)
        .await?;
    }
    sqlx::query("SELECT refresh_event_spaces()")
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok((catalog.spaces.len(), catalog.events.len()))
}

fn event_view(
    (id, name, url, mut item, space_id, photos): (
        String,
        String,
        String,
        Value,
        Option<String>,
        Value,
    ),
) -> Value {
    item["external"] = json!({"url": url}); // Shared calendar export includes the organizer URL.
    json!({"id": id, "kind": "event", "visibility": "public", "body_access": "available", "item": item,
        "listing_source": {"name": name, "url": url}, "space_id":space_id, "space_photos":photos})
}

pub(crate) async fn events(
    c: &mut PgConnection,
    limit: i64,
    tags: Option<&[String]>,
    space: Option<&str>,
) -> Result<Vec<Value>> {
    let rows = sqlx::query_as("SELECT id,source_name,source_url,payload,space_id,space_photo_list(space_id,1) FROM community_events
        WHERE hidden_at IS NULL AND parent_id IS NULL AND scheduled AND moderation_state='allowed' AND ends_at>now() AND ($2::text[] IS NULL OR interests && $2) AND ($3::text IS NULL OR (space_id=$3 AND EXISTS (SELECT 1 FROM spaces WHERE id=$3 AND hidden_at IS NULL))) ORDER BY starts_at,id LIMIT $1")
        .bind(limit).bind(tags).bind(space).fetch_all(&mut *c).await?;
    let mut views: Vec<Value> = rows.into_iter().map(event_view).collect();
    crate::conference_feeds::decorate(c, &mut views).await?;
    Ok(views)
}

pub(crate) async fn event(c: &mut PgConnection, id: &str) -> Result<Option<Value>> {
    if let Some(view) = crate::conference_feeds::event(c, id).await? {
        return Ok(Some(view));
    }
    let row = sqlx::query_as(
        "SELECT id,source_name,source_url,payload,space_id,space_photo_list(space_id,1) FROM community_events WHERE id=$1 AND hidden_at IS NULL",
    )
    .bind(id)
    .fetch_optional(&mut *c)
    .await?;
    let Some(row) = row else { return Ok(None) };
    let mut views = vec![event_view(row)];
    crate::conference_feeds::decorate(c, &mut views).await?;
    Ok(views.pop())
}
