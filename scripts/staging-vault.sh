#!/usr/bin/env bash
# Keep the SocialHub staging deploy token alive (like OpenMates' long-lived service token, but
# periodic and renewed automatically, so it never needs manual work).
#
#   scripts/staging-vault.sh renew    # renew-self; prints the remaining time, fails if invalid
#   scripts/staging-vault.sh status   # lookup-self only
#
# The token file is $SOCIALHUB_VAULT_TOKEN_FILE (default ~/.config/socialhub-staging/vault-token).
# scripts/staging.sh renews before every use, and the user timer
# infra/staging/systemd/socialhub-staging-vault-renew.timer renews once a day. The token never
# leaves stdin of the Vault container and is never printed.
set -euo pipefail
token_file="${SOCIALHUB_VAULT_TOKEN_FILE:-$HOME/.config/socialhub-staging/vault-token}"
vault_container="${SOCIALHUB_VAULT_CONTAINER:-vault}"
[[ -s "$token_file" ]] || { echo "Vault token file is missing: $token_file" >&2; exit 2; }
case "${1:-renew}" in
  renew) path=auth/token/renew-self; method=write ;;
  status) path=auth/token/lookup-self; method=read ;;
  *) echo "usage: scripts/staging-vault.sh renew|status" >&2; exit 2 ;;
esac
result="$(docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "$vault_container" sh -c '
    VAULT_TOKEN=$(cat)
    export VAULT_TOKEN
    exec vault '"$method"' -format=json '"$path"'
  ' < "$token_file" 2>/dev/null)" || {
  echo "The SocialHub staging Vault token is invalid or expired; reissue it (docs/specs/staging-deploy.md \"Vault token\")." >&2
  exit 1
}
ttl="$(jq -r '.auth.lease_duration // .data.ttl // 0' <<< "$result")"
period="$(jq -r '.data.period // empty' <<< "$result")"
echo "SocialHub staging Vault token: valid for $((ttl / 3600)) h${period:+ (periodic)}."
(( ttl > 0 ))
