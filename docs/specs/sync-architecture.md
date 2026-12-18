# Sync and caching architecture

Status: written 18 Dec 2026 from the code at `origin/main` (39ad28ee0), after Marco's reports of
missing history on the Mac (two days of messages and a cancelled call missing, chat-start header
not showing). Part 1 describes what the code does today. Part 2 states the root causes. Part 3 is
the target pattern and what was built for it. Paths: `K` = `apple/SocialHubKit/Sources/SocialHubKit`,
`A` = `apple/SocialHub/Sources`, `CC` = `crates/socialhub-client-core/src`, `WC` =
`crates/socialhub-web-core/src/lib.rs` (the op dispatcher the Apple core also uses),
`RB` = `frontend/src/lib/backend/real.ts`, `CP` = `frontend/src/lib/pages/ChatsPage.tsx`.

## 1. How it works today

### Server (the relay and its sequence)

- Every accepted packet of a chat (application message, MLS commit, welcome, reset, group info)
  takes the next number of `conversations.sequence` and is stored in `chat_messages(sequence, …)`
  (`crates/socialhub-server/src/chat.rs` `store_chat_packet`). So a **monotonic per-chat sequence
  already exists**; it counts all packet kinds, not only visible messages. Sends carry
  `expected_sequence`; a stale one gets 409 `stale_chat_sequence`.
- `GET /chats/{id}/messages?after=S&limit=N` (default 100, max 200) returns rows with
  `sequence > S`, oldest first, `expires_at > now()`, plus `next_cursor` (the last *queried* row,
  before filtering) and `has_more`. Rows are silently left out for this caller when: a welcome
  is for another account or device; an application message has a `destination_id` for someone else
  (blocked sender); early-delete mode lists it for other devices only; the account has no archive
  grant for the packet's epoch. The cursor still passes them.
- Retention: 30 days (shorter for disappearing messages). History is **device-owned**
  ([chat-history.md](chat-history.md)): the server relays; early deletion (phase 2) is off by
  default. The server is therefore a 30-day archive, not a permanent one.
- Receipts: sealed per-device records returned with every page (`receipts`), `own_receipt_at` in
  the chats list.

### Rust core (shared by web via WASM and Apple via UniFFI)

- State (`state` in the encrypted journal): `history[chat]` (array sorted by `(sequence, id)`),
  `cursor[chat]` (high-water mark of what was fetched), `groups[chat]` (MLS state),
  `archive_cursor`/`archive_gap_through` (archive import for devices not yet in the group),
  `receipts_read`, `deleted_chats`.
- `sync_chat_pages(chat, single_page)` (`CC/lib.rs` ~2308): fetch `after=cursor`, verify, decrypt
  through MLS (`receive`), fall back to the signed archive copy, `remember_message`, store the
  cursor after each page. Own-device packets are skipped (`continue`, ~2342): the send path is
  assumed to have stored them. Any error aborts the sync and leaves the cursor.
- **The interactive op fetches one page.** `chat_messages` with `limit` and without `local`
  calls `sync_chat_pages(id, true)` (`WC:1332`, `1343`): at most 100 packets per call. A backlog
  drains one page per UI poll (2 s web, 3 s Apple). Unpaged calls and `send` run the full sync.
- `remember_message` (`CC/lib.rs` 2241): dedup by message id, order by `(sequence, id)`; append
  fast path; edits, deletes, reactions, pins and summaries are **control messages**, never
  mutations: `project()` (`CC/chat_messages.rs`) rebuilds each row from the original plus its
  controls on every read. Summaries are hidden control packets that `localize()` folds into the
  legacy companion shape (first one wins).
- `chat_messages {local:true, before|after|around|unreadAfter|related|pinned, limit}` reads only
  the journal (journal v3: pages of 40 records, authenticated directory, ciphertext slots).
- Read state: `receipts_read[chat]` (max sequence read on this device), sealed into the device's
  receipt with `own_read`; `merge_own_reads` takes the max over the account's devices.
- Call lines are ordinary encrypted messages (`call_record`, `CC/calls.rs`), written **only by the
  caller's device** (`started`, then `completed|declined|missed|cancelled|busy|failed`).
  The Apple call code retries a failed write four times and then drops it (`K/Calls.swift` 765).

### Apple

- Transport: fixed 3 s poll while the app is active (`LiveSession.startPolling`, `K/LiveSession.swift`
  209, 809); a push while open triggers one `poll()`; nothing syncs in the background. Every core
  op runs on **one serial queue** (`A/Core/FFICore.swift`), so a slow network read delays local
  reads, mark-read, directory and sends.
