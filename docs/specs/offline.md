# Offline

Owner request, 8 Dec 2026. Web and Apple behave the same.

## Chat history

- Opening a chat first shows the history this device already decrypted: the core reads it from the
  encrypted device journal without the network (`chat_messages` with `local: true`). Then the usual
  server read follows (`sync_chat`, and once per launch the archive) and brings what is new.
- Offline the server read fails and the local history stays on screen: texts, voice messages with
  their transcripts, files, stickers, calls and deleted-message lines. Media already on this
  device comes from the media store (docs/specs/media-sync.md).
- Root cause of the bug (8 Dec 2026): `chat_messages` always began with a network sync, and the
  first open of a launch re-downloaded the archive. Offline the call failed, so after a restart a chat
  held only the chat list cache's one-message preview (docs/specs/chat-list.md); in the reported
  chats that preview was a deleted message. The decrypted history in the journal was never read.
- An offline request lookup no longer records "no message request" for a chat (only a lookup that
  reached the server may).

## Posts, Events and Spaces

- The 10 newest feed posts with their card-sized media (thumb, feed), the first 20 upcoming events
  and the first 50 spaces (saved first) are kept on the device once downloaded.
- One sealed record: AES-GCM under a key only this device holds (web: non-extractable WebCrypto
  key in IndexedDB `socialhub-feed-v1`; Apple: Keychain, this device only, file `feed.sealed`
  with Data Protection, excluded from backups). End-to-end encrypted posts stay encrypted at rest.
  At most 12 MB of media; more shows the placeholder offline.
- Shown before the network answers (and offline until it does); a fresh feed replaces it on
  screen. Each save replaces the whole record, so older items leave the device.
- Cleared on sign-out, account deletion, "Remove this device's data" and when another account opens.

## Offline banner

- Offline (web `navigator.onLine` and its events; Apple `NWPathMonitor`) a small line shows:
  - in a chat: "You're offline · showing messages as of 02:31" (the last server read of that chat,
    else the time the chat list was saved; another day: "as of 7 Dec, 02:31"; nothing known:
    "showing saved messages");
  - in Posts, Events and Spaces: "You're offline · this may be out of date".
- It goes when the network is back; then chats, the feed, events and spaces refresh by themselves.
- The wording lives in one place (web `lib/offline-copy.ts`, Apple kit `OfflineNotice`) for
  translation. Sending while offline keeps "Sending… / Not sent · Retry" (docs/specs/chat-sending.md).

## Tests

- Core: `socialhub-web-core` `offline_tests` (no network: the whole history, nothing recorded).
- Web: `tests/real/offline.spec.ts` (restart with the API cut off and the browser offline), unit
  `tests/unit/offline-copy.spec.ts`.
- Apple kit: `OfflineCacheTests` (written; Apple tests are not run on the Mac).
