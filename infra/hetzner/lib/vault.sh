# Read Vault KV for SocialHub (source it). The Vault container runs on the dev host; the VM never
# talks to Vault. Test hook: SOCIALHUB_VAULT_FIXTURE=<json file with the KV "data" object>.
vault_read() { # $1 = staging | production | backup-identity ; prints the KV data object as JSON
  local path="socialhub/$1"
  if [[ -n "${SOCIALHUB_VAULT_FIXTURE:-}" ]]; then jq -e '.' "$SOCIALHUB_VAULT_FIXTURE"; return; fi
  local token_file="${SOCIALHUB_VAULT_TOKEN_FILE:-$HOME/.config/socialhub-staging/vault-token}"
  local container="${SOCIALHUB_VAULT_CONTAINER:-vault}"
  [[ -s "$token_file" ]] || { echo "Vault token file missing: $token_file (set SOCIALHUB_VAULT_TOKEN_FILE)" >&2; return 2; }
  docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "$container" sh -c '
      VAULT_TOKEN=$(cat); export VAULT_TOKEN
      exec vault kv get -mount=kv -format=json '"$path"'
    ' < "$token_file" 2>/dev/null | jq -e '.data.data' \
    || { echo "Could not read Vault kv/$path (token, policy or missing secret)" >&2; return 1; }
}
