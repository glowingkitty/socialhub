//! Interests (docs/specs/interests.md): curated ids from the shared catalog and up to five custom
//! tags per person. Public interests live in `accounts.public_profile.interests`; private ones
//! only inside the end-to-end encrypted private profile, so the server never sees them.
//!
//! Every custom tag is checked before it is saved (`POST /interests/check`, stateless: only the
//! tag's hash and the outcome are kept, plus the text of a rejected public tag for appeals). A
//! clearly blocked public tag is a strike, like a blocked public post.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits,
    moderation::Outcome,
    security::{current, current_device},
    state::{Account, AppState},
};
use axum::{
    extract::State,
    http::HeaderMap,
    routing::{post, put},
    Json, Router,
};
use chrono::Duration;
use serde::Deserialize;
use serde_json::{json, Map, Value};
use sha2::{Digest, Sha256};
use sqlx::PgConnection;
use std::collections::{HashMap, HashSet};
use std::sync::OnceLock;
use unicode_normalization::{char::is_combining_mark, UnicodeNormalization};

/// The shared catalog, the same file every client uses.
const CATALOG_JSON: &str = include_str!("../../../frontend/src/lib/interests/catalog.json");
/// Curated interests per person (public profile).
pub const MAX_IDS: usize = 30;
/// Custom tags per person.
pub const MAX_CUSTOM: usize = 5;
/// Curated interests per event or space.
pub const MAX_PLACE_IDS: usize = 5;
/// A passed public check is valid this long before the tag must be saved.
const CHECK_MINUTES: i64 = 60;
/// Passed checks are only needed for saving; they are deleted after this.
const PASSED_RETENTION_DAYS: i64 = 1;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/interests/check", post(check))
        .route("/me/interests", put(set_public))
}

pub struct Catalog {
    /// Every id ever published (retired ones included).
    pub all: HashSet<String>,
    /// Ids offered for new use.
    pub active: HashSet<String>,
    /// Folded label or synonym (any locale) → curated id, non-retired entries only.
    pub folded: HashMap<String, String>,
}

fn texts(v: &Value) -> Vec<&str> {
    match v {
        Value::String(s) => vec![s.as_str()],
        Value::Array(a) => a.iter().flat_map(texts).collect(),
        Value::Object(o) => o.values().flat_map(texts).collect(),
        _ => vec![],
    }
}

/// Parse the catalog (labels and synonyms keyed by locale, or plain strings and arrays).
pub fn parse_catalog(source: &str) -> anyhow::Result<Catalog> {
    let v: Value = serde_json::from_str(source)?;
    let mut c = Catalog {
        all: HashSet::new(),
        active: HashSet::new(),
        folded: HashMap::new(),
    };
    for entry in v["interests"]
        .as_array()
        .ok_or_else(|| anyhow::anyhow!("catalog without interests"))?
    {
        let id = entry["id"]
            .as_str()
            .filter(|id| valid_id(id))
            .ok_or_else(|| anyhow::anyhow!("invalid catalog id"))?;
        anyhow::ensure!(c.all.insert(id.to_owned()), "duplicate catalog id {id}");
        if entry["retired"] == true {
            continue;
        }
        c.active.insert(id.to_owned());
        for t in texts(&entry["label"])
            .into_iter()
            .chain(texts(&entry["synonyms"]))
        {
            c.folded.entry(fold(t)).or_insert_with(|| id.to_owned());
        }
    }
    Ok(c)
}

pub fn catalog() -> &'static Catalog {
    static C: OnceLock<Catalog> = OnceLock::new();
    C.get_or_init(|| parse_catalog(CATALOG_JSON).expect("the embedded interest catalog is valid"))
}

/// `[a-z0-9_]{2,40}`.
pub fn valid_id(id: &str) -> bool {
    (2..=40).contains(&id.len())
        && id
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
}

fn tag_char(c: char) -> bool {
    c.is_alphabetic() || c.is_numeric() || is_combining_mark(c) || c == ' ' || "&'-+.#/".contains(c)
}

/// A custom tag as stored: NFC, trimmed, inner whitespace collapsed to one space, 2–40
/// characters of letters (any script, with their combining marks), digits, spaces and
/// `& ' - + . # /`. `None` when it breaks the rule.
pub fn normalize_tag(raw: &str) -> Option<String> {
    let nfc: String = raw.nfc().collect();
    let tag = nfc.split_whitespace().collect::<Vec<_>>().join(" ");
    let n = tag.chars().count();
    ((2..=40).contains(&n) && tag.chars().all(tag_char)).then_some(tag)
}

