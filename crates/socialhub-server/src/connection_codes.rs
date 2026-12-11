use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits::{self, ClientIp},
    security::{current_device, digest, opaque_id, random_token},
    social::{account, validate_request, SignedPacket},
    state::{public, Account},
    AppState,
};
use axum::{extract::State, http::HeaderMap, routing::post, Json, Router};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use hmac::{Hmac, Mac};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::Sha256;
use sqlx::{FromRow, PgConnection};

const ROTATION_SECONDS: i64 = 60;
const GRACE_SECONDS: i64 = 15;
const TICKET_SECONDS: i64 = 600;
const SCAN_LIMIT: limits::Window = limits::Window::new(Some(15), Some(120), None);
const ACCOUNT_USES: i32 = 10;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/connections/code", post(issue))
        .route("/connections/code/inspect", post(inspect))
        .route("/connections/code/scan", post(scan))
        .route("/connections/code/preview", post(preview))
        .route("/connections/code/redeem", post(redeem))
}

fn now() -> i64 {
    chrono::Utc::now().timestamp()
}

fn signer(secret: &str, issuer: &str, expires_at: i64, fingerprint: &str) -> Hmac<Sha256> {
    let mut mac =
        Hmac::<Sha256>::new_from_slice(secret.as_bytes()).expect("HMAC accepts any key size");
    mac.update(
        format!("socialhub/connection-code/v1/{issuer}/{expires_at}/{fingerprint}").as_bytes(),
    );
    mac
}

async fn issue(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let actor = current_device(&s, &h).await?;
    let expires_at = (now().div_euclid(ROTATION_SECONDS) + 1) * ROTATION_SECONDS;
    // Only a new 25-second slot counts: the share panel refreshes about once per slot, and
    // repeated calls inside a slot return the same code without creating a row.
    let issued: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM connection_codes WHERE issuer_id=$1 AND expires_at=$2)",
    )
    .bind(&actor.id)
    .bind(expires_at)
    .fetch_one(&s.pool)
    .await?;
    if !issued {
        limits::check(
            &s,
            &[limits::Subject {
                scope: "qr",
                who: &actor.id,
                window: &s.settings.limits.tier(&actor).qr_codes,
            }],
            "qr_rate_limited",
        )
        .await?;
    }
    let secret: String = sqlx::query_scalar(
        "INSERT INTO connection_codes(issuer_id,expires_at,secret,one_use) VALUES($1,$2,$3,$4)
         ON CONFLICT (issuer_id,expires_at) DO UPDATE SET secret=connection_codes.secret RETURNING secret",
    )
    .bind(&actor.id)
    .bind(expires_at)
    .bind(random_token())
    .bind(actor.anonymous())
    .fetch_one(&s.pool)
    .await?;
    // The same fingerprint the client computes (`identity_fields`): it covers the PQ identity.
    let mut identity = json!({
        "id":actor.id, "auth_public_key":actor.auth_public_key,
        "signing_public_key":actor.signing_public_key, "receiving_public_key":actor.receiving_public_key
    });
    if let Some(pq) = &actor.pq_identity {
        identity["pq"] = pq.clone();
    }
    let fingerprint = digest(&identity);
    let tag = URL_SAFE_NO_PAD.encode(
        signer(&secret, &actor.id, expires_at, &fingerprint)
            .finalize()
            .into_bytes(),
    );
    Ok(Json(json!({
        "token":format!("v1.{}.{expires_at}.{fingerprint}.{tag}",actor.id),
        "expires_at":expires_at,
        "refresh_in_ms":(expires_at * 1000 - chrono::Utc::now().timestamp_millis()).max(0),
        "grace_seconds":GRACE_SECONDS
    })))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Code {
    token: String,
}

struct Token<'a> {
    issuer: &'a str,
    expires_at: i64,
    fingerprint: &'a str,
    tag: Vec<u8>,
}

