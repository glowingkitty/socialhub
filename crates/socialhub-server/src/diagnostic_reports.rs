//! User-consented operational reports, separate from moderation evidence and account data.
use crate::{
    api::ApiJson,
    audit::{self, Operator},
    error::{ApiError, Result},
    limits::{self, ClientIp, Subject, Window},
    security::keyed,
    state::AppState,
};
use axum::{
    extract::{DefaultBodyLimit, State},
    routing::post,
    Json, Router,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sqlx::Row;
use uuid::Uuid;

const MAX_REQUEST: usize = 5 * 1024 * 1024;
const MAX_SCREENSHOT: usize = 2 * 1024 * 1024;
const MAX_ENTRIES: usize = 16_000;
const FIELD_COUNTS: [usize; 19] = [0, 4, 2, 1, 3, 1, 2, 4, 4, 3, 3, 2, 7, 3, 6, 3, 3, 4, 3];
const MAX_VALUE: u64 = (1 << 48) - 1;

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Report {
    id: String,
    description: String,
    entries: Vec<Vec<u64>>,
    screenshot: Option<String>,
}

fn invalid() -> ApiError {
    ApiError::invalid("invalid_diagnostic_report")
}

fn report_id(value: &str) -> Result<Uuid> {
    Uuid::parse_str(value)
        .ok()
        .filter(|id| id.get_version_num() == 4 && id.to_string() == value)
        .ok_or_else(invalid)
}

fn valid_entry(entry: &[u64]) -> bool {
    let [time, kind, fields @ ..] = entry else {
        return false;
    };
    let Some(count) = usize::try_from(*kind)
        .ok()
        .and_then(|kind| FIELD_COUNTS.get(kind))
    else {
        return false;
    };
    *kind != 0
        && *time != 0
        && *time <= MAX_VALUE
        && fields.len() == *count
        && fields.iter().all(|field| *field <= MAX_VALUE)
}

impl Report {
    fn validate(&self) -> Result<()> {
        if self.description.trim().is_empty()
            || self.description.chars().count() > 2000
            || self.entries.len() > MAX_ENTRIES
            || self.entries.iter().any(|entry| !valid_entry(entry))
        {
            return Err(invalid());
        }
        if let Some(image) = &self.screenshot {
            if image.len() > MAX_SCREENSHOT.div_ceil(3) * 4 {
                return Err(invalid());
            }
            let bytes = STANDARD.decode(image).map_err(|_| invalid())?;
            if bytes.len() > MAX_SCREENSHOT
                || !(bytes.starts_with(b"\x89PNG\r\n\x1a\n") || bytes.starts_with(b"\xff\xd8\xff"))
            {
                return Err(invalid());
            }
        }
        Ok(())
    }
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/diagnostic-reports", post(create))
        .layer(DefaultBodyLimit::max(MAX_REQUEST))
}

fn encryption_key() -> Vec<u8> {
    hex::decode(keyed("diagnostic-reports-at-rest-v1", "")).expect("32-byte HMAC")
}

fn context(id: Uuid) -> Value {
    json!({"purpose": "diagnostic-report-v1", "id": id.to_string()})
}

async fn create(
    State(state): State<AppState>,
    ip: ClientIp,
    ApiJson(report): ApiJson<Report>,
) -> Result<Json<Value>> {
    let id = report_id(&report.id)?;
    report.validate()?;
    let payload = serde_json::to_string(&report).map_err(|_| invalid())?;
    // A retry can get its receipt even if the request that committed the row lost its response.
    let fingerprint = keyed("diagnostic-report-retry-v1", &payload);
    let lookup = sqlx::query_scalar::<_, String>(
        "SELECT fingerprint FROM diagnostic_reports WHERE id=$1::text::uuid",
    )
    .bind(id.to_string())
    .fetch_optional(&state.pool)
    .await?;
    if let Some(existing) = lookup {
        if existing != fingerprint {
            return Err(ApiError::new(409, "diagnostic_report_conflict"));
        }
        return Ok(Json(json!({"id": report.id})));
    }
    limits::check_strict(
        &state,
        &[
            Subject {
                scope: "diagnostic-ip",
                who: &ip.key(),
                window: &Window::new(Some(3), Some(6), Some(12)),
            },
            Subject {
                scope: "diagnostic-global",
                who: "all",
                window: &Window::new(None, Some(50), Some(150)),
            },
        ],
        "diagnostic_report_rate_limited",
    )
    .await?;
    let ciphertext =
        socialhub_crypto::seal_bytes(&encryption_key(), payload.as_bytes(), &context(id))
            .map_err(|_| ApiError::new(500, "diagnostic_report_encryption_failed"))?;
    let saved: Option<String> = sqlx::query_scalar(
        "INSERT INTO diagnostic_reports (id,payload,fingerprint) VALUES ($1::text::uuid,$2,$3)
         ON CONFLICT (id) DO UPDATE SET fingerprint=diagnostic_reports.fingerprint RETURNING fingerprint",
    ).bind(id.to_string()).bind(ciphertext).bind(&fingerprint).fetch_optional(&state.pool).await?;
    if saved.as_deref() != Some(&fingerprint) {
        return Err(ApiError::new(409, "diagnostic_report_conflict"));
    }
    Ok(Json(json!({"id": report.id})))
}

pub(crate) fn private_discord_url(config: Option<&str>) -> Option<reqwest::Url> {
    let mut url = reqwest::Url::parse(config?).ok()?;
    if url.scheme() != "https"
        || url.host_str() != Some("discord.com")
        || !url.path().starts_with("/api/webhooks/")
        || !url.username().is_empty()
        || url.password().is_some()
    {
        return None;
    }
    url.query_pairs_mut().clear().append_pair("wait", "true");
    Some(url)
}

pub(crate) async fn send_discord(url: reqwest::Url, message: &str) -> bool {
    let Ok(client) = crate::http::builder()
        .redirect(reqwest::redirect::Policy::none())
        .timeout(std::time::Duration::from_secs(5))
        .build()
    else {
        return false;
    };
    client
        .post(url)
        .json(&json!({"content":message,"allowed_mentions":{"parse":[]}}))
        .send()
        .await
        .is_ok_and(|response| response.status().is_success())
}

pub async fn maintain(state: &AppState) -> Result<()> {
    sqlx::query("DELETE FROM diagnostic_reports WHERE received_at < now() - interval '90 days'")
        .execute(&state.pool)
        .await?;
    let Some(url) = private_discord_url(state.settings.diagnostic_discord_webhook.as_deref())
    else {
        return Ok(());
    };
    // Hold only this row across the bounded webhook request. Another worker skips it.
    let mut tx = state.pool.begin().await?;
    let id: Option<String> = sqlx::query_scalar(
        "SELECT id::text FROM diagnostic_reports WHERE notified_at IS NULL AND notify_after<=now()
         ORDER BY notify_after LIMIT 1 FOR UPDATE SKIP LOCKED",
    )
    .fetch_optional(&mut *tx)
    .await?;
    if let Some(id) = id {
        let delivered = send_discord(url, "A new problem report is available.").await;
        let statement = if delivered {
            "UPDATE diagnostic_reports SET notified_at=now() WHERE id=$1::text::uuid"
        } else {
            "UPDATE diagnostic_reports SET notify_after=now()+interval '5 minutes' WHERE id=$1::text::uuid"
        };
        sqlx::query(statement).bind(id).execute(&mut *tx).await?;
    }
    tx.commit().await?;
    Ok(())
}

pub async fn read(
    state: &AppState,
    operator: &Operator,
    id: Option<&str>,
    search: Option<&str>,
    limit: usize,
    include_screenshot: bool,
) -> anyhow::Result<()> {
    let id = id
        .map(report_id)
        .transpose()
        .map_err(|e| anyhow::anyhow!(e.detail))?;
    let mut connection = state.pool.acquire().await?;
    let mut offset = 0;
    let mut found = 0;
    let term = search.map(str::to_lowercase);
    loop {
        let rows = sqlx::query(
            "SELECT id::text AS id, received_at::text AS received, payload FROM diagnostic_reports
             WHERE received_at >= now()-interval '90 days' AND ($1::text IS NULL OR id=$1::text::uuid)
             ORDER BY received_at DESC,id DESC LIMIT 20 OFFSET $2",
        ).bind(id.map(|id| id.to_string())).bind(offset).fetch_all(&mut *connection).await?;
        if rows.is_empty() {
            break;
        }
        offset += rows.len() as i64;
        for row in rows {
            let raw_id: &str = row.try_get("id")?;
            let payload: Value = row.try_get("payload")?;
            let decoded = socialhub_crypto::open_bytes(
                &encryption_key(),
                &payload,
                &context(Uuid::parse_str(raw_id)?),
            )
            .map_err(|_| anyhow::anyhow!("could not decrypt diagnostic report"))?;
            let mut report: Report = serde_json::from_slice(&decoded)?;
            if term
                .as_ref()
                .is_some_and(|term| !report.description.to_lowercase().contains(term))
            {
                continue;
            }
            audit::record(
                &mut connection,
                operator,
                audit::Entry {
                    action: "diagnostic_report_read",
                    target_kind: "diagnostics",
                    target_id: raw_id,
                    account_id: None,
                    reason: "Diagnostics review",
                    detail: json!({}),
                },
            )
            .await?;
            let has_screenshot = report.screenshot.is_some();
            if !include_screenshot {
                report.screenshot = None;
            }
            let entry_count = report.entries.len();
            if id.is_none() {
                report.entries.clear();
            }
            println!(
                "{}",
                json!({"received": row.try_get::<String, _>("received")?, "report": report, "has_screenshot": has_screenshot, "entry_count": entry_count})
            );
            found += 1;
            if found >= limit.clamp(1, 100) {
                return Ok(());
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_private_content_inside_log_entries() {
        for value in [
            json!("message text"),
            json!("private.pdf"),
            json!("file contents"),
            json!("data:image/png;base64,abc"),
            json!("contact-id"),
            json!("contact name"),
            json!("secret key"),
            json!({"authorization":"token"}),
            json!("cookie=value"),
        ] {
            assert!(serde_json::from_value::<Vec<u64>>(json!([1234, 4, 1, 200, value])).is_err());
        }
        assert!(!valid_entry(&[1234, 4, 1, 200, 80, 999]));
        assert!(valid_entry(&[1234, 4, 1, 200, 80]));
    }
}
