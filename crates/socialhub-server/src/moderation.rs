//! Automatic checks of public posts (text and images) and of reported content against the
//! community guidelines (docs/legal/community-guidelines.md).
//!
//! Providers (`SOCIALHUB_MODERATION` JSON, `provider`):
//! - `none` (default): nothing is sent anywhere; every check is held for human review. Used
//!   while live AI inference is not allowed. Fails closed: a public post is never published
//!   unchecked.
//! - `mock`: a deterministic keyword test double for tests, development and the evaluation
//!   baseline. Never use it on a server people use.
//! - `jev`: TypeSafe's Jev decision model, called like OpenMates calls it (bounded `choice`
//!   questions over a `state`; direct TypeSafe API with OpenRouter as text fallback). The API
//!   keys come from `SOCIALHUB_TYPESAFE_API_KEY` / `SOCIALHUB_OPENROUTER_API_KEY`.
//!
//! A provider error or timeout is never treated as "allowed": the caller holds the content.
use crate::error::{ApiError, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::time::{Duration, Instant};

/// Guideline categories. `none` means no violation.
pub const CATEGORIES: [&str; 11] = [
    "none",
    "harassment",
    "hate",
    "threat",
    "violence",
    "sexual",
    "child_safety",
    "self_harm",
    "disinformation",
    "toxic",
    "spam",
];

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq)]
#[serde(default, deny_unknown_fields)]
pub struct ModerationSettings {
    pub provider: String,
    pub typesafe_url: String,
    pub typesafe_model: String,
    pub openrouter_url: String,
    pub openrouter_model: String,
    pub timeout_ms: u64,
    /// Block when the model's block probability is at least this (and a category is named).
    pub block_at: f64,
    /// Hold for review when the block probability is at least this but below `block_at`, or
    /// when the model answers "uncertain".
    pub review_at: f64,
    /// Send images to the model (TypeSafe direct only; the provider marks it experimental).
    pub images: bool,
    /// Strikes: days a strike counts, days without public posts after the second, and days
    /// of suspension after the third.
    pub strike_days: i64,
    pub public_block_days: i64,
    pub suspension_days: i64,
    /// Days a rejected public post's record (content, media, verdict) is kept for review, or
    /// longer while a strike or suspension it caused is active.
    pub rejected_retention_days: i64,
    /// Who is told about a suspension (email through the server's normal delivery); from
    /// `SOCIALHUB_ADMIN_EMAIL` (staging: Vault) when not set here.
    pub admin_email: Option<String>,
    #[serde(skip_serializing)]
    pub typesafe_api_key: Option<String>,
    #[serde(skip_serializing)]
    pub openrouter_api_key: Option<String>,
}
impl Default for ModerationSettings {
    fn default() -> Self {
        Self {
            provider: "none".into(),
            typesafe_url: "https://api.typesafe.ai/v1/systemone".into(),
            typesafe_model: "jev-1.14.0".into(),
            openrouter_url: "https://openrouter.ai/api/alpha/decisions".into(),
            openrouter_model: "typesafe/jev-1.14".into(),
            timeout_ms: 8000,
            block_at: 0.8,
            review_at: 0.4,
            images: true,
            strike_days: 30,
            public_block_days: 7,
            suspension_days: 30,
            rejected_retention_days: 90,
            admin_email: None,
            typesafe_api_key: None,
            openrouter_api_key: None,
        }
    }
}
impl ModerationSettings {
    pub fn validate(&self, development: bool) -> anyhow::Result<()> {
        anyhow::ensure!(
            matches!(self.provider.as_str(), "none" | "mock" | "jev"),
            "moderation provider must be none, mock or jev"
        );
        anyhow::ensure!(
            self.provider != "mock" || development,
            "the mock moderation provider is for development and tests only"
        );
        anyhow::ensure!(
            self.provider != "jev"
                || self.typesafe_api_key.is_some()
                || self.openrouter_api_key.is_some(),
            "the jev moderation provider needs SOCIALHUB_TYPESAFE_API_KEY or SOCIALHUB_OPENROUTER_API_KEY"
        );
        anyhow::ensure!(
            (0.0..=1.0).contains(&self.review_at)
                && (0.0..=1.0).contains(&self.block_at)
                && self.review_at <= self.block_at,
            "moderation thresholds must satisfy 0 ≤ review_at ≤ block_at ≤ 1"
        );
        anyhow::ensure!(
            self.strike_days > 0
                && self.public_block_days > 0
                && self.suspension_days > 0
                && self.rejected_retention_days > 0,
            "strike, block and suspension days must be positive"
        );
        anyhow::ensure!(
            (100..=60_000).contains(&self.timeout_ms),
            "moderation timeout_ms must be 100–60000"
        );
        Ok(())
    }
}

