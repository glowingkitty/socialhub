use crate::{
    error::{ApiError, Result},
    state::{Account, AppState},
};
use axum::http::HeaderMap;
use base64::{
    engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD},
    Engine,
};
use rand::RngCore;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
static IDENTIFIER_KEY: std::sync::RwLock<Option<Vec<u8>>> = std::sync::RwLock::new(None);
/// Development key (only accepted with `development = true`, see `Settings::validate`).
const DEVELOPMENT_IDENTIFIER_KEY: &[u8] = b"socialhub development-only identifier key v1";
pub fn set_identifier_key(key: Option<&str>) {
    let key = key.map(|k| k.as_bytes().to_vec());
    *IDENTIFIER_KEY.write().unwrap_or_else(|e| e.into_inner()) = key;
}
/// Keyed hash of an identifier (email, IP address, account id): HMAC-SHA256 with the server's
/// identifier key, separated by `purpose`. Unlike a plain hash, a database copy alone cannot be
/// matched against a list of known emails or ids.
pub fn keyed(purpose: &str, value: &str) -> String {
    use openssl::{hash::MessageDigest, pkey::PKey, sign::Signer};
    let guard = IDENTIFIER_KEY.read().unwrap_or_else(|e| e.into_inner());
    let key = guard.as_deref().unwrap_or(DEVELOPMENT_IDENTIFIER_KEY);
    let pkey = PKey::hmac(key).expect("HMAC key");
    let mut signer = Signer::new(MessageDigest::sha256(), &pkey).expect("HMAC signer");
    signer.update(purpose.as_bytes()).expect("HMAC");
    signer.update(&[0]).expect("HMAC");
    signer.update(value.as_bytes()).expect("HMAC");
    hex::encode(signer.sign_to_vec().expect("HMAC"))
}
/// Keyed pseudonym of a follower's account id (`follow_edges.owner_key`).
pub fn follower_key(account_id: &str) -> String {
    keyed("follower", account_id)
}
/// Keyed hash of a normalised email address.
pub fn email_key(email: &str) -> String {
    keyed("email", &email.trim().to_lowercase())
}
pub fn uid() -> String {
    uuid::Uuid::new_v4().to_string()
}
pub fn canonical(v: &Value) -> Vec<u8> {
    socialhub_crypto::canonical(v)
        .unwrap_or_else(|_| serde_json::to_vec(v).expect("JSON value serialization"))
}
pub fn digest(v: &Value) -> String {
    hash(&canonical(v))
}
pub fn hash(v: &[u8]) -> String {
    hex::encode(Sha256::digest(v))
}
pub fn random_token() -> String {
    let mut b = [0u8; 32];
    rand::thread_rng().fill_bytes(&mut b);
    URL_SAFE_NO_PAD.encode(b)
}
pub fn binary(v: &Value, expected: Option<usize>) -> Result<Vec<u8>> {
    let b = v
        .as_str()
        .and_then(|s| STANDARD.decode(s).ok())
        .ok_or_else(|| ApiError::invalid("invalid_encoded_value"))?;
    if expected.is_some_and(|e| e != b.len()) {
        return Err(ApiError::invalid("invalid_encoded_value"));
    }
    Ok(b)
}
pub fn verify(key: &str, message: &Value, signature: &str) -> Result<()> {
    binary(&json!(key), Some(32))?;
    binary(&json!(signature), Some(64))?;
    socialhub_crypto::request(
        &json!({"op":"verify","public_key":key,"message":message,"signature":signature}),
    )
    .map_err(|_| ApiError::new(403, "invalid_signature"))?;
    Ok(())
}
pub fn opaque_id(v: &str) -> Result<&str> {
    match uuid::Uuid::parse_str(v) {
        Ok(id) if id.get_version_num() == 4 && id.to_string() == v => Ok(v),
        _ => Err(ApiError::invalid("invalid_opaque_id")),
    }
}
pub fn envelope(v: &Value, hpke: bool) -> Result<()> {
    // A hybrid post-quantum grant (v2: HPKE with X-Wing, docs/reports/post-quantum.md).
    if hpke && v.is_object() && v["v"] == 2 {
        if !exact(v, &["v", "kem", "enc", "ciphertext"])
            || v["kem"] != socialhub_crypto::pq::GRANT_KEM
            || canonical(v).len() > 512_000
        {
            return Err(ApiError::invalid("invalid_envelope"));
        }
        binary(&v["enc"], Some(socialhub_crypto::pq::XWING_ENC))?;
        if binary(&v["ciphertext"], None)?.len() < 16 {
            return Err(ApiError::invalid("invalid_ciphertext"));
        }
        return Ok(());
    }
    if !v.is_object() || v["v"] != 1 {
        return Err(ApiError::invalid("unsupported_envelope"));
    }
    let field = if hpke { "enc" } else { "nonce" };
    if !exact(v, &["v", field, "ciphertext"]) || canonical(v).len() > 512_000 {
        return Err(ApiError::invalid("invalid_envelope"));
    }
    binary(&v[field], Some(if hpke { 32 } else { 24 }))?;
    if binary(&v["ciphertext"], None)?.len() < 16 {
        return Err(ApiError::invalid("invalid_ciphertext"));
    }
    Ok(())
}
/// A grant sealed under an audience link key (v3): `{v: 3, link, nonce (24), ciphertext}`; the
/// ciphertext is a 32-byte key plus the 16-byte tag (XChaCha20-Poly1305).
pub fn link_grant(v: &Value) -> Result<&str> {
    if !exact(v, &["v", "link", "nonce", "ciphertext"]) || v["v"] != 3 {
        return Err(ApiError::invalid("invalid_envelope"));
    }
    let link = v["link"]
        .as_str()
        .ok_or_else(|| ApiError::invalid("invalid_envelope"))?;
    opaque_id(link)?;
    binary(&v["nonce"], Some(24))?;
    binary(&v["ciphertext"], Some(48))?;
    Ok(link)
}
pub fn exact(v: &Value, keys: &[&str]) -> bool {
    v.as_object()
        .is_some_and(|o| o.len() == keys.len() && keys.iter().all(|k| o.contains_key(*k)))
}
pub fn string<'a>(v: &'a Value, k: &str) -> Result<&'a str> {
    v[k].as_str()
        .ok_or_else(|| ApiError::invalid("invalid_request"))
}
/// The salt the login proof uses: from the password wrap, or from the login-only record of an
/// account without one (PA-14).
pub fn password_salt(bundle: &Value) -> &Value {
    if bundle["master_wrapper"].is_object() {
        &bundle["master_wrapper"]["salt"]
    } else {
        &bundle["password_login"]["salt"]
    }
}
/// The account keeps no password-derived wrap (privacy stage e, PA-14).
pub fn password_wrap_retired(bundle: &Value) -> bool {
    bundle["password_login"].is_object() && bundle["master_wrapper"].is_null()
}
/// Privacy stage e (PA-14) rules for a bundle update `(old, new)`: an account without a
/// password wrap never gets one back; the upgrade starts only with `privacy_e_on`, keeps the
/// login proof (same salt, or a new proof sent with it), and needs a confirmed recovery key.
pub async fn check_recovery_upgrade(
    s: &AppState,
    conn: &mut sqlx::PgConnection,
    account_id: &str,
    (old, new): (&Value, &Value),
    new_pending: bool,
    new_verifier: bool,
) -> Result<()> {
    if password_wrap_retired(old) {
        if !new["master_wrapper"].is_null() {
            return Err(ApiError::new(409, "password_wrap_retired"));
        }
        if new["password_login"].is_null() {
            return Err(ApiError::invalid("password_login_required"));
        }
        return Ok(());
    }
    let upgrade = new["password_login"].is_object();
    if !upgrade && !new_pending {
        return Ok(());
    }
    if !s.settings.privacy_e_on {
        return Err(ApiError::new(409, "privacy_e_off"));
    }
    if upgrade {
        if new["recovery_wrapper"].is_null() {
            return Err(ApiError::new(409, "recovery_key_required"));
        }
        if !new_verifier {
            if new["password_login"]["salt"] != old["master_wrapper"]["salt"] {
                return Err(ApiError::invalid("password_login_mismatch"));
            }
            let stored: bool = sqlx::query_scalar(
                "SELECT password_verifier IS NOT NULL FROM accounts WHERE id=$1",
            )
            .bind(account_id)
            .fetch_one(&mut *conn)
            .await?;
            if !stored {
                return Err(ApiError::new(409, "password_verifier_required"));
            }
        }
    }
    Ok(())
}
pub fn validate_bundle(v: &Value, expected: Option<&str>) -> Result<()> {
    let allowed = [
        "v",
        "account_id",
        "auth_public_key",
        "signing_public_key",
        "receiving_public_key",
        "master_wrapper",
        "encrypted_vault",
        "prf_wrappers",
        "recovery_wrapper",
        "pq",
        // Privacy stage e (PA-14): the password's login-only record and a recovery key that
        // waits for its confirmation.
        "password_login",
        "recovery_pending",
    ];
    if v["v"] != 1
        || !v
            .as_object()
            .is_some_and(|o| o.keys().all(|k| allowed.contains(&k.as_str())))
    {
        return Err(ApiError::invalid("invalid_bundle"));
    }
    let id = v["account_id"]
        .as_str()
        .ok_or_else(|| ApiError::invalid("invalid_opaque_id"))?;
    opaque_id(id)?;
    if expected.is_some_and(|e| e != id) {
        return Err(ApiError::invalid("wrong_account"));
    }
    for key in [
        "auth_public_key",
        "signing_public_key",
        "receiving_public_key",
    ] {
        binary(&v[key], Some(32))?;
    }
    // A PQ identity must be bound to this account and these classical keys by valid Ed25519
    // and ML-DSA-65 signatures (docs/reports/post-quantum.md).
    if !v["pq"].is_null() {
        socialhub_crypto::pq::verify_identity(&v["account_id"], v, &v["pq"])
            .map_err(|_| ApiError::invalid("invalid_pq_identity"))?;
    }
    envelope(&v["encrypted_vault"], false)?;
    let w = &v["master_wrapper"];
    if !w.is_null() {
        if !w.is_object() {
            return Err(ApiError::invalid("invalid_wrapper"));
        }
        if w["kind"] != "password"
            || w["v"] != 1
            || w["kdf"]
                != json!({"name":"argon2id","memory_kib":65536,"iterations":3,"parallelism":4})
        {
            return Err(ApiError::invalid("unsupported_kdf"));
        }
        binary(&w["salt"], Some(16))?;
        envelope(&w["envelope"], false)?;
    }
    // Optional user-held recovery key: a high-entropy key wraps the same master locally.
    let r = &v["recovery_wrapper"];
    if !r.is_null() {
        if !exact(r, &["v", "kind", "envelope"]) || r["v"] != 1 || r["kind"] != "recovery" {
            return Err(ApiError::invalid("invalid_wrapper"));
        }
        envelope(&r["envelope"], false)?;
    }
    // PA-14: without a password wrap only the salt and KDF for the login proof remain, never
    // both; a pending recovery key has the recovery wrapper's shape.
    let login = &v["password_login"];
    if !login.is_null() {
        if !w.is_null()
            || !exact(login, &["v", "kind", "salt", "kdf"])
            || login["v"] != 1
            || login["kind"] != "password_login"
            || login["kdf"]
                != json!({"name":"argon2id","memory_kib":65536,"iterations":3,"parallelism":4})
        {
            return Err(ApiError::invalid("invalid_wrapper"));
        }
        binary(&login["salt"], Some(16))?;
    }
    let pending = &v["recovery_pending"];
    if !pending.is_null() {
        if !exact(pending, &["v", "kind", "envelope"])
            || pending["v"] != 1
            || pending["kind"] != "recovery"
        {
            return Err(ApiError::invalid("invalid_wrapper"));
        }
        envelope(&pending["envelope"], false)?;
    }
    if w.is_null()
        && (login.is_null() || r.is_null())
        && v["prf_wrappers"].as_object().is_none_or(|o| o.is_empty())
        && v["prf_wrappers"].as_array().is_none_or(|a| a.is_empty())
    {
        return Err(ApiError::invalid("unlock_method_required"));
    }
    if canonical(v).len() > 512_000 {
        return Err(ApiError::new(413, "bundle_too_large"));
    }
    Ok(())
}
pub async fn current(s: &AppState, h: &HeaderMap) -> Result<Account> {
    let actor = current_device(s, h).await?;
    if actor.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    Ok(actor)
}
pub async fn current_device(s: &AppState, h: &HeaderMap) -> Result<Account> {
    let token = h
        .get("authorization")
        .and_then(|h| h.to_str().ok())
        .and_then(|h| h.strip_prefix("Bearer "))
        .filter(|t| t.len() <= 256)
        .ok_or_else(|| ApiError::new(401, "authentication_required"))?;
    let token_hash = hash(token.as_bytes());
    let found = sqlx::query_as::<_,Account>("SELECT a.* FROM accounts a JOIN login_sessions l ON l.account_id=a.id WHERE l.token_hash=$1 AND l.expires_at>now()").bind(&token_hash).fetch_optional(&s.pool).await?;
    match found {
        Some(a) => {
            // Guests are deleted after 90 days without their device connecting (F7); a write
            // at most once a day keeps this cheap.
            if a.device_origin {
                sqlx::query("UPDATE accounts SET last_seen_at=now() WHERE id=$1 AND last_seen_at < now() - interval '1 day'")
                    .bind(&a.id)
                    .execute(&s.pool)
                    .await?;
            }
            if !a.anonymous() {
                crate::account_security::touch(s, &token_hash).await?;
            }
            Ok(a)
        }
        // A session of a deleted identity: the device wipes itself (docs/specs/privacy.md).
        None if crate::privacy::revoked(&mut *s.pool.acquire().await?, &token_hash).await? => {
            Err(ApiError::new(410, "account_deleted"))
        }
        None => Err(ApiError::new(401, "authentication_required")),
    }
}
/// A session without a device record (guests). Accounts use `account_security::issue`.
pub async fn token_for(conn: &mut sqlx::PgConnection, account_id: &str) -> Result<String> {
    let token = random_token();
    sqlx::query("INSERT INTO login_sessions(token_hash,account_id,expires_at)VALUES($1,$2,now()+interval '1 day')").bind(hash(token.as_bytes())).bind(account_id).execute(conn).await?;
    Ok(token)
}
pub async fn rate(s: &AppState, key: &str, limit: i64) -> Result<()> {
    match rate_count(s, key).await {
        Some(n) if n > limit => Err(ApiError::new(429, "rate_limited")),
        _ => Ok(()),
    }
}

