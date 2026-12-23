//! Events and projects (docs/specs/events-projects.md): typed root posts built, encrypted,
//! signed and read exactly like posts, plus RSVPs, invites, in-app notices and calendar export.
//!
//! Audiences: `public` (plaintext, checked by the server), `met`, `close` (the post audience
//! keys) and, for events, `invited` (the content key sealed to each invited connection).
//! External events only carry the link the person pasted: nothing here ever fetches it.
use crate::preferences::{joined_ids, JOINED_LISTINGS};
use crate::{canonical, crypto, digest, encoded, media, purpose, text, uid, Client, Transport};
use anyhow::{bail, ensure, Context, Result};
use chrono::{DateTime, Utc};
use serde_json::{json, Value};
use std::collections::BTreeMap;

/// Joined listings fetched one by one when the list's page doesn't hold them.
const MAX_JOINED_FETCH: usize = 20;
pub const ITEM_KINDS: [&str; 2] = ["event", "project"];
pub const RSVP: [&str; 3] = ["going", "interested", "not_going"];

/// An `https://` link without spaces or control characters (the server's rule).
pub fn valid_url(u: &str) -> bool {
    u.len() <= 2000
        && u.starts_with("https://")
        && u.len() > 10
        && !u.chars().any(|c| c.is_whitespace() || c.is_control())
}

fn time(v: &Value) -> Result<DateTime<Utc>> {
    Ok(
        DateTime::parse_from_rfc3339(text(v).context("invalid_event_time")?)
            .context("invalid_event_time")?
            .with_timezone(&Utc),
    )
}

/// A non-empty string of at most `max` characters.
fn short_text(v: &Value, max: usize) -> bool {
    v.as_str()
        .is_some_and(|s| !s.trim().is_empty() && s.chars().count() <= max)
}

/// The same content rules the server applies to public items, run for every audience (the
/// server cannot read private ones). Errors are the server's codes.
pub fn validate_item(kind: &str, p: &Value) -> Result<()> {
    let o = p.as_object().context("invalid_item")?;
    let title = p["title"].as_str().context("title_required")?;
    ensure!(
        !title.trim().is_empty() && title.chars().count() <= 200,
        "title_required"
    );
    ensure!(
        p["text"]
            .as_str()
            .is_some_and(|t| t.chars().count() <= 4000),
        "invalid_item"
    );
    if let Some(i) = p.get("interests") {
        let list = i.as_array().context("invalid_interest")?;
        ensure!(list.len() <= 5, "invalid_interest");
        for entry in list {
            let tag = entry.as_str().context("invalid_interest")?;
            ensure!(
                if let Some(raw) = tag.strip_prefix("custom:") {
                    crate::interests::normalize_tag(raw).as_deref() == Some(raw)
                } else {
                    !tag.is_empty() && tag.len() <= 40
                },
                "invalid_interest"
            );
        }
    }
    let allowed: &[&str] = match kind {
        "event" => &[
            "title",
            "text",
            "starts_at",
            "ends_at",
            "timezone",
            "place",
            "online",
            "external",
            "media",
            "interests",
            "signup",
            "parent_event_id",
            "ticket_required",
        ],
        "project" => &[
            "title",
            "text",
            "media",
            "links",
            "interests",
            "starts_at",
            "location",
            "space",
            "event",
            "mentions",
        ],
        _ => bail!("invalid_item"),
    };
    ensure!(
        o.keys().all(|k| allowed.contains(&k.as_str())),
        "invalid_item"
    );
    let max_media = if kind == "event" { 1 } else { 10 };
    if let Some(m) = p.get("media") {
        let list = m.as_array().context("invalid_item")?;
        ensure!(
            !list.is_empty() && list.len() <= max_media,
            "too_many_media"
        );
        for x in list {
            media::validate_manifest(x)?;
            ensure!(x["scope"] == "post", "invalid_media_scope");
        }
    }
    if kind == "project" {
        if let Some(start) = p.get("starts_at") {
            // A day, or a day with its time (a time only if added).
            let day = text(start).is_some_and(|t| {
                t.len() == 10 && chrono::NaiveDate::parse_from_str(t, "%Y-%m-%d").is_ok()
            });
            if !day {
                time(start)?;
            }
        }
        if let Some(place) = p.get("location") {
            ensure!(
                place
                    .as_str()
                    .is_some_and(|value| !value.trim().is_empty() && value.chars().count() <= 300),
                "invalid_item"
            );
        }
        // The space it happens at and the "@" mentions (PA-34): inside the sealed body unless the
        // project is public.
        ensure!(
            p.get("space").is_none() || p.get("event").is_none(),
            "invalid_item"
        );
        for space in ["space", "event"].iter().filter_map(|k| p.get(*k)) {
            let o = space.as_object().context("invalid_item")?;
            ensure!(
                o.keys().all(|k| k == "id" || k == "name")
                    && short_text(&space["id"], crate::mentions::MAX_ID)
                    && space
                        .get("name")
                        .is_none_or(|n| short_text(n, crate::mentions::MAX_NAME)),
                "invalid_item"
            );
        }
        if let Some(list) = p.get("mentions") {
            let list = list.as_array().context("invalid_item")?;
            ensure!(list.len() <= crate::mentions::MAX_MENTIONS, "invalid_item");
            for m in list {
                let o = m.as_object().context("invalid_item")?;
                ensure!(
                    o.keys()
                        .all(|k| ["kind", "id", "name", "area", "starts_at"].contains(&k.as_str()))
                        && ["space", "event", "project"]
                            .contains(&m["kind"].as_str().unwrap_or(""))
                        && short_text(&m["id"], crate::mentions::MAX_ID)
                        && short_text(&m["name"], crate::mentions::MAX_NAME)
                        && m.get("area")
                            .is_none_or(|a| short_text(a, crate::mentions::MAX_DETAIL))
                        && m.get("starts_at").is_none_or(|t| short_text(t, 64)),
                    "invalid_item"
                );
            }
        }
        if let Some(l) = p.get("links") {
            let l = l.as_array().context("invalid_link")?;
            ensure!(
                l.len() <= 5 && l.iter().all(|x| x["url"].as_str().is_some_and(valid_url)),
                "invalid_link"
            );
        }
        return Ok(());
    }
    ensure!(
        p.get("ticket_required").is_none_or(Value::is_boolean),
        "invalid_item"
    );
    if let Some(parent) = p.get("parent_event_id") {
        ensure!(
            parent
                .as_str()
                .and_then(|id| uuid::Uuid::parse_str(id).ok())
                .is_some(),
            "invalid_parent_event"
        );
    }
    let (start, end) = (time(&p["starts_at"])?, time(&p["ends_at"])?);
    ensure!(
        end > start && end - start <= chrono::Duration::days(31),
        "invalid_event_time"
    );
    ensure!(
        p["timezone"]
            .as_str()
            .is_some_and(|t| !t.is_empty() && t.len() <= 64),
        "invalid_event_time"
    );
    match (p.get("place"), p.get("online")) {
        (Some(place), None) => {
            ensure!(
                place["address"]
                    .as_str()
                    .is_some_and(|a| a.trim().chars().count() >= 3 && a.chars().count() <= 300),
                "address_required"
            );
            // An in-person event happens at an existing space (the server checks it exists).
            ensure!(place["space_id"].is_string(), "space_required");
            ensure!(
                place
                    .get("visibility")
                    .is_none_or(|v| v == "everyone" || v == "attendees"),
                "invalid_event_place"
            );
        }
        (None, Some(online)) => ensure!(
            online["url"].as_str().is_some_and(valid_url),
            "online_link_required"
        ),
        (None, None) => bail!("address_required"),
        _ => bail!("invalid_event_place"),
    }
    if let Some(x) = p.get("external") {
        ensure!(
            x["url"].as_str().is_some_and(valid_url),
            "invalid_external_link"
        );
    }
    signup_questions(p)?;
    Ok(())
}

