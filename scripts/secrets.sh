#!/usr/bin/env bash
# Manage individual fields in the staging Vault KV entry.
set +x
set -euo pipefail

die() { printf 'secrets: %s\n' "$*" >&2; exit 1; }

usage() {
  printf '%s\n' 'Usage: scripts/secrets.sh set staging|production FIELD | list staging | check staging [FIELD ...]' >&2
  printf '%s\n' 'Production is write-only from this host: set works, list and check do not.' >&2
  exit 2
}

environment="${2:-}"
[[ $environment == staging || $environment == production ]] || usage
operation="$1"
shift 2
[[ $environment == staging || $operation == set ]] || usage
case "$operation" in
  set) [[ $# == 1 ]] || usage ;;
  list) [[ $# == 0 ]] || usage ;;
  check) (( $# > 0 )) || set -- arachnid_user arachnid_token ;;
  *) usage ;;
esac
for field in "$@"; do
  [[ "$field" =~ ^[a-z][a-z0-9_]*$ ]] || die 'Invalid field name.'
done

config="$HOME/.config/socialhub-$environment"
token_file="${SOCIALHUB_VAULT_TOKEN_FILE:-$config/vault-token}"
if [[ "$operation" == set ]]; then
  token_file="${SOCIALHUB_VAULT_WRITE_TOKEN_FILE:-$config/vault-write-token}"
  [[ $environment == staging ]] || token_file="$config/vault-write-token"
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

path="socialhub/$environment"
case "$operation" in
  set)
    field="$1"
    vault_command token renew -format=json </dev/null >/dev/null ||
      die "Could not renew the $environment write token. See docs/handovers/2026-12-14-payments-setup.md."
    # A new production entry has no version yet: it is created with check-and-set 0.
    version="$(vault_command kv metadata get -mount=kv -format=json "$path" </dev/null |
      jq -er '.data.current_version | select(type == "number" and . > 0)' 2>/dev/null)" ||
      { [[ $environment == production ]] && version=0; } ||
      die 'Could not read the current staging secret version.'
    unset socialhub_secret_input
    IFS= read -rs -p "Enter $field (hidden): " socialhub_secret_input </dev/tty ||
      die 'An interactive terminal is required.'
    printf '\n' >&2
    [[ -n "$socialhub_secret_input" ]] || die 'Empty input. Vault was not changed.'
    write=(kv patch -method=patch -mount=kv -cas="$version" "$path" "$field=-")
    [[ $version != 0 ]] || write=(kv put -mount=kv -cas=0 "$path" "$field=-")
    if ! printf '%s' "$socialhub_secret_input" | vault_command "${write[@]}" >/dev/null; then
      die 'Vault did not confirm the patch. Check the field and retry if needed.'
    fi
    unset socialhub_secret_input
    printf 'Stored %s in Vault %s.\n' "$field" "$environment"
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
