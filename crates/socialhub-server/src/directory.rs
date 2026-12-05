//! The public People directory, the public profile fields (display name and city) and the
//! discovery settings (docs/specs/message-requests.md).
//!
//! - Every signed-up account (email, public username) is listed unless it hid itself, is
//!   suspended or waits for human review. Guests are never listed.
//! - An entry has only public fields: id, username, display name, city, the distance in whole
//!   kilometres from the viewer's city, the public picture and background versions and whether
//!   message requests are open. Never an email, private name, private photo or precise place.
//! - The city is stored with the city's centre rounded to two decimals; the viewer's city comes
//!   with the request (`near`, rounded to one decimal) or from their own public city and is never
//!   stored.
//! - With a session the directory also hides the viewer, people they are connected to and blocks
//!   in either direction. Pages are bounded and rate-limited.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits::{self, ClientIp},
    security::{current, current_device, opaque_id},
    state::{Account, AppState},
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::get,
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};

/// Most entries per page and the furthest offset a client may ask for.
pub const PAGE: i64 = 48;
pub const MAX_OFFSET: i64 = 1000;
pub const NAME_CHARS: usize = 40;
pub const CITY_CHARS: usize = 80;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/public/people", get(list))
        .route("/public/people/{id}", get(one))
        .route("/me/public-profile", get(own).put(set_own))
        .route("/settings/discovery", get(settings).put(settings_set))
}

/// The signed-in or guest device behind the request, if it sent a session.
async fn viewer(s: &AppState, h: &HeaderMap) -> Result<Option<Account>> {
    if h.get("authorization").is_none() {
        return Ok(None);
    }
    current_device(s, h).await.map(Some)
}

