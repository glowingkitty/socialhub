//! A private photo revision gets one question per eligible QR connection. Clients see their own
//! outstanding question and the subject's status, never the roster or a breakdown of answers.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits::{self, Subject, Window},
    security::{current_device, opaque_id},
    state::AppState,
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::put,
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::PgConnection;

pub fn router() -> Router<AppState> {
    Router::new().route("/people/{id}/profile-photo-confirmation", put(vote))
}

/// Pick the first five distinct accepted QR contacts (only for a picture without App Attest proof). If someone disconnects, their slot is
/// never reused. When a picture changes, the new check id gives those contacts a fresh question.
pub async fn schedule(
    c: &mut PgConnection,
    subject: &str,
    now: chrono::DateTime<chrono::Utc>,
) -> Result<()> {
    sqlx::query(
        "WITH meetings AS (
            SELECT recipient_id AS peer, coalesce(decided_at,created_at) AS met
            FROM connection_requests WHERE sender_id=$1 AND state='accepted'
                AND (via='qr' OR (via IS NULL AND code_expires_at IS NOT NULL))
            UNION ALL
            SELECT sender_id, coalesce(decided_at,created_at)
            FROM connection_requests WHERE recipient_id=$1 AND state='accepted'
                AND (via='qr' OR (via IS NULL AND code_expires_at IS NOT NULL))
        ), first_five AS (
            SELECT peer FROM meetings WHERE peer<>$1 GROUP BY peer ORDER BY min(met),peer LIMIT 5
        )
        INSERT INTO profile_photo_questions(check_id,subject_id,voter_id,due_at)
        SELECT p.check_id,$1,f.peer,$2 + interval '12 hours' + random()*interval '60 hours'
        FROM first_five f JOIN profile_images p ON p.account_id=$1 AND p.kind='private'
        JOIN connections x ON x.owner_id=$1 AND x.peer_id=f.peer AND x.active
        ON CONFLICT (check_id,voter_id) DO NOTHING",
    )
    .bind(subject)
    .bind(now)
    .execute(c)
    .await?;
    Ok(())
}

fn status(yes: i64, no: i64) -> &'static str {
    match (yes, no) {
        (_, 2..) => "not_confirmed",
        (3.., _) => "verified",
        _ => "pending",
    }
}

pub async fn profile(s: &AppState, subject: &str, viewer: &str) -> Result<Value> {
    let (check, local_check): (String, Option<String>) = sqlx::query_as(
        "SELECT p.check_id, c.result->>'local_check' FROM profile_images p
        JOIN image_checks c ON c.id=p.check_id WHERE p.kind='private' AND p.account_id=$1",
    )
    .bind(subject)
    .fetch_optional(&s.pool)
    .await?
    .unwrap_or_default();
    if check.is_empty() {
        return Ok(Value::Null);
    }
    let (yes, no, prompt): (i64, i64, bool) = sqlx::query_as(
        "SELECT count(*) FILTER (WHERE answer IS TRUE), count(*) FILTER (WHERE answer IS FALSE),
                coalesce(bool_or(voter_id=$2 AND answer IS NULL AND due_at<=$3),false)
         FROM profile_photo_questions WHERE check_id=$1",
    )
    .bind(&check)
    .bind(viewer)
    .bind(s.now())
    .fetch_one(&s.pool)
    .await?;
    let local_check = local_check.unwrap_or_else(|| "unverified".into());
    // An official Apple build's attested on-device check is trusted fully; contacts are asked
    // only about pictures without that proof (`profile_images::set_private`). Questions asked
    // before this rule still count when two of them say No.
    let state = match status(yes, no) {
        "pending" if local_check == "attested" => "verified",
        state => state,
    };
    Ok(json!({
        "state": state,
        "check_id": check,
        "prompt": prompt.then_some(check),
        "local_check": local_check,
    }))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Answer {
    check_id: String,
    looks_like_them: bool,
}

async fn vote(
    State(s): State<AppState>,
    headers: HeaderMap,
    Path(subject): Path<String>,
    ApiJson(answer): ApiJson<Answer>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &headers).await?;
    opaque_id(&subject)?;
    opaque_id(&answer.check_id)?;
    limits::check_strict(
        &s,
        &[Subject {
            scope: "profile_photo_vote",
            who: &a.id,
            window: &Window::new(Some(10), Some(30), Some(60)),
        }],
        "profile_photo_vote_limited",
    )
    .await?;
    let mut tx = s.pool.begin().await?;
    let current: Option<String> = sqlx::query_scalar(
        "SELECT check_id FROM profile_images WHERE account_id=$1 AND kind='private' FOR SHARE",
    )
    .bind(&subject)
    .fetch_optional(&mut *tx)
    .await?;
    if current.as_deref() != Some(&answer.check_id)
        || !crate::social::connected(&mut tx, &subject, &a.id).await?
    {
        return Err(ApiError::unavailable());
    }
    let row = sqlx::query(
        "UPDATE profile_photo_questions SET answer=$4
        WHERE check_id=$1 AND subject_id=$2 AND voter_id=$3 AND due_at<=$5 AND answer IS NULL",
    )
    .bind(&answer.check_id)
    .bind(&subject)
    .bind(&a.id)
    .bind(answer.looks_like_them)
    .bind(s.now())
    .execute(&mut *tx)
    .await?;
    if row.rows_affected() != 1 {
        return Err(ApiError::unavailable());
    }
    tx.commit().await?;
    Ok(Json(json!({"answered":true})))
}

pub async fn notify_due(s: &AppState) -> Result<()> {
    let claimed: Vec<(String, String)> = sqlx::query_as(
        "WITH due AS (
            SELECT q.check_id,q.voter_id FROM profile_photo_questions q
            JOIN profile_images p ON p.check_id=q.check_id AND p.kind='private' AND p.account_id=q.subject_id
            JOIN connections c ON c.owner_id=q.subject_id AND c.peer_id=q.voter_id AND c.active
            WHERE q.notified_at IS NULL AND q.answer IS NULL AND q.due_at<=$1
            ORDER BY q.due_at LIMIT 100 FOR UPDATE OF q SKIP LOCKED
         ) UPDATE profile_photo_questions q SET notified_at=$1 FROM due
           WHERE q.check_id=due.check_id AND q.voter_id=due.voter_id RETURNING q.subject_id,q.voter_id",
    ).bind(s.now()).fetch_all(&s.pool).await?;
    for (subject, voter) in claimed {
        crate::invite_links::notify_with(
            s,
            &voter,
            crate::invite_links::Notice::PHOTO_CONFIRMATION,
            json!({"person":subject}),
        );
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::status;

    #[test]
    fn profile_photo_confirmation_thresholds() {
        for yes in 0..=5 {
            for no in 0..=(5 - yes) {
                let expected = if no >= 2 {
                    "not_confirmed"
                } else if yes >= 3 {
                    "verified"
                } else {
                    "pending"
                };
                assert_eq!(status(yes, no), expected, "{yes} yes and {no} no");
            }
        }
    }
}
