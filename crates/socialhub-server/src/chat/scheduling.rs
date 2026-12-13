//! Durable release of signed application packets. The sender copy is encrypted to the account.
use super::*;

const DAY: Duration = Duration::days(1);
const RETENTION: Duration = Duration::days(30);
const RETRY_DELAY: Duration = Duration::minutes(1);

pub(super) fn router() -> Router<AppState> {
    Router::new()
        .route("/scheduled-messages", get(list))
        .route("/chats/{id}/message-rate", put(group_rate))
        .route("/scheduled-messages/{id}", put(write).delete(cancel))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct GroupRate {
    messages_per_minute: Option<i16>,
}

async fn group_rate(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<GroupRate>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    if d.messages_per_minute
        .is_some_and(|limit| !(1..=60).contains(&limit))
    {
        return Err(ApiError::invalid("invalid_message_rate"));
    }
    let mut tx = s.pool.begin().await?;
    let c = member(&mut tx, &id, &a.id, true).await?;
    if !c.group() || !admin(&mut tx, &id, &a.id).await? {
        return Err(ApiError::new(403, "admin_required"));
    }
    sqlx::query("UPDATE conversations SET messages_per_minute=$2 WHERE id=$1")
        .bind(&id)
        .bind(d.messages_per_minute)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"messages_per_minute":d.messages_per_minute})))
}

#[derive(Deserialize)]
struct List {
    chat_id: Option<String>,
}

async fn list(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<List>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    if let Some(chat) = &q.chat_id {
        opaque_id(chat)?;
    }
    let items: Vec<Value> = sqlx::query_scalar(
        "SELECT jsonb_build_object('id',id,'chat_id',chat_id,'revision',revision,'due_at',due_at,
            'status',status,'sender_copy',sender_copy,'message_id',message_id)
         FROM scheduled_messages WHERE sender_id=$1 AND ($2::text IS NULL OR chat_id=$2)
            AND expires_at>$3 AND status <> 'cancelled'
         ORDER BY (status IN ('scheduled','waiting_for_sender')) DESC,due_at,id LIMIT 400",
    )
    .bind(&a.id)
    .bind(q.chat_id)
    .bind(s.now())
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(json!({"items":items})))
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Write {
    chat_id: String,
    revision: i32,
    /// Absent only for the refresh of a due item waiting for the sender.
    due_at: Option<DateTime<Utc>>,
    request: ChatWrite,
    sender_copy: Value,
}

#[derive(FromRow)]
struct Schedule {
    id: String,
    chat_id: String,
    sender_id: String,
    due_at: DateTime<Utc>,
    expires_at: DateTime<Utc>,
    next_attempt_at: DateTime<Utc>,
    needs_refresh: bool,
    status: String,
    revision: i32,
    request: Option<Value>,
    write_hash: String,
    device_bound: bool,
}

impl Schedule {
    fn pending(&self) -> bool {
        matches!(self.status.as_str(), "scheduled" | "waiting_for_sender")
    }
}

async fn lock(conn: &mut PgConnection, id: &str) -> Result<Option<Schedule>> {
    // Lock even when no row exists, so concurrent create/cancel/release use the same lock order.
    sqlx::query("SELECT pg_advisory_xact_lock(hashtextextended('scheduled-message:' || $1, 0))")
        .bind(id)
        .execute(&mut *conn)
        .await?;
    Ok(
        sqlx::query_as("SELECT * FROM scheduled_messages WHERE id=$1 FOR UPDATE")
            .bind(id)
            .fetch_optional(conn)
            .await?,
    )
}

fn validate_application(s: &AppState, a: &Account, chat: &str, d: &ChatWrite) -> Result<()> {
    validate_chat_write(d)?;
    validate_chat_packet(s, a, chat, d)?;
    if d.packet.message["kind"] != "application"
        || !d.packet.message["destination_id"].is_null()
        || !d.packet.message["destination_device_id"].is_null()
        || d.epoch.is_some()
        || !d.grants.is_empty()
        || d.add_member.is_some()
        || d.remove_member.is_some()
        || d.info.is_some()
        || d.join_request.is_some()
        || d.clear.is_some()
        || d.media_retirement.is_some()
        || d.packet.message["archive"].is_null()
    {
        return Err(ApiError::invalid("invalid_scheduled_message"));
    }
    envelope(&d.packet.message["archive"], false)
}

