#!/usr/bin/env bash
# SocialHub usage guard (owner rule, 7 Dec 2026): when the weekly Claude usage left is at or below
# USAGE_GUARD_MIN_LEFT_PERCENT (infra/dev-host/usage-guard.env), no new SocialHub chat starts or
# reopens until the weekly reset; starts are queued in .local/usage-guard/queued-starts.jsonl.
# A message from Marco containing "[override usage guard]" passes. The batched TestFlight timer
# and the nightly E2B run use no Claude usage and keep running.
#
#   scripts/usage-guard.sh status     usage left, threshold, reset, blocked or not
#   scripts/usage-guard.sh blocked    exit 0 when starts are blocked now (used by claude-remote.sh)
#   scripts/usage-guard.sh queued     list queued starts
# Usage comes from the dev host's shared reading (~/.cache/openmates/usage-guard/usage-reading.json).
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
main_root="$(cd "$(git -C "$root" rev-parse --git-common-dir)/.." && pwd)"
source "$root/infra/dev-host/usage-guard.env"
[[ -f "$HOME/.config/socialhub/usage-guard.env" ]] && source "$HOME/.config/socialhub/usage-guard.env"
reading="${SOCIALHUB_USAGE_READING:-$HOME/.cache/openmates/usage-guard/usage-reading.json}"
dir="$main_root/.local/usage-guard"; mkdir -p "$dir"
used="$(jq -r '.used // empty' "$reading" 2>/dev/null || true)"
reset="$(jq -r '.resets_at // empty' "$reading" 2>/dev/null || true)"
reset_epoch="$( [[ -n "$reset" ]] && date -d "$reset" +%s || echo 0)"
left="$( [[ -n "$used" ]] && awk -v u="$used" 'BEGIN { printf "%.1f", 100 - u }' || echo "")"
is_blocked() {
  [[ -n "$left" ]] || return 1   # unreadable: don't block (the OpenMates guard alerts on blind spells)
  (( $(date +%s) < reset_epoch )) || return 1
  awk -v l="$left" -v t="$USAGE_GUARD_MIN_LEFT_PERCENT" 'BEGIN { exit !(l <= t) }'
}
case "${1:-status}" in
  blocked) is_blocked ;;
  status)
    printf 'Claude weekly usage left: %s%% (threshold %s%%), reset %s; new starts/reopens: %s; Codex fallback: %s\n' \
      "${left:-unknown}" "$USAGE_GUARD_MIN_LEFT_PERCENT" "${reset:-unknown}" \
      "$(is_blocked && echo BLOCKED || echo allowed)" "$USAGE_GUARD_CODEX_FALLBACK" ;;
  queued) cat "$dir/queued-starts.jsonl" 2>/dev/null || true ;;
  *) sed -n '2,13p' "$0"; exit 2 ;;
esac
