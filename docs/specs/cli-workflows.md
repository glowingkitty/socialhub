# Proposed SocialHub CLI and processing flows

**Status:** 2026-10-11 design recommendation. The CLI is the first full-feature test client while the web and Apple UI remain in wireframes. The table distinguishes existing prototype behavior from proposed commands; the grouped names are not implemented. Existing flat product commands may remain as compatibility aliases during migration. The [implementation plan](../implementation-plan.md) tracks tested status.

## Command tree

Use `socialhub <area> <verb>` for product areas, with top-level `signup`, `login`, `logout`, `whoami` and `status` for common account tasks. Keep identifiers stable and opaque, accept a short prefix only when it resolves uniquely, and support `--json` for scripts. Credentials and private text must not appear in process arguments by default: prompt or accept a protected stdin/file input. A per-account profile flag should select the local encrypted journal; account switching never merges keys or caches. Signup is free in CLI, web and Apple clients. Only later paid profile completion and its public visibility, publishing and event joining require billing.

| Area | First grouped commands | Status and purpose |
| --- | --- | --- |
| Account entry | `signup`, `login`, `logout`, `whoami`, `status` | `signup` and password `login` exist as flat prototype commands; `pair` exists separately. Production `signup` should guide email-code confirmation, password creation and local master-key generation without checkout. `login` remains separate; browser QR/link approval should provision an additional CLI, with credential recovery if no old device survives. `status` explains pending key/history state. |
| `accounts` | `accounts list`, `accounts use` | Next: separate local account contexts, no implicit cross-account contact/key access. |
| `profile` | `profile show`, `profile edit-public`, `profile edit-private`, `profile photo upload --visibility public|private`, `profile photo status`, `profile complete` | Next v1: distinguish public avatar, required private human-face image and optional private primary image. Show validation state and retry/review outcome without calling a detector score proof. |
| `contacts` | `contacts add`, `contacts import`, `contacts list`, `contacts show`, `contacts note`, `contacts resolve` | Add/import/list exist. Owner-only encrypted notes and offline username resolution are next/later proposals. Importing a Signal code never sends a request or creates a met grant. Contact records do not expire with chat history. |
| `people` | `people search`, `people show`, `people invite`, `people open-qr`, `people requests`, `people connect`, `people accept`, `people decline`, `people verify`, `people block`, `people met-note` | Search/connect/list/accept/verify exist. Free accounts are hidden from in-app discovery; free initiation requires a payer-issued scoped invite or another account's QR, supplied as a URL/payload in the CLI. Paid, validated accounts can use remote profile discovery. All routes converge on mutual consent. A shared “how we met” note/photo, if offered, is E2EE to those two people and separate from an owner-only contact note. |
| `chat` | `chat list`, `chat requests`, `chat request --via INVITE_OR_QR_LINK`, `chat accept`, `chat decline`, `chat new`, `chat send`, `chat history`, `chat add-member`, `chat remove-member`, `chat attach`, `chat download`, `chat recover` | Creation, sending, history, sync, membership, attachment and recovery exist under flat names. A separate message-request inbox and scoped invite/QR checks are proposed, not implemented. History sync is automatic on login, chat opening and network return; `chat recover` is an exceptional explicit ratchet-recovery operation. Notes, reminders, mutual read receipts, stickers and manual `chat scan-ai` are later proposals. Free E2EE chat remains available. |
| `posts` | `posts create`, `posts reply`, `posts show`, `posts thread`, `posts feed`, `posts delete` | Text creation/reply/feed/thread exist under flat names. Add media/status and deletion rules in v1. `posts hide`, topic filters, translation, regional waterfall and Fediverse import are later proposals. Every reply has its own audience; public remains the default with a conspicuous confirmation under a private parent. |
| `events` | `events list`, `events show`, `events create`, `events update`, `events join`, `events leave` | Public create/list/join exist. Complete detail/update/leave, ownership, attendance visibility and paid/free behavior for v1. External search/import and arrival notifications are later. |
| `usage` and advanced recovery | `usage show`; `retry`; `history export`, `history import` | Retry/history transfer exist as flat commands. Routine sync has no command group; `status` and `retry` expose exceptional failures. History transfer is an advanced owner-device recovery action. Show queued, pending-key, expired, denied and integrity-failure states separately; show chat/storage/scan quota usage without inferring missing plan limits. |
| Later product areas | `projects list/create/update/post`, `notifications list/preferences`, `people meetup set/clear`, `events import`, `posts topics/hide/translate`, `tui` | These map the revised mindmap without pulling them into the first backend/CLI milestone. Federation and communities need their own later contracts; do not expose placeholder commands before behavior and policy are defined. |

