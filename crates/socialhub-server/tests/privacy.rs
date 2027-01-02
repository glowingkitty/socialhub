//! GDPR export and erasure (docs/specs/privacy.md): an account's export holds every category,
//! deletion needs re-authentication and removes every row and storage object of the identity,
//! connected people keep delivered messages and see a deleted account, the deletion is
//! idempotent and confirmed by email (development mailbox), and guests can delete themselves.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{contact_model::Edit, media::MemorySource, uid};

/// Every (table, column) that can point at an identity and is empty after a deletion. A new
/// column that names a person must be added here or, with a reason, to [`KEPT_COLUMNS`].
const IDENTITY_COLUMNS: &[(&str, &str)] = &[
    ("accounts", "id"),
    ("profile_pictures", "account_id"),
    ("profile_picture_likes", "account_id"),
    ("account_devices", "account_id"),
    ("account_device_gate", "account_id"),
    ("security_events", "account_id"),
    ("login_tickets", "account_id"),
    ("audience_epochs", "owner_id"),
    ("chat_media_retirement_recipients", "account_id"),
    ("chat_media_retirements", "owner_id"),
    ("contact_invites", "owner_id"),
    ("audience_grants", "recipient_id"),
    ("audience_links", "owner_id"),
    ("audience_links", "peer_id"),
    ("archive_grants", "recipient_id"),
    ("challenges", "account_id"),
    ("connection_requests", "sender_id"),
    ("connection_requests", "recipient_id"),
    ("message_requests", "sender_id"),
    ("message_requests", "recipient_id"),
    ("account_blocks", "blocker_id"),
    ("account_blocks", "blocked_id"),
    ("conversations", "owner_id"),
    ("device_packages", "account_id"),
    ("device_pairs", "account_id"),
    ("encrypted_records", "owner_id"),
    ("events", "owner_id"),
    ("follow_edges", "peer_id"),
    ("login_sessions", "account_id"),
    ("data_requests", "account_id"),
    ("passkeys", "account_id"),
    ("attachments", "owner_id"),
    ("connections", "owner_id"),
    ("connections", "peer_id"),
    ("conversation_members", "account_id"),
    ("event_attendance", "account_id"),
    ("event_rsvps", "account_id"),
    ("event_guest_joins", "account_id"),
    ("event_checkins", "account_id"),
    ("post_invites", "recipient_id"),
    ("item_notices", "account_id"),
    ("posts", "author_id"),
    ("chat_messages", "sender_id"),
    ("chat_send_log", "sender_id"),
    ("chat_deliveries", "account_id"),
    ("chat_backup_coverage", "account_id"),
    ("chat_blobs", "owner_id"),
    ("chat_backups", "account_id"),
    ("history_transfers", "account_id"),
    ("chat_messages", "destination_id"),
    ("record_sync", "owner_id"),
    ("media_objects", "owner_id"),
    ("post_likes", "account_id"),
    ("spaces", "owner_id"),
    ("space_saves", "account_id"),
    ("key_material_audit", "account_id"),
    ("connection_codes", "issuer_id"),
    ("qr_signing_keys", "account_id"),
    ("qr_redemptions", "issuer_id"),
    ("anonymous_daily_usage", "device_id"),
    ("account_authenticators", "account_id"),
    ("peer_cards", "owner_id"),
    ("peer_cards", "peer_id"),
    ("post_poll_votes", "account_id"),
    ("reports", "reporter_id"),
    ("post_hides", "account_id"),
    ("peer_removals", "owner_id"),
    ("private_profiles", "owner_id"),
    // Posting branch tables (checked when present).
    ("strikes", "account_id"),
    ("appeals", "account_id"),
    ("account_freezes", "account_id"),
    ("account_restrictions", "account_id"),
    ("rejected_posts", "account_id"),
    // Invite links, email settings and alert tokens (invite-links.md): deleted with the account.
    ("invite_links", "owner_id"),
    // Profile link chats (profile-links.md): both sides' rows go with the account.
    ("link_chats", "sender_id"),
    ("link_chats", "owner_id"),
    // Group invite links: the joiner's requests go, the link's creator is forgotten.
    ("group_join_requests", "account_id"),
    ("group_invite_links", "created_by"),
    ("email_settings", "account_id"),
    ("alert_tokens", "account_id"),
    // Content notifications (push-notifications.md): keys, switches, mutes, grouped likes.
    ("notification_keys", "account_id"),
    ("notification_settings", "account_id"),
    ("chat_mutes", "account_id"),
    ("like_pushes", "author_id"),
    ("rejected_attempts", "account_id"),
    ("moderation_notices", "account_id"),
    ("image_checks", "account_id"),
    ("profile_images", "account_id"),
    ("profile_verifications", "account_id"),
    ("previous_private_images", "account_id"),
    // Cross-posts through the author's Buffer account (crossposting.md): cascade with the account.
    ("crossposts", "author_id"),
    // Chat reminders.
    ("push_subscriptions", "account_id"),
    ("calls", "caller_id"),
    ("call_signals", "recipient_id"),
    ("call_signals", "sender_id"),
    ("voip_tokens", "account_id"),
    ("reply_reminder_settings", "account_id"),
    ("reply_reminder_state", "account_id"),
    ("reminder_wakes", "account_id"),
    ("chat_deletions", "account_id"),
    ("chat_receipts", "account_id"),
    ("media_devices", "account_id"),
    ("media_acks", "account_id"),
    // Cross-posting settings and results (rows go with the account: ON DELETE CASCADE).
    ("crossposts", "author_id"),
    // Plan quotas and the launch promo.
    ("quota_usage", "account_id"),
    ("promo_grants", "account_id"),
    ("interest_checks", "account_id"),
    ("billing_customers", "account_id"),
    ("billing_refs", "account_id"),
    ("billing_subscriptions", "account_id"),
    ("quota_prepaid", "account_id"),
    ("account_backup_codes", "account_id"),
    // Questions, attestation and scheduled delivery all cascade when an identity is deleted.
    ("profile_photo_questions", "subject_id"),
    ("profile_photo_questions", "voter_id"),
    ("private_photo_attest_keys", "account_id"),
    ("private_photo_attest_challenges", "account_id"),
    ("scheduled_messages", "sender_id"),
    ("scheduled_post_creations", "author_id"),
    // Communities: an owner's community goes to another member first (community::hand_over).
    ("communities", "owner_id"),
    ("community_members", "account_id"),
    ("community_members", "ended_by"),
    ("community_join_requests", "account_id"),
    ("community_join_requests", "decided_by"),
    ("community_channel_adds", "account_id"),
    ("community_history_grants", "account_id"),
    ("community_history_grants", "holder_account_id"),
    ("community_media_sends", "account_id"),
    // No foreign key to accounts: nothing but `erase` removes these.
    ("call_participants", "account_id"),
    ("calls", "answered_by"),
    ("chat_send_log", "destination_id"),
    ("connection_scan_tickets", "issuer_id"),
    ("media_ai_checks", "owner_id"),
    ("scheduled_post_charges", "account_id"),
    ("short_links", "target_id"),
    ("username_holds", "account_id"),
    ("former_emails", "account_id"),
];

