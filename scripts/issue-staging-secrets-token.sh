#!/usr/bin/env bash
# Vault administrator bootstrap for the SocialHub staging writer on the dev server.
set +x
set -euo pipefail
umask 077
ulimit -c 0

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="$HOME/.config/socialhub-staging"
token_file="$config/vault-write-token"
vault_container="${SOCIALHUB_VAULT_CONTAINER:-vault}"

die() { printf 'issue-staging-secrets-token: %s\n' "$*" >&2; exit 1; }

mkdir -p -m 700 "$config"
[[ ! -e "$token_file" ]] || die 'A write token file already exists. Revoke or confirm expiration before removing it.'
vault_image="$(docker inspect --format '{{.Image}}' "$vault_container")"
unset VAULT_TOKEN

vault_admin() {
  docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 -e VAULT_TOKEN "$vault_container" vault "$@"
}

attempt="$(vault_admin operator generate-root -init -format=json 2>/dev/null)" ||
  die 'Could not start temporary-root generation. Check Vault status and any active request.'
nonce="$(jq -er '.nonce' <<< "$attempt")"
tmp=''
cleanup() {
  if [[ -n ${VAULT_TOKEN:-} ]]; then
    vault_admin token revoke -self >/dev/null 2>&1 ||
      printf 'Vault did not confirm revocation of the temporary root token.\n' >&2
  elif [[ "$(vault_admin operator generate-root -status -format=json 2>/dev/null | jq -r '.nonce // empty')" == "$nonce" ]]; then
    vault_admin operator generate-root -cancel >/dev/null 2>&1
  fi
  if [[ -n "$tmp" ]]; then
    rm -f -- "$tmp"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
otp="$(jq -er '.otp' <<< "$attempt")"
result="$(
  docker run --rm --network none --log-driver none --user 0:0 \
    --mount type=volume,source=openmates-vault-setup-data,target=/setup,readonly \
    --entrypoint cat "$vault_image" /setup/unseal.key |
    vault_admin operator generate-root -nonce="$nonce" -format=json - 2>/dev/null
)" || die 'Could not submit the saved Vault share.'
encoded="$(jq -er 'select(.complete) | .encoded_token' <<< "$result")" ||
  die 'Vault requires another administrator share.'
VAULT_TOKEN="$(vault_admin operator generate-root -decode=- -otp="$otp" <<< "$encoded" 2>/dev/null)" ||
  die 'Could not decode the temporary root token.'
export VAULT_TOKEN
unset attempt otp result encoded

vault_admin policy write socialhub-staging-write - < "$root/infra/staging/vault-write-policy.hcl" >/dev/null 2>&1 ||
  die 'Could not install the staging write policy.'
tmp="$(mktemp "$config/.vault-write-token.XXXXXXXX")"
vault_admin token create -orphan -no-default-policy -policy=socialhub-staging-write -period=768h \
  -display-name=socialhub-staging-writer -format=json 2>/dev/null |
  jq -er '.auth.client_token | select(type == "string" and length > 0)' > "$tmp" ||
  die 'Could not issue the staging write token.'
vault_admin token revoke -self >/dev/null 2>&1 || die 'Vault did not confirm temporary root token revocation.'
unset VAULT_TOKEN
ln -- "$tmp" "$token_file"
printf 'Issued the scoped SocialHub staging write token.\n'
