//! Data subject rights on the server: export (GDPR Art. 15 and 20) and erasure (Art. 17) of
//! everything the server holds for one identity, guest device or account. See
//! docs/legal/data-inventory.md for the table-by-table inventory and docs/specs/privacy.md for
//! the contract.
//!
//! Export returns the server's rows as JSON. End-to-end encrypted rows (contacts, peer cards,
//! private posts) stay encrypted here and are decrypted on the device, which holds the keys.
//!
//! Deletion removes every row of the identity in one transaction, queues its storage objects in
//! `object_deletions` (the worker deletes them idempotently), leaves a tombstone of the random id
//! so its other devices wipe themselves and connected people see "deleted account", writes a
//! deletion log without personal data and emails a confirmation to an account's address.
use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    limits::{self, Subject, Window},
    security,
    state::{Account, AppState},
};
use axum::{
    extract::Path, extract::State, http::HeaderMap, routing::get, routing::post, Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Map, Value};
use sqlx::PgConnection;

/// Version of the server export document (`docs/specs/privacy.md` "Export schema").
pub const EXPORT_VERSION: u32 = 1;
/// Exports per identity: a few per hour, at most 10 a day. An export reads every table.
pub const EXPORT_WINDOW: Window = Window::new(Some(2), Some(5), Some(10));
/// Deletion attempts per identity (re-authentication failures also count in `auth_throttle`).
pub const DELETE_WINDOW: Window = Window::new(Some(5), Some(20), None);
/// How long tombstones and peer removals are kept (moderation holds last as long as the
/// restriction they carry).
pub const TOMBSTONE_DAYS: i64 = 90;
/// Deletion log entries (no personal data) are kept for one year.
pub const DELETION_LOG_DAYS: i64 = 365;
/// Decided reports (and their evidence) are kept for the DSA Art. 20 complaint window of six
/// months after the decision; nothing in German or EU law requires longer.
pub const REPORT_DAYS: i64 = 183;
/// Guest device identities whose device has not connected for this long are deleted.
pub const GUEST_INACTIVE_DAYS: i64 = 90;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/me/export", get(export))
        .route("/me/delete/options", post(delete_options))
        .route("/me/delete/email-code", post(delete_email_code))
        .route("/me/delete", post(delete))
        .route("/accounts/{id}/deleted", get(deleted))
}

/// Tables a migration on another branch may not have created yet.
async fn exists(conn: &mut PgConnection, table: &str) -> Result<bool> {
    Ok(sqlx::query_scalar("SELECT to_regclass($1) IS NOT NULL")
        .bind(table)
        .fetch_one(conn)
        .await?)
}
async fn rows(conn: &mut PgConnection, sql: &str, id: &str) -> Result<Value> {
    Ok(sqlx::query_scalar::<_, Value>(&format!(
        "SELECT coalesce(json_agg(t),'[]'::json) FROM ({sql}) t"
    ))
    .bind(id)
    .fetch_one(conn)
    .await?)
}

/// What the server keeps or sees about the identity besides the rows above.
fn metadata_notes(guest: bool) -> Value {
    let mut notes = vec![
        "Your random identity id and public keys (in 'identity').",
        "While a device is connected: its IP address, used in memory and as a hashed rate-limit key that expires within 24 hours. IP addresses are not stored in the database or logged.",
        "For every chat message you send: the conversation, the sender, the time, the size and the sequence number. The message itself is end-to-end encrypted and deleted from the server 30 days after sending.",
        "For chat files and private post media: the size and chunk count of the encrypted file. Chat files are deleted once every recipient device has them, after 30 days at the latest.",
        "Who is connected to whom ('connections') and which conversations a device belongs to ('conversations').",
        "Rate-limit counters keyed by your id or a hash of your email, for up to 24 hours.",
    ];
    if !guest {
        notes.push("Your email address and username (in 'identity'), and the times of key releases to your devices, with up to 120 characters of the app's user agent ('key_releases'), kept 90 days.");
        notes.push("For private posts: the author, the time, the size, the audience kind and the key version, not the content.");
    }
    json!(notes)
}

/// What the export leaves out on purpose, and why (the same list for everyone: it says nothing
/// about whether such an entry exists).
pub const LEFT_OUT: &[(&str, &str)] = &[
    ("Keys, passwords and codes", "Password check values, login codes, session, push and link tokens and server-side secrets would let someone else into your account. The export says that they exist, not what they are."),
    ("Other people's data", "What others wrote or shared belongs to them. Who reported something, and reports that could tell you who made them (about a message or a message request), are never included."),
    ("Reports nobody has decided yet", "You are told when a decision is made. Until then the person who reported is protected."),
    ("Internal moderation notes", "The moderation log lists decisions and their time, not who on our team made them, their notes or when someone looked at a case: these can identify people who reported something."),
    ("Checks for child abuse material and requests from authorities", "The law can forbid us to tell you about these, so this export never says whether any exist. You can ask us by email."),
    ("Questions about a profile photo", "You see the overall result, not who was asked or what they answered. Your own answers about others are included."),
    ("Invoices, card and bank details", "We don't have them. Stripe (web) or Apple (app) sold you the plan and keeps them."),
    ("Removal requests sent with the public form", "Anyone can type any email address there, so we can't tell that a request is yours. Ask us by email."),
    ("Problem reports", "They are stored without your account, so we can't find yours."),
];

async fn export(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::session(&s, &h).await?;
    limits::check(
        &s,
        &[Subject {
            scope: "export",
            who: &a.id,
            window: &EXPORT_WINDOW,
        }],
        "export_rate_limited",
    )
    .await?;
    let mut conn = s.pool.acquire().await?;
    Ok(Json(export_document(&mut conn, &a).await?))
}

