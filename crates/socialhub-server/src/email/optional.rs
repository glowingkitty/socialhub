//! Emails people can turn off, their one-tap unsubscribe links and the small pages behind them
//! (docs/specs/emails.md). No login: the link carries a token signed with the server's key. It
//! names no account, the database keeps only its hash, and it can change these switches only.
//! Opening a link changes nothing (mail scanners open links); only a POST does. Mail apps send
//! that POST themselves (RFC 8058).

use super::{brand, escape};
use crate::{
    error::Result,
    i18n::t,
    invite_links::{token_hash, valid_token},
    security::{self, keyed},
    state::{AppState, Settings},
};
use axum::{
    body::Bytes,
    extract::{Path, State},
    http::{header, StatusCode},
    response::{Html, IntoResponse, Response},
    routing::get,
    Router,
};

/// An email people can turn off. Everything else (codes, security, deletion, decisions about
/// content, legal answers) always arrives and has no unsubscribe link. News or offers would need
/// a kind that is off until the person turns it on; there is none.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    ConnectionRequests,
    PlanReminders,
}

pub const KINDS: [Kind; 2] = [Kind::ConnectionRequests, Kind::PlanReminders];

impl Kind {
    /// The `email_settings` column.
    fn column(self) -> &'static str {
        match self {
            Kind::ConnectionRequests => "connection_requests",
            Kind::PlanReminders => "plan_reminders",
        }
    }
    fn slug(self) -> &'static str {
        match self {
            Kind::ConnectionRequests => "connection-requests",
            Kind::PlanReminders => "plan-reminders",
        }
    }
    fn from_slug(slug: &str) -> Option<Self> {
        KINDS.into_iter().find(|k| k.slug() == slug)
    }
    fn label(self, lang: &str) -> String {
        t(
            lang,
            match self {
                Kind::ConnectionRequests => "email.kindConnectionRequests",
                Kind::PlanReminders => "email.kindPlanReminders",
            },
            &[],
        )
    }
}

/// The footer's two links of an optional email.
#[derive(Clone)]
pub struct Links {
    pub unsubscribe: String,
    pub settings: String,
}

impl Links {
    fn new(base: &str, kind: Kind, token: &str) -> Self {
        Self {
            unsubscribe: format!("{base}/email/unsubscribe/{}/{token}", kind.slug()),
            settings: format!("{base}/email/settings/{token}"),
        }
    }
    /// Links for the example emails: they open the "link doesn't work" page.
    pub(crate) fn example(s: &Settings, kind: Kind) -> Self {
        let base = base(s).unwrap_or_else(|| s.web_url().trim_end_matches('/').to_owned());
        Self::new(&base, kind, &"0".repeat(43))
    }
}

/// Where the pages are reachable: the server's own address (`SOCIALHUB_EMAIL_LINKS_URL`); a local
/// server has no prefix. `None`: nobody could unsubscribe, so optional emails aren't sent.
fn base(s: &Settings) -> Option<String> {
    let own = s
        .email_links_url
        .as_deref()
        .unwrap_or("")
        .trim_end_matches('/');
    if own.starts_with("https://") {
        Some(own.to_owned())
    } else if s.development {
        Some(s.web_url().trim_end_matches('/').to_owned())
    } else {
        None
    }
}

/// Said in the log when the server starts.
pub fn problem(s: &Settings) -> Option<&'static str> {
    base(s).is_none().then_some(
        "email: ERROR SOCIALHUB_EMAIL_LINKS_URL is missing or not https: optional emails are NOT sent, because nobody could unsubscribe",
    )
}

/// The account's token: signed, always the same, 43 URL-safe characters.
fn token(account: &str) -> String {
    use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
    let mac = hex::decode(keyed("email-settings-link-v1", account)).unwrap_or_default();
    URL_SAFE_NO_PAD.encode(mac)
}

