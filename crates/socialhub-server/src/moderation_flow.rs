//! Moderation of stored content: public posts before anyone else sees them, and reported
//! content (see `reports.rs`). The provider call itself lives in `moderation.rs`.
//!
//! A public post is created as `pending_moderation` and checked right away: text, every image
//! (decrypted with the key in its plaintext payload, re-encoded at most 1568 px) and, for a
//! video, its poster frame and keyframes. Outcomes: `published`, `blocked` (the author sees
//! the reason) or `held` (a person reviews it). If the checker is unavailable the post stays
//! pending; maintenance retries it. Nothing pending is ever shown to others.
use crate::{
    error::Result,
    moderation::{self, Image, Input, Outcome, Verdict},
    security::opaque_id,
    state::AppState,
};
use serde_json::{json, Value};
use std::collections::BTreeSet;

/// Largest image the server decrypts for a check (bigger images are checked by preview).
const MAX_CHECKED_IMAGE: u64 = 20 * 1024 * 1024;
/// Keyframes a public video may carry (the apps send 4).
pub const MAX_KEYFRAMES: usize = 4;
/// Images per model call (TypeSafe accepts at most 4).
const IMAGES_PER_CALL: usize = 4;

pub(crate) fn manifest_ids(m: &Value, out: &mut Vec<String>) {
    if let Some(id) = m["object_id"].as_str() {
        out.push(id.to_owned());
    }
    for field in ["preview", "feed", "poster", "document"] {
        if m[field].is_object() {
            manifest_ids(&m[field], out);
        }
    }
    for k in m["keyframes"].as_array().into_iter().flatten() {
        manifest_ids(k, out);
    }
}

fn manifest_shape(m: &Value) -> bool {
    m.is_object()
        && m["object_id"]
            .as_str()
            .is_some_and(|id| opaque_id(id).is_ok())
        && m["key"].is_string()
        && m["prefix"].is_string()
        && m["size"].is_u64()
        && m["context"]["object_id"] == m["object_id"]
}

pub(crate) fn positive_provenance(flag: &Value) -> bool {
    flag["version"] == 1 && matches!(flag["source"].as_str(), Some("c2pa" | "iptc"))
}

fn provenance_declared(m: &Value) -> bool {
    m["document"].is_null()
        && positive_provenance(&m["ai_provenance"])
        && m["mime"]
            .as_str()
            .is_some_and(|mime| mime.starts_with("image/") || mime.starts_with("video/"))
}

fn plain_manifest(m: &Value) -> bool {
    manifest_shape(m)
        && m["mime"]
            .as_str()
            .is_some_and(|t| t.starts_with("image/") || t.starts_with("video/"))
}

/// A public post's audio clip (docs/specs/posting.md "Audio clips"): canonical 16 kHz mono PCM
/// WAV of up to three minutes (the core's `POST_AUDIO_SAMPLES`), a top-level item without
/// variants. It never goes to an outside service: the server transcribes it itself
/// (audio_moderation.rs) and only that text is checked.
pub(crate) const MAX_PUBLIC_AUDIO_BYTES: u64 = 5_760_044;

pub(crate) fn audio_item(m: &Value) -> bool {
    m["mime"] == "audio/wav"
}

fn audio_manifest(m: &Value) -> bool {
    manifest_shape(m)
        && audio_item(m)
        && m["size"]
            .as_u64()
            .is_some_and(|size| size > 44 && size <= MAX_PUBLIC_AUDIO_BYTES)
        && [
            "preview",
            "feed",
            "poster",
            "document",
            "keyframes",
            "ai_provenance",
        ]
        .iter()
        .all(|field| m[field].is_null())
}

fn document_shape(m: &Value) -> bool {
    manifest_shape(m)
        && m["scope"] == "post"
        && m["size"]
            .as_u64()
            .is_some_and(|size| size > 0 && size <= socialhub_media_meta::files::MAX_DOCUMENT_BYTES)
        && m["filename"].as_str().is_some_and(|name| {
            name.chars().count() <= 120
                && !name.starts_with('.')
                && !name
                    .chars()
                    .any(|c| c.is_control() || ['/', '\\', ':', '"'].contains(&c))
        })
        && ["preview", "feed", "poster", "document", "keyframes"]
            .iter()
            .all(|field| m[field].is_null())
}

/// Run before a public post can publish, including development fixtures and audience changes.
pub(crate) async fn validate_public_documents(state: &AppState, media: &Value) -> Result<()> {
    use socialhub_media_meta::files::{public_document_mime, MAX_DOCUMENT_BYTES};
    for doc in media
        .as_array()
        .into_iter()
        .flatten()
        .map(|m| &m["document"])
        .filter(|d| !d.is_null())
    {
        if !document_shape(doc) {
            return Err(crate::error::ApiError::invalid(
                "invalid_document_attachment",
            ));
        }
        let bytes = crate::media::decrypt_disclosed(state, doc, MAX_DOCUMENT_BYTES).await?;
        let mime = public_document_mime(doc["filename"].as_str().unwrap_or_default(), &bytes);
        if mime.is_none() || mime != doc["mime"].as_str() {
            return Err(crate::error::ApiError::invalid(
                "unsupported_public_document",
            ));
        }
    }
    Ok(())
}

/// Public media: up to eight photos or one video, each a plaintext manifest (the key is
/// public like the text), exactly matching the referenced uploads. A video brings a poster
/// frame and up to four keyframes, all images, so it can be checked without decoding video.
pub fn valid_public_media(media: &Value, refs: &[String]) -> bool {
    valid_public_media_kind(media, refs, 8, false, true, true)
}

/// The same checks with an item limit; `mixed`: photos and videos together (projects, up to
/// ten; docs/specs/events-projects.md). Posts carry photos or one video.
pub fn valid_public_media_with(media: &Value, refs: &[String], max: usize, mixed: bool) -> bool {
    valid_public_media_kind(media, refs, max, mixed, false, false)
}

fn valid_public_media_kind(
    media: &Value,
    refs: &[String],
    max: usize,
    mixed: bool,
    documents: bool,
    audio: bool,
) -> bool {
    let Some(items) = media.as_array() else {
        return false;
    };
    // A post's clip sits beside its photos or video (posts only; never events or projects).
    let audios = items.iter().filter(|m| audio_item(m)).count();
    let visual = items.len() - audios;
    let videos = items
        .iter()
        .filter(|m| m["mime"].as_str().is_some_and(|t| t.starts_with("video/")))
        .count();
    if items.is_empty()
        || visual > max
        || audios > usize::from(audio)
        || (!mixed && videos > 0 && visual != 1)
    {
        return false;
    }
    let mut ids = vec![];
    for m in items {
        if audio_item(m) {
            if !audio_manifest(m) {
                return false;
            }
            manifest_ids(m, &mut ids);
            continue;
        }
        if !plain_manifest(m) {
            return false;
        }
        let video = m["mime"].as_str().is_some_and(|t| t.starts_with("video/"));
        if !m["document"].is_null()
            && (!documents || m["mime"] != "image/jpeg" || !document_shape(&m["document"]))
        {
            return false;
        }

        for field in ["preview", "feed", "poster"] {
            if m[field].is_object()
                && (!plain_manifest(&m[field])
                    || !m[field]["mime"]
                        .as_str()
                        .is_some_and(|t| t.starts_with("image/")))
            {
                return false;
            }
        }
        if !video && m["poster"].is_object() {
            return false;
        }
        let keyframes = m["keyframes"].as_array().map(Vec::len).unwrap_or(0);
        // Clients send four keyframes; each is checked at Sightengine, so more would raise a
        // video's cost (docs/specs/subscriptions.md "Unit costs").
        if video && (!m["preview"].is_object() || keyframes > MAX_KEYFRAMES) {
            return false;
        }
        if !video && !m["keyframes"].is_null() {
            return false;
        }
        for k in m["keyframes"].as_array().into_iter().flatten() {
            if !plain_manifest(k) || !k["mime"].as_str().is_some_and(|t| t.starts_with("image/")) {
                return false;
            }
        }
        manifest_ids(m, &mut ids);
    }
    let a: BTreeSet<_> = ids.iter().collect();
    let b: BTreeSet<_> = refs.iter().collect();
    a.len() == ids.len() && a == b
}