/// Everything the server holds for one identity, as the export document (also what a legal
/// hold preserves when a held account is deleted, legal.rs).
pub async fn export_document(c: &mut PgConnection, a: &Account) -> Result<Value> {
    let id = a.id.as_str();
    let guest = a.anonymous();
    let mut out = Map::new();
    out.insert("schema".into(), json!("socialhub.server-export"));
    out.insert("version".into(), json!(EXPORT_VERSION));
    out.insert(
        "generated_at".into(),
        json!(chrono::Utc::now().to_rfc3339()),
    );
    out.insert(
        "identity".into(),
        json!({"kind": if guest {"guest"} else {"account"}, "id": a.id, "email": a.email, "username": a.username,
            "created_at": a.created_at.to_rfc3339(), "plan": a.plan, "profile_status": a.profile_status,
            "public_profile": a.public_profile, "share_met_history": a.share_met_history,
            "listed_in_people": a.discovery_listed, "message_requests_open": a.message_requests_open,
            "language": a.language, "contact_discovery": a.contact_discovery,
            "public_keys": {"auth": a.auth_public_key, "signing": a.signing_public_key, "receiving": a.receiving_public_key, "pq": a.pq_identity},
            "key_bundle": a.bundle}),
    );
    let sections: &[(&str, &str)] = &[
        ("sessions", "SELECT expires_at FROM login_sessions WHERE account_id=$1 ORDER BY expires_at"),
        ("signed_in_devices", "SELECT id, platform, created_at, last_seen_at, signed_out_at, paused_at FROM account_devices WHERE account_id=$1 ORDER BY created_at"),
        ("security_alerts", "SELECT kind, platform, method, notified, created_at FROM security_events WHERE account_id=$1 ORDER BY created_at"),
        ("passkeys", "SELECT id AS credential_id, sign_count, verified, (wrapper IS NOT NULL) AS has_key_wrapper FROM passkeys WHERE account_id=$1"),
        ("authenticator", "SELECT (secret IS NOT NULL) AS enabled FROM account_authenticators WHERE account_id=$1"),
        ("devices", "SELECT device_id, adapter, (claimed_by IS NOT NULL) AS claimed FROM device_packages WHERE account_id=$1"),
        ("key_releases", "SELECT method, outcome, client, created_at FROM key_material_audit WHERE account_id=$1 ORDER BY created_at"),
        ("encrypted_records", "SELECT id, purpose, revision, seq, deleted, updated_at, envelope FROM encrypted_records WHERE owner_id=$1 ORDER BY seq"),
        ("connections", "SELECT c.peer_id, p.username AS peer_username, c.active, c.min_met_version, c.min_close_version, c.request_id FROM connections c LEFT JOIN accounts p ON p.id=c.peer_id WHERE c.owner_id=$1"),
        ("connection_requests", "SELECT id, sender_id, recipient_id, CASE WHEN state='rejected' AND sender_id=$1 THEN 'pending' ELSE state END AS state, CASE WHEN state='rejected' AND sender_id=$1 THEN NULL ELSE decided_at END AS decided_at, created_at, CASE WHEN sender_id=$1 THEN 'sent' ELSE 'received' END AS direction FROM connection_requests WHERE sender_id=$1 OR recipient_id=$1"),
        ("data_requests", "SELECT id, kind, message, email, status, answer, created_at, answered_at FROM data_requests WHERE account_id=$1 ORDER BY created_at"),
        ("connection_codes", "SELECT expires_at, one_use, uses FROM connection_codes WHERE issuer_id=$1"),
        ("qr_signing_keys", "SELECT key_id, device_id, public_key, created_at, expires_at, revoked_at FROM qr_signing_keys WHERE account_id=$1 ORDER BY created_at"),
        ("qr_redemptions", "SELECT code_expires_at, one_use, uses FROM qr_redemptions WHERE issuer_id=$1"),
        ("peer_removals", "SELECT peer_id, removed_at FROM peer_removals WHERE owner_id=$1"),
        ("private_profile", "SELECT version, updated_at, packet FROM private_profiles WHERE owner_id=$1"),
        ("peer_cards_sent", "SELECT peer_id, version, updated_at, packet FROM peer_cards WHERE owner_id=$1"),
        ("peer_cards_received", "SELECT owner_id AS from_id, version, updated_at, packet FROM peer_cards WHERE peer_id=$1"),
        ("followers_count", "SELECT count(*) AS n FROM follow_edges WHERE peer_id=$1"),
        ("audiences", "SELECT id, kind, version FROM audience_epochs WHERE owner_id=$1 ORDER BY kind, version"),
        ("posts", "SELECT p.id, p.kind, p.revision, p.parent_id, p.root_id, p.visibility, p.status, p.created_at, p.scheduled_at, p.deleted_at, p.header, p.payload, p.wrapped_key, p.epoch_id, p.moderation, (SELECT coalesce(json_agg(m.object_id),'[]'::json) FROM post_media m WHERE m.post_id=p.id) AS media FROM posts p WHERE p.author_id=$1 ORDER BY p.sequence"),
        ("post_edit_history", "SELECT v.post_id, v.revision, v.version_at, v.record FROM post_edit_history v JOIN posts p ON p.id=v.post_id WHERE p.author_id=$1 ORDER BY p.sequence, v.revision"),
        ("likes", "SELECT post_id, created_at FROM post_likes WHERE account_id=$1"),
        ("poll_votes", "SELECT post_id, answers FROM post_poll_votes WHERE account_id=$1"),
        ("hidden_posts", "SELECT post_id, created_at FROM post_hides WHERE account_id=$1"),
        ("events", "SELECT id, title, description, starts_at, ends_at, external_url FROM events WHERE owner_id=$1"),
        ("event_attendance", "SELECT event_id FROM event_attendance WHERE account_id=$1"),
        ("event_rsvps", "SELECT post_id, status, updated_at FROM event_rsvps WHERE account_id=$1"),
        ("event_guest_joins", "SELECT post_id, joined_at, let_in FROM event_guest_joins WHERE account_id=$1"),
        ("event_joining", "SELECT post_id, who, allowance, rush_until FROM event_joining WHERE post_id IN (SELECT id FROM posts WHERE author_id=$1)"),
        ("event_guest_joins", "SELECT post_id, joined_at FROM event_guest_joins WHERE account_id=$1"),
        ("event_joining", "SELECT j.post_id, j.who, j.allowance, j.rush_until FROM event_joining j JOIN posts p ON p.id=j.post_id WHERE p.author_id=$1"),
        ("event_checkins", "SELECT event_id, checked_in_at, ends_at FROM event_checkins WHERE account_id=$1"),
        ("event_invites_received", "SELECT post_id, created_at FROM post_invites WHERE recipient_id=$1"),
        ("item_notices", "SELECT post_id, kind, title, created_at, seen_at FROM item_notices WHERE account_id=$1 ORDER BY created_at"),
        ("spaces", "SELECT id, title, category, description, address, hours, city, lat_e6, lon_e6, interests, created_at FROM spaces WHERE owner_id=$1"),
        ("space_saves", "SELECT space_id, created_at FROM space_saves WHERE account_id=$1"),
        // Communities (docs/specs/community-spaces-and-membership.md): memberships, privacy
        // choices and requests with the answers this account gave.
        ("communities_owned", "SELECT id, title, join_mode, questions, history_policy, created_at FROM communities WHERE owner_id=$1"),
        ("community_memberships", "SELECT community_id, state, role, hidden, admitted_at, ended_at FROM community_members WHERE account_id=$1"),
        ("community_join_requests", "SELECT id, community_id, state, answers, created_at, decided_at FROM community_join_requests WHERE account_id=$1"),
        ("media", "SELECT id, purpose, conversation_id, size, chunk_count, status, created_at, completed_at, expires_at FROM media_objects WHERE owner_id=$1 ORDER BY created_at"),
        ("attachments", "SELECT id, purpose, conversation_id, size, status, created_at, expires_at FROM attachments WHERE owner_id=$1 ORDER BY created_at"),
        ("conversations", "SELECT m.conversation_id, c.kind, m.active, m.role, (c.owner_id=$1) AS created_by_you, (SELECT count(*) FROM conversation_members x WHERE x.conversation_id=m.conversation_id) AS members FROM conversation_members m JOIN conversations c ON c.id=m.conversation_id WHERE m.account_id=$1"),
        ("reply_reminders", "SELECT delay_minutes, updated_at FROM reply_reminder_settings WHERE account_id=$1"),
        ("reply_reminder_state", "SELECT conversation_id, notified_sequence, held_sequence FROM reply_reminder_state WHERE account_id=$1"),
        ("reminder_wakes", "SELECT id, due_at, sent_at FROM reminder_wakes WHERE account_id=$1 ORDER BY due_at"),
        ("chat_deletions", "SELECT conversation_id, through_sequence, deleted_at FROM chat_deletions WHERE account_id=$1"),
        // Delivered/read receipts: sealed for the chat, so only when each device last updated one.
        ("chat_receipts", "SELECT conversation_id, device_id, updated_at FROM chat_receipts WHERE account_id=$1 ORDER BY updated_at"),
        // Media sync (docs/specs/media-sync.md): this account's devices and which chat objects
        // each one already downloaded.
        ("media_devices", "SELECT device_id, native, first_seen, last_seen FROM media_devices WHERE account_id=$1 ORDER BY first_seen"),
        ("media_acks", "SELECT object_id, device_id, acked_at FROM media_acks WHERE account_id=$1 ORDER BY acked_at"),
        ("push_subscriptions", "SELECT id, endpoint, created_at, last_sent_at FROM push_subscriptions WHERE account_id=$1"),
        ("calls", "SELECT k.id, k.conversation_id, (k.caller_id=$1) AS you_called, k.media, k.created_at, k.answered_at, k.ended_at, k.end_reason FROM calls k JOIN conversation_members m ON m.conversation_id=k.conversation_id AND m.account_id=$1 ORDER BY k.created_at"),
        ("voip_tokens", "SELECT platform, environment, created_at FROM voip_tokens WHERE account_id=$1"),
        ("alert_tokens", "SELECT platform, environment, created_at FROM alert_tokens WHERE account_id=$1"),
        ("notification_keys", "SELECT device_id, created_at FROM notification_keys WHERE account_id=$1"),
        ("notification_settings", "SELECT messages, groups, calls, likes, comments, updated_at FROM notification_settings WHERE account_id=$1"),
        ("chat_mutes", "SELECT conversation_id, until FROM chat_mutes WHERE account_id=$1"),
        ("profile_link", "SELECT version, created_at FROM invite_links WHERE owner_id=$1"),
        ("link_chats_started", "SELECT owner_id, link_version, created_at FROM link_chats WHERE sender_id=$1"),
        ("link_chats_received", "SELECT sender_id, link_version, created_at FROM link_chats WHERE owner_id=$1"),
        ("group_join_requests", "SELECT conversation_id, state, created_at FROM group_join_requests WHERE account_id=$1"),
        ("group_invite_links_created", "SELECT conversation_id, version, expires_at, max_joins, joins, created_at FROM group_invite_links WHERE created_by=$1"),
        ("email_settings", "SELECT connection_requests, message_requests, plan_reminders, updated_at FROM email_settings WHERE account_id=$1"),
        // Message requests: the sealed text stays sealed (only your devices can open it); a
        // request you sent that was declined reads as pending, as it does in the app.
        ("message_requests", "SELECT id, sender_id, recipient_id, intro IS NOT NULL AS with_private_name_and_picture, CASE WHEN state='declined' AND sender_id=$1 THEN 'pending' ELSE state END AS state, chat_id, created_at, CASE WHEN state='declined' AND sender_id=$1 THEN NULL ELSE decided_at END AS decided_at, CASE WHEN sender_id=$1 THEN 'sent' ELSE 'received' END AS direction, CASE WHEN sender_id=$1 THEN sender_copy ELSE message END AS sealed_message FROM message_requests WHERE sender_id=$1 OR recipient_id=$1"),
        ("blocks", "SELECT blocked_id, created_at FROM account_blocks WHERE blocker_id=$1"),
        ("chat_messages_on_server", "SELECT conversation_id, kind, created_at, expires_at, length(packet::text) AS bytes FROM chat_messages WHERE sender_id=$1 ORDER BY created_at"),
        // Device-owned history (docs/specs/chat-history.md): metadata only; backups stay sealed.
        ("chat_send_log", "SELECT conversation_id, kind, sequence, created_at, expires_at FROM chat_send_log WHERE sender_id=$1 ORDER BY created_at"),
        ("chat_deliveries_pending", "SELECT d.message_id, d.device_id, m.created_at FROM chat_deliveries d JOIN chat_messages m ON m.id=d.message_id WHERE d.account_id=$1 AND d.acked_at IS NULL"),
        ("chat_backup", "SELECT b.published_at, b.covered_through, x.size AS bytes, x.with_media, cardinality(b.media_blob_ids) AS media_files, (SELECT coalesce(sum(m.size),0)::bigint FROM chat_blobs m WHERE m.id = ANY(b.media_blob_ids)) AS media_bytes FROM chat_backups b JOIN chat_blobs x ON x.id=b.blob_id WHERE b.account_id=$1"),
        ("chat_backup_local_confirmation", "SELECT covered_through, updated_at FROM chat_backup_coverage WHERE account_id=$1"),
        ("history_transfers", "SELECT id, platform, status, created_at, expires_at FROM history_transfers WHERE account_id=$1"),
        ("reports_filed", "SELECT id, target_kind, target_id, reason, category, note, status, decision, review_requested_at, created_at, decided_at FROM reports WHERE reporter_id=$1"),
        // Reports about you: never who reported or their note (Art. 15(4): rights of others).
        // Only decided ones about a post or the profile, without the time of the report: only its
        // recipient can report a message or a message request, so listing one names the reporter.
        ("reports_about_you", "SELECT id, target_kind, target_id, reason, status, decision, decided_at FROM reports WHERE subject_id=$1 AND decided_at IS NOT NULL AND target_kind IN ('post','profile')"),
        ("daily_usage", "SELECT day, connections, profile_views FROM anonymous_daily_usage WHERE device_id=$1"),
        ("account_details", "SELECT last_seen_at, second_factor, recovery_prompt_shown, username_changed_at, expires_at FROM accounts WHERE id=$1"),
        ("former_usernames", "SELECT username, held_until FROM username_holds WHERE account_id=$1 ORDER BY held_until"),
        // Only a keyed hash is stored, so the address itself can't be listed.
        ("former_emails", "SELECT last_used_at FROM former_emails WHERE account_id=$1 ORDER BY last_used_at"),
        ("new_device_protection", "SELECT gated_at FROM account_device_gate WHERE account_id=$1"),
        ("backup_codes", "SELECT count(*) AS unused FROM account_backup_codes WHERE account_id=$1"),
        // Paid plans (docs/specs/subscriptions.md). Invoices are with the seller (Stripe, Apple).
        ("subscriptions", "SELECT subscription_id, source AS sold_by, plan, billing_interval, status, anchor AS billing_anchor, current_period_start, current_period_end, cancel_at_period_end, last_payment, updated_at FROM billing_subscriptions WHERE account_id=$1 ORDER BY current_period_start"),
        ("stripe_customer", "SELECT customer_id, created_at FROM billing_customers WHERE account_id=$1"),
        ("payment_references", "SELECT billing_ref AS sent_to_stripe, apple_token AS sent_to_apple, created_at FROM billing_refs WHERE account_id=$1"),
        // Cross-posts to other networks (docs/specs/crossposting.md).
        ("crossposts", "SELECT post_id, service, label AS channel, channel_id, organization_id, mode, status, message, remote_id, remote_url, due_at, attempts, created_at, updated_at FROM crossposts WHERE author_id=$1 ORDER BY created_at"),
        // Scheduled posts are in 'posts' (scheduled_at). The text of a scheduled message is sealed
        // for the sender's own devices.
        ("scheduled_messages", "SELECT id, chat_id, status, due_at, created_at, expires_at, message_id, sender_copy AS sealed_message FROM scheduled_messages WHERE sender_id=$1 ORDER BY due_at"),
        ("scheduled_post_allowance", "SELECT id AS post_id, created_at FROM scheduled_post_creations WHERE author_id=$1 ORDER BY created_at"),
        ("scheduled_post_charges", "SELECT post_id, metric, period, period_start, amount FROM scheduled_post_charges WHERE account_id=$1 ORDER BY period_start"),
        ("quota_charged_ahead", "SELECT object_id, metric, amount, created_at FROM quota_prepaid WHERE account_id=$1 ORDER BY created_at"),
        ("contact_invites", "SELECT expires_at, (request_id IS NOT NULL) AS used FROM contact_invites WHERE owner_id=$1 ORDER BY expires_at"),
        ("event_invites_sent", "SELECT i.post_id, i.recipient_id, i.created_at FROM post_invites i JOIN posts p ON p.id=i.post_id WHERE p.author_id=$1"),
        ("event_settings", "SELECT e.post_id, e.approval, e.answers_required, e.place FROM event_settings e JOIN posts p ON p.id=e.post_id WHERE p.author_id=$1"),
        ("private_post_links", "SELECT l.post_id, l.created_at FROM post_share_links l JOIN posts p ON p.id=l.post_id WHERE p.author_id=$1"),
        ("short_links", "SELECT code, kind, target_id, created_at FROM short_links WHERE target_id=$1 OR target_id IN (SELECT id FROM posts WHERE author_id=$1) OR target_id IN (SELECT id FROM spaces WHERE owner_id=$1)"),
        ("private_post_audience_links", "SELECT peer_id, created_at FROM audience_links WHERE owner_id=$1"),
        ("call_participation", "SELECT call_id, video, joined_at, left_at FROM call_participants WHERE account_id=$1 ORDER BY joined_at"),
        ("ai_checks", "SELECT object_id, score, ai, checked_at FROM media_ai_checks WHERE owner_id=$1 ORDER BY checked_at"),
        ("photo_questions_answered", "SELECT subject_id, answer FROM profile_photo_questions WHERE voter_id=$1 AND answer IS NOT NULL"),
        ("community_rules_set", "SELECT m.community_id, m.enabled, m.moderators_only, m.messages_per_minute, m.cloud_scope, m.cloud_rules FROM community_moderation_policies m JOIN communities c ON c.id=m.community_id WHERE c.owner_id=$1"),
        ("community_chats_joining", "SELECT conversation_id, admitted_at, created_at FROM community_channel_adds WHERE account_id=$1"),
        ("community_history_requests", "SELECT community_id, conversation_id, state, created_at, expires_at FROM community_history_grants WHERE account_id=$1 ORDER BY created_at"),
        ("community_media_sent", "SELECT community_id, sent_at, items FROM community_media_sends WHERE account_id=$1 ORDER BY sent_at"),
        // Decisions of people about this account: an allowlist, so a new kind of entry stays out
        // until someone decides it is safe to show (LEFT_OUT says what is missing).
        ("moderation_log", "SELECT at, action, target_kind FROM moderator_audit WHERE account_id=$1 AND ((action='decide' AND target_kind IN ('post','appeal')) OR action IN ('strike_remove','lift','extend')) ORDER BY at"),
    ];
    for (name, sql) in sections {
        out.insert((*name).into(), rows(c, sql, id).await?);
    }
    // Moderation tables from the posting branch, when present.
    let optional: &[(&str, &str, &str)] = &[
        ("strikes", "strikes", "SELECT id, post_id, category, reason, source, created_at, expires_at, revoked_at, revoked_note FROM strikes WHERE account_id=$1"),
        ("rejected_attempts", "rejected_attempts", "SELECT post_id, category, created_at, strike_id FROM rejected_attempts WHERE account_id=$1 ORDER BY created_at"),
        ("moderation_notices", "moderation_notices", "SELECT id, kind, post_id, category, reason, strike_id, created_at, seen_at, emailed_at, pushed_at FROM moderation_notices WHERE account_id=$1 ORDER BY created_at"),
        ("appeals", "appeals", "SELECT id, post_id, strike_id, freeze_id, note, status, decision, created_at, decided_at FROM appeals WHERE account_id=$1"),
        ("freezes", "account_freezes", "SELECT id, category, created_at, lifted_at FROM account_freezes WHERE account_id=$1 ORDER BY created_at"),
        ("restrictions", "account_restrictions", "SELECT public_posts_until, suspended_until, updated_at FROM account_restrictions WHERE account_id=$1"),
        ("rejected_posts", "rejected_posts", "SELECT id, header, payload, category, verdict, created_at, rejected_at FROM rejected_posts WHERE account_id=$1"),
        ("profile_images", "profile_images", "SELECT kind, objects, ai_generated, ai, crop, version, updated_at FROM profile_images WHERE account_id=$1"),
        ("profile_pictures", "profile_pictures", "SELECT id, kind, set_at, retired_at, objects, encrypted, ai, visibility FROM profile_pictures WHERE account_id=$1 ORDER BY set_at"),
        ("profile_picture_likes", "profile_picture_likes", "SELECT picture_id, created_at FROM profile_picture_likes WHERE account_id=$1"),
        ("image_checks", "image_checks", "SELECT kind, sha256s, ok, result, created_at FROM image_checks WHERE account_id=$1"),
        // Plan quotas and the launch promo (docs/specs/subscriptions.md).
        ("quota_usage", "quota_usage", "SELECT metric, period, period_start, used FROM quota_usage WHERE account_id=$1 ORDER BY period_start, metric, period"),
        ("launch_promo", "promo_grants", "SELECT granted_at, expires_at FROM promo_grants WHERE account_id=$1"),
        ("interest_checks", "interest_checks", "SELECT kind, tag_sha256, ok, category, tag, created_at FROM interest_checks WHERE account_id=$1"),
        ("profile_verification", "profile_verifications", "SELECT image_sha256, method, verified_at, expires_at FROM profile_verifications WHERE account_id=$1"),
        ("previous_private_image", "previous_private_images", "SELECT image_sha256, verification->'verified_at' AS verified_at, saved_at, expires_at FROM previous_private_images WHERE account_id=$1"),
    ];
    for (name, table, sql) in optional {
        if exists(c, table).await? {
            out.insert((*name).into(), rows(c, sql, id).await?);
        }
    }
    out.insert(
        "following".into(),
        rows(
            c,
            "SELECT f.peer_id, p.username FROM follow_edges f LEFT JOIN accounts p ON p.id=f.peer_id WHERE f.owner_key=$1",
            &security::follower_key(id),
        )
        .await?,
    );
    if let Some(email) = &a.email {
        out.insert(
            "signup_approved".into(),
            rows(
                c,
                "SELECT added_at FROM signup_allowed WHERE email_key=$1",
                &security::email_key(email),
            )
            .await?,
        );
    }
    out.insert("metadata_kept".into(), metadata_notes(guest));
    out.insert(
        "left_out".into(),
        LEFT_OUT
            .iter()
            .map(|(what, why)| json!({"what": what, "why": why}))
            .collect(),
    );
    Ok(Value::Object(out))
}

