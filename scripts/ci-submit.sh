#!/usr/bin/env bash
# Check the worktree's exact committed HEAD and fast-forward dev after both Tier 1 lanes pass.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
exec node scripts/ci/submit.mjs "$@"
