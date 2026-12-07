//! Recipient-bound, expiring device approval. Polling does not consume approval.
use crate::api::ApiJson;
use crate::{
    error::{ApiError, Result},
    limits::{self, ClientIp},
    security::{self},
    state::{public, Account},
    AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use chrono::{DateTime, Duration, Utc};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use sqlx::{FromRow, PgConnection};
use subtle::ConstantTimeEq;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/pairing", post(create))
        .route("/pairing/lookup", post(lookup))
        .route("/pairing/{pair_id}", get(status))
        .route("/pairing/{pair_id}/complete", post(complete))
        .route("/pairing/{pair_id}/approve", post(approve))
}

#[derive(FromRow)]
struct Pair {
    id: String,
    receiving_public_key: String,
    poll_token_hash: String,
    account_id: Option<String>,
    approved_packet: Option<Value>,
    expires_at: DateTime<Utc>,
    claimed: bool,
}

async fn locked(conn: &mut PgConnection, id: &str) -> Result<Pair> {
    security::opaque_id(id)?;
    sqlx::query_as::<_, Pair>("SELECT * FROM device_pairs WHERE id=$1 FOR UPDATE")
        .bind(id)
        .fetch_optional(conn)
        .await?
        .ok_or_else(ApiError::unavailable)
}

fn authorize(pair: &Pair, headers: &HeaderMap) -> Result<()> {
    let token = headers
        .get("x-pair-token")
        .and_then(|v| v.to_str().ok())
        .ok_or_else(|| ApiError::invalid("missing_pair_token"))?;
    let hash = hex::encode(Sha256::digest(token.as_bytes()));
    if pair.expires_at <= Utc::now()
        || !bool::from(pair.poll_token_hash.as_bytes().ct_eq(hash.as_bytes()))
    {
        return Err(ApiError::unavailable());
    }
    Ok(())
}

/// Whether the request carries a device link a signed-in device approved for `account_id`
/// (`X-Pair-Id` and `X-Pair-Token` on `/auth/finish`): that sign-in is a strong one.
pub async fn approved_for(
    conn: &mut PgConnection,
    account_id: &str,
    headers: &HeaderMap,
) -> Result<bool> {
    let Some(id) = headers.get("x-pair-id").and_then(|v| v.to_str().ok()) else {
        return Ok(false);
    };
    if security::opaque_id(id).is_err() {
        return Ok(false);
    }
    let pair = sqlx::query_as::<_, Pair>("SELECT * FROM device_pairs WHERE id=$1")
        .bind(id)
        .fetch_optional(&mut *conn)
        .await?;
    Ok(pair.is_some_and(|pair| {
        authorize(&pair, headers).is_ok()
            && pair.account_id.as_deref() == Some(account_id)
            && (pair.approved_packet.is_some() || pair.claimed)
    }))
}

async fn create(
    State(state): State<AppState>,
    ip: ClientIp,
    ApiJson(data): ApiJson<Value>,
) -> Result<Json<Value>> {
    // No session: counted per client address (a keyed hash).
    limits::check(
        &state,
        &[limits::Subject {
            scope: "pairing-create",
            who: &ip.key(),
            window: &state.settings.limits.lookups.pairing_creates,
        }],
        "rate_limited",
    )
    .await?;
    if !data
        .as_object()
        .is_some_and(|m| m.len() == 1 && m.contains_key("receiving_public_key"))
    {
        return Err(ApiError::invalid("invalid_request"));
    }
    let key = data["receiving_public_key"]
        .as_str()
        .ok_or_else(|| ApiError::invalid("invalid_encoded_value"))?;
    // An X-Wing key (1,216 bytes) from current clients, or a legacy X25519 key (32 bytes).
    let size = security::binary(&data["receiving_public_key"], None)?.len();
    if size != 32 && size != socialhub_crypto::pq::XWING_PUBLIC {
        return Err(ApiError::invalid("invalid_encoded_value"));
    }
    let token = security::random_token();
    let id = security::uid();
    let digest =
        security::digest(&json!({"purpose":"device-pair","pair_id":id,"receiving_public_key":key}));
    sqlx::query("INSERT INTO device_pairs (id, receiving_public_key, poll_token_hash, expires_at, claimed, match_code) VALUES ($1,$2,$3,$4,false,$5)")
        .bind(&id).bind(key).bind(hex::encode(Sha256::digest(token.as_bytes())))
        .bind(Utc::now()+Duration::minutes(5)).bind(&digest[..12]).execute(&state.pool).await?;
    Ok(Json(json!({"id":id,"poll_token":token,"expires_in":300})))
}

