//! Interests (docs/specs/interests.md): an interest set is `{"ids":[curated ids],"custom":[tags]}`.
//! Private interests are the private profile's shared field `interests` (end-to-end encrypted);
//! public ones are saved on the server (`PUT /me/interests`) after each custom tag passed the
//! guideline check (`POST /interests/check`). The same tag rule runs on the server.
use crate::{Client, Transport};
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Map, Value};
use std::collections::{BTreeMap, HashSet};
use unicode_normalization::{char::is_combining_mark, UnicodeNormalization};

/// Curated interests per person.
pub const MAX_IDS: usize = 30;
/// Custom tags per person (public and private together).
pub const MAX_CUSTOM: usize = 5;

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

/// A custom tag as stored: NFC, trimmed, inner whitespace collapsed, 2–40 characters of letters
/// (any script, with combining marks), digits, spaces and `& ' - + . # /`.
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

/// Validate an interest set: ids in the id format, unique, at most 30; at most 5 tags by the tag
/// rule, unique by folded text. Returns `None` when both are empty.
pub fn normalize_set(v: &Value) -> Result<Option<Value>> {
    let o = v.as_object().context("invalid_interests")?;
    ensure!(
        o.keys().all(|k| k == "ids" || k == "custom"),
        "invalid_interests"
    );
    let list = |k: &str| -> Result<Vec<String>> {
        match o.get(k) {
            None | Some(Value::Null) => Ok(vec![]),
            Some(Value::Array(a)) => a
                .iter()
                .map(|x| x.as_str().map(str::to_owned).context("invalid_interests"))
                .collect(),
            _ => bail!("invalid_interests"),
        }
    };
    let ids = list("ids")?;
    ensure!(ids.len() <= MAX_IDS, "too_many_interests");
    let mut seen = HashSet::new();
    for id in &ids {
        ensure!(valid_id(id) && seen.insert(id.clone()), "invalid_interest");
    }
    let raw = list("custom")?;
    ensure!(raw.len() <= MAX_CUSTOM, "too_many_interests");
    let mut custom = vec![];
    let mut folded = HashSet::new();
    for t in raw {
        let tag = normalize_tag(&t).context("invalid_interest_tag")?;
        ensure!(folded.insert(fold(&tag)), "invalid_interest_tag");
        custom.push(tag);
    }
    if ids.is_empty() && custom.is_empty() {
        return Ok(None);
    }
    let mut out = Map::new();
    out.insert("ids".into(), json!(ids));
    out.insert("custom".into(), json!(custom));
    Ok(Some(Value::Object(out)))
}

impl<T: Transport> Client<T> {
    /// Check one custom tag before it is saved. `kind` is `public` (accounts only; a clear
    /// violation is a strike) or `private`. Returns the server's result:
    /// `{"ok":true,"check_id","tag"}`, `{"ok":true,"curated":id,"tag"}` or
    /// `{"ok":false,"code":"interest_tag_not_allowed","category","reason","strike",…}`.
    pub fn interest_check(&mut self, tag: &str, kind: &str) -> Result<Value> {
        ensure!(
            matches!(kind, "public" | "private"),
            "invalid_interest_kind"
        );
        let tag = normalize_tag(tag).context("invalid_interest_tag")?;
        self.post_json("/interests/check", json!({"tag":tag,"kind":kind}))
    }

    /// Replace the public interests: curated `ids` and `custom` = `[{"tag","check_id"}]` (a
    /// tag already on the public profile needs no `check_id`). Returns `{"interests"}`.
    pub fn public_interests_set(&mut self, ids: &Value, custom: &Value) -> Result<Value> {
        let ids = if ids.is_null() {
            json!([])
        } else {
            ids.clone()
        };
        let custom = if custom.is_null() {
            json!([])
        } else {
            custom.clone()
        };
        ensure!(ids.is_array() && custom.is_array(), "invalid_interests");
        self.call(
            "PUT",
            "/me/interests",
            Some(json!({"ids":ids,"custom":custom})),
            BTreeMap::new(),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tags_follow_the_rule() {
        assert_eq!(
            normalize_tag("  Sourdough   baking ").as_deref(),
            Some("Sourdough baking")
        );
        assert_eq!(normalize_tag("C#").as_deref(), Some("C#"));
        assert_eq!(normalize_tag("Cafe\u{301}").as_deref(), Some("Café"));
        assert_eq!(normalize_tag("Ελληνικά").as_deref(), Some("Ελληνικά"));
        for bad in ["a", "", "<b>", "100%", "🎸🎸", &"y".repeat(41)] {
            assert!(normalize_tag(bad).is_none(), "{bad}");
        }
        assert_eq!(fold("Crème  Brûlée"), "creme brulee");
    }

    #[test]
    fn sets_are_validated_and_empty_sets_dropped() {
        assert_eq!(
            normalize_set(&json!({"ids":["climbing"],"custom":[" Sourdough  baking "]})).unwrap(),
            Some(json!({"ids":["climbing"],"custom":["Sourdough baking"]}))
        );
        assert_eq!(normalize_set(&json!({"ids":[],"custom":[]})).unwrap(), None);
        assert_eq!(normalize_set(&json!({})).unwrap(), None);
        let err = |v: Value| normalize_set(&v).unwrap_err().to_string();
        assert_eq!(err(json!({"ids":["Climbing"]})), "invalid_interest");
        assert_eq!(err(json!({"ids":["a"]})), "invalid_interest");
        assert_eq!(err(json!({"ids":["chess","chess"]})), "invalid_interest");
        let many: Vec<String> = (0..31).map(|i| format!("id_{i}")).collect();
        assert_eq!(err(json!({ "ids": many })), "too_many_interests");
        assert_eq!(
            err(json!({"custom":["aa","bb","cc","dd","ee","ff"]})),
            "too_many_interests"
        );
        assert_eq!(
            err(json!({"custom":["Café","cafe"]})),
            "invalid_interest_tag"
        );
        assert_eq!(err(json!({"custom":["<x>"]})), "invalid_interest_tag");
        assert_eq!(err(json!({"other":[]})), "invalid_interests");
        assert_eq!(err(json!(["climbing"])), "invalid_interests");
    }
}