impl<'a> Token<'a> {
    fn parse(input: &'a str, scanner: &str) -> Result<Self> {
        if input.len() > 166 {
            return Err(ApiError::unavailable());
        }
        let fields: Vec<&str> = input.split('.').collect();
        let ["v1", issuer, expiry, fingerprint, tag] = fields.as_slice() else {
            return Err(ApiError::unavailable());
        };
        opaque_id(issuer).map_err(|_| ApiError::unavailable())?;
        let expires_at: i64 = expiry.parse().map_err(|_| ApiError::unavailable())?;
        let tag = URL_SAFE_NO_PAD
            .decode(tag)
            .map_err(|_| ApiError::unavailable())?;
        if *issuer == scanner
            || *expiry != expires_at.to_string()
            || tag.len() != 32
            || fingerprint.len() != 64
            || !fingerprint.bytes().all(|b| b.is_ascii_hexdigit())
        {
            return Err(ApiError::unavailable());
        }
        let token = Self {
            issuer,
            expires_at,
            fingerprint,
            tag,
        };
        token.check_expiry()?;
        Ok(token)
    }

    fn check_expiry(&self) -> Result<()> {
        self.check_expiry_at(now())
    }
    fn check_expiry_at(&self, time: i64) -> Result<()> {
        if self.expires_at <= time - GRACE_SECONDS || self.expires_at > time + ROTATION_SECONDS {
            return Err(ApiError::unavailable());
        }
        Ok(())
    }

    async fn scanned_by(
        &self,
        conn: &mut PgConnection,
        scanner: &str,
    ) -> Result<Option<(String, String)>> {
        Ok(sqlx::query_as(
            "SELECT id,state FROM connection_requests WHERE sender_id=$1 AND recipient_id=$2 AND code_expires_at=$3",
        )
        .bind(scanner)
        .bind(self.issuer)
        .bind(self.expires_at)
        .fetch_optional(conn)
        .await?)
    }

    async fn load(&self, conn: &mut PgConnection, lock: bool) -> Result<StoredCode> {
        let query = if lock {
            "SELECT secret,uses,one_use FROM connection_codes WHERE issuer_id=$1 AND expires_at=$2 FOR UPDATE"
        } else {
            "SELECT secret,uses,one_use FROM connection_codes WHERE issuer_id=$1 AND expires_at=$2"
        };
        let row: StoredCode = sqlx::query_as(query)
            .bind(self.issuer)
            .bind(self.expires_at)
            .fetch_optional(conn)
            .await?
            .ok_or_else(ApiError::unavailable)?;
        self.check_expiry()?;
        signer(&row.secret, self.issuer, self.expires_at, self.fingerprint)
            .verify_slice(&self.tag)
            .map_err(|_| ApiError::unavailable())?;
        Ok(row)
    }
}

#[derive(FromRow)]
struct StoredCode {
    secret: String,
    uses: i32,
    one_use: bool,
}
impl StoredCode {
    fn next_use(&self, scanner: &Account) -> Result<i32> {
        let single_use = self.one_use || scanner.anonymous();
        let limit = if single_use { 1 } else { ACCOUNT_USES };
        if self.uses >= limit {
            return Err(ApiError::new(409, "connection_code_used"));
        }
        Ok(if single_use {
            ACCOUNT_USES
        } else {
            self.uses + 1
        })
    }
}

/// Check a code exactly like a scan would (signature, expiry, remaining uses for this
/// scanner) without using it up or creating a request; returns the issuer.
pub(crate) async fn check_without_use(
    s: &AppState,
    actor: &Account,
    token: &str,
) -> Result<String> {
    let token = Token::parse(token, &actor.id)?;
    let mut conn = s.pool.acquire().await?;
    let code = token.load(&mut conn, false).await?;
    if token.scanned_by(&mut conn, &actor.id).await?.is_none() {
        code.next_use(actor)?;
    }
    Ok(token.issuer.to_owned())
}