/// Columns that can still name a person after their account is deleted, and why.
const KEPT_COLUMNS: &[(&str, &str, &str)] = &[
    (
        "csam_reports",
        "account_id",
        "duty to report (Art. 18 DSA); until retain_until",
    ),
    ("csam_reports", "related_account_id", "as above"),
    ("legal_holds", "account_id", "a valid order, until it ends"),
    (
        "legal_hold_preserved",
        "account_id",
        "a valid order, until it ends",
    ),
    (
        "legal_hold_objects",
        "account_id",
        "a valid order, until it ends",
    ),
    (
        "legal_holds",
        "set_by",
        "the operator, not a person using the app",
    ),
    (
        "moderator_audit",
        "account_id",
        "who decided what and why, for complaints; at least a year",
    ),
    (
        "reports",
        "subject_id",
        "reports about the person, until six months after the decision",
    ),
    (
        "peer_removals",
        "peer_id",
        "tells connected people that the account is gone; 90 days",
    ),
    (
        "email_verifications",
        "email",
        "erase deletes it by address; else gone after 10 minutes",
    ),
    ("accounts", "email", "goes with the row"),
    ("data_requests", "email", "goes with the row"),
    (
        "former_emails",
        "email_key",
        "keyed hash; goes with the account",
    ),
    (
        "removal_notices",
        "email",
        "a legal notice by anyone, not tied to an account; six months",
    ),
    (
        "signup_allowed",
        "email_key",
        "keyed hash; erase deletes it by address",
    ),
    (
        "moderation_holds",
        "email_hash",
        "keyed hash while a suspension runs",
    ),
];

/// Every table with personal data and the export section that shows it.
const EXPORTED: &[(&str, &str)] = &[
    ("account_authenticators", "authenticator"),
    ("account_backup_codes", "backup_codes"),
    ("account_blocks", "blocks"),
    ("account_device_gate", "new_device_protection"),
    ("account_freezes", "freezes"),
    ("account_devices", "signed_in_devices"),
    ("account_restrictions", "restrictions"),
    ("accounts", "identity"),
    ("alert_tokens", "alert_tokens"),
    ("anonymous_daily_usage", "daily_usage"),
    ("appeals", "appeals"),
    ("attachments", "attachments"),
    ("audience_epochs", "audiences"),
    ("audience_links", "private_post_audience_links"),
    ("billing_customers", "stripe_customer"),
    ("billing_refs", "payment_references"),
    ("billing_subscriptions", "subscriptions"),
    ("call_participants", "call_participation"),
    ("calls", "calls"),
    ("chat_backup_coverage", "chat_backup_local_confirmation"),
    ("chat_backups", "chat_backup"),
    ("chat_blobs", "chat_backup"),
    ("chat_deletions", "chat_deletions"),
    ("chat_deliveries", "chat_deliveries_pending"),
    ("chat_messages", "chat_messages_on_server"),
    ("chat_mutes", "chat_mutes"),
    ("chat_receipts", "chat_receipts"),
    ("chat_send_log", "chat_send_log"),
    ("communities", "communities_owned"),
    ("community_channel_adds", "community_chats_joining"),
    ("community_history_grants", "community_history_requests"),
    ("community_join_requests", "community_join_requests"),
    ("community_media_sends", "community_media_sent"),
    ("community_members", "community_memberships"),
    ("community_moderation_policies", "community_rules_set"),
    ("connection_codes", "connection_codes"),
    ("connection_requests", "connection_requests"),
    ("connections", "connections"),
    ("contact_invites", "contact_invites"),
    ("conversation_members", "conversations"),
    ("conversations", "conversations"),
    ("crossposts", "crossposts"),
    ("data_requests", "data_requests"),
    ("device_packages", "devices"),
    ("email_settings", "email_settings"),
    ("encrypted_records", "encrypted_records"),
    ("event_attendance", "event_attendance"),
    ("event_checkins", "event_checkins"),
    ("event_rsvps", "event_rsvps"),
    ("event_guest_joins", "event_guest_joins"),
    ("event_joining", "event_joining"),
    ("event_settings", "event_settings"),
    ("events", "events"),
    ("follow_edges", "following"),
    ("former_emails", "former_emails"),
    ("group_invite_links", "group_invite_links_created"),
    ("group_join_requests", "group_join_requests"),
    ("history_transfers", "history_transfers"),
    ("image_checks", "image_checks"),
    ("interest_checks", "interest_checks"),
    ("invite_links", "profile_link"),
    ("item_notices", "item_notices"),
    ("key_material_audit", "key_releases"),
    ("link_chats", "link_chats_started"),
    ("login_sessions", "sessions"),
    ("media_acks", "media_acks"),
    ("media_ai_checks", "ai_checks"),
    ("media_devices", "media_devices"),
    ("media_objects", "media"),
    ("message_requests", "message_requests"),
    ("moderation_notices", "moderation_notices"),
    ("moderator_audit", "moderation_log"),
    ("notification_keys", "notification_keys"),
    ("notification_settings", "notification_settings"),
    ("passkeys", "passkeys"),
    ("peer_cards", "peer_cards_sent"),
    ("peer_removals", "peer_removals"),
    ("post_edit_history", "post_edit_history"),
    ("post_hides", "hidden_posts"),
    ("post_invites", "event_invites_received"),
    ("post_likes", "likes"),
    ("post_media", "posts"),
    ("post_poll_votes", "poll_votes"),
    ("post_share_links", "private_post_links"),
    ("posts", "posts"),
    ("previous_private_images", "previous_private_image"),
    ("private_profiles", "private_profile"),
    ("profile_images", "profile_images"),
    ("profile_photo_questions", "photo_questions_answered"),
    ("profile_picture_likes", "profile_picture_likes"),
    ("profile_pictures", "profile_pictures"),
    ("profile_verifications", "profile_verification"),
    ("promo_grants", "launch_promo"),
    ("push_subscriptions", "push_subscriptions"),
    ("qr_redemptions", "qr_redemptions"),
    ("qr_signing_keys", "qr_signing_keys"),
    ("quota_prepaid", "quota_charged_ahead"),
    ("quota_usage", "quota_usage"),
    ("rejected_attempts", "rejected_attempts"),
    ("rejected_posts", "rejected_posts"),
    ("reminder_wakes", "reminder_wakes"),
    ("reply_reminder_settings", "reply_reminders"),
    ("reply_reminder_state", "reply_reminder_state"),
    ("reports", "reports_filed"),
    ("scheduled_messages", "scheduled_messages"),
    ("scheduled_post_charges", "scheduled_post_charges"),
    ("scheduled_post_creations", "scheduled_post_allowance"),
    ("security_events", "security_alerts"),
    ("short_links", "short_links"),
    ("signup_allowed", "signup_approved"),
    ("space_saves", "space_saves"),
    ("spaces", "spaces"),
    ("strikes", "strikes"),
    ("username_holds", "former_usernames"),
    ("voip_tokens", "voip_tokens"),
];

