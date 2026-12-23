#!/usr/bin/env bash
# Privacy release gate (PA-21, PA-22), called by scripts/production-deploy.sh before the build:
#   scripts/privacy/release-gate.sh FULL_SHA
# 1. the required GitHub check "privacy-guard" passed on exactly this revision (GitHub Actions app);
# 2. the privacy dump test passes in E2B on this revision.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
rev="${1:?usage: release-gate.sh FULL_SHA}"
[[ "$rev" =~ ^[0-9a-f]{40}$ ]] || { echo 'release-gate: full sha required' >&2; exit 2; }
gh api "repos/glowingkitty/socialhub/commits/$rev/check-runs?check_name=privacy-guard" | jq -e '
  [.check_runs[] | select(.app.id == 15368 and .conclusion == "success")] | length > 0' >/dev/null \
  || { echo "release-gate: privacy-guard has not passed on $rev" >&2; exit 1; }
log="$(mktemp)"
"$root/scripts/e2b.sh" --revision "$rev" rust-test -p socialhub-server --test privacy_dump 2>&1 | tee "$log"
grep -q "^E2B rust-test passed $rev" "$log" || { echo "release-gate: privacy dump test did not pass on $rev" >&2; exit 1; }
echo "PRIVACY GATE passed $rev"
