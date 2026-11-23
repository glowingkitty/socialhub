#!/usr/bin/env bash
# Run this repository's Claude Code hooks for Codex chats, so both engines obey one rule set.
#
# .codex/hooks.json is fixed: it sends every Codex hook event here, and this script reads
# .claude/settings.json at run time and runs the Claude hooks whose matcher fits. A hook
# therefore exists once, in .claude/settings.json. Codex hook payloads and decisions match
# Claude's (same event names, `Bash` with tool_input.command, exit 2 + stderr or JSON
# `decision: block` refuses).
#
# Translation: Codex `apply_patch` matches Claude Edit|Write|MultiEdit|NotebookEdit matchers
# (as tool_name Edit, file_path = first patched file, file_paths = all), `spawn_agent` matches
# Agent|Task; `*` or no matcher matches all. session_id becomes the chat id the launcher
# exported ($OPENMATES_CHAT_ID), so discord-notify.sh and the chat lifecycle see the chat; the
# Codex thread id is stored in the chat's registry record. Plain stdout of a Stop hook is
# dropped (Codex accepts JSON only there).
#
# Built-in guards (PreToolUse, before the repository hooks):
#   * a chat may not change or switch off the Codex hooks and config;
#   * sub-agents keep the chat's model and at most medium effort;
#   * the permissions.deny rules of .claude/settings.json hold for Codex too:
#     Bash(prefix:*) refuses matching commands, Read/Edit/Write(path) refuses commands and
#     patches that touch the path (Codex reads and writes files through the shell).
# A hook that fails to run is reported on stderr and does not block (as in Claude Code).
#
# Usage (.codex/hooks.json): scripts/codex-hook-adapter.sh --event PreToolUse < payload.json
# Check: .github/workflows/agents.yml runs scripts/codex-setup.sh check --no-cli (with smoke cases).
set -uo pipefail

[[ "${1:-}" == --event && -n "${2:-}" ]] || { echo "usage: $0 --event <Codex hook event>" >&2; exit 64; }
event="$2"
root="${CODEX_ADAPTER_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
settings="$root/.claude/settings.json"
payload="$(cat)"
jq -e 'type == "object"' >/dev/null 2>&1 <<<"$payload" || { echo "codex-hook-adapter: payload is not JSON; hooks skipped" >&2; exit 0; }

uuid='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
chat="${OPENMATES_CHAT_ID:-}"
if [[ "$chat" =~ $uuid ]]; then
  thread="$(jq -r '.session_id // ""' <<<"$payload")"
  record="${OPENMATES_CODEX_CHATS_DIR:-}/$chat.json"
  if [[ "$thread" =~ $uuid && "$thread" != "$chat" && -n "${OPENMATES_CODEX_CHATS_DIR:-}" && -f "$record" ]] &&
     [[ "$(jq -r '.thread_id // ""' "$record" 2>/dev/null)" != "$thread" ]]; then
    tmp="$record.$$.tmp"
    jq --arg t "$thread" '.thread_id = $t' "$record" > "$tmp" && mv "$tmp" "$record"
  fi
  payload="$(jq -c --arg c "$chat" '. + {codex_thread_id: (.session_id // ""), session_id: $c}' <<<"$payload")"
fi

tool="$(jq -r '.tool_name // ""' <<<"$payload")"
command="$(jq -r '.tool_input.command // .tool_input.patch // "" | if type == "array" then join("\n") else . end' <<<"$payload")"
refuse() { printf '%s\n' "$1" >&2; exit 2; }

