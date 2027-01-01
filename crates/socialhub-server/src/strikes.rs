//! Strikes (docs/specs/posting.md "Strikes"). Owner decisions 30 Nov 2026: the community
//! guidelines apply equally to every post. A strike comes from
//! - REPEATED rejected attempts: a public post, comment, edit or interest tag the automatic
//!   check rejects before it is shown is an attempt ([`record_attempt`]). One attempt gives no
//!   strike; three within 7 days give one (attempts 4–6 the second, and so on). A credible
//!   threat of violence (`threat`) gives a strike at once. Known CSAM is unchanged (csam.rs).
//! - a reported post or comment of any audience (public, met, close friends) the model confirms
//!   breaks the guidelines (reports.rs): at most one strike per post version, however many
//!   reports arrive. The author gets an email, a web push and an in-app notice
//!   ([`notify_author`]) linking to the hidden post, never who reported it.
//!
//! Strikes are private: the apps show them only in Settings → Account → Moderation status, in
//! these notices and on the author's own hidden post.
//!
//! Each strike counts for `strike_days` (default 30, rolling). One active strike is a warning;
//! two pause public posting for `public_block_days` (7); three suspend the account
//! automatically for at least `suspension_days` (30) and until a person has reviewed it
//! (`review_required`): no posts or comments of any audience and no new connection requests,
//! and the admin is emailed. Moderation never deletes an account; only a person can.
//!
//! A credible threat is the exception (owner, 1 Jan 2027): a VERIFIED one (a rejected attempt to
//! publish it, or a reported post or comment whose content the server verified) freezes the
//! account at once ([`freeze`]), whatever the number of strikes. Frozen is what suspended means.
//! It lasts until a person lifts it, and lifting it removes its strikes. The person is told why
//! and can ask once per freeze for a human review ([`freeze_review`]). Unverified reports (chats,
//! profiles, message requests) never reach this module, so nobody can get someone else frozen
//! with a made-up report. Interest tags give a strike, never a freeze.
//!
//! Every decision comes with a statement of reasons (DSA Art. 17, [`statement`]): what was
//! decided, the category and guideline, that it was automated, and how to appeal
//! (`POST /posts/{id}/appeal`, decided by a person in `socialhub-server moderation queue`).
//! Admins remove false positives with `moderation strike-remove`.
//!
//! A rejected post never stays a post: it moves to the admin-only `rejected_posts` record
//! (content, media references, verdict) and is deleted from the feed tables. Records are kept
//! `rejected_retention_days` (90), or longer while a strike or suspension they caused is active.
use crate::{
    error::{ApiError, Result},
    moderation::Verdict,
    security::current,
    state::{Account, AppState},
};
use axum::{extract::State, http::HeaderMap, routing::get, routing::post, Json, Router};
use chrono::{DateTime, Duration, Utc};
use serde_json::{json, Value};
use sqlx::PgConnection;

// Row shape of the single-row query below (clippy::type_complexity).
type StrikeRow = (
    String,
    String,
    String,
    String,
    Option<String>,
    Option<String>,
);

type When = Option<DateTime<Utc>>;

/// Rejected attempts within [`ATTEMPT_WINDOW_DAYS`] that make one strike.
pub const ATTEMPTS_PER_STRIKE: usize = 3;
pub const ATTEMPT_WINDOW_DAYS: i64 = 7;
/// Categories whose rejected attempt is a strike at once: credible threats of violence.
pub const IMMEDIATE_CATEGORIES: &[&str] = &["threat"];

/// Whether a strike freezes the account at once: a credible threat in something published or
/// about to be. A single word in an interest tag is not enough.
pub fn freezes(category: &str, source: &str) -> bool {
    category == "threat" && matches!(source, "attempt" | "report" | "message")
}

/// Guideline categories in plain words (the apps' `CATEGORY_LABELS`), in `lang`.
pub fn category_label(lang: &str, category: &str) -> String {
    let key = match category {
        "harassment" => "server.categoryHarassment",
        "hate" => "server.categoryHate",
        "violence" => "server.categoryViolence",
        "threat" => "server.categoryThreat",
        "sexual" => "server.categorySexual",
        "child_safety" => "server.categoryChildSafety",
        "self_harm" => "server.categorySelfHarm",
        "disinformation" => "server.categoryDisinformation",
        "toxic" => "server.categoryToxic",
        "illegal" => "server.categoryIllegal",
        "spam" => "server.categorySpam",
        _ => "server.categoryOther",
    };
    crate::i18n::t(lang, key, &[])
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/me/moderation", get(mine))
        .route("/me/moderation/notices/seen", post(notices_seen))
        .route("/me/moderation/freeze/review", post(freeze_review))
        .route("/posts/{id}/appeal", post(appeal))
        .route("/development/clock", post(dev_clock))
}

fn ts(d: Option<DateTime<Utc>>) -> Value {
    d.map(|d| json!(d.to_rfc3339())).unwrap_or(Value::Null)
}

/// A DSA statement of reasons (Art. 17) for the affected person: what was decided, why
/// (category, the generic reason and the guideline it falls under), that automated means were
/// used, and how to appeal. `decision`: `removed` (a post or comment hidden for everyone else),
/// `not_published` (a public post, comment or edit rejected before it was shown), `held` (waits
/// for a person), `strike`, `public_pause` or `suspended`. `post_id` names what an appeal is
/// about; account restrictions are appealed through their strikes. The fixed texts are in
/// `lang` (the reader's); `reason` is stored text and stays as it is.
pub fn statement(
    lang: &str,
    decision: &str,
    category: &str,
    reason: &str,
    automated: bool,
    post_id: Option<&str>,
) -> Value {
    let anchor = if category.is_empty() || category == "none" {
        "rules"
    } else {
        category
    };
    json!({
        "decision": decision,
        "category": category,
        "reason": reason,
        "guideline": format!("/legal/guidelines#{anchor}"),
        "automated": automated,
        "automated_note": crate::i18n::t(lang, if automated {
            "server.statementAutomated"
        } else {
            "server.statementPerson"
        }, &[]),
        "appeal": match post_id {
            Some(id) => json!({"route": format!("/posts/{id}/appeal"), "how": crate::i18n::t(lang, "server.statementAppealPost", &[])}),
            None => json!({"how": crate::i18n::t(lang, "server.statementAppealAccount", &[])}),
        },
    })
}

/// strike id, post id, category, reason, created, expires, appeal status, source, attempts
type StandingRow = (
    String,
    Option<String>,
    String,
    String,
    DateTime<Utc>,
    DateTime<Utc>,
    Option<String>,
    Option<String>,
    i64,
    Option<DateTime<Utc>>,
);

/// freeze id, category, since, review status, review asked at
type FreezeRow = (String, String, DateTime<Utc>, Option<String>, When);

/// What the account's active strikes mean next, in plain words (emails, notices and the
/// Moderation status page say the same), in `lang`. Moderation never deletes an account.
pub fn next_step(
    lang: &str,
    active: usize,
    public_until: Option<DateTime<Utc>>,
    suspended: bool,
) -> String {
    if suspended || active >= 3 {
        return crate::i18n::t(lang, "server.nextStepThird", &[]);
    }
    match (active, public_until) {
        (0, _) => String::new(),
        (1, _) => crate::i18n::t(lang, "server.nextStepFirst", &[]),
        (_, Some(d)) => crate::i18n::t(
            lang,
            "server.nextStepSecondUntil",
            &[("date", &crate::i18n::long_date(lang, d))],
        ),
        (_, None) => crate::i18n::t(lang, "server.nextStepSecond", &[]),
    }
}

/// notice id, kind, post id, category, reason, created, seen
type NoticeRow = (String, String, String, String, String, DateTime<Utc>, bool);