/// What a deletion needs: guests confirm on the device; accounts re-authenticate with a passkey
/// (options returned here), their authenticator app or an email code.
async fn delete_options(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::session(&s, &h).await?;
    if a.anonymous() {
        return Ok(Json(json!({"kind":"guest","methods":["confirm"]})));
    }
    let mut methods = vec![];
    let mut passkey = Value::Null;
    if let Some(options) = crate::passkeys::reauth_options(&s, &a, "account-delete").await? {
        methods.push("passkey");
        passkey = options;
    }
    let mut conn = s.pool.acquire().await?;
    if crate::authenticator::enrolled(&mut conn, &a.id).await? {
        methods.push("authenticator");
    }
    methods.push("email");
    Ok(Json(
        json!({"kind":"account","methods":methods,"passkey":passkey,"email":a.email}),
    ))
}

/// An email code to confirm a deletion, for accounts without a passkey or authenticator app.
async fn delete_email_code(State(s): State<AppState>, h: HeaderMap) -> Result<Json<Value>> {
    let a = security::current(&s, &h).await?;
    let email = a.email.clone().ok_or_else(ApiError::unavailable)?;
    security::rate(&s, &format!("delete-code:{}", a.id), 3).await?;
    let live: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM email_verifications WHERE email=$1 AND expires_at>now() AND NOT used",
    )
    .bind(&email)
    .fetch_one(&s.pool)
    .await?;
    if live >= 5 {
        return Err(ApiError::new(429, "rate_limited"));
    }
    let id = security::uid();
    let code = {
        use rand::Rng;
        format!("{:06}", rand::thread_rng().gen_range(0..1_000_000))
    };
    let purpose = crate::key_release::EmailPurpose::Delete;
    sqlx::query("INSERT INTO email_verifications(id,email,verifier,expires_at,attempts,used,purpose)VALUES($1,$2,$3,now()+interval '10 minutes',0,false,$4)")
        .bind(&id).bind(&email).bind(purpose.verifier(&id, &code)).bind(purpose.as_str()).execute(&s.pool).await?;
    let lang = crate::i18n::of(&a);
    let message = crate::email::code(
        lang,
        &s.settings.product_name,
        crate::email::Code::Delete,
        &code,
    );
    crate::email::deliver(
        &s,
        &email,
        &message,
        &format!("delete-code-{id}"),
        json!({}),
    )
    .await?;
    Ok(Json(json!({"verification_id":id})))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct DeleteRequest {
    /// Must be "DELETE": a guard against a stray request.
    confirm: String,
    #[serde(default)]
    method: Option<String>,
    #[serde(default)]
    code: Option<String>,
    #[serde(default)]
    verification_id: Option<String>,
    #[serde(default)]
    passkey: Option<Value>,
}

