use crate::{
    error::{ApiError, Result},
    security::*,
    state::{paid, public, Account, AppState},
};
use axum::{
    extract::{FromRequest, FromRequestParts, Path, State},
    http::HeaderMap,
    routing::{get, post, put},
    Json, Router,
};
use serde::{de::DeserializeOwned, Deserialize, Serialize};
use serde_json::{json, Value};
use sqlx::Row;
/// Preserve the API's stable validation response, including malformed JSON and unknown fields.
pub struct ApiJson<T>(pub T);
impl<S: Send + Sync, T: DeserializeOwned> FromRequest<S> for ApiJson<T> {
    type Rejection = ApiError;
    async fn from_request(req: axum::extract::Request, state: &S) -> Result<Self> {
        Json::<T>::from_request(req, state)
            .await
            .map(|Json(v)| Self(v))
            .map_err(|_| ApiError::invalid("invalid_request"))
    }
}
pub struct ApiQuery<T>(pub T);
impl<S: Send + Sync, T: DeserializeOwned> FromRequestParts<S> for ApiQuery<T> {
    type Rejection = ApiError;
    async fn from_request_parts(parts: &mut axum::http::request::Parts, state: &S) -> Result<Self> {
        axum::extract::Query::<T>::from_request_parts(parts, state)
            .await
            .map(|axum::extract::Query(v)| Self(v))
            .map_err(|_| ApiError::invalid("invalid_request"))
    }
}
use ApiQuery as Query;
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Email {
    email: String,
    /// The app's language for the code email (docs/i18n.md); else `Accept-Language`.
    #[serde(default)]
    language: Option<String>,
}
#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Signup {
    pub email: String,
    pub username: String,
    pub verification_id: String,
    pub code: String,
    pub bundle: Value,
    /// Base64 login proof of the password (docs/specs/login.md); the server keeps its hash.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub password_verifier: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub contact_discovery: Option<bool>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Finish {
    challenge_id: String,
    signature: String,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct BundleUpdate {
    expected_revision: i32,
    bundle: Value,
    signature: String,
    /// `"recovery"`: the recovery key was just used; the update must replace it.
    #[serde(default)]
    reason: Option<String>,
    /// The login proof for a new password wrapper (docs/specs/login.md).
    #[serde(default)]
    password_verifier: Option<String>,
}
#[derive(Deserialize)]
struct People {
    #[serde(default)]
    q: String,
    #[serde(default = "thirty")]
    limit: i64,
}
fn thirty() -> i64 {
    30
}
pub fn router() -> Router<AppState> {
    Router::new()
        .route("/client-config", get(config))
        .route("/health", get(health))
        .route("/health/providers", get(provider_health))
        .route("/public/preview", get(public_preview))
        .route("/public/posts/{id}", get(public_post))
        .route("/public/posts/{id}/replies", get(public_replies))
        // A post opened by share link shows its author's profile: guests see the public posts.
        .route("/public/authors/{id}/posts", get(public_author_posts))
        .route(
            "/public/posts/{id}/media/{index}/{part}",
            get(public_post_media),
        )
        .route("/auth/email/request", post(email_request))
        .route("/auth/signup", post(signup))
        .route("/auth/username", get(username_check))
        .route("/auth/challenge", post(challenge))
        .route("/auth/finish", post(finish))
        .route("/auth/logout", post(logout))
        .route("/me", get(me))
        .route("/me/bundle", put(bundle))
        .route("/me/history", put(history))
        .route("/development/entitlement", post(entitlement))
        .route("/people", get(people))
        .route("/following", get(following))
        .route("/people/{id}", get(person))
        .route("/peers/{id}", get(peer))
        .route("/people/{id}/follow", post(follow).delete(unfollow))
}
async fn config(State(s): State<AppState>) -> Json<Value> {
    Json(
        json!({"development_preview":s.settings.development&&s.settings.allow_development_fixtures,"public_posting_ready":false,"profile_validation_ready":false,"product_name":s.settings.product_name,"web_url":s.settings.web_url(),"rp_id":s.settings.rp_id,"chat_file_bytes":s.settings.limits.chat_file_bytes,"stickers":{"per_pack":s.settings.limits.stickers.per_pack,"packs":s.settings.limits.stickers.packs,"stickers":s.settings.limits.stickers.stickers,"storage_bytes":s.settings.limits.stickers.storage_bytes,"object_bytes":s.settings.limits.stickers.object_bytes,"telegram_import":s.settings.telegram_bot_token.as_deref().is_some_and(|t|!t.is_empty())}}),
    )
}
async fn health(State(s): State<AppState>) -> Result<Json<Value>> {
    sqlx::query("SELECT 1").execute(&s.pool).await?;
    Ok(Json(json!({"status":"ok","version":"0.1.0"})))
}

/// The check providers' last state (`provider_health.rs`), without their messages. Admin only
/// (owner, 6 Dec 2026): a public view told attackers when Sightengine's quota was used up. The
/// admin is the signed-in account whose email is `SOCIALHUB_ADMIN_EMAIL`; on the server itself,
/// `socialhub-server providers` shows the same.
async fn provider_health(
    State(s): State<AppState>,
    headers: axum::http::HeaderMap,
) -> Result<Json<Value>> {
    let actor = current(&s, &headers).await?;
    let admin = s.settings.moderation.admin_email.as_deref();
    let is_admin = match (actor.email.as_deref(), admin) {
        (Some(email), Some(admin)) => email.trim().eq_ignore_ascii_case(admin.trim()),
        _ => false,
    };
    if !is_admin {
        return Err(ApiError::new(403, "admin_required"));
    }
    Ok(Json(crate::provider_health::status(&s, false).await?))
}

