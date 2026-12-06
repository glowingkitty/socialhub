//! Profile links (docs/specs/profile-links.md, owner decision 6 Dec 2026).
//!
//! `<web>/u/<account id>#c=<code>&f=<fingerprint>`: the public profile link with one stable,
//! secret code per account. The code is derived on the owner's devices from their master key and
//! a version (client core `invite_links::link_token`); the server keeps only its SHA-256 hash
//! (`invite_links` table). It never expires; a reset stores the next version, so old links stop
//! at once.
//!
//! Anyone holding the code, guests included and without signing up, sees the owner's public
//! profile (also when they hide from People discovery) and may start a normal end-to-end
//! encrypted 1:1 chat with them: `link_chats` allows that pair's chat and peer cards. It never
//! makes them connected ("met"). Without the code, a public profile only takes message requests
//! from signed-up accounts (docs/specs/message-requests.md).
//!
//! Abuse: new link chats are rate limited per sender (guests also per address) and per owner
//! (`limits.profile_links`); the owner can block (a blocked sender's chat stays hidden, as for
//! any 1:1 chat) and reset the code.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    invite_links::{token_hash, valid_token},
    limits::{self, ClientIp, Subject},
    security::{current, current_device, opaque_id},
    state::{public, Account, AppState},
};
use axum::{
    extract::State,
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/profile-link", get(own).post(create))
        .route("/profile-links/inspect", post(inspect))
        .route("/profile-links/chat", post(chat))
        .route("/profile-links/chats", get(chats))
}

/// The people this account shares a profile link chat with: `{"sent":[owner ids],
/// "received":[sender ids]}`. Devices send their peer card to `sent` owners (the name they
/// introduced themselves with), and to `received` senders only after "Share my private profile".
async fn chats(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let rows: Vec<(String, String)> = sqlx::query_as(
        "SELECT sender_id, owner_id FROM link_chats WHERE sender_id=$1 OR owner_id=$1 ORDER BY created_at",
    )
    .bind(&a.id)
    .fetch_all(&s.pool)
    .await?;
    let (mut sent, mut received) = (vec![], vec![]);
    for (sender, owner) in rows {
        if sender == a.id {
            sent.push(owner);
        } else {
            received.push(sender);
        }
    }
    Ok(Json(json!({"sent": sent, "received": received})))
}

