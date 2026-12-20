//! Stable short links (docs/specs/short-links.md): `POST /short-links` gives a space, event,
//! post or profile one permanent code and `GET /short-links/{code}` (no account) turns it back
//! into `{kind,id}`. Public spaces and events get a readable slug of their title; everything
//! else a random code. Codes are 3..=15 characters; private-post tokens (`/s/<token>`) are
//! 16..=64, so the two never collide.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits::{ClientIp, Subject, Window},
    security::*,
    social::{fetch_post, published},
    state::AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use rand::Rng;
use serde::Deserialize;
use serde_json::{json, Value};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/short-links", post(create))
        .route("/short-links/{code}", get(resolve))
}

/// Opens per client address and minute (no account is needed to open a link).
const OPENS: Window = Window::new(Some(120), Some(2000), None);
/// Codes made per account.
const CREATES: Window = Window::new(Some(30), Some(300), Some(1000));

const MAX_CODE: usize = 15;
const MIN_CODE: usize = 3;
/// No 0/o/1/l.
const ALPHABET: &[u8] = b"abcdefghijkmnpqrstuvwxyz23456789";
const RESERVED: &[&str] = &[
    "api",
    "assets",
    "pwa",
    "s",
    "p",
    "u",
    "g",
    "admin",
    "static",
    "app",
    "www",
    "login",
    "signup",
    "short-links",
    "shared",
    "people",
    "spaces",
    "events",
    "posts",
    "public",
    "health",
    "dev",
    "legal",
    "about",
    "help",
    "support",
];

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Create {
    kind: String,
    id: String,
}

fn valid_code(code: &str) -> bool {
    (MIN_CODE..=MAX_CODE).contains(&code.len())
        && code
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
}

fn random_code() -> String {
    let mut r = rand::thread_rng();
    (0..10)
        .map(|_| ALPHABET[r.gen_range(0..ALPHABET.len())] as char)
        .collect()
}

fn fold(c: char, out: &mut String) {
    match c {
        'ä' | 'Ä' => out.push_str("ae"),
        'ö' | 'Ö' => out.push_str("oe"),
        'ü' | 'Ü' => out.push_str("ue"),
        'ß' => out.push_str("ss"),
        'à' | 'á' | 'â' | 'ã' | 'å' | 'À' | 'Á' | 'Â' | 'Ã' | 'Å' => out.push('a'),
        'è' | 'é' | 'ê' | 'ë' | 'È' | 'É' | 'Ê' | 'Ë' => out.push('e'),
        'ì' | 'í' | 'î' | 'ï' | 'Ì' | 'Í' | 'Î' | 'Ï' => out.push('i'),
        'ò' | 'ó' | 'ô' | 'õ' | 'ø' | 'Ò' | 'Ó' | 'Ô' | 'Õ' | 'Ø' => out.push('o'),
        'ù' | 'ú' | 'û' | 'Ù' | 'Ú' | 'Û' => out.push('u'),
        'ç' | 'Ç' => out.push('c'),
        'ñ' | 'Ñ' => out.push('n'),
        'ý' | 'ÿ' | 'Ý' => out.push('y'),
        c if c.is_ascii_alphanumeric() => out.push(c.to_ascii_lowercase()),
        _ => out.push('-'),
    }
}

/// The readable base of a title: ASCII-folded, lowercase, words joined by single hyphens,
/// at most 15 characters. `None` when nothing usable is left or the word is reserved.
fn slug(title: &str) -> Option<String> {
    let mut folded = String::new();
    title.chars().for_each(|c| fold(c, &mut folded));
    let joined = folded
        .split('-')
        .filter(|w| !w.is_empty())
        .collect::<Vec<_>>()
        .join("-");
    let base = clip(&joined, MAX_CODE);
    (base.len() >= MIN_CODE && !RESERVED.contains(&base.as_str())).then_some(base)
}

fn clip(s: &str, max: usize) -> String {
    s.chars()
        .take(max)
        .collect::<String>()
        .trim_end_matches('-')
        .to_owned()
}

/// What a request may link and how its code is made: `Some(title)` for a public space or event.
struct Target {
    title: Option<String>,
}

