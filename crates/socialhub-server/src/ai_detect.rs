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

/// Minimum score for a pixel-based AI label. Deployment settings may be stricter.
pub const MIN_AI_LABEL_SCORE: f64 = 0.90;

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
            threshold: MIN_AI_LABEL_SCORE,
            // Posting and picture uploads wait for this at most once per outage window; after a
            // failure the provider is skipped for a while (provider_health::paused).
            timeout_ms: 8_000,
            api_user: None,
            api_secret: None,
        }
    }
}
impl AiDetectionSettings {
    pub fn labels(&self, score: f64) -> bool {
        score >= self.threshold.max(MIN_AI_LABEL_SCORE)
    }

    pub fn validate(&self, development: bool) -> anyhow::Result<()> {
        anyhow::ensure!(
            matches!(
                self.provider.as_str(),
                "none" | "mock" | "mock_quota" | "sightengine"
            ),
            "AI detection provider must be none, mock or sightengine"
        );
        anyhow::ensure!(
            !self.provider.starts_with("mock") || development,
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
pub(crate) fn mock_analysis(image: &Image) -> Option<Analysis> {
    let rgb = crate::image_limits::decode(&image.bytes)?.to_rgb8();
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

/// Why Sightengine could not check an image. `persistent` failures (used-up plan, rejected
/// credentials, no provider) don't heal by retrying: the owner is alerted and users are told the
/// checks are paused instead of "try again in a few minutes" (provider_health.rs).
#[derive(Clone, Debug, PartialEq)]
pub enum Failure {
    /// The plan's usage limit is used up (Sightengine `usage_limit`).
    Quota(String),
    /// The API user or secret was refused.
    Credentials(String),
    /// No checking provider is configured.
    NotConfigured,
    /// Too many requests right now (Sightengine `rate_limit`).
    Busy(String),
    /// No answer in time.
    Timeout,
    /// The service could not be reached.
    Unreachable(String),
    /// The service answered with a server error (HTTP 5xx).
    ServerError(u16),
    /// An answer we couldn't use (an unknown error, a broken response).
    BadResponse(String),
    /// Not asked: it failed with this problem moments ago (provider_health::paused). Never
    /// recorded as a new failure, so the pause runs out and the next call tries again.
    Paused(&'static str),
}
impl Failure {
    /// A short stable name for logs, the status table and alerts.
    pub fn problem(&self) -> &'static str {
        match self {
            Self::Quota(_) => "quota_exhausted",
            Self::Credentials(_) => "credentials_rejected",
            Self::NotConfigured => "not_configured",
            Self::Busy(_) => "rate_limited",
            Self::Timeout => "timeout",
            Self::Unreachable(_) => "unreachable",
            Self::ServerError(_) => "server_error",
            Self::BadResponse(_) => "bad_response",
            Self::Paused(problem) => problem,
        }
    }
    /// What the provider said (no secrets: its own error message, or the transport error).
    pub fn detail(&self) -> String {
        match self {
            Self::Quota(d)
            | Self::Credentials(d)
            | Self::Busy(d)
            | Self::Unreachable(d)
            | Self::BadResponse(d) => d.chars().take(400).collect(),
            Self::NotConfigured => "no AI-detection provider configured".into(),
            Self::Timeout => "no answer in time".into(),
            Self::ServerError(code) => format!("http {code}"),
            Self::Paused(problem) => format!("not asked: failed with {problem} moments ago"),
        }
    }
    /// Retrying in a few minutes won't help; someone has to act.
    pub fn persistent(&self) -> bool {
        match self {
            Self::Quota(_) | Self::Credentials(_) | Self::NotConfigured => true,
            Self::Paused(problem) => {
                matches!(
                    *problem,
                    "quota_exhausted" | "credentials_rejected" | "not_configured"
                )
            }
            _ => false,
        }
    }
    /// A real call that failed (not a skipped one): worth recording in provider_health.
    pub fn asked(&self) -> bool {
        !matches!(self, Self::Paused(_))
    }
}

/// The stable problem name stored in `provider_status`, back as a [`Failure::Paused`].
pub fn paused_failure(problem: &str) -> Failure {
    Failure::Paused(match problem {
        "quota_exhausted" => "quota_exhausted",
        "credentials_rejected" => "credentials_rejected",
        "not_configured" => "not_configured",
        "rate_limited" => "rate_limited",
        "timeout" => "timeout",
        "unreachable" => "unreachable",
        "server_error" => "server_error",
        _ => "bad_response",
    })
}

/// Classify a Sightengine error answer (`{"status":"failure","error":{"type","code","message"}}`).
pub fn sightengine_failure(v: &Value) -> Failure {
    let kind = v["error"]["type"]
        .as_str()
        .unwrap_or("")
        .to_ascii_lowercase();
    let message = v["error"]["message"].as_str().unwrap_or("").to_owned();
    let detail = format!("{kind}: {message}");
    let lower = message.to_ascii_lowercase();
    if kind.contains("usage_limit") || kind.contains("quota") || lower.contains("usage limit") {
        Failure::Quota(detail)
    } else if kind.contains("rate_limit") || kind.contains("concurren") {
        Failure::Busy(detail)
    } else if kind.contains("credential")
        || kind.contains("auth")
        || lower.contains("api_user")
        || lower.contains("api_secret")
        || lower.contains("credentials")
    {
        Failure::Credentials(detail)
    } else {
        Failure::BadResponse(detail)
    }
}

/// Analyse one image with the given Sightengine models (comma list of `genai`, `nudity-2.1`,
/// `face-attributes`); `None` when it could not be checked.
pub async fn analyze(s: &AiDetectionSettings, image: &Image, models: &str) -> Option<Analysis> {
    analyze_checked(s, image, models).await.ok()
}

/// [`analyze`] with the reason when the image could not be checked.
pub async fn analyze_checked(
    s: &AiDetectionSettings,
    image: &Image,
    models: &str,
) -> Result<Analysis, Failure> {
    match s.provider.as_str() {
        "mock" => mock_analysis(image)
            .ok_or_else(|| Failure::BadResponse("mock: unreadable image".into())),
        // Tests: a provider whose plan is used up (every call fails like Sightengine's
        // `usage_limit`).
        "mock_quota" => Err(sightengine_failure(
            &json!({"status":"failure","error":{"type":"usage_limit","code":31,"message":"30-day usage limit reached."}}),
        )),
        "sightengine" => {
            let (Some(user), Some(secret)) = (s.api_user.clone(), s.api_secret.clone()) else {
                return Err(Failure::NotConfigured);
            };
            let part = reqwest::multipart::Part::bytes(image.bytes.clone())
                .file_name("media.jpg")
                .mime_str(image.mime)
                .map_err(|e| Failure::BadResponse(format!("media type: {e}")))?;
            let form = reqwest::multipart::Form::new()
                .text("models", models.to_owned())
                .text("api_user", user)
                .text("api_secret", secret)
                .part("media", part);
            let client = crate::http::builder()
                .timeout(Duration::from_millis(s.timeout_ms))
                .build()
                .map_err(|e| Failure::Unreachable(format!("client: {e}")))?;
            let response = client
                .post(&s.url)
                .multipart(form)
                .send()
                .await
                .map_err(|e| {
                    if e.is_timeout() {
                        Failure::Timeout
                    } else {
                        Failure::Unreachable(e.without_url().to_string())
                    }
                })?;
            let http = response.status().as_u16();
            let body = response.bytes().await.map_err(|e| {
                if e.is_timeout() {
                    Failure::Timeout
                } else {
                    Failure::Unreachable(e.without_url().to_string())
                }
            })?;
            let parsed = serde_json::from_slice::<Value>(&body).ok();
            // A usage-limit or credentials answer may come with a 4xx status: classify the body.
            let v = match parsed {
                Some(v) if v["status"] == "success" || v["error"].is_object() => v,
                _ if http >= 500 => return Err(Failure::ServerError(http)),
                Some(_) => {
                    return Err(Failure::BadResponse(format!(
                        "http {http}: unexpected answer"
                    )))
                }
                None => return Err(Failure::BadResponse(format!("http {http}: not JSON"))),
            };
            if v["status"] != "success" {
                return Err(sightengine_failure(&v));
            }
            let n = &v["nudity"];
            let mut explicit = ["sexual_activity", "sexual_display", "erotica"]
                .iter()
                .filter_map(|k| n[*k].as_f64())
                .peekable();
            if models.split(',').any(|model| model == "nudity-2.1") && explicit.peek().is_none() {
                return Err(Failure::BadResponse("missing nudity result".into()));
            }
            let explicit = explicit.fold(0.0, f64::max);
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
            Ok(Analysis {
                ai_generated: v["type"]["ai_generated"].as_f64().unwrap_or(0.0),
                explicit,
                faces,
            })
        }
        _ => Err(Failure::NotConfigured),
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
            out.push(json!({"index":index,"ai_generated":(p * 1000.0).round() / 1000.0,"ai":s.labels(p)}));
        }
    }
    (json!(out), calls)
}

#[cfg(test)]
mod failure_tests {
    use super::*;

    #[test]
    fn cutoff_uses_full_precision_and_cannot_be_configured_below_the_floor() {
        let settings = AiDetectionSettings {
            threshold: 0.8,
            ..Default::default()
        };
        assert!(!settings.labels(0.8999));
        assert!(settings.labels(0.90));
        let stricter = AiDetectionSettings {
            threshold: 0.98,
            ..settings
        };
        assert!(!stricter.labels(0.979999));
        assert!(stricter.labels(0.98));
    }

    #[test]
    fn sightengine_errors_are_told_apart() {
        let quota = json!({"status":"failure","error":{"type":"usage_limit","code":31,"message":"30-day usage limit reached. Please upgrade your plan"}});
        assert_eq!(sightengine_failure(&quota).problem(), "quota_exhausted");
        assert!(sightengine_failure(&quota).persistent());
        let keys = json!({"status":"failure","error":{"type":"credentials_error","code":23,"message":"Incorrect api_user or api_secret"}});
        assert_eq!(sightengine_failure(&keys).problem(), "credentials_rejected");
        assert!(sightengine_failure(&keys).persistent());
        let busy = json!({"status":"failure","error":{"type":"rate_limit","code":32,"message":"Too many requests"}});
        assert_eq!(sightengine_failure(&busy).problem(), "rate_limited");
        assert!(!sightengine_failure(&busy).persistent());
        let odd =
            json!({"status":"failure","error":{"type":"media_error","message":"Image too small"}});
        assert_eq!(sightengine_failure(&odd).problem(), "bad_response");
        assert!(!Failure::Timeout.persistent());
        assert_eq!(Failure::ServerError(503).problem(), "server_error");
        assert!(!Failure::ServerError(503).persistent());
        assert!(paused_failure("quota_exhausted").persistent());
        assert!(!paused_failure("timeout").persistent());
        assert!(!paused_failure("quota_exhausted").asked());
    }
}