patched_files() { # absolute paths of an apply_patch body
  local cwd
  cwd="$(jq -r '.tool_input.workdir // .cwd // ""' <<<"$payload")"
  [[ -n "$cwd" ]] || cwd="$PWD"
  sed -nE 's/^\*\*\* (Add|Update|Delete) File: (.*)$/\2/p; s/^\*\*\* Move to: (.*)$/\1/p' <<<"$command" |
    while IFS= read -r path; do [[ "$path" == /* ]] && echo "$path" || echo "$cwd/$path"; done
}

if [[ "$event" == PreToolUse ]]; then
  # Self guard.
  protected='\.codex/(hooks\.json|config\.toml|requirements\.toml)|/etc/codex/'
  self="codex self guard: the Codex hooks and config are managed outside the chat; a chat may not change or bypass them"
  if [[ "$tool" == apply_patch ]]; then
    patched_files | grep -qE "$protected" && refuse "$self"
  elif [[ "$tool" == Bash ]]; then
    grep -qE "$protected" <<<"$command" &&
      grep -qE '(^|[[:space:];&|])(rm|mv|cp|tee|truncate|chmod|ln|unlink|install|perl|python3?)([[:space:]]|$)|sed -i|>|git (checkout|restore)' <<<"$command" &&
      refuse "$self"
    grep -qE 'features\.hooks *= *false|codex_hooks *= *false|--disable-?hooks' <<<"$command" && refuse "$self"
  fi
  # Agent guard.
  if [[ "$tool" == spawn_agent ]]; then
    model="$(jq -r '.tool_input.model // "" | ascii_downcase' <<<"$payload")"
    chat_model="${OPENMATES_CHAT_MODEL,,}"
    [[ -n "$model" && "$model" != "$chat_model" ]] &&
      refuse "codex agent guard: sub-agents run on the chat's model (${chat_model:-its default}); drop the model override '$model'"
    effort="$(jq -r '.tool_input.reasoning_effort // .tool_input.effort // "" | ascii_downcase' <<<"$payload")"
    [[ "$effort" =~ ^(high|xhigh|max|ultra)$ ]] && refuse "codex agent guard: effort is at most medium, not $effort"
  fi
  # Deny guard (permissions.deny of .claude/settings.json).
  if [[ -f "$settings" && ( "$tool" == Bash || "$tool" == apply_patch ) ]]; then
    trimmed="$(sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' <<<"$command")"
    files="$([[ "$tool" == apply_patch ]] && patched_files)"
    while IFS= read -r rule; do
      [[ "$rule" =~ ^([A-Za-z]+)\((.+)\)$ ]] || continue
      kind="${BASH_REMATCH[1]}" arg="${BASH_REMATCH[2]}"
      denied="codex deny guard: $rule is denied in .claude/settings.json"
      if [[ "$kind" == Bash && "$tool" == Bash ]]; then
        prefix="${arg%:\*}"
        [[ "$trimmed" == "$prefix" || "$trimmed" == "$prefix "* ]] && refuse "$denied"
      elif [[ "$kind" =~ ^(Read|Edit|Write)$ ]]; then
        tilde="${arg%%\**}"; tilde="${tilde%/}"; tilde="${tilde#./}"
        literal="$tilde"; [[ "$literal" == "~"* ]] && literal="$HOME${literal:1}"
        [[ "$arg" == ./* ]] && literal="$root/$tilde"
        [[ -n "$tilde" ]] || continue
        if [[ "$tool" == Bash ]] && { [[ "$command" == *"$literal"* ]] || [[ "$command" == *"$tilde"* && "$tilde" == "~"* ]] ||
             [[ "$arg" == ./* && "$command" =~ (^|[[:space:]/=\"\'])"$tilde"($|[[:space:]\"\']) ]]; }; then
          refuse "$denied"
        fi
        grep -qF -- "$literal" <<<"$files" && refuse "$denied"
      fi
    done < <(jq -r '.permissions.deny // [] | .[]' "$settings")
  fi
fi

[[ -f "$settings" ]] || exit 0

# Matching hooks of this event.
case "$tool" in
  apply_patch) aliases="apply_patch Edit Write MultiEdit NotebookEdit" ;;
  spawn_agent) aliases="spawn_agent Agent Task" ;;
  *) aliases="$tool" ;;
esac
source="$(jq -r '.source // "startup"' <<<"$payload")"
mapfile -t hooks < <(jq -c --arg e "$event" '.hooks[$e] // [] | .[] | {m: (.matcher // ""), h: (.hooks // [])} |
  .m as $m | .h[] | select((.type // "command") == "command" and (.command // "") != "") | {m: $m, c: .command, t: (.timeout // 590)}' "$settings")
(( ${#hooks[@]} )) || exit 0

if [[ "$tool" == apply_patch ]]; then
  files_json="$(patched_files | jq -R . | jq -sc .)"
  payload="$(jq -c --argjson f "$files_json" '. + {tool_name: "Edit", codex_tool_name: "apply_patch",
    tool_input: (.tool_input + {file_path: ($f[0] // ""), file_paths: $f})}' <<<"$payload")"
fi

outputs=() errors=()
for entry in "${hooks[@]}"; do
  matcher="$(jq -r .m <<<"$entry")" cmd="$(jq -r .c <<<"$entry")" timeout="$(jq -r .t <<<"$entry")"
  if [[ -n "$matcher" && "$matcher" != "*" ]]; then
    hit=0
    IFS='|' read -ra names <<<"$matcher"
    for name in "${names[@]}"; do
      case "$event" in
        PreToolUse|PostToolUse|PermissionRequest) [[ " $aliases " == *" $name "* ]] && hit=1 ;;
        SessionStart) [[ "$source" == "$name" ]] && hit=1 ;;
        *) hit=1 ;;
      esac
    done
    (( hit )) || continue
  fi
  errfile="$(mktemp)"
  out="$(CLAUDE_PROJECT_DIR="$root" CLAUDE_CODE_SESSION_ID="${chat:-${CLAUDE_CODE_SESSION_ID:-}}" \
         timeout "${timeout%.*}" /bin/bash -c "$cmd" <<<"$payload" 2>"$errfile")"
  code=$?
  err="$(cat "$errfile")"; rm -f "$errfile"
  if (( code == 2 )); then
    printf '%s\n' "${err:-$out}" >&2
    exit 2
  fi
  if (( code == 0 )) && [[ "$out" == "{"* ]] &&
     jq -e '.decision == "block" or .continue == false or .hookSpecificOutput.permissionDecision == "deny"' >/dev/null 2>&1 <<<"$out"; then
    printf '%s\n' "$out"
    [[ -n "$err" ]] && printf '%s\n' "$err" >&2
    exit 0
  fi
  (( code == 0 )) && [[ -n "$out" ]] && outputs+=("$out")
  (( code != 0 && code != 2 )) && errors+=("codex-hook-adapter: hook exited $code: ${cmd:0:80}")
  [[ -n "$err" ]] && errors+=("${err: -500}")
done

text="$(printf '%s\n' "${outputs[@]}")"
if [[ "$event" == Stop && "$text" != "{"* ]]; then text=""; fi
[[ -n "${text//[[:space:]]/}" ]] && printf '%s\n' "$text"
(( ${#errors[@]} )) && printf '%s\n' "${errors[@]}" >&2
exit 0