/// At most this many sign-up questions; each question and each answer at most this long.
pub const MAX_QUESTIONS: usize = 10;
pub const MAX_QUESTION: usize = 200;
pub const MAX_ANSWER: usize = 1000;
/// Sign-up answers are deleted this long after the event ends (the server's rule).
pub const ANSWERS_DAYS_AFTER_END: i64 = 30;

/// The sign-up form of an event: `{approval?: bool, questions?: [{id, text, required}]}`
/// (the server's rules). Returns the questions.
pub fn signup_questions(p: &Value) -> Result<Vec<Value>> {
    let Some(s) = p.get("signup") else {
        return Ok(vec![]);
    };
    let o = s.as_object().context("invalid_signup")?;
    ensure!(
        o.keys().all(|k| k == "approval" || k == "questions")
            && s.get("approval").is_none_or(Value::is_boolean),
        "invalid_signup"
    );
    let questions = match s.get("questions") {
        None => vec![],
        Some(q) => q.as_array().context("invalid_signup")?.clone(),
    };
    ensure!(questions.len() <= MAX_QUESTIONS, "too_many_questions");
    let mut ids = std::collections::HashSet::new();
    for q in &questions {
        let id = q["id"].as_str().unwrap_or("");
        ensure!(
            q.as_object().is_some_and(|o| o.len() == 3)
                && !id.is_empty()
                && id.len() <= 16
                && id.chars().all(|c| c.is_ascii_alphanumeric())
                && ids.insert(id.to_owned())
                && q["required"].is_boolean(),
            "invalid_signup"
        );
        ensure!(
            q["text"]
                .as_str()
                .is_some_and(|t| !t.trim().is_empty() && t.chars().count() <= MAX_QUESTION),
            "question_required"
        );
    }
    Ok(questions)
}

/// Check sign-up answers (`{question id: text}`) against the questions: every required one
/// answered, only known ones, none too long. Returns the answers without empty ones.
pub fn check_answers(questions: &[Value], answers: &Value) -> Result<Value> {
    let empty = serde_json::Map::new();
    let given = match answers {
        Value::Null => &empty,
        a => a.as_object().context("invalid_answers")?,
    };
    let mut out = serde_json::Map::new();
    for (id, text) in given {
        ensure!(
            questions.iter().any(|q| q["id"] == id.as_str()),
            "invalid_answers"
        );
        let t = text.as_str().context("invalid_answers")?;
        ensure!(t.chars().count() <= MAX_ANSWER, "answer_too_long");
        if !t.trim().is_empty() {
            out.insert(id.clone(), json!(t.trim()));
        }
    }
    for q in questions {
        if q["required"] == true {
            ensure!(
                out.contains_key(q["id"].as_str().unwrap_or("")),
                "answers_required"
            );
        }
    }
    Ok(Value::Object(out))
}

/// The encryption context of one person's sign-up answers to one event's host.
fn answers_context(post_id: &str, account_id: &Value, host_id: &Value) -> Value {
    crate::purpose(
        "event-answers",
        json!({"v":1,"post_id":post_id,"account_id":account_id,"host_id":host_id}),
    )
}

