//! Reports, their immediate answer, and the human review queue (docs/specs/posting.md
//! "Reports"; owner decisions 30 Nov 2026).
//!
//! `POST /reports` files a report on a post or comment, a profile or a chat message. The
//! reporter picks a category (harassment, hate, violence, sexual, spam, other: the DSA reason,
//! stored with the report). Evidence:
//! - public post: the stored plaintext (verified);
//! - met / close-friends post: the reporter's client discloses that one post's content key.
//!   The author's client committed to that key in the signed header (`key_commitment`, an
//!   HMAC under the key over the post id; docs/specs/report-evidence.md), so the server first
//!   checks the key against the commitment, then opens the stored, author-signed ciphertext
//!   with it: the content is verified and no audience key ever leaves a device. Its media
//!   manifests (inside the body) let the server decrypt that post's photos for the check. A
//!   post report carries nothing else: supplied text or pictures are refused;
//! - chat message or message request: the message with the key and tag that prove who wrote it
//!   (message franking, franking.rs): verified, and it counts like a reported post;
//! - profile, or a message that can't be proven (older app, restored backup): what the reporter's
//!   client sends (text and up to four images), marked unverified. It never leads to a strike, a removal or a CSAM
//!   suspension of the reported account. The known-CSAM matcher is reserved for public media.
//!
//! A post is checked right away, with "Reported as: <category>" appended to its text, and the
//! reporter gets the answer in the response: `removed` (it breaks the guidelines: hidden for
//! everyone but its author, who gets a strike and a statement of reasons), `allowed`, `review`
//! (uncertain: a person decides) or `unavailable` (the check could not run: a person decides).
//! Same version, same answer: the answer is kept per post version (`post_version_checks`,
//! keyed by an HMAC of id, revision and body digest, no content), so reporting an unchanged
//! version again gives the stored answer without a model call and never a second strike; an
//! edited version is checked fresh. The post is hidden for the reporter unless they choose
//! otherwise (`hide: false`). A reporter who disagrees asks for a human review
//! (`POST /reports/{id}/human-review`, the DSA notifier complaint); authors appeal
//! (`POST /posts/{id}/appeal`, strikes.rs). People decide with
//! `socialhub-server moderation queue|decide`. Evidence is erased with the report after the
//! complaint window (privacy::retention).
//!
//! Priority reasons (`PRIORITY`: threats, hate, sextortion, intimate image without consent, fake
//! or AI image, impersonation, child safety) go to the top of the queue and email the admin (ids only, once
//! per reported item a day). The model may still remove a verified post, but it never
//! dismisses such a report; unverified evidence still never leads to a strike. Removal requests
//! from anyone (DSA Art. 16) are in `notices`.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits::ClientIp,
    moderation::{self, Outcome, Verdict},
    security::{current, keyed, opaque_id},
    social,
    state::AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{get, post, put},
    Json, Router,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::PgConnection;

pub const REASONS: [&str; 15] = [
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
    "other",
    // Intimate-image abuse and impersonation (docs/specs/report-evidence.md "Priority reports").
    "sextortion",
    "intimate_image",
    "fake_image",
    "impersonation",
];
/// What a reporter chooses (the DSA reason): ads and spam are `spam`. The reports of the
/// [`PRIORITY`] ones go to the top of the human queue.
pub const CATEGORIES: [&str; 12] = [
    "harassment",
    "hate",
    "threat",
    "violence",
    "sexual",
    "spam",
    "other",
    "sextortion",
    "intimate_image",
    "fake_image",
    "impersonation",
    "child_safety",
];
/// Reasons a person looks at first (owner decision 6 Dec 2026): threats to share intimate
/// images (sextortion), intimate images shared without consent, fake or AI images of the
/// reporter, impersonation and child safety; since 1 Jan 2027 also threats and hate. A model may still remove a verified post at once,
/// but it never dismisses such a report: a person decides, and the admin gets an email.
pub const PRIORITY: [&str; 7] = [
    "threat",
    "hate",
    "sextortion",
    "intimate_image",
    "fake_image",
    "impersonation",
    "child_safety",
];
/// A report with a priority reason or category.
pub fn priority(reason: &str, category: &str) -> bool {
    PRIORITY.contains(&reason) || PRIORITY.contains(&category)
}
/// The category an older, finer reason belongs to.
pub fn category_of(reason: &str) -> &'static str {
    match reason {
        "harassment" | "toxic" => "harassment",
        "hate" => "hate",
        "threat" => "threat",
        "violence" => "violence",
        "sexual" => "sexual",
        "spam" => "spam",
        "sextortion" => "sextortion",
        "intimate_image" => "intimate_image",
        "fake_image" => "fake_image",
        "impersonation" => "impersonation",
        "child_safety" => "child_safety",
        _ => "other",
    }
}
/// Days a decided report keeps its evidence.
/// Report evidence is kept for the DSA Art. 20 complaint window (six months after the
/// decision), then erased; the report goes at the same time (privacy::retention).
pub const EVIDENCE_RETENTION_DAYS: i64 = crate::privacy::REPORT_DAYS;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/reports", post(create))
        .route("/posts/{id}/report", get(post_receipt))
        .route("/posts/{id}/hide", put(hide_for_reader))
        .route("/reports/{id}/human-review", post(human_review))
}

