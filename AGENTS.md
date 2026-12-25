# SocialHub working conventions

- Codex chats run on `gpt-6.2-sol` (`gpt-6.2-astra` only when the owner names it) at most at medium effort; helpers keep the chat's model, low effort for routine work and medium for bounded debugging. Delegate only independent tasks when useful.
- This model preference never applies to OpenMates inference: retain automatic routing without model/provider flags, mentions, or account overrides.
- The backend/workers/CLI and shared native client core are implemented in Rust. The web UI uses static browser-rendered React/TypeScript/Vite in `frontend/`; SwiftUI is selected for iOS/iPadOS/macOS/watchOS. No SSR, production Node application server or Python application/tooling. The Python implementation was retired after parity checks; see [migration evidence](docs/reports/rust-migration.md). Read [the architecture decision](docs/specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24) and [.agents/rules/frontend.md](.agents/rules/frontend.md) for relevant work. Keep client/server dependencies separate; full-core web/Apple bindings and Watch support require their own validation.
- The web app remains a UI dummy using browser-local fixtures. TypeScript fixture actions and persistence are permitted; production reusable domain/headless operations, encryption/decryption, authentication/storage policy, sync, reconnect and recovery belong in the shared Rust core. Web will reuse it through WASM, CLI/TUI natively, and Apple through native bindings. React owns presentation state, accessibility, animation, navigation and thin browser APIs. Do not implement or claim production core integration as part of UI work.
- Relevant adapted skills live in `.agents/skills/`: `figma-reference`, `verify-component-preview`, `verify-ui-change`, and `create-demo-video`. Read the relevant `SKILL.md` when using one.
- Run local component preview verification before broader UI flows. Preview fixtures live beside components in `frontend/src/lib/components/`; capture `/dev/preview/<Component>?chrome=0`.
- Run web and Rust builds, suites and proof capture in E2B. Keep dev-host checks lightweight,
  such as Git, formatting and single-file lint. Inspect results before claiming success.
- Keep real interaction recordings, WebVTT captions, and reviewed proof evidence for material UI work; do not substitute a slideshow for browser video.
- Never enable or use Vercel Turbo machines. Use default build resources with no additional-cost build settings. Browser proof runs locally and requires no deployment.
- Discord: when the owner asks for a notification, or a remote/long task finishes or is blocked on them, send exactly one push with `scripts/discord-notify.sh done --summary "<one short sentence, ≤110 chars>" --attach <screenshot/video>…` (see "Proof on Discord") or `ask --question "…" --recommendation "…"` (never for progress). It uses the same Discord channel and webhook configuration as OpenMates without copying it, and it is this project's done-signal: a confirmed push also writes the chat-lifecycle marker exactly like OpenMates' `agent_question.py`, so the supervisor counts the chat as done (✅) or waiting on Marco (❓). Use this script, not OpenMates' `agent_question.py`. Register long-running E2B work before ending a turn. A lifecycle wake belongs to the existing chat and is never a task for a new chat. Never print, log or commit webhook URLs.
- Cost approvals: one short SocialHub Discord message with a table of what gets created and
  its monthly price, plus the total; ask yes or no. The owner's verified reply authorizes the
  listed costs. Give no commands.
- **Test status at chat start**: read `~/projects/socialhub/.local/test-status.md` (written by the full run). It lists the tests failing on `dev`. Quarantined ones belong to their area owner; a failure attributed to your chat is yours to fix first (see "Shipping and tests").
- Never commit, upload, or log a real Signal export or its contents. Import tests and proof use synthetic exports only.
- Preserve unrelated changes, credentials, and private data. Do not add approval ceremonies for local, reversible implementation or verification already within scope.

## Shipping and tests (Marco's rules, 11 and 22 Dec 2026)

- **Only `main` and `dev` exist.** Never create another branch, local or remote; the
  `reference-transaction` hook refuses it. Work in a detached worktree:
  `git worktree add --detach ../socialhub-<topic> origin/dev`. On the dev host set
  `git config --local projectBranchPolicy.repoHooksPath .githooks` (elsewhere `core.hooksPath`).
