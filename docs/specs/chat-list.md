# Chat list: instant from an encrypted cache, one-request sync

Owner request, 6 Dec 2026: Chats showed an empty state ("no chats") for a few seconds before the
chats appeared, on Apple and on the web. The list must be there every time the tab opens, without
weakening security or privacy.

## Why it was slow (measured)

- The app's first poll ran connections, close friends, contacts, contact invites and message
  requests **before** the chat list (about 8 requests ahead of it, one after another: the core
  handles one call at a time).
- The list was `GET /chats` and then `GET /chats/{id}` **per chat** (N+1 requests), followed by
  each group's photo download, again on every launch.
- Nothing was kept between launches, and the empty state showed as soon as the list was empty,
  before any sync had confirmed it. Previews ("Say hello") showed until each chat had been read.

Numbers: `crates/socialhub-server/tests/bench.rs` `chat_list` (`scripts/e2b.sh bench chat_list
<rtt-ms>`): real server, Postgres, the client core over HTTP with a simulated round trip; the
results are in "Measurements" below.

## What changed

1. **One request for the list** — `GET /chats?details=true` returns each chat with its members and
   admins inline; the core's `chat_overview` op turns that into the same per-chat view
   `group_info` gives (group records are cached by digest in the journal, so a known group costs
   nothing more). A server without the parameter still works: rows without `members` fall back
   to `group_info` per chat. Plain `/chats` is unchanged.
2. **Chats first** — after sign-in and in the first poll the chat list is synced before
   connections and contacts (web `signedIn`, Apple `LiveSession.adopt`/`poll`, Watch `refresh`).
3. **Visible first** — group photos and the last-message previews of stale chats load after the
   list is shown, in list order (at most 12 previews per pass); a row whose last message is
   still loading shows a placeholder line instead of "Say hello".
4. **Never "no chats" before a sync** — until the first sync of this launch confirmed the list,
   an empty list shows skeleton rows (web `ChatListSkeleton`, Apple `ChatListSkeleton`,
   `chats-loading`; Watch "Loading chats…"). A sync that finds no chats shows the empty state.
5. **Instant from an encrypted cache** — after each confirmed change (debounced ~1 s) the list is
   sealed on the device; the next launch draws it before the core (or WASM) has even opened, then
   syncs and updates rows in place.

## The cache

Content (only what this device already decrypted and showed; nothing new goes to the server):
per chat id, title, members, group name, admins and photo thumbnail (with its record version),
the last message (preview line), the row's local state (unread, pinned, archived, muted until,
reminder, waiting since), encryption label and order; per direct chat partner the shown name and
a small picture (web: 160 px JPEG). Group join requests and invite links are not kept.

| | Web | iPhone, iPad, Mac | Watch |
|---|---|---|---|
| Where | IndexedDB `socialhub-chat-list-v1` (`lists/current`) | `Application Support/SocialHub/chat-list.sealed` | the same file in the Watch app's container |
| Sealing | AES-GCM-256 (WebCrypto) | AES-GCM-256 (CryptoKit), AAD `socialhub-chat-list:1` | as iPhone |
| Key | random, generated as a **non-extractable** `CryptoKey`, stored only as that object (`keys/list`), never exported | random, Keychain `dev.socialhub.chatlist`, `AfterFirstUnlockThisDeviceOnly` (no backups, no iCloud Keychain) | as iPhone |
| File protection | browser profile | `completeFileProtectionUntilFirstUserAuthentication`, excluded from backup | as iPhone |
| Account binding | account id inside the sealed record; another account (or none) opening drops it at once | the same | the same |
| Cleared | sign-out, account deletion, "Remove this device's data", another account | the same (`wipeDevice`) | sign-out, account deleted |

A record that fails to open (tampered, key gone after a restore) is deleted, never shown. Only a
list confirmed by the server is saved (never the cached one again, never another tab's: web saves
only from the tab holding the device lock). A cached preview never counts as a new message.

Security comparison: the web key is as strong as the existing device journal's wrapped master key
(same browser profile, non-extractable WebCrypto key), so the at-rest protection of chat names and
previews is unchanged compared with the journal that already holds the full history. On Apple the
journal is sealed by the core with the master key in the Keychain; the cache uses its own Keychain
key with the same accessibility class. The cache is page/app-side on purpose so the list can draw
before the core has started; it uses only platform cryptography (WebCrypto, CryptoKit).

