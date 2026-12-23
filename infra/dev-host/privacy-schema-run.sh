#!/usr/bin/env bash
# Daily privacy schema check (docs/specs/privacy-architecture.md PA-22): production's table and
# column names against origin/main's privacy allowlist, from a private worktree at origin/main so a
# dirty checkout never changes the result. Alerts Marco through notify-marco on a difference.
set -euo pipefail
repo="${SOCIALHUB_REPO:-$HOME/projects/socialhub}"
tree="$HOME/.local/state/socialhub-privacy/main"
git -C "$repo" fetch --quiet origin main
if [[ ! -e "$tree/.git" ]]; then git -C "$repo" worktree add --quiet --detach "$tree" origin/main; fi
git -C "$tree" checkout --quiet --detach origin/main
exec node "$tree/scripts/privacy/prod-schema.mjs" --alert "$@"
