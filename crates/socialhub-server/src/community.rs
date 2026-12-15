//! Community membership (docs/specs/community-spaces-and-membership.md): admission with one
//! capacity check, approval requests, hidden memberships, removal and bans through the existing
//! MLS removal flow, and device-to-device history handover for new members.
//!
//! The server admits accounts to a community and to its channels' access lists. It never adds
//! anyone to an MLS group: a current member's device commits each add (like an invite-link join),
//! and the server only authorizes that commit. Removal marks the account as leaving every channel
//! (`pending_removal`), so it gets nothing from then on and the next sender's device commits the
//! removal with a fresh archive epoch whose grants exclude it; the channel takes no new messages
//! until then.
//!
//! History handover is end-to-end encrypted. The new member's device publishes a one-time public
//! key signed with its account key; a member device that holds the history seals the permitted
//! archive keys and the original sender-signed records to it. The server checks only metadata:
//! the channel, the admission interval, the destination device, the policy version, and that
//! every record is still retained and within the policy's bounds.
use crate::{
    api::ApiJson,
    chat::{active_member, ensure_admin},
    error::{ApiError, Result},
    limits::{self, Subject, Window},
    security::{self, canonical, exact, opaque_id, string, verify},
    state::{public, Account, AppState},
};
use axum::{
    extract::{DefaultBodyLimit, Path, State},
    http::HeaderMap,
    routing::{get, post, put},
    Json, Router,
};
use chrono::{DateTime, Duration, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::{FromRow, PgConnection};

/// Plain questions an admin may ask with a request, and the longest question and answer.
const MAX_QUESTIONS: usize = 5;
const QUESTION_CHARS: usize = 200;
const ANSWER_CHARS: usize = 500;
/// Open requests one community holds at most (a request reserves no place).
const MAX_OPEN_REQUESTS: i64 = 500;
/// How long a member device may work on a channel add or a history handover.
const LEASE_SECONDS: f64 = 60.0;
/// Most records one handover may name, and the largest sealed handover (canonical JSON bytes).
pub const MAX_HANDOVER_RECORDS: usize = 5_000;
pub const MAX_HANDOVER_BYTES: usize = 8 * 1024 * 1024;
/// A grant lives as long as the longest retained message it could carry.
const GRANT_DAYS: i64 = 30;
/// Joins and requests per account; communities created per account.
const JOINS: Window = Window::new(Some(5), Some(20), Some(50));
const CREATES: Window = Window::new(Some(3), Some(10), Some(20));
const LINK_REQUESTS: Window = Window::new(Some(10), Some(30), Some(60));
const MAX_LINKS: i64 = 20;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/communities", post(create))
        .route("/communities/{id}", get(view))
        .route("/communities/{id}/spaces", get(community_links))
        .route("/spaces/{space}/community-links", get(space_links))
        .route(
            "/communities/{id}/spaces/{space}",
            put(request_link).delete(remove_link),
        )
        .route(
            "/spaces/{space}/community-links/{id}/approve",
            post(approve_link),
        )
        .route("/communities/{id}/join", post(join))
        .merge(crate::community_review::router())
        .route("/communities/{id}/leave", post(leave))
        .route("/communities/{id}/membership", put(membership_write))
        .route("/communities/{id}/settings", put(settings_write))
        .route("/communities/{id}/members", get(members))
        .route("/communities/{id}/join-requests", get(requests))
        .route(
            "/communities/{id}/join-requests/{request_id}/approve",
            post(approve),
        )
        .route(
            "/communities/{id}/join-requests/{request_id}/decline",
            post(decline),
        )
        .route(
            "/communities/{id}/members/{account_id}/remove",
            post(remove),
        )
        .route("/communities/{id}/members/{account_id}/unban", post(unban))
        .route("/communities/{id}/members/{account_id}/role", put(role))
        .route("/me/communities", get(mine))
        .route("/people/{account_id}/communities", get(visible))
        .route(
            "/chats/{conversation_id}/community-adds/{account_id}/lease",
            post(add_lease),
        )
        .route("/communities/history", get(inbox))
        .route("/communities/history/lease", post(history_lease))
        .route("/communities/history/{grant_id}", get(handover))
        .route("/communities/history/{grant_id}/key", put(history_key))
        .route(
            "/communities/history/{grant_id}/seal",
            post(history_seal).layer(DefaultBodyLimit::max(MAX_HANDOVER_BYTES + 64 * 1024)),
        )
        .route("/communities/history/{grant_id}/ack", post(history_ack))
}

#[derive(FromRow, Clone)]
pub(crate) struct Community {
    id: String,
    title: String,
    description: String,
    owner_id: String,
    join_mode: String,
    questions: Value,
    history_policy: String,
    policy_version: i32,
}

pub(crate) async fn community(conn: &mut PgConnection, id: &str, lock: bool) -> Result<Community> {
    opaque_id(id)?;
    let sql = if lock {
        "SELECT id,title,description,owner_id,join_mode,questions,history_policy,policy_version FROM communities WHERE id=$1 FOR UPDATE"
    } else {
        "SELECT id,title,description,owner_id,join_mode,questions,history_policy,policy_version FROM communities WHERE id=$1"
    };
    sqlx::query_as(sql)
        .bind(id)
        .fetch_optional(conn)
        .await?
        .ok_or_else(ApiError::unavailable)
}

/// `(state, role, hidden)` of `account` in `community`.
async fn membership(
    conn: &mut PgConnection,
    community: &str,
    account: &str,
) -> Result<Option<(String, String, bool)>> {
    Ok(sqlx::query_as(
        "SELECT state,role,hidden FROM community_members WHERE community_id=$1 AND account_id=$2",
    )
    .bind(community)
    .bind(account)
    .fetch_optional(conn)
    .await?)
}

async fn active_count(conn: &mut PgConnection, community: &str) -> Result<i64> {
    Ok(sqlx::query_scalar(
        "SELECT count(*) FROM community_members WHERE community_id=$1 AND state='active'",
    )
    .bind(community)
    .fetch_one(conn)
    .await?)
}

/// The owner, or an active member an owner made admin.
async fn is_admin(conn: &mut PgConnection, c: &Community, account: &str) -> Result<bool> {
    if c.owner_id == account {
        return Ok(true);
    }
    Ok(matches!(
        membership(conn, &c.id, account).await?,
        Some((state, role, _)) if state == "active" && role == "admin"
    ))
}

pub(crate) async fn require_admin(
    conn: &mut PgConnection,
    c: &Community,
    account: &str,
) -> Result<()> {
    if is_admin(conn, c, account).await? {
        Ok(())
    } else {
        Err(ApiError::new(403, "admin_required"))
    }
}

/// The configured capacity: active accounts per community (500 by default).
fn capacity(s: &AppState) -> i64 {
    s.settings.limits.community_members as i64
}

async fn channels(conn: &mut PgConnection, community: &str) -> Result<Vec<String>> {
    // Locked in id order, the same order in every admission and removal.
    Ok(sqlx::query_scalar(
        "SELECT id FROM conversations WHERE community_id=$1 ORDER BY id FOR UPDATE",
    )
    .bind(community)
    .fetch_all(conn)
    .await?)
}

