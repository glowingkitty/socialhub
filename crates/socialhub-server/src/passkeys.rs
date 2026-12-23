//! WebAuthn ceremonies retain the prototype's COSE storage and PRF wire format.
//! Challenges and counters are consumed together in PostgreSQL transactions.
use crate::api::ApiJson;
use crate::{
    error::{ApiError, Result},
    security::{self, binary, envelope, exact, string, uid, verify},
    state::{public, Account, Settings},
    AppState,
};
use axum::{
    extract::State,
    http::HeaderMap,
    routing::{get, post},
    Json, Router,
};
use base64::{
    engine::general_purpose::{STANDARD, URL_SAFE, URL_SAFE_NO_PAD},
    Engine,
};
use chrono::{DateTime, Duration, Utc};
use openssl::{
    bn::BigNum,
    ec::{EcGroup, EcKey},
    hash::MessageDigest,
    nid::Nid,
    pkey::{Id, PKey, Public},
    rsa::{Padding, Rsa},
    sign::{RsaPssSaltlen, Verifier},
};
use rand::RngCore;
use serde::Deserialize;
use serde_cbor_2::{Deserializer, Value as Cbor};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use sqlx::{FromRow, PgConnection};
use std::collections::BTreeMap;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/me/passkeys", get(list))
        .route("/me/passkeys/rename", post(rename))
        .route("/me/passkeys/remove", post(remove))
        .route("/passkeys/register/options", post(register_options))
        .route("/passkeys/register/finish", post(register_finish))
        .route("/passkeys/enroll", post(enroll))
        .route("/passkeys/login/options", post(login_options))
        .route("/passkeys/login/discover", post(login_discover))
        .route("/passkeys/login/finish", post(login_finish))
}

async fn list(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let rows: Vec<(String, Option<Value>)> = sqlx::query_as(
        "SELECT id, encrypted_name FROM passkeys
         WHERE account_id=$1 AND verified AND wrapper IS NOT NULL ORDER BY id",
    )
    .bind(a.id)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(json!(rows
        .into_iter()
        .map(|(id, name)| json!({
            "id": id, "encrypted_name": name,
        }))
        .collect::<Vec<_>>())))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Rename {
    id: String,
    encrypted_name: Value,
}

