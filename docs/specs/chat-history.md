# Chat history: devices own it, the server relays

Owner decision (Marco, 11 Dec 2026), superseding the recent-server-history model in
[architecture.md](architecture.md#question-6-discussion-cross-device-history-and-storage). Like
[media sync](media-sync.md) for files: **message history lives on the devices**. The server passes
each encrypted packet on and keeps it only until every device that should store it confirmed it
stored it durably, or until the ordinary 30-day window (shorter for
[disappearing messages](disappearing-messages.md)) ends. Source audit and history:
[handover](../handovers/2026-12-11-device-owned-chat-history.md).

Code: server `crates/socialhub-server/src/relay.rs` (deliveries, acknowledgements, early deletion,
chunked blobs, cloud backup, transfers), migration `0070_device_owned_history.sql`, the send log
(`0069`); core `crates/socialhub-client-core/src/chat_history.rs` and `chat_backup.rs`; bridge ops
in `crates/socialhub-web-core/src/lib.rs` (`relay_ack*`, `chat_backup_*`, `history_transfer_*`);
web Settings → Backups `ChatHistorySettings.tsx`, `HistorySetup.tsx`, `HistoryBanner.tsx`, `core.worker.ts`
(`afterCommit`); Apple `LiveHistory.swift`, `ChatHistorySettingsView.swift`,
`HistorySetupView.swift`, `CoreBridge.swift`. Tests: `crates/socialhub-server/tests/chat_history.rs`,
`frontend/tests/flows/chat-history.spec.ts`, `frontend/tests/components/chat-history-previews.spec.ts`.

## Relay

- **Snapshot.** When the server accepts a packet it records who should store it
  (`chat_deliveries`): every active signed-in device (`account_devices` with a pinned MLS device id,
  not signed out, seen in the last 30 days) of every member, including the sender's other devices.
  A welcome goes to its one destination device; a message to someone who blocked the sender goes to
  the sender's own devices only. A guest's device is its account. A member account without an
  eligible device gets a placeholder that can never be acknowledged, so its copy can't end early.
  The sending device counts as delivered. Identical packet bytes for several devices are one row in
  `chat_messages` and one delivery per device.
- **Device-scoped reads (phase 2).** With early deletion on, `GET /chats/{id}/messages` serves an
  application packet only to the devices in its snapshot, archive grant or not: a device added later
  gets older history only from an approved transfer or a backup. Rows without a snapshot (written
  before `0070`) keep the legacy reads until their ordinary expiry.
- **Acknowledgement.** `POST /chats/deliveries/ack {messages}` is bound to the session's pinned MLS
  device (`login_sessions.device_id → account_devices.mls_device_id`); ids not addressed to it are
  ignored, repeats are harmless. Reads (`GET /chats/{id}/messages`) filter welcomes to the session's
  device.
- **Durable first.** `sync_chat` notes a packet only after it is in `state` (history, applied MLS
  state, a joined welcome, a reset). Skipped packets (a group this device isn't in yet), decrypt or
  enrolment errors, and a cursor advance alone are never acknowledged. The platform sends the
  acknowledgements only after its own durable journal commit: the web worker's fenced IndexedDB
  transaction (`afterCommit` in `core.worker.ts`), the Apple journal file (`LiveSession.call`), the
  CLI's synchronous journal. A failed acknowledgement stays pending (at most 5,000) and is sent with
  the next call; nothing replays MLS state.
- **Ciphertext-free metadata.** Chat visibility after a deletion, the clear cutoff and reply
  reminders read `chat_send_log` (id, chat, sender, kind, sequence, destination, request digest,
  created and ordinary expiry), never `chat_messages`, so ending a packet early changes none of
  them. Send retries and daily quotas already use it (`0069`).

## Migration (non-destructive)

1. **Phase 1, now (default).** Snapshots and acknowledgements are collected; nothing is deleted
   early; legacy reads (`GET …/messages`, archive grants, `history`) keep working. Rows written
   before `0070` (or by an old binary) have no snapshot and keep their ordinary expiry.
2. **Phase 2 (`SOCIALHUB_CHAT_RELAY_EARLY_DELETE=true`).** The worker ends a packet (sets
   `expires_at` to now; the regular expiry deletes it, so **legal holds apply unchanged** and held
   rows stay out of reads) when, ten minutes after it was accepted:
   - every snapshotted device that is still active acknowledged it, and
   - for application messages, every recipient account has a **native** acknowledgement of this
     packet (iPhone, iPad, Mac, CLI; a browser or an unknown client never counts, since browsers
     can be evicted).
   Backups don't count yet. A backup is one device's journal at one moment: a browser that missed
   messages, or a newer backup from another device, would claim coverage by time it doesn't have
   (Codex review, 11 Dec 2026; regression in `deliveries_end_early_only_after_durable_acks_and_a_native_copy`).
   Counting them needs exact per-message coverage of the confirmed local and the current cloud
   snapshot; until then `chat_backup_coverage` and `chat_backups.covered_through` are shown to the
   user only. An account with browsers only keeps the ordinary 30-day window.
   Control packets (commits, welcomes, resets) end once every eligible device processed them.
3. Turning phase 2 on in production is Marco's call after reviewing phase-1 coverage. The
   production retention review must include database storage versions and disaster-recovery
   snapshots; nothing in production was changed by this work.

## New device

After signing in on a device (log in, device link or recovery; not sign-up) the chat list shows
**"Bring your chat history to this device"** (closeable, never over the list). **Settings →
Backups** (its own group, after Storage & data, on web and Apple) → "Bring history to this device"
opens the same choices:

- **From another device.** The new device creates an ephemeral X-Wing key pair (kept in its
  encrypted journal) and posts a request signed with the account key that names its pinned device
  and public key (`POST /me/history-transfers`); the server can neither redirect it nor swap the
  key. Both devices show a six-digit code derived from the key. On a signed-in device the person
  compares the code and taps **Send history**: that device seals its local journal (messages, edits,
  deletions, media manifests) with a fresh key, uploads it in authenticated, resumable chunks, seals
  the key to the requester's public key (`pq::grant_seal`) and posts a signed offer. Only the
  requesting device can download the chunks; it checks every chunk and the whole digest, opens the
  grant, applies the account's current deletions and clears (`GET /me/history-floors`), merges
  (nothing already here changes, deleted and cleared messages stay gone), commits its journal, and
  only then completes the transfer, which deletes the ciphertext. A request waits 24 hours, so the
  source can be offline when it is made. Live group enrolment is unchanged and independent.
  Files then come from the other device's storage through [media sync](media-sync.md) refills. The
  older unapproved history request is no longer answered.
- **From a backup file** or **from the cloud backup**, with the backup key.
- **Continue without history.** New messages arrive as usual.

## Backups

- **Backup file (recommended).** `chat_backup.rs`: an authenticated envelope (`seal_bytes`) bound to
  the account, sealed with a 256-bit **backup key** created on the device, shown once (copy or
  download, confirm the last four characters) and kept only in the device's encrypted journal so
  later backups need no typing. It is never sent, logged or put in analytics or proof. The file is
  saved through the browser download or the system file exporter; "I saved it" records coverage.
- **Contents.** Messages only, at most 64 MB of plaintext: no device state (MLS groups, cursors, key
  packages, sessions), no edit history (edited text is projected, edit controls dropped), deletions
  for everyone and deletion floors kept, every attachment manifest removed wherever it sits
  (photos, files, sticker artwork, link preview images, group photos), and no disappearing or
  view-limited messages. Photo and file items stay as keyless descriptions (kind, size, name) so
  a restored file reattaches; without it the item shows as not on this device.
- **Where.** Settings → Backups holds the backup file, cloud backup, restore and the devices
  asking for history; Storage & data keeps auto-download and the media kept on the device.
- **Cloud backup (opt-in).** The same file, uploaded as 1 MiB chunks with SHA-256 digests
  (`/me/chat-blobs`), published as the account's current backup (`PUT /me/chat-backup`) only after
  every chunk arrived; the previous backup is retired afterwards, unfinished uploads after 24 hours,
  and the current one is never collected. Turning it off deletes it.
- **Photos and files (opt-in, cloud only).** "Include photos and files" under the cloud switch,
  off by default. Each full-size item is its own blob (purpose `backup-media`), sealed on the
  device with the STREAM construction under an HKDF subkey of the backup key
  (`chat-backup-media`) and a context naming the account and blob; which chat, message and item it
  belongs to is sealed inside, so the server sees sizes and digests only. Apple adds the files it
  keeps, newest first, up to 100 MiB each, until the cap (`chat_backup_media_put`, then
  `chat_backup_upload {with_media}`); only kept, untimed, not view-limited messages qualify. A
  browser keeps photo previews only and adds none: its backups keep the current set. The current
  backup lists its media (`chat_backups.media_blob_ids`, `0071`); media a new backup no longer uses is
  retired after the new pointer is published and the worker never collects listed media. After a
  cloud restore Apple fetches `GET /me/chat-backup/media` and stores each item opened with the
  same key (`chat_backup_media_get`), only for a message that came back. The backup file stays
  messages-only.
- **Caps (owner proposal).** 100 MB of stored ciphertext for messages; 1 GB for messages and
  media together (`limits.history`), checked on every media upload (everything not yet
  collected counts) and at publish. Over the cap the upload stops with "Your history is larger
  than the 100 MB cloud limit. Save a backup file instead."; media stops adding at the cap. Cost
  illustration in the handover.
- **Restore.** File or cloud, with the backup key; a wrong key or another account's file changes
  nothing. The account's current deletions and clears (`GET /me/history-floors`) are applied
  before merging: a cloud restore and a transfer import fail without them; a file restored offline
  merges and keeps the floors pending (`history_floors_pending`), applied at the next chat sync.
  A message deleted for everyone after the backup stays hidden wherever its deletion control
  arrived; a device that never received that control (added after it expired) can show it again
  from an older backup. Closing that needs per-message deletion floors (follow-up).
- **Gentle copy.** "If every device and backup is gone, earlier messages can’t be recovered. New
  messages still arrive."

## Storage

- **Native apps** keep message history in the journal independent of any media quota. Cached media
  has a user-adjustable cap starting at 10 GB (bounded by free space); newest media stays, oldest
  cached media is evicted first.
- **Browsers** request persistent storage (Settings → "Keep history in this browser") and keep
  messages and photo previews (thumb and feed sizes). Full-size photos, videos, voice messages and
  files open transiently: a browser can be cleared, so it never holds the only copy. Settings says
  so and recommends the app or a backup.


For long conversations, journal v3 seals event pages of up to 40 records. The authenticated
directory maps message IDs and sequences to their positions and indexes controls and call
and summary companions. The browser stores each ciphertext slot in IndexedDB. Apple stores
it as a SQLite row under its integer primary key. Both publish the directory and all slots
atomically. Existing v1 and v2 journals open normally and move to v3 on a successful write
when a conversation exceeds 80 events. App versions lacking v3 support cannot reopen a v3 journal.

Chat readers open the directory independently of the network worker, request ciphertext slots
as needed and retain up to four decoded event pages. Full device restore, backup and sync use
the writer. The browser also caches eligible display pages under the device key and invalidates
them on journal revision or account changes.