/// Admit `account` (the community row is locked): the one place that checks capacity, used by
/// open joins, approvals and unbans alike. An active member is returned unchanged, even at
/// capacity. Each channel gets a pending add that any member's device may commit.
async fn admit(
    s: &AppState,
    tx: &mut PgConnection,
    c: &Community,
    account: &str,
    backfill: bool,
) -> Result<()> {
    if matches!(membership(tx, &c.id, account).await?, Some((state, _, _)) if state == "active") {
        return Ok(());
    }
    if active_count(tx, &c.id).await? >= capacity(s) {
        return Err(ApiError::new(409, "community_full"));
    }
    let role = if account == c.owner_id {
        "owner"
    } else {
        "member"
    };
    let admitted: DateTime<Utc> = sqlx::query_scalar(
        "INSERT INTO community_members (community_id,account_id,state,role,admitted_at,ended_at,ended_by,backfill)
         VALUES ($1,$2,'active',$3,clock_timestamp(),NULL,NULL,$4)
         ON CONFLICT (community_id,account_id) DO UPDATE SET state='active',role=excluded.role,
           admitted_at=excluded.admitted_at,ended_at=NULL,ended_by=NULL,backfill=excluded.backfill
         RETURNING admitted_at",
    )
    .bind(&c.id)
    .bind(account)
    .bind(role)
    .bind(backfill)
    .fetch_one(&mut *tx)
    .await?;
    // History from join date: the next epoch in each channel must start after this instant.
    let cutover_done = c.history_policy != "from_join";
    for chat in channels(tx, &c.id).await? {
        if active_member(tx, &chat, account).await? {
            continue;
        }
        sqlx::query(
            "INSERT INTO community_channel_adds (conversation_id,account_id,admitted_at,cutover_done)
             VALUES ($1,$2,$3,$4)
             ON CONFLICT (conversation_id,account_id) DO UPDATE SET admitted_at=excluded.admitted_at,
               cutover_done=excluded.cutover_done,lease_device=NULL,lease_until=NULL",
        )
        .bind(&chat)
        .bind(account)
        .bind(admitted)
        .bind(cutover_done)
        .execute(&mut *tx)
        .await?;
    }
    sqlx::query(
        "UPDATE community_join_requests SET state='approved',decided_at=now(),answers='[]'::jsonb
          WHERE community_id=$1 AND account_id=$2 AND state='pending'",
    )
    .bind(&c.id)
    .bind(account)
    .execute(&mut *tx)
    .await?;
    Ok(())
}

/// End `account`'s membership (`left`, `removed` or `banned`; the community row is locked). It
/// stops receiving at once in every channel; each channel stays paused for new messages until a
/// remaining member's device commits the MLS removal with a fresh epoch that grants it nothing.
async fn end_membership(
    tx: &mut PgConnection,
    c: &Community,
    account: &str,
    state: &str,
    by: &str,
) -> Result<()> {
    sqlx::query(
        // An unban restores only someone who was a member when banned, never a stranger.
        "INSERT INTO community_members (community_id,account_id,state,role,ended_at,ended_by,restore_on_unban)
         VALUES ($1,$2,$3,'member',now(),$4,false)
         ON CONFLICT (community_id,account_id) DO UPDATE SET state=excluded.state,role='member',
           ended_at=now(),ended_by=excluded.ended_by,
           restore_on_unban=(community_members.state='active'
             OR (community_members.state='banned' AND community_members.restore_on_unban))",
    )
    .bind(&c.id)
    .bind(account)
    .bind(state)
    .bind(by)
    .execute(&mut *tx)
    .await?;
    let by_admin = state != "left";
    for chat in channels(tx, &c.id).await? {
        sqlx::query(
            "UPDATE conversation_members SET active=false,role='member',pending_removal=true,
               removed_by_admin=(removed_by_admin OR $3)
             WHERE conversation_id=$1 AND account_id=$2 AND active",
        )
        .bind(&chat)
        .bind(account)
        .bind(by_admin)
        .execute(&mut *tx)
        .await?;
        ensure_admin(tx, &chat).await?;
    }
    sqlx::query(
        "DELETE FROM community_channel_adds a USING conversations c
          WHERE c.id=a.conversation_id AND c.community_id=$1 AND a.account_id=$2",
    )
    .bind(&c.id)
    .bind(account)
    .execute(&mut *tx)
    .await?;
    // Nothing more is handed over to them, and nothing they were sealing is accepted.
    sqlx::query(
        "UPDATE community_history_grants SET state='cancelled',sealed=NULL,destination_key=NULL
          WHERE community_id=$1 AND account_id=$2 AND state IN ('queued','leased','sealed')",
    )
    .bind(&c.id)
    .bind(account)
    .execute(&mut *tx)
    .await?;
    sqlx::query(
        "UPDATE community_history_grants SET state='queued',holder_account_id=NULL,holder_device_id=NULL,lease_until=NULL
          WHERE community_id=$1 AND holder_account_id=$2 AND state='leased'",
    )
    .bind(&c.id)
    .bind(account)
    .execute(&mut *tx)
    .await?;
    sqlx::query(
        "UPDATE community_join_requests SET state='withdrawn',decided_at=now(),answers='[]'::jsonb
          WHERE community_id=$1 AND account_id=$2 AND state='pending'",
    )
    .bind(&c.id)
    .bind(account)
    .execute(&mut *tx)
    .await?;
    Ok(())
}

// ---- hooks for chat.rs -------------------------------------------------------------------

/// `account` was admitted and still waits to be added to `chat`'s MLS group: any member's device
/// may claim their key packages and commit the add.
pub(crate) async fn pending_add(
    conn: &mut PgConnection,
    chat: &str,
    account: &str,
) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM community_channel_adds a JOIN conversations c ON c.id=a.conversation_id
           JOIN community_members m ON m.community_id=c.community_id AND m.account_id=a.account_id AND m.state='active'
          WHERE a.conversation_id=$1 AND a.account_id=$2)",
    )
    .bind(chat)
    .bind(account)
    .fetch_one(conn)
    .await?)
}

/// `account` was admitted and waits to be added to a channel `viewer` is in: the viewer's devices
/// may list their key packages to add them.
pub(crate) async fn waits_in_channel_of(
    conn: &mut PgConnection,
    viewer: &str,
    account: &str,
) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM community_channel_adds a
           JOIN conversation_members v ON v.conversation_id=a.conversation_id AND v.account_id=$1 AND v.active
           JOIN conversations c ON c.id=a.conversation_id
           JOIN community_members m ON m.community_id=c.community_id AND m.account_id=a.account_id AND m.state='active'
          WHERE a.account_id=$2)",
    )
    .bind(viewer)
    .bind(account)
    .fetch_one(conn)
    .await?)
}

/// History from join date: a member was admitted since the channel's current epoch began, so
/// nothing may be encrypted before a fresh epoch (`409 pending_epoch_cutover`).
pub(crate) async fn cutover_pending(conn: &mut PgConnection, chat: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM community_channel_adds WHERE conversation_id=$1 AND NOT cutover_done)",
    )
    .bind(chat)
    .fetch_one(conn)
    .await?)
}

/// What `GET /chats/{id}` shows a channel's members: who waits to be added and whether a fresh
/// epoch is due first.
pub(crate) async fn channel_view(conn: &mut PgConnection, chat: &str) -> Result<Value> {
    let adds: Vec<Account> = sqlx::query_as(
        "SELECT a.* FROM accounts a JOIN community_channel_adds x ON x.account_id=a.id
           JOIN conversations c ON c.id=x.conversation_id
           JOIN community_members m ON m.community_id=c.community_id AND m.account_id=a.id AND m.state='active'
          WHERE x.conversation_id=$1 ORDER BY x.admitted_at, a.id LIMIT 50",
    )
    .bind(chat)
    .fetch_all(&mut *conn)
    .await?;
    Ok(json!({
        "community_adds": adds.iter().map(public).collect::<Vec<_>>(),
        "epoch_cutover": cutover_pending(conn, chat).await?,
    }))
}

/// After a commit with a fresh epoch in a community channel (the conversation row is locked):
/// the epoch cutover is done, and an added member's history handover is queued for each of
/// their enrolled devices. `added` is the account the commit added, `sequence` the commit's.
pub(crate) async fn after_epoch(
    conn: &mut PgConnection,
    chat: &str,
    added: Option<&str>,
    sequence: i32,
) -> Result<()> {
    sqlx::query("UPDATE community_channel_adds SET cutover_done=true WHERE conversation_id=$1")
        .bind(chat)
        .execute(&mut *conn)
        .await?;
    let Some(account) = added else {
        return Ok(());
    };
    let row: Option<(String, String, i32, DateTime<Utc>, bool)> = sqlx::query_as(
        "DELETE FROM community_channel_adds x USING conversations c, communities k, community_members m
          WHERE x.conversation_id=$1 AND x.account_id=$2 AND c.id=x.conversation_id
            AND k.id=c.community_id AND m.community_id=k.id AND m.account_id=x.account_id
          RETURNING k.id, k.history_policy, k.policy_version, x.admitted_at, m.backfill",
    )
    .bind(chat)
    .bind(account)
    .fetch_optional(&mut *conn)
    .await?;
    let Some((community, policy, version, admitted, backfill)) = row else {
        return Ok(());
    };
    if policy == "none" || !backfill {
        return Ok(());
    }
    queue_grants(
        conn, &community, chat, account, &policy, version, admitted, sequence,
    )
    .await
}