async fn reauthenticate(s: &AppState, a: &Account, d: &DeleteRequest) -> Result<()> {
    let throttle = format!("account-delete:{}", a.id);
    crate::key_release::check(s, &throttle).await?;
    let outcome = match d.method.as_deref() {
        Some("passkey") => {
            let body = d
                .passkey
                .as_ref()
                .ok_or_else(|| ApiError::invalid("passkey_required"))?;
            let mut tx = s.pool.begin().await?;
            match crate::passkeys::reauth_finish(&mut tx, body, "account-delete", &s.settings).await
            {
                Ok(owner) if owner == a.id => {
                    tx.commit().await?;
                    Ok(())
                }
                Ok(_) => Err(ApiError::new(403, "wrong_account")),
                Err(e) => Err(e),
            }
        }
        Some("authenticator") => {
            let code = d.code.as_deref().unwrap_or("");
            crate::authenticator::verify(s, &a.id, code).await
        }
        Some("email") => {
            let email = a.email.as_deref().ok_or_else(ApiError::unavailable)?;
            let id = d.verification_id.as_deref().unwrap_or("");
            crate::key_release::verify_code(
                s,
                id,
                email,
                d.code.as_deref().unwrap_or(""),
                &[crate::key_release::EmailPurpose::Delete],
            )
            .await?;
            let mut conn = s.pool.acquire().await?;
            crate::key_release::consume(&mut conn, id).await
        }
        _ => Err(ApiError::new(403, "reauthentication_required")),
    };
    if outcome.is_err() {
        crate::key_release::fail(s, &throttle).await?;
    }
    outcome
}

async fn delete(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<DeleteRequest>,
) -> Result<Json<Value>> {
    let a = security::session(&s, &h).await?;
    limits::check(
        &s,
        &[Subject {
            scope: "account-delete",
            who: &a.id,
            window: &DELETE_WINDOW,
        }],
        "delete_rate_limited",
    )
    .await?;
    if d.confirm != "DELETE" {
        return Err(ApiError::invalid("confirmation_required"));
    }
    if !a.anonymous() {
        reauthenticate(&s, &a, &d).await?;
    }
    let report = erase(&s, &a.id).await?;
    // Objects outside the transaction; anything left is retried by the worker.
    let objects = drain_objects(&s, 500).await?;
    if let Some(email) = &a.email {
        // The account is gone; a failed email must not undo or fail the deletion.
        let lang = crate::i18n::of(&a);
        let _ = send_confirmation(&s, lang, email, a.username.as_deref().unwrap_or("")).await;
    }
    Ok(Json(
        json!({"deleted":true,"kind":report["kind"],"rows":report["rows"],"objects_deleted_now":objects}),
    ))
}

/// Public: whether an identity was deleted (its own devices ask after a failed sign-in).
async fn deleted(State(s): State<AppState>, Path(id): Path<String>) -> Result<Json<Value>> {
    security::opaque_id(&id)?;
    security::rate(&s, &format!("tombstone:{id}"), 30).await?;
    let gone: bool =
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM account_tombstones WHERE id=$1)")
            .bind(&id)
            .fetch_one(&s.pool)
            .await?;
    Ok(Json(json!({"deleted":gone})))
}

/// Run one statement for the identity and count its rows under `name`.
async fn step(
    tx: &mut PgConnection,
    counts: &mut Map<String, Value>,
    name: &str,
    sql: &str,
    id: &str,
) -> Result<()> {
    let n = sqlx::query(sql)
        .bind(id)
        .execute(&mut *tx)
        .await?
        .rows_affected();
    if n > 0 {
        let prev = counts.get(name).and_then(Value::as_u64).unwrap_or(0);
        counts.insert(name.into(), json!(prev + n));
    }
    Ok(())
}

