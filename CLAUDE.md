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
- Git: work on `main` unless the user asks otherwise. Commit with a clear
  message only when the user asks or the task says so; never rewrite history or
  force-push. Do not commit `.env`, `.local/`, `.tools/` or build output.
- Remote access: chats started from the Claude app for this project run in the
  zellij session `socialhub` (bridge tab `remote-control`).
- Starting another chat from a chat on the dev server: use the local tools,
  `scripts/claude-remote.sh launch "<title>" "<prompt>"` or `create_session`
  with the SocialHub Remote Control environment. The OpenMates Dev MCP
  connector is only for the owner's Claude iOS/Mac app and is blocked here.
