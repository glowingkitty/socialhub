#!/usr/bin/env bash
# Build and test a commit in the shared GitHub Apple CI BEFORE it is merged to main.
#
#   scripts/apple-ci-precheck.sh [--lane build|unit|ui] [REV]      (default: HEAD, lane unit)
#
# The queue's normal request tests only the newest main. This pushes REV to the project's
# allowed scratch branch `dev` (never main) so GitHub has the commit, then asks the queue for
# exactly that commit (`apple_ci_queue.py request socialhub --commit`). The chat is woken with
# the result. `dev` is a throwaway ref: if REV does not fast-forward it, the old ref is deleted
# first (no force push). Only commits of this repo; nothing else is touched.
set -euo pipefail
lane=unit
if [ "${1:-}" = "--lane" ]; then lane="$2"; shift 2; fi
rev=$(git rev-parse "${1:-HEAD}^{commit}")
git fetch -q origin
if git ls-remote --exit-code --heads origin dev >/dev/null 2>&1; then
  git fetch -q origin dev
  if ! git merge-base --is-ancestor origin/dev "$rev"; then git push -q origin :refs/heads/dev; fi
fi
git push -q origin "$rev:refs/heads/dev"
exec python3 "$HOME/projects/openmates-dev-mcp/apple_ci_queue.py" request socialhub --lane "$lane" --commit "$rev"
