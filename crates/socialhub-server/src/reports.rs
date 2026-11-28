//! Reports and the human review queue.
//!
//! `POST /reports` files a report on a post, a profile or a chat message and hides a reported
//! post for the reporter at once. Evidence:
//! - public post: the stored plaintext (verified);
//! - met / close-friends post: the reporter's client discloses that one post's content key.
//!   The server opens the stored, author-signed ciphertext with it, so the content is
//!   verified and no audience key ever leaves a device. Its media manifests (inside the body)
//!   let the server decrypt that post's photos for the check;
//! - chat message or profile: what the reporter's client sends (text and up to four images),
//!   marked unverified.
//!
//! The evidence is checked by the moderation model and queued for a person. A model `block`
//! restricts the post (only its author still sees it, with the reason) until a person
//! decides; otherwise it stays visible until reviewed. People decide with
//! `socialhub-server moderation queue|decide`. Evidence is erased 90 days after a decision.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits::ClientIp,
    moderation::{self, Outcome},
    security::{current, opaque_id},
    social,
    state::AppState,
};
use axum::{extract::State, http::HeaderMap, routing::post, Json, Router};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::Deserialize;
use serde_json::{json, Value};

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
/// Days a decided report keeps its evidence.
pub const EVIDENCE_RETENTION_DAYS: i64 = 90;