async fn rename(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Rename>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    crate::account_security::require_recent(&s, &h).await?;
    if security::canonical(&d.encrypted_name).len() > 640 {
        return Err(ApiError::invalid("invalid_passkey_name"));
    }
    envelope(&d.encrypted_name, false)?;
    let result = sqlx::query(
        "UPDATE passkeys SET encrypted_name=$3
         WHERE account_id=$1 AND id=$2 AND verified AND wrapper IS NOT NULL",
    )
    .bind(a.id)
    .bind(d.id)
    .bind(d.encrypted_name)
    .execute(&s.pool)
    .await?;
    if result.rows_affected() != 1 {
        return Err(ApiError::new(404, "passkey_unknown"));
    }
    Ok(Json(json!({"renamed":true})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Remove {
    id: String,
}

async fn remove(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Remove>,
) -> Result<Json<Value>> {
    let account = security::current(&s, &h).await?;
    crate::account_security::require_recent(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    // Serialize competing removals and password-wrapper changes.
    let account: Account = sqlx::query_as("SELECT * FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(account.id)
        .fetch_one(&mut *tx)
        .await?;
    let removed = sqlx::query(
        "DELETE FROM passkeys WHERE account_id=$1 AND id=$2 AND verified AND wrapper IS NOT NULL",
    )
    .bind(&account.id)
    .bind(d.id)
    .execute(&mut *tx)
    .await?;
    if removed.rows_affected() != 1 {
        return Err(ApiError::new(404, "passkey_unknown"));
    }
    let has_password = account
        .bundle
        .as_ref()
        // Or, without a password wrap (PA-14), the recovery key.
        .is_some_and(|b| b["master_wrapper"].is_object() || b["recovery_wrapper"].is_object());
    if !has_password {
        let has_another: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM passkeys WHERE account_id=$1 AND verified AND wrapper IS NOT NULL)",
        )
        .bind(&account.id)
        .fetch_one(&mut *tx)
        .await?;
        if !has_another {
            return Err(ApiError::new(409, "last_passkey"));
        }
    }
    tx.commit().await?;
    crate::account_security::alert(
        &s,
        &account.id,
        crate::account_security::Alert::PasskeyRemoved,
        &crate::account_security::platform(&h),
        None,
    )
    .await;
    Ok(Json(json!({"removed":true})))
}

const ALGORITHMS: [i64; 9] = [-7, -8, -36, -37, -38, -39, -257, -258, -259];
#[derive(FromRow)]
struct Challenge {
    id: String,
    account_id: Option<String>,
    payload: Value,
    expires_at: DateTime<Utc>,
    used: bool,
}
#[derive(FromRow)]
struct Passkey {
    id: String,
    account_id: String,
    public_key: String,
    sign_count: i64,
    prf_salt: String,
    wrapper: Option<Value>,
    verified: bool,
}
fn random_bytes() -> [u8; 32] {
    let mut b = [0; 32];
    rand::thread_rng().fill_bytes(&mut b);
    b
}
fn fail() -> ApiError {
    ApiError::new(403, "passkey_verification_failed")
}
fn url_bytes(v: &Value) -> Result<Vec<u8>> {
    let s = v.as_str().ok_or_else(fail)?;
    URL_SAFE_NO_PAD
        .decode(s)
        .or_else(|_| URL_SAFE.decode(s))
        .or_else(|_| STANDARD.decode(s))
        .map_err(|_| fail())
}

async fn auth_options(s: &AppState, a: &Account, key: &Passkey, purpose: &str) -> Result<Value> {
    auth_options_for_keys(s, a, std::slice::from_ref(key), purpose).await
}

async fn auth_options_for_keys(
    s: &AppState,
    a: &Account,
    keys: &[Passkey],
    purpose: &str,
) -> Result<Value> {
    let challenge = random_bytes();
    let id = uid();
    let mut credentials = Vec::with_capacity(keys.len());
    let mut salts = BTreeMap::new();
    for key in keys {
        let id = URL_SAFE_NO_PAD.encode(binary(&json!(key.id), None)?);
        let salt = URL_SAFE_NO_PAD.encode(binary(&json!(key.prf_salt), None)?);
        credentials.push(json!({"id": id, "type": "public-key"}));
        salts.insert(id, json!({"first":salt}));
    }
    let (payload, prf) = if let [key] = keys {
        (
            json!({"purpose":purpose,"challenge":STANDARD.encode(challenge),"credential_id":key.id}),
            json!({"eval":salts.values().next()}),
        )
    } else {
        let ids: Vec<_> = keys.iter().map(|key| &key.id).collect();
        (
            json!({"purpose":purpose,"challenge":STANDARD.encode(challenge),"credential_ids":ids}),
            json!({"evalByCredential":salts}),
        )
    };
    let options = json!({"challenge":URL_SAFE_NO_PAD.encode(challenge),"timeout":60000,"rpId":s.settings.rp_id,
        "allowCredentials":credentials,"userVerification":"required","extensions":{"prf":prf}});
    sqlx::query(
        "INSERT INTO challenges(id,account_id,payload,expires_at,used) VALUES($1,$2,$3,$4,false)",
    )
    .bind(&id)
    .bind(&a.id)
    .bind(payload)
    .bind(Utc::now() + Duration::minutes(2))
    .execute(&s.pool)
    .await?;
    Ok(json!({"challenge_id":id,"options":options}))
}
async fn register_options(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    // A new passkey unlocks the account: it needs a recent re-authentication.
    crate::account_security::require_recent(&s, &h).await?;
    let challenge = random_bytes();
    let id = uid();
    // Only finished passkeys: an unfinished one (registered, but its unlock step never ran)
    // cannot log in, and excluding it would stop this device from replacing it (owner bug,
    // 3 Dec 2026: an iPhone kept offering the unfinished passkey and could not make a new one).
    let ids: Vec<String> =
        sqlx::query_scalar("SELECT id FROM passkeys WHERE account_id=$1 AND verified")
            .bind(&a.id)
            .fetch_all(&s.pool)
            .await?;
    let mut excludes = vec![];
    for key in ids {
        excludes.push(
            json!({"id":URL_SAFE_NO_PAD.encode(binary(&json!(key),None)?),"type":"public-key"}),
        );
    }
    let options = json!({"rp":{"name":s.settings.product_name,"id":s.settings.rp_id},"user":{"id":URL_SAFE_NO_PAD.encode(a.id.as_bytes()),"name":a.username,"displayName":a.username},
        "challenge":URL_SAFE_NO_PAD.encode(challenge),"pubKeyCredParams":ALGORITHMS.iter().map(|alg|json!({"type":"public-key","alg":alg})).collect::<Vec<_>>(),
        "timeout":60000,"excludeCredentials":excludes,"authenticatorSelection":{"residentKey":"required","requireResidentKey":true,"userVerification":"required"},"attestation":"none","extensions":{"prf":{}}});
    sqlx::query(
        "INSERT INTO challenges(id,account_id,payload,expires_at,used) VALUES($1,$2,$3,$4,false)",
    )
    .bind(&id)
    .bind(a.id)
    .bind(json!({"purpose":"passkey-register","challenge":STANDARD.encode(challenge)}))
    .bind(Utc::now() + Duration::minutes(2))
    .execute(&s.pool)
    .await?;
    Ok(Json(json!({"challenge_id":id,"options":options})))
}
async fn challenge(conn: &mut PgConnection, id: Option<&str>, purpose: &str) -> Result<Challenge> {
    let ch: Challenge = sqlx::query_as("SELECT * FROM challenges WHERE id=$1 FOR UPDATE")
        .bind(id)
        .fetch_optional(conn)
        .await?
        .ok_or_else(|| ApiError::new(403, "invalid_challenge"))?;
    if ch.used || ch.expires_at <= Utc::now() || ch.payload["purpose"] != purpose {
        return Err(ApiError::new(403, "invalid_challenge"));
    }
    Ok(ch)
}
async fn register_finish(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Value>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    if !exact(&d, &["challenge_id", "credential"]) {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut tx = s.pool.begin().await?;
    let ch = challenge(&mut tx, d["challenge_id"].as_str(), "passkey-register").await?;
    if ch.account_id.as_deref() != Some(&a.id) {
        return Err(ApiError::new(403, "invalid_challenge"));
    }
    let expected = binary(&ch.payload["challenge"], None).map_err(|_| fail())?;
    let verified = registration(&d["credential"], &expected, &s.settings)?;
    let key = Passkey {
        id: STANDARD.encode(verified.id),
        account_id: a.id.clone(),
        public_key: STANDARD.encode(verified.public_key),
        sign_count: verified.counter as i64,
        prf_salt: STANDARD.encode(random_bytes()),
        wrapper: None,
        verified: false,
    };
    sqlx::query("INSERT INTO passkeys(id,account_id,public_key,sign_count,prf_salt,verified) VALUES($1,$2,$3,$4,$5,false)").bind(&key.id).bind(&key.account_id).bind(&key.public_key).bind(key.sign_count).bind(&key.prf_salt).execute(&mut *tx).await?;
    sqlx::query("UPDATE challenges SET used=true WHERE id=$1")
        .bind(ch.id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(
        json!({"credential_id":key.id,"next":auth_options(&s,&a,&key,"passkey-prf-enroll").await?}),
    ))
}
async fn authenticate(
    conn: &mut PgConnection,
    d: &Value,
    purpose: &str,
    settings: &Settings,
) -> Result<(Passkey, Account)> {
    if !d.as_object().is_some_and(|o| {
        o.keys()
            .all(|k| ["challenge_id", "credential", "wrapper", "signature"].contains(&k.as_str()))
    }) {
        return Err(ApiError::invalid("invalid_request"));
    }
    let ch = challenge(conn, d["challenge_id"].as_str(), purpose).await?;
    // Lock the credential as well as the challenge: simultaneous distinct challenges
    // cannot both accept the same authenticator counter.
    let selected = if purpose == "passkey-discovery" {
        STANDARD.encode(url_bytes(&d["credential"]["rawId"])?)
    } else if let Some(ids) = ch.payload["credential_ids"].as_array() {
        let id = STANDARD.encode(url_bytes(&d["credential"]["rawId"])?);
        if !ids
            .iter()
            .any(|allowed| allowed.as_str() == Some(id.as_str()))
        {
            return Err(fail());
        }
        id
    } else {
        ch.payload["credential_id"]
            .as_str()
            .ok_or_else(fail)?
            .to_owned()
    };
    let key: Passkey = sqlx::query_as("SELECT * FROM passkeys WHERE id=$1 FOR UPDATE")
        .bind(selected)
        .fetch_optional(&mut *conn)
        .await?
        .ok_or_else(|| {
            // A passkey the device still offers, but no account has it any more (deleted
            // account or passkey, or a setup that was replaced): the apps say so and can ask
            // the device to forget it.
            if purpose == "passkey-discovery" {
                ApiError::new(404, "passkey_unknown")
            } else {
                fail()
            }
        })?;
    if ch
        .account_id
        .as_ref()
        .is_some_and(|owner| owner != &key.account_id)
    {
        return Err(fail());
    }
    let a: Account = sqlx::query_as("SELECT * FROM accounts WHERE id=$1")
        .bind(&key.account_id)
        .fetch_optional(&mut *conn)
        .await?
        .ok_or_else(fail)?;
    let expected = binary(&ch.payload["challenge"], None).map_err(|_| fail())?;
    let public_key = binary(&json!(key.public_key), None).map_err(|_| fail())?;
    let (id, counter) = authentication(
        &d["credential"],
        &expected,
        settings,
        &public_key,
        key.sign_count,
    )
    .inspect_err(|_| eprintln!("passkey: assertion rejected during {purpose}"))?;
    if id != binary(&json!(key.id), None).map_err(|_| fail())? {
        return Err(ApiError::new(403, "wrong_passkey"));
    }
    sqlx::query("UPDATE challenges SET used=true WHERE id=$1")
        .bind(ch.id)
        .execute(&mut *conn)
        .await?;
    sqlx::query("UPDATE passkeys SET sign_count=$1 WHERE id=$2")
        .bind(counter as i64)
        .bind(&key.id)
        .execute(&mut *conn)
        .await?;
    Ok((key, a))
}
async fn enroll(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Value>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let (key, owner) = authenticate(&mut tx, &d, "passkey-prf-enroll", &s.settings).await?;
    if owner.id != a.id {
        return Err(ApiError::new(403, "wrong_account"));
    }
    let wrapper = &d["wrapper"];
    if wrapper["v"] != 1 || wrapper["kind"] != "prf" {
        return Err(ApiError::invalid("prf_wrapper_required"));
    }
    binary(&wrapper["salt"], Some(16))?;
    envelope(&wrapper["envelope"], false)?;
    let proof = json!({"purpose":"passkey-wrapper","account_id":a.id,"credential_id":key.id,"wrapper":wrapper});
    verify(&a.auth_public_key, &proof, string(&d, "signature")?)?;
    sqlx::query("UPDATE passkeys SET wrapper=$1,verified=true WHERE id=$2")
        .bind(wrapper)
        .bind(&key.id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    crate::account_security::alert(
        &s,
        &a.id,
        crate::account_security::Alert::PasskeyAdded,
        &crate::account_security::platform(&h),
        None,
    )
    .await;
    Ok(Json(
        json!({"enrolled":true,"credential_id":key.id,"prf_required":true}),
    ))
}
/// Discoverable passkey login: the browser or device picks the passkey, so the request needs
/// no email address. An `email` (older clients) is ignored, so the answer never says whether an
/// address has an account or passkeys (docs/specs/login.md).
async fn login_options(
    State(s): State<AppState>,
    ApiJson(d): ApiJson<Value>,
) -> Result<Json<Value>> {
    if !(exact(&d, &[]) || exact(&d, &["email"])) {
        return Err(ApiError::invalid("invalid_request"));
    }
    security::rate(&s, "passkey-discovery", 600).await?;
    let challenge = random_bytes();
    let id = uid();
    sqlx::query("INSERT INTO challenges(id,payload,expires_at,used) VALUES($1,$2,$3,false)")
        .bind(&id)
        .bind(json!({"purpose":"passkey-discovery","challenge":STANDARD.encode(challenge)}))
        .bind(Utc::now() + Duration::minutes(2))
        .execute(&s.pool)
        .await?;
    Ok(Json(json!({"challenge_id":id,"options":{
        "challenge":URL_SAFE_NO_PAD.encode(challenge),"timeout":60000,"rpId":s.settings.rp_id,
        "userVerification":"required"
    }})))
}
async fn login_discover(
    State(s): State<AppState>,
    ApiJson(d): ApiJson<Value>,
) -> Result<Json<Value>> {
    let mut tx = s.pool.begin().await?;
    let (key, account) = authenticate(&mut tx, &d, "passkey-discovery", &s.settings).await?;
    if !key.verified || key.wrapper.as_ref().is_none_or(Value::is_null) {
        // The signature is valid, but this passkey's setup never finished (the unlock step
        // after creating it failed), so it cannot unlock the account. Not a forgery: say so.
        return Err(ApiError::new(409, "passkey_setup_incomplete"));
    }
    crate::key_release::check(&s, &crate::key_release::login_key(&account.id)).await?;
    tx.commit().await?;
    Ok(Json(
        auth_options(&s, &account, &key, "passkey-login").await?,
    ))
}
async fn login_finish(
    State(s): State<AppState>,
    h: axum::http::HeaderMap,
    ApiJson(d): ApiJson<Value>,
) -> Result<Json<Value>> {
    let mut tx = s.pool.begin().await?;
    let (key, a) = authenticate(&mut tx, &d, "passkey-login", &s.settings).await?;
    if !key.verified
        || key
            .wrapper
            .as_ref()
            .is_none_or(|w| w.is_null() || w.as_object().is_some_and(|m| m.is_empty()))
    {
        return Err(ApiError::new(403, "passkey_unlock_pending"));
    }
    // A verified passkey assertion releases the full bundle (it carries the PRF wrapper).
    crate::key_release::audit(&mut tx, &a.id, "passkey", "released", &h).await?;
    let issued = crate::account_security::issue(
        &mut tx,
        &a.id,
        &h,
        crate::account_security::Login::Strong("passkey"),
    )
    .await?;
    tx.commit().await?;
    crate::account_security::alert(
        &s,
        &a.id,
        crate::account_security::Alert::KeyRelease,
        &crate::account_security::platform(&h),
        Some("passkey"),
    )
    .await;
    crate::account_security::issued(&s, &a.id, &issued).await;
    let token = issued.token;
    Ok(Json(
        json!({"token":token,"account":public(&a),"email":a.email,"bundle":a.bundle,"wrapper":key.wrapper,"credential_id":key.id,"revision":a.revision}),
    ))
}

// These checks deliberately retain the Python verifier's exact origin and
// challenge comparisons, including token-binding and backup flag validation.
fn client_data(c: &Value, expected: &[u8], settings: &Settings, kind: &str) -> Result<Vec<u8>> {
    let raw = url_bytes(&c["response"]["clientDataJSON"])?;
    let data: Value = serde_json::from_slice(&raw).map_err(|_| fail())?;
    if data["type"] != kind
        || url_bytes(&data["challenge"])? != expected
        || data["origin"] != settings.origin
    {
        eprintln!(
            "passkey: client data rejected (type ok: {}, challenge ok: {}, origin ok: {})",
            data["type"] == kind,
            url_bytes(&data["challenge"]).is_ok_and(|c| c == expected),
            data["origin"] == settings.origin,
        );
        return Err(fail());
    }
    if let Some(binding) = data["tokenBinding"].as_object() {
        // Legacy U2F clients may use a string, and the reference parser ignores
        // unknown statuses. A recognized "not-supported" binding is rejected.
        if !binding.contains_key("status")
            || binding.get("status").and_then(Value::as_str) == Some("not-supported")
        {
            return Err(fail());
        }
    }
    Ok(raw)
}
fn credential_id(c: &Value) -> Result<Vec<u8>> {
    let id = url_bytes(&c["rawId"])?;
    if c["type"] != "public-key" || c["id"] != URL_SAFE_NO_PAD.encode(&id) {
        return Err(fail());
    }
    Ok(id)
}
struct AuthData {
    counter: u32,
    credential_id: Option<Vec<u8>>,
    public_key: Option<Vec<u8>>,
}
fn auth_data(raw: &[u8], settings: &Settings) -> Result<AuthData> {
    if raw.len() < 37
        || raw[..32] != Sha256::digest(settings.rp_id.as_bytes())[..]
        || raw[32] & 1 == 0
        || raw[32] & 4 == 0
        || raw[32] & 0x10 != 0 && raw[32] & 8 == 0
    {
        return Err(fail());
    }
    let counter = u32::from_be_bytes(raw[33..37].try_into().map_err(|_| fail())?);
    let mut offset = 37;
    let mut credential_id = None;
    let mut public_key = None;
    if raw[32] & 0x40 != 0 {
        if raw.len() < 55 {
            return Err(fail());
        }
        let len = u16::from_be_bytes([raw[53], raw[54]]) as usize;
        offset = 55 + len;
        if raw.len() < offset || len == 0 {
            return Err(fail());
        }
        credential_id = Some(raw[55..offset].to_vec());
        let start = offset;
        // The COSE key is one CBOR value and may be followed by signed extension data.
        let mut decoder = Deserializer::from_slice(&raw[start..]);
        Cbor::deserialize(&mut decoder).map_err(|_| fail())?;
        offset += decoder.byte_offset();
        public_key = Some(raw[start..offset].to_vec());
    }
    if raw[32] & 0x80 != 0 {
        let mut decoder = Deserializer::from_slice(&raw[offset..]);
        let extensions = Cbor::deserialize(&mut decoder).map_err(|_| fail())?;
        if !matches!(extensions, Cbor::Map(_)) {
            return Err(fail());
        }
        offset += decoder.byte_offset();
    }
    if offset != raw.len() {
        return Err(fail());
    }
    Ok(AuthData {
        counter,
        credential_id,
        public_key,
    })
}
struct Registration {
    id: Vec<u8>,
    public_key: Vec<u8>,
    counter: u32,
}
fn cbor_map(v: &Cbor) -> Result<&BTreeMap<Cbor, Cbor>> {
    match v {
        Cbor::Map(m) => Ok(m),
        _ => Err(fail()),
    }
}
fn cbor_field<'a>(v: &'a Cbor, k: &str) -> Result<&'a Cbor> {
    cbor_map(v)?.get(&Cbor::Text(k.into())).ok_or_else(fail)
}
fn cbor_bytes(v: &Cbor) -> Result<&[u8]> {
    match v {
        Cbor::Bytes(b) => Ok(b),
        _ => Err(fail()),
    }
}
fn registration(c: &Value, expected: &[u8], settings: &Settings) -> Result<Registration> {
    let id = credential_id(c)?;
    let client = client_data(c, expected, settings, "webauthn.create")?;
    let attestation = url_bytes(&c["response"]["attestationObject"])?;
    let att: Cbor = serde_cbor_2::from_slice(&attestation).map_err(|_| fail())?;
    let raw = cbor_bytes(cbor_field(&att, "authData")?)?;
    let data = auth_data(raw, settings)?;
    let public_key = data.public_key.ok_or_else(fail)?;
    let stored_id = data.credential_id.ok_or_else(fail)?;
    if stored_id != id {
        return Err(fail());
    }
    let (key, alg) = cose_key(&public_key)?;
    if !ALGORITHMS.contains(&alg) {
        return Err(fail());
    }
    match cbor_field(&att, "fmt")? {
        Cbor::Text(fmt) if fmt == "none" => {
            if !cbor_map(cbor_field(&att, "attStmt")?)?.is_empty() {
                return Err(fail());
            }
        }
        Cbor::Text(fmt) if fmt == "packed" => {
            // The legacy verifier has no configured attestation trust roots; it
            // verifies proof of possession but does not assert device identity.
            let stmt = cbor_field(&att, "attStmt")?;
            let signature = cbor_bytes(cbor_field(stmt, "sig")?)?;
            let stated_alg = match cbor_field(stmt, "alg")? {
                Cbor::Integer(a) => i64::try_from(*a).map_err(|_| fail())?,
                _ => return Err(fail()),
            };
            let mut signed = raw.to_vec();
            signed.extend_from_slice(&Sha256::digest(client));
            let certificates = cbor_map(stmt)?.get(&Cbor::Text("x5c".into()));
            match certificates {
                Some(Cbor::Array(chain)) if !chain.is_empty() => {
                    let certificate = openssl::x509::X509::from_der(cbor_bytes(&chain[0])?)
                        .map_err(|_| fail())?;
                    let key = certificate.public_key().map_err(|_| fail())?;
                    check_signature(&key, stated_alg, signature, &signed)?;
                }
                None | Some(Cbor::Array(_)) => {
                    if stated_alg != alg {
                        return Err(fail());
                    }
                    check_signature(&key, alg, signature, &signed)?;
                }
                _ => return Err(fail()),
            }
        }
        Cbor::Text(fmt) if fmt == "apple" => {
            let certificates = attestation_certificates(cbor_field(&att, "attStmt")?)?;
            trusted_chain(&certificates, &[APPLE_WEBAUTHN_ROOT_CA])?;
            let mut nonce = raw.to_vec();
            nonce.extend_from_slice(&Sha256::digest(&client));
            let nonce = Sha256::digest(nonce);
            let leaf = certificates[0].to_der().map_err(|_| fail())?;
            let extension = certificate_extension(&leaf, "1.2.840.113635.100.8.2")?;
            if extension.len() != 38
                || extension[6..] != nonce[..]
                || !certificates[0]
                    .public_key()
                    .map_err(|_| fail())?
                    .public_eq(&key)
            {
                return Err(fail());
            }
        }
        Cbor::Text(fmt) if fmt == "android-key" => {
            android_key(cbor_field(&att, "attStmt")?, raw, &client, &key)?;
        }
        Cbor::Text(fmt) if fmt == "android-safetynet" => {
            safetynet(cbor_field(&att, "attStmt")?, raw, &client)?;
        }
        Cbor::Text(fmt) if fmt == "tpm" => {
            tpm(cbor_field(&att, "attStmt")?, raw, &client, &key)?;
        }
        Cbor::Text(fmt) if fmt == "fido-u2f" => {
            let stmt = cbor_field(&att, "attStmt")?;
            let certificates = attestation_certificates(stmt)?;
            if certificates.len() != 1 || raw.get(37..53) != Some(&[0; 16]) {
                return Err(fail());
            }
            let certificate_key = certificates[0].public_key().map_err(|_| fail())?;
            if certificate_key
                .ec_key()
                .map_err(|_| fail())?
                .group()
                .curve_name()
                != Some(Nid::X9_62_PRIME256V1)
            {
                return Err(fail());
            }
            let ec = key.ec_key().map_err(|_| fail())?;
            let mut context = openssl::bn::BigNumContext::new().map_err(|_| fail())?;
            let point = ec
                .public_key()
                .to_bytes(
                    ec.group(),
                    openssl::ec::PointConversionForm::UNCOMPRESSED,
                    &mut context,
                )
                .map_err(|_| fail())?;
            let mut signed = vec![0];
            signed.extend_from_slice(&raw[..32]);
            signed.extend_from_slice(&Sha256::digest(&client));
            signed.extend_from_slice(&id);
            signed.extend_from_slice(&point);
            check_signature(
                &certificate_key,
                -7,
                cbor_bytes(cbor_field(stmt, "sig")?)?,
                &signed,
            )?;
        }
        _ => return Err(fail()),
    }
    Ok(Registration {
        id,
        public_key,
        counter: data.counter,
    })
}
fn attestation_certificates(stmt: &Cbor) -> Result<Vec<openssl::x509::X509>> {
    let Cbor::Array(values) = cbor_field(stmt, "x5c")? else {
        return Err(fail());
    };
    if values.is_empty() {
        return Err(fail());
    }
    values
        .iter()
        .map(|v| openssl::x509::X509::from_der(cbor_bytes(v)?).map_err(|_| fail()))
        .collect()
}
fn trusted_chain(certificates: &[openssl::x509::X509], roots: &[&[u8]]) -> Result<()> {
    use openssl::{
        stack::Stack,
        x509::{store::X509StoreBuilder, X509StoreContext, X509},
    };
    let leaf = certificates.first().ok_or_else(fail)?;
    let mut store = X509StoreBuilder::new().map_err(|_| fail())?;
    for pem in roots {
        store
            .add_cert(X509::from_pem(pem).map_err(|_| fail())?)
            .map_err(|_| fail())?;
    }
    let mut intermediates = Stack::new().map_err(|_| fail())?;
    for cert in certificates.iter().skip(1) {
        intermediates.push(cert.clone()).map_err(|_| fail())?;
    }
    let mut context = X509StoreContext::new().map_err(|_| fail())?;
    if !context
        .init(&store.build(), leaf, &intermediates, |context| {
            context.verify_cert()
        })
        .map_err(|_| fail())?
    {
        return Err(fail());
    }
    Ok(())
}
fn certificate_extension<'a>(certificate: &'a [u8], oid: &str) -> Result<&'a [u8]> {
    let (rest, certificate) =
        x509_parser::parse_x509_certificate(certificate).map_err(|_| fail())?;
    if !rest.is_empty() {
        return Err(fail());
    }
    let mut matches = certificate
        .extensions()
        .iter()
        .filter(|e| e.oid.to_id_string() == oid);
    let extension = matches.next().ok_or_else(fail)?;
    if matches.next().is_some() {
        return Err(fail());
    }
    Ok(extension.value)
}
fn android_key(stmt: &Cbor, raw: &[u8], client: &[u8], key: &PKey<Public>) -> Result<()> {
    use x509_parser::der_parser::{ber::BerObjectContent, der::parse_der};
    let certificates = attestation_certificates(stmt)?;
    let roots = [
        GOOGLE_HARDWARE_ATTESTATION_ROOT_2,
        GOOGLE_HARDWARE_ATTESTATION_ROOT_3,
        GOOGLE_HARDWARE_ATTESTATION_ROOT_4,
        GOOGLE_HARDWARE_ATTESTATION_ROOT_5,
    ];
    let root = certificates
        .last()
        .ok_or_else(fail)?
        .to_der()
        .map_err(|_| fail())?;
    if !roots.iter().any(|pem| {
        openssl::x509::X509::from_pem(pem)
            .and_then(|c| c.to_der())
            .is_ok_and(|c| c == root)
    }) {
        return Err(fail());
    }
    trusted_chain(&certificates, &roots)?;
    let leaf_key = certificates[0].public_key().map_err(|_| fail())?;
    if !leaf_key.public_eq(key) {
        return Err(fail());
    }
    let alg = match cbor_field(stmt, "alg")? {
        Cbor::Integer(v) => i64::try_from(*v).map_err(|_| fail())?,
        _ => return Err(fail()),
    };
    let hash = Sha256::digest(client);
    let mut signed = raw.to_vec();
    signed.extend_from_slice(&hash);
    check_signature(
        &leaf_key,
        alg,
        cbor_bytes(cbor_field(stmt, "sig")?)?,
        &signed,
    )?;
    let leaf = certificates[0].to_der().map_err(|_| fail())?;
    let extension = certificate_extension(&leaf, "1.3.6.1.4.1.11129.2.1.17")?;
    let (rest, description) = parse_der(extension).map_err(|_| fail())?;
    if !rest.is_empty() {
        return Err(fail());
    }
    let values = description.as_sequence().map_err(|_| fail())?;
    if values.len() != 8 || values[4].as_slice().map_err(|_| fail())? != hash.as_slice() {
        return Err(fail());
    }
    let mut origin = None;
    let mut purpose = None;
    for (tee, list) in [(false, &values[6]), (true, &values[7])] {
        for value in list.as_sequence().map_err(|_| fail())? {
            let tag = value.tag().0;
            if tag == 600 {
                return Err(fail());
            }
            if tee && matches!(tag, 1 | 702) {
                let BerObjectContent::Unknown(contents) = &value.content else {
                    return Err(fail());
                };
                let (rest, inner) = parse_der(contents.data).map_err(|_| fail())?;
                if !rest.is_empty() {
                    return Err(fail());
                }
                if tag == 702 {
                    origin = Some(inner.as_u32().map_err(|_| fail())?)
                } else {
                    let purposes = inner.as_set().map_err(|_| fail())?;
                    if purposes.len() != 1 {
                        return Err(fail());
                    }
                    purpose = Some(purposes[0].as_u32().map_err(|_| fail())?);
                }
            }
        }
    }
    if origin != Some(0) || purpose != Some(2) {
        return Err(fail());
    }
    Ok(())
}
fn safetynet(stmt: &Cbor, raw: &[u8], client: &[u8]) -> Result<()> {
    let Cbor::Text(version) = cbor_field(stmt, "ver")? else {
        return Err(fail());
    };
    if version.is_empty() {
        return Err(fail());
    }
    let response =
        std::str::from_utf8(cbor_bytes(cbor_field(stmt, "response")?)?).map_err(|_| fail())?;
    let parts: Vec<_> = response.split('.').collect();
    if parts.len() != 3 {
        return Err(fail());
    }
    let header: Value =
        serde_json::from_slice(&url_bytes(&json!(parts[0]))?).map_err(|_| fail())?;
    let payload: Value =
        serde_json::from_slice(&url_bytes(&json!(parts[1]))?).map_err(|_| fail())?;
    if header["alg"] != "RS256" || payload["basicIntegrity"] != true {
        return Err(fail());
    }
    let now = Utc::now().timestamp() * 1000;
    let timestamp = payload["timestampMs"].as_i64().ok_or_else(fail)?;
    if !(now - 10_000..=now + 10_000).contains(&timestamp) {
        return Err(fail());
    }
    let mut nonce = raw.to_vec();
    nonce.extend_from_slice(&Sha256::digest(client));
    if payload["nonce"] != STANDARD.encode(Sha256::digest(nonce)) {
        return Err(fail());
    }
    let certificates: Vec<_> = header["x5c"]
        .as_array()
        .ok_or_else(fail)?
        .iter()
        .map(|v| openssl::x509::X509::from_der(&url_bytes(v)?).map_err(|_| fail()))
        .collect::<Result<_>>()?;
    trusted_chain(&certificates, &[GLOBALSIGN_ROOT_CA])?;
    let leaf = certificates.first().ok_or_else(fail)?;
    let common_name = leaf
        .subject_name()
        .entries_by_nid(Nid::COMMONNAME)
        .next()
        .ok_or_else(fail)?;
    if common_name.data().to_string().map_err(|_| fail())? != "attest.android.com" {
        return Err(fail());
    }
    check_signature(
        &leaf.public_key().map_err(|_| fail())?,
        -257,
        &url_bytes(&json!(parts[2]))?,
        format!("{}.{}", parts[0], parts[1]).as_bytes(),
    )
}
struct TpmCursor<'a>(&'a [u8]);
impl<'a> TpmCursor<'a> {
    fn take(&mut self, count: usize) -> Result<&'a [u8]> {
        let value = self.0.get(..count).ok_or_else(fail)?;
        self.0 = &self.0[count..];
        Ok(value)
    }
    fn number(&mut self) -> Result<u16> {
        Ok(u16::from_be_bytes(
            self.take(2)?.try_into().map_err(|_| fail())?,
        ))
    }
    fn blob(&mut self) -> Result<&'a [u8]> {
        let size = self.number()? as usize;
        self.take(size)
    }
}
fn digest_algorithm(alg: i64) -> Result<MessageDigest> {
    match alg {
        -7 | -257 | -37 | -8 => Ok(MessageDigest::sha256()),
        -35 | -258 | -38 => Ok(MessageDigest::sha384()),
        -36 | -259 | -39 => Ok(MessageDigest::sha512()),
        -65535 => Ok(MessageDigest::sha1()),
        _ => Err(fail()),
    }
}
fn tpm(stmt: &Cbor, raw: &[u8], client: &[u8], key: &PKey<Public>) -> Result<()> {
    use x509_parser::{der_parser::der::parse_der, extensions::GeneralName};
    if cbor_field(stmt, "ver")? != &Cbor::Text("2.0".into()) {
        return Err(fail());
    }
    let alg = match cbor_field(stmt, "alg")? {
        Cbor::Integer(v) => i64::try_from(*v).map_err(|_| fail())?,
        _ => return Err(fail()),
    };
    let public_area = cbor_bytes(cbor_field(stmt, "pubArea")?)?;
    let mut area = TpmCursor(public_area);
    let kind = area.number()?;
    let name_alg = area.number()?;
    area.take(4)?;
    area.blob()?;
    match kind {
        1 => {
            let parameters = area.take(10)?;
            let exponent = u32::from_be_bytes(parameters[6..10].try_into().map_err(|_| fail())?);
            let exponent = if exponent == 0 { 65537 } else { exponent };
            let rsa = key.rsa().map_err(|_| fail())?;
            if rsa.n().to_vec() != area.blob()?
                || rsa.e().to_vec() != BigNum::from_u32(exponent).map_err(|_| fail())?.to_vec()
            {
                return Err(fail());
            }
        }
        0x23 => {
            let parameters = area.take(8)?;
            let curve = u16::from_be_bytes([parameters[4], parameters[5]]);
            let expected = match curve {
                3 => Nid::X9_62_PRIME256V1,
                4 => Nid::SECP384R1,
                5 => Nid::SECP521R1,
                _ => return Err(fail()),
            };
            let ec = key.ec_key().map_err(|_| fail())?;
            if ec.group().curve_name() != Some(expected) {
                return Err(fail());
            }
            let mut context = openssl::bn::BigNumContext::new().map_err(|_| fail())?;
            let point = ec
                .public_key()
                .to_bytes(
                    ec.group(),
                    openssl::ec::PointConversionForm::UNCOMPRESSED,
                    &mut context,
                )
                .map_err(|_| fail())?;
            let x = area.blob()?;
            let y = area.blob()?;
            let mut xy = x.to_vec();
            xy.extend_from_slice(y);
            if point.get(1..) != Some(xy.as_slice()) {
                return Err(fail());
            }
        }
        _ => return Err(fail()),
    }
    if !area.0.is_empty() {
        return Err(fail());
    }
    let cert_info = cbor_bytes(cbor_field(stmt, "certInfo")?)?;
    let mut info = TpmCursor(cert_info);
    if info.take(4)? != [0xff, 0x54, 0x43, 0x47] || info.number()? != 0x8017 {
        return Err(fail());
    }
    info.blob()?;
    let extra = info.blob()?;
    let mut signed = raw.to_vec();
    signed.extend_from_slice(&Sha256::digest(client));
    if openssl::hash::hash(digest_algorithm(alg)?, &signed)
        .map_err(|_| fail())?
        .as_ref()
        != extra
    {
        return Err(fail());
    }
    info.take(25)?;
    let name = info.blob()?;
    info.blob()?;
    if !info.0.is_empty() {
        return Err(fail());
    }
    let hash = match name_alg {
        4 => MessageDigest::sha1(),
        0xb => MessageDigest::sha256(),
        0xc => MessageDigest::sha384(),
        0xd => MessageDigest::sha512(),
        _ => return Err(fail()),
    };
    let mut expected = name_alg.to_be_bytes().to_vec();
    expected.extend_from_slice(
        openssl::hash::hash(hash, public_area)
            .map_err(|_| fail())?
            .as_ref(),
    );
    if name != expected {
        return Err(fail());
    }
    // Like the legacy verifier, TPM has no configured trust anchors. Its AIK
    // certificate's profile and proof of possession are still mandatory.
    let certificates = attestation_certificates(stmt)?;
    let leaf = &certificates[0];
    check_signature(
        &leaf.public_key().map_err(|_| fail())?,
        alg,
        cbor_bytes(cbor_field(stmt, "sig")?)?,
        cert_info,
    )?;
    let der = leaf.to_der().map_err(|_| fail())?;
    let (_, certificate) = x509_parser::parse_x509_certificate(&der).map_err(|_| fail())?;
    if certificate.version().0 != 2 || certificate.subject().iter_attributes().next().is_some() {
        return Err(fail());
    }
    let names = certificate
        .subject_alternative_name()
        .map_err(|_| fail())?
        .ok_or_else(fail)?;
    let Some(GeneralName::DirectoryName(name)) = names.value.general_names.first() else {
        return Err(fail());
    };
    let mut manufacturer = None;
    let mut model = false;
    let mut version = false;
    for attribute in name.iter_attributes() {
        let value = attribute.as_str().map_err(|_| fail())?;
        match attribute.attr_type().to_id_string().as_str() {
            "2.23.133.2.1" => manufacturer = Some(value),
            "2.23.133.2.2" => model = !value.is_empty(),
            "2.23.133.2.3" => version = !value.is_empty(),
            _ => {}
        }
    }
    let manufacturer = manufacturer.ok_or_else(fail)?;
    let manufacturer = manufacturer.get(3..).ok_or_else(fail)?.to_uppercase();
    if !model
        || !version
        || ![
            "414D4400", "414E5400", "41544D4C", "4252434D", "4353434F", "464C5953", "524F4343",
            "474F4F47", "48504900", "48504500", "48495349", "49424D00", "49465800", "494E5443",
            "4C454E00", "4D534654", "4E534D20", "4E545A00", "4E534700", "4E544300", "51434F4D",
            "534D534E", "53454345", "534E5300", "534D5343", "53544D20", "54584E00", "57454300",
            "5345414C",
        ]
        .contains(&manufacturer.as_str())
    {
        return Err(fail());
    }
    let eku = certificate_extension(&der, "2.5.29.37")?;
    let (rest, eku) = parse_der(eku).map_err(|_| fail())?;
    if !rest.is_empty()
        || eku
            .as_sequence()
            .map_err(|_| fail())?
            .first()
            .ok_or_else(fail)?
            .as_oid_val()
            .map_err(|_| fail())?
            .to_id_string()
            != "2.23.133.8.3"
    {
        return Err(fail());
    }
    if certificate
        .basic_constraints()
        .map_err(|_| fail())?
        .ok_or_else(fail)?
        .value
        .ca
    {
        return Err(fail());
    }
    Ok(())
}
fn authentication(
    c: &Value,
    expected: &[u8],
    settings: &Settings,
    key: &[u8],
    previous: i64,
) -> Result<(Vec<u8>, u32)> {
    let id = credential_id(c)?;
    let client = client_data(c, expected, settings, "webauthn.get")?;
    let raw = url_bytes(&c["response"]["authenticatorData"])?;
    let data = auth_data(&raw, settings)?;
    if (data.counter > 0 || previous > 0) && data.counter as i64 <= previous {
        return Err(fail());
    }
    let mut signed = raw;
    signed.extend_from_slice(&Sha256::digest(client));
    let signature = url_bytes(&c["response"]["signature"])?;
    let (key, alg) = cose_key(key)?;
    check_signature(&key, alg, &signature, &signed)?;
    Ok((id, data.counter))
}

