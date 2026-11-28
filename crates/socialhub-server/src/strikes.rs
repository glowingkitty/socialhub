//! Strikes for public posts the automatic check rejects (docs/specs/posting.md "Strikes").
//!
//! Each strike counts for `strike_days` (default 30, rolling). One active strike is a warning;
//! two pause public posting for `public_block_days` (7); three suspend the account for
//! `suspension_days` (30): no posts or replies of any audience and no new connection requests,
//! and the admin is emailed. Met and close-friends posts never create strikes.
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

type When = Option<DateTime<Utc>>;
type StrikeRow = (String, String, String, DateTime<Utc>, DateTime<Utc>);

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/me/moderation", get(mine))
        .route("/development/clock", post(dev_clock))
}

fn ts(d: Option<DateTime<Utc>>) -> Value {
    d.map(|d| json!(d.to_rfc3339())).unwrap_or(Value::Null)
}

/// An account's strikes and restrictions, as the composer shows them.
pub async fn standing(c: &mut PgConnection, s: &AppState, account: &str) -> Result<Value> {
    let now = s.now();
    let strikes: Vec<StrikeRow> = sqlx::query_as(
        "SELECT id,category,reason,created_at,expires_at FROM strikes WHERE account_id=$1 AND revoked_at IS NULL AND expires_at>$2 ORDER BY created_at",
    )
    .bind(account)
    .bind(now)
    .fetch_all(&mut *c)
    .await?;
    let r: Option<(When, When)> = sqlx::query_as(
        "SELECT public_posts_until,suspended_until FROM account_restrictions WHERE account_id=$1",
    )
    .bind(account)
    .fetch_optional(&mut *c)
    .await?;
    let (public_until, suspended_until) = r.unwrap_or((None, None));
    let public_until = public_until.filter(|t| *t > now);
    let suspended_until = suspended_until.filter(|t| *t > now);
    let n = strikes.len();
    Ok(json!({
        "active_strikes": n,
        "strikes": strikes.iter().map(|(id, category, reason, at, until)| json!({"id":id,"category":category,"reason":reason,"created_at":at.to_rfc3339(),"expires_at":until.to_rfc3339()})).collect::<Vec<_>>(),
        "public_posts_until": ts(public_until),
        "suspended_until": ts(suspended_until),
        // What one more rejected public post would lead to.
        "next": match n { 0 => "warning", 1 => "public_pause", _ => "suspension" },
    }))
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
    let r: Option<(When, When)> = sqlx::query_as(
        "SELECT public_posts_until,suspended_until FROM account_restrictions WHERE account_id=$1",
    )
    .bind(&a.id)
    .fetch_optional(&s.pool)
    .await?;
    let Some((public_until, suspended_until)) = r else {
        return Ok(());
    };
    if suspended_until.is_some_and(|t| t > now) {
        return Err(ApiError::new(403, "account_suspended"));
    }
    if public && public_until.is_some_and(|t| t > now) {
        return Err(ApiError::new(403, "public_posting_paused"));
    }
    Ok(())
}

/// Refuse new connection requests while suspended.
pub async fn check_not_suspended(s: &AppState, a: &Account) -> Result<()> {
    let until: Option<Option<DateTime<Utc>>> =
        sqlx::query_scalar("SELECT suspended_until FROM account_restrictions WHERE account_id=$1")
            .bind(&a.id)
            .fetch_optional(&s.pool)
            .await?;
    if until.flatten().is_some_and(|t| t > s.now()) {
        return Err(ApiError::new(403, "account_suspended"));
    }
    Ok(())
}

/// author, header, payload, created_at and (for an edit) the published version it replaces.
type PendingRow = (String, Value, Value, DateTime<Utc>, Option<Value>);

/// Move a pending public post the check rejected out of the posts tables into the admin-only
/// record, give the author a strike and apply its consequence. Returns the author's standing.
pub async fn reject_post(s: &AppState, post_id: &str, verdict: &Verdict) -> Result<Value> {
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
    let (standing, suspended) = add_strike(
        &mut tx,
        s,
        &author,
        Some(post_id),
        &verdict.category,
        &verdict.reason,
    )
    .await?;
    tx.commit().await?;
    after_strike(s, &author, &standing, suspended).await;
    Ok(standing)
}