/// Where a notice takes its author: their own profile with the hidden post pinned at the top
/// (posts), or Moderation status in the settings (comments live under other posts).
pub fn notice_link(id: &str, kind: &str, post_id: &str) -> String {
    if kind == "post_hidden" {
        format!("/profile/own/posts/{post_id}?notice={id}#posts")
    } else {
        "/?moderation=status".into()
    }
}

/// An account's strikes, restrictions and recent notices, as Settings → Account → Moderation
/// status shows them, each strike with its statement of reasons.
pub async fn standing(c: &mut PgConnection, s: &AppState, account: &str) -> Result<Value> {
    let now = s.now();
    let strikes: Vec<StandingRow> = sqlx::query_as(
        "SELECT t.id,t.post_id,t.category,t.reason,t.created_at,t.expires_at,(SELECT a.status FROM appeals a WHERE a.account_id=t.account_id AND (a.strike_id=t.id OR (a.strike_id IS NULL AND a.post_id=t.post_id)) ORDER BY a.created_at DESC LIMIT 1),t.source,(SELECT count(*) FROM rejected_attempts r WHERE r.strike_id=t.id),(SELECT a.decided_at FROM appeals a WHERE a.account_id=t.account_id AND (a.strike_id=t.id OR (a.strike_id IS NULL AND a.post_id=t.post_id)) ORDER BY a.created_at DESC LIMIT 1) FROM strikes t WHERE t.account_id=$1 AND t.revoked_at IS NULL AND t.expires_at>$2 ORDER BY t.created_at",
    )
    .bind(account)
    .bind(now)
    .fetch_all(&mut *c)
    .await?;
    let r: Option<(When, When, bool)> = sqlx::query_as(
        "SELECT public_posts_until,suspended_until,review_required FROM account_restrictions WHERE account_id=$1",
    )
    .bind(account)
    .fetch_optional(&mut *c)
    .await?;
    let notices: Vec<NoticeRow> = sqlx::query_as(
        "SELECT id,kind,post_id,category,reason,created_at,seen_at IS NOT NULL FROM moderation_notices WHERE account_id=$1 AND created_at>$2 ORDER BY created_at DESC LIMIT 20",
    )
    .bind(account)
    .bind(now - Duration::days(30))
    .fetch_all(&mut *c)
    .await?;
    let freeze: Option<FreezeRow> = sqlx::query_as(
        "SELECT f.id,f.category,f.created_at,a.status,a.created_at FROM account_freezes f LEFT JOIN appeals a ON a.freeze_id=f.id WHERE f.account_id=$1 AND f.lifted_at IS NULL",
    )
    .bind(account)
    .fetch_optional(&mut *c)
    .await?;
    let (public_until, suspended_until, review) = r.unwrap_or((None, None, false));
    let public_until = public_until.filter(|t| *t > now);
    let suspended = suspended_until.is_some_and(|t| t > now) || review;
    let n = strikes.len();
    let language: Option<Option<String>> =
        sqlx::query_scalar("SELECT language FROM accounts WHERE id=$1")
            .bind(account)
            .fetch_optional(&mut *c)
            .await?;
    let lang = crate::i18n::normalize(language.flatten().as_deref().unwrap_or(""));
    let mut restrictions = vec![];
    if suspended {
        restrictions.push(statement(
            lang,
            "suspended",
            "",
            &crate::i18n::t(
                lang,
                if freeze.is_some() {
                    "server.restrictionFrozen"
                } else if review {
                    "server.restrictionReview"
                } else {
                    "server.restrictionSuspended"
                },
                &[],
            ),
            true,
            None,
        ));
    } else if public_until.is_some() {
        restrictions.push(statement(
            lang,
            "public_pause",
            "",
            &crate::i18n::t(lang, "server.restrictionPublicPause", &[]),
            true,
            None,
        ));
    }
    Ok(json!({
        "active_strikes": n,
        "strikes": strikes.iter().map(|(id, post, category, reason, at, until, appeal, source, attempts, appeal_decided)| {
            let mut v = json!({
                "id":id,"post_id":post,"category":category,"reason":reason,
                "created_at":at.to_rfc3339(),"expires_at":until.to_rfc3339(),
                "appeal":appeal,
                // When a person decided the appeal (never who: that is in the audit log).
                "appeal_decided_at":appeal_decided.map(|t| t.to_rfc3339()),
                // attempt (rejected before publishing), tag (a rejected interest tag) or report.
                "source":source.as_deref().unwrap_or("attempt"),
                "statement":statement(lang,"strike",category,reason,true,post.as_deref()),
            });
            if *attempts > 0 {
                v["attempts_counted"] = json!(attempts);
            }
            v
        }).collect::<Vec<_>>(),
        "public_posts_until": ts(public_until),
        "suspended_until": if suspended { ts(suspended_until.filter(|t| *t > now).or(Some(now))) } else { Value::Null },
        "suspended": suspended,
        // Suspended after a third strike until a person has reviewed it.
        "review_pending": review,
        "restrictions": restrictions,
        // What one more strike would lead to.
        "next": match n { 0 => "warning", 1 => "public_pause", _ => "suspension" },
        "next_step": match &freeze {
            Some((_, _, _, None, _)) => crate::i18n::t(lang, "server.nextStepFrozen", &[]),
            Some((_, _, _, Some(status), _)) if status == "open" => crate::i18n::t(lang, "server.nextStepFrozenAsked", &[]),
            Some(_) => crate::i18n::t(lang, "server.nextStepFrozenKept", &[]),
            None => next_step(lang, n, public_until, suspended),
        },
        // Frozen at once for a verified threat; `review`: null (can still ask, once), open or
        // rejected.
        "freeze": freeze.as_ref().map(|(id, category, at, review, asked)| json!({
            "id":id,"category":category,"created_at":at.to_rfc3339(),
            "review":review,"review_requested_at":asked.map(|t| t.to_rfc3339()),
            "can_request_review":review.is_none(),
        })),
        // Hidden posts and comments the author was told about (never who reported them).
        "notices": notices.iter().map(|(id, kind, post, category, reason, at, seen)| json!({
            "id":id,"kind":kind,"post_id":post,"category":category,"reason":reason,
            "created_at":at.to_rfc3339(),"seen":seen,"link":notice_link(id, kind, post),
        })).collect::<Vec<_>>(),
    }))
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct SeenBody {
    ids: Vec<String>,
}

/// The author has seen these notices (the app stops showing them as new).
async fn notices_seen(
    State(s): State<AppState>,
    h: HeaderMap,
    Json(d): Json<SeenBody>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if d.ids.len() > 100 {
        return Err(ApiError::invalid("too_many_ids"));
    }
    let n = sqlx::query("UPDATE moderation_notices SET seen_at=$3 WHERE account_id=$1 AND id=ANY($2) AND seen_at IS NULL")
        .bind(&a.id)
        .bind(&d.ids)
        .bind(s.now())
        .execute(&s.pool)
        .await?
        .rows_affected();
    Ok(Json(json!({ "seen": n })))
}

#[derive(serde::Deserialize, Default)]
#[serde(deny_unknown_fields)]
struct AppealBody {
    #[serde(default)]
    note: String,
}

/// The author appeals a strike or a removal of their post or comment (DSA Art. 20). A person
/// decides it in `socialhub-server moderation queue` / `decide <appeal id> allow|dismiss`.
async fn appeal(
    State(s): State<AppState>,
    h: HeaderMap,
    axum::extract::Path(id): axum::extract::Path<String>,
    body: Option<Json<AppealBody>>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    crate::security::opaque_id(&id)?;
    let note = body.map(|b| b.0.note).unwrap_or_default();
    if note.chars().count() > 2000 {
        return Err(ApiError::invalid("invalid_appeal"));
    }
    let mut tx = s.pool.begin().await?;
    let strike: Option<String> = sqlx::query_scalar(
        "SELECT id FROM strikes WHERE account_id=$1 AND post_id=$2 AND revoked_at IS NULL ORDER BY created_at DESC LIMIT 1",
    )
    .bind(&a.id)
    .bind(&id)
    .fetch_optional(&mut *tx)
    .await?;
    // A removed post, or a rejected attempt (never published; a person can still say the check
    // was wrong, and it then stops counting).
    let removed: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM posts WHERE id=$1 AND author_id=$2 AND status IN('restricted','removed')) OR EXISTS(SELECT 1 FROM rejected_attempts WHERE post_id=$1 AND account_id=$2)",
    )
    .bind(&id)
    .bind(&a.id)
    .fetch_one(&mut *tx)
    .await?;
    if strike.is_none() && !removed {
        return Err(ApiError::new(409, "nothing_to_appeal"));
    }
    // A post that froze the account: its appeal is the freeze's one review request.
    let freeze: Option<String> = sqlx::query_scalar(
        "SELECT f.id FROM strikes t JOIN account_freezes f ON f.id=t.freeze_id AND f.lifted_at IS NULL WHERE t.id=$1",
    )
    .bind(&strike)
    .fetch_optional(&mut *tx)
    .await?;
    if let Some(freeze) = freeze {
        let (appeal, status) = request_freeze_review(&mut tx, &a.id, &freeze, &note).await?;
        tx.commit().await?;
        return Ok(Json(
            json!({"id":appeal,"post_id":id,"status":status,"strike_id":strike}),
        ));
    }
    if let Some((existing, status)) = sqlx::query_as::<_, (String, String)>(
        "SELECT id,status FROM appeals WHERE account_id=$1 AND post_id=$2 AND status='open'",
    )
    .bind(&a.id)
    .bind(&id)
    .fetch_optional(&mut *tx)
    .await?
    {
        return Ok(Json(
            json!({"id":existing,"post_id":id,"status":status,"strike_id":strike}),
        ));
    }
    let appeal_id = uuid::Uuid::new_v4().to_string();
    sqlx::query("INSERT INTO appeals(id,account_id,post_id,strike_id,note)VALUES($1,$2,$3,$4,$5)")
        .bind(&appeal_id)
        .bind(&a.id)
        .bind(&id)
        .bind(&strike)
        .bind(&note)
        .execute(&mut *tx)
        .await?;
    sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('appeal.created',$1)")
        .bind(&appeal_id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(
        json!({"id":appeal_id,"post_id":id,"status":"open","strike_id":strike}),
    ))
}