async fn write(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Write>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&id)?;
    validate_application(&s, &a, &d.chat_id, &d.request)?;
    envelope(&d.sender_copy, false)?;
    let packet_device = d.request.packet.message["sender_device_id"]
        .as_str()
        .unwrap();
    let device = crate::relay::session_device(&s, &h, &a).await?;
    if device
        .as_ref()
        .is_some_and(|(device, _)| device != packet_device)
    {
        return Err(ApiError::new(403, "invalid_sender_device"));
    }
    let now = s.now();
    let mut tx = s.pool.begin().await?;
    let old = lock(&mut tx, &id).await?;
    let write_hash = digest(&serde_json::to_value(&d).expect("schedule JSON"));
    if let Some(old) = &old {
        if old.sender_id != a.id || old.chat_id != d.chat_id {
            return Err(ApiError::unavailable());
        }
        if old.revision == d.revision.saturating_add(1) && old.write_hash == write_hash {
            return Ok(Json(
                json!({"id":id,"revision":old.revision,"status":old.status}),
            ));
        }
        if !old.pending() || old.revision != d.revision || old.expires_at <= now {
            return Err(ApiError::new(409, "scheduled_message_changed"));
        }
    } else if d.revision != 0 {
        return Err(ApiError::unavailable());
    }
    let due_at = match (d.due_at, &old) {
        (Some(at), _) if at > now && at <= now + RETENTION => at,
        (None, Some(old)) if old.status == "waiting_for_sender" && old.due_at <= now => old.due_at,
        _ => return Err(ApiError::invalid("invalid_schedule_date")),
    };
    let c = member(&mut tx, &d.chat_id, &a.id, true).await?;
    if d.request.packet.message["epoch_id"] != json!(c.epoch_id)
        || !pending_removals(&mut tx, &c.id).await?.is_empty()
        || crate::community::cutover_pending(&mut tx, &c.id).await?
    {
        return Err(ApiError::new(409, "stale_archive_epoch"));
    }
    let members = chat_members(&mut tx, &c.id).await?;
    chat_hidden(&mut tx, &c, &a.id, &members, true).await?;
    crate::social::account(&mut tx, &a.id, true).await?;
    if old.is_none() {
        let (recent, pending, target): (i64, i64, i64) = sqlx::query_as(
            "SELECT count(*) FILTER (WHERE sender_id=$1 AND created_at>$3),
                    count(*) FILTER (WHERE sender_id=$1 AND expires_at>$4
                        AND status IN ('scheduled','waiting_for_sender')),
                    count(*) FILTER (WHERE chat_id=$2 AND created_at>$3)
             FROM scheduled_messages WHERE sender_id=$1 OR chat_id=$2",
        )
        .bind(&a.id)
        .bind(&c.id)
        .bind(now - DAY)
        .bind(now)
        .fetch_one(&mut *tx)
        .await?;
        if recent >= 10 || pending >= 20 || target >= 5 {
            return Err(ApiError::new(429, "scheduled_message_limit"));
        }
    }
    let revision = d
        .revision
        .checked_add(1)
        .ok_or_else(|| ApiError::invalid("invalid_revision"))?;
    let mut request = serde_json::to_value(&d.request).expect("chat JSON");
    if let Some(previews) = d.request.previews {
        request["previews"] = json!(previews);
    }
    // A due item refreshed after an epoch change gets another release attempt immediately.
    // Keep its original time so the sender sees a late status.
    let expires_at = if d.due_at.is_some() {
        due_at + RETENTION
    } else {
        old.as_ref().unwrap().expires_at
    };
    sqlx::query(
        "INSERT INTO scheduled_messages (id,chat_id,sender_id,due_at,created_at,expires_at,
             next_attempt_at,revision,request,sender_copy,write_hash,device_bound)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)
         ON CONFLICT (id) DO UPDATE SET due_at=EXCLUDED.due_at, expires_at=EXCLUDED.expires_at,
             next_attempt_at=EXCLUDED.next_attempt_at, revision=EXCLUDED.revision,
             request=EXCLUDED.request, sender_copy=EXCLUDED.sender_copy,
             write_hash=EXCLUDED.write_hash, device_bound=EXCLUDED.device_bound,
             needs_refresh=(scheduled_messages.needs_refresh AND $13), status='scheduled'",
    )
    .bind(&id)
    .bind(&c.id)
    .bind(&a.id)
    .bind(due_at)
    .bind(now)
    .bind(expires_at)
    .bind(due_at.max(now))
    .bind(revision)
    .bind(request)
    .bind(d.sender_copy)
    .bind(write_hash)
    .bind(device.is_some())
    .bind(d.due_at.is_none())
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(Json(
        json!({"id":id,"revision":revision,"status":"scheduled"}),
    ))
}

