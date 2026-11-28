//! Post management beyond publishing: one person's posts (profile page), deletion, reports
//! and the content key a report discloses (docs/specs/posting.md).
use crate::{crypto, purpose, text, timeline::MAX_PAGE, uid, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// What a reporter can report.
pub const REPORT_KINDS: [&str; 3] = ["post", "profile", "message"];

impl<T: Transport> Client<T> {
    /// The content key of a private post (opened with the author's audience key).
    pub fn post_key(&mut self, record: &Value) -> Result<Value> {
        let header = &record["header"];
        ensure!(header["visibility"] == "private", "public_post_has_no_key");
        if header["epoch_id"].is_null() {
            // A private event for invited connections (items.rs).
            return self.invited_key(record);
        }
        let mut context = header.clone();
        let o = context.as_object_mut().context("invalid_record")?;
        o.remove("payload_digest");
        o.remove("key_digest");
        let epoch_key =
            self.audience_key(text(&header["epoch_id"])?, text(&header["author_id"])?)?;
        Ok(crypto(
            json!({"key":epoch_key,"envelope":record["wrapped_key"],"context":purpose("post-key",context)}),
            "open",
        )?["plaintext"]
            .clone())
    }

    /// One page of a person's posts as this account may see them (own posts include their
    /// moderation state): `{posts:[post_view…], next_cursor}`.
    pub fn author_page(
        &mut self,
        author_id: &str,
        before: Option<i64>,
        limit: u32,
    ) -> Result<Value> {
        ensure!((1..=MAX_PAGE).contains(&limit), "invalid_page");
        let mut q = BTreeMap::from([("limit".to_string(), limit.to_string())]);
        if let Some(b) = before {
            q.insert("before".into(), b.to_string());
        }
        let page = self.call("GET", &format!("/people/{author_id}/posts"), None, q)?;
        let mut posts = self.open_posts(&page["posts"])?;
        self.attach_likes(&mut posts)?;
        Ok(json!({"posts":posts,"next_cursor":page["next_cursor"]}))
    }

    /// Delete one's own post (body, key wrapper and media references at once).
    pub fn delete_post(&mut self, post_id: &str) -> Result<Value> {
        self.call(
            "DELETE",
            &format!("/posts/{post_id}"),
            None,
            BTreeMap::new(),
        )
    }

    /// Report a post: for a met or close-friends post this discloses that one post's content
    /// key (never an audience key) so the server can verify and check exactly that content.
    /// The post is hidden for the reporter at once.
    pub fn report_post(&mut self, post_id: &str, reason: &str, note: &str) -> Result<Value> {
        let record = self.get(&format!("/posts/{post_id}"))?;
        let mut evidence = json!({});
        if record["header"]["visibility"] == "private" {
            evidence["post_key"] = self.post_key(&record)?;
        }
        self.report("post", post_id, reason, note, evidence)
    }

    /// Report a profile or a chat message with the plaintext the reporter sees (unverified).
    pub fn report(
        &mut self,
        target_kind: &str,
        target_id: &str,
        reason: &str,
        note: &str,
        evidence: Value,
    ) -> Result<Value> {
        ensure!(REPORT_KINDS.contains(&target_kind), "invalid_report");
        self.post_json(
            "/reports",
            json!({"id":uid(),"target_kind":target_kind,"target_id":target_id,"reason":reason,"note":note,"evidence":evidence}),
        )
    }
}