fn yes() -> bool {
    true
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ReportCreate {
    id: String,
    target_kind: String,
    target_id: String,
    /// A finer reason (older clients); derived from `category` when left out.
    #[serde(default)]
    reason: Option<String>,
    /// harassment, hate, violence, sexual, spam or other; derived from `reason` when left out.
    #[serde(default)]
    category: Option<String>,
    #[serde(default)]
    note: String,
    #[serde(default)]
    evidence: Evidence,
    /// Hide the reported post for the reporter (default), whatever the answer.
    #[serde(default = "yes")]
    hide: bool,
    #[serde(default)]
    post_revision: Option<i32>,
}
#[derive(Deserialize, Default)]
#[serde(deny_unknown_fields)]
struct Evidence {
    /// Met / close-friends post: that post's content key (base64, 32 bytes).
    #[serde(default)]
    post_key: Option<String>,
    /// Chat message, profile or message request: the reporter's plaintext (unverified; refused
    /// for posts).
    #[serde(default)]
    text: Option<String>,
    /// Chat message, profile or message request: up to four images (base64 PNG/JPEG/WebP,
    /// 4 MiB each; unverified; refused for posts).
    #[serde(default)]
    images: Vec<String>,
    /// Chat message: the conversation it was sent in.
    #[serde(default)]
    chat_id: Option<String>,
    /// Chat message: the message itself and, if edited, its newest edit, with the keys and tags
    /// that prove who wrote it (franking.rs).
    #[serde(default)]
    messages: Vec<crate::franking::Message>,
    /// Message request: the same, proven against the commitment stored with it.
    #[serde(default)]
    request: Option<crate::franking::Request>,
    /// Chat message: its two encrypted copies didn't match on the reporter's device, which shows
    /// a notice instead of a text. A person looks at it; unverified like all it can't prove.
    #[serde(default)]
    copies_differ: bool,
}

/// What a chat report proves: the author, the text and media descriptions, and the key that names
/// the message, so however often it is edited and reported it gives one strike.
struct Proven {
    author: String,
    text: String,
    media: bool,
    bodies: Vec<Value>,
    version: String,
}
/// The proven content of a reported chat message. None when nothing was disclosed (an older app)
/// or the server no longer has the tag's key; an error when the evidence doesn't add up.
async fn proven_message(
    c: &mut PgConnection,
    d: &ReportCreate,
    reporter: &str,
) -> Result<Option<Proven>> {
    let Some(first) = d.evidence.messages.first() else {
        return Ok(None);
    };
    let bad = || ApiError::invalid("evidence_does_not_match");
    let chat = d.evidence.chat_id.as_deref().ok_or_else(bad)?;
    // The reporter is or was in that chat and reports someone else's message.
    let member: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND account_id=$2)",
    )
    .bind(chat)
    .bind(reporter)
    .fetch_one(c)
    .await?;
    if !member
        || first.message_id != d.target_id
        || first.sender_id == reporter
        || d.evidence.messages.len() > 2
    {
        return Err(bad());
    }
    for (i, message) in d.evidence.messages.iter().enumerate() {
        // The second one can only be the same author's edit of the first.
        let control = &message.body["control"];
        let fits = if i == 0 {
            control.is_null()
        } else {
            control["kind"] == "edit"
                && control["message"] == first.message_id.as_str()
                && message.sender_id == first.sender_id
        };
        if !fits {
            return Err(bad());
        }
        if !message.verify(chat)? {
            return Ok(None);
        }
    }
    let bodies: Vec<Value> = d.evidence.messages.iter().map(|m| m.body.clone()).collect();
    Ok(Some(proven(
        &first.sender_id,
        &format!("message\n{}", first.message_id),
        bodies,
    )))
}
fn proven(author: &str, name: &str, bodies: Vec<Value>) -> Proven {
    Proven {
        author: author.to_owned(),
        text: bodies
            .iter()
            .map(crate::franking::text_of)
            .filter(|t| !t.is_empty())
            .collect::<Vec<_>>()
            .join("\n"),
        media: bodies.iter().any(crate::franking::has_media),
        version: keyed("message-version", name),
        bodies,
    }
}
/// What is kept of a proven message for the reviewer: text and media, nothing else it carried
/// (places, previews, replies).
fn kept(proven: &Proven, chat: Option<&str>, images: usize) -> Value {
    let media: Vec<&Value> = proven
        .bodies
        .iter()
        .flat_map(|b| {
            b["media"]
                .as_array()
                .into_iter()
                .flatten()
                .chain([&b["attachment"], &b["sticker"]])
        })
        .filter(|v| v.is_object())
        .collect();
    json!({"text":proven.text,"media":media,"images":images,"chat_id":chat,
           "version":proven.version,"evidence":"message_franking"})
}

/// A private post sealed with a key commitment: the disclosed content key must be the one the
/// author committed to in the signed header (docs/specs/report-evidence.md). Posts sealed
/// before commitments existed have none; their stored, author-signed ciphertext still only
/// opens with the author's key.
fn check_commitment(header: &Value, key: &str) -> Result<()> {
    let Some(commitment) = header["key_commitment"].as_str() else {
        return Ok(());
    };
    let raw = STANDARD
        .decode(key)
        .map_err(|_| ApiError::invalid("evidence_does_not_match"))?;
    if !socialhub_crypto::verify_post_key_commitment(
        &raw,
        header["post_id"].as_str().unwrap_or(""),
        commitment,
    ) {
        return Err(ApiError::invalid("evidence_does_not_match"));
    }
    Ok(())
}

/// How a post report's evidence was verified, kept with the report for the reviewer.
fn evidence_kind(header: &Value) -> &'static str {
    if header["visibility"] == "public" {
        "stored_public"
    } else if header["key_commitment"].is_string() {
        "key_commitment"
    } else {
        "signed_ciphertext"
    }
}

/// The decrypted body of a private post from its disclosed content key, or an error.
fn open_private(p: &Value, key: &str) -> Result<Value> {
    let bad = || ApiError::invalid("evidence_does_not_match");
    let raw = STANDARD.decode(key).map_err(|_| bad())?;
    if raw.len() != 32 {
        return Err(bad());
    }
    let mut context = p["header"].clone();
    let o = context.as_object_mut().ok_or_else(bad)?;
    o.remove("payload_digest");
    o.remove("key_digest");
    o.insert("purpose".into(), json!("post-body"));
    let plain = socialhub_crypto::request(
        &json!({"op":"open","key":key,"envelope":p["payload"],"context":context}),
    )
    .map_err(|_| bad())?;
    let bytes = plain["plaintext"]
        .as_str()
        .and_then(|b| STANDARD.decode(b).ok())
        .ok_or_else(bad)?;
    serde_json::from_slice(&bytes).map_err(|_| bad())
}

/// The keyed hash that names one version of a post: its id, revision and the digest of its
/// signed body (ciphertext for met and close friends). Nothing about the content can be read
/// from it, and without the server key it cannot be matched against a post.
pub fn version_key(post_id: &str, revision: i32, header: &Value) -> String {
    keyed(
        "post-version",
        &format!(
            "{post_id}\n{revision}\n{}",
            header["payload_digest"].as_str().unwrap_or("")
        ),
    )
}

fn expired_receipt_key(reporter: &str, version: &str) -> String {
    keyed(
        "expired-post-report-receipt",
        &format!("{reporter}\n{version}"),
    )
}

/// Expire decided reports and preserve their minimal receipts in the same worker transaction.
pub(crate) async fn expire_decided(c: &mut PgConnection) -> Result<u64> {
    use crate::legal::HELD as H;
    #[derive(sqlx::FromRow)]
    struct Expired {
        reporter_id: String,
        target_kind: String,
        target_id: String,
        post_revision: Option<i32>,
        version_key: Option<String>,
        status: String,
        created_at: chrono::DateTime<chrono::Utc>,
    }
    let removed: Vec<Expired> = sqlx::query_as(&format!(
        "DELETE FROM reports WHERE decided_at < now() - make_interval(days => $1)
         AND reporter_id NOT IN ({H}) AND coalesce(subject_id,'') NOT IN ({H})
         RETURNING reporter_id,target_kind,target_id,post_revision,version_key,status,created_at",
    ))
    .bind(EVIDENCE_RETENTION_DAYS as i32)
    .fetch_all(&mut *c)
    .await?;
    for report in &removed {
        if report.target_kind != "post" {
            continue;
        }
        let (Some(revision), Some(outcome)) = (
            report.post_revision,
            match report.status.as_str() {
                "dismissed" => Some("allowed"),
                "actioned" => Some("removed"),
                _ => None,
            },
        ) else {
            continue;
        };
        // Holding this lock through insertion makes archiving and edit-trigger cleanup
        // mutually ordered, even when the report and post were updated on different devices.
        let header: Option<Value> = sqlx::query_scalar(
            "SELECT header FROM posts WHERE id=$1 AND revision=$2 AND status<>'deleted' FOR SHARE",
        )
        .bind(&report.target_id)
        .bind(revision)
        .fetch_optional(&mut *c)
        .await?;
        let Some(header) = header else { continue };
        let version = version_key(&report.target_id, revision, &header);
        if report
            .version_key
            .as_ref()
            .is_some_and(|prior| prior != &version)
        {
            continue;
        }
        let checked = if outcome == "removed" {
            stored_check(c, &version).await?
        } else {
            None
        };
        let outcome = match checked.as_ref().map(|(result, _, _)| result.as_str()) {
            Some("allowed") => "allowed",
            _ => outcome,
        };
        sqlx::query(
            "INSERT INTO expired_post_report_receipts (receipt_key,post_id,reported_at,outcome)
             VALUES($1,$2,$3,$4) ON CONFLICT (receipt_key) DO NOTHING",
        )
        .bind(expired_receipt_key(&report.reporter_id, &version))
        .bind(&report.target_id)
        .bind(report.created_at)
        .bind(outcome)
        .execute(&mut *c)
        .await?;
    }
    Ok(removed.len() as u64)
}