/// A readable event view with the exact place merged in when the server sent it (host and
/// accepted attendees) and it matches the digest the host signed; otherwise the place says
/// it is hidden and carries the area circle (`{visibility, hidden, area?}`). The signed-up
/// state and the sign-up policy come along.
pub(crate) fn merge_place(view: &mut Value, record: &Value) {
    view["signup_policy"] = record["signup_policy"].clone();
    let place = &view["item"]["place"];
    if place["visibility"] != "attendees" {
        return;
    }
    let wanted = place["digest"].clone();
    let exact = &record["place"];
    let mut merged =
        if exact.is_object() && digest(exact).ok().as_ref().map(|d| json!(d)) == Some(wanted) {
            let mut p = exact.clone();
            if let Some(o) = p.as_object_mut() {
                o.remove("nonce");
            }
            p
        } else {
            json!({"hidden":true})
        };
    merged["visibility"] = json!("attendees");
    if record["area"].is_object() {
        merged["area"] = record["area"].clone();
    }
    view["item"]["place"] = merged;
}

/// The host name shown next to an external link ("Tickets / details on lu.ma").
pub fn link_host(u: &str) -> Option<String> {
    let host = url::Url::parse(u).ok()?.host_str()?.to_owned();
    Some(host.strip_prefix("www.").unwrap_or(&host).to_owned())
}

/// RFC 5545 text escaping.
fn ics_text(t: &str) -> String {
    t.replace('\\', "\\\\")
        .replace(';', "\\;")
        .replace(',', "\\,")
        .replace("\r\n", "\\n")
        .replace('\n', "\\n")
}

/// Fold a content line at 75 octets (never inside a UTF-8 character).
fn fold(line: &str) -> String {
    let mut out = String::new();
    let mut n = 0;
    for c in line.chars() {
        let w = c.len_utf8();
        if n + w > 75 {
            out.push_str("\r\n ");
            n = 1;
        }
        out.push(c);
        n += w;
    }
    out.push_str("\r\n");
    out
}

fn ics_time(t: DateTime<Utc>) -> String {
    t.format("%Y%m%dT%H%M%SZ").to_string()
}

/// A calendar file (`.ics`) for one readable event view. Times are written in UTC, so every
/// calendar shows them in the reader's own zone; the host's zone is noted as `X-WR-TIMEZONE`.
pub fn event_ics(view: &Value) -> Result<String> {
    let e = &view["item"];
    ensure!(view["kind"] == "event", "not_an_event");
    let (start, end) = (time(&e["starts_at"])?, time(&e["ends_at"])?);
    let stamp = view["updated_at"]
        .as_str()
        .or(view["created_at"].as_str())
        .and_then(|t| DateTime::parse_from_rfc3339(t).ok())
        .map(|t| t.with_timezone(&Utc))
        .unwrap_or(start);
    let mut lines = vec![
        "BEGIN:VCALENDAR".to_string(),
        "VERSION:2.0".into(),
        "PRODID:-//SocialHub//Events//EN".into(),
        "CALSCALE:GREGORIAN".into(),
        "METHOD:PUBLISH".into(),
    ];
    if let Some(tz) = e["timezone"].as_str() {
        lines.push(format!("X-WR-TIMEZONE:{}", ics_text(tz)));
    }
    lines.extend([
        "BEGIN:VEVENT".to_string(),
        format!("UID:{}@socialhub.events", text(&view["id"])?),
        format!("SEQUENCE:{}", view["revision"].as_i64().unwrap_or(0)),
        format!("DTSTAMP:{}", ics_time(stamp)),
        format!("DTSTART:{}", ics_time(start)),
        format!("DTEND:{}", ics_time(end)),
        format!("SUMMARY:{}", ics_text(e["title"].as_str().unwrap_or(""))),
    ]);
    let mut description = e["text"].as_str().unwrap_or("").to_owned();
    if let Some(x) = e["external"]["url"].as_str() {
        description.push_str(&format!("\n\nTickets / details: {x}"));
    }
    if !description.is_empty() {
        lines.push(format!("DESCRIPTION:{}", ics_text(&description)));
    }
    if let Some(a) = e["place"]["address"].as_str() {
        lines.push(format!("LOCATION:{}", ics_text(a)));
        if let (Some(lat), Some(lon)) =
            (e["place"]["lat_e6"].as_i64(), e["place"]["lon_e6"].as_i64())
        {
            lines.push(format!(
                "GEO:{:.6};{:.6}",
                lat as f64 / 1e6,
                lon as f64 / 1e6
            ));
        }
    } else if let Some(u) = e["online"]["url"].as_str() {
        lines.push(format!("LOCATION:{}", ics_text(u)));
    }
    if let Some(u) = e["external"]["url"]
        .as_str()
        .or(e["online"]["url"].as_str())
    {
        lines.push(format!("URL:{u}"));
    }
    if let Some(host) = view["author"].as_str() {
        lines.push(format!("ORGANIZER;CN={}:invalid:nomail", ics_text(host)));
    }
    lines.extend(["END:VEVENT".to_string(), "END:VCALENDAR".into()]);
    Ok(lines.iter().map(|l| fold(l)).collect())
}