/// Delete everything the server holds for one identity, in one transaction. Idempotent: an
/// identity that is already gone returns `{"kind":"absent"}` without error.
pub async fn erase(s: &AppState, id: &str) -> Result<Value> {
    let mut tx = s.pool.begin().await?;
    let Some(a): Option<Account> = sqlx::query_as("SELECT * FROM accounts WHERE id=$1 FOR UPDATE")
        .bind(id)
        .fetch_optional(&mut *tx)
        .await?
    else {
        return Ok(json!({"kind":"absent","rows":{}}));
    };
    let kind = if a.anonymous() { "guest" } else { "account" };
    let mut counts = Map::new();
    let c = &mut *tx;
    // A legal hold (legal.rs) keeps a copy of what this deletion removes until the hold ends.
    let held = crate::legal::preserve_before_erase(c, &a).await?;

    // 0. Group chats with other members stay open: another member becomes their creator and
    //    admin first (docs/specs/group-chats.md), so only direct chats close below.
    crate::community::lock_owned(c, id).await?;
    crate::chat::hand_over_groups(c, id).await?;
    crate::community::hand_over(c, id).await?;

    // 1. Storage objects to delete after commit: own media chunks and files, and everything in
    //    the conversations this identity created (they close with it).
    sqlx::query(
        "INSERT INTO object_deletions(key)
         SELECT 'media-' || m.id || '-' || lpad(i::text, 6, '0')
           FROM media_objects m, generate_series(0, m.chunk_count - 1) i
          WHERE m.status <> 'expired' AND (m.owner_id=$1 OR m.conversation_id IN (SELECT id FROM conversations WHERE owner_id=$1))
         UNION
         SELECT a.id FROM attachments a
          WHERE a.status <> 'expired' AND (a.owner_id=$1 OR a.conversation_id IN (SELECT id FROM conversations WHERE owner_id=$1))
         ON CONFLICT DO NOTHING",
    )
    .bind(id)
    .execute(&mut *c)
    .await?;
    // Cloud backups and history transfers (docs/specs/chat-history.md): every chunk object.
    sqlx::query(
        "INSERT INTO object_deletions(key)
         SELECT 'history-' || b.id || '-' || i FROM chat_blobs b, generate_series(0, cardinality(b.chunk_digests) - 1) i
          WHERE b.owner_id=$1
         ON CONFLICT DO NOTHING",
    )
    .bind(id)
    .execute(&mut *c)
    .await?;
    if exists(c, "profile_images").await? {
        // Public profile images and backgrounds are plain objects; private ones are media
        // objects (above).
        sqlx::query("INSERT INTO object_deletions(key) SELECT unnest(objects) FROM profile_images WHERE account_id=$1 AND kind IN ('public','background') ON CONFLICT DO NOTHING")
            .bind(id)
            .execute(&mut *c)
            .await?;
    }
    if exists(c, "profile_pictures").await? {
        // Past public (or revealed) pictures are plain objects too.
        sqlx::query("INSERT INTO object_deletions(key) SELECT unnest(objects) FROM profile_pictures WHERE account_id=$1 AND NOT encrypted ON CONFLICT DO NOTHING")
            .bind(id)
            .execute(&mut *c)
            .await?;
    }

    // 2. Conversations this identity created close: their messages, keys, files and members.
    let own = "SELECT id FROM conversations WHERE owner_id=$1";
    let epochs = format!("SELECT id FROM chat_epochs WHERE conversation_id IN ({own})");
    step(
        c,
        &mut counts,
        "archive_grants",
        &format!("DELETE FROM archive_grants WHERE epoch_id IN ({epochs}) OR recipient_id=$1"),
        id,
    )
    .await?;
    // Chat reminder state: this identity's own, and everyone's for chats that close.
    step(
        c,
        &mut counts,
        "reply_reminder_state",
        &format!(
            "DELETE FROM reply_reminder_state WHERE conversation_id IN ({own}) OR account_id=$1"
        ),
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "chat_deletions",
        &format!("DELETE FROM chat_deletions WHERE conversation_id IN ({own}) OR account_id=$1"),
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "chat_receipts",
        &format!("DELETE FROM chat_receipts WHERE conversation_id IN ({own}) OR account_id=$1"),
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "media_acks",
        "DELETE FROM media_acks WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "media_devices",
        "DELETE FROM media_devices WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "reply_reminder_settings",
        "DELETE FROM reply_reminder_settings WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "reminder_wakes",
        "DELETE FROM reminder_wakes WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "push_subscriptions",
        "DELETE FROM push_subscriptions WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "call_signals",
        "DELETE FROM call_signals WHERE recipient_id=$1 OR sender_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "calls",
        &format!("DELETE FROM calls WHERE conversation_id IN ({own}) OR caller_id=$1"),
        id,
    )
    .await?;
    // Traces in other people's calls and chats, and codes this identity showed.
    for (name, sql) in [
        (
            "call_participants",
            "DELETE FROM call_participants WHERE account_id=$1",
        ),
        (
            "calls_answered",
            "UPDATE calls SET answered_by=NULL WHERE answered_by=$1",
        ),
        (
            "chat_send_log",
            "DELETE FROM chat_send_log WHERE destination_id=$1",
        ),
        (
            "connection_scan_tickets",
            "DELETE FROM connection_scan_tickets WHERE issuer_id=$1",
        ),
        (
            "short_links",
            "DELETE FROM short_links WHERE target_id=$1 OR target_id IN (SELECT id FROM spaces WHERE owner_id=$1)",
        ),
        (
            "audio_moderation",
            "DELETE FROM audio_moderation WHERE object_id IN (SELECT id FROM media_objects WHERE owner_id=$1)",
        ),
    ] {
        step(c, &mut counts, name, sql, id).await?;
    }
    step(
        c,
        &mut counts,
        "voip_tokens",
        "DELETE FROM voip_tokens WHERE account_id=$1",
        id,
    )
    .await?;
    for (name, sql) in [
        (
            "alert_tokens",
            "DELETE FROM alert_tokens WHERE account_id=$1",
        ),
        (
            "notification_keys",
            "DELETE FROM notification_keys WHERE account_id=$1",
        ),
        (
            "notification_settings",
            "DELETE FROM notification_settings WHERE account_id=$1",
        ),
        ("chat_mutes", "DELETE FROM chat_mutes WHERE account_id=$1"),
        ("like_pushes", "DELETE FROM like_pushes WHERE author_id=$1"),
        ("invite_links", "DELETE FROM invite_links WHERE owner_id=$1"),
        (
            "link_chats",
            "DELETE FROM link_chats WHERE sender_id=$1 OR owner_id=$1",
        ),
        (
            "group_join_requests",
            "DELETE FROM group_join_requests WHERE account_id=$1",
        ),
        (
            "group_invite_links",
            "UPDATE group_invite_links SET created_by=NULL WHERE created_by=$1",
        ),
        (
            "email_settings",
            "DELETE FROM email_settings WHERE account_id=$1",
        ),
        (
            "message_requests",
            "DELETE FROM message_requests WHERE sender_id=$1 OR recipient_id=$1",
        ),
        (
            "account_blocks",
            "DELETE FROM account_blocks WHERE blocker_id=$1 OR blocked_id=$1",
        ),
    ] {
        step(c, &mut counts, name, sql, id).await?;
    }
    step(c, &mut counts, "chat_messages", &format!("DELETE FROM chat_messages WHERE conversation_id IN ({own}) OR sender_id=$1 OR destination_id=$1"), id).await?;
    step(
        c,
        &mut counts,
        "media_objects",
        &format!("DELETE FROM media_objects WHERE conversation_id IN ({own})"),
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "attachments",
        &format!("DELETE FROM attachments WHERE conversation_id IN ({own}) OR owner_id=$1"),
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "conversation_members",
        &format!(
            "DELETE FROM conversation_members WHERE conversation_id IN ({own}) OR account_id=$1"
        ),
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "chat_epochs",
        &format!("DELETE FROM chat_epochs WHERE conversation_id IN ({own})"),
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "conversations",
        "DELETE FROM conversations WHERE owner_id=$1",
        id,
    )
    .await?;

    // 3. Devices and key material.
    step(
        c,
        &mut counts,
        "device_packages",
        "DELETE FROM device_packages WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "device_pairs",
        "DELETE FROM device_pairs WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "challenges",
        "DELETE FROM challenges WHERE account_id=$1 OR id=$1",
        id,
    )
    .await?;
    // Sessions: remember the hashes until they would expire, so devices learn to wipe.
    sqlx::query("INSERT INTO revoked_sessions(token_hash,expires_at) SELECT token_hash,expires_at FROM login_sessions WHERE account_id=$1 ON CONFLICT DO NOTHING")
        .bind(id).execute(&mut *c).await?;
    step(
        c,
        &mut counts,
        "login_sessions",
        "DELETE FROM login_sessions WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "passkeys",
        "DELETE FROM passkeys WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "account_authenticators",
        "DELETE FROM account_authenticators WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "key_material_audit",
        "DELETE FROM key_material_audit WHERE account_id=$1",
        id,
    )
    .await?;
    for (name, sql) in [
        (
            "account_devices",
            "DELETE FROM account_devices WHERE account_id=$1",
        ),
        (
            "account_device_gate",
            "DELETE FROM account_device_gate WHERE account_id=$1",
        ),
        (
            "security_events",
            "DELETE FROM security_events WHERE account_id=$1",
        ),
    ] {
        step(c, &mut counts, name, sql, id).await?;
    }

    // 4. Posts go completely, with their comments, likes and media (owner decision F13). A post
    //    with an open report keeps a copy of its content in that report until the
    //    investigation is finished (the report's own retention then applies).
    sqlx::query(
        "UPDATE reports r SET evidence = r.evidence || jsonb_build_object('deleted_post',
            jsonb_build_object('header', p.header::jsonb, 'payload', p.payload::jsonb, 'wrapped_key', p.wrapped_key::jsonb))
         FROM posts p WHERE r.target_kind='post' AND r.target_id=p.id AND r.decided_at IS NULL AND p.author_id=$1",
    )
    .bind(id)
    .execute(&mut *c)
    .await?;
    let own: Vec<String> = sqlx::query_scalar("SELECT id FROM posts WHERE author_id=$1")
        .bind(id)
        .fetch_all(&mut *c)
        .await?;
    let n = purge_posts(c, &own).await?;
    if n > 0 {
        counts.insert("posts".into(), json!(n));
    }
    step(
        c,
        &mut counts,
        "post_likes",
        "DELETE FROM post_likes WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "post_poll_votes",
        "DELETE FROM post_poll_votes WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "post_hides",
        "DELETE FROM post_hides WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "media_objects",
        "DELETE FROM media_objects WHERE owner_id=$1",
        id,
    )
    .await?;

    // 5. Audiences: own key versions, link keys and every grant to or from this identity.
    step(
        c,
        &mut counts,
        "audience_links",
        "DELETE FROM audience_links WHERE owner_id=$1 OR peer_id=$1",
        id,
    )
    .await?;
    step(c, &mut counts, "audience_grants", "DELETE FROM audience_grants WHERE recipient_id=$1 OR epoch_id IN (SELECT id FROM audience_epochs WHERE owner_id=$1)", id).await?;
    step(
        c,
        &mut counts,
        "audience_epochs",
        "DELETE FROM audience_epochs WHERE owner_id=$1",
        id,
    )
    .await?;

    // 6. Contacts and synced records (end-to-end encrypted).
    step(
        c,
        &mut counts,
        "encrypted_records",
        "DELETE FROM encrypted_records WHERE owner_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "record_sync",
        "DELETE FROM record_sync WHERE owner_id=$1",
        id,
    )
    .await?;

    // 7. Social graph. Connected people learn about it through `peer_removals`.
    sqlx::query("INSERT INTO peer_removals(owner_id,peer_id) SELECT owner_id,$1 FROM connections WHERE peer_id=$1 ON CONFLICT (owner_id,peer_id) DO UPDATE SET removed_at=now(), revision=nextval('connection_revision')")
        .bind(id).execute(&mut *c).await?;
    step(
        c,
        &mut counts,
        "connections",
        "DELETE FROM connections WHERE owner_id=$1 OR peer_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "connection_requests",
        "DELETE FROM connection_requests WHERE sender_id=$1 OR recipient_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "connection_codes",
        "DELETE FROM connection_codes WHERE issuer_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "qr_signing_keys",
        "DELETE FROM qr_signing_keys WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "data_requests",
        "DELETE FROM data_requests WHERE account_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "peer_cards",
        "DELETE FROM peer_cards WHERE owner_id=$1 OR peer_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "private_profiles",
        "DELETE FROM private_profiles WHERE owner_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "peer_removals",
        "DELETE FROM peer_removals WHERE owner_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "follow_edges",
        "DELETE FROM follow_edges WHERE peer_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "follow_edges",
        "DELETE FROM follow_edges WHERE owner_key=$1",
        &security::follower_key(id),
    )
    .await?;

    // 8. Public content and saves.
    step(c, &mut counts, "event_attendance", "DELETE FROM event_attendance WHERE account_id=$1 OR event_id IN (SELECT id FROM events WHERE owner_id=$1)", id).await?;
    step(
        c,
        &mut counts,
        "events",
        "DELETE FROM events WHERE owner_id=$1",
        id,
    )
    .await?;
    step(c, &mut counts, "space_saves", "DELETE FROM space_saves WHERE account_id=$1 OR space_id IN (SELECT id FROM spaces WHERE owner_id=$1)", id).await?;
    step(
        c,
        &mut counts,
        "spaces",
        "DELETE FROM spaces WHERE owner_id=$1",
        id,
    )
    .await?;

    // 9. Usage counters, throttles and reports this identity filed.
    step(
        c,
        &mut counts,
        "anonymous_daily_usage",
        "DELETE FROM anonymous_daily_usage WHERE device_id=$1",
        id,
    )
    .await?;
    step(
        c,
        &mut counts,
        "reports",
        "DELETE FROM reports WHERE reporter_id=$1",
        id,
    )
    .await?;
    let mut throttles = vec![
        crate::key_release::login_key(id),
        format!("authenticator-enroll:{id}"),
        format!("account-delete:{id}"),
    ];
    if let Some(email) = &a.email {
        throttles.push(crate::key_release::email_key(email));
        throttles.push(format!(
            "authenticator-login:{}",
            crate::security::email_key(email)
        ));
        step(
            c,
            &mut counts,
            "email_verifications",
            "DELETE FROM email_verifications WHERE email=$1",
            email,
        )
        .await?;
        step(
            c,
            &mut counts,
            "signup_allowed",
            "DELETE FROM signup_allowed WHERE email_key=$1",
            &security::email_key(email),
        )
        .await?;
    }
    let n = sqlx::query("DELETE FROM auth_throttle WHERE key=ANY($1)")
        .bind(&throttles)
        .execute(&mut *c)
        .await?
        .rows_affected();
    if n > 0 {
        counts.insert("auth_throttle".into(), json!(n));
    }

    // 10. Moderation (posting branch). An active restriction outlives the account as a hold
    //     keyed by a hash of the email, so deleting and signing up again does not lift it. The
    //     hold lasts exactly as long as the restriction (owner, 6 Dec 2026): a 10-year CSAM
    //     suspension is not lifted after 90 days.
    if exists(c, "account_restrictions").await? {
        // A freeze has no end date: its hold lasts at least 30 more days.
        sqlx::query("UPDATE account_restrictions r SET suspended_until=greatest(r.suspended_until, now()+interval '30 days') WHERE r.account_id=$1 AND EXISTS(SELECT 1 FROM account_freezes f WHERE f.account_id=$1 AND f.lifted_at IS NULL)")
            .bind(id)
            .execute(&mut *c)
            .await?;
        if let Some(email) = &a.email {
            sqlx::query(
                "INSERT INTO moderation_holds(email_hash,suspended_until,public_posts_until,retain_until)
                 SELECT $2, suspended_until, public_posts_until,
                        greatest(coalesce(suspended_until, now()), coalesce(public_posts_until, now()))
                   FROM account_restrictions
                  WHERE account_id=$1 AND (suspended_until > now() OR public_posts_until > now())
                 ON CONFLICT (email_hash) DO UPDATE SET suspended_until=excluded.suspended_until,
                   public_posts_until=excluded.public_posts_until, retain_until=excluded.retain_until",
            )
            .bind(id)
            .bind(email_hash(email))
            .execute(&mut *c)
            .await?;
        }
    }
    // Paid plans: Stripe keeps billing until told; the worker cancels the subscriptions
    // (billing::maintain). Only the subscription id is kept for that, not the account.
    if exists(c, "billing_subscriptions").await? {
        crate::billing::on_erase(c, id).await?;
    }
    for table in [
        "billing_subscriptions",
        "billing_customers",
        "billing_refs",
        "strikes",
        "appeals",
        "account_freezes",
        "account_restrictions",
        "rejected_posts",
        "image_checks",
        "interest_checks",
        "profile_images",
        "profile_picture_likes",
        "profile_pictures",
        "quota_usage",
        "promo_grants",
        "profile_verifications",
        "previous_private_images",
    ] {
        if exists(c, table).await? {
            step(
                c,
                &mut counts,
                table,
                &format!("DELETE FROM {table} WHERE account_id=$1"),
                id,
            )
            .await?;
        }
    }

    // 11. The identity itself, its tombstone and a log entry without personal data.
    step(
        c,
        &mut counts,
        "accounts",
        "DELETE FROM accounts WHERE id=$1",
        id,
    )
    .await?;
    sqlx::query("INSERT INTO account_tombstones(id) VALUES($1) ON CONFLICT DO NOTHING")
        .bind(id)
        .execute(&mut *c)
        .await?;
    sqlx::query("INSERT INTO outbox(topic,object_id) VALUES('account.deleted',$1)")
        .bind(id)
        .execute(&mut *c)
        .await?;
    if held {
        crate::legal::hold_queued_objects(c, id).await?;
    }
    let queued: i64 = sqlx::query_scalar("SELECT count(*) FROM object_deletions")
        .fetch_one(&mut *c)
        .await?;
    let counts = Value::Object(counts);
    sqlx::query("INSERT INTO deletion_log(kind,counts) VALUES($1,$2)")
        .bind(kind)
        .bind(json!({"rows":counts,"objects_queued":queued}))
        .execute(&mut *c)
        .await?;
    tx.commit().await?;
    Ok(json!({"kind":kind,"rows":counts}))
}

