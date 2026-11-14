> Historical Python prototype evidence. The backend/CLI have since been ported; current reproduction and acceptance are in [the Rust migration report](rust-migration.md). The original test counts and timings below describe the earlier implementation.

# Core prototype validation

This report covers the implemented CLI/backend and functional browser prototype, not a production launch or the finished V1 UI. Profile/media processing and detailed moderation are deferred by the user's instruction. A separate [2026-09-29 remote Mac/iOS-simulator crypto spike](apple-crypto-spike.md) now provides native Apple feasibility evidence for both MLS adapters; it is not an Apple product client.

## Implemented paths

| Area | Executable behavior |
| --- | --- |
| Account vault | One random master, Argon2id password wrapping, PRF wrapping, encrypted private signing/receiving material, signed one-time login challenges |
| Credentials | Password changes rewrap the same master, revision checks reject stale updates, session renewal preserves device/live state; browser passkeys enroll and perform PRF login |
| Contacts | Persistent owner-only encrypted records, local vCard/JSON and actual Signal-link import; no plaintext contact upload or implicit invitation |
| Connections | Signed mutual met consent, QR fingerprint binding, identity pinning, independent met/close audience epochs, default historical sharing, future-only admission and rotation on removal |
| Posts/replies | One random content key and one author-audience wrapper per private record; no per-post recipient grants; independent reply audiences and signed minimal notices for parent readers |
| Chats | Both MLS adapters; one-use key-package claims, direct/group delivery, new-device enrollment, multi-device account removal, retained credential-recoverable archive, explicit owner fresh-group recovery |
| Durability | Encrypted CLI journal, flock/fsync/atomic replacement; IndexedDB encrypted journal with compare-and-swap; persist prepared state/outbox before sending, deduplicate/rebase retries, recover queued messages across membership epochs |
| Files/retention | Client-encrypted opaque S3 objects; 30-day server message window, seven-day chat media, owner-only one-hour older-history relay; persistent contacts/posts survive expiry |
| Backend | PostgreSQL migrations, transactional notification outbox, cache-independent authorization/quota checks, bounded request/parser/object sizes, encrypted-data isolation, chronological feed with batched grants |
| Events | Public create/list/join; creation/join require the paid validated profile entitlement. External URLs are stored, never fetched by these routes |
| Clients | Actual Typer CLI commands; browser login/contact/post/chat journeys; CLI/native ↔ browser/WASM interoperability in Chromium, Firefox and WebKit |

Free/basic/creator message and upload limits follow the proposed notes. Daily upload accounting counts reserved encrypted object bytes in GiB; the 50 MiB contact attachment budget is a provisional implementation safeguard, not finalized pricing. The 4 MiB plaintext per-file limit is a prototype boundary pending streaming encryption. Local pending uploads expire after one day; successfully stored contact objects do not expire.

## Concrete key flows

```mermaid
flowchart LR
  Credential[Password or passkey PRF] -->|local unwrap| Master[Stable owner master]
  Master -->|local decrypt| Vault[Signing and receiving private keys]
  Master -->|local unwrap| Audience[Author met or close epoch key]
  Audience -->|one wrapper per post| DEK[Independent post key]
  DEK --> Body[Post text and future media]
  Audience -->|one HPKE grant per recipient and epoch| Reader[Consenting reader receiving key]
  Server[(PostgreSQL)] --- Cipher[Encrypted vaults, grants and post envelopes]
```

```mermaid
sequenceDiagram
  participant Alice
  participant API
  participant James
  participant Bob
  Alice->>API: Private parent, one wrapped post key
  Bob->>API: Private reply under Bob's own audience
  James->>API: Read Alice's parent and replies
  API-->>James: Alice's encrypted body plus minimal signed Bob notice
  James->>James: Decrypt Alice; no Bob grant/body supplied
  Note over James,Bob: Alice's key cannot decrypt a obtained Bob ciphertext
  Bob->>API: Another reply with public audience
  API-->>James: Public Bob body and public identity
```

Reply notices expose public identity and server-assigned acceptance time, not audience labels, ciphertext/key references, private profile or body. The author signs the notice's post/author/parent/root references and full-header digest; the server timestamp and mutable public username are not author-authenticated. Bob's audience can decrypt an obtained Bob reply regardless of Alice's parent key. Parent gating is an API/discovery rule, not cryptographic ancestor intersection. Public replies under a private parent currently require parent access for API discovery/read; that conservative policy remains a product decision.

```mermaid
flowchart LR
  Device[Fresh device login] --> Master[Unwrap existing master]
  Master --> Contacts[Restore persistent contacts/posts]
  Master --> Receiving[Restore private receiving key]
  Receiving --> Grants[Open recipient archive grants]
  Grants --> Recent[Read retained 30-day message archive]
  Device --> Enroll[Publish fresh one-use MLS package]
  Enroll --> Owner[Live chat owner enrolls device]
  Owner --> Live[Fresh live MLS sending state]
  Lost[Owner lost live state] --> Reset[Explicit fresh-group recovery]
  Reset --> Live
  Old[Surviving encrypted local history] --> Relay[Owner-only encrypted relay, one hour]
  Relay --> Device
```

