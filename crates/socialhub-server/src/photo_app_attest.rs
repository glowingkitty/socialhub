//! App Attest for a private photo check. Apple receives a hash of the registration nonce. This
//! server verifies the attestation chain and a separate assertion over the exact three digests.
use crate::{
    account_security::device_header,
    api::ApiJson,
    error::{ApiError, Result},
    limits::{self, Subject, Window},
    security::{current_device, opaque_id, random_token, uid},
    state::AppState,
};
use axum::{extract::State, http::HeaderMap, routing::post, Json, Router};
use base64::{engine::general_purpose::STANDARD, Engine};
use openssl::{
    bn::BigNumContext,
    ec::PointConversionForm,
    hash::MessageDigest,
    pkey::PKey,
    sign::Verifier,
    stack::Stack,
    x509::{store::X509StoreBuilder, X509StoreContext, X509},
};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use sqlx::PgConnection;
use x509_parser::prelude::{FromDer, X509Certificate};

const ROOT: &[u8] = include_bytes!("certificates/apple_app_attest_root.pem");
const APP: &str = "dev.socialhub.app";
const PRODUCTION: &[u8; 16] = b"appattest\0\0\0\0\0\0\0";
const MAC_ACL: &str =
    "MEAMAjExMDowCQwCb2uhAwEB/zAJDAJvYaEDAQH/MAsMBG9kZWyhAwEB/zAVDARvc2duoAYMBHJzZWMwBaYDAgEB";

fn invalid() -> ApiError {
    ApiError::invalid("invalid_app_attestation")
}

fn app_id(s: &AppState) -> Result<String> {
    let team = s
        .settings
        .apns_team_id
        .as_deref()
        .filter(|team| {
            team.len() == 10
                && team
                    .bytes()
                    .all(|b| b.is_ascii_uppercase() || b.is_ascii_digit())
        })
        .ok_or_else(|| ApiError::new(503, "image_check_unavailable"))?;
    Ok(format!("{team}.{APP}"))
}

fn b64(encoded: &str, max_bytes: usize) -> Result<Vec<u8>> {
    if encoded.len() > max_bytes.div_ceil(3) * 4 {
        return Err(invalid());
    }
    let bytes = STANDARD.decode(encoded).map_err(|_| invalid())?;
    if bytes.is_empty() || bytes.len() > max_bytes || STANDARD.encode(&bytes) != encoded {
        return Err(invalid());
    }
    Ok(bytes)
}