Operational maintenance, moderation decisions and provider credentials belong in a separately authenticated operator tool, not a hidden privilege mode of the member CLI. No `--skip-scan`, `--grant-key` or similar flag may turn a development fixture into a production capability.

Example journey (proposed production syntax; current flat commands remain development aliases):

```text
socialhub signup
# Enter email; receive a short-lived code; confirm it; create password and local keys.
# No checkout. Public profile visibility follows paid, validated completion.
socialhub chat request --via INVITE_OR_QR_LINK --text-stdin
socialhub chat requests
# A second CLI later uses socialhub login; browser approval or credentials restore keys.
# After a paid plan and real profile validation, complete the visible profile:
socialhub profile photo upload --visibility private ./face.jpg
socialhub profile photo status JOB_ID
socialhub people connect ACCOUNT_ID
socialhub people accept REQUEST_ID
socialhub chat new ACCOUNT_ID
socialhub chat send CHAT_ID --text-stdin
socialhub posts create --audience met --text-stdin
socialhub posts feed --circle met
socialhub events create --title 'Walk in the park' --starts-at ...
```

The exact flag schema, shell-completion rules and account context are open; the example is not a claim those grouped forms already run.

The prototype exposes `email-code` and `signup` separately; the product `signup` command should orchestrate both steps in one guided flow. Payment and profile-completion verification are separate later operations; a free account can use allowed chat features before public profile completion. The prototype's separate `pair` command can be folded into product `login`. Device listing/revocation belongs in web Security settings; the CLI may later expose a narrowly scoped security command if operating it without a browser proves necessary. Neither `devices` nor `sync` needs a prominent CLI command group.

Discovery and request gate: free, email-confirmed accounts are absent from people search/nearby/swipe/suggestions and cannot request a stranger by account ID. They may open a connection invite issued by a paying member or another member's SocialHub QR (the CLI accepts its decoded link/payload); the resulting request is scoped to that member and requires acceptance. A copied QR does not prove in-person meeting. Paid, validated profiles may appear in discovery and initiate remote requests, but blocks, request settings and abuse budgets still apply. The earlier five-free-stranger-requests cap is superseded. For v1, use one pending request per sender/recipient, an E2EE text-only first message and no attachment until acceptance; apply issuance/redemption budgets to invites and QR requests. The request preview for an incomplete free account can show its public username and email-confirmed state, without pretending it has a validated private face/profile. The backend checks capability provenance and request state, not E2EE text.

### Login, encryption and automatic restoration

```text
socialhub signup -> CLI requests email code -> user confirms -> CLI creates account master once
    -> CLI wraps/stores keys locally -> free account created, without public-profile visibility

socialhub login -> CLI creates receiving key and shows QR/link
    -> browser signs in, unlocks account master locally
       (password wrapper, usable passkey PRF wrapper or recovery method)
    -> user approves this CLI -> browser encrypts provisioning bundle to CLI key
    -> server relays ciphertext -> CLI decrypts and durably stores encrypted journal
    -> CLI fetches 30-day chat ciphertext, persistent contacts/posts and grants
    -> Rust crypto decrypts authorized content locally; live MLS state enrolls/resumes
```

The browser does not require a surviving old device when an existing credential can unwrap the master. Approval must bind the exact CLI receiving key and account, expire, be single-use, and complete only after durable local key storage. Signup works directly in the CLI; browser pairing and password/passkey recovery are ways to obtain an additional authorized CLI session. A passkey without usable PRF output cannot by itself unlock a PRF-wrapped account key, so the UX must surface the available fallback rather than silently create a new vault.

After provisioning, prefer a working OS keyring to protect the CLI's local journal unlock key; offer an explicit passphrase-backed mode where no suitable keyring exists. Never silently downgrade an existing keyring-backed installation to a weaker file when the keyring is locked or missing. The current prototype instead prompts for a password on every command. New devices get fresh MLS state; copying a journal between devices is not a supported sync mechanism. A compromised endpoint, terminal session or web app script can read plaintext in that endpoint, so client integrity remains part of the E2EE trust boundary.

The CLI is an E2EE endpoint: it encrypts chat messages, private posts, contacts and private attachments before upload and decrypts authorized ciphertext after download. The server sees public posts/events and routing/permission metadata. Profile-image validation and private-post media AI-origin checks intentionally disclose the selected rendition to a processor before final client encryption; chat media is not scanned automatically. Plaintext is visible to the local user/process, including terminal output and a downloaded file. Do not put message/post text in argv, shell history, logs or crash reports; the current prototype's positional `post`/`chat-send` text remains a pre-release exposure to correct.

