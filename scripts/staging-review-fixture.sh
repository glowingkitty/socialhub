#!/usr/bin/env bash
# Seed or reset the two TestFlight fixture accounts and start their enrolled review device.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="${SOCIALHUB_STAGING_ENV:-$HOME/.config/socialhub-staging/staging.env}"
export SOCIALHUB_VAULT_TOKEN_FILE="${SOCIALHUB_VAULT_TOKEN_FILE:-$HOME/.config/socialhub-staging/vault-token}"
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/socialhub-staging-review-fixture-$UID.lock"
flock -n 9 || { echo "A staging review fixture operation is already running." >&2; exit 1; }

case "${1:-}" in
  vault-provision)
    set +x
    writer="${SOCIALHUB_VAULT_WRITE_TOKEN_FILE:?set a Vault patch token file}"
    [[ -s "$writer" ]] || { echo "Vault patch token file is missing." >&2; exit 1; }
    vault="${SOCIALHUB_VAULT_CONTAINER:-vault}"
    version="$(docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "$vault" sh -c '
      VAULT_TOKEN=$(cat)
      export VAULT_TOKEN
      exec vault kv get -mount=kv -format=json socialhub/staging
    ' < "$SOCIALHUB_VAULT_TOKEN_FILE" 2>/dev/null | jq -er '
      .data | select(.data | (has("app_review_code") or has("app_review_password")
        or has("app_review_contact_password")) | not) | .metadata.version
    ')" || { echo "Staging Vault item unavailable or review keys already exist." >&2; exit 1; }
    {
      cat "$writer"
      printf '\n'
      node -e '
        const { randomBytes, randomInt } = require("node:crypto");
        process.stdout.write(JSON.stringify({
          app_review_code: String(randomInt(1000000)).padStart(6, "0"),
          app_review_password: randomBytes(24).toString("base64url"),
          app_review_contact_password: randomBytes(24).toString("base64url")
        }));
      '
    } | docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "$vault" sh -c '
      IFS= read -r VAULT_TOKEN
      export VAULT_TOKEN
      exec vault kv patch -method=patch -mount=kv -cas="$1" socialhub/staging -
    ' sh "$version" >/dev/null 2>&1 || { echo "Vault declined the patch to KV socialhub/staging." >&2; exit 1; }
    echo "Created the three App Review keys in Vault KV socialhub/staging."
    exit ;;
  seed) "$root/scripts/staging.sh" "$config" review-seed ;;
  reset)
    "$root/scripts/staging.sh" "$config" review-stop
    "$root/scripts/staging.sh" "$config" review-reset
    ;;
  *) echo "usage: $0 seed|reset|vault-provision" >&2; exit 2 ;;
esac
"$root/scripts/staging.sh" "$config" review-device
