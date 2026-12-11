//! The texts the server writes for people (emails, push alerts, API `message`s) in their
//! language (docs/i18n.md). The messages live with the apps' catalog,
//! `frontend/src/lib/i18n/messages/<lang>/{server,email}.json`; `build.rs` embeds every language
//! folder it finds, and they are parsed once on first use. Adding a language means adding files.
//!
//! A person's language: the account's setting (`accounts.language`, set by the apps through
//! `PUT /settings/language` whenever it changes), else for flows without an account the request's
//! `language` field or `Accept-Language`, else English. A key a language lacks falls back to
//! English. Messages take plain `{name}` placeholders only (the catalog checker enforces it).
//!
//! Emails and alerts to the operator (admin notifications, provider health, APNs failures, CSAM
//! and review queues) stay English: they are not in the catalog.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::current_device,
    state::AppState,
};
use axum::{extract::State, http::HeaderMap, routing::get, Json, Router};
use chrono::{DateTime, Datelike, Timelike, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{collections::HashMap, sync::OnceLock};

mod files {
    include!(concat!(env!("OUT_DIR"), "/i18n_files.rs"));
}

/// The source and fallback language.
pub const DEFAULT: &str = "en";

type Catalog = HashMap<&'static str, HashMap<String, String>>;

fn catalog() -> &'static Catalog {
    static CATALOG: OnceLock<Catalog> = OnceLock::new();
    CATALOG.get_or_init(|| {
        let mut out: Catalog = HashMap::new();
        for (lang, ns, text) in files::FILES {
            let messages: HashMap<String, String> = serde_json::from_str(text)
                .unwrap_or_else(|e| panic!("messages/{lang}/{ns}.json: {e}"));
            let entry = out.entry(*lang).or_default();
            for (key, message) in messages {
                entry.insert(format!("{ns}.{key}"), message);
            }
        }
        out
    })
}

/// Every language the apps offer (one folder each), English included.
pub fn languages() -> &'static [&'static str] {
    files::LANGUAGES
}

/// The supported language for a tag (`de`, `de-AT`, `de_at`, `pt-BR`), or `None`.
pub fn supported(tag: &str) -> Option<&'static str> {
    let tag = tag.trim().replace('_', "-");
    if tag.is_empty() || tag.len() > 35 {
        return None;
    }
    let exact = languages()
        .iter()
        .find(|l| l.eq_ignore_ascii_case(&tag))
        .copied();
    exact.or_else(|| {
        let primary = tag.split('-').next().unwrap_or("");
        languages()
            .iter()
            .find(|l| l.eq_ignore_ascii_case(primary))
            .copied()
    })
}

/// The language to write in for `tag`: a supported one, else English.
pub fn normalize(tag: &str) -> &'static str {
    supported(tag).unwrap_or(DEFAULT)
}

/// The first supported language of an `Accept-Language` header (by `q`), if any.
pub fn from_accept_language(header: &str) -> Option<&'static str> {
    let mut ranges: Vec<(f32, usize, &str)> = header
        .split(',')
        .take(20)
        .enumerate()
        .filter_map(|(i, part)| {
            let mut pieces = part.split(';');
            let tag = pieces.next()?.trim();
            let q = pieces
                .find_map(|p| p.trim().strip_prefix("q="))
                .map(|q| q.trim().parse::<f32>().unwrap_or(0.0))
                .unwrap_or(1.0);
            (q > 0.0 && tag != "*").then_some((q, i, tag))
        })
        .collect();
    ranges.sort_by(|a, b| b.0.total_cmp(&a.0).then(a.1.cmp(&b.1)));
    ranges.into_iter().find_map(|(_, _, tag)| supported(tag))
}

/// The request's language for flows without an account: `explicit` (a body field) if
/// supported, else `Accept-Language`, else English.
pub fn request_language(explicit: Option<&str>, h: &HeaderMap) -> &'static str {
    explicit
        .and_then(supported)
        .or_else(|| {
            h.get(axum::http::header::ACCEPT_LANGUAGE)
                .and_then(|v| v.to_str().ok())
                .and_then(from_accept_language)
        })
        .unwrap_or(DEFAULT)
}

