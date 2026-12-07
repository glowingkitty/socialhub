//! Profile picture likes and history (docs/specs/profile-picture-history.md).
//!
//! Every profile picture ever set has a `profile_pictures` row. The current public and private
//! pictures keep their files where `profile_images` says; when one is replaced it becomes a past
//! picture that keeps only its large variant (a plaintext object under its own key, or its
//! end-to-end encrypted media object), its check id and a visibility the owner chooses: `owner`
//! (default), `met` (active connections) or `everyone`. Likes belong to a picture; only its
//! owner learns who liked it. There are no comments: replies are end-to-end encrypted chat
//! messages that refer to the picture (clients only).
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::{current, current_device, opaque_id},
    state::{Account, AppState},
};
use axum::{
    body::Body,
    extract::{Path, Query, State},
    http::{header, HeaderMap},
    response::Response,
    routing::{get, post, put},
    Json, Router,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use chrono::{DateTime, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/people/{id}/profile-pictures", get(list))
        .route("/profile-pictures/{id}/image", get(image))
        .route("/profile-pictures/{id}/like", post(like).delete(unlike))
        .route("/profile-pictures/{id}/likes", get(likes))
        .route(
            "/me/profile-pictures/{id}",
            put(set_visibility).delete(delete),
        )
}

/// Past pictures listed for one viewer (newest first); older ones are not listed.
const MAX_LISTED: i64 = 100;
/// Largest variant accepted when an encrypted past picture is revealed (decoded bytes).
const MAX_VARIANT: usize = 4 * 1024 * 1024;

/// The plaintext object key of a past picture's large variant.
fn past_key(id: &str) -> String {
    format!("profile-picture-{id}-0")
}

/// How the viewer relates to the owner. `None` (from [`relation`]): blocked either way.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Viewer {
    Owner,
    Met,
    Other,
}

async fn relation(s: &AppState, owner: &str, viewer: Option<&Account>) -> Result<Option<Viewer>> {
    let Some(v) = viewer else {
        return Ok(Some(Viewer::Other));
    };
    if v.id == owner {
        return Ok(Some(Viewer::Owner));
    }
    let mut c = s.pool.acquire().await?;
    if crate::message_requests::blocked(&mut c, owner, &v.id).await? {
        return Ok(None);
    }
    Ok(Some(
        if crate::social::connected(&mut c, owner, &v.id).await? {
            Viewer::Met
        } else {
            Viewer::Other
        },
    ))
}

/// Who may see a picture (the spec's table).
fn visible(kind: &str, current: bool, visibility: &str, viewer: Viewer) -> bool {
    match (current, viewer) {
        (_, Viewer::Owner) => true,
        (true, v) => kind == "public" || v == Viewer::Met,
        (false, Viewer::Met) => matches!(visibility, "met" | "everyone"),
        (false, Viewer::Other) => visibility == "everyone",
    }
}

/// An optional signed-in device: signed-out visitors (public profile, share link) have none.
async fn optional_viewer(s: &AppState, h: &HeaderMap) -> Result<Option<Account>> {
    if h.contains_key("authorization") {
        Ok(Some(current_device(s, h).await?))
    } else {
        Ok(None)
    }
}

/// The id of the current picture of `kind`, creating its row for a picture saved before the
/// history existed (or by a path that didn't record it).
pub(crate) async fn current_id(s: &AppState, account: &str, kind: &str) -> Result<Option<String>> {
    let id: Option<String> = sqlx::query_scalar(
        "SELECT id FROM profile_pictures WHERE account_id=$1 AND kind=$2 AND retired_at IS NULL",
    )
    .bind(account)
    .bind(kind)
    .fetch_optional(&s.pool)
    .await?;
    if id.is_some() {
        return Ok(id);
    }
    let at: Option<DateTime<Utc>> =
        sqlx::query_scalar("SELECT updated_at FROM profile_images WHERE account_id=$1 AND kind=$2")
            .bind(account)
            .bind(kind)
            .fetch_optional(&s.pool)
            .await?;
    let Some(at) = at else { return Ok(None) };
    let id = uuid::Uuid::new_v4().to_string();
    sqlx::query("INSERT INTO profile_pictures(id,account_id,kind,set_at)VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING")
        .bind(&id)
        .bind(account)
        .bind(kind)
        .bind(at)
        .execute(&s.pool)
        .await?;
    sqlx::query_scalar(
        "SELECT id FROM profile_pictures WHERE account_id=$1 AND kind=$2 AND retired_at IS NULL",
    )
    .bind(account)
    .bind(kind)
    .fetch_optional(&s.pool)
    .await
    .map_err(Into::into)
}

