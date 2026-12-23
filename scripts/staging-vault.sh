#!/usr/bin/env bash
# Keep a SocialHub Vault token alive (like OpenMates' periodic service token: no fixed expiry,
# renewed automatically, so it never needs manual work).
#
#   scripts/staging-vault.sh renew  [staging|production]   # renew-self; prints the remaining time
#   scripts/staging-vault.sh status [staging|production]   # lookup-self only
#
# staging:    $SOCIALHUB_VAULT_TOKEN_FILE (default ~/.config/socialhub-staging/vault-token), the
#             staging deploy token. scripts/staging.sh renews before every use.
# production: ~/.config/socialhub-production/vault-token, the periodic (168 h) read token for
#             kv/data/socialhub/production only (policy socialhub-production-read: that path read,
#             renew-self, lookup-self; no default policy). It stays on the dev host, is never copied
#             to the VM and never covers socialhub/backup-identity. infra/hetzner/lib/vault.sh
#             renews it before every read. Only until the switch to the production server's own
#             Vault (infra/hetzner/vault-switch.sh); then it is revoked.
#             docs/runbooks/hetzner-migration.md "Production Vault".
# A daily user timer renews the staging token (infra/staging/systemd). A renewal that fails, or
# leaves less than $SOCIALHUB_VAULT_MIN_HOURS (default 72 h), exits non-zero. The token never leaves
# stdin of the Vault container and is never printed.
set -euo pipefail
action="${1:-renew}" env_name="${2:-staging}"
case "$env_name" in
  staging) token_file="${SOCIALHUB_VAULT_TOKEN_FILE:-$HOME/.config/socialhub-staging/vault-token}"
           reissue='docs/specs/staging-deploy.md "Vault token"' ;;
  production) token_file="${SOCIALHUB_PRODUCTION_VAULT_TOKEN_FILE:-$HOME/.config/socialhub-production/vault-token}"
              reissue='docs/runbooks/hetzner-migration.md "Production Vault"' ;;
  *) echo "usage: scripts/staging-vault.sh renew|status [staging|production]" >&2; exit 2 ;;
esac
vault_container="${SOCIALHUB_VAULT_CONTAINER:-vault}"
min_hours="${SOCIALHUB_VAULT_MIN_HOURS:-72}"
[[ -s "$token_file" ]] || { echo "Vault token file is missing: $token_file" >&2; exit 2; }
case "$action" in
  renew) command='token renew' ;;
  status) command='token lookup' ;;
  *) echo "usage: scripts/staging-vault.sh renew|status [staging|production]" >&2; exit 2 ;;
esac
result="$(docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "$vault_container" sh -c '
    VAULT_TOKEN=$(cat)
    export VAULT_TOKEN
    exec vault '"$command"' -format=json
  ' < "$token_file" 2>/dev/null)" || {
  echo "The SocialHub $env_name Vault token is invalid or expired; reissue it ($reissue)." >&2
  exit 1
}
ttl="$(jq -r '.auth.lease_duration // .data.ttl // 0' <<< "$result")"
period="$(jq -r '.data.period // empty' <<< "$result")"
echo "SocialHub $env_name Vault token: valid for $((ttl / 3600)) h${period:+ (periodic)}."
(( ttl > 0 ))
if [[ "$action" == renew ]] && (( ttl < min_hours * 3600 )); then
  echo "The SocialHub $env_name Vault token renewed to less than $min_hours h; reissue it ($reissue)." >&2
  exit 1
fi