/// The links for one email of `kind`, or `None` when it must not be sent: the person turned that
/// kind off, or the links would lead nowhere.
pub(crate) async fn links(s: &AppState, account: &str, kind: Kind) -> Result<Option<Links>> {
    let Some(base) = base(&s.settings) else {
        return Ok(None);
    };
    let token = token(account);
    let on: bool = sqlx::query_scalar(&format!(
        "INSERT INTO email_settings(account_id,link_hash) VALUES($1,$2)
         ON CONFLICT (account_id) DO UPDATE SET link_hash=excluded.link_hash
         RETURNING {}",
        kind.column()
    ))
    .bind(account)
    .bind(token_hash(&token))
    .fetch_one(&s.pool)
    .await?;
    Ok(on.then(|| Links::new(&base, kind, &token)))
}

async fn set(s: &AppState, account: &str, kind: Kind, on: bool) -> Result<()> {
    sqlx::query(&format!(
        "UPDATE email_settings SET {}=$2, updated_at=now() WHERE account_id=$1",
        kind.column()
    ))
    .bind(account)
    .bind(on)
    .execute(&s.pool)
    .await?;
    Ok(())
}

/// The account behind a link and its language.
async fn owner(s: &AppState, token: &str) -> Result<Option<(String, &'static str)>> {
    if !valid_token(token) {
        return Ok(None);
    }
    let hash = token_hash(token);
    security::rate(s, &format!("email-link:{}", &hash[..32]), 30).await?;
    let row: Option<(String, Option<String>)> = sqlx::query_as(
        "SELECT a.id, a.language FROM email_settings e JOIN accounts a ON a.id=e.account_id WHERE e.link_hash=$1",
    )
    .bind(&hash)
    .fetch_optional(&s.pool)
    .await?;
    Ok(row.map(|(id, language)| {
        (
            id,
            crate::i18n::normalize(language.as_deref().unwrap_or("")),
        )
    }))
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route(
            "/email/unsubscribe/{kind}/{token}",
            get(unsubscribe_page).post(unsubscribe),
        )
        .route(
            "/email/settings/{token}",
            get(settings_page).post(settings_change),
        )
        // The security headers allow no inline style.
        .route(
            "/email/style.css",
            get(|| async { ([(header::CONTENT_TYPE, "text/css; charset=utf-8")], css()) }),
        )
}

async fn unsubscribe_page(
    State(s): State<AppState>,
    Path((kind, token)): Path<(String, String)>,
) -> Result<Response> {
    let (Some(kind), Some((_, lang))) = (Kind::from_slug(&kind), owner(&s, &token).await?) else {
        return Ok(invalid(&s));
    };
    let body = confirm(lang, kind);
    Ok(page(
        &s.settings,
        lang,
        "../../",
        &body,
        &all_settings(lang, &token),
    ))
}

/// The page's button and the mail app's own button (`List-Unsubscribe=One-Click`, sent as either
/// form type). `on=1` turns the kind on again.
async fn unsubscribe(
    State(s): State<AppState>,
    Path((kind, token)): Path<(String, String)>,
    form: Bytes,
) -> Result<Response> {
    let (Some(kind), Some((account, lang))) = (Kind::from_slug(&kind), owner(&s, &token).await?)
    else {
        return Ok(invalid(&s));
    };
    let on = &form[..] == b"on=1";
    set(&s, &account, kind, on).await?;
    let what = kind.label(lang);
    let body = if on {
        format!(
            "<h1>{}</h1><p>{}</p><form method=\"post\"><button>{}</button></form>",
            m(lang, "pageOnHeading"),
            text(lang, "pageOnText", &[("kind", &what)]),
            m(lang, "unsubscribe"),
        )
    } else {
        format!(
            "<h1>{}</h1><p>{}</p><form method=\"post\"><button name=\"on\" value=\"1\">{}</button></form>",
            m(lang, "pageDoneHeading"),
            text(lang, "pageUnsubscribeText", &[("kind", &what)]),
            m(lang, "pageTurnOn"),
        )
    };
    Ok(page(
        &s.settings,
        lang,
        "../../",
        &body,
        &all_settings(lang, &token),
    ))
}

