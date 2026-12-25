//! Cross-posting a public post to the author's other social media through Buffer
//! (docs/specs/crossposting.md).
//!
//! The author's Buffer API key lives only in their end-to-end encrypted settings record. Buffer's
//! API can't be called from a browser (no CORS) and its docs ask for server-side calls, so the
//! author's device sends the key in the JSON body of each request (`buffer_key`; a body, not a
//! header, so no proxy access log can record it) and this module forwards it to Buffer: it is
//! never stored, logged, put in an error or sent anywhere else.
//!
//! * `POST /crosspost/buffer/channels`: check a key and list the Buffer channels it can post to.
//! * `PUT /posts/{id}/crossposts`: the author's choice for one public post (Buffer channels and
//!   "post now" or "add to queue"), stored as pending rows without the key.
//! * `POST /posts/{id}/crossposts/send`: once the post has passed moderation and is published,
//!   upload its full-quality media (already without metadata, see `socialhub-media-meta`) to
//!   Buffer and create one Buffer post per channel. Retrying sends only failed rows. The job runs
//!   on its own task: a client that stops waiting (native apps give up after 30 s, a large video
//!   takes longer) must not cancel it halfway. A result Buffer didn't confirm stays `sending` with
//!   a reason (`checking` in the view) until Buffer was asked for the post (`lookup.rs`); it is
//!   never sent again before that.
//! * `GET /crossposts/pending`: published posts whose cross-posts still wait for the author's
//!   device (it holds the key), e.g. after a post was held for review.
//!
//! Only public root posts can be cross-posted: met and close-friends posts are end-to-end
//! encrypted and must never become public by this route. The per-channel result is shown to
//! the author only (`social.rs` adds `crossposts` to the author's own post view).
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::{current, opaque_id},
    state::AppState,
};
mod direct;
mod lookup;
use axum::{
    extract::{OriginalUri, Path, State},
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use direct::{Destination, Provider};
use lookup::{Found, Unclear};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::PgConnection;
use std::{collections::BTreeMap, time::Duration};

/// Channels per post.
pub const MAX_TARGETS: usize = 10;
/// Buffer services SocialHub can post to (others need fields SocialHub has no input for, such
/// as a Pinterest board or a YouTube title).
pub const SERVICES: [&str; 9] = [
    "bluesky",
    "facebook",
    "instagram",
    "linkedin",
    "mastodon",
    "threads",
    "twitter",
    "discord",
    "telegram",
];
const TIMEOUT: Duration = Duration::from_secs(120);
/// One tus request carries at most 100 MB; larger videos go in parts.
const SINGLE_REQUEST: usize = 100 * 1024 * 1024;
const PART: usize = 48 * 1024 * 1024;
/// Buffer's own limits per file type (binary MB).
const MAX_IMAGE: u64 = 10 * 1024 * 1024;
const MAX_GIF: u64 = 15 * 1024 * 1024;
/// SocialHub videos are at most three minutes and transcoded on the device; this keeps the
/// server's memory bounded while one is passed on.
const MAX_VIDEO: u64 = 300 * 1024 * 1024;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/crosspost/buffer/channels", post(channels))
        .route("/crosspost/direct/channels", post(channels))
        .route("/posts/{id}/crossposts", get(list).put(plan))
        .route("/posts/{id}/crossposts/send", post(send))
        .route("/posts/{id}/crossposts/send-direct", post(send))
        .route(
            "/posts/{id}/crossposts/cancel-schedule",
            post(cancel_scheduled),
        )
        .route("/crossposts/pending", get(pending))
}

/// Keep credentials out of the legacy routes, including during a staggered deployment.
fn require_provider_route(provider: Provider, direct: bool) -> Result<()> {
    if direct != (provider != Provider::Buffer) {
        return Err(ApiError::invalid("crosspost_destination_invalid"));
    }
    Ok(())
}

/// The key from the request body: printable ASCII without spaces, bounded.
fn key(value: &str) -> Result<String> {
    Some(value.trim())
        .filter(|k| (8..=512).contains(&k.len()) && k.bytes().all(|b| b.is_ascii_graphic()))
        .map(str::to_owned)
        .ok_or_else(|| ApiError::invalid("buffer_key_missing"))
}

/// Buffer's API with one author's key for one request.
#[derive(Clone)]
struct Buffer {
    api: String,
    uploads: String,
    key: String,
    http: reqwest::Client,
}

fn unreachable() -> ApiError {
    ApiError::new(502, "buffer_unreachable")
}

impl Buffer {
    fn new(s: &AppState, key: String) -> Result<Self> {
        Ok(Self {
            api: s.settings.buffer_api_url.trim_end_matches('/').to_owned(),
            uploads: s
                .settings
                .buffer_upload_url
                .trim_end_matches('/')
                .to_owned(),
            key,
            http: crate::http::builder()
                .timeout(s.settings.crosspost_timeout)
                .redirect(reqwest::redirect::Policy::none())
                .build()
                .map_err(|_| unreachable())?,
        })
    }

    /// One GraphQL request: `data`, or an error code the apps explain.
    async fn graphql(&self, query: &str, variables: Value) -> Result<Value> {
        let response = self
            .http
            .post(format!("{}/", self.api))
            .bearer_auth(&self.key)
            .header("Content-Type", "application/json")
            .body(json!({"query": query, "variables": variables}).to_string())
            .send()
            .await
            .map_err(|e| {
                // Only a failed connection proves that Buffer never got the request.
                if e.is_connect() {
                    unreachable()
                } else if e.is_timeout() {
                    ApiError::new(502, "buffer_timeout")
                } else {
                    ApiError::new(502, "buffer_interrupted")
                }
            })?;
        let status = response.status().as_u16();
        let retry = retry_after(response.headers());
        let body: Value = response
            .bytes()
            .await
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or(Value::Null);
        match status {
            200..=299 => {}
            401 => return Err(ApiError::invalid("buffer_key_invalid")),
            403 => return Err(ApiError::invalid("buffer_key_scope")),
            429 => return Err(ApiError::new(429, "buffer_rate_limited").retry_after(retry)),
            400..=499 if status != 408 => return Err(ApiError::new(502, "buffer_rejected")),
            _ => return Err(ApiError::new(502, "buffer_unavailable")),
        }
        if let Some(error) = body["errors"].as_array().and_then(|e| e.first()) {
            return Err(match error["extensions"]["code"].as_str() {
                Some("UNAUTHENTICATED" | "UNAUTHORIZED") => ApiError::invalid("buffer_key_invalid"),
                Some("FORBIDDEN") => ApiError::invalid("buffer_key_scope"),
                Some("RATE_LIMIT_EXCEEDED") => {
                    ApiError::new(429, "buffer_rate_limited").retry_after(retry)
                }
                Some("GRAPHQL_PARSE_FAILED" | "GRAPHQL_VALIDATION_FAILED" | "BAD_USER_INPUT") => {
                    ApiError::new(502, "buffer_rejected")
                }
                _ => ApiError::new(502, "buffer_error"),
            });
        }
        Ok(body["data"].clone())
    }