async fn expired_receipt(
    c: &mut PgConnection,
    post: &social::Post,
    reporter: &str,
    language: &str,
) -> Result<Option<Value>> {
    let key = expired_receipt_key(
        reporter,
        &version_key(&post.id, post.revision, &post.header),
    );
    let row: Option<(chrono::DateTime<chrono::Utc>, String)> = sqlx::query_as(
        "SELECT reported_at,outcome FROM expired_post_report_receipts WHERE receipt_key=$1",
    )
    .bind(key)
    .fetch_optional(&mut *c)
    .await?;
    let Some((at, outcome)) = row else {
        return Ok(None);
    };
    let hidden = social::hidden(c, reporter, &post.id).await?;
    let result = (outcome, "none".into(), String::new());
    let mut response = answer(language, "", hidden, Some(&result), true);
    response
        .as_object_mut()
        .expect("receipt object")
        .remove("human_review");
    response["reported_at"] = json!(at);
    Ok(Some(response))
}

/// result, category, reason
type CheckRow = (String, String, String);

async fn stored_check(c: &mut PgConnection, key: &str) -> Result<Option<CheckRow>> {
    Ok(sqlx::query_as(
        "SELECT result,category,reason FROM post_version_checks WHERE version_key=$1",
    )
    .bind(key)
    .fetch_optional(c)
    .await?)
}

/// The answer the reporter sees.
fn answer(lang: &str, id: &str, hidden: bool, row: Option<&CheckRow>, stored: bool) -> Value {
    let (result, category, reason) = row
        .map(|(r, c, why)| (r.as_str(), c.as_str(), why.as_str()))
        .unwrap_or(("unavailable", "none", ""));
    let message = crate::i18n::t(
        lang,
        match result {
            "removed" => "server.reportRemoved",
            "allowed" => "server.reportAllowed",
            "review" => "server.reportReview",
            _ => "server.reportUnavailable",
        },
        &[],
    );
    json!({
        "id": id, "status": "received", "hidden": hidden,
        "restricted": result == "removed",
        "result": result, "category": category, "reason": reason, "message": message,
        "stored": stored,
        // Disagree? A person reviews it (DSA notifier complaint).
        "human_review": format!("/reports/{id}/human-review"),
    })
}

#[derive(sqlx::FromRow)]
struct FiledReport {
    id: String,
    version_key: Option<String>,
    status: String,
    category: String,
    urgent: bool,
    post_revision: Option<i32>,
    created_at: chrono::DateTime<chrono::Utc>,
}

async fn filed_report(
    c: &mut PgConnection,
    reporter: &str,
    kind: &str,
    target: &str,
    revision: Option<i32>,
) -> Result<Option<FiledReport>> {
    Ok(sqlx::query_as(
        "SELECT id,version_key,status,category,(reason=ANY($5) OR category=ANY($5)) AS urgent,post_revision,created_at
         FROM reports WHERE reporter_id=$1 AND target_kind=$2 AND target_id=$3
         AND COALESCE(post_revision,-1)=COALESCE($4,-1)",
    )
    .bind(reporter)
    .bind(kind)
    .bind(target)
    .bind(revision)
    .bind(&PRIORITY[..])
    .fetch_optional(c)
    .await?)
}

async fn receipt(
    c: &mut PgConnection,
    report: FiledReport,
    reporter: &str,
    target: &str,
    language: &str,
) -> Result<Value> {
    let manual_post = report.post_revision.is_some() && report.version_key.is_none();
    let checked = match report.version_key {
        Some(key) => stored_check(c, &key).await?,
        None => None,
    };
    let row = match report.status.as_str() {
        "dismissed" => Some(("allowed".into(), report.category, String::new())),
        "actioned" => checked.or(Some(("removed".into(), report.category, String::new()))),
        "open" if report.urgent || manual_post => {
            Some(("review".into(), report.category, String::new()))
        }
        _ => checked,
    };
    let hidden = social::hidden(c, reporter, target).await?;
    let mut result = answer(language, &report.id, hidden, row.as_ref(), true);
    result["reported_at"] = json!(report.created_at);
    Ok(result)
}

async fn view_reportable_post(
    c: &mut PgConnection,
    id: &str,
    reporter: &str,
) -> Result<social::Post> {
    let p = social::fetch_post(c, id)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    // A post another report already removed can still be reported and gets the stored answer.
    if !(social::published(&p) || p.status == "restricted")
        || p.author_id == reporter
        || !social::body(c, &p, reporter).await?
        || !social::context(c, &p, reporter).await?
    {
        return Err(ApiError::unavailable());
    }
    Ok(p)
}

async fn post_receipt(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let mut c = s.pool.acquire().await?;
    let p = view_reportable_post(&mut c, &id, &a.id).await?;
    let result = match filed_report(&mut c, &a.id, "post", &id, Some(p.revision)).await? {
        Some(report) => receipt(&mut c, report, &a.id, &id, crate::i18n::of(&a)).await?,
        None => expired_receipt(&mut c, &p, &a.id, crate::i18n::of(&a))
            .await?
            .unwrap_or(Value::Null),
    };
    Ok(Json(result))
}

async fn hide_for_reader(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let mut c = s.pool.acquire().await?;
    view_reportable_post(&mut c, &id, &a.id).await?;
    hide_post(&mut c, &a.id, &id).await?;
    Ok(Json(json!({"id":id,"hidden":true})))
}

/// Report status and decision for a model answer. A priority report stays open unless the
/// model removed a verified post: only a person dismisses it.
fn report_state(result: &str, priority: bool) -> (&'static str, Option<Value>) {
    match result {
        "removed" => (
            "actioned",
            Some(json!({"action":"remove","by":"model","automated":true})),
        ),
        _ if priority => ("open", None),
        "allowed" => (
            "dismissed",
            Some(json!({"action":"allow","by":"model","automated":true})),
        ),
        _ => ("open", None),
    }
}

fn result_of(v: &Verdict) -> &'static str {
    match v.outcome {
        Outcome::Block => "removed",
        Outcome::Allow => "allowed",
        Outcome::Review => "review",
    }
}

