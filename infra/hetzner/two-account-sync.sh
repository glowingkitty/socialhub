#!/usr/bin/env bash
# Two-account sync test against a running host, with the real CLI and two fresh anonymous test
# accounts (marked as test accounts, so the worker sweeps them; docs/specs/test-accounts.md):
# connect, chat and send a message (media needs an email account, so object storage is checked
# separately by `socialhub-server storage-check` and scripts/s3/smoke.sh).
#
#   two-account-sync.sh https://socialhub.glowingkitty.com/api [--cli PATH]
# Last line: "TWO-ACCOUNT SYNC ok" or "... FAILED <step>".
set -euo pipefail
api="${1:?usage: two-account-sync.sh API_URL [--cli PATH]}"; shift
cli="${SOCIALHUB_CLI:-socialhub}"
[[ "${1:-}" == --cli ]] && cli="$2"
command -v "$cli" >/dev/null || [[ -x "$cli" ]] || { echo "CLI not found: $cli" >&2; exit 2; }
dir="$(mktemp -d)"; trap 'rm -rf -- "$dir"' EXIT
export SOCIALHUB_TEST_ACCOUNT=1
pw="smoke-$(openssl rand -hex 12)"
fail() { echo "TWO-ACCOUNT SYNC FAILED $*"; [[ -s "$dir/err" ]] && tail -n 5 "$dir/err" | cut -c1-300; exit 1; }
as() { local who="$1"; shift; SOCIALHUB_SESSION="$dir/$who.journal" "$cli" "$@" 2>>"$dir/err"; }
auth() { local who="$1"; shift; printf '%s\n' "$pw" | as "$who" "$@"; }

printf '%s\n%s\n' "$pw" "$pw" | as a start-anonymous --api-url "$api" > "$dir/a.out" || fail "start-anonymous (a)"
printf '%s\n%s\n' "$pw" "$pw" | as b start-anonymous --api-url "$api" > "$dir/b.out" || fail "start-anonymous (b)"
b_id="$(jq -r .id "$dir/b.out")"
token="$(auth b connection-code --once | tail -n1)"; [[ -n "$token" ]] || fail "connection code"
req="$(auth a scan-connection-code "$token" | jq -r .id)"; [[ -n "$req" && "$req" != null ]] || fail "scan connection code"
auth b accept "$req" >/dev/null 2>&1 || fail "accept"
chat="$(auth a chat-create "$b_id" | jq -r .id)"; [[ -n "$chat" && "$chat" != null ]] || fail "chat-create"
text="sync-check-$(date -u +%s)"
auth a chat-send "$chat" "$text" >/dev/null 2>&1 || fail "chat-send"
for _ in $(seq 1 20); do
  auth b chat-history "$chat" | jq -e --arg t "$text" 'map(select(.body.text == $t)) | length == 1' >/dev/null && got=1 && break
  sleep 1
done
[[ "${got:-0}" == 1 ]] || fail "message did not reach the second account"
echo "message synced a -> b"

echo "TWO-ACCOUNT SYNC ok $api"
