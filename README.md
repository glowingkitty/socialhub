# SocialHub core prototype

**SocialHub is the current repository codename.** A [preliminary naming review](docs/reports/name-assessment-2026-10-11.md) recommends a more distinctive outward-facing name before launch because other social-media software and an Apple social client already use it. No rename has been chosen.

The core prototype runs a Rust/Axum API and worker, PostgreSQL through SQLx, encrypted S3 objects, a rebuildable Dragonfly cache, and a Rust CLI using the shared Rust client core. A minimal JavaScript browser client exercises the same Rust cryptography through WASM. Both OpenMLS and mls-rs remain executable candidates; no production library choice is finalized.

**Selected target, 2026-10-24:** Rust backend/workers/CLI and shared Rust client core; React/TypeScript/Vite as a static browser-rendered frontend; SwiftUI for iOS/iPadOS/macOS/watchOS. No SSR or production Node application server. The backend, worker, CLI, client workflows, migrations and acceptance tooling have been ported from Python. See the [migration evidence and limits](docs/reports/rust-migration.md). The React migration preserves the UI dummy and local fixtures; encryption/decryption, sync and full-core WASM integration are separate work. See [React migration evidence](docs/reports/react-migration.md). See the [architecture decision](docs/specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24) and [migration sequencing](docs/reports/rust-stack-evaluation.md#recommended-sequencing-not-additional-work-already-performed).

A separate responsive React UI playground now implements the Figma people, posts, events, spaces, chats, contact and profile screens with browser-local fixtures. It does not connect to this API or change its security guarantees. Apple apps come later. Profile validation and detailed post moderation are deferred for the next discussion. Production public posts stay pending moderation; local fixtures are explicitly enabled and never count as real safety validation.

Track implemented/tested milestones and release gates in [the implementation plan](docs/implementation-plan.md). See [test evidence](docs/reports/core-validation.md), the [MLS comparison](docs/reports/mls-comparison.md), and the [native Apple crypto spike](docs/reports/apple-crypto-spike.md).

The [2026-10-11 mindmap update](docs/specs/source-notes.md#updated-mindmap-2026-10-11) preserves proposed product features. The historical [2026-10-20 Rust stack decision](docs/reports/rust-stack-evaluation.md) records the backend decision; the [2026-10-24 architecture](docs/specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24) supersedes its web framework choice.

## Responsive UI playground

See [frontend/README.md](frontend/README.md) for the new React app, three URL-selectable color palettes, `/dev/preview` component library, local checks and captioned browser proof. The [artboard explorer](https://socialhub-ui-demo.vercel.app/dev/artboards) covers compact, phone, tablet and desktop states. Its local example data stays in browser storage. Current deployment verification is recorded in [the Vercel setup](docs/ui/vercel-setup.md). The existing crypto/browser prototype below is separate.

```bash
pnpm --dir frontend install --frozen-lockfile
pnpm --dir frontend dev
```

## Run the core prototype locally

Requires Docker Compose, Rust, and Node/pnpm for browser checks and frontend tooling. The bootstrap installs Rust locally if needed; it downloads official Rust/tool crates and does not change shell startup files.

```bash
scripts/bootstrap-crypto.sh
docker compose up -d
cp .env.example .env
scripts/cargo.sh run --locked -p socialhub-server -- init-db
scripts/cargo.sh run --locked -p socialhub-server -- serve
```

Open [http://localhost:8017](http://localhost:8017). API behavior is described in [the client specification](docs/specs/api-clients.md) and exercised in [Rust integration tests](crates/socialhub-server/tests/parity.rs). Services bind to localhost: PostgreSQL 5457, Dragonfly 6387, S3 9017, app 8017. Garage is a local S3 substitute; production storage configuration is separate. The default secrets are development fixtures. Use TLS and configured credentials outside localhost.

Schema changes use SQLx migrations in `crates/socialhub-server/migrations/`. `init-db` creates a bucket and upgrades development schemas. The initial migration also adopts the previous Alembic 0001 schema without replacing stored keys/data; an upgrade fixture checks this. Review and back up deployment data before running `socialhub-server migrate` with its configured credentials.

To process message/object expiry and notification outbox entries:

```bash
scripts/cargo.sh run --locked -p socialhub-server -- maintain
# Or run continuous maintenance:
scripts/cargo.sh run --locked -p socialhub-server -- worker --interval 5
```

Schedule maintenance regularly in a deployment. There is no deployed backend infrastructure, SMTP provider, billing integration or moderation provider in this prototype. The separate static UI testing site uses browser-local fixtures. Dev email codes are stored in `.local/development-mailbox/<verification_id>` with restricted file permissions; the API never returns the code. SMTP supports STARTTLS when configured.

## CLI journeys

Build the binaries with `scripts/cargo.sh build --locked -p socialhub-cli -p socialhub-server`; they are written to `target/debug/socialhub` and `target/debug/socialhub-server`. The commands below exercise the development prototype. Free `socialhub signup` remains a product CLI command and must confirm email ownership; the current prototype uses separate `email-code` and `signup` steps. `socialhub login` stays separate for returning/additional devices, with browser QR/link approval intended to be folded into it. Payment and validated profile completion happen later before in-app discoverability; basic encrypted chat remains free. Routine device/key/history sync will be automatic, with device revocation in browser Security settings. The proposed production rule that free accounts are hidden from discovery and can initiate a connection only through a payer invite or another user's QR is **not implemented** in this prototype; the earlier five-free-requests proposal is superseded.

Passwords and email codes are prompted, never passed as command arguments. Each session file contains an encrypted device journal and public credential-wrapper metadata. Choose a separate `SOCIALHUB_SESSION` path for another account/device. A lock and atomic fsync/replacement protect the CLI journal. Avoid copying a live journal to another device; fresh login creates a new device identity.

```bash
export SOCIALHUB_SESSION=.local/client/alice.json
target/debug/socialhub email-code alice@example.test
# Read the local development mailbox or delivered email.
target/debug/socialhub signup alice@example.test alice VERIFICATION_UUID
target/debug/socialhub add-contact "A friend" --phone +491234567
target/debug/socialhub contacts
target/debug/socialhub import-contacts contacts.vcf
target/debug/socialhub import-signal 'https://signal.me/#p/+491234567' 'A Signal contact'
```

Contacts use the full model of the web demo and sync across devices (see [contact sync](docs/specs/contact-sync.md)): `socialhub contacts add|edit|show|delete|sync|photo`, `--offline` for queued edits, `--json-file` to keep private fields out of process arguments. `SOCIALHUB_API_URL` replaces `--api-url`. An optional recovery key (`socialhub recovery-key create`, then `socialhub recover EMAIL` on a fresh device, with an emailed code) helps if the password is forgotten. A new device gets the account's key material only after an email code, a passkey or pairing (`socialhub key-releases` lists every release); see [account recovery](docs/specs/account-recovery.md).

A Signal username QR may contain an opaque identifier, not a phone number. Import preserves the actual link, contacts nobody, and creates no SocialHub relationship.

```bash
target/debug/socialhub connect BOB_ACCOUNT_UUID
target/debug/socialhub requests
target/debug/socialhub accept REQUEST_UUID
target/debug/socialhub share-keys
target/debug/socialhub connection-code
target/debug/socialhub verify-connection BOB_ACCOUNT_UUID
```

Opening/scanning a connection link preselects the person; sending and accepting remain explicit actions. The QR fragment includes an identity fingerprint, not a private audience/master key. A one-way scan verifies that displayed identity to the scanner; compare reciprocally for mutual verification. Remote discovery starts with directory trust and pinned identities; an unexpected identity change stops processing.

```bash
target/debug/socialhub development-entitlement
target/debug/socialhub post 'Hello friends' --audience met
target/debug/socialhub feed
target/debug/socialhub post 'Reply' --parent PARENT_POST_UUID
target/debug/socialhub replies PARENT_POST_UUID
```

The entitlement command works only with both development flags. Public is the reply default. Private publishing is text-only in this client; media processing will be designed next. The server does not implement a general proof that arbitrary encrypted payloads contain approved media.

```bash
target/debug/socialhub chat-create BOB_ACCOUNT_UUID CAROL_ACCOUNT_UUID
target/debug/socialhub chat-send CHAT_UUID 'Hello'
target/debug/socialhub chat-history CHAT_UUID
target/debug/socialhub chat-sync CHAT_UUID
target/debug/socialhub chat-add CHAT_UUID CAROL_ACCOUNT_UUID
target/debug/socialhub chat-remove CHAT_UUID CAROL_ACCOUNT_UUID
target/debug/socialhub retry
target/debug/socialhub send-file CHAT_UUID ./photo.jpg
target/debug/socialhub download-file CHAT_UUID MESSAGE_UUID ./download.jpg
```

Images and videos use chunked end-to-end encrypted media instead (`socialhub media send CHAT_ID clip.mp4 --preview thumb.jpg`, `media download … --range OFFSET:LEN`, `media post …`, `media resume`), up to 2 GiB; see [media](docs/specs/media.md).

Chat is available on the free account. Daily message limits are 50/500/1,500 for free/basic/creator. Upload reservation limits are 1/4/10 GiB daily, measured as encrypted object bytes, enforced in PostgreSQL. Contact attachments have a provisional 50 MiB persistent storage budget. The prototype file limit is 4 MiB plaintext; larger videos need chunked streaming encryption. Original filenames travel only inside encrypted manifests. Chats/media are not automatically scanned.

## Recovery

Fresh password login restores the same master, persistent contacts/posts, and granted recent chat archive; it never generates an empty replacement vault. Browser users can enroll a PRF-capable passkey after signup and then log in with that passkey. Virtual-authenticator PRF is tested; physical authenticator coverage and passkey-first signup remain release work.

```bash
export SOCIALHUB_SESSION=.local/client/new-device.json
target/debug/socialhub login alice@example.test
# Alternatively, approve a separate CLI from the authenticated browser:
export SOCIALHUB_SESSION=.local/client/paired-cli.json
target/debug/socialhub pair
```

Pairing sends only a recipient-encrypted packet through the service. The CLI owns the ephemeral private receiving key; the browser checks the fragment's target key. Approval expires after five minutes and is acknowledged after local persistence. Pairing's prompted password protects this local journal, not the account's server credential wrapper.

A fresh device can read recent history immediately. CLI sessions renew expired authentication tokens without replacing their journal. For live MLS sending, the chat owner adds its published device package using `chat-add CHAT_UUID ACCOUNT_UUID --device-id DEVICE_UUID`. If the owner lost its live state, `chat-recover CHAT_UUID` explicitly creates a fresh MLS group, preserves archive access, and invites peers with available packages. An unavailable peer/device remains pending enrollment. Do not restore old sending ratchets from account recovery.

The server retains messages for 30 days and chat attachments for seven days. Reading/syncing retains messages in the encrypted local journal. An older message never downloaded before server expiry cannot be reconstructed. A surviving device can relay its local archive to another device of the same account:

```bash
target/debug/socialhub history-export CHAT_UUID > encrypted-transfer.json
target/debug/socialhub history-import encrypted-transfer.json
```

Transfer chunks are owner-only, independently encrypted objects with a one-hour expiry. The manifest is encrypted with the owner master; import is idempotent and copies no live MLS state. It preserves old messages, not already-expired attachments. Contacts, posts and their audience grants never inherit chat TTL.

## Verify

The full suite runs in an E2B sandbox, never on the shared dev server and never in GitHub Actions
(disabled, owner rule 23 Nov 2026): commit, then `scripts/e2b.sh rust-test` (Postgres, Dragonfly
and Garage S3 are started inside the sandbox), `scripts/e2b.sh rust-lint`, `scripts/e2b.sh web-core`
or `scripts/e2b.sh bench`; see AGENTS.md "Testing and CI". Locally, while debugging, run one filtered test:

```bash
docker compose up -d
scripts/cargo.sh test --locked -p socialhub-server --test parity hundred_readers_thousand_posts
scripts/cargo.sh run --release --example compare
```

Tests need local services and built native/WASM artifacts. They use isolated PostgreSQL schemas and S3 buckets, not production accounts. The scaling fixture measures post/grant/query growth with 100 synthetic admitted readers and 1,000 real encrypted API publications; it is not a concurrent load/capacity claim. Results and remaining gates are documented in [core validation](docs/reports/core-validation.md).

## Licence

SocialHub is planned to be released under the AGPL-3.0. Whether it is "-only" or "-or-later" is still undecided. The repository is not published yet and has no `LICENSE` file yet. See the [licence decision and dependency audit](docs/reports/licence-agpl.md).