/// The current picture of a kind as it was before a replacement: its check, objects (smallest
/// first), checked hashes and AI label. Read it before the new picture is written.
pub(crate) struct Replaced {
    pub check_id: String,
    pub objects: Vec<String>,
    pub hashes: Vec<String>,
    pub ai: bool,
}

pub(crate) async fn before_replace(
    s: &AppState,
    account: &str,
    kind: &str,
) -> Result<(Option<String>, Option<Replaced>)> {
    let id = current_id(s, account, kind).await?;
    let row: Option<(String, Vec<String>, Vec<String>, bool)> = sqlx::query_as(
        "SELECT p.check_id, p.objects, coalesce(c.sha256s,'{}'), p.ai FROM profile_images p
           LEFT JOIN image_checks c ON c.id=p.check_id WHERE p.account_id=$1 AND p.kind=$2",
    )
    .bind(account)
    .bind(kind)
    .fetch_optional(&s.pool)
    .await?;
    Ok((
        id,
        row.map(|(check_id, objects, hashes, ai)| Replaced {
            check_id,
            objects,
            hashes,
            ai,
        }),
    ))
}

/// Whether a new picture is the one it replaces: Reposition says so, and the same large file
/// (a three-size backfill, or the same picture uploaded again) is too.
pub(crate) fn same_picture(old: Option<&Replaced>, new_hashes: &[String], said: bool) -> bool {
    old.is_some_and(|o| said || (!o.hashes.is_empty() && o.hashes.last() == new_hashes.last()))
}

/// Plaintext copy of the replaced public picture's large variant under its own key. Call it
/// before the new picture's objects overwrite the current ones.
pub(crate) async fn keep_public_large(
    s: &AppState,
    id: &str,
    old: &Replaced,
) -> Result<Vec<String>> {
    let Some(large) = old.objects.last() else {
        return Ok(vec![]);
    };
    let bytes = s.objects.get(large).await?;
    s.objects.put(&past_key(id), &bytes).await?;
    Ok(vec![past_key(id)])
}

/// The slot of `kind` holds a new picture (`new_check`): the replaced one (`previous`, its id)
/// becomes a past picture with `kept` objects, visible only to the owner; a past picture with
/// the same check comes back as current (Restore previous picture); otherwise a new row.
/// Returns `(retired id, current id)`.
pub(crate) async fn replaced(
    s: &AppState,
    account: &str,
    kind: &str,
    previous: Option<(String, Replaced, Vec<String>)>,
    new_check: &str,
) -> Result<(Option<String>, String)> {
    let now = s.now();
    let mut tx = s.pool.begin().await?;
    let mut retired = None;
    if let Some((id, old, kept)) = previous {
        sqlx::query(
            "UPDATE profile_pictures SET retired_at=$2, check_id=$3, objects=$4, encrypted=$5, ai=$6, visibility='owner'
              WHERE id=$1 AND retired_at IS NULL",
        )
        .bind(&id)
        .bind(now)
        .bind(&old.check_id)
        .bind(&kept)
        .bind(kind == "private")
        .bind(old.ai)
        .execute(&mut *tx)
        .await?;
        retired = Some(id);
    }
    // Any other current row of this kind (an inconsistent state) is dropped.
    sqlx::query(
        "DELETE FROM profile_pictures WHERE account_id=$1 AND kind=$2 AND retired_at IS NULL",
    )
    .bind(account)
    .bind(kind)
    .execute(&mut *tx)
    .await?;
    let back: Option<String> = sqlx::query_scalar(
        "UPDATE profile_pictures SET retired_at=NULL, objects='{}', encrypted=false, visibility='owner'
          WHERE id=(SELECT id FROM profile_pictures WHERE account_id=$1 AND kind=$2 AND check_id=$3 AND retired_at IS NOT NULL LIMIT 1)
          RETURNING id",
    )
    .bind(account)
    .bind(kind)
    .bind(new_check)
    .fetch_optional(&mut *tx)
    .await?;
    let current = match back {
        Some(id) => id,
        None => {
            let id = uuid::Uuid::new_v4().to_string();
            sqlx::query(
                "INSERT INTO profile_pictures(id,account_id,kind,set_at)VALUES($1,$2,$3,$4)",
            )
            .bind(&id)
            .bind(account)
            .bind(kind)
            .bind(now)
            .execute(&mut *tx)
            .await?;
            id
        }
    };
    tx.commit().await?;
    Ok((retired, current))
}

