# SocialHub working conventions

- Use `gpt-6.1-sol` for Codex planning, implementation, investigation, and helpers. Select it explicitly for helpers; prefer low effort for routine work and medium for bounded debugging. Delegate only independent tasks when useful.
- This model preference never applies to OpenMates inference: retain automatic routing without model/provider flags, mentions, or account overrides.
- The backend/workers/CLI and shared native client core are implemented in Rust. The web UI uses static browser-rendered React/TypeScript/Vite in `frontend/`; SwiftUI is selected for iOS/iPadOS/macOS/watchOS. No SSR, production Node application server or Python application/tooling. The Python implementation was retired after parity checks; see [migration evidence](docs/reports/rust-migration.md). Read [the architecture decision](docs/specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24) and [.agents/rules/frontend.md](.agents/rules/frontend.md) for relevant work. Keep client/server dependencies separate; full-core web/Apple bindings and Watch support require their own validation.
- The web app remains a UI dummy using browser-local fixtures. TypeScript fixture actions and persistence are permitted; production reusable domain/headless operations, encryption/decryption, authentication/storage policy, sync, reconnect and recovery belong in the shared Rust core. Web will reuse it through WASM, CLI/TUI natively, and Apple through native bindings. React owns presentation state, accessibility, animation, navigation and thin browser APIs. Do not implement or claim production core integration as part of UI work.
- Relevant adapted skills live in `.agents/skills/`: `figma-reference`, `verify-component-preview`, `verify-ui-change`, and `create-demo-video`. Read the relevant `SKILL.md` when using one.
- Run local component preview verification before broader UI flows. Preview fixtures live beside components in `frontend/src/lib/components/`; capture `/dev/preview/<Component>?chrome=0`.
- Local checks: `pnpm --dir frontend check`, `pnpm --dir frontend build` and `pnpm --dir frontend proof` (proof recordings). Test suites run only in GitHub Actions; see "Testing and CI" below. Inspect results before claiming success.
- Keep real interaction recordings, WebVTT captions, and reviewed proof evidence for material UI work; do not substitute a slideshow for browser video.
- Never enable or use Vercel Turbo machines. Use default build resources with no additional-cost build settings. Browser proof runs locally and requires no deployment.
- Discord: when the owner asks for a notification, or a remote/long task finishes or is blocked on them, send exactly one push with `scripts/discord-notify.sh done --summary "<one short sentence, ≤110 chars>"` or `ask --question "…" --recommendation "…"` (never for progress). It uses the same Discord channel and webhook configuration as OpenMates without copying it, and it is this project's done-signal: a confirmed push also writes the chat-lifecycle marker exactly like OpenMates' `agent_question.py`, so the supervisor counts the chat as done (✅) or waiting on Marco (❓). Use this script, not OpenMates' `agent_question.py`. A chat that ends without a push, a question or a background CI waiter gets a lifecycle nudge. Never print, log or commit webhook URLs.
- Preserve unrelated changes, credentials, and private data. Do not add approval ceremonies for local, reversible implementation or verification already within scope.

## Testing and CI (owner rule, 22 Nov 2026)

Test suites never run on the dev server. They run in GitHub Actions on the private repo
`glowingkitty/socialhub`, modelled on OpenMates' isolated CI:
`.github/workflows/frontend.yml` (tsc + unit specs + build, Playwright in 4 parallel shards,
and one serial job for the `@motion` tests) and `.github/workflows/rust.yml`
(fmt, clippy, wasm32 check; workspace tests against Postgres, Dragonfly, Garage S3 and
Chromium/Firefox/WebKit). Path filters mean frontend-only commits don't start Rust jobs, and the
reverse. A newer push cancels the superseded run. `.claude/hooks/test-guard.sh` blocks local suite runs.

- Allowed locally: `check`, `build`, `proof`, the bare `/dev/preview` captures of the verify
  skills, `cargo fmt/check/clippy/build`, and, only while debugging, one targeted spec per
  command (`npx playwright test tests/flows/x.spec.ts -g "case" --project=phone`, no
  `--repeat-each`) or one package-filtered Rust test (`cargo test -p <crate> <name>`).
  Never run `test:components`, `test:e2e`, `test:unit`, `scripts/test.sh` or a workspace
  `cargo test` here; never rerun flaky timing tests locally (reproduce them in CI). The
  override `SOCIALHUB_ALLOW_LOCAL_SUITE=1` is only for when Marco explicitly asks in that chat.
- Work loop for every change:
  1. Make the change; run `pnpm --dir frontend check` (plus the one relevant spec if needed).
  2. Deploy a Vercel **preview** right away so Marco can look at it:
     `pnpm --dir frontend build && node frontend/scripts/package-vercel.mjs && vercel deploy --cwd frontend --prebuilt --scope marcos-projects-e740a395 --yes`
     (no `--prod`; note the printed preview URL).
  3. Commit with a clear message and `git push` (`main`, or a branch + PR). CI starts by itself.
  4. Watch CI the way OpenMates chats do: start `scripts/ci-watch.sh` in the background right
     after the push. It waits for every run of the commit, prints each job's result and
     duration, and exits; the chat is re-invoked then. Don't poll in turns, and don't end
     a turn while your run has no waiter.
  5. Red: start from the failure report (the "Merge failure report" job summary, the
     `playwright-report`/`traces-shard-N` artifacts via `gh run download <id> -n …`,
     `gh run view <id> --log-failed`), fix, push again. A test that only passed on retry
     ("flaky") is a defect to fix, not a pass. Rerun only infrastructure failures
     (`gh run rerun <id> --failed`).
  6. Green for that exact commit: promote the preview to the main demo
     (`vercel promote <preview-url> --scope marcos-projects-e740a395 --yes`; if Vercel
     refuses, redeploy that commit's clean build with `--prebuilt --prod`), then run
     `node frontend/scripts/deployment-smoke.mjs https://socialhub-ui-demo.vercel.app`.
     Never deploy `--prod` before CI is green for the commit being deployed.
  7. Send one Discord push with the URL and the CI status, e.g.
     `scripts/discord-notify.sh done --summary "Add-contact fix live https://socialhub-ui-demo.vercel.app, CI green in 7m"`;
     if CI is red and you need Marco: `ask` with the preview URL.
- Never claim a pass from a queued, cancelled, stale or other commit's run; quote the final
  `CI <status> <sha> <time>` line of `ci-watch.sh`.
- Keep Actions minutes reasonable: push finished, batched changes, not every small edit.
- Motion in tests: Playwright emulates reduced motion and starts Vite with
  `VITE_SOCIALHUB_TEST=1`, so CSS transitions finish at once (`frontend/src/lib/test-motion.css`).
  A test that measures motion (frame sampling, easing, durations, slide-ins) gets
  `{ tag: '@motion' }` and its file imports `test` from `frontend/tests/motion.ts`, which
  turns motion back on for it; CI runs @motion tests in a serial job. Wait with
  `settled(page)` (`frontend/tests/settle.ts`) or `expect.poll` instead of `waitForTimeout`;
  fixed waits only for "nothing happens for N ms" checks.

Frontend guidance is adapted from OpenMates; see the attribution in each local skill and rule. OpenMates source remains unchanged.

- Figma layout is structural: preserve oversized shapes beyond frame edges, overlaps, framing, content order and relative screen positions. Color/style exploration must not add hero copy, marketing sections, default toolbars, or new card content. Verify reference and rendered images together plus key geometry before claiming alignment.