/// Delete posts completely, at once: each post, its whole reply tree (other people's comments
/// too), likes, hides, media links and media objects; the storage objects are queued in
/// `object_deletions` (call [`drain_objects`] after commit). Returns the number of posts.
pub async fn purge_posts(c: &mut PgConnection, roots: &[String]) -> Result<u64> {
    if roots.is_empty() {
        return Ok(0);
    }
    let ids: Vec<String> = sqlx::query_scalar(
        "WITH RECURSIVE tree AS (SELECT id FROM posts WHERE id=ANY($1)
           UNION SELECT p.id FROM posts p JOIN tree t ON p.parent_id=t.id)
         SELECT id FROM tree",
    )
    .bind(roots)
    .fetch_all(&mut *c)
    .await?;
    let objects: Vec<String> =
        sqlx::query_scalar("SELECT DISTINCT object_id FROM post_media WHERE post_id=ANY($1)")
            .bind(&ids)
            .fetch_all(&mut *c)
            .await?;
    sqlx::query(
        "INSERT INTO object_deletions(key)
         SELECT 'media-' || m.id || '-' || lpad(i::text, 6, '0')
           FROM media_objects m, generate_series(0, m.chunk_count - 1) i
          WHERE m.id=ANY($1) AND m.status <> 'expired'
         ON CONFLICT DO NOTHING",
    )
    .bind(&objects)
    .execute(&mut *c)
    .await?;
    for sql in [
        "DELETE FROM post_media WHERE post_id=ANY($1)",
        "DELETE FROM post_likes WHERE post_id=ANY($1)",
        "DELETE FROM post_hides WHERE post_id=ANY($1)",
        // No foreign keys: a link's code can be made from an event's title.
        "DELETE FROM short_links WHERE target_id=ANY($1)",
        "DELETE FROM ai_recheck_queue WHERE target_id=ANY($1)",
    ] {
        sqlx::query(sql).bind(&ids).execute(&mut *c).await?;
    }
    sqlx::query("DELETE FROM audio_moderation WHERE object_id=ANY($1)")
        .bind(&objects)
        .execute(&mut *c)
        .await?;
    // Media still linked to another post (none in practice) stays.
    sqlx::query("DELETE FROM media_objects m WHERE m.id=ANY($1) AND NOT EXISTS (SELECT 1 FROM post_media p WHERE p.object_id=m.id)")
        .bind(&objects)
        .execute(&mut *c)
        .await?;
    // One statement: replies go with their parents (foreign keys are checked at its end).
    let removed = sqlx::query("DELETE FROM posts WHERE id=ANY($1)")
        .bind(&ids)
        .execute(&mut *c)
        .await?
        .rows_affected();
    // A scheduled private post has a dedicated epoch. It is not shared with future posts.
    let epochs: Vec<String> = sqlx::query_scalar(
        "SELECT id FROM audience_epochs e WHERE frozen_for=ANY($1)
           AND NOT EXISTS (SELECT 1 FROM posts p WHERE p.epoch_id=e.id)",
    )
    .bind(&ids)
    .fetch_all(&mut *c)
    .await?;
    if !epochs.is_empty() {
        sqlx::query("DELETE FROM audience_grants WHERE epoch_id=ANY($1)")
            .bind(&epochs)
            .execute(&mut *c)
            .await?;
        sqlx::query("DELETE FROM audience_epochs WHERE id=ANY($1)")
            .bind(&epochs)
            .execute(&mut *c)
            .await?;
    }
    Ok(removed)
}

