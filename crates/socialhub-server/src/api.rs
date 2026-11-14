use crate::{
    error::{ApiError, Result},
    security::*,
    state::{public, Account, AppState},
};
use axum::{
    extract::{FromRequest, FromRequestParts, Path, State},
    http::HeaderMap,
    routing::{get, post, put},
    Json, Router,
};
use serde::{de::DeserializeOwned, Deserialize};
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
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Signup {
    email: String,
    username: String,
    verification_id: String,
    code: String,
    bundle: Value,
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
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct RecordWrite {
    purpose: String,
    expected_revision: i32,
    envelope: Value,
}
#[derive(Deserialize)]
struct People {
    #[serde(default)]
    q: String,
    #[serde(default = "thirty")]
    limit: i64,
}
#[derive(Deserialize)]
struct RecordQuery {
    #[serde(default = "contact")]
    purpose: String,
}
fn thirty() -> i64 {
    30
}
fn contact() -> String {
    "contact".into()
}
pub fn router() -> Router<AppState> {
    Router::new()
        .route("/client-config", get(config))
        .route("/health", get(health))
        .route("/auth/email/request", post(email_request))
        .route("/auth/signup", post(signup))
        .route("/auth/challenge", post(challenge))
        .route("/auth/finish", post(finish))
        .route("/auth/logout", post(logout))
        .route("/me", get(me))
        .route("/me/bundle", put(bundle))
        .route("/me/history", put(history))
        .route("/development/entitlement", post(entitlement))
        .route("/people", get(people))
        .route("/people/{id}", get(person))
        .route("/people/{id}/follow", post(follow))
        .route("/records", get(records))
        .route("/records/{id}", put(record_write).delete(record_delete))
}
async fn config(State(s): State<AppState>) -> Json<Value> {
    Json(
        json!({"development_preview":s.settings.development&&s.settings.allow_development_fixtures,"public_posting_ready":false,"profile_validation_ready":false}),
    )
}
async fn health(State(s): State<AppState>) -> Result<Json<Value>> {
    sqlx::query("SELECT 1").execute(&s.pool).await?;
    Ok(Json(json!({"status":"ok","version":"0.1.0"})))
}
async fn email_request(
    State(s): State<AppState>,
    ApiJson(d): ApiJson<Email>,
) -> Result<Json<Value>> {
    if !(3..=254).contains(&d.email.chars().count()) {
        return Err(ApiError::invalid("invalid_request"));
    }
    let email = d.email.trim().to_lowercase();
    if !email.contains('@') || email.contains(['\n', '\r']) {
        return Err(ApiError::invalid("invalid_email"));
    }
    rate(&s, &hash(email.as_bytes()), 5).await?;
    let count: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM email_verifications WHERE email=$1 AND expires_at>now()",
    )
    .bind(&email)
    .fetch_one(&s.pool)
    .await?;
    if count >= 5 {
        return Err(ApiError::new(429, "rate_limited"));
    }
    let id = uid();
    use rand::Rng;
    let code = format!("{:06}", rand::thread_rng().gen_range(0..1_000_000));
    let verifier = hash(format!("{id}{code}").as_bytes());
    let mut tx = s.pool.begin().await?;
    sqlx::query("INSERT INTO email_verifications(id,email,verifier,expires_at,attempts,used)VALUES($1,$2,$3,now()+interval '10 minutes',0,false)").bind(&id).bind(&email).bind(verifier).execute(&mut *tx).await?;
    if let Some(host) = &s.settings.smtp_host {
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
            .subject("SocialHub verification")
            .body(format!("Your verification code: {code}"))
            .map_err(|_| ApiError::new(503, "email_delivery_unavailable"))?;
        let mut transport = AsyncSmtpTransport::<Tokio1Executor>::starttls_relay(host)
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
            .open(dir.join(&id))
            .map_err(|_| ApiError::new(500, "internal_error"))?;
        f.write_all(json!({"email":email,"code":code}).to_string().as_bytes())
            .map_err(|_| ApiError::new(500, "internal_error"))?;
    }
    tx.commit().await?;
    Ok(Json(
        json!({"verification_id":id,"delivery":if s.settings.smtp_host.is_some(){"email"}else{"development_mailbox"}}),
    ))
}
async fn signup(State(s): State<AppState>, ApiJson(d): ApiJson<Signup>) -> Result<Json<Value>> {
    if d.email.len() > 254 || d.username.len() > 40 || d.code.chars().count() != 6 {
        return Err(ApiError::invalid("invalid_request"));
    }
    if !(3..=40).contains(&d.username.len())
        || !d.username.as_bytes()[0].is_ascii_lowercase()
        || !d
            .username
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
    {
        return Err(ApiError::invalid("invalid_username"));
    }
    validate_bundle(&d.bundle, None)?;
    let email = d.email.trim().to_lowercase();
    let mut tx = s.pool.begin().await?;
    let row = sqlx::query("SELECT * FROM email_verifications WHERE id=$1 FOR UPDATE")
        .bind(&d.verification_id)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(|| ApiError::new(403, "invalid_verification"))?;
    if row.get::<bool, _>("used")
        || row.get::<String, _>("email") != email
        || row.get::<chrono::DateTime<chrono::Utc>, _>("expires_at") <= chrono::Utc::now()
        || row.get::<i32, _>("attempts") >= 5
    {
        return Err(ApiError::new(403, "invalid_verification"));
    }
    sqlx::query("UPDATE email_verifications SET attempts=attempts+1 WHERE id=$1")
        .bind(&d.verification_id)
        .execute(&mut *tx)
        .await?;
    use subtle::ConstantTimeEq;
    if !bool::from(
        row.get::<String, _>("verifier")
            .as_bytes()
            .ct_eq(hash(format!("{}{}", d.verification_id, d.code).as_bytes()).as_bytes()),
    ) {
        tx.commit().await?;
        return Err(ApiError::new(403, "invalid_verification"));
    }
    let exists: bool =
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE email=$1 OR username=$2)")
            .bind(&email)
            .bind(&d.username)
            .fetch_one(&mut *tx)
            .await?;
    if exists {
        return Err(ApiError::new(409, "account_conflict"));
    }
    sqlx::query("UPDATE email_verifications SET used=true WHERE id=$1")
        .bind(&d.verification_id)
        .execute(&mut *tx)
        .await?;
    let a=sqlx::query_as::<_,Account>("INSERT INTO accounts(id,email,username,bundle,auth_public_key,signing_public_key,receiving_public_key)VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING *").bind(string(&d.bundle,"account_id")?).bind(email).bind(d.username).bind(&d.bundle).bind(string(&d.bundle,"auth_public_key")?).bind(string(&d.bundle,"signing_public_key")?).bind(string(&d.bundle,"receiving_public_key")?).fetch_one(&mut *tx).await?;
    let token = token_for(&mut tx, &a.id).await?;
    tx.commit().await?;
    Ok(Json(
        json!({"token":token,"account":public(&a),"revision":a.revision}),
    ))
}
async fn challenge(State(s): State<AppState>, ApiJson(d): ApiJson<Email>) -> Result<Json<Value>> {
    if !(3..=254).contains(&d.email.len()) {
        return Err(ApiError::invalid("invalid_request"));
    }
    let email = d.email.trim().to_lowercase();
    rate(&s, &hash(email.as_bytes()), 20).await?;
    let a = sqlx::query_as::<_, Account>("SELECT * FROM accounts WHERE email=$1")
        .bind(email)
        .fetch_optional(&s.pool)
        .await?
        .ok_or_else(|| ApiError::new(401, "authentication_required"))?;
    let count: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM challenges WHERE account_id=$1 AND NOT used AND expires_at>now()",
    )
    .bind(&a.id)
    .fetch_one(&s.pool)
    .await?;
    if count >= 20 {
        return Err(ApiError::new(429, "rate_limited"));
    }
    let id = uid();
    let expiry = chrono::Utc::now() + chrono::Duration::minutes(2);
    let payload = json!({"v":1,"purpose":"login","account_id":a.id,"challenge_id":id,"nonce":random_token(),"expires_at":expiry.timestamp()});
    sqlx::query(
        "INSERT INTO challenges(id,account_id,payload,expires_at,used)VALUES($1,$2,$3,$4,false)",
    )
    .bind(id)
    .bind(&a.id)
    .bind(&payload)
    .bind(expiry)
    .execute(&s.pool)
    .await?;
    Ok(Json(
        json!({"challenge":payload,"bundle":a.bundle,"revision":a.revision}),
    ))
}
async fn finish(State(s): State<AppState>, ApiJson(d): ApiJson<Finish>) -> Result<Json<Value>> {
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
    let a = sqlx::query_as::<_, Account>("SELECT * FROM accounts WHERE id=$1")
        .bind(c.get::<String, _>("account_id"))
        .fetch_one(&mut *tx)
        .await?;
    verify(&a.auth_public_key, &payload, &d.signature)?;
    sqlx::query("UPDATE challenges SET used=true WHERE id=$1")
        .bind(d.challenge_id)
        .execute(&mut *tx)
        .await?;
    let token = token_for(&mut tx, &a.id).await?;
    tx.commit().await?;
    Ok(Json(
        json!({"token":token,"account":public(&a),"revision":a.revision}),
    ))
}
async fn logout(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    current(&s, &h).await?;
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
    let a = current(&s, &h).await?;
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
    verify(
        &a.auth_public_key,
        &json!({"purpose":"bundle-update","account_id":a.id,"expected_revision":d.expected_revision,"bundle":d.bundle}),
        &d.signature,
    )?;
    sqlx::query("UPDATE accounts SET bundle=$1,revision=revision+1 WHERE id=$2")
        .bind(d.bundle)
        .bind(a.id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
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
    current(&s, &h).await?;
    if !(1..=100).contains(&d.limit) || d.q.chars().count() > 40 {
        return Err(ApiError::invalid("invalid_page"));
    }
    let q =
        d.q.replace('\\', "\\\\")
            .replace('%', "\\%")
            .replace('_', "\\_")
            + "%";
    let rows = sqlx::query_as::<_, Account>(
        "SELECT * FROM accounts WHERE username ILIKE $1 ESCAPE '\\' ORDER BY username LIMIT $2",
    )
    .bind(q)
    .bind(d.limit)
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
    current(&s, &h).await?;
    opaque_id(&id)?;
    let a = sqlx::query_as::<_, Account>("SELECT * FROM accounts WHERE id=$1")
        .bind(id)
        .fetch_optional(&s.pool)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    Ok(Json(public(&a)))
}
async fn follow(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let exists: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE id=$1)")
        .bind(&id)
        .fetch_one(&s.pool)
        .await?;
    if !exists {
        return Err(ApiError::unavailable());
    }
    sqlx::query("INSERT INTO follows(owner_id,peer_id)VALUES($1,$2)ON CONFLICT DO NOTHING")
        .bind(a.id)
        .bind(id)
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"following":true})))
}
async fn records(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<RecordQuery>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !["contact", "private_profile", "device_state"].contains(&q.purpose.as_str()) {
        return Err(ApiError::invalid("invalid_purpose"));
    }
    let rows:Vec<Value>=sqlx::query_scalar("SELECT json_build_object('id',id,'purpose',purpose,'revision',revision,'envelope',envelope)FROM encrypted_records WHERE owner_id=$1 AND purpose=$2").bind(a.id).bind(q.purpose).fetch_all(&s.pool).await?;
    Ok(Json(json!({"records":rows})))
}
async fn record_write(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<RecordWrite>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    if d.expected_revision < 0
        || !["contact", "private_profile", "device_state"].contains(&d.purpose.as_str())
    {
        return Err(ApiError::invalid("invalid_request"));
    }
    envelope(&d.envelope, false)?;
    let mut tx = s.pool.begin().await?;
    sqlx::query("SELECT id FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    let r =
        sqlx::query("SELECT revision,purpose FROM encrypted_records WHERE owner_id=$1 AND id=$2")
            .bind(&a.id)
            .bind(&id)
            .fetch_optional(&mut *tx)
            .await?;
    if r.as_ref().map(|r| r.get::<i32, _>("revision")).unwrap_or(0) != d.expected_revision {
        return Err(ApiError::new(409, "stale_revision"));
    }
    if r.as_ref()
        .is_some_and(|r| r.get::<String, _>("purpose") != d.purpose)
    {
        return Err(ApiError::new(409, "wrong_purpose"));
    }
    sqlx::query("INSERT INTO encrypted_records(owner_id,id,purpose,revision,envelope,updated_at)VALUES($1,$2,$3,$4,$5,now())ON CONFLICT(owner_id,id)DO UPDATE SET revision=excluded.revision,envelope=excluded.envelope,updated_at=now()").bind(a.id).bind(id).bind(d.purpose).bind(d.expected_revision+1).bind(d.envelope).execute(&mut *tx).await?;
    tx.commit().await?;
    Ok(Json(json!({"revision":d.expected_revision+1})))
}
async fn record_delete(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let n = sqlx::query("DELETE FROM encrypted_records WHERE owner_id=$1 AND id=$2")
        .bind(a.id)
        .bind(id)
        .execute(&s.pool)
        .await?
        .rows_affected();
    if n == 0 {
        return Err(ApiError::unavailable());
    }
    Ok(Json(json!({"deleted":true})))
}