#[derive(sqlx::FromRow)]
struct PublicPersonRow {
    id: String,
    username: String,
    name: String,
    city: Option<String>,
    profile: Value,
    signing_public_key: String,
    photo_version: Option<i64>,
}

#[derive(sqlx::FromRow)]
struct PublicPostRow {
    id: String,
    author_id: String,
    username: String,
    payload: Value,
    created_at: chrono::DateTime<chrono::Utc>,
    edited_at: Option<chrono::DateTime<chrono::Utc>>,
    signing_public_key: String,
    photo_version: Option<i64>,
    labels: Option<Value>,
    crosspost_links: Value,
    profile_pinned_at: Option<chrono::DateTime<chrono::Utc>>,
}

fn public_post_view(row: PublicPostRow) -> Value {
    let media: Vec<_> = row.payload["media"]
        .as_array()
        .into_iter()
        .flatten()
        .enumerate()
        .map(|(index, item)| {
            json!({
                "index": index, "mime": item["mime"], "size": item["size"],
                "preview": item["preview"].is_object(), "feed": item["feed"].is_object(),
                "poster": item["poster"].is_object(),
                "document": if item["document"].is_object() {
                    json!({"filename":item["document"]["filename"],"size":item["document"]["size"],"mime":item["document"]["mime"],"pages":item["document"]["pages"]})
                } else { Value::Null },
            })
        })
        .collect();
    let mut view = json!({
        "id": row.id, "author_id": row.author_id, "username": row.username,
        "text": row.payload["text"], "created_at": row.created_at, "edited_at": row.edited_at,
        "signing_public_key": row.signing_public_key, "photo_version": row.photo_version,
        "location": row.payload["location"], "media": media, "labels": row.labels,
        "crosspost_links": row.crosspost_links, "profile_pinned_at": row.profile_pinned_at,
    });
    if row.payload["poll"].is_object() {
        view["poll"] = row.payload["poll"].clone();
    }
    view
}

const PUBLIC_POST_SELECT: &str =
    "SELECT p.id, p.author_id, a.username, p.payload, p.created_at, p.edited_at, a.signing_public_key,
            image.version AS photo_version, p.labels, p.profile_pinned_at, ({links}) AS crosspost_links
     FROM posts p JOIN accounts a ON a.id = p.author_id
     LEFT JOIN profile_images image ON image.account_id=a.id AND image.kind='public'
     WHERE p.kind = 'post' AND p.parent_id IS NULL AND p.visibility = 'public' AND p.status = 'published'
       AND a.username IS NOT NULL AND NOT a.synthetic AND p.payload->>'text' IS NOT NULL";

async fn public_preview(State(s): State<AppState>) -> Result<Json<Value>> {
    let people: Vec<PublicPersonRow> = sqlx::query_as(
        "SELECT a.id, a.username, coalesce(nullif(left(a.public_profile->>'name', 80), ''), a.username) AS name,
                nullif(left(a.public_profile->>'city', 80), '') AS city, a.public_profile::jsonb AS profile,
                a.signing_public_key, image.version AS photo_version
         FROM accounts a LEFT JOIN profile_images image ON image.account_id=a.id AND image.kind='public'
         WHERE a.username IS NOT NULL AND NOT a.synthetic AND a.profile_status = 'validated'
           AND a.public_profile::jsonb->'guest_visible' = 'true'::jsonb
         ORDER BY a.created_at DESC, a.id LIMIT 20",
    ).fetch_all(&s.pool).await?;
    let posts: Vec<PublicPostRow> = sqlx::query_as(&format!(
        "{} ORDER BY p.sequence DESC LIMIT 20",
        public_post_select()
    ))
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(json!({
        "people": people.into_iter().map(|row| {
            let mut person = json!({"id":row.id,"username":row.username,"name":row.name,"city":row.city,
                "signing_public_key":row.signing_public_key,"photo_version":row.photo_version});
            if let Some(interests) = crate::interests::public_interests(&row.profile) {
                person["interests"] = interests;
            }
            person
        }).collect::<Vec<_>>(),
        "posts": posts.into_iter().map(public_post_view).collect::<Vec<_>>(),
    })))
}

/// Published public roots by one author, using the same view as the guest feed.
async fn public_author_posts(
    State(s): State<AppState>,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    opaque_id(&id)?;
    let posts: Vec<PublicPostRow> = sqlx::query_as(&format!(
        "{} AND p.author_id=$1 ORDER BY p.profile_pinned_at DESC NULLS LAST, p.sequence DESC LIMIT 50",
        public_post_select()
    ))
    .bind(&id)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(
        json!({"posts": posts.into_iter().map(public_post_view).collect::<Vec<_>>()}),
    ))
}

fn public_post_select() -> String {
    PUBLIC_POST_SELECT.replace("{links}", crate::crosspost::PUBLIC_LINKS)
}

async fn public_post(State(s): State<AppState>, Path(id): Path<String>) -> Result<Json<Value>> {
    opaque_id(&id)?;
    let post = sqlx::query_as(&format!("{} AND p.id=$1", public_post_select()))
        .bind(&id)
        .fetch_optional(&s.pool)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    Ok(Json(public_post_view(post)))
}