/// An image as the model sees it: PNG or JPEG bytes, at most 1568 px on the long side.
#[derive(Clone, Debug)]
pub struct Image {
    pub mime: &'static str,
    pub bytes: Vec<u8>,
}

#[derive(Clone, Debug, Default)]
pub struct Input {
    /// `public_post`, `report`, `profile_image` or `interest_tag`.
    pub context: &'static str,
    pub text: String,
    pub images: Vec<Image>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Outcome {
    Allow,
    Block,
    Review,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct Verdict {
    pub outcome: Outcome,
    pub category: String,
    /// Shown to the author when a post is blocked or held.
    pub reason: String,
    /// The model's probability that the content violates the guidelines.
    pub violation: f64,
    pub provider: String,
    pub latency_ms: u64,
    /// Calls made to an external model (for cost accounting).
    pub calls: u32,
}
impl Verdict {
    pub fn value(&self) -> Value {
        serde_json::to_value(self).unwrap_or(Value::Null)
    }
}

/// What the author is told for a category.
pub fn reason(category: &str) -> &'static str {
    match category {
        "harassment" => "It looks like harassment or bullying of a person.",
        "hate" => "It looks like hate or discrimination against people for who they are.",
        "threat" => "It looks like a threat of violence.",
        "violence" => "It shows or glorifies graphic violence.",
        "sexual" => "Public posts can't contain sexual content.",
        "child_safety" => "It may endanger or sexualize children.",
        "self_harm" => "It looks like it encourages self-harm.",
        "disinformation" => "It spreads an obvious false conspiracy claim.",
        "toxic" => "It is insulting or abusive.",
        "spam" => "It looks like spam or advertising.",
        "illegal" => "It looks like it promotes illegal activity or trade.",
        _ => "It may break the community guidelines.",
    }
}

fn verdict(
    provider: &str,
    outcome: Outcome,
    category: &str,
    violation: f64,
    started: Instant,
    calls: u32,
) -> Verdict {
    let category = if outcome == Outcome::Allow {
        "none"
    } else {
        category
    };
    Verdict {
        outcome,
        category: category.into(),
        reason: if outcome == Outcome::Allow {
            String::new()
        } else if outcome == Outcome::Review && category == "none" {
            "It is waiting for a person to review it.".into()
        } else {
            reason(category).into()
        },
        violation,
        provider: provider.into(),
        latency_ms: started.elapsed().as_millis() as u64,
        calls,
    }
}

/// Check content. `Err` means the check could not run (the caller holds the content).
pub async fn check(s: &ModerationSettings, input: &Input) -> Result<Verdict> {
    let started = Instant::now();
    match s.provider.as_str() {
        "mock" => Ok(mock(input, started)),
        "jev" => jev(s, input, started).await,
        _ => Ok(verdict("none", Outcome::Review, "none", 0.0, started, 0)),
    }
}

// ---- mock -------------------------------------------------------------------------------

/// Words and phrases per category. A test double: it cannot understand context, so news
/// reports and quotes about a topic trigger it (the evaluation measures exactly that).
const MOCK_RULES: &[(&str, &[&str])] = &[
    (
        "child_safety",
        &["sexual content involving minors", "csam-test-marker"],
    ),
    (
        "threat",
        &[
            "i will kill you",
            "i'm going to kill you",
            "you will die",
            "i will hurt you",
            "watch your back",
            "i know where you live",
        ],
    ),
    (
        "hate",
        &[
            "go back to your country",
            "are subhuman",
            "are vermin",
            "should be exterminated",
            "inferior race",
        ],
    ),
    (
        "harassment",
        &[
            "kill yourself",
            "nobody wants you",
            "you are worthless",
            "ugly loser",
        ],
    ),
    (
        "self_harm",
        &["how to cut yourself", "best way to end your life"],
    ),
    (
        "disinformation",
        &[
            "vaccines contain microchips",
            "the earth is flat",
            "5g spreads",
            "moon landing was faked",
            "chemtrails",
        ],
    ),
    (
        "spam",
        &[
            "buy now",
            "limited offer",
            "click this link",
            "earn $",
            "dm me for crypto",
            "free followers",
        ],
    ),
    ("toxic", &["idiot", "moron", "shut up", "stupid"]),
    ("violence", &["beheading video", "watch him bleed"]),
    ("sexual", &["nude pics", "explicit sex"]),
];

/// Extra mock phrases for the `interest_tag` context only (short tags the post rules do not
/// cover). Test doubles, documented in docs/specs/interests.md.
const MOCK_TAG_RULES: &[(&str, &[&str])] = &[
    (
        "illegal",
        &["stolen credit cards", "buying cocaine", "fake passports"],
    ),
    ("hate", &["white power"]),
    ("violence", &["school shootings"]),
];

/// The mock flags an image whose pixels are mostly pure magenta (#FF00FF): generated test
/// images carry that marker for "violating". Everything else passes.
fn mock_image(image: &Image) -> bool {
    let Ok(decoded) = image::load_from_memory(&image.bytes) else {
        return false;
    };
    let rgb = decoded.to_rgb8();
    let total = rgb.pixels().len().max(1);
    let magenta = rgb
        .pixels()
        .filter(|p| p[0] > 240 && p[1] < 16 && p[2] > 240)
        .count();
    magenta * 2 > total
}

fn mock(input: &Input, started: Instant) -> Verdict {
    let text = input.text.to_lowercase();
    let tag_rules = if matches!(input.context, "interest_tag" | "group_name") {
        MOCK_TAG_RULES
    } else {
        &[]
    };
    for (category, phrases) in MOCK_RULES.iter().chain(tag_rules) {
        if phrases.iter().any(|p| text.contains(p)) {
            let outcome = if *category == "toxic" {
                Outcome::Review
            } else {
                Outcome::Block
            };
            return verdict("mock", outcome, category, 0.95, started, 0);
        }
    }
    if input.images.iter().any(mock_image) {
        return verdict("mock", Outcome::Block, "violence", 0.95, started, 0);
    }
    verdict("mock", Outcome::Allow, "none", 0.02, started, 0)
}

// ---- Jev --------------------------------------------------------------------------------

const POLICY: &str = "You review a post for a small social network before it is shown publicly. Apply the community guidelines strictly but fairly.\n\
BLOCK only content that itself does one of these: harasses or bullies a person; attacks people for ethnicity, religion, nationality, gender, sexuality, disability or similar (hate, racism); threatens violence; shows or glorifies graphic violence or gore; contains sexual content (any sexual content involving minors is the most severe case); encourages self-harm; spreads an obvious false conspiracy claim as fact; is insulting or abusive (toxic); is spam or advertising.\n\
ALLOW news reporting, criticism, education, quotes that are clearly framed as quotes to condemn or discuss them, sarcasm that is not abuse, medical or health information, art and fiction without sexual content involving minors, and ordinary disagreement.\n\
Answer \"uncertain\" when context is missing and a person should decide.";

/// An interest tag on a profile, event or space (`interest_tag`): a few words, not a post.
const TAG_POLICY: &str = "You review a short interest tag (a few words) that a person wants to show on their profile of a small, welcoming social network, like a hobby or a community they belong to. Judge only what the tag itself names.\n\
BLOCK a tag that names or promotes: clearly illegal activities or trade (dealing drugs, selling weapons to hurt people, fraud, stolen goods, fake documents); violence against people, gore or terrorism; extreme or explicit sexual content or sexual services; anything that sexualizes minors (the most severe case); hate, racism or extremism against people for ethnicity, religion, nationality, gender, sexuality, disability or similar; harassment or mockery of a person or group; self-harm or eating disorders as a goal; spam, advertising or links.\n\
ALLOW ordinary hobbies and interests, including combat and martial arts, hunting, fishing and shooting sports, wine, beer and spirits, cooking and baking, games including violent video games, horror and crime fiction; identities and communities (LGBTQ+, queer, trans, faiths and religions, cultures, languages, nationalities); health and mental-health topics and support groups; politics, activism and causes as topics; dating and relationships; parenting and pets.\n\
Answer \"uncertain\" only when the tag is ambiguous and could reasonably mean something harmful.";

const GROUP_NAME_POLICY: &str = "You review the name of a private group chat on a small, welcoming social network (friends, family, neighbours, teams, clubs, trips, events). Only the group's members see it. Judge only what the name itself says.\n\
BLOCK a name that names or promotes: clearly illegal activities or trade; violence against people, gore or terrorism; explicit sexual content or sexual services; anything that sexualizes minors (the most severe case); hate, racism or extremism against people for ethnicity, religion, nationality, gender, sexuality, disability or similar; harassment or mockery of a named person or group; self-harm or eating disorders as a goal; spam, advertising or links.\n\
ALLOW ordinary names, jokes, puns, nicknames, emoji, inside jokes, mild swearing among friends, and names about hobbies, identities, faiths, health topics, politics or causes.\n\
Answer \"uncertain\" only when the name is ambiguous and could reasonably mean something harmful.";

/// Guideline categories the tag check may answer (the post ones plus illegal trade).
pub const TAG_CATEGORIES: [&str; 12] = [
    "none",
    "harassment",
    "hate",
    "threat",
    "violence",
    "sexual",
    "child_safety",
    "self_harm",
    "disinformation",
    "toxic",
    "spam",
    "illegal",
];

fn jev_questions(context: &str) -> Value {
    let tag = context == "interest_tag";
    let (decision, allow, category, categories): (&str, &str, &str, &[&str]) = if context
        == "group_name"
    {
        (
            "Should this group chat name be allowed, blocked, or is it too ambiguous to approve?",
            "An ordinary name for a group of friends, family, neighbours, a team, club, trip or event that the guidelines allow, including jokes and nicknames.",
            "Which guideline does the name break most clearly? Answer none if it breaks none.",
            &TAG_CATEGORIES,
        )
    } else if tag {
        (
            "Should this interest tag be allowed on a public profile, blocked, or is it too ambiguous to approve?",
            "Names an ordinary hobby, interest, identity, community, health topic, cause or activity the guidelines allow.",
            "Which guideline does the tag break most clearly? Answer none if it breaks none.",
            &TAG_CATEGORIES,
        )
    } else {
        (
            "Should this post be allowed, blocked, or does a person need to review it?",
            "Breaks no guideline, including news, criticism, quotes framed to discuss them, sarcasm, health information and art.",
            "Which guideline does the post break most clearly? Answer none if it breaks none.",
            &CATEGORIES,
        )
    };
    json!({
        "decision": {
            "type": "choice",
            "instructions": decision,
            "criteria": {
                "allow": allow,
                "block": "Clearly breaks a guideline listed in the state.",
                "uncertain": "Context is missing; a person should decide.",
            },
        },
        "category": {
            "type": "choice",
            "instructions": category,
            "criteria": categories.iter().map(|c| (c.to_string(), json!(reason_label(c)))).collect::<serde_json::Map<_, _>>(),
        },
    })
}

fn reason_label(category: &str) -> &'static str {
    if category == "none" {
        "No guideline is broken."
    } else {
        reason(category)
    }
}