/// Every other table, and why it is not in the export. Say what it holds: "no personal data",
/// or the reason (also give people the reason in `privacy::LEFT_OUT` when it is about them).
const NOT_EXPORTED: &[(&str, &str)] = &[
    // Keys and short-lived sign-in state.
    (
        "archive_grants",
        "sealed chat keys; the chats are in 'decrypted'",
    ),
    (
        "audience_grants",
        "sealed post keys; the posts are in 'decrypted'",
    ),
    ("auth_throttle", "failed sign-ins behind a hash, one day"),
    ("challenges", "sign-in challenges, minutes"),
    ("connection_scan_tickets", "a scanned code, minutes"),
    ("device_pairs", "pairing a device, 5 minutes"),
    ("email_verifications", "login codes, 10 minutes"),
    ("login_tickets", "second sign-in step, minutes"),
    ("private_photo_attest_challenges", "app check, minutes"),
    (
        "private_photo_attest_keys",
        "app check key; a copy would help fake it",
    ),
    ("revoked_sessions", "token hashes of deleted accounts"),
    // Delivery state.
    ("call_signals", "sealed call set-up, 2 minutes"),
    (
        "chat_media_retirement_recipients",
        "which devices still fetch a file",
    ),
    ("chat_media_retirements", "files being removed"),
    (
        "like_pushes",
        "sealed notification previews of a pending push",
    ),
    ("record_sync", "a counter for encrypted_records"),
    // Safety and the law (LEFT_OUT).
    ("csam_reports", "the law can forbid telling"),
    (
        "expired_post_report_receipts",
        "keyed per reporter and post; no account in it",
    ),
    ("legal_hold_objects", "the law can forbid telling"),
    ("legal_hold_preserved", "the law can forbid telling"),
    ("legal_holds", "the law can forbid telling"),
    ("moderation_holds", "only after an account is deleted"),
    ("removal_notices", "the email address is not verified"),
    ("diagnostic_reports", "stored without an account"),
    // Parts of a row that is exported, or opaque ids without an account.
    (
        "ai_recheck_queue",
        "a post waiting for its AI check, 7 days",
    ),
    (
        "audio_moderation",
        "the check of a public clip; its result is in posts.moderation",
    ),
    ("beta_csam_rechecks", "post id and hash for the abuse check"),
    ("chat_blob_chunks", "chunk numbers of chat_blobs"),
    ("chat_clears", "per chat, no person"),
    ("chat_epochs", "chat keys' member list; see conversations"),
    (
        "chat_media_retirement_objects",
        "ids of files being removed",
    ),
    ("community_meeting_places", "the address in spaces"),
    ("event_index", "search copy of posts"),
    ("media_chunks", "chunks of media_objects"),
    ("object_deletions", "storage keys about to be deleted"),
    ("post_tombstones", "deleted post ids, 30 days"),
    (
        "post_version_checks",
        "check result per post version, in posts.moderation",
    ),
    ("project_index", "search copy of posts"),
    // After a deletion.
    ("account_tombstones", "ids of deleted accounts, 90 days"),
    (
        "billing_cancellations",
        "subscription ids of deleted accounts until cancelled",
    ),
    ("deletion_log", "counts only"),
    // No personal data.
    ("billing_events", "ids of handled payment events"),
    ("billing_sync", "no personal data"),
    ("catalog_map_images", "no personal data"),
    ("community_cloud_cost", "costs per community"),
    ("community_cloud_quota", "counts per community"),
    ("community_events", "public listings from other sites"),
    ("community_spaces", "which place belongs to which community"),
    ("conference_feeds", "no personal data"),
    ("conferences", "no personal data"),
    ("outbox", "ids of changed items, one day"),
    ("promo_counters", "no personal data"),
    ("provider_status", "no personal data"),
    ("push_server_key", "the server's own key"),
    ("space_photos", "licensed photos with their credits"),
    ("transparency_counts", "yearly numbers"),
    (
        "daily_counters",
        "totals per day (emails sent, media checked), nothing about a person",
    ),
    (
        "daily_totals",
        "sums per day, no ids, nothing about a person",
    ),
    (
        "operator_messages",
        "reports and warnings to the operator with those sums, nothing about a person",
    ),
    (
        "server_limits",
        "the server's own limits, nothing about a person",
    ),
];

fn table_exists(s: &System, table: &str) -> bool {
    s.count(&format!(
        "SELECT count(*) FROM pg_tables WHERE schemaname=current_schema() AND tablename='{table}'"
    )) == 1
}

/// Rows per table that still reference `id`; empty means the identity is gone everywhere.
fn remaining(s: &System, id: &str) -> Vec<(String, i64)> {
    let mut out = vec![];
    for (table, column) in IDENTITY_COLUMNS {
        if !table_exists(s, table) {
            continue;
        }
        let n = s.count(&format!(
            "SELECT count(*) FROM {table} WHERE {column}='{id}'"
        ));
        if n > 0 {
            out.push((format!("{table}.{column}"), n));
        }
    }
    // Followers are stored as keyed pseudonyms of their account id.
    let n = s.count(&format!(
        "SELECT count(*) FROM follow_edges WHERE owner_key='{}'",
        socialhub_server::security::follower_key(id)
    ));
    if n > 0 {
        out.push(("follow_edges.owner_key".into(), n));
    }
    out
}

