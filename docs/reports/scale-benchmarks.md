# Scale and media benchmarks

Updated: 2026-11-23. Source: the `Bench` GitHub Actions workflow
(`.github/workflows/bench.yml`, run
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

## Remaining risks and next steps

1. **Physical devices are not measured.** The phone figures are estimates from the CI core and
   WASM. A SwiftUI/native-binding run on a mid-range iPhone is the next validation.
2. **Rotation at 5,000 on a phone** likely takes 3–6 s of crypto. Lazy + background rotation
   hides it. Parallel wrapping across cores would cut it further: the work is independent per
   recipient and not yet parallelized.
3. **`GET /connections` returns the full list with public keys** (≈ 1.7 MiB at 5,000) on every
   `share_audiences`. A delta or paged connections API is the next optimization for very large
   graphs.
4. **Media transfer is sequential** (22 MiB/s down, 56 MiB/s up on loopback). Parallel chunk
   requests and HTTP/2 are client-side changes; the server already accepts any order. Real
   networks will be latency-bound per chunk until then.
5. **Contact book upload** at 5,000 takes 8 s (server-bound, three statements per item). It is a
   one-time import; batching statements per request would help if it matters.
6. **Contact payloads are ~2.4 KB each**, mostly per-field clocks with 36-character device ids.
   Short device ids in the clocks would shrink the journal and the restore download (12 MiB at 5,000).
7. **Load and concurrency are not measured:** one client at a time on one machine. These
   benchmarks are not a capacity claim for the server.