/// Encrypted profile media among `ids` that nothing refers to any more go at once (a replaced
/// private picture keeps only its large variant).
pub(crate) async fn purge_unreferenced(s: &AppState, ids: &[String]) -> Result<()> {
    let gone: Vec<String> = sqlx::query_scalar(
        "SELECT x FROM unnest($1::text[]) x WHERE NOT EXISTS (SELECT 1 FROM profile_images i WHERE x=ANY(i.objects))
            AND NOT EXISTS (SELECT 1 FROM profile_pictures p WHERE x=ANY(p.objects))",
    )
    .bind(ids)
    .fetch_all(&s.pool)
    .await?;
    crate::media::purge(s, &gone).await
}

/// The current picture of `kind` was removed (Remove): it goes completely, with its likes.
pub(crate) async fn removed(s: &AppState, account: &str, kind: &str) -> Result<()> {
    sqlx::query(
        "DELETE FROM profile_pictures WHERE account_id=$1 AND kind=$2 AND retired_at IS NULL",
    )
    .bind(account)
    .bind(kind)
    .execute(&s.pool)
    .await?;
    Ok(())
}

/// A private profile media object a connection may not read: it belongs only to a past picture
/// its owner keeps to themselves.
pub(crate) async fn hidden_media(
    conn: &mut sqlx::PgConnection,
    object: &str,
    reader: &str,
    owner: &str,
) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM profile_pictures p WHERE $1=ANY(p.objects) AND p.account_id=$3 AND p.retired_at IS NOT NULL AND p.visibility='owner')
            AND NOT EXISTS(SELECT 1 FROM profile_images i WHERE $1=ANY(i.objects) AND i.account_id=$3 AND i.kind='private')
            AND $2<>$3",
    )
    .bind(object)
    .bind(reader)
    .bind(owner)
    .fetch_one(conn)
    .await?)
}

/// kind, retired_at, encrypted, objects, check_id
type OwnedPicture = (
    String,
    Option<DateTime<Utc>>,
    bool,
    Vec<String>,
    Option<String>,
);

type PictureRow = (
    String,
    String,
    Option<DateTime<Utc>>,
    bool,
    Vec<String>,
    String,
    Option<String>,
);

type Row = (
    String,
    String,
    String,
    DateTime<Utc>,
    Option<DateTime<Utc>>,
    Option<String>,
    bool,
    bool,
    String,
    i64,
    bool,
    i32,
);