/// Whether a post has a report that is not decided yet (it is then kept, hidden, until the
/// investigation is finished).
pub async fn under_investigation(c: &mut PgConnection, post_id: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM reports WHERE target_kind='post' AND target_id=$1 AND decided_at IS NULL)",
    )
    .bind(post_id)
    .fetch_one(c)
    .await?)
}

/// Hash of a normalised email for moderation holds (never the email itself).
pub fn email_hash(email: &str) -> String {
    security::keyed("moderation-hold", &email.trim().to_lowercase())
}

/// Whether a moderation hold blocks signing up again with this email.
pub async fn held(conn: &mut PgConnection, email: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM moderation_holds WHERE email_hash=$1 AND suspended_until > now())",
    )
    .bind(email_hash(email))
    .fetch_one(conn)
    .await?)
}

/// Delete queued storage objects; each row goes only after its object is gone (idempotent:
/// deleting a missing object succeeds).
pub async fn drain_objects(s: &AppState, limit: i64) -> Result<u64> {
    let keys: Vec<String> =
        sqlx::query_scalar("SELECT key FROM object_deletions d WHERE NOT EXISTS (SELECT 1 FROM legal_hold_objects h WHERE h.key=d.key) ORDER BY created_at LIMIT $1")
            .bind(limit)
            .fetch_all(&s.pool)
            .await?;
    let mut done = 0;
    for key in keys {
        if s.objects.delete(&key).await.is_ok() {
            sqlx::query("DELETE FROM object_deletions WHERE key=$1")
                .bind(&key)
                .execute(&s.pool)
                .await?;
            done += 1;
        }
    }
    Ok(done)
}