/// "This is wrong": the frozen person asks for a human review, once per freeze (owner, 1 Jan
/// 2027). Asking again returns the same request, also after a person rejected it.
async fn freeze_review(
    State(s): State<AppState>,
    h: HeaderMap,
    body: Option<Json<AppealBody>>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let note = body.map(|b| b.0.note).unwrap_or_default();
    if note.chars().count() > 2000 {
        return Err(ApiError::invalid("invalid_appeal"));
    }
    let mut tx = s.pool.begin().await?;
    let freeze: Option<String> = sqlx::query_scalar(
        "SELECT id FROM account_freezes WHERE account_id=$1 AND lifted_at IS NULL FOR UPDATE",
    )
    .bind(&a.id)
    .fetch_optional(&mut *tx)
    .await?;
    let freeze = freeze.ok_or_else(|| ApiError::new(409, "not_frozen"))?;
    let (id, status) = request_freeze_review(&mut tx, &a.id, &freeze, &note).await?;
    tx.commit().await?;
    Ok(Json(json!({"id":id,"status":status})))
}

/// The freeze's review request: id and status. Made once; later calls return the first one.
async fn request_freeze_review(
    tx: &mut PgConnection,
    account: &str,
    freeze: &str,
    note: &str,
) -> Result<(String, String)> {
    let id = uuid::Uuid::new_v4().to_string();
    let added = sqlx::query(
        "INSERT INTO appeals(id,account_id,post_id,strike_id,note,freeze_id)
         SELECT $1,$2,coalesce(t.post_id,t.id),t.id,$3,$4 FROM strikes t
          WHERE t.freeze_id=$4 ORDER BY t.created_at LIMIT 1
         ON CONFLICT DO NOTHING",
    )
    .bind(&id)
    .bind(account)
    .bind(note)
    .bind(freeze)
    .execute(&mut *tx)
    .await?
    .rows_affected()
        > 0;
    if added {
        sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('appeal.created',$1)")
            .bind(&id)
            .execute(&mut *tx)
            .await?;
        return Ok((id, "open".into()));
    }
    sqlx::query_as("SELECT id,status FROM appeals WHERE freeze_id=$1")
        .bind(freeze)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(|| ApiError::new(409, "nothing_to_appeal"))
}

async fn mine(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    Ok(Json(standing(&mut c, &s, &a.id).await?))
}

/// Development and tests only: shift the server's clock for strikes and restrictions.
async fn dev_clock(State(s): State<AppState>, Json(d): Json<Value>) -> Result<Json<Value>> {
    if !s.settings.development {
        return Err(ApiError::unavailable());
    }
    let offset = d["offset_seconds"]
        .as_i64()
        .ok_or_else(|| ApiError::invalid("invalid_offset"))?;
    s.clock_offset
        .store(offset, std::sync::atomic::Ordering::Relaxed);
    Ok(Json(
        json!({"offset_seconds":offset,"now":s.now().to_rfc3339()}),
    ))
}

/// Refuse a post while the account is suspended, or a public post while public posting is
/// paused.
pub async fn check_can_post(s: &AppState, a: &Account, public: bool) -> Result<()> {
    let now = s.now();
    let r: Option<(When, When, bool)> = sqlx::query_as(
        "SELECT public_posts_until,suspended_until,review_required FROM account_restrictions WHERE account_id=$1",
    )
    .bind(&a.id)
    .fetch_optional(&s.pool)
    .await?;
    let Some((public_until, suspended_until, review)) = r else {
        return Ok(());
    };
    if review || suspended_until.is_some_and(|t| t > now) {
        return Err(ApiError::new(403, "account_suspended"));
    }
    if public && public_until.is_some_and(|t| t > now) {
        return Err(ApiError::new(403, "public_posting_paused"));
    }
    Ok(())
}

/// Refuse new connection requests while suspended.
pub async fn check_not_suspended(s: &AppState, a: &Account) -> Result<()> {
    let until: Option<(When, bool)> = sqlx::query_as(
        "SELECT suspended_until,review_required FROM account_restrictions WHERE account_id=$1",
    )
    .bind(&a.id)
    .fetch_optional(&s.pool)
    .await?;
    if until.is_some_and(|(t, review)| review || t.is_some_and(|t| t > s.now())) {
        return Err(ApiError::new(403, "account_suspended"));
    }
    Ok(())
}

/// author, header, payload, created_at and (for an edit) the published version it replaces.
type PendingRow = (String, Value, Value, DateTime<Utc>, Option<Value>);