async fn public_post_media(
    State(s): State<AppState>,
    Path((id, index, part)): Path<(String, usize, String)>,
    headers: HeaderMap,
) -> Result<axum::response::Response> {
    opaque_id(&id)?;
    let payload: Value = sqlx::query_scalar(
        "SELECT p.payload FROM posts p JOIN accounts a ON a.id=p.author_id
         WHERE p.id=$1 AND p.parent_id IS NULL AND p.visibility='public' AND p.status='published'
           AND a.username IS NOT NULL AND NOT a.synthetic AND p.payload->>'text' IS NOT NULL",
    )
    .bind(&id)
    .fetch_optional(&s.pool)
    .await?
    .ok_or_else(ApiError::unavailable)?;
    let item = payload["media"]
        .get(index)
        .ok_or_else(ApiError::unavailable)?;
    let manifest = match part.as_str() {
        "full" => item,
        "thumb" => &item["preview"],
        "feed" => &item["feed"],
        "poster" => &item["poster"],
        "document" => &item["document"],
        _ => return Err(ApiError::unavailable()),
    };
    crate::media::public_media(
        s,
        &id,
        manifest,
        headers.get(axum::http::header::RANGE),
        part == "document",
    )
    .await
}

async fn public_replies(State(s): State<AppState>, Path(id): Path<String>) -> Result<Json<Value>> {
    opaque_id(&id)?;
    let rows: Vec<(String, String, String)> = sqlx::query_as(
        "SELECT reply.id, author.username, reply.payload->>'text'
         FROM posts reply
         JOIN posts parent ON parent.id = reply.parent_id
         JOIN accounts parent_author ON parent_author.id = parent.author_id
         JOIN accounts author ON author.id = reply.author_id
         WHERE parent.id = $1 AND parent.parent_id IS NULL
           AND parent.visibility = 'public' AND parent.status = 'published'
           AND parent_author.username IS NOT NULL AND NOT parent_author.synthetic AND parent.payload->>'text' IS NOT NULL
           AND reply.visibility = 'public' AND reply.status = 'published'
           AND author.username IS NOT NULL AND NOT author.synthetic AND reply.payload->>'text' IS NOT NULL
         ORDER BY reply.sequence DESC LIMIT 100",
    )
    .bind(id)
    .fetch_all(&s.pool)
    .await?;
    let replies: Vec<_> = rows
        .into_iter()
        .rev()
        .map(|(id, author, text)| json!({"id": id, "author": author, "text": text}))
        .collect();
    Ok(Json(json!({"replies": replies})))
}

async fn email_request(
    State(s): State<AppState>,
    h: axum::http::HeaderMap,
    ApiJson(d): ApiJson<Email>,
) -> Result<Json<Value>> {
    let hint = crate::i18n::request_language(d.language.as_deref(), &h);
    if !(3..=254).contains(&d.email.chars().count()) {
        return Err(ApiError::invalid("invalid_request"));
    }
    let email = d.email.trim().to_lowercase();
    if !email.contains('@') || email.contains(['\n', '\r']) {
        return Err(ApiError::invalid("invalid_email"));
    }
    crate::signup_access::require(&s, &email).await?;
    crate::signup_access::require_room(&s, &email).await?;
    if !s.settings.development || !s.settings.allow_development_fixtures {
        let existing: bool =
            sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE email=$1)")
                .bind(&email)
                .fetch_one(&s.pool)
                .await?;
        if existing {
            // Same answer as for a new address (docs/specs/login.md): the address gets a
            // "you already have an account" email instead of a code, so the form doesn't
            // reveal which addresses have accounts.
            crate::security::rate_strict(&s, &crate::security::email_key(&email), 5).await?;
            let lang = crate::i18n::email_language(&s, &email, Some(hint)).await;
            let product = [("product", s.settings.product_name.as_str())];
            let subject = crate::i18n::t(lang, "email.signupExistingSubject", &product);
            let body = crate::i18n::t(lang, "email.signupExistingBody", &product);
            let id = uid();
            deliver_email(
                &s,
                &email,
                &subject,
                &body,
                &id,
                json!({"email":email,"existing":true,"subject":subject,"body":body}),
            )
            .await?;
            return Ok(Json(
                json!({"verification_id": id, "delivery": delivery(&s)}),
            ));
        }
    }
    let id = create_email_code(
        &s,
        &email,
        crate::key_release::EmailPurpose::Signup,
        CodeDelivery::Required,
        Some(hint),
    )
    .await?;
    Ok(Json(
        json!({"verification_id": id, "delivery": delivery(&s)}),
    ))
}

fn delivery(s: &AppState) -> &'static str {
    if s.settings.smtp_host.is_some() || s.settings.brevo_api_key.is_some() {
        "email"
    } else {
        "development_mailbox"
    }
}

/// Email a 6-digit, single-use, 10-minute code (signup, login on a new device, re-auth).
/// At most 5 requests a minute and 5 live codes per address. Returns the verification id.
pub(crate) async fn issue_email_code(
    s: &AppState,
    email: &str,
    kind: crate::key_release::EmailPurpose,
) -> Result<String> {
    create_email_code(s, email, kind, CodeDelivery::Required, None).await
}

enum CodeDelivery {
    Required,
    Anonymous { deliver: bool },
}

/// Reserve the same verification and limits for every address in an anonymous flow.
pub(crate) async fn reserve_email_code(
    s: &AppState,
    email: &str,
    kind: crate::key_release::EmailPurpose,
    deliver: bool,
) -> Result<String> {
    create_email_code(s, email, kind, CodeDelivery::Anonymous { deliver }, None).await
}

