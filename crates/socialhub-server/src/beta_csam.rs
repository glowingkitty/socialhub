//! Durable release audit and hash rechecks for the staging-only public post exception.
use crate::{csam, error::Result, moderation_flow, state::AppState};
use serde_json::{json, Value};

pub(crate) async fn maintain(s: &AppState) -> Result<()> {
    if let Err(e) = send_digest(s).await {
        eprintln!("beta CSAM digest: {}", e.detail);
    }
    if s.settings.csam.hash_providers.is_empty() {
        return Ok(());
    }

    let due: Vec<(String, String)> = sqlx::query_as(
        "SELECT post_id, media_hash FROM beta_csam_rechecks
         WHERE rechecked_at IS NULL AND due_at <= now() ORDER BY due_at LIMIT 20",
    )
    .fetch_all(&s.pool)
    .await?;
    for (post, hash) in due {
        if let Err(e) = recheck(s, &post, &hash).await {
            eprintln!("beta CSAM recheck failed for {post}: {}", e.detail);
        }
    }
    Ok(())
}

async fn send_digest(s: &AppState) -> Result<()> {
    let Some(to) = &s.settings.moderation.admin_email else {
        return Ok(());
    };
    let mut tx = s.pool.begin().await?;
    // The worker can overlap with a manual maintenance run. Serialize digests across both.
    let locked: bool =
        sqlx::query_scalar("SELECT pg_try_advisory_xact_lock(hashtext('beta_csam_digest'))")
            .fetch_one(&mut *tx)
            .await?;
    if !locked {
        return Ok(());
    }
    let entries: Vec<(String, String)> = sqlx::query_as(
        "SELECT post_id, media_hash FROM beta_csam_rechecks
         WHERE notified_at IS NULL AND published_at <= now() - interval '1 minute'
           AND NOT EXISTS (SELECT 1 FROM beta_csam_rechecks
                           WHERE notified_at > now() - interval '5 minutes')
         ORDER BY published_at, post_id, media_hash LIMIT 100",
    )
    .fetch_all(&mut *tx)
    .await?;
    if entries.is_empty() {
        return Ok(());
    }

    let ids = entries
        .iter()
        .map(|(post, _)| post.as_str())
        .collect::<Vec<_>>();
    // Operator email: stays English (not in the message catalog, docs/i18n.md).
    let subject = format!(
        "{}: beta media releases awaiting CSAM hash checks",
        s.settings.product_name
    );
    let body = format!(
        "Jev passed {} public media releases under the staging exception. The releases are recorded for hash recheck. Post IDs:\n\n{}",
        entries.len(), ids.join("\n")
    );
    crate::api::deliver_email(
        s,
        to,
        &subject,
        &body,
        &uuid::Uuid::new_v4().to_string(),
        json!({"email":to,"subject":subject,"body":body,"kind":"beta_csam_release","posts":ids}),
    )
    .await?;
    let (posts, hashes): (Vec<_>, Vec<_>) = entries.into_iter().unzip();
    sqlx::query(
        "UPDATE beta_csam_rechecks r SET notified_at=now()
         FROM unnest($1::text[], $2::text[]) AS sent(post_id, media_hash)
         WHERE r.post_id=sent.post_id AND r.media_hash=sent.media_hash",
    )
    .bind(posts)
    .bind(hashes)
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(())
}

async fn recheck(s: &AppState, post: &str, hash: &str) -> Result<()> {
    let row: Option<(String, Value)> = sqlx::query_as(
        "SELECT author_id,payload->'media' FROM posts WHERE id=$1 AND visibility='public'
         AND status <> 'deleted'
         AND encode(sha256(convert_to((payload->'media')::jsonb::text, 'UTF8')), 'hex')=$2",
    )
    .bind(post)
    .bind(hash)
    .fetch_optional(&s.pool)
    .await?;
    let (result, hit) = match &row {
        None => ("superseded", None),
        Some((_, media)) => match moderation_flow::collect(s, media).await {
            Some(data) if !data.images.is_empty() => {
                let outcome = csam::check_public_media(s, media, data.images).await;
                if outcome.matched {
                    ("matched", Some(outcome))
                } else if outcome.unavailable {
                    ("retry", None)
                } else {
                    ("clean", None)
                }
            }
            _ => ("retry", None),
        },
    };

    let mut tx = s.pool.begin().await?;
    // Match handling takes the post lock before the queue lock, in the same order as publishing.
    let subject = if let (Some((author, media)), Some(_)) = (&row, &hit) {
        let still_current: Option<String> = sqlx::query_scalar(
            "SELECT id FROM posts WHERE id=$1 AND visibility='public' AND status <> 'deleted'
             AND (payload->'media')::jsonb=$2 FOR UPDATE",
        )
        .bind(post)
        .bind(media)
        .fetch_optional(&mut *tx)
        .await?;
        still_current.map(|_| csam::Subject {
            account: author,
            context: "public_post",
            reference: post,
        })
    } else {
        None
    };
    let result = if hit.is_some() && subject.is_none() {
        "superseded"
    } else {
        result
    };
    let changed = sqlx::query(
        "UPDATE beta_csam_rechecks SET result=$3, due_at=now()+interval '10 minutes',
            rechecked_at=CASE WHEN $3='retry' THEN NULL ELSE now() END
         WHERE post_id=$1 AND media_hash=$2 AND rechecked_at IS NULL AND due_at <= now()",
    )
    .bind(post)
    .bind(hash)
    .bind(result)
    .execute(&mut *tx)
    .await?
    .rows_affected();
    if changed == 0 {
        return Ok(());
    }
    if let (Some(subject), Some(outcome)) = (subject, hit) {
        let report = csam::record_match(s, &mut tx, &subject, &outcome).await?;
        crate::privacy::purge_posts(&mut tx, &[post.to_owned()]).await?;
        sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('post.deleted',$1)")
            .bind(post)
            .execute(&mut *tx)
            .await?;
        tx.commit().await?;
        csam::notify_match(s, &subject, &outcome, &report).await;
        crate::privacy::drain_objects(s, 200).await?;
    } else {
        tx.commit().await?;
    }
    Ok(())
}
