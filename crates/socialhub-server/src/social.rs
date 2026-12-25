use crate::{
    api::{ApiJson, ApiQuery as Query},
    error::{ApiError, Result},
    limits::ClientIp,
    security::*,
    state::{paid, public, Account, AppState},
};
use axum::{
    extract::{Path, State},
    http::HeaderMap,
    routing::{delete, get, post, put},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sqlx::{FromRow, PgConnection, Row};
use std::collections::{HashMap, HashSet};
#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct SignedPacket {
    pub message: Value,
    pub signature: String,
}
impl SignedPacket {
    pub(crate) fn validate(&self) -> Result<()> {
        if self.signature.len() > 128 || !self.message.is_object() {
            return Err(ApiError::invalid("invalid_request"));
        }
        Ok(())
    }
    pub(crate) fn value(&self) -> Value {
        json!({"message":self.message,"signature":self.signature})
    }
}
#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct EpochCreate {
    id: String,
    kind: String,
    expected_version: i32,
    owner_envelope: Value,
    signature: String,
    #[serde(default)]
    grants: Vec<SignedPacket>,
    /// SHA-256 commitment to the audience key, so a recipient can tell the real key from a
    /// decoy (required for close friends; every met connection gets a close-friends packet).
    #[serde(default)]
    key_check: Option<String>,
    /// The previous version's key sealed under this one (close friends: earlier posts stay
    /// readable for a newly promoted friend). Omitted when history is not shared.
    #[serde(default)]
    previous: Option<Value>,
    /// Every grant of this version is hybrid post-quantum (grant v2). Signed in the manifest,
    /// so the author's other devices skip the PQ catch-up rotation (docs/reports/post-quantum.md).
    #[serde(default)]
    pq: Option<bool>,
}
#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct PostCreate {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    schedule_at: Option<chrono::DateTime<chrono::Utc>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    schedule_audience: Option<EpochCreate>,
    header: Value,
    signature: String,
    notice_signature: String,
    payload: Value,
    #[serde(default)]
    wrapped_key: Option<Value>,
    /// Encrypted media objects (and previews) the private post's encrypted body references.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    media_refs: Vec<String>,
    /// Private events for specifically invited connections: the content key sealed to each.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    invites: Vec<crate::gatherings::Invite>,
    /// A public event whose address only people who sign up see: the exact place, whose digest
    /// the signed payload carries (docs/specs/events-projects.md "Address and sign-ups").
    #[serde(default, skip_serializing_if = "Option::is_none")]
    hidden_place: Option<Value>,
    /// Private events: whether sign-ups need approval and answers (the payload is encrypted).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    signup: Option<crate::gatherings::SignupPolicy>,
    /// What the post counts against the quotas, as the client declares it for what the server
    /// cannot see: the number of media items of a private post. Clamped to what the post can
    /// hold; see `post_usage`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    usage: Option<PostUsage>,
    /// Public posts: whether the post is a paid partnership (shown to every reader). Met and
    /// close-friends posts carry the label inside their encrypted body instead.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    paid_partnership: Option<bool>,
    /// Comments: the commenter's preview sealed to each of the root post author's devices
    /// (docs/specs/push-notifications.md). Outside the signature and the idempotency hash; never
    /// stored.
    #[serde(default, skip_serializing)]
    previews: Option<crate::notifications::Previews>,
}
#[derive(Deserialize, Serialize, Default, Clone, Copy)]
#[serde(deny_unknown_fields)]
struct PostUsage {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    media_items: Option<u64>,
    /// Sent by clients for the video allowances that were dropped (owner decisions, 23 Dec 2026).
    /// Still accepted (it is part of the request and its idempotency hash), no longer counted.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    video_minutes: Option<u64>,
    /// Likewise accepted and ignored: videos now count as media (public: `video_units`).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    videos: Option<u64>,
}
/// Characters of post text (owner decision, 29 Nov 2026: Instagram's caption limit). Public text is
/// checked here; a private post's text is encrypted, so the client core enforces it.
pub(crate) const MAX_POST_TEXT: usize = 2200;
/// What a request is counted as (docs/specs/subscriptions.md "Accounting rules").
#[derive(Clone, Copy, PartialEq, Eq)]
enum Counted {
    /// A new root post: one `posts` whatever its audience and media, plus its media.
    NewPost,
    /// A reply (comment): `public_posts` or `private_posts`, never `posts`.
    Reply,
    /// A private post made public: only its media, as public units, at that moment.
    MadePublic,
}
/// The quota charges of a post (docs/specs/subscriptions.md "Accounting rules"). Public media
/// are known: a photo is `photo_units`, a video `video_units`. A private post's body is
/// encrypted, so its item count is the client's word, bounded by its media references (each item
/// counts once, photo or video; the upload bytes are counted separately). The 3-minute video limit
/// is the clients'; minutes no longer count anywhere.
fn post_usage(
    d: &PostCreate,
    public: bool,
    counted: Counted,
    q: &crate::limits::Quotas,
) -> Vec<(crate::limits::Metric, u64)> {
    use crate::limits::Metric;
    let declared = d.usage.unwrap_or_default();
    let mut usage = match counted {
        Counted::NewPost => vec![(Metric::Posts, 1)],
        Counted::Reply if public => vec![(Metric::PublicPosts, 1)],
        Counted::Reply => vec![(Metric::PrivatePosts, 1)],
        Counted::MadePublic => vec![],
    };
    if public {
        let items = d.payload["media"]
            .as_array()
            .map(Vec::as_slice)
            .unwrap_or(&[]);
        let videos = items
            .iter()
            .filter(|m| m["mime"].as_str().is_some_and(|t| t.starts_with("video/")))
            .count() as u64;
        let photos = items.len() as u64 - videos;
        usage.push((
            Metric::PublicMedia,
            photos * q.photo_units + videos * q.video_units,
        ));
    } else {
        let refs = d.media_refs.len() as u64;
        let items = declared
            .media_items
            .unwrap_or(refs)
            .clamp(refs.min(1), refs);
        usage.push((Metric::PrivateMedia, items));
    }
    usage
}
#[derive(Deserialize)]
struct GrantQuery {
    epoch_ids: String,
}
#[derive(Deserialize)]
struct LinkQuery {
    /// Up to 100 comma-separated connection ids; without it, every link.
    peer_ids: Option<String>,
}
#[derive(Deserialize)]
pub(crate) struct Page {
    pub(crate) before: Option<i64>,
    #[serde(default = "thirty")]
    pub(crate) limit: i64,
}
fn thirty() -> i64 {
    30
}
#[derive(FromRow)]
pub(crate) struct Connection {
    pub(crate) peer_id: String,
    active: bool,
    pub(crate) min_met_version: i32,
    pub(crate) min_close_version: i32,
}
#[derive(FromRow)]
pub(crate) struct Epoch {
    frozen_for: Option<String>,
    pub(crate) id: String,
    pub(crate) owner_id: String,
    pub(crate) kind: String,
    pub(crate) version: i32,
    owner_envelope: Value,
    signed_manifest: Value,
}
impl Epoch {
    fn value(&self) -> Value {
        json!({"id":self.id,"kind":self.kind,"version":self.version,"owner_envelope":self.owner_envelope,"manifest":self.signed_manifest})
    }
}
#[derive(FromRow)]
pub(crate) struct Post {
    pub(crate) scheduled_at: Option<chrono::DateTime<chrono::Utc>>,
    pub(crate) id: String,
    pub(crate) sequence: i64,
    pub(crate) author_id: String,
    pub(crate) parent_id: Option<String>,
    pub(crate) root_id: String,
    pub(crate) epoch_id: Option<String>,
    pub(crate) visibility: String,
    pub(crate) header: Value,
    signature: String,
    notice_signature: String,
    pub(crate) payload: Value,
    wrapped_key: Option<Value>,
    pub(crate) status: String,
    request_hash: String,
    pub(crate) created_at: chrono::DateTime<chrono::Utc>,
    pub(crate) moderation: Option<Value>,
    /// Public media labels (AI-generated), shown to every reader.
    labels: Option<Value>,
    /// `post`, `event` or `project` (docs/specs/events-projects.md).
    pub(crate) kind: String,
    pub(crate) revision: i32,
    pub(crate) updated_at: Option<chrono::DateTime<chrono::Utc>>,
    /// When the current text was written by an edit (the "edited" mark); `None` if never edited.
    pub(crate) edited_at: Option<chrono::DateTime<chrono::Utc>>,
    engagement_edit_locked: bool,
    pub(crate) profile_pinned_at: Option<chrono::DateTime<chrono::Utc>>,
    /// Public posts: the paid partnership label (`None`: the author has not said).
    pub(crate) paid_partnership: Option<bool>,
}
/// A post's header keys: an edited post (kind `post`) adds its `revision` (1, 2, …) to the
/// signed header; the original has none (revision 0). Events and projects always carry theirs.
pub(crate) fn post_header_ok(h: &Value, kind: &str) -> bool {
    if crate::gatherings::header_exact(h, &crate::gatherings::header_keys(kind)) {
        return true;
    }
    let mut keys = crate::gatherings::header_keys(kind);
    keys.push("revision");
    kind == "post"
        && crate::gatherings::header_exact(h, &keys)
        && h["revision"].as_i64().is_some_and(|r| r >= 1)
}
/// The revision a post header claims (0 for an original post).
pub(crate) fn header_revision(h: &Value) -> i64 {
    h["revision"].as_i64().unwrap_or(0)
}
/// Characters of a comment (the same cap as a post's text).
pub(crate) const MAX_COMMENT_TEXT: usize = MAX_POST_TEXT;
/// The stored, signed record of a post (header and body as created).
pub(crate) fn record(p: &Post) -> Value {
    json!({"header":p.header,"payload":p.payload,"wrapped_key":p.wrapped_key})
}
pub(crate) fn signature_of(p: &Post) -> &str {
    &p.signature
}
pub(crate) fn notice_signature_of(p: &Post) -> &str {
    &p.notice_signature
}
pub(crate) fn wrapped_of(p: &Post) -> Value {
    p.wrapped_key.clone().unwrap_or(Value::Null)
}
pub(crate) fn labels_of(p: &Post) -> Value {
    p.labels.clone().unwrap_or(Value::Null)
}
pub(crate) fn author_of(p: &Post) -> String {
    p.author_id.clone()
}
pub(crate) fn published(p: &Post) -> bool {
    ["published", "development_fixture"].contains(&p.status.as_str())
}
fn timestamp(d: chrono::DateTime<chrono::Utc>) -> String {
    d.to_rfc3339_opts(chrono::SecondsFormat::Micros, false)
}
pub(crate) fn notice(h: &Value) -> Value {
    json!({"v":1,"purpose":"reply-notice","post_id":h["post_id"],"author_id":h["author_id"],"parent_id":h["parent_id"],"root_id":h["root_id"],"header_digest":digest(h)})
}
pub(crate) mod scheduling;