#[allow(clippy::too_many_arguments)]
async fn queue_grants(
    conn: &mut PgConnection,
    community: &str,
    chat: &str,
    account: &str,
    policy: &str,
    version: i32,
    admitted: DateTime<Utc>,
    before: i32,
) -> Result<()> {
    sqlx::query(&format!(
        "INSERT INTO community_history_grants
           (id,community_id,conversation_id,account_id,destination_device_id,policy,policy_version,admitted_at,before_sequence,expires_at)
         SELECT gen_random_uuid()::text, $1,$2,$3,d.mls_device_id,$4,$5,$6,$7,
                now() + interval '{GRANT_DAYS} days'
           FROM account_devices d
          WHERE d.account_id=$3 AND d.mls_device_id IS NOT NULL AND d.signed_out_at IS NULL
            AND d.last_seen_at > now() - interval '{} days'
         ON CONFLICT DO NOTHING",
        crate::relay::DEVICE_ACTIVE_DAYS
    ))
    .bind(community)
    .bind(chat)
    .bind(account)
    .bind(policy)
    .bind(version)
    .bind(admitted)
    .bind(before)
    .execute(conn)
    .await?;
    Ok(())
}

/// A new channel in a community: every active member who isn't in it yet waits to be added.
pub(crate) async fn channel_created(
    conn: &mut PgConnection,
    community: &str,
    chat: &str,
) -> Result<()> {
    sqlx::query(
        "INSERT INTO community_channel_adds (conversation_id,account_id,admitted_at,cutover_done)
         SELECT $2, m.account_id, m.admitted_at, true FROM community_members m
          WHERE m.community_id=$1 AND m.state='active'
            AND NOT EXISTS (SELECT 1 FROM conversation_members x WHERE x.conversation_id=$2 AND x.account_id=m.account_id AND x.active)
         ON CONFLICT DO NOTHING",
    )
    .bind(community)
    .bind(chat)
    .execute(conn)
    .await?;
    Ok(())
}

/// Most members of a community channel: the community's capacity instead of a group's.
pub(crate) fn channel_capacity(s: &AppState) -> usize {
    s.settings.limits.community_members
}

/// The account can create channels in `community` (its owner).
pub(crate) async fn can_create_channel(
    conn: &mut PgConnection,
    id: &str,
    account: &str,
) -> Result<bool> {
    let c = community(conn, id, true).await?;
    is_admin(conn, &c, account).await
}

/// Account deletion, first: lock the communities the account owns, in the order admissions and
/// removals use (community, then channels).
pub(crate) async fn lock_owned(conn: &mut PgConnection, account: &str) -> Result<()> {
    sqlx::query("SELECT id FROM communities WHERE owner_id=$1 ORDER BY id FOR UPDATE")
        .bind(account)
        .execute(conn)
        .await?;
    Ok(())
}

/// Account deletion: a community with other members stays. Its first admin (else the member
/// admitted first) becomes the owner; a community with no one else goes with the account.
pub(crate) async fn hand_over(conn: &mut PgConnection, account: &str) -> Result<()> {
    let owned: Vec<String> = sqlx::query_scalar("SELECT id FROM communities WHERE owner_id=$1")
        .bind(account)
        .fetch_all(&mut *conn)
        .await?;
    for community in owned {
        let next: Option<String> = sqlx::query_scalar(
            "SELECT account_id FROM community_members WHERE community_id=$1 AND state='active' AND account_id<>$2
              ORDER BY (role='admin') DESC, admitted_at, account_id LIMIT 1",
        )
        .bind(&community)
        .bind(account)
        .fetch_optional(&mut *conn)
        .await?;
        let Some(next) = next else { continue };
        sqlx::query("UPDATE communities SET owner_id=$2 WHERE id=$1")
            .bind(&community)
            .bind(&next)
            .execute(&mut *conn)
            .await?;
        sqlx::query(
            "UPDATE community_members SET role='owner' WHERE community_id=$1 AND account_id=$2",
        )
        .bind(&community)
        .bind(&next)
        .execute(&mut *conn)
        .await?;
    }
    Ok(())
}

/// Worker: grants past their time and leases nobody finished.
pub async fn maintain(conn: &mut PgConnection) -> Result<()> {
    sqlx::query(
        "UPDATE community_history_grants SET state='expired',sealed=NULL,destination_key=NULL
          WHERE expires_at<=now() AND state IN ('queued','leased','sealed')",
    )
    .execute(&mut *conn)
    .await?;
    sqlx::query(
        "DELETE FROM community_history_grants WHERE state IN ('delivered','cancelled','expired')
            AND created_at <= now() - interval '37 days'",
    )
    .execute(&mut *conn)
    .await?;
    sqlx::query(
        "DELETE FROM community_join_requests WHERE state<>'pending' AND decided_at <= now() - interval '7 days'",
    )
    .execute(&mut *conn)
    .await?;
    Ok(())
}

// ---- routes ------------------------------------------------------------------------------

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Create {
    id: String,
    title: String,
    #[serde(default)]
    space_id: Option<String>,
    #[serde(default)]
    space_ids: Vec<String>,
    #[serde(default)]
    description: String,
    #[serde(default)]
    join_mode: Option<String>,
}

/// Start a community (accounts). Its creator is the owner and first member.
async fn create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Create>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    opaque_id(&d.id)?;
    let title = d.title.split_whitespace().collect::<Vec<_>>().join(" ");
    if title.is_empty() || title.chars().count() > 80 {
        return Err(ApiError::invalid("invalid_community_title"));
    }
    let description = d.description.trim();
    let join_mode = d.join_mode.as_deref().unwrap_or("open");
    if description.chars().count() > 400 || !matches!(join_mode, "open" | "approval") {
        return Err(ApiError::invalid("invalid_community_settings"));
    }
    let mut spaces: std::collections::BTreeSet<_> = d.space_ids.iter().collect();
    spaces.extend(d.space_id.iter());
    if spaces.len() > MAX_LINKS as usize {
        return Err(ApiError::invalid("too_many_community_spaces"));
    }
    let mut tx = s.pool.begin().await?;
    if let Some((owner, old_title, old_description, old_mode)) =
        sqlx::query_as::<_, (String, String, String, String)>(
            "SELECT owner_id,title,description,join_mode FROM communities WHERE id=$1",
        )
        .bind(&d.id)
        .fetch_optional(&mut *tx)
        .await?
    {
        if owner != a.id
            || old_title != title
            || old_description != description
            || old_mode != join_mode
        {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
        return Ok(Json(json!({"id":d.id})));
    }
    // Hosting a community needs Plus or higher; joining stays free (owner decision, 14 Dec 2026).
    crate::quota::require_publishing(&mut tx, &s, &a, "community").await?;
    limits::check(
        &s,
        &[Subject {
            scope: "community-create",
            who: &a.id,
            window: &CREATES,
        }],
        "community_rate_limited",
    )
    .await?;
    sqlx::query(
        "INSERT INTO communities (id,title,owner_id,description,join_mode) VALUES ($1,$2,$3,$4,$5)",
    )
    .bind(&d.id)
    .bind(&title)
    .bind(&a.id)
    .bind(description)
    .bind(join_mode)
    .execute(&mut *tx)
    .await?;
    sqlx::query("INSERT INTO community_moderation_policies(community_id) VALUES ($1)")
        .bind(&d.id)
        .execute(&mut *tx)
        .await?;
    sqlx::query(
        "INSERT INTO community_members (community_id,account_id,state,role) VALUES ($1,$2,'active','owner')",
    )
    .bind(&d.id)
    .bind(&a.id)
    .execute(&mut *tx)
    .await?;
    for space in spaces {
        insert_link(
            &mut tx,
            &d.id,
            space,
            &a.id,
            d.space_id.as_ref() == Some(space),
        )
        .await?;
    }
    tx.commit().await?;
    Ok(Json(json!({"id":d.id})))
}