- `poll()` → `refreshChats` (`chat_overview`) → per chat, if the server sequence changed:
  `readChat` (open or muted chat) or `latestMessage` (banner). `readChat` (`K/LiveSession.swift`
  1644) does the network `chat_messages {limit:40}` and replaces the tail (`chats[i].messages`).
- The UI reads `model.conversation(id).messages`, a mirror of `LiveSession.chats[].messages`
  (network tail) plus `extraHistory` pages from local reads (`historyPage` → `cachedChatMessages`,
  a detached reader on the journal; falls back to the writer when the journal revision changes
  mid-read). Leaving a chat truncates the tail to 40 and drops `extraHistory`.
- `ChatScreen` keeps paging state in `@State` (`pageIDs`, `exhaustedBefore`, `retainedAnchor`):
  chat → profile → chat destroys it. A page shorter than 40 marks the start of history
  (`exhaustedBefore`), which is what makes the chat-start header appear.
- Read state: `refreshReceipts` marks the newest loaded message read for the open chat after the
  network read; unread counts are derived in `LiveMirror.apply` from sequences and `readThrough`.
- Local caches: the journal; the sealed chat-list cache (last message per chat, `previewOnly`);
  `Caches/public-directory.json` (People, one file).

### Web

- Three polling loops while the tab is visible: open chat every 2 s (`CP` 963–996, one core page
  per tick), social poll every 3 s (`social.ts`), global `syncNow` every 4 s (no chat messages).
  Nothing runs while hidden. Local store: IndexedDB `socialhub-device-v1` (journal v3).
- The window (`use-chat-window.ts`) reads only local pages; a short page means "no older".
  `readChat` replaces the 40-row window when any row differs (`RB` 1604).
- Unread: a count is never derived for ordinary incoming messages on web (only `deviceReadThrough`
  and a manual "mark unread" set it); the chat is marked read on every visible tick through the
  newest row.
- People: `localStorage socialhub-directory-v1` (mode+near key, 24 h, 96 entries); fixture
  "sample profiles" (`demo-filler.ts`) are appended after the directory is exhausted or fails, also
  for signed-in users.

### Apple People directory (`A/Features/People/AppModel+Directory.swift`)

- `directoryMode` is `nil` until `guest.live` exists (fixtures only), then `.visitor` until the
  session is `signedIn`, then `.account`.
- `loadDirectory` first awaits `live.publicProfile()` (network, on the serial queue) to learn the
  own city, **then** reads the cache keyed by `near` (own city point, else the contact's city,
  else the hard-coded "Berlin"). A failed profile fetch yields Berlin and a different key.
- One cache file holds a single state tagged `signedIn`; the early `.visitor` load overwrites an
  account cache. `apply` at offset 0 replaces the list unless the new page is a prefix of it.

## 2. Root causes

I could not reproduce Marco's device state, and the core harness (`tests/chat_sync.rs`: two people,
several devices, offline, late device, cold start) passes. The core is consistent when a sync
completes; the failures are in what the UI is shown while it does not, and in what the protocol
never repairs.

1. **No gap repair, only a high-water cursor** (`CC/lib.rs` 2309, 2453). A message the device
   fails to store below the cursor (own-device packet skipped, server-side filter that later
   changes, a dropped write) is never fetched again. This is why nothing "heals" by waiting.
2. **A failed or empty local read is taken as "end of history".** Apple: `cachedChatMessages`
   still returns `[]` for an unready reader or journal-revision race (`K/CoreBridge.swift` 397,
   398, 401, 415) and `ChatScreen.loadAdjacent` sets `exhaustedBefore` when fewer than 40 rows
   came back (`ChatScreen.swift` ~1061). Every committed core op bumps `journalRevision` and drops
   the reader (`CoreBridge.swift` 572), so the race is routine while syncing. The start header
   only exists once the first row is the start, so a wrongly "exhausted" window shows a voice call
   first and no header, and reopening the chat (new `@State`) shows the real start. Web:
   `localMessagePage` returns `[]` on an epoch change and `advance("older")` treats a short batch
   as the end (`use-chat-window.ts` 130). The earlier fix (f62ad7b6) made some paths throw but
   left the four above.
3. **Catch-up shows the wrong part of the history.** A device that was offline for two days owes
   more than one 100-packet page; the interactive sync fetches one per poll while the UI shows the
   last 40 *stored* rows, i.e. the oldest part of the backlog: the newest items and, with
   cause 2, the start are missing for several ticks. Marco's Mac (asleep, no background sync)
   fits this.
4. **A failed read is recorded as done.** `poll()` stores `sequences[id]` before `try? readChat`
   (`LiveSession.swift` 904–907) and `refreshPreviews` sets `listSequence` after a failed read
   (1388): the chat is not read again until another message arrives. One throwing step
   (`fetchRequests`, 865) skips the whole tick's chat refresh.