pub fn router() -> Router<AppState> {
    Router::new()
        .merge(scheduling::router())
        .route("/connections/request", post(request))
        .route("/connections/requests", get(requests))
        .route("/connections/acceptance-notices", get(acceptance_notices))
        .route(
            "/connections/{id}/acceptance-notice/seen",
            post(claim_acceptance_notice),
        )
        .route("/connections/{id}/accept", post(accept))
        .route("/connections/{id}/decline", post(decline))
        .route("/connections/requests/{id}", delete(cancel_request))
        .route("/connections/requests/{id}/remind", post(remind_request))
        .route("/connections/cards", get(cards))
        .route("/connections/cards/{peer_id}", put(card_put))
        .route("/connections", get(connections))
        .route("/connections/{id}", delete(disconnect))
        .route("/connections/{id}/close", put(close_retired))
        .route("/connections/close", put(close_retired))
        .route("/audiences/own", get(own))
        .route("/audiences/current/{kind}", get(audience))
        // One audience version carries a hybrid grant (about 2.3 KB with its signed packet) per
        // connection: 10,000 grants need more than the global 21 MiB body limit.
        .route(
            "/audiences",
            post(epoch_create).layer(axum::extract::DefaultBodyLimit::max(40 * 1024 * 1024)),
        )
        .route("/audiences/{id}/grants", post(grant_add))
        .route("/audiences/grants", get(grants))
        .route("/audiences/grants/batch", post(grants_batch))
        .route("/audiences/of/{author_id}", get(author_epochs))
        // Link keys: one hybrid grant per connection, once (clients send 2,000 per request).
        .route("/audiences/links", post(links_create).get(links_own))
        .route("/posts", post(post_create))
        .route(
            "/posts/{id}",
            get(post_get).delete(post_delete).put(post_edit),
        )
        .route("/posts/{post}/comments/{id}", delete(comment_delete))
        .route("/posts/{id}/paid-partnership", put(paid_partnership_set))
        .route("/posts/{id}/audience", put(post_audience))
        .route("/posts/{id}/profile-pin", put(profile_pin))
        .route("/people/{id}/posts", get(author_posts))
        .route("/posts/{id}/edit-history", get(post_edit_history))
        .route("/posts/{id}/replies", get(replies))
        .route("/feed", get(feed))
}
pub(crate) async fn account(c: &mut PgConnection, id: &str, lock: bool) -> Result<Account> {
    sqlx::query_as::<_, Account>(if lock {
        "SELECT * FROM accounts WHERE id=$1 FOR UPDATE"
    } else {
        "SELECT * FROM accounts WHERE id=$1"
    })
    .bind(id)
    .fetch_optional(c)
    .await?
    .ok_or_else(ApiError::unavailable)
}
pub(crate) async fn latest(c: &mut PgConnection, id: &str, kind: &str) -> Result<Option<Epoch>> {
    Ok(sqlx::query_as(
        "SELECT * FROM audience_epochs WHERE owner_id=$1 AND kind=$2 AND frozen_for IS NULL ORDER BY version DESC LIMIT 1",
    )
    .bind(id)
    .bind(kind)
    .fetch_optional(c)
    .await?)
}
/// Connections that need a packet for an audience version: every active connection, for met
/// and close friends alike (close-friend packets are the real key or an equal-size decoy, so
/// the server never learns who is a close friend).
pub(crate) async fn peers(c: &mut PgConnection, id: &str, _kind: &str) -> Result<Vec<Connection>> {
    Ok(
        sqlx::query_as("SELECT * FROM connections WHERE owner_id=$1 AND active")
            .bind(id)
            .fetch_all(c)
            .await?,
    )
}
async fn connection(c: &mut PgConnection, owner: &str, peer: &str) -> Result<Option<Connection>> {
    Ok(
        sqlx::query_as("SELECT * FROM connections WHERE owner_id=$1 AND peer_id=$2")
            .bind(owner)
            .bind(peer)
            .fetch_optional(c)
            .await?,
    )
}
pub(crate) async fn epoch(c: &mut PgConnection, id: &str) -> Result<Option<Epoch>> {
    Ok(sqlx::query_as("SELECT * FROM audience_epochs WHERE id=$1")
        .bind(id)
        .fetch_optional(c)
        .await?)
}
pub(crate) async fn fetch_post(c: &mut PgConnection, id: &str) -> Result<Option<Post>> {
    Ok(sqlx::query_as("SELECT * FROM posts WHERE id=$1")
        .bind(id)
        .fetch_optional(c)
        .await?)
}
pub(crate) async fn recipients(c: &mut PgConnection, id: &str) -> Result<HashSet<String>> {
    Ok(sqlx::query_scalar::<_, String>(
        "SELECT recipient_id FROM audience_grants WHERE epoch_id=$1",
    )
    .bind(id)
    .fetch_all(c)
    .await?
    .into_iter()
    .collect())
}
async fn eligible(c: &mut PgConnection, e: &Epoch, reader: &str) -> Result<bool> {
    if reader == e.owner_id {
        return Ok(true);
    }
    let Some(p) = connection(c, &e.owner_id, reader).await? else {
        return Ok(false);
    };
    if !p.active
        || e.version
            < if e.kind == "met" {
                p.min_met_version
            } else {
                p.min_close_version
            }
    {
        return Ok(false);
    }
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM audience_grants WHERE epoch_id=$1 AND recipient_id=$2)",
    )
    .bind(&e.id)
    .bind(reader)
    .fetch_one(c)
    .await?)
}
pub(crate) async fn body(c: &mut PgConnection, p: &Post, reader: &str) -> Result<bool> {
    if p.author_id == reader || p.visibility == "public" {
        return Ok(true);
    }
    if let Some(id) = &p.epoch_id {
        if let Some(e) = epoch(c, id).await? {
            return eligible(c, &e, reader).await;
        }
        return Ok(false);
    }
    // A private event for invited connections: an invite packet for this reader.
    crate::gatherings::invited(c, &p.id, reader).await
}
pub(crate) async fn context(c: &mut PgConnection, p: &Post, reader: &str) -> Result<bool> {
    let mut seen = HashSet::new();
    let mut parent = p.parent_id.clone();
    for _ in 0..32 {
        let Some(id) = parent else { return Ok(true) };
        if !seen.insert(id.clone()) {
            return Ok(false);
        }
        let Some(p) = fetch_post(c, &id).await? else {
            return Ok(false);
        };
        if !published(&p) || !body(c, &p, reader).await? {
            return Ok(false);
        }
        parent = p.parent_id;
    }
    Ok(false)
}
pub(crate) async fn projection(
    c: &mut PgConnection,
    p: &Post,
    reader: &str,
    notice_only: bool,
    known: bool,
    known_author: Option<&Account>,
) -> Result<Value> {
    let loaded;
    let a = if let Some(a) = known_author {
        a
    } else {
        loaded = account(c, &p.author_id, false).await?;
        &loaded
    };
    if known || body(c, p, reader).await? {
        let mut view = json!({"id":p.id,"parent_id":p.parent_id,"root_id":p.root_id,"author":public(a),"created_at":timestamp(p.created_at),"header":p.header,"signature":p.signature,"body_access":"available","payload":p.payload,"wrapped_key":p.wrapped_key,"sequence":p.sequence,"labels":p.labels});
        if p.visibility == "private" && p.epoch_id.is_none() && p.author_id != reader {
            // Invited connections open the content key from their own invite packet.
            view["invite"] = crate::gatherings::invite_packet(c, &p.id, reader).await?;
        } else if p.visibility == "private" && p.epoch_id.is_none() {
            // The host: who is invited (to keep or change the list when editing).
            let ids: Vec<String> = sqlx::query_scalar(
                "SELECT recipient_id FROM post_invites WHERE post_id=$1 ORDER BY created_at",
            )
            .bind(&p.id)
            .fetch_all(&mut *c)
            .await?;
            view["invitees"] = json!(ids);
        }
        if p.kind != "post" {
            view["kind"] = json!(p.kind);
            view["revision"] = json!(p.revision);
            view["updated_at"] = json!(p.updated_at.map(timestamp));
            // Events: the area circle, the sign-up policy, and the exact place only for the
            // host and accepted attendees.
            crate::gatherings::extend_view(c, p, reader, &mut view).await?;
        } else if p.revision > 0 {
            view["revision"] = json!(p.revision);
        }
        if let Some(at) = p.edited_at {
            view["edited_at"] = json!(timestamp(at));
        }
        if let Some(at) = p.profile_pinned_at.filter(|_| published(p)) {
            view["profile_pinned_at"] = json!(timestamp(at));
        }
        if p.visibility == "public" && p.kind == "post" {
            view["paid_partnership"] = json!(p.paid_partnership == Some(true));
        }
        if p.parent_id.is_some() {
            // A comment on a met or close-friends post is sealed for the post's audience: its
            // key is wrapped with the post author's audience key, so readers need that owner.
            if let Some(eid) = &p.epoch_id {
                let owner: Option<String> =
                    sqlx::query_scalar("SELECT owner_id FROM audience_epochs WHERE id=$1")
                        .bind(eid)
                        .fetch_optional(&mut *c)
                        .await?;
                if owner.as_deref().is_some_and(|o| o != p.author_id) {
                    view["audience_owner"] = json!(owner);
                }
            }
        }
        if p.author_id == reader {
            if let Some(at) = p.scheduled_at {
                view["scheduled_at"] = json!(at);
            }
            // Only the author learns a public post's moderation state and reason.
            view["status"] = json!(p.status);
            if let Some(m) = &p.moderation {
                view["moderation"] =
                    json!({"outcome":m["outcome"],"category":m["category"],"reason":m["reason"]});
                // DSA statement of reasons for whatever was decided about this post.
                let decision = match p.status.as_str() {
                    "restricted" | "removed" => Some("removed"),
                    "held" => Some("held"),
                    _ => None,
                };
                if let Some(decision) = decision {
                    view["moderation"]["statement"] = crate::strikes::statement(
                        crate::i18n::of(a),
                        decision,
                        m["category"].as_str().unwrap_or("none"),
                        m["reason"].as_str().unwrap_or(""),
                        m["automated"] != false,
                        Some(&p.id),
                    );
                }
                if p.status == "awaiting_paid_answer" {
                    view["moderation"]["needs_paid_promotion_answer"] = json!(true);
                }
                if ["restricted", "removed"].contains(&p.status.as_str()) {
                    // The author's appeal against the removal, if any (`POST /posts/{id}/appeal`).
                    // `decided_at`: when a person decided it (never who; audit.rs).
                    let appeal: Option<(String, String, Option<chrono::DateTime<chrono::Utc>>)> =
                        sqlx::query_as(
                            "SELECT id,status,decided_at FROM appeals WHERE post_id=$1 AND account_id=$2 ORDER BY created_at DESC LIMIT 1",
                        )
                        .bind(&p.id)
                        .bind(reader)
                        .fetch_optional(&mut *c)
                        .await?;
                    view["appeal"] = appeal
                        .map(|(id, status, decided)| json!({"id":id,"status":status,"decided_at":decided.map(|t| t.to_rfc3339())}))
                        .unwrap_or(Value::Null);
                }
            }
            // Only the author sees where a public post was cross-posted (crosspost.rs).
            if p.visibility == "public" && p.kind == "post" && p.parent_id.is_none() {
                let crossposts = crate::crosspost::rows(c, &p.id, reader).await?;
                if !crossposts.is_empty() {
                    view["crossposts"] = json!(crossposts);
                }
            }
            // Only the author learns whether a met or close-friends post has share links.
            if p.visibility == "private" && p.kind == "post" && p.parent_id.is_none() {
                view["shared_by_link"] = json!(crate::share_links::active(c, &p.id).await?);
            }
        }
        if p.author_id != reader
            && p.visibility == "public"
            && p.kind == "post"
            && p.parent_id.is_none()
            && published(p)
        {
            let links: Value = sqlx::query_scalar(&format!(
                "SELECT ({}) FROM posts p WHERE p.id=$1",
                crate::crosspost::PUBLIC_LINKS
            ))
            .bind(&p.id)
            .fetch_one(&mut *c)
            .await?;
            view["crosspost_links"] = links;
        }
        Ok(view)
    } else if notice_only {
        Ok(
            json!({"id":p.id,"author":{"id":a.id,"username":a.username},"created_at":timestamp(p.created_at),"body_access":"restricted","notice_header":notice(&p.header),"signature":p.notice_signature,"signing_public_key":a.signing_public_key}),
        )
    } else {
        Err(ApiError::unavailable())
    }
}
pub(crate) fn validate_request<'a>(
    d: &'a SignedPacket,
    a: &Account,
    p: &Account,
) -> Result<&'a str> {
    d.validate()?;
    let m = &d.message;
    if !exact(
        m,
        &[
            "v",
            "purpose",
            "request_id",
            "sender_id",
            "recipient_id",
            "recipient_key",
        ],
    ) || m["v"] != 1
        || m["purpose"] != "met-request"
        || m["sender_id"] != a.id
        || m["recipient_id"] != p.id
        || a.id == p.id
    {
        return Err(ApiError::invalid("invalid_request"));
    }
    let id = opaque_id(string(m, "request_id")?)?;
    if m["recipient_key"] != p.receiving_public_key {
        return Err(ApiError::new(409, "identity_changed"));
    }
    verify(&a.signing_public_key, m, &d.signature)?;
    Ok(id)
}
pub(crate) async fn connected(conn: &mut PgConnection, a: &str, b: &str) -> Result<bool> {
    Ok(connection(conn, a, b).await?.is_some_and(|c| c.active))
}
/// Count one new connection request (QR scan or `/connections/request`) for the sender.
pub(crate) async fn charge_request(s: &AppState, actor: &Account, ip: &ClientIp) -> Result<()> {
    crate::strikes::check_not_suspended(s, actor).await?;
    let l = &s.settings.limits;
    crate::limits::check_actor(
        s,
        actor,
        ip,
        "connection",
        &l.tier(actor).connection_requests,
        &l.per_ip.guest_connection_requests,
        "connection_rate_limited",
    )
    .await
}
async fn request(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<SignedPacket>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(string(&d.message, "request_id")?)?;
    let peer = opaque_id(string(&d.message, "recipient_id")?)?;
    let mut c = s.pool.acquire().await?;
    // "We've met in person" in a chat that started through a profile link
    // (docs/specs/profile-links.md): the normal met request, guests and free accounts included;
    // the other person still has to accept it.
    let link = crate::profile_links::linked_pair(&mut c, &a.id, peer).await?;
    if !link {
        paid(&s.settings, &a)?;
    }
    let p = account(&mut c, peer, false).await?;
    if !link {
        paid(&s.settings, &p).map_err(|_| ApiError::unavailable())?;
    }
    let id = validate_request(&d, &a, &p)?;
    if connected(&mut c, &a.id, peer).await? {
        return Ok(Json(json!({"state":"accepted"})));
    }
    let row = sqlx::query(
        "SELECT state,signed_request,code_expires_at FROM connection_requests WHERE id=$1",
    )
    .bind(id)
    .fetch_optional(&mut *c)
    .await?;
    if let Some(r) = row {
        if r.get::<Value, _>("signed_request") != d.value()
            || r.get::<Option<i64>, _>("code_expires_at").is_some()
        {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
        return Ok(Json(json!({"id":id,"state":r.get::<String,_>("state")})));
    }
    // Silently rejected before: the same request, still "pending" to them.
    let rejected: Option<String> = sqlx::query_scalar("SELECT id FROM connection_requests WHERE sender_id=$1 AND recipient_id=$2 AND state IN ('rejected','withdrawn') LIMIT 1")
        .bind(&a.id).bind(peer).fetch_optional(&mut *c).await?;
    if let Some(rejected) = rejected {
        sqlx::query(
            "UPDATE connection_requests SET state='rejected' WHERE id=$1 AND state='withdrawn'",
        )
        .bind(&rejected)
        .execute(&mut *c)
        .await?;
        return Ok(Json(json!({"id":rejected,"state":"pending"})));
    }
    charge_request(&s, &a, &ip).await?;
    sqlx::query("INSERT INTO connection_requests(id,sender_id,recipient_id,signed_request,via)VALUES($1,$2,$3,$4,$5)").bind(id).bind(&a.id).bind(peer).bind(d.value()).bind(link.then_some("chat")).execute(&mut *c).await?;
    crate::invite_links::notify_request(&s, peer);
    Ok(Json(json!({"id":id,"state":"pending"})))
}
async fn cancel_request(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let changed = sqlx::query(
        "UPDATE connection_requests
         SET state=CASE WHEN state IN ('rejected','withdrawn') THEN 'withdrawn' ELSE 'cancelled' END
         WHERE id=$1 AND sender_id=$2 AND state IN ('pending','rejected','withdrawn','cancelled')",
    )
    .bind(id)
    .bind(a.id)
    .execute(&s.pool)
    .await?;
    if changed.rows_affected() == 0 {
        return Err(ApiError::unavailable());
    }
    Ok(Json(json!({"cancelled":true})))
}

async fn remind_request(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let row: (String, String) = sqlx::query_as(
        "SELECT recipient_id,state FROM connection_requests
         WHERE id=$1 AND sender_id=$2 AND state IN ('pending','rejected')",
    )
    .bind(id)
    .bind(&a.id)
    .fetch_optional(&s.pool)
    .await?
    .ok_or_else(ApiError::unavailable)?;
    charge_request(&s, &a, &ip).await?;
    if row.1 == "pending" {
        crate::invite_links::notify_request(&s, &row.0);
    }
    Ok(Json(json!({"sent":true})))
}

async fn requests(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    // A silent reject stays "pending" for the requester (docs/specs/invite-links.md); only the
    // recipient sees `rejected`, and the sealed introduction travels only to the recipient.
    let r:Vec<Value>=sqlx::query_scalar("SELECT json_build_object('id',id,'sender_id',sender_id,'recipient_id',recipient_id,'state',CASE WHEN state='rejected' AND sender_id=$1 THEN 'pending' ELSE state END,'request',signed_request,'acceptance',signed_acceptance,'via',via,'intro',CASE WHEN recipient_id=$1 THEN intro END,'created_at',created_at)FROM connection_requests WHERE sender_id=$1 OR recipient_id=$1 ORDER BY created_at").bind(a.id).fetch_all(&s.pool).await?;
    Ok(Json(json!({"requests":r})))
}
// A signed acceptance is news for the requester. A scan or contact link connects immediately
// and is news for the code/link owner. Both devices of that account see the same receipt.
async fn acceptance_notices(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let rows: Vec<Value> = sqlx::query_scalar(
        "SELECT json_build_object('id',id,'sender_id',sender_id,'recipient_id',recipient_id,
            'state',state,'via',via,'created_at',created_at,
            'intro',CASE WHEN recipient_id=$1 THEN intro END)
         FROM connection_requests r
         WHERE NOT acceptance_notice_seen AND acceptance_notice_owner=$1
           AND EXISTS (
               SELECT 1 FROM connections c
               WHERE c.owner_id=$1 AND c.active
                 AND c.peer_id=CASE WHEN r.sender_id=$1 THEN r.recipient_id ELSE r.sender_id END
           )
         ORDER BY COALESCE(decided_at,created_at),id LIMIT 100",
    )
    .bind(a.id)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(json!({"requests":rows})))
}

async fn claim_acceptance_notice(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    // Two devices may queue the same notice. Only the device that updates the row
    // can show it at the front of its stack.
    let updated = sqlx::query(
        "UPDATE connection_requests SET acceptance_notice_seen=true
         WHERE NOT acceptance_notice_seen AND acceptance_notice_owner=$1 AND id=$2",
    )
    .bind(a.id)
    .bind(id)
    .execute(&s.pool)
    .await?;
    Ok(Json(json!({"claimed":updated.rows_affected() == 1})))
}