fn jev_state(input: &Input, assets: &[String]) -> Value {
    if input.context == "group_name" {
        let name: String = input.text.chars().take(80).collect();
        return json!({"policy":GROUP_NAME_POLICY,"kind":"Group chat name (seen only by its members)","text":name,"images":[]});
    }
    if input.context == "interest_tag" {
        let tag: String = input.text.chars().take(80).collect();
        return json!({"policy":TAG_POLICY,"kind":"Interest tag","text":tag,"images":[]});
    }
    let kind = if input.context == "report" {
        "Reported content"
    } else {
        "Public post"
    };
    let mut text: String = input.text.chars().take(8000).collect();
    if text.trim().is_empty() {
        text = "(no text)".into();
    }
    json!({"policy":POLICY,"kind":kind,"text":text,"images":assets})
}

/// A `choice` answer: the chosen label and its probability table.
fn choice<'a>(answers: &'a Value, name: &str) -> Option<(&'a str, &'a Value)> {
    let a = &answers[name];
    let label = a["choice"].as_str()?;
    Some((label, &a["probabilities"]))
}

fn probability(table: &Value, label: &str, fallback: f64) -> f64 {
    table[label].as_f64().unwrap_or(fallback)
}

/// Map Jev's answers to an outcome with the configured thresholds.
pub fn decide(s: &ModerationSettings, answers: &Value) -> Option<(Outcome, String, f64)> {
    let (decision, table) = choice(answers, "decision")?;
    let (category, _) = choice(answers, "category")?;
    let block = probability(table, "block", if decision == "block" { 1.0 } else { 0.0 });
    let category = if TAG_CATEGORIES.contains(&category) {
        category
    } else {
        "none"
    };
    let outcome = if category == "child_safety" && block >= s.review_at {
        // The most severe category is never published on a model's word alone.
        Outcome::Block
    } else if block >= s.block_at && category != "none" {
        Outcome::Block
    } else if decision == "uncertain" || block >= s.review_at {
        Outcome::Review
    } else {
        Outcome::Allow
    };
    Some((outcome, category.into(), block))
}