/// `lat,lon` → a point rounded to `places` decimals, or `None` when malformed or out of range.
pub fn point(v: &str, places: i32) -> Option<(f64, f64)> {
    let (lat, lon) = v.split_once(',')?;
    let (lat, lon) = (
        lat.trim().parse::<f64>().ok()?,
        lon.trim().parse::<f64>().ok()?,
    );
    rounded(lat, lon, places)
}
fn rounded(lat: f64, lon: f64, places: i32) -> Option<(f64, f64)> {
    if !lat.is_finite() || !lon.is_finite() || lat.abs() > 90.0 || lon.abs() > 180.0 {
        return None;
    }
    let f = 10f64.powi(places);
    Some(((lat * f).round() / f, (lon * f).round() / f))
}
/// The stored city centre of a public profile.
fn city_point(profile: &Value) -> Option<(f64, f64)> {
    let p = profile["city_point"].as_array()?;
    rounded(p.first()?.as_f64()?, p.get(1)?.as_f64()?, 2)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Page {
    #[serde(default)]
    near: Option<String>,
    #[serde(default)]
    offset: Option<i64>,
    #[serde(default)]
    limit: Option<i64>,
}

#[derive(sqlx::FromRow)]
struct Row {
    id: String,
    username: String,
    name: String,
    city: Option<String>,
    distance: Option<f64>,
    photo_version: Option<i64>,
    background_version: Option<i64>,
    background_crop: Option<Value>,
    message_requests_open: bool,
    receiving_public_key: String,
    signing_public_key: String,
}
impl Row {
    fn view(self, keys: bool) -> Value {
        let mut v = json!({
            "id": self.id, "username": self.username, "name": self.name, "city": self.city,
            "distance_km": self.distance.map(|d| d.round() as i64),
            "photo_version": self.photo_version, "background_version": self.background_version,
            "background_crop": self.background_crop,
            "message_requests": self.message_requests_open,
            // Draws the generated avatar (docs/specs/generated-avatars.md); a public key.
            "signing_public_key": self.signing_public_key,
        });
        if keys {
            v["receiving_public_key"] = json!(self.receiving_public_key);
        }
        v
    }
}

/// Who may appear: signed-up, listed, not suspended, not under review. `$1` is the viewer (or
/// NULL), `$2`/`$3` the viewer's city centre (or NULL), `$4` the time now.
const SELECT: &str = "
SELECT * FROM (
  SELECT a.id, a.username,
         coalesce(nullif(left(a.public_profile::jsonb->>'name', 40), ''), a.username) AS name,
         nullif(left(a.public_profile::jsonb->>'city', 80), '') AS city,
         CASE WHEN $2::float8 IS NULL OR jsonb_typeof(a.public_profile::jsonb->'city_point') <> 'array'
                   OR nullif(a.public_profile::jsonb->>'city', '') IS NULL THEN NULL
              ELSE 6371.0 * 2 * asin(least(1.0, sqrt(
                     power(sin(radians((a.public_profile::jsonb->'city_point'->>0)::float8 - $2::float8) / 2), 2)
                     + cos(radians($2::float8)) * cos(radians((a.public_profile::jsonb->'city_point'->>0)::float8))
                       * power(sin(radians((a.public_profile::jsonb->'city_point'->>1)::float8 - $3::float8) / 2), 2))))
         END AS distance,
         image.version AS photo_version, background.version AS background_version,
         background.crop::jsonb AS background_crop,
         a.message_requests_open, a.receiving_public_key, a.signing_public_key, a.created_at
  FROM accounts a
  LEFT JOIN profile_images image ON image.account_id = a.id AND image.kind = 'public'
  LEFT JOIN profile_images background ON background.account_id = a.id AND background.kind = 'background'
  WHERE a.email IS NOT NULL AND a.username IS NOT NULL AND a.discovery_listed
    -- Synthetic test/check accounts only ever show to other synthetic accounts (migration 0039).
    AND (NOT a.synthetic OR EXISTS (SELECT 1 FROM accounts v WHERE v.id = $1 AND v.synthetic))
    AND NOT EXISTS (SELECT 1 FROM account_restrictions r WHERE r.account_id = a.id
                    AND (r.review_required OR r.suspended_until > $4))
    AND ($1::text IS NULL OR (
          a.id <> $1
          AND NOT EXISTS (SELECT 1 FROM account_blocks b WHERE (b.blocker_id = $1 AND b.blocked_id = a.id)
                                                         OR (b.blocker_id = a.id AND b.blocked_id = $1))))
) entry";

/// Listed people, nearest city first, then cities without a known centre, then no city.
async fn list(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    crate::api::ApiQuery(q): crate::api::ApiQuery<Page>,
) -> Result<Json<Value>> {
    let viewer = viewer(&s, &h).await?;
    let limit = q.limit.unwrap_or(24);
    let offset = q.offset.unwrap_or(0);
    if !(1..=PAGE).contains(&limit) || !(0..=MAX_OFFSET).contains(&offset) {
        return Err(ApiError::invalid("invalid_page"));
    }
    let near = match q.near.as_deref().filter(|v| !v.is_empty()) {
        Some(v) => Some(point(v, 1).ok_or_else(|| ApiError::invalid("invalid_near"))?),
        None => viewer.as_ref().and_then(|v| city_point(&v.public_profile)),
    };
    let ip_key = ip.key();
    let mut subjects = vec![limits::Subject {
        scope: "directory",
        who: &ip_key,
        window: &s.settings.limits.directory,
    }];
    if let Some(v) = &viewer {
        subjects.push(limits::Subject {
            scope: "directory-account",
            who: &v.id,
            window: &s.settings.limits.directory,
        });
    }
    limits::check(&s, &subjects, "directory_rate_limited").await?;
    let viewer_id = viewer.as_ref().map(|v| v.id.clone());
    let rows: Vec<Row> = sqlx::query_as(&format!(
        "{SELECT}
         WHERE $1::text IS NULL OR NOT EXISTS (SELECT 1 FROM connections c
                                               WHERE c.owner_id = $1 AND c.peer_id = entry.id AND c.active)
         ORDER BY (entry.distance IS NULL), entry.distance, (entry.city IS NULL), lower(entry.city),
                  entry.created_at, entry.id
         LIMIT $5 OFFSET $6"
    ))
    .bind(&viewer_id)
    .bind(near.map(|p| p.0))
    .bind(near.map(|p| p.1))
    .bind(s.now())
    .bind(limit + 1)
    .bind(offset)
    .fetch_all(&s.pool)
    .await?;
    let more = rows.len() as i64 > limit;
    let people: Vec<Value> = rows
        .into_iter()
        .take(limit as usize)
        .map(|r| r.view(false))
        .collect();
    let next = (more && offset + limit <= MAX_OFFSET).then_some(offset + limit);
    Ok(Json(json!({"people": people, "next_offset": next})))
}

/// One listed person (for their public profile and for sealing a message request to them).
async fn one(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    opaque_id(&id)?;
    let viewer = viewer(&s, &h).await?;
    limits::check(
        &s,
        &[limits::Subject {
            scope: "directory",
            who: &ip.key(),
            window: &s.settings.limits.directory,
        }],
        "directory_rate_limited",
    )
    .await?;
    let viewer_id = viewer.as_ref().map(|v| v.id.clone());
    let row: Option<Row> = sqlx::query_as(&format!("{SELECT} WHERE entry.id = $5"))
        .bind(&viewer_id)
        .bind(None::<f64>)
        .bind(None::<f64>)
        .bind(s.now())
        .bind(&id)
        .fetch_optional(&s.pool)
        .await?;
    Ok(Json(row.ok_or_else(ApiError::unavailable)?.view(true)))
}

fn own_view(a: &Account) -> Value {
    let p = &a.public_profile;
    json!({
        "name": p["name"].as_str().filter(|v| !v.is_empty()),
        "city": p["city"].as_str().filter(|v| !v.is_empty()),
        "city_point": city_point(p).map(|(lat, lon)| json!([lat, lon])),
        "username": a.username,
    })
}
async fn own(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    Ok(Json(own_view(&a)))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PublicProfile {
    name: Option<String>,
    city: Option<String>,
    city_point: Option<[f64; 2]>,
}
/// Set the public display name and city (both optional; empty clears). Only these keys of
/// `accounts.public_profile` change; interests and anything else stay.
async fn set_own(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<PublicProfile>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let clean = |v: Option<String>, max: usize| -> Result<Option<String>> {
        let v = v.map(|v| v.trim().to_owned()).filter(|v| !v.is_empty());
        if v.as_deref()
            .is_some_and(|v| v.chars().count() > max || v.chars().any(char::is_control))
        {
            return Err(ApiError::invalid("invalid_public_profile"));
        }
        Ok(v)
    };
    let name = clean(d.name, NAME_CHARS)?;
    let city = clean(d.city, CITY_CHARS)?;
    let point = match (d.city_point, &city) {
        (Some([lat, lon]), Some(_)) => {
            Some(rounded(lat, lon, 2).ok_or_else(|| ApiError::invalid("invalid_public_profile"))?)
        }
        _ => None,
    };
    let mut tx = s.pool.begin().await?;
    let mut profile: Value =
        sqlx::query_scalar("SELECT public_profile::jsonb FROM accounts WHERE id=$1 FOR UPDATE")
            .bind(&a.id)
            .fetch_one(&mut *tx)
            .await?;
    if !profile.is_object() {
        profile = json!({});
    }
    let o = profile.as_object_mut().expect("object");
    for (key, value) in [
        ("name", name.map(Value::from)),
        ("city", city.map(Value::from)),
        ("city_point", point.map(|(lat, lon)| json!([lat, lon]))),
    ] {
        match value {
            Some(v) => o.insert(key.into(), v),
            None => o.remove(key),
        };
    }
    sqlx::query("UPDATE accounts SET public_profile=$2::json WHERE id=$1")
        .bind(&a.id)
        .bind(&profile)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    let a = Account {
        public_profile: profile,
        ..a
    };
    Ok(Json(own_view(&a)))
}

async fn settings_view(s: &AppState, id: &str) -> Result<Value> {
    let (listed, open): (bool, bool) =
        sqlx::query_as("SELECT discovery_listed, message_requests_open FROM accounts WHERE id=$1")
            .bind(id)
            .fetch_one(&s.pool)
            .await?;
    Ok(json!({"listed": listed, "message_requests": open}))
}
async fn settings(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    Ok(Json(settings_view(&s, &a.id).await?))
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Discovery {
    listed: Option<bool>,
    message_requests: Option<bool>,
}
async fn settings_set(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Discovery>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if d.listed.is_none() && d.message_requests.is_none() {
        return Err(ApiError::invalid("invalid_settings"));
    }
    sqlx::query(
        "UPDATE accounts SET discovery_listed=coalesce($2,discovery_listed),
                             message_requests_open=coalesce($3,message_requests_open) WHERE id=$1",
    )
    .bind(&a.id)
    .bind(d.listed)
    .bind(d.message_requests)
    .execute(&s.pool)
    .await?;
    Ok(Json(settings_view(&s, &a.id).await?))
}

/// A synthetic test or check address made by this project's own automation. Such accounts are
/// flagged `synthetic` at signup (outside development) and never shown to real people in public
/// discovery; migration 0039 backfills the same rule.
pub fn synthetic_test_address(email: &str) -> bool {
    let email = email.trim().to_ascii_lowercase();
    let Some((local, domain)) = email.rsplit_once('@') else {
        return false;
    };
    local.starts_with("socialhub-check-")
        || local.contains("socialhub-smoke-")
        || matches!(domain, "example.test" | "example.org" | "example.com")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn points_are_rounded_and_checked() {
        assert_eq!(point("52.5200,13.4050", 1), Some((52.5, 13.4)));
        assert_eq!(point(" 48.137 , 11.575 ", 2), Some((48.14, 11.58)));
        assert_eq!(point("91,0", 1), None);
        assert_eq!(point("NaN,0", 1), None);
        assert_eq!(point("52.5", 1), None);
        assert_eq!(
            city_point(&json!({"city_point":[52.5212, 13.4049]})),
            Some((52.52, 13.4))
        );
        assert_eq!(city_point(&json!({"city_point":"52,13"})), None);
    }
}
