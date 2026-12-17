# Delivered and Read: end-to-end encrypted receipts

Owner decision, 6 Dec 2026. Under the sender's newest message: Sending… → Sent → Delivered → Read
(groups: "Read by 2 of 4", then "Read"). Builds on docs/specs/chat-sending.md.

## Rules

- **Delivered** is always on: a device that fetched the message says so.
- **Read** in a one-to-one chat is **reciprocal**: it shows only while both people have read
  receipts on for that chat. If either turns them off, neither sees the other's, and the chat info
  says so ("Mika has read receipts off, so neither of you sees them").
- **Groups**: one setting, on or off for everyone, in the group's signed record; only admins change
  it. A new group starts with its creator's default.
- **Default: off** (docs/reports/read-receipts-default.md). Settings → Privacy and security →
  Read receipts sets the default for one-to-one chats; each chat's info has Default / On / Off.
- Read means the chat was open and on screen (web: the tab visible; Apple: the app active).

## How it works

Each device keeps **one record per chat** on the server, overwritten in place (migration 0051,
`chat_receipts`; `PUT /chats/{id}/receipt`; returned with `GET /chats/{id}/messages` for current
members). The record body:

```json
{"v":1,"conversation_id":"…","account_id":"…","device_id":"…","delivered":42,"read":40,
 "read_receipts":true,"at":1765030000000}
```

- `delivered`: how far this device has the chat (its sync position); `read`: how far it was shown,
  **only while read receipts are on for everyone in the chat** (otherwise `null`: nothing is sent).
- `read_receipts` (one-to-one only): this account's choice for the chat, so the other side knows
  whether both are on. A device publishes `read` only when its own choice and the other person's
  latest record both say on.
- `active`, `last_seen` (one-to-one only): rough last seen for people met in person, a fixed-length
  local day and switch ([last-seen.md](last-seen.md)).
- The body is **signed with the account's key** (other members verify it against the pinned
  identity) and **sealed with the chat's epoch key** (AES-GCM, purpose `chat-receipt`), the same
  key family as the group record. The server can't read positions or choices.
- What the server sees: that a device of an account updated its record for a chat, and when — the
  same kind of metadata a sent message gives it. Receipts are **not chat messages**: they never
  count as a reply ("waiting for your reply" stays), as unread, or as a notification.
- Settings: the default (`read_receipts`) and the per-chat choices (`read_receipts_chats`) live in
  the account's end-to-end encrypted `preferences` record, synced across its devices; guests keep
  them on the device.
- Records are written only when something changed (the core compares with the last one sent);
  archive keys are cached per epoch.

## Code

- Server: `crates/socialhub-server/src/chat.rs` (`receipt_write`, receipts in `chat_messages`),
  `migrations/0054_chat_receipts.sql`.
- Core: `crates/socialhub-client-core/src/receipts.rs`; group flag in `groups.rs` (`group_record`,
  `group_set_read_receipts`); ops `chat_receipts`, `chat_mark_read`, `read_receipts_set`,
  `read_receipts_settings` (`socialhub-web-core`).
- Web: `lib/chat-receipts.ts`, `MessageStatus`, `ChatInfo` (`ReadReceipts`),
  `ReadReceiptSettings`, `backend/real.ts` (`readReceipts`, `markRead`, `setReadReceipts`).
- Apple: kit `ChatReceipts.swift` (`ChatReceiptsLogic`, `LiveSession.refreshReceipts`,
  `setReadReceipts`); app `ChatScreen` `MessageStatusLine`, `ChatInfoView`
  `ChatReadReceiptsSection`, `Privacy/ReadReceiptSettingsView.swift`; Watch label.
- Not cached: the encrypted chat list cache never stores receipts.

## Tests

- Server and core: `group_chats.rs` `receipts_are_sealed_delivered_always_and_read_only_when_both_have_them_on`
  (sealed on the server, Delivered always, off by default, reciprocal, either side off stops both,
  a receipt is no reply) and `group_read_receipts_are_on_or_off_for_everyone` (admins only, rename
  keeps it, off again).
- Web real backend: `frontend/tests/real/chat-receipts.spec.ts`.
- Apple kit: `ChatReceiptsTests` (labels, group counts, notes, fetch, read only while open and
  active, settings, mirror). Written, not run (owner rule).

## Read on one device, read everywhere (16 Dec 2026)

Each device's receipt record carries `own_read`: how far it read, sealed with the account key, with
receipts on or off. Other members and the server cannot read it. The chat list reports
`own_receipt_at` (when one of your devices last wrote); a device that sees it change syncs that chat,
takes the highest position, caps the unread count and clears the chat's notifications. Test:
`crates/socialhub-server/tests/chat_sync.rs`, which also holds the multi-device history test.
