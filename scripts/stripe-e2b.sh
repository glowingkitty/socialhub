#!/usr/bin/env bash
# The Stripe TEST-mode run on E2B: web + server against Stripe's sandbox (buy, decline, leave,
# yearly, switch, renew, failed renewal, cancel, refund, webhook replay). No real charges: only a
# test-mode key is accepted. The key comes from the dev Vault (scripts/stripe-sandbox-key.sh) into
# this process's environment and reaches the sandbox by name (OPENMATES_HEAVY_REMOTE_ENV), never
# in argv, the uploaded archive or the output.
#   scripts/stripe-e2b.sh [--revision REV] [--proof-dir DIR] [playwright args]
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
read_token="${SOCIALHUB_VAULT_TOKEN_FILE:-$HOME/.config/socialhub-staging/vault-token}"
revision=()
while [[ ${1:-} == --revision || ${1:-} == --proof-dir ]]; do revision+=("$1" "$2"); shift 2; done
STRIPE_TEST_SECRET_KEY=$(docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "${SOCIALHUB_VAULT_CONTAINER:-vault}" sh -c \
  'VAULT_TOKEN=$(cat); export VAULT_TOKEN; exec vault kv get -mount=kv -field=stripe_secret_key socialhub/staging' \
  < "$read_token" 2>/dev/null || true)
STRIPE_TEST_SECRET_KEY="${STRIPE_TEST_SECRET_KEY//[[:space:]]/}" # a pasted key may carry a space or newline
[[ $STRIPE_TEST_SECRET_KEY == sk_test_* || $STRIPE_TEST_SECRET_KEY == rk_test_* ]] \
  || { echo "no test-mode Stripe key in Vault (scripts/stripe-sandbox-key.sh)" >&2; exit 2; }
export STRIPE_TEST_SECRET_KEY
export OPENMATES_HEAVY_REMOTE_ENV="${OPENMATES_HEAVY_REMOTE_ENV:+$OPENMATES_HEAVY_REMOTE_ENV,}STRIPE_TEST_SECRET_KEY"
"$root/scripts/e2b.sh" "${revision[@]}" web-core tests/real/billing.spec.ts "$@" 2>&1 \
  | sed -E 's/(sk|rk|pk)_(test|live)_[A-Za-z0-9]+/<redacted>/g; s/whsec_[A-Za-z0-9]+/<redacted>/g'
exit "${PIPESTATUS[0]}"