/// Move a pending public post the check rejected out of the posts tables into the admin-only
/// record and count the rejected attempt ([`record_attempt`]). Returns the author's standing
/// and whether this attempt gave a strike.
pub async fn reject_post(s: &AppState, post_id: &str, verdict: &Verdict) -> Result<(Value, bool)> {
    let now = s.now();
    let mut tx = s.pool.begin().await?;
    let row: Option<PendingRow> = sqlx::query_as(
        "SELECT author_id,header::jsonb,payload::jsonb,created_at,previous FROM posts WHERE id=$1 AND status='pending_moderation' FOR UPDATE",
    )
    .bind(post_id)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((author, header, payload, created_at, previous)) = row else {
        return Err(ApiError::new(409, "not_pending"));
    };
    let refs: Vec<String> = sqlx::query_scalar("SELECT object_id FROM post_media WHERE post_id=$1")
        .bind(post_id)
        .fetch_all(&mut *tx)
        .await?;
    // A blocked edit of an event or project: the rejected revision is recorded under its own
    // id and the published version comes back (gatherings.rs).
    let record_id = if previous.is_some() {
        uuid::Uuid::new_v4().to_string()
    } else {
        post_id.to_owned()
    };
    sqlx::query("INSERT INTO rejected_posts(id,account_id,header,payload,object_refs,verdict,category,created_at,rejected_at)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9)")
        .bind(&record_id).bind(&author).bind(&header).bind(&payload).bind(&refs).bind(verdict.value()).bind(&verdict.category).bind(created_at).bind(now)
        .execute(&mut *tx).await?;
    if let Some(prev) = &previous {
        crate::gatherings::restore_previous(&mut tx, post_id, prev).await?;
    } else {
        crate::gatherings::before_delete(&mut tx, post_id).await?;
        for sql in [
            "DELETE FROM post_media WHERE post_id=$1",
            "DELETE FROM post_likes WHERE post_id=$1",
            "DELETE FROM posts WHERE id=$1",
        ] {
            sqlx::query(sql).bind(post_id).execute(&mut *tx).await?;
        }
    }
    let (standing, suspended, strike) = record_attempt(
        &mut tx,
        s,
        &author,
        Some(post_id),
        &verdict.category,
        &verdict.reason,
        "attempt",
    )
    .await?;
    // Frozen: told why by email, push and notice, not only in the composer.
    let notice = match &strike {
        Some(id) if suspended && freezes(&verdict.category, "attempt") => Some(
            create_notice(
                &mut tx,
                s,
                &author,
                post_id,
                None,
                Some(id),
                &verdict.category,
                &verdict.reason,
            )
            .await?,
        ),
        _ => None,
    };
    tx.commit().await?;
    after_strike(s, &author, &standing, suspended).await;
    if let Some(notice) = notice {
        notify_author(s, &notice).await;
    }
    Ok((standing, strike.is_some()))
}

/// Whether a rejected attempt in this category is a strike at once (credible threats of
/// violence); every other category counts only when repeated.
pub fn immediate(category: &str) -> bool {
    IMMEDIATE_CATEGORIES.contains(&category)
}

/// Count a rejected attempt (a public post, comment, edit or interest tag the check rejected
/// before anyone saw it; owner decision 30 Nov 2026). One attempt gives no strike; the third
/// not yet counted attempt within [`ATTEMPT_WINDOW_DAYS`] gives one strike and those attempts
/// count towards it (so attempts 4–6 make the second). A credible threat of violence gives a
/// strike at once. Only the account, the time, the category and the attempted post's opaque id
/// are stored. Returns what [`add_strike`] returns (no strike: `None`).
pub async fn record_attempt(
    tx: &mut PgConnection,
    s: &AppState,
    account: &str,
    post_id: Option<&str>,
    category: &str,
    reason: &str,
    source: &str,
) -> Result<(Value, bool, Option<String>)> {
    let now = s.now();
    // One attempt at a time per account, so two parallel attempts can't both miss the third.
    sqlx::query("SELECT id FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(account)
        .execute(&mut *tx)
        .await?;
    let attempt = uuid::Uuid::new_v4().to_string();
    sqlx::query("INSERT INTO rejected_attempts(id,account_id,post_id,category,created_at)VALUES($1,$2,$3,$4,$5)")
        .bind(&attempt)
        .bind(account)
        .bind(post_id)
        .bind(category)
        .bind(now)
        .execute(&mut *tx)
        .await?;
    let counted: Vec<String> = if immediate(category) {
        vec![attempt]
    } else {
        let open: Vec<String> = sqlx::query_scalar(
            "SELECT id FROM rejected_attempts WHERE account_id=$1 AND strike_id IS NULL AND created_at>$2 AND created_at<=$3 AND NOT (category=ANY($4)) ORDER BY created_at",
        )
        .bind(account)
        .bind(now - Duration::days(ATTEMPT_WINDOW_DAYS))
        .bind(now)
        .bind(IMMEDIATE_CATEGORIES)
        .fetch_all(&mut *tx)
        .await?;
        if open.len() < ATTEMPTS_PER_STRIKE {
            return Ok((standing(tx, s, account).await?, false, None));
        }
        open
    };
    let reason = if counted.len() > 1 {
        format!(
            "{reason} It was the {} post within {ATTEMPT_WINDOW_DAYS} days that wasn't published because it breaks the community guidelines.",
            ordinal(counted.len())
        )
    } else {
        reason.to_owned()
    };
    let (_, suspended, id) =
        add_strike(tx, s, account, post_id, category, &reason, None, source).await?;
    sqlx::query("UPDATE rejected_attempts SET strike_id=$1 WHERE id=ANY($2)")
        .bind(&id)
        .bind(&counted)
        .execute(&mut *tx)
        .await?;
    // The standing again, now that the attempts count towards the strike.
    Ok((standing(tx, s, account).await?, suspended, id))
}

fn ordinal(n: usize) -> String {
    match n {
        1 => "first".into(),
        2 => "second".into(),
        3 => "third".into(),
        n => format!("{n}th"),
    }
}

/// Give an account a strike (a confirmed report on a post or comment of any audience —
/// `version_key` names that post version, so it can only ever get one — or repeated rejected
/// attempts via [`record_attempt`]; `source` is `report`, `message`, `attempt` or `tag`) and apply its
/// consequence: the second active strike pauses public posting, the third suspends the account
/// pending a person's review. Returns the standing, whether it is suspended now and the strike
/// id (`None` when this version already had its strike); the caller commits and then calls
/// [`after_strike`].
#[allow(clippy::too_many_arguments)]
pub async fn add_strike(
    tx: &mut PgConnection,
    s: &AppState,
    account: &str,
    post_id: Option<&str>,
    category: &str,
    reason: &str,
    version_key: Option<&str>,
    source: &str,
) -> Result<(Value, bool, Option<String>)> {
    let now = s.now();
    let m = &s.settings.moderation;
    let id = uuid::Uuid::new_v4().to_string();
    let added = sqlx::query("INSERT INTO strikes(id,account_id,post_id,category,reason,created_at,expires_at,version_key,source)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9) ON CONFLICT (version_key) WHERE version_key IS NOT NULL DO NOTHING")
        .bind(&id).bind(account).bind(post_id).bind(category).bind(reason)
        .bind(now).bind(now + Duration::days(m.strike_days)).bind(version_key).bind(source)
        .execute(&mut *tx).await?
        .rows_affected() > 0;
    if !added {
        return Ok((standing(tx, s, account).await?, false, None));
    }
    let active: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM strikes WHERE account_id=$1 AND revoked_at IS NULL AND expires_at>$2",
    )
    .bind(account)
    .bind(now)
    .fetch_one(&mut *tx)
    .await?;
    let mut suspended = false;
    if freezes(category, source) {
        suspended = freeze(tx, s, account, &id, category).await?;
    } else if active == 2 {
        sqlx::query("INSERT INTO account_restrictions(account_id,public_posts_until,updated_at)VALUES($1,$2,$3) ON CONFLICT(account_id) DO UPDATE SET public_posts_until=greatest(account_restrictions.public_posts_until,excluded.public_posts_until),updated_at=excluded.updated_at")
            .bind(account).bind(now + Duration::days(m.public_block_days)).bind(now)
            .execute(&mut *tx).await?;
    } else if active >= 3 {
        suspended = true;
        // Automatic, and it stays until a person has reviewed it (review_required).
        sqlx::query("INSERT INTO account_restrictions(account_id,suspended_until,updated_at,review_required)VALUES($1,$2,$3,true) ON CONFLICT(account_id) DO UPDATE SET suspended_until=greatest(account_restrictions.suspended_until,excluded.suspended_until),updated_at=excluded.updated_at,review_required=true,reviewed_at=NULL")
            .bind(account).bind(now + Duration::days(m.suspension_days)).bind(now)
            .execute(&mut *tx).await?;
    }
    Ok((standing(tx, s, account).await?, suspended, Some(id)))
}