/// Every image of a public post's media, decoded once: all variants of a photo (thumb, feed,
/// full) and of a video's poster (thumb, feed, full) plus its keyframes.
pub struct Collected {
    /// What the guideline check sees: every variant and keyframe.
    pub images: Vec<Image>,
    /// What AI detection sees, per media item: one photo variant, or a video's poster and
    /// keyframes.
    pub ai: Vec<(usize, Vec<Image>)>,
    /// A variant does not look like the others (a clean thumbnail over a different full image).
    pub mismatch: bool,
    /// The guideline check's images per media item (for telling the author which one broke
    /// the guidelines).
    pub items: Vec<Vec<Image>>,
    /// Items with a positive producer declaration or an older app's AI export marker.
    /// Both can add a label without using the provider to score the item.
    pub declared: Vec<usize>,
}

/// 64-bit difference hash: robust to resizing and re-encoding, sensitive to a different picture.
pub fn dhash(img: &image::DynamicImage) -> u64 {
    let small = img
        .resize_exact(9, 8, image::imageops::FilterType::Triangle)
        .to_luma8();
    let mut bits = 0u64;
    for y in 0..8 {
        for x in 0..8 {
            bits <<= 1;
            if small.get_pixel(x, y)[0] > small.get_pixel(x + 1, y)[0] {
                bits |= 1;
            }
        }
    }
    bits
}
/// Variants of one picture differ by at most this many of 64 hash bits.
pub const VARIANT_DISTANCE: u32 = 12;

/// Decrypt and decode every image of the media list (manifests whose keys the server holds).
/// `None` when an image cannot be decrypted or decoded (the content then needs a person).
pub async fn collect(state: &AppState, media: &Value) -> Option<Collected> {
    let mut out = Collected {
        images: vec![],
        ai: vec![],
        mismatch: false,
        items: vec![],
        declared: vec![],
    };
    for (index, m) in media.as_array().into_iter().flatten().enumerate() {
        if audio_item(m) {
            // Never an image check or an outside service: the server's own transcript is checked
            // (audio_moderation.rs). `items` stays aligned with the media indexes.
            out.items.push(vec![]);
            continue;
        }
        let first = out.images.len();
        let mime = m["mime"].as_str().unwrap_or("");
        let video = mime.starts_with("video/");
        // The variants that must show the same picture.
        let mut group: Vec<(&str, &Value)> = vec![];
        if !video && m["size"].as_u64() <= Some(MAX_CHECKED_IMAGE) {
            group.push(("full", m));
        }
        for field in ["preview", "feed", "poster"] {
            if m[field].is_object() {
                group.push((field, &m[field]));
            }
        }
        if group.is_empty() {
            return None;
        }
        let mut decoded = vec![];
        for (name, source) in group {
            let bytes = crate::media::decrypt_disclosed(state, source, MAX_CHECKED_IMAGE)
                .await
                .ok()?;
            let img = crate::image_limits::decode(&bytes)?;
            if socialhub_media_meta::declares_ai(&bytes) && !out.declared.contains(&index) {
                out.declared.push(index);
            }
            decoded.push((name, dhash(&img), bytes));
        }
        if provenance_declared(m) && !out.declared.contains(&index) {
            out.declared.push(index);
        }
        let reference = decoded[0].1;
        if decoded
            .iter()
            .any(|(_, h, _)| (h ^ reference).count_ones() > VARIANT_DISTANCE)
        {
            out.mismatch = true;
        }
        // AI detection sees one picture per photo or poster: the feed variant, else the largest.
        let ai_pick = decoded
            .iter()
            .position(|(name, _, _)| *name == "feed")
            .unwrap_or(0);
        let mut ai = vec![];
        for (i, (_, _, bytes)) in decoded.iter().enumerate() {
            let r = moderation::rendition(bytes)?;
            if i == ai_pick {
                ai.push(r.clone());
            }
            out.images.push(r);
        }
        for k in m["keyframes"].as_array().into_iter().flatten() {
            let bytes = crate::media::decrypt_disclosed(state, k, MAX_CHECKED_IMAGE)
                .await
                .ok()?;
            let r = moderation::rendition(&bytes)?;
            if video {
                ai.push(r.clone());
            }
            out.images.push(r);
        }
        out.ai.push((index, ai));
        out.items.push(out.images[first..].to_vec());
    }
    Some(out)
}

/// Which parts of a blocked post broke the guidelines, so the composer can say exactly what
/// to change (owner decision, 30 Nov 2026): `{text: bool, media: [index]}`. Each part is checked
/// on its own (text without images, each media item without text); only blocked posts pay for
/// these extra calls. When no part is blocked on its own (only the combination is), the text is
/// named if there is any, else every media item. A provider error names the text and all media.
async fn flagged_parts(
    state: &AppState,
    context: &'static str,
    text: &str,
    items: &[Vec<Image>],
) -> Value {
    let everything =
        || json!({"text": !text.trim().is_empty(), "media": (0..items.len()).collect::<Vec<_>>()});
    if items.is_empty() {
        return json!({"text": true, "media": []});
    }
    let blocked = |v: Result<Verdict>| v.map(|v| v.outcome == Outcome::Block);

    let text_blocked = if text.trim().is_empty() {
        Ok(false)
    } else {
        blocked(check(state, context, text, vec![]).await)
    };
    let mut media = vec![];
    for (index, images) in items.iter().enumerate() {
        if images.is_empty() {
            continue;
        }
        match blocked(check(state, context, "", images.clone()).await) {
            Ok(true) => media.push(index),
            Ok(false) => {}
            Err(_) => return everything(),
        }
    }
    match text_blocked {
        Err(_) => everything(),
        Ok(false) if media.is_empty() => everything(),
        Ok(text) => json!({"text": text, "media": media}),
    }
}

/// The images a check looks at (every variant and keyframe), for reports.
pub async fn images(state: &AppState, media: &Value) -> Option<Vec<Image>> {
    collect(state, media).await.map(|c| c.images)
}