/// The pictures of `owner` this viewer may see: current private, current public, then past ones
/// newest first.
async fn visible_pictures(
    s: &AppState,
    owner: &str,
    viewer: Option<&Account>,
) -> Result<Vec<Value>> {
    let Some(rel) = relation(s, owner, viewer).await? else {
        return Ok(vec![]);
    };
    // Make sure the current pictures have rows.
    for kind in ["private", "public"] {
        current_id(s, owner, kind).await?;
    }
    let me = viewer.map(|v| v.id.clone()).unwrap_or_default();
    let rows: Vec<Row> = sqlx::query_as(
        "SELECT p.id, p.account_id, p.kind, p.set_at, p.retired_at, p.check_id, p.encrypted,
                CASE WHEN p.retired_at IS NULL THEN coalesce(i.ai,false) ELSE p.ai END,
                p.visibility,
                (SELECT count(*) FROM profile_picture_likes l WHERE l.picture_id=p.id),
                EXISTS(SELECT 1 FROM profile_picture_likes l WHERE l.picture_id=p.id AND l.account_id=$2),
                CASE WHEN p.retired_at IS NULL THEN coalesce(cardinality(i.objects),0) ELSE 1 END
           FROM profile_pictures p
           LEFT JOIN profile_images i ON i.account_id=p.account_id AND i.kind=p.kind AND p.retired_at IS NULL
          WHERE p.account_id=$1 AND (p.retired_at IS NOT NULL OR i.account_id IS NOT NULL)
          ORDER BY p.retired_at IS NOT NULL, p.kind='public', p.retired_at DESC
          LIMIT $3",
    )
    .bind(owner)
    .bind(&me)
    .bind(MAX_LISTED + 2)
    .fetch_all(&s.pool)
    .await?;
    let mut out = vec![];
    for (
        id,
        _,
        kind,
        set_at,
        retired_at,
        check_id,
        encrypted,
        ai,
        visibility,
        count,
        liked,
        sizes,
    ) in rows
    {
        let current = retired_at.is_none();
        if !visible(&kind, current, &visibility, rel) {
            continue;
        }
        let encrypted = encrypted || (current && kind == "private");
        let mut v = json!({
            "id": id, "kind": kind, "current": current, "encrypted": encrypted,
            "sizes": sizes, "ai": ai && !(current && kind == "private"),
            "set_at": set_at.timestamp_millis(),
            "retired_at": retired_at.map(|t| t.timestamp_millis()),
            "likes": count, "liked": liked,
        });
        if encrypted {
            v["check_id"] = json!(check_id.or(if current {
                sqlx::query_scalar(
                    "SELECT check_id FROM profile_images WHERE account_id=$1 AND kind='private'",
                )
                .bind(owner)
                .fetch_optional(&s.pool)
                .await?
            } else {
                None
            }));
        }
        if rel == Viewer::Owner {
            v["visibility"] = json!(if current {
                if kind == "public" {
                    "everyone"
                } else {
                    "met"
                }
            } else {
                visibility.as_str()
            });
        }
        out.push(v);
    }
    Ok(out)
}

async fn list(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    opaque_id(&id)?;
    let viewer = optional_viewer(&s, &h).await?;
    let pictures = visible_pictures(&s, &id, viewer.as_ref()).await?;
    Ok(Json(json!({ "pictures": pictures })))
}

/// One picture and whether the viewer may see it: `(owner, kind, current, encrypted, objects)`.
type Picture = (
    String,
    String,
    bool,
    bool,
    Vec<String>,
    String,
    Option<String>,
);
async fn readable(s: &AppState, id: &str, viewer: Option<&Account>) -> Result<(Viewer, Picture)> {
    opaque_id(id)?;
    let row: Option<PictureRow> = sqlx::query_as(
        "SELECT account_id, kind, retired_at, encrypted, objects, visibility, check_id FROM profile_pictures WHERE id=$1",
    )
    .bind(id)
    .fetch_optional(&s.pool)
    .await?;
    let (owner, kind, retired, encrypted, objects, visibility, check) =
        row.ok_or_else(ApiError::unavailable)?;
    let current = retired.is_none();
    let rel = relation(s, &owner, viewer)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if !visible(&kind, current, &visibility, rel) {
        return Err(ApiError::unavailable());
    }
    let encrypted = encrypted || (current && kind == "private");
    Ok((
        rel,
        (owner, kind, current, encrypted, objects, visibility, check),
    ))
}

#[derive(Deserialize)]
struct SizeQuery {
    #[serde(default)]
    size: Option<String>,
}

fn image_response(bytes: Vec<u8>) -> Result<Response> {
    let mime = if bytes.starts_with(b"RIFF") {
        "image/webp"
    } else {
        "image/jpeg"
    };
    Response::builder()
        .header(header::CONTENT_TYPE, mime)
        .body(Body::from(bytes))
        .map_err(|_| ApiError::new(500, "internal_error"))
}

