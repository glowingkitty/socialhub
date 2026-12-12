# Handover: CI stop, E2B tests, Apple-on-Mac, OpenMates boundary, AGPL, media (23 Nov 2026)

From the Claude chat "Stop CI retries, move tests to E2B, AGPL and media rules", stopped by Marco
(Claude weekly usage at about 93%). The Codex chat continues from here. The original brief is
Marco's seven decisions, summarised below. Read AGENTS.md first: its rules now encode all of them.

## Decisions (Marco, voice call, 23 Nov 2026)
1. GitHub Actions stays off: the repo is private, billing is blocked and Marco will not pay. No chat
   triggers, waits for, retries or asks about it.
2. Linux tests run in E2B the way OpenMates does it, never on the dev server.
3. No Apple build or test runs in the cloud. They run only on Marco's Mac as part of the TestFlight build.
4. Nothing about SocialHub goes into the OpenMates repo.
5. The licence will be AGPL-3.0 (not Apache-2.0). Don't publish and don't change visibility.
6. No third-party, licensed or AI-generated media. All demo images are removed before going
   public (not yet), so the demo needs a media-off mode in web and Apple.

## Done (committed on `main` in the commit that adds this file)
- **Rules**: AGENTS.md, CLAUDE.md and the generated AGENTS.override.md are in sync
  (`scripts/agents-md.sh check` passes). New sections: "Testing and CI" (Actions off, E2B
  commands, no Apple in the cloud), "OpenMates boundary", "Media", and "Licence and going public".
  apple/AGENTS.md "Builds and tests" now says: write the code, compile only the kit locally, list
  unrun tests.
