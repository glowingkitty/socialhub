set -euo pipefail
# Runs scripts/daily/daily.mjs (start | collect | status) from a clean checkout of origin/main.
# `start` first moves the checkout to the newest main (the nightly start script shares it and its
# lock); the other commands use whatever is there so a running day is never disturbed.
main="${SOCIALHUB_MAIN_CHECKOUT:-$HOME/projects/socialhub}"
src="$main/.local/nightly/src"
mkdir -p "$main/.local/nightly"
if [[ "${1:-}" == start || ! -f "$src/scripts/daily/daily.mjs" ]]; then
  git -C "$main" fetch --quiet origin main
  if [[ ! -e "$src/.git" ]]; then
    git -C "$main" worktree prune
    git -C "$main" worktree add --quiet --detach "$src" origin/main
  fi
  git -C "$src" checkout --quiet --force --detach origin/main
  git -C "$src" clean -fdq
fi
export SOCIALHUB_MAIN_CHECKOUT="$main"
exec node "$src/scripts/daily/daily.mjs" "$@"
