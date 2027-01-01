use crate::{
    api::{signup_fields, ApiJson, Signup},
    error::{ApiError, Result},
    key_release,
    limits::{self, ClientIp},
    security::*,
    state::{paid, public, Account},
    AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::PgConnection;

pub fn router() -> Router<AppState> {
    Router::new()
        .route(
            "/auth/device/registration-challenge",
            post(registration_challenge),
        )
        .route("/auth/device/register", post(register))
        .route("/auth/device/challenge", post(login_challenge))
        .route("/auth/device/upgrade", post(upgrade))
        .route("/peers/{id}/public-card", get(public_card))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct RegistrationKeys {
    id: String,
    auth_public_key: String,
    signing_public_key: String,
    receiving_public_key: String,
    platform: String,
    /// Post-quantum identity (docs/reports/post-quantum.md); absent for older guest devices.
    #[serde(default)]
    pq: Option<Value>,
}

async fn registration_limit(s: &AppState, ip: &ClientIp, scope: &str) -> Result<()> {
    let key = ip.key();
    limits::check_strict(
        s,
        &[limits::Subject {
            scope,
            who: &key,
            window: &s.settings.limits.per_ip.guest_registrations,
        }],
        "registration_rate_limited",
    )
    .await
}

async fn registration_challenge(
    State(s): State<AppState>,
    ip: ClientIp,
    headers: HeaderMap,
    ApiJson(keys): ApiJson<RegistrationKeys>,
) -> Result<Json<Value>> {
    opaque_id(&keys.id)?;
    for key in [
        &keys.auth_public_key,
        &keys.signing_public_key,
        &keys.receiving_public_key,
    ] {
        binary(&json!(key), Some(32))?;
    }
    match keys.platform.as_str() {
        "web" | "cli" | "non_attested" => {}
        "ios" => return Err(ApiError::new(501, "app_attest_unavailable")),
        _ => return Err(ApiError::invalid("invalid_device_platform")),
    };
    rate_strict(&s, "device-registration-challenge", 600).await?;
    registration_limit(&s, &ip, "registration-challenge").await?;
    if !crate::test_accounts::requested(&s, &headers) {
        crate::guest_limit::check(&s, &keys.id).await?;
    }
    let expiry = chrono::Utc::now() + chrono::Duration::minutes(2);
    let mut identity = json!({
        "id": keys.id, "auth_public_key": keys.auth_public_key,
        "signing_public_key": keys.signing_public_key, "receiving_public_key": keys.receiving_public_key
    });
    if let Some(pq) = &keys.pq {
        socialhub_crypto::pq::verify_identity(&identity["id"], &identity, pq)
            .map_err(|_| ApiError::invalid("invalid_pq_identity"))?;
        identity["pq"] = pq.clone();
    }
    let payload = json!({
        "v":1, "purpose":"device-registration", "id":keys.id, "nonce":random_token(),
        "expires_at":expiry.timestamp(), "bits":limits::guest_pow_bits(&s),
        "identity":identity, "platform":keys.platform
    });
    let mut tx = s.pool.begin().await?;
    // One live challenge per proposed identity, including retries and concurrent callers.
    sqlx::query("INSERT INTO challenges(id,payload,expires_at) VALUES($1,$2,$3)
                 ON CONFLICT (id) DO UPDATE SET payload=excluded.payload,expires_at=excluded.expires_at,used=false
                 WHERE challenges.account_id IS NULL AND challenges.expires_at <= now()")
        .bind(&keys.id)
        .bind(&payload)
        .bind(expiry)
        .execute(&mut *tx)
        .await?;
    let (saved, used): (Value, bool) = sqlx::query_as("SELECT payload,used FROM challenges WHERE id=$1 AND account_id IS NULL AND expires_at > now()")
        .bind(&keys.id)
    .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if used || saved["identity"] != identity || saved["platform"] != keys.platform {
        return Err(ApiError::new(409, "registration_conflict"));
    }
    tx.commit().await?;
    Ok(Json(saved))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Proof {
    id: String,
    counter: u64,
    signature: String,
    #[serde(default)]
    app_attest: Option<Value>,
}

fn verify_app_attest(_challenge: &Value, _attestation: &Value) -> Result<()> {
    // See docs/specs/account-free.md for the attestation and assertion checks.
    Err(ApiError::new(501, "app_attest_unavailable"))
}

async fn register(
    State(s): State<AppState>,
    ip: ClientIp,
    headers: axum::http::HeaderMap,
    ApiJson(proof): ApiJson<Proof>,
) -> Result<Json<Value>> {
    opaque_id(&proof.id)?;
    rate_strict(&s, "device-registration", 600).await?;
    registration_limit(&s, &ip, "registration").await?;
    let _turn = crate::guest_limit::turn().await;
    let mut tx = s.pool.begin().await?;
    let challenge: Value = sqlx::query_scalar(
        "SELECT payload FROM challenges WHERE id=$1 AND account_id IS NULL AND NOT used
         AND expires_at > now() FOR UPDATE",
    )
    .bind(&proof.id)
    .fetch_optional(&mut *tx)
    .await?
    .ok_or_else(ApiError::unavailable)?;
    if challenge["purpose"] != "device-registration" {
        return Err(ApiError::unavailable());
    }
    if let Some(attestation) = &proof.app_attest {
        verify_app_attest(&challenge, attestation)?;
    }
    let bits = challenge["bits"]
        .as_u64()
        .filter(|n| *n <= 24)
        .ok_or_else(ApiError::unavailable)? as u8;
    if !socialhub_crypto::registration_work(
        &proof.id,
        string(&challenge, "nonce")?,
        proof.counter,
        bits,
    ) {
        return Err(ApiError::new(403, "invalid_registration_work"));
    }
    let keys = &challenge["identity"];
    verify(
        string(keys, "auth_public_key")?,
        &json!({"challenge":challenge,"counter":proof.counter}),
        &proof.signature,
    )?;
    // Our own test runs take no place (test_accounts.rs erases them a day later).
    let synthetic = crate::test_accounts::requested(&s, &headers);
    if !synthetic {
        crate::guest_limit::claim(&mut tx, &proof.id).await?;
    }
    let actor = sqlx::query_as::<_, Account>(
        "INSERT INTO accounts(id,auth_public_key,signing_public_key,receiving_public_key,device_origin,share_met_history,synthetic,pq_identity)
         VALUES($1,$2,$3,$4,true,false,$5,$6) RETURNING *",
    )
    .bind(&proof.id)
    .bind(string(keys, "auth_public_key")?)
    .bind(string(keys, "signing_public_key")?)
    .bind(string(keys, "receiving_public_key")?)
    .bind(synthetic)
    .bind(keys.get("pq").filter(|v| v.is_object()))
    .fetch_one(&mut *tx)
    .await?;
    sqlx::query("UPDATE challenges SET used=true WHERE id=$1")
        .bind(&proof.id)
        .execute(&mut *tx)
        .await?;
    let token = token_for(&mut tx, &actor.id).await?;
    tx.commit().await?;
    Ok(Json(
        json!({"token":token,"account":public(&actor),"revision":actor.revision}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Device {
    id: String,
}
async fn login_challenge(
    State(s): State<AppState>,
    ApiJson(device): ApiJson<Device>,
) -> Result<Json<Value>> {
    opaque_id(&device.id)?;
    rate(&s, &format!("device-login:{}", device.id), 20).await?;
    let mut tx = s.pool.begin().await?;
    if crate::privacy::tombstoned(&mut tx, &device.id).await? {
        return Err(ApiError::new(410, "account_deleted"));
    }
    let actor: Account =
        sqlx::query_as("SELECT * FROM accounts WHERE id=$1 AND device_origin FOR UPDATE")
            .bind(&device.id)
            .fetch_optional(&mut *tx)
            .await?
            .ok_or_else(ApiError::unavailable)?;
    key_release::check(&s, &key_release::login_key(&actor.id)).await?;
    let challenge = key_release::login_challenge(&mut tx, &actor, None).await?;
    tx.commit().await?;
    Ok(Json(json!({"challenge":challenge})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Upgrade {
    signup: Signup,
    signature: String,
}

async fn upgrade(
    State(s): State<AppState>,
    ip: ClientIp,
    headers: HeaderMap,
    ApiJson(d): ApiJson<Upgrade>,
) -> Result<Json<Value>> {
    let device = current_device(&s, &headers).await?;
    if !device.anonymous() {
        return Err(ApiError::new(409, "already_has_account"));
    }
    let email = signup_fields(&s, &d.signup).await?;
    crate::api::username_free(&s, &d.signup.username).await?;
    let d_signup = &d.signup;
    validate_bundle(&d_signup.bundle, Some(&device.id))?;
    if d_signup.bundle["auth_public_key"] != device.auth_public_key
        || d_signup.bundle["signing_public_key"] != device.signing_public_key
        || d_signup.bundle["receiving_public_key"] != device.receiving_public_key
        || (device.pq_identity.is_some()
            && d_signup.bundle.get("pq").filter(|v| v.is_object()) != device.pq_identity.as_ref())
    {
        return Err(ApiError::new(409, "identity_migration_required"));
    }
    verify(
        &device.auth_public_key,
        &json!({"purpose":"device-upgrade","signup":d_signup}),
        &d.signature,
    )?;
    key_release::verify_code(
        &s,
        &d_signup.verification_id,
        &email,
        &d_signup.code,
        &[crate::key_release::EmailPurpose::Signup],
    )
    .await?;
    crate::api::signup_ip_limit(&s, &ip, &headers).await?;
    let mut tx = s.pool.begin().await?;
    let actor = sqlx::query_as::<_, Account>(
        "UPDATE accounts SET email=$2,username=$3,bundle=$4,revision=revision+1,
                pq_identity=coalesce(pq_identity,$5),share_met_history=true,password_verifier=$6,contact_discovery=$7
         WHERE id=$1 AND email IS NULL RETURNING *",
    )
    .bind(&device.id)
    .bind(&email)
    .bind(&d_signup.username)
    .bind(&d_signup.bundle)
    .bind(d_signup.bundle.get("pq").filter(|v| v.is_object()))
    .bind(
        d_signup
            .password_verifier
            .as_deref()
            .map(crate::login::verifier)
            .transpose()?,
    )
    .bind(d_signup.contact_discovery.unwrap_or(false))
    .fetch_optional(&mut *tx)
    .await?
    .ok_or_else(|| ApiError::new(409, "already_has_account"))?;
    // Existing contacts consume deltas, so their cached guest metadata needs a new revision.
    sqlx::query("UPDATE connections SET revision=revision WHERE peer_id=$1")
        .bind(&actor.id)
        .execute(&mut *tx)
        .await?;
    key_release::consume(&mut tx, &d_signup.verification_id).await?;
    crate::quota::grant_launch_promo(&mut tx, &s, &actor.id).await?;
    key_release::succeed(&s, &key_release::email_key(&email)).await?;
    sqlx::query("DELETE FROM login_sessions WHERE account_id=$1")
        .bind(&device.id)
        .execute(&mut *tx)
        .await?;
    let token = crate::account_security::issue(
        &mut tx,
        &actor.id,
        &headers,
        crate::account_security::Login::Signup,
    )
    .await?
    .token;
    tx.commit().await?;
    Ok(Json(
        json!({"token":token,"account":public(&actor),"revision":actor.revision}),
    ))
}

/// The durable guest cap: connections a guest takes part in per UTC day (`limit` comes from
/// `Limits::guest_daily_connections`).
pub async fn charge_connection(
    conn: &mut PgConnection,
    device: &Account,
    limit: i64,
) -> Result<()> {
    if device.anonymous() {
        let changed = sqlx::query(
            "INSERT INTO anonymous_daily_usage(device_id,day,connections) VALUES($1,(now() AT TIME ZONE 'UTC')::date,1)
             ON CONFLICT (device_id,day) DO UPDATE SET connections=anonymous_daily_usage.connections+1
             WHERE anonymous_daily_usage.connections < $2",
        )
        .bind(&device.id)
        .bind(limit as i32)
        .execute(conn)
        .await?;
        if changed.rows_affected() == 0 {
            return Err(ApiError::new(429, "daily_connection_limit"));
        }
    }
    Ok(())
}

async fn public_card(
    State(s): State<AppState>,
    headers: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let viewer = current_device(&s, &headers).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let profile: Account = sqlx::query_as(
        "SELECT a.* FROM accounts a JOIN connections c ON c.peer_id=a.id
         WHERE c.owner_id=$1 AND c.peer_id=$2 AND c.active",
    )
    .bind(&viewer.id)
    .bind(id)
    .fetch_optional(&mut *tx)
    .await?
    .ok_or_else(ApiError::unavailable)?;
    paid(&s.settings, &profile).map_err(|_| ApiError::unavailable())?;
    if viewer.anonymous() {
        let changed = sqlx::query(
            "INSERT INTO anonymous_daily_usage(device_id,day,profile_views) VALUES($1,(now() AT TIME ZONE 'UTC')::date,1)
             ON CONFLICT (device_id,day) DO UPDATE SET profile_views=anonymous_daily_usage.profile_views+1
             WHERE anonymous_daily_usage.profile_views < 10",
        )
        .bind(&viewer.id)
        .execute(&mut *tx)
        .await?;
        if changed.rows_affected() == 0 {
            return Err(ApiError::new(429, "daily_profile_view_limit"));
        }
    }
    tx.commit().await?;
    Ok(Json(
        json!({"id":profile.id,"username":profile.username,"public_profile":profile.public_profile}),
    ))
}