async fn space_owner(conn: &mut PgConnection, space: &str) -> Result<Option<String>> {
    opaque_id(space)?;
    sqlx::query_scalar("SELECT owner_id FROM spaces WHERE id=$1")
        .bind(space)
        .fetch_optional(conn)
        .await?
        .ok_or_else(ApiError::unavailable)
}

/// Caller holds the community lock or is creating the community in the same transaction.
async fn insert_link(
    conn: &mut PgConnection,
    id: &str,
    space: &str,
    actor: &str,
    official: bool,
) -> Result<()> {
    let owned = space_owner(conn, space).await?.as_deref() == Some(actor);
    let links: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM community_spaces WHERE community_id=$1 AND space_id<>$2",
    )
    .bind(id)
    .bind(space)
    .fetch_one(&mut *conn)
    .await?;
    if links >= MAX_LINKS {
        return Err(ApiError::invalid("too_many_community_spaces"));
    }
    sqlx::query(
        "INSERT INTO community_spaces (community_id,space_id,approved,official)
         VALUES ($1,$2,$3,$4) ON CONFLICT DO NOTHING",
    )
    .bind(id)
    .bind(space)
    .bind(owned)
    .bind(official && owned)
    .execute(conn)
    .await?;
    Ok(())
}

async fn community_links(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let viewer = if signed_in(&h) {
        Some(security::current_device(&s, &h).await?)
    } else {
        None
    };
    let mut conn = s.pool.acquire().await?;
    let c = community(&mut conn, &id, false).await?;
    let admin = match viewer {
        Some(a) => is_admin(&mut conn, &c, &a.id).await?,
        None => false,
    };
    let rows: Vec<Value> = sqlx::query_scalar(
        "SELECT jsonb_build_object('id',s.id,'title',s.title,'approved',l.approved,'official',l.official)
         FROM community_spaces l JOIN spaces s ON s.id=l.space_id AND s.hidden_at IS NULL
         WHERE l.community_id=$1 AND (l.approved OR $2) ORDER BY lower(s.title),s.id",
    )
    .bind(&id)
    .bind(admin)
    .fetch_all(&mut *conn)
    .await?;
    Ok(Json(json!({"spaces": rows})))
}

async fn space_links(
    State(s): State<AppState>,
    Path(space): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let actor = security::current(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    if space_owner(&mut conn, &space).await?.as_deref() != Some(&actor.id) {
        return Err(ApiError::new(403, "space_owner_required"));
    }
    let rows: Vec<Value> = sqlx::query_scalar(
        "SELECT jsonb_build_object('id',c.id,'title',c.title,'description',c.description,
                                  'approved',l.approved,'official',l.official)
         FROM community_spaces l JOIN communities c ON c.id=l.community_id
         WHERE l.space_id=$1 ORDER BY l.approved,lower(c.title),c.id",
    )
    .bind(&space)
    .fetch_all(&mut *conn)
    .await?;
    Ok(Json(json!({"communities": rows})))
}

async fn request_link(
    State(s): State<AppState>,
    Path((id, space)): Path<(String, String)>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let actor = security::current(&s, &h).await?;
    limits::check(
        &s,
        &[Subject {
            scope: "community-space-link",
            who: &actor.id,
            window: &LINK_REQUESTS,
        }],
        "community_rate_limited",
    )
    .await?;
    let mut tx = s.pool.begin().await?;
    let c = community(&mut tx, &id, true).await?;
    require_admin(&mut tx, &c, &actor.id).await?;
    insert_link(&mut tx, &id, &space, &actor.id, false).await?;
    tx.commit().await?;
    Ok(Json(json!({"linked": true})))
}

async fn approve_link(
    State(s): State<AppState>,
    Path((space, id)): Path<(String, String)>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let actor = security::current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    community(&mut tx, &id, true).await?;
    if space_owner(&mut tx, &space).await?.as_deref() != Some(&actor.id) {
        return Err(ApiError::new(403, "space_owner_required"));
    }
    let update = sqlx::query(
        "UPDATE community_spaces SET approved=true WHERE community_id=$1 AND space_id=$2",
    )
    .bind(&id)
    .bind(&space)
    .execute(&mut *tx)
    .await?;
    if update.rows_affected() == 0 {
        return Err(ApiError::unavailable());
    }
    tx.commit().await?;
    Ok(Json(json!({"approved": true})))
}

async fn remove_link(
    State(s): State<AppState>,
    Path((id, space)): Path<(String, String)>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let actor = security::current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let c = community(&mut tx, &id, true).await?;
    if space_owner(&mut tx, &space).await?.as_deref() != Some(&actor.id) {
        require_admin(&mut tx, &c, &actor.id).await?;
    }
    sqlx::query("DELETE FROM community_spaces WHERE community_id=$1 AND space_id=$2")
        .bind(&id)
        .bind(&space)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"removed": true})))
}

async fn accounts(
    conn: &mut PgConnection,
    ids: Vec<String>,
) -> Result<std::collections::HashMap<String, Account>> {
    let rows: Vec<Account> = sqlx::query_as("SELECT * FROM accounts WHERE id=ANY($1)")
        .bind(&ids)
        .fetch_all(conn)
        .await?;
    Ok(rows.into_iter().map(|a| (a.id.clone(), a)).collect())
}

fn signed_in(h: &HeaderMap) -> bool {
    h.contains_key("authorization")
}

/// The community as anyone sees it, plus the viewer's own membership or request.
async fn view(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let viewer = if signed_in(&h) {
        Some(security::current_device(&s, &h).await?)
    } else {
        None
    };
    let mut conn = s.pool.acquire().await?;
    let c = community(&mut conn, &id, false).await?;
    let count = active_count(&mut conn, &c.id).await?;
    let mut v = json!({
        "id": c.id, "title": c.title, "description": c.description, "members": count, "capacity": capacity(&s),
        "full": count >= capacity(&s), "join_mode": c.join_mode, "questions": c.questions,
        "history_policy": c.history_policy,
    });
    v["moderation"] = crate::community_review::policy_view(
        &mut conn,
        &s,
        &id,
        viewer.as_ref().map(|account| account.id.as_str()),
    )
    .await?;
    if let Some(a) = viewer {
        if let Some((state, role, hidden)) = membership(&mut conn, &c.id, &a.id).await? {
            v["membership"] = json!({"state":state,"role":role,"hidden":hidden});
        }
        let request: Option<(String, String)> = sqlx::query_as(
            "SELECT id,state FROM community_join_requests WHERE community_id=$1 AND account_id=$2
              ORDER BY created_at DESC LIMIT 1",
        )
        .bind(&c.id)
        .bind(&a.id)
        .fetch_optional(&mut *conn)
        .await?;
        if let Some((rid, state)) = request {
            v["request"] = json!({"id":rid,"state":state});
        }
        v["admin"] = json!(is_admin(&mut conn, &c, &a.id).await?);
    }
    Ok(Json(v))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Join {
    #[serde(default)]
    cloud_review_version: Option<i64>,
    #[serde(default)]
    answers: Vec<String>,
}

/// Join: an open community admits at once (within capacity); an approval community, or someone
/// an admin removed before, gets a pending request that reserves no place. A repeated join
/// returns the current state, even when the community is full.
async fn join(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Join>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let c = community(&mut tx, &id, true).await?;
    let current = membership(&mut tx, &c.id, &a.id).await?;
    match current.as_ref().map(|(state, _, _)| state.as_str()) {
        Some("active") => {
            if let Some(version) = d.cloud_review_version {
                crate::community_review::acknowledge_active(&mut tx, &id, &a.id, version).await?;
                tx.commit().await?;
            }
            return Ok(Json(json!({"state":"member"})));
        }
        Some("banned") => return Err(ApiError::new(403, "community_banned")),
        _ => {}
    }
    crate::community_review::check_join(&mut tx, &id, d.cloud_review_version).await?;
    if let Some(rid) = sqlx::query_scalar::<_, String>(
        "SELECT id FROM community_join_requests WHERE community_id=$1 AND account_id=$2 AND state='pending'",
    )
    .bind(&c.id)
    .bind(&a.id)
    .fetch_optional(&mut *tx)
    .await?
    {
        return Ok(Json(json!({"state":"pending","request_id":rid})));
    }
    limits::check(
        &s,
        &[Subject {
            scope: "community-join",
            who: &a.id,
            window: &JOINS,
        }],
        "community_join_rate_limited",
    )
    .await?;
    let removed = current.is_some_and(|(state, _, _)| state == "removed");
    if c.join_mode == "open" && !removed {
        admit(&s, &mut tx, &c, &a.id, true).await?;
        if let Some(version) = d.cloud_review_version {
            crate::community_review::acknowledge_active(&mut tx, &id, &a.id, version).await?;
        }
        tx.commit().await?;
        return Ok(Json(json!({"state":"member"})));
    }
    let questions = c.questions.as_array().map_or(0, Vec::len);
    if d.answers.len() != questions || d.answers.iter().any(|a| a.chars().count() > ANSWER_CHARS) {
        return Err(ApiError::invalid("invalid_answers"));
    }
    let open: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM community_join_requests WHERE community_id=$1 AND state='pending'",
    )
    .bind(&c.id)
    .fetch_one(&mut *tx)
    .await?;
    if open >= MAX_OPEN_REQUESTS {
        return Err(ApiError::new(429, "community_requests_busy"));
    }
    let rid = security::uid();
    sqlx::query("INSERT INTO community_join_requests (id,community_id,account_id,answers) VALUES ($1,$2,$3,$4)")
        .bind(&rid)
        .bind(&c.id)
        .bind(&a.id)
        .bind(json!(d.answers))
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"state":"pending","request_id":rid})))
}

