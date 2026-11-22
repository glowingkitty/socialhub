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
  user asks. Never copy OpenMates private notes or credentials into this repo.
- Git: work on `main` unless the user asks otherwise. Commit each finished change with
  a clear message and push it so GitHub CI tests it (AGENTS.md "Testing and CI"); never
  rewrite history or force-push. Do not commit `.env`, `.local/`, `.tools/` or build output.
- Tests: never run suites on the dev server (the `test-guard.sh` PreToolUse hook blocks
  them). After `git push`, start `scripts/ci-watch.sh` with Bash `run_in_background: true`;
  the chat is re-invoked when CI finishes, so there's no need to poll or sleep. Sub-agents don't
  wait on CI: they push, hand back the commit SHA and end.
- Remote access: chats started from the Claude app for this project run in the
  zellij session `socialhub` (bridge tab `remote-control`).
- Starting another chat from a chat on the dev server: use the local tools,
  `scripts/claude-remote.sh launch "<title>" "<prompt>"` or `create_session`
  with the SocialHub Remote Control environment. The OpenMates Dev MCP
  connector is only for the owner's Claude iOS/Mac app and is blocked here.