## Measurements and reproduction

- Native contract harness covers both adapters, persistence/reordered/replayed/malformed messages, joins/removal, competing commits, HPKE/context isolation, separate post audiences and password/PRF wrapping.
- Python tests use real PostgreSQL migrations and isolated S3 buckets. Browser tests launch real processes; Chromium PRF uses a CTAP2 virtual authenticator and the server's actual WebAuthn verifier. Firefox/WebKit test password recovery, WASM crypto/interoperability and persistent restart, not physical passkey PRF.
- The fixed-grant fixture creates 100 independent HPKE recipients and publishes 1,000 real encrypted posts through the API. It records 100 physical author audience grants, 1,000 post wrappers, six SQL statements for a 100-post feed, one batched grant fetch and one distinct audience key for that page. The measured feed was 41.46 ms; publish p50/p95/p99 was 61.19/68.51/86.40 ms in that run. See [post-scaling.json](post-scaling.json).
- [MLS measurements](crypto-comparison.json) use 250 sequential short messages in a two-member native release group. The [Apple spike](apple-crypto-spike.md) adds a separate M1 macOS run and native Swift/iOS-simulator process-restart interoperability. These exclude network/subprocess/disk overhead and do not predict large-group or concurrent capacity.
- [Dependency audit](dependency-audit.json): cargo-audit 0.22.2 and pip-audit reported zero listed vulnerabilities on 2026-09-27. Rust reported the transitive `proc-macro-error2` 2.0.1 maintenance warning, [RUSTSEC-2026-0173](https://rustsec.org/advisories/RUSTSEC-2026-0173.html), via the OpenMLS provider's all-target libcrux/hax dependency graph. This is an advisory scan, not a source/application audit.

The current replacement suite runs with `scripts/test.sh`; the current scaling fixture is `scripts/cargo.sh test --locked -p socialhub-server --test parity hundred_readers_thousand_posts`. The original benchmark remains available with `scripts/cargo.sh run --release --example compare`. Build artifacts are generated/ignored; source, lockfiles, migration and bootstrap/build scripts are retained. Local timing measurements are not guaranteed reproducible under different load/hardware. The final `scripts/test.sh` run passed 33 pytest cases and six Rust contract tests with one Starlette/httpx deprecation warning; counts are maintained in the [implementation plan](../implementation-plan.md).

## Release gates still open

| Gate | Remaining work |
| --- | --- |
| Authentication/recovery review | Review the challenge-signature design against OPAQUE or a separate authentication design; account-master compromise exposes stable authentication/identity secrets. Password changes are credential rewrapping, not recovery from stolen historical wrappers/master/private keys. Define compromise migration, token/device/credential revocation, wrapper freshness/rollback and optional independent-secret mode |
| Account UX | Passkey-first signup, several passkey selection/removal, physical authenticator/PRF fallback coverage, OTP enrollment/recovery and Apple ID signup are not implemented |
| MLS production selection | macOS and iOS-simulator Swift/Rust feasibility passed; still audit exact providers/features, fuzz malformed inputs, test upgrades/rollback/crash boundaries, physical devices and large/concurrent groups; rebuild rejected competing membership commits safely rather than restoring a premerged sending state |
| Offline/live enrollment | A fresh peer device reads the archive immediately but needs live enrollment. Owner recovery invites available packages; absent peers stay pending. Improve automatic enrollment requests/approval UI, deep offline gaps, interrupted multi-member setup and resumed ownership/membership operations |
| Persistent browser history | Validate real Safari/iOS persistence and eviction; Playwright WebKit is not native Safari. Protect browser key state against compromised client delivery/XSS; a web origin serving malicious client code can access unlocked secrets |
| Privacy/product semantics | Finalize standalone public-reply discovery under private parents, nested unreadable/deleted parents, edit/deletion/block behavior, search-engine visibility, close-circle/event history, nearby discovery and richer feed filters |
| Profile/media/moderation | Specify private/public profile renditions and validation, provider disclosure, processing receipts/idempotency, private-media AI labels, report/appeal/outcome pipeline and manual chat scan budgets. No production scan, labeling or validated-profile claim exists yet |
| Operations/storage | Real SMTP/billing/subscriptions, deployment/container/dependency review, streaming larger files, final quotas, at-rest disk/DB encryption, rate-limit abuse tests, orphan/key-package/outbox pruning, S3 version/lifecycle verification, bounded disaster-recovery backups, restore exercises, observability and load testing |
| Product/platform work | Wireframe-based full UI, multi-account switching, reminders/notifications, broader event/project/API workflows, and native iOS/iPadOS/macOS/watchOS implementation |

No cryptographic audit, millions-of-users scalability, physical Apple-device run, real payment/provider integration or production launch is claimed. The core prototype supplies executable contracts and test evidence for the next profile-processing/moderation design discussion.