/// [`rate`] for signup and guest registration: while Dragonfly fails, the in-process fallback
/// counter (`limits::Fallback`) limits the same minute instead of letting everything through.
pub async fn rate_strict(s: &AppState, key: &str, limit: i64) -> Result<()> {
    match rate_count(s, key).await {
        Some(n) if n > limit => Err(ApiError::new(429, "rate_limited")),
        Some(_) => Ok(()),
        None => {
            let now = std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.as_secs())
                .unwrap_or(0);
            let window = now / 60;
            let keys = [(
                format!("socialhub:rate:{key}:{window}"),
                limit.clamp(0, u32::MAX as i64) as u32,
                (window + 1) * 60 - now,
            )];
            match s.local.fallback.count(&keys, now) {
                Some(retry) => Err(ApiError::new(429, "rate_limited").retry_after(retry)),
                None => Ok(()),
            }
        }
    }
}

/// The count of `key` in its one-minute window, or `None` when Dragonfly can't answer.
async fn rate_count(s: &AppState, key: &str) -> Option<i64> {
    use redis::AsyncCommands;
    // Rate acceleration is expendable; durable challenge and verification caps remain in PostgreSQL.
    let count = tokio::time::timeout(std::time::Duration::from_millis(600), async {
        let mut c = s.cache.get_multiplexed_async_connection().await?;
        let k = format!("socialhub:rate:{key}");
        let n: i64 = c.incr(&k, 1).await?;
        if n == 1 {
            let _: bool = c.expire(&k, 60).await?;
        }
        Ok::<i64, redis::RedisError>(n)
    })
    .await;
    match count {
        Ok(Ok(n)) => Some(n),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn signature_contract() {
        let key = socialhub_crypto::request(&json!({"op":"signing_keypair"})).unwrap();
        let message = json!({"v":1,"purpose":"login","nonce":"hello"});
        let signed = socialhub_crypto::request(
            &json!({"op":"sign","private_key":key["private_key"],"message":message}),
        )
        .unwrap();
        verify(
            key["public_key"].as_str().unwrap(),
            &message,
            signed["signature"].as_str().unwrap(),
        )
        .unwrap();
        assert_eq!(
            verify(
                key["public_key"].as_str().unwrap(),
                &json!({"v":2}),
                signed["signature"].as_str().unwrap()
            )
            .unwrap_err()
            .detail,
            "invalid_signature"
        );
    }
    #[test]
    fn envelope_and_uuid_contract() {
        let value =
            json!({"v":1,"nonce":STANDARD.encode([0u8;24]),"ciphertext":STANDARD.encode([0u8;16])});
        envelope(&value, false).unwrap();
        assert!(envelope(&value, true).is_err());
        // A real hybrid grant passes; a wrong KEM name, an X25519-sized `enc` or an extra field
        // don't, and v2 is never a symmetric envelope.
        let (_, public) = socialhub_crypto::pq::xwing_keypair().unwrap();
        let grant = socialhub_crypto::pq::grant_seal(&public, &[7u8; 32], b"ctx").unwrap();
        envelope(&grant, true).unwrap();
        assert!(envelope(&grant, false).is_err());
        let mut bad = grant.clone();
        bad["kem"] = json!("x25519");
        assert!(envelope(&bad, true).is_err());
        let mut bad = grant.clone();
        bad["enc"] = json!(STANDARD.encode([0u8; 32]));
        assert!(envelope(&bad, true).is_err());
        let mut bad = grant.clone();
        bad["extra"] = json!(1);
        assert!(envelope(&bad, true).is_err());
        let mut extra = value;
        extra["plaintext"] = json!("secret");
        assert_eq!(
            envelope(&extra, false).unwrap_err().detail,
            "invalid_envelope"
        );
        let id = uid();
        opaque_id(&id).unwrap();
        assert!(opaque_id(&id.to_uppercase()).is_err());
        assert!(opaque_id("00000000-0000-0000-0000-000000000000").is_err());
    }
    #[test]
    fn guards() {
        let mut s = crate::state::Settings::default();
        assert!(s.validate().is_err());
        s.development = true;
        s.validate().unwrap();
        s.allow_development_fixtures = true;
        s.development = false;
        assert!(s.validate().is_err());
        s.database_url = "sqlite://local.db".into();
        s.development = true;
        assert!(s.validate().is_err());
    }
}
