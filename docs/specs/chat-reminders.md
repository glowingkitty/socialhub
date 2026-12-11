# Chat reminders

Owner request (Marco, voice call, 28 Nov 2026). Two kinds of reminders, on the web app and the
Apple app alike:

- **Manual reminders** (swipe right → Remind, the ⋯ menu, or the chip on the row): In 1 hour,
  This evening (18:00), Tomorrow morning (09:00), Next week (Monday 09:00) or a custom time.
  A chip on the row shows it and edits or cancels it.
- **Reply reminders**: a chat where someone else wrote last is *waiting for your reply*. If it has
  no manual reminder, you are reminded once per wait after a delay you choose in settings
  (Off, 1 hour, 1 day, **2 days (default)**, 3 days, 1 week). Waiting chats get a slim bar and a
  reply arrow in the chat list (different from the unread badge) and the chat filter has an
  **Unanswered** option.

Wording names the chat or the person, never the message: "Chat with Christopher is waiting for
your reply", "Christopher and Anthony are waiting for your reply", "Reminder: Lena" / "Time to
follow up."; without local data "A chat is waiting for your reply" / "You asked to be reminded
about a chat.".

## What the server learns (and what it doesn't)

The server never sees message content, names or notification text. It uses:

| Data | Why | Where |
|---|---|---|
| Who sent a chat message, in which chat, when (already stored to deliver chats) | "Waiting since" per chat and account | `chat_messages` (existing) |
| Reply reminder delay (no row = 2 days, `NULL` = off) | Know when to wake a browser | `reply_reminder_settings` |
| Per chat: reminded up to message *n*; paused up to message *n* | Remind once per wait; no reply reminder while a manual one is set | `reply_reminder_state` |
| Manual reminder: a **random id** and a **due time** | Wake a closed browser at the right time | `reminder_wakes` |
| Browser push subscriptions: push service URL and the browser's public encryption keys | Deliver a Web Push | `push_subscriptions` |

Which chat a manual reminder belongs to and when it is due *for which chat* live only in the
account's end-to-end encrypted `chat_reminders` record (padded to 4 KB buckets, so its size does
not reveal the count). Setting a manual reminder tells the server only that reply reminders are
paused for that chat. Read state is not used (it is not on the server); only replies count.

A push carries `{"v":1,"reply":[chat ids],"remind":[reminder ids]}`, encrypted for the browser
(RFC 8291 `aes128gcm`) and signed with the server's VAPID key (RFC 8292). The browser's push
service (Google, Mozilla, Apple, Microsoft) sees only ciphertext, its size and time. Only known push
service hosts are accepted as endpoints. `crates/socialhub-server/tests/reminders.rs` decrypts every
push with the browser key and asserts it has exactly these keys and only random ids.

## Delivery

- **Server** (`crates/socialhub-server/src/reminders.rs`, `webpush.rs`): the worker (`maintain`)
  sends due manual wake-ups and reply reminders (waiting since + delay ≤ now, not yet reminded
  for this wait, not paused) to every browser of the account. `410/404` from the push service
  removes the subscription. `GET /chats` returns `waiting_since` per chat. VAPID key:
  `SOCIALHUB_VAPID_PRIVATE_KEY`, else generated once and kept in `push_server_key`.
- **Core** (`crates/socialhub-client-core/src/reminders.rs`, ops in `socialhub-web-core`):
  `chat_reminders`, `chat_reminder_set` (set/move/cancel or done, merged on revision conflicts),
  `reply_reminders(_set)`, `push_key`, `push_subscribe`, `push_unsubscribe`. Sending a message
  ends that chat's manual reminder on every device.
