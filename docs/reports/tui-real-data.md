# TUI real-data run: 1,000 contacts, 5,050 encrypted posts

Date: 2026-11-22. Setup:

- Local development server: release build, its own database, Postgres, Dragonfly and Garage from
  `compose.yaml`, on the dev server.
- Client: `socialhub-tui` release build, using the shared core (`socialhub-client-core`)
  and its `instrument::Counting` transport.
- Commands: [`seed` and `bench`](../../crates/socialhub-tui/README.md#real-data-testing-local-development-server-only).

## Dataset (`seed --contacts 1000 --address-book 200 --posts-per-contact 5 --rotations 25`)

The seed created, all through the core against the real API:

- 1,000 member accounts, each connected to the viewer. 125 are close friends, both ways.
- 5,050 posts: 5,000 by members plus 50 written after key rotations.
  - Audiences: about 30 % public, the rest met or close-friends.
  - Location: about 75 % carry a city or place label, encrypted inside private payloads.
- 25 key rotations: a member ends a connection with a third account; the 2 posts they write
  afterwards use a new audience epoch.
- 100 comments, 6 MLS chats and 16 events.
- 1,200 encrypted contacts in the viewer's contact book: the 1,000 members plus 200
  address-book-only people with Signal numbers.

Seed time by phase (12 threads):

| Phase | Time |
|---|---|
| 1,000 member signups | 29.7 s |
| Connection requests | 9.1 s |
| Accept and share audiences | 10.1 s |
| Viewer shares audiences | 61.1 s |
| 5,000 posts | 8.3 s |
| 25 rotations | 1.5 s |
| 1,200 contacts and sync | 48.3 s |
| 6 chats | 4.3 s |
| Total | about 3 min |

## Reading it back (`bench --page-size 100`, a fresh unlock)

| Measure | Result |
|---|---|
| Unlock journal (Argon2) | 251 ms |
| Contact sync and list of 1,200 | 198 ms |
| Feed | 5,050 posts in 51 pages, **0 unreadable** (including every post after a rotation) |
| Fetch | 1,174 ms in total (about 23 ms per page) |
| Verify and decrypt | 3,623 ms in total, **0.72 ms per post** (includes batched grant fetches) |
| Requests | 104 in total: 51 feed pages, 51 grant batches, 2 contact syncs |
| Downloaded | 7.6 MB |

In the TUI, with pages of 50:

- First screen: 1,200 people and 50 posts. People loads in 378 ms (contacts list 260 ms, of
  which network is 118 ms).
- Each further page while scrolling takes 65–85 ms: fetch, grants, decrypt (about 0.7 ms per
  post) and like counts.

## Findings and fixes

1. **`GET /connections` was N+1.** It ran one account query per connection: 598 ms for 1,000
   connections. It now uses one batched query (the same pattern as `/feed`): **47 ms**. That cut
   the People load from 907 ms to 368 ms.
2. **Like counts are batched.** One query per page, using the feed's visibility rule. A first
   version checked access post by post and took 130 ms per 50 posts.
3. **Fixed 2026-11-23 (was open): each `set_close` ran `share_audiences` over all connections.** That is O(n) per
   change. Marking 125 close friends took 61 s, about 0.5 s per change at 1,000 connections.
   This is fine for one person changing one friend. A bulk change (import, or a settings
   screen with many toggles) needs a batched relation change that rotates once.
   *Now:* `set_close_many` (one request, at most one lazy rotation) and incremental single
   changes (only missing grants, connection deltas). CI: 50 changes at 5,000 connections went
   from 9.0 s one at a time to 0.13 s as one batch
   ([scale benchmarks](scale-benchmarks.md#follow-up-contact-import-close-friends-connection-deltas-parallel-media-2026-11-23)).
   The seed uses the batch.
4. **Fixed 2026-11-23 (was open): the first contact upload was slow.** 1,200 new contacts took 48 s to sync (batched
   writes, with several push rounds). Later syncs are fast (198 ms). Worth profiling where
   the time goes: per-record sealing or server writes.
   *Cause:* the seed created contacts one at a time with `contact_edit`, which rewrites
   and fsyncs the whole encrypted journal each time. *Now:* `contacts_import` (one journal
   write), parallel photo uploads, one journal write per push round and bulk server writes.
   CI, 1,200 contacts with photos: 44.9 s → 1.2 s. The seed table above predates the fix.
5. **Unreadable posts stay visible.** They show as "couldn't be decrypted" with the reason,
   instead of failing the page. None occurred in this dataset.

## Screens checked against real data

All screens showed real data: People (1,200 entries grouped by tier and city), profiles,
Posts with infinite scroll, post detail with comments, Spaces, Events, Chats with MLS history,
and the debug panel. The UI is identical in demo mode (`--demo`). Automated screen tests
(ratatui `TestBackend`, driven by key events) run in GitHub CI.
