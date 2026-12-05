//! The public items of the About me story (docs/specs/private-profile.md "About me story").
//!
//! A story is one ordered list of up to twelve items: prompt cards (a curated starting phrase
//! plus the owner's answer), a linked project, or a few highlighted photo posts. Each item is
//! either for everyone (stored here, in `accounts.public_profile.story`, in order) or for people
//! the owner has met (stored in the end-to-end encrypted private profile, which the server never
//! reads). This module validates the public list:
//! - kinds `prompt` | `project` | `photos`, known prompt ids from the shared catalog, answers of
//!   1–250 characters, at most twelve items, at most six posts per photo item, item ids
//!   `[a-z0-9]{4,32}` and unique, project and post ids opaque ids;
//! - a public item may only point at the owner's own public project or public posts, so a public
//!   profile never names something private (viewers still resolve every id through the normal
//!   access path, and a post that later turns private simply stops showing);
//! - every new or changed answer goes through the same guideline check as the public "about me"
//!   text (with the prompt as context) and the list is only saved when all of them pass.
use crate::{
    error::{ApiError, Result},
    security::opaque_id,
    state::AppState,
};
use serde_json::{json, Value};
use std::collections::{HashMap, HashSet};
use std::sync::OnceLock;

/// Items in the whole story (public and private together; the public list alone is capped too).
pub const MAX_ITEMS: usize = 12;
/// Characters of one answer.
pub const ANSWER_CHARS: usize = 250;
/// Posts in one photo item.
pub const MAX_PHOTOS: usize = 6;

/// The shared prompt catalog, the same file every client uses.
const PROMPTS_JSON: &str = include_str!("../../../frontend/src/lib/story-prompts.json");

