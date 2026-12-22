#!/usr/bin/env bash
# Starts the batched TestFlight scheduler (socialhub-testflight-batch.service, every 10 min) from
# the runner worktree .local/testflight/runner, which always matches origin/dev: the release
# builds exactly that commit. scripts/testflight-batch.sh decides whether anything runs (one release
# per 08/13/18 UTC slot, only with pending requests, a changed dev and passing core flows).
set -euo pipefail
main="${SOCIALHUB_MAIN_CHECKOUT:-$HOME/projects/socialhub}"
dir="$main/.local/testflight"
src="$dir/runner"
mkdir -p "$dir"
# Same lock as `testflight-batch.sh run`, taken before the worktree changes under a running release.
exec 9>"$dir/run.lock"
flock -n 9 || { echo "testflight-batch: a release is in progress"; exit 0; }
export SOCIALHUB_TESTFLIGHT_LOCKED=1
ref="${SOCIALHUB_TESTFLIGHT_REF:-dev}"
git -C "$main" fetch --quiet origin main dev
if [[ ! -e "$src/.git" ]]; then
  git -C "$main" worktree prune
  git -C "$main" worktree add --quiet --detach "$src" "origin/$ref"
fi
git -C "$src" checkout --quiet --force --detach "origin/$ref"
git -C "$src" clean -fdq
exec "$src/scripts/testflight-batch.sh" run "$@"