async fn create_email_code(
    s: &AppState,
    email: &str,
    kind: crate::key_release::EmailPurpose,
    delivery: CodeDelivery,
    hint: Option<&str>,
) -> Result<String> {
    crate::security::rate_strict(s, &crate::security::email_key(email), 5).await?;
    let mut tx = s.pool.begin().await?;
    // Serialize the live-code count with the reservation for this address.
    sqlx::query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))")
        .bind(email)
        .execute(&mut *tx)
        .await?;
    let count: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM email_verifications WHERE email=$1 AND expires_at>now() AND NOT used",
    )
    .bind(email)
    .fetch_one(&mut *tx)
    .await?;
    if count >= 5 {
        return Err(ApiError::new(429, "rate_limited"));
    }
    let id = uid();
    use rand::Rng;
    let code = format!("{:06}", rand::thread_rng().gen_range(0..1_000_000));
    let verifier = kind.verifier(&id, &code);
    sqlx::query("INSERT INTO email_verifications(id,email,verifier,expires_at,attempts,used,purpose)VALUES($1,$2,$3,now()+interval '10 minutes',0,false,$4)")
        .bind(&id).bind(email).bind(verifier).bind(kind.as_str()).execute(&mut *tx).await?;
    tx.commit().await?;
    if !matches!(delivery, CodeDelivery::Anonymous { deliver: false }) {
        let state = s.clone();
        let hint = hint.map(str::to_owned);
        let address = email.to_owned();
        let verification = id.clone();
        let send = async move {
            use crate::key_release::EmailPurpose;
            let lang = crate::i18n::email_language(&state, &address, hint.as_deref()).await;
            let (subject_key, body_key) = match kind {
                EmailPurpose::Login => ("email.codeLoginSubject", "email.codeLoginBody"),
                EmailPurpose::LegacyLogin => {
                    ("email.codeLegacyLoginSubject", "email.codeLegacyLoginBody")
                }
                EmailPurpose::Recovery => ("email.codeRecoverySubject", "email.codeRecoveryBody"),
                _ => (
                    "email.codeVerificationSubject",
                    "email.codeVerificationBody",
                ),
            };
            let args = [
                ("product", state.settings.product_name.as_str()),
                ("code", code.as_str()),
            ];
            let subject = crate::i18n::t(lang, subject_key, &args);
            let body = crate::i18n::t(lang, body_key, &args);
            let mailbox = json!({"email":address,"code":code,"subject":subject,"body":body});
            deliver_email(&state, &address, &subject, &body, &verification, mailbox).await
        };
        match delivery {
            CodeDelivery::Required => {
                if let Err(error) = send.await {
                    sqlx::query("DELETE FROM email_verifications WHERE id=$1")
                        .bind(&id)
                        .execute(&s.pool)
                        .await?;
                    return Err(error);
                }
            }
            CodeDelivery::Anonymous { .. } if !s.settings.development => {
                // Keep provider latency and failures out of the unauthenticated response.
                tokio::spawn(async move {
                    if send.await.is_err() {
                        eprintln!("anonymous email-code delivery failed");
                    }
                });
            }
            CodeDelivery::Anonymous { .. } => {
                // Local mailbox readers can fetch the code as soon as the API responds.
                let _ = send.await;
            }
        }
    }
    Ok(id)
}
/// Send one plain-text email through Brevo, SMTP, or (development only) the local mailbox, where
/// `mailbox` is written as the file `<id>` instead.
pub(crate) async fn deliver_email(
    s: &AppState,
    email: &str,
    subject: &str,
    body: &str,
    id: &str,
    mailbox: Value,
) -> Result<()> {
    if let Some(key) = &s.settings.brevo_api_key {
        let unavailable = |_| ApiError::new(503, "email_delivery_unavailable");
        let mut credential = reqwest::header::HeaderValue::from_str(key)
            .map_err(|_| ApiError::new(503, "email_delivery_unavailable"))?;
        credential.set_sensitive(true);
        crate::http::builder()
            .timeout(std::time::Duration::from_secs(10))
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(unavailable)?
            .post("https://api.brevo.com/v3/smtp/email")
            .header("api-key", credential)
            .header("content-type", "application/json")
            .body(
                json!({
                    "sender": {"email": s.settings.smtp_from, "name": s.settings.product_name},
                    "to": [{"email": email}],
                    "subject": subject,
                    "textContent": body,
                })
                .to_string(),
            )
            .send()
            .await
            .map_err(unavailable)
            .and_then(|response| {
                if response.status().is_success() {
                    Ok(())
                } else {
                    Err(ApiError::new(503, "email_delivery_unavailable"))
                }
            })?;
    } else if let Some(host) = &s.settings.smtp_host {
        use lettre::{
            transport::smtp::authentication::Credentials, AsyncSmtpTransport, AsyncTransport,
            Message, Tokio1Executor,
        };
        let message = Message::builder()
            .from(
                s.settings
                    .smtp_from
                    .parse()
                    .map_err(|_| ApiError::new(503, "email_delivery_unavailable"))?,
            )
            .to(email
                .parse()
                .map_err(|_| ApiError::invalid("invalid_email"))?)
            .subject(subject)
            .body(body.to_string())
            .map_err(|_| ApiError::new(503, "email_delivery_unavailable"))?;
        let relay = if s.settings.smtp_tls == "tls" {
            AsyncSmtpTransport::<Tokio1Executor>::relay(host)
        } else {
            AsyncSmtpTransport::<Tokio1Executor>::starttls_relay(host)
        };
        let mut transport = relay
            .map_err(|_| ApiError::new(503, "email_delivery_unavailable"))?
            .port(s.settings.smtp_port)
            .timeout(Some(std::time::Duration::from_secs(10)));
        if let Some(user) = &s.settings.smtp_user {
            transport = transport.credentials(Credentials::new(
                user.clone(),
                s.settings.smtp_password.clone().unwrap_or_default(),
            ))
        }
        transport
            .build()
            .send(message)
            .await
            .map_err(|_| ApiError::new(503, "email_delivery_unavailable"))?;
    } else if !s.settings.development {
        return Err(ApiError::new(503, "email_delivery_unavailable"));
    } else {
        use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
        let dir = std::path::Path::new(".local/development-mailbox");
        std::fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(dir)
            .map_err(|_| ApiError::new(500, "internal_error"))?;
        use std::io::Write;
        let mut f = std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(dir.join(id))
            .map_err(|_| ApiError::new(500, "internal_error"))?;
        f.write_all(mailbox.to_string().as_bytes())
            .map_err(|_| ApiError::new(500, "internal_error"))?;
    }
    Ok(())
}
/// 3–40 characters, starting with a–z, then a–z, 0–9 or `_`.
pub fn valid_username(name: &str) -> bool {
    (3..=40).contains(&name.len())
        && name.as_bytes()[0].is_ascii_lowercase()
        && name
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
}
/// 409 `username_taken` when an account already uses the name.
pub(crate) async fn username_free(s: &AppState, name: &str) -> Result<()> {
    let taken: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE username=$1)")
        .bind(name)
        .fetch_one(&s.pool)
        .await?;
    if taken {
        return Err(ApiError::new(409, "username_taken"));
    }
    Ok(())
}
/// Valid variants of `name` (digits and underscores appended), shortened to fit 40 characters.
fn username_candidates(name: &str) -> Vec<String> {
    let mut out = vec![];
    let mut push = |suffix: String| {
        let keep = 40usize.saturating_sub(suffix.len()).min(name.len());
        let candidate = format!("{}{suffix}", &name[..keep]);
        if valid_username(&candidate) && candidate != name && !out.contains(&candidate) {
            out.push(candidate);
        }
    };
    for n in 2..=9 {
        push(format!("_{n}"));
    }
    for n in [42, 7, 23, 99, 11, 2026] {
        push(n.to_string());
    }
    for n in 10..=99 {
        push(format!("_{n}"));
    }
    out
}
#[derive(Deserialize)]
struct UsernameQuery {
    name: String,
}
/// Unauthenticated availability check for the signup form (rate limited per client IP).
async fn username_check(
    State(s): State<AppState>,
    ip: crate::limits::ClientIp,
    Query(q): Query<UsernameQuery>,
) -> Result<Json<Value>> {
    let key = ip.key();
    crate::limits::check(
        &s,
        &[crate::limits::Subject {
            scope: "username",
            who: &key,
            window: &s.settings.limits.per_ip.username_checks,
        }],
        "rate_limited",
    )
    .await?;
    let name = q.name.trim();
    if !valid_username(name) {
        return Ok(Json(
            json!({"valid":false,"available":false,"suggestions":[]}),
        ));
    }
    let mut names = username_candidates(name);
    names.insert(0, name.to_owned());
    let taken: Vec<String> =
        sqlx::query_scalar("SELECT username FROM accounts WHERE username=ANY($1)")
            .bind(&names)
            .fetch_all(&s.pool)
            .await?;
    let available = !taken.iter().any(|t| t == name);
    let suggestions: Vec<&String> = names[1..]
        .iter()
        .filter(|n| !taken.contains(n))
        .take(3)
        .collect();
    Ok(Json(
        json!({"valid":true,"available":available,"suggestions":if available {vec![]} else {suggestions}}),
    ))
}
pub(crate) async fn signup_fields(s: &AppState, d: &Signup) -> Result<String> {
    if d.email.len() > 254 || d.username.len() > 40 || d.code.chars().count() != 6 {
        return Err(ApiError::invalid("invalid_request"));
    }
    if !valid_username(&d.username) {
        return Err(ApiError::invalid("invalid_username"));
    }
    let email = d.email.trim().to_lowercase();
    crate::signup_access::require(s, &email).await?;
    crate::signup_access::require_room(s, &email).await?;
    // A suspension does not end by deleting the account and signing up again.
    if crate::privacy::held(&mut *s.pool.acquire().await?, &email).await? {
        return Err(ApiError::new(403, "account_suspended"));
    }
    Ok(email)
}
/// Accounts created per client address (owner, 6 Dec 2026): a keyed hash of the address in
/// Dragonfly for the window's length only (never stored with the account), with the in-process
/// fallback while Dragonfly fails. Test runs with the honoured secret are not counted.
pub(crate) async fn signup_ip_limit(
    s: &AppState,
    ip: &crate::limits::ClientIp,
    headers: &axum::http::HeaderMap,
) -> Result<()> {
    if crate::test_accounts::requested(s, headers) {
        return Ok(());
    }
    crate::limits::check_strict(
        s,
        &[crate::limits::Subject {
            scope: "signup-ip",
            who: &ip.key(),
            window: &s.settings.limits.signups_per_ip,
        }],
        "signup_rate_limited",
    )
    .await
}
async fn signup(
    State(s): State<AppState>,
    ip: crate::limits::ClientIp,
    headers: axum::http::HeaderMap,
    ApiJson(d): ApiJson<Signup>,
) -> Result<Json<Value>> {
    let email = signup_fields(&s, &d).await?;
    username_free(&s, &d.username).await?;
    validate_bundle(&d.bundle, None)?;
    crate::key_release::verify_code(
        &s,
        &d.verification_id,
        &email,
        &d.code,
        &[crate::key_release::EmailPurpose::Signup],
    )
    .await?;
    signup_ip_limit(&s, &ip, &headers).await?;
    let mut tx = s.pool.begin().await?;
    let exists: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE email=$1)")
        .bind(&email)
        .fetch_one(&mut *tx)
        .await?;
    if exists {
        return Err(ApiError::new(409, "account_conflict"));
    }
    crate::key_release::consume(&mut tx, &d.verification_id).await?;
    crate::key_release::succeed(&s, &crate::key_release::email_key(&email)).await?;
    let verifier = d
        .password_verifier
        .as_deref()
        .map(crate::login::verifier)
        .transpose()?;
    let a=sqlx::query_as::<_,Account>("INSERT INTO accounts(id,email,username,bundle,auth_public_key,signing_public_key,receiving_public_key,synthetic,pq_identity,password_verifier,contact_discovery)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) RETURNING *").bind(string(&d.bundle,"account_id")?).bind(&email).bind(d.username).bind(&d.bundle).bind(string(&d.bundle,"auth_public_key")?).bind(string(&d.bundle,"signing_public_key")?).bind(string(&d.bundle,"receiving_public_key")?).bind(crate::test_accounts::at_creation(&s, &headers, Some(&email))).bind(d.bundle.get("pq").filter(|v| v.is_object())).bind(verifier).bind(d.contact_discovery.unwrap_or(false)).fetch_one(&mut *tx).await?;
    // The email was just verified: the launch promo goes to the first signups.
    crate::quota::grant_launch_promo(&mut tx, &s, &a.id).await?;
    let token = crate::account_security::issue(
        &mut tx,
        &a.id,
        &headers,
        crate::account_security::Login::Signup,
    )
    .await?
    .token;
    tx.commit().await?;
    Ok(Json(
        json!({"token":token,"account":public(&a),"revision":a.revision}),
    ))
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ChallengeRequest {
    email: String,
    /// The device already holds the account's keys: it names the auth key it will sign with.
    #[serde(default)]
    auth_public_key: Option<String>,
}
/// Session renewal for a device that already has the account's keys. An unknown address and a
/// key that doesn't match get the same `401` (docs/specs/login.md, no account enumeration);
/// new devices log in through `/auth/login/*`, passkeys or pairing.
async fn challenge(
    State(s): State<AppState>,
    ApiJson(d): ApiJson<ChallengeRequest>,
) -> Result<Json<Value>> {
    if !(3..=254).contains(&d.email.len()) {
        return Err(ApiError::invalid("invalid_request"));
    }
    let email = d.email.trim().to_lowercase();
    // Its own counter: sharing the email-code one let session renewals use up the 5 codes.
    rate(
        &s,
        &format!("challenge:{}", crate::security::email_key(&email)),
        20,
    )
    .await?;
    let a = sqlx::query_as::<_, Account>("SELECT * FROM accounts WHERE email=$1")
        .bind(email)
        .fetch_optional(&s.pool)
        .await?
        .filter(|a| {
            use subtle::ConstantTimeEq;
            let key = d.auth_public_key.as_deref().unwrap_or("");
            bool::from(a.auth_public_key.as_bytes().ct_eq(key.as_bytes()))
        })
        .ok_or_else(|| ApiError::new(401, "authentication_required"))?;
    crate::key_release::check(&s, &crate::key_release::login_key(&a.id)).await?;
    let challenge =
        crate::key_release::login_challenge(&mut *s.pool.acquire().await?, &a, None).await?;
    // Public keys only: the wrappers (password, passkey, recovery) and the encrypted vault are
    // released to a new device after an email code, a passkey or a pairing approval.
    Ok(Json(
        json!({"challenge":challenge,"bundle":crate::key_release::public_bundle(a.bundle.as_ref().ok_or_else(ApiError::unavailable)?),"revision":a.revision,"key_material":"verification_required"}),
    ))
}
async fn finish(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Finish>,
) -> Result<Json<Value>> {
    if d.signature.len() > 128 {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut tx = s.pool.begin().await?;
    let c = sqlx::query("SELECT * FROM challenges WHERE id=$1 FOR UPDATE")
        .bind(&d.challenge_id)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(|| ApiError::new(401, "authentication_required"))?;
    let payload: Value = c.get("payload");
    if c.get::<bool, _>("used")
        || payload["purpose"] != "login"
        || c.get::<chrono::DateTime<chrono::Utc>, _>("expires_at") <= chrono::Utc::now()
    {
        return Err(ApiError::new(401, "authentication_required"));
    }
    let a = sqlx::query_as::<_, Account>("SELECT * FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(c.get::<String, _>("account_id"))
        .fetch_one(&mut *tx)
        .await?;
    let throttle = crate::key_release::login_key(&a.id);
    crate::key_release::check(&s, &throttle).await?;
    if let Err(e) = verify(&a.auth_public_key, &payload, &d.signature) {
        drop(tx);
        crate::key_release::fail(&s, &throttle).await?;
        return Err(e);
    }
    crate::key_release::succeed(&s, &throttle).await?;
    sqlx::query("UPDATE challenges SET used=true WHERE id=$1")
        .bind(d.challenge_id)
        .execute(&mut *tx)
        .await?;
    // A challenge from a key-material release (email or authenticator code) or a device link
    // approved by a signed-in device is a strong sign-in; otherwise it renews with keys only.
    let via = payload["via"].as_str().map(str::to_owned);
    let paired = crate::pairing::approved_for(&mut tx, &a.id, &h).await?;
    let login = match (via.as_deref(), paired) {
        (Some("password"), _) => crate::account_security::Login::Password,
        (Some(method), _) => crate::account_security::Login::Strong(method),
        (None, true) => crate::account_security::Login::Strong("pairing"),
        (None, false) => crate::account_security::Login::Renew,
    };
    let issued = crate::account_security::issue(&mut tx, &a.id, &h, login).await?;
    tx.commit().await?;
    crate::account_security::issued(&s, &a.id, &issued).await;
    Ok(Json(
        json!({"token":issued.token,"account":public(&a),"revision":a.revision}),
    ))
}
async fn logout(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if !a.anonymous() {
        crate::account_security::logout(&s, &h, &a.id).await?;
    }
    let token = h["authorization"]
        .to_str()
        .unwrap_or("")
        .trim_start_matches("Bearer ");
    sqlx::query("DELETE FROM login_sessions WHERE token_hash=$1")
        .bind(hash(token.as_bytes()))
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"logged_out":true})))
}
async fn me(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    Ok(Json(
        json!({"account":public(&a),"email":a.email,"revision":a.revision,"share_met_history":a.share_met_history,"plan":a.plan,"profile_status":a.profile_status,"bundle":a.bundle}),
    ))
}
async fn bundle(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<BundleUpdate>,
) -> Result<Json<Value>> {
    if d.expected_revision < 1 {
        return Err(ApiError::invalid("invalid_request"));
    }
    let a = current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let a = sqlx::query_as::<_, Account>("SELECT * FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(a.id)
        .fetch_one(&mut *tx)
        .await?;
    validate_bundle(&d.bundle, Some(&a.id))?;
    if a.revision != d.expected_revision {
        return Err(ApiError::new(409, "stale_revision"));
    }
    if d.bundle["auth_public_key"] != a.auth_public_key
        || d.bundle["signing_public_key"] != a.signing_public_key
        || d.bundle["receiving_public_key"] != a.receiving_public_key
    {
        return Err(ApiError::new(409, "identity_migration_required"));
    }
    // The PQ identity is added once (migration of an older account) and never changed or
    // dropped afterwards, so peers that pinned it can't be downgraded through the server.
    let pq = d.bundle.get("pq").filter(|v| v.is_object()).cloned();
    if a.pq_identity.is_some() && a.pq_identity != pq {
        return Err(ApiError::new(409, "identity_migration_required"));
    }
    let old = a.bundle.clone().unwrap_or(Value::Null);
    let recovery = match d.reason.as_deref() {
        None | Some("recovery_upgrade") => false,
        Some("recovery") => true,
        Some(_) => return Err(ApiError::invalid("invalid_request")),
    };
    // A used recovery key is replaced in the same update (docs/specs/account-security.md);
    // without a password wrap the new key waits as `recovery_pending` (PA-14).
    let new_pending = d.bundle["recovery_pending"].is_object()
        && d.bundle["recovery_pending"] != old["recovery_pending"];
    if recovery
        && !new_pending
        && (d.bundle["recovery_wrapper"].is_null()
            || d.bundle["recovery_wrapper"] == old["recovery_wrapper"])
    {
        return Err(ApiError::invalid("recovery_key_rotation_required"));
    }
    crate::security::check_recovery_upgrade(
        &s,
        &mut tx,
        &a.id,
        (&old, &d.bundle),
        new_pending,
        d.password_verifier.is_some(),
    )
    .await?;
    // Credential changes need a recent re-authentication; adding the PQ identity doesn't.
    if !crate::account_security::only_adds_pq(&old, &d.bundle) {
        crate::account_security::require_recent(&s, &h).await?;
    }
    let alerts = crate::account_security::bundle_alerts(&old, &d.bundle, recovery);
    verify(
        &a.auth_public_key,
        &json!({"purpose":"bundle-update","account_id":a.id,"expected_revision":d.expected_revision,"bundle":d.bundle}),
        &d.signature,
    )?;
    let added_pq = a.pq_identity.is_none() && pq.is_some();
    // A new password wrapper replaces the password check with it (none sent: the account
    // falls back to the legacy path until the next password login stores one).
    // Without a password wrap the login record's salt says which password it is (PA-14).
    let new_password =
        if old["password_login"].is_object() || d.bundle["password_login"].is_object() {
            crate::security::password_salt(&old) != crate::security::password_salt(&d.bundle)
        } else {
            old["master_wrapper"] != d.bundle["master_wrapper"]
        };
    let verifier = match (&d.password_verifier, new_password) {
        (Some(proof), true) => Some(crate::login::verifier(proof)?),
        _ => None,
    };
    sqlx::query("UPDATE accounts SET bundle=$1,revision=revision+1,pq_identity=coalesce(pq_identity,$3),password_verifier=CASE WHEN $4 THEN $5 ELSE password_verifier END WHERE id=$2")
        .bind(d.bundle)
        .bind(&a.id)
        .bind(pq)
        .bind(new_password)
        .bind(verifier)
        .execute(&mut *tx)
        .await?;
    if added_pq {
        // Connections cache peers by revision: bump the rows that show this account, so every
        // connection re-pins it with its new PQ identity and seals hybrid grants from then on.
        // Same lock order as other connection writers (owner rows first).
        sqlx::query("SELECT id FROM accounts WHERE id IN (SELECT owner_id FROM connections WHERE peer_id=$1) ORDER BY id FOR UPDATE")
            .bind(&a.id)
            .execute(&mut *tx)
            .await?;
        sqlx::query("UPDATE connections SET revision=revision WHERE peer_id=$1")
            .bind(&a.id)
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await?;
    let platform = crate::account_security::platform(&h);
    for alert in alerts {
        crate::account_security::alert(&s, &a.id, alert, &platform, None).await;
    }
    Ok(Json(json!({"revision":a.revision+1})))
}
async fn history(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Value>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !exact(&d, &["share_met_history"]) || !d["share_met_history"].is_boolean() {
        return Err(ApiError::invalid("invalid_settings"));
    }
    sqlx::query("UPDATE accounts SET share_met_history=$1 WHERE id=$2")
        .bind(d["share_met_history"].as_bool().unwrap())
        .bind(a.id)
        .execute(&s.pool)
        .await?;
    Ok(Json(
        json!({"share_met_history":d["share_met_history"],"applies_to":"future_admissions"}),
    ))
}
async fn entitlement(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !(s.settings.development && s.settings.allow_development_fixtures) {
        return Err(ApiError::unavailable());
    }
    sqlx::query(
        "UPDATE accounts SET plan='basic',profile_status='development_fixture' WHERE id=$1",
    )
    .bind(a.id)
    .execute(&s.pool)
    .await?;
    Ok(Json(
        json!({"development_only":true,"profile_status":"development_fixture","production_validated":false}),
    ))
}
async fn people(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(d): Query<People>,
) -> Result<Json<Value>> {
    let viewer = current_device(&s, &h).await?;
    paid(&s.settings, &viewer)?;
    if !(1..=100).contains(&d.limit) || d.q.chars().count() > 40 {
        return Err(ApiError::invalid("invalid_page"));
    }
    let q =
        d.q.replace('\\', "\\\\")
            .replace('%', "\\%")
            .replace('_', "\\_")
            + "%";
    let rows = sqlx::query_as::<_, Account>(
        "SELECT * FROM accounts WHERE username ILIKE $1 ESCAPE '\\' AND plan <> 'free' AND (profile_status='validated' OR ($3 AND profile_status='development_fixture')) AND (NOT synthetic OR $4) ORDER BY username LIMIT $2",
    )
    .bind(q)
    .bind(d.limit)
    .bind(s.settings.development && s.settings.allow_development_fixtures)
    .bind(viewer.synthetic)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(
        json!({"people":rows.iter().map(public).collect::<Vec<_>>()}),
    ))
}
async fn person(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    paid(&s.settings, &current_device(&s, &h).await?)?;
    opaque_id(&id)?;
    let a =
        sqlx::query_as::<_, Account>("SELECT * FROM accounts WHERE id=$1 AND email IS NOT NULL")
            .bind(id)
            .fetch_optional(&s.pool)
            .await?
            .ok_or_else(ApiError::unavailable)?;
    paid(&s.settings, &a).map_err(|_| ApiError::unavailable())?;
    Ok(Json(public(&a)))
}
pub(crate) async fn peer_visible(
    conn: &mut sqlx::PgConnection,
    actor: &str,
    peer: &str,
) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT $1 = $2 OR EXISTS(SELECT 1 FROM connections WHERE owner_id=$1 AND peer_id=$2 AND active)
         OR EXISTS(SELECT 1 FROM connection_requests WHERE state IN ('pending','rejected')
                   AND ((sender_id=$2 AND recipient_id=$1) OR (sender_id=$1 AND recipient_id=$2)))
         OR EXISTS(SELECT 1 FROM conversation_members a JOIN conversation_members b USING(conversation_id)
                   WHERE a.account_id=$1 AND b.account_id=$2 AND a.active AND b.active)",
    )
    .bind(actor)
    .bind(peer)
    .fetch_one(conn)
    .await?)
}
async fn peer(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let actor = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut conn = s.pool.acquire().await?;
    if !peer_visible(&mut conn, &actor.id, &id).await? {
        return Err(ApiError::unavailable());
    }
    let peer: Account = sqlx::query_as("SELECT * FROM accounts WHERE id=$1")
        .bind(id)
        .fetch_optional(&mut *conn)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    Ok(Json(public(&peer)))
}
async fn follow(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let mut conn = s.pool.acquire().await?;
    let peer: Account = sqlx::query_as("SELECT * FROM accounts WHERE id=$1 AND email IS NOT NULL")
        .bind(&id)
        .fetch_optional(&mut *conn)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if !peer_visible(&mut conn, &a.id, &id).await? {
        paid(&s.settings, &a)?;
        paid(&s.settings, &peer).map_err(|_| ApiError::unavailable())?;
    }
    drop(conn);
    sqlx::query("INSERT INTO follow_edges(owner_key,peer_id)VALUES($1,$2)ON CONFLICT DO NOTHING")
        .bind(crate::security::follower_key(&a.id))
        .bind(id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"following":true})))
}

async fn following(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let rows: Vec<Account> = sqlx::query_as("SELECT a.* FROM accounts a JOIN follow_edges f ON f.peer_id=a.id WHERE f.owner_key=$1 ORDER BY a.username")
        .bind(crate::security::follower_key(&a.id)).fetch_all(&s.pool).await?;
    Ok(Json(
        json!({"people":rows.iter().map(public).collect::<Vec<_>>()}),
    ))
}

async fn unfollow(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    sqlx::query("DELETE FROM follow_edges WHERE owner_key=$1 AND peer_id=$2")
        .bind(crate::security::follower_key(&a.id))
        .bind(id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"following":false})))
}