## Processing boundaries

```mermaid
flowchart LR
    C[CLI: account-scoped local state] --> R[Rust client crypto and sync]
    R --> A[Authenticated API]
    A --> P[(PostgreSQL: durable records/outbox)]
    A --> S[(S3: encrypted media)]
    A --> D[(Dragonfly: rebuildable cache/limits)]
    A --> W[Workers: jobs/notifications]
    W --> P
```

The CLI is a normal client: it may decrypt its own authorized content locally, but has no backend master key or privileged plaintext endpoint. PostgreSQL holds authoritative records and jobs; Dragonfly loss must not lose messages, grants or entitlements. The server acknowledges sends only after durable state exists. Chat text stays on the server for the confirmed 30-day recovery window and chat attachments for seven days; posts and owner-only contacts use separate durable policies.

### Profile completion and private face image

```text
CLI resize/strip metadata -> quarantine exact rendition -> disclosed Sightengine/LLM check
    -> signed result bound to rendition + policy version
    -> allowed/review/rejected/error -> client encrypts permitted private rendition
    -> authorized S3/profile record -> met recipients receive only their granted keys
```

The processor temporarily sees the selected private face image, so CLI copy must say so before upload. The private profile remains E2EE for normal recipients after processing. Required checks in error/pending state do not pass. Detector scores do not by themselves delete accounts. The owner can inspect status/retry; exact provider, false-positive and appeal policy must be settled before processing real user photos.

### Connection, contacts and chat

```text
External QR/import -> owner-encrypted contact only
SocialHub QR/payer invite -> scoped pending request -> mutual acceptance
Paid validated profile -> in-app discovery -> remote pending request -> mutual acceptance
    -> identity pinned/optionally independently verified -> recipient-bound met grants
    -> private profile and permitted met posts become readable

Chat plaintext on device -> Rust MLS/envelope encryption -> ciphertext API/outbox
    -> recipient devices decrypt locally; group membership updates MLS state
```

Scanning a QR does not bypass consent. The met key is not printed in a QR or sent to the server in cleartext. Device and peer identity changes need explicit error/recovery states. Automatic chat scans are out of scope; a later `chat scan-ai` would upload only the user-selected media after disclosure, under a separately accounted scan allowance. Message-request digests, age gates and read receipts require their own contracts and must not expose message plaintext.

### Posts, replies and feed

```text
Public text/media -> server-side moderation/AI-origin pipeline -> publish cleartext
Private text -> random post key -> one author-audience wrapper -> publish ciphertext
Private media -> disclosed AI-origin scan of exact rendition -> encrypt -> publish
Reply -> repeat with reply author's selected audience, independent of parent
Feed -> server checks metadata/parent notice eligibility -> client fetches grants
     -> local decryption; unauthorized reply shows only username/time notice
```

Only readers of a private parent can receive its reply notices. A public reply under a private parent must not quote private parent text automatically. A client with Alice's met key cannot decrypt Bob's met-only reply unless Bob independently granted it. Feed pagination must batch distinct missing grants and distinguish key-sync-pending from forbidden. A community mention, topic tag, translation or future Fediverse source never widens private-post decryption rights. Public content can be moderated/indexed on the server; private text is report-disclosed, not routinely server-scanned.

### Events and later location features

For v1, event commands validate time, HTTPS external links, ownership and entitlement before durable create/update/join/leave. Attendance visibility must be explicit before showing joined people. A later `people meetup` or arrival/co-presence command would carry an audience, approximate location, expiration and **bilateral** consent state; the service must not infer or notify co-location from one user's opt-in alone. External event search through OpenMates, trending topics and Fediverse are separate jobs and source-attribution rules, not prerequisites for basic Events.

## First executable CLI acceptance slice

1. CLI signup requires a confirmed email and creates the account master once without payment. A separate browser-led CLI `login` restores that master, including with no surviving old device. Later paid, validated profile completion can make the account publicly visible; pending/retry states remain explicit.
2. Two CLI accounts initiate and accept a met request; an unrelated account and a pending requester cannot decrypt the private profile or met post.
3. Direct/group chat survives restart and lost cache, obeys message/file expiry and never uploads automatic scan plaintext.
4. Public/met/close posts and independent replies preserve the Alice/Bob/James notice and wrong-key cases; media result receipts match the final bytes.
5. Event create/list/show/update/join/leave obey paid/free and attendance-visibility rules; update/leave are not yet implemented.

Only after this slice is stable should a TUI render the same commands and state transitions. A TUI is a presentation layer; it must not own a second crypto or authorization implementation.