/// Every table is in the export or has a written reason why not, and every column that can name
/// a person is emptied by a deletion or has a written reason why it stays.
fn assert_inventory_complete(s: &System, server_export: &Value) {
    let mut problems = Vec::new();
    let tables: Vec<String> = serde_json::from_value(s.json(
        "SELECT json_agg(tablename) FROM pg_tables WHERE schemaname=current_schema() AND tablename NOT LIKE '\\_sqlx%'",
    ))
    .unwrap();
    for table in &tables {
        let section = EXPORTED.iter().find(|(t, _)| t == table).map(|e| e.1);
        let reason = NOT_EXPORTED.iter().find(|(t, _)| t == table).map(|e| e.1);
        match (section, reason) {
            (Some(name), None) if server_export.get(name).is_some() => {}
            (Some(name), None) => problems.push(format!("{table}: no export section '{name}'")),
            (None, Some(why)) if !why.is_empty() => {}
            _ => problems.push(format!(
                "{table}: add it to the export (EXPORTED) or say why not (NOT_EXPORTED)"
            )),
        }
    }
    let columns: Vec<(String, String)> = serde_json::from_value(s.json(
        "SELECT json_agg(json_build_array(table_name, column_name)) FROM (
           SELECT c.table_name, c.column_name FROM information_schema.columns c
             JOIN pg_tables t ON t.schemaname=c.table_schema AND t.tablename=c.table_name
            WHERE c.table_schema=current_schema() AND c.column_name ~
              '^(.*_?(account|owner|author|sender|recipient|destination|caller|issuer|subject|voter|reporter|holder|peer|blocker|blocked)_id|(set|ended|decided|created|answered)_by|email|email_(key|hash))$'
           UNION
           SELECT c.conrelid::regclass::text, a.attname::text FROM pg_constraint c
             JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=ANY(c.conkey)
            WHERE c.contype='f' AND c.confrelid='accounts'::regclass) x",
    ))
    .unwrap();
    for (table, column) in &columns {
        let table = table.rsplit('.').next().unwrap();
        if !IDENTITY_COLUMNS.contains(&(table, column))
            && !KEPT_COLUMNS.iter().any(|k| (k.0, k.1) == (table, column))
        {
            problems.push(format!(
                "{table}.{column}: delete it in privacy::erase (IDENTITY_COLUMNS) or say why it stays (KEPT_COLUMNS)"
            ));
        }
    }
    problems.sort_unstable();
    problems.dedup();
    assert!(problems.is_empty(), "{}", problems.join("\n"));
}

/// Tables that still contain `needle` anywhere in a row.
fn tables_containing(s: &System, needle: &str) -> Vec<String> {
    let tables: Vec<String> = serde_json::from_value(
        s.json("SELECT json_agg(tablename ORDER BY tablename) FROM pg_tables WHERE schemaname=current_schema()"),
    )
    .unwrap();
    tables
        .into_iter()
        .filter(|t| {
            s.count(&format!(
                "SELECT count(*) FROM {t} x WHERE strpos(x::text, '{needle}') > 0"
            )) > 0
        })
        .collect()
}

fn mailbox_dir() -> std::path::PathBuf {
    [
        std::path::PathBuf::from("../../.local/development-mailbox"),
        std::path::PathBuf::from(".local/development-mailbox"),
    ]
    .into_iter()
    .find(|p| p.is_dir())
    .expect("development mailbox")
}
/// The development-mailbox message named `<prefix>…` sent to `to` (removed after reading).
fn take_mail(prefix: &str, to: &str) -> Value {
    for entry in std::fs::read_dir(mailbox_dir()).unwrap().flatten() {
        let name = entry.file_name().to_string_lossy().to_string();
        if !name.starts_with(prefix) {
            continue;
        }
        let mail: Value = serde_json::from_slice(&std::fs::read(entry.path()).unwrap()).unwrap();
        if mail["email"] == to {
            std::fs::remove_file(entry.path()).unwrap();
            return mail;
        }
    }
    panic!("no {prefix} mail for {to}");
}
fn code_in(body: &str) -> String {
    body.split(|c: char| !c.is_ascii_digit())
        .find(|w| w.len() == 6)
        .unwrap()
        .to_owned()
}
fn png(rgb: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(64, 48, image::Rgb(rgb))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}
fn object_exists(s: &System, key: &str) -> bool {
    s.runtime.block_on(s.state.objects.get(key)).is_ok()
}
fn fails(r: anyhow::Result<Value>, detail: &str) {
    let e = r.expect_err(detail).to_string();
    assert!(e.contains(detail), "expected {detail}, got {e}");
}

