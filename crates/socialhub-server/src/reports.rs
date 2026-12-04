//! Reports, their immediate answer, and the human review queue (docs/specs/posting.md
//! "Reports"; owner decisions 30 Nov 2026).
//!
//! `POST /reports` files a report on a post or comment, a profile or a chat message. The
//! reporter picks a category (harassment, hate, violence, sexual, spam, other: the DSA reason,
//! stored with the report). Evidence:
//! - public post: the stored plaintext (verified);
//! - met / close-friends post: the reporter's client discloses that one post's content key.
//!   The server opens the stored, author-signed ciphertext with it, so the content is
//!   verified and no audience key ever leaves a device. Its media manifests (inside the body)
//!   let the server decrypt that post's photos for the check;
//! - chat message or profile: what the reporter's client sends (text and up to four images),
//!   marked unverified.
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
    routing::post,
    Json, Router,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::PgConnection;

pub const REASONS: [&str; 11] = [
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
];
/// What a reporter chooses (the DSA reason): ads and spam are `spam`.
pub const CATEGORIES: [&str; 6] = ["harassment", "hate", "violence", "sexual", "spam", "other"];
/// The category an older, finer reason belongs to.
pub fn category_of(reason: &str) -> &'static str {
    match reason {
        "harassment" | "toxic" => "harassment",
        "hate" => "hate",
        "threat" | "violence" => "violence",
        "sexual" | "child_safety" => "sexual",
        "spam" => "spam",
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
}
#[derive(Deserialize, Default)]
#[serde(deny_unknown_fields)]
struct Evidence {
    /// Met / close-friends post: that post's content key (base64, 32 bytes).
    #[serde(default)]
    post_key: Option<String>,
    /// Chat message or profile: the reporter's plaintext.
    #[serde(default)]
    text: Option<String>,
    /// Chat message or profile: up to four images (base64 PNG/JPEG/WebP, 4 MiB each).
    #[serde(default)]
    images: Vec<String>,
    /// Chat message: the conversation it was sent in.
    #[serde(default)]
    chat_id: Option<String>,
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
fn answer(id: &str, hidden: bool, row: Option<&CheckRow>, stored: bool) -> Value {
    let (result, category, reason) = row
        .map(|(r, c, why)| (r.as_str(), c.as_str(), why.as_str()))
        .unwrap_or(("unavailable", "none", ""));
    let message = match result {
        "removed" => "Thanks. This breaks our community guidelines, so it was removed.",
        "allowed" => "Thanks. We checked it, and it doesn't break our community guidelines.",
        "review" => "Thanks. A person will take a closer look.",
        _ => "Thanks. We couldn't check it automatically, so a person will review it.",
    };
    json!({
        "id": id, "status": "received", "hidden": hidden,
        "restricted": result == "removed",
        "result": result, "category": category, "reason": reason, "message": message,
        "stored": stored,
        // Disagree? A person reviews it (DSA notifier complaint).
        "human_review": format!("/reports/{id}/human-review"),
    })
}

/// Report status and decision for a model answer.
fn report_state(result: &str) -> (&'static str, Option<Value>) {
    match result {
        "removed" => (
            "actioned",
            Some(json!({"action":"remove","by":"model","automated":true})),
        ),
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
    let hide = d.hide && d.target_kind == "post";
    if let Some((existing, key)) = sqlx::query_as::<_, (String, Option<String>)>(
        "SELECT id,version_key FROM reports WHERE reporter_id=$1 AND target_kind=$2 AND target_id=$3",
    )
    .bind(&a.id)
    .bind(&d.target_kind)
    .bind(&d.target_id)
    .fetch_optional(&s.pool)
    .await?
    {
        let mut c = s.pool.acquire().await?;
        let row = match key {
            Some(k) => stored_check(&mut c, &k).await?,
            None => None,
        };
        let hidden = social::hidden(&mut c, &a.id, &d.target_id).await?;
        return Ok(Json(answer(&existing, hidden, row.as_ref(), true)));
    }
    crate::limits::check_actor(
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
    // The moderation context: a reported post or comment, or other reported content.
    let mut check_context: &'static str = "report";
    let (subject, text, media, verified, stored): (Option<String>, String, Value, bool, Value) =
        match d.target_kind.as_str() {
            "post" => {
                let mut c = s.pool.acquire().await?;
                let p = social::fetch_post(&mut c, &d.target_id)
                    .await?
                    .ok_or_else(ApiError::unavailable)?;
                let record = social::record(&p);
                // A post another report already removed can still be reported (and gets the
                // stored answer).
                if !(social::published(&p) || p.status == "restricted")
                    || p.author_id == a.id
                    || !social::body(&mut c, &p, &a.id).await?
                {
                    return Err(ApiError::unavailable());
                }
                let body = if record["header"]["visibility"] == "public" {
                    record["payload"].clone()
                } else {
                    let key = d
                        .evidence
                        .post_key
                        .as_deref()
                        .ok_or_else(|| ApiError::invalid("post_key_required"))?;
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
                    Some(social::author_of(&p)),
                    text.clone(),
                    body["media"].clone(),
                    true,
                    json!({"text":text,"media":body["media"],"post_key":d.evidence.post_key,"visibility":record["header"]["visibility"],"revision":p.revision}),
                )
            }
            kind => {
                let subject = if kind == "profile" {
                    Some(d.target_id.clone())
                } else if kind == "message_request" {
                    // Only its recipient can report a message request; the text is what their
                    // device decrypted (the server holds ciphertext only), so it stays unverified.
                    let sender: Option<String> = sqlx::query_scalar(
                        "SELECT sender_id FROM message_requests WHERE id=$1 AND recipient_id=$2",
                    )
                    .bind(&d.target_id)
                    .bind(&a.id)
                    .fetch_optional(&s.pool)
                    .await?;
                    Some(sender.ok_or_else(ApiError::unavailable)?)
                } else {
                    d.evidence.chat_id.as_deref().map(opaque_id).transpose()?;
                    None
                };
                let text = d.evidence.text.clone().unwrap_or_default();
                (
                    subject,
                    text.clone(),
                    Value::Null,
                    false,
                    json!({"text":text,"images":d.evidence.images.len(),"chat_id":d.evidence.chat_id}),
                )
            }
        };
    // Same version, same answer: no model call, no second strike.
    if let Some(k) = &key {
        let mut tx = s.pool.begin().await?;
        if let Some(row) = stored_check(&mut tx, k).await? {
            let (status, decision) = report_state(&row.0);
            insert_report(
                &mut tx, &d, &a.id, &subject, &reason, &category, &stored, verified, None, k,
                status, decision,
            )
            .await?;
            if hide {
                hide_post(&mut tx, &a.id, &d.target_id).await?;
            }
            tx.commit().await?;
            return Ok(Json(answer(&d.id, hide, Some(&row), true)));
        }
    }
    let mut images = crate::moderation_flow::images(&s, &media)
        .await
        .unwrap_or_default();
    for b in &d.evidence.images {
        let bytes = STANDARD
            .decode(b)
            .ok()
            .filter(|b| b.len() <= 4 * 1024 * 1024)
            .ok_or_else(|| ApiError::invalid("invalid_report"))?;
        images.push(
            moderation::rendition(&bytes).ok_or_else(|| ApiError::invalid("invalid_report"))?,
        );
    }
    // Reported content is checked for known CSAM too (the report keeps going either way).
    let csam = crate::csam::check(&s.settings.csam, &images).await;
    if csam.matched {
        if let Some(author) = subject.as_deref() {
            crate::csam::handle_match(
                &s,
                &crate::csam::Subject {
                    account: author,
                    context: "report",
                    reference: &d.id,
                },
                &images,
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
    // The reporter's category is a hint for the model: the last line, which the Jev state
    // turns into its `reported_as` field.
    let context = format!("{text}\n\nReported as: {category}");
    let verdict = crate::moderation_flow::check(&s, check_context, &context, images)
        .await
        .ok();
    let mut tx = s.pool.begin().await?;
    let Some(k) = key else {
        // Profiles and chat messages: unverified content, so no strike; an answer only.
        let result = verdict.as_ref().map(result_of).unwrap_or("unavailable");
        // A removal needs verified content: a person confirms it.
        let result = if result == "removed" {
            "review"
        } else {
            result
        };
        let (status, decision) = report_state(result);
        sqlx::query("INSERT INTO reports(id,reporter_id,target_kind,target_id,subject_id,reason,note,evidence,verified,verdict,category,status,decision,decided_at)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,CASE WHEN $12='open' THEN NULL ELSE now() END)")
            .bind(&d.id).bind(&a.id).bind(&d.target_kind).bind(&d.target_id).bind(&subject).bind(&reason).bind(&d.note).bind(&stored).bind(verified).bind(verdict.as_ref().map(|v| v.value())).bind(&category).bind(status).bind(decision)
            .execute(&mut *tx).await?;
        outbox(&mut tx, &d.id).await?;
        tx.commit().await?;
        let row = verdict
            .as_ref()
            .map(|v| (result.to_owned(), v.category.clone(), v.reason.clone()));
        return Ok(Json(answer(&d.id, false, row.as_ref(), false)));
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
        if inserted && result == "removed" {
            let removal = json!({"outcome":"removed","category":v.category,"reason":v.reason,"automated":true,
                "statement":crate::strikes::statement("removed",&v.category,&v.reason,true,Some(&d.target_id))});
            sqlx::query("UPDATE posts SET status='restricted',moderation=$1 WHERE id=$2 AND status IN('published','development_fixture')")
                .bind(&removal)
                .bind(&d.target_id)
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
    let (status, decision) = report_state(row.as_ref().map(|r| r.0.as_str()).unwrap_or(""));
    insert_report(
        &mut tx,
        &d,
        &a.id,
        &subject,
        &reason,
        &category,
        &stored,
        verified,
        verdict.as_ref().map(|v| v.value()),
        &k,
        status,
        decision,
    )
    .await?;
    if hide {
        hide_post(&mut tx, &a.id, &d.target_id).await?;
    }
    tx.commit().await?;
    if let Some((standing, suspended, notice)) = strike {
        crate::strikes::after_strike(&s, &author, &standing, suspended).await;
        if let Some(notice) = notice {
            crate::strikes::notify_author(&s, &notice).await;
        }
    }
    Ok(Json(answer(&d.id, hide, row.as_ref(), false)))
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
    key: &str,
    status: &str,
    decision: Option<Value>,
) -> Result<()> {
    sqlx::query("INSERT INTO reports(id,reporter_id,target_kind,target_id,subject_id,reason,note,evidence,verified,verdict,category,version_key,status,decision,decided_at)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,CASE WHEN $13='open' THEN NULL ELSE now() END)")
        .bind(&d.id).bind(reporter).bind(&d.target_kind).bind(&d.target_id).bind(subject).bind(reason).bind(&d.note).bind(evidence).bind(verified).bind(verdict).bind(category).bind(key).bind(status).bind(decision)
        .execute(&mut *tx).await?;
    outbox(tx, &d.id).await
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
        crate::limits::check_actor(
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

/// What waits for a person, most urgent first: accounts suspended pending review, then
/// appeals, reports (human-review requests first) and held or pending posts.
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
    let appeals: Vec<Value> = sqlx::query_scalar("SELECT json_build_object('kind','appeal','id',a.id,'account',a.account_id,'post_id',a.post_id,'strike_id',a.strike_id,'note',a.note,'category',t.category,'reason',t.reason,'created_at',a.created_at) FROM appeals a LEFT JOIN strikes t ON t.id=a.strike_id WHERE a.status='open' ORDER BY a.created_at")
        .fetch_all(&state.pool)
        .await?;
    let reports: Vec<Value> = sqlx::query_scalar("SELECT json_build_object('kind','report','id',id,'target_kind',target_kind,'target_id',target_id,'reason',reason,'category',category,'note',note,'verified',verified,'verdict',verdict,'evidence',evidence,'review_requested_at',review_requested_at,'review_note',review_note,'created_at',created_at) FROM reports WHERE status='open' ORDER BY review_requested_at IS NULL, created_at")
        .fetch_all(&state.pool)
        .await?;
    let posts: Vec<Value> = sqlx::query_scalar("SELECT json_build_object('kind','post','id',id,'status',status,'text',payload->>'text','media',json_array_length(coalesce(payload->'media','[]'::json)),'moderation',moderation,'created_at',created_at) FROM posts p WHERE status IN('held','pending_moderation') OR (status='restricted' AND EXISTS(SELECT 1 FROM reports r WHERE r.target_kind='post' AND r.target_id=p.id AND r.status='open')) ORDER BY sequence")
        .fetch_all(&state.pool)
        .await?;
    Ok(suspensions
        .into_iter()
        .chain(appeals)
        .chain(posts)
        .chain(reports)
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
    let appeal: Option<(String, Option<String>)> =
        sqlx::query_as("SELECT post_id,strike_id FROM appeals WHERE id=$1 AND status='open'")
            .bind(id)
            .fetch_optional(&state.pool)
            .await?;
    if let Some((post, strike)) = appeal {
        let upheld = action == "allow";
        sqlx::query("UPDATE appeals SET status=$2,decision=$3,decided_at=now() WHERE id=$1")
            .bind(id)
            .bind(if upheld { "upheld" } else { "rejected" })
            .bind(json!({"action":action,"note":note,"by":"person"}))
            .execute(&state.pool)
            .await?;
        let mut changed = json!({"appeal":id,"upheld":upheld});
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
            changed["post"] = decide_post(state, &post, "allow", note).await?;
        }
        return Ok(changed);
    }
    let report: Option<(String, String)> =
        sqlx::query_as("SELECT target_kind,target_id FROM reports WHERE id=$1")
            .bind(id)
            .fetch_optional(&state.pool)
            .await?;
    let decision = json!({"action":action,"note":note,"by":"person"});
    match &report {
        Some((kind, target)) if kind == "post" => decide_post(state, target, action, note).await,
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
            Ok(json!({"reports":1}))
        }
        None => decide_post(state, id, action, note).await,
    }
}

async fn decide_post(
    state: &AppState,
    post: &str,
    action: &str,
    note: &str,
) -> anyhow::Result<Value> {
    let mut tx = state.pool.begin().await?;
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
            "statement":crate::strikes::statement("removed","other",why,false,Some(post))})
    } else {
        json!({"outcome":"allow","category":"none","reason":""})
    };
    let n = sqlx::query("UPDATE posts SET status=$1,moderation=$2 WHERE id=$3 AND status IN('held','restricted','pending_moderation','published','development_fixture','blocked','removed')")
        .bind(status)
        .bind(reason)
        .bind(post)
        .execute(&mut *tx)
        .await?
        .rows_affected();
    changed["post"] = json!({"id":post,"status":status,"updated":n});
    let report_status = if status == "removed" {
        "actioned"
    } else {
        "dismissed"
    };
    let n = sqlx::query("UPDATE reports SET status=$1,decision=$2,decided_at=now() WHERE target_kind='post' AND target_id=$3 AND status='open'")
        .bind(report_status)
        .bind(&decision)
        .bind(post)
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
    let strikes: Vec<Option<String>> = sqlx::query_scalar("UPDATE post_version_checks SET result=$2,reason=CASE WHEN $2='allowed' THEN '' ELSE reason END WHERE post_id=$1 RETURNING strike_id")
        .bind(post)
        .bind(result)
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
    Ok(sqlx::query(&format!("UPDATE reports SET evidence='{{}}'::jsonb WHERE decided_at < now()-interval '{EVIDENCE_RETENTION_DAYS} days' AND evidence<>'{{}}'::jsonb"))
        .execute(tx)
        .await?
        .rows_affected())
}
