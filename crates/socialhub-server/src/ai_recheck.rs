//! The "check later" queue for AI-generated detection (docs/specs/trust-moderation.md "When
//! Sightengine is down").
//!
//! When Sightengine is down, out of quota or slow, nobody waits for it: posts and pictures are
//! accepted with the synchronous checks (Jev for the guidelines and nudity, the CSAM hash lookups,
//! which never depend on Sightengine). Only the AI-generated detection of media the server can
//! read again later is queued here: public post media (the server holds their keys) and public
//! profile pictures and backgrounds (stored in plaintext). Private pictures, private backgrounds
//! and group photos are encrypted after the check, so they are decided up front by Jev's reading
//! of the photo (a private picture that looks AI-generated is refused, as before).
//!
//! Nudity is rechecked here too (owner, 6 Dec 2026): a post whose pictures neither Sightengine nor
//! Jev could read for nudity is held (never published as "not explicit") and queued as
//! `post_nudity`; once Sightengine answers, a clean post is published and an explicit one is
//! rejected like a check up front (moderation_flow::recheck_nudity).
//!
//! The worker drains the queue with back-off once Sightengine answers again and then applies the
//! same rules as a check up front: an AI-generated item gets the AI label (the post's `labels`,
//! read by the feed icon and the full-screen marker; a picture's `ai`). An item whose post was
//! edited or deleted, or whose picture was replaced, is dropped as stale. The queue keeps no
//! content, only ids and fingerprints, and forgets finished entries after [`KEEP_DAYS`].
use crate::{ai_detect, error::Result, moderation::Image, provider_health, state::AppState};
use serde_json::{json, Value};

/// Items checked per worker run.
pub const BATCH: i64 = 20;
/// A pending item that could not be checked for this long is given up (left unlabelled).
pub const EXPIRE_DAYS: i64 = 30;
/// Finished entries are forgotten after this long.
pub const KEEP_DAYS: i64 = 7;

/// Seconds until the next try after `attempts` failed ones: 1, 2, 4 … minutes, at most an hour.
pub fn backoff(attempts: i32) -> i64 {
    (60_i64 << (attempts - 1).clamp(0, 6)).min(3600)
}

/// Queue the AI check of one post media item (`fingerprint`: `moderation_flow::ai_fingerprint`).
pub async fn enqueue_post(
    s: &AppState,
    post: &str,
    index: usize,
    fingerprint: &str,
    problem: &str,
) -> Result<()> {
    enqueue(s, "post", post, &index.to_string(), fingerprint, problem).await
}

/// Queue the nudity recheck of a post held because neither Sightengine nor Jev could read its
/// pictures (`fingerprint`: `moderation_flow::media_fingerprint`).
pub async fn enqueue_nudity(
    s: &AppState,
    post: &str,
    fingerprint: &str,
    problem: &str,
) -> Result<()> {
    enqueue(s, "post_nudity", post, "nudity", fingerprint, problem).await
}

/// Queue the AI check of a public profile picture or background (`check_id` of its check).
pub async fn enqueue_picture(
    s: &AppState,
    account: &str,
    kind: &str,
    check_id: &str,
    problem: &str,
) -> Result<()> {
    enqueue(s, "profile_image", account, kind, check_id, problem).await
}

async fn enqueue(
    s: &AppState,
    kind: &str,
    target: &str,
    item: &str,
    fingerprint: &str,
    problem: &str,
) -> Result<()> {
    sqlx::query(
        "INSERT INTO ai_recheck_queue(kind,target_id,item,fingerprint,problem,next_attempt_at)VALUES($1,$2,$3,$4,$5,now()+interval '1 minute')
         ON CONFLICT(kind,target_id,item,fingerprint) DO UPDATE SET status='pending',problem=excluded.problem,done_at=NULL
           WHERE ai_recheck_queue.status<>'done'",
    )
    .bind(kind)
    .bind(target)
    .bind(item)
    .bind(fingerprint)
    .bind(problem)
    .execute(&s.pool)
    .await?;
    eprintln!("ai recheck: queued a {kind} item ({problem})");
    Ok(())
}

enum Outcome {
    /// Checked: AI-generated or not.
    Done(bool),
    /// Nothing to check any more (edited, replaced, deleted, already labelled, unreadable).
    Stale,
    /// Not yet (a picture checked but not saved yet): try again later without counting.
    Later,
}

