#!/usr/bin/env bash
# PreToolUse(Bash) guard for the privacy check (docs/specs/privacy-architecture.md PA-19): a commit
# may not skip the repository's pre-commit hook, which runs scripts/privacy/guard.mjs --staged.
# Codex chats run this through scripts/codex-hook-adapter.sh. CI runs the full check regardless.
set -euo pipefail
command="$(jq -r '.tool_input.command // empty')"
[[ -z "$command" ]] && exit 0
block() {
  printf 'BLOCKED: %s\nThe privacy check may not be skipped. Fix what it reports, or add a reviewed entry to privacy/allowlist.json for Marco to approve (scripts/privacy/README.md).\n' "$1" >&2
  exit 2
}
# Only look at real git invocations, not text that mentions them.
while IFS= read -r part; do
  [[ "$part" =~ ^[[:space:]]*(([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*|env|rtk|command|exec|time|nohup)[[:space:]]+)*git[[:space:]] ]] || continue
  [[ "$part" =~ core\.hooks[Pp]ath ]] && block "changing core.hooksPath turns the commit hook off."
  [[ "$part" =~ (^|[[:space:]])(commit|merge|cherry-pick|revert|am|rebase)([[:space:]]|$) ]] || continue
  [[ "$part" =~ (^|[[:space:]])--no-verify([[:space:]]|$) ]] && block "--no-verify skips the privacy check."
  if [[ "$part" =~ (^|[[:space:]])commit([[:space:]]|$) ]]; then
    for word in $part; do [[ "$word" =~ ^-[A-Za-z]*n[A-Za-z]*$ ]] && block "-n skips the privacy check."; done
  fi
done < <(sed -E "s/\"([^\"\\\\]|\\\\.)*\"//g; s/'[^']*'//g; s/(&&|\\|\\||;|\\|)/\\n/g" <<<"$command")
exit 0
