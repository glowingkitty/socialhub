# Disappearing messages (whole chats)

Owner decision (Marco, 6 December 2026), like Signal and WhatsApp: a timer per chat, in one-to-one
and group chats, on web and Apple alike. The existing per-media view-once and timed media
(docs/specs/chat-media.md) stay as they are and work alongside it.

## What people see

- **Chat info ("…")**: under Clear chat and next to Block, a row **Disappearing messages** with
  the current value ("Off", "1 hour", …). It opens a picker with: **Off** (default, never expire),
  **30 seconds**, **5 minutes**, **1 hour**, **8 hours**, **1 day**, **1 week**, **4 weeks**, the
  current one checked, and the note "New messages in this chat disappear for everyone this long
  after they’re sent. Messages sent before a change keep their timer."
- **Top of the chat history** (shown when the chat starts or when scrolled all the way up): a
  small centred line with the current setting and a tap to change it:
  - "Disappearing messages are off. Tap to change."
  - "Messages disappear 1 hour after they’re sent. Tap to change."
  The tap opens the same picker.
- **Groups**: admins can change it (groups always have admins: the creator stays one). For other
  members the row and the top line are read-only, with "Only admins can change this."
  One-to-one: both people can change it.
- **Every change** adds a system line for everyone:
  "Marco set disappearing messages to 1 hour", "You set disappearing messages to 30 seconds",
  "Marco turned off disappearing messages".
- It can be changed at any time, back and forth. A timed message shows a small timer glyph next
  to its time ("Disappears in 59 min" as its accessible label / tooltip).
- When a message's time is up it vanishes from the chat on every device, with no tombstone (as
  in Signal). The chat list preview falls back to the newest remaining message.

## Rules

- The timer counts from when a message is **sent** (its server time), the same on every device,
  so all devices and the server agree without read receipts.
- It applies to messages sent **after** the change. Messages sent earlier keep the timer they
  were sent with (or none).
- Timed: texts, stickers, photos/videos, files, voice messages, link previews, call history
  lines and transcripts. Not timed: the system lines (timer changes, group events), and actions
  on other messages (reactions, pins, deletes). An **edit** carries the remaining time of the
  message it edits, so the new text never outlives the message.
- View-once and per-media timers keep their own rules; whichever ends first removes the media.

## Protocol (shared Rust core)

- A change is an ordinary end-to-end encrypted MLS application message with the body
  `{"text":"","system":{"type":"timer","seconds":N}}` (`N` = 0 for Off, or one of 30, 300, 3600,
  28800, 86400, 604800, 2419200). The server never sees the setting itself.
- Authority comes from the signed packet: receiving devices ignore a timer change in a group
  whose sender is not an admin at that time (`admins` from `GET /chats/{id}`), as they do for
  other admin-only events. In one-to-one chats both members' changes count.
- The current setting of a chat is that of the newest accepted timer change; with none, Off.
  Every timed message also carries its timer in its encrypted body (`"expires_in": N`), so a
  device that joins after the change line itself has expired still learns the setting from the
  newest message.
- Sending: the core adds `"expires_in": N` to the body of every timed message while the chat's
  setting is on, and the matching hint `expires_in` (seconds) next to the packet in
  `POST /chats/{id}/messages`. The server then stores the row with
  `expires_at = created_at + min(N, 30 days)` instead of the 30-day default; the worker's
  existing `DELETE FROM chat_messages WHERE expires_at <= now()` removes the server copy, and
  `GET …/messages` already leaves expired rows out. Attachments of a timed message are uploaded
  with the same hint (`POST /attachments` and `POST /media` `expires_in`), so their encrypted
  chunks expire with it: `created_at + min(N + 1 hour, 7 days)`. The hour of grace covers the
  upload, which happens before the message is sent and its timer starts. A hint outside
  1..=2592000 seconds, or on a message that is not an application message or an object that is
  not chat media, is refused with `400 invalid_expiry`.
- The hint is outside the encryption: the server learns how long a message is kept (as it
  learns any retention), never the content or the setting record. A client that leaves the
  hint out only keeps its own message longer on the server; every other device still deletes
  it on time from the encrypted `expires_in`.
- Projection: the core's chat history gives each timed message `"expires_at"` (RFC 3339) and
  leaves out messages whose time is up; on sync it also prunes them from the device's stored
  history. Controls aimed at a vanished message are ignored.
- Core ops (web WASM and Apple UniFFI, the same JSON dispatcher):
  - `chat_disappearing` `{chat}` → `{"seconds": N, "can_change": bool}`
  - `set_chat_disappearing` `{chat, seconds}` → sends the change and returns
    `{"seconds": N, "can_change": true, "changed": bool, "message"?: {id, sequence, created_at}}`;
    setting the current value sends nothing (`changed: false`). Refuses an unknown value with
    `invalid_disappearing_timer`, a non-admin in a group with `403: admin_required`.
  - `chat_messages` items carry `expires_at` (RFC 3339) on timed messages and leave out expired
    ones; a timer change comes back as `system: {"type":"timer","seconds":N}`.
  - Group authority uses the chat's current `admins` and owner (as last seen in
    `GET /chats/{id}`, remembered per chat on the device), not the admins at the time of the
    change; a group whose roles the device has not seen yet counts every change until it has.

## Clients

- Web: `lib/disappearing.ts` (options, labels, `timerText`), the picker
  `components/DisappearingPicker.tsx`, the row in `components/ChatInfo.tsx`, the top line and
  expiry filtering/timer in `pages/ChatsPage.tsx`; the demo keeps the setting in the chat
  fixture (`Chat.disappearing`), signed-in chats use the core ops above.
- Apple: kit `DisappearingTimer` (options, labels, text), `DisappearingPickerView`, the row in
  `ChatInfoView`, the top line and expiry in `ChatScreen`.

## Tests

- Server: `crates/socialhub-server/tests/disappearing.rs` (hint sets `expires_at`, rejected
  values, expired rows not listed and deleted by the worker, attachments expire with it).
- Core: unit tests for the projection (expired left out, `expires_at`, edit inherits, non-admin
  group change ignored, setting from the newest message).
- Web: `tests/flows/disappearing.spec.ts` (demo), `tests/real/disappearing.spec.ts` (two
  accounts: set, system line on both, message vanishes on both, server copy gone).
- Apple: kit tests for `DisappearingTimer`; XCUITests in apple/README.md "Written but unrun".
