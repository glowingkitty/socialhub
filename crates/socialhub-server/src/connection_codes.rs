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
use socialhub_crypto::qr;
use sqlx::PgConnection;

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
        .route("/connections/qr-copies", axum::routing::put(put_copies))
        .route("/connections/code/watch", post(watch))
        .route(
            "/connections/code/wait/{watch_id}",
            axum::routing::get(wait),
        )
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
    // Old (v1) codes stay for one release; limits now count redemptions, not codes
    // (docs/specs/offline-qr.md).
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

/// A v1 code, issued by the server for one slot (kept for one release).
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
}

/// Where a code's uses are counted.
enum Store {
    V1 { fingerprint: String, tag: Vec<u8> },
    V2 { key_id: String, nonce: String },
}

/// A checked code of either kind: whose it is and until when it is accepted.
struct Checked {
    issuer: String,
    expires_at: i64,
    store: Store,
}

impl Checked {
    /// Check `input` for `scanner` (empty for an anonymous preview). v2 codes are made on the
    /// showing device and verified against its registered key (docs/specs/offline-qr.md).
    async fn resolve(s: &AppState, input: &str, scanner: &str) -> Result<Self> {
        if qr::is_v2(input) {
            let v = crate::qr_keys::verify(s, input).await?;
            if v.issuer == scanner {
                return Err(ApiError::unavailable());
            }
            return Ok(Self {
                issuer: v.issuer,
                // Accepted through the next slot (clock skew): the code's window.
                expires_at: qr::slot_end(v.parsed.slot + 1),
                store: Store::V2 {
                    key_id: v.key_id,
                    nonce: v.parsed.nonce_text(),
                },
            });
        }
        let t = Token::parse(input, scanner)?;
        Ok(Self {
            issuer: t.issuer.to_owned(),
            expires_at: t.expires_at,
            store: Store::V1 {
                fingerprint: t.fingerprint.to_owned(),
                tag: t.tag,
            },
        })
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
        .bind(&self.issuer)
        .bind(self.expires_at)
        .fetch_optional(conn)
        .await?)
    }

    /// The code's uses so far (a v2 code gets its row on first sight: that row is what makes
    /// a replay beyond the use limit fail).
    async fn load(&self, conn: &mut PgConnection, lock: bool) -> Result<StoredCode> {
        match &self.store {
            Store::V1 { fingerprint, tag } => {
                let query = if lock {
                    "SELECT secret,uses,one_use FROM connection_codes WHERE issuer_id=$1 AND expires_at=$2 FOR UPDATE"
                } else {
                    "SELECT secret,uses,one_use FROM connection_codes WHERE issuer_id=$1 AND expires_at=$2"
                };
                let (secret, uses, one_use): (String, i32, bool) = sqlx::query_as(query)
                    .bind(&self.issuer)
                    .bind(self.expires_at)
                    .fetch_optional(conn)
                    .await?
                    .ok_or_else(ApiError::unavailable)?;
                if self.expires_at <= now() - GRACE_SECONDS {
                    return Err(ApiError::unavailable());
                }
                signer(&secret, &self.issuer, self.expires_at, fingerprint)
                    .verify_slice(tag)
                    .map_err(|_| ApiError::unavailable())?;
                Ok(StoredCode { uses, one_use })
            }
            Store::V2 { key_id, nonce } => {
                sqlx::query(
                    "INSERT INTO qr_redemptions(key_id,nonce,issuer_id,code_expires_at,one_use)
                     SELECT $1,$2,$3,$4,email IS NULL FROM accounts WHERE id=$3
                     ON CONFLICT DO NOTHING",
                )
                .bind(key_id)
                .bind(nonce)
                .bind(&self.issuer)
                .bind(self.expires_at)
                .execute(&mut *conn)
                .await?;
                let query = if lock {
                    "SELECT uses,one_use FROM qr_redemptions WHERE key_id=$1 AND nonce=$2 FOR UPDATE"
                } else {
                    "SELECT uses,one_use FROM qr_redemptions WHERE key_id=$1 AND nonce=$2"
                };
                let (uses, one_use): (i32, bool) = sqlx::query_as(query)
                    .bind(key_id)
                    .bind(nonce)
                    .fetch_optional(conn)
                    .await?
                    .ok_or_else(ApiError::unavailable)?;
                Ok(StoredCode { uses, one_use })
            }
        }
    }

    async fn save_uses(&self, conn: &mut PgConnection, uses: i32) -> Result<()> {
        save_uses(conn, &self.issuer, self.expires_at, self.v2(), uses).await
    }

    fn v2(&self) -> Option<(&str, &str)> {
        match &self.store {
            Store::V2 { key_id, nonce } => Some((key_id, nonce)),
            Store::V1 { .. } => None,
        }
    }
}