async fn inspect(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(code): ApiJson<Code>,
) -> Result<Json<Value>> {
    let actor = current_device(&s, &h).await?;
    let window = &s.settings.limits.lookups.code_inspects;
    limits::check_actor(
        &s,
        &actor,
        &ip,
        "code-inspect",
        window,
        window,
        "rate_limited",
    )
    .await?;
    let token = Token::parse(&code.token, &actor.id)?;
    let mut conn = s.pool.acquire().await?;
    let code = token.load(&mut conn, false).await?;
    if token.scanned_by(&mut conn, &actor.id).await?.is_none() {
        code.next_use(&actor)?;
    }
    let peer = account(&mut conn, token.issuer, false).await?;
    Ok(Json(
        json!({"peer":public(&peer),"expires_at":token.expires_at}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Scan {
    token: String,
    request: SignedPacket,
    /// The scanner's private name and photo, sealed to the code owner (docs/specs/invite-links.md).
    #[serde(default)]
    intro: Option<Value>,
}
async fn scan(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(scan): ApiJson<Scan>,
) -> Result<Json<Value>> {
    let actor = current_device(&s, &h).await?;
    let token = Token::parse(&scan.token, &actor.id)?;
    let mut tx = s.pool.begin().await?;
    let code = token.load(&mut tx, true).await?;
    let peer = account(&mut tx, token.issuer, false).await?;
    let id = validate_request(&scan.request, &actor, &peer)?;
    if let Some((id, state)) = token.scanned_by(&mut tx, &actor.id).await? {
        return Ok(Json(json!({"id":id,"state":state})));
    }
    let uses = code.next_use(&actor)?;
    if crate::social::connected(&mut tx, &actor.id, &peer.id).await? {
        return Err(ApiError::new(409, "already_connected"));
    }
    if scan
        .intro
        .as_ref()
        .is_some_and(|i| !crate::invite_links::valid_intro(i))
    {
        return Err(ApiError::invalid("invalid_intro"));
    }
    crate::social::charge_request(&s, &actor, &ip).await?;
    sqlx::query("INSERT INTO connection_requests(id,sender_id,recipient_id,signed_request,code_expires_at,via,intro) VALUES($1,$2,$3,$4,$5,'qr',$6)")
        .bind(id).bind(&actor.id).bind(&peer.id).bind(scan.request.value()).bind(token.expires_at).bind(&scan.intro)
        .execute(&mut *tx).await?;
    sqlx::query("UPDATE connection_codes SET uses=$3 WHERE issuer_id=$1 AND expires_at=$2")
        .bind(&peer.id)
        .bind(token.expires_at)
        .bind(uses)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    crate::invite_links::notify_request(&s, &peer.id);
    Ok(Json(json!({"id":id,"state":"pending"})))
}

/// A preview proves possession of a currently displayed QR without identifying the scanner.
async fn preview(
    State(s): State<AppState>,
    ip: ClientIp,
    ApiJson(input): ApiJson<Code>,
) -> Result<Json<Value>> {
    limits::check(
        &s,
        &[limits::Subject {
            scope: "qr-preview",
            who: &ip.key(),
            window: &SCAN_LIMIT,
        }],
        "qr_rate_limited",
    )
    .await?;
    let token = Token::parse(&input.token, "")?;
    let mut conn = s.pool.acquire().await?;
    let code = token.load(&mut conn, false).await?;
    let limit = if code.one_use { 1 } else { ACCOUNT_USES };
    if code.uses >= limit {
        return Err(ApiError::new(409, "connection_code_used"));
    }
    let peer = account(&mut conn, token.issuer, false).await?;
    drop(conn);
    let profile = match crate::private_profile::stored(&s, token.issuer).await {
        Ok((version, packet)) => {
            crate::private_profile::reader_view(token.issuer, version, &packet)
        }
        Err(error) if error.status.as_u16() == 404 => Value::Null,
        Err(error) => return Err(error),
    };
    let ticket = random_token();
    sqlx::query("INSERT INTO connection_scan_tickets(digest,issuer_id,code_expires_at,expires_at) VALUES($1,$2,$3,$4)")
        .bind(digest(&json!(ticket))).bind(token.issuer).bind(token.expires_at).bind(now() + TICKET_SECONDS)
        .execute(&s.pool).await?;
    Ok(Json(
        json!({"ticket":ticket,"peer":public(&peer),"profile":profile}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Redeem {
    ticket: String,
    request: SignedPacket,
    intro: Value,
}

async fn redeem(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(input): ApiJson<Redeem>,
) -> Result<Json<Value>> {
    let actor = current_device(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let hash = digest(&json!(input.ticket));
    let (issuer, expiry, request_id): (String, i64, Option<String>) = sqlx::query_as(
        "SELECT issuer_id,code_expires_at,request_id FROM connection_scan_tickets
         WHERE digest=$1 AND expires_at>$2 FOR UPDATE",
    )
    .bind(&hash)
    .bind(now())
    .fetch_optional(&mut *tx)
    .await?
    .ok_or_else(|| ApiError::new(410, "connection_code_expired"))?;
    let peer = account(&mut tx, &issuer, false).await?;
    let id = validate_request(&input.request, &actor, &peer)?;
    if let Some(request_id) = request_id {
        let own: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM connection_requests WHERE id=$1 AND sender_id=$2)",
        )
        .bind(&request_id)
        .bind(&actor.id)
        .fetch_one(&mut *tx)
        .await?;
        if own {
            return Ok(Json(json!({"id":request_id,"state":"accepted"})));
        }
        return Err(ApiError::new(409, "connection_code_used"));
    }
    let code: StoredCode = sqlx::query_as(
        "SELECT secret,uses,one_use FROM connection_codes WHERE issuer_id=$1 AND expires_at=$2 FOR UPDATE",
    ).bind(&issuer).bind(expiry).fetch_one(&mut *tx).await?;
    if crate::social::connected(&mut tx, &actor.id, &issuer).await? {
        return Ok(Json(json!({"state":"accepted"})));
    }
    let uses = code.next_use(&actor)?;
    if !crate::invite_links::valid_intro(&input.intro) {
        return Err(ApiError::invalid("invalid_intro"));
    }
    crate::social::charge_request(&s, &actor, &ip).await?;
    crate::strikes::check_not_suspended(&s, &peer).await?;
    sqlx::query("INSERT INTO connection_requests(id,sender_id,recipient_id,state,signed_request,via,intro,code_expires_at,acceptance_notice_seen)
                 VALUES($1,$2,$3,'accepted',$4,'qr',$5,$6,false)")
        .bind(id).bind(&actor.id).bind(&issuer).bind(input.request.value()).bind(&input.intro).bind(expiry)
        .execute(&mut *tx).await?;
    crate::social::activate_connection(&s, &mut tx, id, &actor.id, &issuer, false).await?;
    crate::photo_confirmation::schedule(&mut tx, &actor.id, s.now()).await?;
    crate::photo_confirmation::schedule(&mut tx, &issuer, s.now()).await?;
    sqlx::query("UPDATE connection_codes SET uses=$3 WHERE issuer_id=$1 AND expires_at=$2")
        .bind(&issuer)
        .bind(expiry)
        .bind(uses)
        .execute(&mut *tx)
        .await?;
    sqlx::query("UPDATE connection_scan_tickets SET request_id=$2 WHERE digest=$1")
        .bind(&hash)
        .bind(id)
        .execute(&mut *tx)
        .await?;
    sqlx::query("INSERT INTO outbox(topic,object_id) VALUES('connection.accepted',$1)")
        .bind(id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"id":id,"state":"accepted"})))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn connection_code_accepts_the_current_slot_and_grace() {
        let token = Token {
            issuer: "",
            expires_at: 100,
            fingerprint: "",
            tag: vec![],
        };
        assert!(token.check_expiry_at(39).is_err());
        for valid in [40, 99, 100, 114] {
            assert!(token.check_expiry_at(valid).is_ok());
        }
        assert!(token.check_expiry_at(115).is_err());
    }
}
