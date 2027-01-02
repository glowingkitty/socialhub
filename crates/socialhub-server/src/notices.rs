//! Removal requests from anyone, with or without an account (DSA Art. 16 notice and action;
//! docs/specs/removal-requests.md; owner decision 6 Dec 2026).
//!
//! `POST /notices` takes what it is about (a link or a description), a reason (the priority
//! report reasons or `illegal_content`), an explanation, a contact email and a statement of good
//! faith. No account and no captcha: the address is rate-limited by its keyed hash in Dragonfly
//! (`limits.notices`). The notice is stored for a person (`socialhub-server moderation queue`,
//! priority reasons first), the admin gets an email with ids only, and the sender gets a
//! confirmation of receipt (Art. 16(4)) on screen and by email, and the decision by email
//! (Art. 16(5)). The email is used for nothing else. Notices are deleted 183 days after the
//! decision (privacy::retention), like reports.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits::{self, ClientIp, Subject, Window},
    security::keyed,
    state::AppState,
};
use axum::{extract::State, http::HeaderMap, routing::post, Json, Router};
use serde::Deserialize;
use serde_json::{json, Value};

/// What a removal request can be about: the priority report reasons, or any other illegal
/// content.
pub const REASONS: [&str; 6] = [
    "sextortion",
    "intimate_image",
    "fake_image",
    "impersonation",
    "child_safety",
    "illegal_content",
];
/// Confirmation emails one address gets a day: a form open to anyone must not become a way to
/// flood someone else's inbox.
const CONFIRMATIONS_PER_ADDRESS: Window = Window::new(None, None, Some(3));

const CATALOG_REASONS: [&str; 5] = [
    "place_owner",
    "wrong_information",
    "privacy",
    "image_copyright",
    "other",
];

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct NoticeTarget {
    kind: String,
    id: String,
}

pub fn router() -> Router<AppState> {
    Router::new().route("/notices", post(create))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct NoticeCreate {
    /// A link to the content or a description of where it is.
    #[serde(default)]
    about: String,
    target: Option<NoticeTarget>,
    reason: String,
    explanation: String,
    /// Required for the general notice form; optional for a specific listing.
    email: Option<String>,
    /// "I believe in good faith that the information in this request is accurate and complete."
    good_faith: bool,
    /// The sender's language for the answer and the emails (else `Accept-Language`).
    #[serde(default)]
    language: Option<String>,
}

fn valid_email(email: &str) -> bool {
    email.len() <= 254 && email.parse::<lettre::Address>().is_ok()
}

async fn create(
    State(s): State<AppState>,
    ip: ClientIp,
    h: HeaderMap,
    ApiJson(d): ApiJson<NoticeCreate>,
) -> Result<Json<Value>> {
    let lang = crate::i18n::request_language(d.language.as_deref(), &h);
    let about = d
        .target
        .as_ref()
        .map(|target| format!("{}/{}", target.kind, target.id));
    let about = about.as_deref().unwrap_or_else(|| d.about.trim());
    let explanation = d.explanation.trim();
    let email = d
        .email
        .as_deref()
        .map(str::trim)
        .filter(|email| !email.is_empty());
    let reasons_valid = match d.target.as_ref() {
        Some(target) if target.kind == "space_photo" => d.reason == "image_copyright",
        Some(_) => CATALOG_REASONS.contains(&d.reason.as_str()),
        None => REASONS.contains(&d.reason.as_str()),
    };
    if about.is_empty()
        || about.chars().count() > 2000
        || explanation.is_empty()
        || explanation.chars().count() > 4000
        || !reasons_valid
    {
        return Err(ApiError::invalid("invalid_notice"));
    }
    if email.is_some_and(|email| !valid_email(email)) || (d.target.is_none() && email.is_none()) {
        return Err(ApiError::invalid("invalid_email"));
    }
    if !d.good_faith {
        return Err(ApiError::invalid("good_faith_required"));
    }
    limits::check(
        &s,
        &[Subject {
            scope: "notice-ip",
            who: &ip.key(),
            window: &s.settings.limits.notices,
        }],
        "notice_rate_limited",
    )
    .await?;
    let revision = match &d.target {
        Some(target) => visible_target(&s, &h, target).await?,
        None => None,
    };
    let id = uuid::Uuid::new_v4().to_string();
    sqlx::query(
        "INSERT INTO removal_notices(id,about,reason,explanation,email,language,target_kind,target_id,target_revision)
         VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9)",
    )
    .bind(&id)
    .bind(about)
    .bind(&d.reason)
    .bind(explanation)
    .bind(email)
    .bind(lang)
    .bind(d.target.as_ref().map(|target| &target.kind))
    .bind(d.target.as_ref().map(|target| &target.id))
    .bind(revision)
    .execute(&s.pool)
    .await?;
    notify_admin(&s, &id, &d.reason, about).await;
    if let Some(email) = email {
        confirm(&s, lang, &id, email).await;
    }
    Ok(Json(json!({
        "id": id,
        "status": "received",
        "message": crate::i18n::t(lang, "server.noticeReceived", &[("id", &id)]),
    })))
}

