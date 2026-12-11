# Device-owned chat history

Marco's 11 December 2026 decision supersedes the recent-server-history model in
[architecture.md](../specs/architecture.md#question-6-discussion-cross-device-history-and-storage).
This handover records source findings, implementation in progress, and the remaining work.

## Current behavior

- `chat_send` stores both the MLS packet and the encrypted archive copy in PostgreSQL
  `chat_messages`. The usual 30-day window begins when the server accepts the packet.
  Disappearing application messages have a shorter window. Active legal holds are an
  exception to worker deletion under [data requests](../legal/data-requests.md).
- `GET /chats/{id}/messages` and `GET /chats/{id}/archive-grants` let authorized accounts
  recover retained history. A fresh device can recover recent messages with account keys alone.
  Sealed read/delivery receipts do not trigger deletion. Source review has no production row counts.
- `export_history`/`import_history` can move a chat using an owner-scoped encrypted temporary
  attachment relay. Export calls `history()`, which fetches retained rows from the server.
  It is a CLI/core primitive and does not provide an existing-device approval and transfer flow
  addressed to a new device. It does not include full attachments from native storage.
- The web worker's Rust journal is committed to IndexedDB only after the WASM call returns.
  Rust's internal `persist()` queues the journal on web. A relay ack sent by Rust before returning
  would precede the durable browser commit. Native has a synchronous journal. Browser storage
  persistence is best effort. WebKit documents the seven-day limit as Safari use without user
  interaction on that site, with an exception for first-party pages of Home Screen web apps.
  [WebKit storage policy](https://webkit.org/tracking-prevention/)

## Changes in this worktree

- `49093d32` migration 0065: a short-lived send log for idempotency and daily quotas (no packet or
  key material), filled by a trigger so old binaries are covered during a rolling upgrade.
- `b4a4bb43` draft backup module, reviewed and finished later (see below).
- Relay, backups, transfers and the web flow (`fad4cf01` and the commits after it), described
  in [chat-history.md](../specs/chat-history.md):
  - migration 0066: per-device delivery snapshots, acknowledgements bound to the session's pinned
    MLS device, the send log as the source of chat visibility, clear cutoffs and reply reminders;
    chunked digest-checked blobs, the cloud-backup pointer and coverage, history transfers.
  - Phase 1 is live by default (snapshots and acks only). Phase 2 early deletion is behind
    `SOCIALHUB_CHAT_RELAY_EARLY_DELETE` and needs Marco's go after reviewing coverage.
  - Core: `sync_chat` notes stored packets; platforms acknowledge only after their own journal
    commit (web worker `afterCommit`, Apple `LiveSession.call`, CLI synchronous journal).
  - Backup review: no device state; edit history projected away; deletion floors kept and the
    account's current deletions/clears applied before any merge (`GET /me/history-floors`); every
    attachment manifest scrubbed (stickers, link previews, group photos included); disappearing
    and view-limited messages excluded; account-bound envelope.
  - New devices no longer receive history from the old unapproved `history_requests` path.
  - Web: Settings → Backups (own group on web and Apple), the new-device setup and banner; browsers keep
    messages and photo previews only, full files open transiently.
  - Export, account deletion (backup objects) and the data inventory cover the new tables.
  - Codex review (11 Dec 2026), fixed: backups no longer count as coverage for early deletion
    (a backup's time doesn't prove which messages it holds); phase 2 reads are device-scoped;
    floors a restore couldn't fetch offline stay pending until the next sync; the new-device poll
    no longer restarts on every re-render.

## Open follow-ups

- Exact per-message backup coverage (the message ids of the confirmed local and current cloud
  snapshot), so a user-owned backup can stand in for a native copy again.
- Optional media in cloud backups (the 1 GB cap is configured; backups are messages-only).
- Per-message deletion floors, so an older backup can't show a message deleted for everyone on a
  device that never received the deletion.
- Turning on phase 2 in production after reviewing phase-1 coverage (Marco).

## Relay and migration

1. Bind fetch and ack to the authenticated device session and its pinned MLS device identity.
   Snapshot eligible devices when accepting each packet. Include the sender's other devices,
   filter by membership and blocks, and address MLS welcomes to their specific device. Keep
   outstanding work separated by device even if identical encrypted packet bytes share a row.
2. Ack specific durable deliveries. The web worker must win its fenced IndexedDB transaction
   before acking. On native, ack after the journal write succeeds. A failed ack may be retried
   without replaying MLS state. Decrypt/enrollment errors, skipped packets, and a cursor advance
   alone do not prove history was stored. Product read/delivery receipts are a separate feature.
3. Persist enough ciphertext-free metadata for chat visibility after delete, clear cutoff,
   reminders and retries. The first commit solves only send retries and daily quotas. Test
   control packets, lost responses, duplicates, concurrent devices, guest/old clients, and an
   offline device missing MLS state after expiry. Preserve the existing legal-hold policy pending
   a production decision on held ciphertext and keep held material out of delivery reads.
4. Introduce a non-destructive migration phase. Collect **durable** per-device coverage while
   legacy reads work. Existing sealed receipts and current device inventory alone do not
   prove coverage. Require confirmation across devices eligible for the retained rows before
   early deletion, including a durable native copy or explicit user-owned backup so web eviction
   cannot be the sole recovery path. Ordinary expiry for new relay packets stays at 30 days
   or earlier for disappearing messages. Include storage versions and disaster-recovery snapshots
   in production retention review. No production changes were made by the source audit.

## Transfer, storage and backup

- New-device setup offers transfer from a specifically approved signed-in device, restore
  from an encrypted local file or latest cloud backup, and continue without history. Scope the
  transfer to the destination device's authenticated ephemeral key and explicit approval. Use
  the source's local journal, authenticated resumable chunks, digest verification, and bounded
  temporary ciphertext with cleanup after durable import. File data comes from native storage.
  Keep live group enrollment and history import independent. Watch reads from the phone.
- Native keeps message history independently of the media quota. Start the user-adjustable
  media cap at 10 GB, bounded by available capacity. Keep newest media first and evict oldest
  cached media. The browser requests persistent storage, holds messages and thumbnails, and
  opens full attachments transiently. Reconcile this with the existing media store and
  auto-download rules. Use the existing Storage & data settings surfaces as the entry point.
- Local backup is recommended. Save the encrypted file through Files/download and prompt the
  user to save the recovery key separately. Cloud backup is opt-in. Use an account-scoped
  current backup pointer and a quota-enforced upload. Publish a new pointer only after the
  complete ciphertext is durable, then retire the previous object. Collect abandoned uploads
  without deleting the current backup. Keep the recovery key out of requests, logs, storage,
  analytics and proof. Bring current deletion information into restore before merging.
  Keep account-protection copy gentle about loss if every device and backup is gone.
- Suggested cloud cap **100 MB for messages**, **1 GB total with media enabled**, both measured
  on the actual stored ciphertext, with explicit feedback when the cap is exceeded. These are
  proposals, separate from the 10 GB native cache and the current prototype's envelope limit.
  At an illustrative €7/TB-month before VAT, 10,000 accounts at the messages cap use 1 TB
  (about €7/month) and 10,000 accounts at the media cap use 10 TB (about €70/month). If 10%
  of 10,000 accounts opt in at 50 MB each, the incremental bytes are 50 GB (about €0.35/month
  at that marginal rate), plus the provider's minimum if a new account is needed. Hetzner's
  S3-compatible base includes 1 TB storage and 1 TB monthly egress. Restore egress and
  temporary upload overlap are separate from steady-state storage.
  [Hetzner billing model](https://www.hetzner.com/storage/object-storage/overview/)

## Verification and release

- Run server coverage for device ack deletion, expiry and legacy migration. Run a new-device
  transfer with the source offline first, then online, and a backup/restore round trip across
  devices with an incorrect key and no source device. Use E2B for Linux/web tests.
- Implement and verify the web flow first. Then implement the same flows for iPhone, iPad and
  Mac, compile the Foundation-only kit, and use the repo's simulator and proof rules.
  Register the finished Apple commit in the shared TestFlight batch.
