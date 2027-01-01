use axum::{
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};
use serde_json::json;
#[derive(Debug, Clone)]
pub struct ApiError {
    pub status: StatusCode,
    pub detail: String,
    /// Seconds until a rate limit window resets (`Retry-After`).
    pub retry_after: Option<u64>,
    /// More fields for the JSON body next to `detail` (for example a quota's `resets_at`).
    pub extra: Option<serde_json::Map<String, serde_json::Value>>,
}
pub type Result<T> = std::result::Result<T, ApiError>;
impl ApiError {
    pub fn new(status: u16, detail: impl Into<String>) -> Self {
        Self {
            status: StatusCode::from_u16(status).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR),
            detail: detail.into(),
            retry_after: None,
            extra: None,
        }
    }
    pub fn retry_after(mut self, seconds: u64) -> Self {
        self.retry_after = Some(seconds);
        self
    }
    pub fn with(mut self, extra: serde_json::Value) -> Self {
        if let serde_json::Value::Object(map) = extra {
            self.extra = Some(map);
        }
        self
    }
    pub fn invalid(detail: impl Into<String>) -> Self {
        Self::new(422, detail)
    }
    pub fn unavailable() -> Self {
        Self::new(404, "unavailable")
    }
}
impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let mut body = self.extra.unwrap_or_default();
        body.insert("detail".into(), json!(self.detail));
        let mut response = (self.status, Json(body)).into_response();
        if let Some(seconds) = self.retry_after {
            response
                .headers_mut()
                .insert(axum::http::header::RETRY_AFTER, seconds.into());
        }
        response
    }
}
impl From<sqlx::Error> for ApiError {
    fn from(e: sqlx::Error) -> Self {
        if let sqlx::Error::Database(d) = &e {
            if matches!(d.code().as_deref(), Some("23505" | "23503" | "23514")) {
                return Self::new(409, "conflict");
            }
        }
        // The kind only: messages can quote values.
        let kind = match &e {
            sqlx::Error::Database(d) => d.code().unwrap_or_default().into_owned(),
            sqlx::Error::PoolTimedOut => "no free connection".into(),
            sqlx::Error::Io(_) => "connection".into(),
            _ => "other".into(),
        };
        eprintln!("database operation failed: {kind}");
        Self::new(500, "internal_error")
    }
}

impl std::fmt::Display for ApiError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}: {}", self.status, self.detail)
    }
}
impl std::error::Error for ApiError {}
