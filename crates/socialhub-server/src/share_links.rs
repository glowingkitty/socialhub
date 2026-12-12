//! Share links for single met or close-friends posts (docs/specs/posting.md "Share links").
//!
//! Only the author creates one. The link is `/s/<token>#k=<content key>`: the server issues the
//! token and stores only its hash; the post's content key travels in the URL fragment, which
//! browsers and apps never send to a server. Anyone with the link reads the post without an
//! account: this module serves the signed ciphertext and the referenced media chunks, and the
//! viewer's device decrypts them. The audience is never part of the response.
//!
//! Stopping sharing deletes every link of the post; the author's app then re-encrypts the post
//! with a new content key and freshly keyed media (`PUT /posts/{id}/audience`), so a key from an
//! old link opens nothing even if someone kept the ciphertext route.
use crate::{
    error::{ApiError, Result},
    limits::{ClientIp, Subject, Window},
    security::*,
    social::{fetch_post, published},
    state::{public, AppState},
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    response::Response,
    routing::{get, post},
    Json, Router,
};
use serde_json::{json, Value};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/posts/{id}/share-link", post(create).delete(revoke))
        .route("/shared/{token}", get(shared))
        .route("/shared/{token}/media/{object}/chunks/{index}", get(chunk))
}

/// Opens per client address and minute (no account is needed to open a link).
const OPENS: Window = Window::new(Some(120), Some(2000), None);

fn token_hash(token: &str) -> Result<String> {
    if !(16..=64).contains(&token.len())
        || !token
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
    {
        return Err(ApiError::unavailable());
    }
    Ok(keyed("post-share-link", token))
}

/// Whether the post has an active share link (shown to its author).
pub(crate) async fn active(c: &mut sqlx::PgConnection, post_id: &str) -> Result<bool> {
    Ok(
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM post_share_links WHERE post_id=$1)")
            .bind(post_id)
            .fetch_one(c)
            .await?,
    )
}

async fn own_shareable(s: &AppState, h: &HeaderMap, id: &str) -> Result<()> {
    let a = current(s, h).await?;
    opaque_id(id)?;
    let mut c = s.pool.acquire().await?;
    let p = fetch_post(&mut c, id)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if p.author_id != a.id || p.status == "deleted" {
        // Only the author can share a met or close-friends post by link.
        return Err(ApiError::new(403, "only_the_author_can_share"));
    }
    if p.kind != "post" || p.parent_id.is_some() || p.visibility != "private" || !published(&p) {
        return Err(ApiError::new(409, "not_shareable"));
    }
    Ok(())
}

/// `POST /posts/{id}/share-link` → `{token}` (a new link; earlier links keep working until
/// sharing stops).
async fn create(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    own_shareable(&s, &h, &id).await?;
    let token = random_token();
    sqlx::query("INSERT INTO post_share_links(token_hash,post_id)VALUES($1,$2)")
        .bind(token_hash(&token)?)
        .bind(&id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"token":token,"shared":true})))
}

/// `DELETE /posts/{id}/share-link`: every link of the post stops working.
async fn revoke(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let mut c = s.pool.acquire().await?;
    let p = fetch_post(&mut c, &id)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if p.author_id != a.id {
        return Err(ApiError::unavailable());
    }
    sqlx::query("DELETE FROM post_share_links WHERE post_id=$1")
        .bind(&id)
        .execute(&mut *c)
        .await?;
    Ok(Json(json!({"id":id,"shared":false})))
}

async fn linked_post(s: &AppState, ip: &ClientIp, token: &str) -> Result<crate::social::Post> {
    let key = ip.key();
    crate::limits::check(
        s,
        &[Subject {
            scope: "share-link-open",
            who: &key,
            window: &OPENS,
        }],
        "rate_limited",
    )
    .await?;
    let hash = token_hash(token)?;
    let mut c = s.pool.acquire().await?;
    let post_id: String =
        sqlx::query_scalar("SELECT post_id FROM post_share_links WHERE token_hash=$1")
            .bind(&hash)
            .fetch_optional(&mut *c)
            .await?
            .ok_or_else(|| ApiError::new(404, "share_link_expired"))?;
    let p = fetch_post(&mut c, &post_id)
        .await?
        .ok_or_else(|| ApiError::new(404, "share_link_expired"))?;
    if !published(&p) || p.visibility != "private" {
        return Err(ApiError::new(404, "share_link_expired"));
    }
    Ok(p)
}

/// `GET /shared/{token}` (no account): the signed post as stored (ciphertext body) and the
/// author's public identity to verify the signature. No audience, no key wrapper.
async fn shared(
    State(s): State<AppState>,
    ip: ClientIp,
    Path(token): Path<String>,
) -> Result<Json<Value>> {
    let p = linked_post(&s, &ip, &token).await?;
    let mut c = s.pool.acquire().await?;
    let author = crate::social::account(&mut c, &p.author_id, false).await?;
    let identity = public(&author);
    // A link opens only versions sealed for the current post's key and audience. Never
    // include the account's wrapped key or versions originally published in plaintext.
    let versions: Vec<Value> = if let (Some(key), Some(epoch)) =
        (p.header["key_commitment"].as_str(), p.epoch_id.as_deref())
    {
        sqlx::query_scalar(
            "SELECT (record - 'wrapped_key') || jsonb_build_object(
               'id', post_id, 'revision', revision, 'created_at', version_at)
             FROM post_edit_history
             WHERE post_id=$1 AND revision<$2 AND record->'header'->>'visibility'='private'
               AND record->'header'->>'key_commitment'=$3 AND record->'header'->>'epoch_id'=$4
             ORDER BY revision DESC",
        )
        .bind(&p.id)
        .bind(p.revision)
        .bind(key)
        .bind(epoch)
        .fetch_all(&mut *c)
        .await?
    } else {
        Vec::new()
    };
    Ok(Json(json!({
        "post": {
            "id": p.id, "header": p.header, "payload": p.payload,
            "signature": crate::social::signature_of(&p),
            "created_at": p.created_at.to_rfc3339_opts(chrono::SecondsFormat::Micros, false),
            "labels": crate::social::labels_of(&p),
            "edited_at": p.edited_at,
        },
        "versions": versions,
        "author": {"username": identity["username"], "signing_public_key": identity["signing_public_key"]},
    })))
}

/// `GET /shared/{token}/media/{object}/chunks/{index}` (no account): ciphertext of a media
/// object the shared post references.
async fn chunk(
    State(s): State<AppState>,
    ip: ClientIp,
    Path((token, object, index)): Path<(String, String, i32)>,
) -> Result<Response> {
    let p = linked_post(&s, &ip, &token).await?;
    crate::media::shared_chunk(&s, &p.id, &object, index).await
}