async fn visible_target(s: &AppState, h: &HeaderMap, target: &NoticeTarget) -> Result<Option<i32>> {
    if target.kind != "event" || !crate::community_catalog::is_event_id(&target.id) {
        crate::security::opaque_id(&target.id)?;
    }
    let sql = match target.kind.as_str() {
        "space" => "SELECT EXISTS(SELECT 1 FROM spaces WHERE id=$1 AND hidden_at IS NULL)",
        "space_photo" => {
            "SELECT EXISTS(SELECT 1 FROM space_photos p JOIN spaces s ON s.id=p.space_id
                           WHERE p.id=$1 AND p.hidden_at IS NULL AND s.hidden_at IS NULL)"
        }
        "event" if crate::community_catalog::is_event_id(&target.id) => {
            "SELECT EXISTS(SELECT 1 FROM community_events WHERE id=$1 AND hidden_at IS NULL)"
        }
        "event" => {
            let reader = if h.contains_key(axum::http::header::AUTHORIZATION) {
                Some(crate::security::current(s, h).await?.id)
            } else {
                None
            };
            let mut connection = s.pool.acquire().await?;
            let post = crate::social::fetch_post(&mut connection, &target.id)
                .await?
                .filter(|post| post.kind == "event" && crate::social::published(post))
                .ok_or_else(ApiError::unavailable)?;
            let visible = match reader {
                Some(reader) => crate::social::body(&mut connection, &post, &reader).await?,
                None => post.visibility == "public" && post.status == "published",
            };
            return if visible {
                Ok(Some(post.revision))
            } else {
                Err(ApiError::unavailable())
            };
        }
        _ => return Err(ApiError::invalid("invalid_notice")),
    };
    if !sqlx::query_scalar::<_, bool>(sql)
        .bind(&target.id)
        .fetch_one(&s.pool)
        .await?
    {
        return Err(ApiError::unavailable());
    }
    Ok(None)
}

/// A durable retry queue. The private channel receives only a notice reference.
pub async fn notify_catalog_reviews(state: &AppState) -> Result<()> {
    let Some(url) = crate::diagnostic_reports::private_discord_url(
        state.settings.catalog_removal_discord_webhook.as_deref(),
    ) else {
        return Ok(());
    };
    let mut tx = state.pool.begin().await?;
    let id: Option<String> = sqlx::query_scalar(
        "SELECT id FROM removal_notices WHERE target_kind IS NOT NULL AND status='open'
         AND discord_notified_at IS NULL AND discord_notify_after <= now()
         ORDER BY discord_notify_after, id LIMIT 1 FOR UPDATE SKIP LOCKED",
    )
    .fetch_optional(&mut *tx)
    .await?;
    if let Some(id) = id {
        let delivered = crate::diagnostic_reports::send_discord(
            url,
            &format!("A listing removal request needs review. Reference: {id}"),
        )
        .await;
        sqlx::query(if delivered {
            "UPDATE removal_notices SET discord_notified_at=now() WHERE id=$1"
        } else {
            "UPDATE removal_notices SET discord_notify_after=now()+interval '5 minutes' WHERE id=$1"
        })
        .bind(id)
        .execute(&mut *tx)
        .await?;
    }
    tx.commit().await?;
    Ok(())
}

