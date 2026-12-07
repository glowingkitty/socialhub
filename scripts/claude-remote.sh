#!/usr/bin/env bash
# Remote Control for SocialHub Claude Code chats on the dev server.
#
# Chats live in their own zellij session (default `socialhub`), separate from the
# OpenMates `claude` session, so they start in this repository and its CLAUDE.md
# applies. The `remote-control` tab runs the `claude remote-control` bridge that
# the Claude app uses to start new SocialHub chats.
#
#   scripts/claude-remote.sh ensure                       # create session + bridge if missing
#   scripts/claude-remote.sh launch <title> <prompt> [model] [effort]
#   scripts/claude-remote.sh status
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SESSION="${SOCIALHUB_ZELLIJ_SESSION:-socialhub}"
BRIDGE_NAME="${SOCIALHUB_BRIDGE_NAME:-SocialHub}"
ZELLIJ_BIN="${ZELLIJ_BIN:-$(command -v zellij || echo /usr/local/bin/zellij)}"
CLAUDE_BIN="${CLAUDE_BIN:-$HOME/.local/bin/claude}"
DEFAULT_MODEL="${SOCIALHUB_CLAUDE_MODEL:-claude-opus-5-5}"
DEFAULT_EFFORT="${SOCIALHUB_CLAUDE_EFFORT:-high}"
# Cron and systemd lack XDG_RUNTIME_DIR; zellij would not find the live session.
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
# Tabs inherit the zellij server's environment; put user tool folders first.
TAB_PATH="$HOME/.npm-global/bin:$HOME/.local/bin:$HOME/.cargo/bin:${PATH:-/usr/bin:/bin}"
# Owner rule (6 Dec 2026): runs stopped for low memory must not need anyone's go. Claude Code's
# low-memory reaper stops idle chats' background commands (deploy and TestFlight waiters, E2B waits),
# which frees little; the host is protected instead by OOMPolicy=continue on chat scopes, the OOM
# victim preference for build tools (infra/dev-host) and heavy work in E2B. The bridge passes this
# to the chats it starts.
TAB_ENV=("PATH=$TAB_PATH" "CLAUDE_CODE_DISABLE_BG_SHELL_PRESSURE_REAP=1")
# A session or tab started from inside another Claude chat inherits that chat's
# CLAUDE_CODE_SESSION_ID, CLAUDE_CODE_CHILD_SESSION, CLAUDE_PID and similar. A
# chat started with them believes it is a child session: it writes no local
# transcript and no ~/.claude/sessions record, so the dev connector cannot list
# or search it. Every zellij server and tab command starts through this scrub.
SCRUB=(/bin/bash -c 'for v in $(compgen -e); do case $v in CLAUDE*) unset "$v";; esac; done; exec "$@"' scrub-claude-env)

zj() { "$ZELLIJ_BIN" "$@"; }
# Create the background zellij server without the caller's Claude variables.
zj_create() { (cd "$REPO_ROOT" && "${SCRUB[@]}" "$ZELLIJ_BIN" attach --create-background "$SESSION"); }

state() {
  local line
  line="$(zj list-sessions -n 2>/dev/null | awk -v s="$SESSION" '$1 == s' || true)"
  if [[ -z "$line" ]]; then echo missing
  elif [[ "$line" == *EXITED* ]]; then echo exited
  else echo live
  fi
}

bridge_live() {
  zj --session "$SESSION" action list-panes -c -t -j 2>/dev/null | python3 -c '
import json, sys
panes = json.load(sys.stdin)
sys.exit(0 if any(p.get("tab_name") == "remote-control" and not p.get("is_plugin") and not p.get("exited")
                  for p in panes) else 1)'
}

ensure() {
  case "$(state)" in
    live)
      bridge_live && return 0
      # Session is up but the bridge tab exited or was closed: drop it and start a fresh one.
      zj --session "$SESSION" action go-to-tab-name remote-control >/dev/null 2>&1 \
        && zj --session "$SESSION" action close-tab >/dev/null 2>&1 || true ;;
    exited) zj delete-session "$SESSION" --force >/dev/null 2>&1 || true
      zj_create ;;
    missing) zj_create ;;
  esac
  zj --session "$SESSION" action new-tab --name remote-control --cwd "$REPO_ROOT" -- \
    "${SCRUB[@]}" /usr/bin/env "${TAB_ENV[@]}" "$CLAUDE_BIN" remote-control --name "$BRIDGE_NAME" --permission-mode auto
}

launch() {
  local title="${1:?title required}" prompt="${2:?prompt required}"
  local model="${3:-$DEFAULT_MODEL}" effort="${4:-$DEFAULT_EFFORT}"
  # Usage guard (owner rule, 7 Dec 2026): at <= 10% weekly usage left, starts wait for the reset.
  if [[ "$prompt" != *"[override usage guard]"* ]] && "$REPO_ROOT/scripts/usage-guard.sh" blocked 2>/dev/null; then
    local q; q="$(cd "$(git -C "$REPO_ROOT" rev-parse --git-common-dir)/.." && pwd)/.local/usage-guard/queued-starts.jsonl"
    mkdir -p "$(dirname "$q")"
    jq -cn --arg title "$title" --arg prompt "$prompt" --arg model "$model" --arg effort "$effort" \
      --arg at "$(date -u +%FT%TZ)" '{at: $at, title: $title, prompt: $prompt, model: $model, effort: $effort}' >> "$q"
    echo "usage guard: weekly Claude usage is low; \"$title\" is queued until the reset ($q). Marco can pass [override usage guard]." >&2
    exit 0
  fi
  if [[ "${model,,}" == *fable* && "${SOCIALHUB_FABLE_REQUESTED:-}" != 1 ]]; then
    echo "refusing $model: Fable only on the user's explicit request (set SOCIALHUB_FABLE_REQUESTED=1)" >&2
    exit 2
  fi
  ensure
  zj --session "$SESSION" action new-tab --name "$title" --cwd "$REPO_ROOT" -- \
    "${SCRUB[@]}" /usr/bin/env "${TAB_ENV[@]}" "$CLAUDE_BIN" --remote-control "$title" \
    --model "$model" --effort "$effort" --permission-mode auto "$prompt"
  echo "$SESSION/$title"
}

case "${1:-}" in
  ensure) ensure; echo "$SESSION: $(state)" ;;
  launch) shift; launch "$@" ;;
  status) echo "$SESSION: $(state)" ;;
  *) echo "usage: $0 ensure | launch <title> <prompt> [model] [effort] | status" >&2; exit 64 ;;
esac
