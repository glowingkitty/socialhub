# SocialHub CI and shipping

Plan and before/after numbers: [fast, green shipping](../plans/fast-green-shipping.md).

| Stage | Trigger | Blocks on |
|---|---|---|
| Hooks | every commit | a removed identifier or English string a test still uses; a UI/logic change without a test change or `Test-Impact:` trailer; quarantine growth; a new branch |
| Tier 1 | `scripts/ci-submit.sh` from a detached worktree on `origin/dev` | Apple compile (iOS, macOS, Watch), affected Swift kit and UI tests, web lint, unit and affected specs, affected real-backend specs. Quarantined tests are skipped here |
| dev | green Tier 1 fast-forwards `dev` | – |
| TestFlight | 08:00, 13:00, 18:00 UTC from the newest `dev` | core flows on that exact revision (`scripts/ci/core-gate.mjs`); if they fail, the newest earlier change since the last build that passes ships instead, so a failing feature steps aside |
| Full run | overnight, one slice an hour 22:00-03:00 UTC, or `scripts/ci-full-run.sh` | any failure, flaky test or missing shard outside the quarantine |
| main | green full run fast-forwards `main` | staging and production deploy from `main` |

## Quarantine and core flows

- `tests/quarantine.json` lists failures known on 22 Dec 2026, each with class, area and deadline.
  The owner of an area is in `docs/areas.json`. Quarantined tests still run in the full run and are
  reported; only their failure does not block. `node scripts/ci/quarantine.mjs report` sums it up.
- The list only shrinks (`quarantine.mjs check BASE` in the hooks and Tier 1). Remove the entry in
  the commit that fixes or deletes the test.
- `tests/core-flows.json` (login, chat message, photo post, calls, adding a contact, app launch) can
  never be quarantined. They gate every TestFlight build and every promotion.

## Server release and tests already broken on production

`node scripts/ci/promote-server.mjs REV` runs only the tests of the areas changed since main, the
migration tests if there is a migration, and a short core set (`tests/release-selection.json`), and the
same web tests on the current main beside it. Real-backend tests already green in Tier 1 on REV are not
repeated. Every part has a hard limit of 20 minutes; never raise it. The full suites run overnight. A real-backend failure does not block when the same test also failed in that run of main
(Marco, 24 Dec 2026). `tests/release-excused.json` is the one list of these tests: cause (app bug or
outdated test), owner chat, status.

- Always blocking: a failure only on REV (it is repeated to tell flaky from real), anything about
  payments, login or privacy, core flows, a missing or timed-out result, any server test failure.
- One-time answers from Marco for one exact release over one exact main are in
  `tests/release-exceptions.json` (with the receipt): the named repaired web tests run on both versions,
  and a failure main has too is excused in any area. New failures still block; a test that failed only on
  the release also runs three times on main, each in its own sandbox. Never add an entry without a
  verified answer from Marco for exactly that release. `app_texts` names app text files that may gain
  texts; the script checks that every existing text is unchanged.
- `--check` runs everything and releases nothing (two versions can be checked side by side);
  `--release` then releases the one that passed, over the same main.
- The excused tests are printed with each release and kept in `.local/ci/promotions/`.
- The list only shrinks. A fix sets status `fixed` and `fixed_in`; from then on the test blocks every
  release that contains the fix. Remove the entry once main contains it. App bugs come first:
  `node scripts/ci/release-red.mjs report`.

## Full run

`infra/dev-host/ci-full-run.sh` (systemd `socialhub-ci-full`, hourly 22:00-03:00 UTC, or a request
file written by `scripts/ci-full-run.sh`) tests the newest dev revision:

- Apple (`.github/workflows/apple-daily.yml`, `--rotation I/6`, slice I from the UTC hour): one sixth of the UI classes per run,
  balanced by test count, plus all core flows on iPhone; iPad runs only classes that check iPad
  layout; screenshot-only tests are skipped; per-test limit 120 s. The Rust core is cached by its
  inputs. The matrix uses at most 3 of GitHub's 5 free macOS slots, so Tier 1 keeps 2.
- E2B: every web, motion, real-backend, Rust, CLI and lint suite.

New failures are attributed by rerunning only the failing tests at the candidates integrated since
the previous full run (binary search), not by full-suite bisects. The culprit's chat is woken; a
failure no change explains goes to its area owner. State: `.local/ci/latest.json`,
`.local/ci/runs/`, `.local/ci/culprits.json`.

## Auto-revert

`socialhub-ci-revert.timer` (every 30 min) and the end of each full run call
`scripts/ci/revert.mjs`. A change is reverted on dev only when its failures are still red at the
newest full run, have been red for 4 hours, and block other chats (another chat's integrated work
waits for promotion, or a core flow is red). Marco gets one Discord line first. The revert goes
through Tier 1; the culprit chat keeps its worktree and is woken to fix and resend.

## Measuring