async fn leave(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let c = community(&mut tx, &id, true).await?;
    if c.owner_id == a.id {
        return Err(ApiError::new(409, "owner_cannot_leave"));
    }
    match membership(&mut tx, &c.id, &a.id).await? {
        Some((state, _, _)) if state == "active" => {
            end_membership(&mut tx, &c, &a.id, "left", &a.id).await?;
        }
        _ => {
            sqlx::query(
                "UPDATE community_join_requests SET state='withdrawn',decided_at=now(),answers='[]'::jsonb
                  WHERE community_id=$1 AND account_id=$2 AND state='pending'",
            )
            .bind(&c.id)
            .bind(&a.id)
            .execute(&mut *tx)
            .await?;
        }
    }
    tx.commit().await?;
    Ok(Json(json!({"left":true})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct MembershipWrite {
    hidden: bool,
}

/// Privacy: hide this membership from the public listing and the profile.
async fn membership_write(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<MembershipWrite>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    opaque_id(&id)?;
    let changed = sqlx::query(
        "UPDATE community_members SET hidden=$3 WHERE community_id=$1 AND account_id=$2 AND state='active'",
    )
    .bind(&id)
    .bind(&a.id)
    .bind(d.hidden)
    .execute(&s.pool)
    .await?
    .rows_affected();
    if changed == 0 {
        return Err(ApiError::unavailable());
    }
    Ok(Json(json!({"hidden":d.hidden})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SettingsWrite {
    join_mode: String,
    #[serde(default)]
    questions: Vec<String>,
    history_policy: String,
}

/// Admins: approval and questions, and the history policy. A policy change bumps the version:
/// handovers not yet delivered are cancelled and queued again under the new policy (none: not
/// at all).
async fn settings_write(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<SettingsWrite>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    if !matches!(d.join_mode.as_str(), "open" | "approval")
        || !matches!(d.history_policy.as_str(), "full" | "from_join" | "none")
    {
        return Err(ApiError::invalid("invalid_community_settings"));
    }
    let questions: Vec<String> = d
        .questions
        .iter()
        .map(|q| q.split_whitespace().collect::<Vec<_>>().join(" "))
        .collect();
    if questions.len() > MAX_QUESTIONS
        || questions
            .iter()
            .any(|q| q.is_empty() || q.chars().count() > QUESTION_CHARS)
    {
        return Err(ApiError::invalid("invalid_community_questions"));
    }
    let mut tx = s.pool.begin().await?;
    let c = community(&mut tx, &id, true).await?;
    require_admin(&mut tx, &c, &a.id).await?;
    let version = if c.history_policy == d.history_policy {
        c.policy_version
    } else {
        c.policy_version + 1
    };
    sqlx::query("UPDATE communities SET join_mode=$2,questions=$3,history_policy=$4,policy_version=$5 WHERE id=$1")
        .bind(&c.id)
        .bind(&d.join_mode)
        .bind(json!(questions))
        .bind(&d.history_policy)
        .bind(version)
        .execute(&mut *tx)
        .await?;
    if version != c.policy_version {
        let open: Vec<(String, String, DateTime<Utc>, i32)> = sqlx::query_as(
            "UPDATE community_history_grants SET state='cancelled',sealed=NULL,destination_key=NULL
              WHERE community_id=$1 AND state IN ('queued','leased','sealed')
             RETURNING conversation_id, account_id, admitted_at, before_sequence",
        )
        .bind(&c.id)
        .fetch_all(&mut *tx)
        .await?;
        if d.history_policy != "none" {
            let mut seen = std::collections::HashSet::new();
            for (chat, account, admitted, before) in open {
                if seen.insert((chat.clone(), account.clone())) {
                    queue_grants(
                        &mut tx,
                        &c.id,
                        &chat,
                        &account,
                        &d.history_policy,
                        version,
                        admitted,
                        before,
                    )
                    .await?;
                }
            }
        }
    }
    tx.commit().await?;
    Ok(Json(
        json!({"join_mode":d.join_mode,"questions":questions,"history_policy":d.history_policy,"policy_version":version}),
    ))
}

/// Members see the visible members (and themselves); admins see everyone, hidden memberships,
/// bans and roles included, as moderation needs them.
async fn members(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let c = community(&mut conn, &id, false).await?;
    let admin = is_admin(&mut conn, &c, &a.id).await?;
    if !admin
        && !matches!(membership(&mut conn, &c.id, &a.id).await?, Some((state, _, _)) if state == "active")
    {
        return Err(ApiError::unavailable());
    }
    let rows: Vec<(String, String, String, bool, DateTime<Utc>)> = sqlx::query_as(
        "SELECT m.account_id, m.state, m.role, m.hidden, m.admitted_at FROM community_members m
          WHERE m.community_id=$1 AND (m.state='active' OR ($3 AND m.state='banned'))
            AND ($3 OR NOT m.hidden OR m.account_id=$2)
          ORDER BY m.admitted_at, m.account_id LIMIT 1000",
    )
    .bind(&c.id)
    .bind(&a.id)
    .bind(admin)
    .fetch_all(&mut *conn)
    .await?;
    let people = accounts(&mut conn, rows.iter().map(|r| r.0.clone()).collect()).await?;
    let mut out = vec![];
    for (account, state, role, hidden, admitted) in rows {
        let Some(person) = people.get(&account) else {
            continue;
        };
        let mut v = json!({"account":public(person),"role":role});
        if admin {
            v["state"] = json!(state);
            v["hidden"] = json!(hidden);
            v["admitted_at"] = json!(admitted.to_rfc3339());
        }
        out.push(v);
    }
    Ok(Json(json!({"members":out})))
}

/// Admins: pending requests with their answers (nobody else ever sees answers).
async fn requests(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let mut conn = s.pool.acquire().await?;
    let c = community(&mut conn, &id, false).await?;
    require_admin(&mut conn, &c, &a.id).await?;
    let rows: Vec<(String, String, Value, DateTime<Utc>)> = sqlx::query_as(
        "SELECT id, account_id, answers, created_at FROM community_join_requests
          WHERE community_id=$1 AND state='pending' ORDER BY created_at LIMIT 500",
    )
    .bind(&c.id)
    .fetch_all(&mut *conn)
    .await?;
    let people = accounts(&mut conn, rows.iter().map(|r| r.1.clone()).collect()).await?;
    let mut out = vec![];
    for (rid, account, answers, created) in rows {
        if let Some(person) = people.get(&account) {
            out.push(json!({"id":rid,"account":public(person),"answers":answers,"created_at":created.to_rfc3339()}));
        }
    }
    Ok(Json(
        json!({"requests":out,"questions":c.questions,"members":active_count(&mut conn,&c.id).await?,"capacity":capacity(&s)}),
    ))
}

async fn request_account(
    conn: &mut PgConnection,
    community: &str,
    request: &str,
) -> Result<String> {
    opaque_id(request)?;
    sqlx::query_scalar(
        "SELECT account_id FROM community_join_requests WHERE id=$1 AND community_id=$2 AND state='pending'",
    )
    .bind(request)
    .bind(community)
    .fetch_optional(conn)
    .await?
    .ok_or_else(ApiError::unavailable)
}

/// Approve: the same admission (and capacity check) as an open join. A full community keeps the
/// request pending.
async fn approve(
    State(s): State<AppState>,
    Path((id, rid)): Path<(String, String)>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let c = community(&mut tx, &id, true).await?;
    require_admin(&mut tx, &c, &a.id).await?;
    let account = request_account(&mut tx, &c.id, &rid).await?;
    if matches!(membership(&mut tx, &c.id, &account).await?, Some((state, _, _)) if state == "banned")
    {
        return Err(ApiError::new(403, "community_banned"));
    }
    admit(&s, &mut tx, &c, &account, true).await?;
    sqlx::query("UPDATE community_join_requests SET decided_by=$2 WHERE id=$1")
        .bind(&rid)
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"id":rid,"state":"approved"})))
}

async fn decline(
    State(s): State<AppState>,
    Path((id, rid)): Path<(String, String)>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let c = community(&mut tx, &id, true).await?;
    require_admin(&mut tx, &c, &a.id).await?;
    request_account(&mut tx, &c.id, &rid).await?;
    sqlx::query("UPDATE community_join_requests SET state='declined',decided_at=now(),decided_by=$2,answers='[]'::jsonb WHERE id=$1")
        .bind(&rid)
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"id":rid,"state":"declined"})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Remove {
    #[serde(default)]
    ban: bool,
}

/// Admins remove (or ban) someone. The owner can't be removed, and only the owner removes an
/// admin. A ban also applies to someone who isn't a member (they can't join or request).
async fn remove(
    State(s): State<AppState>,
    Path((id, account)): Path<(String, String)>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Remove>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    opaque_id(&account)?;
    let mut tx = s.pool.begin().await?;
    let c = community(&mut tx, &id, true).await?;
    require_admin(&mut tx, &c, &a.id).await?;
    if account == c.owner_id || account == a.id {
        return Err(ApiError::new(409, "invalid_membership_change"));
    }
    let current = membership(&mut tx, &c.id, &account).await?;
    if current
        .as_ref()
        .is_some_and(|(state, role, _)| state == "active" && role == "admin")
        && a.id != c.owner_id
    {
        return Err(ApiError::new(403, "owner_required"));
    }
    if current.is_none() {
        if !d.ban {
            return Err(ApiError::unavailable());
        }
        let exists: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE id=$1)")
            .bind(&account)
            .fetch_one(&mut *tx)
            .await?;
        if !exists {
            return Err(ApiError::unavailable());
        }
    }
    let state = if d.ban { "banned" } else { "removed" };
    end_membership(&mut tx, &c, &account, state, &a.id).await?;
    tx.commit().await?;
    Ok(Json(json!({"account_id":account,"state":state})))
}

