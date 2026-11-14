# Delivery and testing

Status: the ten-question interview is complete. The selected design and remaining release decisions are documented. The implementation/testing sequence below is a recommendation; current code, benchmarks and test evidence are tracked separately in the [implementation plan](../implementation-plan.md).

**2026-10-24 stack decision:** Rust backend/workers/CLI and shared client core, browser-rendered static React/TypeScript/Vite, and SwiftUI on iOS/iPadOS/macOS/watchOS. No SSR, production Node application server or Python in the target application/tooling. The backend/worker/CLI and shared native client workflows have been ported to Rust; [migration evidence](../reports/rust-migration.md) records executable checks. The [Rust decision and migration plan](../reports/rust-stack-evaluation.md) supersedes the former FastAPI recommendation and Rust UI framework evaluation. Product proposals in the 2026-10-11 mindmap remain separate from confirmed v1.

The user authorized the backend/CLI Rust migration alongside their independent UI review. Preserve CLI acceptance coverage, encrypted-data contracts and failure/recovery scenarios. Connecting the React UI to the portable core and building production Apple adapters remain separate integration work.

Include Watch dependency/Swift-binding builds and physical-device persistence/lifecycle checks early. Native/WASM crypto already exists, but the macOS/iOS-simulator spike does not validate watchOS. Watch independent-versus-companion mode and supported hardware are open. Test resumable bounded sync rather than assume permanent background execution.

## Confirmed process

1. Ask ten clarification questions, one at a time, with examples and a recommendation for each, waiting for each answer.
2. Update the affected specification files after each answer and before the next question.
3. After answer 10, recommend concrete implementation and testing next steps.
4. Implement/test v1 capabilities through the backend and CLI first; web and native Apple clients follow once the UI is more concrete.