pub fn router() -> Router<AppState> {
    Router::new().route("/images/private-attestation-challenge", post(challenge))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ChallengeRequest {
    key_id: String,
}

async fn challenge(
    State(s): State<AppState>,
    headers: HeaderMap,
    ApiJson(input): ApiJson<ChallengeRequest>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &headers).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let _ = app_id(&s)?;
    let device = device_header(&headers).ok_or_else(invalid)?;
    if b64(&input.key_id, 32)?.len() != 32 {
        return Err(invalid());
    }
    limits::check_strict(
        &s,
        &[Subject {
            scope: "private_photo_app_attest",
            who: &a.id,
            window: &Window::new(Some(5), Some(20), Some(60)),
        }],
        "private_photo_app_attest_limited",
    )
    .await?;
    let registered: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM private_photo_attest_keys WHERE key_id=$1 AND account_id=$2 AND device_hash=$3)",
    ).bind(&input.key_id).bind(&a.id).bind(&device.secret_hash).fetch_one(&s.pool).await?;
    let (id, nonce) = (uid(), random_token());
    sqlx::query(
        "INSERT INTO private_photo_attest_challenges(id,account_id,device_hash,key_id,challenge,expires_at)
         VALUES($1,$2,$3,$4,$5,$6)",
    ).bind(&id).bind(&a.id).bind(&device.secret_hash).bind(&input.key_id).bind(&nonce)
        .bind(s.now() + chrono::Duration::minutes(5)).execute(&s.pool).await?;
    Ok(Json(
        json!({"id":id,"challenge":nonce,"register":!registered}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Evidence {
    challenge_id: String,
    key_id: String,
    attestation: Option<String>,
    assertion: String,
}

/// What an assertion vouches for: the on-device check of a private profile picture, a private
/// background or a group photo. The purpose is part of the signed client data, so proof made for one can
/// never register the other.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Purpose {
    Picture,
    Background,
    Group,
}

impl Purpose {
    fn label(self) -> &'static str {
        match self {
            Purpose::Picture => "socialhub-private-photo-v1",
            Purpose::Background => "socialhub-private-background-v1",
            Purpose::Group => "socialhub-group-photo-v1",
        }
    }
}

/// The client data an official app asserts: purpose, the one-time challenge and the SHA-256 of
/// every checked variant (smallest first), one per line. Apple's `clientDataHash` is its SHA-256.
pub fn client_data(purpose: Purpose, nonce: &str, digests: &[String]) -> String {
    format!("{}\n{nonce}\n{}", purpose.label(), digests.join("\n"))
}

/// Verify and consume the challenge while recording the check in the same transaction.
pub async fn verify(
    s: &AppState,
    c: &mut PgConnection,
    headers: &HeaderMap,
    account: &str,
    evidence: Evidence,
    purpose: Purpose,
    digests: &[String],
) -> Result<()> {
    opaque_id(&evidence.challenge_id)?;
    let device = device_header(headers).ok_or_else(invalid)?;
    let key_id = b64(&evidence.key_id, 32)?;
    let rp: [u8; 32] = Sha256::digest(app_id(s)?).into();
    let nonce: Option<String> = sqlx::query_scalar(
        "DELETE FROM private_photo_attest_challenges
         WHERE id=$1 AND account_id=$2 AND device_hash=$3 AND key_id=$4 AND expires_at>$5
         RETURNING challenge",
    )
    .bind(&evidence.challenge_id)
    .bind(account)
    .bind(&device.secret_hash)
    .bind(&evidence.key_id)
    .bind(s.now())
    .fetch_optional(&mut *c)
    .await?;
    let nonce = nonce.ok_or_else(invalid)?;
    let saved: Option<(Vec<u8>, i64)> = sqlx::query_as(
        "SELECT public_key,assertion_counter FROM private_photo_attest_keys
         WHERE key_id=$1 AND account_id=$2 AND device_hash=$3 FOR UPDATE",
    )
    .bind(&evidence.key_id)
    .bind(account)
    .bind(&device.secret_hash)
    .fetch_optional(&mut *c)
    .await?;
    let (key, previous) = if let Some(saved) = saved {
        saved
    } else {
        let client_hash = Sha256::digest(format!("socialhub-app-attest-enrol-v1\n{nonce}"));
        let object = b64(&evidence.attestation.ok_or_else(invalid)?, 8192)?;
        (verify_attestation(&object, &client_hash, &rp, &key_id)?, 0)
    };
    let client_hash = Sha256::digest(client_data(purpose, &nonce, digests));
    let assertion = b64(&evidence.assertion, 1024)?;
    let counter = verify_assertion(&assertion, &client_hash, &rp, &key, previous)?;
    let changed = sqlx::query(
        "INSERT INTO private_photo_attest_keys(key_id,account_id,device_hash,public_key,assertion_counter)
         VALUES($1,$2,$3,$4,$5)
         ON CONFLICT(key_id) DO UPDATE SET assertion_counter=excluded.assertion_counter
         WHERE private_photo_attest_keys.account_id=excluded.account_id
           AND private_photo_attest_keys.device_hash=excluded.device_hash
           AND private_photo_attest_keys.public_key=excluded.public_key
           AND private_photo_attest_keys.assertion_counter<excluded.assertion_counter",
    ).bind(&evidence.key_id).bind(account).bind(&device.secret_hash).bind(&key).bind(counter).execute(c).await?;
    if changed.rows_affected() != 1 {
        return Err(invalid());
    }
    Ok(())
}

type Cbor = serde_cbor_2::Value;

fn cbor_map(value: &Cbor) -> Result<&std::collections::BTreeMap<Cbor, Cbor>> {
    match value {
        Cbor::Map(map) => Ok(map),
        _ => Err(invalid()),
    }
}

fn cbor_field<'a>(value: &'a Cbor, field: &str) -> Result<&'a Cbor> {
    cbor_map(value)?
        .get(&Cbor::Text(field.into()))
        .ok_or_else(invalid)
}

fn cbor_bytes(value: &Cbor) -> Result<&[u8]> {
    match value {
        Cbor::Bytes(bytes) => Ok(bytes),
        _ => Err(invalid()),
    }
}

