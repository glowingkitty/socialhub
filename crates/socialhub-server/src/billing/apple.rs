//! Apple In-App Purchase (docs/specs/subscriptions.md "Apple In-App Purchase"; owner decision
//! 14 Dec 2026): the iOS, iPadOS and macOS apps sell the plans as auto-renewing subscriptions
//! in one subscription group (StoreKit 2). The same entitlement as Stripe: a verified Apple
//! subscription is a `billing_subscriptions` row with `source = 'apple'`, and `accounts.plan` is
//! the highest entitled plan of any source.
//!
//! Everything Apple signs (transactions, renewal info, notifications) is a JWS whose `x5c`
//! chain must end at the pinned Apple Root CA G3, with Apple's marker extensions on the leaf and
//! the intermediate, and an ES256 signature by the leaf. Only then is the payload read.
//!
//! - `POST /billing/apple/transactions {signed_transaction}`: the app, after a purchase, a
//!   restore or a `Transaction.updates` event. With the App Store Server API key the server
//!   reads Apple's current record of that subscription instead of trusting the app's copy.
//! - `POST /billing/apple/notifications {signedPayload}`: App Store Server Notifications V2.
use super::{machine, recompute};
use crate::{
    error::{ApiError, Result},
    limits::Plan,
    security::current,
    state::AppState,
};
use axum::{extract::State, http::HeaderMap, Json};
use base64::{
    engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD},
    Engine,
};
use chrono::{DateTime, TimeZone, Utc};
use openssl::{
    bn::BigNum,
    ec::EcKey,
    ecdsa::EcdsaSig,
    hash::MessageDigest,
    sign::Verifier,
    stack::Stack,
    x509::{store::X509StoreBuilder, X509StoreContext, X509},
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use sqlx::PgConnection;

/// Apple Root CA - G3 (SHA-256 63:34:3A:BF:…:3E:91:79), from apple.com/certificateauthority.
pub const ROOT_G3: &[u8] = include_bytes!("../certificates/apple_root_ca_g3.pem");
/// Apple's marker extensions: the App Store receipt-signing leaf and the WWDR intermediate.
const LEAF_OID: &str = "1.2.840.113635.100.6.11.1";
const INTERMEDIATE_OID: &str = "1.2.840.113635.100.6.2.1";
const MAX_JWS: usize = 64 * 1024;

/// The apps' products (`SOCIALHUB_BILLING` `apple`).
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct AppleSettings {
    /// The apps' bundle id; products are `<bundle_id>.<plan>.<month|year>`.
    pub bundle_id: String,
    /// `Sandbox` (staging, TestFlight, Xcode) or `Production`; other environments are refused.
    pub environment: String,
    /// Development only (tests): a root certificate (PEM) to use instead of Apple's.
    pub root_pem: Option<String>,
}
impl Default for AppleSettings {
    fn default() -> Self {
        Self {
            bundle_id: "dev.socialhub.app".into(),
            environment: "Sandbox".into(),
            root_pem: None,
        }
    }
}
impl AppleSettings {
    pub fn product(&self, plan: Plan, interval: &str) -> String {
        format!("{}.{}.{interval}", self.bundle_id, plan.name())
    }
    /// `(plan, interval)` of one of our product ids.
    pub fn plan_of(&self, product: &str) -> Option<(Plan, &'static str)> {
        let rest = product.strip_prefix(&self.bundle_id)?.strip_prefix('.')?;
        let (plan, interval) = rest.split_once('.')?;
        let plan = match plan {
            "plus" => Plan::Plus,
            "pro" => Plan::Pro,
            "max" => Plan::Max,
            _ => return None,
        };
        let interval = match interval {
            "month" => "month",
            "year" => "year",
            _ => return None,
        };
        Some((plan, interval))
    }
    pub fn products(&self) -> Vec<String> {
        super::PAID
            .iter()
            .flat_map(|p| ["month", "year"].map(|i| self.product(*p, i)))
            .collect()
    }
}

fn has_oid(der: &[u8], oid: &str) -> bool {
    x509_parser::parse_x509_certificate(der)
        .is_ok_and(|(_, c)| c.extensions().iter().any(|e| e.oid.to_id_string() == oid))
}

/// Verify an Apple JWS against `root` (PEM) and return its payload.
pub fn verify_jws(token: &str, root: &[u8]) -> std::result::Result<Value, &'static str> {
    if token.len() > MAX_JWS {
        return Err("too_large");
    }
    let parts: Vec<&str> = token.split('.').collect();
    let [head, body, signature] = parts[..] else {
        return Err("malformed");
    };
    let header: Value = URL_SAFE_NO_PAD
        .decode(head)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .ok_or("malformed")?;
    if header["alg"] != "ES256" {
        return Err("algorithm");
    }
    let ders: Vec<Vec<u8>> = header["x5c"]
        .as_array()
        .ok_or("chain")?
        .iter()
        .map(|c| c.as_str().and_then(|c| STANDARD.decode(c).ok()))
        .collect::<Option<_>>()
        .ok_or("chain")?;
    if ders.len() != 3 {
        return Err("chain");
    }
    let leaf = X509::from_der(&ders[0]).map_err(|_| "chain")?;
    let intermediate = X509::from_der(&ders[1]).map_err(|_| "chain")?;
    // The header's own root is ignored: the chain must reach the pinned one.
    let pinned = X509::from_pem(root).map_err(|_| "root")?;
    let mut store = X509StoreBuilder::new().map_err(|_| "root")?;
    store.add_cert(pinned).map_err(|_| "root")?;
    let store = store.build();
    let mut chain = Stack::new().map_err(|_| "chain")?;
    chain.push(intermediate).map_err(|_| "chain")?;
    let trusted = X509StoreContext::new()
        .and_then(|mut ctx| ctx.init(&store, &leaf, &chain, |c| c.verify_cert()))
        .map_err(|_| "chain")?;
    if !trusted || !has_oid(&ders[0], LEAF_OID) || !has_oid(&ders[1], INTERMEDIATE_OID) {
        return Err("chain");
    }
    let raw = URL_SAFE_NO_PAD.decode(signature).map_err(|_| "signature")?;
    if raw.len() != 64 {
        return Err("signature");
    }
    let der = BigNum::from_slice(&raw[..32])
        .and_then(|r| Ok((r, BigNum::from_slice(&raw[32..])?)))
        .and_then(|(r, s)| EcdsaSig::from_private_components(r, s))
        .and_then(|sig| sig.to_der())
        .map_err(|_| "signature")?;
    let key = leaf.public_key().map_err(|_| "signature")?;
    let valid = Verifier::new(MessageDigest::sha256(), &key)
        .and_then(|mut v| {
            v.update(head.as_bytes())?;
            v.update(b".")?;
            v.update(body.as_bytes())?;
            v.verify(&der)
        })
        .unwrap_or(false);
    if !valid {
        return Err("signature");
    }
    URL_SAFE_NO_PAD
        .decode(body)
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .ok_or("malformed")
}