/// Check text and images, several model calls when there are more than four images; the most
/// severe outcome wins. `Err` when the provider could not answer.
pub async fn check(
    state: &AppState,
    context: &'static str,
    text: &str,
    images: Vec<Image>,
) -> Result<Verdict> {
    let s = &state.settings.moderation;
    let groups: Vec<Vec<Image>> = if images.is_empty() {
        vec![vec![]]
    } else {
        images
            .chunks(IMAGES_PER_CALL)
            .map(<[Image]>::to_vec)
            .collect()
    };
    let mut worst: Option<Verdict> = None;
    let (mut calls, mut latency, mut promotion) = (0, 0, None::<bool>);
    // Profile photos: the strictest reading over all groups (highest AI and explicit, lowest face).
    let mut photo: Option<moderation::PhotoSignals> = None;
    for group in groups {
        let v = moderation::check(
            s,
            &Input {
                context,
                text: text.into(),
                images: group,
            },
        )
        .await?;
        calls += v.calls;
        latency += v.latency_ms;
        if let Some(p) = v.paid_promotion {
            promotion = Some(promotion.unwrap_or(false) || p);
        }
        if let Some(p) = &v.photo {
            photo = Some(match photo {
                None => p.clone(),
                Some(q) => moderation::PhotoSignals {
                    ai_generated: q.ai_generated.max(p.ai_generated),
                    explicit: q.explicit.max(p.explicit),
                    clear_face: q.clear_face.min(p.clear_face),
                },
            });
        }
        let rank = |o: Outcome| match o {
            Outcome::Allow => 0,
            Outcome::Review => 1,
            Outcome::Block => 2,
        };
        if worst
            .as_ref()
            .is_none_or(|w| rank(v.outcome) > rank(w.outcome))
        {
            worst = Some(v);
        }
    }
    let mut v = worst.expect("at least one group");
    v.calls = calls;
    v.latency_ms = latency;
    v.paid_promotion = promotion;
    v.photo = photo;
    Ok(v)
}

/// Check one pending public post and store the outcome: `(status, moderation)`.
pub async fn moderate_post(state: &AppState, id: &str) -> Result<(String, Value)> {
    moderate_post_nudged(state, id, false).await
}