async fn create(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<ReportCreate>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&d.id)?;
    opaque_id(&d.target_id)?;
    let category = match (&d.category, &d.reason) {
        (Some(c), _) => c.clone(),
        (None, Some(r)) => category_of(r).to_owned(),
        (None, None) => return Err(ApiError::invalid("invalid_report")),
    };
    let reason = d.reason.clone().unwrap_or_else(|| category.clone());
    if !REASONS.contains(&reason.as_str())
        || !CATEGORIES.contains(&category.as_str())
        || !["post", "profile", "message", "message_request"].contains(&d.target_kind.as_str())
        || d.note.chars().count() > 1000
        || d.evidence.images.len() > 4
        || d.evidence
            .text
            .as_ref()
            .is_some_and(|t| t.chars().count() > 8000)
    {
        return Err(ApiError::invalid("invalid_report"));
    }
    // Posts are verified against what the server stores: a reporter adds nothing to them (no
    // text, no pictures), so supplied content can never be mixed into an author's post. Only
    // chats, profiles and message requests carry what the reporter's device decrypted, and
    // that stays unverified (docs/specs/report-evidence.md).
    let supplied = d.evidence.text.is_some() || !d.evidence.images.is_empty();
    if (d.target_kind != "message" && (!d.evidence.messages.is_empty() || d.evidence.copies_differ))
        || (d.target_kind != "message_request" && d.evidence.request.is_some())
        || (d.target_kind == "post" && supplied)
        || (d.target_kind != "post" && d.evidence.post_key.is_some())
    {
        return Err(ApiError::invalid("evidence_not_accepted"));
    }
    let hide = d.hide && d.target_kind == "post";
    let urgent = priority(&reason, &category);
    let reportable = {
        let mut c = s.pool.acquire().await?;
        let p = if d.target_kind == "post" {
            Some(view_reportable_post(&mut c, &d.target_id, &a.id).await?)
        } else {
            None
        };
        let revision = p.as_ref().map(|post| post.revision);
        if d.post_revision.is_some() && d.post_revision != revision {
            return Err(ApiError::new(409, "post_revision_changed"));
        }
        if let Some(existing) =
            filed_report(&mut c, &a.id, &d.target_kind, &d.target_id, revision).await?
        {
            if hide {
                hide_post(&mut c, &a.id, &d.target_id).await?;
            }
            return Ok(Json(
                receipt(&mut c, existing, &a.id, &d.target_id, crate::i18n::of(&a)).await?,
            ));
        }
        if let Some(post) = &p {
            if let Some(mut existing) =
                expired_receipt(&mut c, post, &a.id, crate::i18n::of(&a)).await?
            {
                if hide {
                    hide_post(&mut c, &a.id, &d.target_id).await?;
                    existing["hidden"] = json!(true);
                }
                return Ok(Json(existing));
            }
        }
        p
    };
    crate::limits::check_actor_strict(
        &s,
        &a,
        &ip,
        "report",
        &s.settings.limits.tier(&a).reports,
        &crate::limits::Window::default(),
        "report_rate_limited",
    )
    .await?;
    // Gather verified (post) or supplied (message/profile) content.
    let mut key = None;
    let mut public = false;
    // The moderation context: a reported post or comment, or other reported content.
    let mut check_context: &'static str = "report";
    // A chat message or message request whose author and content are proven.
    let mut franked: Option<Proven> = None;
    let (subject, text, media, verified, stored): (Option<String>, String, Value, bool, Value) =
        match d.target_kind.as_str() {
            "post" => {
                let p = reportable.as_ref().expect("post target was checked");
                let record = social::record(p);
                public = record["header"]["visibility"] == "public";
                let body = if public {
                    record["payload"].clone()
                } else {
                    let key = d
                        .evidence
                        .post_key
                        .as_deref()
                        .ok_or_else(|| ApiError::invalid("post_key_required"))?;
                    check_commitment(&record["header"], key)?;
                    open_private(&record, key)?
                };
                key = Some(version_key(&p.id, p.revision, &p.header));
                check_context = if p.parent_id.is_some() {
                    "report_comment"
                } else {
                    "report_post"
                };
                // Events and projects: title, description, address and links too.
                let text = crate::gatherings::moderation_text(&body);
                (
                    Some(social::author_of(p)),
                    text.clone(),
                    body["media"].clone(),
                    true,
                    json!({"text":text,"media":body["media"],"post_key":d.evidence.post_key,"visibility":record["header"]["visibility"],"revision":p.revision,"evidence":evidence_kind(&record["header"])}),
                )
            }
            kind => {
                let subject = if kind == "profile" {
                    Some(d.target_id.clone())
                } else if kind == "message_request" {
                    // Only its recipient can report a message request; the text is what their
                    // device decrypted (the server holds ciphertext only), so it stays unverified.
                    let row: Option<(String, Option<String>)> = sqlx::query_as(
                        "SELECT sender_id,commitment FROM message_requests WHERE id=$1 AND recipient_id=$2",
                    )
                    .bind(&d.target_id)
                    .bind(&a.id)
                    .fetch_optional(&s.pool)
                    .await?;
                    let (sender, commitment) = row.ok_or_else(ApiError::unavailable)?;
                    if let (Some(request), Some(commitment)) = (&d.evidence.request, &commitment) {
                        request.verify(&d.target_id, &sender, commitment)?;
                        franked = Some(proven(
                            &sender,
                            &format!("request\n{}", d.target_id),
                            vec![request.body.clone()],
                        ));
                    }
                    Some(sender)
                } else {
                    d.evidence.chat_id.as_deref().map(opaque_id).transpose()?;
                    let mut c = s.pool.acquire().await?;
                    franked = proven_message(&mut c, &d, &a.id).await?;
                    franked.as_ref().map(|p| p.author.clone())
                };
                if let Some(p) = &franked {
                    // Proven: what the reporter typed or sent along doesn't count.
                    (
                        subject,
                        p.text.clone(),
                        Value::Null,
                        true,
                        kept(p, d.evidence.chat_id.as_deref(), d.evidence.images.len()),
                    )
                } else {
                    let text = d.evidence.text.clone().unwrap_or_default();
                    (
                        subject,
                        text.clone(),
                        Value::Null,
                        false,
                        json!({"text":text,"images":d.evidence.images.len(),"chat_id":d.evidence.chat_id,"copies_differ":d.evidence.copies_differ}),
                    )
                }
            }
        };
    // Child-safety reports go to a person after any public hash check. Private media and
    // unverified pictures are never submitted for automated review.
    let manual = reason == "child_safety"
        || category == "child_safety"
        || franked.as_ref().is_some_and(|p| p.media)
        || d.evidence.copies_differ
        || (!public
            && (!d.evidence.images.is_empty()
                || media.as_array().is_some_and(|items| !items.is_empty())));
    // Same version, same answer: no model call, no second strike.
    if let Some(k) = key.as_ref().filter(|_| !manual) {
        let mut tx = s.pool.begin().await?;
        if let Some(row) = stored_check(&mut tx, k).await? {
            let (status, decision) = report_state(&row.0, urgent);
            let (created_at, existing) = insert_report(
                &mut tx,
                &d,
                &a.id,
                &subject,
                &reason,
                &category,
                &stored,
                verified,
                None,
                Some(k),
                status,
                decision,
            )
            .await?;
            if hide {
                hide_post(&mut tx, &a.id, &d.target_id).await?;
            }
            if let Some(existing) = existing {
                let result =
                    receipt(&mut tx, existing, &a.id, &d.target_id, crate::i18n::of(&a)).await?;
                tx.commit().await?;
                return Ok(Json(result));
            }
            tx.commit().await?;
            if urgent {
                notify_priority(&s, &d.id, &d.target_kind, &d.target_id, &category).await;
            }
            let row = for_reporter(Some(row), urgent);
            let mut result = answer(crate::i18n::of(&a), &d.id, hide, row.as_ref(), true);
            result["reported_at"] = json!(created_at);
            return Ok(Json(result));
        }
    }
    let images = if public {
        crate::moderation_flow::images(&s, &media).await
    } else {
        Some(Vec::new())
    };
    let media_unavailable = images.is_none();
    let images = images.unwrap_or_default();
    let csam = if public && !images.is_empty() {
        crate::csam::check_public_media(&s, &media, images.clone()).await
    } else {
        crate::csam::Outcome::default()
    };
    if csam.matched {
        // Verified: the author's own post. Blocked, deleted and the author suspended.
        if let Some(author) = subject.as_deref() {
            crate::csam::handle_match(
                &s,
                &crate::csam::Subject {
                    account: author,
                    context: "report",
                    reference: &d.id,
                },
                &csam,
            )
            .await?;
        }
        // Never stored: the reported post, its comments and media go at once (privacy::purge_posts);
        // the report itself keeps no content (it is not stored at all).
        if d.target_kind == "post" {
            let mut tx = s.pool.begin().await?;
            crate::privacy::purge_posts(&mut tx, std::slice::from_ref(&d.target_id)).await?;
            tx.commit().await?;
            crate::privacy::drain_objects(&s, 200).await?;
        }
        return Ok(Json(
            json!({"id":d.id,"status":"received","hidden":true,"restricted":true,"result":"removed","category":"sexual","reason":moderation::reason("child_safety"),"stored":false}),
        ));
    }
    if manual || media_unavailable {
        let mut tx = s.pool.begin().await?;
        let (created_at, existing) = insert_report(
            &mut tx, &d, &a.id, &subject, &reason, &category, &stored, verified, None, None,
            "open", None,
        )
        .await?;
        if hide {
            hide_post(&mut tx, &a.id, &d.target_id).await?;
        }
        if let Some(existing) = existing {
            let result =
                receipt(&mut tx, existing, &a.id, &d.target_id, crate::i18n::of(&a)).await?;
            tx.commit().await?;
            return Ok(Json(result));
        }
        tx.commit().await?;
        if urgent {
            notify_priority(&s, &d.id, &d.target_kind, &d.target_id, &category).await;
        }
        let row = ("review".into(), category, String::new());
        let mut result = answer(crate::i18n::of(&a), &d.id, hide, Some(&row), false);
        result["reported_at"] = json!(created_at);
        return Ok(Json(result));
    }
    // The reporter's category is a hint for the model: the last line, which the Jev state
    // turns into its `reported_as` field.
    let context = format!("{text}\n\nReported as: {category}");
    let verdict = crate::moderation_flow::check(&s, check_context, &context, images)
        .await
        .ok();
    let mut tx = s.pool.begin().await?;
    let Some(k) = key else {
        // Profiles, and chat messages this device couldn't prove: an answer only, no strike.
        let result = verdict.as_ref().map(result_of).unwrap_or("unavailable");
        // A removal needs verified content: a person confirms it. A priority report is never
        // dismissed by the model either.
        // Only proven content counts against its author (docs/specs/report-evidence.md).
        let result =
            if (result == "removed" && franked.is_none()) || (urgent && result == "allowed") {
                "review"
            } else {
                result
            };
        let (status, decision) = report_state(result, urgent);
        sqlx::query("INSERT INTO reports(id,reporter_id,target_kind,target_id,subject_id,reason,note,evidence,verified,verdict,category,status,decision,decided_at)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,CASE WHEN $12='open' THEN NULL ELSE now() END)")
            .bind(&d.id).bind(&a.id).bind(&d.target_kind).bind(&d.target_id).bind(&subject).bind(&reason).bind(&d.note).bind(&stored).bind(verified).bind(verdict.as_ref().map(|v| v.value())).bind(&category).bind(status).bind(decision)
            .execute(&mut *tx).await?;
        outbox(&mut tx, &d.id).await?;
        let strike = match (&franked, &verdict) {
            (Some(p), Some(v)) if result == "removed" => {
                message_strike(&mut tx, &s, p, &v.category, &v.reason).await?
            }
            _ => None,
        };
        tx.commit().await?;
        if let Some(strike) = strike {
            strike.tell(&s).await;
        }
        if urgent {
            notify_priority(&s, &d.id, &d.target_kind, &d.target_id, &category).await;
        }
        let row = verdict
            .as_ref()
            .map(|v| (result.to_owned(), v.category.clone(), v.reason.clone()));
        return Ok(Json(answer(
            crate::i18n::of(&a),
            &d.id,
            false,
            row.as_ref(),
            false,
        )));
    };
    let author = subject.clone().unwrap_or_default();
    let mut row: Option<CheckRow> = None;
    let mut strike = None;
    if let Some(v) = &verdict {
        let result = result_of(v);
        // Two reports at once: the first answer is kept; the second uses it (no strike).
        let inserted = sqlx::query("INSERT INTO post_version_checks(version_key,post_id,result,category,reason,verdict,calls)VALUES($1,$2,$3,$4,$5,$6,$7) ON CONFLICT (version_key) DO NOTHING")
            .bind(&k).bind(&d.target_id).bind(result).bind(&v.category).bind(&v.reason)
            .bind(json!({"provider":v.provider,"violation":v.violation,"outcome":v.outcome,"latency_ms":v.latency_ms}))
            .bind(v.calls.max(1) as i32)
            .execute(&mut *tx).await?
            .rows_affected() > 0;
        let p = reportable.as_ref().expect("verified post");
        if inserted && result == "removed" {
            let removal = json!({"outcome":"removed","category":v.category,"reason":v.reason,"automated":true,
                "statement":crate::strikes::statement(crate::i18n::DEFAULT,"removed",&v.category,&v.reason,true,Some(&d.target_id))});
            sqlx::query("UPDATE posts SET status='restricted',moderation=$1 WHERE id=$2 AND revision=$3 AND header->>'payload_digest'=$4 AND status IN('published','development_fixture')")
                .bind(&removal)
                .bind(&d.target_id)
                .bind(p.revision)
                .bind(p.header["payload_digest"].as_str())
                .execute(&mut *tx)
                .await?;
            let (standing, suspended, id) = crate::strikes::add_strike(
                &mut tx,
                &s,
                &author,
                Some(&d.target_id),
                &v.category,
                &v.reason,
                Some(&k),
                "report",
            )
            .await?;
            sqlx::query("UPDATE post_version_checks SET strike_id=$2 WHERE version_key=$1")
                .bind(&k)
                .bind(&id)
                .execute(&mut *tx)
                .await?;
            // The author is told (email, web push, in-app notice), never who reported it.
            let root: Option<String> = sqlx::query_scalar("SELECT root_id FROM posts WHERE id=$1")
                .bind(&d.target_id)
                .fetch_optional(&mut *tx)
                .await?;
            let notice = match &id {
                Some(strike_id) => Some(
                    crate::strikes::create_notice(
                        &mut tx,
                        &s,
                        &author,
                        &d.target_id,
                        root.as_deref(),
                        Some(strike_id),
                        &v.category,
                        &v.reason,
                    )
                    .await?,
                ),
                None => None,
            };
            strike = Some((standing, suspended, notice));
        }
        row = stored_check(&mut tx, &k).await?;
    }
    let (status, decision) = report_state(row.as_ref().map(|r| r.0.as_str()).unwrap_or(""), urgent);
    let (created_at, existing) = insert_report(
        &mut tx,
        &d,
        &a.id,
        &subject,
        &reason,
        &category,
        &stored,
        verified,
        verdict.as_ref().map(|v| v.value()),
        Some(&k),
        status,
        decision,
    )
    .await?;
    if hide {
        hide_post(&mut tx, &a.id, &d.target_id).await?;
    }
    if let Some(existing) = existing {
        let result = receipt(&mut tx, existing, &a.id, &d.target_id, crate::i18n::of(&a)).await?;
        tx.commit().await?;
        return Ok(Json(result));
    }
    tx.commit().await?;
    if let Some((standing, suspended, notice)) = strike {
        crate::strikes::after_strike(&s, &author, &standing, suspended).await;
        if let Some(notice) = notice {
            crate::strikes::notify_author(&s, &notice).await;
        }
    }
    if urgent {
        notify_priority(&s, &d.id, &d.target_kind, &d.target_id, &category).await;
    }
    let row = for_reporter(row, urgent);
    let mut result = answer(crate::i18n::of(&a), &d.id, hide, row.as_ref(), false);
    result["reported_at"] = json!(created_at);
    Ok(Json(result))
}

