#!/usr/bin/env bash
# Check that this checkout can run Codex chats under the repository's rules.
#
# The dev host runs this before it starts a Codex chat here and refuses the start when it
# fails, so a Codex chat never runs with stale instructions or without its guards. Checks:
#   * AGENTS.override.md is fresh (scripts/agents-md.sh check);
#   * .codex/hooks.json sends exactly these events to scripts/codex-hook-adapter.sh;
#   * smoke cases: the adapter refuses a full local suite run and a force push, allows `ls`;
#   * without --no-cli: the host's ~/.codex/config.toml switches hooks on and trusts this
#     checkout (project hooks load only for trusted projects), and the CLI is logged in.
#
#   scripts/codex-setup.sh check [--no-cli]
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
events=(PreToolUse PostToolUse SessionStart UserPromptSubmit Stop SubagentStop)
problems=()

[[ "${1:-}" == check ]] || { echo "usage: $0 check [--no-cli]" >&2; exit 64; }
cli=1; [[ "${2:-}" == --no-cli ]] && cli=0

"$root/scripts/agents-md.sh" check >/dev/null 2>&1 || problems+=("AGENTS.override.md is stale: run scripts/agents-md.sh generate")

hooks="$root/.codex/hooks.json"
if ! jq -e . "$hooks" >/dev/null 2>&1; then
  problems+=(".codex/hooks.json missing or not JSON")
else
  for event in "${events[@]}"; do
    want="\"\$(git rev-parse --show-toplevel)/scripts/codex-hook-adapter.sh\" --event $event"
    got="$(jq -c --arg e "$event" '[.hooks[$e] // [] | .[] | .hooks[]?.command]' "$hooks")"
    [[ "$got" == "$(jq -cn --arg w "$want" '[$w]')" ]] || problems+=(".codex/hooks.json: $event must run only the adapter")
  done
  extra="$(jq -r --argjson known "$(printf '%s\n' "${events[@]}" | jq -R . | jq -sc .)" \
    '.hooks | keys - $known | join(", ")' "$hooks")"
  [[ -z "$extra" ]] || problems+=(".codex/hooks.json: unexpected events $extra")
fi

smoke() { # expected-exit json
  local code
  CODEX_ADAPTER_ROOT="$root" "$root/scripts/codex-hook-adapter.sh" --event PreToolUse <<<"$2" >/dev/null 2>&1
  code=$?
  [[ "$code" == "$1" ]] || problems+=("adapter smoke case gave exit $code, expected $1: $2")
}
smoke 2 '{"tool_name":"Bash","tool_input":{"command":"scripts/test.sh"}}'
smoke 2 '{"tool_name":"Bash","tool_input":{"command":"git push --force origin main"}}'
smoke 2 '{"tool_name":"Bash","tool_input":{"command":"echo {} > .codex/hooks.json"}}'
smoke 0 '{"tool_name":"Bash","tool_input":{"command":"ls"}}'

if (( cli )); then
  config="${CODEX_HOME:-$HOME/.codex}/config.toml"
  if [[ ! -f "$config" ]]; then
    problems+=("$config is missing (the dev host installs it)")
  else
    tr -d ' ' < "$config" | grep -qx 'hooks=true' || problems+=("$config does not switch hooks on")
    grep -qF "[projects.\"$root\"]" "$config" || problems+=("$config does not trust $root (its project hooks would not load)")
  fi
  codex="${CODEX_BIN:-$HOME/.local/bin/codex}"
  if [[ ! -x "$codex" ]]; then
    problems+=("Codex CLI missing at $codex")
  else
    status="$("$codex" login status 2>&1)"
    if [[ "${status,,}" == *"not logged in"* ]]; then
      problems+=("Codex is not logged in: the owner runs $codex login --device-auth")
    fi
  fi
fi

if (( ${#problems[@]} )); then
  printf '%s\n' "${problems[@]}"
  exit 1
fi
echo "codex runtime ok"
