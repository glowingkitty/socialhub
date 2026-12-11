# Architecture

Updated: 2026-10-24. The target stack is confirmed below. The prototype now runs a Rust/Axum backend, Rust worker/CLI and native shared Rust client core over PostgreSQL/Dragonfly/S3. Production MLS selection remains open. See [migration evidence](../reports/rust-migration.md) for the acceptance scope and remaining web/Apple integration. Sources: [original and revised notes](source-notes.md), [decision log](README.md#interview-and-decision-log), and [implementation evidence](../implementation-plan.md).

<a id="confirmed-stack-and-rendering-decisions--2026-10-20"></a>

## Confirmed stack and rendering decisions — 2026-10-24

The user selected a fully Rust application backend and shared Rust client core, React/TypeScript/Vite for the web interface, and SwiftUI for iOS, iPadOS, macOS **and watchOS**. Python application, worker, CLI and maintained migration/test tooling were retired after prototype parity checks passed. The earlier Svelte/SvelteKit web selection, FastAPI production recommendation, Rust UI framework evaluation and Watch exclusion are superseded.

| Boundary | Target responsibility |
| --- | --- |
| Rust API and workers | Axum/Tokio for APIs, authorization, realtime delivery and durable jobs; SQLx for PostgreSQL access/migrations |
| Shared Rust client core | Reusable headless/domain operations; account/device authentication, encryption/decryption, storage policy, audience rules, durable outgoing operations, sync, reconnect and recovery |
| Shared protocol definitions | Versioned records, identifiers, envelopes and errors; dependency-light types, independent of server databases and UI frameworks |
| Browser interface | React/TypeScript/Vite rendering in the browser, calling a WASM build of the client core |
| Terminal interfaces | CLI and TUI (`crates/socialhub-tui`, ratatui) reuse the Rust core natively; terminal presentation remains outside reusable domain operations. Shared list grouping, paged timelines, pairing steps and relationship changes live in the core (`grouping`, `timeline`, `pairing`, `relations`, `places`) for every client |
| Apple interfaces | SwiftUI with native Rust bindings; platform-specific storage, credentials, camera, push and lifecycle adapters |
| Storage | Retain PostgreSQL durable records, S3-compatible objects and rebuildable Dragonfly acceleration; migration does not redesign their privacy or retention roles |

**No server-side rendering.** Deploy static frontend assets through a CDN or Rust server. Node is frontend build/development tooling, not a production application server. Do not introduce Next.js, SSR, request-time JavaScript rendering or a separate JavaScript business backend. Private chat decryption and rendering stay on devices.

Each client runs its own core instance and protected state. The server never receives client private keys to render private screens, and still enforces authorization independently. React owns view/presentation state, accessibility, animation, navigation and thin browser APIs (for example camera, media and lifecycle hooks); SwiftUI owns native presentation and platform hooks. Preserve the existing consent, grant, recovery and encrypted-wire contracts during the language migration.

**Current scope:** the web app remains a UI dummy with local fixtures. TypeScript demo actions, filtering, selection and local fixture persistence are permitted. This migration implements no encryption/decryption, sync/reconnect/recovery or full-core WASM integration. Future production commands/results cross a thin typed Rust boundary; do not build a second TypeScript crypto or sync implementation. The existing separate browser crypto harness is interoperability evidence, not integration of this UI. **Update 23 Nov 2026:** a hidden real-backend test build (`VITE_BACKEND_MODE=real`) now runs the shared client core as WASM in a Worker behind a typed data boundary; the public demo build stays fixture-only and contains none of the real-backend client. Its isolated [Signal importer](signal-import.md) uses a separate, offline-only Rust WASM bridge. See [web-core.md](web-core.md).

React also provides a direct path to sharing presentation components with future Remotion video compositions. Keep visual props, assets and design tokens reusable; application interaction and deterministic frame timing belong in separate wrappers. Video authoring/rendering tooling must not become a second product backend or an unconditional dependency of ordinary web screens. Remotion integration is separate work, not part of the UI migration.

The shared-client responsibility split takes inspiration from the read-only [OpenMates platform architecture](/home/superdev/projects/OpenMates/docs/architecture/platforms/README.md). Its framework, migration order and approval rules are not adopted; SocialHub already has a Rust backend. See [React migration scope and evidence](../reports/react-migration.md).

Apple Watch is a first-class architecture target. Keep the core modular so watchOS does not inherit server/database, desktop-filesystem or unnecessary media dependencies. Watch-specific SwiftUI, protected storage and background scheduling stay in Apple adapters. Validate the actual crypto/MLS dependency graph and bindings on selected watchOS targets and physical hardware; the existing macOS/iOS-simulator spike does not prove Watch support. Independent Watch operation versus a paired-iPhone companion, and minimum Watch hardware/OS, remain open. Never duplicate live MLS sending state between devices.

The historical [Rust stack decision and migration plan](../reports/rust-stack-evaluation.md) records the earlier Svelte selection; this 2026-10-24 section governs the current target. The user subsequently authorized the backend/CLI migration in parallel with their UI review; see [migration evidence](../reports/rust-migration.md). Historical interview discussions below retain their protocol/product context; this section governs current technology choices.

## Confirmed direction

The approved v1 includes validated account setup with Sightengine and LLM profile checks, People, public and private Posts, end-to-end encrypted one-to-one and group Chats, and basic Events. Communities are excluded from v1 and may be considered later.

Clarify the architecture before coding. Implement and test v1 CLI-first, then add the web app and native Apple app once the UI is more concrete. Preserve actual E2EE for chats/private text and explicitly describe the user-required analysis disclosure of private-post media. Wireframes must not force premature choices about frontend implementation.

Question 2 selects an early, incremental core private-social backend/CLI prototype: accounts, connections, encrypted private profiles, one-to-one/group chats, private text posts, and a chronological feed. It is a milestone toward all of v1, not the final CLI delivery target. Implementation must follow clarification of the Posts workspace, recipient access, “we have met,” security tradeoffs, and feed construction. Question 3 establishes the audience boundary for possible future community mentions; question 4 confirms that communities are outside v1.

## Posts, audiences, and feed design agenda

The following design work is required by the user's question 2 clarification; decisions below progressively resolve these topics:

| Design area | Required specification outcome |
| --- | --- |
| Posts workspace | Creation, audience selection, retrieval, and viewing behavior independent of visual wireframe details |
| Audience rules | A permission matrix for v1 personal circles; future community audiences and overlaps can be designed if communities enter scope |
| Community meaning | Preserve question 3's future-facing rule that mentions never widen the selected audience; community membership and feed mechanics are not required v1 design |
| Connection flow | State changes and consent for requests, QR invitations, and mutual “we have met” confirmation |
| Key access | How the selected design authenticates recipients/devices and enforces access to old and future content |
| Feed delivery | Metadata available to the server, client/server filtering responsibilities, ordering, pagination, deduplication, and offline synchronization |
| Failure/security cases | Outcomes when access changes, keys/devices change, the server misroutes content, or cached feed state is stale |

Do not assume a server can inspect private content to rank or search it. Do not assume encrypting the body automatically hides its recipients or community. The agreed threat model will determine which metadata can participate in server-side feed delivery and which decisions require client-side processing.

Question 3 supplies a compatibility constraint for any future community feature: explicit audience selection governs access; topical/community mentions do not widen it. Question 8 clarifies that community mentions are filters inside the selected public/met/close-friend audience, with no separate community encryption key. A filtered-out holder of the audience key is not cryptographically excluded from that audience's retrievable ciphertext. Community membership, governance, and feed mechanics remain outside v1.

Represent the cryptographic audience separately from content mentions and feed-discovery filters. Do not route private plaintext, previews, notifications, or audience keys to a public community channel merely because its name occurs in a post. Tag indexing and metadata exposure remain to be designed. The user selects separate author-specific met and close-friend audience keys; the versioned-key composition below is recommended for implementing that direction safely.

The approved v1 adds real profile-image validation and basic Events to the functional target; these imply upload/verification and event-visibility contracts that need their own boundaries. The early core backend/CLI prototype remains an incremental milestone, while CLI-first implementation and testing ultimately cover all v1 capabilities. This scope does not select a provider integration design.

## Selected technology roles and remaining design work

| Component | Source/status | Decision still needed |
| --- | --- | --- |
| Rust API/workers, Axum/Tokio | Implemented prototype, replacing FastAPI | Authentication/transaction/job parity checks in the migration report; production operations remain open |
| React/TypeScript/Vite + WASM | Selected browser-rendered static frontend; no SSR | Bind UI actions/results to the shared Rust client core |
| SwiftUI + native Rust | Selected for iOS/iPadOS/macOS/watchOS | Production bindings, protected storage, lifecycle and physical-device validation; Watch operating mode |
| PostgreSQL database | Accepted for current post records; wider durable-storage split recommended | Durable data model, migrations, transaction boundaries |
| Dragonfly | User suggestion for “memory” | Cache, presence, rate limits, transient delivery, or other exact role |
| Object storage, potentially S3 | Original proposal for encrypted files | Upload flow, retention, storage provider, access checks |
| Background workers | Candidate supporting proposed features | Durable jobs, retries, media processing, notifications, billing |
| Realtime transport | Open | WebSockets or another transport; reconnect/offline synchronization |
| Shared Rust client cryptography | Existing native/WASM crypto reused under the selected client-core architecture | Production MLS/provider selection and broader workflow/persistence migration |

The revised mindmap adds optional Fediverse public-feed ingestion and replies, regional trending/topic controls, translation, offline contact resolution and opt-in presence. These need their own APIs, metadata-minimization and moderation rules. They do not change the selected one-wrapper-per-private-post envelope or authorize ActivityPub export of private content. Federation, community spaces and cross-service event discovery remain outside confirmed v1; see the [product proposals](product.md#product-surfaces).

## Question 5: recommended connection and encryption architecture

Status: researched recommendation, not a selected protocol or approved implementation. Mutual consent for QR/link and remote-profile requests is confirmed. The user asks to compare encrypted share packages with Signal encryption.

### Separate invitations, identity verification, and content access

Candidate flow:

1. Clients generate and protect private identity/device material. The service publishes the chosen protocol's public identity and session-bootstrap material; private keys do not enter an invitation or a server-decryptable vault.
2. A QR/link identifies the account/request and can include a public identity fingerprint. An optional invitation secret is restricted to initiating a request. A fingerprint is independently trustworthy only when its delivery channel is independently trusted.
3. QR/link opening and remote profile lookup converge on the same pending-request flow. Both parties consent. An encrypted request channel or public-key fetch does not grant full private-content access. Request-preview disclosure remains a separate policy.
4. Clients authenticate the request/acceptance in the selected protocol and bind it to both identities, authorized devices, purpose and request context. A server-side `accepted` flag alone must not cause key release to a different identity. Initial key trust follows the question 6 decision, including optional independent verification.
5. After approval and required identity checks, clients issue only the agreed profile/post grants to approved recipient devices through the chosen E2EE system. The service transports ciphertext and explicitly permitted metadata.

This is an application architecture outline, not a custom key-agreement/signature protocol. Device enrollment, offline acceptance, blocking and recovery remain to be designed.

### Candidate key responsibilities

| Purpose | Recommendation to evaluate |
| --- | --- |
| Identity/devices | Client-held private keys; authenticated account/device-roster model |
| One-to-one chats | Established asynchronous key agreement and evolving session/message keys, rather than a permanent shared key in a QR |
| Group chats | Established group E2EE with explicit membership/key-state changes |
| Private posts | Latest candidate: an independent key per private root/reply, with media subkeys; author audience plus ancestor entitlements determines each reply's grant scope; exact intersection protocol remains unresolved |
| Private profiles | Separate versioned keys/scopes for field audiences; no account root key or general post key disclosed |
| Invitation | Locator and optional restricted invitation capability; possession alone never grants private-content access |

Per-item envelope encryption is a candidate composition requiring review, not a complete protocol. Retained post/profile archives do not automatically inherit the forward-secrecy or compromise-recovery guarantees of ratcheted message transport. Recipients can retain delivered content/keys. A fresh post key does not help if subsequently shared with a compromised recipient identity.

Do not model private circles as visible group rosters without assessing the requirement to hide close-friend classification. Historical access, future revocation and multi-device/offline delivery determine the final grant design; measure per-recipient overhead before selecting optimizations.

### Protocol and implementation research

Checked 2026-09-27; recheck platform/library details before adoption.

- [Signal specifications](https://signal.org/docs/) distinguish session establishment, message ratcheting and device/session management. [PQXDH](https://signal.org/docs/specifications/pqxdh/) supports initial contact using published public material while a recipient is offline, and documents formal analyses and assumptions.
- The [Double Ratchet specification](https://signal.org/docs/specifications/doubleratchet/) includes current post-quantum ratchet constructions. Evaluate maintained implementations rather than old tutorials; their guarantees still depend on endpoint and key-lifecycle assumptions.
- [libsignal](https://github.com/signalapp/libsignal) is open source under AGPLv3, with a Rust core and Java, Swift and TypeScript interfaces. Third-party use is unsupported and APIs can change. Its TypeScript wrapper uses native Node bindings, not a browser-ready library; there is no supported Python interface. Check license compatibility and actual CLI/browser/Apple integration before selection.
- [MLS, RFC 9420](https://www.rfc-editor.org/rfc/rfc9420.html), is a candidate for group key management with changing membership epochs and forward-secrecy/compromise-recovery properties. Authentication and delivery services remain application responsibilities. Evaluating it does not commit SocialHub to two protocol stacks or solve profile/post policy automatically.

Recommendation: use a maintained implementation of an established E2EE protocol. Signal is a strong one-to-one candidate; evaluate group behavior and cross-client compatibility before fixing the library/client stack. Do not invent ratchets or assume libsignal is a drop-in browser/group/post solution.

Using a protocol/library does not require Signal's hosted service. [Sesame](https://signal.org/docs/specifications/sesame/) describes generic application users, devices and servers. Independently operated SocialHub infrastructure and independently generated keys would not automatically be exposed by compromise of Signal's service. Shared implementation defects or compromised dependency releases can still affect adopters. Candidate controls: reviewed pinned dependencies and upgrades, protocol/data versioning, interoperability tests and secure releases; these manage risk rather than guaranteeing safety.

### Feed implications

The candidate model stores encrypted post bodies and delivery/key-grant envelopes on the backend. Recipient clients decrypt content and perform operations requiring private plaintext. Server-side chronological pagination is possible if the user permits the needed routing/timestamp metadata; otherwise discovery and aggregation require a different privacy design. No metadata policy or fan-out strategy is approved. A community mention never changes the selected audience.

## Question 6 discussion: cross-device history and storage

**Decision update, 11 December 2026.** Chat history lives on user devices. The service
delivers messages through per-device encrypted queues, deleting delivery on durable
acknowledgement and expiring undelivered packets by 30 days. New devices recover history
from another authorized device or a user-controlled encrypted backup. Local backups are
recommended. Optional S3 backups keep the user's latest encrypted snapshot. The user
alone holds the backup key. The implemented design is in [chat-history.md](chat-history.md); the
[decision and migration handover](../handovers/2026-12-11-device-owned-chat-history.md) has the audit
and the remaining steps. The earlier options below document the historical
discussion and recovery model.

Status: recommended architecture boundary for further security and implementation review, not an approved protocol composition. All supported device logins must show the account's retained chats. Chat and chat recovery remain free. The only confirmed paid gates are publishing posts, completing a profile and joining events; they must not become implicit gates on decrypting chat history.

### Separate live state from the account archive

Use distinct cryptographic planes for live messaging and history recovery:

- Each device owns and transactionally persists its own live protocol state. A newly authorized device creates fresh device keys and joins current conversations as a new device; another device's live state is not cloned. If MLS is selected, this preserves its device/member and epoch boundaries: a new member does not obtain pre-join messages through MLS, and a removal commit withholds fresh entropy from the removed member ([RFC 9420, protocol execution](https://www.rfc-editor.org/rfc/rfc9420.html#section-3.2)).
- A per-account encrypted rolling archive supplies that account's entitled pre-device-join and offline history within the retained window. It contains message content keys or equivalent small recovery envelopes and an integrity-bound manifest, but no retained MLS epoch secrets as a history mechanism. Older content comes from surviving devices through temporary E2EE transfer. Newly added conversation participants do not gain pre-membership history just because their devices can restore their own account archive.
- Authentication and decryption are separate. A valid session authorizes API access; the retained password or usable enrolled passkey/PRF must also locally unwrap the recovery key material. Account identity/device-signing authority, each device's live state, versioned archive keys and optional recovery methods remain separate responsibilities.

The leading live-layer candidate is MLS using an OpenMLS-based shared Rust core, subject to browser and native Apple feasibility, dependency and license review, and cross-client interoperability testing. The Rust application stack is selected, but this does not finalize the production MLS engine/provider. The earlier [Question 5 protocol research](#protocol-and-implementation-research), including Signal-family references, remains historical candidate research. RFC 9750 specifically warns that making several devices share MLS client state can impair recovery after compromise ([RFC 9750, associating a user's clients](https://www.rfc-editor.org/rfc/rfc9750.html#section-8.2.4)).

### Practical chat alternatives — expanded comparison, 2026-09-27

Distinguish an MLS implementation, a larger product encryption engine and a complete messaging service. Every candidate can be considered without using another company's hosted messaging service; each still leaves SocialHub-specific authentication, delivery, membership, archive and recovery work. An alternative implementation is not automatically a safer protocol or a complete product.

| Candidate / reviewed version | Platform and security evidence | SocialHub tradeoff |
| --- | --- | --- |
| [OpenMLS 0.9.0](https://github.com/openmls/openmls/releases/tag/openmls-v0.9.0), MIT | Rust RFC 9420 foundation; independently audited core with exclusions/open integration risks below. Desktop targets tested, iOS/WASM built but untested/unsupported. | Baseline for the owned backend/shared core; browser/Apple bindings and robust persistence require work. |
| [AWS mls-rs 0.56.0](https://github.com/awslabs/mls-rs/tree/0.56.0), Apache-2.0 or MIT | Independent RFC 9420 implementation with storage/identity traits, SQLite and UniFFI/CryptoKit pieces. Real headless-Chrome WASM CI. README explicitly says no full independent security audit; WebCrypto provider experimental. | Strongest direct alternative to OpenMLS. Better existing browser evidence, but audit and polished Swift integration gaps remain. |
| [Wire CoreCrypto 10.5.3](https://github.com/wireapp/core-crypto/releases/tag/v10.5.3), GPL-3.0 | Higher-level engine with Swift XCFramework, WASM/browser tests, iOS tests, encrypted persistence and message buffering. Uses Wire's pinned OpenMLS fork. | Strongest existing platform-integration option; evaluate license compatibility, Wire-specific APIs, migration burden and exact fork patch provenance. It is not an independent replacement for the underlying OpenMLS lineage. |
| [libsignal 0.103.1](https://github.com/signalapp/libsignal/releases/tag/v0.103.1), AGPL-3.0 | Signal pairwise/sender-key primitives, real Swift/CocoaPods use and deployed PQ ratchet work. Third-party use unsupported; APIs change. TypeScript uses native Node addons, not browser WASM; SwiftPM consumption unsupported. | Strong protocol/production reference, but real-browser integration and group/device orchestration are substantial blockers for this product. |
| [Matrix crypto SDK 0.19.1](https://github.com/matrix-org/matrix-rust-sdk/releases/tag/matrix-sdk-0.19.1) / vodozemac, Apache-2.0 | No-network-I/O crypto state machine, actual browser WASM/IndexedDB and Apple bindings. Olm device channels and Megolm group sessions. Vodozemac's core was audited; that does not audit the whole SDK, bindings or application. | Practical if adopting or translating Matrix crypto request/data semantics. More device/backup/cross-signing machinery is provided, but it is not a generic plug-in for an arbitrary FastAPI API. Prior user frustration does not establish a protocol flaw. |

Primary implementation evidence:

- mls-rs [security notice](https://github.com/awslabs/mls-rs/blob/0.56.0/mls-rs/README.md), [browser CI](https://github.com/awslabs/mls-rs/blob/0.56.0/.github/workflows/wasm_build.yml), [UniFFI crate](https://github.com/awslabs/mls-rs/blob/0.56.0/mls-rs-uniffi/Cargo.toml). Claimed RFC conformance is not an audit, and available binding tools are not a finished supported Swift product.
- CoreCrypto [platform/testing description](https://github.com/wireapp/core-crypto/blob/v10.5.3/README.md), [release/migration notes](https://github.com/wireapp/core-crypto/blob/v10.5.3/cc-book/src/release_notes.md). Its transport interface can be adapted to a custom backend; the effort must be measured rather than assumed trivial.
- libsignal [support statement](https://github.com/signalapp/libsignal/blob/v0.103.1/README.md), [Node package](https://github.com/signalapp/libsignal/blob/v0.103.1/node/package.json), [Swift support](https://github.com/signalapp/libsignal/blob/v0.103.1/swift/README.md), [Signal SPQR deployment](https://signal.org/blog/spqr/).
- Matrix [browser package 18.9.0](https://github.com/matrix-org/matrix-sdk-crypto-wasm/releases/tag/v18.9.0), [Apple bindings](https://github.com/matrix-org/matrix-rust-sdk/blob/main/bindings/apple/README.md), [vodozemac audit](https://matrix.org/media/Least%20Authority%20-%20Matrix%20vodozemac%20Final%20Audit%20Report.pdf). Standalone SDK use still needs key upload/query/claim, to-device traffic, room-key/backup and cross-signing semantics. Using vodozemac alone discards much of that orchestration.

Question 8's follow-up approves comparing OpenMLS and mls-rs before selecting one. Use one small cross-client harness with two adapters, not two complete SocialHub implementations. CoreCrypto remains a researched reference rather than a third required build. Require actual CLI/browser/Apple interoperability, storage-failure recovery, concurrent tabs, offline membership changes, authenticated rejoin and version migrations. The comparison is the first planned technical validation after the requested discovery interview; see [the comparison acceptance plan](delivery-testing.md#approved-openmls-and-mls-rs-comparison).

Post-quantum support differs materially: Signal has a deployed evolving PQ construction; OpenMLS/mls-rs have draft/experimental provider-dependent paths, not automatic portable parity; CoreCrypto's reviewed suite list is classical and Matrix Olm/Megolm has no current PQ path. A PQ live layer does not protect a separately classical stored-history/post-key envelope against future attacks. Select and review the complete composition rather than advertising a product-wide property from one library feature.

OpenMLS announced an SRLabs audit in May 2026; the expanded assessment below supersedes relying on that announcement alone. Release 0.9.0 adds experimental draft post-quantum suites, but this is not automatic production-ready parity with [Signal's newer ratchet constructions](https://signal.org/docs/specifications/doubleratchet/). Begin evaluation with a reviewed compatible suite; draft extensions and provider support require separate review.

### Device and recovery flows

The latest login requirement includes email/password and recommended passkeys with PRF, alongside approved-device onboarding. Candidate account-vault design: multiple credential-specific client-side wrappers unlock the same versioned account-data keys, without rotating the underlying archive for each login. [OPAQUE](https://www.rfc-editor.org/rfc/rfc9807.html) is a candidate for password authentication without sending the password to the service; the exact implementation and password-wrapper composition require review. WebAuthn PRF availability must be detected; unsupported PRF triggers an existing authorized unlock route rather than creating replacement keys. OTP 2FA is an authentication control, not history encryption.

For the confirmed CLI flow, the CLI creates fresh device keys and presents a QR request. An already unlocked web client displays and approves that request. Pairing must authenticate the channel to the new device's public key and bind the approval to the account and requested device; a server PIN or possession of a login session is insufficient. The existing device can then grant the new device the current account archive-key version and authorize its fresh live membership. The new device restores retained history from the archive while receiving new messages through its own live state.

Archive keys should be versioned. After revoking a compromised device, revoke its server session and device authorization, remove or replace its live membership in every affected conversation, and advance to fresh live and archive-key generations distributed only to remaining devices. The revoked device may retain plaintext and keys it already obtained; revocation cannot erase them. A later archive compromise exposes retained chat history even when the live protocol otherwise provided forward secrecy. Reliable recovery therefore has a plain privacy tradeoff: the archive extends the lifetime and impact of its decryption authority.

The user requires retained supported login credentials to recover recent history after every device is lost, without requiring a separate recovery secret. Restore the encrypted account keyring locally from its credential wrapper and authorize a fresh device through the reviewed recovery policy. Current-conversation re-entry remains a distinct authenticated operation; it may require an authorized membership update or a reviewed external-join mechanism and cannot rely on copying stale live state. An offline recovery secret is an optional fallback. A long-offline device replays durable live updates when supported; if too stale or evicted, it rejoins with fresh live state. Bound commit-log/state retention and define rejoin behavior explicitly.

### Durable storage and completeness

Encrypt text and metadata selected for retention for durable database storage. For each attachment message, store one uniquely encrypted attachment object and let authorized accounts reference that object through per-account key wrappers, rather than copying the attachment or wrapper for every device. Do not deduplicate plaintext across messages. Shared object references reduce storage but reveal to the storage service that those account archive entries concern the same ciphertext; stronger unlinkability would require separate outer ciphertext or copies and higher storage cost.

Authorization for an archive wrapper is the recipient's membership when the message was accepted, not current membership when history is restored. Removing an account from a conversation stops future wrappers but does not remove legitimate prior history. Revoking one device while its account remains a member requires an account archive-key rotation so that the device cannot use an old account key for future messages.

A message must not become visible as durable history before its ciphertext, complete authorized-account wrapper set, manifest entry and delivery/outbox record are durable. Use a client operation ID for idempotent retries. Because object storage and PostgreSQL do not share a transaction, use an explicit upload/commit state machine: commit database visibility only after the object is durable, retry the outbox, and garbage-collect abandoned objects. Sequence membership changes and messages consistently; MLS itself requires one accepted commit for each epoch ([RFC 9750, strongly consistent delivery](https://www.rfc-editor.org/rfc/rfc9750.html#section-5.2.1)). A missing wrapper is a detectable incomplete write requiring repair or an explicit failure, not an unexplained undecryptable message.

PostgreSQL and object storage are authoritative for retained history and key envelopes. Dragonfly or device caches may accelerate reads and reconnects but cannot be the only copy of key material, wrapper-completeness state or delivery progress.

Selected application allocation: Rust/Axum for authenticated APIs and durable orchestration, with Rust workers; PostgreSQL for encrypted text records, archive manifests/key envelopes and delivery state; Dragonfly for expendable presence/cache/fan-out; S3-compatible storage for encrypted media and, if justified later, batched archive chunks. The prototype uses the Rust service; deployment configuration remains open. Avoid one S3 object/request for every tiny text message. Load recent history first and fetch attachments only when requested.

Cost example, not a price estimate: one 10 MB attachment shared with 20 recipients can use one 10 MB origin object plus small grants rather than 20 media copies. Twenty complete downloads still transfer 200 MB. References, garbage collection, deletion and backup retention must keep that object available for every entitled account without storing it forever by accident. The original proposed 1 GB/day free upload rate and 7-day file retention would allow roughly 7 GB of active attachments per fully using account, excluding downloads, replicas and backups; those quotas remain unvalidated.

The product promise is recent server recovery plus older-device history transfer, with no permanent old-chat archive on the service. Question 7 confirms 30 days of messages and 7 days of attachments for free server recovery; numeric usage quotas remain to be validated. Disappearing, view-once, deleted or expired content must follow their defined semantics. The archive must not resurrect intentionally expired content. The final composition, restore behavior, metadata exposure and deletion rules require dedicated security review.

### Expanded OpenMLS risk assessment — 2026-09-27

Recommendation: retain OpenMLS as the leading conditional candidate and validate an integration prototype before final adoption. This research does not authorize starting implementation during the interview.

The [SRLabs report, v1.2 dated 11 March 2026](https://blog.openmls.tech/SRL-OpenMLS_security_assurance_assessment.pdf), covers core OpenMLS, traits and basic credentials through an October 2025 revision, excluding crypto/storage providers and sample applications. It found eight issues, including a fixed high-severity truncated-MAC flaw. A low-severity divergence between in-memory and persisted group state after failed writes remained acknowledged; oversized allocation risk was accepted. The audit does not cover SocialHub's archive, device authorization or platform integration. [Maintainer announcement](https://blog.phnx.im/openmls-independent-security-audit/).

Current security baseline for evaluation: **0.9.0 or a later reviewed patched release**, including its crypto/provider dependency graph. The high-severity MAC fix landed earlier in 0.7.2/0.8.0; its exploit conditions are narrower than universal unauthenticated forgery. Two August 2026 pre-authentication denial-of-service flaws were fixed only in 0.9.0, so 0.8.1 is no longer sufficient. A separate historical received-secret persistence bug in 0.7.0 affected forward secrecy and later decryption. Sources: [MAC advisory](https://github.com/openmls/openmls/security/advisories/GHSA-8x3w-qj7j-gqhf), [quadratic decoding](https://github.com/openmls/openmls/security/advisories/GHSA-w62v-gv48-63rh), [decoder panic](https://github.com/openmls/openmls/security/advisories/GHSA-rrmv-c79f-cf5r), [secret persistence](https://github.com/openmls/openmls/security/advisories/GHSA-qr9h-x63w-vqfm).

Adoption gates:

1. One writer per device/group, including browser tabs. Atomically persist MLS state and inbox/outbox progress; persist before sending, retry the same accepted ciphertext, and invalidate/reload mutated memory after failed transactions. Prove crash behavior and avoid restoring stale sending ratchets. [Concurrent-load issue](https://github.com/openmls/openmls/issues/1689).
2. Use durable ordered group commits with conflict rejection/retry; a sender merges its pending commit only after delivery-service acceptance. Configure retained epochs, skipped-message limits, stale-device removal and authenticated rejoin. Dragonfly notifications cannot substitute for the accepted commit log. [Forward-secrecy guidance](https://book.openmls.tech/forward_secrecy.html).
3. Authenticate account/device credentials, roster changes and archive public keys. MLS does not decide which account owns a credential, who may add a device, or how credential-only recovery authorizes fresh membership. [RFC 9750 authentication service](https://www.rfc-editor.org/rfc/rfc9750.html#section-4).
4. Demonstrate CLI, Safari, Firefox, Chromium and native Apple exchanging and restoring the same conversation. The [0.9.0 README](https://github.com/openmls/openmls/blob/openmls-v0.9.0/README.md) lists WASM/iOS as built but unsupported and untested. An older WASM clock issue is a regression-test lead; tagged code now uses `web_time`, so it does not prove current WASM is broken.
5. Bound decoded input sizes, group/device counts, proposals, retries and transfer resources. Open [issue 2224](https://github.com/openmls/openmls/issues/2224) reports quadratic large-group validation; treat it as an implementation risk, not a proven confidentiality breach. Fork repair must authenticate affected membership; decryption failure alone is not proof of a fork. [Fork-resolution guidance](https://book.openmls.tech/user_manual/fork-resolution.html).
6. Version persistent state and test migrations with stored fixtures. [Issue 2220](https://github.com/openmls/openmls/issues/2220) reports migration-test gaps; [0.9.0 changes](https://github.com/openmls/openmls/blob/openmls-v0.9.0/CHANGELOG.md) include storage-format and API changes. Disable unnecessary experimental extensions and secret-debug features. Independent review must cover SocialHub's complete recovery composition.

Wire CoreCrypto offers more existing WASM/Swift/persistence integration, but GPL-3.0 and its [pinned Wire OpenMLS fork](https://github.com/wireapp/core-crypto/blob/main/Cargo.toml) require checking exact patch provenance and suitability. Upstream audit/fix claims do not automatically apply to an arbitrary fork revision.

### Signal comparison and bounded history transfer

Signal's [linked-device design](https://signal.org/blog/a-synchronized-start-for-linked-devices/) describes per-device delivery mailboxes: acknowledgment removes delivered messages; undelivered messages and ordinary encrypted attachments have a 45-day bound. Initial linking transfers a temporary encrypted compressed history archive, with recent attachments referenced rather than copied. Its current optional [Secure Backups](https://support.signal.org/hc/en-us/articles/9708267671322-Signal-Secure-Backups) separately preserve text history and recent media under a user-held 64-character recovery key. Signal login alone does not recover that backup. Do not confuse delivery queues with a recoverable archive or treat older “no cloud backup” documentation as current.

Recommended SocialHub flows:

- New device with all older devices lost: authenticate, locally unwrap credential-protected recovery material, load retained recent messages and available attachments, then enroll fresh live messaging state. Restore persistent contacts/profiles/posts under their separate policies. Requiring an old device or mandatory additional backup secret would violate the latest requirement.
- New device with an older authorized device: restore recent history immediately; request older history from that user's device. The source packages local records and available files into authenticated chunks encrypted to the destination. Relay temporarily through S3, resume interrupted transfer and delete after completion or a proposed short hard expiry (e.g. 24 hours). Do not re-upload the user's complete archive automatically on every login.
- Older device unavailable: show recent history now and a clear older-history transfer state. If every copy of expired content is lost, no architecture can recreate it. Browser storage eviction can destroy the only old copy, so durable native/CLI storage and optional user-controlled exports should be considered.

Archive completeness must work while every recipient device is offline. Candidate composition: the sender creates authenticated encrypted message records and small recovery grants addressed to the eligible accounts' authenticated archive public keys during durable send. Receipt-time backup alone cannot satisfy all-devices-lost recovery for messages no recipient downloaded. This is additional application cryptography outside MLS and requires review. Validate recipient eligibility, archive-generation freshness, sender authenticity, replay/order and operation IDs; the sender knows plaintext already but the service never gains its key. Avoid retaining complete MLS transport secrets for this purpose.

### PostgreSQL, Dragonfly and object storage at the requested scale

Recommended starting topology for thousands to tens of thousands of users: a modular Rust/Axum application with API/WebSocket processes and Rust workers, a durable PostgreSQL primary with tested backups, S3-compatible storage, and Dragonfly for transient acceleration. The former FastAPI implementation supplied the migration reference. Capacity depends on active traffic, group fan-out and media consumption, not registered-account count alone; load testing determines scale-out needs.

| Store | Recommended contents and lifetime |
| --- | --- |
| PostgreSQL | Durable accounts, credential wrappers, device authorization, permitted relationship/routing metadata, public/private post records and feed indexes, event records, encrypted contact records, recent encrypted message bodies/recovery grants, membership commits, inbox/outbox and upload manifests. Chat payload expiry is separate from persistent conversation metadata and bounded protocol logs. |
| S3-compatible storage | Large encrypted attachments from first upload; private thumbnails and original filename metadata are encrypted too. Persistent post/profile/contact media follows its own policy. Temporary older-history transfers have a separate short TTL. Batched recent-history objects are a later measured optimization, not a requirement for each text message. |
| Dragonfly | Presence, typing, expendable read caches, bounded rate counters and realtime wakeups/fan-out. Its loss triggers reconnect/backfill from durable cursors; it never loses the only copy of a message, key grant or job. Security limits must have a conservative outage path, and durable quotas/device revocations remain authoritative elsewhere. |

Do not move all posts and past events to opaque S3 blobs after seven days: they still need feed/event queries, edits, access checks and pagination. Start with indexed PostgreSQL records and keyset pagination; when warranted, date partitions make bulk chat expiry efficient ([PostgreSQL partitioning](https://www.postgresql.org/docs/current/ddl-partitioning.html)). Use connection pooling and a transactional outbox; avoid premature sharding. [Dragonfly](https://www.dragonflydb.io/docs) is an in-memory datastore; using it for wakeups does not establish durable message delivery.

Retention must cover database rows, archive manifests, object versions, abandoned multipart uploads, temporary transfers, logs and disaster-recovery backups. An expired object URL is not deletion. Explicit expiry jobs plus object lifecycle rules provide cleanup defense in depth; define and test maximum backup lag before promising exact erasure timing. Hetzner supports object expiry but has [S3 compatibility differences](https://docs.hetzner.com/storage/object-storage/supported-actions/), including no bucket notifications and restricted version-expiry options; do not make reliable finalization depend on unsupported notifications.

Costs are primarily controlled by media bytes, retention and downloads, not merely moving text from Postgres to S3. The original 1 GB/day free allowance can accumulate about 7 GB per fully using account even with seven-day expiry; 10,000 such accounts would reach about 70 TB before replicas/backups. This is a worst-case quota calculation, not an activity forecast. Quotas need separate validation.

### Private contact-book data

Confirmed addition during question 6: an owner-only encrypted contact book, including imported contacts and entries from external contact QR codes. Store these as account-owned encrypted records with a distinct key scope and opaque record identifiers. They sync/recover across the owner's authorized devices; they are not MLS conversation members, public directory entries or shared private-profile fields.

Client-side import/QR parsing should preserve the actual external identifier without sending the address book to the server in plaintext. A Signal contact QR may encode a username/contact URL rather than a phone number. Linking an entry to a SocialHub account does not share the record or accept a connection. Local encrypted indexes support search/deduplication; contact images use separately encrypted media objects if supported. Formats, merge semantics and permitted metadata remain open.

Question 7 makes persistence explicit: do not expire contact records, contact images or required key wrappers due to inactivity or chat retention. Classify objects by durable purpose and use separate cleanup policies; a photo referenced by a persistent contact/post must not disappear because an unrelated chat attachment expires. User-requested deletion remains a separate lifecycle. A returning user locally unlocks the same durable contact keys without needing an old device in the default recovery mode.

### Private posts: selected envelope architecture

**Confirmed clarification:** generate the user's random account master key once during signup; accepted mutual “we have met” connections exchange separate author-specific met-audience keys. A new post must not create a separate key-grant entry for every connection. The master is never shared with connections or supplied to the backend in plaintext. Public posts remain server-readable. Close friends use a separate author-specific audience key.

**Confirmed — question 9, option B:** use one independently random content key per private post, wrapped once with its author's applicable audience-version key. Store that wrapper as a field in the post record and reuse the durable grants established during connection/version changes. Ordinary publication creates no per-recipient grants. Direct audience encryption below is an unselected comparison. Cipher suite and exact wire format remain subject to review. Question 10 confirms each reply uses its own author-selected audience, public by default; private replies use the same envelope design. Parent readers may see permitted reply metadata without receiving body keys.

#### Signup and connection

```mermaid
flowchart TD
    C[Password or supported passkey PRF] -->|locally unwrap| M[Account master: generated once at signup]
    M -->|protects encrypted vault| V[Own audience keys and private receiving/signing keys]
    V --> A[Alice met key M1]
    V --> F[Alice close-friend key C1]
    A -->|after mutual consent: encrypt to Bob's authenticated public key| G[Durable encrypted grant for Bob]
    G -->|Bob unlocks his receiving key locally| B[Bob obtains Alice M1]
```

Bob reciprocally grants his own met-audience key to Alice. Each author has their own key; this is not a common key for the entire network or a pairwise chat key. A candidate building block for recipient encryption is [HPKE](https://www.rfc-editor.org/rfc/rfc9180.html), with separately authenticated identity, consent, signatures and replay protection. Never exchange account master keys, private receiving keys or signing keys. QR verification and remote-profile requests use the same consent/grant boundary.

Credential-specific wrappers unlock the same randomly generated master across devices. Password changes and new passkeys update wrappers, not the data-key identity. Never generate a replacement master merely because login, PRF or a historical-key fetch fails. Deliberate recovery from compromise is a separate migration operation. Existing posts, recipient grants, old audience versions and owner recovery copies are durable; reading already granted posts requires no online author.

#### A: direct audience encryption — unselected comparison

```mermaid
flowchart LR
    M[Alice met key M1] --> E[Encrypt signed post with AEAD]
    P[Post plaintext] --> E
    E --> S[Store one ciphertext record]
    S --> D[Bob decrypts with Alice M1]
```

This has the fewest encryption steps. Every object/revision still needs an appropriate nonce and authenticated context. Selective reporting can disclose verified signed plaintext; it must never disclose M1. Media can use separately scoped keys. Direct encryption is a valid simpler choice, not inherently insecure.

#### B: one post key and one audience wrapper — selected

```mermaid
flowchart LR
    K[Generate random post key P1] --> E[Encrypt signed post and scoped media]
    E --> S[One post record: ciphertext plus wrapped P1]
    K --> W[Encrypt P1 once]
    M[Alice met key M1] --> W
    W --> S
    S --> R[Bob uses cached M1 to unwrap P1]
    R --> D[Decrypt post; fetch/decrypt media as needed]
```

| Property | A: direct | B: one wrapped post key |
| --- | --- | --- |
| New per-recipient entries per ordinary post | None | None |
| Additional stored key wrapper per post | None | One field, independent of reader count |
| Extra local work | None for key wrapping | One small symmetric wrap/unwrap |
| Selective report | Signed plaintext, or separately scoped object design | Can disclose only the selected post key/content and signed context |
| Changing the wrapping layer while retaining payload bytes | Requires a different construction or payload re-encryption | Rewrap the existing post key, subject to authorization |
| Audience-key compromise | Exposes obtainable content under that version | Exposes obtainable content and post-key wrappers under that version |

B is selected for bounded disclosure and media/key-management flexibility at small fixed cost. It does not inherently strengthen protection against audience-key compromise, provide archival forward secrecy, or solve comment permissions. Rewrapping a previously released key cannot revoke old readers; narrowing access to new revisions requires fresh keys/content and cannot retract copies. Both approaches need independent author signatures because any reader holding a symmetric audience key can otherwise forge ciphertext. A selective report needs verifiable author/content binding and sufficient context, not just an unverified plaintext claim.

Illustrative wrapper size with AES-GCM: a 32-byte post key + 12-byte nonce + 16-byte tag = **60 binary bytes per post**, before IDs, encoding and database overhead ([AEAD parameters](https://www.rfc-editor.org/rfc/rfc5116.html#section-5.1)). One million wrappers are about 60 MB raw; this is a calculation, not a measured database budget. The payload's own nonce/tag are additional and needed in both designs. Cipher suite and nonce policy are not selected by this illustration.

For an unchanged 100-reader audience and 1,000 posts: **100 durable recipient-audience grants + 1,000 post records**. B adds one wrapper field to each record, not 100,000 grants. Overall key/data growth is O(posts + recipient–audience-version grants), excluding media, indexes and replicas. Each removal or future-only admission can require new grants to all remaining/current readers. Membership churn remains an actual cost to measure.

Candidate schema: `posts` stores opaque IDs, parent/root references, author, revision, audience-version reference, ciphertext/nonce, signature and media manifest; B adds `wrapped_post_key` and its wrapping nonce/context. Separate `audience_epochs` and `audience_key_grants` persist one grant per authorized recipient/version. Private media stays encrypted under opaque S3 object names, with purpose-separated object keys where useful; post records remain in PostgreSQL. The server has no plaintext key needed to decrypt those objects. Required private-media analysis remains a separately disclosed plaintext-processing step, never a reason to send account/audience keys to a scanner.

#### Rotation, history and reliable feed loading

The master remains stable during ordinary account use; audience keys have independently random versions. Do not derive future audience secrets from a version an excluded reader knows.

| Event | Audience-key behavior |
| --- | --- |
| New met connection, history enabled (default) | Grant permitted old versions and the current version |
| New met connection, history disabled | Fresh version for the entire current audience; withhold old versions from the newcomer |
| Removal/block | Fresh met version excluding that person; also rotate close-friend access if applicable |
| Close-friend demotion | Fresh close-friend version; met access can continue |
| Audience-key compromise | Replace affected audience versions and compromised wrapping authority as needed |

Example: Alice publishes under M1; Bob joins with history enabled and gets M1. Carol joins with history disabled, so all current readers get M2, but Carol never gets M1. Removing Bob creates M3 for the remaining readers. Bob may retain M1/M2 and copies of older content. Historical access on close-friend promotion remains a separate open decision. Recommend setting changes affect subsequent admissions, not silently erase/backfill prior access.

Serialize membership/publication decisions against accepted versions, reject stale writes, and persist complete ciphertext/key state before publishing notifications through a durable outbox. Retry safely with fresh keys/nonces where required. AEAD context and signatures bind protocol version, author, audience version, post/parent/root, revision and object purpose. Nonces must remain safe across devices and retries, including the shared wrapping key in B; separate post keys do not remove this requirement. Keep canonical, versioned serialization and independent author signing authority. Transactions do not alone protect against a malicious server hiding revocations; authenticity, freshness and rollback assumptions need review.

On feed loading, authorize/page posts, batch the distinct missing audience grants and return B's wrapper with each post. Cache audience versions across pages; no requirement to download every contact's keys at login or issue one request per post. Missing cache state means pending synchronization, not automatic denial. Protect durable caches with the account vault and isolate accounts/versions. Feed delivery is not the entitlement store. Dragonfly may cache routing/presence but cannot be the only copy of grants, epochs or publication state.

A credential-unlocked new device restores its private receiving key, fetches authorized durable grants, then reads posts without an author device. Creating new grants or rotating an audience still requires authorized key-bearing client participation or safely prepared packages; an offline author can leave new sharing explicitly pending. A ciphertext-only server cannot invent grants. The proposed chronological feed uses backend-visible author/time/access-routing metadata; that question remains open.

#### Replies: independent body encryption and visible activity metadata

**Confirmed — question 10:** every reply chooses its own author's public/met/close-friend audience. Public is the requested default, and a public reply beneath a private post is allowed. Private replies each have an independent random content key wrapped once under their own author's selected audience version. Never wrap Bob's private reply key under Alice's audience merely because he replies to her. No per-post-recipient key entries are needed.

**Confirmed follow-up:** someone authorized to read the parent may see a reply notice containing the commenter's public username and timestamp even if they cannot read the reply. Someone unable to read the parent gets no such notice. Public identity does not grant private-profile access. This deliberately reveals participation/time to the parent's readers and replaces the previous requirement to hide inaccessible replies completely.

```mermaid
flowchart TD
    J[James opens Alice's met-only post] --> A[James has Alice's eligible audience key]
    A --> R[Read Alice's post and permitted reply notices]
    R --> B{Bob's reply audience}
    B -->|People Bob has met; James has not| N[Public username and timestamp only]
    B -->|Public| P[Read reply and Bob's public profile]
    B -->|Private; James has eligible Bob key| D[Unwrap Bob's reply key and decrypt]
```

| Record part | Storage/visibility recommendation |
| --- | --- |
| Reply notice | Server-readable opaque author/parent/reply references and accepted timestamp; resolve only the public username; return only after parent-read authorization |
| Private reply body/media manifest | Ciphertext plus one post-key wrapper under Bob's applicable audience version; never send plaintext previews to notice-only readers |
| Public reply body | Server-readable; no private content key required; goes through applicable public-post processing |
| Private profile/contact data | Separate authorization/key scope; never included simply because someone reads a reply or sees its notice |

James can read Alice's root with Alice's key, but cannot unwrap Bob's reply key without an eligible Bob audience key, even if he obtains the reply ciphertext/wrapper. Verify that property by giving a test client the actual ciphertext, not merely observing an HTTP denial. Normal notice-only responses need not include large ciphertext/media or wrappers. Body access remains protected by encryption while notice visibility uses service authorization. The server consequently observes at least this routing/activity metadata; broader graph retention policy remains open.

Authenticate clear header fields independently so notice-only clients can verify authorship without a body key; bind author, opaque post/parent/root IDs, revision and payload digest to the author's signing authority. Resolve mutable public usernames via the authenticated public account record. Define a trustworthy accepted timestamp separately from an untrusted client clock. A signature never grants content access. Bind the canonical header/context into payload AEAD as well; [AEAD associated data](https://www.rfc-editor.org/rfc/rfc5116.html#section-2.1) can be authenticated without being encrypted, but only readers with the symmetric key can perform that AEAD verification. The exact signed header/receipt format still needs protocol review.

This is not cryptographic ancestor-audience intersection. An eligible Bob-only reader can decrypt Bob's private reply if its ciphertext is obtained, but never obtains Alice's root key through Bob's reply. The confirmed parent-read notice gate protects normal discussion metadata delivery; it cannot change who possesses Bob's audience key. Public reply plaintext may reveal private context if its author includes it. Recommend a clear public-audience indicator and no automatic private-parent quotations/previews, without silently changing the user-requested public default. No construction prevents authorized users deliberately sharing copied plaintext or keys.

### Unified posts, replies and feed eligibility — question 10 confirmed

Recommend one Post entity with `parent_id = null` for roots, an immediate parent for replies, and an immutable `root_id`. Each private record has its own selected content key and author-audience wrapper; public records are server-readable. The UI can call replies comments. Shared schema does not decide comment billing, write permissions or moderation authority.

Thread reads separate notice eligibility from body eligibility. First establish access to the parent; then return authorized reply notices, adding a body only when its own visibility permits. A missing local key for an entitled account is a synchronization state, not evidence that the person lacks permission. Fetch missing eligible audience grants in batches; otherwise render the intended notice. No automatic friend request, profile grant or inferred close-friend label follows from a notice.

For feed routing, preserve the parent-read gate for private-thread activity and authorized context. Recommend applying the same checks to notifications, profile activity, search, links and counts so an outsider cannot reconstruct the private discussion through another surface. Exact standalone discoverability/direct retrieval of a public reply under a private parent remains to be finalized: server-readable body does not itself authorize disclosure of private parent content or thread metadata. Nested parent-chain behavior when an intermediate reply is unreadable, deleted-parent tombstones, block rules, ordering and depth/rate limits remain bounded follow-ups before post release. Do not automatically resurrect deleted context or widen child visibility.

Use bounded database queries over parent/root, author and chronological indexes; avoid one recursive lookup or key fetch per item. Validate parent/root consistency, reject cycles/reparenting and bind references in signatures/encryption context. Notices are a projection of existing post records, not one materialized row per reader. Existing O(posts + recipient–audience-version grants) key growth is unchanged. Persist one copy of each reply/header and keep Dragonfly caches rebuildable.

### Chat attachment expiry and optional re-transfer

The user suggests deleting after receipt and re-uploading for later recipients. Recommendation: retain the accepted seven-day origin window, independent of delivery ACKs, because new devices/lost devices must recover during it without peers online. A receipt must mean durable, integrity-checked local storage, not simply receiving a download response; even a valid receipt says nothing about future device loss or storage eviction. Deleting after all current devices ACK still weakens future-device recovery.

After the origin window, an authorized surviving device may offer a best-effort encrypted re-transfer. Start with the user's own devices; peer-assisted recovery is additional scope. A late existing group member/device is different from a newly added account: current membership alone must not grant pre-join messages/files. Any exception requires explicit history sharing with fresh authenticated grants.

Candidate safe re-transfer: preserve original authenticated ciphertext where available, bind its digest/size/object/message/revision to an authenticated manifest, and authorize a short-lived request for the entitled destination account/device. Use a fresh opaque relay ID and, if needed, an outer destination-specific encryption layer. A device retaining only plaintext needs a separately specified authenticated re-encryption flow; do not assume every cache retained original ciphertext. Verify content integrity on the destination, reject replay/mixed manifests, bound concurrent jobs/bytes/retries and clean expired or abandoned transfers. Metadata such as original filename remains encrypted.

Exclude view-once, intentionally deleted or expired disappearing content. Ordinary server-retention expiry differs from user-intended content expiry: the former may allow a user-approved transfer from their surviving local copy. Respect removal/block policy, uploader consent, bandwidth/battery preferences and original historical entitlement. Repeated requests must not turn the relay into indefinite cloud storage or an amplification/download endpoint. If no authorized device has the data, show unavailability honestly.

## Candidate responsibility split

This is an initial proposal for discussion, not an agreed architecture:

- Clients own private-content encryption/decryption and the relevant local key material.
- The API authenticates clients and checks server-visible authorization; private content delivery handles ciphertext and explicitly permitted metadata.
- PostgreSQL owns durable records such as account state, accepted relationships, message/post envelopes, and entitlement state, subject to the agreed metadata privacy boundary.
- Dragonfly accelerates operations or holds expendable transient state. Which features fail open, fail closed, or recover after its loss remains to be designed.
- Object storage holds media objects, with E2EE ciphertext for private media and a separate processing policy for public media.
- Workers handle agreed asynchronous tasks with an explicit persistence and retry model. They do not receive blanket access to private plaintext.

A candidate record list is not a final schema. In particular, do not assume that a server-readable social graph or audience list is acceptable until the privacy boundary is agreed.

## Data flow boundaries to resolve

- Signup, login, account switching, subscription state, and device enrollment.
- Connection invitations, acceptance, QR/in-person confirmation, and key exchange.
- One-to-one and group message submission, encrypted attachments, offline delivery, and reconnect.
- Private profile sharing, private post audiences, and chronological feed pagination.
- Server-readable public content, moderation state, and publishing.
- Explicit private-content report submission and evidence processing.
- Retention, deletion, disconnect/block operations, and effects on already delivered content.

## OpenMates reference

Reference location: `/home/superdev/projects/OpenMates` (the existing directory uses capitals). User authorized read-only architectural comparison in the answer to question 1. The bounded source review was completed on 2026-09-27 against the local working tree; the repository reported HEAD `f4882d4ab`. File line numbers may change as OpenMates develops.

Scope: identify useful client-side encryption, key-storage, recovery, and synchronization patterns, and explicitly identify any server decryption paths. This is not a security audit or an instruction to modify OpenMates. No OpenMates dependency or architecture is adopted by default.

### Observed client and storage patterns

- The web client generates a per-chat key and encrypts message fields locally: [MessageEncryptor.ts](/home/superdev/projects/OpenMates/frontend/packages/ui/src/services/encryption/MessageEncryptor.ts:104).
- Chat keys are wrapped using the account master key, then the wrapped value is stored/synchronized: [MetadataEncryptor.ts](/home/superdev/projects/OpenMates/frontend/packages/ui/src/services/encryption/MetadataEncryptor.ts:117) and [ChatKeyManager.ts](/home/superdev/projects/OpenMates/frontend/packages/ui/src/services/encryption/ChatKeyManager.ts:640).
- The durable chat-message path requires client-encrypted content and rejects Vault ciphertext: [chat_methods.py](/home/superdev/projects/OpenMates/backend/core/api/app/services/directus/chat_methods.py:778).
- The CLI unwraps the chat key locally using its master key, then decrypts content: [sdk.ts](/home/superdev/projects/OpenMates/frontend/packages/openmates-cli/src/sdk.ts:849).
- Key-wrapper records separate content keys from how an account/context accesses them, and include an epoch field for team-key rotation: [chat_key_wrappers.yml](/home/superdev/projects/OpenMates/backend/core/directus/schemas/chat_key_wrappers.yml:1). The inspected CLI path selects the master-key wrapper; this generalized schema does not establish a complete multi-user E2EE implementation: [sdk.ts](/home/superdev/projects/OpenMates/frontend/packages/openmates-cli/src/sdk.ts:919).

### Observed server access: unsuitable for SocialHub private-content delivery

- The active AI flow receives message content in plaintext and encrypts it into a server-controlled Vault cache: [message_received_handler.py](/home/superdev/projects/OpenMates/backend/core/api/app/routes/handlers/websocket_handlers/message_received_handler.py:1121).
- The same flow can decrypt cached history for inference using its Vault authority: [history handling](/home/superdev/projects/OpenMates/backend/core/api/app/routes/handlers/websocket_handlers/message_received_handler.py:1589). The server does not need the client's master key when plaintext is supplied for processing through a separate path.
- The upload service creates file keys in server memory, with a separate core API path able to Vault-wrap them for later server access: [file_encryption.py](/home/superdev/projects/OpenMates/backend/upload/services/file_encryption.py:1).
- OpenMates' own [security architecture](/home/superdev/projects/OpenMates/docs/architecture/core/security.md:49) explicitly describes this as client-side encryption rather than end-to-end encryption.

Useful inspiration is the separation of encrypted content, wrapped keys, and local decryption, including a working CLI client. SocialHub still needs its own agreed recipient/device trust model and reviewed multi-user cryptographic design. Adopting the server plaintext submission, server-decryptable cache, or server-generated private-media key paths would conflict with its stated private-content boundary.

### Shared-chat review requested in question 5

Observed read-only on 2026-09-27, local HEAD `f4882d4ab9ca`:

- Long share links contain a blob carrying the original chat key, not a new per-recipient content key: [ChatSettingsShareSection.svelte](/home/superdev/projects/OpenMates/frontend/packages/ui/src/components/chats/ChatSettingsShareSection.svelte:120), [shareEncryption.ts](/home/superdev/projects/OpenMates/frontend/packages/ui/src/services/shareEncryption.ts:277), [CLI sdk.ts](/home/superdev/projects/OpenMates/frontend/packages/openmates-cli/src/sdk.ts:2507).
- A fresh short-link key encrypts the long URL. The server stores that ciphertext under a token; the fragment carries the short-link key: [shortUrlEncryption.ts](/home/superdev/projects/OpenMates/frontend/packages/ui/src/services/shortUrlEncryption.ts:53), [share.py](/home/superdev/projects/OpenMates/backend/core/api/app/routes/share.py:1339). This wraps the URL, not freshly re-encrypted chat content.
- Browser code resolves the link locally: [short-link route](/home/superdev/projects/OpenMates/frontend/apps/web_app/src/routes/s/+page.svelte:28). When a chat is shared, the ciphertext endpoint has no per-recipient approval binding: [share.py](/home/superdev/projects/OpenMates/backend/core/api/app/routes/share.py:313). A full-link holder can decrypt obtainable content under that chat key, including later content encrypted under it.
- Unsharing blocks later service access and revokes short links: [share.py](/home/superdev/projects/OpenMates/backend/core/api/app/routes/share.py:878). It cannot erase keys/content retained by viewers; the client persists the shared key for later use: [sharedChatKeyStorage.ts](/home/superdev/projects/OpenMates/frontend/packages/ui/src/services/sharedChatKeyStorage.ts:15).

Conclusion: this implements access for link holders, not SocialHub's confirmed recipient-bound consent model. Preserve encrypted key envelopes as a useful concept, but keep reusable chat/profile/post decryption authority out of invitations. Server-side access gates and expiry alone do not cryptographically bind a released key to the approved recipient.

### CLI pairing review requested during question 6

**Current-tree correction, 2026-10-11:** The 2026-09-27 findings below describe the old v1 OpenMates pairing implementation, not its current v2 route. Read-only inspection of the present local OpenMates tree found `auth_pair.py` retires v1 (HTTP 426), while [auth_pair_v2.py](/home/superdev/projects/OpenMates/backend/core/api/app/routes/auth_routes/auth_pair_v2.py:1) relays PAKE messages and an encrypted bundle without the plaintext PIN. The [shared pairing-crypto package](/home/superdev/projects/OpenMates/frontend/packages/pairing-crypto/src/index.ts:1) uses `@serenity-kit/opaque`, account/request/recipient context binding and an Argon2id key-stretching function; [browser approval](/home/superdev/projects/OpenMates/frontend/packages/ui/src/components/settings/security/SettingsSessionsConfirmPair.svelte:1) only exports/encrypts the master after the local final proof. This source review corrects the historical description, but is not an independent audit or proof of deployed behavior. Reuse the UX, context-binding, single-use relay and durability test ideas after protocol review; SocialHub already has a different recipient-public-key pairing prototype. Do not import an OpenMates protocol solely because it exists.

**Historical 2026-09-27 v1 evidence, retained for provenance:**

Read-only source review on 2026-09-27:

- The CLI creates a pairing request, displays a QR/browser link, waits for approval and completes login: [client.ts](/home/superdev/projects/OpenMates/frontend/packages/openmates-cli/src/client.ts:4267).
- The approving browser bundles login material with its exported account master key: [SettingsSessionsConfirmPair.svelte](/home/superdev/projects/OpenMates/frontend/packages/ui/src/components/settings/security/SettingsSessionsConfirmPair.svelte:292). The imported master key lets the CLI unwrap per-chat keys after syncing encrypted history: [client.ts history handling](/home/superdev/projects/OpenMates/frontend/packages/openmates-cli/src/client.ts:4693).
- A material limit for reuse: the transfer key is derived from the short PIN and pairing token, while the backend stores the plaintext PIN alongside ciphertext and knows that token: [derivation](/home/superdev/projects/OpenMates/frontend/packages/ui/src/components/settings/security/SettingsSessionsConfirmPair.svelte:264), [backend pairing](/home/superdev/projects/OpenMates/backend/core/api/app/routes/auth_routes/auth_pair.py:312). The service therefore possesses the inputs needed to decrypt this transfer despite a source comment saying otherwise. This finding concerns the reviewed implementation, not an observed compromise.

Copy the approved-device UX and encrypted-history restoration concept, but provision SocialHub keys to an authenticated new-device key using a reviewed pairing construction whose decryption secret is unavailable to the service. Do not carry over the server-known PIN wrapping, shared live protocol state, or plaintext CLI key-storage fallback. OpenMates was not modified.

### Credential recovery and reliability reuse — expanded source review

Password signup creates a random master key and stores a client-encrypted wrapper; a fresh browser can unwrap it with the existing password without another device. Passkeys use a separate HKDF(PRF output, account salt) wrapper per credential. Reuse these patterns and compatible primitives after review, not the entire authentication system unchanged. A passkey must remain available with compatible PRF output and RP ID; a new unrelated passkey does not decrypt an old credential's wrapper. Sources: [password signup](/home/superdev/projects/OpenMates/frontend/packages/ui/src/components/signup/steps/password/PasswordBottomContent.svelte:132), [crypto service](/home/superdev/projects/OpenMates/frontend/packages/ui/src/services/cryptoService.ts:384), [passkey login](/home/superdev/projects/OpenMates/frontend/packages/ui/src/components/Login.svelte:899). Verify paths on reuse as the reference tree changes.

Useful safeguards observed:

- The current CLI storage path distinguishes a working OS keyring from an owner-only file and refuses to silently replace an unavailable keyring-backed entry: [keychain.ts](/home/superdev/projects/OpenMates/frontend/packages/openmates-cli/src/keychain.ts:44), [storage.ts](/home/superdev/projects/OpenMates/frontend/packages/openmates-cli/src/storage.ts:365). SocialHub should use a reviewed keyring/passphrase storage policy rather than depending on filesystem permissions alone.
- Await IndexedDB transaction completion before declaring durable master-key storage; distinguish memory-only sessions. [cryptoKeyStorage.ts](/home/superdev/projects/OpenMates/frontend/packages/ui/src/services/cryptoKeyStorage.ts:120).
- Deduplicate key loads, never create replacement keys merely because loading fails, queue operations awaiting keys, and retry through explicit key-ready/reload states. [ChatKeyManager.ts](/home/superdev/projects/OpenMates/frontend/packages/ui/src/services/encryption/ChatKeyManager.ts:607).
- Detect conflicting key replacements, retain candidate wrappers for controlled repair, coordinate browser tabs and avoid clearing keys mid-operation. [Key safeguards](/home/superdev/projects/OpenMates/frontend/packages/ui/src/services/encryption/ChatKeyManager.ts:1018).
- Test independent browser sessions, key-wrapper migrations, corruption, readiness and retry behavior. These are useful regression patterns, not evidence that an MLS implementation is already covered.

Limits found: inbound `key_received` acknowledgment can occur after memory caching but before guaranteed IndexedDB persistence; some generic/null errors blur missing keys and corrupt wrappers; Web Lock timeout can fall back to unlocked creation. SocialHub should require persist-before-acknowledge, structured recoverable error states and serialized cryptographic writes without an unlocked fallback. Do not import wrapper trial/replacement logic into a live ratchet without protocol-specific review. [Acknowledgment path](/home/superdev/projects/OpenMates/frontend/packages/ui/src/services/encryption/ChatKeyManager.ts:963).

The earlier separate OpenMates [pairing-security handoff](../handoffs/openmates-cli-pairing-security.md) records the v1 finding and suggested fix/tests. It is historical; current v2 must be assessed on its own merits. No actual production compromise was established by either source review.

### Upload reuse and privacy boundary — expanded source review

OpenMates client image helpers resize to a 1280-pixel bound and re-encode, but SVGs bypass processing and resize failure falls back to uploading the source. SocialHub can reuse transformation logic after adding explicit orientation handling, metadata stripping, safe format handling and controlled failure behavior. Generate private thumbnails locally and encrypt them too. [imageHelpers.ts](/home/superdev/projects/OpenMates/frontend/packages/ui/src/components/enter_message/utils/imageHelpers.ts:23).

The OpenMates upload path receives plaintext, scans it, generates encryption keys on the server and permits later backend decryption. Its object keys omit filenames but contain identifiers/content hashes, and original filenames appear in other metadata/log paths. Copying that path would not satisfy SocialHub E2EE. [Upload route](/home/superdev/projects/OpenMates/backend/upload/routes/upload_route.py:700), [file encryption](/home/superdev/projects/OpenMates/backend/upload/services/file_encryption.py:44), [object keys](/home/superdev/projects/OpenMates/backend/upload/s3_keys.py:10).

Current SocialHub split, updated by the question 7 follow-up:

- Private chats/contact media/meeting photos: client transformation, client-generated file keys, authenticated encryption, opaque random object IDs, encrypted original filename/MIME metadata, and keys granted only to intended recipients/owner devices. No automatic content scans. The upload service enforces authorization, size/quota and lifecycle without plaintext access.
- Public media: separate isolated plaintext processing service/quarantine, malware and moderation checks, transformed publication assets, short-lived intermediates and durable publication status. Scanner outage leaves publication pending rather than declaring unscanned content safe. Reuse the isolation concept, not shared private-content key authority.
- Private-post images/videos: the user requires AI detection/labels, so the selected media is disclosed to the analysis processor. Recommend preparing the exact rendition locally, obtaining an authenticated result, then encrypting it locally with a media-only key. Recipients verify the result's scoped digest against decrypted media before display; unscanned or mismatched material is withheld by conforming clients. This does not let the ciphertext-only server prove plaintext correspondence. Private text/captions and audience keys never enter the scan. Recommend safety checks on the same disclosed media too, with exact policy still open.
- Private-face verification: explicit narrowly scoped disclosure to named processors, with a separate lifecycle and attestation tied to the checked image; the profile distribution copy remains client-encrypted. Exact disclosure/retention and anti-substitution policy remain open.
- Manual chat AI scan: an explicit action decrypts and discloses only the selected image/video. Use a separate authorized job, account budget and private result; do not send the conversation, its keys or unrelated attachments. Provider keys stay on the service; never put paid API credentials in clients.

Isolation reduces damage from a processing compromise; it does not hide plaintext from the scanner. Upload frameworks may spool large multipart bodies to local disk even if the scanning code streams in memory, so define encrypted/ephemeral temporary storage and crash cleanup for public/verification processing. Do not promise server scanning of ordinary E2EE files without revising the privacy claim.

Analysis receipts need an authenticated binding to the exact rendition, object/post revision, digest, policy/model version and result. A hash of plaintext plus a client-asserted ciphertext hash does not prove they correspond. Hide scoped content digests inside encrypted manifests where possible, avoid global deduplication hashes and verify provider callbacks/job ownership before signing results. Video streaming needs an explicit integrity/receipt-validation strategy; do not silently display an unverified stream while promising full pre-display verification.

Configure provider retention/locations deliberately. Sightengine [normally deletes inputs after processing](https://sightengine.com/faq/data-retention-after-processing), but Upload API retention can reach 14 days and other optional features retain files longer. Its [default locations](https://sightengine.com/faq/data-processing-location) include EU/Canada/US, with region selection on Enterprise. Required AI scans have uncertain results and variable frame/model costs; usage limits must be specified independently from raw upload-byte quotas. See [trust/moderation](trust-moderation.md#decisions-still-required).

## Operational questions

Expected initial scale, deployment environment, database durability/backup goals, encryption metadata retention, observability boundaries, and failure recovery are unconfirmed. Proposed upload limits and subscription prices are product hypotheses, not capacity inputs already validated by measurement.

See [API and clients](api-clients.md), [security and privacy](security-privacy.md), and [delivery and testing](delivery-testing.md) for related unresolved contracts.