/// Freeze the account for a verified threat until a person lifts it, and tie the strike to the
/// freeze. A further threat joins the open freeze. Returns whether this call froze it.
async fn freeze(
    tx: &mut PgConnection,
    s: &AppState,
    account: &str,
    strike: &str,
    category: &str,
) -> Result<bool> {
    let now = s.now();
    let new = sqlx::query("INSERT INTO account_freezes(id,account_id,category,created_at)VALUES($1,$2,$3,$4) ON CONFLICT (account_id) WHERE lifted_at IS NULL DO NOTHING")
        .bind(uuid::Uuid::new_v4().to_string())
        .bind(account)
        .bind(category)
        .bind(now)
        .execute(&mut *tx)
        .await?
        .rows_affected()
        > 0;
    sqlx::query("UPDATE strikes SET freeze_id=(SELECT id FROM account_freezes WHERE account_id=$1 AND lifted_at IS NULL) WHERE id=$2")
        .bind(account)
        .bind(strike)
        .execute(&mut *tx)
        .await?;
    sqlx::query("INSERT INTO account_restrictions(account_id,suspended_until,updated_at,review_required)VALUES($1,$2,$3,true) ON CONFLICT(account_id) DO UPDATE SET suspended_until=greatest(account_restrictions.suspended_until,excluded.suspended_until),updated_at=excluded.updated_at,review_required=true,reviewed_at=NULL")
        .bind(account)
        .bind(now + Duration::days(s.settings.moderation.suspension_days))
        .bind(now)
        .execute(&mut *tx)
        .await?;
    Ok(new)
}

/// After the strike's transaction committed: tell the admin about a suspension.
pub async fn after_strike(s: &AppState, account: &str, standing: &Value, suspended: bool) {
    if suspended {
        if let Err(e) = notify_admin(s, account, standing).await {
            eprintln!("admin notification failed: {}", e.detail);
        }
    }
}

/// Email the admin about a suspension: account, strike history and the review commands.
/// Operator email: stays English (not in the message catalog).
pub async fn notify_admin(s: &AppState, account: &str, standing: &Value) -> Result<()> {
    let Some(to) = s.settings.moderation.admin_email.clone() else {
        if s.settings.development {
            return Ok(());
        }
        return Err(ApiError::new(503, "admin_email_not_configured"));
    };
    let username: Option<String> = sqlx::query_scalar("SELECT username FROM accounts WHERE id=$1")
        .bind(account)
        .fetch_optional(&s.pool)
        .await?
        .flatten();
    if let Some(freeze) = standing["freeze"]["id"].as_str() {
        return crate::email::to_admin(
            s,
            &to,
            freeze_text(&s.settings.product_name, account, freeze),
            json!({"kind":"freeze","account":account,"freeze":freeze}),
        )
        .await;
    }
    crate::email::to_admin(
        s,
        &to,
        suspension_text(
            &s.settings.product_name,
            s.settings.moderation.strike_days,
            account,
            username.as_deref().unwrap_or("?"),
            standing,
        ),
        json!({"kind":"suspension","account":account}),
    )
    .await
}

/// The admin's email about a freeze: ids and the review commands only, never content or a name.
pub(crate) fn freeze_text(product: &str, account: &str, freeze: &str) -> (String, String) {
    (
        format!("{product}: account frozen for a threat, review needed"),
        format!(
            "An account was frozen automatically because of a verified threat. It stays frozen until a person lifts it.\n\nAccount: {account}\nFreeze: {freeze}\n\nNo content is attached. Review on the server:\n  socialhub-server moderation account {account}\n  socialhub-server moderation queue\n  socialhub-server moderation lift {account} --reason \"…\"   # a mistake: lifts the freeze and removes its strike\n"
        ),
    )
}

pub(crate) fn suspension_text(
    product: &str,
    strike_days: i64,
    account: &str,
    username: &str,
    standing: &Value,
) -> (String, String) {
    let mut history = String::new();
    for st in standing["strikes"].as_array().into_iter().flatten() {
        history.push_str(&format!(
            "- {} {}: {} (strike {}, counts until {})\n",
            st["created_at"].as_str().unwrap_or(""),
            st["category"].as_str().unwrap_or(""),
            st["reason"].as_str().unwrap_or(""),
            st["id"].as_str().unwrap_or(""),
            st["expires_at"].as_str().unwrap_or(""),
        ));
    }
    (
        format!("{product}: account suspended for review"),
        format!(
        "An account reached three strikes within {} days and is suspended until {}.\n\nAccount: {} (@{})\n\nStrikes:\n{}\nReview on the server:\n  socialhub-server moderation account {}\n  socialhub-server moderation strike-remove <strike id> --reason \"…\"\n  socialhub-server moderation lift {} --reason \"…\"\n  socialhub-server moderation extend {} --days <n> --reason \"…\"\n",
        strike_days,
        standing["suspended_until"].as_str().unwrap_or("?"),
        account,
        username,
        history,
        account,
        account,
        account,
    ),
    )
}

/// Record what the author of a hidden (reported) post or comment is told: the category, the
/// generic reason and the strike. No content and nothing about who reported it. The caller
/// commits, then calls [`notify_author`].
#[allow(clippy::too_many_arguments)]
pub async fn create_notice(
    tx: &mut PgConnection,
    s: &AppState,
    account: &str,
    post_id: &str,
    root_id: Option<&str>,
    strike_id: Option<&str>,
    category: &str,
    reason: &str,
) -> Result<String> {
    let id = uuid::Uuid::new_v4().to_string();
    let frozen: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM strikes t JOIN account_freezes f ON f.id=t.freeze_id AND f.lifted_at IS NULL WHERE t.id=$1)",
    )
    .bind(strike_id)
    .fetch_one(&mut *tx)
    .await?;
    let from_message: bool =
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM strikes WHERE id=$1 AND source='message')")
            .bind(strike_id)
            .fetch_one(&mut *tx)
            .await?;
    let kind = if frozen {
        "account_frozen"
    } else if from_message {
        "message_strike"
    } else if root_id.is_some_and(|r| r != post_id) {
        "comment_hidden"
    } else {
        "post_hidden"
    };
    sqlx::query("INSERT INTO moderation_notices(id,account_id,kind,post_id,root_id,strike_id,category,reason,created_at)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9)")
        .bind(&id)
        .bind(account)
        .bind(kind)
        .bind(post_id)
        .bind(root_id.filter(|r| *r != post_id))
        .bind(strike_id)
        .bind(category)
        .bind(reason)
        .bind(s.now())
        .execute(&mut *tx)
        .await?;
    Ok(id)
}

/// The email about a hidden post or comment: no content of the post, never who reported it; the
/// category, the link to the hidden post and what the strike means next (`next`, already in
/// `lang`).
#[allow(clippy::too_many_arguments)]
pub fn notice_email(
    lang: &str,
    s: &crate::state::Settings,
    notice: &str,
    kind: &str,
    post_id: &str,
    category: &str,
    next: &str,
) -> crate::email::Email {
    let name = match kind {
        "account_frozen" => "accountFrozen",
        "comment_hidden" => "hiddenComment",
        "message_strike" => "messageStrike",
        _ => "hiddenPost",
    };
    let category = category_label(lang, category);
    let args = [
        ("product", s.product_name.as_str()),
        ("category", category.as_str()),
    ];
    crate::email::Email::named(lang, name, &args)
        .text(next.to_owned())
        .button(
            crate::i18n::t(lang, &format!("email.{name}Button"), &[]),
            format!(
                "{}{}",
                s.web_url().trim_end_matches('/'),
                notice_link(notice, kind, post_id)
            ),
        )
        .small(crate::i18n::t(
            lang,
            if kind == "account_frozen" {
                "email.accountFrozenReview"
            } else {
                "email.hiddenAppeal"
            },
            &[],
        ))
}