async fn settings_page(State(s): State<AppState>, Path(token): Path<String>) -> Result<Response> {
    match owner(&s, &token).await? {
        Some((account, lang)) => settings_view(&s, &account, lang).await,
        None => Ok(invalid(&s)),
    }
}

/// `<slug>=on` or `<slug>=off`.
async fn settings_change(
    State(s): State<AppState>,
    Path(token): Path<String>,
    form: Bytes,
) -> Result<Response> {
    let Some((account, lang)) = owner(&s, &token).await? else {
        return Ok(invalid(&s));
    };
    if let Some((slug, value)) = std::str::from_utf8(&form)
        .ok()
        .and_then(|f| f.split_once('='))
    {
        if let (Some(kind), true) = (Kind::from_slug(slug), matches!(value, "on" | "off")) {
            set(&s, &account, kind, value == "on").await?;
        }
    }
    settings_view(&s, &account, lang).await
}

async fn settings_view(s: &AppState, account: &str, lang: &str) -> Result<Response> {
    let (connections, plan): (bool, bool) = sqlx::query_as(
        "SELECT connection_requests, plan_reminders FROM email_settings WHERE account_id=$1",
    )
    .bind(account)
    .fetch_one(&s.pool)
    .await?;
    let body = switches(lang, connections, plan);
    Ok(page(
        &s.settings,
        lang,
        "../",
        &body,
        &m(lang, "pageAlways"),
    ))
}

fn confirm(lang: &str, kind: Kind) -> String {
    format!(
        "<h1>{}</h1><p>{}</p><form method=\"post\"><button class=\"main\">{}</button></form>",
        m(lang, "pageUnsubscribeHeading"),
        text(lang, "pageUnsubscribeText", &[("kind", &kind.label(lang))]),
        m(lang, "unsubscribe"),
    )
}

fn switches(lang: &str, connections: bool, plan: bool) -> String {
    let mut rows = String::new();
    for kind in KINDS {
        let on = match kind {
            Kind::ConnectionRequests => connections,
            Kind::PlanReminders => plan,
        };
        let what = kind.label(lang);
        let (state, action, next) = if on {
            ("pageOn", "pageTurnOffKind", "off")
        } else {
            ("pageOff", "pageTurnOnKind", "on")
        };
        rows.push_str(&format!(
            "<li><span>{}</span><button class=\"{state}\" name=\"{}\" value=\"{next}\" aria-label=\"{}\">{}</button></li>",
            escape(&what),
            kind.slug(),
            text(lang, action, &[("kind", &what)]),
            m(lang, state),
        ));
    }
    format!(
        "<h1>{}</h1><p>{}</p><form method=\"post\"><ul>{rows}</ul></form>",
        m(lang, "settings"),
        m(lang, "pageSettingsText"),
    )
}

