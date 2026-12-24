//! Known-CSAM checks on public media. Only server-computed PDQ fingerprints go to Shield.
//! A confirmed match blocks the content and creates the minimal record needed to report it.
//! Reports on nonpublic media use the human-review workflow in reports.rs.
use crate::{error::Result, moderation::Image, state::AppState};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{collections::BTreeMap, time::Duration};

const SHIELD_PDQ_URL: &str = "https://shield.projectarachnid.com/v1/pdq";

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq)]
#[serde(default, deny_unknown_fields)]
pub struct CsamSettings {
    pub hash_providers: Vec<String>,
    pub classifier: String,
    pub arachnid_url: String,
    pub timeout_ms: u64,
    /// Days the report metadata (hashes, ids, times) is kept.
    pub report_days: i64,
    #[serde(skip_serializing)]
    pub arachnid_user: Option<String>,
    #[serde(skip_serializing)]
    pub arachnid_token: Option<String>,
    #[serde(skip_serializing)]
    pub google_key: Option<String>,
}
impl Default for CsamSettings {
    fn default() -> Self {
        Self {
            hash_providers: vec![],
            classifier: "none".into(),
            arachnid_url: SHIELD_PDQ_URL.into(),
            timeout_ms: 15_000,
            report_days: 365,
            arachnid_user: None,
            arachnid_token: None,
            google_key: None,
        }
    }
}
impl CsamSettings {
    pub fn validate(&self, development: bool) -> anyhow::Result<()> {
        for p in &self.hash_providers {
            anyhow::ensure!(
                matches!(p.as_str(), "mock" | "arachnid"),
                "CSAM hash providers are mock and arachnid"
            );
            anyhow::ensure!(
                p != "mock" || development,
                "the mock CSAM provider is for tests only"
            );
        }
        anyhow::ensure!(
            !self.hash_providers.iter().any(|p| p == "arachnid")
                || (self.arachnid_user.as_ref().is_some_and(|s| !s.is_empty())
                    && self.arachnid_token.as_ref().is_some_and(|s| !s.is_empty())),
            "arachnid needs SOCIALHUB_ARACHNID_USER and SOCIALHUB_ARACHNID_TOKEN"
        );
        anyhow::ensure!(
            development || self.arachnid_url == SHIELD_PDQ_URL,
            "only the official Shield PDQ URL may be used outside development"
        );
        anyhow::ensure!(
            matches!(self.classifier.as_str(), "none" | "mock" | "google"),
            "the CSAM classifier is none, mock or google"
        );
        Ok(())
    }
}

/// The generated stand-in the mock provider matches: a fixed 64×64 checkerboard of two exact
/// colours. It contains nothing but squares.
pub fn test_pattern() -> Vec<u8> {
    let img = image::RgbImage::from_fn(64, 64, |x, y| {
        if (x / 8 + y / 8) % 2 == 0 {
            image::Rgb([17, 34, 51])
        } else {
            image::Rgb([204, 187, 170])
        }
    });
    let mut out = std::io::Cursor::new(Vec::new());
    img.write_to(&mut out, image::ImageFormat::Png).unwrap();
    out.into_inner()
}
fn is_test_pattern(image: &Image) -> bool {
    let Some(img) = crate::image_limits::decode(&image.bytes) else {
        return false;
    };
    let rgb = img
        .resize_exact(64, 64, image::imageops::FilterType::Nearest)
        .to_rgb8();
    rgb.enumerate_pixels().all(|(x, y, p)| {
        let want: [u8; 3] = if (x / 8 + y / 8) % 2 == 0 {
            [17, 34, 51]
        } else {
            [204, 187, 170]
        };
        p.0.iter().zip(want).all(|(a, b)| a.abs_diff(b) <= 24)
    })
}

#[derive(Clone, Debug, Default, PartialEq, Serialize)]
pub struct Outcome {
    /// A hash provider matched known material.
    pub matched: bool,
    pub provider: Option<String>,
    detail: Value,
    #[serde(skip)]
    matched_sha256: Option<String>,
    /// Classifier score (0–1) used only to order human review; never blocks by itself.
    pub priority: Option<f64>,
    /// A configured provider could not answer (the caller holds the content).
    pub unavailable: bool,
}

#[derive(Deserialize)]
struct PdqResponse {
    scanned_hashes: BTreeMap<String, ScannedHash>,
}

#[derive(Deserialize)]
struct ScannedHash {
    classification: String,
}

fn pdq(image: &Image) -> Option<String> {
    let rgb = image::load_from_memory(&image.bytes).ok()?.into_rgb8();
    let (width, height) = rgb.dimensions();
    let rgb = pdqhash::image::RgbImage::from_raw(width, height, rgb.into_raw())?;
    if width < 5 || height < 5 {
        return None;
    }
    let (hash, _) = pdqhash::generate_pdq_full_size(&pdqhash::image::DynamicImage::ImageRgb8(rgb));
    Some(STANDARD.encode(hash))
}

