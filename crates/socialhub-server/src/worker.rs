//! Durable maintenance. Cache notifications are wakeups; PostgreSQL remains authoritative.
use crate::{error::Result, state::AppState};
use serde_json::{json, Value};
use sqlx::Row;

pub async fn maintain(state: &AppState) -> Result<Value> {
    let scheduled_posts = crate::social::scheduling::release_due(state).await?;
    let scheduled_messages = crate::chat::scheduling::release_due(state).await?;
    let mut tx = state.pool.begin().await?;
    let notifications = sqlx::query(
        "SELECT id, topic, object_id FROM outbox WHERE delivered_at IS NULL ORDER BY id LIMIT 100 FOR UPDATE SKIP LOCKED",
    )
    .fetch_all(&mut *tx)
    .await?;
    let mut cache = if notifications.is_empty() {
        None
    } else {
        tokio::time::timeout(
            std::time::Duration::from_secs(2),
            state.cache.get_multiplexed_async_connection(),
        )
        .await
        .ok()
        .and_then(std::result::Result::ok)
    };
    let mut delivered = 0;
    for row in notifications {
        if let Some(connection) = cache.as_mut() {
            let payload = format!(
                "{}:{}",
                row.get::<String, _>("topic"),
                row.get::<String, _>("object_id")
            );
            let published = tokio::time::timeout(
                std::time::Duration::from_secs(2),
                redis::cmd("PUBLISH")
                    .arg("socialhub:events")
                    .arg(payload)
                    .query_async::<i64>(connection),
            )
            .await;
            if !matches!(published, Ok(Ok(_))) {
                continue;
            }
            sqlx::query("UPDATE outbox SET delivered_at=now() WHERE id=$1")
                .bind(row.get::<i64, _>("id"))
                .execute(&mut *tx)
                .await?;
            delivered += 1;
        }
    }

    let expired = sqlx::query(
        "SELECT id FROM attachments WHERE status <> 'expired' AND (expires_at <= now() OR (status='pending' AND created_at < now()-interval '1 day')) FOR UPDATE SKIP LOCKED",
    )
    .fetch_all(&mut *tx)
    .await?;
    let mut expired_objects = 0;
    for row in expired {
        let id: String = row.get("id");
        if state.objects.delete(&id).await.is_err() {
            continue;
        }
        sqlx::query("UPDATE attachments SET status='expired', expires_at=now() WHERE id=$1")
            .bind(&id)
            .execute(&mut *tx)
            .await?;
        expired_objects += 1;
    }
    // Contact photos and sticker artwork no live record references any more (replaced photo, deleted contact or a
    // concurrent edit that lost the merge). The grace period covers upload-before-reference.
    let orphaned = sqlx::query(
        "SELECT a.id FROM attachments a WHERE a.purpose IN ('contact','sticker') AND a.record_gc AND a.status <> 'expired' AND a.created_at < now()-interval '1 day' AND NOT EXISTS (SELECT 1 FROM encrypted_records r WHERE r.owner_id=a.owner_id AND NOT r.deleted AND a.id = ANY(r.object_refs)) FOR UPDATE OF a SKIP LOCKED",
    )
    .fetch_all(&mut *tx)
    .await?;
    for row in orphaned {
        let id: String = row.get("id");
        if state.objects.delete(&id).await.is_err() {
            continue;
        }
        sqlx::query("UPDATE attachments SET status='expired', expires_at=now() WHERE id=$1")
            .bind(&id)
            .execute(&mut *tx)
            .await?;
        expired_objects += 1;
    }
    let expired_media = crate::media::expire(state, &mut tx).await?;
    let erased_evidence = crate::reports::expire_evidence(&mut tx).await?;
    crate::gatherings::expire_notices(&mut tx).await?;
    crate::gatherings::expire_answers(&mut tx).await?;
    crate::checkins::expire(&mut tx, state.now()).await?;
    let expired_rejected = crate::strikes::expire_rejected(state, &mut tx).await?;
    let expired_interest_checks = crate::interests::expire_checks(state, &mut tx).await?;
    // Old tombstones are pruned; cursors older than the pruned sequence must resync fully.
    let pruned: Vec<(String, i64)> = sqlx::query_as(&format!(
        "DELETE FROM encrypted_records WHERE deleted AND updated_at < now()-interval '{} days' RETURNING owner_id, seq",
        crate::records::TOMBSTONE_RETENTION_DAYS
    ))
    .fetch_all(&mut *tx)
    .await?;
    for (owner, seq) in &pruned {
        sqlx::query("UPDATE record_sync SET pruned_seq=greatest(pruned_seq,$2) WHERE owner_id=$1")
            .bind(owner)
            .bind(seq)
            .execute(&mut *tx)
            .await?;
    }
    // Device-owned history, phase 2: packets every eligible device stored end early.
    if state.settings.chat_relay_early_delete {
        crate::relay::early_delete(&mut tx).await?;
    }
    crate::relay::collect(state, &mut tx).await?;
    // Messages a held account sent stay (encrypted) while the legal hold lasts (legal.rs).
    sqlx::query(&format!(
        "DELETE FROM chat_messages WHERE expires_at <= now() AND sender_id NOT IN ({})",
        crate::legal::HELD
    ))
    .execute(&mut *tx)
    .await?;
    // Deleted posts' tombstones (docs/specs/chat-shared-items.md) last 30 days.
    sqlx::query("DELETE FROM post_tombstones WHERE deleted_at <= now() - interval '30 days'")
        .execute(&mut *tx)
        .await?;
    // A client that lost the send response can retry even after ciphertext is gone.
    sqlx::query(
        "DELETE FROM chat_send_log l WHERE l.created_at <= now() - interval '30 days'
         AND NOT EXISTS (SELECT 1 FROM chat_messages m WHERE m.id=l.id)",
    )
    .execute(&mut *tx)
    .await?;
    // Keep the current live epoch and any epoch still referenced by retained messages.
    let unused: Vec<String> = sqlx::query_scalar(
        "SELECT id FROM chat_epochs WHERE id NOT IN (SELECT epoch_id FROM chat_messages WHERE epoch_id IS NOT NULL) AND id NOT IN (SELECT epoch_id FROM conversations WHERE epoch_id IS NOT NULL)",
    )
    .fetch_all(&mut *tx)
    .await?;
    if !unused.is_empty() {
        sqlx::query("DELETE FROM archive_grants WHERE epoch_id=ANY($1)")
            .bind(&unused)
            .execute(&mut *tx)
            .await?;
        sqlx::query("DELETE FROM chat_epochs WHERE id=ANY($1)")
            .bind(&unused)
            .execute(&mut *tx)
            .await?;
    }
    for table in [
        "device_pairs",
        "challenges",
        "email_verifications",
        "login_sessions",
    ] {
        sqlx::query(&format!("DELETE FROM {table} WHERE expires_at <= now()"))
            .execute(&mut *tx)
            .await?;
    }
    crate::account_security::maintain(&mut tx).await?;
    crate::community::maintain(&mut tx).await?;
    sqlx::query("DELETE FROM private_photo_attest_challenges WHERE expires_at<=now()")
        .execute(&mut *tx)
        .await?;
    // Group invite-link join requests nobody handled (or that were refused) within 7 days.
    sqlx::query("DELETE FROM group_join_requests WHERE created_at <= now() - interval '7 days'")
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM contact_invites WHERE request_id IS NULL AND expires_at <= now()")
        .execute(&mut *tx)
        .await?;
    sqlx::query(
        "DELETE FROM connection_scan_tickets WHERE expires_at <= extract(epoch FROM now())",
    )
    .execute(&mut *tx)
    .await?;
    sqlx::query(
        "DELETE FROM qr_redemptions WHERE code_expires_at <= extract(epoch FROM now()) - 605",
    )
    .execute(&mut *tx)
    .await?;
    sqlx::query("DELETE FROM qr_signing_keys WHERE expires_at <= now() OR revoked_at <= now() - interval '1 day'")
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM connection_codes WHERE expires_at <= extract(epoch FROM now()) - 605")
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM community_cloud_quota WHERE minute < date_trunc('month', now() AT TIME ZONE 'UTC') AT TIME ZONE 'UTC'")
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM community_media_sends WHERE sent_at < now() - interval '2 days'")
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM anonymous_daily_usage WHERE day < (now() AT TIME ZONE 'UTC')::date")
        .execute(&mut *tx)
        .await?;
    // Quota usage of earlier months is no longer shown or enforced.
    sqlx::query(
        "DELETE FROM quota_usage WHERE period_start < (now() AT TIME ZONE 'UTC')::date - 62",
    )
    .execute(&mut *tx)
    .await?;
    let retention = crate::privacy::retention(&mut tx).await?;
    tx.commit().await?;
    // Paid plans: cancel subscriptions of erased accounts at Stripe, prune old event ids.
    let billing = crate::billing::maintain(state).await.unwrap_or(Value::Null);
    // Storage objects of deleted accounts (idempotent; rows go once the object is gone).
    let expired_guests = crate::privacy::expire_inactive_guests(state).await?;
    // Test accounts left over by runs on a shared server (docs/specs/test-accounts.md).
    let swept_test_accounts = if state.settings.development {
        0
    } else {
        crate::test_accounts::sweep(state, crate::test_accounts::SWEEP_AFTER_HOURS, 20, false)
            .await?
            .len()
    };
    // Review demo accounts after their 21 days (docs/specs/test-accounts.md).
    match crate::test_accounts::expire_demo_accounts(state, 5).await {
        Ok(ids) if !ids.is_empty() => eprintln!("expired demo accounts: {}", ids.len()),
        Ok(_) => {}
        Err(e) => eprintln!("demo account expiry: {}", e.detail),
    }
    let deleted_objects = crate::privacy::drain_objects(state, 200).await?;
    // Outside the transaction: a model call must not hold row locks.
    let moderated = crate::moderation_flow::retry_pending(state).await?;
    if let Err(e) = crate::beta_csam::maintain(state).await {
        eprintln!("beta CSAM maintenance: {}", e.detail);
    }
    // AI-generated checks queued while Sightengine was down (never stops the other work).
    let ai_rechecked = match crate::ai_recheck::drain(state).await {
        Ok(v) => v,
        Err(e) => {
            eprintln!("ai recheck: {}", e.detail);
            json!(null)
        }
    };
    // Due chat reminders (content-free pushes; sending happens outside the transaction).
    let reminders = crate::reminders::deliver(state, state.now()).await?;
    // Calls that rang out, old sealed signals and call records (docs/specs/calls.md).
    crate::conference_feeds::tick(state);
    let calls = crate::calls::maintain(state).await?;
    let likes = crate::notifications::maintain(state).await?;
    crate::event_guard::maintain(state).await?;
    crate::photo_confirmation::notify_due(state).await?;
    if let Err(error) = crate::diagnostic_reports::maintain(state).await {
        eprintln!("diagnostics maintenance: {}", error.detail);
    }
    if let Err(error) = crate::notices::notify_catalog_reviews(state).await {
        eprintln!("catalog removal notification: {}", error.detail);
    }
    let picture_sizes =
        crate::profile_image_backfill::run(state, crate::profile_image_backfill::BATCH).await?;
    Ok(
        json!({"scheduled_messages": scheduled_messages, "scheduled_posts": scheduled_posts, "calls": calls, "likes": likes, "picture_sizes": picture_sizes, "reminders": reminders, "notifications": delivered, "expired_objects": expired_objects, "pruned_tombstones": pruned.len(), "expired_media": expired_media, "erased_report_evidence": erased_evidence, "expired_rejected_posts": expired_rejected, "expired_interest_checks": expired_interest_checks, "moderated_posts": moderated, "ai_rechecked": ai_rechecked, "retention": retention, "deleted_objects": deleted_objects, "expired_guests": expired_guests, "swept_test_accounts": swept_test_accounts, "billing": billing}),
    )
}