async fn save_uses(
    conn: &mut PgConnection,
    issuer: &str,
    expires_at: i64,
    v2: Option<(&str, &str)>,
    uses: i32,
) -> Result<()> {
    match v2 {
        Some((key_id, nonce)) => {
            sqlx::query("UPDATE qr_redemptions SET uses=$3 WHERE key_id=$1 AND nonce=$2")
                .bind(key_id)
                .bind(nonce)
                .bind(uses)
                .execute(conn)
                .await?;
        }
        None => {
            sqlx::query("UPDATE connection_codes SET uses=$3 WHERE issuer_id=$1 AND expires_at=$2")
                .bind(issuer)
                .bind(expires_at)
                .bind(uses)
                .execute(conn)
                .await?;
        }
    }
    Ok(())
}

struct StoredCode {
    uses: i32,
    one_use: bool,
}
impl StoredCode {
    fn next_use(&self, scanner: &Account, once: bool) -> Result<i32> {
        let single_use = once || self.one_use || scanner.anonymous();
        let limit = if single_use { 1 } else { ACCOUNT_USES };
        if self.uses >= limit {
            return Err(used(once));
        }
        Ok(if single_use {
            ACCOUNT_USES
        } else {
            self.uses + 1
        })
    }
}

/// Review S2: with one-time codes a used code answers exactly like an unknown one, so a photo
/// of a code doesn't even tell whether it was ever valid.
fn used(once: bool) -> ApiError {
    if once {
        ApiError::unavailable()
    } else {
        ApiError::new(409, "connection_code_used")
    }
}

/// Review S2: with one-time codes, the first signed-in account that looks at a code holds it;
/// anyone else gets `unavailable`. Dragonfly only, for the life of the code plus the ticket time.
async fn hold_for(s: &AppState, code: &Checked, actor: &str) -> Result<()> {
    if !s.settings.privacy_qr_once {
        return Ok(());
    }
    let Some((key_id, nonce)) = code.v2() else {
        return Ok(());
    };
    let mut c = s
        .cache
        .get_multiplexed_async_connection()
        .await
        .map_err(|_| ApiError::unavailable())?;
    let key = format!("qr-held:{key_id}:{nonce}");
    let ttl = copy_seconds(code.expires_at, now());
    let set: Option<String> = redis::cmd("SET")
        .arg(&key)
        .arg(actor)
        .arg("EX")
        .arg(ttl)
        .arg("NX")
        .query_async(&mut c)
        .await
        .map_err(|_| ApiError::unavailable())?;
    if set.is_some() {
        return Ok(());
    }
    let holder: Option<String> = redis::cmd("GET")
        .arg(&key)
        .query_async(&mut c)
        .await
        .map_err(|_| ApiError::unavailable())?;
    if holder.as_deref() == Some(actor) {
        Ok(())
    } else {
        Err(ApiError::unavailable())
    }
}

/// QR connections are limited where they happen, per day and tier (docs/specs/rate-limits.md):
/// for the person showing the code and for the one scanning it.
async fn charge_redemption(s: &AppState, scanner: &Account, issuer: &Account) -> Result<()> {
    let tiers = &s.settings.limits;
    limits::check(
        s,
        &[
            limits::Subject {
                scope: "qr",
                who: &issuer.id,
                window: &tiers.tier(issuer).qr_codes,
            },
            limits::Subject {
                scope: "qr-scan",
                who: &scanner.id,
                window: &tiers.tier(scanner).qr_codes,
            },
        ],
        "qr_rate_limited",
    )
    .await
}

/// Check a code exactly like a scan would (signature, expiry, remaining uses for this
/// scanner) without using it up or creating a request; returns the issuer.
pub(crate) async fn check_without_use(
    s: &AppState,
    actor: &Account,
    token: &str,
) -> Result<String> {
    let code = Checked::resolve(s, token, &actor.id).await?;
    let mut conn = s.pool.acquire().await?;
    let stored = code.load(&mut conn, false).await?;
    if code.scanned_by(&mut conn, &actor.id).await?.is_none() {
        stored.next_use(actor, s.settings.privacy_qr_once)?;
    }
    hold_for(s, &code, &actor.id).await?;
    Ok(code.issuer)
}

