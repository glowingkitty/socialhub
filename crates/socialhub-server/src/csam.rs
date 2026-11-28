//! Detection of known child sexual abuse material (docs/reports/moderation-and-csam.md, owner
//! decision 28 Nov 2026): hash matching with Microsoft PhotoDNA and Arachnid Shield (C3P) on
//! every image the server legitimately sees in plaintext — public post images and video frames,
//! reported content, and both profile images (the private one only at the stateless upload
//! check). Google's Content Safety classifier only prioritises human review.
//!
//! Settings (`SOCIALHUB_CSAM` JSON): `hash_providers` (any of `mock`, `photodna`, `arachnid`),
//! `classifier` (`none`, `mock`, `google`). Keys: `SOCIALHUB_PHOTODNA_KEY`,
//! `SOCIALHUB_ARACHNID_USER` / `SOCIALHUB_ARACHNID_TOKEN`, `SOCIALHUB_GOOGLE_CSAI_KEY`,
//! evidence key `SOCIALHUB_EVIDENCE_KEY` (32 bytes, hex).
//!
//! On a match: the content is blocked and never published or stored as normal content; the
//! image is preserved encrypted with the evidence key (no reviewer tool decrypts it), a report
//! record is opened for the legally required report (NCMEC / the competent authority), the
//! account is suspended, and the admin is emailed with ids only, never content.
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
    /// Days preserved evidence is kept before it must be reviewed for deletion.
    pub evidence_days: i64,
    #[serde(skip_serializing)]
    pub photodna_key: Option<String>,
    #[serde(skip_serializing)]
    pub arachnid_user: Option<String>,
    #[serde(skip_serializing)]
    pub arachnid_token: Option<String>,
    #[serde(skip_serializing)]
    pub google_key: Option<String>,
    #[serde(skip_serializing)]
    pub evidence_key: Option<String>,
}
impl Default for CsamSettings {
    fn default() -> Self {
        Self {
            hash_providers: vec![],
            classifier: "none".into(),
            photodna_url: "https://api.microsoftmoderator.com/photodna/v1.0/Match".into(),
            arachnid_url: "https://shield.projectarachnid.com/v1/media/".into(),
            timeout_ms: 15_000,
            evidence_days: 365,
            photodna_key: None,
            arachnid_user: None,
            arachnid_token: None,
            google_key: None,
            evidence_key: None,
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
        anyhow::ensure!(
            self.hash_providers.is_empty()
                || development
                || self.evidence_key.as_ref().is_some_and(|k| k.len() == 64),
            "CSAM detection needs SOCIALHUB_EVIDENCE_KEY (32 bytes hex) to preserve evidence"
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
    let response = reqwest::Client::builder()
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
    let response = reqwest::Client::builder()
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
pub async fn check(s: &CsamSettings, images: &[Image]) -> Outcome {
    let mut out = Outcome::default();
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

/// What the caller is checking.
pub struct Subject<'a> {
    pub account: &'a str,
    /// `public_post`, `report`, `public_profile_image`, `private_profile_image`.
    pub context: &'a str,
    /// The post, report or image-check id.
    pub reference: &'a str,
}

/// Handle a match: preserve the evidence encrypted, open a report record, suspend the account
/// and email the admin (ids only). Returns the report id.
pub async fn handle_match(
    state: &AppState,
    subject: &Subject<'_>,
    images: &[Image],
    outcome: &Outcome,
) -> Result<String> {
    let id = uuid::Uuid::new_v4().to_string();
    let now = state.now();
    let mut hashes = vec![];
    let key = state
        .settings
        .csam
        .evidence_key
        .as_deref()
        .and_then(|k| hex::decode(k).ok())
        .filter(|k| k.len() == 32)
        // Development only (validated): a per-process random key, so nothing is kept readable.
        .unwrap_or_else(|| socialhub_crypto::stream::random_bytes::<32>().to_vec());
    for (i, image) in images.iter().enumerate() {
        hashes.push(format!("{:x}", Sha256::digest(&image.bytes)));
        let context = json!({"purpose":"csam-evidence","report_id":id,"index":i});
        if let Ok(sealed) = socialhub_crypto::seal_bytes(&key, &image.bytes, &context) {
            let _ = state
                .objects
                .put(&format!("evidence-{id}-{i}"), sealed.to_string().as_bytes())
                .await;
        }
    }
    let mut tx = state.pool.begin().await?;
    sqlx::query("INSERT INTO csam_reports(id,account_id,context,reference,provider,detail,image_hashes,objects,status,created_at,retain_until)VALUES($1,$2,$3,$4,$5,$6,$7,$8,'to_report',$9,$10)")
        .bind(&id).bind(subject.account).bind(subject.context).bind(subject.reference)
        .bind(&outcome.provider).bind(&outcome.detail).bind(&hashes).bind(images.len() as i32)
        .bind(now).bind(now + chrono::Duration::days(state.settings.csam.evidence_days))
        .execute(&mut *tx).await?;
    // Suspended until a person decides (far future; lifted only by an admin).
    sqlx::query("INSERT INTO account_restrictions(account_id,suspended_until,note,updated_at)VALUES($1,$2,'csam match',$3) ON CONFLICT(account_id) DO UPDATE SET suspended_until=excluded.suspended_until,note=excluded.note,updated_at=excluded.updated_at")
        .bind(subject.account).bind(now + chrono::Duration::days(3650)).bind(now)
        .execute(&mut *tx).await?;
    tx.commit().await?;
    let body = format!(
        "A {} matched known child sexual abuse material ({}).\n\nThe content was blocked, preserved encrypted as evidence and the account was suspended.\nNo content is attached or shown.\n\nReport: {id}\nAccount: {}\nContext: {} {}\n\nNext steps (legally required, see docs/reports/moderation-and-csam.md \"Reporting runbook\"):\n  socialhub-server moderation csam-reports\n  socialhub-server moderation csam-reported {id} --reference <authority report id>\n",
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
    Ok(id)
}

/// Admin: open CSAM reports (metadata only; evidence is never shown).
pub async fn reports(state: &AppState) -> anyhow::Result<Vec<Value>> {
    Ok(sqlx::query_scalar("SELECT json_build_object('id',id,'account',account_id,'context',context,'reference',reference,'provider',provider,'status',status,'images',objects,'created_at',created_at,'reported_at',reported_at,'authority_reference',authority_reference) FROM csam_reports ORDER BY created_at DESC")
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
