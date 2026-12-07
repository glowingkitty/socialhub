#!/usr/bin/env bash
# Seed or reset the two TestFlight fixture accounts and start their enrolled review device.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="${SOCIALHUB_STAGING_ENV:-$HOME/.config/socialhub-staging/staging.env}"
export SOCIALHUB_VAULT_TOKEN_FILE="${SOCIALHUB_VAULT_TOKEN_FILE:-$HOME/.config/socialhub-staging/vault-token}"
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/socialhub-staging-review-fixture-$UID.lock"
flock -n 9 || { echo "A staging review fixture operation is already running." >&2; exit 1; }

case "${1:-}" in
  verify) exec "$root/scripts/staging.sh" "$config" review-verify ;;
  seed) "$root/scripts/staging.sh" "$config" review-seed ;;
  reset)
    "$root/scripts/staging.sh" "$config" review-stop
    "$root/scripts/staging.sh" "$config" review-reset
    ;;
  *) echo "usage: $0 seed|reset|verify" >&2; exit 2 ;;
esac
"$root/scripts/staging.sh" "$config" review-device