/// After the strike for a hidden post committed: email the author (if the account has an
/// email), send a web push to each browser that subscribed, and leave the in-app notice (it is
/// in `GET /me/moderation` until seen). Delivery problems are logged; the notice stays.
pub async fn notify_author(s: &AppState, notice: &str) {
    if let Err(e) = deliver_notice(s, notice).await {
        eprintln!("moderation notice {notice}: {e:#}");
    }
}

async fn deliver_notice(s: &AppState, notice: &str) -> anyhow::Result<()> {
    let row: Option<StrikeRow> = sqlx::query_as(
        "SELECT n.account_id,n.kind,n.post_id,n.category,a.email,a.language FROM moderation_notices n JOIN accounts a ON a.id=n.account_id WHERE n.id=$1",
    )
    .bind(notice)
    .fetch_optional(&s.pool)
    .await?;
    let Some((account, kind, post_id, category, email, language)) = row else {
        return Ok(());
    };
    let standing = {
        let mut c = s.pool.acquire().await?;
        standing(&mut c, s, &account)
            .await
            .map_err(|e| anyhow::anyhow!(e.detail))?
    };
    if let Some(email) = email {
        let message = notice_email(
            crate::i18n::normalize(language.as_deref().unwrap_or("")),
            &s.settings,
            notice,
            &kind,
            &post_id,
            &category,
            standing["next_step"].as_str().unwrap_or(""),
        );
        crate::email::deliver(
            s,
            &email,
            &message,
            &format!("moderation-{notice}"),
            json!({"kind":"moderation_notice","notice":notice}),
        )
        .await
        .map_err(|e| anyhow::anyhow!(e.detail))?;
        sqlx::query("UPDATE moderation_notices SET emailed_at=$2 WHERE id=$1")
            .bind(notice)
            .bind(s.now())
            .execute(&s.pool)
            .await?;
    }
    let subs: Vec<(String, String, String, String)> = sqlx::query_as(
        "SELECT id,endpoint,p256dh,auth FROM push_subscriptions WHERE account_id=$1",
    )
    .bind(&account)
    .fetch_all(&s.pool)
    .await?;
    if subs.is_empty() {
        return Ok(());
    }
    let vapid = crate::reminders::vapid(s)
        .await
        .map_err(|e| anyhow::anyhow!(e.detail))?;
    let client = crate::http::builder()
        .timeout(std::time::Duration::from_secs(10))
        .redirect(reqwest::redirect::Policy::none())
        .build()?;
    // Ids only (the browser words it): never content, the category or who reported it.
    let body = json!({"v":1,"moderation":{"notice":notice,"post":post_id,"kind":kind}});
    let mut sent = false;
    for (id, endpoint, p256dh, auth) in subs {
        match crate::reminders::send_with(
            s,
            &client,
            &vapid,
            (&endpoint, &p256dh, &auth),
            &body,
            s.now(),
            7 * 86400,
            "normal",
        )
        .await
        {
            Ok(true) => sent = true,
            Ok(false) => {
                sqlx::query("DELETE FROM push_subscriptions WHERE id=$1")
                    .bind(&id)
                    .execute(&s.pool)
                    .await?;
            }
            Err(e) => eprintln!("moderation notice push failed: {e:#}"),
        }
    }
    if sent {
        sqlx::query("UPDATE moderation_notices SET pushed_at=$2 WHERE id=$1")
            .bind(notice)
            .bind(s.now())
            .execute(&s.pool)
            .await?;
    }
    Ok(())
}

/// Maintenance: delete rejected-post records past retention whose strike and the author's
/// suspension have ended. Their media then expire with the other unreferenced uploads.
pub async fn expire_rejected(s: &AppState, tx: &mut PgConnection) -> Result<u64> {
    let now = s.now();
    let cutoff = now - Duration::days(s.settings.moderation.rejected_retention_days);
    Ok(sqlx::query(&format!(
        "DELETE FROM rejected_posts r WHERE r.rejected_at<$1
           AND NOT EXISTS (SELECT 1 FROM strikes t WHERE t.post_id=r.id AND t.revoked_at IS NULL AND t.expires_at>$2)
           AND NOT EXISTS (SELECT 1 FROM account_restrictions x WHERE x.account_id=r.account_id AND x.suspended_until>$2)
           AND r.account_id NOT IN ({})",
        crate::legal::HELD
    ))
    .bind(cutoff)
    .bind(now)
    .execute(tx)
    .await?
    .rows_affected())
}

// ---- admin CLI ---------------------------------------------------------------------------

/// Resolve an account id or username.
pub async fn resolve(s: &AppState, who: &str) -> anyhow::Result<String> {
    let id: Option<String> =
        sqlx::query_scalar("SELECT id FROM accounts WHERE id=$1 OR lower(username)=lower($1)")
            .bind(who.trim_start_matches('@'))
            .fetch_optional(&s.pool)
            .await?;
    id.ok_or_else(|| anyhow::anyhow!("no account {who}"))
}

/// Suspended accounts (and accounts with public posting paused), newest first.
pub async fn restricted(s: &AppState) -> anyhow::Result<Vec<Value>> {
    let now = s.now();
    Ok(sqlx::query_scalar("SELECT json_build_object('account',a.id,'username',a.username,'suspended_until',r.suspended_until,'public_posts_until',r.public_posts_until,'review_required',r.review_required,'active_strikes',(SELECT count(*) FROM strikes t WHERE t.account_id=a.id AND t.revoked_at IS NULL AND t.expires_at>$1)) FROM account_restrictions r JOIN accounts a ON a.id=r.account_id WHERE r.suspended_until>$1 OR r.public_posts_until>$1 OR r.review_required ORDER BY r.review_required DESC, r.updated_at DESC")
        .bind(now)
        .fetch_all(&s.pool)
        .await?)
}

/// An account's standing, all its strikes (also expired and removed ones) and its rejected
/// posts with text, media references, category, the model's reason and score, and times.
pub async fn account(s: &AppState, who: &str) -> anyhow::Result<Value> {
    let id = resolve(s, who).await?;
    let mut c = s.pool.acquire().await?;
    let standing = standing(&mut c, s, &id)
        .await
        .map_err(|e| anyhow::anyhow!(e.detail))?;
    let strikes: Vec<Value> = sqlx::query_scalar("SELECT json_build_object('id',id,'post_id',post_id,'category',category,'reason',reason,'created_at',created_at,'expires_at',expires_at,'revoked_at',revoked_at,'revoked_note',revoked_note) FROM strikes WHERE account_id=$1 ORDER BY created_at")
        .bind(&id)
        .fetch_all(&mut *c)
        .await?;
    let rejected: Vec<Value> = sqlx::query_scalar("SELECT json_build_object('id',id,'text',payload->>'text','media',coalesce(payload->'media','[]'::jsonb),'object_refs',object_refs,'category',category,'reason',verdict->>'reason','score',verdict->'violation','provider',verdict->>'provider','created_at',created_at,'rejected_at',rejected_at) FROM rejected_posts WHERE account_id=$1 ORDER BY rejected_at")
        .bind(&id)
        .fetch_all(&mut *c)
        .await?;
    // Media manifests carry keys: show only what a reviewer needs to identify them here.
    let rejected: Vec<Value> = rejected
        .into_iter()
        .map(|mut r| {
            r["media"] = json!(r["media"]
                .as_array()
                .into_iter()
                .flatten()
                .map(|m| json!({"object_id":m["object_id"],"mime":m["mime"],"size":m["size"]}))
                .collect::<Vec<_>>());
            r
        })
        .collect();
    let rejected_tags: Vec<Value> = sqlx::query_scalar("SELECT json_build_object('id',id,'tag',tag,'category',category,'created_at',created_at) FROM interest_checks WHERE account_id=$1 AND tag IS NOT NULL ORDER BY created_at")
        .bind(&id)
        .fetch_all(&mut *c)
        .await?;
    Ok(
        json!({"account":id,"standing":standing,"strikes":strikes,"rejected_posts":rejected,"rejected_interest_tags":rejected_tags}),
    )
}