async fn target(s: &AppState, a: &crate::state::Account, kind: &str, id: &str) -> Result<Target> {
    if !uuid::Uuid::parse_str(id).is_ok_and(|u| u.to_string() == id) {
        return Err(ApiError::invalid("invalid_id"));
    }
    let mut c = s.pool.acquire().await?;
    match kind {
        "space" => {
            let title: Option<String> = sqlx::query_scalar(
                "SELECT title FROM spaces WHERE id=$1 AND (hidden_at IS NULL OR owner_id=$2)",
            )
            .bind(id)
            .bind(&a.id)
            .fetch_optional(&mut *c)
            .await?;
            Ok(Target {
                title: Some(title.ok_or_else(ApiError::unavailable)?),
            })
        }
        "event" => {
            if crate::community_catalog::is_event_id(id) {
                let v = crate::community_catalog::event(&mut c, id)
                    .await?
                    .ok_or_else(ApiError::unavailable)?;
                return Ok(Target {
                    title: v["item"]["title"].as_str().map(str::to_owned),
                });
            }
            let p = crate::gatherings::readable(&mut c, id, &a.id, "event").await?;
            Ok(Target {
                title: (p.visibility == "public")
                    .then(|| p.payload["title"].as_str().map(str::to_owned))
                    .flatten(),
            })
        }
        "post" => {
            let p = fetch_post(&mut c, id)
                .await?
                .ok_or_else(ApiError::unavailable)?;
            if p.kind != "post" || p.parent_id.is_some() || !published(&p) {
                return Err(ApiError::unavailable());
            }
            if p.visibility != "public" {
                // Only the author learns that the post exists; it keeps its share-link tokens.
                return Err(if p.author_id == a.id {
                    ApiError::new(409, "not_shareable")
                } else {
                    ApiError::unavailable()
                });
            }
            Ok(Target { title: None })
        }
        "profile" => {
            let ok: bool = sqlx::query_scalar(
                "SELECT $1=$2 OR EXISTS(SELECT 1 FROM accounts WHERE id=$2 AND email IS NOT NULL)",
            )
            .bind(&a.id)
            .bind(id)
            .fetch_one(&mut *c)
            .await?;
            if !ok {
                return Err(ApiError::unavailable());
            }
            Ok(Target { title: None })
        }
        _ => Err(ApiError::invalid("invalid_kind")),
    }
}

async fn existing(s: &AppState, kind: &str, id: &str) -> Result<Option<String>> {
    Ok(
        sqlx::query_scalar("SELECT code FROM short_links WHERE kind=$1 AND target_id=$2")
            .bind(kind)
            .bind(id)
            .fetch_optional(&s.pool)
            .await?,
    )
}

/// Insert `code`; `Some(winner)` when the target has a code afterwards (this one, or one a
/// concurrent request made first), `None` when the code itself is taken by another target.
async fn claim(s: &AppState, code: &str, kind: &str, id: &str) -> Result<Option<String>> {
    let inserted = sqlx::query(
        "INSERT INTO short_links(code,kind,target_id)VALUES($1,$2,$3)ON CONFLICT DO NOTHING",
    )
    .bind(code)
    .bind(kind)
    .bind(id)
    .execute(&s.pool)
    .await?
    .rows_affected()
        == 1;
    if inserted {
        return Ok(Some(code.to_owned()));
    }
    existing(s, kind, id).await
}

async fn create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Create>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    crate::limits::check(
        &s,
        &[Subject {
            scope: "short-link-create",
            who: &a.id,
            window: &CREATES,
        }],
        "rate_limited",
    )
    .await?;
    let t = target(&s, &a, &d.kind, &d.id).await?;
    if let Some(code) = existing(&s, &d.kind, &d.id).await? {
        return Ok(Json(json!({"code": code})));
    }
    if let Some(base) = t.title.as_deref().and_then(slug) {
        for n in 1..=50 {
            let code = if n == 1 {
                base.clone()
            } else {
                let suffix = format!("-{n}");
                format!("{}{suffix}", clip(&base, MAX_CODE - suffix.len()))
            };
            if RESERVED.contains(&code.as_str()) {
                continue;
            }
            if let Some(won) = claim(&s, &code, &d.kind, &d.id).await? {
                return Ok(Json(json!({"code": won})));
            }
        }
    }
    for _ in 0..8 {
        if let Some(won) = claim(&s, &random_code(), &d.kind, &d.id).await? {
            return Ok(Json(json!({"code": won})));
        }
    }
    Err(ApiError::new(503, "short_link_unavailable"))
}

/// `GET /short-links/{code}` → `{kind,id}`; unknown or malformed codes are all `unavailable`.
async fn resolve(
    State(s): State<AppState>,
    ip: ClientIp,
    Path(code): Path<String>,
) -> Result<Json<Value>> {
    let key = ip.key();
    crate::limits::check(
        &s,
        &[Subject {
            scope: "short-link-open",
            who: &key,
            window: &OPENS,
        }],
        "rate_limited",
    )
    .await?;
    if !valid_code(&code) {
        return Err(ApiError::unavailable());
    }
    let row: Option<(String, String)> =
        sqlx::query_as("SELECT kind,target_id FROM short_links WHERE code=$1")
            .bind(&code)
            .fetch_optional(&s.pool)
            .await?;
    let (kind, id) = row.ok_or_else(ApiError::unavailable)?;
    Ok(Json(json!({"kind": kind, "id": id})))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slugs_fold_and_clip() {
        assert_eq!(slug("Xhain").as_deref(), Some("xhain"));
        assert_eq!(
            slug("Café Müller & Söhne GmbH").as_deref(),
            Some("cafe-mueller-so")
        );
        assert_eq!(slug("API"), None);
        assert_eq!(slug("!!"), None);
        assert!(valid_code(&random_code()));
    }
}