/// Matching text: lowercase, accents removed, whitespace collapsed.
pub fn fold(text: &str) -> String {
    let stripped: String = text
        .nfd()
        .filter(|c| !is_combining_mark(*c))
        .collect::<String>()
        .to_lowercase();
    stripped.split_whitespace().collect::<Vec<_>>().join(" ")
}

pub fn tag_sha256(tag: &str) -> String {
    format!("{:x}", Sha256::digest(tag.as_bytes()))
}

/// At most `max` unique, known, non-retired curated ids (events and spaces).
pub fn valid_place_ids(ids: &[String]) -> Result<()> {
    let c = catalog();
    let unique: HashSet<_> = ids.iter().collect();
    if ids.len() > MAX_PLACE_IDS
        || unique.len() != ids.len()
        || !ids.iter().all(|id| c.active.contains(id))
    {
        return Err(ApiError::invalid("invalid_interest"));
    }
    Ok(())
}

/// A tag's guideline category → what the person is told.
pub fn reason(category: &str) -> &'static str {
    match category {
        "harassment" => "This tag can't be used on SocialHub: it looks like it targets or harasses people.",
        "hate" => "This tag can't be used on SocialHub: it looks like it attacks people for who they are.",
        "threat" | "violence" => {
            "This tag can't be used on SocialHub: it looks like it promotes violence."
        }
        "sexual" => "This tag can't be used on SocialHub: interest tags can't be sexually explicit.",
        "child_safety" => "This tag can't be used on SocialHub: it may endanger or sexualize children.",
        "self_harm" => "This tag can't be used on SocialHub: it looks like it encourages self-harm.",
        "disinformation" => {
            "This tag can't be used on SocialHub: it promotes an obvious false conspiracy claim."
        }
        "toxic" => "This tag can't be used on SocialHub: it is insulting or abusive.",
        "spam" => "This tag can't be used on SocialHub: it looks like spam or advertising.",
        "illegal" => {
            "This tag can't be used on SocialHub: it looks like it promotes illegal activity or trade."
        }
        _ => REVIEW_REASON,
    }
}
/// An uncertain or borderline answer: rejected, never a strike.
pub const REVIEW_REASON: &str = "We couldn't approve this tag. Try different words.";

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CheckRequest {
    tag: String,
    kind: String,
}

/// Who checked which tag, for the stored record.
struct Checked<'a> {
    account: &'a str,
    kind: &'a str,
    sha: &'a str,
}

async fn record(
    c: &mut PgConnection,
    s: &AppState,
    who: &Checked<'_>,
    ok: bool,
    category: &str,
    tag: Option<&str>,
) -> Result<String> {
    let id = uuid::Uuid::new_v4().to_string();
    sqlx::query("INSERT INTO interest_checks(id,account_id,kind,tag_sha256,ok,category,tag,created_at)VALUES($1,$2,$3,$4,$5,$6,$7,$8)")
        .bind(&id).bind(who.account).bind(who.kind).bind(who.sha).bind(ok).bind(category).bind(tag).bind(s.now())
        .execute(c).await?;
    Ok(id)
}

