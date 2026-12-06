# Chat sending: the message is in the chat the moment Send is tapped

Owner request, 6 Dec 2026 (iOS, TestFlight, real account): after sending, the message showed up
in the chat only after a long delay. It must appear at once, with its state as small text under
the bubble, and must never jump or show twice when the server confirms it. Web, iPhone, iPad, Mac
and Watch alike.

## Why it was slow

A text went through the whole send before any bubble existed: the core runs one call at a time,
so `chat_send` first waited for background reads in the queue (polls, previews), then synced the
chat's encrypted group, encrypted, posted, and only then the app read the whole history back
(`chat_messages`) and drew it. On a phone network that is several round trips before anything
showed. Media already had a local "sending" bubble; texts and stickers did not.

## How it works now

1. **Local bubble first.** On Send the app picks the message id (a lowercase UUID v4) and inserts
   the bubble at the end of the chat with "Sending…" before anything else runs. The composer is
   clear at once; a reply's quote goes with the message.
2. **Same id end to end.** `chat_send` takes `message_id`; the core (`Client::set_next_message_id`,
   `send_chat_body_with_retirement`) encrypts and posts the message under exactly that id. The
   server already treats the id as the idempotency key.
3. **The server's copy takes the bubble's place.** When the history is read back, a bubble whose
   id is in the server's list is replaced by the server's copy in the same position (web
   `readChat`, Apple `LiveSession.readChat`): the same React key / SwiftUI identity, so no jump,
   no second bubble, no new element.
4. **States under the bubble** (own messages, live chats):
   - `Sending…` while the core works on it;
   - `Sent` under the newest own message the server has;
   - `Not sent · Retry` with the reason when it failed. Retry sends the same message (same id)
     again. If the first try reached the server but its answer was lost, the core finishes the
     waiting outbox entry instead of posting a second message; the server answers a repeat of the
     same id as a duplicate. If a background retry (group upkeep on a poll) already delivered it,
     Retry finds it in the chat and just confirms it: never a second encryption under that id.
   Photos, videos, voice messages and files keep their own progress and retry in the grid.
5. **Order.** Messages sent quickly one after another stay in the order tapped; the core sends
   them in that order.
6. **A device still being added to the chat** (Apple): the text waits with "Sending…" and goes out
   by itself, with the same id, once the device was added (LiveEnrolment.swift).

After "Sent", end-to-end encrypted receipts turn it into "Delivered" and, while read receipts are
on for everyone in the chat, "Read": docs/specs/chat-receipts.md.

Nothing new leaves the device and nothing new is stored: the pending bubble lives in memory, and
the encrypted chat list cache never saves a message that is still on its way.

## Code

- Core: `crates/socialhub-client-core/src/lib.rs` (`set_next_message_id`, outbox retry before a new
  send), `crates/socialhub-web-core/src/lib.rs` (`chat_send` / `chat_send_media` `message_id`).
- Web: `frontend/src/lib/pages/ChatsPage.tsx` (`sendRemote`, `deliver`, `lastOwnSent`),
  `frontend/src/lib/components/MessageStatus.tsx`, `frontend/src/lib/backend/real.ts`
  (`send`/`sendSticker` `messageId`, `readChat` merge by id).
- Apple: kit `LiveSending.swift` (`begin`, `deliver`, `retrySend`), `LiveSession.send` /
  `sendSticker`, `LiveMirror` (`Message.upload`); app `ChatScreen.swift` `MessageStatusLine`,
  `AppModel+Chats.swift` `sendLive`/`retryLive`; Watch `WatchChatViews.swift` status line,
  `WatchModel.retrySend`.

## Measurements

Tap to bubble, measured in the page from the Send click to the bubble's text being in the chat
(`frontend/tests/real/chat-sending.spec.ts`, real server and WASM core in E2B; per-request delay
added with Playwright routing to stand in for a phone network; before: commit 8c7a2095, the old
send path with this test's timing; after: ef0da2d4):

| Added delay per request | Before | After |
|---|---|---|
| 0 ms | 241 ms | 14 ms |
| 150 ms | 1826 ms | 9 ms |

Apple uses the same order (bubble before the core call), so the bubble shows on the next frame;
os log is not used for it, and it was not measured in the simulator (no Apple runs from the dev
server).

## Tests

- Server and core: `crates/socialhub-server/tests/group_chats.rs`
  `a_sent_message_keeps_the_apps_id_and_a_retry_never_duplicates_it` (the chosen id is kept,
  invalid ids refused, a lost answer then a retry gives one message, the next send works).
- Web real backend: `frontend/tests/real/chat-sending.spec.ts` (timing; "Sending…" then "Sent" on
  the same element with one bubble; offline "Not sent · Retry", Retry sends once; the friend gets
  each message exactly once).
- Apple kit: `LiveSendingTests` (bubble before the core answers, same id, server copy replaces it;
  failure and retry; lost answer; quick sends in order; stickers; the mirror). Written, not run
  (owner rule).