#[test]
fn account_export_reauthenticated_deletion_and_what_others_keep() {
    let s = System::new();
    s.seed_space();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let alice_id = id(&alice.account);
    let bob_id = id(&bob.account);
    let alice_email = email(&s, "alice");
    connect(&mut alice, &mut bob);

    // Alice has a question both as the photo owner and as a voter on Bob's photo.
    // The voter row must be removed even though Bob's image check remains.
    let alice_check = uid();
    let bob_check = uid();
    s.sql(&format!(
        "INSERT INTO image_checks(id,account_id,kind,sha256s,ok,result) VALUES
           ('{alice_check}','{alice_id}','private',ARRAY[]::text[],true,'{{}}'),
           ('{bob_check}','{bob_id}','private',ARRAY[]::text[],true,'{{}}');
         INSERT INTO profile_photo_questions(check_id,subject_id,voter_id,due_at) VALUES
           ('{alice_check}','{alice_id}','{bob_id}',now()),
           ('{bob_check}','{bob_id}','{alice_id}',now());"
    ));

    // Alice's data in every category.
    let mut edit = Edit::default();
    edit.fields
        .insert("name".into(), json!("Dana from the garden"));
    alice.contact_edit(None, edit, None, false).unwrap();
    alice.sync_contacts().unwrap();
    let image = png([200, 120, 40]);
    let manifest = alice
        .prepare_media(&mut MemorySource(&image), "post", None, None)
        .unwrap();
    alice
        .upload_media(&manifest, &mut MemorySource(&image))
        .unwrap();
    let media_post = alice
        .post_with_media(
            "garden photos",
            "met",
            None,
            std::slice::from_ref(&manifest),
        )
        .unwrap();
    let public_post = alice.post("hello everyone", "public", None).unwrap();
    let met_post = alice.post("only for people I met", "met", None).unwrap();
    bob.like(&id(&met_post), true).unwrap();
    let reply = bob.post("lovely", "met", Some(&id(&met_post))).unwrap();
    alice.follow(&bob_id).unwrap();
    bob.follow(&alice_id).unwrap();
    let event = id(&alice
        .item_write(
            "event",
            json!({"title":"Seed swap","text":"","starts_at":"2027-03-01T10:00:00Z","ends_at":"2027-03-01T12:00:00Z","timezone":"Europe/Berlin","place":{"space_id":SPACE,"address":"Prinzessinnengarten, Berlin"}}),
            "public",
            &[],
            None,
        )
        .unwrap());
    bob.rsvp(&event, "going").unwrap();
    let space = uid();
    alice
        .post_json(
            "/spaces",
            json!({"id":space,"title":"Community garden","city":"Berlin","lat_e6":52500000,"lon_e6":13400000}),
        )
        .unwrap();
    bob.post_json(&format!("/spaces/{space}/save"), json!({}))
        .unwrap();
    alice
        .post_json(
            "/reports",
            json!({"id":uid(),"target_kind":"profile","target_id":bob_id,"reason":"spam","evidence":{"text":"buy now"}}),
        )
        .unwrap();
    // A chat Alice created (closes with her) and one Bob created (stays, without her).
    bob.publish_device().unwrap();
    let own_chat = alice.create_chat(std::slice::from_ref(&bob_id)).unwrap();
    bob.sync_chat(&own_chat).unwrap();
    alice.send_chat(&own_chat, "in my chat").unwrap();
    // The first chat used Alice's key package; her device publishes fresh ones.
    alice.publish_device().unwrap();
    let bobs_chat = bob.create_chat(std::slice::from_ref(&alice_id)).unwrap();
    alice.sync_chat(&bobs_chat).unwrap();
    alice.send_chat(&bobs_chat, "delivered hello").unwrap();
    bob.sync_chat(&bobs_chat).unwrap();
    alice.send_chat(&bobs_chat, "still queued").unwrap();
    let file = png([10, 20, 30]);
    let chat_media = alice
        .prepare_media(&mut MemorySource(&file), "chat", Some(&bobs_chat), None)
        .unwrap();
    alice
        .upload_media(&chat_media, &mut MemorySource(&file))
        .unwrap();
    let media_ids: Vec<String> = s
        .json(&format!(
            "SELECT json_agg(id) FROM media_objects WHERE owner_id='{alice_id}'"
        ))
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap().to_owned())
        .collect();
    assert_eq!(media_ids.len(), 2);
    let chunk_keys: Vec<String> = media_ids
        .iter()
        .map(|m| format!("media-{m}-000000"))
        .collect();
    assert!(chunk_keys.iter().all(|k| object_exists(&s, k)));
    // A public profile background: plain objects, deleted with the account.
    let background_key = format!("public-background-{alice_id}-0");
    s.runtime
        .block_on(s.state.objects.put(&background_key, &png([30, 90, 160])))
        .unwrap();
    s.runtime
        .block_on(
            sqlx::query("INSERT INTO profile_images(account_id,kind,check_id,objects)VALUES($1,'background',$2,$3)")
                .bind(&alice_id)
                .bind(uuid::Uuid::new_v4().to_string())
                .bind(vec![background_key.clone()])
                .execute(&s.state.pool),
        )
        .unwrap();

    // What only the server writes, or what has no foreign key: a plan, cross-posts, scheduled
    // items, an invite, a group call of Bob's, short links and entries of the moderation log.
    alice
        .prepare_message_schedule(
            &json!({"chat_id":bobs_chat,"text":"See you tomorrow","due_at":chrono::Utc::now()+chrono::Duration::hours(1)}),
        )
        .and_then(|p| alice.commit_message_schedule(p["id"].as_str().unwrap()))
        .unwrap();
    let planned = id(&alice.post("planned for later", "public", None).unwrap());
    let (public_id, call, request) = (id(&public_post), uid(), uid());
    let media_id = &media_ids[0];
    s.sql(&format!(
        "UPDATE posts SET status='scheduled', scheduled_at=now()+interval '3 days' WHERE id='{planned}';
         INSERT INTO billing_customers(account_id,customer_id) VALUES('{alice_id}','cus_test');
         INSERT INTO billing_refs(account_id,billing_ref) VALUES('{alice_id}','ref_test');
         INSERT INTO billing_subscriptions(subscription_id,account_id,customer_id,source,plan,billing_interval,status,anchor,current_period_start,current_period_end)
           VALUES('sub_test','{alice_id}','cus_test','stripe','plus','month','active',now(),now(),now()+interval '30 days'),
                 ('apple_test','{alice_id}','','apple','plus','month','active',now(),now(),now()+interval '30 days');
         INSERT INTO crossposts(post_id,author_id,channel_id,organization_id,service,label,mode,status,remote_url)
           VALUES('{public_id}','{alice_id}','ch','org','mastodon','My channel','now','sent','https://example.org/1');
         INSERT INTO username_holds(username,account_id,held_until) VALUES('alice_before','{alice_id}',now()+interval '90 days');
         INSERT INTO former_emails(account_id,email_key) VALUES('{alice_id}','former-hash');
         INSERT INTO contact_invites(token_hash,owner_id,expires_at) VALUES('secret-token-hash','{alice_id}',now()+interval '1 day');
         INSERT INTO calls(id,conversation_id,caller_id,media,created_at,answered_at,answered_by) VALUES('{call}','{bobs_chat}','{bob_id}','audio',now(),now(),'{alice_id}');
         INSERT INTO call_participants(call_id,account_id,participant,joined_at,seen_at) VALUES('{call}','{alice_id}','p1',now(),now());
         INSERT INTO short_links(code,kind,target_id) VALUES('alicecode','profile','{alice_id}'),('seed-swap','event','{event}'),('garden','space','{space}');
         INSERT INTO audio_moderation(object_id,post_ids) VALUES('{media_id}',ARRAY['{public_id}']);
         INSERT INTO account_restrictions(account_id,note) VALUES('{alice_id}','internal note');
         INSERT INTO moderator_audit(operator,action,target_kind,target_id,account_id,reason) VALUES
           ('Operator Name','decide','post','{public_id}','{alice_id}','internal reason'),
           ('Operator Name','decide','report','{request}','{alice_id}','internal reason'),
           ('Operator Name','read_account','account','{alice_id}','{alice_id}',''),
           ('Operator Name','legal_hold_set','account','{alice_id}','{alice_id}','order 1');
         INSERT INTO reports(id,reporter_id,target_kind,target_id,subject_id,reason,evidence,status,decided_at) VALUES
           ('{}','{bob_id}','post','{public_id}','{alice_id}','spam','{{}}','dismissed',now()),
           ('{}','{bob_id}','profile','{alice_id}','{alice_id}','impersonation','{{}}','open',NULL),
           ('{}','{bob_id}','message_request','{request}','{alice_id}','harassment','{{}}','dismissed',now());",
        uid(), uid(), uid()
    ));

    // Export: every category, decrypted where Alice holds the keys.
    let export = alice.export_server().unwrap();
    let server = &export["server"];
    assert_eq!(server["schema"], "socialhub.server-export");
    assert_eq!(server["version"], 1);
    assert_eq!(server["identity"]["email"], alice_email);
    for section in [
        "sessions",
        "passkeys",
        "devices",
        "key_releases",
        "encrypted_records",
        "connections",
        "connection_requests",
        "following",
        "audiences",
        "posts",
        "events",
        "event_rsvps",
        "event_checkins",
        "spaces",
        "media",
        "conversations",
        "chat_messages_on_server",
        "chat_send_log",
        "chat_backup",
        "history_transfers",
        "reports_filed",
        "reports_about_you",
        "metadata_kept",
        "left_out",
    ] {
        assert!(server[section].is_array(), "export misses {section}");
    }
    assert_eq!(server["connections"][0]["peer_id"], bob_id);
    assert_inventory_complete(&s, server);
    assert_eq!(server["subscriptions"].as_array().unwrap().len(), 2);
    assert_eq!(server["crossposts"][0]["channel"], "My channel");
    assert_eq!(server["scheduled_messages"][0]["status"], "scheduled");
    assert_eq!(server["contact_invites"][0]["used"], false);
    assert_eq!(server["call_participation"][0]["call_id"], call);
    // The moderation log shows the decision; reports only what can't name the reporter.
    assert_eq!(server["moderation_log"].as_array().unwrap().len(), 1);
    assert_eq!(server["moderation_log"][0]["action"], "decide");
    assert_eq!(server["reports_about_you"].as_array().unwrap().len(), 1);
    assert_eq!(server["reports_about_you"][0]["reason"], "spam");
    for hidden in [
        "Operator Name",
        "internal reason",
        "internal note",
        "legal_hold_set",
        "read_account",
        "harassment",
        "impersonation",
        "secret-token-hash",
        request.as_str(),
    ] {
        assert!(
            !server.to_string().contains(hidden),
            "the export shows {hidden}"
        );
    }
    // Four posts and the event (events are typed posts).
    assert_eq!(server["posts"].as_array().unwrap().len(), 5);
    assert!(server["posts"]
        .as_array()
        .unwrap()
        .iter()
        .any(|p| p["kind"] == "event" && p["payload"]["title"] == "Seed swap"));
    assert_eq!(server["reports_filed"][0]["reason"], "spam");
    assert_eq!(server["followers_count"][0]["n"], 1);
    let decrypted = &export["decrypted"];
    assert!(decrypted["contacts"]
        .to_string()
        .contains("Dana from the garden"));
    assert!(decrypted["scheduled_messages"]
        .to_string()
        .contains("See you tomorrow"));
    assert!(decrypted["scheduled_posts"]
        .to_string()
        .contains("planned for later"));
    let texts = decrypted["posts"].to_string();
    for text in ["garden photos", "hello everyone", "only for people I met"] {
        assert!(texts.contains(text), "export misses post {text}");
    }
    assert!(
        decrypted["posts"]
            .as_array()
            .unwrap()
            .iter()
            .any(|p| p["id"] == id(&media_post)
                && p["media"].as_array().is_some_and(|m| m.len() == 1))
    );
    // Bob's export never reveals who reported him or their note, and nothing at all before a
    // decision.
    let bob_export = bob.get("/me/export").unwrap();
    assert_eq!(bob_export["reports_about_you"], json!([]));
    assert!(!bob_export.to_string().contains(&alice_email));
    // Export has a fixed UTC-minute window. A burst can straddle the minute boundary
    // and get two successful requests on each side before the limiter refuses one.
    let limited = (0..5)
        .find_map(|_| alice.get("/me/export").err())
        .expect("an export burst should hit the rate limit");
    assert!(
        limited.to_string().contains("export_rate_limited"),
        "{limited}"
    );

    // Deletion needs re-authentication.
    let options = alice.delete_options().unwrap();
    assert_eq!(options["kind"], "account");
    assert!(options["methods"].to_string().contains("email"));
    fails(
        alice.delete_account(&json!({})),
        "reauthentication_required",
    );
    let sent = alice.delete_email_code().unwrap();
    let verification = sent["verification_id"].as_str().unwrap();
    let code = code_in(
        take_mail("delete-code-", &alice_email)["body"]
            .as_str()
            .unwrap(),
    );
    let wrong = if code == "000000" { "111111" } else { "000000" };
    fails(
        alice
            .delete_account(&json!({"method":"email","verification_id":verification,"code":wrong})),
        "invalid_verification",
    );
    fails(
        alice.delete_account(&json!({"method":"authenticator","code":"123456"})),
        "invalid_authenticator_code",
    );
    let old_token = alice.token.as_str().unwrap().to_owned();
    let result = alice
        .delete_account(&json!({"method":"email","verification_id":verification,"code":code}))
        .unwrap();
    assert_eq!(result["kind"], "account");
    assert!(alice.token.is_null());

    // Every row, every object.
    assert_eq!(remaining(&s, &alice_id), Vec::<(String, i64)>::new());
    assert_eq!(tables_containing(&s, &alice_email), Vec::<String>::new());
    // Names she gave up are free again at once.
    assert_eq!(tables_containing(&s, "alice_before"), Vec::<String>::new());
    // Her id is left only where a reason is written down (KEPT_COLUMNS, docs/specs/privacy.md).
    assert_eq!(
        tables_containing(&s, &alice_id),
        [
            "account_tombstones",
            "moderator_audit",
            "outbox",
            "peer_removals",
            "reports"
        ]
    );
    // Stripe is told to cancel; a plan bought from Apple can only be cancelled by its buyer.
    assert_eq!(
        s.json("SELECT json_agg(subscription_id) FROM billing_cancellations"),
        json!(["sub_test"])
    );
    assert_eq!(s.count("SELECT count(*) FROM short_links"), 0);
    assert_eq!(s.count("SELECT count(*) FROM audio_moderation"), 0);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM media_chunks WHERE object_id IN ('{}')",
            media_ids.join("','")
        )),
        0
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM conversations WHERE id='{own_chat}'"
        )),
        0
    );
    s.maintain();
    assert_eq!(s.count("SELECT count(*) FROM object_deletions"), 0);
    for key in &chunk_keys {
        assert!(!object_exists(&s, key), "{key} still in object storage");
    }
    assert!(
        !object_exists(&s, &background_key),
        "public background still in object storage"
    );
    // The deletion log has no personal data.
    let log = s.json("SELECT row_to_json(d) FROM deletion_log d ORDER BY id DESC LIMIT 1");
    assert_eq!(log["kind"], "account");
    assert!(!log.to_string().contains(&alice_id));
    assert!(!log.to_string().contains(&alice_email));
    // Confirmation email (development mailbox stands in for the mailer).
    let mail = take_mail("deleted-", &alice_email);
    assert!(mail["subject"].as_str().unwrap().contains("deleted"));
    assert!(mail["body"].as_str().unwrap().contains("@alice"));

    // Her other devices are told to wipe; the tombstone is public.
    let r = s.request("GET", "/me", Some(&old_token), json!({}));
    assert_eq!(r.status(), 410);
    assert_eq!(
        s.request(
            "GET",
            &format!("/accounts/{alice_id}/deleted"),
            None,
            json!({})
        )
        .json::<Value>()
        .unwrap()["deleted"],
        true
    );
    // The email can sign up again (no active suspension).
    let _again = s.user("alice", false);

    // Bob keeps what reached his device and sees a deleted account; his comment under her
    // post went with the post (deleting a post deletes its comments).
    assert!(bob
        .local_chat_history(&bobs_chat)
        .to_string()
        .contains("delivered hello"));
    let connections = bob.connections_synced().unwrap();
    assert!(connections.iter().all(|c| c["peer"]["id"] != alice_id));
    assert_eq!(bob.deleted_peers(), vec![alice_id.clone()]);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id='{}'",
            id(&reply)
        )),
        0
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM conversations WHERE id='{bobs_chat}'"
        )),
        1
    );
    // Idempotent: running it again changes nothing and does not fail.
    let again = s
        .runtime
        .block_on(socialhub_server::privacy::erase(&s.state, &alice_id))
        .unwrap();
    assert_eq!(again["kind"], "absent");
    s.maintain();
}