impl<T: Transport> Client<T> {
    /// Create (`existing` = None) or edit an event or project. `payload` is the item body
    /// (`{title, text, …}` as in the spec); `invitees` are connection ids for `invited`.
    /// Returns the server's `{id, status, moderation?}`.
    pub fn item_write(
        &mut self,
        kind: &str,
        payload: Value,
        audience: &str,
        invitees: &[String],
        existing: Option<&str>,
    ) -> Result<Value> {
        ensure!(ITEM_KINDS.contains(&kind), "invalid_item");
        validate_item(kind, &payload)?;
        ensure!(
            ["public", "met", "close"].contains(&audience)
                || (audience == "invited" && kind == "event"),
            "invalid_audience"
        );
        let mut invitees = invitees.to_vec();
        let (id, revision) = match existing {
            Some(id) => {
                let r = self.get(&format!("/posts/{id}"))?;
                ensure!(r["header"]["kind"] == kind, "invalid_item");
                // Public, invited, or met/close (the server checks which of the two).
                let was = match (
                    r["header"]["visibility"].as_str(),
                    r["header"]["epoch_id"].is_null(),
                ) {
                    (Some("public"), _) => "public",
                    (_, true) => "invited",
                    _ => "audience",
                };
                let now = match audience {
                    "public" | "invited" => audience,
                    _ => "audience",
                };
                ensure!(was == now, "audience_change_not_allowed");
                if audience == "invited" && invitees.is_empty() {
                    // Keep the current invite list.
                    invitees = r["invitees"]
                        .as_array()
                        .into_iter()
                        .flatten()
                        .filter_map(|v| v.as_str().map(str::to_owned))
                        .collect();
                }
                (
                    id.to_owned(),
                    r["header"]["revision"].as_i64().unwrap_or(0) + 1,
                )
            }
            None => (uid(), 0),
        };
        ensure!(
            (audience == "invited") == !invitees.is_empty(),
            "invites_required"
        );
        let invitees = invitees.as_slice();
        let epoch = if ["met", "close"].contains(&audience) {
            let response = self.get(&format!("/audiences/current/{audience}"))?;
            Some(if response["ready"] == true {
                response["epoch"].clone()
            } else {
                crate::array(&self.share_audiences()?)?
                    .iter()
                    .filter(|e| e["kind"] == audience)
                    .max_by_key(|e| e["version"].as_u64().unwrap_or(0))
                    .context("audience_key_unavailable")?
                    .clone()
            })
        } else {
            None
        };
        let private = audience != "public";
        // The address choice (public events): "attendees" keeps the exact place out of the
        // signed payload, which carries only its salted digest; the server stores the place
        // apart and shows it to the host and accepted attendees. Private events keep their
        // place inside the ciphertext, readable by their chosen audience.
        let mut payload = payload;
        let mut hidden_place = Value::Null;
        if kind == "event" && payload["place"].is_object() {
            let attendees = payload["place"]["visibility"] == "attendees";
            ensure!(!(attendees && private), "address_choice_public_only");
            let mut exact = json!({});
            for k in ["address", "label", "lat_e6", "lon_e6", "space_id", "osm_id"] {
                if let Some(v) = payload["place"].get(k).filter(|v| !v.is_null()) {
                    exact[k] = v.clone();
                }
            }
            if attendees {
                exact["nonce"] = crypto(json!({}), "random_key")?["key"].clone();
                payload["place"] = json!({"visibility":"attendees","digest":digest(&exact)?});
                hidden_place = exact;
            } else {
                payload["place"] = exact;
            }
        }
        let signup = if kind == "event" && private {
            let questions = signup_questions(&payload)?;
            let approval = payload["signup"]["approval"] == true;
            let required = questions.iter().any(|q| q["required"] == true);
            (approval || required).then(|| json!({"approval":approval,"answers_required":required}))
        } else {
            None
        };
        let mut context = json!({"v":1,"post_id":id,"author_id":self.account["id"],"parent_id":null,"root_id":id,"visibility":if private {"private"} else {"public"},"epoch_id":epoch.as_ref().map(|e|e["id"].clone()),"kind":kind,"revision":revision});
        let mut invites = vec![];
        let (body, wrapper) = if private {
            let key = crypto(json!({}), "random_key")?["key"].clone();
            // The key commitment ("seal"): signed in the header and bound into the encryption
            // context, so a report's disclosed key can be checked (docs/specs/report-evidence.md).
            context["key_commitment"] =
                crypto(json!({"key":key,"post_id":id}), "post_key_commitment")?["commitment"]
                    .clone();
            let body = crypto(
                json!({"key":key,"plaintext":encoded(canonical(&payload)?),"context":purpose("post-body",context.clone())}),
                "seal",
            )?;
            let wrapper = if let Some(epoch) = &epoch {
                let epoch_key = self.own_epoch_key(epoch)?;
                crypto(
                    json!({"key":epoch_key,"plaintext":key,"context":purpose("post-key",context.clone())}),
                    "seal",
                )?
            } else {
                // Invited: the host keeps the key sealed to their own receiving key, and each
                // invited connection gets their own sealed copy.
                for person in invitees {
                    let peer = self.person(person)?;
                    let packet = self.wrap_for(
                        &peer,
                        &key,
                        &purpose(
                            "item-invite",
                            json!({"context":context,"recipient_id":person}),
                        ),
                    )?;
                    let message = json!({"v":1,"purpose":"item-invite","post_id":id,"recipient_id":person,"packet_digest":digest(&packet)?});
                    invites.push(json!({"recipient_id":person,"packet":packet,"signature":self.sign(&message,false)?}));
                }
                self.wrap_for(&self.account, &key, &purpose("post-key", context.clone()))?
            };
            (body, wrapper)
        } else {
            (payload.clone(), Value::Null)
        };
        let mut header = context;
        header["payload_digest"] = json!(digest(&body)?);
        header["key_digest"] = json!(digest(&wrapper)?);
        let notice = purpose(
            "reply-notice",
            json!({"v":1,"post_id":id,"author_id":self.account["id"],"parent_id":null,"root_id":id,"header_digest":digest(&header)?}),
        );
        let mut request = json!({"header":header,"signature":self.sign(&header,false)?,"notice_signature":self.sign(&notice,false)?,"payload":body,"wrapped_key":wrapper});
        let refs: Vec<String> = payload["media"]
            .as_array()
            .into_iter()
            .flatten()
            .flat_map(media::object_ids)
            .collect();
        if !refs.is_empty() {
            request["media_refs"] = json!(refs);
        }
        if !invites.is_empty() {
            request["invites"] = json!(invites);
        }
        if hidden_place.is_object() {
            request["hidden_place"] = hidden_place;
        }
        if let Some(signup) = signup {
            request["signup"] = signup;
        }
        match existing {
            Some(id) => self.call(
                "PUT",
                &format!("/items/{id}"),
                Some(request),
                BTreeMap::new(),
            ),
            None => self.post_json("/posts", request),
        }
    }