/// Retention limits from the data inventory (docs/legal/data-inventory.md "Findings").
/// Rows of an account under a legal hold (legal.rs) are skipped while the hold is active.
pub async fn retention(conn: &mut PgConnection) -> Result<Value> {
    use crate::legal::HELD as H;
    let jobs: &[(&str, String)] = &[
        // F8: throttles idle for a day no longer count (key_release resets them after a day).
        ("auth_throttle", "DELETE FROM auth_throttle WHERE updated_at < now() - interval '1 day' AND (locked_until IS NULL OR locked_until < now())".into()),
        // F9: key-release audit log (with user agent), 90 days.
        ("key_material_audit", format!("DELETE FROM key_material_audit WHERE created_at < now() - interval '90 days' AND account_id NOT IN ({H})")),
        // F10: declined requests after 30 days, unanswered ones after 90 days.
        ("connection_requests_declined", format!("DELETE FROM connection_requests r WHERE r.state='declined' AND coalesce(r.decided_at, r.created_at) < now() - interval '30 days' AND NOT EXISTS (SELECT 1 FROM connections c WHERE c.request_id=r.id) AND r.sender_id NOT IN ({H}) AND r.recipient_id NOT IN ({H})")),
        ("connection_requests_pending", format!("DELETE FROM connection_requests r WHERE r.state='pending' AND r.created_at < now() - interval '90 days' AND NOT EXISTS (SELECT 1 FROM connections c WHERE c.request_id=r.id) AND r.sender_id NOT IN ({H}) AND r.recipient_id NOT IN ({H})")),
        // The private name and picture of a declined message request, after 30 days.
        ("message_request_intros", format!("UPDATE message_requests SET intro=NULL WHERE intro IS NOT NULL AND state='declined' AND coalesce(decided_at, created_at) < now() - interval '30 days' AND sender_id NOT IN ({H}) AND recipient_id NOT IN ({H})")),
        // F12: metadata of expired files, 30 days after expiry.
        ("attachments", "DELETE FROM attachments WHERE status='expired' AND expires_at < now() - interval '30 days'".into()),
        ("media_objects", "DELETE FROM media_objects m WHERE m.status='expired' AND m.expires_at < now() - interval '30 days' AND NOT EXISTS (SELECT 1 FROM post_media p WHERE p.object_id=m.id)".into()),
        // F15: evidence of reports still undecided after 6 months is erased.
        ("report_evidence_open", format!("UPDATE reports SET evidence='{{}}'::jsonb WHERE decided_at IS NULL AND created_at < now() - interval '{REPORT_DAYS} days' AND evidence<>'{{}}'::jsonb AND reporter_id NOT IN ({H}) AND coalesce(subject_id,'') NOT IN ({H})")),
        // Removal requests from anyone (DSA Art. 16): like reports, 183 days after the decision
        // (or after they were sent, if still open).
        ("removal_notices", format!("DELETE FROM removal_notices WHERE coalesce(decided_at, created_at) < now() - interval '{REPORT_DAYS} days'")),
        // Only answered ones: an open request still needs its answer.
        ("data_requests", format!("DELETE FROM data_requests WHERE answered_at < now() - interval '{REPORT_DAYS} days' AND account_id NOT IN ({H})")),
        // Owner decisions 28 Nov 2026: strikes 90 days after they end, image checks after a day
        // unless a profile image uses them, reported CSAM records after their retention date.
        ("strikes", format!("DELETE FROM strikes WHERE coalesce(revoked_at, expires_at) < now() - interval '90 days' AND NOT EXISTS(SELECT 1 FROM account_freezes f WHERE f.id=strikes.freeze_id AND f.lifted_at IS NULL) AND account_id NOT IN ({H})")),
        // Lifted freezes like the strikes they came with.
        ("account_freezes", format!("DELETE FROM account_freezes WHERE lifted_at < now() - interval '90 days' AND account_id NOT IN ({H})")),
        // Owner decisions 30 Nov 2026: rejected attempts (account, time, category) count for 7
        // days and are kept 30; hidden-post notices 90 days.
        ("rejected_attempts", format!("DELETE FROM rejected_attempts WHERE created_at < now() - interval '30 days' AND account_id NOT IN ({H})")),
        ("moderation_notices", format!("DELETE FROM moderation_notices WHERE created_at < now() - interval '90 days' AND account_id NOT IN ({H})")),
        ("account_restrictions", format!("DELETE FROM account_restrictions WHERE NOT review_required AND coalesce(suspended_until, now() - interval '91 days') < now() - interval '90 days' AND coalesce(public_posts_until, now() - interval '91 days') < now() - interval '90 days' AND account_id NOT IN ({H})")),
        // Owner decision 5 Dec 2026: a replaced verified private picture is kept 30 days for
        // "Restore previous picture"; then its row goes and its media objects expire.
        ("previous_private_images", "WITH gone AS (DELETE FROM previous_private_images WHERE expires_at < now() RETURNING account_id) DELETE FROM profile_images i USING gone WHERE i.account_id=gone.account_id AND i.kind='private_previous'".into()),
        ("csam_reports", format!("DELETE FROM csam_reports WHERE status='reported' AND retain_until < now() AND account_id NOT IN ({H})")),
        ("image_checks", "DELETE FROM image_checks c WHERE c.created_at < now() - interval '1 day' AND NOT EXISTS (SELECT 1 FROM profile_images p WHERE p.check_id=c.id) AND NOT EXISTS (SELECT 1 FROM profile_pictures pp WHERE pp.check_id=c.id)".into()),
        // Unanswered connection requests (declined ones are deleted at once).
        ("connection_requests_pending_30", format!("DELETE FROM connection_requests r WHERE r.state='pending' AND r.created_at < now() - interval '30 days' AND NOT EXISTS (SELECT 1 FROM connections c WHERE c.request_id=r.id) AND r.sender_id NOT IN ({H}) AND r.recipient_id NOT IN ({H})")),
        // F18: delivered notifications after a day.
        ("outbox", "DELETE FROM outbox WHERE delivered_at < now() - interval '1 day'".into()),
        // Given-up usernames and email addresses (account_changes.rs).
        ("username_holds", "DELETE FROM username_holds WHERE held_until < now()".into()),
        ("former_emails", format!("DELETE FROM former_emails WHERE last_used_at < now() - interval '{} days'", crate::account_changes::FORMER_EMAIL_DAYS)),
        // Left behind by deletions before these tables were part of `erase` and `purge_posts`.
        ("call_participants", "DELETE FROM call_participants p WHERE NOT EXISTS (SELECT 1 FROM accounts a WHERE a.id=p.account_id)".into()),
        ("calls_answered", "UPDATE calls k SET answered_by=NULL WHERE k.answered_by IS NOT NULL AND NOT EXISTS (SELECT 1 FROM accounts a WHERE a.id=k.answered_by)".into()),
        ("short_links", "DELETE FROM short_links l WHERE (l.kind='profile' AND NOT EXISTS (SELECT 1 FROM accounts a WHERE a.id=l.target_id)) OR ((l.kind='post' OR (l.kind='event' AND substr(l.target_id,15,1)='4')) AND NOT EXISTS (SELECT 1 FROM posts p WHERE p.id=l.target_id))".into()),
        ("audio_moderation", "DELETE FROM audio_moderation m WHERE m.created_at < now() - interval '1 day' AND NOT EXISTS (SELECT 1 FROM media_objects o WHERE o.id=m.object_id)".into()),
        // Deletion bookkeeping.
        ("account_tombstones", format!("DELETE FROM account_tombstones WHERE deleted_at < now() - interval '{TOMBSTONE_DAYS} days'")),
        ("peer_removals", format!("DELETE FROM peer_removals WHERE removed_at < now() - interval '{TOMBSTONE_DAYS} days'")),
        ("revoked_sessions", "DELETE FROM revoked_sessions WHERE expires_at < now()".into()),
        ("moderation_holds", "DELETE FROM moderation_holds WHERE retain_until < now()".into()),
        ("deletion_log", format!("DELETE FROM deletion_log WHERE deleted_at < now() - interval '{DELETION_LOG_DAYS} days'")),
    ];
    let mut out = Map::new();
    // Conversations without any active member (approved 28 Nov 2026).
    let empty: Vec<String> = sqlx::query_scalar(
        "SELECT c.id FROM conversations c WHERE NOT EXISTS (SELECT 1 FROM conversation_members m WHERE m.conversation_id=c.id AND m.active) LIMIT 200",
    )
    .fetch_all(&mut *conn)
    .await?;
    if !empty.is_empty() {
        for sql in [
            "INSERT INTO object_deletions(key) SELECT 'media-' || m.id || '-' || lpad(i::text, 6, '0') FROM media_objects m, generate_series(0, m.chunk_count - 1) i WHERE m.conversation_id=ANY($1) AND m.status <> 'expired' ON CONFLICT DO NOTHING",
            "INSERT INTO object_deletions(key) SELECT id FROM attachments WHERE conversation_id=ANY($1) AND status <> 'expired' ON CONFLICT DO NOTHING",
            "DELETE FROM archive_grants WHERE epoch_id IN (SELECT id FROM chat_epochs WHERE conversation_id=ANY($1))",
            "DELETE FROM chat_messages WHERE conversation_id=ANY($1)",
            "DELETE FROM media_objects WHERE conversation_id=ANY($1)",
            "DELETE FROM attachments WHERE conversation_id=ANY($1)",
            "DELETE FROM conversation_members WHERE conversation_id=ANY($1)",
            "DELETE FROM chat_epochs WHERE conversation_id=ANY($1)",
            "DELETE FROM reply_reminder_state WHERE conversation_id=ANY($1)",
            "DELETE FROM chat_deletions WHERE conversation_id=ANY($1)",
            "DELETE FROM chat_receipts WHERE conversation_id=ANY($1)",
            "DELETE FROM conversations WHERE id=ANY($1)",
        ] {
            sqlx::query(sql).bind(&empty).execute(&mut *conn).await?;
        }
        out.insert("empty_conversations".into(), json!(empty.len()));
    }
    // Deleted posts kept for an open report: gone once every report on them is decided.
    let investigated: Vec<String> = sqlx::query_scalar(&format!(
        "SELECT p.id FROM posts p WHERE p.status='deleted' AND NOT EXISTS (SELECT 1 FROM reports r WHERE r.target_kind='post' AND r.target_id=p.id AND r.decided_at IS NULL) AND p.author_id NOT IN ({H}) LIMIT 200",
    ))
    .fetch_all(&mut *conn)
    .await?;
    let n = purge_posts(conn, &investigated).await?;
    if n > 0 {
        out.insert("deleted_posts".into(), json!(n));
    }
    let reports = crate::reports::expire_decided(conn).await?;
    if reports > 0 {
        out.insert("reports".into(), json!(reports));
    }
    for (name, sql) in jobs {
        let n = sqlx::query(sql).execute(&mut *conn).await?.rows_affected();
        if n > 0 {
            out.insert((*name).into(), json!(n));
        }
    }
    // Moderator audit log (at least a year) and the data of legal holds that ended.
    let n = crate::audit::expire(conn).await?;
    if n > 0 {
        out.insert("moderator_audit".into(), json!(n));
    }
    let holds = crate::legal::expire(conn).await?;
    if holds
        .as_object()
        .is_some_and(|o| o.values().any(|v| v != 0))
    {
        out.insert("legal_holds".into(), holds);
    }
    Ok(Value::Object(out))
}

/// Confirmation after a deletion. Development without a mail provider writes it to the
/// development mailbox (`.local/development-mailbox/deleted-<uuid>`), which tests read.
/// `lang`: the account's language, read before the account was deleted.
pub async fn send_confirmation(
    s: &AppState,
    lang: &str,
    email: &str,
    username: &str,
) -> Result<()> {
    let name = format!("deleted-{}", security::uid());
    let message = deleted_email(lang, &s.settings.product_name, username);
    crate::email::deliver(s, email, &message, &name, json!({})).await
}

pub fn deleted_email(lang: &str, product: &str, username: &str) -> crate::email::Email {
    let args = [("product", product), ("username", username)];
    let m = |key: &str| crate::i18n::t(lang, &format!("email.{key}"), &args);
    crate::email::Email::new(
        lang,
        m("deletedSubject"),
        m("deletedHeading"),
        m("deletedFooter"),
    )
    .text(m(if username.is_empty() {
        "deletedText"
    } else {
        "deletedTextNamed"
    }))
    .small(m("deletedNote"))
}

/// Check a sign-in that may belong to a deleted identity: `410 account_deleted`.
pub async fn revoked(conn: &mut PgConnection, token_hash: &str) -> Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM revoked_sessions WHERE token_hash=$1 AND expires_at > now())",
    )
    .bind(token_hash)
    .fetch_one(conn)
    .await?)
}
pub async fn tombstoned(conn: &mut PgConnection, id: &str) -> Result<bool> {
    Ok(
        sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM account_tombstones WHERE id=$1)")
            .bind(id)
            .fetch_one(conn)
            .await?,
    )
}

/// Delete guest identities whose device has not connected for [`GUEST_INACTIVE_DAYS`] (F7).
/// Never someone who signed up since (`device_origin` stays true after an upgrade), and never an
/// identity under moderation (suspended, pending review or with an active strike) or
/// under a legal hold:
/// moderation never deletes an account; a person decides first (owner decision 30 Nov 2026).
/// Runs outside the maintenance transaction (each erasure is its own transaction).
pub async fn expire_inactive_guests(s: &AppState) -> Result<u64> {
    let ids: Vec<String> = sqlx::query_scalar(&format!(
        "SELECT a.id FROM accounts a WHERE a.device_origin AND a.email IS NULL AND a.last_seen_at < now() - interval '{GUEST_INACTIVE_DAYS} days'
           AND NOT EXISTS (SELECT 1 FROM account_restrictions r WHERE r.account_id=a.id AND (r.review_required OR r.suspended_until > now()))
           AND NOT EXISTS (SELECT 1 FROM strikes t WHERE t.account_id=a.id AND t.revoked_at IS NULL AND t.expires_at > now())
           AND a.id NOT IN ({held})
           LIMIT 20",
        held = crate::legal::HELD
    ))
    .fetch_all(&s.pool)
    .await?;
    let mut n = 0;
    for id in ids {
        if erase(s, &id).await?["kind"] == "guest" {
            n += 1;
        }
    }
    Ok(n)
}
