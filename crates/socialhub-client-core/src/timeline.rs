//! Paged, decrypted timelines for every client: the feed, a post's replies, and posts with an
//! optional location label inside the encrypted payload.
//!
//! The steps are public on their own (`fetch_feed_page` → `open_posts`) so a client can show
//! network and decrypt time separately; `feed_page` composes them. One unreadable post (a
//! missing grant, a bad signature) never fails the page: it becomes an `"unreadable"` entry.
use crate::{text, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// The server's maximum page size for `/feed` and `/posts/{id}/replies`.
pub const MAX_PAGE: u32 = 100;

/// Validated post location: what the author chose to share, at that precision. City and
/// country store the place's centre, never the author's position. Coordinates are integer
/// micro-degrees because canonical JSON has no floats.
pub fn location(precision: &str, label: &str, lat_e6: i64, lon_e6: i64) -> Result<Value> {
    ensure!(
        matches!(precision, "city" | "country" | "exact"),
        "invalid_location_precision"
    );
    let label = label.trim();
    ensure!(
        !label.is_empty() && label.chars().count() <= 120,
        "invalid_location_label"
    );
    ensure!(
        (-90_000_000..=90_000_000).contains(&lat_e6)
            && (-180_000_000..=180_000_000).contains(&lon_e6),
        "invalid_coordinates"
    );
    Ok(json!({"precision":precision,"label":label,"lat_e6":lat_e6,"lon_e6":lon_e6}))
}

fn page_query(before: Option<i64>, limit: u32) -> Result<BTreeMap<String, String>> {
    ensure!((1..=MAX_PAGE).contains(&limit), "invalid_page");
    let mut q = BTreeMap::from([("limit".to_string(), limit.to_string())]);
    if let Some(b) = before {
        q.insert("before".into(), b.to_string());
    }
    Ok(q)
}

impl<T: Transport> Client<T> {
    /// One page of encrypted feed records, newest first: `{posts, next_cursor}`. Pass the
    /// previous `next_cursor` as `before`; `null` means there is nothing older.
    pub fn fetch_feed_page(&mut self, before: Option<i64>, limit: u32) -> Result<Value> {
        let q = page_query(before, limit)?;
        self.call("GET", "/feed", None, q)
    }

    /// One page of a post's replies (comments), newest first: `{replies|posts, next_cursor}`.
    pub fn fetch_replies_page(
        &mut self,
        post_id: &str,
        before: Option<i64>,
        limit: u32,
    ) -> Result<Value> {
        let q = page_query(before, limit)?;
        self.call("GET", &format!("/posts/{post_id}/replies"), None, q)
    }

    /// Verify and decrypt records. Audience grants for the whole page are fetched in batches
    /// first; each post then opens locally. Failures become `body_access: "unreadable"`.
    pub fn open_posts(&mut self, records: &Value) -> Result<Vec<Value>> {
        let list = records.as_array().context("invalid_record")?;
        if let Err(error) = self.prefetch_audiences(records) {
            // A broken grant must not hide the readable rest; affected posts report it below.
            let _ = error;
        }
        Ok(list.iter().map(|r| self.post_view(r)).collect())
    }

    /// Resolve a reference without loading the entire feed. The server checks its audience.
    pub fn post_get(&mut self, id: &str) -> Result<Value> {
        anyhow::ensure!(
            id.len() == 36
                && id
                    .bytes()
                    .all(|byte| byte.is_ascii_hexdigit() || byte == b'-'),
            "invalid_opaque_id"
        );
        let record = self.get(&format!("/posts/{id}"))?;
        let posts = self.open_posts(&json!([record]))?;
        Ok(json!({"posts": posts}))
    }

    /// A post shared into a chat, as this reader may see it now
    /// (docs/specs/chat-shared-items.md, [`crate::shared_items::post_state`]).
    pub fn shared_post(&mut self, id: &str) -> Result<Value> {
        let found = self.post_get(id);
        crate::shared_items::post_state(found)
    }

    /// One readable post in the shape every client renders:
    /// `{id, author, author_id, text, body_access, visibility, epoch_id, parent_id, root_id,
    ///   location|null, created_at}` (`notice` instead of `text` for restricted replies).
    pub fn post_view(&mut self, record: &Value) -> Value {
        match self.read_post(record) {
            Ok(mut view) => {
                let header = &record["header"];
                view["author_id"] = record["author"]["id"].clone();
                // The verified author's public signing key: their generated avatar
                // (docs/specs/generated-avatars.md).
                view["author_key"] = record["author"]["signing_public_key"].clone();
                view["visibility"] = header["visibility"].clone();
                view["audience_kind"] = record["audience_kind"].clone();
                view["space_id"] = record["space_id"].clone();
                view["space_photos"] = record["space_photos"].clone();
                view["epoch_id"] = header["epoch_id"].clone();
                view["parent_id"] = record["parent_id"].clone();
                view["root_id"] = record["root_id"].clone();
                view["text"] = view["body"]["text"].clone();
                if view["body"]["poll"].is_object() {
                    view["poll"] = view["body"]["poll"].clone();
                }
                view["media"] = view["body"]["media"].clone();
                // Own posts: the moderation state of a public post (published, held, ...).
                view["status"] = record["status"].clone();
                view["moderation"] = record["moderation"].clone();
                view["sequence"] = record["sequence"].clone();
                // Labels on public media (likely AI-generated), per media index.
                view["labels"] = record["labels"].clone();
                // Edited posts: the revision (0 = original) and when the edit was made.
                view["revision"] = json!(header["revision"].as_u64().unwrap_or(0));
                view["edited_at"] = record["edited_at"].clone();
                view["profile_pinned_at"] = record["profile_pinned_at"].clone();
                // Paid partnership: shown by the server for public posts, from the encrypted
                // body for met and close friends.
                view["paid_partnership"] = json!(
                    record["paid_partnership"] == true || view["body"]["paid_partnership"] == true
                );
                // The author's moderation state of the post: appeal and statement of reasons.
                if !record["appeal"].is_null() {
                    view["appeal"] = record["appeal"].clone();
                }
                // Own public posts: where they were cross-posted through Buffer (author only).
                if !record["crossposts"].is_null() {
                    view["crossposts"] = record["crossposts"].clone();
                }
                if !record["crosspost_links"].is_null() {
                    view["crosspost_links"] = record["crosspost_links"].clone();
                }
                // Own met or close-friends posts: whether share links are active.
                if !record["shared_by_link"].is_null() {
                    view["shared_by_link"] = record["shared_by_link"].clone();
                }
                if !header["kind"].is_null() {
                    // Events and projects: the whole body, the revision and RSVP state.
                    view["kind"] = header["kind"].clone();
                    view["revision"] = header["revision"].clone();
                    view["item"] = view["body"].clone();
                    view["rsvp"] = record["rsvp"].clone();
                    view["updated_at"] = record["updated_at"].clone();
                    if header["visibility"] == "private" && header["epoch_id"].is_null() {
                        view["audience_kind"] = json!("invited");
                    }
                    // A place only attendees see: the exact one for the host and accepted
                    // attendees (checked against the signed digest), else the area circle.
                    crate::items::merge_place(&mut view, record);
                }
                view["location"] = view["body"]
                    .get("location")
                    .filter(|l| {
                        location(
                            l["precision"].as_str().unwrap_or(""),
                            l["label"].as_str().unwrap_or(""),
                            l["lat_e6"].as_i64().unwrap_or(i64::MAX),
                            l["lon_e6"].as_i64().unwrap_or(i64::MAX),
                        )
                        .is_ok()
                    })
                    .cloned()
                    .unwrap_or(Value::Null);
                view
            }
            Err(error) => json!({
                "id": record["id"],
                "author": record["author"]["username"],
                "author_id": record["author"]["id"],
                "created_at": record["created_at"],
                // A close-friends post holding a decoy key is simply not for this reader.
                "body_access": if error.to_string().contains(crate::audience::NOT_IN_AUDIENCE) { "hidden" } else { "unreadable" },
                "error": error.to_string(),
            }),
        }
    }

    /// Like counts for readable posts: `{post_id: {count, liked}}` (batched, ≤100 ids).
    pub fn likes(&mut self, post_ids: &[&str]) -> Result<Value> {
        let mut out = serde_json::Map::new();
        for chunk in post_ids.chunks(MAX_PAGE as usize) {
            let r = self.query("/posts/likes", "ids", &chunk.join(","))?;
            if let Some(o) = r["likes"].as_object() {
                out.extend(o.clone());
            }
        }
        Ok(Value::Object(out))
    }

    pub fn like(&mut self, post_id: &str, like: bool) -> Result<Value> {
        let path = format!("/posts/{post_id}/like");
        if like {
            // The author's devices get "Anna liked your post" (docs/specs/push-notifications.md).
            // With the post's excerpt when this device can read it (best effort).
            let record = self.get(&format!("/posts/{post_id}")).ok();
            // Lockdown (docs/specs/lockdown.md LD-19): likes on public posts aren't anonymous.
            ensure!(
                !self.lockdown_cached() || record.as_ref().is_some_and(crate::lockdown::encrypted),
                "lockdown_public_like"
            );
            let excerpt = record.and_then(|record| self.post_excerpt(&record));
            let previews = self.like_previews(post_id, excerpt.as_deref())?;
            self.post_json(&path, json!({"previews": previews}))
        } else {
            self.call("DELETE", &path, None, BTreeMap::new())
        }
    }

    /// Add `likes`/`liked` to post views (posts the server reports no likes for keep 0).
    pub fn attach_likes(&mut self, posts: &mut [Value]) -> Result<()> {
        let ids: Vec<String> = posts
            .iter()
            .filter(|p| p["body_access"] == "available")
            .filter_map(|p| p["id"].as_str().map(str::to_owned))
            .collect();
        if ids.is_empty() {
            return Ok(());
        }
        let refs: Vec<&str> = ids.iter().map(String::as_str).collect();
        let likes = self.likes(&refs)?;
        for p in posts.iter_mut() {
            if let Some(l) = p["id"].as_str().and_then(|id| likes.get(id)) {
                p["likes"] = l["count"].clone();
                p["liked"] = l["liked"].clone();
            }
        }
        Ok(())
    }

    /// Fetch and open one feed page: `{posts:[post_view…], next_cursor}`.
    pub fn feed_page(&mut self, before: Option<i64>, limit: u32) -> Result<Value> {
        let page = self.fetch_feed_page(before, limit)?;
        let mut posts = self.open_posts(&page["posts"])?;
        self.attach_likes(&mut posts)?;
        Ok(json!({"posts":posts,"next_cursor":page["next_cursor"]}))
    }

    /// Fetch and open one page of replies: `{posts:[post_view…], next_cursor}`.
    pub fn replies_page(
        &mut self,
        post_id: &str,
        before: Option<i64>,
        limit: u32,
    ) -> Result<Value> {
        let page = self.fetch_replies_page(post_id, before, limit)?;
        let records = page
            .get("replies")
            .or_else(|| page.get("posts"))
            .cloned()
            .unwrap_or_else(|| json!([]));
        let mut posts = self.open_posts(&records)?;
        self.mark_met_author(&records, &mut posts);
        Ok(json!({"posts":posts,"next_cursor":page["next_cursor"]}))
    }

    /// `met_author` on each comment: whether its author has met the post's author, computed on
    /// this device. Links from people who have not are shown as plain text. A comment on a met
    /// or close-friends post comes from someone in the author's audience (connected); the post
    /// author is themself; on a public post this device knows it only for its own connections
    /// (the reader is the post author, or the comment is the reader's own), otherwise `false`.
    pub fn mark_met_author(&mut self, records: &Value, posts: &mut [Value]) {
        let me = self.account["id"].as_str().unwrap_or("").to_owned();
        let root = records
            .as_array()
            .and_then(|r| r.first())
            .and_then(|r| r["root_id"].as_str())
            .map(str::to_owned);
        let needs_root = records.as_array().is_some_and(|r| {
            r.iter()
                .any(|c| c["header"]["visibility"] == "public" && c["author"]["id"] != me.as_str())
        });
        let root_author = match (&root, needs_root) {
            (Some(id), true) => self
                .get(&format!("/posts/{id}"))
                .ok()
                .and_then(|r| r["author"]["id"].as_str().map(str::to_owned)),
            _ => None,
        };
        if root_author.is_some() && self.state["connections"]["rows"].is_null() {
            let _ = self.connections_synced();
        }
        let connected = |state: &Value, id: &str| !state["connections"]["rows"][id].is_null();
        for (record, view) in records
            .as_array()
            .into_iter()
            .flatten()
            .zip(posts.iter_mut())
        {
            let author = record["author"]["id"].as_str().unwrap_or("");
            let met = if record["header"]["visibility"] == "private" {
                true
            } else {
                match root_author.as_deref() {
                    Some(r) if r == author => true,
                    Some(r) if r == me => connected(&self.state, author),
                    Some(r) if author == me => connected(&self.state, r),
                    _ => false,
                }
            };
            view["met_author"] = json!(met);
        }
    }

    /// Publish a post or reply with an optional location (see [`location`]). Private
    /// audiences encrypt the text and the location together.
    pub fn post_with_location(
        &mut self,
        text_body: &str,
        audience: &str,
        parent: Option<&str>,
        place: Option<Value>,
    ) -> Result<Value> {
        let mut payload = json!({"text":text_body});
        if let Some(place) = place {
            let checked = location(
                text(&place["precision"])?,
                text(&place["label"])?,
                place["lat_e6"].as_i64().context("invalid_coordinates")?,
                place["lon_e6"].as_i64().context("invalid_coordinates")?,
            )?;
            payload["location"] = checked;
        }
        self.post_payload(payload, audience, parent)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn location_is_validated() {
        assert!(location("city", "Berlin", 52_520_000, 13_405_000).is_ok());
        assert!(location("street", "Berlin", 0, 0).is_err());
        assert!(location("city", "  ", 0, 0).is_err());
        assert!(location("exact", "x", 91_000_000, 0).is_err());
    }

    #[test]
    fn pages_are_bounded() {
        assert!(page_query(None, 0).is_err());
        assert!(page_query(None, 101).is_err());
        let q = page_query(Some(42), 50).unwrap();
        assert_eq!(q["before"], "42");
        assert_eq!(q["limit"], "50");
    }
}