/// True the first time `key` is seen today (a Dragonfly key that lasts a day). Without
/// Dragonfly it says yes: an extra email is better than a missed one.
pub async fn first_today(s: &AppState, key: &str) -> bool {
    let attempt = tokio::time::timeout(std::time::Duration::from_millis(600), async {
        let mut c = s.cache.get_multiplexed_async_connection().await?;
        let set: Option<String> = redis::cmd("SET")
            .arg(key)
            .arg(1)
            .arg("NX")
            .arg("EX")
            .arg(86_400)
            .query_async(&mut c)
            .await?;
        Ok::<_, redis::RedisError>(set.is_some())
    })
    .await;
    !matches!(attempt, Ok(Ok(false)))
}

/// The admin gets ids and the review commands, never the request's content. Several requests
/// about the same thing on one day send one email. Operator email: stays English.
async fn notify_admin(s: &AppState, id: &str, reason: &str, about: &str) {
    let Some(to) = s.settings.moderation.admin_email.clone() else {
        return;
    };
    let key = format!(
        "socialhub:notice-mail:{}:{}",
        s.settings.limits.namespace,
        &keyed("notice-mail", &about.to_lowercase())[..32]
    );
    if !first_today(s, &key).await {
        return;
    }
    let (subject, body) = admin_text(&s.settings.product_name, id, reason);
    send(
        s,
        &to,
        &crate::email::Email::operator(&s.settings.product_name, &subject, &body),
        json!({"kind":"removal_notice","notice":id}),
    )
    .await;
}

pub(crate) fn admin_text(product: &str, id: &str, reason: &str) -> (String, String) {
    let reason = reason.replace('_', " ");
    (
        format!("{product}: removal request ({reason}), review needed"),
        format!(
            "A removal request (DSA Art. 16 notice) waits for a person ({reason}).\n\nNotice: {id}\n\nNo content is attached. Review on the server:\n  socialhub-server moderation queue\n  socialhub-server moderation decide {id} remove|dismiss --note \"<answer to the sender>\"\n"
        ),
    )
}

/// Confirmation of receipt to the sender (DSA Art. 16(4)), at most a few a day per address.
async fn confirm(s: &AppState, lang: &str, id: &str, email: &str) {
    let who = keyed("notice-email", &email.to_lowercase())[..32].to_owned();
    let allowed = limits::check(
        s,
        &[Subject {
            scope: "notice-confirmation",
            who: &who,
            window: &CONFIRMATIONS_PER_ADDRESS,
        }],
        "notice_rate_limited",
    )
    .await
    .is_ok();
    if !allowed {
        return;
    }
    send(
        s,
        email,
        &receipt_email(lang, &s.settings.product_name, id),
        json!({"kind":"notice_receipt","notice":id}),
    )
    .await;
}

/// The confirmation that a removal request arrived.
pub fn receipt_email(lang: &str, product: &str, id: &str) -> crate::email::Email {
    crate::email::Email::named(lang, "noticeReceipt", &[("product", product)]).text(crate::i18n::t(
        lang,
        "email.noticeReference",
        &[("id", id)],
    ))
}

/// The decision on a removal request; the reviewer's note is shown as written.
pub fn decision_email(
    lang: &str,
    product: &str,
    id: &str,
    actioned: bool,
    note: &str,
) -> crate::email::Email {
    let m = |key: &str, args: &[(&str, &str)]| crate::i18n::t(lang, &format!("email.{key}"), args);
    let email = crate::email::Email::new(
        lang,
        m("noticeDecisionSubject", &[("product", product)]),
        m("noticeDecisionHeading", &[]),
        m("noticeDecisionFooter", &[]),
    )
    .text(m(
        if actioned {
            "noticeDecisionActioned"
        } else {
            "noticeDecisionDismissed"
        },
        &[],
    ));
    let email = if note.is_empty() {
        email
    } else {
        email.text(m("noticeDecisionWhy", &[("note", note)]))
    };
    email
        .text(m("noticeReference", &[("id", id)]))
        .small(m("noticeDecisionNote", &[]))
}