/// The stateless check of one custom tag, before it is saved anywhere.
async fn check(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<CheckRequest>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    let public = match d.kind.as_str() {
        "public" => true,
        "private" => false,
        _ => return Err(ApiError::invalid("invalid_interest_kind")),
    };
    if public && a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    crate::strikes::check_not_suspended(&s, &a).await?;
    if public {
        crate::strikes::check_can_post(&s, &a, true).await?;
    }
    let tag = normalize_tag(&d.tag).ok_or_else(|| ApiError::invalid("invalid_interest_tag"))?;
    if let Some(id) = catalog().folded.get(&fold(&tag)) {
        return Ok(Json(json!({"ok":true,"curated":id,"tag":tag})));
    }
    limits::check(
        &s,
        &[limits::Subject {
            scope: "interest-check",
            who: &a.id,
            window: &s.settings.limits.tier(&a).interest_checks,
        }],
        "interest_check_rate_limited",
    )
    .await?;
    let unavailable = || ApiError::new(503, "interest_check_unavailable");
    let verdict = crate::moderation_flow::check(&s, "interest_tag", &tag, vec![])
        .await
        .map_err(|_| unavailable())?;
    if verdict.outcome == Outcome::Review && verdict.provider == "none" {
        return Err(unavailable());
    }
    let sha = tag_sha256(&tag);
    let who = Checked {
        account: &a.id,
        kind: &d.kind,
        sha: &sha,
    };
    let mut c = s.pool.acquire().await?;
    match verdict.outcome {
        Outcome::Allow => {
            let id = record(&mut c, &s, &who, true, "none", None).await?;
            Ok(Json(json!({"ok":true,"check_id":id,"tag":tag})))
        }
        Outcome::Review => {
            let kept = public.then_some(tag.as_str());
            record(&mut c, &s, &who, false, &verdict.category, kept).await?;
            Ok(Json(
                json!({"ok":false,"code":"interest_tag_not_allowed","category":verdict.category,"reason":REVIEW_REASON,"strike":false}),
            ))
        }
        Outcome::Block if !public => {
            record(&mut c, &s, &who, false, &verdict.category, None).await?;
            Ok(Json(
                json!({"ok":false,"code":"interest_tag_not_allowed","category":verdict.category,"reason":reason(&verdict.category),"strike":false}),
            ))
        }
        Outcome::Block => {
            drop(c);
            let mut tx = s.pool.begin().await?;
            record(&mut tx, &s, &who, false, &verdict.category, Some(&tag)).await?;
            let strike_reason = format!(
                "Interest tag \u{201c}{tag}\u{201d}: {}",
                reason(&verdict.category)
            );
            // A rejected attempt: no strike for one, one for three within 7 days (strikes.rs).
            let (standing, suspended, strike) = crate::strikes::record_attempt(
                &mut tx,
                &s,
                &a.id,
                None,
                &verdict.category,
                &strike_reason,
                "tag",
            )
            .await?;
            tx.commit().await?;
            crate::strikes::after_strike(&s, &a.id, &standing, suspended).await;
            Ok(Json(
                json!({"ok":false,"code":"interest_tag_not_allowed","category":verdict.category,"reason":reason(&verdict.category),"strike":strike.is_some(),"strikes":standing}),
            ))
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CustomTag {
    tag: String,
    #[serde(default)]
    check_id: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SetRequest {
    #[serde(default)]
    ids: Vec<String>,
    #[serde(default)]
    custom: Vec<CustomTag>,
}

/// The public interests stored on a profile: `(ids, custom)`.
fn stored(profile: &Value) -> (Vec<String>, Vec<String>) {
    let list = |k: &str| -> Vec<String> {
        profile["interests"][k]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|v| v.as_str().map(str::to_owned))
            .collect()
    };
    (list("ids"), list("custom"))
}

/// `{ids, custom}` when the profile has public interests.
pub fn public_interests(profile: &Value) -> Option<Value> {
    let (ids, custom) = stored(profile);
    (!ids.is_empty() || !custom.is_empty()).then(|| json!({"ids":ids,"custom":custom}))
}

/// Replace the account's public interests.
async fn set_public(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<SetRequest>,
) -> Result<Json<Value>> {
    let a: Account = current(&s, &h).await?;
    if a.anonymous() {
        return Err(ApiError::new(403, "account_required"));
    }
    let cat = catalog();
    let mut tx = s.pool.begin().await?;
    let profile: Value =
        sqlx::query_scalar("SELECT public_profile::jsonb FROM accounts WHERE id=$1 FOR UPDATE")
            .bind(&a.id)
            .fetch_one(&mut *tx)
            .await?;
    let (old_ids, old_custom) = stored(&profile);
    let mut ids: Vec<String> = vec![];
    for id in d.ids {
        let known = cat.active.contains(&id) || (cat.all.contains(&id) && old_ids.contains(&id));
        if !known || ids.contains(&id) {
            return Err(ApiError::invalid("invalid_interest"));
        }
        ids.push(id);
    }
    if d.custom.len() > MAX_CUSTOM {
        return Err(ApiError::invalid("too_many_interests"));
    }
    let mut custom: Vec<String> = vec![];
    let mut folded: HashSet<String> = HashSet::new();
    let cutoff = s.now() - Duration::minutes(CHECK_MINUTES);
    for t in d.custom {
        let tag = normalize_tag(&t.tag).ok_or_else(|| ApiError::invalid("invalid_interest_tag"))?;
        let f = fold(&tag);
        // A tag that is a curated label or synonym is that curated interest.
        if let Some(id) = cat.folded.get(&f) {
            if !ids.contains(id) {
                ids.push(id.clone());
            }
            continue;
        }
        if !folded.insert(f) {
            return Err(ApiError::invalid("invalid_interest_tag"));
        }
        if !old_custom.contains(&tag) {
            let passed: bool = match &t.check_id {
                Some(check) => sqlx::query_scalar(
                    "SELECT EXISTS(SELECT 1 FROM interest_checks WHERE id=$1 AND account_id=$2 AND kind='public' AND ok AND tag_sha256=$3 AND created_at>$4)",
                )
                .bind(check)
                .bind(&a.id)
                .bind(tag_sha256(&tag))
                .bind(cutoff)
                .fetch_one(&mut *tx)
                .await?,
                None => false,
            };
            if !passed {
                return Err(ApiError::invalid("interest_check_required"));
            }
        }
        custom.push(tag);
    }
    if ids.len() > MAX_IDS {
        return Err(ApiError::invalid("too_many_interests"));
    }
    let mut next = profile.as_object().cloned().unwrap_or_else(Map::new);
    if ids.is_empty() && custom.is_empty() {
        next.remove("interests");
    } else {
        next.insert("interests".into(), json!({"ids":ids,"custom":custom}));
    }
    sqlx::query("UPDATE accounts SET public_profile=$2::json WHERE id=$1")
        .bind(&a.id)
        .bind(Value::Object(next))
        .execute(&mut *tx)
        .await?;
    // Connections cache peers by revision: bump the rows that show this account. Writers lock
    // the owner's account row first so revisions commit in order per owner.
    sqlx::query("SELECT id FROM accounts WHERE id IN (SELECT owner_id FROM connections WHERE peer_id=$1) ORDER BY id FOR UPDATE")
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    sqlx::query("UPDATE connections SET revision=revision WHERE peer_id=$1")
        .bind(&a.id)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({"interests":{"ids":ids,"custom":custom}})))
}

/// Maintenance: passed checks are only needed to save a tag; rejected ones are kept as long as
/// rejected public posts.
pub async fn expire_checks(s: &AppState, tx: &mut PgConnection) -> Result<u64> {
    let now = s.now();
    Ok(sqlx::query(
        "DELETE FROM interest_checks WHERE (ok AND created_at<$1) OR (NOT ok AND created_at<$2)",
    )
    .bind(now - Duration::days(PASSED_RETENTION_DAYS))
    .bind(now - Duration::days(s.settings.moderation.rejected_retention_days))
    .execute(tx)
    .await?
    .rows_affected())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tags_are_normalized_and_checked() {
        assert_eq!(
            normalize_tag("  Sourdough \t  baking ").as_deref(),
            Some("Sourdough baking")
        );
        assert_eq!(normalize_tag("C++").as_deref(), Some("C++"));
        assert_eq!(normalize_tag("Rock & roll").as_deref(), Some("Rock & roll"));
        assert_eq!(normalize_tag("日本語").as_deref(), Some("日本語"));
        assert_eq!(normalize_tag("हिन्दी").as_deref(), Some("हिन्दी"));
        // NFC: a decomposed é is stored composed.
        assert_eq!(normalize_tag("Cafe\u{301}").as_deref(), Some("Café"));
        for bad in [
            "a",
            " ",
            "x".repeat(41).as_str(),
            "<script>",
            "50% off",
            "a\u{0}b",
            "👍👍",
        ] {
            assert!(normalize_tag(bad).is_none(), "{bad}");
        }
    }

    #[test]
    fn folding_ignores_case_and_accents() {
        assert_eq!(fold("Café  Crème"), "cafe creme");
        assert_eq!(fold("BOULDERING"), "bouldering");
    }

    #[test]
    fn catalog_parses_locales_synonyms_and_retired_entries() {
        let c = parse_catalog(r#"{"version":1,"locales":["en"],"categories":[{"id":"sports","label":{"en":"Sports"}}],
            "interests":[{"id":"climbing","category":"sports","label":{"en":"Climbing","de":"Klettern"},"synonyms":{"en":["bouldering","rock climbing"]}},
                         {"id":"old_one","category":"sports","label":{"en":"Old"},"retired":true}]}"#).unwrap();
        assert_eq!(
            c.folded.get("bouldering").map(String::as_str),
            Some("climbing")
        );
        assert_eq!(
            c.folded.get("klettern").map(String::as_str),
            Some("climbing")
        );
        assert!(c.all.contains("old_one") && !c.active.contains("old_one"));
        assert!(!c.folded.contains_key("old"));
        assert!(parse_catalog(r#"{"interests":[{"id":"Bad Id"}]}"#).is_err());
        assert!(parse_catalog(r#"{"interests":[{"id":"aa"},{"id":"aa"}]}"#).is_err());
    }

    #[test]
    fn the_embedded_catalog_is_valid() {
        let c = catalog();
        assert!(c.active.len() >= 100, "several hundred curated interests");
        assert!(c.active.iter().all(|id| valid_id(id)));
    }
}