/// Admins lift a ban: the account is admitted again (capacity permitting) without any history
/// backfill, so nothing from the ban interval reaches it.
async fn unban(
    State(s): State<AppState>,
    Path((id, account)): Path<(String, String)>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    opaque_id(&account)?;
    let mut tx = s.pool.begin().await?;
    let c = community(&mut tx, &id, true).await?;
    require_admin(&mut tx, &c, &a.id).await?;
    let restore: Option<bool> = sqlx::query_scalar(
        "SELECT restore_on_unban FROM community_members WHERE community_id=$1 AND account_id=$2 AND state='banned'",
    )
    .bind(&c.id)
    .bind(&account)
    .fetch_optional(&mut *tx)
    .await?;
    let state = match restore {
        None => return Err(ApiError::unavailable()),
        Some(true) => {
            admit(&s, &mut tx, &c, &account, false).await?;
            "active"
        }
        // Banned without being a member: the ban is lifted and nothing more.
        Some(false) => {
            sqlx::query(
                "UPDATE community_members SET state='left' WHERE community_id=$1 AND account_id=$2",
            )
            .bind(&c.id)
            .bind(&account)
            .execute(&mut *tx)
            .await?;
            "left"
        }
    };
    tx.commit().await?;
    Ok(Json(json!({"account_id":account,"state":state})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct RoleWrite {
    role: String,
}

/// The owner makes a member an admin, or an admin a member again.
async fn role(
    State(s): State<AppState>,
    Path((id, account)): Path<(String, String)>,
    h: HeaderMap,
    ApiJson(d): ApiJson<RoleWrite>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    opaque_id(&account)?;
    if !matches!(d.role.as_str(), "admin" | "member") {
        return Err(ApiError::invalid("invalid_role"));
    }
    let mut tx = s.pool.begin().await?;
    let c = community(&mut tx, &id, true).await?;
    if c.owner_id != a.id {
        return Err(ApiError::new(403, "owner_required"));
    }
    if account == c.owner_id {
        return Err(ApiError::new(409, "creator_stays_admin"));
    }
    let changed = sqlx::query(
        "UPDATE community_members SET role=$3 WHERE community_id=$1 AND account_id=$2 AND state='active'",
    )
    .bind(&c.id)
    .bind(&account)
    .bind(&d.role)
    .execute(&mut *tx)
    .await?
    .rows_affected();
    if changed == 0 {
        return Err(ApiError::unavailable());
    }
    tx.commit().await?;
    Ok(Json(json!({"account_id":account,"role":d.role})))
}

/// The account's own memberships (hidden ones included, for the privacy settings) and requests.
async fn mine(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let rows: Vec<(String, String, String, String, bool, DateTime<Utc>)> = sqlx::query_as(
        "SELECT c.id, c.title, m.state, m.role, m.hidden, m.admitted_at FROM community_members m
           JOIN communities c ON c.id=m.community_id
          WHERE m.account_id=$1 AND m.state IN ('active','banned') ORDER BY lower(c.title), c.id",
    )
    .bind(&a.id)
    .fetch_all(&s.pool)
    .await?;
    let requests: Vec<(String, String, String, Value, DateTime<Utc>)> = sqlx::query_as(
        "SELECT r.id, r.community_id, r.state, r.answers, r.created_at FROM community_join_requests r
          WHERE r.account_id=$1 ORDER BY r.created_at DESC LIMIT 100",
    )
    .bind(&a.id)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(json!({
        "communities": rows.into_iter().map(|(id,title,state,role,hidden,admitted)| json!({"id":id,"title":title,"state":state,"role":role,"hidden":hidden,"admitted_at":admitted.to_rfc3339()})).collect::<Vec<_>>(),
        "requests": requests.into_iter().map(|(id,community,state,answers,created)| json!({"id":id,"community_id":community,"state":state,"answers":answers,"created_at":created.to_rfc3339()})).collect::<Vec<_>>(),
    })))
}

/// What a profile shows: active memberships the person did not hide. Never answers or requests.
async fn visible(State(s): State<AppState>, Path(account): Path<String>) -> Result<Json<Value>> {
    opaque_id(&account)?;
    let rows: Vec<(String, String)> = sqlx::query_as(
        "SELECT c.id, c.title FROM community_members m JOIN communities c ON c.id=m.community_id
          WHERE m.account_id=$1 AND m.state='active' AND NOT m.hidden ORDER BY lower(c.title), c.id",
    )
    .bind(&account)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(json!({
        "communities": rows.into_iter().map(|(id,title)| json!({"id":id,"title":title})).collect::<Vec<_>>()
    })))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct DeviceLease {
    device_id: String,
}

/// A channel member's device takes a pending add for a minute (so two devices don't both claim
/// the new member's key packages). `409 community_add_leased` while another device holds it.
async fn add_lease(
    State(s): State<AppState>,
    Path((chat, account)): Path<(String, String)>,
    h: HeaderMap,
    ApiJson(d): ApiJson<DeviceLease>,
) -> Result<Json<Value>> {
    let a = security::current_device(&s, &h).await?;
    opaque_id(&account)?;
    opaque_id(&d.device_id)?;
    let mut tx = s.pool.begin().await?;
    crate::chat::member(&mut tx, &chat, &a.id, true).await?;
    if !pending_add(&mut tx, &chat, &account).await? {
        return Err(ApiError::unavailable());
    }
    let taken = sqlx::query(
        "UPDATE community_channel_adds SET lease_device=$3, lease_until=now() + make_interval(secs => $4)
          WHERE conversation_id=$1 AND account_id=$2
            AND (lease_until IS NULL OR lease_until < now() OR lease_device=$3)",
    )
    .bind(&chat)
    .bind(&account)
    .bind(&d.device_id)
    .bind(LEASE_SECONDS)
    .execute(&mut *tx)
    .await?
    .rows_affected();
    tx.commit().await?;
    if taken == 0 {
        return Err(ApiError::new(409, "community_add_leased"));
    }
    Ok(Json(json!({"leased":true})))
}

// ---- history handover --------------------------------------------------------------------

async fn session_device(s: &AppState, h: &HeaderMap, a: &Account) -> Result<String> {
    crate::relay::session_device(s, h, a)
        .await?
        .map(|(device, _)| device)
        .ok_or_else(|| ApiError::new(409, "device_required"))
}

#[derive(FromRow)]
struct Grant {
    id: String,
    community_id: String,
    conversation_id: String,
    account_id: String,
    destination_device_id: String,
    policy: String,
    policy_version: i32,
    admitted_at: DateTime<Utc>,
    before_sequence: i32,
    state: String,
    holder_account_id: Option<String>,
    holder_device_id: Option<String>,
    lease_until: Option<DateTime<Utc>>,
    destination_key: Option<Value>,
    record_ids: Vec<String>,
    epoch_ids: Vec<String>,
    sealed: Option<Value>,
    expires_at: DateTime<Utc>,
}
const GRANT_COLUMNS: &str = "id,community_id,conversation_id,account_id,destination_device_id,policy,policy_version,admitted_at,before_sequence,state,holder_account_id,holder_device_id,lease_until,destination_key,record_ids,epoch_ids,sealed,expires_at";

async fn grant(conn: &mut PgConnection, id: &str, lock: bool) -> Result<Grant> {
    opaque_id(id)?;
    let sql = format!(
        "SELECT {GRANT_COLUMNS} FROM community_history_grants WHERE id=$1{}",
        if lock { " FOR UPDATE" } else { "" }
    );
    sqlx::query_as(&sql)
        .bind(id)
        .fetch_optional(conn)
        .await?
        .ok_or_else(ApiError::unavailable)
}

impl Grant {
    fn view(&self) -> Value {
        json!({
            "id": self.id, "community_id": self.community_id, "conversation_id": self.conversation_id,
            "account_id": self.account_id, "destination_device_id": self.destination_device_id,
            "policy": self.policy, "policy_version": self.policy_version,
            "admitted_at": self.admitted_at.to_rfc3339(), "before_sequence": self.before_sequence,
            "state": self.state, "expires_at": self.expires_at.to_rfc3339(),
        })
    }
    /// Still deliverable: the member is active, the policy unchanged, the grant unexpired.
    async fn current(&self, conn: &mut PgConnection) -> Result<bool> {
        Ok(sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM communities c JOIN community_members m ON m.community_id=c.id
               WHERE c.id=$1 AND c.policy_version=$2 AND c.history_policy=$3
                 AND m.account_id=$4 AND m.state='active' AND m.admitted_at=$5) AND $6 > now()",
        )
        .bind(&self.community_id)
        .bind(self.policy_version)
        .bind(&self.policy)
        .bind(&self.account_id)
        .bind(self.admitted_at)
        .bind(self.expires_at)
        .fetch_one(conn)
        .await?)
    }
}

