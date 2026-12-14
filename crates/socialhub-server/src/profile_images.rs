//! Profile images (docs/specs/profile-images.md). Accounts only; guests show the person icon.
//!
//! Clients resize images and strip metadata on the device. Public images go to
//! `POST /images/check` for community guidelines, nudity, AI generation and known CSAM checks.
//! The check stores only the result and the SHA-256 of each variant.
//!
//! - Public image: uploaded in plaintext with the check id (the hashes must match), shown to
//!   everyone, labelled "AI generated" when likely generated.
//! - Private picture, private background and group photo: checked only on the uploader's device
//!   (face and nudity for the picture, nudity for the background and the group photo). The device registers the variants'
//!   SHA-256 digests with `POST /images/private-check`, with App Attest proof from the official
//!   Apple apps ("attested") or without it from the web ("unverified"), then uploads the
//!   variants end-to-end encrypted. The server never receives their plaintext, so it can't send
//!   them to any moderation, AI or CSAM provider: `/images/check` refuses both kinds before
//!   decoding anything. Keys travel in peer cards and the owner's records; recipients verify
//!   decrypted bytes against the stored hashes (`GET /images/checks/{id}`).
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    moderation::{self, Outcome},
    security::{current_device, opaque_id},
    state::AppState,
};
use axum::{
    body::Body,
    extract::{Path, Query, State},
    http::{header, HeaderMap},
    response::Response,
    routing::{get, post, put},
    Json, Router,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

/// A check is valid for this long before its image must be uploaded.
const CHECK_MINUTES: i64 = 60;
/// Largest variant accepted by the check (decoded bytes).
const MAX_VARIANT: usize = 4 * 1024 * 1024;
/// The largest face must cover at least this share of the image width and be this certain.
pub const FACE_MIN_WIDTH: f64 = 0.15;
pub const FACE_MIN_PROB: f64 = 0.8;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/images/check", post(check))
        .route("/images/private-check", post(private_check))
        .route("/images/checks/{id}", get(check_record))
        .route(
            "/me/profile-image/public",
            put(set_public).delete(remove_public),
        )
        .route(
            "/me/profile-image/private",
            put(set_private).delete(remove_private),
        )
        // A replaced verified picture, kept 30 days (docs/specs/profile-verification.md).
        .route("/me/profile-image/private/restore", post(restore_private))
        .route("/people/{id}/profile-image", get(public_image))
        .route("/people/{id}/profile-image/meta", get(meta))
        // Profile backgrounds: the same check, no face required (see `BACKGROUND`).
        .route(
            "/me/profile-background/public",
            put(set_public_background).delete(remove_public_background),
        )
        .route(
            "/me/profile-background/public/crop",
            put(set_public_background_crop),
        )
        .route(
            "/me/profile-background/private",
            put(set_private_background).delete(remove_private_background),
        )
        .route("/people/{id}/profile-background", get(public_background))
}

/// Stored kind of the public and the private profile background (also their check kinds).
pub const BACKGROUND: &str = "background";
pub const PRIVATE_BACKGROUND: &str = "private_background";