- **Submit small and often**: commit, then `scripts/ci-submit.sh` from the worktree (Tier 1: Apple
  compile for iOS, macOS and Watch plus affected tests on GitHub's free macOS runners, web lint,
  unit and affected specs on E2B). A green candidate fast-forwards `dev`; rebase and resubmit if
  `dev` moved. Keep one open candidate per chat. Remove the worktree once its work is on `dev`.
- **A test is part of the change.** The hooks refuse a commit that removes an accessibility
  identifier, `data-testid` or English string that a test still uses, and a UI or logic change
  without a test change unless the message says why (`Test-Impact: none - <reason>`). Update the
  tests of the screen you change in the same commit. Delete an outdated UI test when another test
  (kit, unit or web) covers the same behaviour.
- **Quarantine** (`tests/quarantine.json`): known failures from before 22 Dec, each with an area
  owner (`docs/areas.json`) and a deadline. They still run and are reported but do not block. The
  list only shrinks: remove an entry in the commit that fixes or deletes the test; never add one.
  **Core flows** (`tests/core-flows.json`: login, chat message, photo post, calls, adding a
  contact) are never quarantined. Any other failure blocks.
- **You own your red.** The full run names the change that broke a test and wakes its chat. Fix
  it before any other work; its commit carries `Fixes-Red: <test>` (Tier 1 refuses other
  submissions meanwhile). If it stays red for 4 h and blocks other chats, the controller tells
  Marco and reverts it on `dev`; your worktree keeps the work, so fix and resend.
- **Full run**: overnight, one slice an hour from 22:00 to 03:00 UTC (or `scripts/ci-full-run.sh`).
  Each slice runs a sixth of the Apple UI classes plus all core flows, and every web, Rust and CLI
  suite; a night covers everything. A green run fast-forwards `main` (staging, production).
- **TestFlight** is built from `dev` at 08:00, 13:00 and 18:00 UTC when its core flows pass.
  Tier 1 registers Apple changes automatically. Web dev deploys follow `dev`.
- Done means Tier 1 green, the change on `dev`, and the TestFlight build containing it where
  applicable. See [CI pipeline](docs/runbooks/ci-pipeline.md).
- Handle routine build and queue operations directly, including unblocking, requeueing, clearing confirmed stale locks and retrying. Ask Marco only about decisions involving costs, production, security or privacy trade-offs, architecture, legal matters, data deletion or publishing.

## On-device AI model downloads (Marco’s rule, 12 Dec 2026)

- Web and Apple automatically download models up to and including 30 MB (30,000,000 bytes), without consent or a Download button. Start when the feature first needs the model or after idle time following startup. Never block first paint.
- Keep a persistent, versioned cache in Cache Storage or OPFS on web and Application Support on Apple. Verify the pinned hash before use, and retire stale versions. Count all files of a model toward its size.
- Models above 30 MB require one-time consent showing the download size. Use Wi-Fi by default and show download progress with a ring.
- Settings → Storage lists each downloaded model with its size and a delete control. A deleted small model can download again when its feature is next used.

## UI text is translated (owner rule, 7 Dec 2026)

SocialHub's UI is in English, German, Spanish and French (more to come). **Never write UI text as a
literal**: add it to `frontend/src/lib/i18n/messages/en/<namespace>.json` **and** `de`/`es`/`fr`
(natural, informal du/tú/tu, glossary terms), run `node frontend/scripts/i18n.mjs build`, and use
`t("ns.key")` on the web and `L10n.Ns.key` on Apple, with the same key on both. Dates, times,
numbers and durations go through `frontend/src/lib/i18n/format.ts` / `L10nFormat`. Content people
write is never translated. `pnpm --dir frontend check` fails on hard-coded UI strings, missing
translations and invalid ICU messages. Details, glossary and how to add a language: `docs/i18n.md`.

## App-wide presentation rules

- Open every creation flow directly in a bottom sheet that slides up over blurred app content.
  Respect Reduce Motion. Every app-owned modal or overlay blurs the background.
