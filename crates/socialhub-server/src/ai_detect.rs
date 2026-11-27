//! Detection of AI-generated images and videos in public posts (Sightengine `genai`), shown as
//! an "AI generated" label on the media. Met and close-friends media are end-to-end encrypted
//! and never sent (docs/specs/posting.md "AI labels").
//!
//! Providers (`SOCIALHUB_AI_DETECTION` JSON): `none` (default, no labels), `mock` (tests: an
//! image that is mostly cyan scores 0.99), `sightengine` (keys `SOCIALHUB_SIGHTENGINE_API_USER`
//! and `SOCIALHUB_SIGHTENGINE_API_SECRET`). A failed call leaves the media unlabelled.
use crate::moderation::Image;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::time::Duration;

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq)]
#[serde(default, deny_unknown_fields)]
pub struct AiDetectionSettings {
    pub provider: String,
    pub url: String,
    /// Label media whose highest score reaches this.
    pub threshold: f64,
    pub timeout_ms: u64,
    #[serde(skip_serializing)]
    pub api_user: Option<String>,
    #[serde(skip_serializing)]
    pub api_secret: Option<String>,
}
impl Default for AiDetectionSettings {
    fn default() -> Self {
        Self {
            provider: "none".into(),
            url: "https://api.sightengine.com/1.0/check.json".into(),
            threshold: 0.8,
            timeout_ms: 15_000,
            api_user: None,
            api_secret: None,
        }
    }
}
impl AiDetectionSettings {
    pub fn validate(&self, development: bool) -> anyhow::Result<()> {
        anyhow::ensure!(
            matches!(self.provider.as_str(), "none" | "mock" | "sightengine"),
            "AI detection provider must be none, mock or sightengine"
        );
        anyhow::ensure!(
            self.provider != "mock" || development,
            "the mock AI detection provider is for development and tests only"
        );
        anyhow::ensure!(
            self.provider != "sightengine"
                || (self.api_user.is_some() && self.api_secret.is_some()),
            "sightengine needs SOCIALHUB_SIGHTENGINE_API_USER and SOCIALHUB_SIGHTENGINE_API_SECRET"
        );
        anyhow::ensure!(
            (0.0..=1.0).contains(&self.threshold),
            "threshold must be 0–1"
        );
        Ok(())
    }
}

/// The probability (0–1) that one image is AI-generated; `None` when it could not be checked.
pub async fn score(s: &AiDetectionSettings, image: &Image) -> Option<f64> {
    match s.provider.as_str() {
        "mock" => {
            let rgb = image::load_from_memory(&image.bytes).ok()?.to_rgb8();
            let total = rgb.pixels().len().max(1);
            let cyan = rgb
                .pixels()
                .filter(|p| p[0] < 16 && p[1] > 240 && p[2] > 240)
                .count();
            Some(if cyan * 2 > total { 0.99 } else { 0.01 })
        }
        "sightengine" => {
            let form = reqwest::multipart::Form::new()
                .text("models", "genai")
                .text("api_user", s.api_user.clone()?)
                .text("api_secret", s.api_secret.clone()?)
                .part(
                    "media",
                    reqwest::multipart::Part::bytes(image.bytes.clone())
                        .file_name("media.jpg")
                        .mime_str(image.mime)
                        .ok()?,
                );
            let response = reqwest::Client::builder()
                .timeout(Duration::from_millis(s.timeout_ms))
                .build()
                .ok()?
                .post(&s.url)
                .multipart(form)
                .send()
                .await
                .ok()?;
            let v: Value = serde_json::from_slice(&response.bytes().await.ok()?).ok()?;
            (v["status"] == "success")
                .then(|| v["type"]["ai_generated"].as_f64())
                .flatten()
        }
        _ => None,
    }
}

/// Labels for each media item from its images (a photo: one variant; a video: poster and
/// keyframes, highest score wins): `[{index, ai_generated, ai}]`, plus the calls made.
pub async fn labels(s: &AiDetectionSettings, items: &[(usize, Vec<Image>)]) -> (Value, u32) {
    if s.provider == "none" {
        return (Value::Null, 0);
    }
    let mut out = vec![];
    let mut calls = 0;
    for (index, images) in items {
        let mut best: Option<f64> = None;
        for image in images {
            calls += 1;
            if let Some(p) = score(s, image).await {
                best = Some(best.map_or(p, |b: f64| b.max(p)));
            }
        }
        if let Some(p) = best {
            out.push(json!({"index":index,"ai_generated":(p * 1000.0).round() / 1000.0,"ai":p >= s.threshold}));
        }
    }
    (json!(out), calls)
}
