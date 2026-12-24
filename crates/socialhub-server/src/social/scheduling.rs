use super::*;
use chrono::{DateTime, Duration, Utc};

pub(super) fn router() -> Router<AppState> {
    Router::new()
        .route("/scheduled-posts", get(list))
        .route("/scheduled-posts/{id}", put(reschedule).delete(cancel))
        .route("/scheduled-posts/{id}/publish", post(publish_now))
}

async fn list(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let rows: Vec<Post> = sqlx::query_as(
        "SELECT * FROM posts WHERE author_id=$1 AND scheduled_at IS NOT NULL
            AND status <> 'deleted'
         ORDER BY (status IN ('scheduled','pending_moderation','awaiting_paid_answer')) DESC,
                  scheduled_at, id LIMIT 50",
    )
    .bind(&a.id)
    .fetch_all(&mut *conn)
    .await?;
    let mut items = Vec::with_capacity(rows.len());
    for post in rows {
        let mut view = projection(&mut conn, &post, &a.id, false, true, Some(&a)).await?;
        view["scheduled_at"] = json!(post.scheduled_at);
        items.push(view);
    }
    Ok(Json(json!({"items":items})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Reschedule {
    scheduled_at: DateTime<Utc>,
}

async fn reschedule(
    State(s): State<AppState>,
    Path(id): Path<String>,
    ip: crate::limits::ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<Reschedule>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let now = s.now();
    if d.scheduled_at <= now || d.scheduled_at > now + Duration::days(30) {
        return Err(ApiError::invalid("invalid_schedule_date"));
    }
    crate::limits::check_actor(
        &s,
        &a,
        &ip,
        "scheduled-post",
        &s.settings.limits.tier(&a).scheduled_posts,
        &crate::limits::Window::default(),
        "scheduled_too_fast",
    )
    .await?;
    let mut tx = s.pool.begin().await?;
    let a = account(&mut tx, &a.id, true).await?;
    let updated = sqlx::query(
        "UPDATE posts SET scheduled_at=$3 WHERE id=$1 AND author_id=$2 AND status='scheduled'
            AND NOT EXISTS (SELECT 1 FROM crossposts WHERE post_id=$1 AND (status IN ('sending','queued','sent') OR remote_id IS NOT NULL))",
    )
    .bind(&id).bind(&a.id).bind(d.scheduled_at)
    .execute(&mut *tx).await?.rows_affected();
    if updated == 0 {
        return Err(ApiError::new(409, "scheduled_post_changed"));
    }
    // It now counts for the new day: the old day gets its count back, the new day must have room.
    let usage = crate::quota::refund_scheduled(&mut tx, &id).await?;
    if !usage.is_empty() {
        let charged =
            crate::quota::charge_at(&mut tx, &s, &a, &usage, Some(d.scheduled_at)).await?;
        crate::quota::keep_scheduled_charges(&mut tx, &id, &a.id, &charged).await?;
    }
    tx.commit().await?;
    Ok(Json(
        json!({"id":id,"scheduled_at":d.scheduled_at,"status":"scheduled"}),
    ))
}

async fn cancel(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let status: String = sqlx::query_scalar(
        "SELECT status FROM posts WHERE id=$1 AND author_id=$2 AND scheduled_at IS NOT NULL FOR UPDATE",
    ).bind(&id).bind(&a.id).fetch_optional(&mut *tx).await?.ok_or_else(ApiError::unavailable)?;
    if has_buffer_jobs(&mut tx, &id).await? {
        return Err(ApiError::new(409, "scheduled_post_has_buffer_jobs"));
    }
    remove_post(&mut tx, &id, &status).await?;
    tx.commit().await?;
    Ok(Json(json!({"id":id,"cancelled":true})))
}

pub(crate) async fn release_due(s: &AppState) -> Result<usize> {
    let now = s.now();
    let mut tx = s.pool.begin().await?;
    let due: Vec<(String, String, String)> = sqlx::query_as(
        "SELECT id,author_id,visibility FROM posts WHERE status='scheduled' AND scheduled_at <= $1
         ORDER BY scheduled_at,id LIMIT 100 FOR UPDATE SKIP LOCKED",
    )
    .bind(now)
    .fetch_all(&mut *tx)
    .await?;
    let mut released = 0;
    for (id, author, visibility) in due {
        if release(&mut tx, &id, &author, &visibility, now).await? {
            released += 1;
        }
    }
    sqlx::query("DELETE FROM scheduled_post_creations WHERE created_at<=$1")
        .bind(now - Duration::days(1))
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(released)
}

pub(super) async fn has_buffer_jobs(conn: &mut PgConnection, id: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM crossposts WHERE post_id=$1 AND mode='schedule'
         AND (status IN ('sending','queued','sent') OR remote_id IS NOT NULL))",
    )
    .bind(id)
    .fetch_one(conn)
    .await?)
}

/// Publishes one scheduled post now (held instead while the author may not post), like the
/// worker does at its due time. Returns whether it was published.
async fn release(
    tx: &mut PgConnection,
    id: &str,
    author: &str,
    visibility: &str,
    now: DateTime<Utc>,
) -> Result<bool> {
    let restricted: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM account_restrictions WHERE account_id=$1 AND
            (review_required OR suspended_until>$2 OR ($3='public' AND public_posts_until>$2)))",
    )
    .bind(author).bind(now).bind(visibility).fetch_one(&mut *tx).await?;
    if restricted {
        sqlx::query("UPDATE posts SET status='held' WHERE id=$1")
            .bind(id)
            .execute(&mut *tx)
            .await?;
        return Ok(false);
    }
    sqlx::query(
        "UPDATE posts SET status='published',scheduled_at=NULL,created_at=$2,
           sequence=nextval(pg_get_serial_sequence('posts','sequence')) WHERE id=$1",
    )
    .bind(id)
    .bind(now)
    .execute(&mut *tx)
    .await?;
    sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('post.created',$1)")
        .bind(id)
        .execute(&mut *tx)
        .await?;
    // Out at its time: it stays counted for this day; nothing is left to give back.
    sqlx::query("DELETE FROM scheduled_post_charges WHERE post_id=$1")
        .bind(id)
        .execute(&mut *tx)
        .await?;
    Ok(true)
}

/// "Post now" on a scheduled post (owner, 23 Dec 2026). Its Buffer jobs must be cancelled first
/// (the client sends them again as "now"), like for a new time. It then counts for today
/// instead of its planned day.
async fn publish_now(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let a = account(&mut tx, &a.id, true).await?;
    let visibility: String = sqlx::query_scalar(
        "SELECT visibility FROM posts WHERE id=$1 AND author_id=$2 AND status='scheduled' FOR UPDATE",
    )
    .bind(&id).bind(&a.id).fetch_optional(&mut *tx).await?
    .ok_or_else(|| ApiError::new(409, "scheduled_post_changed"))?;
    if has_buffer_jobs(&mut tx, &id).await? {
        return Err(ApiError::new(409, "scheduled_post_has_buffer_jobs"));
    }
    let usage = crate::quota::refund_scheduled(&mut tx, &id).await?;
    if !usage.is_empty() {
        crate::quota::charge_at(&mut tx, &s, &a, &usage, None).await?;
    }
    let published = release(&mut tx, &id, &a.id, &visibility, s.now()).await?;
    tx.commit().await?;
    Ok(Json(json!({"id":id,"status": if published { "published" } else { "held" }})))
}