Question 1 confirmed this eight-file specification structure and authorized the OpenMates reference review. Question 2 confirmed option A: accounts, connections, encrypted private profiles, one-to-one/group chats, private text posts, and a chronological feed. See [decision log](README.md#interview-and-decision-log).

The user emphasized that implementation must wait for clarification of the Posts workspace, who may view/decrypt which posts, “we have met” connections, security tradeoffs, and feed generation. Question 3 establishes that community mentions cannot widen the selected audience; question 4 excludes communities from v1. Preserve this boundary without requiring full community architecture before v1. The interview and core prototype have since been completed; the original staging below remains historical acceptance guidance, with current progress and recommendations in the [implementation plan](../implementation-plan.md).

## Recommended implementation and testing sequence after question 10

Use small, measurable cross-client slices and explicit contracts. The selected production application is a modular Rust/Axum service with Rust workers, PostgreSQL durable state through SQLx, S3-compatible encrypted media and Dragonfly only for rebuildable cache/presence/rate-limit data. The Rust API replaces the earlier FastAPI prototype. Exact deployment, billing and outstanding wire-format details remain open; the selected rendering policy is static browser UI without SSR.

```mermaid
flowchart TD
    A[1. Compare OpenMLS and mls-rs in one harness] --> B[2. Accounts, recovery, contacts and connections]
    B --> C[3. Direct/group chat through CLI and minimal web]
    C --> D[4. Posts, reply notices and chronological feed]
    D --> E[5. Post media/moderation, Events and v1 entitlements]
    E --> F[6. Native/polished clients and release validation]
```

| Increment | Concrete deliverable | Required evidence before advancing |
| --- | --- | --- |
| 1. Crypto and persistence harness | Two chat-library adapters to the same transport/storage/rolling-archive contracts; real CLI and minimal browser peers, with an early native Apple compatibility check | Compare persistence, restart, offline catch-up, reordered/duplicate delivery, membership races and storage-failure injection. Neither adapter may silently replace missing keys. Pin reviewed versions after checking current advisories; select only a candidate passing the same tests. |
| 2. Account foundation and People | Random master once at signup; password/PRF wrappers, explicit unavailable-PRF fallback, secure device pairing, optional OTP guidance, durable owner-only contact import/book; mutually accepted met connections and identity verification | A fresh device with retained credentials restores the same vault after all old devices are lost. Test password/passkey changes, interrupted writes, multi-account isolation, QR replay/key substitution, public/private profile separation and historical audience grants. Resolve face-photo processing boundary and use real profile checks before calling profile completion validated. |
| 3. Chat core | Backend/CLI direct and group messaging with minimal web login/send/receive; durable outbox and 30-day message/7-day attachment recovery; older-history relay from surviving devices | Restart database/client/worker, lose Dragonfly, interrupt sends/transfers, remove devices/members and exercise concurrent tabs. Verify durable-before-ack behavior, bounded expiry, credential-based recent-history restoration, no restored stale sending state and no automatic chat scanning. |
| 4. Private/public text posts and feed | Selected per-post key wrapper, persistent author-audience grants, current/history version rules, public-by-default independent replies, authorized username/time notices, cursor pagination | James sees Alice and Bob's restricted notice; actual Bob ciphertext remains unreadable with Alice's keys. A public Bob reply is readable without private-profile exposure. Outsiders receive no parent-thread notices. Validate history-on/off joins, removals, signatures, pending versus denied states and no per-post recipient fan-out. Public text needs the agreed processing checks before real publishing. |
| 5. Complete v1 CLI capabilities | Client media optimization/encrypted S3 storage, scoped upload/analysis/report jobs, real public/private media processing, basic Events and subscription/usage rules | Validate exact-rendition scan receipts, processor disclosure boundaries, outage/retry/orphan cleanup and quota accounting. Test event access/attendance and paid/free gates after those policies are finalized. Measure storage/egress/database/backup costs against realistic usage; do not adopt original GB quotas as an unmeasured budget. |
| 6. Product clients and release gate | Reuse the same tested API/crypto in wireframe-driven web and native Apple UI; operational backups/restores, observability and deployment configuration | Shared cross-client fixtures, browser/native end-to-end journeys, load/error-recovery tests and independent review of key exchange/recovery/publication boundaries. Complete moderation/report/appeal procedures and operational acceptance before public launch. |

The minimal web client is a crypto/login/synchronization test surface and can precede finished wireframes. The OpenMLS/mls-rs harness and shared contract work are the first implementation recommendation; this document does not choose a winner or promise a schedule. Reuse reviewed OpenMates patterns without copying its identified CLI pairing weakness or changing OpenMates in this project.

Tracked test fixtures should include Alice/Bob/James and an outsider; history-enabled and future-only connections; separate met/close circles; several devices for one account; missing versus corrupted key state; retained versus expired chat attachments; and a media-processing outage. Record reproducible commands, dependency pins, environments, p50/p95 timings, bytes and durable row/grant counts. Application and browser tests have run on the existing prototype and separate UI demo; see the implementation plan for actual evidence. Rust and Node/Playwright replacements now exercise those scenarios; current migration results are recorded separately from historical prototype results.

## Confirmed scope and delivery order — question 4

Retain the core backend/CLI prototype as the first increment toward v1. V1 includes account setup with Sightengine/LLM profile-image validation, People, public/private Posts, one-to-one/group Chats, and basic Events. Communities are excluded and may be considered later.

The user's emphasis is completing the v1 implementation through the CLI first. Validation and Events must therefore be included in that CLI delivery, even if they follow the earliest private-social increment. Web and native Apple clients come later once the UI is more concrete; the architecture and API contracts must support those clients from the outset.

Example v1 acceptance journey: validated signup, confirm a met connection, publish a private post, use a group chat, and create or join an event. Photo-validation privacy, connection proof, post history/revocation, feed delivery and event visibility still need concrete decisions before their checks can be written.

## Proposed staging of moderation, account/chat and post work

The latest user asks whether moderation/AI/post-processing should be clarified now or after account and direct/group chat implementation/testing through CLI and web. Recommend defining the architecture-affecting boundaries now, then implementing the account/chat core before the full post-processing pipeline. The interview is complete. This sequencing establishes processing/privacy contracts early, then develops detailed post moderation after the account/chat core and before affected publishing/enforcement.

1. Before foundational implementation, settle a small processing contract: which surfaces may disclose plaintext to which processor; which checks block publication/profile completion; the distinction between processing status, safety decision and AI label; binding results to exact final renditions/revisions; retry/idempotency, quota charging, temporary-file cleanup and required-scan outage behavior. Do not tie ordinary encrypted chat delivery to a scanner.
2. Build/test identity, account vault/recovery, device pairing, connections and direct/group chat through CLI plus a minimal functional web client. Include password, passkey/PRF, real browser crypto, login/recovery, sending/receiving, membership changes and browser/CLI synchronization; a polished wireframe-dependent web UI is not required. Retain the approved OpenMLS/mls-rs comparison. Provider adapters can use explicit test doubles during this increment without treating simulated checks as completed validation.
3. Integrate real Sightengine/LLM profile-image checks before declaring validated profile completion/account setup finished or enabling any capability that requires those checks. Minimal account creation and free chat need not wait for the full public/private post pipeline. The private face-photo disclosure/retention policy must be settled before real-image processing. Do not enable unapproved automatic deletion, strikes, blocking or refunds from detector results.
4. After the account/chat core, implement and test media optimization, isolated ingestion/quarantine, required analysis, receipts, encrypted finalization, thumbnails/transcodes and cleanup for posts. Finalize the detailed moderation and post-processing behavior before enabling real publishing. Provider outages leave required checks pending/error rather than silently passing. Reported private evidence uses its own explicit disclosure path.
5. Before production enforcement/public launch, complete moderation policy, thresholds, false-positive handling, appeals, abuse/report queues and operational controls. Events and the remaining agreed v1 CLI capabilities still need delivery; this staging does not redefine the core chat increment as the whole product.

Suggested phase gate: no unscanned chat content is sent to processors; no simulated provider result can mark a production profile/post validated; no required pending scan publishes; and successful AI-origin classification is not automatically a safety violation. Client-side transformations and any server-generated renditions must be aligned with the bytes covered by the final scan receipt. These are proposed acceptance requirements, not executed tests.

## Candidate acceptance journeys

These turn the initial notes into test candidates for v1. Core journeys, profile validation, public/private posting and basic Events belong to the confirmed scope. Supporting behavior and exact expected outcomes still need specification; not every original feature idea is implicitly in v1.

Later-feature acceptance cases from the revised mindmap: an offline contact match never sends a request or grants post keys; a one-sided presence opt-in reveals no co-location or event arrival; changing either participant's read-receipt preference stops both directions; a topic Hide action changes only that member's feed and expires at the chosen time; translation and public trending never inspect private plaintext; Fediverse import/export never carries private posts, notices or profile fields. Add these to executable suites only if their product scope is approved.

| Journey | Observable outcome to specify |
| --- | --- |
| Two users connect | Invitation and acceptance establish exactly the agreed profile and post access |
| One-to-one chat | Two separately authenticated clients exchange E2EE messages and can reconnect after being offline |
| Group chat | Members exchange messages; joins/removals obey an agreed history and future-access policy |
| Private profile | Intended recipients decrypt permitted fields; unrelated accounts cannot |
| Private posts/feed | Correct audiences decrypt posts; feed pagination follows agreed chronological semantics |
| Validated account setup | CLI completes the agreed profile-image checks and exposes usable success/rejection/retry results without bypassing the privacy boundary |
| Public versus private posts | Explicit audience selection determines access; unrelated accounts can read public posts but cannot decrypt private ones |
| Basic Events | CLI can create/view events and exercise agreed attendance operations while respecting event visibility |
| Multiple devices | New, removed, offline, and recovered devices obey the agreed key/history policy |
| Block/disconnect | Server delivery and future cryptographic access follow the agreed rules |
| Attachments | Authorized recipients decrypt uploads; retention and retry behavior are defined |
| Reports | Only explicitly disclosed private evidence reaches moderation |
| Subscription/QR exception | Access gates and invitation exceptions match the product rules |

Additional access/feed cases to define from the user's question 2 clarification:

- Question 5 confirms consent checks for QR, opened-link and remote-profile requests. Exercise two separate clients: a pending request cannot unlock met-audience content; the intended recipient's acceptance grants only the agreed access; rejection does not grant it.
- A copied invitation, replayed request or forged server-side relationship state must not silently cause a conforming client to release full private-profile or post keys. Exact cryptographic checks follow the selected protocol and trust model.
- Remote profile requests must work without physical co-presence or a camera. Independently verified peer identity, merely accepted relationships and changed identity keys need distinct expected outcomes.
- Cover initial directory key substitution separately from changes to a previously pinned identity. Question 6 permits unverified initial contacts after consent and offers optional independent verification; a valid signature under a substituted identity is not independent evidence of the intended person. Trusted QR verification must check the correct direction and not claim mutual verification after one unreciprocated scan.
- Validate the selected cryptographic library/protocol across a CLI client, actual browser client and native Apple integration before relying on a shared implementation. Record support, license, maintenance and upgrade constraints.
- Retained post/profile access and recovery must be tested under their own key-retention policy; passing a ratcheted-chat test is not evidence that the stored archive has the same compromise guarantees.

- A community mention never grants a non-connection access to a met-audience post. Cover accidental leakage through plaintext previews, routing, notifications, or key grants as well as normal retrieval.
- For a future community feature, test a met connection inside the community, one outside it, an unconnected community member and an unrelated user. Question 8 makes community mentions filtering only inside the chosen cryptographic audience: a filtered-out audience-key holder is not cryptographically excluded. Public access must not require community membership merely because a public post mentions that community.
- Close-friend membership changes and met-connection changes affect old/new posts under an explicit policy.
- Being able to browse, follow, chat with, or scan an invitation from someone does not accidentally confer additional private-post access.
- Overlapping eligible audiences do not duplicate posts in the feed; pagination and reconnect do not silently skip eligible posts.
- Server-side feed generation uses only metadata permitted by the agreed threat model.

These cases can inform architecture and acceptance rules before a full community interface is implemented.

## Candidate verification layers

The question 6 follow-up makes reliable cross-device history a v1 release requirement. Include new-device login/restoration, CLI QR approval, lost-device recovery and large-history/lazy-media cases. Supported retained credentials must restore recent history even when every older device is lost; question 7 confirms 30 days of messages and 7 days of attachments. Recovery enrollment composition and optional advanced modes remain open. An account login success must not be reported as complete decryption setup while the device lacks recoverable history keys.

Free-chat delivery must include usable history synchronization independently of subscription status. Load/cost checks need retained ciphertext volume, media volume, request counts, fan-out, download/egress, database backups and encryption-envelope overhead; S3 bytes alone are not the whole budget. The original GB/day quotas are assumptions to test, not approved infrastructure sizing.

Candidate reliability acceptance matrix, to turn into implementation checks after the interview:

- Browser, CLI and Apple clients exchange and restore the same retained direct/group conversation history, using the same protocol version and compatible cryptographic suite.
- Adding a device while existing peers are offline restores the archive and eventually establishes fresh live state under the agreed authenticated enrollment rules.
- Interrupted sends, uploads and local/server transactions retry without duplicate messages, lost key grants or reused protocol state. Acknowledgment distinguishes durable send/history storage from recipient delivery.
- Concurrent tabs/devices, duplicate/out-of-order deliveries and competing group membership changes preserve a consistent accepted state; stale devices have a defined authenticated rejoin path.
- Device removal rotates live/history access for future content; removal cannot be bypassed by replaying an old invite, roster, archive-key version or logged-in session.
- After every prior device is lost, the retained password or an available enrolled PRF passkey restores recent history without a mandatory separate backup secret. Include incoming messages sent while all recipient devices were offline. Losing every usable credential produces an honest recovery outcome without a server decryption backdoor.
- Attachment retention/deletion, quota exhaustion and retry/orphan cleanup are visible as those states rather than as missing encryption keys.
- Crash/reload/browser-storage eviction and upgrades preserve or restore keys, including real Safari/Firefox/Chrome persistence behavior, not just mocked library tests.
- Password login, passkey/PRF login and approved-device pairing restore the same chats/contact book. Adding/removing credentials and changing a password preserve access; unavailable PRF must use an explicit fallback without creating a second empty vault.
- Importing contacts and supported Signal contact QR payloads preserves actual identifiers without inventing phone numbers, notifying contacts, uploading plaintext address-book data or granting SocialHub relationships.
- A newly authorized device restores the owner's contact book; unrelated accounts, chat peers and the backend cannot read its payloads. Sharing a private profile or meeting reminder does not leak the personal contact record.
- Rolling chat expiry removes the correct payloads/grants/objects without expiring persistent posts/contact data; object versions, orphan uploads and disaster-recovery backups have measured bounded cleanup. A three-week-old attachment produces the chosen question 7 outcome rather than a cryptographic error.
- A surviving device transfers older local history through authenticated resumable E2EE chunks; source/destination interruption, expiry, duplicate transfer and unavailable media are handled. The temporary relay is deleted and never becomes an indefinite archive.
- OpenMLS evaluation uses 0.9.0 or a later reviewed patched release, bounded decoder inputs and dependency checks. Inject local storage failure between every relevant mutation/commit/ack step; one writer per group/device includes multiple browser tabs. Test offline catch-up, competing commits, fresh rejoin, migration fixtures and real browser/native compatibility.
- Private chat/contact images are resized/oriented/metadata-stripped locally, thumbnails and filenames remain encrypted, and optimization failure never silently uploads plaintext. Public/private-post media analysis follows its explicit disclosure boundary. Required scanning outages cannot publish unapproved media. Exercise quota, malformed-image, multipart/temp cleanup and object-finalization failure paths.
- Persisted private posts remain decryptable by authorized readers after the author logs out or loses all devices; reader credential recovery restores required historical key versions. Posts and contact records/media survive extended inactivity and chat cleanup. Old post records remain queryable in PostgreSQL.
- Audience-version grant and text-encryption tests include unrelated accounts, pending/follow-only/imported contacts, met versus close-friend keys, forged public keys, author impersonation by a shared-key holder, manifest/grant swapping, stale membership and removal. Evaluate independent keys per private root/reply against earlier direct/shared-discussion candidates, with actual differing reader scopes. Question 8 enables author-specific history by default with a setting to disable it; test both and prospective toggles. Do not silently apply a root author's history grant to other reply authors, close-friend promotion, chats or events.
- A history-disabled admission creates a new audience version before the next accepted post. Test concurrent joins/publications, multiple author devices, offline stale publication, nonce safety and atomic grant persistence. Revocation excludes a removed account/device from future affected audience versions; changing only its account wrapper is insufficient when it already holds a shared audience secret.
- Client-visible grants/manifests do not expose close-friend labels or another recipient's roster. Server feed/index tests explicitly account for the metadata the chosen design permits it to learn.
- Feed pages retrieve only distinct missing recipient grants in one response/batch, coalesce concurrent misses and respect account/session/key-version cache boundaries. Exercise mixed authors, historical epochs, logout/login, cache eviction, missing grants and hostile substitutions; no fabricated replacement key may hide a synchronization failure. Measure representative 500-connection accounts without assuming 500 raw keys are intrinsically expensive.
- Identifier tests, if the candidate format is selected, create API, URL and S3 resources with opaque CSPRNG identifiers, then verify that enumeration and identifier substitution do not disclose an object and that a caller who learns a valid identifier still receives the same ACL denial. Check native UUID/binary storage and measure material query/storage impact before broad adoption.
- Pseudonym/verifier tests check that purpose-separated keyed outputs do not directly link the same email, phone or internal ID by value equality, that versioned HMAC rotation preserves only the explicitly required mapping window, and that leaked verifier storage does not turn an identifier hash into authentication or reveal a usable high-entropy bearer token. Other metadata or access to keys/mappings can still permit correlation. Also reject transplanted parent/revision references even when their digest or identifier is otherwise valid.
- Comments bind the post/thread/parent, commenter and revision; one audience reader cannot forge another's comment or notice. Each private reply uses its own author's eligible audience version. Test removal/history changes within that author audience, including new replies to old posts; retain parent authorization as a separate service check. Do not expect independent author keys to enforce an ancestor intersection.
- Unified root/reply scenarios exercise shared create/read/edit/media paths with separate write/billing permissions. Reject cycles, cross-thread reparenting and signature substitution. Test public/private roots and replies, including a public child of a private parent and public as the default. Parent readers may see the intentional public-username/time notice while body/media/private profile remain separately protected; outsiders receive no such thread notice.
- Named Alice/Bob/James regression: Alice's met-only root allows James; Bob replies, but James has not met Bob. James reads Alice and receives Bob's public username/time notice. Give James Bob's private ciphertext, wrapper and all eligible Alice keys: Bob's body/media must still fail to decrypt. Switching Bob's reply to public lets James read its body with only Bob's public profile. A user lacking parent access receives no notice through thread, feed, notification, counts or alternate API paths. Test an eligible reader of both authors as the positive decrypting control.
- Test immediate-parent notice authorization independently from reply-body authorization. Missing eligible local keys trigger recovery, not a false restricted placeholder. No unrelated sibling key is required. Finalize and test deeper chains through unreadable intermediate parents, parent deletion/tombstones and blocking before shipping those paths; do not silently invent disclosure through an unreadable parent.
- Reply grants use only the reply author's selected audience. Root-author grants cannot reveal another author's private reply; shared/guessed IDs and forged directory entries never confer keys. Conversely, document that an eligible Bob-only reader can decrypt obtained Bob ciphertext without Alice's root key: this is the selected author-audience boundary, not a failed intersection test. No per-post-recipient or cross-author intersection-grant protocol is required.
- Every new private post/reply has an independently random key and one audience wrapper. Later revisions intended to exclude former readers use fresh keys and safe nonces, not merely a wrapper change. Owner recovery cannot unlock foreign ancestors. Test concurrency, offline key authority, audience rollback, durable old-version recovery after total device loss and missed feed pages. Measure one wrapper per post plus grants only on recipient/audience-version changes; publishing must not create O(posts × recipients) grants.
- Selective post/comment reporting authenticates the submitted content without releasing an audience key. Forged plaintext, transplanted parent IDs and replayed revisions must not be accepted as proof of a different authored object. Distinguish valid old signed content from proof of current publication/full context. If derived object keys are used, test context separation, safe retries and inability to use a disclosed object key for unrelated records.
- Default recovery requires no separately saved secret when supported login credentials survive. If independent-secret mode is adopted, authentication alone cannot decrypt its protected scope; additional recovery-wrapper mode must not be mislabeled as stronger credential-compromise protection. Test migrations, interrupted wrapper updates and old-snapshot limitations.
- Manual chat AI scans require an explicit selection/disclosure, enforce usage and send only that media; ordinary chat send/read never automatically invokes a scanner. A forged or mismatched private-post scan receipt cannot cause a conforming client to display unverified media as checked. Detector uncertainty remains distinct from transport/integrity success.
- Chat attachment receipt does not delete the canonical blob before the accepted recovery window. Optional re-transfer rejects unauthorized new group members, replay, altered manifests, blocked requests and intentionally expired content, and cannot renew unlimited server retention through unbounded jobs.

The objective is to prevent routine missing-key failures and repair recoverable synchronization gaps automatically. No protocol/library choice by itself establishes this reliability; the acceptance checks are release gates. No application tests have been run in the current specification-only work.

- Use separate CLI clients/accounts to test the same public API contract later clients will consume.
- Check end-to-end behavior against real backing services where persistence, retries, authorization, or delivery semantics matter.
- Exercise negative authorization paths and the agreed key lifecycle, not just successful encryption/decryption round trips.
- Inspect test storage and logs for accidental plaintext or usable private content keys under the agreed threat model.
- Test cache/service restart, retries, duplicate delivery, offline reconnect, and consistency only to the degree required by the chosen architecture and first release.
- Validate cross-client cryptographic compatibility before committing to a shared protocol/library strategy.

Automated checks and code review cannot by themselves establish cryptographic security. The appropriate protocol review and independent security-review milestone remain to be planned after the trust model is agreed.

## Approved OpenMLS and mls-rs comparison

Question 8's follow-up approves implementing/testing both candidates before selecting one. This is the first planned technical validation after the agreed ten-question discovery, not a commitment to maintain two SocialHub apps or ship two chat stacks. No comparison implementation has run yet.

Use one small harness with two adapters, the same supported cipher suite and credential model, a controlled delivery-service simulator, persisted-state interface, archive interface, client scenarios and assertions. Start from the researched OpenMLS 0.9.0 and mls-rs 0.56.0 baselines, checking current advisories and reviewed compatible updates at execution time. Pin actual dependency/provider versions and builds. Keep the post audience-key design and rolling archive separate from live MLS state.

Mandatory gates before selecting either candidate:

| Area | Evidence required from both candidates |
| --- | --- |
| CLI direct/group messaging | Multiple accounts/devices exchange, persist, restart and continue without lost messages or reused sending state |
| Browser and Apple feasibility | Real Chromium/Firefox/Safari and native Apple integration interoperate with the CLI; a Node build is not browser evidence |
| State durability | Inject failures at mutation/persist/send/ACK boundaries; test concurrent tabs, duplicate/reordered delivery, competing commits and retry safety |
| Membership and offline recovery | Add/remove devices and accounts, catch up or perform authenticated fresh rejoin, reject replay and preserve future-access revocation |
| Credential recovery | Restore the separate 30-day-message/7-day-attachment archive after total device loss, then enroll fresh live state; do not restore old sending ratchets as the archive |
| Lifecycle and upgrade | Expiry/deletion does not resurrect content; version migrations preserve valid state and distinguish expired/unavailable data from key failure |
| Hostile inputs and dependencies | Bound parser/resource consumption, exercise invalid messages and malicious delivery behavior, inspect advisories and provider/dependency provenance |

After gates pass, compare actual integration work, persistence/error-recovery APIs, remaining security-review scope, CPU/memory/serialized-state costs, dependency/update burden and license suitability. Use identical release workloads and record distributions, not one timing. Capture commands, lockfiles/commits, environments, fixture seeds and failure traces. Existing audit/CI evidence informs this comparison but does not substitute for it. If neither candidate passes, fix or reassess the blockers rather than selecting a failing implementation.

Validate selected post envelope storage separately from MLS: one post-key wrapper and fixed per-post costs, recipient-version grant growth under membership churn, credential recovery, batched feed loading and the confirmed independent reply audiences/notice gate. The illustrative counts are calculations, not benchmarks.

## Concrete post prototype performance and reliability gates

Question 9 selects one independently random post key wrapped once under the author-audience version. Validate this design and the prohibition on per-post-per-recipient grant creation. Direct encryption is no longer a required competing implementation. Earlier exact-intersection/per-recipient models are historical comparisons, not required implementations. Keep post storage independent of live chat MLS state. These are planned checks; the interview is complete and no application implementation has run.

| Workload | Required evidence |
| --- | --- |
| Signup, repeated login, new device, password/passkey change | One securely generated master persists; credential changes rewrap it; missing keys never produce a silent replacement; no master/private receiving key is shared with friends |
| 100 unchanged readers, 1,000 posts; then vary reader count | About 100 audience-version grants and 1,000 post records; B adds 1,000 wrapper fields, with zero new recipient grants on ordinary publication |
| CLI/browser encryption and feed pages of 30 posts | Selected envelope latency/CPU/bytes, cold/warm caches, batched missing audience grants, bounded query count; measure real database/index/backup overhead |
| History on/off joins, removals, demotions and concurrent publishing | Correct rotation, durable older versions, no new-key grant to excluded readers, stale writes rejected, fresh safe retry; measure churn-driven grant volume |
| New device after losing other devices; author offline | Restore existing granted posts with retained credentials and durable envelopes; no online author required; distinguish missing cache, pending new grant and denial |
| Worker/API interruption, duplicate retries, Dragonfly loss | Durable transactional content/key readiness, idempotent outbox, no publication without required key state, cache loss cannot destroy grants |
| Object substitution, multiple devices, edited/retried posts | Context/signature binding, safe nonces including the shared wrapper key, strict account/version cache isolation and deterministic error categories |
| Selective reports and audience compromise | Never disclose account/audience roots for reports; confirm the selected format still exposes covered content after audience-key compromise; rewrapping cannot recall old copies |
| Private comments and reply notices | Verify James's restricted/public reply cases, independent key scopes, parent-only notice access, no private profile/preview/media leakage and authenticated metadata; resolve remaining nested/public-discovery details before release |

Record builds, fixtures, payload sizes, hardware and concurrency. Validate actual browser/WASM support and later Apple compatibility; no timing or scalability result is claimed yet. Author-only recovery, signatures, durable key references and old-version retention must survive the chosen format. Key/identity substitution and malicious-server freshness/rollback assumptions remain security-review gates.

## Remaining release decisions

V1, the core milestone, post envelopes and independent reply audiences are selected. Remaining work includes exact identity/key formats and recovery threat model; broader backend graph metadata; public-reply standalone discovery beneath private parents; nested parent visibility, deletion and blocks; close-friend/chat/event history; profile/media disclosure and moderation outcomes; event visibility, billing and measured quotas. Resolve each before the affected feature ships. These do not require postponing an isolated crypto/recovery harness. Communities remain outside v1.

The interview ended with specifications only. Application implementation and executable test evidence are now tracked in [the implementation plan](../implementation-plan.md) and [core validation](../reports/core-validation.md).