    /// Upload one file to the organization's Buffer media: the asset id, or a sentence for the
    /// author.
    async fn upload(
        &self,
        organization: &str,
        filename: &str,
        bytes: &[u8],
    ) -> std::result::Result<String, String> {
        let metadata = format!(
            "filename {},organizationId {}",
            STANDARD.encode(filename),
            STANDARD.encode(organization)
        );
        let start = self
            .http
            .post(format!("{}/uploads", self.uploads))
            .bearer_auth(&self.key)
            .header("Tus-Resumable", "1.0.0")
            .header("Upload-Length", bytes.len().to_string())
            .header("Upload-Metadata", metadata);
        let mut response = if bytes.len() <= SINGLE_REQUEST {
            start
                .header("Content-Type", "application/offset+octet-stream")
                .body(bytes.to_vec())
                .send()
                .await
        } else {
            start.header("Content-Length", "0").send().await
        }
        .map_err(|_| UNREACHABLE.to_owned())?;
        if bytes.len() > SINGLE_REQUEST && response.status().as_u16() == 201 {
            // A large video: the upload URL, then parts of at most 48 MB.
            let location = response
                .headers()
                .get("location")
                .and_then(|v| v.to_str().ok())
                .ok_or_else(|| UNREACHABLE.to_owned())?
                .to_owned();
            let base = reqwest::Url::parse(&format!("{}/", self.uploads))
                .map_err(|_| UNAVAILABLE.to_owned())?;
            let url = base.join(&location).map_err(|_| UNAVAILABLE.to_owned())?;
            if base.origin() != url.origin() {
                return Err(UNAVAILABLE.into());
            }
            let mut offset = 0;
            loop {
                let end = (offset + PART).min(bytes.len());
                response = self
                    .http
                    .patch(url.clone())
                    .bearer_auth(&self.key)
                    .header("Tus-Resumable", "1.0.0")
                    .header("Upload-Offset", offset.to_string())
                    .header("Content-Type", "application/offset+octet-stream")
                    .body(bytes[offset..end].to_vec())
                    .send()
                    .await
                    .map_err(|_| UNREACHABLE.to_owned())?;
                offset = end;
                let status = response.status().as_u16();
                if offset >= bytes.len() || !(200..300).contains(&status) {
                    break;
                }
            }
        }
        let status = response.status().as_u16();
        let retry = retry_after(response.headers());
        let text = response.text().await.unwrap_or_default();
        match status {
            200 | 201 => {}
            401 => return Err(KEY_INVALID.into()),
            403 => return Err(
                "Your Buffer API key can’t upload media. Create a key with the assets permissions."
                    .into(),
            ),
            413 => return Err("The file is larger than Buffer accepts for this type.".into()),
            415 => return Err("Buffer doesn’t accept this file type.".into()),
            429 => {
                return Err(format!(
                    "Too many uploads to Buffer right now. Try again in {} minutes.",
                    retry.div_ceil(60).max(1)
                ));
            }
            422 => {
                let detail = serde_json::from_str::<Value>(&text)
                    .ok()
                    .and_then(|v| v["error"].as_str().map(str::to_owned))
                    .unwrap_or_else(|| "Buffer couldn’t read this file.".into());
                return Err(self.clean(&detail));
            }
            _ => return Err(UNAVAILABLE.into()),
        }
        let asset: Value = serde_json::from_str(&text).map_err(|_| UNAVAILABLE.to_owned())?;
        let id = asset["id"]
            .as_str()
            .filter(|id| !id.is_empty() && id.len() <= 80)
            .ok_or_else(|| UNAVAILABLE.to_owned())?
            .to_owned();
        match asset["status"].as_str() {
            Some("ready") => {}
            Some("processing") => self.ready(organization, &id).await?,
            _ => return Err("Buffer couldn’t process this file. Try again.".into()),
        }
        Ok(id)
    }

    /// Wait for an asset that is still processing (5 s, doubling, about 75 s in all).
    async fn ready(&self, organization: &str, id: &str) -> std::result::Result<(), String> {
        let mut wait = 5;
        for _ in 0..4 {
            tokio::time::sleep(Duration::from_secs(wait)).await;
            wait *= 2;
            let data = self
                .graphql(
                    &format!(
                        "query {{ assets(input: {{ organizationId: {}, ids: [{}] }}) {{ edges {{ node {{ id status }} }} }} }}",
                        literal(organization),
                        literal(id)
                    ),
                    json!({}),
                )
                .await
                .map_err(|e| failure_text(&e))?;
            match data["assets"]["edges"][0]["node"]["status"].as_str() {
                Some("ready") => return Ok(()),
                Some("processing") => continue,
                _ => return Err("Buffer couldn’t process this file. Try again.".into()),
            }
        }
        Err("Buffer is still processing the media. Try again in a few minutes.".into())
    }

    /// Never echo the key, however a message came about.
    fn clean(&self, message: &str) -> String {
        let message: String = message
            .replace(&self.key, "•••")
            .chars()
            .take(300)
            .collect();
        message.trim().to_owned()
    }
}