- Give every labelled option a real icon glyph, including message long-press menus, other
  options menus, lists and choosers. Preserve the existing
  colourful styling where called for. A plain coloured circle is never an action icon.
- Go directly to the requested screen. Add an intermediate chooser only when Marco explicitly
  asks for one. The People plus opens Add contact. Contact import starts at Import instead
  inside Add contact.
- Design rules (owner, 19 Dec 2026), web and native: group content into sections, each with a heading
  that has an icon (shared `SectionHeader`, icon required); build screens from shared components
  (SectionHeader, info row, messenger tile, bottom sheet, buttons), same on both; no one-off layouts.
  `frontend/tests/unit/section-headers.spec.ts` checks the profile and form screens.
- Placement (owner, 20 Dec 2026), web and native: floating view controls (grid/list, map, filter) always
  sit BOTTOM LEFT, stacked, in Posts, People, Events, Spaces and every profile tab, never inline at
  the top (`ViewControlsDock`, `ViewControls`). Secondary actions (report, more) go in a "…" at the TOP
  RIGHT of a full-screen view, styled like the close button; like, comment, share stay in the side stack.
  Tests: `floating-controls-placement.spec.ts`, `ViewControlsPlacementUITests`.
- Use the shared sheet and menu primitives and verify blur, placement and action icons in the
  affected web and Apple flows. See [the design system](frontend/src/design-system/README.md#sheets-and-action-menus).

## Privacy (HARD RULE, Marco, 23 Dec 2026)

The server stores only what it cannot work without. It must never be able to read or derive who
knows whom, who talks to whom, or who goes where. Any new server field, table, log line, push field
or third-party call about people needs a written reason in the data inventory and Marco's yes. The
commit hook and the required check `privacy-guard` enforce `privacy/allowlist.json`
([how](scripts/privacy/README.md)). A `PA-n` requirement ([spec](docs/specs/privacy-architecture.md))
without a passing test is not done.

The Learn more privacy sheet always mirrors what is live (Marco, 23 Dec 2026). A change to what the
server stores, sends or logs (the allowlist) comes with an update of the sheet in German and English,
or a reason in `privacy/sheet-reasons.jsonl` why the text still holds; the guard enforces it. Sheet
files have `learn-more` or `privacy-sheet` in their path and a language part (`en`, `de`). Switching a
privacy stage on in production updates its sheet in the same release; the stage isn't done before
that. Tell the chat that owns the sheet what changes before each switch, and never describe
something that isn't switched on. Until the old readable connection data is deleted, nobody may
claim that the server can't know who knows whom; before an outside review, say "built on the same
ideas as Signal", never "matches Signal".

## Private data at rest (owner rule, 19 Dec 2026)

No private data in clear on any client. Use the core journal or the sealed stores (web
`lib/secure-store.ts`, Apple `Core/SecureStore.swift`); only public data and preferences stay
clear. Migrate old plaintext, then delete it. New storage goes in `docs/legal/data-inventory.md`;
`scripts/check-private-storage.mjs` checks it.

## Web and Apple parity: HARD RULE (owner rule, 23 Nov 2026; tightened 28 Nov 2026)

**Every change to the web app MUST also be implemented in the native Apple app (iOS/iPadOS and
macOS, `apple/`) in the same task, and the reverse.** The two apps look and work the same. A task
that changes anything visible or interactive under `frontend/src` (or the Apple UI) is **not done**
until all of this is true:

1. **Web first**: the web change is implemented, checked and committed.
2. **Then Apple**: the same change is implemented in `apple/` following `apple/AGENTS.md`, for
   iPhone, iPad and Mac, with tests (kit tests, XCUITests, a named screenshot per new or changed
   state matching a web state in `frontend/scripts/apple-reference.mjs`). Live features use the
   shared Rust core through UniFFI against the same API as the live web build; no fixture stand-ins
   for something the web does live.
3. **Built and tested**: record the exact Tier 1 result and the TestFlight build from `dev`. Use the build Mac for the TestFlight release and any expressly
   requested check on a connected device.
4. **Explicit parity pass**: compare the web and Apple states side by side (the web reference
   screenshots and the Apple code and views) and list every remaining difference in the done
   push and in `apple/README.md`, each marked as an allowed exception (below) or as a defect with
   its follow-up in "Pending web changes".

Only when the Apple part is impossible in the task (not merely long) may it go to an Apple chat
(`scripts/claude-remote.sh launch …`), tracked in the done push and in `apple/README.md` "Pending web
changes"; the task is then reported as not finished.

Allowed differences (keep this list short; anything else is a parity defect, and every difference
you rely on is named in the done push):
- Native-only:
  1. Camera QR scanning (VisionKit / AVFoundation) and QR from a photo; NFC tag reading.
  2. Haptics (likes, saves, swipe lock-in/unlock/snap, send).
  3. Local notifications (UNUserNotificationCenter) for chat reminders; web uses browser notifications/toasts.
  4. Maps: Apple Maps (MapKit) tiles instead of OpenStreetMap tiles; pins, clusters and controls match.
  5. System pickers where the OS owns the flow (photo picker, file importer, date/time wheel in
     custom dialogs, share sheet, permission prompts) and native keyboard behaviour.
  6. Platform conventions: status bar/home-indicator safe areas, edge-swipe back, Mac window sizing,
     macOS sheets instead of full-screen covers, and copy saying "this device" instead of "this browser".
- Web-only: browser storage and its limits (IndexedDB/localStorage, "this browser" copy, storage
  eviction warnings), browser permission/notification prompts, WebAuthn/passkey browser dialogs
  where the OS has its own (the confirmation flow itself must exist on both), keyboard shortcuts,
  file inputs and drag and drop, URL/deep-link routing details, PWA install.

### Apple releases on the build Mac
Every chat on the dev server uses this; nobody needs to sit at the Mac (it only has to be awake).
Details: `apple/README.md` "Build and test on the Mac" and "TestFlight release".
- **Connection**: SSH over Tailscale to Marco's Mac. Target, Mac checkout, team id, App Store
  Connect API key path and build keychain come from `~/.config/socialhub/apple-remote.env` on the
  dev server (mode 600, never committed, never printed). "offline or asleep" means: Marco wakes the
  Mac and checks Tailscale.
- **Push first**: the Mac builds only commits on `origin/main`; the script moves the Mac checkout to
  exactly that commit (local Mac changes are saved on a `backup/<time>` branch first).
- **One Xcode job at a time** (8 GB Mac): every step takes the Mac's Xcode lock and waits for it;
  never start a second run while one is going, and never kill another chat's run.
- **One TestFlight build at a time**: the Xcode lock queues runs; check `pgrep -f apple-testflight.sh`
  on the Mac before starting and wait instead of starting a second one.
- **Disk-space pre-flight**: automatic on the Mac; never ask Marco to free disk space
  ([runbook](docs/runbooks/testflight.md#disk-space-pre-flight)).
- **Where things run** is the shared rule (owner, 23 Dec 2026): the build Mac does TestFlight and
  App Store deployment only, never simulator checks or tests, also not as a fallback; GitHub runs
  only Apple builds and simulator tests through the shared queue; everything else runs on E2B.
- **Batched TestFlight** (owner rule, 6 Dec 2026): chats never start a TestFlight release (or an
  archive build) themselves. After pushing, a chat whose work needs TestFlight runs
  ```sh
  scripts/testflight-batch.sh request [--commit <sha on main>]   # default HEAD; registers a waiter
  ```
  and ends its turn without polling. At most one release per hour, from the latest `origin/main`;
  the chat is woken with the build number, then sends its done push (name the build). A failed build is
  reported to the chat that most likely broke it, which submits the fix through dev. `SOCIALHUB_TESTFLIGHT_DIRECT=1` only
  when Marco asks for an immediate build in that chat. Details: [runbook](docs/runbooks/testflight.md).
  **Versioning (owner rule, 19 Dec 2026):** bump the minor `MARKETING_VERSION` in `apple/project.yml`
  (0.3.0, 0.4.0, ...) for each bigger feature drop, in the commit that starts it; iOS, Mac and Watch
  share it. The build number is a plain count (1, 2, 3 ...) per upload and restarts at 1 for every new
  version (App Store Connect only needs it to rise within a version); the release script counts it on the
  dev host (`node scripts/testflight-notes.mjs next-build <version>`). **What to Test is generated**,
  never edit `apple/TESTFLIGHT_NOTES.md`: add one short plain sentence per user-visible change to
  `apple/TESTFLIGHT_PENDING.md` in the same commit (`node scripts/testflight-notes.mjs add new|fixed
  "..."`; no hashes or internal terms). The upload lists them under "New in this build" (only changes
  since the previous uploaded build, New / Fixed), then clears them, and adds "Worth testing" (features
  of the last 14 days, max 5). Nothing user-facing: add nothing ("Small fixes and improvements"). Each
  build then needs Marco's export-compliance answer in App Store Connect.
- **Needs Marco** (send one `ask` push with the exact step and stop): Mac unreachable, a login or
  password prompt, an expired API key or certificate.

## Proof on Discord (owner rule, 23 Nov 2026)

Every `done` push (and milestone push) attaches real screenshots and a short screen recording of
the changed flows: `scripts/discord-notify.sh done --summary "…" --attach FILE …` (max 10 files,
~9.5 MB; large files are re-encoded with ffmpeg). The script refuses a `done` push without a
screenshot or video unless `--no-proof "<why>"` (research, backend, docs, tooling), which shows a
loud "No screenshot or video" line. Modelled on OpenMates' `push_proof.py`, kept in this repo.

- Web changes: `node frontend/scripts/proof-capture.mjs --name <flow> --hash <section>
  [--steps frontend/scripts/proof-steps/<flow>.mjs] [--base <preview-url>]` records phone (390×844)
  and desktop (1440×900) screenshots plus H.264 videos of the flow with real motion; it prints the
  `--attach` arguments. Write a small steps module for the changed interaction. Record it in E2B
  (`scripts/e2b.sh --proof-dir <dir> proof <same args>`), not on the dev server.
- Apple changes: attach the web proof of the same flow and name the parity differences in the
  summary (Apple tests and screenshots are not run on the Mac; owner rule, 28 Nov 2026). Earlier
  Mac screens in `.local/apple-release/<build>/screens/` may be attached when they still match.
- Proof goes only to the owner's private channel; never commit it (`test-results/`, `.local/`),
  keep it out of the repo.

## Testing and CI

- **A push or release runs only the tests of what changed plus a few core flows**; full suites (rust-test,
  web-core, Apple) run overnight, once a day. A check over 20 minutes is a defect: fix it, never raise its limit.

Apple builds and tests run on GitHub-hosted macOS. Use Tier 1 before integration and Tier 2
for the shared full run. Use the existing targeted Apple rerun only for diagnosis. The nightly
report reads the shared full run rather than scheduling another one. See
[CI pipeline](docs/runbooks/ci-pipeline.md) and [daily tests](docs/runbooks/daily-tests.md).

**Linux suites run in E2B**, never on the dev server, the same way OpenMates runs its CI: a fresh
Linux E2B sandbox (Debian, 8 vCPU / 8 GB, Rust, Node 24, Playwright Chromium; slot and budget
accounting shared with the dev server's other E2B work) gets one committed revision via `git archive`.
`scripts/e2b/suite.sh` runs inside it and `scripts/e2b/services.sh` starts Postgres 16, Dragonfly and
Garage S3 without Docker, on the compose.yaml ports. Commit first: uncommitted edits are not tested.

```sh
scripts/e2b.sh frontend                      # tsc, unit specs, production build
scripts/e2b.sh playwright --shard=1/4        # component + flow specs (no @motion); 4 shards in parallel
scripts/e2b.sh playwright tests/flows/x.spec.ts -g "case"   # one spec while debugging
scripts/e2b.sh motion                        # @motion specs, serial
scripts/e2b.sh rust-lint                     # cargo fmt --check, clippy -D warnings, wasm32 checks
scripts/e2b.sh rust-test                     # workspace tests + Postgres, Dragonfly, Garage S3, 3 browsers
scripts/e2b.sh web-core                      # real-backend e2e: WASM core + server + CLI + Playwright
scripts/e2b.sh bench                         # scale/media + WASM benchmarks (release build)
scripts/e2b.sh all                           # every suite except bench, one sandbox
scripts/e2b.sh --revision <sha> shell -- <command>   # anything else, after the base setup
```

- Long suites outlast a turn: start them with `run_in_background` (Claude) or a background job with a
  completion waiter (Codex) and end the turn; the completion wakes the chat. Don't poll.
- Report the final `E2B <suite> passed|failed(N) <sha> <time>` line. Never claim a pass from another
  commit's run. A test that only passed on retry is a defect to fix.
- The runner path is configurable (`SOCIALHUB_E2B_RUNNER`, `SOCIALHUB_E2B_PYTHON`); it has no
  dev-host fallback. If E2B is unavailable, say so in the done push instead of running suites locally.
- On the dev host keep to editing and preview work: `pnpm --dir frontend check`/`build`/`proof`,
  `/dev/preview` captures, `cargo fmt/check/clippy/build`, and while debugging one targeted spec or
  one package-filtered Rust test. `.claude/hooks/test-guard.sh` blocks local suites
  (`SOCIALHUB_ALLOW_LOCAL_SUITE=1` only when Marco asks in that chat).
- Verify the affected flow in E2B before promoting a Vercel preview, and include the E2B result
  line in the Discord done push.

## Heavy work runs in E2B; low memory resumes by itself (owner rule, 6 Dec 2026)

The dev server is shared by many chats and has no swap; low memory kept killing staging deploys
and TestFlight runs. E2B credits are plentiful, so heavy work goes there and the dev server only
triggers and waits. Details and measurements: `docs/handovers/2026-12-06-e2b-heavy-work.md`.

- **Staging deploys**: only `scripts/staging-deploy.sh [--revision REV] [--parts server,web]
  [--expect TEXT]` (Bash `run_in_background`, ~20–30 min). It builds the server and web images
  from `infra/staging/Dockerfile` in an E2B sandbox, downloads them, then under the shared staging
  lock (`.local/staging/deploy.lock`) loads them, migrates, restarts, uploads the web bundle to
  Vercel and checks the public alias. A revision older than what staging runs is skipped (a newer
  deploy already contains it). Quote its final `STAGING deployed …` line. `scripts/staging.sh …
  build|up`, `docker build` and the old `.local/staging/deploy-*.sh` scripts are blocked by the
  Bash guard. See `docs/specs/staging-deploy.md`.
- **Builds and suites**: run web and Rust test suites, build/check/clippy, WASM builds and Docker
  image builds in E2B. Use `scripts/e2b.sh <suite>` or `scripts/e2b.sh --repo "$PWD" shell -- <command>`.
  For supported proof suites, `--proof-dir DIR` returns the sandbox files. Submit Apple builds and
  tests through the GitHub Apple queue. Keep the dev host for editing, formatting and quick
  single-file lint checks.
- **Proof recordings in E2B**: `scripts/e2b.sh --proof-dir .local/proof/<flow> proof --name <flow>
  --hash <section> [--steps …] [--base <url>]` runs `frontend/scripts/proof-capture.mjs` in the
  sandbox (its own Vite dev server, Chromium/WebKit, ffmpeg) and brings the screenshots and videos
  back for `--attach`. Vite dev servers stop after 60 idle minutes or when their chat closes
  (`infra/dev-host/`).
- **Long runs survive memory pressure**: start long dev-server runs (staging
  deploys) with `scripts/job.sh start <name> [--mac-testflight-idle] -- <command>`, then
  `scripts/job.sh wait <name>` with Bash `run_in_background`. The job is a systemd user unit, so
  Claude Code's low-memory reaping cannot stop it, and it waits until the host has memory (and,
  with `--mac-testflight-idle`, until the Mac's TestFlight build is done) before it starts.
- **Auto-resume, never ask**: a run stopped for low memory (Claude Code's "stopped because the
  system is running low on memory" notice, an OOM kill, a load-guard refusal) is restarted
  automatically once resources allow, in the same chat, without asking Marco. This covers staging
  deploys, TestFlight runs, E2B waits and builds, and overrides the notice's
  "do not start it again". Check first what already finished (`scripts/job.sh status <name>`,
  `.local/staging/deployed.env`, the Mac's running jobs, the uploaded build), restart only what is
  missing, and name the restart in the done push. A stopped `scripts/job.sh wait` only needs to be
  started again. Never send an `ask` push about restarting.

- **Usage guard** (owner rule, 7 Dec 2026): at <= 10% weekly Claude usage left
  (`infra/dev-host/usage-guard.env`, overridable in `~/.config/socialhub/usage-guard.env`; Codex
  fallback off) no new SocialHub chat starts or reopens until the weekly reset:
  `scripts/claude-remote.sh launch` queues starts (`scripts/usage-guard.sh queued`), and batched
  TestFlight wakes wait in `.local/testflight/deferred-wakes.jsonl`. Running chats finish their
  small step, publish completed and verified work through the alpha workflow, keep unfinished work
  in the chat worktree, hand over and stop.
  Non-Claude timers (batched TestFlight, nightly E2B) keep running. Marco's "[override usage guard]" passes.

- Motion in tests: Playwright emulates reduced motion and starts Vite with
  `VITE_SOCIALHUB_TEST=1`, so CSS transitions finish at once (`frontend/src/lib/test-motion.css`).
  A test that measures motion (frame sampling, easing, durations, slide-ins) gets
  `{ tag: '@motion' }` and its file imports `test` from `frontend/tests/motion.ts`, which
  turns motion back on for it; `scripts/e2b.sh motion` runs them serially. Wait with
  `settled(page)` (`frontend/tests/settle.ts`) or `expect.poll` instead of `waitForTimeout`;
  fixed waits only for "nothing happens for N ms" checks.

Frontend guidance is adapted from OpenMates; see the attribution in each local skill and rule. OpenMates source remains unchanged.

- Figma layout is structural: see `.agents/skills/figma-reference/SKILL.md`.

## OpenMates boundary (owner rule, 23 Nov 2026)

Nothing about SocialHub may appear in the OpenMates repo (it is open source and watched): not the
name, the project, the repo, its scripts, docs or commit messages. Never add SocialHub-specific files,
examples, test fixtures or wording there. Never name SocialHub in OpenMates commits, PRs, plans or
Tasks. If dev-server integration (chat supervisor, Discord, E2B) needs OpenMates-side support, it must
be generic (a neutral, project-agnostic feature) or stay private and uncommitted on the dev server.
SocialHub uses OpenMates tooling only from the outside: the generic E2B runner, the gitignored
lifecycle logs written by `scripts/discord-notify.sh`, and the shared Discord webhook configuration.

## Media (owner rule, 23 Nov 2026)

- Never add externally sourced or licensed media to the repo: no stock or platform photos, no
  Creative Commons or other licensed images/videos/stickers/fonts beyond the ones already
  inventoried, and no AI-generated images. Use only media made by Marco or by this project's own
  code (generated avatars such as initials on gradients, simple original SVG illustrations and
  patterns, proof captures of this app).
- Every asset is listed in `docs/reports/media-inventory.md` with its origin. Update it when you add
  or remove media, and mark unknown origin as such.
- The demo must keep working with all non-original media removed (media-off mode,
  `docs/specs/media-placeholders.md`, in web and Apple alike). Keep tests and screenshot baselines
  passing in both modes.

## Licence and going public (owner decision, 23 Nov 2026)

- The plan is to open source SocialHub under **AGPL-3.0** (not Apache-2.0). See
  `docs/reports/licence-agpl.md` for the decision, the dependency audit and the open points.
  New dependencies must be AGPL-3.0-compatible (no GPL-2.0-only, SSPL, Commons Clause or proprietary).
- Do not change the repo's visibility or publish anything; Marco decides when.
- Before it goes public: run `scripts/prepare-public.sh` and work through
  `docs/open-source-checklist.md` (remove non-original media, scrub git history of that media,
  secrets and dev-server details via a fresh public repo with squashed history, add LICENSE).