fn root(s: &AppState) -> Vec<u8> {
    match &s.settings.billing.apple.root_pem {
        Some(pem) if s.settings.development => pem.as_bytes().to_vec(),
        _ => ROOT_G3.to_vec(),
    }
}
fn verified(s: &AppState, token: &str) -> Result<Value> {
    verify_jws(token, &root(s)).map_err(|why| {
        eprintln!("billing: apple signature refused ({why})");
        ApiError::invalid("invalid_apple_signature")
    })
}

fn millis(v: &Value) -> Option<DateTime<Utc>> {
    v.as_i64()
        .and_then(|ms| Utc.timestamp_millis_opt(ms).single())
}

/// One Apple subscription's state, from its newest transaction and renewal info.
#[derive(Clone, Debug, PartialEq)]
pub struct AppleSubscription {
    /// `originalTransactionId`: the subscription's id across renewals and plan changes.
    pub id: String,
    /// `appAccountToken`: the account id the app passed to the purchase.
    pub account: Option<String>,
    pub plan: Plan,
    pub interval: &'static str,
    /// Stripe's vocabulary, so one entitlement rule covers both: `active`, `past_due` (billing
    /// grace period: still entitled), `unpaid` (billing retry without grace), `canceled`.
    pub status: &'static str,
    pub anchor: DateTime<Utc>,
    pub period_start: DateTime<Utc>,
    pub period_end: DateTime<Utc>,
    pub cancel_at_period_end: bool,
    pub payment_failed: bool,
    /// The newest `signedDate` (ms): older information never overwrites newer.
    pub signed_at: i64,
}

