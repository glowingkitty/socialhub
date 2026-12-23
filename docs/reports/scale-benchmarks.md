# Scale and media benchmarks

Updated: 2026-11-23 (follow-up optimizations: see "Follow-up: contact import, close friends,
connection deltas, parallel media" below). Source: the former `Bench` GitHub Actions workflow
(now `scripts/e2b.sh bench`; run
[45085438566](https://github.com/glowingkitty/socialhub/actions/runs/45085438566) on commit
`25ba759`), never the dev server. The harness is `crates/socialhub-server/tests/bench.rs`
(native client core, real Axum API, PostgreSQL 16, Dragonfly, Garage S3 on one standard
`ubuntu-24.04` runner) plus `tests/wasm-bench.mjs` (the same Rust crypto compiled to WASM in
headless Chromium). Every run publishes the full table in its job summary and in the
`bench-results` artifact (`results.json`, `summary.md`, `wasm.json`).

**How to read the numbers.** Client and server share one CI machine over loopback, so network
latency is ~0 and server time is included. A mid-range phone is roughly **2–4× slower** than the
CI core for this kind of crypto. That factor is an estimate: no physical-device runs exist yet.
The WASM column measures the browser path directly. Large graphs (1,000/5,000 people) are
seeded in SQL with real keys; every measured operation goes through the client core and HTTP API.

## Results against targets

| Scenario | 1,000 people | 5,000 people | Target | Status |
| --- | ---: | ---: | --- | --- |
| Audience rotation after removing someone (eager), incl. server | 351 ms, 4 req, 449 KiB up | 1,657 ms, 4 req, 2.2 MiB up | ≤ 2 s for 1,000 on a mid-range phone | ✅ (est. 0.5–1.0 s on a phone for 1,000) |
| …of which client crypto (HPKE wrap + Ed25519 sign per recipient) | 148 ms native · 343 ms WASM | 836 ms native | | |
| Lazy rotation: first post after a removal | 345 ms | 1,747 ms | | ordinary post: 11 / 36 ms |
| Demote a close friend (close audience = 10 %) | 75 ms | 404 ms | ≤ 2 s | ✅ |
| Grant keys when "we've met" is confirmed | 55 ms, 1.3 KiB up | 252 ms, 1.3 KiB up | ≤ 500 ms | ✅ |
| Fresh device: password login (Argon2id 64 MiB) | 145 ms native · 199 ms WASM | 183 ms | | |
| Fresh device: restore all contacts | 144 ms, 6 req, 2.4 MiB | 844 ms, 26 req, 12.3 MiB | ≤ 3 s / ≤ 15 s | ✅ |
| Fresh device: build the contact list view | 30 ms¹ | 231 ms¹ | ≤ 300 ms | ✅ |
| Upload a whole contact book (import) | 1.25 s, 16 req | 8.0 s, 76 req | | |
| 3 devices, 100 overlapping offline edits each, then sync | 117 / 135 / 38 / 17 ms per sync, 2–3 req | 211 / 143 / 63 / 33 ms | | ✅ converged, 50 conflicts reported |
| Feed, 300 authors: first screen (20 posts), keys + decrypt after data arrives | 14 ms (1 key request) | | ≤ 300 ms | ✅ |
| Feed: full page (100 posts) after data arrives | 54 ms (1 key request, 27 KiB) | | ≤ 1.5 s | ✅ |
| Feed: re-reading a page (author keys cached) | 0.08 ms, 0 requests | | | |
| Feed: decrypt one post, 100 B / 2 KB / 16 KB | 94 / 84 / 158 µs | | | |
| Media: encrypted preview (100 KiB) shown first | 5 ms | | ≤ 300 ms | ✅ |
| Media: seek, read 64 KiB from the middle of 64 MiB | 51 ms (one chunk) | | ≤ 300 ms | ✅ |

¹ From run [45086408996](https://github.com/glowingkitty/socialhub/actions/runs/45086408996)
(commit `7d8f041`), after borrowing stored contacts instead of copying them: 42 → 30 ms and
316 → 231 ms. Other rows are from run 45085438566; the second run reproduced them within ~15 %.

## Media throughput (64 MiB video, 1 MiB chunks)

| | Native (CI) | WASM (Chromium) |
| --- | ---: | ---: |
| Encrypt / decrypt in memory (stream byte API) | 1,022 / 702 MiB/s | 176 / 155 MiB/s |
| 1 MiB via the older JSON/base64 API (seal / open) | 2.42 / 2.66 ms (≈ 410 MiB/s) | |
| 1 MiB via the stream byte API (seal / open) | 0.82 / 1.28 ms | |
| Prepare (SHA-256 + type) | 47 ms | |
| Upload through API to S3, sequential chunks | 56 MiB/s, 67 requests | |
| Download + decrypt + verify, sequential chunks | 22 MiB/s, 64 requests | |
| Ciphertext overhead | 16 B per MiB (0.0015 %) | |

Decryption is not the bottleneck on any platform measured (even WASM decrypts ~155 MiB/s,
enough for 4K video). Transfer is bound by one request per chunk in sequence.

## Rotation: eager or lazy?

Both cost the same per rotation: one new key wrapped once per remaining *account* (devices
share the account receiving key, so it is not per device). The difference is *when* it is paid:

- **Eager** rotates right after a removal or demotion. Every removal costs a full rotation,
  even ten removals in a row, or when no post follows for weeks.
- **Lazy** rotates before the next private post. Several removals collapse into one rotation, and
  future posts are equally protected: the server rejects a private post on a stale audience
  version (`audience_rotation_required`), so a removed person never gets a key for a new post.
  The cost is that the first post after a removal waits for the rotation (1.7 s at 5,000 on CI;
  several seconds on a phone).

**Recommendation: lazy, with an opportunistic background rotation.** Rotate before the next
private post (as implemented today, `post` → `share_audiences`), and also start the rotation in
the background shortly after a removal when the app is idle and online. The post path then
rarely waits. Neither variant can revoke content already delivered.

## What was optimized (measured before → after)

| Problem found by the benchmark | Fix | Before → after |
| --- | --- | --- |
| Rotating keys failed above 1,000 met people (`422` on `POST /audiences`, hard cap) | One audience version carries up to 10,000 grants | broken → works at 5,000 |
| Server validated each grant with its own connection query and `INSERT` (≈ 10,000 queries per rotation at 5,000) | One connection query, checks in memory, one bulk insert | eager rotation at 5,000: 5,249 → 1,657 ms; initial grants: 5,687 → 2,012 ms |
| "We've met" grant downloaded every recipient of every epoch to find the missing grants | `GET /audiences/own?compact=true` returns only missing grants | 5,000: 1,329 → 252 ms; 2.9 → 1.7 MiB down |
| Encrypted device journal failed past 8 MiB (JSON crypto API guard), i.e. a few thousand contacts | Journal sealed through a byte API (same envelope format) | broken → 11.6 MiB journal at 5,000 |
| One request + one journal write per pushed contact | `POST /records/batch` (100 per request, one transaction, per-item results) and one journal write per batch | 1,000 contacts: 2,843 ms / 1,006 req → 1,253 ms / 16 req |
| Building the list copied every stored contact before decoding it | Deserialize from the borrowed value | 5,000: 316 → 231 ms |
| Every contact lookup cloned the whole sync state (listing/pushing N contacts was O(N²)) | Borrow instead of clone; bulk local creation | not separately measured; required for the numbers above |
| Granted-recipient checks scanned lists (O(peers²)) | Hash sets | — |
| Media through the JSON/base64 API | STREAM byte API (native and WASM) | 1 MiB seal 2.42 → 0.82 ms |

## Follow-up: contact import, close friends, connection deltas, parallel media (2026-11-23)

Measured with the same harness before and after the changes. Before: run
[45151250380](https://github.com/glowingkitty/socialhub/actions/runs/45151250380) (commit
`1ec8330`, which only added the new scenarios). After: runs
[45153909782](https://github.com/glowingkitty/socialhub/actions/runs/45153909782) (`56beaa2`)
and [45155787351](https://github.com/glowingkitty/socialhub/actions/runs/45155787351)
(`4c7e3c6`). **Runner speed varied:** unchanged pure-crypto rows (HPKE wrap, Ed25519 sign) ran
30–55 % slower on both "after" runners, and request latency was about twice as high. Times
below are therefore conservative. Request counts and bytes don't depend on the runner.

| Problem (TUI real-data run) | Fix | Before → after (CI) |
| --- | --- | --- |
| **First upload of 1,200 new contacts took 48 s** (TUI seed). Cause: one `contact_edit` per contact, each rewriting and fsyncing the whole encrypted journal (O(N²) bytes); then 3 statements per record on the server, one request + journal write per photo, and a scan of all pending edits per finished item | `contacts_import` (one journal write, photos included; the seed uses it), photos uploaded 8 at a time before the records, one journal write per push round, the unreferenced-photo scan once per round; `POST /records/batch` does one lookup, one object check, one sequence reservation and one bulk upsert per 100 | 1,200 contacts (60 with a 30 KiB photo), file journal: **44.9 s → 1.2 s** (create 39.5 s → 0.11–0.18 s; first upload 5.3 s → 1.0–1.1 s, 139 requests). Upload of 5,000 contacts: 3.8 s → 1.9–2.1 s |
| **Each close-friend change re-shared keys across all connections**: full connection list plus one request per missing grant | `PUT /connections/close` changes many in one transaction; at most one rotation for the batch, made lazily before the next close-friends post (the server refuses that post until then). Single changes send only the grants they make missing, in one `POST /audiences/grants/batch` | 50 changes one at a time: 1.0 k connections 1.9 s → 1.0–1.1 s (17.4 MiB → 196 KiB down); 5 k connections **9.0 s → 3.8–4.2 s (86 MiB → 196 KiB down)**. The same 50 as one batch: **64–90 ms** (1 k) / **125–146 ms** (5 k), 4 requests. 50 promotions without history in one batch plus the next close post (one rotation): 0.13–0.17 s / 0.34–0.38 s |
| **`GET /connections` (1.7 MiB at 5,000) downloaded on every key share** | Connection rows carry a trigger-maintained revision; `GET /connections?since=N` returns only changed rows (ended ones as `active: false`) plus `active_count`; the core keeps the list in the device state and fetches deltas (full rebuild if the count disagrees) | Key share with nothing to do: 5 k 172 ms / 3 req / 1.7 MiB → **53–55 ms / 1 req / 3 KiB**; 1 k 34 → 11 ms. Grant keys to a newly met person (5 k): 171 → 47–81 ms, 1.7 MiB → 4 KiB. Rotations download 1.8 KiB instead of 1.7 MiB |
| **Media chunks one request at a time** (24 MiB/s down) | `Transport::request_many`: up to 8 chunk requests in flight for upload, download and seek (native threads; WASM stays sequential). In-order sealing, hashing, decryption and final SHA-256 check; resume unchanged | 64 MiB download + decrypt + verify: **24 → 85–92 MiB/s**. Upload: 84 → 68–70 MiB/s (no gain on one loopback runner, where the server and Garage share 4 cores with the client; real networks are latency-bound per chunk, where parallel requests help most) |

Still slow on purpose: `contact_edit` in a loop (30–58 s for 1,200 on a file journal) rewrites
the whole journal per edit. Imports must use `contacts_import`. Rotation itself is unchanged
(one HPKE wrap + signature per remaining account), and it rose with the slower runners' crypto.

**Not measured with the TUI `seed`/`bench` commands.** Those run against a local development
server, and benchmarks run only in CI. The two TUI findings are reproduced in the CI harness
instead (`contact import` at 1,200 with a file journal; `close friends` one at a time vs
batched). The seed now uses `contacts_import` and `set_close_many`.

## Remaining risks and next steps

1. **Physical devices are not measured.** The phone figures are estimates from the CI core and
   WASM. A SwiftUI/native-binding run on a mid-range iPhone is the next validation.
2. **Rotation at 5,000 on a phone** likely takes 3–6 s of crypto. Lazy + background rotation
   hides it. Parallel wrapping across cores would cut it further: the work is independent per
   recipient and not yet parallelized.
3. ~~Full connection list on every key share~~: delta sync since 2026-11-23. The first key share
   on a new device still downloads the whole list once (1.9 MiB at 5,000).
4. ~~Sequential media transfer~~: 8 chunks in flight since 2026-11-23. Not measured on a real
   network or with HTTP/2. The browser (WASM) path is still sequential; browsers would need
   concurrent `fetch` in the web transport.
5. ~~Contact book upload~~: bulk statements per batch since 2026-11-23 (5,000 in ~2 s).
   Single edits in a loop remain O(N²) in journal bytes; a segmented journal would remove that
   if a UI ever needs many single edits in a row.
6. **Contact payloads are ~2.4 KB each**, mostly per-field clocks with 36-character device ids.
   Short device ids in the clocks would shrink the journal and the restore download (12 MiB at 5,000).
7. **Load and concurrency are not measured:** one client at a time on one machine. These
   benchmarks are not a capacity claim for the server.

## Private close friends (27 Nov 2026)

Re-run in E2B after close friends became private (`E2B bench passed 62e098557e91 8m19s`,
same harness; see [posting.md](../specs/posting.md)). Every met contact now gets an equally
sized close-friends packet (real key or decoy), and every removal rotates the met **and** the
close-friends key, so the server cannot tell who is a close friend.

| Scenario | 1,000 people | 5,000 people | Target | Before (server-known close friends) |
| --- | ---: | ---: | --- | --- |
| Removal, eager rotation (met + close friends) | 464 ms | 2,343 ms | ≤ 2 s for 1,000 | 351 / 1,657 ms (met only) |
| Removal, lazy: next post incl. rotation | 561 ms | 2,535 ms | | 345 / 1,747 ms |
| Demote a close friend (packet for every met contact) | 283 ms | 1,416 ms | ≤ 2 s | 75 / 404 ms (close friends only) |
| Mark 10 % as close friends (one rotation) | 275 ms | 1,320 ms | | |
| 50 close-friend changes in one batch | 483 ms | 2,424 ms | ≤ 2 s | |
| One close-friend change (each rotates) | 397 ms | 2,003 ms | | |
| Grant keys to a newly met person | 28 ms | 114 ms | ≤ 500 ms | 55 / 252 ms |
| Ordinary post | 6.7 ms | 21 ms | | 11 / 36 ms |
| Next close post after a batch | 8 ms | 27 ms | | |

All targets hold at 1,000 people (the target size). At 5,000 people a removal and a batch of
50 changes take about 2.3–2.4 s on the CI-class machine; on a phone expect 2–4× that. That is
the price of hiding close friends: twice as many packets on removal and a full-audience
rotation on every close-friend change. Mitigations if large lists matter: debounce toggles in
the UI into one `set_close_many` call (50 single toggles at 5,000 people take 100 s), send the
met and close-friends rotations in parallel, and rotate lazily on the next private post.