/// Like [`moderate_post`]; with `nudge`, a new public post the model thinks is paid promotion
/// and whose author has not said whether it is a paid partnership waits for that answer
/// (`awaiting_paid_answer`, shown to nobody else; `PUT /posts/{id}/paid-partnership` then
/// publishes it with the outcome it already has: no second check). Never a block or a strike.
pub async fn moderate_post_nudged(
    state: &AppState,
    id: &str,
    nudge: bool,
) -> Result<(String, Value)> {
    let row: Option<(String, Value, bool, String, String, String, bool)> = sqlx::query_as(
        "SELECT status,payload,parent_id IS NOT NULL,kind,visibility,author_id,scheduled_at IS NOT NULL FROM posts WHERE id=$1",
    )
    .bind(id)
    .fetch_optional(&state.pool)
    .await?;
    let Some((status, stored_payload, comment, kind, visibility, author, scheduled)) = row else {
        return Err(crate::error::ApiError::unavailable());
    };
    // Public comments have their own, stricter spam rules (no self-promotion).
    let context = if comment {
        "public_comment"
    } else {
        "public_post"
    };
    if status != "pending_moderation" {
        let m: Option<Value> = sqlx::query_scalar("SELECT moderation FROM posts WHERE id=$1")
            .bind(id)
            .fetch_one(&state.pool)
            .await?;
        return Ok((status, m.unwrap_or(Value::Null)));
    }
    // Posts: the text. Events and projects: title, description, address and links as well.
    // An address only attendees will see is checked too.
    let payload = {
        let mut c = state.pool.acquire().await?;
        crate::gatherings::with_place(&mut c, id, &stored_payload).await?
    };
    let mut text_owned = crate::gatherings::moderation_text(&payload);
    for filename in payload["media"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|m| m["document"]["filename"].as_str())
    {
        text_owned.push('\n');
        text_owned.push_str(filename);
    }
    // The clip's transcript as the author edited it is shown with the post: checked as text.
    for transcript in payload["media"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|m| audio_item(m))
        .filter_map(|m| m["transcript"]["text"].as_str())
    {
        text_owned.push('\n');
        text_owned.push_str(transcript);
    }
    let text = text_owned.as_str();
    let collected = collect(state, &payload["media"]).await;
    if collected.as_ref().is_some_and(|c| c.mismatch) {
        // A malicious client: a clean variant over a different picture. Not published, gone.
        discard_post(state, id).await?;
        return Err(crate::error::ApiError::invalid("media_variants_mismatch"));
    }
    let ai_items = collected.as_ref().map(|c| c.ai.clone()).unwrap_or_default();
    let declared = collected
        .as_ref()
        .map(|c| c.declared.clone())
        .unwrap_or_default();
    // Visual media only: an audio clip has its own check below.
    let public_media = visibility == "public"
        && payload["media"]
            .as_array()
            .is_some_and(|items| items.iter().any(|m| !audio_item(m)));
    let beta = !scheduled
        && state.settings.beta_media_exception()
        && !comment
        && kind == "post"
        && public_media;
    if public_media
        && collected
            .as_ref()
            .is_none_or(|media| media.images.is_empty())
    {
        let cause = if beta {
            "beta_jev_unavailable"
        } else {
            "csam_unavailable"
        };
        return still_pending(state, id, cause).await;
    }
    // Known CSAM: delete the content, record the match and suspend the account (csam.rs).
    if let Some(c) = collected.as_ref().filter(|_| public_media && !beta) {
        let outcome =
            crate::csam::check_public_media(state, &payload["media"], c.images.clone()).await;
        if outcome.matched {
            crate::csam::handle_match(
                state,
                &crate::csam::Subject {
                    account: &author,
                    context: "public_post",
                    reference: id,
                },
                &outcome,
            )
            .await?;
            // Never stored: the post and every uploaded object of it are deleted at once.
            let refs: Vec<String> =
                sqlx::query_scalar("SELECT object_id FROM post_media WHERE post_id=$1")
                    .bind(id)
                    .fetch_all(&state.pool)
                    .await?;
            discard_post(state, id).await?;
            crate::media::purge(state, &refs).await?;
            return Err(crate::error::ApiError::invalid("media_not_allowed"));
        }
        if outcome.unavailable {
            return still_pending(state, id, "csam_unavailable").await;
        }
    }
    let item_images = collected
        .as_ref()
        .map(|c| c.items.clone())
        .unwrap_or_default();
    let verdict = match collected.map(|c| c.images) {
        Some(images) => check(state, context, text, images).await,
        None => Ok(Verdict {
            outcome: Outcome::Review,
            category: "none".into(),
            reason: "Its media could not be checked automatically, so a person will review it."
                .into(),
            violation: 0.0,
            provider: "server".into(),
            latency_ms: 0,
            calls: 0,
            paid_promotion: None,
            photo: None,
        }),
    };
    // Explicit nudity (swimwear and the like are fine: not allowed otherwise) and AI generation,
    // in one Sightengine pass over the public media. When Sightengine can't answer (down, out of
    // quota, slow, or failing moments ago), nobody waits for it: Jev reads the same pictures for
    // nudity, synchronously, and the AI check goes to the recheck queue (ai_recheck.rs).
    let mut media_pass = None;
    // Neither Sightengine nor Jev could read the pictures for nudity: unknown, never "not
    // explicit" (owner, 6 Dec 2026). The post is held and rechecked once Sightengine answers.
    let mut nudity_unknown = false;
    let verdict = match verdict {
        Ok(v) if v.outcome != Outcome::Block => {
            // In beta Jev owns both safety decisions, independently of the AI label.
            let beta_explicit = if beta {
                match jev_beta_safety(state, &author, &ai_items).await {
                    Some(explicit) => explicit,
                    None => return still_pending(state, id, "beta_jev_unavailable").await,
                }
            } else {
                false
            };
            let pass = media_pass_of(
                state,
                &author,
                &payload["media"],
                &ai_items,
                &declared,
                beta,
            )
            .await;
            let scheduled_explicit = if scheduled && public_media {
                match jev_explicit(state, &ai_items).await {
                    Some(explicit) => explicit,
                    None => return still_pending(state, id, "jev_unavailable").await,
                }
            } else {
                false
            };
            if scheduled && pass.deferred.is_some() {
                return still_pending(state, id, "sightengine_unavailable").await;
            }
            let declared_explicit = if beta || scheduled {
                false // Jev already read the complete set.
            } else {
                let items: Vec<_> = ai_items
                    .iter()
                    .filter(|(index, _)| provenance_declared(&payload["media"][*index]))
                    .cloned()
                    .collect();
                if items.is_empty() {
                    false
                } else {
                    match jev_beta_safety(state, &author, &items).await {
                        Some(explicit) => explicit,
                        None => return still_pending(state, id, "jev_unavailable").await,
                    }
                }
            };
            let explicit_by = if scheduled_explicit || declared_explicit {
                Some("jev")
            } else if beta {
                beta_explicit.then_some("jev")
            } else if !pass.explicit_items.is_empty() {
                Some("sightengine")
            } else if pass.nudity_missing {
                match jev_explicit(state, &ai_items).await {
                    Some(explicit) => explicit.then_some("jev"),
                    None => {
                        nudity_unknown = true;
                        None
                    }
                }
            } else {
                None
            };
            media_pass = Some(pass);
            match explicit_by {
                Some(by) => Ok(Verdict {
                    outcome: Outcome::Block,
                    category: "sexual".into(),
                    reason: moderation::reason("sexual").into(),
                    violation: 0.97,
                    provider: by.into(),
                    latency_ms: v.latency_ms,
                    calls: v.calls,
                    paid_promotion: v.paid_promotion,
                    photo: None,
                }),
                None => Ok(v),
            }
        }
        other => other,
    };
    let v = match verdict {
        Ok(v) => v,
        Err(e) => {
            let cause = e
                .extra
                .as_ref()
                .and_then(|x| x.get("cause"))
                .and_then(Value::as_str)
                .unwrap_or(e.detail.as_str())
                .to_owned();
            return still_pending(
                state,
                id,
                if beta { "beta_jev_unavailable" } else { &cause },
            )
            .await;
        }
    };
    // The clip's own verdict counts like the rest of the post: the most severe outcome wins.
    let severity = |o: Outcome| match o {
        Outcome::Allow => 0,
        Outcome::Review => 1,
        Outcome::Block => 2,
    };
    // What the public clip actually says, transcribed on this server (audio_moderation.rs): unless
    // the rest already blocks the post, it waits for that verdict, since a modified client could
    // send any transcript.
    let audio_verdict = if visibility == "public" && v.outcome != Outcome::Block {
        match crate::audio_moderation::verdict_for(state, id, &payload["media"]).await? {
            crate::audio_moderation::AudioCheck::None => None,
            crate::audio_moderation::AudioCheck::Pending => {
                return still_pending(state, id, "audio_check_pending").await
            }
            crate::audio_moderation::AudioCheck::Done(index, verdict) => Some((index, verdict)),
        }
    } else {
        None
    };
    let (v, audio_flagged) = match audio_verdict {
        Some((index, a)) if severity(a.outcome) > severity(v.outcome) => {
            let mut a = a;
            a.paid_promotion = v.paid_promotion;
            (a, Some(index))
        }
        _ => (v, None),
    };
    if v.outcome == Outcome::Block {
        // Never published: the post leaves the feed tables for the admin-only record. It is a
        // rejected attempt: no strike for one (three within 7 days, or a threat, give one).
        // Which parts to change: the text and/or which media items (checked one by one).
        let flagged = match &media_pass {
            _ if audio_flagged.is_some() => json!({"text": false, "media": [audio_flagged]}),
            Some(pass) if v.provider == "sightengine" => {
                json!({"text": false, "media": pass.explicit_items})
            }
            _ => flagged_parts(state, context, text, &item_images).await,
        };
        // The author's language, read while the post still names its author.
        let language: Option<Option<String>> = sqlx::query_scalar(
            "SELECT a.language FROM posts p JOIN accounts a ON a.id=p.author_id WHERE p.id=$1",
        )
        .bind(id)
        .fetch_optional(&state.pool)
        .await?;
        let lang = crate::i18n::normalize(language.flatten().as_deref().unwrap_or(""));
        let (standing, strike) = crate::strikes::reject_post(state, id, &v).await?;
        let mut value = v.value();
        value["flagged"] = flagged;
        value["attempt"] = json!({ "strike": strike });
        value["strikes"] = standing;
        value["statement"] = crate::strikes::statement(
            lang,
            "not_published",
            &v.category,
            &v.reason,
            v.provider != "person",
            Some(id),
        );
        return Ok(("blocked".into(), value));
    }
    let mut next = match v.outcome {
        Outcome::Allow if scheduled => "scheduled",
        Outcome::Allow => "published",
        _ => "held",
    };
    let mut value = v.value();
    if beta {
        value["explicit_check"] = json!("jev");
        value["beta_csam_deferred"] = json!(v.outcome == Outcome::Allow);
        value["beta_jev_review"] = json!(v.outcome != Outcome::Allow);
    }
    if nudity_unknown {
        // Held, not for a person: the recheck publishes it when the pictures are clean.
        value["nudity_unchecked"] = json!(true);
        value["nudity_then"] = json!(next);
        next = "held";
    }
    if nudge && v.paid_promotion == Some(true) {
        let answered: Option<Option<bool>> =
            sqlx::query_scalar("SELECT paid_partnership FROM posts WHERE id=$1")
                .bind(id)
                .fetch_optional(&state.pool)
                .await?;
        if answered.flatten().is_none() {
            value["then"] = json!(next);
            next = "awaiting_paid_answer";
        }
    }
    // AI-generated media labels (public media only), from the pass above. Items already checked
    // at upload (the composer's preview) reuse that verdict: no second call. Items Sightengine
    // could not check are labelled later by the recheck queue.
    let pass = media_pass.unwrap_or_default();
    let labels = pass.labels.clone();
    value["ai_detection_calls"] = json!(pass.calls);
    if let Some((problem, items)) = &pass.deferred {
        value["ai_detection_deferred"] = json!(!items.is_empty());
        value["explicit_check"] = json!(if nudity_unknown { "pending" } else { "jev" });
        value["sightengine_problem"] = json!(problem);
    }
    let updated = sqlx::query(
        "UPDATE posts SET status=$1,moderation=$2,labels=$4 WHERE id=$3 AND status='pending_moderation' AND payload::jsonb=$5",
    )
    .bind(next)
    .bind(&value)
    .bind(id)
    .bind(if labels.is_null() { None } else { Some(&labels) })
    .bind(&stored_payload)
    .execute(&state.pool)
    .await?
    .rows_affected();
    if updated == 0 {
        return current_check_outcome(state, id).await;
    }
    if let (true, Some((problem, _))) = (nudity_unknown, &pass.deferred) {
        let fingerprint = media_fingerprint(&payload["media"]);
        if let Err(e) = crate::ai_recheck::enqueue_nudity(state, id, &fingerprint, problem).await {
            eprintln!("nudity recheck: could not queue a post: {}", e.detail);
        }
    }
    if let Some((problem, items)) = &pass.deferred {
        for index in items {
            let fingerprint = ai_fingerprint(&payload["media"][*index]);
            if let Err(e) =
                crate::ai_recheck::enqueue_post(state, id, *index, &fingerprint, problem).await
            {
                eprintln!("ai recheck: could not queue a post item: {}", e.detail);
            }
        }
    }
    if next == "awaiting_paid_answer" {
        return Ok(("needs_paid_promotion_answer".into(), value));
    }
    crate::gatherings::after_check(state, id, next).await?;
    if next == "held" && !nudity_unknown {
        notify_review(state, id, &value).await;
    }
    Ok((next.into(), value))
}

