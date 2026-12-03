#!/usr/bin/env bash
# Run the real onboarding browser check in E2B and notify the private channel on failure.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
state="${XDG_STATE_HOME:-$HOME/.local/state}/socialhub/onboarding-daily"
mkdir -p "$state"
exec 9>"$state/lock"
flock -n 9 || exit 0
run="$(mktemp -d "$state/run.XXXXXXXX")"
trap 'rm -rf -- "$run"' EXIT

if git fetch --quiet origin main && scripts/e2b.sh --revision origin/main --proof-dir "$run/proof"     web-core onboarding-daily.spec.ts --project=phone > "$run/run.log" 2>&1; then
  tail -n 8 "$run/run.log"
  exit 0
fi
if [[ -f "$run/run.log" ]]; then tail -n 8 "$run/run.log"; fi
proof_args=()
if [[ -d "$run/proof" ]]; then
  while IFS= read -r -d '' artifact; do
    proof_args+=(--attach "$artifact")
  done < <(find "$run/proof" -type f -name 'test-failed-*.png' -print0)
fi
if [[ ${#proof_args[@]} -eq 0 ]]; then
  proof_args=(--no-proof "The automated check stopped before a browser failure screenshot was recorded.")
fi
env -u OPENMATES_CHAT_ID -u CLAUDE_CODE_SESSION_ID scripts/discord-notify.sh done   --title "Daily onboarding check" --summary "The daily SocialHub onboarding check failed." "${proof_args[@]}"
exit 1