/// A strike for a proven chat message or message request, told to its author after the commit.
struct MessageStrike {
    author: String,
    standing: Value,
    suspended: bool,
    notice: String,
}
impl MessageStrike {
    async fn tell(&self, s: &AppState) {
        crate::strikes::after_strike(s, &self.author, &self.standing, self.suspended).await;
        crate::strikes::notify_author(s, &self.notice).await;
    }
}
/// One strike per message, however many people report it: `None` if it already had one. The
/// message itself stays on the devices it reached.
///
/// The author's side (app, email, push, export, appeal) gets a made-up id instead of the
/// message's: in a one-to-one chat, and for a message request, the real one names the reporter.
/// Reviewers find the report through the version key.
async fn message_strike(
    tx: &mut PgConnection,
    s: &AppState,
    p: &Proven,
    category: &str,
    reason: &str,
) -> Result<Option<MessageStrike>> {
    let stand_in = uuid::Uuid::new_v4().to_string();
    let (standing, suspended, id) = crate::strikes::add_strike(
        tx,
        s,
        &p.author,
        Some(&stand_in),
        category,
        reason,
        Some(&p.version),
        "message",
    )
    .await?;
    let Some(id) = id else {
        return Ok(None);
    };
    let notice = crate::strikes::create_notice(
        tx,
        s,
        &p.author,
        &stand_in,
        None,
        Some(&id),
        category,
        reason,
    )
    .await?;
    Ok(Some(MessageStrike {
        author: p.author.clone(),
        standing,
        suspended,
        notice,
    }))
}