// The HTTP client takes hashes only. Shield returns a per-hash result keyed by the submitted
// base64 string. Extra results are ignored, and missing or unknown results cannot clear media.
async fn arachnid(s: &CsamSettings, hashes: &[&str]) -> Option<PdqResponse> {
    let mut response = crate::http::builder()
        .timeout(Duration::from_millis(s.timeout_ms))
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .ok()?
        .post(&s.arachnid_url)
        .basic_auth(s.arachnid_user.as_deref()?, s.arachnid_token.as_deref())
        .json(&json!({"hashes": hashes}))
        .send()
        .await
        .ok()?;
    if response.status() != reqwest::StatusCode::OK {
        return None;
    }
    const MAX_RESPONSE_BYTES: usize = 1024 * 1024;
    let mut body = Vec::new();
    while let Some(chunk) = response.chunk().await.ok()? {
        if body.len() + chunk.len() > MAX_RESPONSE_BYTES {
            return None;
        }
        body.extend_from_slice(&chunk);
    }
    serde_json::from_slice(&body).ok()
}

fn matched(image: &Image, provider: &str, detail: Value) -> Outcome {
    Outcome {
        matched: true,
        provider: Some(provider.to_owned()),
        detail,
        matched_sha256: Some(format!("{:x}", Sha256::digest(&image.bytes))),
        ..Outcome::default()
    }
}

/// Check images against the configured hash provider. A missing provider means publication waits.
pub async fn check(s: &CsamSettings, images: &[Image]) -> Outcome {
    if images.is_empty() {
        return Outcome::default();
    }
    let mut out = Outcome {
        unavailable: s.hash_providers.is_empty(),
        priority: (s.classifier == "mock").then_some(0.01),
        ..Outcome::default()
    };
    for provider in &s.hash_providers {
        match provider.as_str() {
            "mock" => {
                if let Some(image) = images.iter().find(|image| is_test_pattern(image)) {
                    return matched(image, provider, json!({"test_pattern":true}));
                }
            }
            "arachnid" => {
                let mut unique = BTreeMap::new();
                for image in images {
                    match pdq(image) {
                        Some(hash) => {
                            unique.entry(hash).or_insert(image);
                        }
                        None => out.unavailable = true,
                    }
                }
                let hashes: Vec<_> = unique.keys().map(String::as_str).collect();
                let response = if hashes.is_empty() {
                    None
                } else {
                    arachnid(s, &hashes).await
                };
                let Some(response) = response else {
                    out.unavailable = true;
                    continue;
                };
                for (hash, image) in unique {
                    match response
                        .scanned_hashes
                        .get(&hash)
                        .map(|scan| scan.classification.as_str())
                    {
                        Some(classification @ ("csam" | "harmful-abusive-material")) => {
                            return matched(
                                image,
                                provider,
                                json!({"classification":classification}),
                            );
                        }
                        Some("no-known-match" | "test") => {}
                        _ => out.unavailable = true,
                    }
                }
            }
            _ => out.unavailable = true,
        }
    }
    out
}

/// Public videos are checked using both the displayed images and samples decoded from the
/// actual video. If sampling fails, the post cannot be cleared on its previews alone.
pub(crate) async fn check_public_media(
    state: &AppState,
    media: &Value,
    mut images: Vec<Image>,
) -> Outcome {
    let mut sample_failed = false;
    if state
        .settings
        .csam
        .hash_providers
        .iter()
        .any(|p| p == "arachnid")
    {
        for item in media.as_array().into_iter().flatten().filter(|item| {
            item["mime"]
                .as_str()
                .is_some_and(|mime| mime.starts_with("video/"))
        }) {
            match crate::csam_video::sample(state, item).await {
                Some(frames) => images.extend(frames),
                None => sample_failed = true,
            }
        }
    }
    let mut outcome = check_recorded(state, &images).await;
    if !outcome.matched {
        outcome.unavailable |= sample_failed;
    }
    outcome
}

/// [`check`], and record the result in `provider_status`: when matching can't run, the admin
/// gets an urgent email (once, then at most every few hours while it lasts; provider_health.rs),
/// and one when it works again. Users only see a longer pending state.
pub async fn check_recorded(state: &AppState, images: &[Image]) -> Outcome {
    let outcome = check(&state.settings.csam, images).await;
    if outcome.unavailable {
        let (problem, detail) = if state.settings.csam.hash_providers.is_empty() {
            (
                "not_configured",
                "no CSAM hash provider is configured (SOCIALHUB_CSAM hash_providers is empty)",
            )
        } else {
            ("unavailable", "a hash provider gave no answer")
        };
        crate::provider_health::failed(state, "csam", problem, detail).await;
    } else if !images.is_empty() {
        crate::provider_health::worked(state, "csam").await;
    }
    outcome
}

/// What the caller is checking.
pub struct Subject<'a> {
    pub account: &'a str,
    /// `public_post`, `report`, `public_profile_image`, or `public_profile_background`.
    pub context: &'a str,
    /// The post, report or image-check id.
    pub reference: &'a str,
}

/// Handle a match: keep only the hashes and report metadata (the caller deletes what was
/// uploaded at once), suspend the account and email the admin (ids only). Returns the report id.
pub async fn handle_match(
    state: &AppState,
    subject: &Subject<'_>,
    outcome: &Outcome,
) -> Result<String> {
    let mut tx = state.pool.begin().await?;
    let id = record_match(state, &mut tx, subject, outcome).await?;
    tx.commit().await?;
    notify_match(state, subject, outcome, &id).await;
    Ok(id)
}