const UNREACHABLE: &str = "Couldn’t reach Buffer. Try again.";
const UNAVAILABLE: &str = "Buffer didn’t accept the request. Try again later.";
const KEY_INVALID: &str = "Buffer didn’t accept your API key. Connect Buffer again in Settings.";

fn retry_after(headers: &reqwest::header::HeaderMap) -> u64 {
    headers
        .get("retry-after")
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.parse().ok())
        .unwrap_or(60)
}

/// A GraphQL string literal (JSON string syntax is valid GraphQL).
fn literal(value: &str) -> String {
    serde_json::to_string(value).unwrap_or_else(|_| "\"\"".into())
}

/// What a failed request means for the author, in one sentence.
fn failure_text(error: &ApiError) -> String {
    match error.detail.as_str() {
        "buffer_key_invalid" => KEY_INVALID.into(),
        "buffer_key_scope" => {
            "Your Buffer API key lacks a permission. Create a key with posts and assets permissions.".into()
        }
        "buffer_rate_limited" => format!(
            "Buffer’s request limit is reached. Try again in {} minutes.",
            error.retry_after.unwrap_or(60).div_ceil(60).max(1)
        ),
        "buffer_unreachable" => UNREACHABLE.into(),
        _ => UNAVAILABLE.into(),
    }
}

/// Why it is unknown whether Buffer took the post, or None when it certainly didn't.
fn unclear_reason(error: &ApiError) -> Option<&'static str> {
    Some(match error.detail.as_str() {
        "buffer_timeout" => "Buffer took too long to answer.",
        "buffer_interrupted" => "The connection to Buffer broke before it answered.",
        "buffer_unavailable" | "buffer_error" => "Buffer had a server error.",
        _ => return None,
    })
}
const UNCLEAR_ANSWER: &str = "Buffer’s answer was incomplete.";

/// Check a key and list its channels: `{organizations:[{id,name}], channels:[…]}`.
#[derive(Deserialize)]
struct KeyOnly {
    buffer_key: String,
    #[serde(default)]
    provider: Provider,
    #[serde(default)]
    target: String,
}

async fn channels(
    State(s): State<AppState>,
    OriginalUri(uri): OriginalUri,
    headers: HeaderMap,
    ApiJson(body): ApiJson<KeyOnly>,
) -> Result<Json<Value>> {
    require_provider_route(body.provider, uri.path().ends_with("/direct/channels"))?;
    let account = current(&s, &headers).await?;
    crate::security::rate(&s, &format!("buffer-channels:{}", account.id), 20).await?;
    let key = key(&body.buffer_key)?;
    if body.provider != Provider::Buffer {
        let destination = Destination::new(body.provider, &key, &body.target)?;
        return Ok(Json(json!({"channels": [destination.channel().await?]})));
    }
    let buffer = Buffer::new(&s, key)?;
    let data = buffer
        .graphql("query { account { organizations { id name } } }", json!({}))
        .await?;
    let organizations: Vec<Value> = data["account"]["organizations"]
        .as_array()
        .into_iter()
        .flatten()
        .take(20)
        .map(|o| json!({"id": o["id"], "name": o["name"]}))
        .collect();
    let mut channels = Vec::new();
    for organization in &organizations {
        let Some(id) = organization["id"].as_str() else {
            continue;
        };
        let data = buffer
            .graphql(
                &format!(
                    "query {{ channels(input: {{ organizationId: {} }}) {{ id name displayName service type avatar isDisconnected isLocked isQueuePaused organizationId metadata {{ ... on MastodonMetadata {{ maxCharacters }} }} }} }}",
                    literal(id)
                ),
                json!({}),
            )
            .await?;
        for c in data["channels"].as_array().into_iter().flatten().take(100) {
            let service = c["service"].as_str().unwrap_or("");
            let kind = c["type"].as_str().unwrap_or("");
            channels.push(json!({
                "id": c["id"], "organization_id": id, "service": service, "type": kind,
                "name": c["displayName"].as_str().filter(|n| !n.is_empty()).or(c["name"].as_str()),
                "handle": c["name"], "avatar": c["avatar"],
                "disconnected": c["isDisconnected"] == true, "locked": c["isLocked"] == true,
                "paused": c["isQueuePaused"] == true,
                "max_characters": c["metadata"]["maxCharacters"],
                "notification_only": notification_only(service, kind),
                "supported": SERVICES.contains(&service) && !matches!(service, "discord" | "telegram"),
            }));
        }
    }
    Ok(Json(
        json!({"organizations": organizations, "channels": channels}),
    ))
}

/// Instagram personal profiles and Facebook groups only take reminder (notification) posts.
fn notification_only(service: &str, kind: &str) -> bool {
    (service == "instagram" && kind == "profile") || (service == "facebook" && kind == "group")
}

#[derive(sqlx::FromRow)]
struct Row {
    channel_id: String,
    organization_id: String,
    service: String,
    label: String,
    notification: bool,
    mode: String,
    status: String,
    message: Option<String>,
    remote_id: Option<String>,
    remote_url: Option<String>,
    due_at: Option<chrono::DateTime<chrono::Utc>>,
    attempts: i32,
    created_at: chrono::DateTime<chrono::Utc>,
    updated_at: chrono::DateTime<chrono::Utc>,
}
impl Row {
    fn view(&self) -> Value {
        json!({
            "channel_id": self.channel_id, "service": self.service, "label": self.label,
            "mode": self.mode, "status": self.status, "message": self.message,
            "url": self.remote_url, "due_at": self.due_at, "updated_at": self.updated_at,
            "checking": self.status == "sending" && self.message.is_some(),
        })
    }
}
const COLUMNS: &str = "channel_id, organization_id, service, label, notification, mode, status, message, remote_id, remote_url, due_at, attempts, created_at, updated_at";

/// Only successful destinations with a permalink are visible to other readers.
pub(crate) const PUBLIC_LINKS: &str =
    "SELECT coalesce(jsonb_agg(jsonb_build_object('service', service, 'url', remote_url)
             ORDER BY created_at, channel_id), '[]'::jsonb)
     FROM crossposts WHERE post_id = p.id AND status = 'sent' AND remote_url IS NOT NULL";

