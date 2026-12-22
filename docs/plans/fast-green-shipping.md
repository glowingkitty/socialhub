# Fast, green shipping with many agent chats

Status: **proposal, waiting for Marco's approval.** Nothing below is implemented yet.
Written 22 Dec 2026 from the real CI data: Apple run
[50926736784](https://github.com/glowingkitty/socialhub/actions/runs/50926736784) on dev
`6947a0e58`, the nightly E2B run on the same SHA, `.local/ci/candidates/` (90 Tier 1
submissions) and the release batch chat.

**Goal:** a chat's change reaches dev, the web dev build and TestFlight within minutes to a few
hours, not 5–8 hours. Red tests never pile up again, and 12 parallel chats don't collide.

## 1. Diagnosis

### Where the time goes

| Measure | Today | Cause |
|---|---|---|
| Full Apple run | ≥ 6.5 h, usually cancelled | 40 shards (17 iPhone, 17 iPad with the same 690 tests, 2 Mac, Watch, mini, Pro Max, kit, smoke) × 45–55 min ≈ **33 runner-hours**. GitHub allows **5 macOS jobs at a time** on every plan. In the last run the iPad shards were still queued after 3 h 16 min. |
| Tier 1 (target 10 min) | median **37 min** to green, 45 min to red, max 148 min | Jobs waited **up to 172 min** for a Mac behind the full run. A cold native prepare adds 28–35 min. A warm run took **11 min**. |
| Tier 1 yield | 90 submissions from 21 chats in 37 h: 21 green (23 %), 11 integrated, 19 still pending | Red was mostly inherited: chats were judged against failures they didn't cause. |
| main | stuck at `4879de0e9` (build 13) since 20 Dec | Promotion needs a complete full run, and none has finished. |

### What is failing (dev `6947a0e58`)

The Apple run reported only 11 of 17 iPhone shards. iPad, Mac and Watch never ran, so the real
Apple total is unknown. Kit tests pass: 1,306 of 1,306.

| Class | Apple iPhone UI (228 of 437 run) | Web + backend (129 of 4,401) | Top examples |
|---|---:|---:|---|
| **Outdated test**: id or fixture removed, layout threshold | **50** (44 ids no longer in app source, 6 geometry) | ≥ 4 confirmed | `person-lena` (11 tests), `post-seed-own`, `event-crafting`; web `/connect#c=v1.` link format |
| **Real bug, root cause known** | **20 tests, 3 bugs** | – | Composer text field has a zero accessibility frame (14 tests); profile section labels collapse (5 here, 7 in total); core smoke: guest username `null` after consent (1) |
| **Flaky / infra** | **17** | 2 flaky + 1 rate limit | "Failed to terminate", screenshot timeout, 5-min allowance, no keyboard focus; Rust `chat_sync` hits `429 rate_limited`; on hosted Macs the app opened no window |
| **Unclear, needs triage** | **141** (91: element exists in code but wasn't reached, 50: bare assertion) | 122 (62 Playwright, 8 motion, 58 real-backend in 35 specs) | Mostly navigation moved into sheets and menus. The real-backend failures are the worrying part: calls end/decline status (5), AI check marker on upload (3), connected feed post, group info, contact save |

- **124 of 129 web failures already fail on old main `4879de0e9`**, the build 13 code. Only 5
  are new. Web rot is old, not this week's.
- **Real broken features:** 4 confirmed. One is the chat photo button on iOS: taps were blocked
  by the text field, and the fix is in release batch `1acb35838`, not yet verified. The other
  three are the composer field invisible to accessibility, the profile section labels, and the
  guest username after consent. I suspect another 8–12, mostly in real-backend web flows
  (calls, uploads, groups). Their UI strings still exist, so those failures are behaviour or
  timing, not stale selectors.
- **Roughly 75–85 % of all failures are outdated tests or infra**, clustered in few causes. 228
  Apple failures collapse into ~25 shared causes plus 120 one-offs.

### Why it happened

1. Merges were integrated before Apple compiled and tested them, so UI changes landed without
   their test updates.
2. Every chat saw every failure, so nobody owned one, and the baseline hid growth.
3. One test suite serves two different jobs (gate and inventory) and is too big for 5 runners.

## 2. Target system

| Idea | Verdict | Refinement |
|---|---|---|
| Per-chat branch + fast pre-merge check | **Keep** (exists as Tier 1) | Reserve runner capacity so it never waits behind the full run. Warm native cache keyed on the Rust core hash. **Target p90 ≤ 15 min.** Checks: compile iOS, macOS and Watch, kit tests, affected UI tests, core-flow smoke when shared code changes, web lint, unit and affected specs. |
| Merge queue, one at a time | **Keep, improve** (the controller already serializes) | The queue **rebases the candidate itself**. If the rebase is clean, it reruns compile + affected tests (warm, ~10 min) instead of sending the work back to the chat. When > 3 candidates wait, it tests them together and bisects on red. No GitHub PRs needed: only `main`/`dev` are pushable. |
| A test is part of the change | **Keep, enforce in hooks** | Deterministic pre-commit checks (below). A screen change without test changes needs an explicit `Test-Impact: none – <reason>` trailer. |
| Culprit owns the red | **Keep** | Tier 1: the submitter is the culprit by definition. Full run: the existing bisect names the commit and wakes its chat. **New: 4 h to fix, otherwise the controller reverts that commit through the queue** (decision D4). |
| Ratchet + quarantine | **Keep, replaces the expiring baseline** | `tests/quarantine.json`: test id, class (outdated, bug, flaky, infra), area, owner chat, deadline (3 days for bugs, 7 for the rest). Quarantined tests still run and report. CI fails if the list grows or if any non-quarantined test fails. Expired entry: wake the owner. Expired twice: an outdated test is deleted, and a bug goes to Marco. **Core-flow tests can never be quarantined.** |
| Full run sharded, ≤ 1 h, every 6 h + on demand | **Keep** | Only reachable by shrinking the work to ≤ 5 runner-hours (section 3). Capped at 3 of the 5 Mac slots, leaving 2 for Tier 1. Screenshot tests (23 classes) move to a nightly job outside the gate. |
| Test ↔ file/screen map | **Both, with different jobs** (see below) | Coverage map for **selection**, screen tag for **meaning**, plus a contract check that catches the biggest class (removed ids) with no map at all. |

### Test map: decision

| Part | What | Why it can't go stale |
|---|---|---|
| **Identifier contract check** (pre-commit, deterministic) | If a commit removes an `accessibilityIdentifier`, `data-testid`, i18n key or fixture name that any test still uses, block the commit and list the tests. | It is a plain grep over the commit's own diff. It would have caught **≥ 48** of today's failures. |
| **Coverage map** (generated) | Each full run records which source files each test touches: `xccov` for Swift, V8 coverage for Playwright. It is stored on the dev host, **not in git** (12 chats would conflict on it). | It is regenerated every 6 h from real execution. Coverage runs only in the full run (~10–20 % slower), never in Tier 1. |
| **Screen tag** per test (`@screen:profile`, Swift `screens = [.profile]`) | One short line per test, readable by people and chats. Drives ownership, report grouping and the fallback selection for new files. | Linted against the coverage map: a tag whose screen files the test never executes gets flagged. |
| **Selection order in Tier 1** | coverage map → screen tag → current name match (`scripts/ci/affected.mjs`) → smoke | Unknown files still get a safe default. |

The pre-commit step shows "tests mapped to the files you changed: …" and requires an edit or the
`Test-Impact` trailer. Apple tests can't run on the Linux dev host, so they run in Tier 1. The
hook only selects them.

### Shipping fast, and what still blocks

| Channel | Trigger | Gate |
|---|---|---|
| **Web dev** | Every dev advance | Tier 1 green, including web core flows. Live in minutes. |
| **TestFlight** | **Batched 3×/day** (e.g. 08, 13, 18 UTC), only if Apple code changed | Newest dev SHA with Tier 1 green + the Apple core-flow suite green on that SHA. ~45 min to upload. Needs decision D3: today TestFlight ships only from main. |
| **main / staging / production / App Store** | Full run | No failure outside the quarantine, quarantine not grown. |

**Hard release blockers** (a dedicated core-flow suite, ~12 tests per platform, real backend,
never quarantined): signup and login with passkey, session restore, send and receive an
encrypted 1:1 message, a photo in a chat, a post with an image, voice call connect and hang
up, add a contact by QR or link, open and edit your own profile, app launch on iPhone, iPad
and Mac. Plus all targets compile and kit, Rust and CLI tests pass 100 %.

## 3. Runner capacity

To finish in 1 h on 5 slots, a run may use at most **5 runner-hours**. Today it needs about 33.

| Lever | Saving | Effort |
|---|---|---|
| iPad runs only tests tagged `layout-ipad` (~40), not all 690 again | ≈ −15 runner-h | ½ day |
| Build once (`build-for-testing`), shards use `test-without-building` | ≈ −5 runner-h (each shard rebuilds today) | 1 day |
| 2 parallel simulator clones per runner | ×1.6–1.8 throughput | ½ day, needs a flakiness check |
| Move layout and state checks from UI tests to kit/snapshot tests (kit: 1,306 tests in 3 min). Keep ≤ ~250 iPhone UI tests for real flows. | ≈ −5–8 runner-h | ongoing, per area during triage |
| Per-test timeout 90 s (some take 234 s to time out today) | faster red, fewer stuck shards | ½ hour |
| Screenshot tests out of the gate, nightly | ≈ −2 runner-h | ½ hour |

| Runner option | Capacity | Cost | Verdict |
|---|---|---|---|
| **GitHub standard macOS** (repo is public, so minutes are free) | 5 jobs at a time, on every plan | €0 | **Use now** with the levers above |
| GitHub larger macOS runners | more and faster | billed even on public repos, about $0.16/min list price (check the current rate). A 5 runner-h run 4×/day ≈ $5,000+/month | No |
| **Self-hosted Mac mini** (dedicated, always on) | M4 Pro 48 GB runs 4–6 simulators ≈ 8–10 GitHub slots; base M4 runs ~3 | one-off ≈ €1,700 (M4 Pro) or ≈ €700 (base), plus power. Check current prices. | **Buy only if**, two weeks after the cuts, Tier 1 p90 stays > 15 min. Public repo: no `pull_request` triggers, dispatch only from the dev host, ephemeral runner user. |
| Build Mac (Marco's) | – | – | **Keep TestFlight-only.** 3 releases a day already take 1.5–3 h of it. Tier 1 alone needs ~10 Mac-hours a day (≈ 40 runs × 3 jobs × 5 min). It also sleeps and is personal. |

Capacity check: warm Tier 1 = 3 Mac jobs × ~11 min. With 2 reserved slots that is ~6 Tier 1 runs
an hour, plus spare full-run slots in between. 12 chats submitting about every 2 h ≈ 6 an hour,
so it fits only after the cuts and with the full run capped at 3 slots.

## 4. Coordinating 12 chats

| Rule | How it is enforced |
|---|---|
| **Area leases**: `docs/areas.json` maps areas (profile, composer, chats, calls, events, people, settings, core, server) to path globs. A chat claims its areas when it starts (`scripts/area.sh claim composer`). Leases live on the dev host, not in git, and expire after 4 h without a commit. | The session-start hook prints the leases and queue. Pre-commit warns when a commit touches another chat's leased area, and the queue orders candidates in the same area first in, first out. |
| **At most 3 chats per area, ~8 chats doing Apple UI at once** while there are 5 runners | `scripts/claude-remote.sh launch` queues extra starts, like the usage guard does |
| **Hot shared files** (`AppModel.swift`, i18n JSON, `Theme.swift`, `project.yml`): small commits, add rather than reorder, split large files | Pre-commit flags reorders of more than 20 lines in hot files |
| **One open candidate per chat**. Submit at least every ~2 h of work. The queue rebases. | `ci-submit.sh` supersedes the chat's older candidate (exists) |
| **Fix your own red first**: a chat with a red candidate or a culprit notice can't submit other work | `ci-submit.sh` refuses, except for the fix itself |
| Worktree per chat off `origin/dev`. Never edit the shared main checkout. | Existing pre-push guard, plus a session-start check |

**AGENTS.md additions** (one short section, "Shipping and tests"): the test-is-part-of-the-change
rule with the `Test-Impact` trailer, area leases, fix-your-red-first, the quarantine (never
add to it to get green, only shrink it), core flows are never quarantined, and the TestFlight
3×/day schedule.

**Hooks**: session start (leases, queue, your quarantine entries); pre-commit (identifier
contract, mapped-test list + trailer, quarantine can only shrink, lease warning, formatting);
`ci-submit.sh` (one candidate per chat, red-first, rebase).

## 5. Migration, in order

| # | Step | Effort | Unblocks |
|---|---|---|---|
| 0 | **Ship today's release first.** Batch `1acb35838`: once its iPhone Tier 1 shows the photo fixes, ship build 14 to TestFlight without waiting for the full Apple run, after one core-flow check in the simulator (decision D1). Nothing below blocks it. | 0 (in chat 4749a509) | build 14 today |
| 1 | Turn the web baseline + Apple results into `tests/quarantine.json` with class and area owner. Promote dev → main under the ratchet. | ½ day | main moves again |
| 2 | Reserve 2 Mac slots for Tier 1, cap the full run at 3. Fix the cold native-prepare cache. Per-test timeout 90 s. | ½–1 day | Tier 1 ≈ 11–15 min |
| 3 | Full run ≤ 1 h: iPad subset, build once, 2 simulators per runner, screenshots nightly | 2–3 days | full run every 6 h actually finishes |
| 4 | Triage sprint, one chat per area: fix the 3 known root causes, delete or rewrite the 50 outdated tests, triage the 141 + 122 unclear, move layout checks to kit tests | 2–3 days with 4 chats | quarantine shrinks |
| 5 | Core-flow suite (web real backend + Apple), wired into TestFlight and Tier 1 for shared code | 1–2 days | hard release gate |
| 6 | Identifier contract check, `Test-Impact` trailer, screen tags, coverage map from the full run | 2 days | rot stops at the source |
| 7 | TestFlight 3×/day from dev, web dev deploy on every dev advance | ½ day | minutes-to-hours shipping |
| 8 | Area leases, AGENTS.md section, session-start hook, red-first rule, culprit auto-revert | 1 day | fewer collisions |
| 9 | Review after 2 weeks: Tier 1 p90, full-run duration, quarantine size → Mac mini yes or no | – | – |

Total ≈ 10–13 chat-days. Steps 1–3 come first because they make every later fix cheap to
verify. Codex is out of usage, so this runs on Claude within SocialHub's weekly share.

### Decisions for Marco

| # | Decision | Recommendation |
|---|---|---|
| D1 | Ship build 14 from the release batch without the full Apple run (one time) | **Yes**, after its iPhone Tier 1 and a core-flow check |
| D2 | Replace the expiring baseline with the quarantine ratchet and promote dev → main under it | **Yes** |
| D3 | TestFlight 3×/day from Tier-1-green dev (core flows must pass), App Store and production still from main | **Yes** |
| D4 | Controller reverts a culprit commit on dev after 4 h of unfixed red | **Yes** (dev only) |
| D5 | Outdated UI tests may be deleted when kit or web tests cover the same behaviour | **Yes** |
| D6 | Mac mini purchase (≈ €700–1,700) | **Wait** 2 weeks for the numbers |
