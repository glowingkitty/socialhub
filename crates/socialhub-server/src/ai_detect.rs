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

/// What Sightengine says about one image.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Analysis {
    /// Probability that the image is AI-generated.
    pub ai_generated: f64,
    /// Explicit nudity or sexual content (Instagram-like standard: swimwear, bikinis and
    /// cleavage are fine; sexual activity, sexual display and erotica are not).
    pub explicit: f64,
    /// Faces as fractions of the image: (width, height, detection probability).
    pub faces: Vec<(f64, f64, f64)>,
}
/// Block at this explicit-content probability.
pub const EXPLICIT_AT: f64 = 0.5;

/// Generated test markers for the mock (never real content): mostly cyan = AI-generated,
/// mostly hot pink = explicit, a skin-tone block covering ≥ 10 % of the picture = one face,
/// a blue band on beige = swimwear (allowed).
fn mock(image: &Image) -> Option<Analysis> {
    let rgb = image::load_from_memory(&image.bytes).ok()?.to_rgb8();
    let (w, h) = rgb.dimensions();
    let total = rgb.pixels().len().max(1);
    let share = |f: &dyn Fn(&image::Rgb<u8>) -> bool| {
        rgb.pixels().filter(|p| f(p)).count() as f64 / total as f64
    };
    let cyan = share(&|p| p[0] < 16 && p[1] > 240 && p[2] > 240);
    let pink = share(&|p| p[0] > 240 && (10..=40).contains(&p[1]) && (130..=165).contains(&p[2]));
    let skin = share(&|p| {
        (214..=234).contains(&p[0]) && (162..=182).contains(&p[1]) && (95..=115).contains(&p[2])
    });
    let side = skin.sqrt();
    let _ = (w, h);
    Some(Analysis {
        ai_generated: if cyan > 0.5 { 0.99 } else { 0.01 },
        explicit: if pink > 0.5 { 0.97 } else { 0.01 },
        faces: if skin >= 0.1 {
            vec![(side, side, 0.98)]
        } else {
            vec![]
        },
    })
}

/// Analyse one image with the given Sightengine models (comma list of `genai`, `nudity-2.1`,
/// `face-attributes`); `None` when it could not be checked.
pub async fn analyze(s: &AiDetectionSettings, image: &Image, models: &str) -> Option<Analysis> {
    match s.provider.as_str() {
        "mock" => mock(image),
        "sightengine" => {
            let form = reqwest::multipart::Form::new()
                .text("models", models.to_owned())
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
            if v["status"] != "success" {
                return None;
            }
            let n = &v["nudity"];
            let explicit = ["sexual_activity", "sexual_display", "erotica"]
                .iter()
                .filter_map(|k| n[*k].as_f64())
                .fold(0.0, f64::max);
            let faces = v["faces"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|f| {
                    Some((
                        f["x2"].as_f64()? - f["x1"].as_f64()?,
                        f["y2"].as_f64()? - f["y1"].as_f64()?,
                        f["attributes"]["face"]
                            .as_f64()
                            .or_else(|| f["prob"].as_f64())
                            .unwrap_or(1.0),
                    ))
                })
                .collect();
            Some(Analysis {
                ai_generated: v["type"]["ai_generated"].as_f64().unwrap_or(0.0),
                explicit,
                faces,
            })
        }
        _ => None,
    }
}

/// The probability (0–1) that one image is AI-generated; `None` when it could not be checked.
pub async fn score(s: &AiDetectionSettings, image: &Image) -> Option<f64> {
    analyze(s, image, "genai").await.map(|a| a.ai_generated)
}

/// Whether any image shows explicit nudity or sexual content (public posts and profile
/// images); `None` when the check is off or failed.
pub async fn explicit(s: &AiDetectionSettings, images: &[Image]) -> Option<bool> {
    if s.provider == "none" {
        return None;
    }
    let mut any = false;
    for image in images {
        any |= analyze(s, image, "nudity-2.1").await?.explicit >= EXPLICIT_AT;
    }
    Some(any)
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
