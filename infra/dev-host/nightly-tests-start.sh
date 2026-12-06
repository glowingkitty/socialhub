#!/usr/bin/env bash
# Starts the nightly SocialHub test run (socialhub-nightly-tests.service) from a dedicated, clean
# worktree that always matches origin/main, so the runner never uses another chat's uncommitted
# edits in the main checkout. The suites themselves run only in E2B (scripts/nightly-tests.sh).
set -euo pipefail
main="${SOCIALHUB_MAIN_CHECKOUT:-$HOME/projects/socialhub}"
src="$main/.local/nightly/src"
git -C "$main" fetch --quiet origin main
if [[ ! -e "$src/.git" ]]; then
  git -C "$main" worktree prune
  git -C "$main" worktree add --quiet --detach "$src" origin/main
fi
git -C "$src" checkout --quiet --force --detach origin/main
git -C "$src" clean -fdq
export SOCIALHUB_MAIN_CHECKOUT="$main"
exec "$src/scripts/nightly-tests.sh" "$@"
