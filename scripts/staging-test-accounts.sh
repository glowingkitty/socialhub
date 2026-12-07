#!/usr/bin/env bash
# Erase test accounts on staging (docs/specs/test-accounts.md, owner rule 5 Dec 2026).
#
#   scripts/staging-test-accounts.sh erase EMAIL_OR_ID…   # full erasure of these test accounts
#   scripts/staging-test-accounts.sh sweep [--dry-run] [--older-than-hours N]   # default 24
#   export SOCIALHUB_TEST_ACCOUNT_SECRET="$(scripts/staging-test-accounts.sh secret)"
#
# `secret` reads the test-account secret (Vault kv socialhub/staging `test_account_secret`) for
# test runs against staging: the server honours `X-SocialHub-Test-Account` only with it. It
# refuses to write to a terminal, so the secret is captured, never shown.
#
# Runs and scripts that create staging accounts call `erase` in their teardown (a trap on EXIT,
# so failures clean up too); the worker sweeps anything left over after a day. Only test
# addresses and flagged test accounts are accepted; the permanent ones
# (crates/socialhub-server/permanent-test-accounts.txt) are refused.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
config="${SOCIALHUB_STAGING_ENV:-$HOME/.config/socialhub-staging/staging.env}"
export SOCIALHUB_VAULT_TOKEN_FILE="${SOCIALHUB_VAULT_TOKEN_FILE:-$HOME/.config/socialhub-staging/vault-token}"
if [[ "${1:-}" == secret ]]; then
  [[ -t 1 ]] && { echo "refusing to print the secret to a terminal; capture it: export SOCIALHUB_TEST_ACCOUNT_SECRET=\"\$($0 secret)\"" >&2; exit 2; }
  token_file="$SOCIALHUB_VAULT_TOKEN_FILE"
  [[ -s "$token_file" ]] || { echo "Vault token file is missing" >&2; exit 2; }
  docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "${SOCIALHUB_VAULT_CONTAINER:-vault}" sh -c '
      VAULT_TOKEN=$(cat)
      export VAULT_TOKEN
      exec vault kv get -mount=kv -format=json socialhub/staging
    ' < "$token_file" 2>/dev/null |
    jq -er '.data.data.test_account_secret | select(type == "string" and length >= 32)' ||
    { echo "No test_account_secret (at least 32 characters) in Vault kv socialhub/staging; see docs/specs/test-accounts.md" >&2; exit 1; }
  exit 0
fi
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
  *) echo "usage: $0 erase EMAIL_OR_ID… | sweep [--dry-run] [--older-than-hours N] | secret" >&2; exit 2 ;;
esac