pub fn router() -> Router<AppState> {
    Router::new().route("/reports", post(create))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ReportCreate {
    id: String,
    target_kind: String,
    target_id: String,
    reason: String,
    #[serde(default)]
    note: String,
    #[serde(default)]
    evidence: Evidence,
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

async fn create(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<ReportCreate>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&d.id)?;
    opaque_id(&d.target_id)?;
    if !REASONS.contains(&d.reason.as_str())
        || !["post", "profile", "message"].contains(&d.target_kind.as_str())
        || d.note.chars().count() > 1000
        || d.evidence.images.len() > 4
        || d.evidence
            .text
            .as_ref()
            .is_some_and(|t| t.chars().count() > 8000)
    {
        return Err(ApiError::invalid("invalid_report"));
    }
    if let Some(existing) = sqlx::query_scalar::<_, String>(
        "SELECT id FROM reports WHERE reporter_id=$1 AND target_kind=$2 AND target_id=$3",
    )
    .bind(&a.id)
    .bind(&d.target_kind)
    .bind(&d.target_id)
    .fetch_optional(&s.pool)
    .await?
    {
        return Ok(Json(
            json!({"id":existing,"status":"received","hidden":d.target_kind=="post"}),
        ));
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
    let (subject, text, media, verified, stored): (Option<String>, String, Value, bool, Value) =
        match d.target_kind.as_str() {
            "post" => {
                let mut c = s.pool.acquire().await?;
                let p = social::fetch_post(&mut c, &d.target_id)
                    .await?
                    .ok_or_else(ApiError::unavailable)?;
                let record = social::record(&p);
                if !social::published(&p) || !social::body(&mut c, &p, &a.id).await? {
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
                let text = body["text"].as_str().unwrap_or("").to_owned();
                (
                    Some(social::author_of(&p)),
                    text.clone(),
                    body["media"].clone(),
                    true,
                    json!({"text":text,"media":body["media"],"post_key":d.evidence.post_key,"visibility":record["header"]["visibility"]}),
                )
            }
            kind => {
                let subject = if kind == "profile" {
                    Some(d.target_id.clone())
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
        // Never stored: the reported post and its media go at once; the report keeps no content.
        if d.target_kind == "post" {
            let refs: Vec<String> =
                sqlx::query_scalar("SELECT object_id FROM post_media WHERE post_id=$1")
                    .bind(&d.target_id)
                    .fetch_all(&s.pool)
                    .await?;
            sqlx::query("UPDATE posts SET status='removed',payload='{}'::json,wrapped_key=NULL,deleted_at=now() WHERE id=$1")
                .bind(&d.target_id)
                .execute(&s.pool)
                .await?;
            sqlx::query("DELETE FROM post_media WHERE post_id=$1")
                .bind(&d.target_id)
                .execute(&s.pool)
                .await?;
            crate::media::purge(&s, &refs).await?;
        }
        return Ok(Json(
            json!({"id":d.id,"status":"received","hidden":true,"restricted":true}),
        ));
    }
    let verdict = crate::moderation_flow::check(&s, "report", &text, images)
        .await
        .ok();
    let mut tx = s.pool.begin().await?;
    sqlx::query("INSERT INTO reports(id,reporter_id,target_kind,target_id,subject_id,reason,note,evidence,verified,verdict)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)")
        .bind(&d.id).bind(&a.id).bind(&d.target_kind).bind(&d.target_id).bind(&subject).bind(&d.reason).bind(&d.note).bind(&stored).bind(verified).bind(verdict.as_ref().map(|v| v.value()))
        .execute(&mut *tx).await?;
    let mut restricted = false;
    if d.target_kind == "post" {
        sqlx::query(
            "INSERT INTO post_hides(account_id,post_id)VALUES($1,$2) ON CONFLICT DO NOTHING",
        )
        .bind(&a.id)
        .bind(&d.target_id)
        .execute(&mut *tx)
        .await?;
        if let Some(v) = verdict.as_ref().filter(|v| v.outcome == Outcome::Block) {
            restricted = sqlx::query("UPDATE posts SET status='restricted',moderation=$1 WHERE id=$2 AND status IN('published','development_fixture')")
                .bind(v.value())
                .bind(&d.target_id)
                .execute(&mut *tx)
                .await?
                .rows_affected()
                > 0;
        }
    }
    sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('report.created',$1)")
        .bind(&d.id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(
        json!({"id":d.id,"status":"received","hidden":d.target_kind=="post","restricted":restricted}),
    ))
}

// ---- review (server CLI) ---------------------------------------------------------------

/// Open reports and held or restricted posts, oldest first.
pub async fn queue(state: &AppState) -> anyhow::Result<Vec<Value>> {
    let reports: Vec<Value> = sqlx::query_scalar("SELECT json_build_object('kind','report','id',id,'target_kind',target_kind,'target_id',target_id,'reason',reason,'note',note,'verified',verified,'verdict',verdict,'evidence',evidence,'created_at',created_at) FROM reports WHERE status='open' ORDER BY created_at")
        .fetch_all(&state.pool)
        .await?;
    let posts: Vec<Value> = sqlx::query_scalar("SELECT json_build_object('kind','post','id',id,'status',status,'text',payload->>'text','media',json_array_length(coalesce(payload->'media','[]'::json)),'moderation',moderation,'created_at',created_at) FROM posts WHERE status IN('held','restricted','pending_moderation') ORDER BY sequence")
        .fetch_all(&state.pool)
        .await?;
    Ok(posts.into_iter().chain(reports).collect())
}

/// A person's decision on a post (`allow` publishes or restores it, `remove` removes it) or
/// on a report (`dismiss`, or `remove` its post). Returns what changed.
pub async fn decide(state: &AppState, id: &str, action: &str, note: &str) -> anyhow::Result<Value> {
    anyhow::ensure!(
        matches!(action, "allow" | "remove" | "dismiss"),
        "action must be allow, remove or dismiss"
    );
    let mut tx = state.pool.begin().await?;
    let report: Option<(String, String)> =
        sqlx::query_as("SELECT target_kind,target_id FROM reports WHERE id=$1")
            .bind(id)
            .fetch_optional(&mut *tx)
            .await?;
    let post = match &report {
        Some((kind, target)) if kind == "post" => Some(target.clone()),
        Some(_) => None,
        None => Some(id.to_owned()),
    };
    let decision = json!({"action":action,"note":note});
    let mut changed = json!({});
    if let Some(post) = &post {
        let status = match action {
            "allow" | "dismiss" => "published",
            _ => "removed",
        };
        let reason = if status == "removed" {
            json!({"outcome":"removed","category":"other","reason":if note.is_empty() {"A reviewer removed it for breaking the community guidelines."} else {note}})
        } else {
            json!({"outcome":"allow","category":"none","reason":""})
        };
        let n = sqlx::query("UPDATE posts SET status=$1,moderation=$2 WHERE id=$3 AND status IN('held','restricted','pending_moderation','published','development_fixture','blocked')")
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
    } else {
        let status = if action == "dismiss" || action == "allow" {
            "dismissed"
        } else {
            "actioned"
        };
        sqlx::query("UPDATE reports SET status=$1,decision=$2,decided_at=now() WHERE id=$3")
            .bind(status)
            .bind(&decision)
            .bind(id)
            .execute(&mut *tx)
            .await?;
        changed["reports"] = json!(1);
    }
    tx.commit().await?;
    Ok(changed)
}

/// Maintenance: erase evidence of reports decided more than 90 days ago.
pub async fn expire_evidence(tx: &mut sqlx::PgConnection) -> Result<u64> {
    Ok(sqlx::query(&format!("UPDATE reports SET evidence='{{}}'::jsonb WHERE decided_at < now()-interval '{EVIDENCE_RETENTION_DAYS} days' AND evidence<>'{{}}'::jsonb"))
        .execute(tx)
        .await?
        .rows_affected())
}