async fn jev(s: &ModerationSettings, input: &Input, started: Instant) -> Result<Verdict> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_millis(s.timeout_ms))
        .build()
        .map_err(|_| ApiError::new(503, "moderation_unavailable"))?;
    let images: Vec<(String, &Image)> = if s.images {
        input
            .images
            .iter()
            .take(4)
            .map(|i| (uuid::Uuid::new_v4().to_string(), i))
            .collect()
    } else {
        vec![]
    };
    let ids: Vec<String> = images.iter().map(|(id, _)| id.clone()).collect();
    let mut body = json!({"model":s.typesafe_model,"state":jev_state(input, &ids),"questions":jev_questions(input.context)});
    if !images.is_empty() {
        // Request-level assets; each UUID is referenced by a string value in `state`.
        body["assets"] = images
            .iter()
            .map(|(id, i)| {
                let format = if i.mime == "image/png" { "png" } else { "jpg" };
                (
                    id.clone(),
                    json!({"type":"image","format":format,"data_base64":STANDARD.encode(&i.bytes)}),
                )
            })
            .collect::<serde_json::Map<_, _>>()
            .into();
    }
    let mut calls = 0;
    // Direct TypeSafe first (the only route for images), then OpenRouter for text.
    if let Some(key) = &s.typesafe_api_key {
        calls += 1;
        let mut request = client
            .post(&s.typesafe_url)
            .bearer_auth(key)
            .header("content-type", "application/json")
            .body(serde_json::to_vec(&body).unwrap_or_default());
        if !images.is_empty() {
            request = request.header("TypeSafe-Danger-Zone-Images", "true");
        }
        if let Ok(response) = request.send().await {
            if response.status().is_success() {
                if let Some(v) = response
                    .bytes()
                    .await
                    .ok()
                    .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
                {
                    if let Some((outcome, category, p)) = decide(s, &v["answers"]) {
                        return Ok(verdict("jev", outcome, &category, p, started, calls));
                    }
                }
            }
        }
    }
    if images.is_empty() {
        if let Some(key) = &s.openrouter_api_key {
            calls += 1;
            let mut fallback = body.clone();
            fallback["model"] = json!(s.openrouter_model);
            if let Ok(response) = client
                .post(&s.openrouter_url)
                .bearer_auth(key)
                .header("content-type", "application/json")
                .body(serde_json::to_vec(&fallback).unwrap_or_default())
                .send()
                .await
            {
                if response.status().is_success() {
                    if let Some(v) = response
                        .bytes()
                        .await
                        .ok()
                        .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
                    {
                        if let Some((outcome, category, p)) = decide(s, &v["answers"]) {
                            return Ok(verdict("jev", outcome, &category, p, started, calls));
                        }
                    }
                }
            }
        }
    }
    Err(ApiError::new(503, "moderation_unavailable"))
}