/// Prompt id → its text (for the guideline check's context).
pub fn prompts() -> &'static HashMap<String, String> {
    static P: OnceLock<HashMap<String, String>> = OnceLock::new();
    P.get_or_init(|| {
        let v: Value = serde_json::from_str(PROMPTS_JSON).expect("the story prompts are JSON");
        v["prompts"]
            .as_array()
            .expect("story prompts list")
            .iter()
            .map(|p| {
                (
                    p["id"].as_str().expect("prompt id").to_owned(),
                    p["text"].as_str().expect("prompt text").to_owned(),
                )
            })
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

fn keys_only(o: &serde_json::Map<String, Value>, allowed: &[&str]) -> bool {
    o.keys().all(|k| allowed.contains(&k.as_str()))
}

/// Validate and normalize the public story (answers trimmed). Errors: `invalid_story`,
/// `too_many_story_items`, `unknown_story_prompt`, `invalid_story_answer`.
pub fn normalize(list: Vec<Value>) -> Result<Vec<Value>> {
    let bad = || ApiError::invalid("invalid_story");
    if list.len() > MAX_ITEMS {
        return Err(ApiError::invalid("too_many_story_items"));
    }
    let mut ids = HashSet::new();
    let mut out = Vec::with_capacity(list.len());
    for item in list {
        let o = item.as_object().ok_or_else(bad)?;
        let id = o.get("id").and_then(Value::as_str).ok_or_else(bad)?;
        if !valid_item_id(id) || !ids.insert(id.to_owned()) {
            return Err(bad());
        }
        let normalized = match o.get("kind").and_then(Value::as_str) {
            Some("prompt") => {
                if !keys_only(o, &["id", "kind", "prompt", "answer"]) {
                    return Err(bad());
                }
                let prompt = o.get("prompt").and_then(Value::as_str).ok_or_else(bad)?;
                if !prompts().contains_key(prompt) {
                    return Err(ApiError::invalid("unknown_story_prompt"));
                }
                let answer = o
                    .get("answer")
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .unwrap_or("");
                if answer.is_empty()
                    || answer.chars().count() > ANSWER_CHARS
                    || answer.chars().any(|c| c.is_control() && c != '\n')
                {
                    return Err(ApiError::invalid("invalid_story_answer"));
                }
                json!({"id": id, "kind": "prompt", "prompt": prompt, "answer": answer})
            }
            Some("project") => {
                if !keys_only(o, &["id", "kind", "project"]) {
                    return Err(bad());
                }
                let project = o.get("project").and_then(Value::as_str).ok_or_else(bad)?;
                opaque_id(project).map_err(|_| bad())?;
                json!({"id": id, "kind": "project", "project": project})
            }
            Some("photos") => {
                if !keys_only(o, &["id", "kind", "posts"]) {
                    return Err(bad());
                }
                let posts = o.get("posts").and_then(Value::as_array).ok_or_else(bad)?;
                if posts.is_empty() || posts.len() > MAX_PHOTOS {
                    return Err(bad());
                }
                let mut seen = HashSet::new();
                for p in posts {
                    let p = p.as_str().ok_or_else(bad)?;
                    opaque_id(p).map_err(|_| bad())?;
                    if !seen.insert(p) {
                        return Err(bad());
                    }
                }
                json!({"id": id, "kind": "photos", "posts": posts})
            }
            _ => return Err(bad()),
        };
        out.push(normalized);
    }
    Ok(out)
}

/// The checks that need the database and the guideline checker: linked projects and photos are
/// the owner's own public ones, and new or changed answers pass the guideline check.
/// `current` is the stored public story (answers already checked are not checked again).
pub async fn check(s: &AppState, owner_id: &str, items: &[Value], current: &Value) -> Result<()> {
    let mut wanted: Vec<(&str, Vec<String>)> = vec![];
    for item in items {
        match item["kind"].as_str() {
            Some("project") => wanted.push((
                "project",
                vec![item["project"].as_str().unwrap_or("").to_owned()],
            )),
            Some("photos") => wanted.push((
                "post",
                item["posts"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(|p| p.as_str().map(str::to_owned))
                    .collect(),
            )),
            _ => {}
        }
    }
    for (kind, ids) in wanted {
        let found: i64 = sqlx::query_scalar(
            "SELECT count(*) FROM posts WHERE author_id=$1 AND parent_id IS NULL
               AND visibility='public' AND kind=$2 AND id = ANY($3)",
        )
        .bind(owner_id)
        .bind(kind)
        .bind(&ids)
        .fetch_one(&s.pool)
        .await?;
        if found != ids.len() as i64 {
            return Err(ApiError::invalid("story_item_not_public"));
        }
    }
    let checked: HashSet<(&str, &str)> = current
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|i| Some((i["prompt"].as_str()?, i["answer"].as_str()?)))
        .collect();
    for item in items {
        let (Some(prompt), Some(answer)) = (item["prompt"].as_str(), item["answer"].as_str())
        else {
            continue;
        };
        if checked.contains(&(prompt, answer)) {
            continue;
        }
        let text = format!("{} {answer}", prompts()[prompt]);
        crate::directory::check_about(s, &text).await?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    const ID: &str = "0b7c5a1e-3f0e-4c35-9a53-6d1d7bd0f1aa";

    #[test]
    fn the_catalog_has_unique_ids_and_texts() {
        let p = prompts();
        assert!(p.len() >= 30);
        assert!(p.contains_key("happiest_when"));
        assert!(p.keys().all(|id| crate::interests::valid_id(id)));
    }

    #[test]
    fn public_items_are_validated_and_normalized() {
        let ok = normalize(vec![
            json!({"id":"a1b2","kind":"prompt","prompt":"ask_me_about","answer":"  Bikes \n"}),
            json!({"id":"c3d4","kind":"project","project":ID}),
            json!({"id":"e5f6","kind":"photos","posts":[ID]}),
        ])
        .unwrap();
        assert_eq!(ok[0]["answer"], "Bikes");
        let error = |items: Vec<Value>| normalize(items).unwrap_err().detail;
        let prompt = |id: &str, prompt: &str, answer: &str| json!({"id":id,"kind":"prompt","prompt":prompt,"answer":answer});
        assert_eq!(
            error(vec![prompt("a1b2", "nope", "x")]),
            "unknown_story_prompt"
        );
        assert_eq!(
            error(vec![prompt("a1b2", "ask_me_about", "  ")]),
            "invalid_story_answer"
        );
        assert_eq!(
            error(vec![prompt("a1b2", "ask_me_about", &"x".repeat(251))]),
            "invalid_story_answer"
        );
        assert_eq!(
            error(vec![
                prompt("a1b2", "ask_me_about", "x"),
                prompt("a1b2", "proud_of", "y")
            ]),
            "invalid_story"
        );
        assert_eq!(
            error(vec![prompt("A1B2", "ask_me_about", "x")]),
            "invalid_story"
        );
        assert_eq!(
            error(
                (0..13)
                    .map(|i| prompt(&format!("item{i}"), "ask_me_about", "x"))
                    .collect()
            ),
            "too_many_story_items"
        );
        assert_eq!(
            error(vec![json!({"id":"a1b2","kind":"photos","posts":[ID, ID]})]),
            "invalid_story"
        );
        assert_eq!(
            error(vec![
                json!({"id":"a1b2","kind":"photos","posts":vec![ID; 7]})
            ]),
            "invalid_story"
        );
        assert_eq!(
            error(vec![json!({"id":"a1b2","kind":"project","project":"p1"})]),
            "invalid_story"
        );
        // A private-only field (`after`) or an unknown kind is refused here.
        assert_eq!(
            error(vec![
                json!({"id":"a1b2","kind":"project","project":ID,"after":null})
            ]),
            "invalid_story"
        );
        assert_eq!(
            error(vec![json!({"id":"a1b2","kind":"video"})]),
            "invalid_story"
        );
    }
}
