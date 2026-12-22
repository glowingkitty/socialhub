#!/usr/bin/env bash
# Build the shared Rust client core for the Apple app on the Mac, before generating Xcode targets:
# crate socialhub-apple-core (staticlib, C ABI) + headers in apple/CoreHeaders/SocialHubCore (module
# SocialHubCore). The headers sit in a subfolder so the module map lands in include/SocialHubCore/
# and does not collide with the Signal import XCFramework's include/module.modulemap.
# -> apple/build/core/SocialHubCore.xcframework (iOS, macOS and watchOS).
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"
[[ "$(uname -s)" == Darwin ]] || { echo "Run this on the Mac."; exit 1; }
hosted=0
case "${1:-}" in
  "") ;;
  --hosted-ci)
    if [[ "${GITHUB_ACTIONS:-}" != true || "${RUNNER_OS:-}" != macOS ]]; then
      echo "Hosted preparation requires a GitHub macOS runner." >&2
      exit 2
    fi
    hosted=1 ;;
  *) echo "Usage: $0 [--hosted-ci]" >&2; exit 2 ;;
esac
# Hosted CI builds only the runner's own simulator and Mac slices: Apple silicon normally, Intel
# (macos-26-intel) when the arm64 pool has no capacity (owner decision, 22 Dec 2026).
if (( hosted )) && [[ "$(uname -m)" == x86_64 ]]; then
  host_arch=x86_64
  # Rust ships no std for x86_64-apple-watchos-sim; the Watch job stays on Apple silicon.
  targets=(x86_64-apple-ios x86_64-apple-darwin aarch64-apple-watchos-sim)
elif (( hosted )); then
  host_arch=aarch64
  targets=(aarch64-apple-ios-sim aarch64-apple-darwin aarch64-apple-watchos-sim)
else
  targets=(aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios aarch64-apple-darwin x86_64-apple-darwin aarch64-apple-watchos aarch64-apple-watchos-sim)
fi
rustup target add "${targets[@]}"
# App Store Connect requires arm64_32 below watchOS 27. Rust does not distribute its standard
# library for this Tier 3 target, so compile that slice with a pinned compiler and source.
watch_32_toolchain=nightly-2026-10-02
watch_32_target=arm64_32-apple-watchos
if (( ! hosted )); then
  rustup toolchain install "$watch_32_toolchain" --profile minimal --component rust-src
  targets=("$watch_32_target" "${targets[@]}")
fi
build="$root/apple/build/core"
mkdir -p "$build"
export CARGO_TARGET_DIR="$build/rust"
# Match the app's deployment targets (project.yml), so the linker does not warn about objects
# "built for newer" OS versions.
export IPHONEOS_DEPLOYMENT_TARGET=18.0 MACOSX_DEPLOYMENT_TARGET=15.0 WATCHOS_DEPLOYMENT_TARGET=26.0 CARGO_INCREMENTAL=0
# One codegen unit per crate: with several, thin LTO left hidden (non-weak) copies of the same
# generic instantiation in two objects of one crate, and Xcode 27's macOS linker rejects them
# ("1439 duplicate symbols", TestFlight build 202612141254).
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1
# Voice pauses before sending (crates/socialhub-vad): the pinned Silero VAD model (MIT, 1.25 MB) is
# compiled into the core, so the app never downloads it. Same file and SHA-256 as the web
# (frontend/scripts/fetch-vad-model.mjs, socialhub_vad::MODEL_SHA256).
vad_model="$build/silero_vad_16k_op15.onnx"
vad_sha=59892301a48e373121ff29ef512598b4e5ff7ebba1a461e05d490fb3c21b354b
if [[ ! -f "$vad_model" || "$(shasum -a 256 "$vad_model" | awk '{print $1}')" != "$vad_sha" ]]; then
  curl -fsSL --retry 3 -o "$vad_model.part" \
    https://raw.githubusercontent.com/snakers4/silero-vad/446da2ad95fc90d67a3b12e12ea3f5410b9b3ec4/src/silero_vad/data/silero_vad_16k_op15.onnx
  [[ "$(shasum -a 256 "$vad_model.part" | awk '{print $1}')" == "$vad_sha" ]] \
    || { rm -f "$vad_model.part"; echo "build-core: voice pause model SHA-256 mismatch" >&2; exit 1; }
  mv "$vad_model.part" "$vad_model"
fi
export SOCIALHUB_VAD_MODEL="$vad_model"
name=libsocialhub_apple_core.a
slices="$build/slices"
mkdir -p "$slices" "$build/simulator" "$build/macos" "$build/device" "$build/watch" "$build/watch-simulator"
# The Mac's disk is small: after each target only its stripped library is kept, and the target's
# intermediate build (several hundred MB) is removed, unless SOCIALHUB_KEEP_RUST_CACHE=1.
for target in "${targets[@]}"; do
  if [[ "$target" == "$watch_32_target" ]]; then
    cargo +"$watch_32_toolchain" build -Z build-std=std,panic_abort --locked --release -p socialhub-apple-core --lib --target "$target"
  else
    cargo build --locked --release -p socialhub-apple-core --lib --target "$target"
  fi
  if (( hosted )) && [[ "$target" == "${host_arch:-aarch64}-apple-darwin" && "${APPLE_CI_MODE:-}" == apple-ui ]]; then
    cargo build --locked --release -p socialhub-client-core --example long_chat_journal --target "$target"
    (umask 077; "$CARGO_TARGET_DIR/$target/release/examples/long_chat_journal" > "${RUNNER_TEMP:?}/long-chat-journal.json")
  fi
  cp "$CARGO_TARGET_DIR/$target/release/$name" "$slices/$target.a"
  strip -S "$slices/$target.a" 2>/dev/null || true
  [[ "${SOCIALHUB_KEEP_RUST_CACHE:-0}" == 1 ]] || rm -rf "${CARGO_TARGET_DIR:?}/$target"
done
libraries=("$build/simulator/$name" "$build/macos/$name" "$build/watch-simulator/$name")
if (( hosted )); then
  ios_sim="$host_arch-apple-ios-sim"; [[ "$host_arch" == x86_64 ]] && ios_sim=x86_64-apple-ios
  mv "$slices/$ios_sim.a" "$build/simulator/$name"
  mv "$slices/$host_arch-apple-darwin.a" "$build/macos/$name"
  mv "$slices/aarch64-apple-watchos-sim.a" "$build/watch-simulator/$name"
else
  cp "$slices/aarch64-apple-ios.a" "$build/device/$name"
  lipo -create "$slices/aarch64-apple-ios-sim.a" "$slices/x86_64-apple-ios.a" -output "$build/simulator/$name"
  lipo -create "$slices/aarch64-apple-darwin.a" "$slices/x86_64-apple-darwin.a" -output "$build/macos/$name"
  lipo -create "$slices/aarch64-apple-watchos.a" "$slices/$watch_32_target.a" -output "$build/watch/$name"
  libraries=("$build/device/$name" "$build/simulator/$name" "$build/macos/$name" "$build/watch/$name" "$build/watch-simulator/$name")
  mv "$slices/aarch64-apple-watchos-sim.a" "$build/watch-simulator/$name"
fi
rm -rf "$slices"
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
framework_args=()
for library in "${libraries[@]}"; do
  framework_args+=(-library "$library" -headers "$headers")
done
xcodebuild -create-xcframework "${framework_args[@]}" -output "$staging/SocialHubCore.xcframework"
rm -rf "$build/SocialHubCore.xcframework"
mv "$staging/SocialHubCore.xcframework" "$build/"