/// Decrypt a rejected post's media into `dir` for review (the files hold the post's content;
/// delete them after reviewing).
pub async fn export_media(
    s: &AppState,
    rejected_id: &str,
    dir: &str,
) -> anyhow::Result<Vec<String>> {
    let payload: Value = sqlx::query_scalar("SELECT payload FROM rejected_posts WHERE id=$1")
        .bind(rejected_id)
        .fetch_optional(&s.pool)
        .await?
        .ok_or_else(|| anyhow::anyhow!("no rejected post {rejected_id}"))?;
    std::fs::create_dir_all(dir)?;
    let mut out = vec![];
    for (i, m) in payload["media"]
        .as_array()
        .into_iter()
        .flatten()
        .enumerate()
    {
        let bytes = crate::media::decrypt_disclosed(s, m, 2 * 1024 * 1024 * 1024)
            .await
            .map_err(|e| anyhow::anyhow!(e.detail))?;
        let ext = m["mime"]
            .as_str()
            .and_then(|t| t.split('/').nth(1))
            .unwrap_or("bin");
        let path = std::path::Path::new(dir).join(format!("{rejected_id}-{i}.{ext}"));
        std::fs::write(&path, bytes)?;
        out.push(path.display().to_string());
    }
    Ok(out)
}

/// Remove a strike (a false positive). Restrictions it caused are recomputed.
pub async fn remove_strike(s: &AppState, strike: &str, note: &str) -> anyhow::Result<Value> {
    let account: Option<String> = sqlx::query_scalar(
        "UPDATE strikes SET revoked_at=$2,revoked_note=$3 WHERE id=$1 AND revoked_at IS NULL RETURNING account_id",
    )
    .bind(strike)
    .bind(s.now())
    .bind(note)
    .fetch_optional(&s.pool)
    .await?;
    let account = account.ok_or_else(|| anyhow::anyhow!("no active strike {strike}"))?;
    recompute_restrictions(s, &account).await?;
    let mut c = s.pool.acquire().await?;
    standing(&mut c, s, &account)
        .await
        .map_err(|e| anyhow::anyhow!(e.detail))
}