async fn cancel(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let old = lock(&mut tx, &id)
        .await?
        .filter(|row| row.sender_id == a.id)
        .ok_or_else(ApiError::unavailable)?;
    if old.status != "cancelled" {
        if !old.pending() {
            return Err(ApiError::new(409, "scheduled_message_changed"));
        }
        terminal(&mut tx, &id, "cancelled", None).await?;
    }
    tx.commit().await?;
    Ok(Json(json!({"id":id,"status":"cancelled"})))
}

async fn terminal(
    conn: &mut PgConnection,
    id: &str,
    status: &str,
    message: Option<&str>,
) -> Result<()> {
    sqlx::query(
        "UPDATE scheduled_messages SET status=$2,request=NULL,sender_copy=NULL,message_id=$3 WHERE id=$1",
    )
    .bind(id).bind(status).bind(message).execute(conn).await?;
    Ok(())
}

pub(crate) async fn release_due(s: &AppState) -> Result<usize> {
    let now = s.now();
    let due: Vec<String> = sqlx::query_scalar(
        "SELECT id FROM scheduled_messages WHERE status='scheduled'
            AND next_attempt_at<=$1 AND expires_at>$1 ORDER BY next_attempt_at,id LIMIT 100",
    )
    .bind(now)
    .fetch_all(&s.pool)
    .await?;
    let mut sent = 0;
    for id in due {
        match release_one(s, &id, now).await {
            Ok(delivered) => sent += usize::from(delivered),
            Err(error) => eprintln!("scheduled message release: {}", error.detail),
        }
    }
    sqlx::query("DELETE FROM scheduled_messages WHERE expires_at<=$1")
        .bind(now)
        .execute(&s.pool)
        .await?;
    Ok(sent)
}