pub(crate) async fn record_match(
    state: &AppState,
    tx: &mut sqlx::PgConnection,
    subject: &Subject<'_>,
    outcome: &Outcome,
) -> Result<String> {
    let id = uuid::Uuid::new_v4().to_string();
    let now = state.now();
    let hashes: Vec<&str> = outcome.matched_sha256.as_deref().into_iter().collect();
    sqlx::query("INSERT INTO csam_reports(id,account_id,context,reference,provider,detail,image_hashes,objects,status,created_at,retain_until)VALUES($1,$2,$3,$4,$5,$6,$7,0,'to_report',$8,$9)")
        .bind(&id).bind(subject.account).bind(subject.context).bind(subject.reference)
        .bind(&outcome.provider).bind(&outcome.detail).bind(&hashes)
        .bind(now).bind(now + chrono::Duration::days(state.settings.csam.report_days))
        .execute(&mut *tx).await?;
    // Suspended until a person decides (far future; lifted only by an admin).
    sqlx::query("INSERT INTO account_restrictions(account_id,suspended_until,note,updated_at,review_required)VALUES($1,$2,'csam match',$3,true) ON CONFLICT(account_id) DO UPDATE SET suspended_until=excluded.suspended_until,note=excluded.note,updated_at=excluded.updated_at,review_required=true,reviewed_at=NULL")
        .bind(subject.account).bind(now + chrono::Duration::days(3650)).bind(now)
        .execute(&mut *tx).await?;
    Ok(id)
}

/// The admin's urgent email. Nothing goes to the affected account; operator texts stay
/// English (not in the message catalog, docs/i18n.md).
pub(crate) async fn notify_match(
    state: &AppState,
    subject: &Subject<'_>,
    outcome: &Outcome,
    id: &str,
) {
    if let Some(to) = state.settings.moderation.admin_email.clone() {
        let text = match_text(&state.settings.product_name, subject, outcome, id);
        if let Err(e) = crate::email::to_admin(
            state,
            &to,
            text,
            json!({"kind":"csam","report":id,"account":subject.account}),
        )
        .await
        {
            eprintln!("CSAM admin notification failed: {}", e.detail);
        }
    }
}

pub(crate) fn match_text(
    product: &str,
    subject: &Subject<'_>,
    outcome: &Outcome,
    id: &str,
) -> (String, String) {
    (
        format!("{product}: URGENT CSAM match, report required"),
        format!(
        "A {} matched known child sexual abuse material ({}).\n\nThe content was blocked and deleted at once (nothing is stored, only its hashes) and the account was suspended.\nNo content is attached or shown.\n\nReport: {id}\nAccount: {}\nContext: {} {}\n\nNext steps (legally required, see docs/reports/moderation-and-csam.md \"Reporting runbook\"):\n  socialhub-server moderation csam-reports\n  socialhub-server moderation csam-reported {id} --reference <authority report id>\n",
            subject.context.replace('_', " "),
            outcome.provider.as_deref().unwrap_or("hash match"),
            subject.account,
            subject.context,
            subject.reference,
        ),
    )
}

/// Admin: CSAM reports (metadata only; no content is ever stored).
pub async fn reports(state: &AppState) -> anyhow::Result<Vec<Value>> {
    Ok(sqlx::query_scalar("SELECT json_build_object('id',id,'account',account_id,'related_account',related_account_id,'verified',verified,'context',context,'reference',reference,'provider',provider,'status',status,'images',cardinality(image_hashes),'created_at',created_at,'reported_at',reported_at,'authority_reference',authority_reference) FROM csam_reports ORDER BY created_at DESC")
        .fetch_all(&state.pool)
        .await?)
}

/// Admin: record that the report was filed with the authority.
pub async fn mark_reported(state: &AppState, id: &str, reference: &str) -> anyhow::Result<Value> {
    let n = sqlx::query("UPDATE csam_reports SET status='reported',reported_at=now(),authority_reference=$2 WHERE id=$1")
        .bind(id)
        .bind(reference)
        .execute(&state.pool)
        .await?
        .rows_affected();
    anyhow::ensure!(n == 1, "no CSAM report {id}");
    Ok(json!({"id":id,"status":"reported","authority_reference":reference}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_mock_matches_only_the_generated_pattern() {
        let pattern = Image {
            mime: "image/png",
            bytes: test_pattern(),
        };
        assert!(is_test_pattern(&pattern));
        let jpeg = crate::moderation::rendition(&test_pattern()).unwrap();
        assert!(is_test_pattern(&jpeg), "survives re-encoding");
        let mut other = std::io::Cursor::new(Vec::new());
        image::RgbImage::from_pixel(64, 64, image::Rgb([17, 34, 51]))
            .write_to(&mut other, image::ImageFormat::Png)
            .unwrap();
        assert!(!is_test_pattern(&Image {
            mime: "image/png",
            bytes: other.into_inner()
        }));
    }
}
