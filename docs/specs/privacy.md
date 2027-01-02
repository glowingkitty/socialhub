# Privacy: data export and account deletion

Status: implemented 28 November 2026 (web, Rust core and server; Apple written, tests unrun).
Legal background: [data inventory](../legal/data-inventory.md), [privacy policy](../legal/privacy-policy.md),
[GDPR compliance pass](../legal/gdpr-compliance.md).

## Where it lives

| Part | Code |
|---|---|
| Server endpoints, erasure, retention jobs | `crates/socialhub-server/src/privacy.rs` (mail through `email::deliver`), migration `0016_privacy.sql`, `worker.rs` |
| Client core ops | `crates/socialhub-client-core/src/privacy.rs`; web/Apple dispatcher ops in `crates/socialhub-web-core/src/lib.rs` |
| Web | `frontend/src/lib/privacy/` (zip, device data, export), `components/PrivacyDialogs.tsx`, settings menu in `AppShell.tsx` |
| Apple | `apple/SocialHubKit/Sources/SocialHubKit/{Zip,DataExport,LivePrivacy}.swift`, `apple/SocialHub/Sources/Features/Privacy/` |
| Tests | `crates/socialhub-server/tests/privacy.rs`, `frontend/tests/flows/privacy.spec.ts`, `frontend/tests/real/privacy.spec.ts`, `apple/SocialHubKit/Tests/SocialHubKitTests/PrivacyTests.swift`, `apple/SocialHubUITests/PrivacyUITests.swift` |

## Server API

All endpoints take the device's bearer token (guest device or account).

- `GET /me/export`: every row the server holds for the identity as JSON (`schema: "socialhub.server-export"`, `version: 1`). Rate limit: 2 per minute, 5 per hour, 10 per day per identity (`429 export_rate_limited` with `Retry-After`). End-to-end encrypted rows stay encrypted; the client core decrypts them.
- `POST /me/delete/options`: `{kind: "guest"|"account", methods, passkey?, email?}`. Guests: `methods: ["confirm"]`. Accounts: `passkey` (with WebAuthn request options, purpose `account-delete`), `authenticator`, `email`.
- `POST /me/delete/email-code`: accounts only; emails a 6-digit code (10 minutes, 5 attempts) and returns `{verification_id}`.
- `POST /me/delete`: `{confirm: "DELETE", method?, code?, verification_id?, passkey?: {challenge_id, credential}}`. Accounts must re-authenticate (`403 reauthentication_required` otherwise); failures count in `auth_throttle` (`account-delete:<id>`). Returns `{deleted: true, kind, rows: {table: count}}`.
- `GET /accounts/{id}/deleted`: public, `{deleted: bool}` from the tombstone (a device whose session expired asks after a failed sign-in).
- Any request with a session of a deleted identity: `410 account_deleted`. The device login challenge of a deleted guest: `410 account_deleted`.
- `GET /connections` adds `removed: [{peer_id, revision, reason: "account_deleted"}]`; with `?since=N` only newer ones.

### Server export sections

`identity` (kind, id, email, username, created_at, plan, profile_status, public_profile, share_met_history, public_keys, key_bundle), `sessions`, `passkeys`, `authenticator`, `devices`, `key_releases`, `encrypted_records`, `connections`, `connection_requests`, `connection_codes`, `peer_removals`, `peer_cards_sent`, `peer_cards_received`, `following`, `followers_count`, `audiences`, `posts` (with `media` object ids and the moderation verdict), `likes`, `hidden_posts`, `events`, `event_attendance`, `spaces`, `space_saves`, `communities_owned`, `community_memberships` (with the hidden choice), `community_join_requests` (with your answers), `media`, `attachments`, `conversations`, `chat_messages_on_server` (metadata of own queued messages), `chat_send_log`, `chat_deliveries_pending`, `chat_backup`, `chat_backup_local_confirmation`, `history_transfers` (device-owned history metadata, [chat-history.md](chat-history.md)), `reports_filed`, `reports_about_you` (decided ones about a post or the profile; never the reporter, their note or the time of the report, Art. 15(4)), `daily_usage`, `account_details`, `former_usernames`, `former_emails` (when last used; only a keyed hash is stored), `new_device_protection`, `backup_codes` (count), `subscriptions`, `stripe_customer`, `payment_references`, `crossposts`, `scheduled_messages` (text sealed for the sender), `scheduled_post_allowance`, `scheduled_post_charges`, `quota_charged_ahead`, `contact_invites`, `event_invites_sent`, `event_settings`, `event_joining` (who can join your events), `event_guest_joins` (one day), `private_post_links`, `short_links`, `private_post_audience_links`, `call_participation`, `ai_checks`, `photo_questions_answered`, `community_rules_set`, `community_chats_joining`, `community_history_requests`, `community_media_sent`, `moderation_log` (decisions and their time), `profile_link`, `link_chats_started`, `link_chats_received`, `signup_approved`, `metadata_kept` (plain-language list), `left_out` (what is missing on purpose and why, the same for everyone), and, when the moderation tables exist, `strikes`, `freezes`, `restrictions`, `rejected_posts`, `profile_images`, `image_checks`, `quota_usage`, `launch_promo`.

`tests/privacy.rs` lists every table: `EXPORTED` (with its section) or `NOT_EXPORTED` (with the reason), and every column that names a person: `IDENTITY_COLUMNS` (empty after a deletion) or `KEPT_COLUMNS` (with the reason). A new table or column in neither list fails the test.

The web app asks its core whether a server identity exists right before an export or a deletion (`checkServerIdentity`) and shows an error when the core can't answer, for example because the app is open in another tab. It never falls back to the device alone without saying so.

## Erasure (`privacy::erase`)

One transaction, idempotent (an absent identity returns `{kind: "absent"}`):