fn counter(auth: &[u8], rp: &[u8; 32]) -> Result<i64> {
    if auth.get(..32) != Some(rp) {
        return Err(invalid());
    }
    let bytes = auth
        .get(33..37)
        .and_then(|b| b.try_into().ok())
        .ok_or_else(invalid)?;
    Ok(i64::from(u32::from_be_bytes(bytes)))
}

fn nonce_for(auth: &[u8], client_hash: &[u8]) -> [u8; 32] {
    let mut sha = Sha256::new();
    sha.update(auth);
    sha.update(client_hash);
    sha.finalize().into()
}

fn verify_attestation(
    object: &[u8],
    client_hash: &[u8],
    rp: &[u8; 32],
    key_id: &[u8],
) -> Result<Vec<u8>> {
    let doc: Cbor = serde_cbor_2::from_slice(object).map_err(|_| invalid())?;
    if cbor_field(&doc, "fmt")? != &Cbor::Text("apple-appattest".into()) {
        return Err(invalid());
    }
    let auth = cbor_bytes(cbor_field(&doc, "authData")?)?;
    if counter(auth, rp)? != 0
        || auth.get(37..53) != Some(PRODUCTION)
        || auth.get(53..55) != Some(&[0, 32])
        || auth.get(55..87) != Some(key_id)
        || auth[32] & 0x40 == 0
    {
        return Err(invalid());
    }
    let Cbor::Array(chain) = cbor_field(cbor_field(&doc, "attStmt")?, "x5c")? else {
        return Err(invalid());
    };
    let [leaf, issuer] = chain.as_slice() else {
        return Err(invalid());
    };
    let leaf_der = cbor_bytes(leaf)?;
    let leaf = X509::from_der(leaf_der).map_err(|_| invalid())?;
    let mut chain = Stack::new().map_err(|_| invalid())?;
    chain
        .push(X509::from_der(cbor_bytes(issuer)?).map_err(|_| invalid())?)
        .map_err(|_| invalid())?;
    let mut store = X509StoreBuilder::new().map_err(|_| invalid())?;
    store
        .add_cert(X509::from_pem(ROOT).map_err(|_| invalid())?)
        .map_err(|_| invalid())?;
    let verified = X509StoreContext::new()
        .map_err(|_| invalid())?
        .init(&store.build(), &leaf, &chain, |ctx| ctx.verify_cert())
        .map_err(|_| invalid())?;
    if !verified {
        return Err(invalid());
    }
    let (tail, cert) = X509Certificate::from_der(leaf_der).map_err(|_| invalid())?;
    if !tail.is_empty() {
        return Err(invalid());
    }
    let mut bound_nonce = false;
    for extension in cert.extensions() {
        match extension.oid.to_id_string().as_str() {
            "1.2.840.113635.100.8.2" => {
                if bound_nonce
                    || extension
                        .value
                        .strip_prefix(&[0x30, 0x24, 0xa1, 0x22, 0x04, 0x20])
                        != Some(&nonce_for(auth, client_hash))
                {
                    return Err(invalid());
                }
                bound_nonce = true;
            }
            "1.2.840.113635.100.8.6" => {
                let expected = STANDARD.decode(MAC_ACL).map_err(|_| invalid())?;
                let len = expected.len() as u8;
                let tagged = [0x30, len + 4, 0xa1, len + 2, 0x04, len];
                let direct = [0x30, len + 2, 0x04, len];
                if extension
                    .value
                    .strip_prefix(&tagged)
                    .or_else(|| extension.value.strip_prefix(&direct))
                    != Some(expected.as_slice())
                {
                    return Err(invalid());
                }
            }
            _ => {}
        }
    }
    if !bound_nonce {
        return Err(invalid());
    }
    let key = leaf.public_key().map_err(|_| invalid())?;
    let ec = key.ec_key().map_err(|_| invalid())?;
    let mut context = BigNumContext::new().map_err(|_| invalid())?;
    let point = ec
        .public_key()
        .to_bytes(ec.group(), PointConversionForm::UNCOMPRESSED, &mut context)
        .map_err(|_| invalid())?;
    if ec.group().curve_name() != Some(openssl::nid::Nid::X9_62_PRIME256V1)
        || Sha256::digest(point).as_slice() != key_id
    {
        return Err(invalid());
    }
    key.public_key_to_der().map_err(|_| invalid())
}