#[test]
fn guest_deletion_removes_the_device_identity() {
    let s = System::new();
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("cli").unwrap();
    let mut bob = s.user("bob_g", true);
    let guest_id = id(&guest.account);
    let code = bob.connection_code().unwrap();
    let request = guest
        .scan_connection_code(code["token"].as_str().unwrap())
        .unwrap();
    bob.accept_connection(&id(&request)).unwrap();
    guest.connection_code().unwrap();
    let mut edit = Edit::default();
    edit.fields.insert("name".into(), json!("Local only"));
    guest.contact_edit(None, edit, None, false).unwrap();
    assert!(!remaining(&s, &guest_id).is_empty());

    let export = guest.export_server().unwrap();
    assert_eq!(export["server"]["identity"]["kind"], "guest");
    assert!(export["decrypted"]["contacts"]
        .to_string()
        .contains("Local only"));
    assert_eq!(guest.delete_options().unwrap()["kind"], "guest");
    let device = guest.device_id.clone();
    let token = guest.token.as_str().unwrap().to_owned();
    guest.delete_account(&json!({})).unwrap();
    assert_eq!(remaining(&s, &guest_id), Vec::<(String, i64)>::new());
    assert_eq!(
        tables_containing(&s, &guest_id),
        ["account_tombstones", "outbox", "peer_removals"]
    );
    assert_eq!(
        s.request("GET", "/me", Some(&token), json!({})).status(),
        410
    );
    let r = s.request(
        "POST",
        "/auth/device/challenge",
        None,
        json!({"id":guest_id}),
    );
    assert_eq!(r.status(), 410);
    let _ = device;
    bob.connections_synced().unwrap();
    assert_eq!(bob.deleted_peers(), vec![guest_id]);
}