1. Queue storage objects in `object_deletions`: own media chunks (`media-<id>-<index>`), own attachments, everything in conversations the identity created, public profile images.
2. Conversations the identity created close: their archive grants, messages, media, attachments, members, epochs.
3. Elsewhere: its place in other people's calls (`call_participants`, `calls.answered_by`), its scheduled messages, short links to its profile and spaces, its queued messages (`sender_id`), welcomes to it, its memberships and archive grants, its group join requests ([group invite links](group-invite-links.md)); group invite links it made stay for the group with `created_by = NULL`; its profile link code and every profile link chat row it is part of ([profile links](profile-links.md)).
4. Devices and keys: key packages, pairings, challenges, sessions (hashes kept in `revoked_sessions` until they expire), passkeys, authenticator, key-release log.
5. Posts go with their comments, likes, hides, short links and check results (`purge_posts`); then own media objects (chunks cascade). Cross-post records cascade; what was already published on another network stays there.
6. Audiences: own epochs and all grants to or from the identity.
7. Encrypted records and record sync.
8. Social graph: `peer_removals` rows for every connected person, then connections, requests, codes, peer cards, follows.
9. Events, attendance, spaces, saves, guest usage counters, reports it filed, throttles, email codes, its allowlist entry.
10. Moderation (when present): an active suspension or public-post ban becomes a `moderation_holds` row keyed by a hash of the email (until the restriction ends, however long; signup refuses that email with `403 account_suspended`); then strikes, restrictions, rejected posts, image checks and profile images go.
11. The account row; `account_tombstones` (id only, 90 days); `outbox` event `account.deleted`; `deletion_log` with counts only.

After commit the endpoint deletes queued objects at once; the worker retries leftovers every run (`drain_objects`, a row is removed only after its object is gone). A confirmation email goes to an account's address (in development: `.local/development-mailbox/deleted-<uuid>`).

Kept on purpose, each under its own retention: reports about the person (`subject_id`), CSAM reports, the moderator audit log, active legal holds, the tombstone, `peer_removals` and a moderation hold (keyed hash of the email). Running Stripe subscriptions are queued for cancellation (`billing_cancellations`, the subscription id only); a plan bought through Apple can only be cancelled by its buyer. We hold no invoices: Stripe and Apple are the sellers.

Legal hold (`legal.rs`, owner decision 7 Dec 2026; only on a valid order, docs/legal/data-requests.md): before step 1, if the identity is under an active hold, its export document (the same rows as `GET /me/export`) is copied to `legal_hold_preserved`, and the storage objects this erasure queues are listed in `legal_hold_objects`, which `drain_objects` skips. The erasure itself runs unchanged (the person, their devices and contacts see a normal deletion). When the hold ends, maintenance deletes the copy and releases the objects to the deletion queue. While a hold is active, the retention jobs (`privacy::retention`, chat-message expiry, rejected-post and report-evidence expiry) skip the account's rows, guest expiry skips it, and deleting a post only hides it (`status='deleted'`) until the hold ends. Moderator actions on the account are in `moderator_audit` (`audit.rs`), kept at least a year.

## Device side

- Export (`export_server` op, then platform code): one ZIP, built on the device, stored entries.
  - `export.json`: schema below.
  - `media/posts/…`, `media/server-posts/…`, `media/contacts/…`: the files as stored (full stored
    size, metadata removed, the AI marker where set; no originals are kept, see posting.md
    "Media metadata").
  - `index.html`: overview without scripts or external resources.
  - `README.txt`.
  Web streams each file's CRC and composes the archive from Blobs; Apple streams from files in 1 MiB chunks.
- Delete: `delete_options`, then `delete_email_code` if needed, then `delete_account`. The core forgets the session; the platform wipes:
  - web: every `socialhub*` localStorage and sessionStorage key, the IndexedDB databases (`socialhub-device-v1`, `socialhub-device`, `socialhub-ui-demo-photos`, `socialhub-ui-demo-posts`, plus any other `socialhub*`), Cache Storage and service workers;
  - Apple: Application Support `SocialHub`, `SocialHubLive`, `SocialHubDemo`, temporary files, `socialhub*` UserDefaults, the Keychain master key, chat reminder notifications.
- Deleted elsewhere: a `410 account_deleted` makes the core forget the identity; web (`deletedElsewhere`) and Apple (`wipeDeletedElsewhere`) wipe the device.
- Connected people: `connections_synced` records `removed` peers in `state.deleted_peers` (op `deleted_peers`), drops their connection rows, pinned keys, peer names and cached audience keys. Delivered chat history stays in the journal.

## Export schema `socialhub.export` version 1

```
{
  "schema": "socialhub.export", "version": 1, "generated_at": ISO-8601,
  "kind": "guest" | "account",
  "device": {
    "profile": {"local_username": string|null, "me": object|null},
    "consent": {"acceptedAt", "terms", "privacy"} | null,
    "contacts": [SavedContact], "contact_photos": {photo_id: "media/contacts/…"},
    "chats": [Conversation], "posts": [Post + media paths], "events": [...], "spaces": [...],
    "settings": {key: value}, "encrypted_device_journal": "present…" | "absent",
    "storage": {"localStorage"|"userDefaults": {...}, "sessionStorage"?: {...}}
  },
  "server": null | {
    "server": <GET /me/export>,
    "decrypted": {"contacts": [...], "peer_names": {...}, "posts": [... + "media_files"], "scheduled_messages": [...], "scheduled_posts": [... without media files], "chats": {chat_id: [messages]}},
    "deleted_peers": {...}
  },
  "files": [{"path", "kind", "of", "mime", "bytes"}]
}
```

A new field is additive within version 1; renaming or removing one bumps the version.
