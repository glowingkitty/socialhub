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
- **Test status at chat start**: read `~/projects/socialhub/.local/test-status.md` (written by the nightly E2B run) when a chat starts. It is information only: it lists the tests currently broken on `main`, with their first error line and since when. It is not a task; don't fix those tests unless your task asks for it. If your own work touches a broken area, say so in your done push (and don't count those failures as yours).
- Never commit, upload, or log a real Signal export or its contents. Import tests and proof use synthetic exports only.
- Preserve unrelated changes, credentials, and private data. Do not add approval ceremonies for local, reversible implementation or verification already within scope.

## Alpha branch and release workflow (Marco's rule, 11 Dec 2026)

- On the shared dev host, set `git config --local projectBranchPolicy.repoHooksPath .githooks`.
  On other hosts, set `git config --local core.hooksPath .githooks` to enable the same media check.

- Use `main` as SocialHub's only integration branch during alpha. Each chat works in its own
  Git worktree. Use a detached checkout or a short-lived task branch for work in progress.
  Do not use long-lived feature branches or create a development branch during alpha. Remove
  a merged task branch; preserve unmerged work before cleanup.
- When product changes are complete and pass the relevant E2B checks, merge them into
  `main`, push, deploy the merged revision to staging with `scripts/staging-deploy.sh`,
  then register it for the shared TestFlight batch with `scripts/testflight-batch.sh request`.
  Run full test suites only in E2B, away from the dev server.
- Introduce a development branch after the final product name and payments are in place.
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
- Use the shared sheet and menu primitives and verify blur, placement and action icons in the
  affected web and Apple flows. See [the design system](frontend/src/design-system/README.md#sheets-and-action-menus).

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
3. **Built and tested**: use the GitHub Apple queue for app and kit checks. Record the tested main
   revision and the queue result. Use the build Mac for the TestFlight release and any expressly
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

### Apple releases and connected devices on the build Mac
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
- **Disk-space pre-flight**: the release agent owns disk recovery over Tailscale. Never ask Marco
  to free disk space. Under the Xcode lock, the queue runs `apple/scripts/mac-free-space.sh` below
  30 GiB free, aims for 40 GiB and requires at least 10 GiB to build. The cleanup can remove
  DerivedData, Xcode's leftover export temp folders, tool caches, old archives (keep the newest per app and platform),
  ignored build output and fully saved worktrees. Preserve Xcode, device support, simulator devices and
  runtimes until both hosted Apple lanes are proven. Use
  `apple/build/preflight/free-space.log` to diagnose and retry.
- Use the build Mac for TestFlight and App Store releases and expressly requested checks on a
  connected iPhone, iPad or Watch. Submit simulator and macOS app checks through the GitHub Apple
  queue described below.
- **Batched TestFlight** (owner rule, 6 Dec 2026): chats never start a TestFlight release (or an
  archive build) themselves. After pushing, a chat whose work needs TestFlight runs
  ```sh
  scripts/testflight-batch.sh request [--commit <sha on main>]   # default HEAD; registers a waiter
  ```
  and ends its turn without polling. The dev-host timer `socialhub-testflight-batch.timer`
  (every 10 min, `infra/dev-host/`) runs **at most one release per hour**, always from the latest
  `origin/main` (runner worktree `.local/testflight/runner`), and only when a request is pending
  **and** main differs from the last uploaded build; otherwise it does nothing. When the build is
  uploaded and processed, every chat whose commit is contained is woken with the build number and
  then sends its one Discord done push (name the build). If the build fails, the error is reported
  once to the chat whose change most likely broke it (files named in the error, else the newest
  Apple/core change); that chat fixes main, and the next hourly run retries. `scripts/testflight-batch.sh
  status` shows the queue, the last build and the log (`.local/testflight/`). `scripts/apple-remote-release.sh`
  refuses releases without `SOCIALHUB_TESTFLIGHT_BATCH=1` (set by the scheduler), and the Bash guard
  blocks direct releases, `job.sh`-wrapped ones and the shared Mac queue for SocialHub.
  `SOCIALHUB_TESTFLIGHT_DIRECT=1` only when Marco asks for an immediate build in that chat.
  Build, archive and upload take about 30–60 min. On the Mac it runs `scripts/apple-testflight.sh`.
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

**Apple builds, unit tests and simulator/UI tests run on GitHub Actions macOS runners.** Submit
a request from the chat and wait for its result:

```sh
python3 ~/projects/openmates-dev-mcp/apple_ci_queue.py request socialhub --lane build
python3 ~/projects/openmates-dev-mcp/apple_ci_queue.py request socialhub --lane unit
python3 ~/projects/openmates-dev-mcp/apple_ci_queue.py request socialhub --lane ui
```

Use build or unit for a quick check and UI for simulator or macOS app behavior. The connector runs
the newest main, batches requests, and schedules the full UI lane when main advances. It reserves
three of the five shared slots for this project and can borrow idle slots. One hosted job shares its
runner across iPhone, iPad, Watch and macOS. The connector leaves running jobs in place and wakes
each requesting chat when its run ends.

**Daily tests** run every night (E2B suites plus the sharded Apple suite on GitHub macOS) and a morning
job starts one fix chat when anything failed. Setup, result files, reruns and the quarantine rule:
[docs/runbooks/daily-tests.md](docs/runbooks/daily-tests.md). A chat that fixes a failure verifies it with
`scripts/e2b.sh` or `node scripts/daily/daily.mjs rerun …`.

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

- **Nightly full run** (`scripts/nightly-tests.sh`, user timer `socialhub-nightly-tests.timer`, 03:00
  Europe/Berlin, installed by `infra/dev-host/install.sh`): every suite except bench and Apple, plus
  `cli` and `shell-lint`, each in its own E2B sandbox against `origin/main` (web-core includes the
  former daily onboarding check). An infrastructure failure (no sandbox, E2B error, timeout) is retried
  once and then reported as infrastructure, not as test failures. Results go to
  `.local/test-status.md` in the main checkout (history `.local/nightly/state.json`, logs
  `.local/nightly/latest/`). Discord gets one push per night only when something changed (newly
  failing with the likely commit and chat, newly fixed, infrastructure failure), plus a short weekly
  summary on Sundays. Run it by hand with `systemctl --user start socialhub-nightly-tests.service`.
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
  back for `--attach`. Local Vite dev servers stop by themselves after 60 idle minutes, and a dev-host
  timer stops Vite servers of closed chats (`infra/dev-host/`).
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

- Figma layout is structural: preserve oversized shapes beyond frame edges, overlaps, framing, content order and relative screen positions. Color/style exploration must not add hero copy, marketing sections, default toolbars, or new card content. Verify reference and rendered images together plus key geometry before claiming alignment.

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