async fn inspect(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(input): ApiJson<Code>,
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
    let code = Checked::resolve(&s, &input.token, &actor.id).await?;
    let mut conn = s.pool.acquire().await?;
    let stored = code.load(&mut conn, false).await?;
    if code.scanned_by(&mut conn, &actor.id).await?.is_none() {
        stored.next_use(&actor, s.settings.privacy_qr_once)?;
    }
    hold_for(&s, &code, &actor.id).await?;
    let peer = account(&mut conn, &code.issuer, false).await?;
    Ok(Json(
        json!({"peer":public(&peer),"expires_at":code.expires_at}),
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
    let code = Checked::resolve(&s, &scan.token, &actor.id).await?;
    let mut tx = s.pool.begin().await?;
    let stored = code.load(&mut tx, true).await?;
    let peer = account(&mut tx, &code.issuer, false).await?;
    let id = validate_request(&scan.request, &actor, &peer)?;
    if let Some((id, state)) = code.scanned_by(&mut tx, &actor.id).await? {
        return Ok(Json(json!({"id":id,"state":state})));
    }
    let uses = stored.next_use(&actor, s.settings.privacy_qr_once)?;
    hold_for(&s, &code, &actor.id).await?;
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
    charge_redemption(&s, &actor, &peer).await?;
    crate::social::charge_request(&s, &actor, &ip).await?;
    sqlx::query("INSERT INTO connection_requests(id,sender_id,recipient_id,signed_request,code_expires_at,via,intro) VALUES($1,$2,$3,$4,$5,'qr',$6)")
        .bind(id).bind(&actor.id).bind(&peer.id).bind(scan.request.value()).bind(code.expires_at).bind(&scan.intro)
        .execute(&mut *tx).await?;
    code.save_uses(&mut tx, uses).await?;
    tx.commit().await?;
    crate::invite_links::notify_request(&s, &peer.id);
    if s.settings.privacy_qr_once {
        scanned(&s, &peer.id).await;
    }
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
    let code = Checked::resolve(&s, &input.token, "").await?;
    let mut conn = s.pool.begin().await?;
    // PA-28 (Marco's decision B): with one-time codes the first preview uses the code up, in
    // this transaction; only its ticket can redeem. A second scan, even at the same moment,
    // gets `connection_code_used` and nothing about the owner.
    let once = s.settings.privacy_qr_once;
    let stored = code.load(&mut conn, once).await?;
    let limit = if stored.one_use || once {
        1
    } else {
        ACCOUNT_USES
    };
    if stored.uses >= limit {
        return Err(used(once));
    }
    if once {
        // Review S2: a code someone signed in already holds is used up for everyone else.
        hold_for(&s, &code, "preview").await?;
        code.save_uses(&mut conn, ACCOUNT_USES).await?;
    }
    let peer = account(&mut conn, &code.issuer, false).await?;
    conn.commit().await?;
    if once {
        if let Some((key_id, nonce)) = code.v2() {
            shorten_copy(&s, key_id, nonce).await;
        }
    }
    // PA-4 (privacy stage a): a code shows the public card only; the private profile opens
    // after both sides confirmed, with the key from the issuer's peer card.
    let profile = if s.settings.privacy_qr_strict {
        Value::Null
    } else {
        match crate::private_profile::stored(&s, &code.issuer).await {
            Ok((version, packet)) => {
                crate::private_profile::reader_view(&code.issuer, version, &packet)
            }
            Err(error) if error.status.as_u16() == 404 => Value::Null,
            Err(error) => return Err(error),
        }
    };
    let ticket = random_token();
    let (key_id, nonce) = code.v2().unzip();
    sqlx::query("INSERT INTO connection_scan_tickets(digest,issuer_id,code_expires_at,expires_at,qr_key_id,qr_nonce) VALUES($1,$2,$3,$4,$5,$6)")
        .bind(digest(&json!(ticket))).bind(&code.issuer).bind(code.expires_at).bind(now() + TICKET_SECONDS)
        .bind(key_id).bind(nonce)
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
    #[allow(clippy::type_complexity)]
    let (issuer, expiry, request_id, key_id, nonce): (
        String,
        i64,
        Option<String>,
        Option<String>,
        Option<String>,
    ) = sqlx::query_as(
        "SELECT issuer_id,code_expires_at,request_id,qr_key_id,qr_nonce FROM connection_scan_tickets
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
        return Err(used(s.settings.privacy_qr_once));
    }
    let v2 = key_id.as_deref().zip(nonce.as_deref());
    let code: StoredCode = match v2 {
        Some((key_id, nonce)) => {
            // A key revoked since the preview no longer connects.
            let (uses, one_use): (i32, bool) = sqlx::query_as(
                "SELECT r.uses,r.one_use FROM qr_redemptions r JOIN qr_signing_keys k ON k.key_id=r.key_id
                  WHERE r.key_id=$1 AND r.nonce=$2 AND k.revoked_at IS NULL FOR UPDATE OF r",
            )
            .bind(key_id)
            .bind(nonce)
            .fetch_optional(&mut *tx)
            .await?
            .ok_or_else(|| ApiError::new(410, "connection_code_expired"))?;
            StoredCode { uses, one_use }
        }
        None => {
            let (uses, one_use): (i32, bool) = sqlx::query_as(
                "SELECT uses,one_use FROM connection_codes WHERE issuer_id=$1 AND expires_at=$2 FOR UPDATE",
            )
            .bind(&issuer)
            .bind(expiry)
            .fetch_optional(&mut *tx)
            .await?
            .ok_or_else(|| ApiError::new(410, "connection_code_expired"))?;
            StoredCode { uses, one_use }
        }
    };
    if crate::social::connected(&mut tx, &actor.id, &issuer).await? {
        return Ok(Json(json!({"state":"accepted"})));
    }
    // PA-28: a one-time code was used up by the preview that issued this ticket.
    let uses = if s.settings.privacy_qr_once {
        ACCOUNT_USES
    } else {
        code.next_use(&actor, false)?
    };
    if !crate::invite_links::valid_intro(&input.intro) {
        return Err(ApiError::invalid("invalid_intro"));
    }
    charge_redemption(&s, &actor, &peer).await?;
    crate::social::charge_request(&s, &actor, &ip).await?;
    crate::strikes::check_not_suspended(&s, &peer).await?;
    sqlx::query("INSERT INTO connection_requests(id,sender_id,recipient_id,state,signed_request,via,intro,code_expires_at,acceptance_notice_seen)
                 VALUES($1,$2,$3,'accepted',$4,'qr',$5,$6,false)")
        .bind(id).bind(&actor.id).bind(&issuer).bind(input.request.value()).bind(&input.intro).bind(expiry)
        .execute(&mut *tx).await?;
    crate::social::activate_connection(&s, &mut tx, id, &actor.id, &issuer, false).await?;
    crate::photo_confirmation::schedule(&mut tx, &actor.id, s.now()).await?;
    crate::photo_confirmation::schedule(&mut tx, &issuer, s.now()).await?;
    save_uses(&mut tx, &issuer, expiry, v2, uses).await?;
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
    // PA-4: the scanner's profile key comes in the issuer's peer card, so wake the issuer's
    // devices to publish it now instead of at their next poll. The push names nobody.
    if s.settings.privacy_qr_strict {
        connections_wake(&s, &issuer);
    }
    scanned(&s, &issuer).await;
    let mut out = json!({"id":id,"state":"accepted"});
    if s.settings.privacy_qr_once {
        // PA-29: the code's sealed copy goes only to the redemption that used it, and is gone
        // from the server with it. PA-30: the owner is told at once (a push naming no one).
        if let Some((key_id, nonce)) = v2 {
            if let Some(copy) = take_copy(&s, key_id, nonce).await {
                out["once_copy"] = json!(copy);
                // Speed (Marco, 23 Dec): the sealed profile in the same answer, so About me
                // opens on the scanner's phone without another round trip. Only for the
                // redemption that holds the copy; the record opens only with the profile key.
                if let Ok((version, packet)) = crate::private_profile::stored(&s, &issuer).await {
                    out["private_profile"] =
                        crate::private_profile::reader_view(&issuer, version, &packet);
                }
            }
        }
        crate::invite_links::notify(&s, &issuer, crate::invite_links::Notice::QR_CONNECTED);
    }
    Ok(Json(out))
}

/// Speed (Marco, 23 Dec: "push instead of polling"): while the owner's QR is on screen, the app
/// long-polls `GET /connections/code/wait/{watch_id}`, which answers the moment a code of theirs
/// is redeemed. Dragonfly only: a per-account counter (an hour) and the watch id (ten minutes).
fn scans_key(account: &str) -> String {
    format!("qr-scans:{account}")
}
const WATCH_SECONDS: u64 = 10 * 60;
const WAIT_SECONDS: u64 = 25;

async fn scanned(s: &AppState, issuer: &str) {
    let Ok(mut c) = s.cache.get_multiplexed_async_connection().await else {
        return;
    };
    let _: redis::RedisResult<()> = redis::pipe()
        .incr(scans_key(issuer), 1)
        .expire(scans_key(issuer), 3600)
        .publish(scans_key(issuer), "1")
        .query_async(&mut c)
        .await;
}

async fn scan_count(c: &mut redis::aio::MultiplexedConnection, account: &str) -> u64 {
    redis::cmd("GET")
        .arg(scans_key(account))
        .query_async::<Option<u64>>(c)
        .await
        .ok()
        .flatten()
        .unwrap_or(0)
}

/// Start watching for scans: a random id (the only thing the long-poll needs, so the web page
/// can wait outside its core worker) and the current count.
async fn watch(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let mut bytes = [0u8; 18];
    rand::RngCore::fill_bytes(&mut rand::rngs::OsRng, &mut bytes);
    let watch_id = URL_SAFE_NO_PAD.encode(bytes);
    let mut c = s
        .cache
        .get_multiplexed_async_connection()
        .await
        .map_err(|_| ApiError::unavailable())?;
    redis::cmd("SET")
        .arg(format!("qr-watch:{watch_id}"))
        .arg(&a.id)
        .arg("EX")
        .arg(WATCH_SECONDS)
        .query_async::<()>(&mut c)
        .await
        .map_err(|_| ApiError::unavailable())?;
    let count = scan_count(&mut c, &a.id).await;
    Ok(Json(
        json!({"watch_id":watch_id,"count":count,"wait_seconds":WAIT_SECONDS}),
    ))
}

#[derive(Deserialize)]
struct WaitQuery {
    #[serde(default)]
    after: u64,
}
/// Answers `{count}` as soon as the count passes `after`, or after `WAIT_SECONDS` unchanged.
/// Names nobody: only "a code of yours was used".
async fn wait(
    State(s): State<AppState>,
    axum::extract::Path(watch_id): axum::extract::Path<String>,
    axum::extract::Query(q): axum::extract::Query<WaitQuery>,
) -> Result<Json<Value>> {
    if watch_id.len() > 32 {
        return Err(ApiError::new(404, "not_found"));
    }
    let mut c = s
        .cache
        .get_multiplexed_async_connection()
        .await
        .map_err(|_| ApiError::unavailable())?;
    let account: Option<String> = redis::cmd("GET")
        .arg(format!("qr-watch:{watch_id}"))
        .query_async(&mut c)
        .await
        .map_err(|_| ApiError::unavailable())?;
    let account = account.ok_or_else(|| ApiError::new(404, "not_found"))?;
    let mut pubsub = s
        .cache
        .get_async_pubsub()
        .await
        .map_err(|_| ApiError::unavailable())?;
    pubsub
        .subscribe(scans_key(&account))
        .await
        .map_err(|_| ApiError::unavailable())?;
    // Checked after subscribing, so a scan between the two is never missed.
    let mut count = scan_count(&mut c, &account).await;
    if count <= q.after {
        let mut messages = pubsub.on_message();
        let _ = tokio::time::timeout(
            std::time::Duration::from_secs(WAIT_SECONDS),
            futures_util::StreamExt::next(&mut messages),
        )
        .await;
        drop(messages);
        count = scan_count(&mut c, &account).await;
    }
    Ok(Json(json!({"count":count})))
}

/// Where a code's one-time copy lives: Dragonfly only (memory, never in Postgres or backups).
fn copy_key(key_id: &str, nonce: &str) -> String {
    format!("qr-once:{key_id}:{nonce}")
}
/// How long a copy may live: the code's validity plus grace, then it is gone (PA-29).
/// Review S2: a copy lives only while its code can still be used: until the code's time slot
/// ends plus a short grace, and two minutes after the preview that won it. At most ten minutes.
fn copy_seconds(code_expires_at: i64, now: i64) -> u64 {
    ((code_expires_at - now).max(1) + COPY_GRACE).min(COPY_MAX) as u64
}
const COPY_GRACE: i64 = 30;
const COPY_MAX: i64 = 10 * 60;
/// After the preview that won the code, the scanner redeems within seconds; the copy goes then.
const COPY_AFTER_PREVIEW: i64 = 120;

async fn shorten_copy(s: &AppState, key_id: &str, nonce: &str) {
    if let Ok(mut c) = s.cache.get_multiplexed_async_connection().await {
        let _: redis::RedisResult<()> = redis::cmd("EXPIRE")
            .arg(copy_key(key_id, nonce))
            .arg(COPY_AFTER_PREVIEW)
            .arg("LT")
            .query_async(&mut c)
            .await;
    }
}

async fn take_copy(s: &AppState, key_id: &str, nonce: &str) -> Option<String> {
    let mut c = s.cache.get_multiplexed_async_connection().await.ok()?;
    redis::cmd("GETDEL")
        .arg(copy_key(key_id, nonce))
        .query_async::<Option<String>>(&mut c)
        .await
        .ok()
        .flatten()
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Copies {
    key_id: String,
    copies: Vec<Copy>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Copy {
    nonce: String,
    copy: String,
    /// The code's time slot, so the copy expires with it (older apps leave it out).
    #[serde(default)]
    slot: Option<i64>,
}
/// The owner's device leaves one sealed profile-key copy per upcoming code (PA-29): sealed
/// with the code's one-time key, which never reaches the server. Only for this account's own
/// QR key; at most 16 per request, each small; stored in Dragonfly with a TTL.
async fn put_copies(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(input): ApiJson<Copies>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if !s.settings.privacy_qr_once {
        return Err(ApiError::new(404, "unavailable"));
    }
    if input.copies.is_empty() || input.copies.len() > 16 {
        return Err(ApiError::invalid("invalid_copies"));
    }
    let owns: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM qr_signing_keys WHERE key_id=$1 AND account_id=$2)",
    )
    .bind(&input.key_id)
    .bind(&a.id)
    .fetch_one(&s.pool)
    .await?;
    if !owns {
        return Err(ApiError::new(403, "qr_key_not_yours"));
    }
    let mut c = s
        .cache
        .get_multiplexed_async_connection()
        .await
        .map_err(|_| ApiError::unavailable())?;
    for copy in &input.copies {
        let ok_nonce = copy.nonce.len() <= 64
            && copy
                .nonce
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || "-_".contains(c));
        if !ok_nonce || copy.copy.len() > 512 {
            return Err(ApiError::invalid("invalid_copies"));
        }
        // NX: a copy, once left, is never replaced (a code's key is never reused).
        redis::cmd("SET")
            .arg(copy_key(&input.key_id, &copy.nonce))
            .arg(&copy.copy)
            .arg("EX")
            .arg(match copy.slot {
                Some(slot) => copy_seconds(socialhub_crypto::qr::slot_end(slot), now()),
                None => COPY_MAX as u64,
            })
            .arg("NX")
            .query_async::<()>(&mut c)
            .await
            .map_err(|_| ApiError::unavailable())?;
    }
    Ok(Json(json!({"stored": input.copies.len()})))
}

/// A content-free background push: "your connections changed" (no person, no id), so the
/// issuer's device syncs its peer cards at once (privacy stage a, PA-4 / PA-10).
pub(crate) fn connections_wake(s: &AppState, account: &str) {
    let state = s.clone();
    let account = account.to_owned();
    tokio::spawn(async move {
        let topic = crate::apns::alert_topic(&state).to_owned();
        let payload = json!({"aps":{"content-available":1},"kind":"connections_sync"});
        let push = crate::apns::Push {
            kind: "connections_sync",
            push_type: "background",
            topic: &topic,
            payload: &payload,
            expiration: None,
            collapse: Some("connections-sync"),
        };
        if let Err(error) =
            crate::apns::push_all(&state, crate::apns::Table::Alert, &account, &push).await
        {
            eprintln!("connections wake: {error}");
        }
    });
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