async fn accept(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<SignedPacket>,
) -> Result<Json<Value>> {
    d.validate()?;
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let r = sqlx::query("SELECT * FROM connection_requests WHERE id=$1 FOR UPDATE")
        .bind(&id)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if r.get::<String, _>("recipient_id") != a.id {
        return Err(ApiError::unavailable());
    }
    let sender: String = r.get("sender_id");
    let expected = json!({"v":1,"purpose":"met-accept","request_id":id,"sender_id":sender,"recipient_id":a.id,"request_digest":digest(&r.get::<Value,_>("signed_request"))});
    if d.message != expected {
        return Err(ApiError::invalid("invalid_acceptance"));
    }
    verify(&a.signing_public_key, &d.message, &d.signature)?;
    let state: String = r.get("state");
    if state == "accepted" {
        return Ok(Json(
            json!({"state":"accepted","key_sharing":"may_be_pending"}),
        ));
    }
    if state != "pending" {
        return Err(ApiError::new(409, "not_pending"));
    }
    let require_paid = r.get::<Option<i64>, _>("code_expires_at").is_none()
        && r.get::<Option<String>, _>("via").is_none();
    activate_connection(&s, &mut tx, &id, &sender, &a.id, require_paid).await?;
    sqlx::query("UPDATE connection_requests SET state='accepted',signed_acceptance=$1,decided_at=$3,acceptance_notice_seen=false WHERE id=$2")
        .bind(d.value())
        .bind(&id)
        .bind(s.now())
        .execute(&mut *tx)
        .await?;
    let via: Option<String> = r.get("via");
    if via.as_deref() == Some("qr")
        || (via.is_none() && r.get::<Option<i64>, _>("code_expires_at").is_some())
    {
        crate::photo_confirmation::schedule(&mut tx, &sender, s.now()).await?;
        crate::photo_confirmation::schedule(&mut tx, &a.id, s.now()).await?;
    }
    sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('connection.accepted',$1)")
        .bind(id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"state":"accepted","key_sharing":"pending"})))
}
/// Activate both directions and charge guest limits in the transaction that records consent.
pub(crate) async fn activate_connection(
    s: &AppState,
    conn: &mut PgConnection,
    id: &str,
    sender: &str,
    recipient: &str,
    require_paid: bool,
) -> Result<()> {
    let mut ids = [recipient.to_owned(), sender.to_owned()];
    ids.sort();
    for i in &ids {
        let actor = account(conn, i, true).await?;
        // People who met in person (QR) or through an invite link need no paid plan.
        if require_paid {
            paid(&s.settings, &actor)?;
        }
        crate::anonymous::charge_connection(
            conn,
            &actor,
            s.settings.limits.guest_daily_connections,
        )
        .await?;
    }
    for (owner, peer) in [(recipient, sender), (sender, recipient)] {
        let ac = account(conn, owner, false).await?;
        let version = latest(conn, owner, "met")
            .await?
            .map(|e| e.version)
            .unwrap_or(0);
        let min = if ac.share_met_history { 1 } else { version + 1 };
        // The close-friends version current now: the newcomer gets a (decoy) packet for it.
        let close_min = latest(conn, owner, "close")
            .await?
            .map(|e| e.version)
            .unwrap_or(1)
            .max(1);
        if connection(conn, owner, peer)
            .await?
            .is_some_and(|c| c.active)
        {
            return Err(ApiError::new(409, "already_connected"));
        }
        sqlx::query("INSERT INTO connections(owner_id,peer_id,request_id,min_met_version,min_close_version)VALUES($1,$2,$3,$4,$5)ON CONFLICT(owner_id,peer_id)DO UPDATE SET active=true,close=false,request_id=excluded.request_id,min_met_version=excluded.min_met_version,min_close_version=excluded.min_close_version").bind(owner).bind(peer).bind(id).bind(min).bind(close_min).execute(&mut *conn).await?;
        if !ac.share_met_history {
            sqlx::query(
                "UPDATE accounts SET met_min_version=greatest(met_min_version,$1)WHERE id=$2",
            )
            .bind(min)
            .bind(owner)
            .execute(&mut *conn)
            .await?;
        }
    }
    Ok(())
}

/// The recipient declines a pending request (idempotent). The sender sees `declined` in
/// `/connections/requests` and may send a new request later.
async fn decline(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let (recipient, state): (String, String) = match sqlx::query_as(
        "SELECT recipient_id,state FROM connection_requests WHERE id=$1 FOR UPDATE",
    )
    .bind(&id)
    .fetch_optional(&mut *tx)
    .await?
    {
        Some(row) => row,
        // Already declined (declined requests are deleted): idempotent.
        None => return Ok(Json(json!({"id":id,"state":"declined"}))),
    };
    if recipient != a.id {
        return Err(ApiError::unavailable());
    }
    match state.as_str() {
        "declined" => {}
        "pending" => {
            // A declined request is deleted at once (nothing needs it afterwards).
            sqlx::query("DELETE FROM connection_requests WHERE id=$1")
                .bind(&id)
                .execute(&mut *tx)
                .await?;
        }
        _ => return Err(ApiError::new(409, "not_pending")),
    }
    tx.commit().await?;
    Ok(Json(json!({"id":id,"state":"declined"})))
}
/// Two people may exchange peer cards while a request between them is pending (either
/// direction), while they are connected, or once they share a profile link chat
/// (docs/specs/profile-links.md: the sender's name, and the owner's private profile when they
/// choose to share it).
/// Who may read someone's private profile: connections (met in person) and the two sides of a
/// pending met request, never a profile link chat on its own (owner, 6 Dec 2026: the private
/// profile is only for people you've met).
pub(crate) const PRIVATE_RELATION: &str =
    "(EXISTS(SELECT 1 FROM connections WHERE owner_id=$1 AND peer_id=$2 AND active)
     OR EXISTS(SELECT 1 FROM connection_requests WHERE (state='pending'
               AND ((sender_id=$1 AND recipient_id=$2) OR (sender_id=$2 AND recipient_id=$1)))
               OR (state='rejected' AND sender_id=$1 AND recipient_id=$2)))";
/// With `privacy_qr_strict` (PA-4) only an active connection reads the private profile.
pub(crate) const ACTIVE_CONNECTION: &str =
    "EXISTS(SELECT 1 FROM connections WHERE owner_id=$1 AND peer_id=$2 AND active)";
/// Who may send someone a peer card: [`PRIVATE_RELATION`], and the two sides of a profile link
/// chat, so the person who wrote can tell the owner their name (a card for someone not met never
/// carries the private profile).
pub(crate) const CARD_RELATION: &str =
    "(EXISTS(SELECT 1 FROM connections WHERE owner_id=$1 AND peer_id=$2 AND active)
     OR EXISTS(SELECT 1 FROM link_chats WHERE (sender_id=$1 AND owner_id=$2) OR (sender_id=$2 AND owner_id=$1))
     OR EXISTS(SELECT 1 FROM connection_requests WHERE (state='pending'
               AND ((sender_id=$1 AND recipient_id=$2) OR (sender_id=$2 AND recipient_id=$1)))
               OR (state='rejected' AND sender_id=$1 AND recipient_id=$2)))";
/// Publish an end-to-end encrypted peer card (the sender's chosen name, sealed to the peer's
/// receiving key). The server checks the signature, addressing, size and version only.
async fn card_put(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(peer): Path<String>,
    ApiJson(d): ApiJson<SignedPacket>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&peer)?;
    d.validate()?;
    let m = &d.message;
    if canonical(&d.value()).len() > s.settings.limits.peer_card_bytes {
        return Err(ApiError::new(413, "card_too_large"));
    }
    let version = m["version"].as_i64().filter(|v| *v >= 1);
    if !exact(m, &["v", "purpose", "from", "to", "version", "grant"])
        || m["v"] != 1
        || m["purpose"] != "peer-card"
        || m["from"] != a.id
        || m["to"] != peer
        || peer == a.id
        || version.is_none()
    {
        return Err(ApiError::invalid("invalid_card"));
    }
    envelope(&m["grant"], true)?;
    verify(&a.signing_public_key, m, &d.signature)?;
    let mut tx = s.pool.begin().await?;
    let allowed: bool = sqlx::query_scalar(&format!("SELECT {CARD_RELATION}"))
        .bind(&a.id)
        .bind(&peer)
        .fetch_one(&mut *tx)
        .await?;
    if !allowed {
        return Err(ApiError::new(403, "card_not_allowed"));
    }
    // PA-4: the first card to someone (a new contact) carries the profile key; wake them.
    let first: bool = !sqlx::query_scalar::<_, bool>(
        "SELECT EXISTS(SELECT 1 FROM peer_cards WHERE owner_id=$1 AND peer_id=$2)",
    )
    .bind(&a.id)
    .bind(&peer)
    .fetch_one(&mut *tx)
    .await?;
    let changed = sqlx::query(
        "INSERT INTO peer_cards(owner_id,peer_id,version,packet) VALUES($1,$2,$3,$4)
         ON CONFLICT (owner_id,peer_id) DO UPDATE SET version=excluded.version,packet=excluded.packet,updated_at=now()
         WHERE peer_cards.version < excluded.version",
    )
    .bind(&a.id)
    .bind(&peer)
    .bind(version)
    .bind(d.value())
    .execute(&mut *tx)
    .await?;
    if changed.rows_affected() == 0 {
        let stored: Value =
            sqlx::query_scalar("SELECT packet FROM peer_cards WHERE owner_id=$1 AND peer_id=$2")
                .bind(&a.id)
                .bind(&peer)
                .fetch_one(&mut *tx)
                .await?;
        if stored != d.value() {
            return Err(ApiError::new(409, "card_version_regression"));
        }
    }
    tx.commit().await?;
    if first && s.settings.privacy_qr_strict {
        crate::connection_codes::connections_wake(&s, &peer);
    }
    Ok(Json(json!({"peer_id":peer,"version":version})))
}
/// Cards addressed to the caller from people it may still exchange cards with.
async fn cards(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let rows: Vec<(String, Value)> = sqlx::query_as(&format!(
        "SELECT owner_id,packet FROM peer_cards c WHERE peer_id=$1 AND {}",
        CARD_RELATION.replace("$2", "c.owner_id")
    ))
    .bind(&a.id)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(json!({"cards":rows
        .into_iter()
        .map(|(from, packet)| json!({"from":from,"packet":packet}))
        .collect::<Vec<_>>()})))
}
#[derive(Deserialize)]
struct ConnectionsQuery {
    /// Only rows changed after this revision, including ended connections (`active: false`).
    since: Option<i64>,
}
#[derive(FromRow)]
struct ConnectionRow {
    peer_id: String,
    active: bool,
    min_met_version: i32,
    min_close_version: i32,
    revision: i64,
    connected_at: Option<chrono::DateTime<chrono::Utc>>,
}
async fn connections(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<ConnectionsQuery>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if q.since.is_some_and(|v| v < 0) {
        return Err(ApiError::invalid("invalid_revision"));
    }
    // Keep the rows and their cursor in one snapshot so a concurrent upgrade cannot be skipped.
    let mut c = s.pool.begin().await?;
    sqlx::query("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY")
        .execute(&mut *c)
        .await?;
    let rows: Vec<ConnectionRow> = sqlx::query_as(
        "SELECT c.peer_id,c.active,c.min_met_version,c.min_close_version,c.revision,coalesce(r.decided_at,r.created_at) AS connected_at FROM connections c LEFT JOIN connection_requests r ON r.id=c.request_id WHERE c.owner_id=$1 AND ($2::bigint IS NULL OR c.revision>$2) AND ($2::bigint IS NOT NULL OR c.active)",
    )
    .bind(&a.id)
    .bind(q.since)
    .fetch_all(&mut *c)
    .await?;
    let (revision, active): (Option<i64>, i64) = sqlx::query_as(
        "SELECT greatest(max(revision),(SELECT max(revision) FROM peer_removals WHERE owner_id=$1)), count(*) FILTER (WHERE active) FROM connections WHERE owner_id=$1",
    )
    .bind(&a.id)
    .fetch_one(&mut *c)
    .await?;
    // People who deleted their account: the client shows "deleted account" and drops keys.
    let removed: Vec<(String, i64)> = sqlx::query_as(
        "SELECT peer_id, revision FROM peer_removals WHERE owner_id=$1 AND ($2::bigint IS NULL OR revision>$2)",
    )
    .bind(&a.id)
    .bind(q.since)
    .fetch_all(&mut *c)
    .await?;
    let removed: Vec<Value> = removed
        .into_iter()
        .map(|(peer, revision)| json!({"peer_id":peer,"revision":revision,"reason":"account_deleted"}))
        .collect();
    // One query for all peer accounts (was one per connection: ~0.6 s for 1,000 connections).
    let ids: Vec<&str> = rows.iter().map(|p| p.peer_id.as_str()).collect();
    let accounts: Vec<Account> = sqlx::query_as("SELECT * FROM accounts WHERE id=ANY($1)")
        .bind(&ids)
        .fetch_all(&mut *c)
        .await?;
    let accounts: HashMap<_, _> = accounts.into_iter().map(|a| (a.id.clone(), a)).collect();
    let mut result = Vec::with_capacity(rows.len());
    for p in rows {
        let a = accounts.get(&p.peer_id).ok_or_else(ApiError::unavailable)?;
        result.push(json!({"peer":public(a),"active":p.active,"min_met_version":p.min_met_version,"min_close_version":p.min_close_version,"revision":p.revision,"connected_at":p.connected_at.map(timestamp)}));
    }
    // PA-2: a digest of the active peer ids lets a client notice a deleted row (an ended
    // connection) even when another connection arrived meanwhile; nothing is stored for it.
    let mut peers: Vec<String> =
        sqlx::query_scalar("SELECT peer_id FROM connections WHERE owner_id=$1 AND active")
            .bind(&a.id)
            .fetch_all(&mut *c)
            .await?;
    peers.sort();
    let active_digest = crate::security::hash(peers.join("\n").as_bytes());
    c.commit().await?;
    // `qr_private` (PA-4): whether QR codes leave the profile key out; the app follows the switch.
    // `active_count` lets a client with a cached list notice rows it can no longer see.
    Ok(Json(
        json!({"connections":result,"removed":removed,"revision":revision.unwrap_or(0),"active_count":active,"active_digest":active_digest,"qr_private":s.settings.privacy_qr_strict}),
    ))
}
async fn disconnect(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(peer): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&peer)?;
    let mut tx = s.pool.begin().await?;
    if !end_connection(&mut tx, &a.id, &peer).await? {
        return Err(ApiError::unavailable());
    }
    if s.settings.privacy_delete_ended {
        forget_connection(&mut tx, &a.id, &peer).await?;
    }
    tx.commit().await?;
    Ok(Json(
        json!({"disconnected":true,"rotation_required":true,"old_copies_recalled":false}),
    ))
}
/// Ends an active connection in both directions (disconnect, block): both rows become
/// inactive and both people's minimum audience versions go up, so their next private posts use
/// keys the other never receives. `false` (nothing changed) when they were not connected.
/// Runs in the caller's transaction.
pub(crate) async fn end_connection(c: &mut PgConnection, a: &str, b: &str) -> Result<bool> {
    let mut ids = [a, b];
    ids.sort();
    for i in ids {
        account(c, i, true).await?;
    }
    for (owner, peer) in [(a, b), (b, a)] {
        if !connected(c, owner, peer).await? {
            return Ok(false);
        }
    }
    for (owner, peer) in [(a, b), (b, a)] {
        let min = latest(c, owner, "met")
            .await?
            .map(|e| e.version)
            .unwrap_or(0)
            + 1;
        // Always rotate close friends too: rotating only for close friends would tell the
        // server who was one.
        let close = latest(c, owner, "close")
            .await?
            .map(|e| e.version + 1)
            .unwrap_or(1);
        sqlx::query("UPDATE accounts SET met_min_version=greatest(met_min_version,$1),close_min_version=greatest(close_min_version,$2)WHERE id=$3").bind(min).bind(close).bind(owner).execute(&mut *c).await?;
        sqlx::query(
            "UPDATE connections SET active=false,close=false WHERE owner_id=$1 AND peer_id=$2",
        )
        .bind(owner)
        .bind(peer)
        .execute(&mut *c)
        .await?;
    }
    Ok(true)
}
/// PA-2: after [`end_connection`], delete what tied the two together: both connection rows,
/// every connection request between them, their peer cards, the audience keys each granted the
/// other (grants and link keys), profile-link chat permissions, invites to each other's private
/// events and posts (with the RSVPs, likes and notices on them), key packages one claimed from
/// the other and accepted message requests. Their devices notice the vanished row through `active_digest` in the connection list
/// and rebuild it.
///
/// Kept on purpose (docs/specs/privacy-architecture.md PA-2 residuals): blocks
/// (`account_blocks`, so a block keeps working), pending and declined message requests (an
/// undelivered message; a declined one must still look pending to its sender), their 1:1 chat
/// (today's apps list chats from the server and a new device restores the history from it, so
/// deleting it would lose messages; it goes with stage c), every group (other members' data),
/// comments (the commenter's own content) and photo-confirmation questions.
/// Runs in the caller's transaction, with both account rows already locked by `end_connection`.
pub(crate) async fn forget_connection(c: &mut PgConnection, a: &str, b: &str) -> Result<()> {
    sqlx::query("DELETE FROM connections WHERE (owner_id=$1 AND peer_id=$2) OR (owner_id=$2 AND peer_id=$1)")
        .bind(a)
        .bind(b)
        .execute(&mut *c)
        .await?;
    sqlx::query("DELETE FROM connection_requests WHERE (sender_id=$1 AND recipient_id=$2) OR (sender_id=$2 AND recipient_id=$1)")
        .bind(a)
        .bind(b)
        .execute(&mut *c)
        .await?;
    sqlx::query(
        "DELETE FROM peer_cards WHERE (owner_id=$1 AND peer_id=$2) OR (owner_id=$2 AND peer_id=$1)",
    )
    .bind(a)
    .bind(b)
    .execute(&mut *c)
    .await?;
    for sql in [
        // Audience keys: `end_connection` already raised both minimum versions, so these
        // grants open nothing new; the old ones go with the connection.
        "DELETE FROM audience_grants g USING audience_epochs e WHERE g.epoch_id=e.id
           AND ((e.owner_id=$1 AND g.recipient_id=$2) OR (e.owner_id=$2 AND g.recipient_id=$1))",
        "DELETE FROM audience_links WHERE (owner_id=$1 AND peer_id=$2) OR (owner_id=$2 AND peer_id=$1)",
        "DELETE FROM link_chats WHERE (sender_id=$1 AND owner_id=$2) OR (sender_id=$2 AND owner_id=$1)",
        // Invites to each other's non-public items, and the answers to them (public events
        // keep their RSVPs: anyone may answer those).
        "DELETE FROM event_rsvps r USING posts p WHERE r.post_id=p.id AND p.visibility<>'public'
           AND ((p.author_id=$1 AND r.account_id=$2) OR (p.author_id=$2 AND r.account_id=$1))",
        "DELETE FROM post_invites i USING posts p WHERE i.post_id=p.id
           AND ((p.author_id=$1 AND i.recipient_id=$2) OR (p.author_id=$2 AND i.recipient_id=$1))",
        "DELETE FROM item_notices n USING posts p WHERE n.post_id=p.id AND p.visibility<>'public'
           AND ((p.author_id=$1 AND n.account_id=$2) OR (p.author_id=$2 AND n.account_id=$1))",
        "DELETE FROM post_likes l USING posts p WHERE l.post_id=p.id AND p.visibility<>'public'
           AND ((p.author_id=$1 AND l.account_id=$2) OR (p.author_id=$2 AND l.account_id=$1))",
        // Key packages one claimed from the other (already used; only unclaimed ones are read).
        "DELETE FROM device_packages WHERE claimed_by IS NOT NULL
           AND ((account_id=$1 AND claimed_by=$2) OR (account_id=$2 AND claimed_by=$1))",
        // An accepted request only records that a chat was allowed; pending and declined ones
        // stay (an undelivered message; a declined one still looks pending to its sender).
        "DELETE FROM message_requests WHERE state='accepted'
           AND ((sender_id=$1 AND recipient_id=$2) OR (sender_id=$2 AND recipient_id=$1))",
    ] {
        sqlx::query(sql).bind(a).bind(b).execute(&mut *c).await?;
    }
    Ok(())
}
/// The server no longer stores who is a close friend: clients keep that list end-to-end
/// encrypted and rotate the close-friends key themselves (docs/specs/posting.md).
async fn close_retired() -> Result<Json<Value>> {
    Err(ApiError::new(410, "close_friends_are_private"))
}
async fn validate_grant(
    c: &mut PgConnection,
    a: &Account,
    e: &Epoch,
    p: &SignedPacket,
) -> Result<String> {
    let recipient = grant_recipient(a, e, p)?;
    let peer = connection(c, &a.id, &recipient).await?;
    let links = links_of(c, &a.id, std::iter::once(p)).await?;
    authorize_grant(a, e, p, peer.as_ref(), &links)?;
    Ok(recipient)
}
/// The author's audience links a set of grants refer to: link id → (peer, hybrid).
type Links = HashMap<String, (String, bool)>;
async fn links_of<'a>(
    c: &mut PgConnection,
    owner: &str,
    packets: impl Iterator<Item = &'a SignedPacket>,
) -> Result<Links> {
    let ids: Vec<String> = packets
        .filter(|p| p.message["grant"]["v"] == 3)
        .filter_map(|p| p.message["grant"]["link"].as_str().map(str::to_owned))
        .collect::<HashSet<_>>()
        .into_iter()
        .collect();
    if ids.is_empty() {
        return Ok(HashMap::new());
    }
    Ok(sqlx::query_as::<_, (String, String, bool)>(
        "SELECT id, peer_id, pq FROM audience_links WHERE owner_id=$1 AND id=ANY($2)",
    )
    .bind(owner)
    .bind(&ids)
    .fetch_all(&mut *c)
    .await?
    .into_iter()
    .map(|(id, peer, pq)| (id, (peer, pq)))
    .collect())
}
/// Is this grant post-quantum: a hybrid X-Wing grant (v2), or sealed under a link key that
/// itself went out in a hybrid grant (v3)?
fn grant_pq(p: &SignedPacket, links: &Links) -> bool {
    let g = &p.message["grant"];
    g["v"] == 2
        || (g["v"] == 3
            && g["link"]
                .as_str()
                .and_then(|l| links.get(l))
                .is_some_and(|(_, pq)| *pq))
}
fn grant_recipient(a: &Account, e: &Epoch, p: &SignedPacket) -> Result<String> {
    p.validate()?;
    let m = &p.message;
    let context = &m["context"];
    if !exact(m, &["context", "grant"])
        || !context.is_object()
        || *context
            != json!({"purpose":"audience-grant","author_id":a.id,"recipient_id":context["recipient_id"],"epoch_id":e.id})
    {
        return Err(ApiError::invalid("invalid_grant_context"));
    }
    let recipient = context["recipient_id"]
        .as_str()
        .ok_or_else(|| ApiError::invalid("invalid_opaque_id"))?;
    opaque_id(recipient)?;
    Ok(recipient.into())
}
/// Pure check (no database): the recipient is an eligible connection and the packet is signed.
fn authorize_grant(
    a: &Account,
    e: &Epoch,
    p: &SignedPacket,
    peer: Option<&Connection>,
    links: &Links,
) -> Result<()> {
    let peer = peer.ok_or_else(|| ApiError::new(403, "grant_not_authorized"))?;
    if !peer.active
        || e.version
            < if e.kind == "met" {
                peer.min_met_version
            } else {
                peer.min_close_version
            }
    {
        return Err(ApiError::new(403, "grant_not_authorized"));
    }
    if p.message["grant"]["v"] == 3 {
        // Sealed under the link key only the author and this recipient hold, so the AEAD
        // authenticates it; no per-grant signature (the link itself went out signed).
        let link = link_grant(&p.message["grant"])?;
        let recipient = p.message["context"]["recipient_id"].as_str();
        if !p.signature.is_empty()
            || links.get(link).map(|(peer, _)| Some(peer.as_str())) != Some(recipient)
        {
            return Err(ApiError::invalid("unknown_audience_link"));
        }
        return Ok(());
    }
    envelope(&p.message["grant"], true)?;
    verify(&a.signing_public_key, &p.message, &p.signature)?;
    Ok(())
}
#[derive(Deserialize)]
struct OwnQuery {
    /// Omit per-epoch recipient lists and return only the grants still missing.
    #[serde(default)]
    compact: bool,
    snapshot: Option<String>,
}
async fn own(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<OwnQuery>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    let rows: Vec<Epoch> =
        sqlx::query_as("SELECT * FROM audience_epochs WHERE owner_id=$1 AND (($2::text IS NULL AND frozen_for IS NULL) OR id=$2) ORDER BY version")
            .bind(&a.id)
            .bind(&q.snapshot)
            .fetch_all(&mut *c)
            .await?;
    let mut out = vec![];
    for e in rows {
        let mut v = e.value();
        if !q.compact {
            v["granted_recipients"] = json!(recipients(&mut c, &e.id).await?);
        }
        out.push(v);
    }
    let mut body = json!({"epochs":out,"minimum_versions":{"met":a.met_min_version,"close":a.close_min_version}});
    if q.compact && q.snapshot.is_none() {
        // Eligible (connection, epoch) pairs without a grant: what a newly met person needs.
        let missing: Vec<(String, String)> = sqlx::query_as("SELECT e.id, c.peer_id FROM audience_epochs e JOIN connections c ON c.owner_id=e.owner_id AND c.active AND ((e.kind='met' AND e.version>=c.min_met_version) OR (e.kind='close' AND e.version>=c.min_close_version)) WHERE e.owner_id=$1 AND e.frozen_for IS NULL AND NOT EXISTS (SELECT 1 FROM audience_grants g WHERE g.epoch_id=e.id AND g.recipient_id=c.peer_id)")
            .bind(&a.id)
            .fetch_all(&mut *c)
            .await?;
        body["missing"] = json!(missing
            .into_iter()
            .map(|(e, p)| json!({"epoch_id":e,"recipient_id":p}))
            .collect::<Vec<_>>());
    }
    Ok(Json(body))
}
async fn audience(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(kind): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !["met", "close"].contains(&kind.as_str()) {
        return Err(ApiError::invalid("invalid_audience"));
    }
    let mut c = s.pool.acquire().await?;
    let Some(e) = latest(&mut c, &a.id, &kind).await? else {
        return Ok(Json(json!({"epoch":null,"ready":false})));
    };
    let min = if kind == "met" {
        a.met_min_version
    } else {
        a.close_min_version
    };
    let granted = recipients(&mut c, &e.id).await?;
    let required: HashSet<String> = peers(&mut c, &a.id, &kind)
        .await?
        .into_iter()
        .filter(|c| {
            if kind == "met" {
                c.min_met_version <= e.version
            } else {
                c.min_close_version <= e.version
            }
        })
        .map(|c| c.peer_id)
        .collect();
    Ok(Json(
        json!({"epoch":e.value(),"ready":e.version>=min&&required.is_subset(&granted)}),
    ))
}
async fn epoch_create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<EpochCreate>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let a = account(&mut tx, &a.id, true).await?;
    let epoch = store_epoch(&mut tx, &a, d, None).await?;
    tx.commit().await?;
    Ok(Json(json!({"id":epoch.id,"version":epoch.version})))
}

