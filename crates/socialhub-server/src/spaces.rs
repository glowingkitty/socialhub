//! Post likes and Spaces.
//!
//! Likes: only a reader who may open a post's body can like it or see its like count, so likes
//! never reveal that a private post exists. Counts are fetched in one batch per feed page.
//! Spaces are public places (makerspaces, gardens, cafés) like public events: plaintext on the
//! server, created by paid/validated accounts, saved per account.
use crate::{
    api::{ApiJson, ApiQuery as Query},
    error::{ApiError, Result},
    security::{current, current_device, opaque_id},
    social::{body, fetch_post, published},
    state::{paid, AppState},
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, patch, post},
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::Row;
use std::collections::HashMap;

const MAX_LIKE_IDS: usize = 100;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/posts/likes", get(likes))
        .route("/posts/{id}/like", post(like).delete(unlike))
        .route("/spaces", post(space_create).get(spaces))
        .route("/spaces/{id}", patch(space_update))
        .route("/public/spaces", get(public_spaces))
        .route("/public/spaces/{id}/communities", get(space_communities))
        .route("/spaces/{id}/save", post(save).delete(unsave))
}

/// The publicly listed communities at a place. This catalog response has no membership data.
async fn space_communities(
    State(s): State<AppState>,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    opaque_id(&id)?;
    let rows: Option<Value> = sqlx::query_scalar(
        "SELECT COALESCE(jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title, 'description', c.description, 'official', l.official)
             ORDER BY lower(c.title), c.id) FILTER (WHERE c.id IS NOT NULL), '[]'::jsonb)
         FROM spaces s LEFT JOIN community_spaces l ON l.space_id=s.id AND l.approved
         LEFT JOIN communities c ON c.id=l.community_id WHERE s.id=$1 AND s.hidden_at IS NULL GROUP BY s.id",
    )
    .bind(id)
    .fetch_optional(&s.pool)
    .await?;
    Ok(Json(
        json!({"communities":rows.ok_or_else(ApiError::unavailable)?}),
    ))
}

/// The post's author if `reader` may open its body; otherwise "unavailable" (never
/// "forbidden").
async fn readable(s: &AppState, id: &str, reader: &str) -> Result<String> {
    opaque_id(id)?;
    let mut c = s.pool.acquire().await?;
    match fetch_post(&mut c, id).await? {
        Some(p) if published(&p) && body(&mut c, &p, reader).await? => Ok(p.author_id),
        _ => Err(ApiError::unavailable()),
    }
}

/// The optional body of a like: the liker's preview sealed to each of the author's devices
/// (docs/specs/push-notifications.md).
#[derive(Deserialize, Default)]
#[serde(deny_unknown_fields)]
struct LikeWrite {
    #[serde(default)]
    previews: Option<crate::notifications::Previews>,
}

async fn like(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    raw: axum::body::Bytes,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let d: LikeWrite = if raw.iter().all(u8::is_ascii_whitespace) {
        LikeWrite::default()
    } else {
        serde_json::from_slice(&raw).map_err(|_| ApiError::invalid("invalid_request"))?
    };
    crate::notifications::check_previews(d.previews.as_ref())?;
    let author = readable(&s, &id, &a.id).await?;
    let added = sqlx::query(
        "INSERT INTO post_likes(post_id,account_id)VALUES($1,$2)ON CONFLICT DO NOTHING",
    )
    .bind(&id)
    .bind(&a.id)
    .execute(&s.pool)
    .await?
    .rows_affected()
        == 1;
    if added {
        crate::notifications::like(&s, &id, &author, &a.id, d.previews.unwrap_or_default());
    }
    Ok(Json(json!({"liked":true})))
}

async fn unlike(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    sqlx::query("DELETE FROM post_likes WHERE post_id=$1 AND account_id=$2")
        .bind(&id)
        .bind(&a.id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"liked":false})))
}

#[derive(Deserialize)]
struct LikeQuery {
    ids: String,
}