    /// The content key of a private event for invited connections: the host opens their own
    /// wrapper, an invited connection their signed invite packet.
    pub(crate) fn invited_key(&mut self, record: &Value) -> Result<Value> {
        let header = &record["header"];
        let mut context = header.clone();
        let o = context.as_object_mut().context("invalid_record")?;
        o.remove("payload_digest");
        o.remove("key_digest");
        if header["author_id"] == self.account["id"] {
            return self.open_grant(&record["wrapped_key"], &purpose("post-key", context));
        }
        let invite = &record["invite"];
        ensure!(invite.is_object(), "not_invited");
        let me = self.account["id"].clone();
        let message = json!({"v":1,"purpose":"item-invite","post_id":header["post_id"],"recipient_id":me,"packet_digest":digest(&invite["packet"])?});
        crypto(
            json!({"public_key":record["author"]["signing_public_key"],"message":message,"signature":invite["signature"]}),
            "verify",
        )?;
        self.open_grant(
            &invite["packet"],
            &purpose("item-invite", json!({"context":context,"recipient_id":me})),
        )
    }

    fn item_views(&mut self, records: &Value) -> Result<Vec<Value>> {
        self.open_posts(records)
    }

    /// Upcoming events this account may see (public ones from anyone, private ones of its
    /// audiences and invites), opened: `[view…]` with `item`, `rsvp` and `audience_kind`.
    /// Private events that are already over are left out here (the server cannot tell).
    pub fn events_list(&mut self, interests: Option<&str>) -> Result<Value> {
        self.events_filtered(interests, None)
    }

    pub fn events_at_space(&mut self, space: &str) -> Result<Value> {
        self.events_filtered(None, Some(space))
    }

    fn events_filtered(&mut self, interests: Option<&str>, space: Option<&str>) -> Result<Value> {
        let mut q = BTreeMap::new();
        if let Some(space) = space {
            q.insert("space".to_string(), space.to_string());
        }
        if let Some(i) = interests.filter(|i| !i.is_empty()) {
            q.insert("interests".to_string(), i.to_string());
        }
        let mut response = self.call("GET", "/events", None, q)?;
        let mut views = self.item_views(&response["events"].take())?;
        if let Some(listings) = response["community_events"].as_array() {
            views.extend(listings.iter().cloned());
            if !listings.is_empty() {
                views.sort_by_key(|view| {
                    let start = time(&view["item"]["starts_at"]).ok();
                    (start.is_none(), start)
                });
            }
        }
        // Joined listings carry `joined`; those beyond the list's page are fetched by id.
        self.mark_joined(&mut views, space.is_none() && interests.is_none());
        let now =
            DateTime::<Utc>::from_timestamp_millis((self.wall_clock)() as i64).unwrap_or_default();
        Ok(json!(views
            .into_iter()
            .filter(|v| {
                v["body_access"] != "available"
                    || time(&v["item"]["ends_at"]).map(|e| e > now).unwrap_or(true)
            })
            .collect::<Vec<_>>()))
    }

    /// "Is it one of these?" while creating an event: at most five upcoming public events of
    /// other people whose title shares a word with `title` (3+ characters), around `starts_at`
    /// and near the point when given, best first (docs/specs/events-projects.md).
    pub fn similar_events(
        &mut self,
        title: &str,
        starts_at: Option<&str>,
        point: Option<(i64, i64)>,
    ) -> Result<Value> {
        let mut q = BTreeMap::from([("q".to_string(), title.to_string())]);
        if let Some(t) = starts_at.filter(|t| !t.is_empty()) {
            q.insert("starts_at".into(), t.to_string());
        }
        if let Some((lat, lon)) = point {
            q.insert("lat_e6".into(), lat.to_string());
            q.insert("lon_e6".into(), lon.to_string());
        }
        let mut response = self.call("GET", "/events/similar", None, q)?;
        Ok(json!(self.item_views(&response["events"].take())?))
    }

    /// A conference's whole programme (docs/specs/conference-schedules.md): `{conference, sessions,
    /// generated_at}`. Sessions are community listings (read as they are); this account's joined and
    /// interested marks are applied to them.
    pub fn event_schedule(&mut self, id: &str) -> Result<Value> {
        let mut response = self.get(&format!("/events/{id}/schedule"))?;
        let mut sessions = response["sessions"].as_array().cloned().unwrap_or_default();
        self.mark_joined(&mut sessions, false);
        response["sessions"] = json!(sessions);
        Ok(response)
    }