/// A plaintext picture's bytes: the current public one in the asked size, a past one always its
/// large variant (the only one kept).
async fn image(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    Query(q): Query<SizeQuery>,
) -> Result<Response> {
    let viewer = optional_viewer(&s, &h).await?;
    let (_, (owner, kind, current, encrypted, objects, _, _)) =
        readable(&s, &id, viewer.as_ref()).await?;
    if encrypted {
        return Err(ApiError::unavailable());
    }
    let key = if current {
        let objects: Vec<String> = sqlx::query_scalar(
            "SELECT objects FROM profile_images WHERE account_id=$1 AND kind=$2",
        )
        .bind(&owner)
        .bind(&kind)
        .fetch_optional(&s.pool)
        .await?
        .ok_or_else(ApiError::unavailable)?;
        objects
            .get(crate::profile_images::variant_index(
                q.size.as_deref(),
                objects.len(),
            ))
            .cloned()
    } else {
        objects.last().cloned()
    };
    image_response(
        s.objects
            .get(&key.ok_or_else(ApiError::unavailable)?)
            .await?,
    )
}

async fn like(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let (rel, _) = readable(&s, &id, Some(&a)).await?;
    if rel == Viewer::Owner {
        return Err(ApiError::new(409, "own_picture"));
    }
    sqlx::query("INSERT INTO profile_picture_likes(picture_id,account_id,created_at)VALUES($1,$2,$3) ON CONFLICT DO NOTHING")
        .bind(&id)
        .bind(&a.id)
        .bind(s.now())
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"liked": true})))
}

async fn unlike(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    sqlx::query("DELETE FROM profile_picture_likes WHERE picture_id=$1 AND account_id=$2")
        .bind(&id)
        .bind(&a.id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"liked": false})))
}

/// Who liked one of your pictures, newest first (owner only). People you blocked or who blocked
/// you are left out.
async fn likes(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let (rel, _) = readable(&s, &id, Some(&a)).await?;
    if rel != Viewer::Owner {
        return Err(ApiError::unavailable());
    }
    let rows: Vec<(String, String, DateTime<Utc>)> = sqlx::query_as(
        "SELECT l.account_id, a.username, l.created_at FROM profile_picture_likes l JOIN accounts a ON a.id=l.account_id
          WHERE l.picture_id=$1 AND NOT EXISTS (SELECT 1 FROM account_blocks b
                WHERE (b.blocker_id=$2 AND b.blocked_id=l.account_id) OR (b.blocker_id=l.account_id AND b.blocked_id=$2))
          ORDER BY l.created_at DESC LIMIT 500",
    )
    .bind(&id)
    .bind(&a.id)
    .fetch_all(&s.pool)
    .await?;
    let likes: Vec<Value> = rows
        .into_iter()
        .map(|(id, username, at)| json!({"account_id": id, "username": username, "at": at.timestamp_millis()}))
        .collect();
    Ok(Json(json!({ "likes": likes })))
}