/// Automatic attempts before a post whose check keeps failing goes to a person instead.
pub const MAX_CHECK_ATTEMPTS: i64 = 8;
/// …or after this long, whichever comes first.
pub const MAX_PENDING_MINUTES: i64 = 30;

/// Seconds to wait before the next automatic attempt (30 s, 1, 2, 4, 8 … min, at most 10 min).
pub fn retry_delay(attempts: i64) -> i64 {
    (30_i64 << (attempts - 1).clamp(0, 5)).min(600)
}

async fn current_check_outcome(state: &AppState, id: &str) -> Result<(String, Value)> {
    let (status, moderation): (String, Option<Value>) =
        sqlx::query_as("SELECT status, moderation FROM posts WHERE id=$1")
            .bind(id)
            .fetch_optional(&state.pool)
            .await?
            .ok_or_else(crate::error::ApiError::unavailable)?;
    Ok((status, moderation.unwrap_or(Value::Null)))
}

/// The check could not run this time: record the attempt (count, cause, next try) on the post,
/// so the worker backs off instead of calling the provider every few seconds, and the author's
/// app can say what is happening. After [`MAX_CHECK_ATTEMPTS`] or [`MAX_PENDING_MINUTES`] the
/// post goes to a person (`held`) and the admin is told. The exception is CSAM matching that
/// can't run: those pictures wait (pending) until it runs again.
async fn still_pending(state: &AppState, id: &str, cause: &str) -> Result<(String, Value)> {
    let mut tx = state.pool.begin().await?;
    let row: Option<(String, Option<Value>, chrono::DateTime<chrono::Utc>)> =
        sqlx::query_as("SELECT status, moderation, COALESCE(edited_at, created_at) FROM posts WHERE id=$1 FOR UPDATE")
            .bind(id)
            .fetch_optional(&mut *tx)
            .await?;
    let Some((status, previous, submitted_at)) = row else {
        return Err(crate::error::ApiError::unavailable());
    };
    if status != "pending_moderation" {
        return Ok((status, previous.unwrap_or(Value::Null)));
    }
    let now = state.now();
    // Count only this round of pending attempts (an edit starts again from its own first try).
    let earlier = previous.filter(|m| m["outcome"] == "pending");
    let attempts = earlier
        .as_ref()
        .and_then(|m| m["attempts"].as_i64())
        .unwrap_or(0)
        + 1;
    let first = earlier
        .as_ref()
        .and_then(|m| m["first_attempt_at"].as_str())
        .and_then(|t| chrono::DateTime::parse_from_rfc3339(t).ok())
        .map(|t| t.with_timezone(&chrono::Utc))
        .unwrap_or(submitted_at);
    eprintln!("moderation: post check attempt {attempts} did not finish ({cause})");
    // Without CSAM matching nobody may publish the pictures, a person included: the post keeps
    // waiting (retried every 10 minutes at most) and the admin has the urgent provider alert.
    // The clip's own check has its attempts and its fallback to a person (audio_moderation.rs).
    let csam_wait = matches!(
        cause,
        "csam_unavailable" | "beta_jev_unavailable" | "audio_check_pending"
    );
    if !csam_wait
        && (attempts >= MAX_CHECK_ATTEMPTS
            || now - first >= chrono::Duration::minutes(MAX_PENDING_MINUTES))
    {
        let value = json!({
            "outcome": "review",
            "category": "none",
            "reason": "The automatic check could not finish, so a person will review it.",
            "provider": "server",
            "violation": 0.0,
            "attempts": attempts,
            "cause": cause,
        });
        sqlx::query("UPDATE posts SET status='held',moderation=$2 WHERE id=$1")
            .bind(id)
            .bind(&value)
            .execute(&mut *tx)
            .await?;
        tx.commit().await?;
        crate::gatherings::after_check(state, id, "held").await?;
        notify_review(state, id, &value).await;
        return Ok(("held".into(), value));
    }
    let value = json!({
        "outcome": "pending",
        "reason": "It is waiting for the automatic check.",
        "attempts": attempts,
        "cause": cause,
        "first_attempt_at": first.to_rfc3339(),
        "next_attempt_at": (now + chrono::Duration::seconds(retry_delay(attempts))).to_rfc3339(),
    });
    sqlx::query("UPDATE posts SET moderation=$2 WHERE id=$1")
        .bind(id)
        .bind(&value)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(("pending_moderation".into(), value))
}

/// Tell the admin that a post waits for a person (ids and the review commands only; never
/// content; an operator email, so English). Failure to send is logged, not fatal: the post
/// is in the review queue either way.
async fn notify_review(state: &AppState, id: &str, moderation: &Value) {
    let Some(to) = state.settings.moderation.admin_email.clone() else {
        return;
    };
    let why = moderation["reason"].as_str().unwrap_or("");
    if let Err(e) = crate::email::to_admin(
        state,
        &to,
        review_text(&state.settings.product_name, id, why),
        json!({"kind":"review","post":id}),
    )
    .await
    {
        eprintln!("moderation: review notification failed: {}", e.detail);
    }
}

pub(crate) fn review_text(product: &str, id: &str, why: &str) -> (String, String) {
    (
        format!("{product}: a post waits for review"),
        format!(
            "A post is waiting for a person to review it.\n\nPost: {id}\nWhy: {why}\n\nReview on the server:\n  socialhub-server moderation queue\n  socialhub-server moderation decide {id} allow|remove --reason \"…\"\n"
        ),
    )
}

/// Remove a pending post entirely (its media are unreferenced and expire with maintenance).
async fn discard_post(state: &AppState, id: &str) -> Result<()> {
    let mut tx = state.pool.begin().await?;
    for sql in [
        "DELETE FROM post_media WHERE post_id=$1",
        "DELETE FROM posts WHERE id=$1 AND status='pending_moderation'",
    ] {
        sqlx::query(sql).bind(id).execute(&mut *tx).await?;
    }
    tx.commit().await?;
    Ok(())
}