    /// Upcoming events matching every word of `q` (2+ characters), conference sessions included.
    pub fn events_search(&mut self, q: &str, limit: Option<u32>) -> Result<Value> {
        let mut query = BTreeMap::from([("q".to_string(), q.to_string())]);
        if let Some(limit) = limit {
            query.insert("limit".into(), limit.to_string());
        }
        let response = self.call("GET", "/events/search", None, query)?;
        let found = response["results"]
            .as_array()
            .or_else(|| response["events"].as_array())
            .or_else(|| response.as_array())
            .cloned()
            .unwrap_or_default();
        let (listings, members): (Vec<Value>, Vec<Value>) = found
            .into_iter()
            .partition(|view| view["listing_source"].is_object());
        let mut views = self.item_views(&json!(members))?;
        views.extend(listings);
        self.mark_joined(&mut views, false);
        Ok(json!(views))
    }

    /// This account's joined listings and the events it is interested in (both private and
    /// synced); empty for guests or when the record can't be read.
    fn marked_events(&mut self) -> (Vec<String>, Vec<String>) {
        let settings = self.preferences().unwrap_or_default();
        let interested = crate::event_marks::parse(&settings[crate::event_marks::MARKS])
            .into_iter()
            .filter(|(kind, _)| *kind == 'i')
            .map(|(_, id)| id)
            .collect();
        (joined_ids(&settings[JOINED_LISTINGS]), interested)
    }

    fn mark_joined(&mut self, views: &mut Vec<Value>, fetch_missing: bool) {
        let (mut missing, mut missing_interested) = self.marked_events();
        for view in views.iter_mut() {
            let Some(id) = view["id"].as_str().map(str::to_owned) else {
                continue;
            };
            if let Some(at) = missing.iter().position(|joined| *joined == id) {
                view["joined"] = json!(true);
                missing.remove(at);
            }
            if let Some(at) = missing_interested.iter().position(|marked| *marked == id) {
                view["interested"] = json!(true);
                missing_interested.remove(at);
            }
        }
        if !fetch_missing {
            return;
        }
        // Newest first; a removed listing or event answers 404 and is left out.
        let mut room = MAX_JOINED_FETCH;
        for id in missing.iter().rev().take(room) {
            if let Ok(mut record) = self.get(&format!("/events/{id}")) {
                if record["listing_source"].is_object() {
                    record["joined"] = json!(true);
                    views.push(record);
                }
            }
        }
        room = room.saturating_sub(missing.len());
        for id in missing_interested.iter().rev().take(room) {
            let Ok(record) = self.get(&format!("/events/{id}")) else {
                continue;
            };
            if record["listing_source"].is_object() {
                let mut record = record;
                record["interested"] = json!(true);
                views.push(record);
            } else if let Ok(mut found) = self.item_views(&json!([record])) {
                if let Some(mut view) = found.pop() {
                    view["interested"] = json!(true);
                    views.push(view);
                }
            }
        }
    }

    pub fn event_get(&mut self, id: &str) -> Result<Value> {
        let mut record = self.get(&format!("/events/{id}"))?;
        let (joined, interested) = self.marked_events();
        let marked = interested.iter().any(|known| known == id);
        if record["listing_source"].is_object() {
            if joined.iter().any(|known| known == id) {
                record["joined"] = json!(true);
            }
            if marked {
                record["interested"] = json!(true);
            }
            return Ok(record);
        }
        let mut view = self.item_views(&json!([record]))?.remove(0);
        if marked {
            view["interested"] = json!(true);
        }
        Ok(view)
    }

    pub fn item_get(&mut self, id: &str) -> Result<Value> {
        let record = self.get(&format!("/posts/{id}"))?;
        Ok(self.item_views(&json!([record]))?.remove(0))
    }

    /// The projects of connections and followed people this account may see, opened (the space
    /// page picks the ones linked to a space from these on the device, PA-34).
    pub fn projects_feed(&mut self) -> Result<Value> {
        let page = self.call(
            "GET",
            "/projects",
            None,
            BTreeMap::from([("limit".into(), "100".into())]),
        )?;
        Ok(json!(self.item_views(&page["posts"])?))
    }

    /// The PUBLIC projects linked to a space (the space page's Projects section, PA-34), opened
    /// like any item. Sent without the session, so the server doesn't learn who looks at which
    /// space. Met and close-friends projects at the space are added by the app from the projects
    /// it already opened; nothing here asks the server about them.
    pub fn public_projects_at_space(&mut self, space: &str) -> Result<Value> {
        self.public_projects_at("space", space)
    }

    /// The same for an event (a hackathon); a past event keeps its projects.
    pub fn public_projects_at(&mut self, kind: &str, space: &str) -> Result<Value> {
        ensure!(kind == "space" || kind == "event", "invalid_item");
        ensure!(!space.is_empty() && space.len() <= 64, "invalid_item");
        let response = self.transport.request(crate::Request {
            method: "GET".into(),
            path: "/public/projects".into(),
            query: BTreeMap::from([
                ("space".into(), space.into()),
                ("limit".into(), "50".into()),
            ]),
            ..Default::default()
        })?;
        ensure!(
            (200..300).contains(&response.status),
            "{}: request_failed",
            response.status
        );
        let page = response.json.context("expected_json_response")?;
        let views = self.item_views(&page["posts"])?;
        // Only what the server may list: public projects whose own body names this space.
        Ok(json!(views
            .into_iter()
            .filter(|v| v["visibility"] == "public" && v["item"][kind]["id"] == space)
            .collect::<Vec<_>>()))
    }

    /// One person's events or projects as this account may see them (profile tabs).
    pub fn author_items(&mut self, author: &str, kind: &str) -> Result<Value> {
        ensure!(ITEM_KINDS.contains(&kind), "invalid_item");
        let page = self.call(
            "GET",
            &format!("/people/{author}/{kind}s"),
            None,
            BTreeMap::from([("limit".into(), "100".into())]),
        )?;
        Ok(json!(self.item_views(&page["posts"])?))
    }

