//! Post management beyond publishing: one person's posts (profile page), deletion, reports
//! and the content key a report discloses (docs/specs/posting.md).
use crate::{crypto, purpose, text, timeline::MAX_PAGE, uid, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// What a reporter can report.
pub const REPORT_KINDS: [&str; 4] = ["post", "profile", "message", "message_request"];
/// What a reporter picks for a post or comment (the DSA reason; ads and spam are `spam`). The
/// last five are priority reasons: a person reviews them first.
pub const REPORT_CATEGORIES: [&str; 11] = [
    "harassment",
    "hate",
    "violence",
    "sexual",
    "spam",
    "other",
    "sextortion",
    "intimate_image",
    "fake_image",
    "impersonation",
    "child_safety",
];
/// What a removal request (DSA Art. 16 notice, open to anyone) can be about.
pub const NOTICE_REASONS: [&str; 6] = [
    "sextortion",
    "intimate_image",
    "fake_image",
    "impersonation",
    "child_safety",
    "illegal_content",
];

fn open_shared_body(record: &Value, author_key: &Value, key: &Value) -> Result<Value> {
    let header = &record["header"];
    crypto(
        json!({"public_key":author_key,"message":header,"signature":record["signature"]}),
        "verify",
    )?;
    ensure!(
        header["payload_digest"] == crate::digest(&record["payload"])?
            && header["post_id"] == record["id"],
        "payload_binding_failed"
    );
    if header["visibility"] == "public" {
        Ok(record["payload"].clone())
    } else {
        let mut context = header.clone();
        let o = context.as_object_mut().context("invalid_record")?;
        o.remove("payload_digest");
        o.remove("key_digest");
        crate::check_key_commitment(header, key).context("share_link_expired")?;
        let opened = crypto(
            json!({"key":key,"envelope":record["payload"],"context":purpose("post-body",context)}),
            "open",
        )
        .context("share_link_expired")?;
        crate::decode_json(&opened["plaintext"])
    }
}

impl<T: Transport> Client<T> {
    pub fn post_poll(&mut self, post_id: &str) -> Result<Value> {
        self.get(&format!("/posts/{post_id}/poll"))
    }

    pub fn vote_in_post_poll(&mut self, post_id: &str, answers: &[i32]) -> Result<Value> {
        self.call(
            "PUT",
            &format!("/posts/{post_id}/poll"),
            Some(json!({"answers": answers})),
            BTreeMap::new(),
        )
    }

    /// The content key of a private post (opened with the author's audience key).
    pub fn post_key(&mut self, record: &Value) -> Result<Value> {
        let header = &record["header"];
        ensure!(header["visibility"] == "private", "public_post_has_no_key");
        if header["epoch_id"].is_null() {
            // A private event for invited connections (items.rs).
            let key = self.invited_key(record)?;
            crate::check_key_commitment(header, &key)?;
            return Ok(key);
        }
        let mut context = header.clone();
        let o = context.as_object_mut().context("invalid_record")?;
        o.remove("payload_digest");
        o.remove("key_digest");
        // A comment on a met or close-friends post is sealed for that post's audience, whose
        // owner the server names (the grant it opens is signed by that owner, so a wrong name
        // only fails to open).
        let owner = match record["audience_owner"].as_str() {
            Some(o) => o.to_owned(),
            None => text(&header["author_id"])?.to_owned(),
        };
        let epoch_key = self.audience_key(text(&header["epoch_id"])?, &owner)?;
        let key = crypto(
            json!({"key":epoch_key,"envelope":record["wrapped_key"],"context":purpose("post-key",context)}),
            "open",
        )?["plaintext"]
            .clone();
        crate::check_key_commitment(header, &key)?;
        Ok(key)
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
        let mut pins = if page["pinned_posts"].is_array() {
            self.open_posts(&page["pinned_posts"])?
        } else {
            Vec::new()
        };
        self.attach_likes(&mut pins)?;
        Ok(json!({"posts":posts,"pinned_posts":pins,"next_cursor":page["next_cursor"]}))
    }

    pub fn set_profile_pin(&mut self, post_id: &str, pinned: bool) -> Result<Value> {
        self.call(
            "PUT",
            &format!("/posts/{post_id}/profile-pin"),
            Some(json!({"pinned":pinned})),
            BTreeMap::new(),
        )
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

    /// Report a post or comment with a category (harassment, hate, violence, sexual, spam,
    /// other) and get the answer at once: `{id, result: removed|allowed|review|unavailable,
    /// category, reason, message, hidden, stored, human_review}`. `hide` keeps it out of this
    /// account's feed whatever the answer. A met or close-friends post discloses only its own
    /// content key.
    pub fn report_post_as(
        &mut self,
        post_id: &str,
        category: &str,
        note: &str,
        hide: bool,
    ) -> Result<Value> {
        ensure!(REPORT_CATEGORIES.contains(&category), "invalid_report");
        let record = self.get(&format!("/posts/{post_id}"))?;
        let mut evidence = json!({});
        if record["header"]["visibility"] == "private" {
            evidence["post_key"] = self.post_key(&record)?;
        }
        self.post_json(
            "/reports",
            json!({"id":uid(),"target_kind":"post","target_id":post_id,"category":category,"note":note,"evidence":evidence,"hide":hide,"post_revision":record["header"]["revision"].as_i64().unwrap_or(0)}),
        )
    }

    /// The caller's report of the current post revision, if any. No content key is disclosed.
    pub fn post_report_receipt(&mut self, post_id: &str) -> Result<Value> {
        self.get(&format!("/posts/{post_id}/report"))
    }

    pub fn hide_post(&mut self, post_id: &str) -> Result<Value> {
        self.call(
            "PUT",
            &format!("/posts/{post_id}/hide"),
            None,
            BTreeMap::new(),
        )
    }

    /// A removal request (DSA Art. 16 notice) from anyone, signed in or not: what it is about
    /// (a link or a description), a reason (`NOTICE_REASONS`), an explanation, a contact email
    /// (used only to answer) and the statement of good faith. `{id, status: "received",
    /// message}`; the sender also gets the confirmation by email.
    pub fn removal_request(
        &mut self,
        about: &str,
        reason: &str,
        explanation: &str,
        email: &str,
        good_faith: bool,
    ) -> Result<Value> {
        ensure!(NOTICE_REASONS.contains(&reason), "invalid_notice");
        ensure!(
            !about.trim().is_empty() && !explanation.trim().is_empty(),
            "invalid_notice"
        );
        ensure!(email.contains('@'), "invalid_email");
        ensure!(good_faith, "good_faith_required");
        self.post_json(
            "/notices",
            json!({"about":about.trim(),"reason":reason,"explanation":explanation.trim(),"email":email.trim(),"good_faith":good_faith}),
        )
    }

    /// The reporter disagrees with a report's answer: a person reviews it (DSA complaint).
    pub fn report_human_review(&mut self, report_id: &str, note: &str) -> Result<Value> {
        self.post_json(
            &format!("/reports/{report_id}/human-review"),
            json!({"note":note}),
        )
    }

    /// The author appeals a strike or removal of a post or comment: `{id, status, strike_id}`.
    pub fn appeal_post(&mut self, post_id: &str, note: &str) -> Result<Value> {
        self.post_json(&format!("/posts/{post_id}/appeal"), json!({"note":note}))
    }

    /// The post's author deletes any comment under it (or a commenter their own).
    pub fn delete_comment(&mut self, post_id: &str, comment_id: &str) -> Result<Value> {
        self.call(
            "DELETE",
            &format!("/posts/{post_id}/comments/{comment_id}"),
            None,
            BTreeMap::new(),
        )
    }

    /// A comment inherits its post's audience: public on a public post (checked by the server
    /// before it appears), sealed for the post's own audience version on a met or
    /// close-friends post (its key wrapped with that audience key, so exactly the post's
    /// readers can read it). Text only.
    pub(crate) fn comment(&mut self, payload: Value, parent: &str) -> Result<Value> {
        ensure!(
            payload.as_object().is_some_and(|o| o.len() == 1),
            "comments_are_text_only"
        );
        let text_len = payload["text"].as_str().map_or(0, |t| t.chars().count());
        ensure!(
            text_len > 0 && text_len <= crate::MAX_POST_TEXT,
            "invalid_comment"
        );
        let parent_record = self.get(&format!("/posts/{parent}"))?;
        ensure!(
            parent_record["body_access"] == "available",
            "parent_unreadable"
        );
        let root_id = text(&parent_record["root_id"])?.to_owned();
        let root = if root_id == parent {
            parent_record
        } else {
            self.get(&format!("/posts/{root_id}"))?
        };
        let seal = if root["header"]["visibility"] == "private" {
            let epoch_id = root["header"]["epoch_id"].clone();
            ensure!(epoch_id.is_string(), "comment_not_allowed");
            let owner = text(&root["author"]["id"])?.to_owned();
            let epoch_key = self.audience_key(text(&epoch_id)?, &owner)?;
            Some(crate::Seal {
                epoch_id,
                epoch_key,
                content_key: None,
            })
        } else {
            None
        };
        // The root post's author gets the comment's text and the post's excerpt sealed to each
        // of their devices.
        let excerpt = self.post_excerpt(&root);
        let id = uid();
        let mut request = self.seal_post(&id, Some(parent), &json!(root_id), &payload, seal, 0)?;
        request["previews"] = self.sealed_previews(
            "post",
            &root_id,
            None,
            payload["text"].as_str(),
            excerpt.as_deref(),
        );
        self.post_json("/posts", request)
    }

    /// Read previous published versions with the same signature and encryption checks as a post.
    pub fn post_edit_history(&mut self, post_id: &str) -> Result<Value> {
        let response = self.get(&format!("/posts/{post_id}/edit-history"))?;
        let records = response["versions"]
            .as_array()
            .context("invalid_post_edit_history")?;
        let mut versions = Vec::with_capacity(records.len());
        for record in records {
            let header = &record["header"];
            ensure!(
                header["post_id"] == post_id
                    && Some(header["revision"].as_u64().unwrap_or(0))
                        == record["revision"].as_u64(),
                "invalid_post_edit_history"
            );
            let opened = match self.read_post(record) {
                Ok(opened) => opened,
                Err(error) if error.to_string().contains(crate::audience::NOT_IN_AUDIENCE) => {
                    continue
                }
                Err(error) => return Err(error),
            };
            versions.push(json!({
                "revision": record["revision"],
                "created_at": record["created_at"],
                "text": opened["body"]["text"],
                "place": opened["body"]["location"]["label"],
            }));
        }
        Ok(json!({"versions":versions}))
    }

    /// Edit one's own post or comment. `changes`: `{text?, location?, paid_partnership?}`
    /// (`location: null` removes it; comments take `text` only). Media stay. The edit is a new
    /// signed revision with the same audience (and, for met and close friends, the same
    /// content key, so share links keep working). A public edit is checked before it shows:
    /// `{id, status, applied, revision, moderation?}`; `applied: false` means the previous
    /// version stays (blocked, with a strike, or held for review).
    pub fn edit_post(&mut self, post_id: &str, changes: &Value) -> Result<Value> {
        self.edit_post_revision(post_id, changes, None)
    }

    fn edit_post_revision(
        &mut self,
        post_id: &str,
        changes: &Value,
        schedule_at: Option<&str>,
    ) -> Result<Value> {
        let o = changes.as_object().context("invalid_edit")?;
        ensure!(
            !o.is_empty()
                && o.keys()
                    .all(|k| ["text", "location", "paid_partnership"].contains(&k.as_str())),
            "invalid_edit"
        );
        let record = self.get(&format!("/posts/{post_id}"))?;
        let header = record["header"].clone();
        ensure!(header["author_id"] == self.account["id"], "not_your_post");
        ensure!(
            record["kind"].is_null() || record["kind"] == "post",
            "not_a_post"
        );
        let comment = !record["parent_id"].is_null();
        let public = header["visibility"] == "public";
        let mut body = self.read_post(&record)?["body"].clone();
        if let Some(t) = o.get("text") {
            let t = t.as_str().context("invalid_edit")?;
            ensure!(
                t.chars().count() <= crate::MAX_POST_TEXT,
                "post_text_too_long"
            );
            body["text"] = json!(t);
        }
        if let Some(l) = o.get("location") {
            ensure!(!comment, "comments_are_text_only");
            if l.is_null() {
                body.as_object_mut().map(|b| b.remove("location"));
            } else {
                body["location"] = crate::timeline::location(
                    text(&l["precision"])?,
                    text(&l["label"])?,
                    l["lat_e6"].as_i64().context("invalid_coordinates")?,
                    l["lon_e6"].as_i64().context("invalid_coordinates")?,
                )?;
            }
        }
        let mut paid = None;
        if let Some(p) = o.get("paid_partnership") {
            ensure!(!comment && p.is_boolean(), "invalid_edit");
            if public {
                paid = Some(p.clone());
            } else if p == true {
                body["paid_partnership"] = json!(true);
            } else {
                body.as_object_mut().map(|b| b.remove("paid_partnership"));
            }
        }
        if public && o.len() == 1 && paid.is_some() {
            // Only the label of a public post: no new version, no new check.
            return self.set_paid_partnership(post_id, paid == Some(json!(true)));
        }
        let seal = if public {
            None
        } else {
            let epoch_id = header["epoch_id"].clone();
            let owner = match record["audience_owner"].as_str() {
                Some(o) => o.to_owned(),
                None => text(&header["author_id"])?.to_owned(),
            };
            Some(crate::Seal {
                epoch_key: self.audience_key(text(&epoch_id)?, &owner)?,
                epoch_id,
                content_key: Some(self.post_key(&record)?),
            })
        };
        let revision = header["revision"].as_u64().unwrap_or(0) + 1;
        let parent = record["parent_id"].as_str().map(str::to_owned);
        let mut request = self.seal_post(
            post_id,
            parent.as_deref(),
            &record["root_id"],
            &body,
            seal,
            revision,
        )?;
        let refs: Vec<String> = body["media"]
            .as_array()
            .into_iter()
            .flatten()
            .flat_map(crate::media::object_ids)
            .collect();
        if !refs.is_empty() {
            request["media_refs"] = json!(refs);
        }
        if let Some(at) = schedule_at {
            request["schedule_at"] = json!(at);
        }
        let mut r = self.call(
            "PUT",
            &format!("/posts/{post_id}"),
            Some(request),
            BTreeMap::new(),
        )?;
        if let Some(p) = paid {
            if r["applied"] == true {
                r["paid_partnership"] =
                    self.set_paid_partnership(post_id, p == true)?["paid_partnership"].clone();
            }
        }
        Ok(r)
    }

    /// Set or clear the paid partnership label. Public posts: the server shows it to every
    /// reader (and a post that waited for this answer is published). Met and close-friends
    /// posts: the label is inside the encrypted body, so this is an edit.
    pub fn set_paid_partnership(&mut self, post_id: &str, paid: bool) -> Result<Value> {
        let record = self.get(&format!("/posts/{post_id}"))?;
        if record["header"]["visibility"] == "public" {
            return self.call(
                "PUT",
                &format!("/posts/{post_id}/paid-partnership"),
                Some(json!({"paid_partnership":paid})),
                BTreeMap::new(),
            );
        }
        self.edit_post(post_id, &json!({"paid_partnership":paid}))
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
        ensure!(
            record["header"]["visibility"] != "public" || record["payload"]["poll"].is_null(),
            "post_poll_audience_fixed"
        );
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

    /// The stable short code of a space, event, public post or profile (`kind`: "space",
    /// "event", "post", "profile"); the same target always gets the same code.
    pub fn short_link(&mut self, kind: &str, id: &str) -> Result<String> {
        let r = self.post_json("/short-links", json!({"kind":kind,"id":id}))?;
        Ok(text(&r["code"])?.to_owned())
    }

    /// Open a short code (no account needed): `{kind, id}`.
    pub fn resolve_short_link(&mut self, code: &str) -> Result<Value> {
        self.get(&format!("/short-links/{code}"))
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
        let author_key = &r["author"]["signing_public_key"];
        let body = open_shared_body(record, author_key, key)?;
        let mut versions = Vec::new();
        for older in r["versions"].as_array().into_iter().flatten() {
            let previous = &older["header"];
            ensure!(
                older["id"] == record["id"]
                    && previous["visibility"] == "private"
                    && previous["author_id"] == header["author_id"]
                    && previous["epoch_id"] == header["epoch_id"]
                    && previous["key_commitment"].is_string()
                    && previous["key_commitment"] == header["key_commitment"]
                    && Some(previous["revision"].as_u64().unwrap_or(0))
                        == older["revision"].as_u64()
                    && previous["revision"].as_u64().unwrap_or(0)
                        < header["revision"].as_u64().unwrap_or(0),
                "invalid_post_edit_history"
            );
            let old = open_shared_body(older, author_key, key)?;
            versions.push(json!({
                "revision":older["revision"],
                "created_at":older["created_at"],
                "text":old["text"],
                "place":old["location"]["label"],
            }));
        }
        Ok(json!({
            "id":record["id"], "author":r["author"]["username"], "author_id":header["author_id"],
            "author_key":author_key, "body":body, "created_at":record["created_at"], "labels":record["labels"],
            "edited_at":record["edited_at"], "previous_versions":versions,
            "body_access":"available", "shared_by_link":true,
        }))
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
        // The paid partnership label moves with the post: in the clear for the server to show
        // on a public post, inside the encrypted body otherwise.
        let paid = record["paid_partnership"] == true || body["paid_partnership"] == true;
        if let Some(b) = body.as_object_mut() {
            b.remove("paid_partnership");
        }
        if paid && audience != "public" {
            body["paid_partnership"] = json!(true);
        }
        let revision = record["header"]["revision"].as_u64().unwrap_or(0);
        let result = self.replace_post(&id, &body, audience, revision, paid);
        if result.is_err() {
            for n in &fresh {
                let _ = self.discard_media(n);
            }
        }
        result
    }

    fn replace_post(
        &mut self,
        id: &str,
        body: &Value,
        audience: &str,
        revision: u64,
        paid: bool,
    ) -> Result<Value> {
        let epoch = self.current_epoch(audience)?;
        let seal = match &epoch {
            Some(e) => Some(crate::Seal {
                epoch_id: e["id"].clone(),
                epoch_key: self.own_epoch_key(e)?,
                content_key: None,
            }),
            None => None,
        };
        let mut request = self.seal_post(id, None, &json!(id), body, seal, revision)?;
        if audience == "public" && paid {
            request["paid_partnership"] = json!(true);
        }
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

impl<T: Transport> Client<T> {
    pub fn scheduled_posts(&mut self) -> Result<Value> {
        let listing = self.get("/scheduled-posts")?;
        let mut items = Vec::new();
        for row in crate::array(&listing["items"])? {
            let opened = self.read_post(row)?;
            // The whole body too: the Posts screen shows a scheduled post like a post (photos,
            // place, poll), not just its text.
            items.push(json!({
                "id":row["id"], "scheduled_at":row["scheduled_at"],
                "status":row["status"], "text":opened["body"]["text"], "revision":row["revision"],
                "audience":row["header"]["visibility"], "body":opened["body"],
            }));
        }
        Ok(json!({"items":items}))
    }

    pub fn cancel_scheduled_post(&mut self, id: &str) -> Result<Value> {
        let original = self.get(&format!("/posts/{id}"))?;
        ensure!(
            !original["scheduled_at"].is_null(),
            "scheduled_post_changed"
        );
        if original["header"]["visibility"] == "public" {
            self.reset_scheduled_crossposts(id)?;
        }
        self.call(
            "DELETE",
            &format!("/scheduled-posts/{id}"),
            None,
            BTreeMap::new(),
        )
    }

    /// "Post now" on a scheduled post: its Buffer jobs are cancelled, the post is published, and
    /// the same Buffer accounts get it now instead of at the old time.
    pub fn publish_scheduled_now(&mut self, id: &str) -> Result<Value> {
        let original = self.get(&format!("/posts/{id}"))?;
        ensure!(original["status"] == "scheduled", "scheduled_post_changed");
        let targets = if original["header"]["visibility"] == "public" {
            self.reset_scheduled_crossposts(id)?
        } else {
            vec![]
        };
        let result = self.call(
            "POST",
            &format!("/scheduled-posts/{id}/publish"),
            Some(json!({})),
            BTreeMap::new(),
        )?;
        if result["status"] == "published" && !targets.is_empty() {
            self.crosspost(id, &targets, "now")?;
        }
        Ok(result)
    }

    pub fn update_scheduled_post(
        &mut self,
        id: &str,
        at: &str,
        content: Option<&str>,
    ) -> Result<Value> {
        let original = self.get(&format!("/posts/{id}"))?;
        let old_date = crate::text(&original["scheduled_at"])?;
        ensure!(original["status"] == "scheduled", "scheduled_post_changed");
        chrono::DateTime::parse_from_rfc3339(at).context("invalid_schedule_date")?;
        let targets = if original["header"]["visibility"] == "public" {
            self.reset_scheduled_crossposts(id)?
        } else {
            vec![]
        };
        let update = (|| {
            if let Some(text) = content {
                let edit = self.edit_post_revision(id, &json!({"text":text}), Some(at))?;
                ensure!(edit["applied"] == true, "scheduled_post_not_approved");
            } else if old_date != at {
                self.reschedule_post(id, at)?;
            }
            Ok(json!({"id":id,"status":"scheduled"}))
        })();
        if !targets.is_empty() {
            // If moderation rejected the edit, recreate the old schedule from the retained post.
            // If the date change failed, the server supplies its authoritative date for the job.
            let result = self.crosspost(id, &targets, "schedule")?;
            ensure!(
                targets.iter().all(|id| result["crossposts"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .any(|row| row["channel_id"] == *id && row["status"] == "queued")),
                "scheduled_buffer_incomplete"
            );
        }
        update
    }

    pub fn reschedule_post(&mut self, id: &str, at: &str) -> Result<Value> {
        self.call(
            "PUT",
            &format!("/scheduled-posts/{id}"),
            Some(json!({"scheduled_at":at})),
            BTreeMap::new(),
        )
    }
}