/// One worker run: check due items while Sightengine answers, give up very old ones, and send
/// the recovery email once the queue an outage left behind is worked off.
pub async fn drain(s: &AppState) -> Result<Value> {
    sqlx::query(&format!(
        "UPDATE ai_recheck_queue SET status='expired',done_at=now() WHERE status='pending' AND created_at<now()-interval '{EXPIRE_DAYS} days'"
    ))
    .execute(&s.pool)
    .await?;
    sqlx::query(&format!(
        "DELETE FROM ai_recheck_queue WHERE status<>'pending' AND done_at<now()-interval '{KEEP_DAYS} days'"
    ))
    .execute(&s.pool)
    .await?;
    let settings = &s.settings.ai_detection;
    let (mut done, mut ai, mut stale, mut failed) = (0, 0, 0, None::<String>);
    let skipped = if settings.provider == "none" {
        Some("not_configured".to_owned())
    } else {
        provider_health::paused(s, "sightengine").await
    };
    if skipped.is_none() {
        // Claim the due items (a second worker skips them), oldest first.
        let items: Vec<(i64, String, String, String, String, i32)> = sqlx::query_as(
            "UPDATE ai_recheck_queue SET next_attempt_at=now()+interval '5 minutes' WHERE id IN (
               SELECT id FROM ai_recheck_queue WHERE status='pending' AND next_attempt_at<=now()
               ORDER BY next_attempt_at, id LIMIT $1 FOR UPDATE SKIP LOCKED)
             RETURNING id,kind,target_id,item,fingerprint,attempts",
        )
        .bind(BATCH)
        .fetch_all(&s.pool)
        .await?;
        let mut items = items;
        items.sort_by_key(|i| i.0);
        let mut rest = items.into_iter();
        for (id, kind, target, item, fingerprint, attempts) in rest.by_ref() {
            let outcome = match kind.as_str() {
                "post" => recheck_post(s, &target, &item, &fingerprint).await,
                "profile_image" => recheck_picture(s, &target, &item, &fingerprint).await,
                "post_nudity" => {
                    use crate::moderation_flow::{recheck_nudity, NudityRecheck};
                    match recheck_nudity(s, &target, &fingerprint).await {
                        Ok(NudityRecheck::Clean | NudityRecheck::Explicit) => {
                            Ok(Outcome::Done(false))
                        }
                        Ok(NudityRecheck::Stale) => Ok(Outcome::Stale),
                        Ok(NudityRecheck::Later) => Ok(Outcome::Later),
                        Err(f) => Err(f),
                    }
                }
                _ => Ok(Outcome::Stale),
            };
            match outcome {
                Ok(Outcome::Done(is_ai)) => {
                    sqlx::query("UPDATE ai_recheck_queue SET status='done',ai=$2,done_at=now(),attempts=attempts+1 WHERE id=$1")
                        .bind(id)
                        .bind(is_ai)
                        .execute(&s.pool)
                        .await?;
                    done += 1;
                    ai += i32::from(is_ai);
                }
                Ok(Outcome::Stale) => {
                    sqlx::query(
                        "UPDATE ai_recheck_queue SET status='stale',done_at=now() WHERE id=$1",
                    )
                    .bind(id)
                    .execute(&s.pool)
                    .await?;
                    stale += 1;
                }
                Ok(Outcome::Later) => {
                    sqlx::query("UPDATE ai_recheck_queue SET next_attempt_at=now()+interval '1 minute' WHERE id=$1")
                        .bind(id)
                        .execute(&s.pool)
                        .await?;
                }
                Err(f) => {
                    let next = backoff(attempts + 1);
                    sqlx::query("UPDATE ai_recheck_queue SET attempts=attempts+1,problem=$2,next_attempt_at=now()+make_interval(secs=>$3::float8) WHERE id=$1")
                        .bind(id)
                        .bind(f.problem())
                        .bind(next as f64)
                        .execute(&s.pool)
                        .await?;
                    if f.asked() {
                        provider_health::failed(s, "sightengine", f.problem(), &f.detail()).await;
                    }
                    failed = Some(f.problem().to_owned());
                    break;
                }
            }
        }
        // Still down: the claimed rest waits for the next run after the pause, not 5 minutes.
        let unclaimed: Vec<i64> = rest.map(|i| i.0).collect();
        if !unclaimed.is_empty() {
            sqlx::query("UPDATE ai_recheck_queue SET next_attempt_at=now()+interval '1 minute' WHERE id=ANY($1)")
                .bind(&unclaimed)
                .execute(&s.pool)
                .await?;
        }
        if done > 0 && failed.is_none() {
            provider_health::worked(s, "sightengine").await;
        }
    }
    let recovery = maybe_send_recovery(s).await?;
    if done + stale > 0 || failed.is_some() {
        eprintln!(
            "ai recheck: {done} checked ({ai} AI-generated), {stale} stale{}",
            failed
                .as_deref()
                .map(|p| format!(", stopped: {p}"))
                .unwrap_or_default()
        );
    }
    Ok(
        json!({"checked":done,"ai":ai,"stale":stale,"failed":failed,"skipped":skipped,"recovery_mail":recovery}),
    )
}

