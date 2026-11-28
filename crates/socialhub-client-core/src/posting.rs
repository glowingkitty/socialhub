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

    /// Change who can see one's own post: `public`, `met` or `close`, in any direction. The post
    /// keeps its id (replies and likes stay); its body is signed again for the new audience:
    /// sealed with a fresh content key for met or close friends, in the clear (and checked by
    /// the server first) for public. A formerly public post's media get fresh keys, since the
    /// server knew the old ones. `{id, status, visibility, moderation?}`.
    pub fn change_post_audience(&mut self, post_id: &str, audience: &str) -> Result<Value> {
        ensure!(
            matches!(audience, "public" | "met" | "close"),
            "invalid_audience"
        );
        let record = self.own_root_post(post_id)?;
        let rekey = record["header"]["visibility"] == "public" && audience != "public";
        self.reseal_post(&record, audience, rekey)
    }

    /// Stop sharing a post by link: the server forgets its links, then the post is sealed
    /// again for the same audience with a new content key and freshly keyed media, so a key
    /// from an old link opens nothing. Current audience members read it with the new key as
    /// before. Public posts have no key; their link is the post's address.
    pub fn stop_sharing_post(&mut self, post_id: &str) -> Result<Value> {
        let record = self.own_root_post(post_id)?;
        self.call(
            "DELETE",
            &format!("/posts/{post_id}/share-link"),
            None,
            BTreeMap::new(),
        )?;
        if record["header"]["visibility"] != "private" {
            return Ok(json!({"id":post_id,"shared":false}));
        }
        let epoch = text(&record["header"]["epoch_id"])?.to_owned();
        let audience = self
            .own_audience_kinds()?
            .remove(&epoch)
            .context("audience_unknown")?;
        let mut r = self.reseal_post(&record, &audience, true)?;
        r["shared"] = json!(false);
        Ok(r)
    }

    /// A share link for a post. Public posts: `{url_path:"/p/<id>"}` (anyone may share them).
    /// Met or close-friends posts, author only: the server issues a link token and the post's
    /// content key goes into the link's fragment, which never reaches a server:
    /// `{url_path:"/s/<token>", key}`; the app shows `<origin>/s/<token>#k=<key>`.
    pub fn post_share_link(&mut self, post_id: &str) -> Result<Value> {
        let record = self.get(&format!("/posts/{post_id}"))?;
        if record["header"]["visibility"] == "public" {
            return Ok(json!({"url_path":format!("/p/{post_id}")}));
        }
        ensure!(
            record["header"]["author_id"] == self.account["id"],
            "only_the_author_can_share"
        );
        let key = self.post_key(&record)?;
        let link = self.post_json(&format!("/posts/{post_id}/share-link"), json!({}))?;
        let token = text(&link["token"])?;
        valid_token(token)?;
        Ok(json!({"url_path":format!("/s/{token}"),"key":key}))
    }

    /// Open a post shared by link (no account needed): the server returns the ciphertext and
    /// the author's public signing key; the content key from the link's fragment opens it
    /// here. `{id, author, body, created_at, shared_by_link: true}`; the audience is not part
    /// of the view.
    pub fn open_shared_post(&mut self, token: &str, key: &Value) -> Result<Value> {
        valid_token(token)?;
        let r = self.get(&format!("/shared/{token}"))?;
        let record = &r["post"];
        let header = &record["header"];
        crypto(
            json!({"public_key":r["author"]["signing_public_key"],"message":header,"signature":record["signature"]}),
            "verify",
        )?;
        ensure!(
            header["payload_digest"] == crate::digest(&record["payload"])?
                && header["post_id"] == record["id"],
            "payload_binding_failed"
        );
        let body = if header["visibility"] == "public" {
            record["payload"].clone()
        } else {
            let mut context = header.clone();
            let o = context.as_object_mut().context("invalid_record")?;
            o.remove("payload_digest");
            o.remove("key_digest");
            let opened = crypto(
                json!({"key":key,"envelope":record["payload"],"context":purpose("post-body",context)}),
                "open",
            )
            .context("share_link_expired")?;
            crate::decode_json(&opened["plaintext"])?
        };
        Ok(
            json!({"id":record["id"],"author":r["author"]["username"],"author_id":header["author_id"],"body":body,"created_at":record["created_at"],"labels":record["labels"],"body_access":"available","shared_by_link":true}),
        )
    }

    /// A media file of a post opened by link (decrypted with the manifest from its body).
    pub fn shared_post_media(
        &mut self,
        token: &str,
        manifest: &Value,
        sink: &mut dyn FnMut(&[u8]) -> Result<()>,
    ) -> Result<u64> {
        valid_token(token)?;
        self.download_media_at(
            manifest,
            sink,
            &mut crate::media::NoCache,
            &format!("/shared/{token}/media"),
        )
    }

    fn own_root_post(&mut self, post_id: &str) -> Result<Value> {
        let record = self.get(&format!("/posts/{post_id}"))?;
        ensure!(
            record["header"]["author_id"] == self.account["id"],
            "not_your_post"
        );
        ensure!(record["parent_id"].is_null(), "reply_audience_fixed");
        ensure!(
            record["kind"].is_null() || record["kind"] == "post",
            "not_a_post"
        );
        Ok(record)
    }

    /// Sign a new version of an existing post for `audience` (same id and body; media keyed
    /// anew when `rekey`) and replace it on the server (`PUT /posts/{id}/audience`).
    fn reseal_post(&mut self, record: &Value, audience: &str, rekey: bool) -> Result<Value> {
        let id = text(&record["id"])?.to_owned();
        let mut body = self.read_post(record)?["body"].clone();
        let mut fresh: Vec<Value> = vec![];
        if rekey {
            let items: Vec<Value> = body["media"].as_array().cloned().unwrap_or_default();
            let mut out = vec![];
            for m in &items {
                match self.rekey_media(m) {
                    Ok(n) => {
                        fresh.push(n.clone());
                        out.push(n);
                    }
                    Err(e) => {
                        for n in &fresh {
                            let _ = self.discard_media(n);
                        }
                        return Err(e);
                    }
                }
            }
            if !items.is_empty() {
                body["media"] = json!(out);
            }
        }
        let result = self.replace_post(&id, &body, audience);
        if result.is_err() {
            for n in &fresh {
                let _ = self.discard_media(n);
            }
        }
        result
    }

    fn replace_post(&mut self, id: &str, body: &Value, audience: &str) -> Result<Value> {
        let epoch = self.current_epoch(audience)?;
        let mut request = self.signed_post(id, None, &json!(id), body, epoch.as_ref())?;
        let refs: Vec<String> = body["media"]
            .as_array()
            .into_iter()
            .flatten()
            .flat_map(crate::media::object_ids)
            .collect();
        if !refs.is_empty() {
            request["media_refs"] = json!(refs);
        }
        self.call(
            "PUT",
            &format!("/posts/{id}/audience"),
            Some(request),
            BTreeMap::new(),
        )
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

/// Share-link tokens are random URL-safe strings issued by the server.
fn valid_token(token: &str) -> Result<()> {
    ensure!(
        (16..=64).contains(&token.len())
            && token
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_'),
        "invalid_share_link"
    );
    Ok(())
}
