//! "Object, pause or ask" in Settings, Account (docs/specs/data-requests-in-app.md): a person
//! reads the request and answers by email, within a month.
use crate::{
    api::ApiJson,
    email::Email,
    error::{ApiError, Result},
    limits::{self, Subject, Window},
    notices,
    security::{self, keyed},
    state::AppState,
};
use axum::{extract::State, http::HeaderMap, routing::post, Json, Router};
use serde::Deserialize;
use serde_json::{json, Value};

/// Don't use something, pause the use of my data, something about me is wrong, a question.
pub const KINDS: [&str; 4] = ["object", "pause", "correct", "question"];
const MAX_CHARS: usize = 4000;
const WINDOW: Window = Window::new(Some(2), Some(5), Some(10));

pub fn router() -> Router<AppState> {
    Router::new().route("/me/data-requests", post(create))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Create {
    kind: String,
    message: String,
    /// Guests only: where the answer goes. An account gets it at its own address.
    #[serde(default)]
    email: Option<String>,
}

async fn create(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Create>,
) -> Result<Json<Value>> {
    // Like export and deletion: also from a paused device.
    let a = security::session(&s, &h).await?;
    let message = d.message.trim();
    if !KINDS.contains(&d.kind.as_str())
        || message.is_empty()
        || message.chars().count() > MAX_CHARS
    {
        return Err(ApiError::invalid("invalid_data_request"));
    }
    let email = if a.anonymous() {
        let email = d.email.as_deref().map(str::trim).unwrap_or("");
        if email.len() > 254 || email.parse::<lettre::Address>().is_err() {
            return Err(ApiError::invalid("invalid_email"));
        }
        Some(email)
    } else {
        None
    };
    limits::check(
        &s,
        &[Subject {
            scope: "data-request",
            who: &a.id,
            window: &WINDOW,
        }],
        "data_request_rate_limited",
    )
    .await?;
    let id = security::uid();
    sqlx::query("INSERT INTO data_requests(id,account_id,kind,message,email,language) VALUES($1,$2,$3,$4,$5,$6)")
        .bind(&id)
        .bind(&a.id)
        .bind(&d.kind)
        .bind(message)
        .bind(email)
        .bind(crate::i18n::of(&a))
        .execute(&s.pool)
        .await?;
    notify_admin(&s, &id, &d.kind, &a.id).await;
    Ok(Json(json!({"id": id, "status": "open"})))
}

/// One email per person and day, with the reference and never the text.
async fn notify_admin(s: &AppState, id: &str, kind: &str, account: &str) {
    let Some(to) = s.settings.moderation.admin_email.clone() else {
        return;
    };
    let key = format!(
        "socialhub:data-request-mail:{}:{}",
        s.settings.limits.namespace,
        &keyed("data-request-mail", account)[..32]
    );
    if !notices::first_today(s, &key).await {
        return;
    }
    let (subject, body) = admin_text(&s.settings.product_name, id, kind);
    notices::send(
        s,
        &to,
        &Email::operator(&s.settings.product_name, &subject, &body),
        json!({"kind":"data_request","request":id}),
    )
    .await;
}

pub(crate) fn admin_text(product: &str, id: &str, kind: &str) -> (String, String) {
    (
        format!("{product}: request about a person's data ({kind}), answer within a month"),
        format!(
            "Someone sent a request about their data ({kind}). The law gives us one month to answer.\n\nRequest: {id}\n\nNo content is attached. Read and answer it on the server:\n  socialhub-server moderation queue\n  socialhub-server moderation decide {id} allow|dismiss --note \"<answer to the person>\"\n"
        ),
    )
}

pub fn answer_email(lang: &str, product: &str, id: &str, answer: &str) -> Email {
    let m = |key: &str, args: &[(&str, &str)]| crate::i18n::t(lang, &format!("email.{key}"), args);
    Email::named(lang, "dataRequest", &[("product", product)])
        .text(answer.to_owned())
        .text(m("noticeReference", &[("id", id)]))
        .small(m("dataRequestNote", &[]))
}

/// Open requests for the moderation queue, oldest first. `due_at`: one month after it was sent.
pub async fn open(state: &AppState) -> anyhow::Result<Vec<Value>> {
    Ok(sqlx::query_scalar("SELECT json_build_object('kind','data_request','id',id,'account',account_id,'request',kind,'message',message,'created_at',created_at,'due_at',created_at+interval '1 month') FROM data_requests WHERE status='open' ORDER BY created_at")
        .fetch_all(&state.pool)
        .await?)
}

/// A person's answer, sent by email. `None` when `id` is no open request.
pub async fn answer(state: &AppState, id: &str, note: &str) -> anyhow::Result<Option<Value>> {
    let row: Option<(Option<String>, String)> = sqlx::query_as(
        "SELECT coalesce(a.email,r.email),coalesce(a.language,r.language) FROM data_requests r JOIN accounts a ON a.id=r.account_id WHERE r.id=$1 AND r.status='open'",
    )
    .bind(id)
    .fetch_optional(&state.pool)
    .await?;
    let Some((email, language)) = row else {
        return Ok(None);
    };
    anyhow::ensure!(
        !note.trim().is_empty(),
        "a request about a person's data needs an answer: --note \"<answer>\""
    );
    let email = email.ok_or_else(|| anyhow::anyhow!("no address to answer"))?;
    let message = answer_email(
        crate::i18n::normalize(&language),
        &state.settings.product_name,
        id,
        note.trim(),
    );
    // Sent first: a request only counts as answered when the answer is on its way.
    crate::email::deliver(
        state,
        &email,
        &message,
        &security::uid(),
        json!({"kind":"data_request_answer","request":id}),
    )
    .await
    .map_err(|e| anyhow::anyhow!("the answer could not be sent: {}", e.detail))?;
    sqlx::query("UPDATE data_requests SET status='answered',answer=$2,answered_at=now() WHERE id=$1 AND status='open'")
        .bind(id)
        .bind(note.trim())
        .execute(&state.pool)
        .await?;
    Ok(Some(json!({"data_request":id,"status":"answered"})))
}
