# SocialHub CI and promotion

| Stage | Trigger | Required evidence |
|---|---|---|
| Tier 1 | Each chat submission | Apple compile on iOS, macOS and Watch, including embedded extensions, affected Swift unit and UI tests, plus E2B web lint, unit and affected browser tests |
| Tier 2 | Every six hours (00:00, 06:00, 12:00 and 18:00 UTC), [or on demand](#request-a-full-run) | One fixed dev revision passes every Apple unit and UI shard and the full E2B web, Rust and CLI suites |
| Promotion | A green Tier 2 batch | The tested dev SHA fast-forwards `main`. Staging, production and TestFlight take releases from `main`. |

## Submit a worktree

Start a local worktree on `origin/dev`, commit your work and run `scripts/ci-submit.sh` from the worktree.
Use the command as a background job with a registered waiter when needed. The command uploads a
temporary per-candidate tag so GitHub can fetch the exact SHA without first moving either branch.
GitHub Actions runs on the dev workflow definition. The host supplies the exact source SHA and the
dev SHA used to select affected tests. The tag is removed when the check ends.

The Apple lane compiles the iOS, macOS and Watch schemes in three jobs. Schemes with selected UI
cases build for testing once and reuse the products through `test-without-building`. The macOS job
also runs affected Swift kit and bridge tests. Cache
keys include the Xcode version and architecture. The core and summary runtime keys cover their inputs.
SwiftPM and DerivedData restore only within the matching scheme and project/package configuration.
Candidate runs from the same chat supersede one another on GitHub Actions.
For a retry with a verified native artifact, `--native-run=RUN_ID` lets the three platform jobs
start without a separate preparation job. Each job verifies the native input files before reuse.

Tier 1 selects directly edited tests and matches changed source paths to test names. When all edits
to a UI test file are inside individual XCTest cases, it selects those cases. It includes a
smoke case for shared Apple code or when a source change has no name match. The full batch
covers all specs and test classes. The web lane runs edited and matching real-backend specs in
a separate E2B sandbox. A change to shared web code (`frontend/src/lib/backend/`, the router, types,
top-level config) selects every browser spec; that web lane then gets one hour instead of 30 minutes.
Tier 1 has a ten-minute target with warm caches. The command records elapsed
wall time, including queueing, as `CI Tier 1 success|failure <sha> <seconds>s`. Cold builds and
selected real-backend Playwright specs can take longer. Logs and receipts live under
`.local/ci/candidates/` in the main checkout.

After both checks pass, the controller writes `socialhub/tier-1` on that SHA and serializes the
fast-forward. If another chat moved dev, rebase or merge locally and re-submit the resulting SHA.
A successful check on an older SHA grants no credit to a rebased commit. Tier 1 compares each candidate with the current
dev base. Tier 2 covers the complete dev revision, including changes already present at cutover,
before main can advance. Use
`scripts/ci-submit.sh --check-only` for diagnosis without integration. Never use `dev` as a
scratch ref. GitHub allows only `main` and `dev` branch updates.

## Request a full run

Run `scripts/ci-full-run.sh` on the dev host. It requests the same full run used by the six-hour
timer. Requests while a run is active are coalesced into one follow-up. The service dispatches the
GitHub `apple-daily.yml` workflow on dev and starts the E2B suites for the same SHA. Dispatching the
Apple workflow alone is useful for diagnosis but does not produce promotion evidence.
An on-demand request takes priority between bisect probes. The watcher starts a fresh service
invocation for the queued request, which reads the controller and source from the current dev.

Follow `journalctl --user -u socialhub-ci-full.service -f` or read `.local/ci/latest.json`.
Each batch stores its GitHub run URL, exact SHA, E2B log directory, timing and result under
`.local/ci/runs/`. Missing shards, cancellation, flaky tests and failed checks block promotion. New dev
commits can land while a batch runs. Only the tested SHA can advance main, even if dev is newer.
The Swift bridge smoke tests and UI shards share prepared Apple dependencies and produce
independent results. A smoke-test failure still blocks promotion while the UI shards finish.

During baseline cleanup, `scripts/ci/web-baseline.json` tracks browser failures reproduced on
the recorded main and dev revisions with identical test IDs and diagnostics. The full suite still
runs each case and keeps its failure in the report. The temporary Tier 2 allowance expires at
the timestamp in that file. New or different failures, flakes, incomplete jobs, and all Rust and
CLI failures block promotion. Remove entries as their fixes land. Tier 1 remains strict.

For the Apple UI baseline, run `scripts/ci-full-run.sh --apple-baseline`. The controller
requests the full Apple workflow on historical main `4879de0e9a2c` and records its
exact revision, run and eligible failures in `.local/ci/apple-baseline.json`. Only the same
device, test ID and diagnostic can be accepted on dev. Apple unit tests, crashes, unclassified
errors and incomplete reports remain blocking. A batch gives Apple four hours including one
retry for hosted runner allocation failures. If the retry still lacks capacity, promotion
stays pending and the next scheduled or on-demand run can try again.

When a batch fails, the controller compares failures with the last green main and bisects the
dev batch as needed. Each probe checks the same full suite and publishes no promotion status.
When a first failing commit is established and it belongs to a submitted candidate, the controller
wakes its chat through the registered connector waiter. Missing test coverage or infrastructure
failures in a probe leave the affected suite unattributed. Results from other suites can still
identify their failing commits. The daily report can pick up unresolved failures. Submit the
fix through Tier 1 and request another full run. TestFlight keeps building from the last promoted main.

## Host setup

Run `infra/dev-host/install.sh` from the verified checkout. It installs the six-hour systemd timer,
the on-demand watcher and the daily report reader. The service has one shared lock. Apply the
branch rules with `node scripts/ci/rules.mjs --apply` after the cutover rehearsal, and verify them in
GitHub before enabling the timer. The existing allowed-branch ruleset remains in place. The dev
ruleset requires `socialhub/tier-1`. The main ruleset additionally requires `socialhub/promotion`.
The connector's host push guard restricts direct main pushes. Keep status-writing credentials on
the dev host. GitHub Actions receives read-only contents access for tests.

The [daily report](daily-tests.md) reads Tier 2 evidence; it does not dispatch a duplicate full run.
After promotion, register releases from main using `scripts/testflight-batch.sh request`.
The connector treats the promotion, required TestFlight upload and staging verification as part of
completion for changes that need them.
