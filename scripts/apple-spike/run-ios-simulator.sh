#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo 'usage: run-ios-simulator.sh SIMULATOR_UDID' >&2
  exit 2
fi

SOCIALHUB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SOCIALHUB_DEVELOPER_DIR="${SOCIALHUB_DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR="$SOCIALHUB_DEVELOPER_DIR"
SOCIALHUB_DEVICE="$1"
SOCIALHUB_APP="$SOCIALHUB_ROOT/.local/apple-spike/SocialHubAppleSpike.app"
SOCIALHUB_RESULT="$SOCIALHUB_ROOT/.local/apple-spike/ios-reply.json"

umask 077
xcrun simctl uninstall "$SOCIALHUB_DEVICE" dev.socialhub.apple-spike >/dev/null 2>&1 || true
cleanup() {
  xcrun simctl uninstall "$SOCIALHUB_DEVICE" dev.socialhub.apple-spike >/dev/null 2>&1 || true
}
trap cleanup EXIT
xcrun simctl install "$SOCIALHUB_DEVICE" "$SOCIALHUB_APP"
xcrun simctl launch "$SOCIALHUB_DEVICE" dev.socialhub.apple-spike
SOCIALHUB_CONTAINER="$(xcrun simctl get_app_container "$SOCIALHUB_DEVICE" dev.socialhub.apple-spike data)"

for _ in {1..60}; do
  if [[ -f "$SOCIALHUB_CONTAINER/Documents/apple-error.json" ]]; then
    cat "$SOCIALHUB_CONTAINER/Documents/apple-error.json" >&2
    exit 1
  fi
  if [[ -f "$SOCIALHUB_CONTAINER/Documents/received.json" ]]; then
    break
  fi
  sleep 1
done
if [[ ! -f "$SOCIALHUB_CONTAINER/Documents/received.json" ]]; then
  echo 'Timed out waiting for iOS simulator receive phase' >&2
  exit 1
fi

xcrun simctl terminate "$SOCIALHUB_DEVICE" dev.socialhub.apple-spike
xcrun simctl launch "$SOCIALHUB_DEVICE" dev.socialhub.apple-spike
for _ in {1..60}; do
  if [[ -f "$SOCIALHUB_CONTAINER/Documents/apple-error.json" ]]; then
    cat "$SOCIALHUB_CONTAINER/Documents/apple-error.json" >&2
    exit 1
  fi
  if [[ -f "$SOCIALHUB_CONTAINER/Documents/apple-reply.json" ]]; then
    cp "$SOCIALHUB_CONTAINER/Documents/apple-reply.json" "$SOCIALHUB_RESULT"
    echo 'PASS iOS simulator restored both MLS states after app restart'
    exit 0
  fi
  sleep 1
done
echo 'Timed out waiting for iOS simulator crypto result' >&2
exit 1
