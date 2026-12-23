vault_read() { # $1 = staging | production | backup-identity ; prints the KV data object as JSON
  local path="socialhub/$1"
  if [[ -n "${SOCIALHUB_VAULT_FIXTURE:-}" ]]; then jq -e '.' "$SOCIALHUB_VAULT_FIXTURE"; return; fi
  # production reads use the periodic production read token, renewed before every use
  # (scripts/staging-vault.sh). It does not cover backup-identity, which decrypts backups: that read
  # needs SOCIALHUB_VAULT_TOKEN_FILE pointing at a token Marco issues for it.
  local default="$HOME/.config/socialhub-staging/vault-token"
  if [[ "$1" == production && -z "${SOCIALHUB_VAULT_TOKEN_FILE:-}" ]]; then
    default="${SOCIALHUB_PRODUCTION_VAULT_TOKEN_FILE:-$HOME/.config/socialhub-production/vault-token}"
    SOCIALHUB_PRODUCTION_VAULT_TOKEN_FILE="$default" \
      "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/staging-vault.sh" renew production >&2 || return 1
  fi
  local token_file="${SOCIALHUB_VAULT_TOKEN_FILE:-$default}"
  local container="${SOCIALHUB_VAULT_CONTAINER:-vault}"
  [[ -s "$token_file" ]] || { echo "Vault token file missing: $token_file (set SOCIALHUB_VAULT_TOKEN_FILE)" >&2; return 2; }
  docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "$container" sh -c '
      VAULT_TOKEN=$(cat); export VAULT_TOKEN
      exec vault kv get -mount=kv -format=json '"$path"'
    ' < "$token_file" 2>/dev/null | jq -e '.data.data' \
    || { echo "Could not read Vault kv/$path (token, policy or missing secret)" >&2; return 1; }
}