/// The visible areas of a background: `{"header":{x,y,zoom},"card":{x,y,zoom}}`, each the
/// focus point in permille of the picture (0…1000) and a zoom in percent (100…400) on top of
/// "cover". Integers, because records and peer cards are canonical JSON (no floats).
fn valid_crop(crop: &Value) -> bool {
    let Some(map) = crop.as_object() else {
        return false;
    };
    map.len() == 2
        && ["header", "card"].iter().all(|shape| {
            let c = &crop[*shape];
            c.as_object().is_some_and(|o| o.len() == 3)
                && ["x", "y"]
                    .iter()
                    .all(|k| c[*k].as_u64().is_some_and(|v| v <= 1000))
                && c["zoom"].as_u64().is_some_and(|v| (100..=400).contains(&v))
        })
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CheckRequest {
    kind: String,
    /// The processed variants, smallest first, base64: profile pictures `[small ≈160,
    /// medium ≈1024, large ≈2048]` (older clients: `[thumb ≈480, large ≈1280]`), backgrounds
    /// `[card, header]`, group photos `[thumb, large]`.
    variants: Vec<String>,
    #[serde(default)]
    ai_provenance: Value,
}

fn reject(code: &str) -> ApiError {
    ApiError::new(422, code)
}

/// Most variants of one picture (profile pictures: small, medium, large).
const MAX_VARIANTS: usize = 3;

fn decode_variants(variants: &[String]) -> Result<Vec<Vec<u8>>> {
    if variants.is_empty() || variants.len() > MAX_VARIANTS {
        return Err(ApiError::invalid("invalid_image"));
    }
    variants
        .iter()
        .map(|v| {
            STANDARD
                .decode(v)
                .ok()
                .filter(|b| !b.is_empty() && b.len() <= MAX_VARIANT)
                .ok_or_else(|| ApiError::invalid("invalid_image"))
        })
        .collect()
}

fn sha(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

async fn record(
    s: &AppState,
    account: &str,
    kind: &str,
    hashes: &[String],
    ok: bool,
    result: &Value,
) -> Result<String> {
    let id = uuid::Uuid::new_v4().to_string();
    sqlx::query("INSERT INTO image_checks(id,account_id,kind,sha256s,ok,result,created_at)VALUES($1,$2,$3,$4,$5,$6,$7)")
        .bind(&id).bind(account).bind(kind).bind(hashes).bind(ok).bind(result).bind(s.now())
        .execute(&s.pool).await?;
    Ok(id)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PrivateCheck {
    /// `private` (the picture: small, medium, large), `private_background` (card, header) or
    /// `group` (a group photo: thumb, large).
    #[serde(default)]
    kind: Option<String>,
    sha256s: Vec<String>,
    evidence: Option<crate::photo_app_attest::Evidence>,
}

/// Register only fixed-length digests of a picture the owner's device checked. With App Attest
/// proof from an official Apple build the check is `attested`; otherwise (the web) `unverified`.
async fn private_check(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<PrivateCheck>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    crate::strikes::check_not_suspended(&s, &a).await?;
    use crate::photo_app_attest::Purpose;
    let (kind, sizes, purpose) = match d.kind.as_deref().unwrap_or("private") {
        "private" => ("private", 3, Purpose::Picture),
        PRIVATE_BACKGROUND => (PRIVATE_BACKGROUND, 2, Purpose::Background),
        // A group photo (thumb, large), end-to-end encrypted for the group's members.
        "group" => ("group", 2, Purpose::Group),
        _ => return Err(ApiError::invalid("invalid_image_kind")),
    };
    if d.sha256s.len() != sizes
        || d.sha256s.iter().any(|digest| {
            digest.len() != 64
                || !digest
                    .bytes()
                    .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
        })
    {
        return Err(ApiError::invalid("invalid_image"));
    }
    let mut tx = s.pool.begin().await?;
    let check = if let Some(evidence) = d.evidence {
        crate::photo_app_attest::verify(&s, &mut tx, &h, &a.id, evidence, purpose, &d.sha256s)
            .await?;
        "attested"
    } else {
        "unverified"
    };
    let id = uuid::Uuid::new_v4().to_string();
    sqlx::query("INSERT INTO image_checks(id,account_id,kind,sha256s,ok,result,created_at) VALUES($1,$2,$3,$4,true,$5,$6)")
        .bind(&id).bind(&a.id).bind(kind).bind(&d.sha256s).bind(json!({"local_check":check})).bind(s.now())
        .execute(&mut *tx).await?;
    tx.commit().await?;
    Ok(Json(json!({"check_id":id,"local_check":check})))
}

/// The stateless check. Nothing but the outcome and the hashes is kept.
async fn check(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<CheckRequest>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    crate::strikes::check_not_suspended(&s, &a).await?;
    // The public background is checked like a public image too: no face is required, and an
    // AI-generated one is allowed with the label (a background isn't there to recognise the
    // person by).
    match d.kind.as_str() {
        // Private pictures, private backgrounds and group photos are end-to-end encrypted and
        // checked on the device only (`private_check`). Older clients still send them here in
        // plaintext: refuse before decoding, so nothing of them reaches any moderation, AI or
        // CSAM provider.
        "private" | PRIVATE_BACKGROUND | "group" => {
            return Err(ApiError::new(503, "image_check_paused"))
        }
        "public" | BACKGROUND => {}
        _ => return Err(ApiError::invalid("invalid_image_kind")),
    }
    let raw = decode_variants(&d.variants)?;
    let hashes: Vec<String> = raw.iter().map(|b| sha(b)).collect();
    // Decode, compare the variants and make the model renditions.
    let mut images = vec![];
    let mut reference = None;
    for bytes in &raw {
        // No variant larger than the devices make (docs/specs/profile-images.md "Upload
        // limits"), read from the header before anything is decoded.
        let (w, h) = crate::image_limits::dimensions(bytes)
            .ok_or_else(|| ApiError::invalid("invalid_image"))?;
        if w.max(h) > crate::image_limits::MAX_CHECK_EDGE {
            return Err(reject("image_too_large"));
        }
        let img =
            crate::image_limits::decode(bytes).ok_or_else(|| ApiError::invalid("invalid_image"))?;
        let h = crate::moderation_flow::dhash(&img);
        if (h ^ *reference.get_or_insert(h)).count_ones() > crate::moderation_flow::VARIANT_DISTANCE
        {
            return Err(reject("image_variants_mismatch"));
        }
        images
            .push(moderation::rendition(bytes).ok_or_else(|| ApiError::invalid("invalid_image"))?);
    }
    // Known-CSAM checks apply to public profile media only.
    if matches!(d.kind.as_str(), "public" | BACKGROUND) {
        let csam = crate::csam::check_recorded(&s, &images).await;
        if csam.matched {
            let context = if d.kind == BACKGROUND {
                "public_profile_background"
            } else {
                "public_profile_image"
            };
            crate::csam::handle_match(
                &s,
                &crate::csam::Subject {
                    account: &a.id,
                    context,
                    reference: &uuid::Uuid::new_v4().to_string(),
                },
                &csam,
            )
            .await?;
            return Err(reject("image_not_allowed"));
        }
        if csam.unavailable {
            return Err(ApiError::new(503, "image_check_unavailable"));
        }
    }
    // Each check calls paid providers (≈ €0.016): a small monthly allowance on every plan
    // (docs/specs/subscriptions.md "Limits").
    {
        let mut c = s.pool.acquire().await?;
        crate::quota::charge(&mut c, &s, &a, &[(crate::limits::Metric::ProfileChecks, 1)]).await?;
    }
    // 2. Community guidelines (Jev): a profile image is never held for later review. Jev also
    //    reads the photo (AI-generated, explicit, a clear face): the fallback for step 3.
    let verdict = match crate::moderation_flow::check(&s, "profile_image", "", images.clone()).await
    {
        Ok(v) => {
            if v.provider == "jev" {
                crate::provider_health::worked(&s, "jev").await;
            }
            v
        }
        Err(e) => {
            let cause = e
                .extra
                .as_ref()
                .and_then(|x| x.get("cause"))
                .and_then(Value::as_str)
                .unwrap_or("moderation_unavailable")
                .to_owned();
            crate::provider_health::failed(&s, "jev", &cause, &e.detail).await;
            return Err(unavailable("jev", &cause));
        }
    };
    if verdict.outcome == Outcome::Review && verdict.provider == "none" {
        // No guideline checker configured: nothing is saved unchecked.
        crate::provider_health::failed(&s, "jev", "not_configured", "no moderation provider").await;
        return Err(unavailable("jev", "not_configured"));
    }
    if verdict.outcome != Outcome::Allow {
        let result =
            json!({"code":"image_guidelines","category":verdict.category,"reason":verdict.reason});
        record(&s, &a.id, &d.kind, &hashes, false, &result).await?;
        return Err(reject("image_guidelines"));
    }
    // 3. Nudity and AI generation on the largest variant: Sightengine,
    //    or Jev's reading of the same photo when Sightengine can't answer.
    let declared = matches!(d.kind.as_str(), "public" | BACKGROUND)
        && crate::moderation_flow::positive_provenance(&d.ai_provenance);
    let ai_settings = &s.settings.ai_detection;
    let largest = images.last().expect("one variant");
    let models = "genai,nudity-2.1";
    let analysis = if declared || ai_settings.provider == "none" {
        Err(crate::ai_detect::Failure::NotConfigured)
    } else if let Some(problem) = crate::provider_health::paused(&s, "sightengine").await {
        // It failed moments ago: don't make this upload wait for it again.
        Err(crate::ai_detect::paused_failure(&problem))
    } else {
        crate::ai_detect::analyze_checked(ai_settings, largest, models).await
    };
    // Sightengine's problem when Jev's reading decided instead: a public picture or background
    // is then checked for AI generation again later (ai_recheck.rs) and its label updated.
    let mut deferred: Option<&'static str> = None;
    let (ai_generated, explicit, checked_by) = match analysis {
        _ if declared => {
            // A positive declaration changes the AI label only. Jev still has to answer
            // the independent nudity check before this public image can be saved.
            let explicit = verdict
                .photo
                .as_ref()
                .ok_or_else(|| unavailable("jev", "moderation_unavailable"))?
                .explicit;
            (None, explicit, "jev")
        }
        Ok(analysis) => {
            crate::provider_health::worked(&s, "sightengine").await;
            (
                Some(analysis.ai_generated),
                analysis.explicit,
                "sightengine",
            )
        }
        Err(failure) => {
            if ai_settings.provider != "none" {
                deferred = Some(failure.problem());
            }
            if ai_settings.provider != "none" && failure.asked() {
                crate::provider_health::failed(
                    &s,
                    "sightengine",
                    failure.problem(),
                    &failure.detail(),
                )
                .await;
            }
            match &verdict.photo {
                Some(p) => (Some(p.ai_generated), p.explicit, "jev"),
                None if ai_settings.provider == "none" => {
                    // Public images without the AI/nudity service and no photo reading:
                    // guideline check only, no label.
                    let result = json!({"ai_generated":null,"ai":false});
                    let id = record(&s, &a.id, &d.kind, &hashes, true, &result).await?;
                    return Ok(Json(
                        json!({"check_id":id,"ok":true,"ai":false,"ai_generated":null,"sha256s":hashes}),
                    ));
                }
                None => return Err(unavailable("sightengine", failure.problem())),
            }
        }
    };
    let ai = declared || ai_generated.is_some_and(|g| ai_settings.labels(g));
    let code = if explicit >= crate::ai_detect::EXPLICIT_AT {
        Some("image_explicit")
    } else {
        None
    };
    let result = json!({"ai_generated":ai_generated,"ai":ai,"explicit":explicit,"face":true,"by":checked_by,"code":code});
    let id = record(&s, &a.id, &d.kind, &hashes, code.is_none(), &result).await?;
    if let Some(code) = code {
        return Err(reject(code));
    }
    // Only pictures stored readable by the server can be checked again later.
    if let (Some(problem), "public" | BACKGROUND) = (deferred, d.kind.as_str()) {
        if let Err(e) = crate::ai_recheck::enqueue_picture(&s, &a.id, &d.kind, &id, problem).await {
            eprintln!("ai recheck: could not queue a picture: {}", e.detail);
        }
    }
    Ok(Json(
        json!({"check_id":id,"ok":true,"ai":ai,"ai_generated":ai_generated,"sha256s":hashes}),
    ))
}

/// The picture could not be checked. A provider that needs the owner (a used-up plan, a refused
/// key, none configured) gives `image_check_paused`: the owner is alerted and people are told the
/// checks are paused, not to keep trying. Anything else may pass: `image_check_unavailable`.
fn unavailable(provider: &str, problem: &str) -> ApiError {
    if crate::provider_health::is_persistent(provider, problem) {
        ApiError::new(503, "image_check_paused")
    } else {
        ApiError::new(503, "image_check_unavailable").retry_after(60)
    }
}

/// A passed check of this account and kind that is still fresh.
async fn passed(s: &AppState, account: &str, kind: &str, id: &str) -> Result<(Vec<String>, Value)> {
    opaque_id(id)?;
    let row: Option<(Vec<String>, Value, chrono::DateTime<chrono::Utc>)> = sqlx::query_as(
        "SELECT sha256s,result,created_at FROM image_checks WHERE id=$1 AND account_id=$2 AND kind=$3 AND ok",
    )
    .bind(id)
    .bind(account)
    .bind(kind)
    .fetch_optional(&s.pool)
    .await?;
    let (hashes, result, at) = row.ok_or_else(|| ApiError::new(409, "image_not_checked"))?;
    if at < s.now() - chrono::Duration::minutes(CHECK_MINUTES) {
        return Err(ApiError::new(409, "image_check_expired"));
    }
    Ok((hashes, result))
}

/// Owner or a connection: the outcome and hashes of a check (to verify a private image).
async fn check_record(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let row: Option<(String, String, Vec<String>, bool, Value)> =
        sqlx::query_as("SELECT account_id,kind,sha256s,ok,result FROM image_checks WHERE id=$1")
            .bind(&id)
            .fetch_optional(&s.pool)
            .await?;
    let (owner, kind, hashes, ok, result) = row.ok_or_else(ApiError::unavailable)?;
    // Group photos are verified by the group's members, who need not be connected to the
    // admin who set it; the record holds only hashes and the outcome.
    if owner != a.id && kind != "group" {
        let mut c = s.pool.acquire().await?;
        if !crate::social::connected(&mut c, &owner, &a.id).await? {
            return Err(ApiError::unavailable());
        }
    }
    // The AI label of a private background comes from here, not from the owner's card.
    Ok(Json(
        json!({"id":id,"account_id":owner,"kind":kind,"sha256s":hashes,"ok":ok,"ai":result["ai"] == true}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PublicUpload {
    check_id: String,
    variants: Vec<String>,
    /// Reposition: the same picture in a new crop (no past picture, likes kept).
    #[serde(default)]
    same_picture: bool,
}

fn object_key(account: &str, i: usize) -> String {
    format!("public-image-{account}-{i}")
}
fn background_key(account: &str, i: usize) -> String {
    format!("public-background-{account}-{i}")
}

async fn set_public(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<PublicUpload>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let (hashes, result) = passed(&s, &a.id, "public", &d.check_id).await?;
    let raw = decode_variants(&d.variants)?;
    if raw.iter().map(|b| sha(b)).collect::<Vec<_>>() != hashes {
        return Err(ApiError::new(409, "image_not_checked"));
    }
    // The picture being replaced becomes a past picture: its large variant is copied to its own
    // key first (docs/specs/profile-picture-history.md).
    let (old_id, old) = crate::profile_pictures::before_replace(&s, &a.id, "public").await?;
    let same = crate::profile_pictures::same_picture(old.as_ref(), &hashes, d.same_picture);
    let previous = match (old_id, old, same) {
        (Some(id), Some(old), false) => {
            let kept = crate::profile_pictures::keep_public_large(&s, &id, &old).await?;
            Some((id, old, kept))
        }
        _ => None,
    };
    let mut objects = vec![];
    for (i, bytes) in raw.iter().enumerate() {
        s.objects.put(&object_key(&a.id, i), bytes).await?;
        objects.push(object_key(&a.id, i));
    }
    // A picture with fewer sizes than the one it replaces: its extra objects go.
    for i in raw.len()..MAX_VARIANTS {
        let _ = s.objects.delete(&object_key(&a.id, i)).await;
    }
    // The medium's short edge when it is at the current size; none (two sizes, or a medium
    // from an app that still made ≈640 px) is backfilled (profile_image_backfill.rs).
    let medium_edge = (raw.len() == 3)
        .then(|| crate::profile_image_backfill::current_medium_edge(&raw[1], &raw[2]))
        .flatten()
        .map(|e| e as i32);
    let v: (i64,) = sqlx::query_as("INSERT INTO profile_images(account_id,kind,check_id,objects,ai_generated,ai,updated_at,medium_edge)VALUES($1,'public',$2,$3,$4,$5,$6,$7) ON CONFLICT(account_id,kind) DO UPDATE SET check_id=excluded.check_id,objects=excluded.objects,ai_generated=excluded.ai_generated,ai=excluded.ai,version=profile_images.version+1,updated_at=excluded.updated_at,medium_edge=excluded.medium_edge RETURNING version")
        .bind(&a.id).bind(&d.check_id).bind(&objects).bind(result["ai_generated"].as_f64()).bind(result["ai"] == true).bind(s.now()).bind(medium_edge)
        .fetch_one(&s.pool).await?;
    let (retired, picture) = if same {
        (
            None,
            crate::profile_pictures::current_id(&s, &a.id, "public")
                .await?
                .unwrap_or_default(),
        )
    } else {
        crate::profile_pictures::replaced(&s, &a.id, "public", previous, &d.check_id).await?
    };
    Ok(Json(
        json!({"kind":"public","version":v.0,"ai":result["ai"] == true,"retired":retired,"picture":picture}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PrivateUpload {
    check_id: String,
    /// The encrypted media objects (one per checked variant, smallest first) the client uploaded
    /// with purpose `profile`.
    object_ids: Vec<String>,
    /// For a verified person: the device's signed result that the new picture clearly shows the
    /// same person as the verified one (`crate::verification`). Without it the badge is removed.
    #[serde(default)]
    rebind: Option<crate::social::SignedPacket>,
    /// Reposition: the same picture in a new crop (no past picture, likes kept).
    #[serde(default)]
    same_picture: bool,
}

async fn set_private(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<PrivateUpload>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let (hashes, checked) = passed(&s, &a.id, "private", &d.check_id).await?;
    if d.object_ids.len() != hashes.len() {
        return Err(ApiError::invalid("invalid_image"));
    }
    for id in &d.object_ids {
        opaque_id(id)?;
    }
    let owned: i64 = sqlx::query_scalar("SELECT count(*) FROM media_objects WHERE id=ANY($1) AND owner_id=$2 AND purpose='profile' AND status='ready'")
        .bind(&d.object_ids).bind(&a.id).fetch_one(&s.pool).await?;
    if owned != d.object_ids.len() as i64 {
        return Err(ApiError::new(409, "image_upload_incomplete"));
    }
    // The picture being replaced becomes a past picture keeping only its large variant
    // (docs/specs/profile-picture-history.md). This runs before the account lock below: it may
    // insert a row that references the account.
    let (old_id, replaced) = crate::profile_pictures::before_replace(&s, &a.id, "private").await?;
    let same = crate::profile_pictures::same_picture(replaced.as_ref(), &hashes, d.same_picture);
    let mut tx = s.pool.begin().await?;
    // QR activation takes this lock too, so both flows see the latest photo and eligible contacts.
    crate::social::account(&mut tx, &a.id, true).await?;
    // The picture being replaced (for keeping a verified one for "Restore previous picture").
    let old: Option<(String, Vec<String>, Vec<String>)> = sqlx::query_as(
        "SELECT p.check_id, p.objects, c.sha256s FROM profile_images p JOIN image_checks c ON c.id=p.check_id
         WHERE p.account_id=$1 AND p.kind='private'",
    )
    .bind(&a.id)
    .fetch_optional(&mut *tx)
    .await?;
    let v: (i64,) = sqlx::query_as("INSERT INTO profile_images(account_id,kind,check_id,objects,updated_at)VALUES($1,'private',$2,$3,$4) ON CONFLICT(account_id,kind) DO UPDATE SET check_id=excluded.check_id,objects=excluded.objects,version=profile_images.version+1,updated_at=excluded.updated_at RETURNING version")
        .bind(&a.id).bind(&d.check_id).bind(&d.object_ids).bind(s.now())
        .fetch_one(&mut *tx).await?;
    // Contacts are asked only about a picture without App Attest proof (a web upload): an
    // official Apple build's on-device check is trusted fully.
    if checked["local_check"] != "attested" {
        crate::photo_confirmation::schedule(&mut tx, &a.id, s.now()).await?;
    }
    tx.commit().await?;
    // A new private image: an earlier verification no longer describes it, unless it carries the
    // same large picture (a legacy picture re-registered in three sizes by the owner's device) or
    // the device signed that it clearly shows the same person.
    let outcome =
        crate::verification::picture_replaced(&s, &a, old, &d.check_id, &hashes, d.rebind.as_ref())
            .await?;
    let (retired, picture) = match (old_id, replaced, same) {
        (Some(id), Some(old), false) => {
            let kept: Vec<String> = old.objects.last().cloned().into_iter().collect();
            let smaller = old.objects[..old.objects.len().saturating_sub(1)].to_vec();
            let r = crate::profile_pictures::replaced(
                &s,
                &a.id,
                "private",
                Some((id, old, kept)),
                &d.check_id,
            )
            .await?;
            // Its small and medium variants go (unless a kept verified picture still needs them).
            crate::profile_pictures::purge_unreferenced(&s, &smaller).await?;
            r
        }
        (_, _, true) => (
            None,
            crate::profile_pictures::current_id(&s, &a.id, "private")
                .await?
                .unwrap_or_default(),
        ),
        _ => crate::profile_pictures::replaced(&s, &a.id, "private", None, &d.check_id).await?,
    };
    Ok(Json(json!({
        "kind": "private",
        "version": v.0,
        "verification": outcome["verification"],
        "previous": outcome["previous"],
        "retired": retired,
        "picture": picture,
    })))
}

async fn remove(s: &AppState, account: &str, kind: &str) -> Result<()> {
    if kind == "public" || kind == "private" {
        crate::profile_pictures::removed(s, account, kind).await?;
    }
    let objects: Option<Vec<String>> = sqlx::query_scalar(
        "DELETE FROM profile_images WHERE account_id=$1 AND kind=$2 RETURNING objects",
    )
    .bind(account)
    .bind(kind)
    .fetch_optional(&s.pool)
    .await?;
    if kind == "public" || kind == BACKGROUND {
        for o in objects.into_iter().flatten() {
            let _ = s.objects.delete(&o).await;
        }
    } else if kind == PRIVATE_BACKGROUND {
        // The encrypted blobs go at once, not after the unreferenced-media day.
        crate::media::purge(s, &objects.unwrap_or_default()).await?;
    }
    Ok(())
}
async fn remove_public(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    remove(&s, &a.id, "public").await?;
    Ok(Json(json!({"removed":"public"})))
}
async fn remove_private(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    remove(&s, &a.id, "private").await?;
    crate::verification::invalidate(&s, &a.id).await?;
    crate::verification::forget_previous(&s, &a.id).await?;
    Ok(Json(json!({"removed":"private"})))
}
/// Bring back the kept previous private picture (and its badge, if it had one that still counts).
async fn restore_private(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    // The picture shown until now becomes a past picture; the restored one is current again.
    let (old_id, replaced) = crate::profile_pictures::before_replace(&s, &a.id, "private").await?;
    let mut out = crate::verification::restore_previous(&s, &a.id).await?;
    let restored: String = sqlx::query_scalar(
        "SELECT check_id FROM profile_images WHERE account_id=$1 AND kind='private'",
    )
    .bind(&a.id)
    .fetch_one(&s.pool)
    .await?;
    let previous = match (old_id, replaced) {
        (Some(id), Some(old)) if old.check_id != restored => {
            let kept: Vec<String> = old.objects.last().cloned().into_iter().collect();
            Some((id, old, kept))
        }
        _ => None,
    };
    let smaller: Vec<String> = previous
        .as_ref()
        .map(|(_, old, _)| old.objects[..old.objects.len().saturating_sub(1)].to_vec())
        .unwrap_or_default();
    let (retired, picture) =
        crate::profile_pictures::replaced(&s, &a.id, "private", previous, &restored).await?;
    crate::profile_pictures::purge_unreferenced(&s, &smaller).await?;
    out["kind"] = json!("private");
    out["retired"] = json!(retired);
    out["picture"] = json!(picture);
    Ok(Json(out))
}

#[derive(Deserialize)]
struct SizeQuery {
    #[serde(default)]
    size: Option<String>,
}

/// Which stored variant serves a requested size (docs/specs/profile-images.md "Sizes"):
/// `small` (alias `thumb`, older clients) the first, `large` (and no size) the last, `medium` the
/// middle one of three. A picture saved before the three sizes has two variants (≈480 and
/// ≈1280 px): small is its thumb, medium and large are its large one.
pub fn variant_index(size: Option<&str>, count: usize) -> usize {
    let last = count.saturating_sub(1);
    match size {
        Some("small" | "thumb") => 0,
        Some("medium") if count >= 3 => 1,
        _ => last,
    }
}

/// The published profile image, including for signed-out visitors:
/// `size=small|medium|large` (`thumb` = small).
async fn public_image(
    State(s): State<AppState>,
    Path(id): Path<String>,
    Query(q): Query<SizeQuery>,
) -> Result<Response> {
    opaque_id(&id)?;
    let objects: Option<Vec<String>> = sqlx::query_scalar(
        "SELECT objects FROM profile_images WHERE account_id=$1 AND kind='public'",
    )
    .bind(&id)
    .fetch_optional(&s.pool)
    .await?;
    let objects = objects.ok_or_else(ApiError::unavailable)?;
    let key = objects.get(variant_index(q.size.as_deref(), objects.len()));
    let bytes = s
        .objects
        .get(key.ok_or_else(ApiError::unavailable)?)
        .await?;
    let mime = if bytes.starts_with(b"RIFF") {
        "image/webp"
    } else {
        "image/jpeg"
    };
    Response::builder()
        .header(header::CONTENT_TYPE, mime)
        .body(Body::from(bytes))
        .map_err(|_| ApiError::new(500, "internal_error"))
}

/// Which images a person has (public: version and AI label; private: whether one exists).
async fn meta(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let viewer = current_device(&s, &h).await?;
    opaque_id(&id)?;
    type Row = (String, i64, bool, Option<f64>, Option<Value>, i32, String);
    let rows: Vec<Row> = sqlx::query_as(
        "SELECT kind,version,ai,ai_generated,crop,coalesce(cardinality(objects),0),check_id FROM profile_images WHERE account_id=$1",
    )
    .bind(&id)
    .fetch_all(&s.pool)
    .await?;
    let mut out =
        json!({"public":null,"private":false,"background":null,"private_background":false});
    // The check ids of the current private picture and background: an own device or a
    // connection holding older keys (another device replaced them; the old blobs are gone)
    // knows it must take the newer keys first instead of showing something else.
    let mut checks = json!({"private_check":null,"private_background_check":null});
    for (kind, version, ai, score, crop, sizes, check_id) in rows {
        if kind == BACKGROUND {
            out["background"] = json!({"version":version,"ai":ai,"crop":crop});
        }
        match kind.as_str() {
            // `sizes`: 3 (small, medium, large) or 2 for a picture saved before the three sizes.
            "public" => {
                out["public"] =
                    json!({"version":version,"ai":ai,"ai_generated":score,"sizes":sizes})
            }
            "private" => {
                out["private"] = json!(true);
                checks["private_check"] = json!(check_id);
            }
            PRIVATE_BACKGROUND => {
                out["private_background"] = json!(true);
                checks["private_background_check"] = json!(check_id);
            }
            _ => {}
        }
    }
    // Profile verification belongs to the private image: only the owner and active connections
    // (the people who can see that image) learn about it.
    out["verified"] = Value::Null;
    if out["private"] == true || out["private_background"] == true {
        let allowed = viewer.id == id || {
            let mut c = s.pool.acquire().await?;
            crate::social::connected(&mut c, &id, &viewer.id).await?
        };
        if allowed {
            if out["private"] == true {
                out["confirmation"] =
                    crate::photo_confirmation::profile(&s, &id, &viewer.id).await?;
            }
            out["private_check"] = checks["private_check"].take();
            out["private_background_check"] = checks["private_background_check"].take();
        }
    } else if viewer.id == id {
        // The owner always learns that there is none (a removal on another device).
        out["private_check"] = Value::Null;
        out["private_background_check"] = Value::Null;
    }
    Ok(Json(out))
}

/// A clear, recognisable face: the largest must be wide enough and certain enough.
pub fn face_ok(faces: &[(f64, f64, f64)]) -> bool {
    faces
        .iter()
        .any(|(w, _, p)| *w >= FACE_MIN_WIDTH && *p >= FACE_MIN_PROB)
}

// ---- profile backgrounds ---------------------------------------------------------------------

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PublicBackgroundUpload {
    check_id: String,
    /// The card (≈640 px) and header (≈1600 px) variants of the same picture.
    variants: Vec<String>,
    crop: Value,
}

async fn set_public_background(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<PublicBackgroundUpload>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    if !valid_crop(&d.crop) {
        return Err(ApiError::invalid("invalid_crop"));
    }
    let (hashes, result) = passed(&s, &a.id, BACKGROUND, &d.check_id).await?;
    let raw = decode_variants(&d.variants)?;
    if raw.iter().map(|b| sha(b)).collect::<Vec<_>>() != hashes {
        return Err(ApiError::new(409, "image_not_checked"));
    }
    let mut objects = vec![];
    for (i, bytes) in raw.iter().enumerate() {
        s.objects.put(&background_key(&a.id, i), bytes).await?;
        objects.push(background_key(&a.id, i));
    }
    let v: (i64,) = sqlx::query_as("INSERT INTO profile_images(account_id,kind,check_id,objects,ai_generated,ai,crop,updated_at)VALUES($1,$2,$3,$4,$5,$6,$7,$8) ON CONFLICT(account_id,kind) DO UPDATE SET check_id=excluded.check_id,objects=excluded.objects,ai_generated=excluded.ai_generated,ai=excluded.ai,crop=excluded.crop,version=profile_images.version+1,updated_at=excluded.updated_at RETURNING version")
        .bind(&a.id).bind(BACKGROUND).bind(&d.check_id).bind(&objects).bind(result["ai_generated"].as_f64()).bind(result["ai"] == true).bind(&d.crop).bind(s.now())
        .fetch_one(&s.pool).await?;
    Ok(Json(
        json!({"kind":BACKGROUND,"version":v.0,"ai":result["ai"] == true,"crop":d.crop}),
    ))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CropUpdate {
    crop: Value,
}

/// Reposition the public background: only the visible areas change (no new check).
async fn set_public_background_crop(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<CropUpdate>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if !valid_crop(&d.crop) {
        return Err(ApiError::invalid("invalid_crop"));
    }
    let v: Option<i64> = sqlx::query_scalar("UPDATE profile_images SET crop=$3,version=version+1,updated_at=$4 WHERE account_id=$1 AND kind=$2 RETURNING version")
        .bind(&a.id).bind(BACKGROUND).bind(&d.crop).bind(s.now())
        .fetch_optional(&s.pool).await?;
    let v = v.ok_or_else(ApiError::unavailable)?;
    Ok(Json(json!({"kind":BACKGROUND,"version":v,"crop":d.crop})))
}

async fn set_private_background(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<PrivateUpload>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let (hashes, _) = passed(&s, &a.id, PRIVATE_BACKGROUND, &d.check_id).await?;
    if d.object_ids.len() != hashes.len() {
        return Err(ApiError::invalid("invalid_image"));
    }
    for id in &d.object_ids {
        opaque_id(id)?;
    }
    let owned: i64 = sqlx::query_scalar("SELECT count(*) FROM media_objects WHERE id=ANY($1) AND owner_id=$2 AND purpose='profile' AND status='ready'")
        .bind(&d.object_ids).bind(&a.id).fetch_one(&s.pool).await?;
    if owned != d.object_ids.len() as i64 {
        return Err(ApiError::new(409, "image_upload_incomplete"));
    }
    let previous: Option<Vec<String>> =
        sqlx::query_scalar("SELECT objects FROM profile_images WHERE account_id=$1 AND kind=$2")
            .bind(&a.id)
            .bind(PRIVATE_BACKGROUND)
            .fetch_optional(&s.pool)
            .await?;
    let v: (i64,) = sqlx::query_as("INSERT INTO profile_images(account_id,kind,check_id,objects,updated_at)VALUES($1,$2,$3,$4,$5) ON CONFLICT(account_id,kind) DO UPDATE SET check_id=excluded.check_id,objects=excluded.objects,version=profile_images.version+1,updated_at=excluded.updated_at RETURNING version")
        .bind(&a.id).bind(PRIVATE_BACKGROUND).bind(&d.check_id).bind(&d.object_ids).bind(s.now())
        .fetch_one(&s.pool).await?;
    // The replaced encrypted blobs are deleted at once.
    let stale: Vec<String> = previous
        .unwrap_or_default()
        .into_iter()
        .filter(|o| !d.object_ids.contains(o))
        .collect();
    crate::media::purge(&s, &stale).await?;
    Ok(Json(json!({"kind":PRIVATE_BACKGROUND,"version":v.0})))
}

async fn remove_public_background(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    remove(&s, &a.id, BACKGROUND).await?;
    Ok(Json(json!({"removed":BACKGROUND})))
}
async fn remove_private_background(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    remove(&s, &a.id, PRIVATE_BACKGROUND).await?;
    Ok(Json(json!({"removed":PRIVATE_BACKGROUND})))
}

/// The public background, like the public picture also for signed-out visitors (the People
/// directory shows it on cards): `size=card|header`.
async fn public_background(
    State(s): State<AppState>,
    Path(id): Path<String>,
    Query(q): Query<SizeQuery>,
) -> Result<Response> {
    opaque_id(&id)?;
    let objects: Option<Vec<String>> =
        sqlx::query_scalar("SELECT objects FROM profile_images WHERE account_id=$1 AND kind=$2")
            .bind(&id)
            .bind(BACKGROUND)
            .fetch_optional(&s.pool)
            .await?;
    let objects = objects.ok_or_else(ApiError::unavailable)?;
    let i = if matches!(q.size.as_deref(), Some("card" | "thumb")) {
        0
    } else {
        objects.len() - 1
    };
    let bytes = s.objects.get(&objects[i]).await?;
    let mime = if bytes.starts_with(b"RIFF") {
        "image/webp"
    } else {
        "image/jpeg"
    };
    Response::builder()
        .header(header::CONTENT_TYPE, mime)
        .body(Body::from(bytes))
        .map_err(|_| ApiError::new(500, "internal_error"))
}

#[cfg(test)]
mod tests {
    use super::variant_index;

    #[test]
    fn sizes_pick_the_right_variant_and_legacy_pictures_their_best_copy() {
        // Three sizes: small, medium, large (no size: large).
        for (size, i) in [
            (Some("small"), 0),
            (Some("thumb"), 0),
            (Some("medium"), 1),
            (Some("large"), 2),
            (None, 2),
            (Some("other"), 2),
        ] {
            assert_eq!(variant_index(size, 3), i, "{size:?}");
        }
        // A legacy picture (thumb ≈480, large ≈1280): medium and large are its large one.
        for (size, i) in [
            (Some("small"), 0),
            (Some("thumb"), 0),
            (Some("medium"), 1),
            (Some("large"), 1),
        ] {
            assert_eq!(variant_index(size, 2), i, "{size:?}");
        }
        assert_eq!(variant_index(Some("medium"), 1), 0);
    }
}
