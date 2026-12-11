# Scheduled messages and posts

Status on 11 December 2026: implementation is waiting on the delivery policy for changed chat epochs.

## Decision needed

Should 1:1 and group schedules both wait for a sender device to refresh the ciphertext when their
encryption epoch changes? Recommended: release unchanged-epoch messages on time with the sender
offline. For a changed epoch, try a silent wake on native Apple. On web, retry when the sender's
browser next syncs. Record a sender-only “Sent late” note when a deferred message is delivered.

- Both chat kinds use MLS and the same current-epoch check in
  [chat.rs](../../crates/socialhub-server/src/chat.rs). Device enrollment or a reset can change the
  epoch in a 1:1 chat. The client already refreshes stale manual sends in
  [lib.rs](../../crates/socialhub-client-core/src/lib.rs). Releasing old ciphertext after a device
  revocation could keep the message decryptable to that device. Keep the epoch and membership
  checks inside the release transaction.
- Safari requires Web Push events to show a visible notification. Apple native background pushes
  can wake the app silently and are best effort. Preserve a durable retry for a missed wake.
  [WebKit](https://webkit.org/blog/12945/meet-web-push/),
  [Apple](https://developer.apple.com/documentation/usernotifications/pushing-background-updates-to-your-app).
- Creating the queued MLS packet consumes a sending generation. The client must durably spend it
  before upload, including on failure or cancellation. Verify a scheduled packet released after
  intervening traffic and across device reconnects. A later delivery must enter the normal relay
  at its actual release sequence and timestamp so disappearing timers and device acknowledgements
  work with the existing protocol.

## Post and Buffer integration

- Private posts need a fixed upper bound on recipients chosen at scheduling time. Shared audience
  epoch grants can be extended to later connections, so an epoch reference alone is insufficient.
  Preserve existing removal and block rules at delivery and reads. Review the author and recipient
  key paths and all post visibility queries, including any direct media access.
- Public posts and media must stay hidden while the safety checks run and until the due time.
  Treat pending checks and provider outages as incomplete. Only submit to Buffer after all
  required moderation checks and any paid-partnership confirmation pass.
- The multi-account Buffer changes are in commits `b7f905e4` and `1bef3387` on
  `feat/spotlight-buffer-beta`, outside the inspected main revision. Build scheduling on that
  account and channel model. Buffer supports `customScheduled` with `dueAt`. Use the selected
  account's transient key for each request. Retain the returned job ID and state for edit,
  reschedule and cancel, and handle per-channel failures and ambiguous responses.
  [Buffer scheduling API](https://developers.buffer.com/examples/create-scheduled-post.html).

## Verification still due

Implement and commit web first, then Apple parity. Verify release with intervening same-epoch
traffic, epoch changes in both chat types, a missed wake and reconnect, expiry from delivery,
creation and release limits, frozen private audiences, public safety-check gates, and multiple
Buffer accounts with no server-side key persistence. Run Linux and web tests in E2B. Use the
Apple simulator workflow and register the finished revision for the shared TestFlight batch.
