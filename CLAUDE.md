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
- Git: follow "Shipping and tests" in `AGENTS.md`. Only `main` and `dev` exist: work in a detached
  worktree on `origin/dev` and submit to `dev` through Tier 1, which also queues the TestFlight
  batch from `dev`. Fix your own red first. Commit with a clear message and push without rewriting
  history or force-pushing. Do not commit `.env`, `.local/`, `.tools/` or build output.
- Follow `AGENTS.md` for nightly status, E2B checks, web and Apple parity, staging, the usage
  guard and batched TestFlight. In Claude, start E2B and job waiters with Bash
  `run_in_background: true` so completion wakes this chat. Helpers return their commit SHA
  or run their own E2B checks.
- Submit Apple builds and affected tests with `scripts/ci-submit.sh`. For full verification, use the shared six-hour GitHub and E2B run
  in AGENTS.md. Run web and Rust checks in E2B. Reserve the build Mac for TestFlight, App Store
  releases and expressly requested checks on connected devices. Keep dev-host checks lightweight.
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