/// Counts of the items queued since `since`.
pub async fn counts(s: &AppState, since: chrono::DateTime<chrono::Utc>) -> Result<Value> {
    let (queued, done, ai, stale, pending): (i64, i64, i64, i64, i64) = sqlx::query_as(
        "SELECT count(*), count(*) FILTER (WHERE status='done'), count(*) FILTER (WHERE status='done' AND ai),
                count(*) FILTER (WHERE status IN ('stale','expired')), count(*) FILTER (WHERE status='pending')
           FROM ai_recheck_queue WHERE created_at>=$1",
    )
    .bind(since)
    .fetch_one(&s.pool)
    .await?;
    Ok(json!({"queued":queued,"done":done,"ai":ai,"stale":stale,"pending":pending}))
}

/// Once Sightengine works again after an alerted outage: the recovery email, when nothing queued
/// is pending any more (or after an hour), exactly once.
async fn maybe_send_recovery(s: &AppState) -> Result<bool> {
    let row: Option<(chrono::DateTime<chrono::Utc>, chrono::DateTime<chrono::Utc>)> =
        sqlx::query_as(
            "SELECT recovery_due_since, since FROM provider_status WHERE provider='sightengine' AND ok AND recovery_due_since IS NOT NULL",
        )
        .fetch_optional(&s.pool)
        .await?;
    let Some((down_since, recovered_at)) = row else {
        return Ok(false);
    };
    let c = counts(s, down_since).await?;
    let waited = s.now() - recovered_at
        >= chrono::Duration::minutes(provider_health::RECOVERY_MAIL_AFTER_MINUTES);
    if c["pending"].as_i64().unwrap_or(0) > 0 && !waited {
        return Ok(false);
    }
    // Claim it (one email even with two workers).
    let claimed = sqlx::query(
        "UPDATE provider_status SET recovery_due_since=NULL WHERE provider='sightengine' AND recovery_due_since=$1",
    )
    .bind(down_since)
    .execute(&s.pool)
    .await?
    .rows_affected()
        == 1;
    if claimed {
        provider_health::send_recovery(s, "sightengine", down_since, &c).await;
    }
    Ok(claimed)
}

/// The highest AI score over the images (a photo: one; a video: poster and keyframes).
async fn ai_score(s: &AppState, images: &[Image]) -> std::result::Result<f64, ai_detect::Failure> {
    let mut best: f64 = 0.0;
    for image in images {
        let a = ai_detect::analyze_checked(&s.settings.ai_detection, image, "genai").await?;
        best = best.max(a.ai_generated);
    }
    Ok(best)
}

async fn recheck_post(
    s: &AppState,
    post: &str,
    item: &str,
    fingerprint: &str,
) -> std::result::Result<Outcome, ai_detect::Failure> {
    let db = |e: sqlx::Error| ai_detect::Failure::BadResponse(format!("database: {e}"));
    let Ok(index) = item.parse::<usize>() else {
        return Ok(Outcome::Stale);
    };
    let row: Option<(String, Value)> =
        sqlx::query_as("SELECT status,payload FROM posts WHERE id=$1")
            .bind(post)
            .fetch_optional(&s.pool)
            .await
            .map_err(db)?;
    let Some((status, payload)) = row else {
        return Ok(Outcome::Stale);
    };
    // A post waiting for its own check gets its labels there; a removed one needs none.
    if !matches!(
        status.as_str(),
        "published" | "held" | "awaiting_paid_answer"
    ) {
        return Ok(Outcome::Stale);
    }
    let manifest = &payload["media"][index];
    if !manifest.is_object() || crate::moderation_flow::ai_fingerprint(manifest) != fingerprint {
        return Ok(Outcome::Stale);
    }
    let Some(collected) = crate::moderation_flow::collect(s, &json!([manifest])).await else {
        return Ok(Outcome::Stale);
    };
    let (score, is_ai) = if !collected.declared.is_empty() {
        (1.0, true)
    } else {
        let images = collected
            .ai
            .into_iter()
            .next()
            .map(|(_, i)| i)
            .unwrap_or_default();
        let p = ai_score(s, &images).await?;
        (p, p >= s.settings.ai_detection.threshold)
    };
    // Same label as a check up front; only if the post still shows exactly this media.
    let mut tx = s.pool.begin().await.map_err(db)?;
    let row: Option<(String, Value, Option<Value>)> =
        sqlx::query_as("SELECT status,payload,labels FROM posts WHERE id=$1 FOR UPDATE")
            .bind(post)
            .fetch_optional(&mut *tx)
            .await
            .map_err(db)?;
    let Some((status, payload, labels)) = row else {
        return Ok(Outcome::Stale);
    };
    if !matches!(
        status.as_str(),
        "published" | "held" | "awaiting_paid_answer"
    ) || crate::moderation_flow::ai_fingerprint(&payload["media"][index]) != fingerprint
    {
        return Ok(Outcome::Stale);
    }
    let mut list: Vec<Value> = labels
        .and_then(|l| l.as_array().cloned())
        .unwrap_or_default();
    list.retain(|l| l["index"].as_u64() != Some(index as u64));
    list.push(json!({"index":index,"ai_generated":(score * 1000.0).round() / 1000.0,"ai":is_ai,"rechecked":true}));
    list.sort_by_key(|l| l["index"].as_u64().unwrap_or(0));
    sqlx::query("UPDATE posts SET labels=$2,moderation=jsonb_set(coalesce(moderation,'{}'::jsonb),'{ai_detection_deferred}','false'::jsonb) WHERE id=$1")
        .bind(post)
        .bind(json!(list))
        .execute(&mut *tx)
        .await
        .map_err(db)?;
    // Readers' apps refresh the post (its AI icon and full-screen marker).
    sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('post.updated',$1)")
        .bind(post)
        .execute(&mut *tx)
        .await
        .map_err(db)?;
    tx.commit().await.map_err(db)?;
    Ok(Outcome::Done(is_ai))
}

