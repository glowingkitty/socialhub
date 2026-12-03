//! Storage routing for disappearing ciphertext. Message policy, content, claims and state
//! are exchanged through MLS. Here only opaque object handles and read deadlines are used.
use crate::{
    error::{ApiError, Result},
    security::opaque_id,
};
use chrono::{DateTime, Duration, Utc};
use serde::{Deserialize, Serialize};
use sqlx::PgConnection;
use std::collections::BTreeSet;

#[derive(Deserialize, Serialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
pub(crate) enum Retirement {
    Register { id: String, objects: Vec<String> },
    Deadline { id: String, seconds: u32 },
}

impl Retirement {
    pub(crate) async fn apply(
        &self,
        db: &mut PgConnection,
        conversation: &str,
        account: &str,
        guest: bool,
        created: DateTime<Utc>,
    ) -> Result<()> {
        match self {
            Self::Register { id, objects } => {
                opaque_id(id)?;
                let valid = !objects.is_empty()
                    && objects.len() <= 40
                    && objects.iter().collect::<BTreeSet<_>>().len() == objects.len();
                if guest || !valid {
                    return Err(ApiError::invalid("invalid_media_retirement"));
                }
                for object in objects {
                    opaque_id(object)?;
                }
                let matched: Vec<String> = sqlx::query_scalar(
                    "SELECT id FROM media_objects WHERE id=ANY($1) AND owner_id=$2 AND conversation_id=$3 AND purpose='chat' AND status='ready' AND expires_at>now() ORDER BY id FOR UPDATE",
                ).bind(objects).bind(account).bind(conversation).fetch_all(&mut *db).await?;
                if matched.len() != objects.len() {
                    return Err(ApiError::invalid("invalid_media_retirement"));
                }
                sqlx::query("INSERT INTO chat_media_retirements VALUES($1,$2,$3)")
                    .bind(id)
                    .bind(conversation)
                    .bind(account)
                    .execute(&mut *db)
                    .await?;
                sqlx::query(
                    "INSERT INTO chat_media_retirement_objects SELECT $1, unnest($2::text[])",
                )
                .bind(id)
                .bind(objects)
                .execute(&mut *db)
                .await?;
                sqlx::query(
                    "INSERT INTO chat_media_retirement_recipients(retirement_id,account_id) SELECT $1,account_id FROM conversation_members WHERE conversation_id=$2 AND account_id<>$3 AND active",
                ).bind(id).bind(conversation).bind(account).execute(&mut *db).await?;
            }
            Self::Deadline { id, seconds } => {
                opaque_id(id)?;
                if *seconds > 86_400 {
                    return Err(ApiError::invalid("invalid_media_retirement"));
                }
                let deadline = created + Duration::seconds(i64::from(*seconds));
                // The worker may already have removed the routing row after the normal
                // retention deadline. Still accept the encrypted event. It can only shorten
                // an existing grant, and declining it would strand the sender's MLS outbox.
                sqlx::query(
                    "UPDATE chat_media_retirement_recipients r SET deadline=LEAST(r.deadline,$4) FROM chat_media_retirements m WHERE r.retirement_id=m.id AND m.id=$1 AND m.conversation_id=$2 AND r.account_id=$3",
                ).bind(id).bind(conversation).bind(account).bind(deadline).execute(&mut *db).await?;
            }
        }
        Ok(())
    }
}

pub(crate) async fn check_read(db: &mut PgConnection, object: &str, account: &str) -> Result<()> {
    let allowed: Option<bool> = sqlx::query_scalar(
        "SELECT coalesce(r.deadline>now(),false) FROM chat_media_retirement_objects o LEFT JOIN chat_media_retirement_recipients r ON r.retirement_id=o.retirement_id AND r.account_id=$2 WHERE o.object_id=$1",
    ).bind(object).bind(account).fetch_optional(db).await?;
    if allowed == Some(false) {
        return Err(ApiError::new(410, "expired"));
    }
    Ok(())
}

pub(crate) async fn expire(db: &mut PgConnection) -> Result<()> {
    sqlx::query(
        "UPDATE media_objects m SET expires_at=now() FROM chat_media_retirement_objects o JOIN chat_media_retirements t ON t.id=o.retirement_id WHERE m.id=o.object_id AND m.expires_at>now() AND NOT EXISTS (SELECT 1 FROM chat_media_retirement_recipients r JOIN conversation_members c ON c.account_id=r.account_id AND c.conversation_id=t.conversation_id AND c.active WHERE r.retirement_id=t.id AND (r.deadline IS NULL OR r.deadline>now()))",
    ).execute(&mut *db).await?;
    sqlx::query("DELETE FROM chat_media_retirements t WHERE NOT EXISTS (SELECT 1 FROM chat_media_retirement_objects o JOIN media_objects m ON m.id=o.object_id WHERE o.retirement_id=t.id AND m.status<>'expired')")
        .execute(db).await?;
    Ok(())
}
