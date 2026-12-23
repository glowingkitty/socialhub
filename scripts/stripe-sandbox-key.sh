#!/usr/bin/env bash
# Store the SocialHub Stripe SANDBOX (test-mode) key in the dev Vault (kv socialhub/staging,
# stripe_secret_key) for staging and the E2B test-mode run. Hidden input; the key goes to Vault on
# stdin only (never argv, history or logs) and is never printed. Live keys are refused: they exist
# only on socialhub-1 (app-secret).
#   scripts/stripe-sandbox-key.sh          # asks for the key
#   scripts/stripe-sandbox-key.sh --check  # only says whether a usable test key is stored
set -euo pipefail
token_file="${SOCIALHUB_VAULT_WRITE_TOKEN_FILE:-$HOME/.config/socialhub-staging/vault-write-token}"
read_token="${SOCIALHUB_VAULT_TOKEN_FILE:-$HOME/.config/socialhub-staging/vault-token}"
container="${SOCIALHUB_VAULT_CONTAINER:-vault}"
stored() { # prints the stored key on stdout (for pipes only)
  docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "$container" sh -c \
    'VAULT_TOKEN=$(cat); export VAULT_TOKEN; exec vault kv get -mount=kv -field=stripe_secret_key socialhub/staging' \
    < "$read_token" 2>/dev/null | tr -d '[:space:]'
}
status() { # status < key: Stripe's answer to a harmless read
  local key; key=$(cat)
  curl -s -o /dev/null -w '%{http_code}' -K - <<<"header = \"Authorization: Bearer $key\"
url = \"https://api.stripe.com/v1/prices?limit=1\"" || true
}
if [[ ${1:-} == --check ]]; then
  key=$(stored || true)
  [[ $key == sk_test_* || $key == rk_test_* ]] || { unset key; echo "no test-mode Stripe key in Vault"; exit 1; }
  code=$(status <<<"$key"); unset key
  [[ $code == 200 ]] && echo "test-mode Stripe key in Vault: accepted by Stripe" || { echo "stored key: Stripe answered $code"; exit 1; }
  exit 0
fi
[[ -s $token_file ]] || { echo "Vault write token missing: $token_file" >&2; exit 2; }
read -rsp "SocialHub Stripe SANDBOX secret key (sk_test_... or rk_test_..., hidden): " key </dev/tty; echo >/dev/tty
key="${key//[[:space:]]/}"
case "$key" in
  sk_test_*|rk_test_*) ;;
  *live*) unset key; echo "live key refused: live keys go only to socialhub-1 with app-secret" >&2; exit 1 ;;
  *) unset key; echo "not a Stripe test-mode key" >&2; exit 1 ;;
esac
code=$(status <<<"$key")
[[ $code == 200 ]] || { unset key; echo "Stripe answered $code for this key; nothing stored" >&2; exit 1; }
# Token, then the key, both on stdin of the Vault CLI (`-` reads the value from stdin).
{ cat "$token_file"; echo; printf '%s' "$key"; } | docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "$container" sh -c \
  'read -r VAULT_TOKEN; export VAULT_TOKEN; exec vault kv patch -mount=kv socialhub/staging stripe_secret_key=- >/dev/null'
unset key
echo "stored as stripe_secret_key in socialhub/staging (not shown)"
