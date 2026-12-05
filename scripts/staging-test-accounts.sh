#!/usr/bin/env bash
# Erase test accounts on staging (docs/specs/test-accounts.md, owner rule 5 Dec 2026).
#
#   scripts/staging-test-accounts.sh erase EMAIL_OR_ID…   # full erasure of these test accounts
#   scripts/staging-test-accounts.sh sweep [--dry-run] [--older-than-hours N]   # default 24
#
# Runs and scripts that create staging accounts call `erase` in their teardown (a trap on EXIT,
# so failures clean up too); the worker sweeps anything left over after a day. Only test
# addresses and flagged test accounts are accepted; the permanent ones
# (crates/socialhub-server/permanent-test-accounts.txt) are refused.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
config="${SOCIALHUB_STAGING_ENV:-$HOME/.config/socialhub-staging/staging.env}"
export SOCIALHUB_VAULT_TOKEN_FILE="${SOCIALHUB_VAULT_TOKEN_FILE:-$HOME/.config/socialhub-staging/vault-token}"
[[ -r "$config" ]] || { echo "staging config not readable (set SOCIALHUB_STAGING_ENV)" >&2; exit 2; }
case "${1:-}" in
  erase)
    shift
    status=0
    for account in "$@"; do
      "$root/scripts/staging.sh" "$config" erase-test-account "$account" || status=1
    done
    exit "$status" ;;
  sweep) shift; exec "$root/scripts/staging.sh" "$config" sweep-test-accounts "$@" ;;
  *) echo "usage: $0 erase EMAIL_OR_ID… | sweep [--dry-run] [--older-than-hours N]" >&2; exit 2 ;;
esac
