#!/usr/bin/env bash
# Manage individual fields in the staging Vault KV entry.
set +x
set -euo pipefail

die() { printf 'secrets: %s\n' "$*" >&2; exit 1; }

usage() {
  printf '%s\n' 'Usage: scripts/secrets.sh set staging FIELD | list staging | check staging [FIELD ...]' >&2
  exit 2
}

[[ ${2:-} == staging ]] || usage
operation="$1"
shift 2
case "$operation" in
  set) [[ $# == 1 ]] || usage ;;
  list) [[ $# == 0 ]] || usage ;;
  check) (( $# > 0 )) || set -- arachnid_user arachnid_token ;;
  *) usage ;;
esac
for field in "$@"; do
  [[ "$field" =~ ^[a-z][a-z0-9_]*$ ]] || die 'Invalid field name.'
done

config="$HOME/.config/socialhub-staging"
token_file="${SOCIALHUB_VAULT_TOKEN_FILE:-$config/vault-token}"
if [[ "$operation" == set ]]; then
  token_file="${SOCIALHUB_VAULT_WRITE_TOKEN_FILE:-$config/vault-write-token}"
fi
vault_container="${SOCIALHUB_VAULT_CONTAINER:-vault}"
[[ -r "$token_file" && -s "$token_file" ]] || die "Vault token file is missing or unreadable: $token_file"
command -v jq >/dev/null || die 'jq is required.'
ulimit -c 0

# The first line is the token. Remaining stdin is available to Vault for a patch value.
vault_command() {
  {
    printf '%s\n' "$(< "$token_file")"
    cat
  } | docker exec -i -e VAULT_ADDR=http://127.0.0.1:8200 "$vault_container" sh -c '
    IFS= read -r VAULT_TOKEN && [ -n "$VAULT_TOKEN" ] || exit 1
    export VAULT_TOKEN
    exec vault "$@"
  ' sh "$@" 2>/dev/null
}

path=socialhub/staging
case "$operation" in
  set)
    field="$1"
    vault_command token renew -format=json </dev/null >/dev/null ||
      die 'Could not renew the staging write token. See the staging Vault runbook.'
    version="$(vault_command kv metadata get -mount=kv -format=json "$path" </dev/null |
      jq -er '.data.current_version | select(type == "number" and . > 0)' 2>/dev/null)" ||
      die 'Could not read the current staging secret version.'
    unset socialhub_secret_input
    IFS= read -rs -p "Enter $field (hidden): " socialhub_secret_input </dev/tty ||
      die 'An interactive terminal is required.'
    printf '\n' >&2
    [[ -n "$socialhub_secret_input" ]] || die 'Empty input. Vault was not changed.'
    if ! printf '%s' "$socialhub_secret_input" |
      vault_command kv patch -method=patch -mount=kv -cas="$version" "$path" "$field=-" >/dev/null; then
      die 'Vault did not confirm the patch. Check the field and retry if needed.'
    fi
    unset socialhub_secret_input
    printf 'Stored %s in Vault staging.\n' "$field"
    ;;
  list|check)
    # Filter inside the pipe. No raw Vault response is printed or stored on disk.
    if [[ "$operation" == list ]]; then
      vault_command kv get -mount=kv -format=json "$path" </dev/null |
        jq -r '.data.data | keys[]' 2>/dev/null || die 'Could not list staging fields.'
    else
      present="$(vault_command kv get -mount=kv -format=json "$path" </dev/null |
        jq -r '.data.data | to_entries[] | select(.value | type == "string" and length > 0) | .key' 2>/dev/null)" ||
        die 'Could not check staging fields.'
      missing=0
      for field in "$@"; do
        if [[ $'\n'$present$'\n' == *$'\n'"$field"$'\n'* ]]; then
          printf '%s: set\n' "$field"
        else
          printf '%s: missing or empty\n' "$field"
          missing=1
        fi
      done
      exit "$missing"
    fi
    ;;
esac
