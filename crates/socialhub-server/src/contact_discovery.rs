//! Account preference and blinded hashing for saved-handle discovery.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::current,
    state::AppState,
};
use axum::{
    extract::{DefaultBodyLimit, State},
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Serialize};

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Preference {
    enabled: bool,
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route(
            "/settings/contact-discovery",
            get(preference).put(set_preference),
        )
        .route(
            "/contact-discovery/evaluate",
            post(evaluate).layer(DefaultBodyLimit::max(4096)),
        )
        .route(
            "/contact-discovery/permits",
            post(permits).layer(DefaultBodyLimit::max(4096)),
        )
}

async fn preference(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Preference>> {
    let actor = current(&s, &h).await?;
    Ok(Json(Preference {
        enabled: actor.contact_discovery,
    }))
}

async fn set_preference(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(input): ApiJson<Preference>,
) -> Result<Json<Preference>> {
    let actor = current(&s, &h).await?;
    let enabled = sqlx::query_scalar(
        "UPDATE accounts SET contact_discovery=$2 WHERE id=$1 RETURNING contact_discovery",
    )
    .bind(actor.id)
    .bind(input.enabled)
    .fetch_one(&s.pool)
    .await?;
    Ok(Json(Preference { enabled }))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct BlindRequest {
    blinded: Vec<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PermitRequest {
    epoch: u64,
    blinded: Vec<String>,
}

#[derive(Serialize)]
struct Evaluation {
    point: String,
    proof: String,
}

async fn evaluate(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(input): ApiJson<BlindRequest>,
) -> Result<Json<Vec<Evaluation>>> {
    let account = current(&s, &h).await?;
    let key = s.discovery_key.clone().ok_or_else(ApiError::unavailable)?;
    let device = crate::account_security::session_device(&s, &h)
        .await?
        .ok_or_else(|| ApiError::new(403, "device_unknown"))?;
    crate::limits::check_contact_discovery(&s, &account.id, &device, input.blinded.len() as u32)
        .await?;
    evaluate_points(key, input).await
}

async fn permits(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(input): ApiJson<PermitRequest>,
) -> Result<Json<Vec<Evaluation>>> {
    let account = current(&s, &h).await?;
    let schedule = s
        .discovery_permits
        .as_ref()
        .ok_or_else(ApiError::unavailable)?;
    let current_epoch = crate::contact_buckets::epoch(&s);
    if !(current_epoch..=current_epoch + 1).contains(&input.epoch) {
        return Err(ApiError::invalid("invalid_discovery_permit_epoch"));
    }
    let device = crate::account_security::session_device(&s, &h)
        .await?
        .ok_or_else(|| ApiError::new(403, "device_unknown"))?;
    use socialhub_crypto::contact_buckets::BUCKETS_PER_LOOKUP;
    let units = (input.blinded.len() * BUCKETS_PER_LOOKUP) as u32;
    crate::limits::check_contact_discovery(&s, &account.id, &device, units).await?;
    let key = schedule
        .key(input.epoch)
        .map_err(|_| ApiError::new(503, "contact_discovery_unavailable"))?;
    evaluate_points(
        std::sync::Arc::new(key),
        BlindRequest {
            blinded: input.blinded,
        },
    )
    .await
}

async fn evaluate_points(
    key: std::sync::Arc<socialhub_crypto::contact_discovery::DiscoveryKey>,
    input: BlindRequest,
) -> Result<Json<Vec<Evaluation>>> {
    let results = tokio::task::spawn_blocking(move || {
        input
            .blinded
            .iter()
            .map(|blinded| {
                let mut bytes = [0; 32];
                if STANDARD.decode_slice(blinded, &mut bytes).ok() != Some(bytes.len()) {
                    return Err(ApiError::invalid("invalid_discovery_element"));
                }
                let (point, proof) = key
                    .evaluate_blind(&bytes)
                    .map_err(|_| ApiError::invalid("invalid_discovery_element"))?;
                Ok(Evaluation {
                    point: STANDARD.encode(point),
                    proof: STANDARD.encode(proof),
                })
            })
            .collect::<Result<Vec<_>>>()
    })
    .await
    .map_err(|_| ApiError::new(503, "contact_discovery_unavailable"))??;
    Ok(Json(results))
}