/// The message `key` (`email.verifySubject`, `server.pushNewMessage`) in `lang`, English when
/// the language lacks it, with `{name}` placeholders filled in.
pub fn t(lang: &str, key: &str, args: &[(&str, &str)]) -> String {
    let catalog = catalog();
    let message = catalog
        .get(normalize(lang))
        .and_then(|m| m.get(key))
        .or_else(|| catalog.get(DEFAULT).and_then(|m| m.get(key)));
    match message {
        Some(message) => render(message, args),
        None => {
            debug_assert!(false, "missing message {key}");
            key.to_owned()
        }
    }
}

/// Fill `{name}` placeholders (ICU's `''` is one apostrophe). Unknown names stay as written.
fn render(message: &str, args: &[(&str, &str)]) -> String {
    let mut out = String::with_capacity(message.len() + 16);
    let mut rest = message;
    while let Some(open) = rest.find(['{', '\'']) {
        out.push_str(&rest[..open]);
        rest = &rest[open..];
        if let Some(after) = rest.strip_prefix("''") {
            out.push('\'');
            rest = after;
        } else if rest.starts_with('\'') {
            out.push('\'');
            rest = &rest[1..];
        } else if let Some(close) = rest.find('}') {
            let name = &rest[1..close];
            match args.iter().find(|(n, _)| *n == name) {
                Some((_, value)) => out.push_str(value),
                None => out.push_str(&rest[..=close]),
            }
            rest = &rest[close + 1..];
        } else {
            out.push_str(rest);
            rest = "";
        }
    }
    out.push_str(rest);
    out
}

/// A short UTC time for alerts: "6 Dec 14:02 UTC" in English.
pub fn short_time(lang: &str, at: DateTime<Utc>) -> String {
    let month = t(lang, &format!("server.monthShort{}", at.month()), &[]);
    let time = format!("{:02}:{:02}", at.hour(), at.minute());
    t(
        lang,
        "server.dateTimeShort",
        &[
            ("day", &at.day().to_string()),
            ("month", &month),
            ("time", &time),
        ],
    )
}

/// A long date: "6 December 2026" in English.
pub fn long_date(lang: &str, at: DateTime<Utc>) -> String {
    let month = t(lang, &format!("server.monthLong{}", at.month()), &[]);
    t(
        lang,
        "server.dateLong",
        &[
            ("day", &at.day().to_string()),
            ("month", &month),
            ("year", &at.year().to_string()),
        ],
    )
}

/// The signed-in account's language (English when none is set).
pub fn of(a: &crate::state::Account) -> &'static str {
    a.language.as_deref().map_or(DEFAULT, normalize)
}

/// The account's language (English when it has none set or no longer exists).
pub async fn account_language(s: &AppState, account: &str) -> &'static str {
    let stored: Option<Option<String>> =
        sqlx::query_scalar("SELECT language FROM accounts WHERE id=$1")
            .bind(account)
            .fetch_optional(&s.pool)
            .await
            .unwrap_or_default();
    stored.flatten().as_deref().map_or(DEFAULT, normalize)
}

/// The language for an email to `email`: its account's setting, else `hint` (the request's
/// language), else English.
pub async fn email_language(s: &AppState, email: &str, hint: Option<&str>) -> &'static str {
    let stored: Option<Option<String>> =
        sqlx::query_scalar("SELECT language FROM accounts WHERE email=$1")
            .bind(email)
            .fetch_optional(&s.pool)
            .await
            .unwrap_or_default();
    stored
        .flatten()
        .as_deref()
        .and_then(supported)
        .or_else(|| hint.and_then(supported))
        .unwrap_or(DEFAULT)
}

// ---- the account's language setting ------------------------------------------------------------

pub fn router() -> Router<AppState> {
    Router::new().route("/settings/language", get(language_get).put(language_set))
}

fn view(language: Option<&str>) -> Value {
    json!({"language": language, "languages": languages()})
}

