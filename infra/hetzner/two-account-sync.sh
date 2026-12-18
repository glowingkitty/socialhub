#!/usr/bin/env bash
# Two-account sync test against a running host, with the real CLI and two fresh anonymous test
# accounts (marked as test accounts, so the worker sweeps them; docs/specs/test-accounts.md):
# connect, chat, send a message, and move a small encrypted image through object storage.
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
fail() { echo "TWO-ACCOUNT SYNC FAILED $*"; exit 1; }
as() { local who="$1"; shift; SOCIALHUB_SESSION="$dir/$who.json" "$cli" "$@"; }
auth() { local who="$1"; shift; printf '%s\n' "$pw" | as "$who" "$@"; }

printf '%s\n%s\n' "$pw" "$pw" | as a start-anonymous --api-url "$api" > "$dir/a.json" 2>/dev/null || fail "start-anonymous (a)"
printf '%s\n%s\n' "$pw" "$pw" | as b start-anonymous --api-url "$api" > "$dir/b.json" 2>/dev/null || fail "start-anonymous (b)"
b_id="$(jq -r .id "$dir/b.json")"
token="$(auth b connection-code --once 2>/dev/null | tail -n1)"; [[ -n "$token" ]] || fail "connection code"
req="$(auth a scan-connection-code "$token" 2>/dev/null | jq -r .id)"; [[ -n "$req" && "$req" != null ]] || fail "scan connection code"
auth b accept "$req" >/dev/null 2>&1 || fail "accept"
chat="$(auth a chat-create "$b_id" 2>/dev/null | jq -r .id)"; [[ -n "$chat" && "$chat" != null ]] || fail "chat-create"
text="sync-check-$(date -u +%s)"
auth a chat-send "$chat" "$text" >/dev/null 2>&1 || fail "chat-send"
for _ in $(seq 1 20); do
  auth b chat-history "$chat" 2>/dev/null | jq -e --arg t "$text" 'map(select(.body.text == $t)) | length == 1' >/dev/null && got=1 && break
  sleep 1
done
[[ "${got:-0}" == 1 ]] || fail "message did not reach the second account"
echo "message synced a -> b"

# A small PNG through the encrypted media path (object storage put + get).
base64 -d > "$dir/pixel.png" <<'PNG'
iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==
PNG
if [[ "${SKIP_MEDIA:-0}" != 1 ]]; then
  auth a media send "$chat" "$dir/pixel.png" >/dev/null 2>"$dir/media.err" || fail "media send: $(head -c 200 "$dir/media.err")"
  mid="$(auth b chat-history "$chat" 2>/dev/null | jq -r '[.[] | select(.body.text != null | not)][0].id // empty')"
  [[ -n "$mid" ]] || fail "media message did not arrive"
  auth b media download "$chat" "$mid" "$dir/pixel.out" >/dev/null 2>"$dir/media.err" || fail "media download: $(head -c 200 "$dir/media.err")"
  [[ -s "$dir/pixel.out" ]] || fail "downloaded media is empty"
  echo "encrypted image through object storage a -> b ($(stat -c %s "$dir/pixel.out") bytes)"
fi
echo "TWO-ACCOUNT SYNC ok $api"
