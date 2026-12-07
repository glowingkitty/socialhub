use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    key_release,
    security::current,
    state::{public, Account, AppState},
};
use axum::{
    extract::State,
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use data_encoding::BASE32_NOPAD;
use openssl::{
    hash::MessageDigest,
    pkey::PKey,
    sign::Signer,
    symm::{decrypt_aead, encrypt_aead, Cipher},
};
use rand::RngCore;
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use subtle::ConstantTimeEq;

pub const REVIEW_ORIGIN: &str = "https://socialhub.glowingkitty.com";
pub const REVIEW_EMAIL: &str = "appreview@socialhub.glowingkitty.com";

#[derive(Clone, Deserialize)]
#[serde(try_from = "String")]
pub struct ReviewCodeHash {
    salt: [u8; 16],
    digest: [u8; 32],
}

impl TryFrom<String> for ReviewCodeHash {
    type Error = &'static str;

    fn try_from(value: String) -> std::result::Result<Self, Self::Error> {
        const INVALID: &str =
            "SOCIALHUB_APP_REVIEW_CODE_HASH must be a 16-byte salt and a 32-byte digest in hex";
        let (salt, digest) = value.split_once(':').ok_or(INVALID)?;
        let mut verifier = Self {
            salt: [0; 16],
            digest: [0; 32],
        };
        hex::decode_to_slice(salt, &mut verifier.salt).map_err(|_| INVALID)?;
        hex::decode_to_slice(digest, &mut verifier.digest).map_err(|_| INVALID)?;
        Ok(verifier)
    }
}

impl ReviewCodeHash {
    fn accepts(&self, code: &str) -> Result<bool> {
        if code.len() != 6 || !code.bytes().all(|b| b.is_ascii_digit()) {
            return Ok(false);
        }
        let mut digest = [0; 32];
        openssl::pkcs5::pbkdf2_hmac(
            code.as_bytes(),
            &self.salt,
            600_000,
            MessageDigest::sha256(),
            &mut digest,
        )
        .map_err(|_| ApiError::unavailable())?;
        Ok(bool::from(self.digest.ct_eq(&digest)))
    }
}

impl std::fmt::Debug for ReviewCodeHash {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("[redacted]")
    }
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/me/authenticator", get(status))
        .route("/me/authenticator/start", post(start))
        .route("/me/authenticator/confirm", post(confirm))
        .route("/auth/authenticator/key-material", post(material))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Code {
    code: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Login {
    email: String,
    code: String,
}

fn invalid() -> ApiError {
    ApiError::new(403, "invalid_authenticator_code")
}

fn key(state: &AppState) -> [u8; 32] {
    let mut hash = Sha256::new();
    hash.update(b"socialhub authenticator storage v1\0");
    hash.update(
        state
            .settings
            .authenticator_key
            .as_deref()
            .filter(|value| !value.is_empty())
            .unwrap_or(&state.settings.s3_secret_key)
            .as_bytes(),
    );
    hash.finalize().into()
}

fn seal(state: &AppState, account: &str, secret: &[u8]) -> Result<Vec<u8>> {
    let mut nonce = [0; 12];
    let mut tag = [0; 16];
    rand::thread_rng().fill_bytes(&mut nonce);
    let bytes = encrypt_aead(
        Cipher::aes_256_gcm(),
        &key(state),
        Some(&nonce),
        account.as_bytes(),
        secret,
        &mut tag,
    )
    .map_err(|_| ApiError::new(500, "authenticator_storage_failed"))?;
    Ok([nonce.as_slice(), tag.as_slice(), &bytes].concat())
}

fn open(state: &AppState, account: &str, blob: &[u8]) -> Result<Vec<u8>> {
    if blob.len() < 28 {
        return Err(invalid());
    }
    decrypt_aead(
        Cipher::aes_256_gcm(),
        &key(state),
        Some(&blob[..12]),
        account.as_bytes(),
        &blob[28..],
        &blob[12..28],
    )
    .map_err(|_| invalid())
}

fn matches_step(secret: &[u8], code: &str, last: i64) -> Option<i64> {
    if code.len() != 6 || !code.bytes().all(|byte| byte.is_ascii_digit()) {
        return None;
    }
    let now = chrono::Utc::now().timestamp() / 30;
    let key = PKey::hmac(secret).ok()?;
    for step in [now, now - 1, now + 1] {
        if step <= last {
            continue;
        }
        let mut signer = Signer::new(MessageDigest::sha1(), &key).ok()?;
        signer.update(&step.to_be_bytes()).ok()?;
        let mac = signer.sign_to_vec().ok()?;
        let index = (mac[19] & 15) as usize;
        let bin = u32::from_be_bytes(mac[index..index + 4].try_into().ok()?) & 0x7fff_ffff;
        let expected = format!("{:06}", bin % 1_000_000);
        if bool::from(code.as_bytes().ct_eq(expected.as_bytes())) {
            return Some(step);
        }
    }
    None
}

async fn status(State(state): State<AppState>, headers: HeaderMap) -> Result<Json<Value>> {
    let account = current(&state, &headers).await?;
    let enrolled: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM account_authenticators WHERE account_id=$1 AND secret IS NOT NULL)")
        .bind(account.id).fetch_one(&state.pool).await?;
    Ok(Json(json!({"enrolled":enrolled})))
}

async fn start(State(state): State<AppState>, headers: HeaderMap) -> Result<Json<Value>> {
    let account = current(&state, &headers).await?;
    let email = account.email.as_ref().ok_or_else(ApiError::unavailable)?;
    let mut seed = [0; 20];
    rand::thread_rng().fill_bytes(&mut seed);
    let result = sqlx::query("INSERT INTO account_authenticators(account_id,pending,pending_expires)
        VALUES($1,$2,now()+interval '10 minutes') ON CONFLICT (account_id) DO UPDATE
        SET pending=excluded.pending,pending_expires=excluded.pending_expires WHERE account_authenticators.secret IS NULL")
        .bind(&account.id).bind(seal(&state, &account.id, &seed)?).execute(&state.pool).await?;
    if result.rows_affected() != 1 {
        return Err(ApiError::new(409, "authenticator_already_enrolled"));
    }
    let secret = BASE32_NOPAD.encode(&seed);
    let mut uri = url::Url::parse("otpauth://totp/").expect("static URI");
    uri.path_segments_mut()
        .expect("hierarchical URI")
        .pop_if_empty()
        .push(&format!("{}:{email}", state.settings.product_name));
    uri.query_pairs_mut()
        .append_pair("secret", &secret)
        .append_pair("issuer", &state.settings.product_name)
        .append_pair("algorithm", "SHA1")
        .append_pair("digits", "6")
        .append_pair("period", "30");
    Ok(Json(json!({"secret":secret,"uri":uri.as_str()})))
}

async fn confirm(
    State(state): State<AppState>,
    headers: HeaderMap,
    ApiJson(body): ApiJson<Code>,
) -> Result<Json<Value>> {
    let account = current(&state, &headers).await?;
    let limit = format!("authenticator-enroll:{}", account.id);
    key_release::check(&state, &limit).await?;
    let mut tx = state.pool.begin().await?;
    let pending: Option<Vec<u8>> = sqlx::query_scalar(
        "SELECT pending FROM account_authenticators
        WHERE account_id=$1 AND secret IS NULL AND pending_expires>now() FOR UPDATE",
    )
    .bind(&account.id)
    .fetch_optional(&mut *tx)
    .await?
    .flatten();
    let step = pending
        .as_ref()
        .and_then(|record| open(&state, &account.id, record).ok())
        .and_then(|seed| matches_step(&seed, &body.code, -1));
    let Some(step) = step else {
        drop(tx);
        key_release::fail(&state, &limit).await?;
        return Err(invalid());
    };
    sqlx::query("UPDATE account_authenticators SET secret=pending,pending=NULL,pending_expires=NULL,last_step=$2 WHERE account_id=$1")
        .bind(account.id).bind(step).execute(&mut *tx).await?;
    tx.commit().await?;
    key_release::succeed(&state, &limit).await?;
    Ok(Json(json!({"enrolled":true})))
}

async fn material(
    State(state): State<AppState>,
    headers: HeaderMap,
    ApiJson(body): ApiJson<Login>,
) -> Result<Json<Value>> {
    let email = body.email.trim().to_lowercase();
    if !(3..=254).contains(&email.len()) {
        return Err(ApiError::invalid("invalid_request"));
    }
    let limit = format!("authenticator-login:{}", crate::security::email_key(&email));
    let review = state
        .settings
        .app_review_code_hash
        .as_ref()
        .filter(|_| state.settings.app_review_login && email == REVIEW_EMAIL);
    if review.is_some() {
        crate::security::rate_strict(&state, &limit, 5).await?;
    }
    key_release::check(&state, &limit).await?;
    let mut tx = state.pool.begin().await?;
    let account: Option<Account> = sqlx::query_as("SELECT * FROM accounts WHERE email=$1")
        .bind(email)
        .fetch_optional(&mut *tx)
        .await?;
    let Some(account) = account else {
        drop(tx);
        key_release::fail(&state, &limit).await?;
        return Err(invalid());
    };
    // The operator provisions this hidden, fully entitled staging account in advance.
    // The fixed code has no path through signup, reauthentication or account deletion.
    let (method, accepted) =
        if let Some(review) = review.filter(|_| account.synthetic && !account.anonymous()) {
            ("app_review", review.accepts(&body.code)?)
        } else {
            (
                "authenticator",
                use_totp(&state, &mut tx, &account.id, &body.code).await?,
            )
        };
    if !accepted {
        key_release::audit(&mut tx, &account.id, method, "denied", &headers).await?;
        tx.commit().await?;
        key_release::fail(&state, &limit).await?;
        return Err(invalid());
    }
    let challenge = key_release::login_challenge(&mut tx, &account, Some(method)).await?;
    key_release::audit(&mut tx, &account.id, method, "released", &headers).await?;
    tx.commit().await?;
    key_release::succeed(&state, &limit).await?;
    if method == "authenticator" {
        crate::account_security::alert(
            &state,
            &account.id,
            crate::account_security::Alert::KeyRelease,
            &crate::account_security::platform(&headers),
            Some(method),
        )
        .await;
    }
    Ok(Json(
        json!({"challenge":challenge,"bundle":account.bundle,"revision":account.revision,"account":public(&account)}),
    ))
}

async fn use_totp(
    state: &AppState,
    tx: &mut sqlx::PgConnection,
    account_id: &str,
    code: &str,
) -> Result<bool> {
    let registered: Option<(Vec<u8>, i64)> = sqlx::query_as(
        "SELECT secret,last_step FROM account_authenticators
        WHERE account_id=$1 AND secret IS NOT NULL FOR UPDATE",
    )
    .bind(account_id)
    .fetch_optional(&mut *tx)
    .await?;
    let step = registered.and_then(|(record, last)| {
        open(state, account_id, &record)
            .ok()
            .and_then(|seed| matches_step(&seed, code, last))
    });
    let Some(step) = step else {
        return Ok(false);
    };
    sqlx::query("UPDATE account_authenticators SET last_step=$2 WHERE account_id=$1")
        .bind(account_id)
        .bind(step)
        .execute(tx)
        .await?;
    Ok(true)
}

pub(crate) async fn enrolled(conn: &mut sqlx::PgConnection, account_id: &str) -> Result<bool> {
    Ok(sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM account_authenticators WHERE account_id=$1 AND secret IS NOT NULL)")
        .bind(account_id).fetch_one(conn).await?)
}

/// Re-authentication with the authenticator app (account deletion). A used time step cannot be
/// replayed; failures count in the caller's throttle.
pub(crate) async fn verify(state: &AppState, account_id: &str, code: &str) -> Result<()> {
    let mut tx = state.pool.begin().await?;
    let row: Option<(Option<Vec<u8>>, i64)> = sqlx::query_as(
        "SELECT secret,last_step FROM account_authenticators WHERE account_id=$1 FOR UPDATE",
    )
    .bind(account_id)
    .fetch_optional(&mut *tx)
    .await?;
    let step = row.and_then(|(secret, last)| {
        secret
            .and_then(|blob| open(state, account_id, &blob).ok())
            .and_then(|seed| matches_step(&seed, code, last))
    });
    let Some(step) = step else {
        return Err(invalid());
    };
    sqlx::query("UPDATE account_authenticators SET last_step=$2 WHERE account_id=$1")
        .bind(account_id)
        .bind(step)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(())
}