fn cose_key(raw: &[u8]) -> Result<(PKey<Public>, i64)> {
    let c: Cbor = serde_cbor_2::from_slice(raw).map_err(|_| fail())?;
    let m = cbor_map(&c)?;
    let integer = |k: i128| -> Result<i64> {
        match m.get(&Cbor::Integer(k)) {
            Some(Cbor::Integer(v)) => i64::try_from(*v).map_err(|_| fail()),
            _ => Err(fail()),
        }
    };
    let bytes =
        |k: i128| -> Result<&[u8]> { cbor_bytes(m.get(&Cbor::Integer(k)).ok_or_else(fail)?) };
    let alg = integer(3)?;
    let key = match integer(1)? {
        2 if matches!(alg, -7 | -35 | -36) => {
            let nid = match integer(-1)? {
                1 => Nid::X9_62_PRIME256V1,
                2 => Nid::SECP384R1,
                3 => Nid::SECP521R1,
                _ => return Err(fail()),
            };
            let group = EcGroup::from_curve_name(nid).map_err(|_| fail())?;
            let x = BigNum::from_slice(bytes(-2)?).map_err(|_| fail())?;
            let y = BigNum::from_slice(bytes(-3)?).map_err(|_| fail())?;
            let key =
                EcKey::from_public_key_affine_coordinates(&group, &x, &y).map_err(|_| fail())?;
            key.check_key().map_err(|_| fail())?;
            PKey::from_ec_key(key).map_err(|_| fail())?
        }
        3 if matches!(alg, -257 | -258 | -259 | -37 | -38 | -39) => {
            let n = BigNum::from_slice(bytes(-1)?).map_err(|_| fail())?;
            let e = BigNum::from_slice(bytes(-2)?).map_err(|_| fail())?;
            PKey::from_rsa(Rsa::from_public_components(n, e).map_err(|_| fail())?)
                .map_err(|_| fail())?
        }
        1 if alg == -8 && integer(-1)? == 6 => {
            PKey::public_key_from_raw_bytes(bytes(-2)?, Id::ED25519).map_err(|_| fail())?
        }
        _ => return Err(fail()),
    };
    Ok((key, alg))
}
fn check_signature(key: &PKey<Public>, alg: i64, signature: &[u8], data: &[u8]) -> Result<()> {
    let correct_key_type = match alg {
        -7 | -35 | -36 => key.id() == Id::EC,
        -257 | -258 | -259 | -37 | -38 | -39 | -65535 => key.id() == Id::RSA,
        -8 => key.id() == Id::ED25519,
        _ => false,
    };
    if !correct_key_type {
        return Err(fail());
    }
    let mut verifier = if alg == -8 {
        Verifier::new_without_digest(key).map_err(|_| fail())?
    } else {
        let hash = digest_algorithm(alg)?;
        let mut v = Verifier::new(hash, key).map_err(|_| fail())?;
        if matches!(alg, -39..=-37) {
            v.set_rsa_padding(Padding::PKCS1_PSS).map_err(|_| fail())?;
            v.set_rsa_mgf1_md(hash).map_err(|_| fail())?;
            // Python's verifier uses PSS.MAX_LENGTH rather than digest-length salt.
            let salt = (key.bits() as i32 - 1 + 7) / 8 - hash.size() as i32 - 2;
            v.set_rsa_pss_saltlen(RsaPssSaltlen::custom(salt))
                .map_err(|_| fail())?;
        } else if matches!(alg, -257 | -258 | -259 | -65535) {
            v.set_rsa_padding(Padding::PKCS1).map_err(|_| fail())?
        }
        v
    };
    if !verifier
        .verify_oneshot(signature, data)
        .map_err(|_| fail())?
    {
        return Err(fail());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use openssl::sign::Signer;
    fn settings() -> Settings {
        Settings {
            rp_id: "localhost".into(),
            origin: "http://localhost:8017".into(),
            ..Default::default()
        }
    }
    fn ec_key() -> (PKey<openssl::pkey::Private>, Vec<u8>) {
        let group = EcGroup::from_curve_name(Nid::X9_62_PRIME256V1).unwrap();
        let key = EcKey::generate(&group).unwrap();
        let mut context = openssl::bn::BigNumContext::new().unwrap();
        let mut x = BigNum::new().unwrap();
        let mut y = BigNum::new().unwrap();
        key.public_key()
            .affine_coordinates_gfp(&group, &mut x, &mut y, &mut context)
            .unwrap();
        let map = BTreeMap::from([
            (Cbor::Integer(1), Cbor::Integer(2)),
            (Cbor::Integer(3), Cbor::Integer(-7)),
            (Cbor::Integer(-1), Cbor::Integer(1)),
            (Cbor::Integer(-2), Cbor::Bytes(x.to_vec_padded(32).unwrap())),
            (Cbor::Integer(-3), Cbor::Bytes(y.to_vec_padded(32).unwrap())),
        ]);
        (
            PKey::from_ec_key(key).unwrap(),
            serde_cbor_2::to_vec(&Cbor::Map(map)).unwrap(),
        )
    }
    #[test]
    fn signed_assertion_rejects_replay_wrong_origin_rp_and_uv() {
        let (key, cose) = ec_key();
        let challenge = [9; 32];
        let settings = settings();
        let id = b"credential";
        let client=serde_json::to_vec(&json!({"type":"webauthn.get","challenge":URL_SAFE_NO_PAD.encode(challenge),"origin":settings.origin})).unwrap();
        let mut raw = Sha256::digest(settings.rp_id.as_bytes()).to_vec();
        raw.push(5);
        raw.extend_from_slice(&1u32.to_be_bytes());
        let mut signed = raw.clone();
        signed.extend_from_slice(&Sha256::digest(&client));
        let mut signer = Signer::new(MessageDigest::sha256(), &key).unwrap();
        let signature = signer.sign_oneshot_to_vec(&signed).unwrap();
        let mut credential = json!({"type":"public-key","id":URL_SAFE_NO_PAD.encode(id),"rawId":URL_SAFE_NO_PAD.encode(id),"response":{"clientDataJSON":URL_SAFE_NO_PAD.encode(&client),"authenticatorData":URL_SAFE_NO_PAD.encode(&raw),"signature":URL_SAFE_NO_PAD.encode(signature)}});
        assert_eq!(
            authentication(&credential, &challenge, &settings, &cose, 0).unwrap(),
            (id.to_vec(), 1)
        );
        assert!(authentication(&credential, &challenge, &settings, &cose, 1).is_err());
        assert!(authentication(&credential, &[8; 32], &settings, &cose, 0).is_err());
        let mut wrong = settings.clone();
        wrong.origin = "https://evil.example".into();
        assert!(authentication(&credential, &challenge, &wrong, &cose, 0).is_err());
        wrong = settings.clone();
        wrong.rp_id = "evil.example".into();
        assert!(authentication(&credential, &challenge, &wrong, &cose, 0).is_err());
        raw[32] = 1;
        credential["response"]["authenticatorData"] = json!(URL_SAFE_NO_PAD.encode(raw));
        assert!(authentication(&credential, &challenge, &settings, &cose, 0).is_err());
    }
    #[test]
    fn attested_key_can_be_followed_by_signed_extensions() {
        let (_, cose) = ec_key();
        let settings = settings();
        let mut raw = Sha256::digest(settings.rp_id.as_bytes()).to_vec();
        raw.push(0xc5); // user presence, verification, attested credential and extensions
        raw.extend_from_slice(&[0; 20]); // counter and AAGUID
        raw.extend_from_slice(&4u16.to_be_bytes());
        raw.extend_from_slice(b"cred");
        raw.extend_from_slice(&cose);
        assert!(auth_data(&raw, &settings).is_err());
        raw.push(0xa0); // empty extension map
        let parsed = auth_data(&raw, &settings).unwrap();
        assert_eq!(parsed.credential_id.as_deref(), Some(b"cred".as_slice()));
        assert_eq!(parsed.public_key, Some(cose));
        raw.push(0);
        assert!(auth_data(&raw, &settings).is_err());
    }

    #[test]
    fn none_attestation_requires_binding_flags_and_empty_statement() {
        let (_, cose) = ec_key();
        let s = settings();
        let challenge = [4; 32];
        let id = b"credential";
        let client = json!({"type":"webauthn.create","challenge":URL_SAFE_NO_PAD.encode(challenge),"origin":s.origin});
        let mut raw = Sha256::digest(s.rp_id.as_bytes()).to_vec();
        raw.push(0x45);
        raw.extend_from_slice(&0u32.to_be_bytes());
        raw.extend_from_slice(&[0; 16]);
        raw.extend_from_slice(&(id.len() as u16).to_be_bytes());
        raw.extend_from_slice(id);
        raw.extend_from_slice(&cose);
        let mut att = BTreeMap::from([
            (Cbor::Text("fmt".into()), Cbor::Text("none".into())),
            (Cbor::Text("authData".into()), Cbor::Bytes(raw)),
            (Cbor::Text("attStmt".into()), Cbor::Map(BTreeMap::new())),
        ]);
        let mut c = json!({"type":"public-key","id":URL_SAFE_NO_PAD.encode(id),"rawId":URL_SAFE_NO_PAD.encode(id),"response":{"clientDataJSON":URL_SAFE_NO_PAD.encode(serde_json::to_vec(&client).unwrap()),"attestationObject":URL_SAFE_NO_PAD.encode(serde_cbor_2::to_vec(&att).unwrap())}});
        let r = registration(&c, &challenge, &s).unwrap();
        assert_eq!(r.id, id);
        assert_eq!(r.public_key, cose);
        att.insert(
            Cbor::Text("attStmt".into()),
            Cbor::Map(BTreeMap::from([(
                Cbor::Text("sig".into()),
                Cbor::Bytes(vec![1]),
            )])),
        );
        c["response"]["attestationObject"] =
            json!(URL_SAFE_NO_PAD.encode(serde_cbor_2::to_vec(&att).unwrap()));
        assert!(registration(&c, &challenge, &s).is_err());
    }

    #[test]
    fn original_algorithm_set_verifies_real_signatures_and_rejects_tampering() {
        let rsa = PKey::from_rsa(Rsa::generate(2048).unwrap()).unwrap();
        let ed = PKey::generate_ed25519().unwrap();
        let p256 = PKey::from_ec_key(
            EcKey::generate(&EcGroup::from_curve_name(Nid::X9_62_PRIME256V1).unwrap()).unwrap(),
        )
        .unwrap();
        let p521 = PKey::from_ec_key(
            EcKey::generate(&EcGroup::from_curve_name(Nid::SECP521R1).unwrap()).unwrap(),
        )
        .unwrap();
        for alg in ALGORITHMS {
            let private = match alg {
                -7 => &p256,
                -36 => &p521,
                -8 => &ed,
                _ => &rsa,
            };
            let public = PKey::public_key_from_der(&private.public_key_to_der().unwrap()).unwrap();
            let hash = match alg {
                -7 | -257 | -37 => MessageDigest::sha256(),
                -258 | -38 => MessageDigest::sha384(),
                _ => MessageDigest::sha512(),
            };
            let mut signer = if alg == -8 {
                Signer::new_without_digest(private).unwrap()
            } else {
                Signer::new(hash, private).unwrap()
            };
            if matches!(alg, -39..=-37) {
                signer.set_rsa_padding(Padding::PKCS1_PSS).unwrap();
                signer.set_rsa_mgf1_md(hash).unwrap();
                signer
                    .set_rsa_pss_saltlen(RsaPssSaltlen::MAXIMUM_LENGTH)
                    .unwrap();
            } else if matches!(alg, -259..=-257) {
                signer.set_rsa_padding(Padding::PKCS1).unwrap();
            }
            let signature = signer
                .sign_oneshot_to_vec(b"authenticator data plus client data hash")
                .unwrap();
            assert!(
                check_signature(
                    &public,
                    alg,
                    &signature,
                    b"authenticator data plus client data hash"
                )
                .is_ok(),
                "algorithm {alg}"
            );
            assert!(
                check_signature(&public, alg, &signature, b"tampered authenticated data").is_err(),
                "algorithm {alg}"
            );
        }
    }
}

#[cfg(test)]
mod attestation_tests {
    use super::*;
    use openssl::sign::Signer;
    fn certificate(key: &PKey<openssl::pkey::Private>, tpm_profile: bool) -> openssl::x509::X509 {
        use openssl::{
            asn1::{Asn1Integer, Asn1Object, Asn1OctetString, Asn1Time},
            x509::{X509Extension, X509NameBuilder, X509},
        };
        fn sequence(tag: u8, content: &[u8]) -> Vec<u8> {
            assert!(content.len() < 128);
            let mut value = vec![tag, content.len() as u8];
            value.extend_from_slice(content);
            value
        }
        let name = X509NameBuilder::new().unwrap().build();
        let mut cert = X509::builder().unwrap();
        cert.set_version(2).unwrap();
        cert.set_serial_number(&Asn1Integer::from_bn(&BigNum::from_u32(1).unwrap()).unwrap())
            .unwrap();
        cert.set_subject_name(&name).unwrap();
        cert.set_issuer_name(&name).unwrap();
        cert.set_pubkey(key).unwrap();
        cert.set_not_before(&Asn1Time::days_from_now(0).unwrap())
            .unwrap();
        cert.set_not_after(&Asn1Time::days_from_now(1).unwrap())
            .unwrap();
        if tpm_profile {
            let mut attributes = vec![];
            for (index, value) in [(1, "id:49465800"), (2, "fixture TPM"), (3, "1")] {
                let mut attribute = sequence(6, &[0x67, 0x81, 5, 2, index]);
                attribute.extend_from_slice(&sequence(0x0c, value.as_bytes()));
                attributes.extend_from_slice(&sequence(0x31, &sequence(0x30, &attribute)));
            }
            let san = sequence(0x30, &sequence(0xa4, &sequence(0x30, &attributes)));
            for (oid, value) in [
                ("2.5.29.17", san),
                (
                    "2.5.29.37",
                    sequence(0x30, &sequence(6, &[0x67, 0x81, 5, 8, 3])),
                ),
                ("2.5.29.19", vec![0x30, 0]),
            ] {
                cert.append_extension(
                    X509Extension::new_from_der(
                        &Asn1Object::from_str(oid).unwrap(),
                        false,
                        &Asn1OctetString::new_from_bytes(&value).unwrap(),
                    )
                    .unwrap(),
                )
                .unwrap();
            }
        }
        cert.sign(key, MessageDigest::sha256()).unwrap();
        cert.build()
    }
    #[test]
    fn pinned_roots_reject_untrusted_and_cross_vendor_chains() {
        use openssl::x509::X509;
        let apple = X509::from_pem(APPLE_WEBAUTHN_ROOT_CA).unwrap();
        let google = X509::from_pem(GOOGLE_HARDWARE_ATTESTATION_ROOT_2).unwrap();
        assert!(trusted_chain(std::slice::from_ref(&apple), &[APPLE_WEBAUTHN_ROOT_CA]).is_ok());
        assert!(trusted_chain(
            std::slice::from_ref(&google),
            &[GOOGLE_HARDWARE_ATTESTATION_ROOT_2]
        )
        .is_ok());
        assert!(trusted_chain(&[apple], &[GOOGLE_HARDWARE_ATTESTATION_ROOT_2]).is_err());
        assert!(trusted_chain(&[google], &[APPLE_WEBAUTHN_ROOT_CA]).is_err());
        let key = PKey::from_rsa(Rsa::generate(2048).unwrap()).unwrap();
        let certificate = certificate(&key, false);
        for roots in [
            &[APPLE_WEBAUTHN_ROOT_CA][..],
            &[GOOGLE_HARDWARE_ATTESTATION_ROOT_2][..],
            &[GLOBALSIGN_ROOT_CA][..],
        ] {
            assert!(trusted_chain(std::slice::from_ref(&certificate), roots).is_err());
        }
    }
    #[test]
    fn tpm_all_rsa_algorithms_bind_public_area_cert_info_and_profile() {
        fn blob(value: &[u8]) -> Vec<u8> {
            let mut b = (value.len() as u16).to_be_bytes().to_vec();
            b.extend_from_slice(value);
            b
        }
        let private = PKey::from_rsa(Rsa::generate(2048).unwrap()).unwrap();
        let public = PKey::public_key_from_der(&private.public_key_to_der().unwrap()).unwrap();
        let certificate = certificate(&private, true);
        let mut area = vec![
            0, 1, 0, 0xb, 0, 0, 0, 0, 0, 0, 0, 0x10, 0, 0x10, 8, 0, 0, 0, 0, 0,
        ];
        area.extend_from_slice(&blob(&private.rsa().unwrap().n().to_vec()));
        let raw = b"authenticator data";
        let client = b"client data JSON";
        for alg in [-257, -258, -259, -37, -38, -39] {
            let hash = digest_algorithm(alg).unwrap();
            let mut signed = raw.to_vec();
            signed.extend_from_slice(&Sha256::digest(client));
            let mut info = vec![0xff, 0x54, 0x43, 0x47, 0x80, 0x17, 0, 0];
            info.extend_from_slice(&blob(openssl::hash::hash(hash, &signed).unwrap().as_ref()));
            info.extend_from_slice(&[0; 25]);
            let mut name = vec![0, 0xb];
            name.extend_from_slice(&Sha256::digest(&area));
            info.extend_from_slice(&blob(&name));
            info.extend_from_slice(&[0, 0]);
            let mut signer = Signer::new(hash, &private).unwrap();
            if matches!(alg, -39..=-37) {
                signer.set_rsa_padding(Padding::PKCS1_PSS).unwrap();
                signer.set_rsa_mgf1_md(hash).unwrap();
                signer
                    .set_rsa_pss_saltlen(RsaPssSaltlen::MAXIMUM_LENGTH)
                    .unwrap();
            }
            let signature = signer.sign_oneshot_to_vec(&info).unwrap();
            let mut stmt = Cbor::Map(BTreeMap::from([
                (Cbor::Text("ver".into()), Cbor::Text("2.0".into())),
                (Cbor::Text("alg".into()), Cbor::Integer(alg as i128)),
                (Cbor::Text("pubArea".into()), Cbor::Bytes(area.clone())),
                (Cbor::Text("certInfo".into()), Cbor::Bytes(info)),
                (Cbor::Text("sig".into()), Cbor::Bytes(signature)),
                (
                    Cbor::Text("x5c".into()),
                    Cbor::Array(vec![Cbor::Bytes(certificate.to_der().unwrap())]),
                ),
            ]));
            assert!(
                tpm(&stmt, raw, client, &public).is_ok(),
                "TPM algorithm {alg}"
            );
            assert!(tpm(&stmt, raw, b"tampered client data", &public).is_err());
            let Cbor::Map(ref mut map) = stmt else {
                unreachable!()
            };
            let mut tampered = area.clone();
            *tampered.last_mut().unwrap() ^= 1;
            map.insert(Cbor::Text("pubArea".into()), Cbor::Bytes(tampered));
            assert!(tpm(&stmt, raw, client, &public).is_err());
        }
        assert!(
            check_signature(&public, -7, b"signature", b"data").is_err(),
            "RSA certificate must not masquerade as ES256"
        );
    }
    #[test]
    fn malformed_exotic_attestations_fail_closed() {
        let private = PKey::generate_ed25519().unwrap();
        let cose = Cbor::Map(BTreeMap::from([
            (Cbor::Integer(1), Cbor::Integer(1)),
            (Cbor::Integer(3), Cbor::Integer(-8)),
            (Cbor::Integer(-1), Cbor::Integer(6)),
            (
                Cbor::Integer(-2),
                Cbor::Bytes(private.raw_public_key().unwrap()),
            ),
        ]));
        let cose = serde_cbor_2::to_vec(&cose).unwrap();
        let s = Settings::default();
        let challenge = [4; 32];
        let id = b"credential";
        let client = json!({"type":"webauthn.create","challenge":URL_SAFE_NO_PAD.encode(challenge),"origin":s.origin});
        let mut raw = Sha256::digest(s.rp_id.as_bytes()).to_vec();
        raw.push(0x45);
        raw.extend_from_slice(&[0; 20]);
        raw.extend_from_slice(&(id.len() as u16).to_be_bytes());
        raw.extend_from_slice(id);
        raw.extend_from_slice(&cose);
        for format in [
            "apple",
            "android-key",
            "android-safetynet",
            "tpm",
            "fido-u2f",
            "unknown",
        ] {
            let att = BTreeMap::from([
                (Cbor::Text("fmt".into()), Cbor::Text(format.into())),
                (Cbor::Text("authData".into()), Cbor::Bytes(raw.clone())),
                (Cbor::Text("attStmt".into()), Cbor::Map(BTreeMap::new())),
            ]);
            let c = json!({"type":"public-key","id":URL_SAFE_NO_PAD.encode(id),"rawId":URL_SAFE_NO_PAD.encode(id),"response":{"clientDataJSON":URL_SAFE_NO_PAD.encode(serde_json::to_vec(&client).unwrap()),"attestationObject":URL_SAFE_NO_PAD.encode(serde_cbor_2::to_vec(&att).unwrap())}});
            assert!(registration(&c, &challenge, &s).is_err(), "format {format}");
        }
    }
}

// Public attestation trust anchors retained byte-for-byte from py_webauthn
// 2.8.0's helpers/known_root_certs.py (the version pinned in legacy uv.lock).
// Android: https://developer.android.com/training/articles/security-key-attestation#root_certificate
// Apple: https://www.apple.com/certificateauthority/Apple_WebAuthn_Root_CA.pem
// SafetyNet: GlobalSign's root CA, as pinned by that verifier. No system trust
// store, downloaded roots, or development bypass is used for these formats.
const GOOGLE_HARDWARE_ATTESTATION_ROOT_2: &[u8] = br#"-----BEGIN CERTIFICATE-----
MIIFHDCCAwSgAwIBAgIJANUP8luj8tazMA0GCSqGSIb3DQEBCwUAMBsxGTAXBgNV
BAUTEGY5MjAwOWU4NTNiNmIwNDUwHhcNMTkxMTIyMjAzNzU4WhcNMzQxMTE4MjAz
NzU4WjAbMRkwFwYDVQQFExBmOTIwMDllODUzYjZiMDQ1MIICIjANBgkqhkiG9w0B
AQEFAAOCAg8AMIICCgKCAgEAr7bHgiuxpwHsK7Qui8xUFmOr75gvMsd/dTEDDJdS
Sxtf6An7xyqpRR90PL2abxM1dEqlXnf2tqw1Ne4Xwl5jlRfdnJLmN0pTy/4lj4/7
tv0Sk3iiKkypnEUtR6WfMgH0QZfKHM1+di+y9TFRtv6y//0rb+T+W8a9nsNL/ggj
nar86461qO0rOs2cXjp3kOG1FEJ5MVmFmBGtnrKpa73XpXyTqRxB/M0n1n/W9nGq
C4FSYa04T6N5RIZGBN2z2MT5IKGbFlbC8UrW0DxW7AYImQQcHtGl/m00QLVWutHQ
oVJYnFPlXTcHYvASLu+RhhsbDmxMgJJ0mcDpvsC4PjvB+TxywElgS70vE0XmLD+O
JtvsBslHZvPBKCOdT0MS+tgSOIfga+z1Z1g7+DVagf7quvmag8jfPioyKvxnK/Eg
sTUVi2ghzq8wm27ud/mIM7AY2qEORR8Go3TVB4HzWQgpZrt3i5MIlCaY504LzSRi
igHCzAPlHws+W0rB5N+er5/2pJKnfBSDiCiFAVtCLOZ7gLiMm0jhO2B6tUXHI/+M
RPjy02i59lINMRRev56GKtcd9qO/0kUJWdZTdA2XoS82ixPvZtXQpUpuL12ab+9E
aDK8Z4RHJYYfCT3Q5vNAXaiWQ+8PTWm2QgBR/bkwSWc+NpUFgNPN9PvQi8WEg5Um
AGMCAwEAAaNjMGEwHQYDVR0OBBYEFDZh4QB8iAUJUYtEbEf/GkzJ6k8SMB8GA1Ud
IwQYMBaAFDZh4QB8iAUJUYtEbEf/GkzJ6k8SMA8GA1UdEwEB/wQFMAMBAf8wDgYD
VR0PAQH/BAQDAgIEMA0GCSqGSIb3DQEBCwUAA4ICAQBOMaBc8oumXb2voc7XCWnu
XKhBBK3e2KMGz39t7lA3XXRe2ZLLAkLM5y3J7tURkf5a1SutfdOyXAmeE6SRo83U
h6WszodmMkxK5GM4JGrnt4pBisu5igXEydaW7qq2CdC6DOGjG+mEkN8/TA6p3cno
L/sPyz6evdjLlSeJ8rFBH6xWyIZCbrcpYEJzXaUOEaxxXxgYz5/cTiVKN2M1G2ok
QBUIYSY6bjEL4aUN5cfo7ogP3UvliEo3Eo0YgwuzR2v0KR6C1cZqZJSTnghIC/vA
D32KdNQ+c3N+vl2OTsUVMC1GiWkngNx1OO1+kXW+YTnnTUOtOIswUP/Vqd5SYgAI
mMAfY8U9/iIgkQj6T2W6FsScy94IN9fFhE1UtzmLoBIuUFsVXJMTz+Jucth+IqoW
Fua9v1R93/k98p41pjtFX+H8DslVgfP097vju4KDlqN64xV1grw3ZLl4CiOe/A91
oeLm2UHOq6wn3esB4r2EIQKb6jTVGu5sYCcdWpXr0AUVqcABPdgL+H7qJguBw09o
jm6xNIrw2OocrDKsudk/okr/AwqEyPKw9WnMlQgLIKw1rODG2NvU9oR3GVGdMkUB
ZutL8VuFkERQGt6vQ2OCw0sV47VMkuYbacK/xyZFiRcrPJPb41zgbQj9XAEyLKCH
ex0SdDrx+tWUDqG8At2JHA==
-----END CERTIFICATE-----
"#;
const GOOGLE_HARDWARE_ATTESTATION_ROOT_3: &[u8] = br#"-----BEGIN CERTIFICATE-----
MIIFHDCCAwSgAwIBAgIJAMNrfES5rhgxMA0GCSqGSIb3DQEBCwUAMBsxGTAXBgNV
BAUTEGY5MjAwOWU4NTNiNmIwNDUwHhcNMjExMTE3MjMxMDQyWhcNMzYxMTEzMjMx
MDQyWjAbMRkwFwYDVQQFExBmOTIwMDllODUzYjZiMDQ1MIICIjANBgkqhkiG9w0B
AQEFAAOCAg8AMIICCgKCAgEAr7bHgiuxpwHsK7Qui8xUFmOr75gvMsd/dTEDDJdS
Sxtf6An7xyqpRR90PL2abxM1dEqlXnf2tqw1Ne4Xwl5jlRfdnJLmN0pTy/4lj4/7
tv0Sk3iiKkypnEUtR6WfMgH0QZfKHM1+di+y9TFRtv6y//0rb+T+W8a9nsNL/ggj
nar86461qO0rOs2cXjp3kOG1FEJ5MVmFmBGtnrKpa73XpXyTqRxB/M0n1n/W9nGq
C4FSYa04T6N5RIZGBN2z2MT5IKGbFlbC8UrW0DxW7AYImQQcHtGl/m00QLVWutHQ
oVJYnFPlXTcHYvASLu+RhhsbDmxMgJJ0mcDpvsC4PjvB+TxywElgS70vE0XmLD+O
JtvsBslHZvPBKCOdT0MS+tgSOIfga+z1Z1g7+DVagf7quvmag8jfPioyKvxnK/Eg
sTUVi2ghzq8wm27ud/mIM7AY2qEORR8Go3TVB4HzWQgpZrt3i5MIlCaY504LzSRi
igHCzAPlHws+W0rB5N+er5/2pJKnfBSDiCiFAVtCLOZ7gLiMm0jhO2B6tUXHI/+M
RPjy02i59lINMRRev56GKtcd9qO/0kUJWdZTdA2XoS82ixPvZtXQpUpuL12ab+9E
aDK8Z4RHJYYfCT3Q5vNAXaiWQ+8PTWm2QgBR/bkwSWc+NpUFgNPN9PvQi8WEg5Um
AGMCAwEAAaNjMGEwHQYDVR0OBBYEFDZh4QB8iAUJUYtEbEf/GkzJ6k8SMB8GA1Ud
IwQYMBaAFDZh4QB8iAUJUYtEbEf/GkzJ6k8SMA8GA1UdEwEB/wQFMAMBAf8wDgYD
VR0PAQH/BAQDAgIEMA0GCSqGSIb3DQEBCwUAA4ICAQBTNNZe5cuf8oiq+jV0itTG
zWVhSTjOBEk2FQvh11J3o3lna0o7rd8RFHnN00q4hi6TapFhh4qaw/iG6Xg+xOan
63niLWIC5GOPFgPeYXM9+nBb3zZzC8ABypYuCusWCmt6Tn3+Pjbz3MTVhRGXuT/T
QH4KGFY4PhvzAyXwdjTOCXID+aHud4RLcSySr0Fq/L+R8TWalvM1wJJPhyRjqRCJ
erGtfBagiALzvhnmY7U1qFcS0NCnKjoO7oFedKdWlZz0YAfu3aGCJd4KHT0MsGiL
Zez9WP81xYSrKMNEsDK+zK5fVzw6jA7cxmpXcARTnmAuGUeI7VVDhDzKeVOctf3a
0qQLwC+d0+xrETZ4r2fRGNw2YEs2W8Qj6oDcfPvq9JySe7pJ6wcHnl5EZ0lwc4xH
7Y4Dx9RA1JlfooLMw3tOdJZH0enxPXaydfAD3YifeZpFaUzicHeLzVJLt9dvGB0b
HQLE4+EqKFgOZv2EoP686DQqbVS1u+9k0p2xbMA105TBIk7npraa8VM0fnrRKi7w
lZKwdH+aNAyhbXRW9xsnODJ+g8eF452zvbiKKngEKirK5LGieoXBX7tZ9D1GNBH2
Ob3bKOwwIWdEFle/YF/h6zWgdeoaNGDqVBrLr2+0DtWoiB1aDEjLWl9FmyIUyUm7
mD/vFDkzF+wm7cyWpQpCVQ==
-----END CERTIFICATE-----
"#;
const GOOGLE_HARDWARE_ATTESTATION_ROOT_4: &[u8] = br#"-----BEGIN CERTIFICATE-----
MIIFHDCCAwSgAwIBAgIJAPHBcqaZ6vUdMA0GCSqGSIb3DQEBCwUAMBsxGTAXBgNV
BAUTEGY5MjAwOWU4NTNiNmIwNDUwHhcNMjIwMzIwMTgwNzQ4WhcNNDIwMzE1MTgw
NzQ4WjAbMRkwFwYDVQQFExBmOTIwMDllODUzYjZiMDQ1MIICIjANBgkqhkiG9w0B
AQEFAAOCAg8AMIICCgKCAgEAr7bHgiuxpwHsK7Qui8xUFmOr75gvMsd/dTEDDJdS
Sxtf6An7xyqpRR90PL2abxM1dEqlXnf2tqw1Ne4Xwl5jlRfdnJLmN0pTy/4lj4/7
tv0Sk3iiKkypnEUtR6WfMgH0QZfKHM1+di+y9TFRtv6y//0rb+T+W8a9nsNL/ggj
nar86461qO0rOs2cXjp3kOG1FEJ5MVmFmBGtnrKpa73XpXyTqRxB/M0n1n/W9nGq
C4FSYa04T6N5RIZGBN2z2MT5IKGbFlbC8UrW0DxW7AYImQQcHtGl/m00QLVWutHQ
oVJYnFPlXTcHYvASLu+RhhsbDmxMgJJ0mcDpvsC4PjvB+TxywElgS70vE0XmLD+O
JtvsBslHZvPBKCOdT0MS+tgSOIfga+z1Z1g7+DVagf7quvmag8jfPioyKvxnK/Eg
sTUVi2ghzq8wm27ud/mIM7AY2qEORR8Go3TVB4HzWQgpZrt3i5MIlCaY504LzSRi
igHCzAPlHws+W0rB5N+er5/2pJKnfBSDiCiFAVtCLOZ7gLiMm0jhO2B6tUXHI/+M
RPjy02i59lINMRRev56GKtcd9qO/0kUJWdZTdA2XoS82ixPvZtXQpUpuL12ab+9E
aDK8Z4RHJYYfCT3Q5vNAXaiWQ+8PTWm2QgBR/bkwSWc+NpUFgNPN9PvQi8WEg5Um
AGMCAwEAAaNjMGEwHQYDVR0OBBYEFDZh4QB8iAUJUYtEbEf/GkzJ6k8SMB8GA1Ud
IwQYMBaAFDZh4QB8iAUJUYtEbEf/GkzJ6k8SMA8GA1UdEwEB/wQFMAMBAf8wDgYD
VR0PAQH/BAQDAgIEMA0GCSqGSIb3DQEBCwUAA4ICAQB8cMqTllHc8U+qCrOlg3H7
174lmaCsbo/bJ0C17JEgMLb4kvrqsXZs01U3mB/qABg/1t5Pd5AORHARs1hhqGIC
W/nKMav574f9rZN4PC2ZlufGXb7sIdJpGiO9ctRhiLuYuly10JccUZGEHpHSYM2G
tkgYbZba6lsCPYAAP83cyDV+1aOkTf1RCp/lM0PKvmxYN10RYsK631jrleGdcdkx
oSK//mSQbgcWnmAEZrzHoF1/0gso1HZgIn0YLzVhLSA/iXCX4QT2h3J5z3znluKG
1nv8NQdxei2DIIhASWfu804CA96cQKTTlaae2fweqXjdN1/v2nqOhngNyz1361mF
mr4XmaKH/ItTwOe72NI9ZcwS1lVaCvsIkTDCEXdm9rCNPAY10iTunIHFXRh+7KPz
lHGewCq/8TOohBRn0/NNfh7uRslOSZ/xKbN9tMBtw37Z8d2vvnXq/YWdsm1+JLVw
n6yYD/yacNJBlwpddla8eaVMjsF6nBnIgQOf9zKSe06nSTqvgwUHosgOECZJZ1Eu
zbH4yswbt02tKtKEFhx+v+OTge/06V+jGsqTWLsfrOCNLuA8H++z+pUENmpqnnHo
vaI47gC+TNpkgYGkkBT6B/m/U01BuOBBTzhIlMEZq9qkDWuM2cA5kW5V3FJUcfHn
w1IdYIg2Wxg7yHcQZemFQg==
-----END CERTIFICATE-----
"#;
const GOOGLE_HARDWARE_ATTESTATION_ROOT_5: &[u8] = br#"-----BEGIN CERTIFICATE-----
MIICIjCCAaigAwIBAgIRAISp0Cl7DrWK5/8OgN52BgUwCgYIKoZIzj0EAwMwUjEc
MBoGA1UEAwwTS2V5IEF0dGVzdGF0aW9uIENBMTEQMA4GA1UECwwHQW5kcm9pZDET
MBEGA1UECgwKR29vZ2xlIExMQzELMAkGA1UEBhMCVVMwHhcNMjUwNzE3MjIzMjE4
WhcNMzUwNzE1MjIzMjE4WjBSMRwwGgYDVQQDDBNLZXkgQXR0ZXN0YXRpb24gQ0Ex
MRAwDgYDVQQLDAdBbmRyb2lkMRMwEQYDVQQKDApHb29nbGUgTExDMQswCQYDVQQG
EwJVUzB2MBAGByqGSM49AgEGBSuBBAAiA2IABCPaI3FO3z5bBQo8cuiEas4HjqCt
G/mLFfRT0MsIssPBEEU5Cfbt6sH5yOAxqEi5QagpU1yX4HwnGb7OtBYpDTB57uH5
Eczm34A5FNijV3s0/f0UPl7zbJcTx6xwqMIRq6NCMEAwDwYDVR0TAQH/BAUwAwEB
/zAOBgNVHQ8BAf8EBAMCAQYwHQYDVR0OBBYEFFIyuyz7RkOb3NaBqQ5lZuA0QepA
MAoGCCqGSM49BAMDA2gAMGUCMETfjPO/HwqReR2CS7p0ZWoD/LHs6hDi422opifH
EUaYLxwGlT9SLdjkVpz0UUOR5wIxAIoGyxGKRHVTpqpGRFiJtQEOOTp/+s1GcxeY
uR2zh/80lQyu9vAFCj6E4AXc+osmRg==
-----END CERTIFICATE-----
"#;
const GLOBALSIGN_ROOT_CA: &[u8] = br#"-----BEGIN CERTIFICATE-----
MIIDdTCCAl2gAwIBAgILBAAAAAABFUtaw5QwDQYJKoZIhvcNAQEFBQAwVzELMAkG
A1UEBhMCQkUxGTAXBgNVBAoTEEdsb2JhbFNpZ24gbnYtc2ExEDAOBgNVBAsTB1Jv
b3QgQ0ExGzAZBgNVBAMTEkdsb2JhbFNpZ24gUm9vdCBDQTAeFw05ODA5MDExMjAw
MDBaFw0yODAxMjgxMjAwMDBaMFcxCzAJBgNVBAYTAkJFMRkwFwYDVQQKExBHbG9i
YWxTaWduIG52LXNhMRAwDgYDVQQLEwdSb290IENBMRswGQYDVQQDExJHbG9iYWxT
aWduIFJvb3QgQ0EwggEiMA0GCSqGSIb3DQEBAQUAA4IBDwAwggEKAoIBAQDaDuaZ
jc6j40+Kfvvxi4Mla+pIH/EqsLmVEQS98GPR4mdmzxzdzxtIK+6NiY6arymAZavp
xy0Sy6scTHAHoT0KMM0VjU/43dSMUBUc71DuxC73/OlS8pF94G3VNTCOXkNz8kHp
1Wrjsok6Vjk4bwY8iGlbKk3Fp1S4bInMm/k8yuX9ifUSPJJ4ltbcdG6TRGHRjcdG
snUOhugZitVtbNV4FpWi6cgKOOvyJBNPc1STE4U6G7weNLWLBYy5d4ux2x8gkasJ
U26Qzns3dLlwR5EiUWMWea6xrkEmCMgZK9FGqkjWZCrXgzT/LCrBbBlDSgeF59N8
9iFo7+ryUp9/k5DPAgMBAAGjQjBAMA4GA1UdDwEB/wQEAwIBBjAPBgNVHRMBAf8E
BTADAQH/MB0GA1UdDgQWBBRge2YaRQ2XyolQL30EzTSo//z9SzANBgkqhkiG9w0B
AQUFAAOCAQEA1nPnfE920I2/7LqivjTFKDK1fPxsnCwrvQmeU79rXqoRSLblCKOz
yj1hTdNGCbM+w6DjY1Ub8rrvrTnhQ7k4o+YviiY776BQVvnGCv04zcQLcFGUl5gE
38NflNUVyRRBnMRddWQVDf9VMOyGj/8N7yy5Y0b2qvzfvGn9LhJIZJrglfCm7ymP
AbEVtQwdpf5pLGkkeB6zpxxxYu7KyJesF12KwvhHhm4qxFYxldBniYUr+WymXUad
DKqC5JlR3XC321Y9YeRq4VzW9v493kHMB65jUr9TU/Qr6cf9tveCX4XSQRjbgbME
HMUfpIBvFSDJ3gyICh3WZlXi/EjJKSZp4A==
-----END CERTIFICATE-----
"#;
const APPLE_WEBAUTHN_ROOT_CA: &[u8] = br#"-----BEGIN CERTIFICATE-----
MIICEjCCAZmgAwIBAgIQaB0BbHo84wIlpQGUKEdXcTAKBggqhkjOPQQDAzBLMR8w
HQYDVQQDDBZBcHBsZSBXZWJBdXRobiBSb290IENBMRMwEQYDVQQKDApBcHBsZSBJ
bmMuMRMwEQYDVQQIDApDYWxpZm9ybmlhMB4XDTIwMDMxODE4MjEzMloXDTQ1MDMx
NTAwMDAwMFowSzEfMB0GA1UEAwwWQXBwbGUgV2ViQXV0aG4gUm9vdCBDQTETMBEG
A1UECgwKQXBwbGUgSW5jLjETMBEGA1UECAwKQ2FsaWZvcm5pYTB2MBAGByqGSM49
AgEGBSuBBAAiA2IABCJCQ2pTVhzjl4Wo6IhHtMSAzO2cv+H9DQKev3//fG59G11k
xu9eI0/7o6V5uShBpe1u6l6mS19S1FEh6yGljnZAJ+2GNP1mi/YK2kSXIuTHjxA/
pcoRf7XkOtO4o1qlcaNCMEAwDwYDVR0TAQH/BAUwAwEB/zAdBgNVHQ4EFgQUJtdk
2cV4wlpn0afeaxLQG2PxxtcwDgYDVR0PAQH/BAQDAgEGMAoGCCqGSM49BAMDA2cA
MGQCMFrZ+9DsJ1PW9hfNdBywZDsWDbWFp28it1d/5w2RPkRX3Bbn/UbDTNLx7Jr3
jAGGiQIwHFj+dJZYUJR786osByBelJYsVZd2GbHQu209b5RCmGQ21gpSAk9QZW4B
1bWeT0vT
-----END CERTIFICATE-----
"#;

const RECOVERY_ASSERTION: &str = "password-reset-passkey";

pub(crate) async fn reset_options(s: &AppState, account: &Account) -> Result<Value> {
    let keys: Vec<Passkey> = sqlx::query_as(
        "SELECT * FROM passkeys WHERE account_id=$1 AND verified AND wrapper IS NOT NULL",
    )
    .bind(&account.id)
    .fetch_all(&s.pool)
    .await?;
    if keys.is_empty() {
        return Err(ApiError::new(409, "no_recovery_passkey"));
    }
    auth_options_for_keys(s, account, &keys, RECOVERY_ASSERTION).await
}

pub(crate) async fn reset_assertion(
    conn: &mut PgConnection,
    body: &Value,
    settings: &Settings,
) -> Result<(Account, String, Value)> {
    let (key, account) = authenticate(conn, body, RECOVERY_ASSERTION, settings).await?;
    let wrapper = key
        .wrapper
        .filter(Value::is_object)
        .filter(|_| key.verified)
        .ok_or_else(fail)?;
    Ok((account, key.id, wrapper))
}

/// Re-authentication with an existing passkey (account deletion): options for the account's
/// verified passkey, or `None` when it has none.
pub(crate) async fn reauth_options(
    s: &AppState,
    a: &Account,
    purpose: &str,
) -> Result<Option<Value>> {
    let key: Option<Passkey> =
        sqlx::query_as("SELECT * FROM passkeys WHERE account_id=$1 AND verified LIMIT 1")
            .bind(&a.id)
            .fetch_optional(&s.pool)
            .await?;
    match key {
        Some(key) => Ok(Some(auth_options(s, a, &key, purpose).await?)),
        None => Ok(None),
    }
}
/// Verify a re-authentication assertion; returns the passkey's account id.
pub(crate) async fn reauth_finish(
    conn: &mut PgConnection,
    d: &Value,
    purpose: &str,
    settings: &Settings,
) -> Result<String> {
    let (_, a) = authenticate(conn, d, purpose, settings).await?;
    Ok(a.id)
}
