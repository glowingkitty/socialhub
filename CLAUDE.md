# SocialHub — Claude Code guidance

@AGENTS.md

## Claude-specific notes
- The model line in `AGENTS.md` is for Codex only. Claude chats keep the model
  they were started with; sub-agents use their configured defaults.
- Skills in `.agents/skills/` are also available as Claude skills through
  `.claude/skills` (a link to the same folder). Edit them in `.agents/skills/`.
- For frontend work read `.agents/rules/frontend.md` before editing.
- This is a separate project from OpenMates: OpenMates rules, scripts
  (`sessions.py`, CI coordinator, hooks) and Tasks do not apply here unless the
  user asks. Never copy OpenMates private notes or credentials into this repo, and never put
  anything about SocialHub into the OpenMates repo (AGENTS.md "OpenMates boundary").
- Git: work on `main` unless the user asks otherwise; commit each finished change with a clear
  message and push it; never rewrite history or force-push. A push starts no CI. Do not commit
  `.env`, `.local/`, `.tools/` or build output.
- GitHub Actions: off while the repo is private and billing is blocked (AGENTS.md "Testing and CI").
  Never trigger, wait for, poll or report on it, never run `scripts/ci-watch.sh` or `gh run watch`,
  and never send a billing/CI question; it is decided. A lifecycle nudge about CI needs no answer.
- Chat start: read `~/projects/socialhub/.local/test-status.md` (nightly E2B results) as information
  only, never as an order to fix those tests; mention it in the done push when your work touches a
  broken area (AGENTS.md "Test status at chat start").
- Tests: commit, then `scripts/e2b.sh <suite>` with Bash `run_in_background: true`; the chat is
  re-invoked when it finishes, so don't poll or sleep. Quote its final `E2B …` line. Sub-agents
  start their own E2B runs or hand back the commit SHA. Never run suites on the dev server.
- **Parity is a hard rule** (AGENTS.md "Web and Apple parity: HARD RULE"): every web change also
  lands in the iOS and macOS app in the same task, and the reverse. Order: web, then Apple, then an
  explicit parity pass. Not done until the Apple part is implemented (kit compiled locally) and the
  remaining differences (allowed exceptions only) are listed in the done push.
- Heavy work and low memory (AGENTS.md "Heavy work runs in E2B"): staging deploys only via
  `scripts/staging-deploy.sh` (images built in E2B); long runs (staging, simulator checks) via `scripts/job.sh start|wait`; a
  background command stopped "because the system is running low on memory" is restarted
  automatically once memory allows (Marco's rule overrides that notice), never asked about.
- Usage guard (AGENTS.md "Usage guard"): at <= 10% weekly usage left no chat starts or reopens
  until the reset; wrap up small, push only safe work, then stop. `scripts/usage-guard.sh status`.
- Apple builds: only on Marco's Mac, never in the cloud, and only for TestFlight, and **batched**
  (AGENTS.md "Batched TestFlight"): never start `scripts/apple-remote-release.sh` for a release. After
  pushing, run `scripts/testflight-batch.sh request` and end the turn; the hourly scheduler builds
  latest main and wakes the chat with the build number, then send the one done push. Apple tests
  are NOT run on the Mac (owner rule, 28 Nov 2026); never pass `--with-tests` and never ask Marco
  about tests. If the Mac is unreachable or needs a login, send an `ask` push.
- Apple checks: in the iOS/iPadOS Simulator on the build Mac only (owner rule, 5 Dec 2026), never on
  Marco's real iPad or iPhone unless he asks. A busy or locked simulator, device or Xcode lock is
  not broken: check the queue/lock, back off and retry; never restart a device for it.
- Proof: done pushes attach screenshots and a short recording (`--attach`, AGENTS.md "Proof on
  Discord"): `frontend/scripts/proof-capture.mjs` for web (also the proof for Apple parity work,
  since Apple tests and screenshots are not run on the Mac).
- Done-signal: finish with exactly one `scripts/discord-notify.sh done|ask` push (AGENTS.md
  "Discord"). It also writes the chat-lifecycle marker, so the supervisor treats the chat
  like an OpenMates chat. An automated wake belongs to the current conversation only.
- Media and licence: add no externally sourced, licensed or AI-generated media (AGENTS.md
  "Media"); the planned licence is AGPL-3.0; never change repo visibility or publish.
- Remote access: chats started from the Claude app for this project run in the
  zellij session `socialhub` (bridge tab `remote-control`).
- Starting another chat from a chat on the dev server: use the local tools,
  `scripts/claude-remote.sh launch "<title>" "<prompt>"` or `create_session`
  with the SocialHub Remote Control environment. The OpenMates Dev MCP
  connector is only for the owner's Claude iOS/Mac app and is blocked here.
