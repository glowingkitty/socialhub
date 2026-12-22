# SocialHub CI and shipping

Plan and before/after numbers: [fast, green shipping](../plans/fast-green-shipping.md).

| Stage | Trigger | Blocks on |
|---|---|---|
| Hooks | every commit | a removed identifier or English string a test still uses; a UI/logic change without a test change or `Test-Impact:` trailer; quarantine growth; a new branch |
| Tier 1 | `scripts/ci-submit.sh` from a detached worktree on `origin/dev` | Apple compile (iOS, macOS, Watch), affected Swift kit and UI tests, web lint, unit and affected specs, affected real-backend specs. Quarantined tests are skipped here |
| dev | green Tier 1 fast-forwards `dev` | – |
| TestFlight | 08:00, 13:00, 18:00 UTC from the newest `dev` | core flows on that exact revision (`scripts/ci/core-gate.mjs`) |
| Full run | every 6 h or `scripts/ci-full-run.sh` | any failure, flaky test or missing shard outside the quarantine |
| main | green full run fast-forwards `main` | staging and production deploy from `main` |

## Quarantine and core flows

- `tests/quarantine.json` lists failures known on 22 Dec 2026, each with class, area and deadline.
  The owner of an area is in `docs/areas.json`. Quarantined tests still run in the full run and are
  reported; only their failure does not block. `node scripts/ci/quarantine.mjs report` sums it up.
- The list only shrinks (`quarantine.mjs check BASE` in the hooks and Tier 1). Remove the entry in
  the commit that fixes or deletes the test.
- `tests/core-flows.json` (login, chat message, photo post, calls, adding a contact, app launch) can
  never be quarantined. They gate every TestFlight build and every promotion.

## Full run

`infra/dev-host/ci-full-run.sh` (systemd `socialhub-ci-full`, 00/06/12/18 UTC, or a request file
written by `scripts/ci-full-run.sh`) tests the newest dev revision:

- Apple (`.github/workflows/apple-daily.yml`, `--rotation I/6`): one sixth of the UI classes per run,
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
