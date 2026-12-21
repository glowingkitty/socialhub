#!/usr/bin/env bash
set -euo pipefail
main="${SOCIALHUB_MAIN_CHECKOUT:-$HOME/projects/socialhub}"
state="${SOCIALHUB_CI_STATE:-$main/.local/ci}"
src="$state/src"
mkdir -p -m 700 "$state"
exec 9>"$state/full.lock"
flock -n 9 || exit 0
git -C "$main" fetch --quiet origin main dev
if [[ ! -e "$src/.git" ]]; then
  git -C "$main" worktree add --quiet --detach "$src" origin/dev
fi
git -C "$src" checkout --quiet --detach origin/dev
cd "$src"
export SOCIALHUB_MAIN_CHECKOUT="$main" SOCIALHUB_CI_STATE="$state"
exec node scripts/ci/full.mjs "$@"
