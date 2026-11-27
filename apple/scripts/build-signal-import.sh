#!/usr/bin/env bash
# Standalone build of the Swift/Rust import bridge. The apps no longer use it: the bridge is
# linked into SocialHubCore.xcframework (apple/scripts/build-core.sh), because two Rust static
# libraries in one app duplicate the standard library and fail to link.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"
[[ "$(uname -s)" == Darwin ]] || { echo "Run this on the Mac."; exit 1; }
targets=(aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios aarch64-apple-darwin x86_64-apple-darwin)
rustup target add "${targets[@]}"
build="$root/apple/build/signal-import"
mkdir -p "$build"
export CARGO_TARGET_DIR="$build/rust"
for target in "${targets[@]}"; do
  cargo build --locked --release -p socialhub-signal-import-bridge --lib --target "$target"
done
name=libsocialhub_signal_import_bridge.a
mkdir -p "$build/simulator" "$build/macos"
lipo -create "$CARGO_TARGET_DIR/aarch64-apple-ios-sim/release/$name" \
  "$CARGO_TARGET_DIR/x86_64-apple-ios/release/$name" -output "$build/simulator/$name"
lipo -create "$CARGO_TARGET_DIR/aarch64-apple-darwin/release/$name" \
  "$CARGO_TARGET_DIR/x86_64-apple-darwin/release/$name" -output "$build/macos/$name"
headers="$root/apple/SignalImportHeaders"
staging="$(mktemp -d "$build/staging.XXXXXXXX")"
trap 'rm -rf "$staging"' EXIT
xcodebuild -create-xcframework \
  -library "$CARGO_TARGET_DIR/aarch64-apple-ios/release/$name" -headers "$headers" \
  -library "$build/simulator/$name" -headers "$headers" \
  -library "$build/macos/$name" -headers "$headers" \
  -output "$staging/SocialHubSignalImport.xcframework"
rm -rf "$build/SocialHubSignalImport.xcframework"
mv "$staging/SocialHubSignalImport.xcframework" "$build/"