`node scripts/ci/metrics.mjs [--since ISO] [--until ISO]` prints Tier 1 time and pass rate, full-run
time and the time from integration on dev to the TestFlight build, from the receipts under
`.local/ci` and `.local/testflight`.

## Host setup

Run `infra/dev-host/install.sh` from a checkout of dev. It installs the full-run, revert and
TestFlight timers. Branch rules: `node scripts/ci/rules.mjs --apply`; the dev ruleset requires
`socialhub/tier-1`, main also `socialhub/promotion`.

## One Apple test system for SocialHub and OpenMates (owner decision, 22 Dec 2026)

Both repositories share GitHub's 5 concurrent macOS jobs. One queue admits all Apple runs of both:
the shared Apple queue in the dev-host connector (`openmates-dev-mcp/apple_ci_queue.py`, run by the
`openmates-apple-ci` timer about every 50 s).

- **Admission**: SocialHub Tier 1 asks `apple_ci_queue.py dispatch-exact socialhub` for its slots
  (weight 3: iOS, Mac, Watch). Fair shares (SocialHub 3, OpenMates 2), never above 5 macOS jobs;
  within a project a `Fixes-Red:` commit goes first, then the oldest request.
- **Dropped jobs**: a job GitHub cancels without a runner ("not acquired by Runner") ran no test.
  Tier 1 notices it, or a job that waits over 8 min while slots are free, within minutes and
  dispatches again, alternating `macos-26` and `macos-26-intel` (same image family, default Xcode
  26.6, free standard runners; Watch stays on arm64 because Rust ships no std for the x86_64 watch
  simulator). The queue does the same for runs it dispatches itself. A drop is never a red result.
- **Status for devhost**: `~/.local/state/devmcp-apple-ci/status.json`, rewritten every tick,
  read-only for everyone else (`schema_version` 1: per project `slots`, `running`, `queued`,
  `oldest_wait_s`, `dropped_last_hour`, `last_results`).

| Owner | Files |
|---|---|
| CI recovery chat (617f825f), owner of the Apple test system | `openmates-dev-mcp/apple_ci_queue.py`, `apple_ci_integration.py`, `apple-projects.json`, `test_apple_ci_queue.py`, the `openmates-apple-ci` timer; SocialHub `scripts/ci/*`, `.github/*`, `apple/scripts/build-core.sh`, the SocialHub CI timers |
| Dev-host orchestration chat (101ea37a) | the devhost Rust binary, hooks, message gate, open-work list, the rest of `openmates-dev-mcp` (including the parked hook dispatcher, session 74a8); it reads `status.json` only |
| Former queue chat (9d6ba20e) | read-only observation, the OpenMates `CLAUDE.md`/`AGENTS.md` fast-path blocks, TASK-118 and its 03:15 UTC check |

Rollback: every queue change keeps the previous file as
`~/.local/state/devmcp-apple-ci/apple_ci_queue.before-<change>-<time>.py`; copy it back (the timer
loads the code fresh each tick). SocialHub changes roll back by reverting their commit.

## A server fix while dev holds app changes

A server-only release refuses app changes, so an urgent server fix is built on `origin/main` (one commit, only
code and tests of `crates/socialhub-server`). Merge it into dev and land the merge with `scripts/ci-submit.sh`.
Then, from a clean checkout of `origin/dev`: `node scripts/ci/hotfix-check.mjs FULL_SHA` runs Tier 1 on exactly
that fix, and `promote-server.mjs FULL_SHA --check` / `--release` go on as for every server release.

When main's real-backend web tests are outdated, commit dev's versions of those files (`frontend/tests/real/*.ts`,
byte for byte) on top of the fix. They then have to pass on the release; no exception is needed.

## The web app alone, while dev holds server or app changes

From a clean checkout of `origin/dev`: `node scripts/ci/web-release.mjs prepare [DEV_SHA]` puts dev's web app (`frontend/`,
its boards in `docs/ui/` and `THIRD_PARTY_NOTICES.md`) on main as one commit and prints it. Files the server embeds (its texts and emails, story prompts, interests) stay
main's, because dev's emails belong to dev's server. Merge it into dev with `git merge -s ours RELEASE_SHA` and land
that with `scripts/ci-submit.sh`. `web-release.mjs check RELEASE_SHA` runs types, unit tests, the build and the
affected specs (`--rehearsal`: before landing, releases nothing). Then `promote-server.mjs RELEASE_SHA --check` tests dev's web app against main's server.
It always runs the real-backend gate `web_release` in `tests/release-selection.json`. `check --screens-report RECEIPT` lists failing
screen tests, with their reason from `frontend/tests/web-release-known.json`, instead of blocking on them; the receipt must be Marco's
message to the chat that runs it. Types, unit tests, the build and `start-both-looks.spec.ts` always block.
`--release` moves main only: no server deploy starts, and the web app goes live with its own deploy.

Release checks reuse the face and voice pause WASM (`scripts/ci/prebuilt-wasm.mjs`, archives in
`.local/ci/prebuilt-wasm/`), keyed by everything that goes into them. New sources are built once first.