/// `{likes: {post_id: {count, liked}}}` for the readable posts among `ids` (comma-separated).
async fn likes(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<LikeQuery>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let ids: Vec<&str> = q.ids.split(',').filter(|i| !i.is_empty()).collect();
    if ids.is_empty() || ids.len() > MAX_LIKE_IDS {
        return Err(ApiError::invalid("invalid_ids"));
    }
    for id in &ids {
        opaque_id(id)?;
    }
    // One query; the visibility rule is the feed's (own, public, or a current audience grant).
    let rows = sqlx::query("SELECT p.id, (SELECT count(*) FROM post_likes l WHERE l.post_id=p.id) AS n, EXISTS(SELECT 1 FROM post_likes l WHERE l.post_id=p.id AND l.account_id=$2) AS mine FROM posts p WHERE p.id=ANY($1) AND p.status IN('published','development_fixture') AND (p.author_id=$2 OR p.visibility='public' OR p.epoch_id IN(SELECT e.id FROM audience_epochs e JOIN audience_grants g ON g.epoch_id=e.id JOIN connections c ON c.owner_id=e.owner_id AND c.peer_id=$2 WHERE g.recipient_id=$2 AND c.active AND((e.kind='met' AND e.version>=c.min_met_version)OR(e.kind='close' AND c.close AND e.version>=c.min_close_version))))")
        .bind(&ids)
        .bind(&a.id)
        .fetch_all(&s.pool)
        .await?;
    let out: HashMap<String, Value> = rows
        .iter()
        .map(|r| {
            (
                r.get::<String, _>("id"),
                json!({"count":r.get::<i64,_>("n"),"liked":r.get::<bool,_>("mine")}),
            )
        })
        .collect();
    Ok(Json(json!({ "likes": out })))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SpaceCreate {
    #[serde(default)]
    id: String,
    title: String,
    #[serde(default)]
    category: String,
    #[serde(default)]
    description: String,
    address: Option<String>,
    hours: Option<String>,
    city: Option<String>,
    lat_e6: Option<i64>,
    lon_e6: Option<i64>,
    #[serde(default)]
    meeting_places: Vec<MeetingPlaceInput>,
    #[serde(default)]
    save_to_account: bool,
    /// Curated interest ids (docs/specs/interests.md), at most five.
    #[serde(default)]
    interests: Vec<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct MeetingPlaceInput {
    address: String,
    city: Option<String>,
}

fn short(v: &Option<String>, max: usize) -> bool {
    v.as_ref().is_none_or(|v| v.chars().count() <= max)
}

async fn space_create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<SpaceCreate>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    paid(&s.settings, &a)?;
    opaque_id(&d.id)?;
    validate_space(&d)?;
    let mut tx = s.pool.begin().await?;
    let created = sqlx::query("INSERT INTO spaces(id,owner_id,title,category,description,address,hours,city,lat_e6,lon_e6,interests)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)ON CONFLICT(id) DO NOTHING")
        .bind(&d.id)
        .bind(&a.id)
        .bind(d.title.trim())
        .bind(&d.category)
        .bind(&d.description)
        .bind(&d.address)
        .bind(&d.hours)
        .bind(&d.city)
        .bind(d.lat_e6)
        .bind(d.lon_e6)
        .bind(&d.interests)
        .execute(&mut *tx)
        .await?;
    if created.rows_affected() != 0 {
        if d.save_to_account {
            sqlx::query("INSERT INTO space_saves(space_id,account_id) VALUES($1,$2)")
                .bind(&d.id)
                .bind(&a.id)
                .execute(&mut *tx)
                .await?;
        }
        for place in &d.meeting_places {
            let city = place.city.as_ref().or(d.city.as_ref());
            sqlx::query(
                "INSERT INTO community_meeting_places(community_id,place_key,address,city)
                         VALUES($1,community_place_key($2,$3),$2,$3) ON CONFLICT DO NOTHING",
            )
            .bind(&d.id)
            .bind(place.address.trim())
            .bind(city)
            .execute(&mut *tx)
            .await?;
        }
    }
    let space = owned_space(&mut tx, &a.id, &d.id).await?;
    tx.commit().await?;
    Ok(Json(json!({"id":d.id,"space":space})))
}

fn validate_space(d: &SpaceCreate) -> Result<()> {
    let coords_ok = match (d.lat_e6, d.lon_e6) {
        (None, None) => true,
        (Some(la), Some(lo)) => {
            (-90_000_000..=90_000_000).contains(&la) && (-180_000_000..=180_000_000).contains(&lo)
        }
        _ => false,
    };
    if d.title.trim().is_empty()
        || d.title.chars().count() > 200
        || d.category.chars().count() > 80
        || d.description.chars().count() > 4000
        || !short(&d.address, 300)
        || !short(&d.hours, 200)
        || !short(&d.city, 120)
        || !coords_ok
        || d.meeting_places.len() > 9
        || d.meeting_places.iter().any(|place| {
            place.address.trim().is_empty()
                || place.address.chars().count() > 300
                || !short(&place.city, 120)
        })
    {
        return Err(ApiError::invalid("invalid_request"));
    }
    crate::interests::valid_place_ids(&d.interests)
}

async fn space_update(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(mut d): ApiJson<SpaceCreate>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    if !d.id.is_empty() || !d.meeting_places.is_empty() {
        return Err(ApiError::invalid("invalid_request"));
    }
    validate_space(&d)?;
    d.id = id;
    let mut tx = s.pool.begin().await?;
    let updated = sqlx::query("UPDATE spaces SET title=$3,category=$4,description=$5,address=$6,hours=$7,city=$8,lat_e6=$9,lon_e6=$10,interests=$11 WHERE id=$1 AND owner_id=$2")
        .bind(&d.id)
        .bind(&a.id)
        .bind(d.title.trim())
        .bind(&d.category)
        .bind(&d.description)
        .bind(&d.address)
        .bind(&d.hours)
        .bind(&d.city)
        .bind(d.lat_e6)
        .bind(d.lon_e6)
        .bind(&d.interests)
        .execute(&mut *tx)
        .await?;
    if updated.rows_affected() == 0 {
        return Err(ApiError::unavailable());
    }
    let space = owned_space(&mut tx, &a.id, &d.id).await?;
    tx.commit().await?;
    Ok(Json(json!({"id":d.id,"space":space})))
}

#[derive(Deserialize)]
struct SpaceQuery {
    #[serde(default)]
    city: Option<String>,
    #[serde(default = "hundred")]
    limit: i64,
    /// Nearest first from this point (decimal degrees), e.g. the reader's city.
    #[serde(default)]
    lat: Option<f64>,
    #[serde(default)]
    lon: Option<f64>,
}
fn hundred() -> i64 {
    100
}

async fn spaces(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<SpaceQuery>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    list_spaces(s, Some(&a.id), q).await
}

async fn public_spaces(
    State(s): State<AppState>,
    Query(q): Query<SpaceQuery>,
) -> Result<Json<Value>> {
    list_spaces(s, None, q).await
}

async fn list_spaces(s: AppState, account_id: Option<&str>, q: SpaceQuery) -> Result<Json<Value>> {
    if !(1..=500).contains(&q.limit) {
        return Err(ApiError::invalid("invalid_page"));
    }
    let near = match (q.lat, q.lon) {
        (Some(lat), Some(lon))
            if (-90.0..=90.0).contains(&lat) && (-180.0..=180.0).contains(&lon) =>
        {
            Some((lat, lon))
        }
        (None, None) => None,
        _ => return Err(ApiError::invalid("invalid_point")),
    };
    // Equirectangular distance is enough to order places around a city; without a point the
    // newest first, as before.
    let query = format!("{SPACE_SELECT}
        WHERE s.hidden_at IS NULL AND (s.kind='community' OR now() BETWEEN s.active_from AND s.active_until)
          AND ($2::text IS NULL OR lower(s.city)=lower($2) OR EXISTS(
             SELECT 1 FROM community_meeting_places p WHERE p.community_id=s.id AND lower(p.city)=lower($2)))
        ORDER BY own DESC, CASE WHEN $4::float8 IS NULL THEN NULL ELSE
            (SELECT min(power(p.lat_e6/1e6-$4, 2) + power((p.lon_e6/1e6-$5)*cos(radians($4)), 2))
             FROM community_meeting_places p WHERE p.community_id=s.id) END NULLS LAST, s.created_at DESC, s.id LIMIT $3");
    let rows = sqlx::query(&query)
        .bind(account_id)
        .bind(&q.city)
        .bind(q.limit)
        .bind(near.map(|p| p.0))
        .bind(near.map(|p| p.1))
        .fetch_all(&s.pool)
        .await?;
    Ok(Json(
        json!({"spaces": rows.iter().map(space_view).collect::<Vec<_>>()}),
    ))
}

const SPACE_SELECT: &str = "SELECT s.*, space_photo_list(s.id) AS photos, COALESCE(s.owner_id=$1, false) AS own,
        (SELECT count(*) FROM space_saves v WHERE v.space_id=s.id) AS saves,
        EXISTS(SELECT 1 FROM space_saves v WHERE v.space_id=s.id AND v.account_id=$1) AS saved,
        COALESCE((SELECT jsonb_agg(jsonb_build_object('id',p.place_key,'address',p.address,'city',p.city,
                 'latitude',p.lat_e6/1e6,'longitude',p.lon_e6/1e6) ORDER BY p.is_primary DESC,p.place_key)
                 FROM community_meeting_places p WHERE p.community_id=s.id), '[]'::jsonb) AS meeting_places
FROM spaces s";

async fn owned_space(db: &mut sqlx::PgConnection, account: &str, id: &str) -> Result<Value> {
    let query = format!("{SPACE_SELECT} WHERE s.id=$2 AND s.owner_id=$1");
    let row = sqlx::query(&query)
        .bind(account)
        .bind(id)
        .fetch_optional(db)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    Ok(space_view(&row))
}

fn space_view(r: &sqlx::postgres::PgRow) -> Value {
    let e6 = |v: Option<i64>| v.map(|x| x as f64 / 1e6);
    json!({
        "own": r.get::<bool,_>("own"),
        "kind": r.get::<String,_>("kind"),
        "active_until": r.get::<Option<chrono::DateTime<chrono::Utc>>,_>("active_until").map(|t| t.to_rfc3339()),
        "id": r.get::<String,_>("id"),
        "title": r.get::<String,_>("title"),
        "category": r.get::<String,_>("category"),
        "description": r.get::<String,_>("description"),
        "address": r.get::<Option<String>,_>("address"),
        "hours": r.get::<Option<String>,_>("hours"),
        "city": r.get::<Option<String>,_>("city"),
        "latitude": e6(r.get("lat_e6")),
        "longitude": e6(r.get("lon_e6")),
        "saves": r.get::<i64,_>("saves"),
        "saved": r.get::<bool,_>("saved"),
        "interests": r.get::<Vec<String>,_>("interests"),
        "listing_source": r.get::<Option<String>,_>("source_name").map(|name| {
            let mut source = json!({"name": name, "url": r.get::<String,_>("source_url")});
            if let Some(licence) = r.get::<Option<String>,_>("source_licence") {
                source["licence"] = json!(licence);
            }
            let sources = r.get::<Value,_>("sources");
            if sources.as_array().is_some_and(|a| !a.is_empty()) {
                source["sources"] = sources;
            }
            source
        }),
        "meeting_places": r.get::<Value,_>("meeting_places"),
        "photos": r.get::<Value,_>("photos"),
        "website": r.get::<Option<String>,_>("website"),
        "country": r.get::<Option<String>,_>("country"),
    })
}

async fn save(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let done = sqlx::query("INSERT INTO space_saves(space_id,account_id) SELECT id,$2 FROM spaces WHERE id=$1 AND hidden_at IS NULL ON CONFLICT DO NOTHING")
        .bind(&id)
        .bind(&a.id)
        .execute(&s.pool)
        .await?;
    if done.rows_affected() == 0 {
        let exists: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM spaces WHERE id=$1 AND hidden_at IS NULL)",
        )
        .bind(&id)
        .fetch_one(&s.pool)
        .await?;
        if !exists {
            return Err(ApiError::unavailable());
        }
    }
    Ok(Json(json!({"saved":true})))
}

async fn unsave(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    sqlx::query("DELETE FROM space_saves WHERE space_id=$1 AND account_id=$2")
        .bind(&id)
        .bind(&a.id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"saved":false})))
}
