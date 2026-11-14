//! Durable maintenance. Cache notifications are wakeups; PostgreSQL remains authoritative.
use crate::{error::Result, state::AppState};
use serde_json::{json, Value};
use sqlx::Row;

pub async fn maintain(state: &AppState) -> Result<Value> {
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
    sqlx::query("DELETE FROM chat_messages WHERE expires_at <= now()")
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
    tx.commit().await?;
    Ok(json!({"notifications": delivered, "expired_objects": expired_objects}))
}
