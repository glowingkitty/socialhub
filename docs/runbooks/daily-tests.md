# Daily tests

One full test run every night, one place for its result, one morning job that acts on it.
Set up 19 Dec 2026 (owner: Marco). Nothing heavy runs on the dev host: it only dispatches, polls and
files results.

## What runs

| Part | Where | Started by | What |
|---|---|---|---|
| Apple kit | GitHub `macos-26` | `apple-daily.yml` job `kit` | `swift test` of `apple/SocialHubKit` (no Rust core needed) |
| Apple UI | GitHub `macos-26`, one job per shard | `apple-daily.yml` job `ui` | every XCUITest on iPhone 17, iPad Air 11" (M4), Mac and Watch, plus the Billing checks on iPhone 13 mini and 17 Pro Max |
| Web and Rust | E2B sandboxes | `scripts/nightly-tests.sh` | `frontend`, `playwright` (4 shards), `motion`, `web-core` (real backend: WASM core + server + CLI + Playwright, the same stack staging runs), `rust-test`, `rust-lint`, `cli`, `shell-lint` |

Timeline (UTC; Berlin is +1 in winter):

- **21:00** `socialhub-daily-tests.timer` runs `scripts/daily/daily.mjs start`: records the day (newest `main`),
  dispatches `apple-daily.yml`, then runs the E2B suites against the same commit.
- **every 20 min** `socialhub-daily-collect.timer` runs `daily.mjs collect`: when the Apple run and the E2B suites
  have both ended it downloads the Apple summary, merges everything and finalizes the day. A day that is still
  not finished after 10 hours is closed with a problem entry ("gave up…"), never left open.
- **06:00** the connector's `openmates-socialhub-daily.timer` runs `openmates-dev-mcp/socialhub_daily.py morning`
  (waits up to 90 min for a still-running day, then acts, see "Morning job").

Install (dev host): `infra/dev-host/install.sh` (units and `socialhub-daily-run.sh`; it retires the old 03:00 nightly
timer, the E2B runner it started is now called by the daily run) and, for the morning job,
`install -m 644 openmates-socialhub-daily.{service,timer} ~/.config/systemd/user/` in `openmates-dev-mcp`, then
`systemctl --user daemon-reload && systemctl --user enable --now openmates-socialhub-daily.timer`.

## Apple sharding

`.github/apple-daily.py plan` builds the matrix from the test sources, so a new test class is picked up by the
next run without editing anything.

- Classes are balanced into shards of about 45 tests (`LongChatUITests` counts six times as much). Today that is
  17 iPhone shards, 17 iPad shards, 2 Mac shards and 1 Watch shard. Every shard builds for testing itself
  (about 5 minutes) and has a 110-minute job limit; the runner stops starting new chunks after 95 minutes and
  reports the rest as "not run", so a slow shard is a visible problem, not a cancelled run.
- The Rust core and the summary runtime are built once (about 35 minutes, job `prepare`) and passed to the
  shards as an artifact. The kit job does not need them.
- At most 4 shards run in parallel (`max-parallel`), plus the kit job. GitHub queues the rest when the
  account's macOS limit (5, shared with other projects) is reached; the connector's Apple queue does not
  count this workflow.
- A failed test is run once more on its own. Passing the second time is reported as **flaky**, never as green.
- Each shard uploads `result-<device>-<n>-of-<m>`: `result.json` and the `.xcresult` bundles of chunks with a
  failure (screenshots and logs are inside). Kept for 14 days; the merged `apple-daily-summary` for 30.

## Results

One file per day: `~/.local/state/socialhub-daily/results/YYYY-MM-DD.json` (override with `SOCIALHUB_DAILY_DIR`).
Fields: `status` (`passed`, `failed`, `incomplete`, `running`), `finalization`, `sha`, `commit_range`, `areas`
(`apple-kit`, `apple-iphone`, …, `e2b-playwright`, …), `failed_tests`, `flaky_tests`, `problems` (suites that did not
run to the end, lost shards, timeouts), `apple.url`, `e2b.logs`.

