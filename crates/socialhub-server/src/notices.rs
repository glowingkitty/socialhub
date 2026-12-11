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

pub fn router() -> Router<AppState> {
    Router::new().route("/notices", post(create))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct NoticeCreate {
    /// A link to the content or a description of where it is.
    about: String,
    reason: String,
    explanation: String,
    /// Required; used only to confirm receipt and to answer.
    email: String,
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
    let about = d.about.trim();
    let explanation = d.explanation.trim();
    let email = d.email.trim();
    if about.is_empty()
        || about.chars().count() > 2000
        || explanation.is_empty()
        || explanation.chars().count() > 4000
        || !REASONS.contains(&d.reason.as_str())
    {
        return Err(ApiError::invalid("invalid_notice"));
    }
    if !valid_email(email) {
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
    let id = uuid::Uuid::new_v4().to_string();
    sqlx::query(
        "INSERT INTO removal_notices(id,about,reason,explanation,email,language)VALUES($1,$2,$3,$4,$5,$6)",
    )
    .bind(&id)
    .bind(about)
    .bind(&d.reason)
    .bind(explanation)
    .bind(email)
    .bind(lang)
    .execute(&s.pool)
    .await?;
    notify_admin(&s, &id, &d.reason, about).await;
    confirm(&s, lang, &id, email).await;
    Ok(Json(json!({
        "id": id,
        "status": "received",
        "message": crate::i18n::t(lang, "server.noticeReceived", &[("id", &id)]),
    })))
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
    let subject = format!(
        "{}: removal request ({}), review needed",
        s.settings.product_name,
        reason.replace('_', " ")
    );
    let body = format!(
        "A removal request (DSA Art. 16 notice) waits for a person ({}).\n\nNotice: {id}\n\nNo content is attached. Review on the server:\n  socialhub-server moderation queue\n  socialhub-server moderation decide {id} remove|dismiss --note \"<answer to the sender>\"\n",
        reason.replace('_', " ")
    );
    send(
        s,
        &to,
        &subject,
        &body,
        json!({"kind":"removal_notice","notice":id}),
    )
    .await;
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
    let args = [("product", s.settings.product_name.as_str()), ("id", id)];
    let subject = crate::i18n::t(lang, "email.noticeReceiptSubject", &args);
    let body = crate::i18n::t(lang, "email.noticeReceiptBody", &args);
    send(
        s,
        email,
        &subject,
        &body,
        json!({"kind":"notice_receipt","notice":id}),
    )
    .await;
}

async fn send(s: &AppState, to: &str, subject: &str, body: &str, extra: Value) {
    let mut mailbox = json!({"email":to,"subject":subject,"body":body});
    if let (Some(m), Some(e)) = (mailbox.as_object_mut(), extra.as_object()) {
        m.extend(e.clone());
    }
    if let Err(e) = crate::api::deliver_email(
        s,
        to,
        subject,
        body,
        &uuid::Uuid::new_v4().to_string(),
        mailbox,
    )
    .await
    {
        eprintln!("notices: email failed: {}", e.detail);
    }
}

/// Open removal requests for the moderation queue (priority reasons marked `priority`).
pub async fn open(state: &AppState) -> anyhow::Result<Vec<Value>> {
    Ok(sqlx::query_scalar("SELECT json_build_object('kind','notice','priority',reason<>'illegal_content','id',id,'about',about,'reason',reason,'explanation',explanation,'email',email,'created_at',created_at) FROM removal_notices WHERE status='open' ORDER BY created_at")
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
    let row: Option<(String, Option<String>)> = sqlx::query_as("UPDATE removal_notices SET status=$2,decision=$3,decided_at=now() WHERE id=$1 AND status='open' RETURNING email, language")
        .bind(id)
        .bind(status)
        .bind(json!({"action":action,"note":note,"by":"person"}))
        .fetch_optional(&state.pool)
        .await?;
    let Some((email, language)) = row else {
        return Ok(None);
    };
    let lang = crate::i18n::normalize(language.as_deref().unwrap_or(""));
    let product = [("product", state.settings.product_name.as_str())];
    let subject = crate::i18n::t(lang, "email.noticeDecisionSubject", &product);
    let mut outcome = crate::i18n::t(
        lang,
        if status == "actioned" {
            "email.noticeDecisionActioned"
        } else {
            "email.noticeDecisionDismissed"
        },
        &[],
    );
    if !note.is_empty() {
        // The reviewer's note is shown as written.
        outcome.push_str("\n\n");
        outcome.push_str(&crate::i18n::t(
            lang,
            "email.noticeDecisionWhy",
            &[("note", note)],
        ));
    }
    let body = crate::i18n::t(
        lang,
        "email.noticeDecisionBody",
        &[("outcome", &outcome), ("id", id)],
    );
    send(
        state,
        &email,
        &subject,
        &body,
        json!({"kind":"notice_decision","notice":id}),
    )
    .await;
    Ok(Some(json!({"notice":id,"status":status})))
}