    /// Going, interested or not going. Returns the event's new `rsvp` state. Interested is
    /// private to this account and its chosen audience (`event_marks.rs`): the server is not
    /// told, and an earlier sign-up for the same event goes.
    pub fn rsvp(&mut self, id: &str, status: &str) -> Result<Value> {
        ensure!(RSVP.contains(&status), "invalid_rsvp");
        if status == "interested" {
            let state = self.drop_rsvp(id).unwrap_or(Value::Null);
            ensure!(!self.is_anonymous(), "403: account_required");
            self.set_event_mark(id, Some("interested"))?;
            return Ok(state);
        }
        let state = self.call(
            "PUT",
            &format!("/events/{id}/rsvp"),
            Some(json!({"status":status})),
            BTreeMap::new(),
        )?;
        self.mark_going(id, status == "going" && state["approval"] != "pending")?;
        Ok(state)
    }

    fn drop_rsvp(&mut self, id: &str) -> Result<Value> {
        self.call(
            "DELETE",
            &format!("/events/{id}/rsvp"),
            None,
            BTreeMap::new(),
        )
    }

    /// Going, for the audience: set, or cleared when this account is no longer going.
    fn mark_going(&mut self, id: &str, going: bool) -> Result<()> {
        if !self.is_anonymous() {
            self.set_event_mark(id, going.then_some("going"))?;
        }
        Ok(())
    }

    /// Leave: the answer is removed.
    pub fn leave_event(&mut self, id: &str) -> Result<Value> {
        let state = self.drop_rsvp(id)?;
        self.mark_going(id, false)?;
        Ok(state)
    }

    /// Sign up ("going") with the event's sign-up form: `answers` is `{question id: text}`.
    /// Required questions must be answered. The answers are sealed here to the host's
    /// receiving key (a fresh content key, wrapped with HPKE), so only the host's devices can
    /// read them; the server stores ciphertext. Returns the event's new `rsvp` state (with
    /// `approval: "pending"` when the host approves sign-ups).
    pub fn event_signup(&mut self, id: &str, answers: &Value) -> Result<Value> {
        let record = self.get(&format!("/events/{id}"))?;
        ensure!(!record["listing_source"].is_object(), "not_an_event");
        let view = self.item_views(&json!([record.clone()]))?.remove(0);
        ensure!(view["body_access"] == "available", "unavailable");
        let questions = signup_questions(&view["item"])?;
        let answers = check_answers(&questions, answers)?;
        let mut body = json!({"status":"going"});
        if answers.as_object().is_some_and(|a| !a.is_empty()) {
            let host_id = view["author_id"].clone();
            // A connection: their keys from `/peers` (pinned). Anyone else (a public event): the
            // host's public identity as the event carries it, already pinned and checked by
            // `item_views`. Opening any post pins its author in `peers`, so that is no sign of a
            // connection; `/people/{id}` is only for paid accounts and events are free for every
            // account (docs/specs/events-projects.md).
            let host = match self.get(&format!("/peers/{}", text(&host_id)?)) {
                Ok(peer) => self.pin(&peer)?,
                Err(e) if e.to_string() == "404: unavailable" => record["author"].clone(),
                Err(e) => return Err(e),
            };
            ensure!(host["id"] == host_id, "invalid_record");
            let context = answers_context(id, &self.account["id"], &host_id);
            let key = crypto(json!({}), "random_key")?["key"].clone();
            let envelope = crypto(
                json!({"key":key,"plaintext":crate::encoded(crate::canonical(&answers)?),"context":context}),
                "seal",
            )?;
            let packet = self.wrap_for(&host, &key, &context)?;
            body["answers"] = json!({"envelope":envelope,"packet":packet});
            // Private events: the server cannot read the end, so the device tells it when the
            // answers go (30 days after the end).
            if let Ok(end) = time(&view["item"]["ends_at"]) {
                body["answers_expire_at"] =
                    json!((end + chrono::Duration::days(ANSWERS_DAYS_AFTER_END)).to_rfc3339());
            }
        }
        let state = self.call(
            "PUT",
            &format!("/events/{id}/rsvp"),
            Some(body),
            BTreeMap::new(),
        )?;
        self.mark_going(id, state["approval"] != "pending")?;
        Ok(state)
    }

    /// The host's attendees: `[{id, username, status, approval, answers}]`, with each
    /// sign-up's answers opened on this device (`answers: {question id: text}`;
    /// `answers_unreadable: true` when a packet cannot be opened).
    pub fn attendees(&mut self, id: &str) -> Result<Value> {
        let mut list = self.get(&format!("/events/{id}/attendees"))?["attendees"].take();
        let me = self.account["id"].clone();
        for a in list.as_array_mut().into_iter().flatten() {
            let sealed = a["answers"].take();
            if !sealed.is_object() {
                continue;
            }
            let context = answers_context(id, &a["id"], &me);
            let opened = self
                .open_grant(&sealed["packet"], &context)
                .and_then(|key| {
                    let o = crypto(
                        json!({"key":key,"envelope":sealed["envelope"],"context":context}),
                        "open",
                    )?;
                    crate::decode_json(&o["plaintext"])
                });
            match opened {
                Ok(answers) => a["answers"] = answers,
                Err(_) => a["answers_unreadable"] = json!(true),
            }
        }
        Ok(list)
    }