/// After strikes were removed: lift the restrictions fewer strikes no longer cause.
async fn recompute_restrictions(s: &AppState, account: &str) -> anyhow::Result<()> {
    let now = s.now();
    // A freeze ends when all of its strikes were removed.
    sqlx::query("UPDATE account_freezes f SET lifted_at=$2 WHERE f.account_id=$1 AND f.lifted_at IS NULL
                   AND EXISTS(SELECT 1 FROM strikes t WHERE t.freeze_id=f.id)
                   AND NOT EXISTS(SELECT 1 FROM strikes t WHERE t.freeze_id=f.id AND t.revoked_at IS NULL)")
        .bind(account)
        .bind(now)
        .execute(&s.pool)
        .await?;
    let active: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM strikes WHERE account_id=$1 AND revoked_at IS NULL AND expires_at>$2",
    )
    .bind(account)
    .bind(now)
    .fetch_one(&s.pool)
    .await?;
    // Fewer strikes than the threshold: lift what no longer applies. A freeze, a known-CSAM
    // suspension and a removal order do not come from the number of strikes and stay.
    if active < 3 {
        sqlx::query("UPDATE account_restrictions SET suspended_until=NULL,review_required=false,reviewed_at=$2,updated_at=$2 WHERE account_id=$1
                       AND note<>'csam match' AND note NOT LIKE 'removal order%'
                       AND NOT EXISTS(SELECT 1 FROM account_freezes f WHERE f.account_id=$1 AND f.lifted_at IS NULL)")
            .bind(account).bind(now).execute(&s.pool).await?;
    }
    if active < 2 {
        sqlx::query("UPDATE account_restrictions SET public_posts_until=NULL,updated_at=$2 WHERE account_id=$1")
            .bind(account).bind(now).execute(&s.pool).await?;
    }
    Ok(())
}

/// The note on strikes the re-evaluation revokes.
pub const REEVALUATED_NOTE: &str = "re-evaluated under the attempt rule, 30 Nov 2026";

/// strike id, account, username, category, created, attempt id, attempts counted
type AttemptStrikeRow = (
    String,
    String,
    Option<String>,
    String,
    DateTime<Utc>,
    Option<String>,
    i64,
);

/// `socialhub-server moderation reevaluate-attempt-strikes [--dry-run]`: re-apply the attempt
/// rule (owner decision 30 Nov 2026) to active strikes that came from rejected attempts under
/// the old rule (one strike per rejected public post, comment, edit or interest tag). Per
/// account, in time order, exactly like [`record_attempt`]: a threat keeps its strike; three
/// not yet counted attempts within 7 days keep one strike (the third's) and count towards it;
/// every other such strike is revoked ([`REEVALUATED_NOTE`]) and its attempt stays countable
/// for new attempts within 7 days. Strikes made under the new rule and report strikes are left
/// alone. Restrictions are recomputed. Returns one entry per strike looked at (`action`: `revoke`
/// or `keep`) with the username, category and date; `dry_run` changes nothing.
pub async fn reevaluate_attempt_strikes(s: &AppState, dry_run: bool) -> anyhow::Result<Vec<Value>> {
    let now = s.now();
    let rows: Vec<AttemptStrikeRow> = sqlx::query_as(
        "SELECT t.id,t.account_id,a.username,t.category,t.created_at,(SELECT r.id FROM rejected_attempts r WHERE r.strike_id=t.id ORDER BY r.created_at LIMIT 1),(SELECT count(*) FROM rejected_attempts r WHERE r.strike_id=t.id)
         FROM strikes t JOIN accounts a ON a.id=t.account_id
         WHERE t.revoked_at IS NULL AND t.expires_at>$1 AND coalesce(t.source,'attempt') IN ('attempt','tag')
         ORDER BY t.account_id,t.created_at,t.id",
    )
    .bind(now)
    .fetch_all(&s.pool)
    .await?;
    let window = Duration::days(ATTEMPT_WINDOW_DAYS);
    let mut out = vec![];
    // (strike id, attempt id, account, created) of the account's attempts not counted yet.
    let mut open: Vec<(String, Option<String>, DateTime<Utc>)> = vec![];
    let mut account = String::new();
    let mut changed_accounts = std::collections::BTreeSet::new();
    for (id, owner, username, category, at, attempt, counted) in rows {
        if owner != account {
            account = owner.clone();
            open.clear();
        }
        let entry = |action: &str, why: &str| json!({"action":action,"strike":id,"account":owner,"username":username,"category":category,"created_at":at.to_rfc3339(),"why":why});
        // A threat counts at once; a strike made under the new rule already counts its attempts.
        if immediate(&category) || counted >= ATTEMPTS_PER_STRIKE as i64 {
            continue;
        }
        open.retain(|(_, _, t)| *t > at - window);
        open.push((id.clone(), attempt.clone(), at));
        if open.len() >= ATTEMPTS_PER_STRIKE {
            // The third attempt within 7 days keeps its strike; the two before it count towards
            // it and lose their own.
            let group: Vec<_> = std::mem::take(&mut open);
            out.push(entry(
                "keep",
                "3 rejected attempts within 7 days: one strike",
            ));
            if !dry_run {
                let mut tx = s.pool.begin().await?;
                for (strike, attempt, created) in &group {
                    let attempt = match attempt {
                        Some(a) => a.clone(),
                        None => {
                            backfill_attempt(&mut tx, &owner, strike, &category, *created).await?
                        }
                    };
                    sqlx::query("UPDATE rejected_attempts SET strike_id=$1 WHERE id=$2")
                        .bind(&id)
                        .bind(&attempt)
                        .execute(&mut *tx)
                        .await?;
                    if *strike != id {
                        revoke(&mut tx, strike, now).await?;
                    }
                }
                tx.commit().await?;
                changed_accounts.insert(owner.clone());
            }
            // The two earlier ones were reported as revoked when they were seen; make the
            // report say what happened to them.
            let earlier: Vec<String> = group
                .iter()
                .filter(|(strike, _, _)| *strike != id)
                .map(|(strike, _, _)| strike.clone())
                .collect();
            for e in out.iter_mut() {
                if e["action"] == "revoke" && earlier.iter().any(|x| e["strike"] == x.as_str()) {
                    e["why"] = json!("counts towards a later strike (3 attempts within 7 days)");
                }
            }
            continue;
        }
        out.push(entry(
            "revoke",
            "a single rejected attempt no longer gives a strike",
        ));
        if !dry_run {
            let mut tx = s.pool.begin().await?;
            match &attempt {
                // Not counted any more: it counts again for new attempts within 7 days.
                Some(a) => {
                    sqlx::query("UPDATE rejected_attempts SET strike_id=NULL WHERE id=$1")
                        .bind(a)
                        .execute(&mut *tx)
                        .await?;
                }
                None => {
                    let a = backfill_attempt(&mut tx, &owner, &id, &category, at).await?;
                    sqlx::query("UPDATE rejected_attempts SET strike_id=NULL WHERE id=$1")
                        .bind(&a)
                        .execute(&mut *tx)
                        .await?;
                }
            }
            revoke(&mut tx, &id, now).await?;
            tx.commit().await?;
            changed_accounts.insert(owner.clone());
        }
    }
    for account in changed_accounts {
        recompute_restrictions(s, &account).await?;
    }
    Ok(out)
}

/// The re-evaluation as text, one line per strike and a summary:
/// `revoke  @alice  sexual  2026-11-28  strike <id>  (a single rejected attempt …)`.
pub fn reevaluation_report(changes: &[Value], dry_run: bool) -> String {
    let mut out = String::new();
    for c in changes {
        let date = c["created_at"]
            .as_str()
            .unwrap_or("")
            .get(..10)
            .unwrap_or("");
        out.push_str(&format!(
            "{:<7} @{:<20} {:<15} {}  strike {}  ({})\n",
            c["action"].as_str().unwrap_or(""),
            c["username"].as_str().unwrap_or("?"),
            c["category"].as_str().unwrap_or(""),
            date,
            c["strike"].as_str().unwrap_or(""),
            c["why"].as_str().unwrap_or(""),
        ));
    }
    let revoked = changes.iter().filter(|c| c["action"] == "revoke").count();
    let kept = changes.len() - revoked;
    let accounts: std::collections::BTreeSet<_> =
        changes.iter().map(|c| c["account"].to_string()).collect();
    out.push_str(&format!(
        "{revoked} revoked, {kept} kept, {} accounts{}\n",
        accounts.len(),
        if dry_run {
            " (dry run: nothing changed)"
        } else {
            ""
        }
    ));
    out
}

async fn revoke(tx: &mut PgConnection, strike: &str, now: DateTime<Utc>) -> anyhow::Result<()> {
    sqlx::query(
        "UPDATE strikes SET revoked_at=$2,revoked_note=$3 WHERE id=$1 AND revoked_at IS NULL",
    )
    .bind(strike)
    .bind(now)
    .bind(REEVALUATED_NOTE)
    .execute(&mut *tx)
    .await?;
    Ok(())
}

/// An old strike without its attempt row (made before attempts were recorded).
async fn backfill_attempt(
    tx: &mut PgConnection,
    account: &str,
    strike: &str,
    category: &str,
    at: DateTime<Utc>,
) -> anyhow::Result<String> {
    let id = uuid::Uuid::new_v4().to_string();
    sqlx::query("INSERT INTO rejected_attempts(id,account_id,post_id,category,created_at,strike_id)SELECT $1,$2,post_id,$3,$4,$5 FROM strikes WHERE id=$5")
        .bind(&id)
        .bind(account)
        .bind(category)
        .bind(at)
        .bind(strike)
        .execute(&mut *tx)
        .await?;
    Ok(id)
}

/// End the account's open freeze and remove its strikes. Returns whether there was one.
async fn lift_freeze(s: &AppState, account: &str, note: &str) -> anyhow::Result<bool> {
    let now = s.now();
    let mut tx = s.pool.begin().await?;
    let freeze: Option<String> = sqlx::query_scalar(
        "UPDATE account_freezes SET lifted_at=$2 WHERE account_id=$1 AND lifted_at IS NULL RETURNING id",
    )
    .bind(account)
    .bind(now)
    .fetch_optional(&mut *tx)
    .await?;
    let Some(freeze) = freeze else {
        return Ok(false);
    };
    sqlx::query("UPDATE strikes SET revoked_at=$2,revoked_note=$3 WHERE freeze_id=$1 AND revoked_at IS NULL")
        .bind(&freeze)
        .bind(now)
        .bind(note)
        .execute(&mut *tx)
        .await?;
    // A request still waiting was answered by lifting.
    sqlx::query("UPDATE appeals SET status='upheld',decision=$2,decided_at=$3 WHERE freeze_id=$1 AND status='open'")
        .bind(&freeze)
        .bind(json!({"action":"allow","note":note,"by":"person"}))
        .bind(now)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(true)
}

/// A person found the freeze wrong (an upheld review request): lift it with its strikes. Other
/// strikes still count.
pub async fn uphold_freeze(s: &AppState, account: &str, note: &str) -> anyhow::Result<Value> {
    if lift_freeze(s, account, note).await? {
        recompute_restrictions(s, account).await?;
    }
    let mut c = s.pool.acquire().await?;
    standing(&mut c, s, account)
        .await
        .map_err(|e| anyhow::anyhow!(e.detail))
}

/// Lift a suspension or freeze (and a public-posting pause) now. A freeze's strikes go with it.
pub async fn lift(s: &AppState, who: &str, note: &str) -> anyhow::Result<Value> {
    let id = resolve(s, who).await?;
    lift_freeze(s, &id, note).await?;
    sqlx::query("UPDATE account_restrictions SET suspended_until=NULL,public_posts_until=NULL,review_required=false,reviewed_at=$3,note=$2,updated_at=$3 WHERE account_id=$1")
        .bind(&id).bind(note).bind(s.now()).execute(&s.pool).await?;
    let mut c = s.pool.acquire().await?;
    standing(&mut c, s, &id)
        .await
        .map_err(|e| anyhow::anyhow!(e.detail))
}

/// Suspend now, or extend a suspension, by `days` from the later of now and its current end.
pub async fn extend(s: &AppState, who: &str, days: i64, note: &str) -> anyhow::Result<Value> {
    anyhow::ensure!(days > 0, "days must be positive");
    let id = resolve(s, who).await?;
    let now = s.now();
    sqlx::query("INSERT INTO account_restrictions(account_id,suspended_until,note,updated_at)VALUES($1,$2+make_interval(days=>$3),$4,$2) ON CONFLICT(account_id) DO UPDATE SET suspended_until=greatest(coalesce(account_restrictions.suspended_until,$2),$2)+make_interval(days=>$3),note=$4,updated_at=$2,review_required=false,reviewed_at=$2")
        .bind(&id).bind(now).bind(days as i32).bind(note).execute(&s.pool).await?;
    let mut c = s.pool.acquire().await?;
    standing(&mut c, s, &id)
        .await
        .map_err(|e| anyhow::anyhow!(e.detail))
}