async fn recheck_picture(
    s: &AppState,
    account: &str,
    kind: &str,
    check_id: &str,
) -> std::result::Result<Outcome, ai_detect::Failure> {
    let db = |e: sqlx::Error| ai_detect::Failure::BadResponse(format!("database: {e}"));
    if !matches!(kind, "public" | crate::profile_images::BACKGROUND) {
        return Ok(Outcome::Stale);
    }
    let row: Option<(String, Vec<String>)> = sqlx::query_as(
        "SELECT check_id,objects FROM profile_images WHERE account_id=$1 AND kind=$2",
    )
    .bind(account)
    .bind(kind)
    .fetch_optional(&s.pool)
    .await
    .map_err(db)?;
    let saved = row.as_ref().is_some_and(|(id, _)| id == check_id);
    if !saved {
        // Checked but not saved yet (the upload follows the check): wait for the check's hour.
        let fresh: Option<bool> = sqlx::query_scalar(
            "SELECT created_at>now()-interval '1 hour' FROM image_checks WHERE id=$1 AND ok",
        )
        .bind(check_id)
        .fetch_optional(&s.pool)
        .await
        .map_err(db)?;
        return Ok(if fresh == Some(true) {
            Outcome::Later
        } else {
            Outcome::Stale
        });
    }
    let (_, objects) = row.expect("saved");
    // The largest stored size, as the check up front looked at.
    let Some(key) = objects.last() else {
        return Ok(Outcome::Stale);
    };
    let Ok(bytes) = s.objects.get(key).await else {
        return Ok(Outcome::Stale);
    };
    let Some(image) = crate::moderation::rendition(&bytes) else {
        return Ok(Outcome::Stale);
    };
    let p = ai_score(s, std::slice::from_ref(&image)).await?;
    let is_ai = p >= s.settings.ai_detection.threshold;
    let score = (p * 1000.0).round() / 1000.0;
    // Public pictures and backgrounds may be AI-generated: they get the label, nothing else.
    let updated = sqlx::query(
        "UPDATE profile_images SET ai=$4,ai_generated=$5 WHERE account_id=$1 AND kind=$2 AND check_id=$3",
    )
    .bind(account)
    .bind(kind)
    .bind(check_id)
    .bind(is_ai)
    .bind(score)
    .execute(&s.pool)
    .await
    .map_err(db)?
    .rows_affected();
    if updated == 0 {
        return Ok(Outcome::Stale);
    }
    sqlx::query(
        "UPDATE image_checks SET result=result||jsonb_build_object('ai',$2::bool,'ai_generated',$3::float8,'ai_by','sightengine','ai_rechecked',true) WHERE id=$1",
    )
    .bind(check_id)
    .bind(is_ai)
    .bind(score)
    .execute(&s.pool)
    .await
    .map_err(db)?;
    Ok(Outcome::Done(is_ai))
}

#[cfg(test)]
mod tests {
    use super::backoff;

    #[test]
    fn backoff_doubles_up_to_an_hour() {
        assert_eq!(backoff(1), 60);
        assert_eq!(backoff(2), 120);
        assert_eq!(backoff(4), 480);
        assert_eq!(backoff(7), 3600);
        assert_eq!(backoff(30), 3600);
    }
}