/// What a priority reporter is told: unless the post was removed, a person decides.
fn for_reporter(row: Option<CheckRow>, urgent: bool) -> Option<CheckRow> {
    match row {
        Some((result, category, reason)) if urgent && result != "removed" => {
            Some(("review".into(), category, reason))
        }
        row => row,
    }
}

/// Email the admin about a priority report: ids and the review commands only, never content
/// or who reported it. One email per reported item a day (a Dragonfly key), however many
/// people report it; without Dragonfly it is sent anyway.
/// Operator email: stays English (not in the message catalog, docs/i18n.md).
async fn notify_priority(s: &AppState, report: &str, kind: &str, target: &str, category: &str) {
    let Some(to) = s.settings.moderation.admin_email.clone() else {
        return;
    };
    let key = format!(
        "socialhub:priority-mail:{}:{}",
        s.settings.limits.namespace,
        &keyed("priority-mail", &format!("{kind}\n{target}"))[..32]
    );
    if !crate::notices::first_today(s, &key).await {
        return;
    }
    if let Err(e) = crate::email::to_admin(
        s,
        &to,
        priority_text(&s.settings.product_name, report, kind, target, category),
        json!({"kind":"priority_report","report":report}),
    )
    .await
    {
        eprintln!("reports: priority notification failed: {}", e.detail);
    }
}

pub(crate) fn priority_text(
    product: &str,
    report: &str,
    kind: &str,
    target: &str,
    category: &str,
) -> (String, String) {
    let (kind, category) = (kind.replace('_', " "), category.replace('_', " "));
    (
        format!("{product}: priority report ({category}), review needed"),
        format!(
            "A priority report waits for a person ({category}).\n\nReport: {report}\nReported {kind}: {target}\n\nNo content is attached. Review on the server:\n  socialhub-server moderation queue\n  socialhub-server moderation decide {report} dismiss|remove --reason \"…\"\n"
        ),
    )
}

#[allow(clippy::too_many_arguments)]
async fn insert_report(
    tx: &mut PgConnection,
    d: &ReportCreate,
    reporter: &str,
    subject: &Option<String>,
    reason: &str,
    category: &str,
    evidence: &Value,
    verified: bool,
    verdict: Option<Value>,
    key: Option<&str>,
    status: &str,
    decision: Option<Value>,
) -> Result<(chrono::DateTime<chrono::Utc>, Option<FiledReport>)> {
    let revision = evidence["revision"]
        .as_i64()
        .and_then(|n| i32::try_from(n).ok());
    let created_at = sqlx::query_scalar("INSERT INTO reports(id,reporter_id,target_kind,target_id,subject_id,reason,note,evidence,verified,verdict,category,version_key,status,decision,decided_at,post_revision)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,CASE WHEN $13='open' THEN NULL ELSE now() END,$15) ON CONFLICT DO NOTHING RETURNING created_at")
        .bind(&d.id).bind(reporter).bind(&d.target_kind).bind(&d.target_id).bind(subject).bind(reason).bind(&d.note).bind(evidence).bind(verified).bind(verdict).bind(category).bind(key).bind(status).bind(decision).bind(revision)
        .fetch_optional(&mut *tx).await?;
    if let Some(created_at) = created_at {
        outbox(tx, &d.id).await?;
        return Ok((created_at, None));
    }
    let existing = filed_report(tx, reporter, &d.target_kind, &d.target_id, revision)
        .await?
        .ok_or_else(|| ApiError::new(409, "report_id_conflict"))?;
    Ok((existing.created_at, Some(existing)))
}

async fn outbox(tx: &mut PgConnection, id: &str) -> Result<()> {
    sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('report.created',$1)")
        .bind(id)
        .execute(tx)
        .await?;
    Ok(())
}

async fn hide_post(tx: &mut PgConnection, reader: &str, post: &str) -> Result<()> {
    sqlx::query("INSERT INTO post_hides(account_id,post_id)VALUES($1,$2) ON CONFLICT DO NOTHING")
        .bind(reader)
        .bind(post)
        .execute(tx)
        .await?;
    Ok(())
}

#[derive(Deserialize, Default)]
#[serde(deny_unknown_fields)]
struct ReviewRequest {
    #[serde(default)]
    note: String,
}