- Read it: `node scripts/daily/daily.mjs status [--date D]`, or the dev connector's
  `daily_test_runs repo=socialhub`.
  (The connector's tool schema is root-owned: after pulling `openmates-dev-mcp`, run `sudo bash setup-isolation.sh`
  once so the `repo` argument is offered; the broker side already accepts it.)
- E2B history and "failing since" come from `.local/nightly/state.json` (`scripts/nightly/report.mjs`), and the status
  file chats read at start is still `.local/test-status.md`.
- A day is `failed` when any test failed or any problem was recorded. A suite that crashes before its first test
  is a problem, not a zero.

## Morning job

`socialhub_daily.py morning` (connector, 06:00 UTC):

- **all green** → one line in `~/.local/state/devmcp-standup/<date>-socialhub-tests.txt` for the daily stand-up; no
  Discord message.
- **anything red** → one SocialHub fix chat on Sonnet, started through the connector's broker (so the usage rules
  and slot queue apply). The prompt carries the failing tests (newest breakage first), the problems, the commit
  range and compare link, the Apple run and where the logs are. At most one chat per day (marker in
  `~/.local/state/socialhub-daily/morning/`).
- The chat finds the root cause, fixes it on `main`, verifies with a rerun and reports in Discord. It never skips a
  test silently (see "Quarantine").
- Dry run: `python3 socialhub_daily.py morning --dry-run [--date D]` prints the note or the prompt.

## Reruns

- E2B: `scripts/e2b.sh <suite> [args]` (commit first), e.g. `scripts/e2b.sh playwright tests/flows/x.spec.ts`.
- Apple, only what was fixed (the commit must be on GitHub: `main`, or `dev` for unmerged work):
  `node scripts/daily/daily.mjs rerun --only "kit,iphone:ChatsUITests,macos:LongChatUITests/testX" --sha <sha>`
  then `node scripts/daily/daily.mjs rerun-result <run id>`. `kit` reruns the unit tests (about 20 minutes); any UI
  item adds the 35-minute core build once.

## Quarantine

A flaky test is fixed first (wait on a condition, not a delay). Only when that is not possible in the same task it
may be quarantined: the test keeps running, its failure is marked in the test with `// QUARANTINE <date>: <reason>,
<follow-up>` (Swift: `XCTExpectFailure`-style wrapper or a named skip with the same comment; Playwright:
`test.fixme` with the comment), and it is listed here. No silent `skip`, no deleted assertion.

| Test | Since | Reason | Follow-up |
|---|---|---|---|
| (none) | | | |

## Known state at set-up

- Apple kit tests: green on the GitHub macOS unit lane at set-up (1247 tests, 0 failures, Apple CI run 50572602897).
  Linux (E2B) runs of the kit show 4 environment-only failures (ICU date text, `String(format:)`, the sheet guard
  needing app sources); the macOS lane is the reference.
- The E2B suites started this setup red (484 failing on 19 Dec: 384 in `rust-test`, 91 in `playwright`, 8 in
  `motion`, and `web-core` ending without running a test). `docs/reports/test-cleanup-2026-12-11.md` has the
  earlier analysis. The first morning chat works from that list, newest breakage first.
- Web end-to-end runs the real stack inside the E2B sandbox (same code and topology as staging). It does not
  call the deployed staging host: that needs the staging test-account secret inside E2B, which is not set up.

## When something looks wrong

- No result file for a day: `systemctl --user status socialhub-daily-tests.service` and
  `journalctl --user -u socialhub-daily-tests -n 50`. `daily.mjs start --force` redoes the day.
- Apple run "not started": the dispatch needs `gh` logged in with workflow rights on the repository and
  `apple-daily.yml` on `main`.
- A shard missing in the summary: open the run, look at that matrix job; `problems` names it.
- Never ask Marco about CI minutes or billing: the repository is public, hosted macOS minutes are free.