/// The records a grant permits: retained application messages of the channel before the add,
/// for History from join date only those from the admission on; never one hidden to its sender
/// or cleared for everyone. `(id, sequence, created_at, expires_at)`.
async fn permitted_records(
    conn: &mut PgConnection,
    g: &Grant,
    only: Option<&[String]>,
) -> Result<Vec<(String, i32, DateTime<Utc>, DateTime<Utc>)>> {
    Ok(sqlx::query_as(
        "SELECT x.id, x.sequence, x.created_at, x.expires_at FROM chat_send_log x
          WHERE x.conversation_id=$1 AND x.kind='application' AND x.sequence < $2
            AND x.expires_at > now() AND x.destination_id IS NULL
            AND ($3 = 'full' OR x.created_at >= $4)
            AND ($5::text[] IS NULL OR x.id = ANY($5))
            AND NOT EXISTS (SELECT 1 FROM chat_clears k WHERE k.conversation_id=x.conversation_id
                  AND (k.clear_sequence=x.sequence OR x.sequence<=k.through_sequence))
          ORDER BY x.sequence DESC LIMIT $6",
    )
    .bind(&g.conversation_id)
    .bind(g.before_sequence)
    .bind(&g.policy)
    .bind(g.admitted_at)
    .bind(only)
    .bind(MAX_HANDOVER_RECORDS as i64)
    .fetch_all(conn)
    .await?)
}

/// The archive epochs whose keys a grant permits: for History from join date only epochs that
/// began at or after the admission (the cutover guarantees one), so no key also opens earlier
/// history.
async fn permitted_epochs(conn: &mut PgConnection, g: &Grant) -> Result<Vec<String>> {
    Ok(sqlx::query_scalar(
        "SELECT id FROM chat_epochs WHERE conversation_id=$1
            AND ($2 = 'full' OR (created_at IS NOT NULL AND created_at >= $3)) ORDER BY id",
    )
    .bind(&g.conversation_id)
    .bind(&g.policy)
    .bind(g.admitted_at)
    .fetch_all(conn)
    .await?)
}

/// The destination device's view: handovers addressed to it that are still open.
async fn inbox(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let device = session_device(&s, &h, &a).await?;
    let mut conn = s.pool.acquire().await?;
    let rows: Vec<Grant> = sqlx::query_as(&format!(
        "SELECT {GRANT_COLUMNS} FROM community_history_grants
          WHERE account_id=$1 AND destination_device_id=$2 AND state IN ('queued','leased','sealed')
            AND expires_at > now() ORDER BY created_at LIMIT 200"
    ))
    .bind(&a.id)
    .bind(&device)
    .fetch_all(&mut *conn)
    .await?;
    let mut out = vec![];
    for g in rows {
        if !g.current(&mut conn).await? {
            continue;
        }
        let mut v = g.view();
        v["needs_key"] = json!(g.destination_key.is_none());
        out.push(v);
    }
    Ok(Json(json!({"grants":out})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct KeyWrite {
    packet: Value,
}

/// The destination device publishes its one-time public key, signed with its account key and
/// bound to this grant, its device and the policy version.
async fn history_key(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<KeyWrite>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let device = session_device(&s, &h, &a).await?;
    let mut tx = s.pool.begin().await?;
    let g = grant(&mut tx, &id, true).await?;
    if g.account_id != a.id || g.destination_device_id != device {
        return Err(ApiError::unavailable());
    }
    if g.state != "queued" || g.destination_key.is_some() || !g.current(&mut tx).await? {
        return Err(ApiError::new(409, "history_grant_unavailable"));
    }
    let m = &d.packet["message"];
    let public_key = string(m, "public_key")?;
    if !exact(&d.packet, &["message", "signature"])
        || *m
            != json!({"purpose":"community-history-key","grant_id":g.id,"conversation_id":g.conversation_id,
                "account_id":a.id,"destination_device_id":device,"policy_version":g.policy_version,"public_key":public_key})
        || public_key.len() > 4096
    {
        return Err(ApiError::invalid("invalid_history_key"));
    }
    verify(&a.signing_public_key, m, string(&d.packet, "signature")?)?;
    sqlx::query("UPDATE community_history_grants SET destination_key=$2 WHERE id=$1")
        .bind(&g.id)
        .bind(&d.packet)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"id":g.id})))
}