#[test]
fn retention_limits_clean_old_rows() {
    let s = System::new();
    let alice = s.user("ret", false);
    let me = id(&alice.account);
    s.sql(&format!(
        "INSERT INTO key_material_audit(account_id,method,outcome,client,created_at) VALUES('{me}','email_code','released','ua',now()-interval '91 days'),('{me}','email_code','released','ua',now());
         INSERT INTO auth_throttle(key,failures,updated_at) VALUES('login:old',3,now()-interval '2 days'),('login:new',3,now());
         INSERT INTO outbox(topic,object_id,created_at,delivered_at) VALUES('x','old',now()-interval '2 days',now()-interval '2 days');
         INSERT INTO account_tombstones(id,deleted_at) VALUES('{}',now()-interval '91 days');
         INSERT INTO deletion_log(kind,counts,deleted_at) VALUES('guest','{{}}',now()-interval '366 days');",
        uid()
    ));
    let report = s.maintain();
    assert!(report["retention"].is_object());
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM key_material_audit WHERE account_id='{me}' AND created_at < now()-interval '90 days'")),
        0
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM key_material_audit WHERE account_id='{me}'"
        )),
        1
    );
    assert_eq!(
        s.count("SELECT count(*) FROM auth_throttle WHERE key='login:old'"),
        0
    );
    assert_eq!(
        s.count("SELECT count(*) FROM auth_throttle WHERE key='login:new'"),
        1
    );
    assert_eq!(
        s.count("SELECT count(*) FROM outbox WHERE object_id='old'"),
        0
    );
    assert_eq!(s.count("SELECT count(*) FROM account_tombstones"), 0);
    assert_eq!(s.count("SELECT count(*) FROM deletion_log"), 0);
}

#[test]
fn deleting_a_post_removes_it_its_comments_likes_and_media_unless_a_report_is_open() {
    let s = System::new();
    let mut alice = s.user("del_a", true);
    let mut bob = s.user("del_b", true);
    connect(&mut alice, &mut bob);
    let image = png([1, 2, 3]);
    let manifest = alice
        .prepare_media(&mut MemorySource(&image), "post", None, None)
        .unwrap();
    alice
        .upload_media(&manifest, &mut MemorySource(&image))
        .unwrap();
    let post = id(&alice
        .post_with_media(
            "to be deleted",
            "met",
            None,
            std::slice::from_ref(&manifest),
        )
        .unwrap());
    let object: String = s
        .json(&format!(
            "SELECT to_json(object_id) FROM post_media WHERE post_id='{post}'"
        ))
        .as_str()
        .unwrap()
        .to_owned();
    let comment = id(&bob.post("nice", "met", Some(&post)).unwrap());
    bob.like(&post, true).unwrap();
    alice
        .call(
            "DELETE",
            &format!("/posts/{post}"),
            None,
            Default::default(),
        )
        .unwrap();
    for (table, column, value) in [
        ("posts", "id", &post),
        ("posts", "id", &comment),
        ("post_likes", "post_id", &post),
        ("post_media", "post_id", &post),
        ("media_objects", "id", &object),
        ("media_chunks", "object_id", &object),
    ] {
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM {table} WHERE {column}='{value}'"
            )),
            0,
            "{table} still holds {value}"
        );
    }
    s.maintain();
    assert!(!object_exists(&s, &format!("media-{object}-000000")));

    // A reported post is hidden and kept until the report is decided.
    let reported = id(&alice.post("reported", "met", None).unwrap());
    let key = s.json(&format!(
        "SELECT wrapped_key FROM posts WHERE id='{reported}'"
    ));
    assert!(!key.is_null());
    s.sql(&format!(
        "INSERT INTO reports(id,reporter_id,target_kind,target_id,subject_id,reason,evidence) VALUES('{}','{}','post','{reported}','{}','spam','{{}}')",
        uid(),
        id(&bob.account),
        id(&alice.account)
    ));
    alice
        .call(
            "DELETE",
            &format!("/posts/{reported}"),
            None,
            Default::default(),
        )
        .unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id='{reported}' AND status='deleted'"
        )),
        1
    );
    assert!(bob.feed().unwrap().to_string().find("reported").is_none());
    s.maintain();
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM posts WHERE id='{reported}'")),
        1
    );
    s.sql(&format!(
        "UPDATE reports SET decided_at=now(), status='decided' WHERE target_id='{reported}'"
    ));
    s.maintain();
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM posts WHERE id='{reported}'")),
        0
    );
}

