# Rust stack decision and migration plan

> Historical evidence: Svelte/SvelteKit descriptions and measurements below refer to the previous frontend. The [2026-10-24 architecture](../specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24) supersedes that framework selection with static React/TypeScript/Vite. Prior passing checks do not verify the React migration; see [current migration evidence](react-migration.md).

**Updated:** 2026-10-20. **Status:** architecture confirmed and the user subsequently authorized the backend/CLI migration; Rust implementation and acceptance evidence are recorded in [the migration report](rust-migration.md). This decision supersedes the 2026-10-11 recommendation to retain FastAPI as the production stack and evaluate Rust UI frameworks. Apple Watch is included. Product scope remains in the [specification](../specs/product.md); executable evidence remains in the [implementation plan](../implementation-plan.md).

## Confirmed target

| Layer | Selected direction |
| --- | --- |
| Backend API and realtime delivery | Rust, using Axum and Tokio |
| Background jobs and maintained CLI | Rust; replace the Python worker and CLI |
| Database access and migrations | SQLx/PostgreSQL; replace SQLAlchemy/Alembic while preserving existing schema/data semantics |
| Shared client behavior | Rust core for account/device state, encryption, recovery, audience rules, encrypted persistence coordination, outgoing operations and synchronization |
| Web interface | Svelte 5 + SvelteKit + TypeScript, rendered in the browser; Rust core compiled to WebAssembly |
| Apple interfaces | SwiftUI on iOS, iPadOS, macOS and watchOS, calling native builds of the Rust client core |
| Deployment | Static frontend assets plus Rust application services; no SSR, no production Node application server and no Python in the target application, CLI, worker or maintained migration/test tooling |
| Existing storage roles | PostgreSQL is durable; S3-compatible storage holds objects; Dragonfly remains rebuildable acceleration, never the sole source of authorization or delivery state |

SvelteKit supplies browser routing and build tooling. Its static output can be served by a CDN or Rust server. Node remains frontend build/development tooling. Do not introduce SvelteKit server routes/actions, remote functions or request-time rendering as a second business backend. The UI framework selection is settled: a Dioxus/Leptos rewrite or WebView Apple shell is not planned.

```mermaid
flowchart TB
    Web[Svelte 5 and SvelteKit browser UI] --> Wasm[Rust client core - WebAssembly build]
    Apple[SwiftUI - iPhone, iPad and Mac] --> Native[Rust client core - native build]
    Watch[SwiftUI - Apple Watch] --> WatchCore[Rust client core - watchOS feature subset]
    Wasm --> API[Rust Axum API]
    Native --> API
    WatchCore -. Independent or companion mode remains open .-> API
    API --> DB[(PostgreSQL)]
    API --> Objects[(S3-compatible objects)]
    Worker[Rust durable workers] --> DB
    Worker --> Objects
```

The Rust client boxes represent builds of shared source, not one shared runtime or shared device database. The Watch connection in this diagram is a logical service boundary; direct independent access versus an iPhone-mediated route remains open. Each authorized device needs an appropriate identity, protected state and lifecycle handling. Client private keys/decryption stay on clients; server code enforces authorization independently. Shared protocol types must not pull client secrets into server code, or server/database dependencies into WASM/watchOS builds.

## What exists and what can be reused

| Existing source | Migration treatment |
| --- | --- |
| [Rust crypto](../../crates/socialhub-crypto/src/lib.rs) and [MLS adapters](../../crates/socialhub-crypto/src/mls.rs) | Reuse the implementation and contract tests. No new cryptographic design is required by this stack decision; production MLS/provider selection remains open. |
| [Rust client core](../../crates/socialhub-client-core/src/lib.rs) and [older browser client](../../web/client.js) | Native account, grant, chat, sync and outgoing-operation workflows are ported. The JS browser harness retains orchestration around crypto WASM until full core bindings are integrated. |
| [Rust native journal](../../crates/socialhub-client-core/src/native.rs) and browser IndexedDB journal | Encrypted v1 format and native atomic replacement/fsync/writer lease are retained; browser stale-writer behavior remains tested. Apple protected-storage adapters remain separate. |
| [Svelte interface](../../frontend/src/lib/pages/ChatsPage.tsx) and [demo store](../../frontend/src/lib/demo.ts) | Keep the components and preview fixtures. Place a client interface between product screens and their data/actions, then supply demo and real Rust-backed implementations. Demo localStorage is not production secret storage. |
| [Apple crypto bridge](../../crates/socialhub-apple-spike-bridge/src/lib.rs) | Existing macOS/iOS-simulator feasibility evidence; replace the test-only C bridge with a reviewed production binding boundary. No Watch or production Apple persistence claim follows from this spike. |
| [Rust server](../../crates/socialhub-server/src/lib.rs), worker, CLI, SQLx migrations and tests | Replace the Python implementation while preserving API/encrypted formats, existing data and failure/recovery behavior. See [migration evidence](rust-migration.md). |

The workspace now contains the implemented `socialhub-client-core`, `socialhub-cli` and `socialhub-server` alongside the existing crypto and Apple spike bridge. Portable client dependencies are separate from server/native adapters. Thin full-core web/Apple bindings and dependency-light typed protocol boundaries remain integration work; demo presentation state stays in the UI.

