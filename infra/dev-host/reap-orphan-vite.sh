#!/usr/bin/env bash
# Dev host: stop Vite dev servers left behind by closed or finished chats (owner approval,
# 6 Dec 2026). Stopped only when ALL hold: older than 2 h, no open connection on its port, and the
# chat that started it (CLAUDE_CODE_SESSION_ID / OPENMATES_CHAT_ID in its environment) has no live
# process any more. A server without a chat id must also be older than 24 h. Logs to the journal.
set -uo pipefail
min_age=$((2 * 3600)) no_chat_age=$((24 * 3600))
declare -A live=()
for f in "$HOME"/.claude/sessions/*.json; do
  pid="$(basename "$f" .json)"; [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null || continue
  id="$(jq -r '.sessionId // empty' "$f" 2>/dev/null)"; [[ -n "$id" ]] && live[$id]=1
done
chat_of() { tr '\0' '\n' < "/proc/$1/environ" 2>/dev/null | sed -n 's/^\(CLAUDE_CODE_SESSION_ID\|OPENMATES_CHAT_ID\)=//p' | head -1; }
# Any other live process (not a Vite tree) with the same chat id keeps the server.
chat_alive() {
  local id="$1" dir p cmd
  [[ -n "${live[$id]:-}" ]] && return 0
  for dir in /proc/[0-9]*; do
    [[ -O "$dir" ]] || continue
    p="${dir#/proc/}"
    tr '\0' '\n' < "$dir/environ" 2>/dev/null | grep -qx "\(CLAUDE_CODE_SESSION_ID\|OPENMATES_CHAT_ID\)=$id" || continue
    cmd="$(tr '\0' ' ' < "$dir/cmdline" 2>/dev/null)"
    [[ "$cmd" =~ (vite|esbuild|pnpm|npm|^sh\ -c|node_modules) ]] && continue
    return 0
  done
  return 1
}
for dir in /proc/[0-9]*; do
  [[ -O "$dir" ]] || continue
  pid="${dir#/proc/}"
  cmd="$(tr '\0' ' ' < "$dir/cmdline" 2>/dev/null)"
  [[ "$cmd" =~ ^node\ [^\ ]*vite(/bin/vite)?\.js\ (dev|--|--host|--port) || "$cmd" =~ ^node\ [^\ ]*vite/bin/vite\.js$ ]] || continue
  age="$(ps -o etimes= -p "$pid" | tr -d ' ')"; [[ -n "$age" ]] || continue
  (( age >= min_age )) || continue
  ports="$(ss -ltnpH 2>/dev/null | grep "pid=$pid," | awk '{print $4}' | sed 's/.*://' | sort -u)"
  busy=0
  for port in $ports; do
    [[ -n "$(ss -tnH state established "( sport = :$port )" 2>/dev/null)" ]] && busy=1
  done
  (( busy )) && continue
  id="$(chat_of "$pid")"
  if [[ -n "$id" ]]; then chat_alive "$id" && continue
  else (( age >= no_chat_age )) || continue
  fi
  pgid="$(ps -o pgid= -p "$pid" | tr -d ' ')"
  echo "stopping orphaned Vite dev server pid $pid (age $((age / 3600)) h, chat ${id:-unknown}, ports ${ports//$'\n'/ }, cwd $(readlink "$dir/cwd"))"
  if [[ -n "$pgid" && "$pgid" == "$pid" ]]; then kill -TERM -- "-$pgid" 2>/dev/null; else kill -TERM "$pid" 2>/dev/null; fi
done