/// Give an account a strike (for a rejected public post, or a rejected public interest tag when
/// `post_id` is `None`) and apply its consequence: the second active strike pauses public
/// posting, the third suspends the account. Returns the standing and whether it is suspended
/// now; the caller commits and then calls [`after_strike`].
pub async fn add_strike(
    tx: &mut PgConnection,
    s: &AppState,
    account: &str,
    post_id: Option<&str>,
    category: &str,
    reason: &str,
) -> Result<(Value, bool)> {
    let now = s.now();
    let m = &s.settings.moderation;
    sqlx::query("INSERT INTO strikes(id,account_id,post_id,category,reason,created_at,expires_at)VALUES($1,$2,$3,$4,$5,$6,$7)")
        .bind(uuid::Uuid::new_v4().to_string()).bind(account).bind(post_id).bind(category).bind(reason)
        .bind(now).bind(now + Duration::days(m.strike_days))
        .execute(&mut *tx).await?;
    let active: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM strikes WHERE account_id=$1 AND revoked_at IS NULL AND expires_at>$2",
    )
    .bind(account)
    .bind(now)
    .fetch_one(&mut *tx)
    .await?;
    let mut suspended = false;
    if active == 2 {
        sqlx::query("INSERT INTO account_restrictions(account_id,public_posts_until,updated_at)VALUES($1,$2,$3) ON CONFLICT(account_id) DO UPDATE SET public_posts_until=greatest(account_restrictions.public_posts_until,excluded.public_posts_until),updated_at=excluded.updated_at")
            .bind(account).bind(now + Duration::days(m.public_block_days)).bind(now)
            .execute(&mut *tx).await?;
    } else if active >= 3 {
        suspended = true;
        sqlx::query("INSERT INTO account_restrictions(account_id,suspended_until,updated_at)VALUES($1,$2,$3) ON CONFLICT(account_id) DO UPDATE SET suspended_until=greatest(account_restrictions.suspended_until,excluded.suspended_until),updated_at=excluded.updated_at")
            .bind(account).bind(now + Duration::days(m.suspension_days)).bind(now)
            .execute(&mut *tx).await?;
    }
    Ok((standing(tx, s, account).await?, suspended))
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
    let subject = format!("{}: account suspended for review", s.settings.product_name);
    let body = format!(
        "An account reached three strikes within {} days and is suspended until {}.\n\nAccount: {} (@{})\n\nStrikes:\n{}\nReview on the server:\n  socialhub-server moderation account {}\n  socialhub-server moderation strike-remove <strike id> --note \"…\"\n  socialhub-server moderation lift {}\n  socialhub-server moderation extend {} --days <n>\n",
        s.settings.moderation.strike_days,
        standing["suspended_until"].as_str().unwrap_or("?"),
        account,
        username.as_deref().unwrap_or("?"),
        history,
        account,
        account,
        account,
    );
    let id = uuid::Uuid::new_v4().to_string();
    crate::api::deliver_email(
        s,
        &to,
        &subject,
        &body,
        &id,
        json!({"email":to,"subject":subject,"body":body,"kind":"suspension","account":account}),
    )
    .await
}

/// Maintenance: delete rejected-post records past retention whose strike and the author's
/// suspension have ended. Their media then expire with the other unreferenced uploads.
pub async fn expire_rejected(s: &AppState, tx: &mut PgConnection) -> Result<u64> {
    let now = s.now();
    let cutoff = now - Duration::days(s.settings.moderation.rejected_retention_days);
    Ok(sqlx::query(
        "DELETE FROM rejected_posts r WHERE r.rejected_at<$1
           AND NOT EXISTS (SELECT 1 FROM strikes t WHERE t.post_id=r.id AND t.revoked_at IS NULL AND t.expires_at>$2)
           AND NOT EXISTS (SELECT 1 FROM account_restrictions x WHERE x.account_id=r.account_id AND x.suspended_until>$2)",
    )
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
    Ok(sqlx::query_scalar("SELECT json_build_object('account',a.id,'username',a.username,'suspended_until',r.suspended_until,'public_posts_until',r.public_posts_until,'active_strikes',(SELECT count(*) FROM strikes t WHERE t.account_id=a.id AND t.revoked_at IS NULL AND t.expires_at>$1)) FROM account_restrictions r JOIN accounts a ON a.id=r.account_id WHERE r.suspended_until>$1 OR r.public_posts_until>$1 ORDER BY r.updated_at DESC")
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
    let now = s.now();
    let active: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM strikes WHERE account_id=$1 AND revoked_at IS NULL AND expires_at>$2",
    )
    .bind(&account)
    .bind(now)
    .fetch_one(&s.pool)
    .await?;
    // Fewer strikes than the threshold: lift what no longer applies.
    if active < 3 {
        sqlx::query("UPDATE account_restrictions SET suspended_until=NULL,updated_at=$2 WHERE account_id=$1")
            .bind(&account).bind(now).execute(&s.pool).await?;
    }
    if active < 2 {
        sqlx::query("UPDATE account_restrictions SET public_posts_until=NULL,updated_at=$2 WHERE account_id=$1")
            .bind(&account).bind(now).execute(&s.pool).await?;
    }
    let mut c = s.pool.acquire().await?;
    standing(&mut c, s, &account)
        .await
        .map_err(|e| anyhow::anyhow!(e.detail))
}

/// Lift a suspension (and a public-posting pause) now.
pub async fn lift(s: &AppState, who: &str, note: &str) -> anyhow::Result<Value> {
    let id = resolve(s, who).await?;
    sqlx::query("UPDATE account_restrictions SET suspended_until=NULL,public_posts_until=NULL,note=$2,updated_at=$3 WHERE account_id=$1")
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
    sqlx::query("INSERT INTO account_restrictions(account_id,suspended_until,note,updated_at)VALUES($1,$2+make_interval(days=>$3),$4,$2) ON CONFLICT(account_id) DO UPDATE SET suspended_until=greatest(coalesce(account_restrictions.suspended_until,$2),$2)+make_interval(days=>$3),note=$4,updated_at=$2")
        .bind(&id).bind(now).bind(days as i32).bind(note).execute(&s.pool).await?;
    let mut c = s.pool.acquire().await?;
    standing(&mut c, s, &id)
        .await
        .map_err(|e| anyhow::anyhow!(e.detail))
}
