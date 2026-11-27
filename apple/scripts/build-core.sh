#!/usr/bin/env bash
# Build the shared Rust client core for the Apple app on the Mac, before generating Xcode targets:
# crate socialhub-apple-core (staticlib, C ABI) + headers in apple/CoreHeaders/SocialHubCore (module
# SocialHubCore). The headers sit in a subfolder so the module map lands in include/SocialHubCore/
# and does not collide with the Signal import XCFramework's include/module.modulemap.
# -> apple/build/core/SocialHubCore.xcframework (iOS device, iOS simulator, macOS).
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"
[[ "$(uname -s)" == Darwin ]] || { echo "Run this on the Mac."; exit 1; }
targets=(aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios aarch64-apple-darwin x86_64-apple-darwin)
rustup target add "${targets[@]}"
build="$root/apple/build/core"
mkdir -p "$build"
export CARGO_TARGET_DIR="$build/rust"
for target in "${targets[@]}"; do
  cargo build --locked --release -p socialhub-apple-core --lib --target "$target"
done
name=libsocialhub_apple_core.a
mkdir -p "$build/simulator" "$build/macos"
lipo -create "$CARGO_TARGET_DIR/aarch64-apple-ios-sim/release/$name" \
  "$CARGO_TARGET_DIR/x86_64-apple-ios/release/$name" -output "$build/simulator/$name"
lipo -create "$CARGO_TARGET_DIR/aarch64-apple-darwin/release/$name" \
  "$CARGO_TARGET_DIR/x86_64-apple-darwin/release/$name" -output "$build/macos/$name"
# Both header modules in one XCFramework: include/SocialHubCore/ and include/SocialHubSignalImport/.
headers_src="$root/apple/CoreHeaders"
[[ -f "$headers_src/SocialHubCore/SocialHubCore.h" && -f "$headers_src/SocialHubCore/module.modulemap" ]] \
  || { echo "build-core: missing apple/CoreHeaders/SocialHubCore/SocialHubCore.h or module.modulemap"; exit 1; }
staging="$(mktemp -d "$build/staging.XXXXXXXX")"
trap 'rm -rf "$staging"' EXIT
headers="$staging/headers"
mkdir -p "$headers/SocialHubSignalImport"
cp -R "$headers_src/SocialHubCore" "$headers/"
cp "$root/apple/SignalImportHeaders/SocialHubSignalImport.h" "$root/apple/SignalImportHeaders/module.modulemap" \
  "$headers/SocialHubSignalImport/"
xcodebuild -create-xcframework \
  -library "$CARGO_TARGET_DIR/aarch64-apple-ios/release/$name" -headers "$headers" \
  -library "$build/simulator/$name" -headers "$headers" \
  -library "$build/macos/$name" -headers "$headers" \
  -output "$staging/SocialHubCore.xcframework"
rm -rf "$build/SocialHubCore.xcframework"
mv "$staging/SocialHubCore.xcframework" "$build/"