/// The author's delivery status, including failed and scheduled destinations.
pub async fn rows(c: &mut PgConnection, post: &str, author: &str) -> Result<Vec<Value>> {
    let rows: Vec<Row> = sqlx::query_as(&format!(
        "SELECT {COLUMNS} FROM crossposts WHERE post_id=$1 AND author_id=$2 ORDER BY created_at, channel_id"
    ))
    .bind(post)
    .bind(author)
    .fetch_all(c)
    .await?;
    Ok(rows.iter().map(Row::view).collect())
}

struct Post {
    status: String,
    payload: Value,
    scheduled_at: Option<chrono::DateTime<chrono::Utc>>,
}
type PublicPostRow = (
    String,
    String,
    String,
    Option<String>,
    String,
    Value,
    Option<chrono::DateTime<chrono::Utc>>,
);

/// One of the author's own public root posts (never a met or close-friends post).
async fn own_public_post(s: &AppState, id: &str, author: &str) -> Result<Post> {
    opaque_id(id)?;
    let row: Option<PublicPostRow> = sqlx::query_as(
        "SELECT author_id, visibility, status, parent_id, kind, payload::jsonb, scheduled_at FROM posts WHERE id=$1",
    )
    .bind(id)
    .fetch_optional(&s.pool)
    .await?;
    let Some((owner, visibility, status, parent, kind, payload, scheduled_at)) = row else {
        return Err(ApiError::unavailable());
    };
    if owner != author {
        return Err(ApiError::unavailable());
    }
    if visibility != "public" || parent.is_some() || kind != "post" {
        // Cross-posting would make private content public.
        return Err(ApiError::new(409, "crosspost_public_only"));
    }
    Ok(Post {
        status,
        payload,
        scheduled_at,
    })
}

async fn list(
    State(s): State<AppState>,
    headers: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let account = current(&s, &headers).await?;
    own_public_post(&s, &id, &account.id).await?;
    let mut c = s.pool.acquire().await?;
    Ok(Json(
        json!({"crossposts": rows(&mut c, &id, &account.id).await?}),
    ))
}

#[derive(Deserialize)]
struct Target {
    id: String,
    organization_id: String,
    service: String,
    #[serde(default)]
    label: String,
    #[serde(default)]
    notification: bool,
}
#[derive(Deserialize)]
struct Plan {
    mode: String,
    targets: Vec<Target>,
}