/// `{language: "de" | null, languages: [...]}`: the language emails and pushes use.
async fn language_get(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    Ok(Json(view(a.language.as_deref())))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct LanguageBody {
    /// A supported language (`de`; `de-AT` is stored as `de`), or `null` for English.
    language: Option<String>,
}

/// The apps send the UI language whenever it is chosen or the app starts signed in.
async fn language_set(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<LanguageBody>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let language = match d.language.as_deref() {
        None => None,
        Some(tag) => Some(supported(tag).ok_or_else(|| ApiError::invalid("invalid_language"))?),
    };
    sqlx::query("UPDATE accounts SET language=$2 WHERE id=$1")
        .bind(&a.id)
        .bind(language)
        .execute(&s.pool)
        .await?;
    Ok(Json(view(language)))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Every key, with each placeholder named by the English message filled in.
    fn keys(ns: &str) -> Vec<String> {
        let mut keys: Vec<String> = catalog()[DEFAULT]
            .keys()
            .filter(|k| k.starts_with(&format!("{ns}.")))
            .cloned()
            .collect();
        keys.sort();
        keys
    }

    fn placeholders(message: &str) -> Vec<String> {
        let mut out = vec![];
        let mut rest = message;
        while let Some(open) = rest.find('{') {
            let Some(close) = rest[open..].find('}') else {
                break;
            };
            out.push(rest[open + 1..open + close].to_owned());
            rest = &rest[open + close + 1..];
        }
        out.sort();
        out.dedup();
        out
    }

    #[test]
    fn every_template_renders_in_every_language() {
        assert!(languages().contains(&"en"));
        for lang in languages() {
            for ns in ["email", "server"] {
                for key in keys(ns) {
                    let english = &catalog()[DEFAULT][&key];
                    let names = placeholders(english);
                    let values: Vec<String> = names.iter().map(|n| format!("<{n}>")).collect();
                    let args: Vec<(&str, &str)> = names
                        .iter()
                        .zip(&values)
                        .map(|(n, v)| (n.as_str(), v.as_str()))
                        .collect();
                    let text = t(lang, &key, &args);
                    assert!(!text.trim().is_empty(), "{lang} {key} is empty");
                    assert!(
                        !text.contains('{'),
                        "{lang} {key} left a placeholder: {text}"
                    );
                    for v in &values {
                        assert!(text.contains(v.as_str()), "{lang} {key} drops {v}: {text}");
                    }
                    if *lang != DEFAULT {
                        assert!(catalog()[lang].contains_key(&key), "{lang} misses {key}");
                    }
                }
            }
        }
    }

    #[test]
    fn languages_normalise_and_fall_back_to_english() {
        assert_eq!(normalize("de-AT"), "de");
        assert_eq!(normalize("fr_CA"), "fr");
        assert_eq!(normalize("ES"), "es");
        assert_eq!(normalize("xx"), "en");
        assert_eq!(normalize(""), "en");
        assert_eq!(supported("tlh"), None);
        assert_eq!(
            from_accept_language("nl-NL, de-CH;q=0.8, fr;q=0.9, en;q=0.5"),
            Some("fr")
        );
        assert_eq!(from_accept_language("nl, *;q=0.5"), None);
        let mut h = HeaderMap::new();
        h.insert("accept-language", "es-MX,es;q=0.9".parse().unwrap());
        assert_eq!(request_language(None, &h), "es");
        assert_eq!(request_language(Some("de"), &h), "de");
        assert_eq!(request_language(Some("xx"), &HeaderMap::new()), "en");
        // An unsupported language writes English.
        assert_eq!(
            t("xx", "server.pushNewMessage", &[]),
            t("en", "server.pushNewMessage", &[])
        );
    }

    #[test]
    fn placeholders_and_apostrophes_render() {
        assert_eq!(
            render("Hi {name}, it''s {x}", &[("name", "Ana")]),
            "Hi Ana, it's {x}"
        );
        assert_eq!(render("wasn't {a}", &[("a", "1")]), "wasn't 1");
    }

    #[test]
    fn dates_are_written_in_the_language() {
        let at = chrono::TimeZone::with_ymd_and_hms(&Utc, 2026, 12, 6, 14, 2, 0).unwrap();
        assert_eq!(short_time("en", at), "6 Dec 14:02 UTC");
        assert_eq!(long_date("en", at), "6 December 2026");
        assert_eq!(long_date("de", at), "6. Dezember 2026");
        assert_eq!(long_date("es", at), "6 de diciembre de 2026");
        assert_eq!(short_time("fr", at), "6 déc. 14:02 UTC");
    }
}