5. **Call entries depend on one device.** The caller's device writes every call line, retries four
   times and then drops it silently (`K/Calls.swift` 765–780); the callee writes nothing. A
   cancelled call (app suspended right after hanging up) can be missing on every device or on all
   but one, and cause 1 means nothing repairs it. Why the iPhone showed three and the Mac two is
   **not confirmed**: a lost line cannot differ between devices of one account unless one device
   failed to store it (cause 1/4); a fold difference in `CallCards.entries` is the other candidate.
6. **Views drop state.** chat → profile → chat recreates `ChatMessageLog` and truncates the tail
   (`openChatId.didSet`), so scroll position, window and unread divider are recomputed from
   whatever is loaded then.
7. **Open scroll relies on one yield / fixed timers.** `onAppear` scrolls to the bottom before the
   rows are measured; only `stickToBottom` retries; `reveal` does not. Web: if the unread row is
   not mounted and `reveal` returns nothing, the effect returns before the bottom branch and never
   retries (`CP` 1160–1164).
8. **Replying does not clear the unread divider state.** Apple shows "Speak new messages" while
   `firstUnread != nil`; sending does not clear it (only the next `readChat` marks read). Web
   never hides it except on click or chat change (`CP` 1705).
9. **People flicker** (see 1): sample filler for non-account modes, cache read after the network
   own-profile fetch, Berlin fallback key, shared cache file, full replace on refresh.

## 3. Target pattern (local-first)

1. The UI reads only the device's encrypted store. The network only fills it; nothing the UI
   shows comes from a network response directly.
2. Sequence: the server's per-chat sequence is the archive order and is already assigned to every
   message, event and call line. Added: **reconcile**. The server can list `(sequence, id, kind)`
   of what it holds for this device (`GET /chats/{id}/messages?index=1`, same filters, no
   packets); the core compares it with the local ids, fetches what is missing through the signed
   archive copy (no MLS state needed) and stores it. It runs from every sync when due (never
   reconciled, a page of catch-up was needed, or 10 minutes passed), so a gap such as 41–46 after
   47 is filled automatically, and any loss of causes 1/4/5 inside the 30-day window heals.
   Older than the relay window, history comes from another device or a backup
   ([chat-history.md](chat-history.md)); the server is not a permanent archive (decision for
   Marco).
3. Scrolling up reads further back locally; pages that are not local yet are filled by catch-up
   and reconcile before the window reports "no older". An unreadable or empty answer is never the
   end of history (Apple throws; web keeps `hasOlder`).
4. Updates apply in place: edits, summaries and read markers are controls projected onto the
   existing row; the window re-renders only changed rows (no reorder). Directory refresh merges.
5. Reopen, view switch and cold start read the same store, so they cannot lose items.

Tests: `crates/socialhub-server/tests/chat_sync.rs` (extended with a deleted-below-cursor gap,
offline catch-up, multi-device) and Swift kit tests for the empty-answer and poll-retry rules.
Apple tests run in the GitHub Apple CI queue; nothing heavy runs on the dev host.

## 4. Status (18 Dec 2026)

Built and merged to `main`:

- **Reconcile** (`CC/reconcile.rs`, server `GET /chats/{id}/messages?index=true`): the core lists
  what the server holds for this device, fetches what is missing from the archive copy and stores
  it, once per launch per chat and every 150 syncs, from inside the normal sync (Apple and web
  share it). Test `chat_sync.rs::a_gap_below_the_cursor_is_filled_from_the_server`.
- **Web**: an unreadable or changed-epoch local read no longer reads as "no older"; the People list
  shows its last-seen cache keyed by account and remembered own city, never samples for a signed-in
  user, and merges refreshes in place; chat open falls back to the bottom when the unread row
  cannot be found; a reply clears unread and "Speak new messages" and marks the chat read.
- **Apple kit** (`SocialHubKit`, compiled with its tests on Linux): `cachedChatMessages` throws
  instead of returning `[]`; `poll()` and `refreshPreviews` record a chat as read only after the
  read succeeded and one failed request fetch no longer skips the tick; `PublicDirectoryState`
  merges in place; per-viewer cache files; remembered own city (`DirectoryMemory`).

Not merged yet: the Apple **app target** half (`ChatScreen` open-scroll retries and reply-clears-
unread, `AppModel+Directory` remembered city / background profile fetch / no samples for accounts,
`AppModel+People`, `PeopleScreen`), kept on local branch `work/sync-apple` because the Apple CI queue
only builds `main` and app-target Swift cannot be compiled on Linux (`swiftc -parse` passes).
Open: calls still depend on the caller's device (the reconcile heals a line once it reached the
server; a line never sent is not recoverable), and the 30-day relay window bounds server-side repair.