/// The signed-in account's code version: `{"link":{"version"}|null}`.
async fn own(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let version: Option<i32> =
        sqlx::query_scalar("SELECT version FROM invite_links WHERE owner_id=$1")
            .bind(&a.id)
            .fetch_optional(&s.pool)
            .await?;
    Ok(Json(
        json!({"link": version.map(|v| json!({"version": v}))}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Create {
    version: i32,
    token_hash: String,
}
/// Store the next code version (the first link, or a reset). `version` must be the stored
/// version plus one, so two devices resetting at once cannot both win.
async fn create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Create>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if d.token_hash.len() != 64 || !d.token_hash.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(ApiError::invalid("invalid_token_hash"));
    }
    limits::check(
        &s,
        &[Subject {
            scope: "profile_link",
            who: &a.id,
            window: &s.settings.limits.profile_links.resets,
        }],
        "profile_link_rate_limited",
    )
    .await?;
    let mut tx = s.pool.begin().await?;
    let current: Option<i32> =
        sqlx::query_scalar("SELECT version FROM invite_links WHERE owner_id=$1 FOR UPDATE")
            .bind(&a.id)
            .fetch_optional(&mut *tx)
            .await?;
    if d.version != current.unwrap_or(0) + 1 {
        return Err(ApiError::new(409, "profile_link_version"));
    }
    sqlx::query(
        "INSERT INTO invite_links(owner_id,version,token_hash,expires_at) VALUES($1,$2,$3,NULL)
         ON CONFLICT (owner_id) DO UPDATE SET version=excluded.version, token_hash=excluded.token_hash,
         expires_at=NULL, created_at=now()",
    )
    .bind(&a.id)
    .bind(d.version)
    .bind(d.token_hash.to_ascii_lowercase())
    .execute(&mut *tx)
    .await
    .map_err(|_| ApiError::new(409, "profile_link_version"))?;
    tx.commit().await?;
    Ok(Json(json!({"link": {"version": d.version}})))
}

/// The owner and version of a current code, or `404 profile_link_unavailable` (unknown, reset,
/// or a pre-0049 link that has expired and was never reissued).
async fn link_owner(s: &AppState, token: &str, owner: Option<&str>) -> Result<(String, i32)> {
    let gone = || ApiError::new(404, "profile_link_unavailable");
    if !valid_token(token) {
        return Err(gone());
    }
    let (id, version): (String, i32) = sqlx::query_as(
        "SELECT owner_id, version FROM invite_links
         WHERE token_hash=$1 AND (expires_at IS NULL OR expires_at>$2)",
    )
    .bind(token_hash(token))
    .bind(s.now())
    .fetch_optional(&s.pool)
    .await?
    .ok_or_else(gone)?;
    // The link names its owner; a code that belongs to someone else is no link at all.
    if owner.is_some_and(|o| o != id) {
        return Err(gone());
    }
    Ok((id, version))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Inspect {
    token: String,
    /// The account id from the link's path (`/u/<id>`); old `/i/<token>` links have none.
    #[serde(default)]
    owner_id: Option<String>,
}
/// Open a link: `{"owner_id","own","profile","owner"}` where `profile` is the owner's public
/// profile (as in People) and `owner` their public identity, which the device checks against the
/// link's fingerprint before it starts a chat. No session needed.
async fn inspect(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<Inspect>,
) -> Result<Json<Value>> {
    if let Some(id) = &d.owner_id {
        opaque_id(id)?;
    }
    let viewer = crate::directory::viewer(&s, &h).await?;
    limits::check(
        &s,
        &[Subject {
            scope: "profile-link-inspect",
            who: &ip.key(),
            window: &s.settings.limits.profile_links.inspects,
        }],
        "profile_link_rate_limited",
    )
    .await?;
    let (owner, _) = link_owner(&s, &d.token, d.owner_id.as_deref()).await?;
    if viewer.as_ref().is_some_and(|v| v.id == owner) {
        return Ok(Json(
            json!({"owner_id": owner, "own": true, "profile": null}),
        ));
    }
    let profile = crate::directory::linked(&s, viewer.as_ref().map(|v| v.id.as_str()), &owner)
        .await?
        .ok_or_else(|| ApiError::new(404, "profile_link_unavailable"))?;
    let identity: Account = sqlx::query_as("SELECT * FROM accounts WHERE id=$1")
        .bind(&owner)
        .fetch_one(&s.pool)
        .await?;
    Ok(Json(
        json!({"owner_id": owner, "own": false, "profile": profile, "owner": public(&identity)}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct StartChat {
    token: String,
    #[serde(default)]
    owner_id: Option<String>,
}
/// Allow a 1:1 chat with the link's owner: `{"owner","version","new"}` (`owner`: their public
/// identity, checked by the device against the link's fingerprint). The device then creates the
/// chat as usual (`POST /chats`). Calling again changes nothing and is not counted.
async fn chat(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<StartChat>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if let Some(id) = &d.owner_id {
        opaque_id(id)?;
    }
    let (owner_id, version) = link_owner(&s, &d.token, d.owner_id.as_deref()).await?;
    if owner_id == a.id {
        return Err(ApiError::new(409, "own_profile_link"));
    }
    // Suspended, blocked (either way) or otherwise unavailable owners: the same answer as a
    // link that doesn't work.
    if crate::directory::linked(&s, Some(&a.id), &owner_id)
        .await?
        .is_none()
    {
        return Err(ApiError::new(404, "profile_link_unavailable"));
    }
    let owner: Account = sqlx::query_as("SELECT * FROM accounts WHERE id=$1")
        .bind(&owner_id)
        .fetch_one(&s.pool)
        .await?;
    let known: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM link_chats WHERE sender_id=$1 AND owner_id=$2)",
    )
    .bind(&a.id)
    .bind(&owner_id)
    .fetch_one(&s.pool)
    .await?;
    if known {
        return Ok(Json(
            json!({"owner": public(&owner), "version": version, "new": false}),
        ));
    }
    let l = &s.settings.limits.profile_links;
    limits::check(
        &s,
        &[Subject {
            scope: "profile-link-owner",
            who: &owner_id,
            window: &l.chats_per_owner,
        }],
        "profile_link_busy",
    )
    .await?;
    let window = if a.anonymous() {
        &l.guest_chats
    } else {
        &l.account_chats
    };
    limits::check_actor(
        &s,
        &a,
        &ip,
        "profile-link-chat",
        window,
        &l.guest_chats_per_ip,
        "profile_link_rate_limited",
    )
    .await?;
    sqlx::query(
        "INSERT INTO link_chats(sender_id,owner_id,link_version) VALUES($1,$2,$3)
         ON CONFLICT (sender_id,owner_id) DO NOTHING",
    )
    .bind(&a.id)
    .bind(&owner_id)
    .bind(version)
    .execute(&s.pool)
    .await?;
    Ok(Json(
        json!({"owner": public(&owner), "version": version, "new": true}),
    ))
}

/// Whether `a` and `b` share a profile link chat (either started it).
pub(crate) async fn linked_pair(conn: &mut sqlx::PgConnection, a: &str, b: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM link_chats WHERE (sender_id=$1 AND owner_id=$2) OR (sender_id=$2 AND owner_id=$1))",
    )
    .bind(a)
    .bind(b)
    .fetch_one(conn)
    .await?)
}