/// The two pages for the pictures, with their style inside.
#[cfg(test)]
pub(super) fn example_pages(lang: &str) -> [(&'static str, String); 2] {
    let wrap = |body: String| {
        format!("<!DOCTYPE html><meta charset=\"utf-8\"><style>{}</style><header><i><b>S</b></i>SocialHub</header><main>{body}</main><footer><p>{}</p></footer>", css(), m(lang, "pageAlways"))
    };
    [
        (
            "page-unsubscribe",
            wrap(confirm(lang, Kind::ConnectionRequests)),
        ),
        ("page-settings", wrap(switches(lang, true, false))),
    ]
}

fn invalid(s: &AppState) -> Response {
    // The link names no account, so its language is unknown.
    let lang = crate::i18n::DEFAULT;
    let product = [("product", s.settings.product_name.as_str())];
    let body = format!(
        "<h1>{}</h1><p>{}</p><a class=\"button\" href=\"{}\">{}</a>",
        m(lang, "pageInvalidHeading"),
        text(lang, "pageInvalidText", &product),
        escape(s.settings.web_url()),
        text(lang, "pageOpen", &product),
    );
    let mut response = page(&s.settings, lang, "", &body, "");
    *response.status_mut() = StatusCode::NOT_FOUND;
    response
}

fn all_settings(lang: &str, token: &str) -> String {
    format!(
        "<a href=\"../../settings/{}\">{}</a>",
        escape(token),
        m(lang, "settings")
    )
}

fn m(lang: &str, key: &str) -> String {
    text(lang, key, &[])
}
fn text(lang: &str, key: &str, args: &[(&str, &str)]) -> String {
    escape(&t(lang, &format!("email.{key}"), args))
}

/// `up`: from the page's path to `/email/` (the public prefix differs per host).
fn page(s: &Settings, lang: &str, up: &str, body: &str, note: &str) -> Response {
    let product = escape(&s.product_name);
    let web = escape(s.web_url().trim_end_matches('/'));
    let style = if up.is_empty() {
        format!("{}/email/style.css", escape(&base(s).unwrap_or_default()))
    } else {
        format!("{up}style.css")
    };
    let note = if note.is_empty() {
        String::new()
    } else {
        format!("<p>{note}</p>")
    };
    Html(format!(
        "<!DOCTYPE html>\n<html lang=\"{lang}\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><meta name=\"color-scheme\" content=\"light dark\"><meta name=\"robots\" content=\"noindex\"><title>{product}</title><link rel=\"stylesheet\" href=\"{style}\"></head><body><header><i aria-hidden=\"true\"><b>{letter}</b></i>{product}</header><main>{body}</main><footer>{note}<p><a href=\"{web}{imprint}\">{i}</a> &middot; <a href=\"{web}{privacy}\">{p}</a></p></footer></body></html>\n",
        letter = escape(&brand::letter(&s.product_name)),
        imprint = brand::IMPRINT,
        privacy = brand::PRIVACY,
        i = m(lang, "imprint"),
        p = m(lang, "privacy"),
    ))
    .into_response()
}

/// The email design for the pages.
fn css() -> String {
    let vars = |p: &brand::Palette| {
        format!(
            "--page:{};--card:{};--text:{};--muted:{};--accent:{};--soft:{};--on:{};--line:{}",
            p.page, p.card, p.text, p.muted, p.accent, p.accent_soft, p.on_accent, p.border
        )
    };
    format!(
        ":root{{color-scheme:light dark;{light}}}
@media (prefers-color-scheme:dark){{:root{{{dark}}}}}
*{{box-sizing:border-box}}
body{{max-width:600px;margin:0 auto;padding:30px 12px;background:var(--page);color:var(--text);font:400 16px/1.5 {font}}}
header{{display:flex;align-items:center;gap:10px;margin:0 6px 16px;font-size:18px;font-weight:600}}
header i{{display:grid;place-items:center;width:36px;height:36px;border-radius:10px;background:{ground};font-style:normal}}
header b{{display:grid;place-items:center;width:22px;height:22px;border-radius:50%;background:{disc};color:{ground};font-size:14px}}
main{{padding:28px 26px;border:1px solid var(--line);border-radius:23px;background:var(--card)}}
h1{{margin:0 0 10px;font-size:28px;line-height:1.2;overflow-wrap:break-word}}
p{{margin:0 0 18px}}form{{margin:0}}
button,.button{{display:inline-block;min-height:44px;padding:11px 24px;border:0;border-radius:999px;background:var(--soft);color:var(--text);font:inherit;font-weight:600;text-decoration:none;cursor:pointer}}
.main,.button,.pageOn{{background:var(--accent);color:var(--on)}}
:focus-visible{{outline:3px solid var(--text);outline-offset:2px}}
ul{{margin:0;padding:0;list-style:none}}
li{{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:10px 0;border-top:1px solid var(--line)}}
footer{{margin:16px 6px 0;color:var(--muted);font-size:13px}}footer p{{margin:0 0 6px}}footer a{{color:inherit}}
",
        light = vars(&brand::LIGHT),
        dark = vars(&brand::DARK),
        font = brand::FONT,
        ground = brand::LOGO_GROUND,
        disc = brand::LOGO_DISC,
    )
}