/// The state of a subscription from a verified transaction and (if known) renewal info.
pub fn subscription(
    apple: &AppleSettings,
    transaction: &Value,
    renewal: Option<&Value>,
    now: DateTime<Utc>,
) -> std::result::Result<AppleSubscription, &'static str> {
    if transaction["bundleId"].as_str() != Some(apple.bundle_id.as_str()) {
        return Err("bundle");
    }
    if transaction["environment"].as_str() != Some(apple.environment.as_str()) {
        return Err("environment");
    }
    let (plan, interval) = transaction["productId"]
        .as_str()
        .and_then(|p| apple.plan_of(p))
        .ok_or("product")?;
    let id = transaction["originalTransactionId"]
        .as_str()
        .filter(|id| !id.is_empty() && id.len() <= 64 && id.bytes().all(|b| b.is_ascii_digit()))
        .ok_or("transaction")?
        .to_owned();
    let period_end = millis(&transaction["expiresDate"]).ok_or("expires")?;
    let period_start = millis(&transaction["purchaseDate"]).unwrap_or(period_end);
    let anchor = millis(&transaction["originalPurchaseDate"]).unwrap_or(period_start);
    let grace = renewal.and_then(|r| millis(&r["gracePeriodExpiresDate"]));
    let retrying = renewal.is_some_and(|r| r["isInBillingRetryPeriod"] == true);
    let status = if transaction
        .get("revocationDate")
        .is_some_and(|v| !v.is_null())
    {
        "canceled"
    } else if period_end > now {
        "active"
    } else if grace.is_some_and(|g| g > now) {
        "past_due"
    } else if retrying {
        "unpaid"
    } else {
        "canceled"
    };
    let signed_at = [Some(transaction), renewal]
        .into_iter()
        .flatten()
        .filter_map(|v| v["signedDate"].as_i64())
        .max()
        .unwrap_or(0);
    Ok(AppleSubscription {
        id,
        account: transaction["appAccountToken"]
            .as_str()
            .and_then(|t| uuid::Uuid::parse_str(t).ok())
            .map(|u| u.to_string()),
        plan,
        interval,
        status,
        anchor,
        period_start,
        period_end,
        cancel_at_period_end: renewal.is_some_and(|r| r["autoRenewStatus"] == 0),
        payment_failed: matches!(status, "past_due" | "unpaid"),
        signed_at,
    })
}

/// Store an Apple subscription for `account` (or the account it is already linked to) and
/// recompute the plan. Refuses to move a subscription to another account (409).
async fn store(c: &mut PgConnection, sub: &AppleSubscription, account: Option<&str>) -> Result<()> {
    let stored: Option<(String, i64)> = sqlx::query_as(
        "SELECT account_id,event_created FROM billing_subscriptions WHERE subscription_id=$1 AND source='apple' FOR UPDATE",
    )
    .bind(&sub.id)
    .fetch_optional(&mut *c)
    .await?;
    let owner = match (&stored, account, &sub.account) {
        (Some((owner, _)), Some(a), _) if owner != a => {
            return Err(ApiError::new(409, "subscription_of_another_account"))
        }
        (Some((owner, _)), _, _) => owner.clone(),
        (None, Some(a), Some(token)) if a != token => {
            return Err(ApiError::new(409, "subscription_of_another_account"))
        }
        (None, Some(a), _) => a.to_owned(),
        (None, None, Some(token)) => token.clone(),
        (None, None, None) => return Ok(()),
    };
    if let Some((_, at)) = &stored {
        if !machine::is_current(sub.signed_at, *at) {
            return Ok(());
        }
    }
    let exists: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE id=$1)")
        .bind(&owner)
        .fetch_one(&mut *c)
        .await?;
    if !exists {
        // An erased account: Apple keeps billing until the person cancels in their Apple
        // account settings; the server cannot cancel an App Store subscription.
        return Ok(());
    }
    sqlx::query(
        "INSERT INTO billing_subscriptions(subscription_id,account_id,customer_id,source,plan,billing_interval,status,anchor,
            current_period_start,current_period_end,cancel_at_period_end,last_payment,event_created,updated_at)
         VALUES($1,$2,'apple','apple',$3,$4,$5,$6,$7,$8,$9,$10,$11,now())
         ON CONFLICT (subscription_id) DO UPDATE SET plan=$3,billing_interval=$4,status=$5,anchor=$6,
            current_period_start=$7,current_period_end=$8,cancel_at_period_end=$9,last_payment=$10,
            event_created=greatest(billing_subscriptions.event_created,$11),updated_at=now()",
    )
    .bind(&sub.id)
    .bind(&owner)
    .bind(sub.plan.name())
    .bind(sub.interval)
    .bind(sub.status)
    .bind(sub.anchor)
    .bind(sub.period_start)
    .bind(sub.period_end)
    .bind(sub.cancel_at_period_end)
    .bind(if sub.payment_failed { "failed" } else { "paid" })
    .bind(sub.signed_at)
    .execute(&mut *c)
    .await?;
    recompute(c, &owner).await?;
    Ok(())
}