The client API should expose operations such as send message, synchronize conversation and request connection, plus typed results/change notifications. It should not require Svelte or SwiftUI to perform key transitions or implement their own delivery retry algorithms. Focus, menus, palette, navigation, animation and scroll state remain in the interface.

## Apple Watch requirements

- Include watchOS in the core's dependency/feature design now. Server SQL, desktop-only filesystem assumptions and unnecessary media dependencies must not enter its build.
- Use SwiftUI for Watch-specific screens. The existing 162px web previews are design references, not a native Watch implementation.
- Validate the pinned crypto/MLS providers and Swift binding on the selected Watch device/simulator targets. Rust target support alone does not prove that the dependency graph, storage, performance or battery behavior is suitable.
- Rust provides Tier 2 ARM64 watchOS device/simulator targets; other Watch architectures have different support levels. Minimum supported Watch hardware/OS remains open. A Mac with Xcode/watchOS SDK and physical Watch testing are required for platform acceptance.
- Independent operation versus a paired-iPhone companion is still unanswered. An independent Watch needs its own authorized device state and direct service access; companion transport needs a defined iPhone/Watch boundary. Do not copy live MLS sending state between devices.
- Keep networking, Keychain/protected storage, notifications, Watch Connectivity and background scheduling in Apple adapters. Sync must resume from durable cursors and pending operations within OS-granted execution windows, rather than require a permanent background loop.

See [Rust watchOS targets](https://doc.rust-lang.org/rustc/platform-support/apple-watchos.html), [independent Watch apps](https://developer.apple.com/documentation/watchos-apps/creating-independent-watchos-apps), and [watchOS background tasks](https://developer.apple.com/documentation/WatchKit/using-background-tasks).

## Recommended sequencing, not additional work already performed

This was the original frontend-first recommendation. The user subsequently requested the backend/CLI migration via sub-agents while they reviewed the UI. The Rust port now has executable acceptance coverage; the list below remains context for subsequent web/Apple integration rather than a statement that the server is unported.

1. **Frontend boundary and design refinement:** retain bare component previews and a demo implementation; separate screen data/actions from direct demo-store mutation as screens are prepared for real integration. Keep purely visual state local. This can start without porting the server.
2. **First worthwhile Rust port:** consolidate one account/chat workflow around the existing crypto. Port the durable outgoing-operation/retry and chat sync state behavior from Python/JavaScript, including cursor progress, deduplication and recoverable state. Prove a real send/receive, interrupted request and restart through native and WASM builds. Avoid unrelated protocol changes.
3. **Early Watch feasibility:** compile that core and binding for selected watchOS targets and validate secure state/lifecycle assumptions on a real Watch. This is a bounded platform check, not a prerequisite for all frontend styling or a promise of full Watch feature parity.
4. **First connected Rust backend slice:** implement only the API/storage operations needed by the account/chat slice in Axum/SQLx, preserving existing authorization and encrypted-data contracts. Connect the Svelte flow to the Rust-backed client before broadening the migration.
5. **Broader Rust migration:** port remaining routes, workers, CLI commands, migrations and test scenarios in bounded slices. Remove Python dependencies and obsolete tooling after equivalent Rust flows pass. Native SwiftUI clients consume the same tested client API; the complete Watch operating mode is a separate product decision.

The subsequent user instruction superseded deferring the server rewrite. [Migration evidence](rust-migration.md) distinguishes the implemented native/backend port from remaining Svelte bindings, Apple product apps and Watch validation.

## Migration acceptance

Preserve wire/encrypted formats, schema/data continuity, identity pinning, account recovery, grant boundaries, membership/device authorization, durable-before-send/ack behavior, idempotency, expiry and cache-outage behavior. The server must remain unable to decrypt E2EE chat/private-text payloads. Existing processor-disclosure rules remain unchanged.

Translate the current contract/integration scenarios into Rust tests and retain browser end-to-end tests. Exercise cold restart, dropped acknowledgement, concurrent writers, invalid keys/signatures, old/missing state, device removal and retained/expired history. The Svelte UI must handle real queued/error/recovery results, not just optimistic demo changes. Test the final Apple bindings on actual devices; prior simulator results remain narrow evidence.

This migration is driven by the selected maintenance/platform architecture, not by a measured backend throughput problem. It does not change product scope, the recipient-grant design, moderation disclosures, storage retention or public-release gates.

## Implementation references

- [Axum](https://docs.rs/axum/latest/axum/) and [SQLx](https://docs.rs/sqlx/latest/sqlx/) for Rust services and database access.
- [SvelteKit static output](https://svelte.dev/docs/kit/adapter-static) for browser rendering without an application server.
- [wasm-bindgen](https://wasm-bindgen.github.io/wasm-bindgen/) for the browser boundary; [UniFFI](https://mozilla.github.io/uniffi-rs/latest/) as the proposed generated Swift binding mechanism, subject to watchOS validation.
- [Core prototype evidence](core-validation.md), [Apple spike](apple-crypto-spike.md) and [frontend guide](../../frontend/README.md) describe what has actually been built.