/// The reporter disagrees with the answer and asks a person to look (DSA Art. 20 complaint by
/// the notifier). The report opens again and goes to the admin queue; idempotent.
async fn human_review(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    Path(id): Path<String>,
    body: Option<Json<ReviewRequest>>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let note = body.map(|b| b.0.note).unwrap_or_default();
    if note.chars().count() > 1000 {
        return Err(ApiError::invalid("invalid_report"));
    }
    let mut tx = s.pool.begin().await?;
    let row: Option<Option<chrono::DateTime<chrono::Utc>>> = sqlx::query_scalar(
        "SELECT review_requested_at FROM reports WHERE id=$1 AND reporter_id=$2 FOR UPDATE",
    )
    .bind(&id)
    .bind(&a.id)
    .fetch_optional(&mut *tx)
    .await?;
    let Some(requested) = row else {
        return Err(ApiError::unavailable());
    };
    if requested.is_none() {
        crate::limits::check_actor_strict(
            &s,
            &a,
            &ip,
            "report",
            &s.settings.limits.tier(&a).reports,
            &crate::limits::Window::default(),
            "report_rate_limited",
        )
        .await?;
        sqlx::query("UPDATE reports SET review_requested_at=now(),review_note=$2,status='open',decided_at=NULL WHERE id=$1")
            .bind(&id)
            .bind(&note)
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await?;
    Ok(Json(json!({"id":id,"status":"review_requested"})))
}

// ---- review (server CLI) ---------------------------------------------------------------

/// What waits for a person, most urgent first: priority reports and removal notices
/// (sextortion, intimate images, fake images, impersonation, child safety; `priority: true`),
/// then accounts suspended pending review, appeals, held or pending posts, other reports
/// (human-review requests first) and other removal notices.
pub async fn queue(state: &AppState) -> anyhow::Result<Vec<Value>> {
    let suspensions: Vec<Value> = crate::strikes::restricted(state)
        .await?
        .into_iter()
        .filter(|r| r["review_required"] == true)
        .map(|mut r| {
            r["kind"] = json!("suspension");
            r
        })
        .collect();
    let appeals: Vec<Value> = sqlx::query_scalar("SELECT json_build_object('kind','appeal','id',a.id,'account',a.account_id,'post_id',a.post_id,'strike_id',a.strike_id,'freeze_id',a.freeze_id,'note',a.note,'category',t.category,'reason',t.reason,'created_at',a.created_at,'report_id',(SELECT r.id FROM reports r WHERE t.source='message' AND r.subject_id=a.account_id AND r.verified AND r.evidence::jsonb->>'version'=t.version_key ORDER BY r.created_at LIMIT 1)) FROM appeals a LEFT JOIN strikes t ON t.id=a.strike_id WHERE a.status='open' ORDER BY a.created_at")
        .fetch_all(&state.pool)
        .await?;
    let reports: Vec<Value> = sqlx::query_scalar("SELECT json_build_object('kind','report','priority',(reason=ANY($1) OR category=ANY($1)),'id',id,'target_kind',target_kind,'target_id',target_id,'reason',reason,'category',category,'note',note,'verified',verified,'verdict',verdict,'evidence',evidence,'review_requested_at',review_requested_at,'review_note',review_note,'created_at',created_at) FROM reports WHERE status='open' ORDER BY review_requested_at IS NULL, created_at")
        .bind(&PRIORITY[..])
        .fetch_all(&state.pool)
        .await?;
    let posts: Vec<Value> = sqlx::query_scalar("SELECT json_build_object('kind','post','id',id,'status',status,'text',payload->>'text','media',json_array_length(coalesce(payload->'media','[]'::json)),'moderation',moderation,'created_at',created_at) FROM posts p WHERE status IN('held','pending_moderation') OR (status='restricted' AND EXISTS(SELECT 1 FROM reports r WHERE r.target_kind='post' AND r.target_id=p.id AND r.status='open')) ORDER BY sequence")
        .fetch_all(&state.pool)
        .await?;
    let notices = crate::notices::open(state).await?;
    let data_requests = crate::data_requests::open(state).await?;
    let (urgent_reports, reports): (Vec<Value>, Vec<Value>) =
        reports.into_iter().partition(|r| r["priority"] == true);
    let (urgent_notices, notices): (Vec<Value>, Vec<Value>) =
        notices.into_iter().partition(|r| r["priority"] == true);
    Ok(urgent_reports
        .into_iter()
        .chain(urgent_notices)
        .chain(suspensions)
        .chain(appeals)
        .chain(posts)
        .chain(reports)
        .chain(notices)
        .chain(data_requests)
        .collect())
}

/// A person's decision on a post (`allow` publishes or restores it, `remove` removes it), on a
/// report (`dismiss`, or `remove` its post) or on an appeal (`allow` upholds it: the strike is
/// removed and the post restored; `dismiss` rejects it). A person's answer also becomes the
/// stored answer for that post (later reports of the same version get it). Returns what changed.
pub async fn decide(state: &AppState, id: &str, action: &str, note: &str) -> anyhow::Result<Value> {
    anyhow::ensure!(
        matches!(action, "allow" | "remove" | "dismiss"),
        "action must be allow, remove or dismiss"
    );
    let appeal: Option<(String, Option<String>, Option<String>, String)> = sqlx::query_as(
        "SELECT post_id,strike_id,freeze_id,account_id FROM appeals WHERE id=$1 AND status='open'",
    )
    .bind(id)
    .fetch_optional(&state.pool)
    .await?;
    if let Some((post, strike, freeze, account)) = appeal {
        let upheld = action == "allow";
        sqlx::query("UPDATE appeals SET status=$2,decision=$3,decided_at=now() WHERE id=$1")
            .bind(id)
            .bind(if upheld { "upheld" } else { "rejected" })
            .bind(json!({"action":action,"note":note,"by":"person"}))
            .execute(&state.pool)
            .await?;
        let mut changed = json!({"appeal":id,"upheld":upheld});
        if let (true, Some(freeze)) = (upheld, &freeze) {
            // The freeze was wrong: it ends, its strikes go and its posts come back.
            let posts: Vec<String> = sqlx::query_scalar(
                "SELECT DISTINCT post_id FROM strikes WHERE freeze_id=$1 AND revoked_at IS NULL AND post_id IS NOT NULL",
            )
            .bind(freeze)
            .fetch_all(&state.pool)
            .await?;
            changed["standing"] =
                crate::strikes::uphold_freeze(state, &account, "appeal upheld").await?;
            let mut restored = vec![];
            for post in posts {
                restored.push(decide_post(state, &post, "allow", note, None).await?);
            }
            changed["posts"] = json!(restored);
            return Ok(changed);
        }
        if upheld {
            // A rejected attempt the person found fine stops counting towards a strike.
            sqlx::query("DELETE FROM rejected_attempts WHERE post_id=$1 AND strike_id IS NULL")
                .bind(&post)
                .execute(&state.pool)
                .await?;
            if let Some(strike) = strike {
                if let Ok(standing) =
                    crate::strikes::remove_strike(state, &strike, "appeal upheld").await
                {
                    changed["standing"] = standing;
                }
            }
            changed["post"] = decide_post(state, &post, "allow", note, None).await?;
        }
        return Ok(changed);
    }
    if let Some(changed) = crate::data_requests::answer(state, id, note).await? {
        return Ok(changed);
    }
    // A structured listing notice acts on its target in the same transaction.
    if let Some(changed) = crate::notices::decide(state, id, action, note).await? {
        return Ok(changed);
    }
    let report: Option<(String, String, Option<i32>)> =
        sqlx::query_as("SELECT target_kind,target_id,post_revision FROM reports WHERE id=$1")
            .bind(id)
            .fetch_optional(&state.pool)
            .await?;
    let decision = json!({"action":action,"note":note,"by":"person"});
    match &report {
        Some((kind, target, revision)) if kind == "post" => {
            decide_post(state, target, action, note, *revision).await
        }
        Some(_) => {
            let status = if action == "dismiss" || action == "allow" {
                "dismissed"
            } else {
                "actioned"
            };
            sqlx::query("UPDATE reports SET status=$1,decision=$2,decided_at=now() WHERE id=$3")
                .bind(status)
                .bind(&decision)
                .bind(id)
                .execute(&state.pool)
                .await?;
            let mut changed = json!({"reports":1});
            if status == "actioned" {
                if let Some(standing) = decide_message(state, id, note).await? {
                    changed["standing"] = standing;
                }
            }
            Ok(changed)
        }
        None => decide_post(state, id, action, note, None).await,
    }
}

/// A person found a proven message to break the guidelines: its author gets the strike. None for
/// an unverified report, which never counts against anyone.
async fn decide_message(
    state: &AppState,
    report: &str,
    note: &str,
) -> anyhow::Result<Option<Value>> {
    let row: Option<(String, String, String, Option<String>)> = sqlx::query_as(
        "SELECT target_id,subject_id,category,evidence::jsonb->>'version' FROM reports
         WHERE id=$1 AND verified AND target_kind IN ('message','message_request') AND subject_id IS NOT NULL",
    )
    .bind(report)
    .fetch_optional(&state.pool)
    .await?;
    let Some((target, author, category, version)) = row else {
        return Ok(None);
    };
    let proven = Proven {
        author,
        text: String::new(),
        media: false,
        bodies: vec![],
        version: version.unwrap_or_else(|| keyed("message-version", &target)),
    };
    let reason = if note.is_empty() {
        moderation::reason(&category).to_owned()
    } else {
        note.to_owned()
    };
    let mut tx = state.pool.begin().await?;
    let strike = message_strike(&mut tx, state, &proven, &category, &reason)
        .await
        .map_err(|e| anyhow::anyhow!(e.detail))?;
    tx.commit().await?;
    let Some(strike) = strike else {
        return Ok(None);
    };
    strike.tell(state).await;
    Ok(Some(strike.standing))
}

async fn decide_post(
    state: &AppState,
    post: &str,
    action: &str,
    note: &str,
    report_revision: Option<i32>,
) -> anyhow::Result<Value> {
    let mut tx = state.pool.begin().await?;
    let current_revision: Option<i32> =
        sqlx::query_scalar("SELECT revision FROM posts WHERE id=$1 FOR UPDATE")
            .bind(post)
            .fetch_optional(&mut *tx)
            .await?;
    let revision = report_revision.or(current_revision).unwrap_or(0);
    let decision = json!({"action":action,"note":note,"by":"person"});
    let mut changed = json!({});
    let status = match action {
        "allow" | "dismiss" => "published",
        _ => "removed",
    };
    let reason = if status == "removed" {
        let why = if note.is_empty() {
            "A reviewer removed it for breaking the community guidelines."
        } else {
            note
        };
        json!({"outcome":"removed","category":"other","reason":why,"automated":false,
            "statement":crate::strikes::statement(crate::i18n::DEFAULT,"removed","other",why,false,Some(post))})
    } else {
        json!({"outcome":"allow","category":"none","reason":""})
    };
    let n = sqlx::query("UPDATE posts SET status=$1,moderation=$2 WHERE id=$3 AND revision=$4 AND status IN('held','restricted','pending_moderation','published','development_fixture','blocked','removed')
        AND ($1 <> 'published' OR NOT (coalesce(moderation->>'cause','') IN ('csam_unavailable','beta_jev_unavailable')
             OR coalesce(moderation->>'beta_jev_review','')='true'))")
        .bind(status)
        .bind(reason)
        .bind(post)
        .bind(revision)
        .execute(&mut *tx)
        .await?
        .rows_affected();
    let stale_report = report_revision.is_some() && current_revision != Some(revision);
    if n == 0 && status == "published" && !stale_report {
        // A live post the guard above kept (pictures not yet hash-checked, or Jev-held in the
        // beta) stays where it is. A rejected attempt is no longer in `posts` (it moved to
        // `rejected_posts`): allowing it (an upheld appeal) only stops it counting.
        let live: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM posts WHERE id=$1)")
            .bind(post)
            .fetch_one(&mut *tx)
            .await?;
        anyhow::ensure!(
            !live,
            "post cannot be published from its current moderation state"
        );
    }
    changed["post"] = json!({"id":post,"status":status,"updated":n});
    let report_status = if status == "removed" {
        "actioned"
    } else {
        "dismissed"
    };
    let n = sqlx::query("UPDATE reports SET status=$1,decision=$2,decided_at=now() WHERE target_kind='post' AND target_id=$3 AND post_revision=$4 AND status='open'")
        .bind(report_status)
        .bind(&decision)
        .bind(post)
        .bind(revision)
        .execute(&mut *tx)
        .await?
        .rows_affected();
    changed["reports"] = json!(n);
    // The person's answer is the stored answer for this post from now on.
    let result = if status == "removed" {
        "removed"
    } else {
        "allowed"
    };
    let strikes: Vec<Option<String>> = sqlx::query_scalar("UPDATE post_version_checks SET result=$2,reason=CASE WHEN $2='allowed' THEN '' ELSE reason END WHERE post_id=$1 AND version_key IN (SELECT version_key FROM reports WHERE target_kind='post' AND target_id=$1 AND post_revision=$3) RETURNING strike_id")
        .bind(post)
        .bind(result)
        .bind(revision)
        .fetch_all(&mut *tx)
        .await?;
    let strikes: Vec<String> = strikes.into_iter().flatten().collect();
    tx.commit().await?;
    if result == "allowed" {
        // A false positive: the strikes the model's answer gave are removed.
        for strike in strikes {
            let _ =
                crate::strikes::remove_strike(state, &strike, "a person allowed the post").await;
        }
    }
    Ok(changed)
}

/// Maintenance: erase evidence of reports decided more than 90 days ago.
pub async fn expire_evidence(tx: &mut sqlx::PgConnection) -> Result<u64> {
    // Not while the reporter or the reported account is under a legal hold (legal.rs).
    Ok(sqlx::query(&format!("UPDATE reports SET evidence='{{}}'::jsonb WHERE decided_at < now()-interval '{EVIDENCE_RETENTION_DAYS} days' AND evidence<>'{{}}'::jsonb AND reporter_id NOT IN ({held}) AND coalesce(subject_id,'') NOT IN ({held})", held = crate::legal::HELD))
        .execute(tx)
        .await?
        .rows_affected())
}