- **Actions gated**: every workflow is `workflow_dispatch` only and every job has
  `if: vars.SOCIALHUB_ACTIONS == 'enabled'` (the variable is unset). `apple.yml` moved to
  `.github/workflows-disabled/`. Actions is also disabled at repo level (`gh api …/actions/permissions`
  → enabled:false; I didn't change that, it was already off).
- **Scripts**: `scripts/ci-watch.sh` is inert (it prints "CI disabled" and exits 0).
  `scripts/apple-proof.sh` refuses. `scripts/discord-notify.sh ask` refuses CI/billing questions.
  `.claude/hooks/test-guard.sh` blocks `gh workflow run|enable` and `gh run rerun|watch`.
  `.claude/settings.json` drops the gh-run/ci-watch allowances and denies those commands.
- **E2B**: `scripts/e2b.sh <suite>` (dev host) → OpenMates' standalone E2B runner →
  `scripts/e2b/suite.sh` in the sandbox. `scripts/e2b/services.sh` installs Postgres 16 (PGDG),
  Dragonfly v1.25.0 and Garage v2.4.1 without Docker, on the compose ports. Suites: frontend,
  playwright, motion, rust-lint, rust-test, web-core, bench, all, shell.
- **Apple on the Mac**: `apple/scripts/mac-check.sh` reproduces the old apple.yml (kit tests,
  fixture check, web reference, iPhone+iPad UI tests, walkthrough recording, macOS build, screenshot
  comparison, `--media none`). `apple/scripts/testflight.sh` runs it before archiving (`--skip-tests`).
  apple/README.md has "Build and test on the Mac" and "Written but unrun". **None of this has
  run on a Mac yet** (only `bash -n`).
- **Licence**: `docs/reports/licence-agpl.md` and `docs/reports/licence-audit.json` (505 crates and
  70 npm packages, none incompatible; flagged items and open points are in the report). README has a
  "Licence" section. There was no Apache recommendation in tracked files: chat 19bddf34 only said it
  in chat and in a local push log.
- **Open-source checklist**: `docs/open-source-checklist.md` covers licence, media, the git history
  scrub (fresh public repo with squashed history preferred), secrets and dev-server details, and
  CI for the public repo.

## E2B evidence (all run on commit 98335ac of temporary branch `tmp/e2b-suites`, whose scripts equal the committed ones)
- `E2B frontend passed 7b09ead02146 0m45s` (tsc, 40 unit specs, build; same suite.sh minus the apt fix)
- `E2B rust-lint passed 7b09ead02146 1m34s`
- `E2B playwright passed 98335acedf80 2m21s` (shard 1/4: 130 passed, 5 skipped)
- `E2B web-core passed 98335acedf80 4m52s` (8 real-backend specs)
- `E2B playwright passed` shards 2/4 (130), 3/4 (105), 4/4 (120); `E2B motion passed 98335acedf80 3m16s` (47)
- Still running when the chat stopped, result unknown: `rust-test`. Logs are in
  `<temporary-session-dir>/-home-superdev-projects-socialhub/c2c9b0c2-ea95-4b7a-a7ed-0900d1ee3774/scratchpad/e2b-*.log`.
  **Run on the new main commit**: `scripts/e2b.sh rust-test` (first full run; it got as far as
  starting the services), then `scripts/e2b.sh bench` (never run).
- After that, delete the temporary worktree:
  `git worktree remove <temporary-session-dir>/-home-superdev-projects-socialhub/c2c9b0c2-ea95-4b7a-a7ed-0900d1ee3774/scratchpad/e2bwt && git branch -D tmp/e2b-suites`.

## Open: exact next steps
1. **E2B runs** above. Fix any failures in `scripts/e2b/*.sh` (not the tests) when they are
   infrastructure problems.
2. **OpenMates cleanup (decision 4): unfinished, uncommitted.** It is in the OpenMates agent session
   whose worktree is `~/projects/OpenMates/.openmates-agent-worktrees/agent-5873` (integration
   worktree `integration-5873-383a4dab92d0`). Done there so far:
   - `scripts/socialhub_e2b.py` renamed to the generic `scripts/e2b_repo_run.py` (`--repo` is
     required, `--sandbox-root` defaults to /home/user/repo), with `scripts/tests/test_e2b_repo_run.py`;
   - "socialhub" fixture names in `test_claude_idle_chats.py` neutralised;
   - "SocialHub" example names in specs, plans, tests, the Svelte harness and Swift replaced with a
     neutral name, generated spec files touched.
   Still to do: run its focused tests, review the diff (`git -C <worktree> diff`, then
   `git grep -i socialhub` must be empty), and land it through OpenMates' own session/commit workflow
   (read OpenMates AGENTS.md/CLAUDE.md). Use a neutral commit message that does not name SocialHub.
   It is still on `dev` as `scripts/socialhub_e2b.py`. `scripts/e2b.sh` already prefers
   `e2b_repo_run.py` and falls back to the old name.
   Cannot be fixed without a history rewrite (Marco decides): commit messages in OpenMates history
   mention SocialHub, e.g. f7ea1e0ee2 "…A real SocialHub Rust test passed…"; list them with
   `git -C ~/projects/OpenMates log --all -i --grep=socialhub --oneline`.
   Also not in the repo but worth knowing: the lifecycle supervisor in OpenMates' tests used a
   "socialhub" zellij session name. Check that the generic version still sees the `socialhub` session.
3. **Media (decision 6): web part partly done, uncommitted.** Worktree
   `<socialhub-worktree>/.claude/worktrees/agent-a517254457c52fc15` (branch
   `worktree-agent-a517254457c52fc15`, based on 6112af2) has uncommitted edits across
   `frontend/src/lib/components/*`, `fixtures.ts`, `stickers.ts`, pages and tests for a media-off mode.
   Planned design: env `VITE_SOCIALHUB_MEDIA=none` plus the runtime override `?media=none|full`.
   Initials on deterministic gradients (FNV-1a over the id, fixed palette, 135°). Event, space and
   post images become a colour block plus one of 4 code-drawn SVG patterns, and videos the same plus
   a play glyph. Check `git -C <worktree> status`/`diff` to see how far it got. Then:
   - finish it, with one module holding hash, palette and patterns, and write the spec in
     `docs/specs/media-placeholders.md` precisely enough that Apple can match it;
   - write `docs/reports/media-inventory.md` covering every image, video and font, with origin
     (unknown marked as such): about 700 tracked files in frontend/static/{proof,figma,stickers,images,media}
     and apple/SocialHub/Resources;
   - write `scripts/prepare-public.sh`: a dry run by default, `--apply` removes non-original media
     from a reviewable manifest, then it checks the tree for media, secrets, webhooks and dev-server
     paths, and reminds about the history scrub;
   - add a Playwright spec that checks no media requests and visible placeholders in media=none
     mode; run all suites in both modes in E2B; capture proof with `frontend/scripts/proof-capture.mjs`;
   - Apple: implement the identical media-off mode in SwiftUI (env/launch argument
     `SOCIALHUB_MEDIA=none`; the UI tests pass it via launchEnvironment;
     `mac-check.sh --media none` sets `TEST_RUNNER_SOCIALHUB_MEDIA=none`). Compile the kit only and
     list the new tests under "Written but unrun".
   Do not delete any media yet.
4. **Chats to notify (decision 1).** Of the chats Marco named, `e7d6146f 75b06172 a3fb4998 c67a90cf
   492b9f1d 70656ec1 0633f422 53e043b2 09583042` are empty chats spawned by the lifecycle bug and
   already archived (`~/.claude/archived-empty-chats/socialhub/`). Nothing to message. `19bddf34`
   was a Codex chat that has ended. `846cb530` (OpenMates "Fix dev chat pipeline") got a note. The
   live SocialHub Apple chat `ce260b78` (zellij `socialhub` tab 3, "Native SwiftUI SocialHub app")
   could not be messaged: it is in the `claude agents` view, and typing there would start a new
   chat. Tell Marco, or resume it with a note: stop waiting on Apple CI, commit the code, list unrun tests, finish.
5. **Open points for Marco** (put them in the done push or an ask, not as a CI question):
   `AGPL-3.0-only` vs `-or-later`; App Store vs AGPL (publishing as sole copyright holder, a §7
   exception, or dual licensing); CLA vs DCO; whether to rewrite OpenMates history; and the public
   repo's CI.

## Rules for the continuing chat
Don't trigger GitHub Actions. Don't change repo visibility. Don't delete media yet. Put nothing about
SocialHub into OpenMates. Finish with exactly one `scripts/discord-notify.sh done` push with proof,
or `--no-proof "<why>"`.
