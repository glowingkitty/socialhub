# API and clients

Updated: 2026-10-24. V1 scope and CLI acceptance coverage remain confirmed. The selected stack is Rust API/workers/CLI and shared client core, browser-rendered React/TypeScript/Vite and native SwiftUI including watchOS. The Rust backend/native core port is implemented; full-core browser/Apple integration and remaining API/security/product decisions stay open. Sources: [original notes](source-notes.md), [stack decision](architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24), and [decision log](README.md#interview-and-decision-log).

## Confirmed direction

The existing CLI/backend prototype supplies functional acceptance scenarios. The separate React UI now implements responsive wireframe-derived screens using local fixtures; it is not connected to the API. Product clients will use a shared Rust client API and the same encrypted-data contracts. CLI acceptance coverage remains required while frontend refinement can continue independently.

The target shared Rust client core owns reusable headless/domain operations, account/device authentication, encryption/decryption, storage policy, durable outgoing operations, synchronization, reconnect and recovery. Future React/WASM, native CLI/TUI and SwiftUI clients call semantic commands and observe typed results; they retain presentation state. Thin WASM/native bindings and platform adapters handle HTTP, encrypted storage, credentials and lifecycle. No Next.js, SSR or production Node application server is planned. The API, worker, CLI and native client workflows are now Rust; [migration evidence](../reports/rust-migration.md) tracks parity checks. The existing browser harness still has JavaScript orchestration and Rust crypto WASM; full core WASM bindings and React integration remain separate work.

Apple Watch has a dedicated SwiftUI target and a suitable feature subset of the same Rust core. Independent service access versus an iPhone companion remains open; each design must preserve authorized device identities, protected state, resumable sync and watchOS execution limits. The existing compact web previews are not a native Watch implementation.

**2026-10-11 corrected CLI UX:** Production `socialhub signup` creates a free account after a one-time email confirmation; no checkout is required. `socialhub login` is a separate command for returning/additional devices, with browser QR/link approval as a preferred provisioning route. Payment and validated profile completion are required before public profile visibility; paid gates for posts and event joining remain. Device enrollment/revocation and encrypted sync remain required internal contracts, but routine sync is automatic and device management lives in web Security settings. See [CLI workflows](cli-workflows.md).

**Latest discovery rule:** Free accounts are not returned by in-app people search, nearby, swiping or suggestions and cannot send cold requests from those views. They can create/request a connection only by redeeming a scoped invite from a paying member or scanning another member's SocialHub QR, with mutual consent before chat/private-sharing access. Paid, validated profiles may be discoverable and send remote profile requests. A request origin must be proven by a server-validated, scoped invite/QR capability, not a client-provided `via_qr` flag. Existing accepted chats and contacts survive subscription lapse; public-post/link behavior is open. A sponsored paid-month link is a distinct entitlement purpose.

The question 6 discussion adds mandatory cross-device history: after authorized login on web, CLI or native Apple, the user's chats must be available. CLI login should offer a QR/link to the web app, where an already unlocked account can approve the new device. Login tokens alone must not be mistaken for decryption authority. Key/history synchronization must be designed before application development depends on it.

Basic E2EE chat and cross-device access remain free under the latest subscription direction. Publishing posts, profile completion and event joining are paid capabilities. Earlier signup/profile-completion gates must be reconciled with free chat.

Question 2 confirms accounts, connections, encrypted private profiles, encrypted one-to-one and group chats, encrypted text posts, and a chronological connected-users feed in the first backend/CLI prototype. Their implementation order and detailed contracts remain open. The user requires the post/community audience model, “we have met” flow, security, and feed implications to be clarified first.

The Posts workspace contracts must represent an explicit posting audience and the agreed relationship to communities, rather than deriving permissions from presentation text alone. Exact representations are undecided. CLI scenarios must exercise which separate users can receive/decrypt the resulting posts, not merely display a single account's own feed.

Question 3 confirms that public posts mentioning a community remain server-readable, while met-audience posts remain E2EE and inaccessible to unconnected community members. Question 8 clarifies that a future mention may filter only within the selected audience and cannot create key grants outside it. Community discovery and membership remain future work; question 4 excludes communities from v1.

Question 4 confirms v1 covering validated account setup with Sightengine/LLM image checks, People, public/private Posts, encrypted one-to-one/group Chats, and basic Events. All of these capabilities must be exercisable and tested through the CLI before depending on finished graphical clients. The existing core milestone is an implementation increment toward v1, not the complete CLI target.

## Candidate CLI capabilities

The current grouped-command recommendation and processing diagrams are in [CLI workflows](cli-workflows.md). Existing commands are flat aliases in the prototype; the proposed hierarchy must not be mistaken for implemented commands.

Command names and syntax have not been selected. Candidate workflows:

- Create a free account using CLI `signup`: request a code, confirm email ownership, generate/store the account master and choose a password. `login` is separate; inspect exceptional session/sync status and select an account.
- Support email/password login and recommended passkeys with PRF where supported; guide password-only users toward OTP 2FA. Browser approval/provisioning is the preferred CLI additional-device flow, including credential recovery when no older device survives.
- Import/list/search/edit private contact records locally, including supported external contact links or decoded QR payloads; sync only encrypted contact data.
- Create or update public and encrypted private profiles.
- Submit a profile image through the agreed validation flow and inspect its result; the verification/privacy boundary is still open.
- Generate or open an invitation, accept a connection, and perform the agreed peer/key verification.
- Send, receive, and read one-to-one messages and attachments.
- Separate E2EE message requests from established conversations. Free accounts may initiate only via a scoped payer invitation or a SocialHub QR; they do not get an in-app cold-request allowance. Paid accounts may initiate from discoverable profiles, but cannot bypass recipient consent, blocks or anti-spam controls. No request-origin enforcement is implemented yet.
- Create a group, manage membership, and exchange encrypted group messages.
- Publish a post to an agreed audience and read a chronological feed.
- Create/read comments on posts and expose the agreed authorization, post-key grant and ancestor-history behavior through the same CLI/API contract.
- Explicitly scan a selected chat image/video for AI generation, with processor disclosure, authorization and usage feedback; no automatic chat scans.
- Create/view events and exercise the agreed attendance operations; exact visibility and event fields remain open.
- Disconnect or block someone and inspect the resulting access behavior.
- Exercise recovery, synchronization, and reports when included in the milestone.

Candidate machine-readable output and stable exit codes would support acceptance tests and later automation. Their exact contract is open. Secret input, local credential storage, and any plaintext export need explicit design.

## Shared API topics

The question 6 discussion requires an explicit device-provisioning and history contract. Candidate states distinguish account authenticated, device approved, history unlocked, recent-history synchronization, older-device transfer and live conversations joined. Show recent messages promptly; older history requires a surviving authorized device once the server window expires. Retained supported login credentials must restore recent history even when every old device is lost; an API login token alone is not a decryption secret.

Candidate CLI pairing: locally generate a new device key and short-lived request; display a QR/browser URL bound to that key; an authenticated and unlocked authorizing client approves the exact device and returns an encrypted grant. The server relays the grant without the decryption secret. Replay protection, expiry and device-purpose binding are required design topics. Do not derive a provisioning key solely from a short PIN known to the server.

Use separate operations/payload purposes for authorizing one's own device, requesting a relationship, and verifying another person's encryption identity. A single generic “QR accepted” boolean would conflate distinct permissions.

Also distinguish importing an external contact QR from verifying a SocialHub encryption identity. Parsing a Signal contact link creates an owner-only contact record with the available identifier; it must not be labeled a verified SocialHub account, treated as a mutual connection, or require sending an invitation. Exact formats and CLI syntax remain open.

Question 5 confirms three connection entry points—QR scan, opened link, and a request from an in-app profile—with the same mutual-consent requirement. Under the latest discovery rule, only paid, validated profiles can be found for a remote profile-initiated request; free accounts use a payer invitation or QR. The CLI must cover the link and eligible remote-profile flows without needing a camera, and exercise the same authorization/key-sharing rules as later QR-capable clients. A pending request, rejected request, or copied invite must not become an accepted relationship merely because a resource was fetched.

Private request-preview fields and pre-acceptance encrypted request transport remain to be specified; the confirmed restriction concerns full private-profile and met-audience access. After acceptance, earlier met-audience access is on by default unless the author configured prospective-only grants. Connection/key protocol details remain subject to the architecture/security design.

Question 5's candidate architecture separates invitation resolution, published public-key material, authenticated consent messages and recipient-bound private-content grants. Commands/API responses need distinct pending/accepted relationship and verified/unverified encryption-identity states. Question 6 confirms QR verification and an optional “Verify connection” action; exact protocol/command names remain open. An opened link may bootstrap a request without becoming a decryption capability for the full private profile or post archive.

Cross-client library evaluation must include a real browser path as well as CLI and native Apple. A Node interface alone does not establish browser compatibility. Device keys, protocol state and retained encrypted archives need compatible versioned formats, with no silent encryption downgrade for one client.

The first technical validation after the interview will implement the same bounded prototype with OpenMLS and `mls-rs`, then compare them against shared correctness and integration criteria. This does not select a winner or authorize application implementation before the interview ends.

Open contracts include versioning, authentication scopes, device authorization, encrypted envelope formats, content/key versioning, pagination, retry/idempotency rules, rate-limit feedback, upload authorization, offline synchronization, and realtime events.

The CLI must not require a privileged server decryption endpoint to implement functionality that is meant to remain E2EE. Server API authorization and client cryptographic audience access must be specified together.

Candidate recovery contracts must distinguish expired message/file, unavailable older source device, pending key synchronization, integrity failure and unauthorized access. Transfer older history in authenticated resumable chunks encrypted to the new device; never export another installation's active MLS sending state. Question 7 fixes the free server window at 30 days of messages and 7 days of attachments. Durable post/contact retrieval must work independently of that window or an online author.

Use separate operations and scopes for private ciphertext upload, public-post moderation, private-post media analysis, selected chat AI analysis, profile verification and report evidence. Required scans do not grant whole-chat keys or permission to fetch unrelated plaintext. Represent pending/failed/completed analysis explicitly and bind authenticated results to the exact media revision; do not allow arbitrary result or object substitution. Callbacks and quota charging need authenticated, idempotent job handling; numeric scan allowances remain open.

Private posts and replies use the selected envelope contract: opaque post ID, parent/root references, author/revision, authenticated header, ciphertext/nonce/tag, one wrapped post key and its author-audience-version reference, plus signed media manifests. Public records have server-readable bodies instead. Audience-key grants are durable per recipient/version, never generated per reader per post. Exact cipher suite, signed header/receipt schema and serialization remain review items.

Question 10 confirms independent reply audiences, public by default, and public replies beneath private parents. The follow-up confirms notice visibility only for readers of the parent. Separate the API projections: an eligible parent reader gets `reply_id`, public-author identity/username, accepted timestamp and a generic body-access state; a body-eligible reader additionally receives public content or the authorized ciphertext/key references. Return no private profile, private chosen name, scope labels/rosters, body preview, media thumbnail, filename, media URL or body key in a notice-only projection. `restricted`, `key_sync_pending`, integrity failure and deleted/expired states must remain distinct; cache misses must not become false permission denials.

Authenticate notice authorship without a body key using an independently signed header/payload binding; do not pretend an AEAD tag alone is verifiable by a notice-only reader. Use authenticated public-account resolution for current usernames; a username change must not break stable identity. Specify accepted timestamp provenance and context/revision binding. Notice retrieval does not authorize report submission with unpossessed plaintext or release unrelated contact data.

Example contract: James is eligible for Alice's met-only parent, not Bob's met audience. For Bob's private reply, return the notice “superbob has replied on October 8 14:18 UTC” and no body/private profile. For Bob's public reply, James gets the body and Bob's public profile. Elisa, unable to read Alice's parent, receives no thread notice. Bob's independent encryption does mean Bob-eligible readers can decrypt an obtained Bob reply ciphertext regardless of whether they hold Alice's root key; the protocol does not claim ancestor intersection.

Accepting a met connection prepares current and permitted historical met-version grants according to the author's setting, history enabled by default. Future-only admissions/removals require appropriate rotations. Existing granted posts/replies remain readable after author logout; credential recovery restores receiving keys and durable grants. New author grants require authorized client authority or safe prepared packages, with an explicit pending state when unavailable. Restoring an author's own post keys never grants another author's ancestors.

After page authorization, batch only distinct missing recipient-audience grants and return one wrapper per selected private body. Keep durable entitlements separate from feed delivery and encrypt account/version-scoped local caches. Uploads persist complete signed ciphertext/key references and durable outbox state before publication. Reject stale author-audience versions and safely retry; workers can relay encrypted packages but cannot mint client keys. Parent-read permission for notice rendering is separate from reply-body eligibility and never releases that body key.

Preserve the notice gate across pagination, thread reads, search/profile activity, notifications and counts. Parent/root IDs are opaque references, not bearer capabilities. Broader server graph metadata, standalone public-reply discovery/direct retrieval beneath private parents, deep paths through unreadable parents, deletion/tombstones, blocks and comment billing remain follow-up decisions before those endpoints ship. Do not infer a global private-thread disclosure permission from the public reply default. Recommended UI makes that default conspicuous and never automatically quotes a private parent into public content. A cleartext public reply is not E2EE even if an API filters its distribution.

Optional advanced recovery mode needs an explicit declared scope and a tested migration state. Password/passkey authentication must not falsely claim archive unlock when the chosen mode requires the independent secret. Do not introduce a mandatory recovery-key export into the default flow. Contact/import APIs must not inherit chat-expiry or inactivity cleanup.

Latest sequencing recommendation adds a minimal functional web client alongside CLI account/chat tests: exercise real password/passkey PRF login, pairing, recovery, send/receive, group membership and synchronization without waiting for polished wireframes. Before implementation, define provider-neutral processing status/outcome, rendition/revision receipt, retry/idempotency, retention and disclosure contracts. Adapters may use explicit test doubles during the account/chat increment; real profile checks are required for validated-profile completion, and real post checks before publishing. No simulated result may be accepted as production validation.

## Original REST API proposals

- Add or update events.
- Add, update, or manage projects.
- Send or schedule posts, labeled “Send via SocialHub API”.

Open: how automation obtains the necessary signing/encryption capability for private posts, where scheduled private posts are encrypted, and whether automation uses distinct credentials or devices.

## Web and Apple clients

Original platform ambitions: web, iOS, iPadOS, macOS, and watchOS. macOS includes menu-bar posting/event creation. watchOS includes connecting, contact sharing, chats, and joined events.

The 2026-10-24 decision selects React/TypeScript/Vite in the browser, SwiftUI on iOS/iPadOS/macOS/watchOS, and a shared Rust client core with WASM/native bindings. Rust also replaces the Python API, workers and CLI. There is no SSR or production Node application server. The [Rust decision](../reports/rust-stack-evaluation.md) supersedes the earlier framework evaluation and Watch exclusion. Cross-client contracts and platform adapters still need validation. The native Rust port preserves the original wire formats; generated web/Swift bindings and native Watch validation are not completed by that port.

## UI-dependent behavior to preserve in contracts

- Public and private profile variants, including request-time disclosure.
- Multiple accounts with clear account context.
- Feed audiences, chronological order, and previously seen content retrieval.
- Invitation-based signup and the proposed restricted chat exception before profile completion.
- Media delivery, message request settings, block controls, and audience selection.

These are original product proposals whose exact behavior will follow the confirmed product and security decisions. See [product](product.md) and [delivery/testing](delivery-testing.md).

## Contracts raised by the 2026-10-11 mindmap

These are future contracts to design before implementing the corresponding proposals, not v1 endpoints already promised:

| Area | Contract and privacy boundary |
| --- | --- |
| Offline contacts | Client records an owner-encrypted entry and a pending resolution state. On reconnect, a match is suggested for review; it never auto-sends a request, uploads the contact book in plaintext, or establishes met/post grants. |
| Presence and meetups | “Let's meet up today,” event arrival and shared-space indicators need explicit audience, expiry, approximate-area representation, bilateral opt-in for co-presence, and notification cancellation. Mere event attendance or being connected is insufficient to reveal location. |
| Requests and receipts | Separate chat-request inbox and digest preference; pre-send age-gate feedback should reveal only eligibility, not another member's exact age. Read indicators are conversation-scoped mutual opt-in, with either participant able to turn them off; message plaintext stays E2EE. |
| Notes, reminders and stickers | Owner-only notes and reminder text remain encrypted; scheduled reminder time and delivery metadata need a minimal disclosure design. Custom stickers and imports need file-type/size, malware and E2EE-media rules. |
| Regional feed and topic controls | Cursor encodes audience and region progression without conflating location disclosure with access grants. Hide/topic preferences should be private, durable and reversible; server-visible public-post tags and cached translations have separate policy/version provenance. |
| Fediverse | Remote actors/posts/replies need distinct IDs, provenance and moderation state; public-only import/export must not leak private post text, reply notices, recipient keys or connection-only profile fields. This is later than v1. |

Example: Ada adds Ben's username while offline. On reconnection the client finds a matching public account and proposes linking it to Ada's encrypted contact entry. Ben receives nothing and cannot read Ada's note. Ada must separately send a chat or met request under the relevant consent rules.