async fn release_one(s: &AppState, id: &str, now: DateTime<Utc>) -> Result<bool> {
    let mut tx = s.pool.begin().await?;
    let Some(row) = lock(&mut tx, id).await? else {
        return Ok(false);
    };
    if row.status != "scheduled" || row.next_attempt_at > now || row.expires_at <= now {
        return Ok(false);
    }
    let mut c = match member(&mut tx, &row.chat_id, &row.sender_id, true).await {
        Ok(c) => c,
        Err(e) if e.status.as_u16() == 404 => {
            terminal(&mut tx, id, "failed", None).await?;
            tx.commit().await?;
            return Ok(false);
        }
        Err(e) => return Err(e),
    };
    let a = crate::social::account(&mut tx, &row.sender_id, true).await?;
    let d: ChatWrite = serde_json::from_value(row.request.ok_or_else(ApiError::unavailable)?)
        .map_err(|_| ApiError::invalid("invalid_scheduled_message"))?;
    let m = &d.packet.message;
    let device_revoked = row.device_bound
        && !a.anonymous()
        && !sqlx::query_scalar::<_, bool>(
            "SELECT EXISTS(SELECT 1 FROM account_devices WHERE account_id=$1
            AND mls_device_id=$2 AND signed_out_at IS NULL)",
        )
        .bind(&a.id)
        .bind(m["sender_device_id"].as_str())
        .fetch_one(&mut *tx)
        .await?;
    if device_revoked
        || m["epoch_id"] != json!(c.epoch_id)
        || !pending_removals(&mut tx, &c.id).await?.is_empty()
        || crate::community::cutover_pending(&mut tx, &c.id).await?
    {
        sqlx::query("UPDATE scheduled_messages SET status='waiting_for_sender',request=NULL,needs_refresh=true WHERE id=$1")
            .bind(&row.id).execute(&mut *tx).await?;
        tx.commit().await?;
        wake_sender(s, &a.id);
        return Ok(false);
    }
    if let Some(community) = &c.community_id {
        if crate::community_review::cloud_enabled(&mut tx, community).await? {
            terminal(&mut tx, id, "failed", None).await?;
            tx.commit().await?;
            return Ok(false);
        }
    }
    let members = chat_members(&mut tx, &c.id).await?;
    let hidden = match chat_hidden(&mut tx, &c, &a.id, &members, true).await {
        Ok(hidden) => hidden,
        Err(e) if e.status.as_u16() == 403 => {
            terminal(&mut tx, id, "failed", None).await?;
            tx.commit().await?;
            return Ok(false);
        }
        Err(e) => return Err(e),
    };
    let recent: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM chat_send_log WHERE conversation_id=$1 AND sender_id=$2
          AND kind='application' AND created_at>$3",
    )
    .bind(&c.id)
    .bind(&a.id)
    .bind(now - RETRY_DELAY)
    .fetch_one(&mut *tx)
    .await?;
    let daily_limited = match check_daily_message_limit(&mut tx, &a, now).await {
        Ok(()) => false,
        Err(e) if e.status.as_u16() == 429 => true,
        Err(e) => return Err(e),
    };
    if daily_limited
        || recent >= 5
        || group_message_limited(&mut tx, &c, &a.id, now).await?
        || community_message_limited(&mut tx, &c, &a.id, now).await?
    {
        sqlx::query("UPDATE scheduled_messages SET next_attempt_at=$2 WHERE id=$1")
            .bind(id)
            .bind(now + RETRY_DELAY)
            .execute(&mut *tx)
            .await?;
        tx.commit().await?;
        return Ok(false);
    }
    if let Some(community) = &c.community_id {
        if let Err(e) = crate::community_review::reserve_media(
            &mut tx,
            community,
            &a.id,
            d.community_media_items.unwrap_or_default(),
            now,
        )
        .await
        {
            if matches!(e.status.as_u16(), 403 | 422 | 429) {
                terminal(&mut tx, id, "failed", None).await?;
                tx.commit().await?;
                return Ok(false);
            }
            return Err(e);
        }
    }
    let message_id = validate_chat_packet(s, &a, &c.id, &d)?;
    let request_hash = digest(&serde_json::to_value(&d).expect("chat JSON"));
    let duplicate: bool =
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM chat_send_log WHERE id=$1)")
            .bind(message_id)
            .fetch_one(&mut *tx)
            .await?;
    if duplicate {
        terminal(&mut tx, id, "failed", None).await?;
        tx.commit().await?;
        return Ok(false);
    }
    c.sequence += 1;
    store_chat_packet(
        &mut tx,
        &c,
        &d,
        PacketDelivery {
            sender: &a.id,
            sender_device: None,
            members,
            hidden,
            scheduled: true,
            message_id,
            request_hash,
            created: now,
        },
    )
    .await?;
    // Allow one worker tick before labelling ordinary sub-minute dispatch as late.
    let status = if now > row.due_at && (row.needs_refresh || now - row.due_at >= RETRY_DELAY) {
        "sent_late"
    } else {
        "sent"
    };
    terminal(&mut tx, id, status, Some(message_id)).await?;
    tx.commit().await?;
    if let (Some(previews), false) = (d.previews.clone(), hidden) {
        crate::notifications::message(s, &c.id, &a.id, message_id, c.group(), previews);
    }
    Ok(true)
}

fn wake_sender(s: &AppState, sender: &str) {
    let state = s.clone();
    let sender = sender.to_owned();
    tokio::spawn(async move {
        let topic = crate::apns::alert_topic(&state).to_owned();
        let payload = json!({"aps":{"content-available":1},"kind":"scheduled_messages"});
        let push = crate::apns::Push {
            kind: "scheduled_messages",
            push_type: "background",
            topic: &topic,
            payload: &payload,
            expiration: None,
            collapse: Some("scheduled-messages"),
        };
        if let Err(error) =
            crate::apns::push_all(&state, crate::apns::Table::Alert, &sender, &push).await
        {
            eprintln!("scheduled message wake: {error}");
        }
    });
}
