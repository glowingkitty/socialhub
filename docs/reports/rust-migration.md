# Rust backend and CLI migration

> Historical evidence: Svelte/SvelteKit descriptions and measurements below refer to the previous frontend. The [2026-10-24 architecture](../specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24) supersedes that framework selection with static React/TypeScript/Vite. Prior passing checks do not verify the React migration; see [current migration evidence](react-migration.md).

Updated: 2026-10-20. The user authorized this migration while independently reviewing the Svelte UI. This ports the existing prototype; it does not add the outstanding product features or connect the polished UI to the API.

## Implementation

| Source | Responsibility |
| --- | --- |
| [socialhub-server](../../crates/socialhub-server/src/lib.rs) | Axum/Tokio API, authorization, accounts, email, WebAuthn, connections, audience grants, posts/feed/replies, chat/device/archive delivery, pairing, events and encrypted object access |
| [SQLx migration](../../crates/socialhub-server/migrations/0001_initial.sql) | Create fresh schemas or adopt the existing Alembic 0001 schema without replacing account keys or stored records |
| [Rust worker](../../crates/socialhub-server/src/worker.rs) | Retryable notification outbox, object expiry, retained-message expiry and expired authentication/pairing cleanup |
| [socialhub-client-core](../../crates/socialhub-client-core/src/lib.rs) | Account/vault recovery, pinned identities, grants, post encryption, MLS transitions, durable outgoing operations, sync, pairing and encrypted history relay |
| [Native adapters](../../crates/socialhub-client-core/src/native.rs) | HTTP, exclusive journal writer lease, encrypted v1 journal, private file permissions, atomic replacement and fsync |
| [socialhub CLI](../../crates/socialhub-cli/src/main.rs) | Existing flat commands using the shared core directly; password/code prompts stay off argv and environment variables |
| [Apple fixture tool](../../crates/socialhub-crypto/examples/apple_fixture.rs) | Rust replacement for the Python fixture generator/verifier; retains the Swift spike's JSON protocol |

The portable core has no default native features. HTTP/filesystem dependencies require its `native` feature. Server PostgreSQL, SMTP, S3 and WebAuthn dependencies stay in the server crate. The worker keeps notification rows pending when cache publication fails; PostgreSQL remains authoritative. The Python application/CLI, Alembic migrations, dependency manifests, pytest suite and Python Apple fixture scripts were removed after replacement checks passed. A private ignored source-only backup was retained locally; credentials and user state were excluded.

All 56 existing application HTTP operations are present in the Rust routers. Wire formats, existing encrypted-journal format, account master recovery and the two MLS adapter formats are retained. Each device keeps separate live MLS sending state. Private client keys remain client-side; Rust server code does not gain access to them.

## Acceptance evidence

The final Python-free `scripts/test.sh` run passed **65 tests, zero failures**, after deleting the legacy implementation. Formatting, workspace Clippy with warnings denied, JavaScript syntax, native builds, crypto WASM and the portable client-core WASM check also passed. [Machine-readable summary](rust-migration-validation.json).

The pre-port reference run passed 24 native Python tests. Its nine browser tests failed before execution because that Python Playwright installation had no matching browser executables. The replacement suite installs/uses the pinned frontend Node Playwright package and launches actual Chromium, Firefox and WebKit processes.

- [Native API parity](../../crates/socialhub-server/tests/parity.rs): 22 tests passed against actual Axum HTTP, isolated PostgreSQL schemas and Garage S3 buckets. Coverage includes password changes, owner isolation, audience boundaries, restricted reply notices, both MLS adapters, fresh-device and owner recovery, membership changes, encrypted attachments, expiry, lost acknowledgements/restart, concurrent sends, pending sends across epochs, session renewal, history relay, quota retention, malformed inputs and cache outage.
- [CLI journeys](../../crates/socialhub-server/tests/cli.rs): all 3 passed. Fresh executable processes exercise encrypted journal persistence, signup/login, contact import, QR/fingerprint verification, connections, posts/replies, chat/files, history relay, events, password changes and pairing.
- [Browser interoperability](../../crates/socialhub-server/tests/browser.rs): all 9 passed. Both adapters across Chromium/Firefox/WebKit, real native Rust ↔ browser WASM chat/post exchange, reload, Chromium virtual WebAuthn PRF enrollment/login, minimal UI, stale IndexedDB writer rejection and explicit pairing approval. Node is acceptance tooling, not an application server.
- [Schema adoption](../../crates/socialhub-server/tests/schema_upgrade.rs): existing account/record/post snapshots remain identical, legacy migration marker remains intact, identity sequences/defaults continue and repeated SQLx migration is idempotent.
- Core/CLI unit and existing crypto contract tests cover journal tampering/wrong credentials, save failures, identity substitution, encoded vCards, QR output and both MLS engines. The Rust Apple fixture tool has both-adapter protocol checks; this is not a new native Apple execution claim.

The scaling fixture publishes 1,000 actual encrypted posts for 100 readers and verifies 100 physical recipient grants and one batch grant fetch for a 100-post feed. It is a sequential local check, not concurrent production capacity evidence. Timings are written under ignored `.local/rust-migration/scaling.json`; the historical prototype benchmark remains separately recorded.

Run `scripts/test.sh` after starting local services, installing frontend dependencies/browser engines and bootstrapping crypto as described in [the README](../../README.md). The script checks formatting, Clippy, JavaScript syntax, crypto WASM, portable core WASM, native binaries, workspace tests and Apple fixture tooling without Python.

## Remaining boundaries

The Svelte app still uses browser-local example data. The older JavaScript client remains an interoperability harness with Rust crypto WASM; it does not yet call exported bindings for the full Rust client core. The current core transport is synchronous for native CLI callers; browser networking needs an asynchronous command/transport boundary before full WASM integration. A successful WASM compile proves dependency portability, not working browser networking. Generated web/Swift bindings, typed product-facing commands, secure platform storage/lifecycle adapters and full core integration remain work to do.

SwiftUI product apps and Watch builds/device tests remain unimplemented. Linux portable-core checks do not prove watchOS dependency support, protected storage, background behavior or battery use. The earlier macOS/iOS-simulator crypto spike remains narrow historical evidence.

Existing release gates remain: real moderation/profile processing, billing/discovery/invite policy, operational deployment/backup restore, physical passkey coverage and production MLS/provider/security review. Passing migration checks is not a production security audit or a completed v1 product.