async fn store_epoch(
    tx: &mut PgConnection,
    a: &Account,
    d: EpochCreate,
    frozen_for: Option<&str>,
) -> Result<Epoch> {
    if !["met", "close"].contains(&d.kind.as_str())
        || d.expected_version < 0
        // One audience version carries a grant per met contact; 10,000 ≈ 24 MB of hybrid packets.
        || d.grants.len() > 10_000
        || !d.owner_envelope.is_object()
    {
        return Err(ApiError::invalid("invalid_request"));
    }
    opaque_id(&d.id)?;
    envelope(&d.owner_envelope, false)?;
    let version = latest(tx, &a.id, &d.kind)
        .await?
        .map(|e| e.version)
        .unwrap_or(0);
    if version != d.expected_version {
        return Err(ApiError::new(409, "stale_audience_version"));
    }
    if frozen_for.is_some() && (version == 0 || d.previous.is_some()) {
        return Err(ApiError::invalid("invalid_schedule_audience"));
    }
    let version = if frozen_for.is_some() {
        version
    } else {
        version + 1
    };
    let mut manifest = json!({"purpose":"audience-epoch","owner_id":a.id,"epoch_id":d.id,"kind":d.kind,"version":version,"owner_envelope":d.owner_envelope});
    if let Some(post) = frozen_for {
        manifest["frozen_for"] = json!(post);
    }
    match &d.key_check {
        Some(k) if k.len() == 64 && k.bytes().all(|b| b.is_ascii_hexdigit()) => {
            manifest["key_check"] = json!(k)
        }
        Some(_) => return Err(ApiError::invalid("invalid_key_check")),
        None if d.kind == "close" => return Err(ApiError::invalid("key_check_required")),
        None => {}
    }
    if let Some(previous) = &d.previous {
        envelope(previous, false)?;
        if version == 0 {
            return Err(ApiError::invalid("no_previous_version"));
        }
        manifest["previous"] = previous.clone();
    }
    let links = links_of(tx, &a.id, d.grants.iter()).await?;
    if d.pq == Some(true) {
        if d.grants.iter().any(|p| !grant_pq(p, &links)) {
            return Err(ApiError::invalid("pq_flag_mismatch"));
        }
        manifest["pq"] = json!(true);
    }
    verify(&a.signing_public_key, &manifest, &d.signature)?;
    let e = Epoch {
        id: d.id,
        owner_id: a.id.clone(),
        kind: d.kind,
        version,
        frozen_for: frozen_for.map(str::to_owned),
        owner_envelope: d.owner_envelope,
        signed_manifest: json!({"message":manifest,"signature":d.signature}),
    };
    sqlx::query("INSERT INTO audience_epochs(id,owner_id,kind,version,owner_envelope,signed_manifest,frozen_for)VALUES($1,$2,$3,$4,$5,$6,$7)").bind(&e.id).bind(&e.owner_id).bind(&e.kind).bind(e.version).bind(&e.owner_envelope).bind(&e.signed_manifest).bind(frozen_for).execute(&mut *tx).await?;
    // Thousands of grants: one connection query, checks in memory, one bulk insert.
    let connections: HashMap<String, Connection> =
        sqlx::query_as::<_, Connection>("SELECT * FROM connections WHERE owner_id=$1")
            .bind(&a.id)
            .fetch_all(&mut *tx)
            .await?
            .into_iter()
            .map(|c| (c.peer_id.clone(), c))
            .collect();
    let mut granted = HashSet::new();
    let mut ids = Vec::with_capacity(d.grants.len());
    let mut packets = Vec::with_capacity(d.grants.len());
    for p in &d.grants {
        let id = grant_recipient(a, &e, p)?;
        authorize_grant(a, &e, p, connections.get(&id), &links)?;
        if !granted.insert(id.clone()) {
            return Err(ApiError::invalid("duplicate_recipient"));
        }
        ids.push(id);
        packets.push(p.value().to_string());
    }
    for (ids, packets) in ids.chunks(5000).zip(packets.chunks(5000)) {
        sqlx::query("INSERT INTO audience_grants(epoch_id,recipient_id,packet) SELECT $1, r, p::json FROM unnest($2::text[],$3::text[]) AS t(r,p)")
            .bind(&e.id)
            .bind(ids)
            .bind(packets)
            .execute(&mut *tx)
            .await?;
    }
    let required: HashSet<_> = peers(tx, &a.id, &e.kind)
        .await?
        .into_iter()
        .map(|c| c.peer_id)
        .collect();
    if granted != required {
        return Err(ApiError::new(409, "incomplete_audience_grants"));
    }
    Ok(e)
}
async fn grant_add(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<SignedPacket>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    account(&mut tx, &a.id, true).await?;
    let e = epoch(&mut tx, &id)
        .await?
        .filter(|e| e.owner_id == a.id && e.frozen_for.is_none())
        .ok_or_else(ApiError::unavailable)?;
    let recipient = validate_grant(&mut tx, &a, &e, &d).await?;
    let existing: Option<Value> = sqlx::query_scalar(
        "SELECT packet FROM audience_grants WHERE epoch_id=$1 AND recipient_id=$2",
    )
    .bind(&id)
    .bind(&recipient)
    .fetch_optional(&mut *tx)
    .await?;
    if existing.as_ref().is_some_and(|v| *v != d.value()) {
        return Err(ApiError::new(409, "grant_already_exists"));
    }
    if existing.is_none() {
        sqlx::query("INSERT INTO audience_grants(epoch_id,recipient_id,packet)VALUES($1,$2,$3)")
            .bind(id)
            .bind(recipient)
            .bind(d.value())
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await?;
    Ok(Json(json!({"granted":true})))
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct GrantItem {
    epoch_id: String,
    packet: SignedPacket,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct GrantBatch {
    grants: Vec<GrantItem>,
}
/// Missing grants for several own epochs in one request (up to 10,000): one epoch query, one
/// connection query, one lookup of existing grants and one bulk insert. Grants that already
/// exist with the same packet are skipped; a different existing packet is a conflict.
async fn grants_batch(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<GrantBatch>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if d.grants.is_empty() || d.grants.len() > 10_000 {
        return Err(ApiError::invalid("invalid_batch"));
    }
    let mut epoch_ids: Vec<String> = d.grants.iter().map(|g| g.epoch_id.clone()).collect();
    epoch_ids.sort();
    epoch_ids.dedup();
    for id in &epoch_ids {
        opaque_id(id)?;
    }
    let mut tx = s.pool.begin().await?;
    let a = account(&mut tx, &a.id, true).await?;
    let epochs: HashMap<String, Epoch> = sqlx::query_as::<_, Epoch>(
        "SELECT * FROM audience_epochs WHERE id=ANY($1) AND owner_id=$2 AND frozen_for IS NULL",
    )
    .bind(&epoch_ids)
    .bind(&a.id)
    .fetch_all(&mut *tx)
    .await?
    .into_iter()
    .map(|e| (e.id.clone(), e))
    .collect();
    if epochs.len() != epoch_ids.len() {
        return Err(ApiError::unavailable());
    }
    let connections: HashMap<String, Connection> =
        sqlx::query_as::<_, Connection>("SELECT * FROM connections WHERE owner_id=$1")
            .bind(&a.id)
            .fetch_all(&mut *tx)
            .await?
            .into_iter()
            .map(|c| (c.peer_id.clone(), c))
            .collect();
    // The current version of each kind: its signed `pq` flag says every grant is hybrid, so an
    // X25519-only grant may not be added to it (the author rotates instead). Older versions may
    // still gain classical grants (history for a connection on an older client).
    let mut current: HashMap<String, i32> = HashMap::new();
    for kind in ["met", "close"] {
        if let Some(e) = latest(&mut tx, &a.id, kind).await? {
            current.insert(e.id.clone(), e.version);
        }
    }
    let links = links_of(&mut tx, &a.id, d.grants.iter().map(|g| &g.packet)).await?;
    let mut pairs = HashSet::new();
    let mut items = Vec::with_capacity(d.grants.len());
    for g in &d.grants {
        let e = &epochs[&g.epoch_id];
        if current.contains_key(&e.id)
            && e.signed_manifest["message"]["pq"] == true
            && !grant_pq(&g.packet, &links)
        {
            return Err(ApiError::new(409, "pq_audience_version"));
        }
        let recipient = grant_recipient(&a, e, &g.packet)?;
        authorize_grant(&a, e, &g.packet, connections.get(&recipient), &links)?;
        if !pairs.insert((g.epoch_id.clone(), recipient.clone())) {
            return Err(ApiError::invalid("duplicate_recipient"));
        }
        items.push((g.epoch_id.clone(), recipient, g.packet.value()));
    }
    let (es, rs): (Vec<String>, Vec<String>) =
        items.iter().map(|(e, r, _)| (e.clone(), r.clone())).unzip();
    let existing: HashMap<(String, String), Value> = sqlx::query_as::<_, (String, String, Value)>(
        "SELECT g.epoch_id,g.recipient_id,g.packet FROM audience_grants g JOIN unnest($1::text[],$2::text[]) AS t(e,r) ON g.epoch_id=t.e AND g.recipient_id=t.r",
    )
    .bind(&es)
    .bind(&rs)
    .fetch_all(&mut *tx)
    .await?
    .into_iter()
    .map(|(e, r, p)| ((e, r), p))
    .collect();
    let (mut ne, mut nr, mut np) = (vec![], vec![], vec![]);
    let mut skipped = 0;
    for (e, r, p) in items {
        match existing.get(&(e.clone(), r.clone())) {
            Some(old) if *old == p => skipped += 1,
            Some(_) => return Err(ApiError::new(409, "grant_already_exists")),
            None => {
                ne.push(e);
                nr.push(r);
                np.push(p.to_string());
            }
        }
    }
    for ((e, r), p) in ne.chunks(5000).zip(nr.chunks(5000)).zip(np.chunks(5000)) {
        sqlx::query("INSERT INTO audience_grants(epoch_id,recipient_id,packet) SELECT e, r, p::json FROM unnest($1::text[],$2::text[],$3::text[]) AS t(e,r,p)")
            .bind(e)
            .bind(r)
            .bind(p)
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await?;
    Ok(Json(json!({"granted":ne.len(),"skipped":skipped})))
}
async fn grants(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<GrantQuery>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let ids: Vec<_> = q.epoch_ids.split(',').collect();
    if ids.len() > 100 {
        return Err(ApiError::invalid("invalid_batch"));
    }
    for id in &ids {
        opaque_id(id)?;
    }
    let mut c = s.pool.acquire().await?;
    let rows: Vec<Epoch> = sqlx::query_as("SELECT * FROM audience_epochs WHERE id=ANY($1)")
        .bind(&ids)
        .fetch_all(&mut *c)
        .await?;
    let mut out = vec![];
    for e in rows {
        if e.owner_id != a.id && eligible(&mut c, &e, &a.id).await? {
            let p: Value = sqlx::query_scalar(
                "SELECT packet FROM audience_grants WHERE epoch_id=$1 AND recipient_id=$2",
            )
            .bind(&e.id)
            .bind(&a.id)
            .fetch_one(&mut *c)
            .await?;
            let mut entry = json!({"epoch_id":e.id,"kind":e.kind,"version":e.version,"manifest":e.signed_manifest,"packet":p,"author":public(&account(&mut c,&e.owner_id,false).await?)});
            if let Some(link) = link_for(&mut c, &a.id, &entry["packet"]).await? {
                entry["link"] = link;
            }
            out.push(entry);
        }
    }
    Ok(Json(json!({"grants":out})))
}
/// A private post may only use the author's latest audience version, after every current
/// member of it has a grant.
pub(crate) async fn check_private_epoch(
    tx: &mut PgConnection,
    a: &Account,
    eid: &str,
) -> Result<()> {
    opaque_id(eid)?;
    let e = epoch(&mut *tx, eid)
        .await?
        .filter(|e| e.owner_id == a.id)
        .ok_or_else(|| ApiError::new(403, "wrong_audience"))?;
    let latest = latest(&mut *tx, &a.id, &e.kind)
        .await?
        .ok_or_else(|| ApiError::new(403, "wrong_audience"))?;
    let min = if e.kind == "met" {
        a.met_min_version
    } else {
        a.close_min_version
    };
    if e.id != latest.id || e.version < min {
        return Err(ApiError::new(409, "audience_rotation_required"));
    }
    let granted = recipients(&mut *tx, &e.id).await?;
    let expected: HashSet<_> = peers(&mut *tx, &a.id, &e.kind)
        .await?
        .into_iter()
        .filter(|c| {
            if e.kind == "met" {
                c.min_met_version <= e.version
            } else {
                c.min_close_version <= e.version
            }
        })
        .map(|c| c.peer_id)
        .collect();
    if !expected.is_subset(&granted) {
        return Err(ApiError::new(409, "audience_grants_pending"));
    }
    Ok(())
}
async fn post_create(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(mut d): ApiJson<PostCreate>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    // Posting is free for every signed-up account for now (owner decision 28 Nov 2026); guests
    // cannot post. The per-account limits (limits.rs) and strikes still apply.
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    crate::strikes::check_can_post(&s, &a, d.header["visibility"] == "public").await?;
    if !d.header.is_object() || !d.payload.is_object() {
        return Err(ApiError::invalid("invalid_request"));
    }
    if d.schedule_at.is_none() && d.schedule_audience.is_some() {
        return Err(ApiError::invalid("invalid_schedule_audience"));
    }
    if !d.header["parent_id"].is_null() {
        if d.schedule_at.is_some() {
            return Err(ApiError::invalid("invalid_scheduled_post"));
        }
        crate::notifications::check_previews(d.previews.as_ref())?;
        return comment_create(s, ip, a, d).await;
    }
    let mut tx = s.pool.begin().await?;
    let a = account(&mut tx, &a.id, true).await?;
    let h = &d.header;
    // Events and projects add `kind` and `revision` to the signed header.
    let kind = crate::gatherings::header_kind(h)?;
    if !crate::gatherings::header_exact(h, &crate::gatherings::header_keys(kind))
        || h["v"] != 1
        || h["author_id"] != a.id
        || ![json!("private"), json!("public")].contains(&h["visibility"])
        || (kind != "post" && (h["revision"] != 0 || !h["parent_id"].is_null()))
        || (kind == "post" && !d.invites.is_empty())
    {
        return Err(ApiError::invalid("invalid_header"));
    }
    let id = string(h, "post_id")?;
    opaque_id(id)?;
    opaque_id(string(h, "root_id")?)?;
    verify(&a.signing_public_key, h, &d.signature)?;
    verify(&a.signing_public_key, &notice(h), &d.notice_signature)?;
    let wrapped = d.wrapped_key.clone().unwrap_or(Value::Null);
    if h["payload_digest"] != digest(&d.payload) || h["key_digest"] != digest(&wrapped) {
        return Err(ApiError::invalid("payload_binding_failed"));
    }
    if h["root_id"] != id {
        return Err(ApiError::invalid("wrong_root"));
    }
    let request_hash =
        digest(&serde_json::to_value(&d).map_err(|_| ApiError::invalid("invalid_request"))?);
    if let Some(p) = fetch_post(&mut tx, id).await? {
        if p.request_hash != request_hash {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
        let status = if p.status == "awaiting_paid_answer" {
            "needs_paid_promotion_answer"
        } else {
            &p.status
        };
        return Ok(Json(
            json!({"id":p.id,"status":status,"created_at":timestamp(p.created_at),"scheduled_at":p.scheduled_at}),
        ));
    }
    if let Some(at) = d.schedule_at {
        let now = s.now();
        if kind != "post" || at <= now || at > now + chrono::Duration::days(30) {
            return Err(ApiError::invalid("invalid_schedule_date"));
        }
        // No per-day count of scheduling itself any more (owner, 23 Dec 2026): each post counts
        // for the day it goes out (the quota below), plus a cap on how many wait at once.
        let pending: i64 = sqlx::query_scalar(
            "SELECT count(*) FROM posts WHERE author_id=$1 AND scheduled_at IS NOT NULL
               AND status IN ('scheduled','pending_moderation','awaiting_paid_answer')",
        )
        .bind(&a.id)
        .fetch_one(&mut *tx)
        .await?;
        let most = s.settings.limits.scheduled_waiting;
        if pending >= most {
            return Err(ApiError::new(429, "scheduled_waiting_full").with(json!({"limit": most})));
        }
    }
    let status = if h["visibility"] == "private" && d.schedule_at.is_some() {
        let snapshot = d
            .schedule_audience
            .take()
            .ok_or_else(|| ApiError::invalid("invalid_schedule_audience"))?;
        if h["epoch_id"] != snapshot.id || !d.invites.is_empty() {
            return Err(ApiError::invalid("invalid_schedule_audience"));
        }
        store_epoch(&mut tx, &a, snapshot, Some(id)).await?;
        envelope(&d.payload, false)?;
        envelope(&wrapped, false)?;
        "scheduled"
    } else if h["visibility"] == "private" && h["epoch_id"].is_null() {
        // Invited connections only (events): the author keeps the key sealed to themself.
        if kind != "event" {
            return Err(ApiError::new(403, "wrong_audience"));
        }
        crate::gatherings::check_invites(&mut tx, &a, id, &d.invites).await?;
        envelope(&d.payload, false)?;
        envelope(&wrapped, true)?;
        "published"
    } else if h["visibility"] == "private" {
        if !d.invites.is_empty() {
            return Err(ApiError::invalid("invalid_request"));
        }
        check_private_epoch(&mut tx, &a, string(h, "epoch_id")?).await?;
        envelope(&d.payload, false)?;
        envelope(&wrapped, false)?;
        "published"
    } else if kind != "post" {
        if !h["epoch_id"].is_null() || !wrapped.is_null() || !d.invites.is_empty() {
            return Err(ApiError::invalid("invalid_public_post"));
        }
        crate::gatherings::valid_public(kind, &d.payload, &d.media_refs)?;
        if s.settings.allow_development_fixtures && s.settings.moderation.provider == "none" {
            "development_fixture"
        } else {
            "pending_moderation"
        }
    } else {
        if !h["epoch_id"].is_null() || !wrapped.is_null() || d.schedule_audience.is_some() {
            return Err(ApiError::invalid("invalid_public_post"));
        }
        valid_public_body(&d, false)?;
        crate::moderation_flow::validate_public_documents(&s, &d.payload["media"]).await?;
        if s.settings.allow_development_fixtures && s.settings.moderation.provider == "none" {
            // Development fixtures without a moderation provider stay unchecked fixtures.
            if d.schedule_at.is_some() {
                "scheduled"
            } else {
                "development_fixture"
            }
        } else {
            "pending_moderation"
        }
    };
    if kind == "post" && (d.hidden_place.is_some() || d.signup.is_some()) {
        return Err(ApiError::invalid("invalid_request"));
    }
    let settings = crate::gatherings::settings_of(
        kind,
        h["visibility"] == "public",
        &d.payload,
        d.hidden_place.as_ref(),
        d.signup.as_ref(),
    )?;
    if let Some(place) = &settings.place {
        crate::gatherings::require_space(&mut tx, Some(place), true).await?;
    }
    if d.paid_partnership.is_some() && (h["visibility"] != "public" || kind != "post") {
        // A met or close-friends post keeps the label inside its encrypted body.
        return Err(ApiError::invalid("paid_partnership_in_body"));
    }
    // Publishing (root posts, events, projects) needs Plus or higher; Free accounts may reply
    // (docs/specs/subscriptions.md, owner decisions 14 Dec 2026).
    let public = h["visibility"] == "public";
    if kind != "post" || h["parent_id"].as_str().is_none() {
        let plan = crate::quota::require_publishing(&mut tx, &s, &a, kind).await?;
        if kind == "event" && public {
            crate::gatherings::within_horizon(&s, plan, &d.payload)?;
        }
    }
    // Monthly and daily quotas of the account's plan; rolled back with the transaction if the
    // post fails later. Events and projects are unlimited (an anti-spam cap below); only their
    // media count. Media already counted by the upload-time AI check are not counted again.
    let mut usage = post_usage(&d, public, Counted::NewPost, &s.settings.limits.quotas);
    if kind != "post" {
        usage.retain(|(m, _)| {
            !matches!(
                m,
                crate::limits::Metric::Posts
                    | crate::limits::Metric::PublicPosts
                    | crate::limits::Metric::PrivatePosts
            )
        });
    }
    if public {
        crate::quota::take_prepaid(&mut tx, &a.id, &d.payload, &mut usage).await?;
    }
    // A scheduled post counts for the day and month it goes out, not the day it is made.
    let charged = crate::quota::charge_at(&mut tx, &s, &a, &usage, d.schedule_at).await?;
    let tier = s.settings.limits.tier(&a);
    let (scope, window, code) = match kind {
        "event" => ("event", &tier.events, "event_rate_limited"),
        "project" => ("project", &tier.projects, "project_rate_limited"),
        _ if d.schedule_at.is_some() => (
            "scheduled-post",
            &tier.scheduled_posts,
            "scheduled_too_fast",
        ),
        _ => ("post", &tier.posts, "post_rate_limited"),
    };
    crate::limits::check_actor(
        &s,
        &a,
        &ip,
        scope,
        window,
        &crate::limits::Window::default(),
        code,
    )
    .await?;
    if !d.media_refs.is_empty() {
        crate::media::attach_to_post(&mut tx, &a.id, id, &d.media_refs).await?;
    }
    let p:Post=sqlx::query_as("INSERT INTO posts(id,author_id,parent_id,root_id,epoch_id,visibility,header,signature,notice_signature,payload,wrapped_key,status,request_hash,kind,scheduled_at)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15)RETURNING *").bind(id).bind(&a.id).bind(h["parent_id"].as_str()).bind(string(h,"root_id")?).bind(h["epoch_id"].as_str()).bind(string(h,"visibility")?).bind(h).bind(&d.signature).bind(&d.notice_signature).bind(&d.payload).bind(d.wrapped_key.as_ref()).bind(status).bind(request_hash).bind(kind).bind(d.schedule_at).fetch_one(&mut *tx).await?;
    if kind != "post" {
        crate::gatherings::after_write(&mut tx, &p, &d.invites, false).await?;
        crate::gatherings::store_settings(&mut tx, &p, &settings).await?;
    }
    if d.paid_partnership.is_some() {
        sqlx::query("UPDATE posts SET paid_partnership=$2 WHERE id=$1")
            .bind(id)
            .bind(d.paid_partnership)
            .execute(&mut *tx)
            .await?;
    }
    if d.schedule_at.is_some() {
        crate::quota::keep_scheduled_charges(&mut tx, id, &a.id, &charged).await?;
    }
    if d.schedule_at.is_none() {
        sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('post.created',$1)")
            .bind(id)
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await?;
    if p.status == "pending_moderation" {
        // Checked before anyone else can see it; an unavailable checker leaves it pending. A
        // post that looks like paid promotion first asks its author (`needs_paid_promotion_answer`).
        let (status, moderation) =
            crate::moderation_flow::moderate_post_nudged(&s, &p.id, kind == "post").await?;
        return Ok(Json(
            json!({"id":p.id,"status":status,"moderation":moderation,"created_at":timestamp(p.created_at),"scheduled_at":p.scheduled_at}),
        ));
    }
    Ok(Json(
        json!({"id":p.id,"status":p.status,"created_at":timestamp(p.created_at),"scheduled_at":p.scheduled_at}),
    ))
}
async fn post_get(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut c = s.pool.acquire().await?;
    let found = fetch_post(&mut c, &id).await?;
    // A post shared into a chat (docs/specs/chat-shared-items.md): its card says "deleted" once
    // the author deleted it (the tombstone holds the opaque id only, for 30 days).
    if found.as_ref().is_none_or(|p| p.status == "deleted") && tombstoned(&mut c, &id).await? {
        return Err(ApiError::new(410, "deleted"));
    }
    let p = found.ok_or_else(ApiError::unavailable)?;
    let own = p.author_id == a.id && p.status != "deleted";
    if !(published(&p) || own)
        || !context(&mut c, &p, &a.id).await?
        || hidden(&mut c, &a.id, &p.id).await?
    {
        return Err(ApiError::unavailable());
    }
    Ok(Json(
        projection(&mut c, &p, &a.id, p.parent_id.is_some(), false, None).await?,
    ))
}
/// Readers must be able to open the current post and the audience of each archived version.
async fn post_edit_history(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let viewer = if h.contains_key(axum::http::header::AUTHORIZATION) {
        Some(current_device(&s, &h).await?)
    } else {
        None
    };
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let p: Post = sqlx::query_as("SELECT * FROM posts WHERE id=$1 FOR SHARE")
        .bind(&id)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    let reader = viewer.as_ref().map(|viewer| viewer.id.as_str());
    if p.kind != "post"
        || p.parent_id.is_some()
        || !published(&p)
        || (reader.is_none() && (p.visibility != "public" || p.status != "published"))
    {
        return Err(ApiError::unavailable());
    }
    if let Some(reader) = reader {
        if !body(&mut tx, &p, reader).await? || hidden(&mut tx, reader, &id).await? {
            return Err(ApiError::unavailable());
        }
    }
    let author = account(&mut tx, &p.author_id, false).await?;
    if reader.is_none() && (author.synthetic || author.username.is_none()) {
        return Err(ApiError::unavailable());
    }

    let rows: Vec<(i32, chrono::DateTime<chrono::Utc>, Value)> = sqlx::query_as(
        "SELECT revision,version_at,record FROM post_edit_history WHERE post_id=$1 ORDER BY revision DESC",
    )
    .bind(&id)
    .fetch_all(&mut *tx)
    .await?;
    let mut permissions = HashMap::new();
    let mut versions = Vec::new();
    for (revision, at, mut record) in rows {
        let header = &record["header"];
        if reader != Some(p.author_id.as_str()) && header["visibility"] != "public" {
            let Some(reader) = reader else {
                continue;
            };
            let Some(epoch_id) = header["epoch_id"].as_str() else {
                continue;
            };
            let allowed = match permissions.get(epoch_id) {
                Some(allowed) => *allowed,
                None => {
                    let allowed = match epoch(&mut tx, epoch_id).await? {
                        Some(epoch) => eligible(&mut tx, &epoch, reader).await?,
                        None => false,
                    };
                    permissions.insert(epoch_id.to_owned(), allowed);
                    allowed
                }
            };
            if !allowed {
                continue;
            }
        }
        record["id"] = json!(id);
        record["revision"] = json!(revision);
        record["created_at"] = json!(timestamp(at));
        record["author"] = public(&author);
        versions.push(record);
    }
    tx.commit().await?;
    Ok(Json(json!({"versions":versions})))
}
async fn replies(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    Query(q): Query<Page>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    if !(1..=100).contains(&q.limit) {
        return Err(ApiError::invalid("invalid_page"));
    }
    opaque_id(&id)?;
    let mut c = s.pool.acquire().await?;
    let p = fetch_post(&mut c, &id)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    // The author's own post that is not public yet (being checked, waiting for a person, hidden
    // or removed): no comments can exist or be added, but the author may open it. Say why
    // instead of a 404 (owner bug, 3 Dec 2026).
    if !published(&p)
        && p.author_id == a.id
        && [
            "pending_moderation",
            "held",
            "restricted",
            "removed",
            "awaiting_paid_answer",
        ]
        .contains(&p.status.as_str())
    {
        return Ok(Json(
            json!({"replies":[],"next_cursor":null,"closed":p.status}),
        ));
    }
    if !published(&p) || !body(&mut c, &p, &a.id).await? || !context(&mut c, &p, &a.id).await? {
        return Err(ApiError::unavailable());
    }
    let rows:Vec<Post>=sqlx::query_as("SELECT * FROM posts p WHERE parent_id=$1 AND status IN('published','development_fixture')AND($2::bigint IS NULL OR $2=0 OR sequence<$2)AND NOT EXISTS(SELECT 1 FROM post_hides h WHERE h.account_id=$4 AND h.post_id=p.id)ORDER BY sequence DESC LIMIT $3").bind(id).bind(q.before).bind(q.limit).bind(&a.id).fetch_all(&mut *c).await?;
    let cursor = if rows.len() as i64 == q.limit {
        rows.last().map(|p| p.sequence)
    } else {
        None
    };
    let mut out = vec![];
    for p in rows {
        out.push(projection(&mut c, &p, &a.id, true, false, None).await?)
    }
    Ok(Json(json!({"replies":out,"next_cursor":cursor})))
}
/// Root posts `reader` may see, newest first: own posts in any state but deleted (with their
/// moderation state), and published posts of connections, followees (feed) or one author
/// (profile page), each only with a body the reader is entitled to. Hidden posts are left out.
const ROOTS: &str = "SELECT p.* FROM posts p WHERE p.parent_id IS NULL
    AND (p.status IN('published','development_fixture') OR (p.author_id=$1 AND p.scheduled_at IS NULL AND p.status IN('pending_moderation','held','restricted','removed','awaiting_paid_answer')))
    AND ($4::text IS NOT NULL OR p.author_id=$1 OR p.author_id IN(SELECT peer_id FROM connections WHERE owner_id=$1 AND active) OR p.author_id IN(SELECT peer_id FROM follow_edges WHERE owner_key=$5))
    AND ($4::text IS NULL OR p.author_id=$4)
    AND (p.author_id=$1 OR p.visibility='public' OR p.id IN(SELECT post_id FROM post_invites WHERE recipient_id=$1) OR p.epoch_id IN(SELECT e.id FROM audience_epochs e JOIN audience_grants g ON g.epoch_id=e.id JOIN connections c ON c.owner_id=e.owner_id AND c.peer_id=$1 WHERE g.recipient_id=$1 AND c.active AND((e.kind='met' AND e.version>=c.min_met_version)OR(e.kind='close' AND e.version>=c.min_close_version))))
    AND NOT EXISTS(SELECT 1 FROM post_hides h WHERE h.account_id=$1 AND h.post_id=p.id)
    AND p.kind=$6
    AND ($2::bigint IS NULL OR $2=0 OR p.sequence<$2)";
pub(crate) async fn roots(
    c: &mut PgConnection,
    reader: &str,
    author: Option<&str>,
    kind: &str,
    q: &Page,
) -> Result<Value> {
    root_page(c, reader, author, kind, q, false).await
}

async fn root_page(
    c: &mut PgConnection,
    reader: &str,
    author: Option<&str>,
    kind: &str,
    q: &Page,
    pinned: bool,
) -> Result<Value> {
    if !(1..=100).contains(&q.limit) {
        return Err(ApiError::invalid("invalid_page"));
    }
    let query = if pinned {
        format!("{ROOTS} AND p.profile_pinned_at IS NOT NULL AND p.status IN('published','development_fixture')
                         ORDER BY p.profile_pinned_at DESC, p.sequence DESC LIMIT $3")
    } else {
        format!("{ROOTS} ORDER BY p.sequence DESC LIMIT $3")
    };
    let rows: Vec<Post> = sqlx::query_as(&query)
        .bind(reader)
        .bind(q.before)
        .bind(q.limit)
        .bind(author)
        .bind(crate::security::follower_key(reader))
        .bind(kind)
        .fetch_all(&mut *c)
        .await?;
    let cursor = if rows.len() as i64 == q.limit {
        rows.last().map(|p| p.sequence)
    } else {
        None
    };
    // Keep feed work bounded by the page rather than issuing one author query per post.
    let author_ids: Vec<_> = rows
        .iter()
        .map(|p| p.author_id.as_str())
        .collect::<HashSet<_>>()
        .into_iter()
        .collect();
    let authors: Vec<Account> = sqlx::query_as("SELECT * FROM accounts WHERE id=ANY($1)")
        .bind(&author_ids)
        .fetch_all(&mut *c)
        .await?;
    let authors: HashMap<_, _> = authors.into_iter().map(|a| (a.id.clone(), a)).collect();
    let epoch_ids: Vec<_> = rows
        .iter()
        .filter_map(|p| p.epoch_id.as_deref())
        .collect::<HashSet<_>>()
        .into_iter()
        .collect();
    let kinds: HashMap<String, String> = if epoch_ids.is_empty() {
        HashMap::new()
    } else {
        sqlx::query_as("SELECT id,kind FROM audience_epochs WHERE id=ANY($1)")
            .bind(&epoch_ids)
            .fetch_all(&mut *c)
            .await?
            .into_iter()
            .collect()
    };
    let mut out = vec![];
    for p in rows {
        let author = authors
            .get(&p.author_id)
            .ok_or_else(ApiError::unavailable)?;
        let mut view = projection(c, &p, reader, false, true, Some(author)).await?;
        if let Some(kind) = p.epoch_id.as_ref().and_then(|id| kinds.get(id)) {
            view["audience_kind"] = json!(kind);
        } else if p.visibility == "private" {
            view["audience_kind"] = json!("invited");
        }
        out.push(view);
    }
    Ok(json!({"posts":out,"next_cursor":cursor}))
}
async fn feed(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<Page>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let mut c = s.pool.acquire().await?;
    Ok(Json(roots(&mut c, &a.id, None, "post", &q).await?))
}
/// One person's posts as the reader may see them (the profile Posts tab).
async fn author_posts(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    Query(q): Query<Page>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&id)?;
    let mut c = s.pool.acquire().await?;
    let mut page = roots(&mut c, &a.id, Some(&id), "post", &q).await?;
    if q.before.is_none_or(|before| before == 0) {
        let pinned = root_page(&mut c, &a.id, Some(&id), "post", &q, true).await?;
        page["pinned_posts"] = pinned["posts"].clone();
    }
    Ok(Json(page))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ProfilePin {
    pinned: bool,
}

async fn profile_pin(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(input): ApiJson<ProfilePin>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let timestamp: Option<Option<chrono::DateTime<chrono::Utc>>> = sqlx::query_scalar(
        "UPDATE posts SET profile_pinned_at=CASE WHEN $3 THEN COALESCE(profile_pinned_at,now()) ELSE NULL END
         WHERE id=$1 AND author_id=$2 AND kind='post' AND parent_id IS NULL
           AND status IN('published','development_fixture') RETURNING profile_pinned_at",
    )
    .bind(&id)
    .bind(&a.id)
    .bind(input.pinned)
    .fetch_optional(&s.pool)
    .await?;
    let timestamp = timestamp.ok_or_else(ApiError::unavailable)?;
    Ok(Json(
        json!({"id":id,"profile_pinned_at":timestamp.map(self::timestamp)}),
    ))
}

pub(crate) async fn hidden(c: &mut PgConnection, reader: &str, post: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM post_hides WHERE account_id=$1 AND post_id=$2)",
    )
    .bind(reader)
    .bind(post)
    .fetch_one(c)
    .await?)
}
/// The author deletes a post: body, key wrapper and media references go at once (media
/// chunks are removed by maintenance), replies lose their parent and disappear with it.
async fn post_delete(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let p: Option<(String, String)> =
        sqlx::query_as("SELECT author_id,status FROM posts WHERE id=$1 FOR UPDATE")
            .bind(&id)
            .fetch_optional(&mut *tx)
            .await?;
    let Some((author, status)) = p else {
        return Err(ApiError::unavailable());
    };
    if author != a.id {
        return Err(ApiError::unavailable());
    }
    if status != "published" && scheduling::has_buffer_jobs(&mut tx, &id).await? {
        return Err(ApiError::new(409, "scheduled_post_has_buffer_jobs"));
    }
    remove_post(&mut tx, &id, &status).await?;
    tx.commit().await?;
    let _ = crate::privacy::drain_objects(&s, 200).await;
    Ok(Json(json!({"id":id,"deleted":true})))
}
async fn tombstoned(c: &mut PgConnection, id: &str) -> Result<bool> {
    Ok(
        sqlx::query_scalar::<_, i32>("SELECT 1 FROM post_tombstones WHERE id=$1")
            .bind(id)
            .fetch_optional(c)
            .await?
            .is_some(),
    )
}
/// Delete a post or comment inside the caller's transaction.
async fn remove_post(tx: &mut PgConnection, id: &str, status: &str) -> Result<()> {
    // A scheduled post gives back what it took from the day it would have gone out.
    crate::quota::refund_scheduled(&mut *tx, id).await?;
    // Shared posts' chat cards say "Post deleted" (docs/specs/chat-shared-items.md).
    sqlx::query(
        "INSERT INTO post_tombstones(id) SELECT id FROM posts
          WHERE id=$1 AND parent_id IS NULL AND kind='post' ON CONFLICT DO NOTHING",
    )
    .bind(id)
    .execute(&mut *tx)
    .await?;
    // Events: attendees learn it was cancelled; RSVPs, invites and the index go first.
    crate::gatherings::before_delete(&mut *tx, id).await?;
    // Deleting removes everything at once (post, replies, likes, media), unless a report is
    // still open: then it is hidden and kept until the investigation is finished (the worker
    // purges it once every report on it is decided). docs/legal/data-inventory.md F13.
    // The same while its author is under a legal hold (legal.rs).
    if crate::privacy::under_investigation(&mut *tx, id).await?
        || crate::legal::post_author_held(&mut *tx, id).await?
    {
        if status != "deleted" {
            sqlx::query("UPDATE posts SET status='deleted',deleted_at=now() WHERE id=$1")
                .bind(id)
                .execute(&mut *tx)
                .await?;
        }
    } else {
        crate::privacy::purge_posts(&mut *tx, &[id.to_owned()]).await?;
    }
    sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('post.deleted',$1)")
        .bind(id)
        .execute(&mut *tx)
        .await?;
    Ok(())
}
/// author, visibility, kind, status, parent, moderation
type PaidRow = (
    String,
    String,
    String,
    String,
    Option<String>,
    Option<Value>,
);
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PaidPartnership {
    paid_partnership: bool,
}
/// The author sets or clears the paid partnership label of a public post at any time; a post
/// waiting for that answer (`awaiting_paid_answer`) is then published with the outcome its check
/// already had (no second check). Met and close-friends posts keep the label inside their
/// encrypted body and change it by an edit (`409 paid_partnership_in_body`).
async fn paid_partnership_set(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<PaidPartnership>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let row: Option<PaidRow> =
        sqlx::query_as(
            "SELECT author_id,visibility,kind,status,parent_id,moderation FROM posts WHERE id=$1 FOR UPDATE",
        )
        .bind(&id)
        .fetch_optional(&mut *tx)
        .await?;
    let Some((author, visibility, kind, status, parent, moderation)) = row else {
        return Err(ApiError::unavailable());
    };
    if author != a.id || kind != "post" || parent.is_some() || status == "deleted" {
        return Err(ApiError::unavailable());
    }
    if visibility != "public" {
        return Err(ApiError::new(409, "paid_partnership_in_body"));
    }
    crate::limits::check_actor(
        &s,
        &a,
        &ip,
        "post_edit",
        &s.settings.limits.tier(&a).post_edits,
        &crate::limits::Window::default(),
        "edit_rate_limited",
    )
    .await?;
    let next = if status == "awaiting_paid_answer"
        && !s.settings.beta_media_exception()
        && moderation
            .as_ref()
            .is_some_and(|v| v["beta_csam_deferred"] == true)
    {
        "pending_moderation".to_owned()
    } else if status == "awaiting_paid_answer" {
        moderation
            .as_ref()
            .and_then(|m| m["then"].as_str())
            .filter(|t| ["published", "held", "scheduled"].contains(t))
            .unwrap_or("held")
            .to_owned()
    } else {
        status
    };
    sqlx::query("UPDATE posts SET paid_partnership=$2,status=$3,updated_at=now() WHERE id=$1")
        .bind(&id)
        .bind(d.paid_partnership)
        .bind(&next)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(
        json!({"id":id,"status":next,"paid_partnership":d.paid_partnership}),
    ))
}
/// The author of a post deletes any comment under it (docs/specs/posting.md "Comments");
/// a comment's own author may use this route too (or `DELETE /posts/{id}`).
async fn comment_delete(
    State(s): State<AppState>,
    h: HeaderMap,
    Path((post, id)): Path<(String, String)>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    opaque_id(&post)?;
    opaque_id(&id)?;
    let mut tx = s.pool.begin().await?;
    let row: Option<(String, String, String, Option<String>)> = sqlx::query_as(
        "SELECT author_id,status,root_id,parent_id FROM posts WHERE id=$1 FOR UPDATE",
    )
    .bind(&id)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((author, status, root, parent)) = row else {
        return Err(ApiError::unavailable());
    };
    if root != post || parent.is_none() {
        return Err(ApiError::unavailable());
    }
    let post_author: Option<String> = sqlx::query_scalar("SELECT author_id FROM posts WHERE id=$1")
        .bind(&post)
        .fetch_optional(&mut *tx)
        .await?;
    if post_author.as_deref() != Some(a.id.as_str()) && author != a.id {
        return Err(ApiError::unavailable());
    }
    remove_post(&mut tx, &id, &status).await?;
    tx.commit().await?;
    let _ = crate::privacy::drain_objects(&s, 200).await;
    Ok(Json(
        json!({"id":id,"post_id":post,"deleted":true,"by":if author == a.id {"author"} else {"post_author"}}),
    ))
}
/// The plaintext body of a public post: text, an optional location and media matching the
/// referenced uploads (comments: text only).
fn valid_public_body(d: &PostCreate, comment: bool) -> Result<()> {
    let bad = || ApiError::invalid("invalid_public_body");
    let o = d.payload.as_object().ok_or_else(bad)?;
    let allowed: &[&str] = if comment {
        &["text"]
    } else {
        &["text", "location", "media", "poll"]
    };
    let max = if comment {
        MAX_COMMENT_TEXT
    } else {
        MAX_POST_TEXT
    };
    if !o.contains_key("text")
        || o.keys().any(|k| !allowed.contains(&k.as_str()))
        || (o.contains_key("location") && !valid_location(&d.payload["location"]))
        || (o.contains_key("media")
            && !crate::moderation_flow::valid_public_media(&d.payload["media"], &d.media_refs))
        || (!o.contains_key("media") && !d.media_refs.is_empty())
        || d.payload["text"]
            .as_str()
            .is_none_or(|t| t.chars().count() > max)
    {
        return Err(bad());
    }
    if let Some(poll) = o.get("poll") {
        crate::post_polls::validate(poll)?;
    }
    Ok(())
}
/// A comment (reply) inherits its post's audience (docs/specs/posting.md "Comments"). On a
/// public post it is public, text only, and checked before anyone else sees it. On a met or
/// close-friends post it is sealed for that post's audience version: its content key is
/// wrapped with the post's audience key, which every reader of the post holds, so exactly the
/// post's audience can read it. It is checked only when reported.
async fn comment_create(
    s: AppState,
    ip: ClientIp,
    a: Account,
    d: PostCreate,
) -> Result<Json<Value>> {
    let mut tx = s.pool.begin().await?;
    let a = account(&mut tx, &a.id, true).await?;
    let h = &d.header;
    if !crate::gatherings::header_exact(h, &crate::gatherings::header_keys("post"))
        || h["v"] != 1
        || h["author_id"] != a.id
        || ![json!("private"), json!("public")].contains(&h["visibility"])
        || !d.invites.is_empty()
    {
        return Err(ApiError::invalid("invalid_header"));
    }
    if !d.media_refs.is_empty() {
        return Err(ApiError::invalid("comments_are_text_only"));
    }
    let id = string(h, "post_id")?;
    opaque_id(id)?;
    let parent = string(h, "parent_id")?;
    opaque_id(parent)?;
    opaque_id(string(h, "root_id")?)?;
    verify(&a.signing_public_key, h, &d.signature)?;
    verify(&a.signing_public_key, &notice(h), &d.notice_signature)?;
    let wrapped = d.wrapped_key.clone().unwrap_or(Value::Null);
    if h["payload_digest"] != digest(&d.payload) || h["key_digest"] != digest(&wrapped) {
        return Err(ApiError::invalid("payload_binding_failed"));
    }
    let p = fetch_post(&mut tx, parent)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if !published(&p)
        || p.kind != "post"
        || !body(&mut tx, &p, &a.id).await?
        || !context(&mut tx, &p, &a.id).await?
    {
        return Err(ApiError::unavailable());
    }
    if h["root_id"] != p.root_id {
        return Err(ApiError::invalid("wrong_root"));
    }
    let root = if p.id == p.root_id {
        p
    } else {
        fetch_post(&mut tx, &p.root_id)
            .await?
            .filter(|r| published(r) && r.kind == "post")
            .ok_or_else(ApiError::unavailable)?
    };
    if h["visibility"] != root.visibility.as_str()
        || h["epoch_id"].as_str() != root.epoch_id.as_deref()
    {
        return Err(ApiError::new(409, "comment_audience_inherited"));
    }
    let public = root.visibility == "public";
    crate::strikes::check_can_post(&s, &a, public).await?;
    let status = if public {
        if !wrapped.is_null() {
            return Err(ApiError::invalid("invalid_public_post"));
        }
        valid_public_body(&d, true)?;
        if s.settings.allow_development_fixtures && s.settings.moderation.provider == "none" {
            "development_fixture"
        } else {
            "pending_moderation"
        }
    } else {
        if root.epoch_id.is_none() {
            return Err(ApiError::new(403, "wrong_audience"));
        }
        envelope(&d.payload, false)?;
        envelope(&wrapped, false)?;
        "published"
    };
    let request_hash =
        digest(&serde_json::to_value(&d).map_err(|_| ApiError::invalid("invalid_request"))?);
    if let Some(p) = fetch_post(&mut tx, id).await? {
        if p.request_hash != request_hash {
            return Err(ApiError::new(409, "idempotency_conflict"));
        }
        return Ok(Json(
            json!({"id":p.id,"status":p.status,"created_at":timestamp(p.created_at)}),
        ));
    }
    let usage = post_usage(&d, public, Counted::Reply, &s.settings.limits.quotas);
    crate::quota::charge(&mut tx, &s, &a, &usage).await?;
    crate::limits::check_actor(
        &s,
        &a,
        &ip,
        "comment",
        &s.settings.limits.tier(&a).comments,
        &crate::limits::Window::default(),
        "comment_rate_limited",
    )
    .await?;
    let p:Post=sqlx::query_as("INSERT INTO posts(id,author_id,parent_id,root_id,epoch_id,visibility,header,signature,notice_signature,payload,wrapped_key,status,request_hash,kind)VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,'post')RETURNING *").bind(id).bind(&a.id).bind(parent).bind(&root.id).bind(root.epoch_id.as_deref()).bind(&root.visibility).bind(h).bind(&d.signature).bind(&d.notice_signature).bind(&d.payload).bind(d.wrapped_key.as_ref()).bind(status).bind(request_hash).fetch_one(&mut *tx).await?;
    sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('post.created',$1)")
        .bind(id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    // The root post's author hears about a comment once others can see it.
    let notify = |status: &str| {
        if matches!(status, "published" | "development_fixture") {
            crate::notifications::comment(
                &s,
                &root.id,
                &root.author_id,
                &a.id,
                &p.id,
                d.previews.clone().unwrap_or_default(),
            );
        }
    };
    if p.status == "pending_moderation" {
        let (status, moderation) = crate::moderation_flow::moderate_post(&s, &p.id).await?;
        notify(status.as_str());
        return Ok(Json(
            json!({"id":p.id,"status":status,"moderation":moderation,"created_at":timestamp(p.created_at)}),
        ));
    }
    notify(p.status.as_str());
    Ok(Json(
        json!({"id":p.id,"status":p.status,"created_at":timestamp(p.created_at)}),
    ))
}
/// Edit one's own post or comment (docs/specs/posting.md "Editing"): a new signed revision
/// of the same id with the same audience (the header's `revision` counts up from 1). Media
/// stay as they are; an edit may drop media but not add any. A public edit goes through the
/// full public check before the new version is shown: blocked, it never appears, the previous
/// version comes back and the author gets the reason and a strike as for a new public post;
/// held for review, it is not applied (the previous version stays); when the check cannot run,
/// nothing changes (`503 moderation_unavailable`). Met and close-friends edits are not scanned
/// (a report always judges the current version). `edited_at` is set when the edit applies.
async fn post_edit(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<PostCreate>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    opaque_id(&id)?;
    if !d.header.is_object() || !d.payload.is_object() || !d.invites.is_empty() {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut tx = s.pool.begin().await?;
    let a = account(&mut tx, &a.id, true).await?;
    let old: Post = sqlx::query_as("SELECT * FROM posts WHERE id=$1 FOR NO KEY UPDATE")
        .bind(&id)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if old.author_id != a.id || old.kind != "post" || old.status == "deleted" {
        return Err(ApiError::unavailable());
    }
    let now = s.now();
    let scheduled = if let Some(at) = d.schedule_at {
        if at <= now || at > now + chrono::Duration::days(30) {
            return Err(ApiError::invalid("invalid_schedule_date"));
        }
        if old.status != "scheduled" || old.scheduled_at.is_none_or(|due| due <= now) {
            return Err(ApiError::new(409, "scheduled_post_changed"));
        }
        true
    } else {
        false
    };
    if !published(&old) && !scheduled {
        // Pending, held, restricted or removed posts are not edited (appeal a removal instead).
        return Err(ApiError::new(409, "post_not_editable"));
    }
    if scheduled && scheduling::has_buffer_jobs(&mut tx, &id).await? {
        return Err(ApiError::new(409, "scheduled_post_has_buffer_jobs"));
    }
    let public = old.visibility == "public";
    let expired = chrono::Utc::now() >= old.created_at + chrono::Duration::hours(12);
    if !scheduled && old.parent_id.is_none() && (expired || old.engagement_edit_locked) {
        let met = !public
            && sqlx::query_scalar::<_, bool>(
                "SELECT EXISTS(SELECT 1 FROM audience_epochs WHERE id=$1 AND kind='met')",
            )
            .bind(&old.epoch_id)
            .fetch_one(&mut *tx)
            .await?;
        if public || met {
            let code = if expired {
                "post_edit_window_expired"
            } else {
                "post_edit_engagement_locked"
            };
            return Err(ApiError::new(409, code));
        }
    }
    crate::strikes::check_can_post(&s, &a, public).await?;
    let hd = &d.header;
    if !post_header_ok(hd, "post")
        || hd["v"] != 1
        || hd["post_id"] != id.as_str()
        || hd["root_id"] != old.root_id.as_str()
        || hd["parent_id"].as_str() != old.parent_id.as_deref()
        || hd["author_id"] != a.id
        || header_revision(hd) != old.revision as i64 + 1
    {
        return Err(ApiError::invalid("invalid_header"));
    }
    if hd["visibility"] != old.visibility.as_str()
        || hd["epoch_id"].as_str() != old.epoch_id.as_deref()
    {
        return Err(ApiError::new(409, "audience_change_not_allowed"));
    }
    verify(&a.signing_public_key, hd, &d.signature)?;
    verify(&a.signing_public_key, &notice(hd), &d.notice_signature)?;
    let wrapped = d.wrapped_key.clone().unwrap_or(Value::Null);
    if hd["payload_digest"] != digest(&d.payload) || hd["key_digest"] != digest(&wrapped) {
        return Err(ApiError::invalid("payload_binding_failed"));
    }
    let old_refs: Vec<String> =
        sqlx::query_scalar("SELECT object_id FROM post_media WHERE post_id=$1")
            .bind(&id)
            .fetch_all(&mut *tx)
            .await?;
    if d.media_refs.iter().any(|r| !old_refs.contains(r)) {
        return Err(ApiError::invalid("edit_cannot_add_media"));
    }
    if public {
        if !wrapped.is_null() || !hd["epoch_id"].is_null() {
            return Err(ApiError::invalid("invalid_public_post"));
        }
        if d.payload["poll"] != old.payload["poll"] {
            return Err(ApiError::new(409, "post_poll_questions_fixed"));
        }
        valid_public_body(&d, old.parent_id.is_some())?;
    } else {
        envelope(&d.payload, false)?;
        envelope(&wrapped, false)?;
    }
    crate::limits::check_actor(
        &s,
        &a,
        &ip,
        "post_edit",
        &s.settings.limits.tier(&a).post_edits,
        &crate::limits::Window::default(),
        "edit_rate_limited",
    )
    .await?;
    if public {
        crate::moderation_flow::validate_public_documents(&s, &d.payload["media"]).await?;
    }
    let checked = public
        && !(s.settings.allow_development_fixtures && s.settings.moderation.provider == "none");
    if checked && old.parent_id.is_none() {
        if d.payload["media"] != old.payload["media"] {
            return Err(ApiError::new(409, "post_edit_changes_meaning"));
        }
        if !scheduled {
            crate::moderation::check_edit_meaning(&s.settings.moderation, &old.payload, &d.payload)
                .await?;
        }
    }
    let stale: Vec<String> = old_refs
        .iter()
        .filter(|r| !d.media_refs.contains(r))
        .cloned()
        .collect();
    sqlx::query("DELETE FROM post_media WHERE post_id=$1 AND object_id=ANY($2)")
        .bind(&id)
        .bind(&stale)
        .execute(&mut *tx)
        .await?;
    let status = if checked {
        "pending_moderation"
    } else {
        old.status.as_str()
    };
    // A public edit keeps the published version until its check passes.
    let previous = checked.then(|| {
        json!({
            "header": old.header, "signature": old.signature,
            "notice_signature": old.notice_signature, "payload": old.payload,
            "wrapped_key": wrapped_of(&old), "labels": labels_of(&old),
            "moderation": old.moderation, "status": old.status, "revision": old.revision,
            "media_refs": old_refs, "scheduled_at": old.scheduled_at,
        })
    });
    let labels = if checked || !stale.is_empty() {
        None
    } else {
        old.labels.clone()
    };
    sqlx::query("UPDATE posts SET header=$2,signature=$3,notice_signature=$4,payload=$5,wrapped_key=$6,status=$7,revision=$8,updated_at=now(),previous=$9,labels=$10,moderation=CASE WHEN $11 THEN NULL ELSE moderation END,edited_at=CASE WHEN $11 THEN edited_at ELSE now() END,scheduled_at=COALESCE($12,scheduled_at) WHERE id=$1")
        .bind(&id)
        .bind(hd)
        .bind(&d.signature)
        .bind(&d.notice_signature)
        .bind(&d.payload)
        .bind(d.wrapped_key.as_ref())
        .bind(status)
        .bind(old.revision + 1)
        .bind(&previous)
        .bind(&labels)
        .bind(checked)
        .bind(d.schedule_at)
        .execute(&mut *tx)
        .await?;
    if !scheduled {
        sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('post.updated',$1)")
            .bind(&id)
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await?;
    let revision = old.revision + 1;
    if checked {
        let (next, moderation) = crate::moderation_flow::moderate_post(&s, &id).await?;
        match next.as_str() {
            "published" | "scheduled" => {}
            // The previous version is back already (strikes.rs), with a strike.
            "blocked" => {
                return Ok(Json(
                    json!({"id":id,"status":"blocked","applied":false,"revision":old.revision,"moderation":moderation}),
                ));
            }
            _ => {
                // Held for review or not checked at all: the previous version stays.
                let mut tx = s.pool.begin().await?;
                let prev: Option<Option<Value>> = sqlx::query_scalar(
                    "SELECT previous FROM posts WHERE id=$1 AND status IN('pending_moderation','held') FOR UPDATE",
                )
                .bind(&id)
                .fetch_optional(&mut *tx)
                .await?;
                if let Some(Some(prev)) = prev {
                    crate::gatherings::restore_previous(&mut tx, &id, &prev).await?;
                }
                tx.commit().await?;
                if next == "pending_moderation" {
                    return Err(ApiError::new(503, "moderation_unavailable"));
                }
                return Ok(Json(
                    json!({"id":id,"status":"held","applied":false,"revision":old.revision,"moderation":moderation}),
                ));
            }
        }
        sqlx::query("UPDATE posts SET edited_at=now() WHERE id=$1")
            .bind(&id)
            .execute(&s.pool)
            .await?;
        crate::media::purge(&s, &stale).await?;
        return Ok(Json(
            json!({"id":id,"status":next,"applied":true,"revision":revision,"moderation":moderation}),
        ));
    }
    crate::media::purge(&s, &stale).await?;
    Ok(Json(
        json!({"id":id,"status":status,"applied":true,"revision":revision}),
    ))
}
/// Change who can see a post (public, met or close friends, any direction) after it was
/// posted: a new signed version of the same post id; replies and likes stay.
/// - To public: the plaintext body goes through the full public check first (moderation_flow).
///   Until it passes, the post is not shown to anyone else; a blocked change restores the
///   private version and counts a strike, and an unavailable check leaves it unchanged.
/// - From public to private: the new body is encrypted for the audience and must reference
///   freshly keyed media (the server knew the old keys); the old public objects are purged.
/// - Between met and close friends: the content key is wrapped for the other audience.
///
/// Moving to public counts against the public quotas like a new public post (the private post
/// was already counted); docs/specs/posting.md "Changing the audience".
async fn post_audience(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(d): ApiJson<PostCreate>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    opaque_id(&id)?;
    let to_public = d.header["visibility"] == "public";
    crate::strikes::check_can_post(&s, &a, to_public).await?;
    if !d.header.is_object() || !d.payload.is_object() || !d.invites.is_empty() {
        return Err(ApiError::invalid("invalid_request"));
    }
    let mut tx = s.pool.begin().await?;
    let a = account(&mut tx, &a.id, true).await?;
    let old: Post = sqlx::query_as("SELECT * FROM posts WHERE id=$1 FOR UPDATE")
        .bind(&id)
        .fetch_optional(&mut *tx)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if old.author_id != a.id || old.kind != "post" || old.status == "deleted" {
        return Err(ApiError::unavailable());
    }
    if old.visibility == "public" && !old.payload["poll"].is_null() {
        return Err(ApiError::new(409, "post_poll_audience_fixed"));
    }
    if old.parent_id.is_some() {
        // Replies follow the post they answer.
        return Err(ApiError::new(409, "reply_audience_fixed"));
    }
    if !published(&old) && old.status != "held" {
        return Err(ApiError::new(409, "post_not_changeable"));
    }
    let hd = &d.header;
    if !post_header_ok(hd, "post")
        || header_revision(hd) != old.revision as i64
        || hd["v"] != 1
        || hd["post_id"] != id.as_str()
        || hd["root_id"] != id.as_str()
        || !hd["parent_id"].is_null()
        || hd["author_id"] != a.id
        || ![json!("private"), json!("public")].contains(&hd["visibility"])
    {
        return Err(ApiError::invalid("invalid_header"));
    }
    verify(&a.signing_public_key, hd, &d.signature)?;
    verify(&a.signing_public_key, &notice(hd), &d.notice_signature)?;
    let wrapped = d.wrapped_key.clone().unwrap_or(Value::Null);
    if hd["payload_digest"] != digest(&d.payload) || hd["key_digest"] != digest(&wrapped) {
        return Err(ApiError::invalid("payload_binding_failed"));
    }
    let old_refs: Vec<String> =
        sqlx::query_scalar("SELECT object_id FROM post_media WHERE post_id=$1")
            .bind(&id)
            .fetch_all(&mut *tx)
            .await?;
    let new_refs: HashSet<&String> = d.media_refs.iter().collect();
    if to_public {
        if !hd["epoch_id"].is_null() || !wrapped.is_null() {
            return Err(ApiError::invalid("invalid_public_post"));
        }
        let o = d
            .payload
            .as_object()
            .ok_or_else(|| ApiError::invalid("invalid_public_body"))?;
        if !o.contains_key("text")
            || o.keys()
                .any(|k| !["text", "location", "media"].contains(&k.as_str()))
            || (o.contains_key("location") && !valid_location(&d.payload["location"]))
            || (o.contains_key("media")
                && !crate::moderation_flow::valid_public_media(&d.payload["media"], &d.media_refs))
            || (!o.contains_key("media") && !d.media_refs.is_empty())
            || d.payload["text"]
                .as_str()
                .is_none_or(|t| t.chars().count() > MAX_POST_TEXT)
        {
            return Err(ApiError::invalid("invalid_public_body"));
        }
        if old.visibility == "public" {
            return Err(ApiError::new(409, "audience_unchanged"));
        }
        crate::moderation_flow::validate_public_documents(&s, &d.payload["media"]).await?;
        // Owner decisions, 23 Dec 2026: the post was already counted when it was made, so only
        // its media take public units now (after the checks above; moderation runs below).
        let usage = post_usage(&d, true, Counted::MadePublic, &s.settings.limits.quotas);
        crate::quota::charge(&mut tx, &s, &a, &usage).await?;
    } else {
        check_private_epoch(&mut tx, &a, string(hd, "epoch_id")?).await?;
        envelope(&d.payload, false)?;
        envelope(&wrapped, false)?;
        // Media the server could read stay behind: a formerly public post brings fresh keys.
        if old.visibility == "public" && old_refs.iter().any(|r| new_refs.contains(r)) {
            return Err(ApiError::invalid("media_must_be_rekeyed"));
        }
    }
    crate::limits::check_actor(
        &s,
        &a,
        &ip,
        "audience_change",
        &s.settings.limits.tier(&a).item_edits,
        &crate::limits::Window::default(),
        "audience_change_rate_limited",
    )
    .await?;
    sqlx::query("DELETE FROM post_media WHERE post_id=$1")
        .bind(&id)
        .execute(&mut *tx)
        .await?;
    if !d.media_refs.is_empty() {
        crate::media::attach_to_post(&mut tx, &a.id, &id, &d.media_refs).await?;
    }
    let checked = to_public
        && !(s.settings.allow_development_fixtures && s.settings.moderation.provider == "none");
    let status = if checked {
        "pending_moderation"
    } else if to_public {
        "development_fixture"
    } else {
        "published"
    };
    // A change to public keeps the private version until the check passes.
    let previous = checked.then(|| {
        json!({
            "header": old.header, "signature": old.signature,
            "notice_signature": old.notice_signature, "payload": old.payload,
            "wrapped_key": wrapped_of(&old), "labels": labels_of(&old),
            "moderation": old.moderation, "status": old.status, "revision": old.revision,
            "media_refs": old_refs,
        })
    });
    if d.paid_partnership.is_some() && !to_public {
        return Err(ApiError::invalid("paid_partnership_in_body"));
    }
    sqlx::query("UPDATE posts SET header=$2,signature=$3,notice_signature=$4,payload=$5,wrapped_key=$6,epoch_id=$7,visibility=$8,status=$9,updated_at=now(),previous=$10,labels=NULL,moderation=NULL,paid_partnership=$11 WHERE id=$1")
        .bind(&id)
        .bind(hd)
        .bind(&d.signature)
        .bind(&d.notice_signature)
        .bind(&d.payload)
        .bind(d.wrapped_key.as_ref())
        .bind(hd["epoch_id"].as_str())
        .bind(string(hd, "visibility")?)
        .bind(status)
        .bind(&previous)
        .bind(d.paid_partnership)
        .execute(&mut *tx)
        .await?;
    // A new version has a new content key: links to the old one stop working.
    sqlx::query("DELETE FROM post_share_links WHERE post_id=$1")
        .bind(&id)
        .execute(&mut *tx)
        .await?;
    sqlx::query("INSERT INTO outbox(topic,object_id)VALUES('post.updated',$1)")
        .bind(&id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    let visibility = string(hd, "visibility")?;
    if status == "pending_moderation" {
        let (next, moderation) = crate::moderation_flow::moderate_post(&s, &id).await?;
        if next == "pending_moderation" {
            // The check could not run: nothing changes, the author can try again later.
            let mut tx = s.pool.begin().await?;
            let prev: Option<Option<Value>> = sqlx::query_scalar(
                "SELECT previous FROM posts WHERE id=$1 AND status='pending_moderation' FOR UPDATE",
            )
            .bind(&id)
            .fetch_optional(&mut *tx)
            .await?;
            if let Some(Some(prev)) = prev {
                crate::gatherings::restore_previous(&mut tx, &id, &prev).await?;
            }
            tx.commit().await?;
            return Err(ApiError::new(503, "moderation_unavailable"));
        }
        // A blocked change has already brought the private version back (strikes.rs).
        let visibility = if next == "blocked" {
            old.visibility.as_str()
        } else {
            visibility
        };
        return Ok(Json(
            json!({"id":id,"status":next,"visibility":visibility,"moderation":moderation}),
        ));
    }
    if !to_public {
        // Replaced media (keys the server or link holders knew) are gone at once.
        let stale: Vec<String> = old_refs
            .into_iter()
            .filter(|r| !new_refs.contains(r))
            .collect();
        crate::media::purge(&s, &stale).await?;
    }
    Ok(Json(
        json!({"id":id,"status":status,"visibility":visibility}),
    ))
}
#[derive(Deserialize)]
struct KindQuery {
    kind: String,
}
/// An author's audience versions the caller holds a packet for, newest first, with the signed
/// manifests (key check and history chain) and the caller's own packet: what a close friend
/// needs to walk back to earlier close-friends posts.
async fn author_epochs(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(author): Path<String>,
    Query(q): Query<KindQuery>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    opaque_id(&author)?;
    if !["met", "close"].contains(&q.kind.as_str()) {
        return Err(ApiError::invalid("invalid_audience"));
    }
    let rows: Vec<(String, i32, Value, Value)> = sqlx::query_as("SELECT e.id,e.version,e.signed_manifest,g.packet FROM audience_epochs e JOIN audience_grants g ON g.epoch_id=e.id AND g.recipient_id=$2 JOIN connections c ON c.owner_id=e.owner_id AND c.peer_id=$2 AND c.active WHERE e.owner_id=$1 AND e.kind=$3 AND e.frozen_for IS NULL AND e.version>=(CASE WHEN e.kind='met' THEN c.min_met_version ELSE c.min_close_version END) ORDER BY e.version DESC LIMIT 200")
        .bind(&author)
        .bind(&a.id)
        .bind(&q.kind)
        .fetch_all(&s.pool)
        .await?;
    let mut out = Vec::with_capacity(rows.len());
    let mut c = s.pool.acquire().await?;
    for (id, version, manifest, packet) in rows {
        let mut entry = json!({"epoch_id":id,"kind":q.kind,"version":version,"manifest":manifest,"packet":packet});
        if let Some(link) = link_for(&mut c, &a.id, &entry["packet"]).await? {
            entry["link"] = link;
        }
        out.push(entry);
    }
    Ok(Json(json!({ "epochs": out })))
}
/// The signed link packet a v3 grant to `reader` refers to (only the reader's own links).
async fn link_for(c: &mut PgConnection, reader: &str, packet: &Value) -> Result<Option<Value>> {
    let grant = &packet["message"]["grant"];
    let Some(link) = grant["link"].as_str().filter(|_| grant["v"] == 3) else {
        return Ok(None);
    };
    Ok(
        sqlx::query_scalar("SELECT packet FROM audience_links WHERE id=$1 AND peer_id=$2")
            .bind(link)
            .bind(reader)
            .fetch_optional(&mut *c)
            .await?,
    )
}

#[derive(Deserialize)]
struct LinkItem {
    id: String,
    peer_id: String,
    packet: SignedPacket,
    owner_envelope: Value,
}
#[derive(Deserialize)]
struct LinkBatch {
    links: Vec<LinkItem>,
}
/// Create audience links (docs/reports/post-quantum.md §7): per connection a link key sent once
/// in a signed grant (hybrid when the connection has a PQ identity). Up to 10,000 per request.
async fn links_create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<LinkBatch>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if d.links.is_empty() || d.links.len() > 10_000 {
        return Err(ApiError::invalid("invalid_batch"));
    }
    let mut tx = s.pool.begin().await?;
    let a = account(&mut tx, &a.id, true).await?;
    let active: HashSet<String> =
        sqlx::query_scalar("SELECT peer_id FROM connections WHERE owner_id=$1 AND active")
            .bind(&a.id)
            .fetch_all(&mut *tx)
            .await?
            .into_iter()
            .collect();
    let mut seen = HashSet::new();
    let (mut ids, mut peers, mut packets, mut envelopes, mut pqs) =
        (vec![], vec![], vec![], vec![], vec![]);
    for l in &d.links {
        opaque_id(&l.id)?;
        opaque_id(&l.peer_id)?;
        if !active.contains(&l.peer_id) {
            return Err(ApiError::new(403, "grant_not_authorized"));
        }
        if !seen.insert(l.id.clone()) {
            return Err(ApiError::invalid("duplicate_link"));
        }
        l.packet.validate()?;
        let m = &l.packet.message;
        if !exact(m, &["context", "grant"])
            || m["context"]
                != json!({"purpose":"audience-link","author_id":a.id,"recipient_id":l.peer_id,"link_id":l.id})
        {
            return Err(ApiError::invalid("invalid_grant_context"));
        }
        envelope(&m["grant"], true)?;
        verify(&a.signing_public_key, m, &l.packet.signature)?;
        envelope(&l.owner_envelope, false)?;
        ids.push(l.id.clone());
        peers.push(l.peer_id.clone());
        packets.push(l.packet.value().to_string());
        envelopes.push(l.owner_envelope.to_string());
        pqs.push(m["grant"]["v"] == 2);
    }
    let created: Vec<String> = sqlx::query_scalar("INSERT INTO audience_links(id,owner_id,peer_id,packet,owner_envelope,pq) SELECT i,$1,p,k::jsonb,e::jsonb,q FROM unnest($2::text[],$3::text[],$4::text[],$5::text[],$6::bool[]) AS t(i,p,k,e,q) ON CONFLICT (id) DO NOTHING RETURNING id")
        .bind(&a.id)
        .bind(&ids)
        .bind(&peers)
        .bind(&packets)
        .bind(&envelopes)
        .bind(&pqs)
        .fetch_all(&mut *tx)
        .await?;
    if created.len() != ids.len() {
        return Err(ApiError::new(409, "link_exists"));
    }
    tx.commit().await?;
    Ok(Json(json!({ "created": created.len() })))
}
/// This account's audience links, for its other devices: `{links: [{id, peer_id,
/// owner_envelope, pq}]}`, oldest first; `peer_ids` limits them to some connections.
async fn links_own(
    State(s): State<AppState>,
    h: HeaderMap,
    Query(q): Query<LinkQuery>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    let peers: Option<Vec<String>> = match &q.peer_ids {
        Some(list) => {
            let ids: Vec<String> = list.split(',').map(str::to_owned).collect();
            if ids.len() > 100 {
                return Err(ApiError::invalid("invalid_batch"));
            }
            for id in &ids {
                opaque_id(id)?;
            }
            Some(ids)
        }
        None => None,
    };
    let rows: Vec<(String, String, Value, bool)> = sqlx::query_as(
        "SELECT id, peer_id, owner_envelope, pq FROM audience_links WHERE owner_id=$1 AND ($2::text[] IS NULL OR peer_id=ANY($2)) ORDER BY created_at, id",
    )
    .bind(&a.id)
    .bind(&peers)
    .fetch_all(&s.pool)
    .await?;
    Ok(Json(
        json!({"links":rows.into_iter().map(|(id,peer,envelope,pq)| json!({"id":id,"peer_id":peer,"owner_envelope":envelope,"pq":pq})).collect::<Vec<_>>()}),
    ))
}

/// A post location as the core writes it: precision, a short label and integer micro-degrees.
fn valid_location(v: &Value) -> bool {
    exact(v, &["precision", "label", "lat_e6", "lon_e6"])
        && matches!(v["precision"].as_str(), Some("city" | "country" | "exact"))
        && v["label"]
            .as_str()
            .is_some_and(|l| !l.trim().is_empty() && l.chars().count() <= 120)
        && v["lat_e6"]
            .as_i64()
            .is_some_and(|x| (-90_000_000..=90_000_000).contains(&x))
        && v["lon_e6"]
            .as_i64()
            .is_some_and(|x| (-180_000_000..=180_000_000).contains(&x))
}