/// One of the owner's own past pictures: `(kind, encrypted, objects, check id)`.
async fn own_past(
    s: &AppState,
    account: &str,
    id: &str,
) -> Result<(String, bool, Vec<String>, Option<String>)> {
    opaque_id(id)?;
    let row: Option<OwnedPicture> = sqlx::query_as(
        "SELECT kind, retired_at, encrypted, objects, check_id FROM profile_pictures WHERE id=$1 AND account_id=$2",
    )
    .bind(id)
    .bind(account)
    .fetch_optional(&s.pool)
    .await?;
    let (kind, retired, encrypted, objects, check) = row.ok_or_else(ApiError::unavailable)?;
    if retired.is_none() {
        return Err(ApiError::new(409, "picture_current"));
    }
    Ok((kind, encrypted, objects, check))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct VisibilityUpdate {
    visibility: String,
    /// Revealing an encrypted past picture: its large variant in plaintext (base64), the exact
    /// bytes its check passed.
    #[serde(default)]
    variants: Option<Vec<String>>,
}

async fn set_visibility(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<VisibilityUpdate>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !matches!(d.visibility.as_str(), "owner" | "met" | "everyone") {
        return Err(ApiError::invalid("invalid_visibility"));
    }
    let (_, encrypted, objects, check) = own_past(&s, &a.id, &id).await?;
    if encrypted && d.visibility == "everyone" {
        crate::strikes::check_not_suspended(&s, &a).await?;
        let variant = d
            .variants
            .as_deref()
            .and_then(|v| v.last())
            .ok_or_else(|| ApiError::new(409, "picture_reveal_required"))?;
        let bytes = STANDARD
            .decode(variant)
            .ok()
            .filter(|b| !b.is_empty() && b.len() <= MAX_VARIANT)
            .ok_or_else(|| ApiError::invalid("invalid_image"))?;
        let hashes: Vec<String> = sqlx::query_scalar(
            "SELECT sha256s FROM image_checks WHERE id=$1 AND account_id=$2 AND ok",
        )
        .bind(check.as_deref().unwrap_or(""))
        .bind(&a.id)
        .fetch_optional(&s.pool)
        .await?
        .unwrap_or_default();
        if hashes.last() != Some(&format!("{:x}", Sha256::digest(&bytes))) {
            return Err(ApiError::new(409, "image_not_checked"));
        }
        // Known CSAM matching runs again on the plaintext (never skipped).
        let rendition = crate::moderation::rendition(&bytes)
            .ok_or_else(|| ApiError::invalid("invalid_image"))?;
        let images = vec![rendition];
        let csam = crate::csam::check(&s.settings.csam, &images).await;
        if csam.matched {
            crate::csam::handle_match(
                &s,
                &crate::csam::Subject {
                    account: &a.id,
                    context: "private_profile_image",
                    reference: &id,
                },
                &images,
                &csam,
            )
            .await?;
            crate::media::purge(&s, &objects).await?;
            sqlx::query("DELETE FROM profile_pictures WHERE id=$1")
                .bind(&id)
                .execute(&s.pool)
                .await?;
            return Err(ApiError::new(422, "image_not_allowed"));
        }
        if csam.unavailable {
            crate::provider_health::failed(
                &s,
                "csam",
                "unavailable",
                "a hash provider gave no answer",
            )
            .await;
            return Err(ApiError::new(503, "image_check_unavailable"));
        }
        s.objects.put(&past_key(&id), &bytes).await?;
        sqlx::query("UPDATE profile_pictures SET objects=$2, encrypted=false, visibility='everyone' WHERE id=$1")
            .bind(&id)
            .bind(vec![past_key(&id)])
            .execute(&s.pool)
            .await?;
        purge_unreferenced(&s, &objects).await?;
        return Ok(Json(
            json!({"id": id, "visibility": "everyone", "encrypted": false}),
        ));
    }
    sqlx::query("UPDATE profile_pictures SET visibility=$2 WHERE id=$1")
        .bind(&id)
        .bind(&d.visibility)
        .execute(&s.pool)
        .await?;
    Ok(Json(
        json!({"id": id, "visibility": d.visibility, "encrypted": encrypted}),
    ))
}

/// Delete a past picture completely: its file or encrypted media and its likes. A kept verified
/// picture (Restore previous picture) that is the same picture goes too.
async fn delete(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let (_, encrypted, objects, _) = own_past(&s, &a.id, &id).await?;
    sqlx::query("DELETE FROM profile_pictures WHERE id=$1")
        .bind(&id)
        .execute(&s.pool)
        .await?;
    if encrypted {
        let kept: Option<Vec<String>> = sqlx::query_scalar(
            "SELECT objects FROM profile_images WHERE account_id=$1 AND kind=$2 AND objects && $3",
        )
        .bind(&a.id)
        .bind(crate::verification::PREVIOUS_KIND)
        .bind(&objects)
        .fetch_optional(&s.pool)
        .await?;
        let mut gone = objects.clone();
        if let Some(previous) = kept {
            crate::verification::forget_previous(&s, &a.id).await?;
            gone.extend(previous);
        }
        purge_unreferenced(&s, &gone).await?;
    } else {
        for o in &objects {
            let _ = s.objects.delete(o).await;
        }
    }
    Ok(Json(json!({"deleted": id})))
}

#[cfg(test)]
mod tests {
    use super::{visible, Viewer};

    #[test]
    fn visibility_follows_the_table() {
        // Current pictures.
        assert!(visible("public", true, "owner", Viewer::Other));
        assert!(!visible("private", true, "owner", Viewer::Other));
        assert!(visible("private", true, "owner", Viewer::Met));
        // Past pictures.
        for v in [Viewer::Owner, Viewer::Met, Viewer::Other] {
            assert!(visible("public", false, "everyone", v));
        }
        assert!(visible("private", false, "owner", Viewer::Owner));
        assert!(!visible("private", false, "owner", Viewer::Met));
        assert!(visible("private", false, "met", Viewer::Met));
        assert!(!visible("public", false, "met", Viewer::Other));
    }
}