#[test]
fn emails_followers_and_declined_requests_are_not_kept_readable() {
    let s = System::new();
    let mut alice = s.user("keyed_a", true);
    let mut bob = s.user("keyed_b", true);
    let (a, b) = (id(&alice.account), id(&bob.account));
    alice.follow(&b).unwrap();
    // The follower is a keyed pseudonym; the followed account and the count stay readable.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM follow_edges WHERE peer_id='{b}' AND owner_key <> '{a}'"
        )),
        1
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM follow_edges WHERE owner_key='{a}' OR peer_id='{a}'"
        )),
        0
    );
    assert_eq!(alice.get("/following").unwrap()["people"][0]["id"], b);
    // Signup approval stores a keyed hash only.
    s.runtime
        .block_on(socialhub_server::signup_access::allow(
            &s.state,
            "tester@example.test",
        ))
        .unwrap();
    assert_eq!(
        s.count("SELECT count(*) FROM signup_allowed WHERE email_key LIKE '%@%'"),
        0
    );
    assert!(s
        .runtime
        .block_on(socialhub_server::signup_access::allowed(
            &s.state,
            " Tester@Example.test "
        ))
        .unwrap());
    // The key-release log keeps a platform label, not the user agent.
    assert_eq!(
        s.count("SELECT count(*) FROM key_material_audit WHERE length(coalesce(client,'')) > 13"),
        0
    );
    // A declined request is deleted at once; declining again is idempotent.
    let request = alice.request_connection(&b, None).ok();
    if let Some(request) = request {
        let rid = id(&request);
        bob.decline_connection(&rid).unwrap();
        bob.decline_connection(&rid).unwrap();
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM connection_requests WHERE id='{rid}'"
            )),
            0
        );
    }
}

#[test]
fn approved_retention_limits_and_inactive_guests() {
    let s = System::new();
    let alice = s.user("ret2", true);
    let me = id(&alice.account);
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("cli").unwrap();
    let guest_id = id(&guest.account);
    let mut active = s.client();
    active.prepare_anonymous(PASSWORD).unwrap();
    active.register_anonymous("cli").unwrap();
    let active_id = id(&active.account);
    s.sql(&format!(
        "UPDATE accounts SET last_seen_at=now()-interval '91 days' WHERE id='{guest_id}';
         INSERT INTO strikes(id,account_id,category,reason,created_at,expires_at) VALUES
           ('{}','{me}','spam','x',now()-interval '200 days',now()-interval '91 days'),
           ('{}','{me}','spam','x',now()-interval '40 days',now()-interval '10 days');
         INSERT INTO image_checks(id,account_id,kind,sha256s,ok,result,created_at) VALUES
           ('{}','{me}','public','{{}}',true,'{{}}',now()-interval '2 days');
         INSERT INTO reports(id,reporter_id,target_kind,target_id,reason,evidence,status,decided_at) VALUES
           ('{}','{me}','profile','{active_id}','spam','{{\"text\":\"x\"}}','decided',now()-interval '184 days'),
           ('{}','{me}','profile','{guest_id}','spam','{{\"text\":\"x\"}}','decided',now()-interval '30 days');
         INSERT INTO csam_reports(id,account_id,context,reference,image_hashes,objects,status,created_at,retain_until) VALUES
           ('{}','{me}','report','r','{{}}',0,'reported',now()-interval '400 days',now()-interval '1 day'),
           ('{}','{me}','report','r','{{}}',0,'to_report',now()-interval '400 days',now()-interval '1 day');",
        uid(), uid(), uid(), uid(), uid(), uid(), uid()
    ));
    s.maintain();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM strikes WHERE account_id='{me}'"
        )),
        1
    );
    assert_eq!(s.count("SELECT count(*) FROM image_checks"), 0);
    assert_eq!(s.count("SELECT count(*) FROM reports"), 1);
    // A match that has not been reported yet is never deleted automatically.
    assert_eq!(s.count("SELECT count(*) FROM csam_reports"), 1);
    assert_eq!(remaining(&s, &guest_id), Vec::<(String, i64)>::new());
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM accounts WHERE id='{active_id}'"
        )),
        1
    );
}

/// Settings → Account → "Object, pause or ask" (docs/specs/data-requests-in-app.md): a person
/// answers by email; the question is in the export and goes with the account.
#[test]
fn a_question_about_the_data_reaches_a_person_and_goes_with_the_account() {
    let s = System::new();
    let mut alice = s.user("alice_asks", true);
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("cli").unwrap();
    let ask = |client: &mut Sdk, body: Value| {
        client.call(
            "POST",
            "/me/data-requests",
            Some(body),
            std::collections::BTreeMap::new(),
        )
    };
    let pause = json!({"kind":"pause","message":"Please pause suggestions."});
    fail(
        ask(&mut alice, json!({"kind":"shout","message":"Hello"})),
        "invalid_data_request",
    );
    fail(
        ask(&mut alice, json!({"kind":"pause","message":"  "})),
        "invalid_data_request",
    );
    // A guest has no address with us, so the answer needs one.
    fail(ask(&mut guest, pause.clone()), "invalid_email");
    let request = id(&ask(&mut alice, pause.clone()).unwrap());
    let reply_to = email(&s, "guest_reply");
    ask(
        &mut guest,
        json!({"kind":"question","message":"What is stored?","email":reply_to}),
    )
    .unwrap();

    let queue = s
        .runtime
        .block_on(socialhub_server::reports::queue(&s.state))
        .unwrap();
    let open: Vec<&Value> = queue
        .iter()
        .filter(|q| q["kind"] == "data_request")
        .collect();
    assert_eq!(open.len(), 2, "{queue:?}");
    assert_eq!(open[0]["id"], request.as_str());
    assert!(!open[0]["due_at"].is_null());
    let decide = |id: &str, note: &str| {
        s.runtime.block_on(socialhub_server::reports::decide(
            &s.state, id, "allow", note,
        ))
    };
    assert!(decide(&request, "").is_err(), "an answer needs words");
    let note = format!("We paused suggestions for you ({request}).");
    decide(&request, &note).unwrap();
    let address = email(&s, "alice_asks");
    let mails: Vec<Value> = std::fs::read_dir(mailbox_dir())
        .unwrap()
        .flatten()
        .filter_map(|f| serde_json::from_slice(&std::fs::read(f.path()).ok()?).ok())
        .filter(|m: &Value| m["body"].as_str().is_some_and(|b| b.contains(&note)))
        .collect();
    assert_eq!(mails.len(), 1);
    assert_eq!(mails[0]["email"], address);

    // Six months after the answer it is gone; an open one stays.
    s.sql("UPDATE data_requests SET answered_at=now()-interval '184 days' WHERE status='answered'");
    s.maintain();
    assert_eq!(s.count("SELECT count(*) FROM data_requests"), 1);
    s.runtime
        .block_on(socialhub_server::privacy::erase(
            &s.state,
            &id(&guest.account),
        ))
        .unwrap();
    assert_eq!(s.count("SELECT count(*) FROM data_requests"), 0);
}
