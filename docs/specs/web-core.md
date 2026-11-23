# Web app ↔ shared client core (WASM)

Status: hidden **test build** only (23 Nov 2026). The public demo (`socialhub-ui-demo.vercel.app`)
is the fixture demo, unchanged, until the final product name and domain are chosen.

## Builds

| Build | Flag | Data | Contains the core? |
|---|---|---|---|
| Public demo (Vercel production) | none | `demo.ts` fixtures in `localStorage` | No. `socialhub-real-entry` and `socialhub-web-core` resolve to stubs (`vite.config.ts`); verified by the build's file list. |
| Test build | `VITE_BACKEND_MODE=real` (+ `VITE_SOCIALHUB_API_URL`, default `http://localhost:8017`) | The shared Rust core against a SocialHub server | Yes: worker + `socialhub_web_core_bg.wasm` |

Local run: `docker compose up -d`, start the server with `SOCIALHUB_ORIGIN`/`SOCIALHUB_WEB_URL`
`=http://localhost:5188` and `SOCIALHUB_CORS_ORIGINS='["http://localhost:5188"]'`, then
`scripts/build-web-core.sh && VITE_BACKEND_MODE=real pnpm --dir frontend exec vite build --outDir build-real`
and `pnpm --dir frontend exec vite preview --outDir build-real --host localhost --port 5188`.
Use `localhost`, not `127.0.0.1`: WebAuthn's RP ID is `localhost`.

## Layers

```
React pages ──► backend() : Backend           frontend/src/lib/backend/types.ts
                 ├─ fixtureBackend             fixtures.ts (wraps demo.ts, unchanged behaviour)
                 └─ realBackend                real.ts  ── postMessage ──►  core.worker.ts
                                                                             └─ WebCore (WASM)  crates/socialhub-web-core
                                                                                 └─ socialhub_client_core::Client (unchanged)
```

- **One call surface:** `WebCore.call(op, argsJson, bytes?)`. Ops are listed in
  `crates/socialhub-web-core/src/lib.rs` (`Session::call`): account (`email_code`, `signup`, `login`,
  `passkey_*`, `sign_out`), pairing (`pairing_start/poll/finish`, `pairing_code`, `pairing_approve`),
  contacts (`contacts`, `contact_save`, `contact_delete`, `contacts_sync`), posts (`feed_page`, `post`).
- **No second TypeScript implementation.** Crypto, sync, merge, journal encryption, passkey PRF
  wrapping and pairing are Rust. New reusable core APIs added for this: `Client::restore` (open a
  journal with an unwrapped master key), `contact_form.rs` (`contact_save_form`: diff a whole form
  against the stored contact so only changed fields get new clocks) and `passkeys.rs` (resumable
  WebAuthn+PRF enrol/login steps; the platform runs the ceremony). Apple can bind the same calls.
- **Transport:** the core's `Transport` is synchronous; in the worker it is a synchronous
  `XMLHttpRequest` (allowed in workers), so the core runs unchanged and the UI thread never blocks.
- **Protected storage (IndexedDB `socialhub-device-v1`):** `journal/record` is the core's encrypted
  journal record (sealed under the account master key); `keys/master` is the master key wrapped
  with AES-GCM by `keys/device`, a non-extractable WebCrypto key. A reload reopens the device
  without the password. Nothing account-related is written to `localStorage` in the test build.
- **Durability:** "commit before reply": the worker commits the record the core wrote before it
  answers a call. A failed commit poisons the core (reload required), as on native.
- **Writer lease:** Web Lock `socialhub-device`; a second tab shows "Open in another tab".
- **Photos:** encrypted and uploaded by the core; the UI gets `core:<contact>:<object>` photo ids
  that `photo-store.ts` resolves through the worker into memory-only object URLs.
- **Passkeys:** WebAuthn runs on the page; only `id/rawId/type/response` go to the server, never
  `clientExtensionResults` (it can contain the PRF output).
- **Sync:** background `contacts_sync` every 4 s while visible and on focus; the list refreshes only
  when something changed.

Still on fixtures behind the same UI: people other than your contacts, chats, events, spaces,
likes/comments on posts.

## Tests

`.github/workflows/web-core.yml` runs `frontend/tests/real` (`playwright.real.config.ts`) against a
server built from the commit, with Postgres as a service container and Dragonfly/Garage from
compose: signup by email code, contact add/edit/delete with photo and reload restore, a second
browser with sync both ways, QR/link pairing with match code, passkey enrol + login (Chromium
virtual authenticator with PRF), posts, and the native CLI as a second device (contacts both ways,
CLI post in the browser feed). Firefox and WebKit run the `@engines` smoke. The job summary reports
the WASM size and load time per engine.