fn buffer_id(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= 80
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

/// Record which Buffer channels a public post goes to. Already sent or queued channels stay.
async fn plan(
    State(s): State<AppState>,
    headers: HeaderMap,
    Path(id): Path<String>,
    ApiJson(body): ApiJson<Plan>,
) -> Result<Json<Value>> {
    let account = current(&s, &headers).await?;
    let post = own_public_post(&s, &id, &account.id).await?;
    if ["removed", "restricted", "blocked"].contains(&post.status.as_str()) {
        return Err(ApiError::new(409, "crosspost_post_unavailable"));
    }
    if !["now", "queue", "schedule"].contains(&body.mode.as_str())
        || (body.mode == "schedule") != post.scheduled_at.is_some()
        || body.targets.is_empty()
        || body.targets.len() > MAX_TARGETS
        || body.targets.iter().any(|t| {
            !buffer_id(&t.id)
                || !buffer_id(&t.organization_id)
                || !SERVICES.contains(&t.service.as_str())
                || (matches!(t.service.as_str(), "discord" | "telegram") && body.mode != "now")
                || t.label.chars().count() > 120
        })
    {
        return Err(ApiError::invalid("invalid_crosspost"));
    }
    let mut tx = s.pool.begin().await?;
    let locked: Option<bool> =
        sqlx::query_scalar("SELECT scheduled_at IS NOT NULL FROM posts WHERE id=$1 FOR UPDATE")
            .bind(&id)
            .fetch_optional(&mut *tx)
            .await?;
    if locked != Some(body.mode == "schedule") {
        return Err(ApiError::new(409, "crosspost_post_unavailable"));
    }
    for t in &body.targets {
        let label = if t.label.trim().is_empty() {
            t.service.clone()
        } else {
            t.label.trim().to_owned()
        };
        sqlx::query(
            "INSERT INTO crossposts(post_id, author_id, channel_id, organization_id, service, label, notification, mode, status)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8,'pending')
             ON CONFLICT (post_id, channel_id) DO UPDATE SET organization_id=EXCLUDED.organization_id,
               service=EXCLUDED.service, label=EXCLUDED.label, notification=EXCLUDED.notification,
               mode=EXCLUDED.mode, status='pending', message=NULL, updated_at=now()
             WHERE crossposts.status IN ('pending','failed')",
        )
        .bind(&id)
        .bind(&account.id)
        .bind(&t.id)
        .bind(&t.organization_id)
        .bind(&t.service)
        .bind(&label)
        .bind(t.notification)
        .bind(&body.mode)
        .execute(&mut *tx)
        .await?;
    }
    tx.commit().await?;
    let mut c = s.pool.acquire().await?;
    Ok(Json(
        json!({"crossposts": rows(&mut c, &id, &account.id).await?}),
    ))
}

#[derive(Deserialize)]
struct Send {
    buffer_key: String,
    #[serde(default)]
    provider: Provider,
    #[serde(default)]
    target: String,
    /// Only these channels (a retry); all waiting ones when empty.
    #[serde(default)]
    channels: Vec<String>,
    #[serde(default)]
    pending_only: bool,
}

/// One post's media as Buffer takes it.
struct Media {
    video: bool,
    filename: String,
    bytes: Vec<u8>,
}

fn extension(mime: &str) -> Option<(&'static str, bool, u64)> {
    Some(match mime {
        "image/jpeg" => ("jpg", false, MAX_IMAGE),
        "image/png" => ("png", false, MAX_IMAGE),
        "image/webp" => ("webp", false, MAX_IMAGE),
        "image/avif" => ("avif", false, MAX_IMAGE),
        "image/gif" => ("gif", false, MAX_GIF),
        "video/mp4" => ("mp4", true, MAX_VIDEO),
        "video/quicktime" => ("mov", true, MAX_VIDEO),
        "video/webm" => ("webm", true, MAX_VIDEO),
        _ => return None,
    })
}

/// Buffer only receives visual media. An audio attachment must never reach disclosure or upload.
fn buffer_media(payload: &Value) -> impl Iterator<Item = &Value> {
    payload["media"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|item| {
            !item["mime"]
                .as_str()
                .is_some_and(|mime| mime.starts_with("audio/"))
        })
}

/// The full-quality files of a published public post (stored without metadata).
async fn post_media(s: &AppState, payload: &Value) -> std::result::Result<Vec<Media>, String> {
    let mut out = Vec::new();
    for (index, item) in buffer_media(payload).enumerate() {
        let mime = item["mime"].as_str().unwrap_or("");
        let (ext, video, max) = extension(mime)
            .ok_or_else(|| "This post has a file type Buffer doesn’t take.".to_owned())?;
        if item["size"].as_u64().unwrap_or(0) > max {
            return Err(if video {
                "The video is larger than SocialHub can pass on to Buffer (300 MB).".into()
            } else {
                "A photo is larger than Buffer accepts (10 MB).".into()
            });
        }
        let bytes = crate::media::decrypt_disclosed(s, item, max)
            .await
            .map_err(|_| "Couldn’t read this post’s media. Try again.".to_owned())?;
        out.push(Media {
            video,
            filename: format!("socialhub-{}.{ext}", index + 1),
            bytes,
        });
    }
    Ok(out)
}

/// Pass a published public post on to the claimed Buffer channels.
async fn send(
    State(s): State<AppState>,
    OriginalUri(uri): OriginalUri,
    headers: HeaderMap,
    Path(id): Path<String>,
    ApiJson(body): ApiJson<Send>,
) -> Result<Json<Value>> {
    require_provider_route(body.provider, uri.path().ends_with("/send-direct"))?;
    let account = current(&s, &headers).await?;
    let key = key(&body.buffer_key)?;
    let post = own_public_post(&s, &id, &account.id).await?;
    let only = body.channels;
    if only.len() > MAX_TARGETS || only.iter().any(|c| !buffer_id(c)) {
        return Err(ApiError::invalid("invalid_crosspost"));
    }
    let mut c = s.pool.acquire().await?;
    let scheduled = post
        .scheduled_at
        .filter(|at| *at > s.now() && post.status == "scheduled");
    if scheduled.is_some() && body.provider != Provider::Buffer {
        return Err(ApiError::new(409, "crosspost_destination_now_only"));
    }
    if post.status != "published" && scheduled.is_none() {
        // Held for review or waiting for the paid-partnership answer: the rows stay pending
        // and the author's device sends them once the post is published.
        if ["removed", "restricted", "blocked"].contains(&post.status.as_str()) {
            sqlx::query(
                "UPDATE crossposts SET status='failed', message=$3, updated_at=now()
                 WHERE post_id=$1 AND author_id=$2 AND status IN ('pending','sending')",
            )
            .bind(&id)
            .bind(&account.id)
            .bind("The post wasn’t published on SocialHub, so it wasn’t sent.")
            .execute(&mut *c)
            .await?;
        }
        return Ok(Json(
            json!({"waiting": post.status != "removed" && post.status != "restricted" && post.status != "blocked", "crossposts": rows(&mut c, &id, &account.id).await?}),
        ));
    }
    crate::security::rate(&s, &format!("buffer-send:{}", account.id), 30).await?;
    let direct = if body.provider == Provider::Buffer {
        None
    } else {
        let direct = Destination::new(body.provider, &key, &body.target)?;
        if only.len() != 1 || !direct.matches(&only[0]) {
            return Err(ApiError::invalid("crosspost_destination_invalid"));
        }
        Some(direct)
    };
    let buffer = if direct.is_none() {
        Some(Buffer::new(&s, key)?)
    } else {
        None
    };
    drop(c);
    let job = tokio::spawn(deliver(Delivery {
        s: s.clone(),
        id: id.clone(),
        author: account.id.clone(),
        post,
        scheduled,
        only,
        pending_only: body.pending_only,
        provider: body.provider,
        buffer,
        direct,
    }));
    // Large media outlasts the apps' request limit. The job goes on; the rows tell how it went.
    if let Ok(Ok(result)) = tokio::time::timeout(s.settings.crosspost_answer, job).await {
        result?;
    }
    let mut c = s.pool.acquire().await?;
    Ok(Json(
        json!({"crossposts": rows(&mut c, &id, &account.id).await?}),
    ))
}

/// One request to pass a post on, with the author's transient key.
struct Delivery {
    s: AppState,
    id: String,
    author: String,
    post: Post,
    scheduled: Option<chrono::DateTime<chrono::Utc>>,
    only: Vec<String>,
    pending_only: bool,
    provider: Provider,
    buffer: Option<Buffer>,
    direct: Option<Destination>,
}

/// Claim the waiting rows and publish them. Runs detached from the client's connection.
async fn deliver(d: Delivery) -> Result<()> {
    let text = d.post.payload["text"].as_str().unwrap_or("").to_owned();
    if let Some(buffer) = &d.buffer {
        if d.pending_only {
            let mut c = d.s.pool.acquire().await?;
            refresh_delivery(&mut c, buffer, &d.id, &d.author, &d.only).await?;
        }
        let unclear = Unclear {
            post: &d.id,
            author: &d.author,
            text: &text,
            channels: &d.only,
            scheduled: d.scheduled,
        };
        lookup::settle(&d.s.pool, buffer, &unclear, false, true).await?;
    }
    // A direct API may have accepted a request that was interrupted locally.
    // Ask the author to check the destination before retrying an ambiguous delivery.
    if d.direct.is_some() {
        sqlx::query(
            "UPDATE crossposts SET status='failed', updated_at=now(),
            message='Delivery was interrupted. Check the destination before retrying.'
            WHERE post_id=$1 AND author_id=$2 AND channel_id = ANY($3::text[])
            AND service=$4 AND status='sending' AND updated_at < now() - interval '10 minutes'",
        )
        .bind(&d.id)
        .bind(&d.author)
        .bind(&d.only)
        .bind(d.provider.service())
        .execute(&d.s.pool)
        .await?;
    }
    // Claim the rows, so two devices never send the same post twice.
    let mut claim = d.s.pool.begin().await?;
    let current = sqlx::query_as::<_, (String, Option<chrono::DateTime<chrono::Utc>>)>(
        "SELECT status, scheduled_at FROM posts WHERE id=$1 FOR UPDATE",
    )
    .bind(&d.id)
    .fetch_optional(&mut *claim)
    .await?;
    if current != Some((d.post.status.clone(), d.post.scheduled_at)) {
        return Err(ApiError::new(409, "crosspost_post_unavailable"));
    }
    // Rows still `sending` are never claimed, however old: Buffer may have the post.
    let claimed: Vec<Row> = sqlx::query_as(&format!(
        "UPDATE crossposts SET status='sending', attempts=attempts+1, message=NULL, updated_at=now()
         WHERE post_id=$1 AND author_id=$2
           AND (status='pending' OR (status='failed' AND NOT $4))
           AND (cardinality($3::text[]) = 0 OR channel_id = ANY($3::text[]))
           AND (mode='schedule')=$6
           AND CASE WHEN $5 = 'buffer' THEN service NOT IN ('discord','telegram') ELSE service = $5 END
         RETURNING {COLUMNS}"
    ))
    .bind(&d.id)
    .bind(&d.author)
    .bind(&d.only)
    .bind(d.pending_only)
    .bind(d.provider.service())
    .bind(d.scheduled.is_some())
    .fetch_all(&mut *claim)
    .await?;
    claim.commit().await?;
    if claimed.is_empty() {
        return Ok(());
    }
    // A sign of life, so a long upload is never taken for an interrupted one.
    let channels: Vec<String> = claimed.iter().map(|row| row.channel_id.clone()).collect();
    let alive = async {
        loop {
            tokio::time::sleep(Duration::from_secs(60)).await;
            let _ = sqlx::query(
                "UPDATE crossposts SET updated_at=now() WHERE post_id=$1 AND author_id=$2
                 AND channel_id=ANY($3) AND status='sending' AND message IS NULL",
            )
            .bind(&d.id)
            .bind(&d.author)
            .bind(&channels)
            .execute(&d.s.pool)
            .await;
        }
    };
    let unclear = tokio::select! {
        result = publish(&d, &text, claimed) => result?,
        () = alive => unreachable!(),
    };
    if let (Some(buffer), false) = (d.buffer.clone(), unclear.is_empty()) {
        let (pool, id, author, scheduled) = (d.s.pool.clone(), d.id, d.author, d.scheduled);
        tokio::spawn(async move {
            let unclear = Unclear {
                post: &id,
                author: &author,
                text: &text,
                channels: &unclear,
                scheduled,
            };
            // Buffer lists a post it just took within seconds; "it isn't there" needs more time.
            // Afterwards the author's device asks again (`GET /crossposts/pending`).
            for (wait, decide) in [(3, false), (12, false), (75, true)] {
                tokio::time::sleep(Duration::from_secs(wait)).await;
                let _ = lookup::settle(&pool, &buffer, &unclear, true, decide).await;
            }
        });
    }
    Ok(())
}

/// Publish claimed rows, saving each result at once. Returns the channels Buffer didn't confirm.
async fn publish(d: &Delivery, text: &str, claimed: Vec<Row>) -> Result<Vec<String>> {
    let pool = &d.s.pool;
    let buffer = d.buffer.as_ref();
    let mut waiting = Vec::new();
    for row in claimed {
        // Before any second attempt: did an earlier one reach Buffer after all?
        let outcome = match buffer {
            Some(buffer) if row.attempts > 1 => {
                let taken = lookup::taken(pool, &d.author, &d.id, &row).await?;
                match lookup::find(buffer, &row, text, d.scheduled, &taken).await {
                    Found::Yes(outcome) if outcome.status != "failed" => Some(outcome),
                    Found::Unknown(reason) => Some(Outcome::failed(format!(
                        "Couldn’t check whether Buffer already has this post, so it wasn’t sent again. {reason}"
                    ))),
                    _ => None,
                }
            }
            _ => None,
        };
        match outcome {
            Some(outcome) => {
                save(pool, buffer, &d.id, &d.author, &row.channel_id, &outcome).await?
            }
            None => waiting.push(row),
        }
    }
    if waiting.is_empty() {
        return Ok(Vec::new());
    }
    let media = post_media(&d.s, &d.post.payload).await;
    let mut unclear = Vec::new();
    // Upload each file once per Buffer organization.
    let mut assets: BTreeMap<String, std::result::Result<Vec<(bool, String)>, String>> =
        BTreeMap::new();
    for row in &waiting {
        let outcome = match (&media, &d.direct, buffer) {
            (Err(message), _, _) => Outcome::failed(message.clone()),
            (Ok(media), Some(direct), _) => direct.publish(text, media).await,
            (Ok(media), None, Some(buffer)) => {
                if !assets.contains_key(&row.organization_id) {
                    let uploaded = upload_all(buffer, &row.organization_id, media).await;
                    assets.insert(row.organization_id.clone(), uploaded);
                }
                match &assets[&row.organization_id] {
                    Err(message) => Outcome::failed(message.clone()),
                    Ok(ids) => create_post(buffer, row, text, ids, d.scheduled).await,
                }
            }
            (Ok(_), None, None) => Outcome::failed(UNAVAILABLE.into()),
        };
        if outcome.status == "sending" {
            unclear.push(row.channel_id.clone());
        }
        save(pool, buffer, &d.id, &d.author, &row.channel_id, &outcome).await?;
    }
    Ok(unclear)
}

async fn upload_all(
    buffer: &Buffer,
    organization: &str,
    media: &[Media],
) -> std::result::Result<Vec<(bool, String)>, String> {
    let mut ids = Vec::new();
    for item in media {
        ids.push((
            item.video,
            buffer
                .upload(organization, &item.filename, &item.bytes)
                .await?,
        ));
    }
    Ok(ids)
}

/// Record one channel's result. Only a row still being sent changes, so a late answer never
/// overwrites a settled one.
async fn save(
    pool: &sqlx::PgPool,
    buffer: Option<&Buffer>,
    post: &str,
    author: &str,
    channel: &str,
    outcome: &Outcome,
) -> Result<()> {
    sqlx::query(
        "UPDATE crossposts SET status=$4, message=$5, remote_id=$6, remote_url=$7, due_at=$8, updated_at=now()
         WHERE post_id=$1 AND author_id=$2 AND channel_id=$3 AND status='sending'",
    )
    .bind(post)
    .bind(author)
    .bind(channel)
    .bind(outcome.status)
    .bind(
        outcome
            .message
            .as_deref()
            .map(|m| buffer.map_or_else(|| m.to_owned(), |buffer| buffer.clean(m))),
    )
    .bind(&outcome.remote_id)
    .bind(&outcome.url)
    .bind(outcome.due_at)
    .execute(pool)
    .await?;
    Ok(())
}

/// Cancel the queued jobs for one connected account using its transient key.
async fn cancel_scheduled(
    State(s): State<AppState>,
    headers: HeaderMap,
    Path(id): Path<String>,
    ApiJson(body): ApiJson<Send>,
) -> Result<Json<Value>> {
    let a = current(&s, &headers).await?;
    if body.provider != Provider::Buffer
        || body.channels.is_empty()
        || body.channels.len() > MAX_TARGETS
    {
        return Err(ApiError::invalid("invalid_crosspost"));
    }
    opaque_id(&id)?;
    let buffer = Buffer::new(&s, key(&body.buffer_key)?)?;
    let mut tx = s.pool.begin().await?;
    let at: Option<chrono::DateTime<chrono::Utc>> = sqlx::query_scalar(
        "SELECT scheduled_at FROM posts WHERE id=$1 AND author_id=$2 AND scheduled_at IS NOT NULL
            FOR UPDATE",
    )
    .bind(&id)
    .bind(&a.id)
    .fetch_optional(&mut *tx)
    .await?;
    if at.is_none_or(|at| at <= s.now()) {
        return Err(ApiError::new(409, "scheduled_post_changed"));
    }
    let rows: Vec<(String, String, Option<String>)> = sqlx::query_as(
        "SELECT channel_id,status,remote_id FROM crossposts
           WHERE post_id=$1 AND mode='schedule' AND channel_id=ANY($2) ORDER BY channel_id",
    )
    .bind(&id)
    .bind(&body.channels)
    .fetch_all(&mut *tx)
    .await?;
    let mut failed = false;
    for (channel, status, remote) in rows {
        if status == "sending" || status == "sent" {
            failed = true;
            continue;
        }
        let Some(remote) = remote else {
            continue;
        };
        let response = tokio::time::timeout(
            Duration::from_secs(8),
            buffer.graphql(
                "mutation DeletePost($input: DeletePostInput!) { deletePost(input: $input) { __typename ... on DeletePostSuccess { id } } }",
                json!({"input":{"id":remote}}),
            ),
        ).await;
        let cancelled = matches!(response, Ok(Ok(response))
            if response["deletePost"]["id"] == remote ||
               response["deletePost"]["__typename"] == "NotFoundError");
        if !cancelled {
            failed = true;
            continue;
        }
        sqlx::query(
            "UPDATE crossposts SET status='pending',attempts=0,remote_id=NULL,remote_url=NULL,due_at=NULL,message=NULL
             WHERE post_id=$1 AND channel_id=$2",
        ).bind(&id).bind(channel).execute(&mut *tx).await?;
    }
    tx.commit().await?;
    if failed {
        return Err(ApiError::new(409, "scheduled_post_has_buffer_jobs"));
    }
    Ok(Json(json!({"cancelled":true})))
}

struct Outcome {
    status: &'static str,
    message: Option<String>,
    remote_id: Option<String>,
    url: Option<String>,
    due_at: Option<chrono::DateTime<chrono::Utc>>,
}
impl Outcome {
    fn failed(message: String) -> Self {
        Self {
            status: "failed",
            message: Some(message),
            remote_id: None,
            url: None,
            due_at: None,
        }
    }

    /// Buffer may have the post: no retry until it was looked up there.
    fn unclear(reason: String, due_at: Option<chrono::DateTime<chrono::Utc>>) -> Self {
        Self {
            status: "sending",
            message: Some(reason),
            remote_id: None,
            url: None,
            due_at,
        }
    }
}

const CREATE_POST: &str = "mutation CreatePost($input: CreatePostInput!) { createPost(input: $input) { __typename ... on PostActionSuccess { post { id status dueAt externalLink error { message } } } ... on MutationError { message } } }";

/// Create one Buffer post for one channel.
async fn create_post(
    buffer: &Buffer,
    row: &Row,
    text: &str,
    assets: &[(bool, String)],
    scheduled: Option<chrono::DateTime<chrono::Utc>>,
) -> Outcome {
    let has_video = assets.iter().any(|(video, _)| *video);
    let mut input = json!({
        "text": text,
        "channelId": row.channel_id,
        "schedulingType": if row.notification { "notification" } else { "automatic" },
        "mode": if row.mode == "now" { "shareNow" } else { "addToQueue" },
        "assets": assets.iter().map(|(video, id)| if *video { json!({"video": {"id": id}}) } else { json!({"image": {"id": id}}) }).collect::<Vec<_>>(),
    });
    if let Some(at) = scheduled {
        input["mode"] = json!("customScheduled");
        input["dueAt"] = json!(at);
    }
    match row.service.as_str() {
        "instagram" => {
            input["metadata"] = json!({"instagram": {"type": if has_video { "reel" } else { "post" }, "shouldShareToFeed": true}})
        }
        "facebook" => input["metadata"] = json!({"facebook": {"type": "post"}}),
        _ => {}
    }
    let data = match buffer.graphql(CREATE_POST, json!({"input": input})).await {
        Ok(data) => data,
        Err(error) => {
            return match unclear_reason(&error) {
                Some(reason) => Outcome::unclear(reason.into(), scheduled),
                None => Outcome::failed(failure_text(&error)),
            };
        }
    };
    let result = &data["createPost"];
    if let Some(outcome) = delivery(&result["post"]) {
        return outcome;
    }
    let kind = result["__typename"].as_str().unwrap_or("");
    match result["message"].as_str().filter(|m| !m.trim().is_empty()) {
        Some(message) if !matches!(kind, "UnexpectedError" | "RestProxyError") => {
            Outcome::failed(message.to_owned())
        }
        Some(message) => Outcome::unclear(message.to_owned(), scheduled),
        None => Outcome::unclear(UNCLEAR_ANSWER.into(), scheduled),
    }
}

/// Interpret Buffer's delivery separately from the success of the creation request.
fn delivery(post: &Value) -> Option<Outcome> {
    let remote_id = post["id"].as_str().filter(|id| buffer_id(id))?.to_owned();
    let (status, message) = match post["status"].as_str().unwrap_or("") {
        "sent" => ("sent", None),
        "scheduled" | "sending" => ("queued", None),
        "needs_approval" => ("queued", Some("Waiting for approval in Buffer.".into())),
        "error" => (
            "failed",
            Some(
                post["error"]["message"]
                    .as_str()
                    .filter(|m| !m.is_empty())
                    .unwrap_or("Buffer couldn’t publish this post.")
                    .into(),
            ),
        ),
        // Buffer has the post, so a status this code doesn't know is never a failure.
        _ => ("queued", None),
    };
    Some(Outcome {
        status,
        message,
        remote_id: Some(remote_id),
        url: post["externalLink"]
            .as_str()
            .filter(|u| u.starts_with("https://") && u.len() <= 500)
            .map(str::to_owned),
        due_at: post["dueAt"]
            .as_str()
            .and_then(|d| chrono::DateTime::parse_from_rfc3339(d).ok())
            .map(|d| d.with_timezone(&chrono::Utc)),
    })
}

async fn refresh_delivery(
    c: &mut PgConnection,
    buffer: &Buffer,
    post: &str,
    author: &str,
    channels: &[String],
) -> Result<()> {
    let updates: Vec<Row> = sqlx::query_as(&format!(
        "UPDATE crossposts SET updated_at=now() WHERE post_id=$1 AND author_id=$2
         AND status='queued' AND remote_id IS NOT NULL AND COALESCE(due_at,created_at)<=now()
         AND updated_at < now() - interval '1 minute'
         AND (cardinality($3::text[]) = 0 OR channel_id = ANY($3::text[])) RETURNING {COLUMNS}"
    ))
    .bind(post)
    .bind(author)
    .bind(channels)
    .fetch_all(&mut *c)
    .await?;
    for row in updates {
        let Some(id) = row.remote_id else { continue };
        let outcome = match buffer.graphql(
            "query GetPost($id: PostId!) { post(input: {id: $id}) { id status dueAt externalLink error { message } } }",
            json!({"id": id}),
        ).await {
            Ok(data) => delivery(&data["post"]),
            Err(error) => {
                // Buffer already has this post. Keep its remote ID and never recreate it merely
                // because a status lookup failed.
                sqlx::query("UPDATE crossposts SET message=$4 WHERE post_id=$1 AND channel_id=$2 AND remote_id=$3 AND status='queued'")
                    .bind(post).bind(&row.channel_id).bind(&id).bind(failure_text(&error))
                    .execute(&mut *c).await?;
                None
            }
        };
        if let Some(outcome) = outcome {
            sqlx::query(
                "UPDATE crossposts SET status=$4,message=$5,remote_url=$6,due_at=$7
                 WHERE post_id=$1 AND channel_id=$2 AND remote_id=$3 AND status='queued'",
            )
            .bind(post)
            .bind(&row.channel_id)
            .bind(&id)
            .bind(outcome.status)
            .bind(
                outcome
                    .message
                    .as_deref()
                    .map(|message| buffer.clean(message)),
            )
            .bind(&outcome.url)
            .bind(outcome.due_at)
            .execute(&mut *c)
            .await?;
        }
    }
    Ok(())
}

/// Published public posts with cross-posts waiting to be sent or checked.
async fn pending(State(s): State<AppState>, headers: HeaderMap) -> Result<Json<Value>> {
    let account = current(&s, &headers).await?;
    let ids: Vec<String> = sqlx::query_scalar(
        "SELECT DISTINCT c.post_id FROM crossposts c JOIN posts p ON p.id=c.post_id
         WHERE c.author_id=$1 AND p.status='published' AND p.visibility='public'
           AND (c.status='pending' OR (c.status='sending' AND c.updated_at < now() - interval '10 minutes')
             OR (c.status='sending' AND c.message IS NOT NULL AND c.updated_at < now() - interval '1 minute')
             -- Finished after the app stopped waiting: listed for a while, so it shows the result.
             OR (c.mode='now' AND c.status IN ('sent','failed') AND c.updated_at > now() - interval '5 minutes')
             OR (c.status='queued' AND c.remote_id IS NOT NULL AND COALESCE(c.due_at, c.created_at)<=now()
                 AND c.updated_at < now() - interval '1 minute'))
         LIMIT 20",
    )
    .bind(&account.id)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(json!({"post_ids": ids})))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn buffer_media_excludes_voice_clips() {
        let payload = json!({"media": [
            {"mime": "image/jpeg"},
            {"mime": "audio/wav"},
            {"mime": "video/mp4"},
        ]});
        let mimes: Vec<_> = buffer_media(&payload)
            .filter_map(|item| item["mime"].as_str())
            .collect();
        assert_eq!(mimes, ["image/jpeg", "video/mp4"]);
    }
}