pub(crate) async fn send(s: &AppState, to: &str, message: &crate::email::Email, extra: Value) {
    if let Err(e) =
        crate::email::deliver(s, to, message, &uuid::Uuid::new_v4().to_string(), extra).await
    {
        eprintln!("notices: email failed: {}", e.detail);
    }
}

/// Open removal requests for the moderation queue (priority reasons marked `priority`).
pub async fn open(state: &AppState) -> anyhow::Result<Vec<Value>> {
    Ok(sqlx::query_scalar("SELECT json_build_object('kind','notice','priority',CASE WHEN target_kind IS NULL THEN reason<>'illegal_content' ELSE reason IN('privacy','image_copyright') END,'id',id,'about',about,'reason',reason,'explanation',explanation,'email',email,'created_at',created_at,'target_kind',target_kind,'target_id',target_id,'target_revision',target_revision) FROM removal_notices WHERE status='open' ORDER BY created_at")
        .fetch_all(&state.pool)
        .await?)
}

/// A person's decision on a removal request: `remove` (acted on; the content itself is removed
/// with its own `decide` or account commands) or `dismiss`/`allow`. The sender gets the decision
/// by email (DSA Art. 16(5)); `note` is included as the reason. `None` when `id` is no notice.
pub async fn decide(
    state: &AppState,
    id: &str,
    action: &str,
    note: &str,
) -> anyhow::Result<Option<Value>> {
    let status = if action == "remove" {
        "actioned"
    } else {
        "dismissed"
    };
    let mut tx = state.pool.begin().await?;
    type NoticeDecisionRow = (
        Option<String>,
        Option<String>,
        Option<String>,
        Option<String>,
        Option<i32>,
    );
    let row: Option<NoticeDecisionRow> = sqlx::query_as(
        "SELECT email,language,target_kind,target_id,target_revision
                       FROM removal_notices WHERE id=$1 AND status='open' FOR UPDATE",
    )
    .bind(id)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((email, language, kind, target, revision)) = row else {
        return Ok(None);
    };
    if action == "remove" {
        if let (Some(kind), Some(target)) = (kind.as_deref(), target.as_deref()) {
            let sql = match kind {
                "space" => "UPDATE spaces SET hidden_at=coalesce(hidden_at,now()) WHERE id=$1",
                "space_photo" => {
                    "UPDATE space_photos SET hidden_at=coalesce(hidden_at,now()) WHERE id=$1"
                }
                "event" if crate::community_catalog::is_event_id(target) => {
                    "UPDATE community_events SET hidden_at=coalesce(hidden_at,now()) WHERE id=$1"
                }
                "event" => {
                    let why = if note.is_empty() {
                        "A reviewer removed this event."
                    } else {
                        note
                    };
                    let result = sqlx::query("UPDATE posts SET status='removed',moderation=$3
                        WHERE id=$1 AND kind='event' AND revision=$2 AND status IN ('published','development_fixture','removed')")
                        .bind(target).bind(revision).bind(json!({
                            "outcome":"removed","category":"other","reason":why,"automated":false,
                            "statement":crate::strikes::statement(crate::i18n::DEFAULT,"removed","other",why,false,Some(target))
                        })).execute(&mut *tx).await?;
                    anyhow::ensure!(
                        result.rows_affected() != 0,
                        "event changed after the request"
                    );
                    ""
                }
                _ => anyhow::bail!("invalid removal target"),
            };
            if !sql.is_empty() {
                sqlx::query(sql).bind(target).execute(&mut *tx).await?;
            }
        }
    }
    sqlx::query("UPDATE removal_notices SET status=$2,decision=$3,decided_at=now() WHERE id=$1")
        .bind(id)
        .bind(status)
        .bind(json!({"action":action,"note":note,"by":"person"}))
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    let Some(email) = email else {
        return Ok(Some(json!({"notice":id,"status":status})));
    };
    let lang = crate::i18n::normalize(language.as_deref().unwrap_or(""));
    send(
        state,
        &email,
        &decision_email(
            lang,
            &state.settings.product_name,
            id,
            status == "actioned",
            note,
        ),
        json!({"kind":"notice_decision","notice":id}),
    )
    .await;
    Ok(Some(json!({"notice":id,"status":status})))
}