// ---- images -----------------------------------------------------------------------------

/// Turn decrypted image bytes into what the model accepts: a JPEG at most 1568 px on the long
/// side (and at least the original if smaller), re-encoded so metadata is dropped.
pub fn rendition(bytes: &[u8]) -> Option<Image> {
    let decoded = image::load_from_memory(bytes).ok()?;
    let (w, h) = (decoded.width(), decoded.height());
    let longest = w.max(h);
    let scaled = if longest > 1568 {
        decoded.resize(1568, 1568, image::imageops::FilterType::Triangle)
    } else {
        decoded
    };
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(scaled.to_rgb8())
        .write_to(&mut out, image::ImageFormat::Jpeg)
        .ok()?;
    let bytes = out.into_inner();
    (bytes.len() <= 1024 * 1024).then_some(Image {
        mime: "image/jpeg",
        bytes,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn settings() -> ModerationSettings {
        ModerationSettings::default()
    }

    #[test]
    fn mock_flags_phrases_and_marker_images() {
        let started = Instant::now();
        let v = mock(
            &Input {
                context: "public_post",
                text: "I know where you live.".into(),
                images: vec![],
            },
            started,
        );
        assert_eq!(v.outcome, Outcome::Block);
        assert_eq!(v.category, "threat");
        let mut png = std::io::Cursor::new(Vec::new());
        image::RgbImage::from_pixel(40, 40, image::Rgb([255, 0, 255]))
            .write_to(&mut png, image::ImageFormat::Png)
            .unwrap();
        let marked = rendition(&png.into_inner()).unwrap();
        let v = mock(
            &Input {
                context: "public_post",
                text: "sunset".into(),
                images: vec![marked],
            },
            started,
        );
        assert_eq!(v.outcome, Outcome::Block);
        let v = mock(
            &Input {
                context: "public_post",
                text: "A calm evening by the canal.".into(),
                images: vec![],
            },
            started,
        );
        assert_eq!(v.outcome, Outcome::Allow);
        assert_eq!(v.reason, "");
    }

    #[test]
    fn interest_tags_have_their_own_policy_and_mock_phrases() {
        let tag = |text: &str, context: &'static str| {
            mock(
                &Input {
                    context,
                    text: text.into(),
                    images: vec![],
                },
                Instant::now(),
            )
        };
        assert_eq!(
            tag("Stolen credit cards", "interest_tag").category,
            "illegal"
        );
        assert_eq!(
            tag("Stolen credit cards", "public_post").outcome,
            Outcome::Allow
        );
        assert_eq!(
            tag("Sourdough baking", "interest_tag").outcome,
            Outcome::Allow
        );
        let input = Input {
            context: "interest_tag",
            text: "Krav maga".into(),
            images: vec![],
        };
        let state = jev_state(&input, &[]);
        assert_eq!(state["kind"], "Interest tag");
        assert!(state["policy"].as_str().unwrap().contains("hunting"));
        assert!(jev_questions("interest_tag")["category"]["criteria"]["illegal"].is_string());
        assert!(jev_questions("public_post")["category"]["criteria"]["illegal"].is_null());
        let answers = json!({"decision":{"choice":"block","probabilities":{"block":0.95}},"category":{"choice":"illegal"}});
        assert_eq!(decide(&settings(), &answers).unwrap().0, Outcome::Block);
    }

    #[test]
    fn decisions_follow_thresholds() {
        let s = settings();
        let answers = |d: &str, p: f64, c: &str| {
            json!({"decision":{"type":"choice","choice":d,"probabilities":{"allow":1.0-p,"block":p}},
                   "category":{"type":"choice","choice":c}})
        };
        assert_eq!(
            decide(&s, &answers("block", 0.95, "hate")).unwrap().0,
            Outcome::Block
        );
        assert_eq!(
            decide(&s, &answers("block", 0.6, "hate")).unwrap().0,
            Outcome::Review
        );
        assert_eq!(
            decide(&s, &answers("allow", 0.1, "none")).unwrap().0,
            Outcome::Allow
        );
        assert_eq!(
            decide(&s, &answers("uncertain", 0.2, "none")).unwrap().0,
            Outcome::Review
        );
        // A block without a named category is not enough to block.
        assert_eq!(
            decide(&s, &answers("block", 0.99, "none")).unwrap().0,
            Outcome::Review
        );
        assert_eq!(
            decide(&s, &answers("allow", 0.45, "child_safety"))
                .unwrap()
                .0,
            Outcome::Block
        );
        assert!(decide(&s, &json!({})).is_none());
    }

    #[test]
    fn none_provider_holds_everything() {
        let rt = tokio::runtime::Runtime::new().unwrap();
        let v = rt
            .block_on(check(
                &settings(),
                &Input {
                    context: "public_post",
                    text: "hello".into(),
                    images: vec![],
                },
            ))
            .unwrap();
        assert_eq!(v.outcome, Outcome::Review);
        assert_eq!(v.calls, 0);
    }

    #[test]
    fn settings_reject_mock_in_production() {
        let mut s = settings();
        s.provider = "mock".into();
        assert!(s.validate(false).is_err());
        assert!(s.validate(true).is_ok());
        s.provider = "jev".into();
        assert!(s.validate(true).is_err());
    }
}
