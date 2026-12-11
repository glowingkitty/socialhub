//! Account preference for saved-handle discovery.
use crate::{api::ApiJson, error::Result, security::current, state::AppState};
use axum::{extract::State, http::HeaderMap, routing::get, Json, Router};
use serde::{Deserialize, Serialize};

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Preference {
    enabled: bool,
}

pub fn router() -> Router<AppState> {
    Router::new().route(
        "/settings/contact-discovery",
        get(preference).put(set_preference),
    )
}

async fn preference(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Preference>> {
    let actor = current(&s, &h).await?;
    let enabled = sqlx::query_scalar("SELECT contact_discovery FROM accounts WHERE id=$1")
        .bind(actor.id)
        .fetch_one(&s.pool)
        .await?;
    Ok(Json(Preference { enabled }))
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
