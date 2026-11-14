#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo 'usage: build-ios-simulator.sh PRIVATE_FIXTURE_JSON' >&2
  exit 2
fi

SOCIALHUB_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SOCIALHUB_DEVELOPER_DIR="${SOCIALHUB_DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export DEVELOPER_DIR="$SOCIALHUB_DEVELOPER_DIR"
SOCIALHUB_SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
SOCIALHUB_APP="$SOCIALHUB_ROOT/.local/apple-spike/SocialHubAppleSpike.app"
SOCIALHUB_LIB="$SOCIALHUB_ROOT/target/aarch64-apple-ios-sim/release/libsocialhub_apple_spike_bridge.a"

if [[ ! -f "$SOCIALHUB_LIB" ]]; then
  echo 'Build the aarch64-apple-ios-sim Rust bridge first.' >&2
  exit 1
fi

umask 077
mkdir -p "$SOCIALHUB_APP"
xcrun --sdk iphonesimulator swiftc \
  -target arm64-apple-ios17.0-simulator \
  -sdk "$SOCIALHUB_SDK" \
  -parse-as-library -O \
  "$SOCIALHUB_ROOT/scripts/apple-spike/Shared.swift" \
  "$SOCIALHUB_ROOT/scripts/apple-spike/iOS/App.swift" \
  "$SOCIALHUB_LIB" \
  -framework UIKit \
  -o "$SOCIALHUB_APP/SocialHubAppleSpike"
cp "$SOCIALHUB_ROOT/scripts/apple-spike/iOS/Info.plist" "$SOCIALHUB_APP/Info.plist"
cp "$1" "$SOCIALHUB_APP/apple-fixture.json"
chmod 600 "$SOCIALHUB_APP/apple-fixture.json"
codesign --force --sign - "$SOCIALHUB_APP" >/dev/null
echo "$SOCIALHUB_APP"