async fn lookup(
    State(state): State<AppState>,
    ip: ClientIp,
    headers: HeaderMap,
    ApiJson(data): ApiJson<Value>,
) -> Result<Json<Value>> {
    let account = security::current(&state, &headers).await?;
    let window = &state.settings.limits.lookups.pairing_lookups;
    limits::check_actor(
        &state,
        &account,
        &ip,
        "pairing-lookup",
        window,
        window,
        "rate_limited",
    )
    .await?;
    // A link carries only a commitment to an X-Wing pairing key: the approving device fetches
    // the key by pairing id and checks it against the link (client-core `resolve_pair_key`).
    if let Some(id) = data.get("pair_id") {
        if !security::exact(&data, &["pair_id"]) {
            return Err(ApiError::invalid("invalid_request"));
        }
        let id = security::opaque_id(id.as_str().unwrap_or_default())?;
        let key: Option<String> = sqlx::query_scalar(
            "SELECT receiving_public_key FROM device_pairs
             WHERE id=$1 AND NOT claimed AND approved_packet IS NULL AND expires_at > now()",
        )
        .bind(id)
        .fetch_optional(&state.pool)
        .await?;
        let key = key.ok_or_else(ApiError::unavailable)?;
        return Ok(Json(json!({"pair_id":id,"receiving_public_key":key})));
    }
    let code = data["code"]
        .as_str()
        .filter(|value| value.len() <= 24)
        .ok_or_else(|| ApiError::invalid("invalid_pair_code"))?
        .replace([' ', '-'], "")
        .to_ascii_lowercase();
    if code.len() != 12 || !code.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        return Err(ApiError::invalid("invalid_pair_code"));
    }
    let mut matches = sqlx::query_as::<_, (String, String)>(
        "SELECT id, receiving_public_key FROM device_pairs
         WHERE match_code=$1 AND NOT claimed AND approved_packet IS NULL AND expires_at > now() LIMIT 2",
    )
    .bind(code)
    .fetch_all(&state.pool)
    .await?;
    if matches.len() != 1 {
        return Err(ApiError::unavailable());
    }
    let (id, key) = matches.pop().expect("single match");
    Ok(Json(json!({"pair_id":id,"receiving_public_key":key})))
}

async fn status(
    State(state): State<AppState>,
    Path(id): Path<String>,
    headers: HeaderMap,
) -> Result<Json<Value>> {
    let mut tx = state.pool.begin().await?;
    let pair = locked(&mut tx, &id).await?;
    authorize(&pair, &headers)?;
    if pair.claimed {
        return Err(ApiError::unavailable());
    }
    let Some(packet) = pair.approved_packet else {
        return Ok(Json(json!({"state":"pending"})));
    };
    let account = sqlx::query_as::<_, Account>("SELECT * FROM accounts WHERE id=$1")
        .bind(pair.account_id)
        .fetch_one(&mut *tx)
        .await?;
    Ok(Json(
        json!({"state":"approved","packet":packet,"account":public(&account)}),
    ))
}

async fn complete(
    State(state): State<AppState>,
    Path(id): Path<String>,
    headers: HeaderMap,
) -> Result<Json<Value>> {
    let mut tx = state.pool.begin().await?;
    let pair = locked(&mut tx, &id).await?;
    authorize(&pair, &headers)?;
    if pair.approved_packet.is_none() && !pair.claimed {
        return Err(ApiError::new(409, "approval_pending"));
    }
    sqlx::query("UPDATE device_pairs SET claimed=true,approved_packet=NULL WHERE id=$1")
        .bind(id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"completed":true})))
}

async fn approve(
    State(state): State<AppState>,
    Path(id): Path<String>,
    headers: HeaderMap,
    ApiJson(data): ApiJson<Value>,
) -> Result<Json<Value>> {
    let a = security::current(&state, &headers).await?;
    if !data
        .as_object()
        .is_some_and(|m| m.len() == 2 && m.contains_key("message") && m.contains_key("signature"))
        || !data["message"].is_object()
        || !data["signature"].as_str().is_some_and(|s| s.len() <= 128)
    {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut tx = state.pool.begin().await?;
    let pair = locked(&mut tx, &id).await?;
    if pair.expires_at <= Utc::now() || pair.claimed || pair.approved_packet.is_some() {
        return Err(ApiError::unavailable());
    }
    let m = &data["message"];
    let expected = json!({"purpose":"device-pair-approval","pair_id":pair.id,"account_id":a.id,"receiving_public_key":pair.receiving_public_key});
    if !m
        .as_object()
        .is_some_and(|v| v.len() == 2 && v.contains_key("context") && v.contains_key("envelope"))
        || m["context"] != expected
    {
        return Err(ApiError::invalid("wrong_pair_context"));
    }
    security::envelope(&m["envelope"], true)?;
    security::verify(
        &a.signing_public_key,
        m,
        data["signature"].as_str().unwrap(),
    )?;
    // The approving device hands its key material (encrypted to the new device) over.
    crate::key_release::audit(&mut tx, &a.id, "pairing", "released", &headers).await?;
    sqlx::query("UPDATE device_pairs SET account_id=$1,approved_packet=$2 WHERE id=$3")
        .bind(&a.id)
        .bind(data)
        .bind(id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    // The approving device is named: the new one hasn't said what it is yet.
    crate::account_security::alert(
        &state,
        &a.id,
        crate::account_security::Alert::KeyRelease,
        &crate::account_security::platform(&headers),
        Some("pairing"),
    )
    .await;
    Ok(Json(json!({"approved":true})))
}
