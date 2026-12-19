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
/// The public "about me" text (moderated before it is saved).
pub const ABOUT_CHARS: usize = 500;
/// Messenger links marked public (the rest stay in the encrypted private profile).
pub const MAX_PUBLIC_LINKS: usize = 8;
const LINK_CHARS: usize = 300;
const LINK_PLATFORMS: [&str; 7] = [
    "signal",
    "telegram",
    "whatsapp",
    "instagram",
    "phone",
    "email",
    "link",
];

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/public/people", get(list))
        .route("/public/people/{id}", get(one))
        .route("/me/public-profile", get(own).put(set_own))
        .route("/settings/discovery", get(settings).put(settings_set))
}

/// The signed-in or guest device behind the request, if it sent a session.
pub(crate) async fn viewer(s: &AppState, h: &HeaderMap) -> Result<Option<Account>> {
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
    auth_public_key: String,
    pq_identity: Option<Value>,
    about: Option<String>,
    links: Option<Value>,
    story: Option<Value>,
    interests: Option<Value>,
    filter_profile: Option<Value>,
}
impl Row {
    fn view(self, keys: bool) -> Value {
        let mut v = json!({
            "id": self.id, "username": self.username, "name": self.name, "city": self.city,
            "distance_km": self.distance.map(|d| d.round() as i64),
            "photo_version": self.photo_version, "background_version": self.background_version,
            "background_crop": self.background_crop,
            "message_requests": self.message_requests_open,
            "interests": self.interests,
            "filter_profile": self.filter_profile,
            // Draws the generated avatar (docs/specs/generated-avatars.md); a public key.
            "signing_public_key": self.signing_public_key,
        });
        if keys {
            // One person's public profile: also the public "about me" and public links.
            v["receiving_public_key"] = json!(self.receiving_public_key);
            if let Some(pq) = self.pq_identity {
                // The PQ binding signs all classical keys, so the auth key travels with it.
                v["auth_public_key"] = json!(self.auth_public_key);
                v["pq"] = pq;
            }
            v["about"] = json!(self.about);
            v["links"] = self
                .links
                .filter(|l| l.is_array())
                .unwrap_or_else(|| json!([]));
            // The About me story's public items, in order (docs/specs/private-profile.md).
            v["story"] = self
                .story
                .filter(|l| l.is_array())
                .unwrap_or_else(|| json!([]));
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
         a.message_requests_open, a.receiving_public_key, a.signing_public_key, a.auth_public_key, a.pq_identity,
         a.created_at,
         nullif(left(a.public_profile::jsonb->>'about', 500), '') AS about,
         a.public_profile::jsonb->'links' AS links,
         a.public_profile::jsonb->'story' AS story,
         a.public_profile::jsonb->'interests' AS interests,
         a.public_profile::jsonb->'filter_profile' AS filter_profile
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

/// Listed people checked in at `event` (docs/specs/check-ins.md), for a viewer who is checked in
/// there too: public fields only, plus `met` (an active connection of the viewer). People the
/// viewer met come first, then the earliest check-ins; the client orders the rest by shared
/// interests. Connections are not hidden here, unlike the directory list.
pub(crate) async fn checked_in(
    s: &AppState,
    viewer: &str,
    event: &str,
    now: chrono::DateTime<chrono::Utc>,
    limit: i64,
) -> Result<Vec<Value>> {
    let rows: Vec<(bool, Row)> = sqlx::query_as::<_, MetRow>(&format!(
        "SELECT entry.*,
                EXISTS (SELECT 1 FROM connections c WHERE c.owner_id = $1 AND c.peer_id = entry.id AND c.active) AS met
           FROM ({SELECT}) entry
           JOIN event_checkins k ON k.account_id = entry.id AND k.event_id = $5 AND k.ends_at > $4
          ORDER BY met DESC, k.checked_in_at, entry.id
          LIMIT $6"
    ))
    .bind(viewer)
    .bind(None::<f64>)
    .bind(None::<f64>)
    .bind(now)
    .bind(event)
    .bind(limit)
    .fetch_all(&s.pool)
    .await?
    .into_iter()
    .map(|r| (r.met, r.row))
    .collect();
    Ok(rows
        .into_iter()
        .map(|(met, row)| {
            let mut v = row.view(false);
            v["met"] = json!(met);
            v
        })
        .collect())
}

#[derive(sqlx::FromRow)]
struct MetRow {
    met: bool,
    #[sqlx(flatten)]
    row: Row,
}

/// A person's public profile reached through their profile link (docs/specs/profile-links.md):
/// like [`one`], with the receiving keys, but also when they hide from People discovery (the link
/// is their own choice to share). Blocks either way, suspended and synthetic accounts (for
/// real viewers) still give `None`. No rate limit here: the caller checks its own.
pub(crate) async fn linked(s: &AppState, viewer: Option<&str>, id: &str) -> Result<Option<Value>> {
    let query = SELECT.replacen(
        "AND a.discovery_listed",
        "AND (a.discovery_listed OR a.id = $5)",
        1,
    );
    let row: Option<Row> = sqlx::query_as(&format!("{query} WHERE entry.id = $5"))
        .bind(viewer)
        .bind(None::<f64>)
        .bind(None::<f64>)
        .bind(s.now())
        .bind(id)
        .fetch_optional(&s.pool)
        .await?;
    Ok(row.map(|r| r.view(true)))
}

fn own_view(a: &Account) -> Value {
    let p = &a.public_profile;
    json!({
        "name": p["name"].as_str().filter(|v| !v.is_empty()),
        "city": p["city"].as_str().filter(|v| !v.is_empty()),
        "city_point": city_point(p).map(|(lat, lon)| json!([lat, lon])),
        "username": a.username,
        "about": p["about"].as_str().filter(|v| !v.is_empty()),
        "links": p["links"].as_array().cloned().unwrap_or_default(),
        "filter_profile": p["filter_profile"],
        "story": p["story"].as_array().cloned().unwrap_or_default(),
    })
}
async fn own(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    Ok(Json(own_view(&a)))
}

/// A field that was sent (`Some(None)` for `null`) versus one left out (`None`).
fn sent<'de, D: serde::Deserializer<'de>, T: Deserialize<'de>>(
    d: D,
) -> std::result::Result<Option<Option<T>>, D::Error> {
    Option::<T>::deserialize(d).map(Some)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PublicProfile {
    #[serde(default, deserialize_with = "sent")]
    name: Option<Option<String>>,
    #[serde(default, deserialize_with = "sent")]
    city: Option<Option<String>>,
    #[serde(default, deserialize_with = "sent")]
    city_point: Option<Option<[f64; 2]>>,
    #[serde(default, deserialize_with = "sent")]
    about: Option<Option<String>>,
    #[serde(default, deserialize_with = "sent")]
    links: Option<Option<Vec<PublicLink>>>,
    /// The About me story's public items, in order (`crate::about_story`).
    #[serde(default, deserialize_with = "sent")]
    story: Option<Option<Vec<Value>>>,
    #[serde(default, deserialize_with = "sent")]
    filter_profile: Option<Option<PublicFilterProfile>>,
}

/// Birth year is intentionally absent from the public profile shape.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PublicFilterProfile {
    #[serde(default)]
    city: Option<String>,
    #[serde(default)]
    languages: Option<Vec<String>>,
    #[serde(default)]
    gender: Option<PublicGender>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PublicGender {
    kind: String,
    #[serde(default)]
    description: Option<String>,
}

/// A messenger link the owner marked public: the contact model's shape, reduced.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PublicLink {
    platform: String,
    raw: String,
    #[serde(default)]
    href: Option<String>,
    #[serde(default)]
    label: Option<String>,
}

fn clean_link(l: PublicLink) -> Result<Value> {
    let bad = || ApiError::invalid("invalid_public_link");
    let short = |v: &str| {
        !v.trim().is_empty() && v.chars().count() <= LINK_CHARS && !v.chars().any(char::is_control)
    };
    if !LINK_PLATFORMS.contains(&l.platform.as_str()) || !short(&l.raw) {
        return Err(bad());
    }
    let href = match l.href.as_deref().map(str::trim).filter(|v| !v.is_empty()) {
        Some(h) => {
            let scheme_ok = ["https://", "http://", "tel:", "mailto:", "sms:", "sgnl://"]
                .iter()
                .any(|p| h.to_ascii_lowercase().starts_with(p));
            if !scheme_ok || !short(h) {
                return Err(bad());
            }
            Some(h.to_owned())
        }
        None => None,
    };
    let label = l.label.filter(|v| !v.trim().is_empty());
    if label.as_deref().is_some_and(|v| !short(v)) {
        return Err(bad());
    }
    Ok(json!({"platform": l.platform, "raw": l.raw.trim(), "href": href, "label": label}))
}

/// Set the public display name, city, "about me", public links and the About me story's public
/// items. Every field is optional:
/// a field left out keeps its value, `null` or an empty value clears it. Only these keys of
/// `accounts.public_profile` change; interests and anything else stay. A new "about me" text
/// goes through the same text check as public posts and is only saved when it passes.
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
    let name = d.name.map(|v| clean(v, NAME_CHARS)).transpose()?;
    let city = d.city.map(|v| clean(v, CITY_CHARS)).transpose()?;
    // A city without its centre (or a cleared city) clears the centre too.
    let point = match (&city, d.city_point.flatten()) {
        (Some(Some(_)), Some([lat, lon])) => {
            Some(Some(rounded(lat, lon, 2).ok_or_else(|| {
                ApiError::invalid("invalid_public_profile")
            })?))
        }
        (Some(_), _) => Some(None),
        (None, Some([lat, lon])) => {
            Some(Some(rounded(lat, lon, 2).ok_or_else(|| {
                ApiError::invalid("invalid_public_profile")
            })?))
        }
        (None, None) => d.city_point.map(|_| None),
    };
    let about = match d.about {
        None => None,
        Some(v) => {
            let v = v.map(|v| v.trim().to_owned()).filter(|v| !v.is_empty());
            if v.as_deref().is_some_and(|v| {
                v.chars().count() > ABOUT_CHARS || v.chars().any(|c| c.is_control() && c != '\n')
            }) {
                return Err(ApiError::invalid("invalid_public_about"));
            }
            Some(v)
        }
    };
    let links = match d.links {
        None => None,
        Some(list) => {
            let list = list.unwrap_or_default();
            if list.len() > MAX_PUBLIC_LINKS {
                return Err(ApiError::invalid("too_many_public_links"));
            }
            Some(
                list.into_iter()
                    .map(clean_link)
                    .collect::<Result<Vec<_>>>()?,
            )
        }
    };
    let filter_profile = match d.filter_profile {
        None => None,
        Some(None) => Some(None),
        Some(Some(fields)) => {
            let mut value = serde_json::Map::new();
            if let Some(city) = clean(fields.city, CITY_CHARS)? {
                value.insert("city".into(), json!(city));
            }
            if let Some(languages) = fields.languages {
                if languages.len() > 20 {
                    return Err(ApiError::invalid("invalid_languages"));
                }
                let mut valid = Vec::new();
                for language in languages {
                    if let Some(language) = clean(Some(language), 40)? {
                        valid.push(language);
                    }
                }
                if !valid.is_empty() {
                    value.insert("languages".into(), json!(valid));
                }
            }
            if let Some(gender) = fields.gender {
                match gender.kind.as_str() {
                    "woman" | "man" | "nonBinary" => {
                        value.insert("gender".into(), json!({"kind": gender.kind}));
                    }
                    "selfDescribe" => {
                        let description = clean(gender.description, 80)?
                            .ok_or_else(|| ApiError::invalid("invalid_gender"))?;
                        if a.public_profile["filter_profile"]["gender"]["description"]
                            != description
                        {
                            check_about(&s, &description).await?;
                        }
                        value.insert(
                            "gender".into(),
                            json!({"kind": gender.kind, "description": description}),
                        );
                    }
                    "preferNotToSay" => {}
                    _ => return Err(ApiError::invalid("invalid_gender")),
                }
            }
            Some(Some(Value::Object(value)).filter(|value| value != &json!({})))
        }
    };
    let story = d
        .story
        .map(|list| crate::about_story::normalize(list.unwrap_or_default()))
        .transpose()?;
    if let Some(items) = &story {
        crate::about_story::check(&s, &a.id, items, &a.public_profile["story"]).await?;
    }
    // The public "about me" text: the same text check as public posts, only when it changed.
    if let Some(Some(text)) = &about {
        let current = a.public_profile["about"].as_str().unwrap_or("");
        if current != text {
            check_about(&s, text).await?;
        }
    }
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
    let filters_changed = filter_profile.is_some();
    let changes: [(&str, Option<Option<Value>>); 7] = [
        ("filter_profile", filter_profile),
        ("name", name.map(|v| v.map(Value::from))),
        ("city", city.map(|v| v.map(Value::from))),
        (
            "city_point",
            point.map(|v| v.map(|(lat, lon)| json!([lat, lon]))),
        ),
        ("about", about.map(|v| v.map(Value::from))),
        (
            "links",
            links.map(|v| {
                Some(Value::from(v)).filter(|l| l.as_array().is_some_and(|l| !l.is_empty()))
            }),
        ),
        (
            "story",
            story.map(|v| {
                Some(Value::from(v)).filter(|l| l.as_array().is_some_and(|l| !l.is_empty()))
            }),
        ),
    ];
    for (key, change) in changes {
        match change {
            None => {}
            Some(Some(v)) => {
                o.insert(key.into(), v);
            }
            Some(None) => {
                o.remove(key);
            }
        }
    }
    sqlx::query("UPDATE accounts SET public_profile=$2::json WHERE id=$1")
        .bind(&a.id)
        .bind(&profile)
        .execute(&mut *tx)
        .await?;
    if filters_changed {
        sqlx::query("SELECT id FROM accounts WHERE id IN (SELECT owner_id FROM connections WHERE peer_id=$1) ORDER BY id FOR UPDATE")
            .bind(&a.id)
            .execute(&mut *tx)
            .await?;
        sqlx::query("UPDATE connections SET revision=revision WHERE peer_id=$1")
            .bind(&a.id)
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await?;
    let a = Account {
        public_profile: profile,
        ..a
    };
    Ok(Json(own_view(&a)))
}

/// The public "about me" must pass the community guidelines check (no strike for a refusal;
/// nothing is saved). Without a configured checker nothing public is saved unchecked.
pub(crate) async fn check_about(s: &AppState, text: &str) -> Result<()> {
    use crate::moderation::Outcome;
    let unavailable = || ApiError::new(503, "about_check_unavailable");
    let verdict = crate::moderation_flow::check(s, "public_about", text, vec![])
        .await
        .map_err(|_| unavailable())?;
    match verdict.outcome {
        Outcome::Allow => Ok(()),
        Outcome::Review if verdict.provider == "none" => Err(unavailable()),
        _ => Err(ApiError::new(422, "about_guidelines")),
    }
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