    /// The host accepts or declines a pending sign-up (`decision`: accepted | declined).
    pub fn decide_signup(&mut self, id: &str, account: &str, decision: &str) -> Result<Value> {
        ensure!(
            decision == "accepted" || decision == "declined",
            "invalid_decision"
        );
        self.call(
            "PUT",
            &format!("/events/{id}/attendees/{account}"),
            Some(json!({"decision":decision})),
            BTreeMap::new(),
        )
    }

    pub fn item_notices(&mut self) -> Result<Value> {
        Ok(self.get("/items/notices")?["notices"].take())
    }

    pub fn item_notices_seen(&mut self, ids: &[String]) -> Result<Value> {
        self.post_json("/items/notices/seen", json!({"ids":ids}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn event() -> Value {
        json!({"title":"Picnic, with friends","text":"Bring food;\nand a blanket","starts_at":"2026-12-05T14:00:00+01:00","ends_at":"2026-12-05T17:30:00+01:00","timezone":"Europe/Berlin","place":{"address":"Tempelhofer Feld, Berlin","space_id":"7d1c2b3a-4e5f-4a6b-8c7d-9e0f1a2b3c4d","lat_e6":52473000,"lon_e6":13401000},"external":{"url":"https://lu.ma/abc"}})
    }

    #[test]
    fn a_project_carries_its_space_and_mentions() {
        let ok = json!({"title":"Ball pit","text":"at @xHain hack+makespace",
            "space":{"id":"f5b4a9cf-0e96-4743-a1c4-720e21359f7b","name":"xHain hack+makespace"},
            "mentions":[{"kind":"space","id":"f5b4a9cf-0e96-4743-a1c4-720e21359f7b","name":"xHain hack+makespace","area":"Berlin"},
                        {"kind":"event","id":"e1","name":"Hack night","starts_at":"2026-12-27T19:00:00+01:00"}]});
        assert!(validate_item("project", &ok).is_ok());
        for bad in [
            json!({"title":"A","text":"","space":{"id":""}}),
            json!({"title":"A","text":"","space":{"id":"s","owner":"me"}}),
            json!({"title":"A","text":"","mentions":[{"kind":"person","id":"p","name":"Noa"}]}),
            json!({"title":"A","text":"","mentions":[{"kind":"space","id":"s","name":"x".repeat(121)}]}),
            json!({"title":"A","text":"","mentions":(0..11).map(|i| json!({"kind":"space","id":i.to_string(),"name":"S"})).collect::<Vec<_>>()}),
        ] {
            assert!(validate_item("project", &bad).is_err(), "{bad}");
        }
        // Events keep their own place; a project field there is still refused.
        let mut e = event();
        e["space"] = json!({"id":"s"});
        assert!(validate_item("event", &e).is_err());
        // A hackathon instead of a space, never both.
        assert!(validate_item(
            "project",
            &json!({"title":"A","text":"","event":{"id":"e1"}})
        )
        .is_ok());
        assert!(validate_item(
            "project",
            &json!({"title":"A","text":"","starts_at":"2026-12-27"})
        )
        .is_ok());
        assert!(validate_item(
            "project",
            &json!({"title":"A","text":"","starts_at":"27.12."})
        )
        .is_err());
        assert!(validate_item(
            "project",
            &json!({"title":"A","text":"","event":{"id":"e1"},"space":{"id":"s"}})
        )
        .is_err());
    }

    #[test]
    fn items_follow_the_server_rules() {
        assert!(validate_item("event", &event()).is_ok());
        let mut e = event();
        e.as_object_mut().unwrap().remove("place");
        assert_eq!(
            validate_item("event", &e).unwrap_err().to_string(),
            "address_required"
        );
        e["online"] = json!({"url":"https://meet.example.org/a"});
        assert!(validate_item("event", &e).is_ok());
        e["online"] = json!({"url":"meet.example.org"});
        assert_eq!(
            validate_item("event", &e).unwrap_err().to_string(),
            "online_link_required"
        );
        assert!(validate_item(
            "project",
            &json!({"title":"Garden","text":"","links":[{"url":"https://example.org"}]})
        )
        .is_ok());
        assert!(validate_item("project", &json!({"title":" ","text":""})).is_err());
    }

    #[test]
    fn the_calendar_file_is_in_utc_and_escaped() {
        let view = json!({"id":"e1","kind":"event","revision":2,"author":"alice","created_at":"2026-11-28T10:00:00Z","item":event()});
        let ics = event_ics(&view).unwrap();
        assert!(ics.contains("DTSTART:20261205T130000Z\r\n"));
        assert!(ics.contains("DTEND:20261205T163000Z\r\n"));
        assert!(ics.contains("SUMMARY:Picnic\\, with friends\r\n"));
        assert!(ics.contains("Bring food\\;\\nand a blanket"));
        assert!(ics.contains("LOCATION:Tempelhofer Feld\\, Berlin\r\n"));
        assert!(ics.contains("GEO:52.473000;13.401000\r\n"));
        assert!(ics.contains("URL:https://lu.ma/abc\r\n"));
        assert!(ics.contains("SEQUENCE:2\r\n"));
        assert!(ics.contains("X-WR-TIMEZONE:Europe/Berlin"));
        assert!(ics.lines().all(|l| l.len() <= 75));
        assert_eq!(link_host("https://www.lu.ma/abc").as_deref(), Some("lu.ma"));
    }

    #[test]
    fn long_lines_fold_without_splitting_characters() {
        let line = format!("SUMMARY:{}", "ä".repeat(80));
        let folded = fold(&line);
        for part in folded.split("\r\n") {
            assert!(part.len() <= 75);
        }
        assert_eq!(folded.replace("\r\n ", "").trim_end(), line);
    }
}