There are no hidden or locked chats in SocialHub today; when they come, they must be left out of
the snapshot (web `snapshotChatList`, Apple `chatListSnapshot`).

## Timing marks

- Web: `performance.mark("socialhub:chat-list:cache")` when cached rows are drawn,
  `socialhub:chat-list:sync` after the first sync; both logged once (`[socialhub-chat-list] from cache` / `first sync`, with `ms` since navigation),
  and `chatListStatus.cacheMs` / `syncMs`.
- Apple: os log subsystem `dev.socialhub.app`, category `chat-list` ("chat list from cache: N
  chats in X ms", "chat list first sync: …").

## Measurements

`scripts/e2b.sh bench chat_list 60` (E2B, `ac9c19fe`): 40 chats (30 direct, 10 groups, 5 with a
photo), 60 ms round trip per request like a phone on a mobile network.

| Step | Before | After |
|---|---|---|
| Work queued ahead of the list (connections, contacts, requests) | 691 ms, 11 requests | 0 (the list goes first) |
| The list, group records known | 2564 ms, 41 requests | **81 ms, 1 request** |
| The list, group records not known (new device) | 3172 ms, 51 requests | 710 ms, 11 requests |
| Group photo thumbnails | 936 ms, 15 requests, every launch, before the rows | after the rows, only when changed |

So the first sync on a warm device went from about 4.2 s (poll + list + photos) until the rows to
about 0.1 s, and on a new device from about 4.8 s to about 0.7 s. With the cache the rows draw
before any request: web marks `socialhub:chat-list:cache`, measured in
`frontend/tests/real/chat-list-cache.spec.ts` while the sync is held back.

## Order

Owner report, 12 Dec 2026: chats from the past week looked out of order and the newest was
sometimes last. Cause: the list only moved pinned chats up and otherwise kept the order the
server listed them in (no `ORDER BY`), and new live chats were appended.

- One rule on web (`chatListOrder`, `chatActivity`, `isEarlierChat` in
  `frontend/src/lib/chat-actions.ts`) and Apple (`ChatActions.listOrder`, `ChatActions.activity`,
  `ChatList.isEarlier`): pinned chats first, then the newest activity first; equal times keep
  their order; a chat started on this device with no messages yet stays at the top of its group.
- Activity is the newest of the last loaded message's server time (`created_at`, sent or
  received; a message still uploading counts from when it was sent) and the server's
  `last_activity_at`. Times are compared as instants, never by the local day or clock label.
- `GET /chats` returns `last_activity_at` per chat and lists chats newest first: the newest
  delivered application message the account can see (expired messages, messages addressed to
  another member and messages before the account deleted the chat don't count; scheduled
  messages count once delivered), else when the account joined the chat. Content stays
  encrypted, so reactions, edits and deletions for everyone, which are messages too, also count
  as activity. Both apps cache the value with the list.
- "Recent chats from the past week" / "Earlier": the last activity is more than seven days ago.
  Demo fixtures without timestamps keep their day-label rule ("Monday").
- Tests: `frontend/tests/unit/chat-actions.spec.ts`, `ChatActionsTests.testListOrderIsNewestActivityFirstPinnedOnTop`
  (same cases), `crates/socialhub-server/tests/group_chats.rs`
  `the_chat_list_is_ordered_by_the_last_message_sent_or_received`.

## Tests

- Server: `crates/socialhub-server/tests/group_chats.rs`
  `chat_overview_lists_every_chat_with_its_details` (one request, rows equal `group_info`, plain
  `/chats` has no members).
- Web real backend: `frontend/tests/real/chat-list-cache.spec.ts` (sealed at rest with a
  non-extractable key and no readable names; rows shown while the sync is held; skeleton and no
  empty state without a cache; sign-out removes it).
- Apple kit: `ChatListCacheTests` (one request, fallback, loading states, previews, snapshot
  round trip, other account, nothing saved before a sync). Apple UI:
  `LiveGuestUITests.testChatsNeverClaimEmptyBeforeTheFirstSync`. Written, not run (owner rule).