- **Web** (`frontend/src/lib/chat-reminders.ts`, `web-push.ts`, `static/reminder-sw.js`):
  - While open, a one-second check shows due reminders: a browser notification when permission
    was granted, else an in-app toast with "Open".
  - When closed, the service worker gets the push and words the notification from an
    **encrypted snapshot** in IndexedDB (chat names and reminder id → chat, AES-GCM with a
    non-extractable key), or generically. With a visible SocialHub page it hands the push to the
    page instead (one reminder, not two). Reminders it showed are not shown again on next open.
  - The live build can install as a home-screen web app. Its notification worker has no fetch
    handler or Cache Storage. Supporting browsers can also deliver Web Push to ordinary websites.
  - Permission is asked **only in context**: the first manual reminder, turning reply reminders
    on, or "Allow notifications" in settings. Never on page load.
  - **iOS/iPadOS Safari** only allows push for home-screen web apps. Ordinary Safari tabs show
    reminders while SocialHub is open. The Apple app also covers iPhone and iPad.
  - Only signed-up accounts subscribe and sync. Guests and the public demo keep reminders in this
    browser and get them while SocialHub is open.
- **Apple** (`apple/SocialHub/Sources/Features/Chats/ChatReminders.swift`): no push. Every device
  schedules **local notifications** (UNUserNotificationCenter time triggers) from the same data:
  manual reminders from the synced record, reply reminders from `waiting_since` + delay. On each
  sync it reschedules, so a reminder done, edited or cancelled on another device, a reply from
  any device, or a new manual reminder withdraws the pending notification. Lock-screen text names
  the chat only (it used to show the last message).

## Multi-device

Replying on any device ends the wait for the account (the server sees the account's message), so
no further push is sent, and the core removes the chat's manual reminder from the encrypted record.
Other web devices pick that up on their next sync (about every 20 s while open); Apple devices on
their next sync withdraw the local notification. An Apple device that stays closed until its
notification time can still show a reminder that was cancelled elsewhere (no silent push channel
to Apple devices yet).

## Deleting a chat

Deleting a chat (swipe or ••• → Delete, then confirm) removes it on every device of the account,
not just this one (Marco, 5 Dec 2026: deleted chats came back with "Chat with … is waiting for your
reply", because the list on each sync came from the server, which knew nothing of the deletion).

- The core calls `PUT /chats/{id}/deletion`; the server keeps `chat_deletions` (account,
  conversation, `through_sequence` = the chat's sequence at that moment, time). No content.
- `GET /chats` leaves the chat out until another member's message comes after `through_sequence`;
  then it lists it again with `deleted_through`.
- Reply reminders count only messages after `through_sequence` (`WAITING_SQL`), so no Web Push
  goes out and no device schedules a local notification for the deleted messages; a new message
  starts a new wait.
- The core removes the chat's manual reminder from the encrypted record (its wake-up id goes too)
  and drops its copies of the messages up to `through_sequence`; other devices do the same when the
  chat list shows `deleted_through`, and never store those messages again.
- Web: the chat leaves the list at once; a chat list fetched just before the deletion is ignored
  for that chat for 15 s. Apple: the same, and `ChatReminders.withdraw` removes pending and
  delivered notifications at once; other Apple devices withdraw theirs on their next sync.
- The other members keep the chat. Demo (fixture) chats are deleted on this device only.

## Tests

- Server: `crates/socialhub-server/tests/reminders.rs` (only waiting chats, delay, once per wait,
  off, pause by a manual reminder, reply from another device, encrypted sync between two devices,
  set/edit/delete, content-free payload decrypted with the browser key, endpoint checks, gone
  subscriptions, a deleted chat gone on both devices with no push until someone writes again);
  `webpush.rs` unit tests (RFC 8291 example, VAPID signature, push hosts).
- Web: `tests/unit/reply-reminders.spec.ts`, `tests/flows/reply-reminders.spec.ts` (highlight and
  filter, permission only in context, delay and off with a mocked clock, manual reminder wins,
  iPhone Safari fallback), `tests/flows/reminder-worker.spec.ts` (the service worker words a push
  from local data or generically; no double reminder while open), `tests/flows/chat-swipe.spec.ts`
  (manual reminders), `tests/real/reminders.spec.ts` (two devices of one account and a friend:
  set, edit, delete, reply cancels everywhere, delay setting, a deleted chat stays gone on both
  devices until the friend writes again).
- Apple: kit tests (`ReplyRemindersTests`), XCUITests (`ChatSwipeUITests`, `ChatRemindersUITests`).