/// The App Store Server API token: ES256 JWT with the In-App Purchase key.
pub fn api_token(
    key_pem: &str,
    key_id: &str,
    issuer: &str,
    bundle: &str,
    now: i64,
) -> anyhow::Result<String> {
    let key: EcKey<openssl::pkey::Private> =
        openssl::pkey::PKey::private_key_from_pem(key_pem.as_bytes())?.ec_key()?;
    let header = URL_SAFE_NO_PAD.encode(serde_json::to_vec(
        &json!({"alg": "ES256", "kid": key_id, "typ": "JWT"}),
    )?);
    let claims = URL_SAFE_NO_PAD.encode(serde_json::to_vec(&json!({
        "iss": issuer, "iat": now, "exp": now + 1800, "aud": "appstoreconnect-v1", "bid": bundle,
    }))?);
    let input = format!("{header}.{claims}");
    let sig = EcdsaSig::sign(&Sha256::digest(input.as_bytes()), &key)?;
    let mut raw = sig.r().to_vec_padded(32)?;
    raw.extend(sig.s().to_vec_padded(32)?);
    Ok(format!("{input}.{}", URL_SAFE_NO_PAD.encode(raw)))
}

/// Apple's current record of a subscription (`GET /inApps/v1/subscriptions/{id}`): its newest
/// signed transaction and renewal info. `None` without the API key.
async fn current_record(s: &AppState, original: &str) -> Result<Option<(String, Option<String>)>> {
    let st = &s.settings;
    let (Some(key_id), Some(issuer), Some(key)) = (
        st.apple_iap_key_id.as_deref(),
        st.apple_iap_issuer_id.as_deref(),
        st.apple_iap_private_key.as_deref(),
    ) else {
        return Ok(None);
    };
    let apple = &st.billing.apple;
    let base = match &st.apple_iap_api_base {
        Some(base) if st.development => base.clone(),
        _ if apple.environment == "Production" => "https://api.storekit.itunes.apple.com".into(),
        _ => "https://api.storekit-sandbox.itunes.apple.com".into(),
    };
    let unavailable = |what: &str| {
        eprintln!("billing: App Store Server API: {what}");
        ApiError::new(503, "billing_provider_error")
    };
    let token = api_token(
        &crate::apns::key_pem(key),
        key_id,
        issuer,
        &apple.bundle_id,
        s.now().timestamp(),
    )
    .map_err(|_| unavailable("invalid key"))?;
    let response = crate::http::builder()
        .timeout(std::time::Duration::from_secs(15))
        .build()
        .map_err(|_| unavailable("client"))?
        .get(format!(
            "{}/inApps/v1/subscriptions/{original}",
            base.trim_end_matches('/')
        ))
        .bearer_auth(token)
        .send()
        .await
        .map_err(|_| unavailable("request failed"))?;
    if !response.status().is_success() {
        return Err(unavailable(&format!("status {}", response.status())));
    }
    let body: Value = response
        .json()
        .await
        .map_err(|_| unavailable("invalid response"))?;
    let last = body["data"]
        .as_array()
        .into_iter()
        .flatten()
        .flat_map(|g| g["lastTransactions"].as_array().into_iter().flatten())
        .find(|t| t["originalTransactionId"].as_str() == Some(original));
    Ok(last.and_then(|t| {
        Some((
            t["signedTransactionInfo"].as_str()?.to_owned(),
            t["signedRenewalInfo"].as_str().map(str::to_owned),
        ))
    }))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct TransactionRequest {
    signed_transaction: String,
}

/// `POST /billing/apple/transactions`: a StoreKit 2 transaction from the app.
pub(super) async fn transaction(
    State(s): State<AppState>,
    h: HeaderMap,
    crate::api::ApiJson(d): crate::api::ApiJson<TransactionRequest>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let apple = &s.settings.billing.apple;
    let sent = verified(&s, &d.signed_transaction)?;
    let mut sub = subscription(apple, &sent, None, s.now()).map_err(|why| {
        eprintln!("billing: apple transaction refused ({why})");
        ApiError::invalid("invalid_apple_transaction")
    })?;
    // Apple's own record decides when the key is configured (the app's copy may be old).
    if let Some((tx, renewal)) = current_record(&s, &sub.id).await? {
        let tx = verified(&s, &tx)?;
        let renewal = renewal.map(|r| verified(&s, &r)).transpose()?;
        sub = subscription(apple, &tx, renewal.as_ref(), s.now())
            .map_err(|_| ApiError::invalid("invalid_apple_transaction"))?;
    }
    let mut tx = s.pool.begin().await?;
    store(&mut tx, &sub, Some(&a.id)).await?;
    // The plan was just recomputed: answer with it, not with the one read at sign-in.
    let mut a = a;
    a.plan = sqlx::query_scalar("SELECT plan FROM accounts WHERE id=$1")
        .bind(&a.id)
        .fetch_one(&mut *tx)
        .await?;
    let status = super::status(&mut tx, &s, &a).await?;
    tx.commit().await?;
    Ok(Json(status))
}

#[derive(Deserialize)]
pub(super) struct NotificationRequest {
    #[serde(rename = "signedPayload")]
    signed_payload: String,
}

/// `POST /billing/apple/notifications`: App Store Server Notifications V2. Any answer but 200
/// makes Apple retry, so only a bad signature or a server error is refused.
pub(super) async fn notification(
    State(s): State<AppState>,
    Json(d): Json<NotificationRequest>,
) -> Result<Json<Value>> {
    let payload = verified(&s, &d.signed_payload)?;
    let apple = &s.settings.billing.apple;
    let data = &payload["data"];
    let kind = payload["notificationType"].as_str().unwrap_or("");
    let id = payload["notificationUUID"]
        .as_str()
        .filter(|id| uuid::Uuid::parse_str(id).is_ok())
        .ok_or_else(|| ApiError::invalid("invalid_event"))?;
    if data["bundleId"].as_str() != Some(apple.bundle_id.as_str())
        || data["environment"].as_str() != Some(apple.environment.as_str())
    {
        // Another app or environment (e.g. a production notification sent to staging).
        return Ok(Json(json!({"ignored": "environment"})));
    }
    let mut c = s.pool.begin().await?;
    let fresh: Option<String> = sqlx::query_scalar(
        "INSERT INTO billing_events(event_id,event_type) VALUES($1,$2) ON CONFLICT DO NOTHING RETURNING event_id",
    )
    .bind(id)
    .bind(format!("apple:{kind}"))
    .fetch_optional(&mut *c)
    .await?;
    if fresh.is_none() {
        return Ok(Json(json!({"duplicate": true})));
    }
    let Some(signed_tx) = data["signedTransactionInfo"].as_str() else {
        // TEST, CONSUMPTION_REQUEST and summaries carry no subscription.
        c.commit().await?;
        return Ok(Json(json!({"received": kind})));
    };
    let transaction = verified(&s, signed_tx)?;
    let renewal = data["signedRenewalInfo"]
        .as_str()
        .map(|r| verified(&s, r))
        .transpose()?;
    match subscription(apple, &transaction, renewal.as_ref(), s.now()) {
        Ok(mut sub) => {
            sub.signed_at = sub
                .signed_at
                .max(payload["signedDate"].as_i64().unwrap_or(0));
            // A notification never moves a subscription between accounts.
            match store(&mut c, &sub, None).await {
                Err(e) if e.status == axum::http::StatusCode::CONFLICT => {}
                other => other?,
            }
        }
        Err(why) => eprintln!("billing: apple notification {kind} not applied ({why})"),
    }
    c.commit().await?;
    Ok(Json(json!({"received": kind})))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tx(product: &str, expires: i64) -> Value {
        json!({
            "bundleId": "dev.socialhub.app", "environment": "Sandbox", "productId": product,
            "originalTransactionId": "2000000123", "purchaseDate": 1_000, "originalPurchaseDate": 500,
            "expiresDate": expires, "appAccountToken": "6F9619FF-8B86-D011-B42D-00C04FC964FF",
            "signedDate": 1_100,
        })
    }
    fn at(ms: i64) -> DateTime<Utc> {
        Utc.timestamp_millis_opt(ms).unwrap()
    }

    #[test]
    fn products_map_to_plans() {
        let a = AppleSettings::default();
        assert_eq!(
            a.plan_of("dev.socialhub.app.pro.year"),
            Some((Plan::Pro, "year"))
        );
        assert_eq!(a.plan_of("dev.socialhub.app.free.month"), None);
        assert_eq!(a.plan_of("other.app.plus.month"), None);
        assert_eq!(a.products().len(), 6);
    }

    #[test]
    fn states_follow_expiry_grace_retry_and_revocation() {
        let a = AppleSettings::default();
        let p = "dev.socialhub.app.plus.month";
        let s = subscription(&a, &tx(p, 5_000), None, at(2_000)).unwrap();
        assert_eq!(
            (s.status, s.plan, s.interval),
            ("active", Plan::Plus, "month")
        );
        assert_eq!(
            s.account.as_deref(),
            Some("6f9619ff-8b86-d011-b42d-00c04fc964ff")
        );
        assert_eq!(s.anchor, at(500));
        let grace = json!({"gracePeriodExpiresDate": 9_000, "isInBillingRetryPeriod": true});
        let s = subscription(&a, &tx(p, 5_000), Some(&grace), at(6_000)).unwrap();
        assert_eq!(s.status, "past_due");
        assert!(machine::entitled(s.status) && s.payment_failed);
        let retry = json!({"isInBillingRetryPeriod": true});
        let s = subscription(&a, &tx(p, 5_000), Some(&retry), at(6_000)).unwrap();
        assert_eq!(s.status, "unpaid");
        assert!(!machine::entitled(s.status));
        let s = subscription(&a, &tx(p, 5_000), None, at(6_000)).unwrap();
        assert_eq!(s.status, "canceled");
        let mut revoked = tx(p, 5_000);
        revoked["revocationDate"] = json!(1_500);
        assert_eq!(
            subscription(&a, &revoked, None, at(2_000)).unwrap().status,
            "canceled"
        );
        let off = json!({"autoRenewStatus": 0, "signedDate": 1_200});
        let s = subscription(&a, &tx(p, 5_000), Some(&off), at(2_000)).unwrap();
        assert!(s.cancel_at_period_end && s.signed_at == 1_200);
    }

    #[test]
    fn other_apps_and_environments_are_refused() {
        let a = AppleSettings::default();
        let mut t = tx("dev.socialhub.app.max.year", 5_000);
        t["environment"] = json!("Production");
        assert_eq!(subscription(&a, &t, None, at(1)), Err("environment"));
        t["environment"] = json!("Sandbox");
        t["bundleId"] = json!("com.example.other");
        assert_eq!(subscription(&a, &t, None, at(1)), Err("bundle"));
    }

    #[test]
    fn forged_and_malformed_signatures_are_refused() {
        assert_eq!(verify_jws("a.b", ROOT_G3), Err("malformed"));
        let head = URL_SAFE_NO_PAD.encode(br#"{"alg":"none"}"#);
        assert_eq!(
            verify_jws(&format!("{head}.e30.AA"), ROOT_G3),
            Err("algorithm")
        );
        let head = URL_SAFE_NO_PAD.encode(br#"{"alg":"ES256","x5c":["AA==","AA==","AA=="]}"#);
        assert_eq!(verify_jws(&format!("{head}.e30.AA"), ROOT_G3), Err("chain"));
    }
}