fn verify_assertion(
    object: &[u8],
    client_hash: &[u8],
    rp: &[u8; 32],
    public: &[u8],
    previous: i64,
) -> Result<i64> {
    let assertion: Cbor = serde_cbor_2::from_slice(object).map_err(|_| invalid())?;
    let auth = cbor_bytes(cbor_field(&assertion, "authenticatorData")?)?;
    let signature = cbor_bytes(cbor_field(&assertion, "signature")?)?;
    let counter = counter(auth, rp)?;
    if counter <= previous {
        return Err(invalid());
    }
    let key = PKey::public_key_from_der(public).map_err(|_| invalid())?;
    // Apple: nonce = SHA-256(authenticatorData || clientDataHash), and the signature is an
    // ECDSA P-256/SHA-256 signature over that nonce, so the nonce is hashed once more here.
    let mut verifier = Verifier::new(MessageDigest::sha256(), &key).map_err(|_| invalid())?;
    verifier
        .update(&nonce_for(auth, client_hash))
        .map_err(|_| invalid())?;
    if !verifier.verify(signature).map_err(|_| invalid())? {
        return Err(invalid());
    }
    Ok(counter)
}

#[cfg(test)]
mod tests {
    use super::*;
    use openssl::{
        ec::{EcGroup, EcKey},
        nid::Nid,
        sign::Signer,
    };

    #[test]
    fn assertion_requires_app_identity_new_counter_and_exact_photo_digest() {
        let group = EcGroup::from_curve_name(Nid::X9_62_PRIME256V1).unwrap();
        let key = PKey::from_ec_key(EcKey::generate(&group).unwrap()).unwrap();
        let public = key.public_key_to_der().unwrap();
        let rp: [u8; 32] = Sha256::digest("TEAM123456.dev.socialhub.app").into();
        let hash = Sha256::digest("photo digest and challenge");
        let mut auth = rp.to_vec();
        auth.extend([0, 0, 0, 0, 2]);
        // As the Secure Enclave does: ECDSA-SHA256 over nonce = SHA-256(authData || hash).
        let mut signer = Signer::new(MessageDigest::sha256(), &key).unwrap();
        signer.update(&nonce_for(&auth, &hash)).unwrap();
        let signature = signer.sign_to_vec().unwrap();
        let encode = |auth: &[u8], signature: Vec<u8>| {
            serde_cbor_2::to_vec(&Cbor::Map(
                [
                    (
                        Cbor::Text("authenticatorData".into()),
                        Cbor::Bytes(auth.to_vec()),
                    ),
                    (Cbor::Text("signature".into()), Cbor::Bytes(signature)),
                ]
                .into_iter()
                .collect(),
            ))
            .unwrap()
        };
        let assertion = encode(&auth, signature);
        // A signature over the bare concatenation (hashed once) is not what a device produces.
        let mut single = Signer::new(MessageDigest::sha256(), &key).unwrap();
        single.update(&auth).unwrap();
        single.update(&hash).unwrap();
        let single = encode(&auth, single.sign_to_vec().unwrap());
        assert!(verify_assertion(&single, &hash, &rp, &public, 1).is_err());
        assert_eq!(
            verify_assertion(&assertion, &hash, &rp, &public, 1).unwrap(),
            2
        );
        assert!(verify_assertion(&assertion, &hash, &rp, &public, 2).is_err());
        assert!(verify_assertion(&assertion, &hash, &[0; 32], &public, 1).is_err());
        assert!(verify_assertion(&assertion, &[0; 32], &rp, &public, 1).is_err());
    }

    #[test]
    fn picture_and_background_proofs_are_not_interchangeable() {
        let digests = vec!["a".repeat(64), "b".repeat(64)];
        let picture = client_data(Purpose::Picture, "n", &digests);
        let background = client_data(Purpose::Background, "n", &digests);
        assert_ne!(Sha256::digest(&picture), Sha256::digest(&background));
        let group = client_data(Purpose::Group, "n", &digests);
        assert_ne!(Sha256::digest(&group), Sha256::digest(&background));
        assert_eq!(
            picture,
            format!(
                "socialhub-private-photo-v1\nn\n{}\n{}",
                "a".repeat(64),
                "b".repeat(64)
            )
        );
    }
}