/// A history holder's device takes the oldest open handover in a channel it is in (not one for
/// its own account), for a minute. Returns what it may seal: the destination's signed key and
/// the permitted records and epochs. `204`-like `{grant: null}` when there is nothing to do.
async fn history_lease(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let device = session_device(&s, &h, &a).await?;
    let mut tx = s.pool.begin().await?;
    let found: Option<Grant> = sqlx::query_as(&format!(
        "SELECT {} FROM community_history_grants g
          WHERE g.state IN ('queued','leased') AND (g.state='queued' OR g.lease_until < now())
            AND g.destination_key IS NOT NULL AND g.account_id <> $1 AND g.expires_at > now()
            AND EXISTS (SELECT 1 FROM conversation_members m WHERE m.conversation_id=g.conversation_id
                  AND m.account_id=$1 AND m.active)
            AND EXISTS (SELECT 1 FROM community_members m WHERE m.community_id=g.community_id
                  AND m.account_id=$1 AND m.state='active')
          ORDER BY g.created_at LIMIT 1 FOR UPDATE SKIP LOCKED",
        GRANT_COLUMNS
            .split(',')
            .map(|c| format!("g.{c}"))
            .collect::<Vec<_>>()
            .join(",")
    ))
    .bind(&a.id)
    .fetch_optional(&mut *tx)
    .await?;
    let Some(g) = found else {
        return Ok(Json(json!({"grant":null})));
    };
    if !g.current(&mut tx).await? {
        sqlx::query("UPDATE community_history_grants SET state='cancelled',destination_key=NULL WHERE id=$1")
            .bind(&g.id)
            .execute(&mut *tx)
            .await?;
        tx.commit().await?;
        return Ok(Json(json!({"grant":null,"retry":true})));
    }
    sqlx::query(
        "UPDATE community_history_grants SET state='leased',holder_account_id=$2,holder_device_id=$3,
           lease_until=now() + make_interval(secs => $4),attempts=attempts+1 WHERE id=$1",
    )
    .bind(&g.id)
    .bind(&a.id)
    .bind(&device)
    .bind(LEASE_SECONDS)
    .execute(&mut *tx)
    .await?;
    let records = permitted_records(&mut tx, &g, None).await?;
    let epochs = permitted_epochs(&mut tx, &g).await?;
    let destination: Account = sqlx::query_as("SELECT * FROM accounts WHERE id=$1")
        .bind(&g.account_id)
        .fetch_one(&mut *tx)
        .await?;
    tx.commit().await?;
    let mut v = g.view();
    v["destination_key"] = g.destination_key.clone().unwrap_or(Value::Null);
    Ok(Json(json!({
        "grant": v,
        "destination": public(&destination),
        "records": records.into_iter().map(|(id,seq,created,expires)| json!({"id":id,"sequence":seq,"created_at":created.to_rfc3339(),"expires_at":expires.to_rfc3339()})).collect::<Vec<_>>(),
        "epochs": epochs,
    })))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Seal {
    record_ids: Vec<String>,
    epoch_ids: Vec<String>,
    sealed: Value,
}

/// The holder stores the sealed handover. Every named record must still be permitted (retained,
/// before the add, inside the interval for History from join date) and every epoch key allowed;
/// the handover expires with the earliest record it carries.
async fn history_seal(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Seal>,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let device = session_device(&s, &h, &a).await?;
    if d.record_ids.len() > MAX_HANDOVER_RECORDS
        || d.epoch_ids.len() > MAX_HANDOVER_RECORDS
        || !d.sealed.is_object()
        || canonical(&d.sealed).len() > MAX_HANDOVER_BYTES
    {
        return Err(ApiError::invalid("invalid_history_handover"));
    }
    for v in d.record_ids.iter().chain(&d.epoch_ids) {
        opaque_id(v)?;
    }
    let mut tx = s.pool.begin().await?;
    let g = grant(&mut tx, &id, true).await?;
    if g.state != "leased"
        || g.holder_account_id.as_deref() != Some(a.id.as_str())
        || g.holder_device_id.as_deref() != Some(device.as_str())
        || g.lease_until
            .is_none_or(|t| t < Utc::now() - Duration::seconds(5))
    {
        return Err(ApiError::new(409, "history_lease_lost"));
    }
    if !g.current(&mut tx).await?
        || !active_member(&mut tx, &g.conversation_id, &a.id).await?
        || !active_member(&mut tx, &g.conversation_id, &g.account_id).await?
    {
        return Err(ApiError::new(409, "history_grant_unavailable"));
    }
    let mut unique = d.record_ids.clone();
    unique.sort();
    unique.dedup();
    let records = permitted_records(&mut tx, &g, Some(&unique)).await?;
    if records.len() != unique.len() || unique.len() != d.record_ids.len() {
        return Err(ApiError::new(403, "history_record_not_permitted"));
    }
    let epochs = permitted_epochs(&mut tx, &g).await?;
    if d.epoch_ids.iter().any(|e| !epochs.contains(e)) {
        return Err(ApiError::new(403, "history_epoch_not_permitted"));
    }
    let expires = records
        .iter()
        .map(|r| r.3)
        .min()
        .map_or(g.expires_at, |e| e.min(g.expires_at));
    sqlx::query(
        "UPDATE community_history_grants SET state='sealed',sealed=$2,record_ids=$3,epoch_ids=$4,
           expires_at=$5,lease_until=NULL WHERE id=$1",
    )
    .bind(&g.id)
    .bind(&d.sealed)
    .bind(&d.record_ids)
    .bind(&d.epoch_ids)
    .bind(expires)
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(Json(
        json!({"id":g.id,"state":"sealed","expires_at":expires.to_rfc3339()}),
    ))
}

/// The destination device fetches its sealed handover and who sealed it.
async fn handover(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let device = session_device(&s, &h, &a).await?;
    let mut conn = s.pool.acquire().await?;
    let g = grant(&mut conn, &id, false).await?;
    if g.account_id != a.id || g.destination_device_id != device {
        return Err(ApiError::unavailable());
    }
    if g.state != "sealed" || !g.current(&mut conn).await? {
        return Err(ApiError::new(409, "history_grant_unavailable"));
    }
    let holder: Account = sqlx::query_as("SELECT * FROM accounts WHERE id=$1")
        .bind(g.holder_account_id.as_deref().unwrap_or(""))
        .fetch_optional(&mut *conn)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    let mut v = g.view();
    v["record_ids"] = json!(g.record_ids);
    v["epoch_ids"] = json!(g.epoch_ids);
    v["holder_device_id"] = json!(g.holder_device_id);
    v["destination_key"] = g.destination_key.clone().unwrap_or(Value::Null);
    Ok(Json(
        json!({"grant":v,"sealed":g.sealed,"holder":public(&holder)}),
    ))
}

/// The destination stored the history durably: the server drops the sealed copy.
async fn history_ack(
    State(s): State<AppState>,
    Path(id): Path<String>,
    h: HeaderMap,
) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let device = session_device(&s, &h, &a).await?;
    let mut tx = s.pool.begin().await?;
    let g = grant(&mut tx, &id, true).await?;
    if g.account_id != a.id || g.destination_device_id != device {
        return Err(ApiError::unavailable());
    }
    if g.state == "sealed" {
        sqlx::query("UPDATE community_history_grants SET state='delivered',sealed=NULL,destination_key=NULL WHERE id=$1")
            .bind(&g.id)
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await?;
    Ok(Json(json!({"id":g.id,"state":"delivered"})))
}