/// Maintenance: retry public posts whose check could not run (oldest first, bounded).
pub async fn retry_pending(state: &AppState) -> Result<usize> {
    // Only posts whose back-off has passed (`next_attempt_at`), so a failing provider is not
    // called every few seconds; one post's error never stops the others or the maintenance run.
    let ids: Vec<String> = sqlx::query_scalar(
        "SELECT id FROM posts WHERE status='pending_moderation' AND scheduled_at IS NULL AND created_at<now()-interval '30 seconds'
           AND (($1 AND kind='post' AND parent_id IS NULL AND visibility='public' AND moderation->>'cause'='csam_unavailable')
             OR moderation->>'next_attempt_at' IS NULL OR (moderation->>'next_attempt_at')::timestamptz<=now())
         ORDER BY sequence LIMIT 20",
    )
    .bind(state.settings.beta_media_exception())
    .fetch_all(&state.pool)
    .await?;
    let mut done = 0;
    for id in ids {
        match moderate_post(state, &id).await {
            Ok((status, _)) if status != "pending_moderation" => done += 1,
            Ok(_) => {}
            Err(e) => eprintln!("moderation: retrying a pending post failed: {}", e.detail),
        }
    }
    Ok(done)
}

/// Which objects an AI check of this manifest looks at (the file and every variant), so a cached
/// verdict is reused only for exactly the same media.
pub fn ai_fingerprint(m: &Value) -> String {
    let mut ids = vec![];
    manifest_ids(m, &mut ids);
    ids.sort();
    if provenance_declared(m) {
        // A retry scheduled before a declaration arrived may be in flight for the same objects.
        // Fence the old result without changing fingerprints for already queued ordinary media.
        ids.push(format!(
            "provenance:{}",
            m["ai_provenance"]["source"].as_str().unwrap_or_default()
        ));
    }
    ids.join(",")
}

/// A cached upload-time verdict for this manifest, if the same objects were checked.
async fn cached_ai(state: &AppState, m: &Value) -> Option<(f64, bool)> {
    let id = m["object_id"].as_str()?;
    sqlx::query_as::<_, (f64, bool)>(
        "SELECT score, ai FROM media_ai_checks WHERE object_id=$1 AND fingerprint=$2",
    )
    .bind(id)
    .bind(ai_fingerprint(m))
    .fetch_optional(&state.pool)
    .await
    .ok()
    .flatten()
    .map(|(score, ai)| (score, ai && state.settings.ai_detection.labels(score)))
}

// These are independent checks of the exact renditions sent to the provider.
// The final text+media decision and the CSAM pass still run at publish time.
const SAFETY_CACHE_TTL: u64 = 86_400;
const SAFETY_CACHE_TIMEOUT: std::time::Duration = std::time::Duration::from_millis(250);

fn safety_cache_key(owner: &str, policy: &Value, images: &[Image]) -> String {
    let inputs: Vec<_> = images
        .iter()
        .map(|image| json!([image.mime, crate::security::hash(&image.bytes)]))
        .collect();
    let digest = crate::security::digest(&json!([owner, policy, inputs]));
    let keyed = crate::security::keyed("public-media-safety-v1", &digest);
    format!("mh:public-media-safety:{keyed}")
}

async fn cached_explicit(state: &AppState, key: &str) -> Option<bool> {
    use redis::AsyncCommands;
    tokio::time::timeout(SAFETY_CACHE_TIMEOUT, async {
        let mut connection = state.cache.get_multiplexed_async_connection().await?;
        connection.get::<_, Option<bool>>(key).await
    })
    .await
    .ok()?
    .ok()?
}

async fn remember_explicit(state: &AppState, key: &str, explicit: bool) {
    use redis::AsyncCommands;
    let _ = tokio::time::timeout(SAFETY_CACHE_TIMEOUT, async {
        let mut connection = state.cache.get_multiplexed_async_connection().await?;
        connection
            .set_ex::<_, _, ()>(key, explicit, SAFETY_CACHE_TTL)
            .await
    })
    .await;
}

fn sightengine_safety_policy(s: &crate::ai_detect::AiDetectionSettings) -> Value {
    json!([
        s.provider,
        s.url,
        "nudity-2.1",
        crate::ai_detect::EXPLICIT_AT
    ])
}

/// What the Sightengine pass over a post's media found.
#[derive(Default)]
struct MediaPass {
    /// `[{index, ai_generated, ai}]` (`Null` without an AI-detection provider).
    labels: Value,
    calls: u32,
    explicit_items: Vec<usize>,
    nudity_missing: bool,
    /// Sightengine could not answer: its problem, and the items whose AI check is queued.
    deferred: Option<(String, Vec<usize>)>,
}

/// One Sightengine pass over a post's AI images (a photo's feed variant, a video's poster and
/// keyframes): nudity on every image and, in the same request, AI generation on the items that
/// still need a label (not cached from the upload-time check, not declared by the author's
/// device). Stops at the first failure, and is skipped while Sightengine is paused after one.
async fn media_pass_of(
    state: &AppState,
    owner: &str,
    media: &Value,
    items: &[(usize, Vec<Image>)],
    declared: &[usize],
    ai_only: bool,
) -> MediaPass {
    let s = &state.settings.ai_detection;
    let mut labels = vec![];
    let mut fresh = vec![];
    for (index, _) in items {
        if declared.contains(index) {
            labels.push(json!({"index":index,"ai_generated":1.0,"ai":true}));
        } else if s.provider == "none" {
            continue;
        } else if let Some((score, ai)) = cached_ai(state, &media[*index]).await {
            labels.push(
                json!({"index":index,"ai_generated":(score * 1000.0).round() / 1000.0,"ai":ai}),
            );
        } else {
            fresh.push(*index);
        }
    }
    if s.provider == "none" {
        return MediaPass {
            labels: if labels.is_empty() {
                Value::Null
            } else {
                json!(labels)
            },
            ..MediaPass::default()
        };
    }
    let (mut calls, mut nudity_missing) = (0, false);
    let mut explicit_items = vec![];
    let mut asked = false;
    let mut unanswered = false;
    // Items the provider was asked about, for the operator's daily sums.
    let mut sent = std::collections::HashSet::new();
    let policy = sightengine_safety_policy(s);
    let mut failure = crate::provider_health::paused(state, "sightengine")
        .await
        .map(|p| crate::ai_detect::paused_failure(&p));
    for (index, images) in items {
        if provenance_declared(&media[*index]) {
            continue;
        }
        let label = fresh.contains(index);
        let mut best: Option<f64> = None;
        let mut explicit = false;
        for image in images {
            let key =
                (!ai_only).then(|| safety_cache_key(owner, &policy, std::slice::from_ref(image)));
            let cached = match &key {
                Some(key) => cached_explicit(state, key).await,
                None => None,
            };
            explicit |= cached == Some(true);
            let models = match (!ai_only && cached.is_none(), label) {
                (false, false) => continue,
                (false, true) => "genai",
                (true, true) => "nudity-2.1,genai",
                (true, false) => "nudity-2.1",
            };
            if failure.is_some() {
                unanswered = true;
                nudity_missing |= !ai_only && cached.is_none();
                continue;
            }
            // `ai_detection_calls` counts AI checks; nudity uses the same request.
            asked = true;
            calls += u32::from(label);
            sent.insert(*index);
            match crate::ai_detect::analyze_checked(s, image, models).await {
                Ok(a) => {
                    if let Some(key) = key.filter(|_| cached.is_none()) {
                        let found = a.explicit >= crate::ai_detect::EXPLICIT_AT;
                        explicit |= found;
                        remember_explicit(state, &key, found).await;
                    }
                    best = Some(best.map_or(a.ai_generated, |b| b.max(a.ai_generated)));
                }
                Err(f) => {
                    failure = Some(f);
                    unanswered = true;
                    nudity_missing |= !ai_only && cached.is_none();
                }
            }
        }
        if explicit {
            explicit_items.push(*index);
        }
        if let (true, Some(p)) = (label && failure.is_none(), best) {
            labels.push(json!({"index":index,"ai_generated":p,"ai":s.labels(p)}));
            fresh.retain(|i| i != index);
        }
    }
    // A photo is one picture, a video its poster and keyframes.
    let (videos, photos): (Vec<_>, Vec<_>) = items
        .iter()
        .filter(|(index, _)| sent.contains(index))
        .partition(|(_, images)| images.len() > 1);
    crate::numbers::add(state, "photos", photos.len() as i64).await;
    crate::numbers::add(state, "videos", videos.len() as i64).await;
    labels.sort_by_key(|l| l["index"].as_u64().unwrap_or(0));
    let deferred = match failure.filter(|_| unanswered) {
        Some(f) => {
            if f.asked() {
                crate::provider_health::failed(state, "sightengine", f.problem(), &f.detail())
                    .await;
            }
            Some((f.problem().to_owned(), fresh))
        }
        None => {
            if asked {
                crate::provider_health::worked(state, "sightengine").await;
            }
            None
        }
    };
    MediaPass {
        labels: json!(labels),
        calls,
        explicit_items,
        nudity_missing,
        deferred,
    }
}

