//! Detection of known child sexual abuse material (docs/reports/moderation-and-csam.md, owner
//! decision 28 Nov 2026): hash matching with Microsoft PhotoDNA and Arachnid Shield (C3P) on
//! every image the server legitimately sees in plaintext — public post images and video frames,
//! reported content, and both profile images (the private one only at the stateless upload
//! check). Google's Content Safety classifier only prioritises human review.
//!
//! Settings (`SOCIALHUB_CSAM` JSON): `hash_providers` (any of `mock`, `photodna`, `arachnid`),
//! `classifier` (`none`, `mock`, `google`). Keys: `SOCIALHUB_PHOTODNA_KEY`,
//! `SOCIALHUB_ARACHNID_USER` / `SOCIALHUB_ARACHNID_TOKEN`, `SOCIALHUB_GOOGLE_CSAI_KEY`.
//!
//! On a match (owner decision 28 Nov 2026): the content is blocked and **never stored**, not
//! even encrypted: what was uploaded is deleted at once. Only the image hashes and minimal report
//! metadata are kept for the legally required report (NCMEC / the competent authority); the
//! account is suspended and the admin is emailed with ids only, never content.
//!
//! Tests never use real material: the mock matches only a generated test pattern
//! ([`test_pattern`]), and real providers are exercised only with their official test hashes or
//! test endpoints.
use crate::{error::Result, moderation::Image, state::AppState};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::time::Duration;

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq)]
#[serde(default, deny_unknown_fields)]
pub struct CsamSettings {
    pub hash_providers: Vec<String>,
    pub classifier: String,
    pub photodna_url: String,
    pub arachnid_url: String,
    pub timeout_ms: u64,
    /// Days the report metadata (hashes, ids, times) is kept.
    pub report_days: i64,
    #[serde(skip_serializing)]
    pub photodna_key: Option<String>,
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
            photodna_url: "https://api.microsoftmoderator.com/photodna/v1.0/Match".into(),
            arachnid_url: "https://shield.projectarachnid.com/v1/media/".into(),
            timeout_ms: 15_000,
            report_days: 365,
            photodna_key: None,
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
                matches!(p.as_str(), "mock" | "photodna" | "arachnid"),
                "CSAM hash providers are mock, photodna and arachnid"
            );
            anyhow::ensure!(
                p != "mock" || development,
                "the mock CSAM provider is for tests only"
            );
        }
        anyhow::ensure!(
            !self.hash_providers.iter().any(|p| p == "photodna") || self.photodna_key.is_some(),
            "photodna needs SOCIALHUB_PHOTODNA_KEY"
        );
        anyhow::ensure!(
            !self.hash_providers.iter().any(|p| p == "arachnid")
                || (self.arachnid_user.is_some() && self.arachnid_token.is_some()),
            "arachnid needs SOCIALHUB_ARACHNID_USER and SOCIALHUB_ARACHNID_TOKEN"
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
    let Ok(img) = image::load_from_memory(&image.bytes) else {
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
    pub detail: Value,
    /// Classifier score (0–1) used only to order human review; never blocks by itself.
    pub priority: Option<f64>,
    /// A configured provider could not answer (the caller holds the content).
    pub unavailable: bool,
}

async fn photodna(s: &CsamSettings, image: &Image) -> Option<Value> {
    let response = crate::http::builder()
        .timeout(Duration::from_millis(s.timeout_ms))
        .build()
        .ok()?
        .post(&s.photodna_url)
        .header("Ocp-Apim-Subscription-Key", s.photodna_key.clone()?)
        .header("content-type", "application/json")
        .body(
            json!({"DataRepresentation":"inline","Value":STANDARD.encode(&image.bytes)})
                .to_string(),
        )
        .send()
        .await
        .ok()?;
    serde_json::from_slice(&response.bytes().await.ok()?).ok()
}

async fn arachnid(s: &CsamSettings, image: &Image) -> Option<Value> {
    let response = crate::http::builder()
        .timeout(Duration::from_millis(s.timeout_ms))
        .build()
        .ok()?
        .post(&s.arachnid_url)
        .basic_auth(s.arachnid_user.clone()?, s.arachnid_token.clone())
        .header("content-type", image.mime)
        .body(image.bytes.clone())
        .send()
        .await
        .ok()?;
    serde_json::from_slice(&response.bytes().await.ok()?).ok()
}

/// Check images against every configured hash provider (and the classifier for priority).
///
/// No configured provider means **unavailable**, never "no match" (owner, 6 Dec 2026): a server
/// started without (or with a broken) `SOCIALHUB_CSAM` holds public pictures instead of silently
/// publishing them unchecked.
pub async fn check(s: &CsamSettings, images: &[Image]) -> Outcome {
    let mut out = Outcome::default();
    if images.is_empty() {
        return out;
    }
    if s.hash_providers.is_empty() {
        out.unavailable = true;
        return out;
    }
    for image in images {
        for provider in &s.hash_providers {
            let hit = match provider.as_str() {
                "mock" => Some(is_test_pattern(image).then(|| json!({"test_pattern":true}))),
                "photodna" => photodna(s, image)
                    .await
                    .map(|v| (v["IsMatch"] == true).then_some(v)),
                "arachnid" => arachnid(s, image).await.map(|v| {
                    matches!(
                        v["classification"].as_str(),
                        Some("csam" | "harmful-abusive-material")
                    )
                    .then_some(v)
                }),
                _ => None,
            };
            match hit {
                Some(Some(detail)) => {
                    out.matched = true;
                    out.provider = Some(provider.clone());
                    out.detail = detail;
                    return out;
                }
                Some(None) => {}
                None => out.unavailable = true,
            }
        }
        if s.classifier == "mock" {
            out.priority = Some(out.priority.unwrap_or(0.0).max(0.01));
        }
        // "google": the Content Safety API is available only after approval; until it is
        // configured, review order falls back to report time (see the applications report).
    }
    out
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
    /// `public_post`, `report`, `public_profile_image`, `private_profile_image`.
    pub context: &'a str,
    /// The post, report or image-check id.
    pub reference: &'a str,
}

/// Handle a match: keep only the hashes and report metadata (the caller deletes what was
/// uploaded at once), suspend the account and email the admin (ids only). Returns the report id.
pub async fn handle_match(
    state: &AppState,
    subject: &Subject<'_>,
    images: &[Image],
    outcome: &Outcome,
) -> Result<String> {
    let mut tx = state.pool.begin().await?;
    let id = record_match(state, &mut tx, subject, images, outcome).await?;
    tx.commit().await?;
    notify_match(state, subject, outcome, &id).await;
    Ok(id)
}

pub(crate) async fn record_match(
    state: &AppState,
    tx: &mut sqlx::PgConnection,
    subject: &Subject<'_>,
    images: &[Image],
    outcome: &Outcome,
) -> Result<String> {
    let id = uuid::Uuid::new_v4().to_string();
    let now = state.now();
    let hashes: Vec<String> = images
        .iter()
        .map(|image| format!("{:x}", Sha256::digest(&image.bytes)))
        .collect();
    sqlx::query("INSERT INTO csam_reports(id,account_id,context,reference,provider,detail,image_hashes,objects,status,created_at,retain_until)VALUES($1,$2,$3,$4,$5,$6,$7,$8,'to_report',$9,$10)")
        .bind(&id).bind(subject.account).bind(subject.context).bind(subject.reference)
        .bind(&outcome.provider).bind(&outcome.detail).bind(&hashes).bind(images.len() as i32)
        .bind(now).bind(now + chrono::Duration::days(state.settings.csam.report_days))
        .execute(&mut *tx).await?;
    // Suspended until a person decides (far future; lifted only by an admin).
    sqlx::query("INSERT INTO account_restrictions(account_id,suspended_until,note,updated_at,review_required)VALUES($1,$2,'csam match',$3,true) ON CONFLICT(account_id) DO UPDATE SET suspended_until=excluded.suspended_until,note=excluded.note,updated_at=excluded.updated_at,review_required=true,reviewed_at=NULL")
        .bind(subject.account).bind(now + chrono::Duration::days(3650)).bind(now)
        .execute(&mut *tx).await?;
    Ok(id)
}

pub(crate) async fn notify_match(
    state: &AppState,
    subject: &Subject<'_>,
    outcome: &Outcome,
    id: &str,
) {
    let body = format!(
        "A {} matched known child sexual abuse material ({}).\n\nThe content was blocked and deleted at once (nothing is stored, only its hashes) and the account was suspended.\nNo content is attached or shown.\n\nReport: {id}\nAccount: {}\nContext: {} {}\n\nNext steps (legally required, see docs/reports/moderation-and-csam.md \"Reporting runbook\"):\n  socialhub-server moderation csam-reports\n  socialhub-server moderation csam-reported {id} --reference <authority report id>\n",
        subject.context.replace('_', " "),
        outcome.provider.as_deref().unwrap_or("hash match"),
        subject.account,
        subject.context,
        subject.reference,
    );
    if let Some(to) = state.settings.moderation.admin_email.clone() {
        let subject_line = format!(
            "{}: URGENT CSAM match, report required",
            state.settings.product_name
        );
        if let Err(e) = crate::api::deliver_email(
            state,
            &to,
            &subject_line,
            &body,
            &uuid::Uuid::new_v4().to_string(),
            json!({"email":to,"subject":subject_line,"body":body,"kind":"csam","report":id,"account":subject.account}),
        )
        .await
        {
            eprintln!("CSAM admin notification failed: {}", e.detail);
        }
    }
}

/// Handle a match in unverified pictures a reporter's device supplied (a chat message, a
/// profile, a message request): nothing proves who sent them, so nobody is suspended and the
/// reported account is not treated as the source. The record names the reporter first (they
/// supplied the material) and the reported account second, waits for a person (`to_review`)
/// and keeps only hashes like every match. Returns the record id.
pub async fn handle_unverified(
    state: &AppState,
    reporter: &str,
    reported: Option<&str>,
    target_kind: &str,
    report: &str,
    images: &[Image],
    outcome: &Outcome,
) -> Result<String> {
    let id = uuid::Uuid::new_v4().to_string();
    let now = state.now();
    let hashes: Vec<String> = images
        .iter()
        .map(|image| format!("{:x}", Sha256::digest(&image.bytes)))
        .collect();
    sqlx::query("INSERT INTO csam_reports(id,account_id,related_account_id,verified,context,reference,provider,detail,image_hashes,objects,status,created_at,retain_until)VALUES($1,$2,$3,false,'report_unverified',$4,$5,$6,$7,$8,'to_review',$9,$10)")
        .bind(&id).bind(reporter).bind(reported).bind(report)
        .bind(&outcome.provider).bind(&outcome.detail).bind(&hashes).bind(images.len() as i32)
        .bind(now).bind(now + chrono::Duration::days(state.settings.csam.report_days))
        .execute(&state.pool).await?;
    let body = format!(
        "Pictures a reporter's device supplied with a {} report matched known child sexual abuse material ({}).\n\nThis evidence is UNVERIFIED: it was not checked against content the server stores, so it does not show who sent it. Nobody was suspended automatically. Nothing was stored, only the hashes.\n\nRecord: {id}\nReporter (supplied the pictures): {reporter}\nReported account: {}\nReport: {report}\n\nA person must review it now (docs/reports/moderation-and-csam.md \"Reporting runbook\"):\n  socialhub-server moderation csam-reports\n  socialhub-server moderation account <id>\n  socialhub-server moderation csam-reported {id} --reference <authority report id>\n",
        target_kind.replace('_', " "),
        outcome.provider.as_deref().unwrap_or("hash match"),
        reported.unwrap_or("unknown"),
    );
    if let Some(to) = state.settings.moderation.admin_email.clone() {
        let subject_line = format!(
            "{}: URGENT unverified CSAM match in a report, review required",
            state.settings.product_name
        );
        if let Err(e) = crate::api::deliver_email(
            state,
            &to,
            &subject_line,
            &body,
            &uuid::Uuid::new_v4().to_string(),
            json!({"email":to,"subject":subject_line,"body":body,"kind":"csam","report":id,"account":reporter}),
        )
        .await
        {
            eprintln!("CSAM admin notification failed: {}", e.detail);
        }
    }
    Ok(id)
}

/// Admin: CSAM reports (metadata only; no content is ever stored).
pub async fn reports(state: &AppState) -> anyhow::Result<Vec<Value>> {
    Ok(sqlx::query_scalar("SELECT json_build_object('id',id,'account',account_id,'related_account',related_account_id,'verified',verified,'context',context,'reference',reference,'provider',provider,'status',status,'images',objects,'created_at',created_at,'reported_at',reported_at,'authority_reference',authority_reference) FROM csam_reports ORDER BY created_at DESC")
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
