# Daily tests

The daily report summarizes the latest [Tier 2 batch](ci-pipeline.md). The full suite runs
on a fixed dev SHA every six hours and on demand. The nightly timers snapshot its results
for the connector's morning job. They do not start a second Apple or E2B run.

| Part | Where | What |
|---|---|---|
| Apple kit and core | GitHub macOS | SocialHubKit and the Swift core smoke package |
| Apple UI | GitHub macOS | All XCUITest shards on iPhone, iPad, Mac and Watch, including the two additional Billing phones |
| Web and Rust | E2B | Frontend, four Playwright shards, motion, real web stack, Rust tests and lint, CLI and shell checks |

The nightly snapshot runs at 21:00 UTC and refreshes every 20 minutes. The connector reads
that report in its 06:00 UTC morning job. Failures identified by the Tier 2 controller go to
the responsible chat when the batch fails. Fixes go through Tier 1 and promotion.

## Apple sharding

`.github/apple-daily.py plan` builds the matrix from the test sources, so a new test class is picked up by the
next run without editing anything.

- Classes are balanced into shards of about 45 tests (`LongChatUITests` counts six times as much). Today that is
  17 iPhone shards, 17 iPad shards, 2 Mac shards and 1 Watch shard. Every shard builds for testing itself
  (about 5 minutes) and has a 110-minute job limit; the runner stops starting new chunks after 95 minutes and
  reports the rest as "not run", so a slow shard is a visible problem, not a cancelled run.
- The Rust core and the summary runtime are built once (about 35 minutes, job `prepare`) and passed to the
  shards as an artifact. The kit job does not need them.
- At most 2 shards run in parallel (`max-parallel`), plus the kit job. GitHub queues the rest when the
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
- The chat finds the root cause, submits the fix through `dev`, verifies via Tier 2 and reports in Discord. It never skips a
  test silently (see "Quarantine").
- Dry run: `python3 socialhub_daily.py morning --dry-run [--date D]` prints the note or the prompt.

## Reruns

- E2B: `scripts/e2b.sh <suite> [args]` (commit first), e.g. `scripts/e2b.sh playwright tests/flows/x.spec.ts`.
- Apple, only what was fixed (the commit must be on GitHub: `main`, or `dev` for integrated work):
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

- No result file for a day: check `systemctl --user status socialhub-ci-full.service` and
  `journalctl --user -u socialhub-ci-full.service -n 50`. Request a full run with
  `scripts/ci-full-run.sh`.
- A missing Apple summary or shard blocks promotion. Inspect the entries in `problems` and the
  GitHub run linked in the report.