/// In the beta path a missing safety answer must hold the post, even if AI detection works.
async fn jev_beta_safety(
    state: &AppState,
    owner: &str,
    items: &[(usize, Vec<Image>)],
) -> Option<bool> {
    let images: Vec<Image> = items.iter().flat_map(|(_, i)| i.clone()).collect();
    let s = &state.settings.moderation;
    let policy = json!([
        "jev-beta-explicit",
        s.provider,
        s.typesafe_url,
        s.typesafe_model,
        s.openrouter_url,
        s.openrouter_model,
        s.images,
        s.block_at,
        s.review_at,
        crate::ai_detect::EXPLICIT_AT
    ]);
    let key = safety_cache_key(owner, &policy, &images);
    if let Some(explicit) = cached_explicit(state, &key).await {
        return Some(explicit);
    }
    let v = check(state, "public_media", "", images).await.ok()?;
    let explicit = if v.outcome == Outcome::Block && v.category == "sexual" {
        true
    } else {
        let score = v.photo?.explicit;
        if score < crate::ai_detect::EXPLICIT_AT && v.outcome != Outcome::Allow {
            return None;
        }
        score >= crate::ai_detect::EXPLICIT_AT
    };
    remember_explicit(state, &key, explicit).await;
    Some(explicit)
}

/// Jev's reading of a post's pictures for explicit nudity, when Sightengine can't answer (the
/// same question as for profile pictures). `None` when Jev can't answer either: unknown, so
/// the caller holds the post for the nudity recheck.
async fn jev_explicit(state: &AppState, items: &[(usize, Vec<Image>)]) -> Option<bool> {
    let images: Vec<Image> = items.iter().flat_map(|(_, i)| i.clone()).collect();
    match check(state, "public_media", "", images).await {
        Ok(v) => Some(
            v.photo
                .as_ref()
                .is_some_and(|p| p.explicit >= crate::ai_detect::EXPLICIT_AT)
                || (v.outcome == Outcome::Block && v.category == "sexual"),
        ),
        Err(e) => {
            eprintln!(
                "moderation: jev could not read post media for nudity: {}",
                e.detail
            );
            None
        }
    }
}

/// Which media a nudity recheck looks at: every item's objects, so an edit makes it stale.
pub fn media_fingerprint(media: &Value) -> String {
    media
        .as_array()
        .map(|items| {
            items
                .iter()
                .map(ai_fingerprint)
                .collect::<Vec<_>>()
                .join(";")
        })
        .unwrap_or_default()
}

/// What a nudity recheck of a held post did.
pub(crate) enum NudityRecheck {
    /// Clean: published (or back to what its check decided).
    Clean,
    /// Explicit nudity: not published, the same rejected attempt as a check up front.
    Explicit,
    /// Edited, deleted, decided by a person meanwhile, or unreadable.
    Stale,
    /// Waiting for the author's paid-partnership answer first.
    Later,
}

/// The recheck of a post held because nobody could read its pictures for nudity
/// (`ai_recheck` kind `post_nudity`): Sightengine reads them now. `Err` when it still can't.
pub(crate) async fn recheck_nudity(
    state: &AppState,
    post: &str,
    fingerprint: &str,
) -> std::result::Result<NudityRecheck, crate::ai_detect::Failure> {
    let db = |e: crate::error::ApiError| {
        crate::ai_detect::Failure::BadResponse(format!("database: {}", e.detail))
    };
    let sql = |e: sqlx::Error| crate::ai_detect::Failure::BadResponse(format!("database: {e}"));
    let row: Option<(String, Value, Option<Value>)> =
        sqlx::query_as("SELECT status,payload,moderation FROM posts WHERE id=$1")
            .bind(post)
            .fetch_optional(&state.pool)
            .await
            .map_err(sql)?;
    let Some((status, payload, moderation)) = row else {
        return Ok(NudityRecheck::Stale);
    };
    if status == "awaiting_paid_answer" {
        return Ok(NudityRecheck::Later);
    }
    let unchecked = moderation
        .as_ref()
        .is_some_and(|m| m["nudity_unchecked"] == true);
    if status != "held" || !unchecked || media_fingerprint(&payload["media"]) != fingerprint {
        return Ok(NudityRecheck::Stale);
    }
    let Some(collected) = collect(state, &payload["media"]).await else {
        return Ok(NudityRecheck::Stale);
    };
    let mut explicit = false;
    for (index, images) in &collected.ai {
        if provenance_declared(&payload["media"][*index]) {
            continue;
        }
        for image in images {
            let a = crate::ai_detect::analyze_checked(
                &state.settings.ai_detection,
                image,
                "nudity-2.1",
            )
            .await?;
            explicit |= a.explicit >= crate::ai_detect::EXPLICIT_AT;
        }
    }
    if explicit {
        // Back to pending (with the retry pushed out) so the normal rejection applies: the
        // admin-only record, a rejected attempt, and an edit's published version restored.
        let n = sqlx::query(
            "UPDATE posts SET status='pending_moderation',moderation=coalesce(moderation,'{}'::jsonb)||jsonb_build_object('next_attempt_at',(now()+interval '1 hour')::text)
              WHERE id=$1 AND status='held' AND moderation->>'nudity_unchecked'='true'",
        )
        .bind(post)
        .execute(&state.pool)
        .await
        .map_err(sql)?
        .rows_affected();
        if n == 0 {
            return Ok(NudityRecheck::Stale);
        }
        let verdict = Verdict {
            outcome: Outcome::Block,
            category: "sexual".into(),
            reason: moderation::reason("sexual").into(),
            violation: 0.97,
            provider: "sightengine".into(),
            latency_ms: 0,
            calls: 0,
            paid_promotion: None,
            photo: None,
        };
        crate::strikes::reject_post(state, post, &verdict)
            .await
            .map_err(db)?;
        return Ok(NudityRecheck::Explicit);
    }
    let next: Option<String> = sqlx::query_scalar(
        "UPDATE posts SET status=CASE WHEN moderation->>'nudity_then'='held' THEN 'held' ELSE 'published' END,
                moderation=(moderation-'nudity_unchecked'-'nudity_then')||'{\"explicit_check\":\"sightengine\",\"nudity_rechecked\":true}'::jsonb
          WHERE id=$1 AND status='held' AND moderation->>'nudity_unchecked'='true' RETURNING status",
    )
    .bind(post)
    .fetch_optional(&state.pool)
    .await
    .map_err(sql)?;
    let Some(next) = next else {
        return Ok(NudityRecheck::Stale);
    };
    sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('post.updated',$1)")
        .bind(post)
        .execute(&state.pool)
        .await
        .map_err(sql)?;
    crate::gatherings::after_check(state, post, &next)
        .await
        .map_err(db)?;
    if next == "held" {
        let value = json!({"reason": "It is waiting for a person to review it."});
        notify_review(state, post, &value).await;
    }
    Ok(NudityRecheck::Clean)
}

