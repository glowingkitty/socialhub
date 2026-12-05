//! The About me story's private items (docs/specs/private-profile.md "About me story"): the
//! private profile's shared field `story`, end-to-end encrypted with the rest of it.
//!
//! An item is a prompt card (`prompt` id from the shared catalog plus an `answer`), a linked
//! `project` or a few `photos` (post ids). Private items also carry `after`: the id of the public
//! item they follow in the owner's single order (absent: at the start). Anchoring to public items
//! instead of numbering positions keeps the public list free of gaps that would tell strangers
//! how many private items exist. The same rules as the server's public items apply; they run on
//! input and again on every decrypted profile.
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::HashSet;
use std::sync::OnceLock;

/// Items in the whole story (public and private together).
pub const MAX_ITEMS: usize = 12;
/// Characters of one answer.
pub const ANSWER_CHARS: usize = 250;
/// Posts in one photo item.
pub const MAX_PHOTOS: usize = 6;

const PROMPTS_JSON: &str = include_str!("../../../frontend/src/lib/story-prompts.json");

/// The known prompt ids.
pub fn prompt_ids() -> &'static HashSet<String> {
    static P: OnceLock<HashSet<String>> = OnceLock::new();
    P.get_or_init(|| {
        let v: Value = serde_json::from_str(PROMPTS_JSON).expect("the story prompts are JSON");
        v["prompts"]
            .as_array()
            .expect("story prompts list")
            .iter()
            .map(|p| p["id"].as_str().expect("prompt id").to_owned())
            .collect()
    })
}

/// `[a-z0-9]{4,32}`.
pub fn valid_item_id(id: &str) -> bool {
    (4..=32).contains(&id.len())
        && id
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit())
}

/// A server id: a lowercase UUID (`8-4-4-4-12`).
fn valid_ref(id: &str) -> bool {
    id.len() == 36
        && id.bytes().enumerate().all(|(i, b)| match i {
            8 | 13 | 18 | 23 => b == b'-',
            _ => b.is_ascii_digit() || (b'a'..=b'f').contains(&b),
        })
}

/// Validate the private story list. `None` when it is empty (the field is dropped).
pub fn normalize(v: &Value) -> Result<Option<Value>> {
    let list = v.as_array().context("invalid_story")?;
    ensure!(list.len() <= MAX_ITEMS, "too_many_story_items");
    let mut ids = HashSet::new();
    let mut out = Vec::with_capacity(list.len());
    for item in list {
        let o = item.as_object().context("invalid_story")?;
        let id = o
            .get("id")
            .and_then(Value::as_str)
            .context("invalid_story")?;
        ensure!(valid_item_id(id) && ids.insert(id), "invalid_story");
        let after = match o.get("after") {
            None | Some(Value::Null) => Value::Null,
            Some(Value::String(a)) if valid_item_id(a) => json!(a),
            _ => bail!("invalid_story"),
        };
        let only = |allowed: &[&str]| {
            o.keys()
                .all(|k| k == "after" || allowed.contains(&k.as_str()))
        };
        let mut n = match o.get("kind").and_then(Value::as_str) {
            Some("prompt") => {
                ensure!(only(&["id", "kind", "prompt", "answer"]), "invalid_story");
                let prompt = o
                    .get("prompt")
                    .and_then(Value::as_str)
                    .context("invalid_story")?;
                ensure!(prompt_ids().contains(prompt), "unknown_story_prompt");
                let answer = o
                    .get("answer")
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .unwrap_or("");
                ensure!(
                    !answer.is_empty()
                        && answer.chars().count() <= ANSWER_CHARS
                        && !answer.chars().any(|c| c.is_control() && c != '\n'),
                    "invalid_story_answer"
                );
                json!({"id":id,"kind":"prompt","prompt":prompt,"answer":answer})
            }
            Some("project") => {
                ensure!(only(&["id", "kind", "project"]), "invalid_story");
                let project = o
                    .get("project")
                    .and_then(Value::as_str)
                    .context("invalid_story")?;
                ensure!(valid_ref(project), "invalid_story");
                json!({"id":id,"kind":"project","project":project})
            }
            Some("photos") => {
                ensure!(only(&["id", "kind", "posts"]), "invalid_story");
                let posts = o
                    .get("posts")
                    .and_then(Value::as_array)
                    .context("invalid_story")?;
                ensure!(
                    !posts.is_empty() && posts.len() <= MAX_PHOTOS,
                    "invalid_story"
                );
                let mut seen = HashSet::new();
                for p in posts {
                    let p = p.as_str().context("invalid_story")?;
                    ensure!(valid_ref(p) && seen.insert(p), "invalid_story");
                }
                json!({"id":id,"kind":"photos","posts":posts})
            }
            _ => bail!("invalid_story"),
        };
        if !after.is_null() {
            n["after"] = after;
        }
        out.push(n);
    }
    Ok((!out.is_empty()).then_some(Value::Array(out)))
}

#[cfg(test)]
mod tests {
    use super::*;

    const ID: &str = "0b7c5a1e-3f0e-4c35-9a53-6d1d7bd0f1aa";

    #[test]
    fn private_items_are_validated_and_keep_their_anchor() {
        let n = normalize(&json!([
            {"id":"a1b2","kind":"prompt","prompt":"happiest_when","answer":" Cycling at dawn ","after":null},
            {"id":"c3d4","kind":"photos","posts":[ID],"after":"zz99"},
            {"id":"e5f6","kind":"project","project":ID}
        ]))
        .unwrap()
        .unwrap();
        assert_eq!(n[0]["answer"], "Cycling at dawn");
        assert!(n[0].get("after").is_none());
        assert_eq!(n[1]["after"], "zz99");
        assert_eq!(normalize(&json!([])).unwrap(), None);
        let error = |v: Value| normalize(&v).unwrap_err().to_string();
        assert_eq!(
            error(json!([{"id":"a1b2","kind":"prompt","prompt":"nope","answer":"x"}])),
            "unknown_story_prompt"
        );
        assert_eq!(
            error(
                json!([{"id":"a1b2","kind":"prompt","prompt":"proud_of","answer":"x".repeat(251)}])
            ),
            "invalid_story_answer"
        );
        assert_eq!(
            error(json!([{"id":"a1b2","kind":"photos","posts":[]}])),
            "invalid_story"
        );
        assert_eq!(
            error(json!([{"id":"a1b2","kind":"project","project":"P1"}])),
            "invalid_story"
        );
        assert_eq!(
            error(json!([{"id":"a1b2","kind":"project","project":ID,"after":"BAD!"}])),
            "invalid_story"
        );
        assert_eq!(
            error(json!([{"id":"a1b2","kind":"project","project":ID,"note":"x"}])),
            "invalid_story"
        );
        let many: Vec<Value> = (0..13)
            .map(|i| json!({"id":format!("item{i}"),"kind":"project","project":ID}))
            .collect();
        assert_eq!(error(json!(many)), "too_many_story_items");
        assert_eq!(error(json!({"id":"a1b2"})), "invalid_story");
    }
}