/// The upload-time check of one public-draft media item (`POST /media/ai-check`): the same
/// images as at posting (a photo's feed variant, or a video's poster and keyframes), scored for
/// AI generation and cached per object (verdict only). `Ok(None)` when the provider could not
/// answer: the composer shows nothing, and posting checks again.
pub async fn ai_check_item(state: &AppState, owner: &str, m: &Value) -> Result<Option<Value>> {
    let s = &state.settings.ai_detection;
    let beta = state.settings.beta_media_exception();
    if s.provider == "none" && !beta && !provenance_declared(m) {
        return Ok(Some(json!({"ai":false,"checked":false})));
    }
    let Some(collected) = collect(state, &json!([m])).await else {
        return Ok(None);
    };
    if collected.mismatch {
        return Err(crate::error::ApiError::invalid("media_variants_mismatch"));
    }
    let beta_check = async {
        if beta {
            let _ = jev_beta_safety(state, owner, &collected.ai).await;
        }
    };
    let known_ai = cached_ai(state, m).await;
    let manifest = json!([m]);
    let (pass, ()) = tokio::join!(
        media_pass_of(
            state,
            owner,
            &manifest,
            &collected.ai,
            &collected.declared,
            beta
        ),
        beta_check,
    );
    if s.provider == "none" && collected.declared.is_empty() {
        return Ok(Some(json!({"ai":false,"checked":false})));
    }
    if let Some((score, ai)) = known_ai.filter(|_| collected.declared.is_empty()) {
        return Ok(Some(
            json!({"ai":ai,"ai_generated":(score * 1000.0).round() / 1000.0,"cached":true}),
        ));
    }
    let Some(label) = pass.labels.as_array().and_then(|labels| labels.first()) else {
        return Ok(None);
    };
    let score = label["ai_generated"].as_f64().unwrap_or(0.0);
    let ai = label["ai"] == true;
    sqlx::query(
        "INSERT INTO media_ai_checks(object_id,owner_id,fingerprint,score,ai,calls)VALUES($1,$2,$3,$4,$5,$6)
         ON CONFLICT (object_id) DO UPDATE SET fingerprint=EXCLUDED.fingerprint,score=EXCLUDED.score,ai=EXCLUDED.ai,calls=EXCLUDED.calls,checked_at=now()",
    )
    .bind(m["object_id"].as_str().unwrap_or(""))
    .bind(owner)
    .bind(ai_fingerprint(m))
    .bind(score)
    .bind(ai)
    .bind(pass.calls as i32)
    .execute(&state.pool)
    .await?;
    Ok(Some(
        json!({"ai":ai,"ai_generated":(score * 1000.0).round() / 1000.0,"cached":false}),
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn manifest(id: &str, mime: &str) -> Value {
        json!({"object_id":id,"key":"k","prefix":"p","size":10,"mime":mime,"context":{"object_id":id}})
    }

    /// A public post may carry one audio clip beside its photos or video (owner decision,
    /// 13 Dec 2026). It never goes to Sightengine or any image check: never a variant or keyframe,
    /// never in events or projects, and `collect` skips it (audio_moderation.rs checks it).
    #[test]
    fn one_public_clip_beside_photos_never_as_an_image() {
        let a = "00000000-0000-4000-8000-000000000001";
        let b = "00000000-0000-4000-8000-000000000002";
        let c = "00000000-0000-4000-8000-000000000003";
        let mut clip = manifest(a, "audio/wav");
        clip["size"] = json!(32_044);
        let photo = manifest(b, "image/jpeg");
        assert!(valid_public_media(&json!([clip]), &[a.into()]));
        assert!(valid_public_media(
            &json!([photo, clip]),
            &[a.into(), b.into()]
        ));
        // At most one clip, within three minutes of canonical WAV.
        let mut second = manifest(c, "audio/wav");
        second["size"] = json!(32_044);
        assert!(!valid_public_media(
            &json!([clip, second]),
            &[a.into(), c.into()]
        ));
        let mut long = clip.clone();
        long["size"] = json!(MAX_PUBLIC_AUDIO_BYTES + 1);
        assert!(!valid_public_media(&json!([long]), &[a.into()]));
        // Never with variants, never in events or projects, never as a variant.
        let mut with_preview = clip.clone();
        with_preview["preview"] = manifest(b, "image/jpeg");
        assert!(!valid_public_media(
            &json!([with_preview]),
            &[a.into(), b.into()]
        ));
        assert!(!valid_public_media_with(
            &json!([photo, clip]),
            &[a.into(), b.into()],
            10,
            true
        ));
        let mut video = manifest(b, "video/mp4");
        video["preview"] = clip.clone();
        assert!(!valid_public_media(&json!([video]), &[a.into(), b.into()]));
    }

    #[test]
    fn public_media_must_match_references() {
        let a = "00000000-0000-4000-8000-000000000001";
        let b = "00000000-0000-4000-8000-000000000002";
        let c = "00000000-0000-4000-8000-000000000003";
        let photo = manifest(a, "image/jpeg");
        assert!(valid_public_media(&json!([photo]), &[a.into()]));
        assert!(!valid_public_media(&json!([photo]), &[a.into(), b.into()]));
        assert!(!valid_public_media(&json!([]), &[]));
        let mut video = manifest(a, "video/mp4");
        assert!(
            !valid_public_media(&json!([video]), &[a.into()]),
            "poster required"
        );
        video["preview"] = manifest(b, "image/jpeg");
        video["keyframes"] = json!([manifest(c, "image/jpeg")]);
        assert!(valid_public_media(
            &json!([video]),
            &[a.into(), b.into(), c.into()]
        ));
        assert!(!valid_public_media(&json!([video, photo]), &[a.into()]));
        // Projects: photos and videos together, up to ten.
        let d = "00000000-0000-4000-8000-000000000004";
        let photo = manifest(d, "image/jpeg");
        let all = [a.into(), b.into(), c.into(), d.into()];
        assert!(!valid_public_media(&json!([video, photo]), &all));
        assert!(valid_public_media_with(
            &json!([video, photo]),
            &all,
            10,
            true
        ));
        assert!(!valid_public_media_with(
            &json!([video, photo]),
            &all,
            1,
            true
        ));
    }
}
