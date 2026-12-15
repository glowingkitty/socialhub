#!/usr/bin/env bash
# Prepare the pinned MIT-licensed llama.cpp runtime for the native app, without model weights.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tag=b13171
release_sha=63ce4af225bd12da9bfde5afe81bcb4e98c9e18a7d8ca6781e8dbc978870a271
source_sha=87436fb8d5c089eb4949cb6cc5374108dfb30617b9f57cf4f886295cc4133499
destination="$root/build/summary-runtime"
framework="$destination/llama.xcframework"
mode="${1:-device}"
[[ "$mode" == device || "$mode" == --with-simulator ]] || exit 2

if [[ -f "$framework/Info.plist" && -f "$destination/source" ]]; then
    installed="$(cat "$destination/source")"
    [[ "$installed" != "$release_sha" || "$mode" != device ]] || exit 0
    [[ "$installed" != "$release_sha:$source_sha" ]] || exit 0
fi

mkdir -p "$destination"
scratch="$(mktemp -d "$destination/prepare.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
curl -fsSL --retry 3 "https://github.com/ggml-org/llama.cpp/releases/download/$tag/llama-$tag-xcframework.zip" -o "$scratch/runtime.zip"
printf '%s  %s\n' "$release_sha" "$scratch/runtime.zip" | shasum -a 256 -c
unzip -q "$scratch/runtime.zip" -d "$scratch"
built="$scratch/build-apple/llama.xcframework"
version="$release_sha"

if [[ "$mode" == --with-simulator ]]; then
    curl -fsSL --retry 3 "https://codeload.github.com/ggml-org/llama.cpp/tar.gz/refs/tags/$tag" -o "$scratch/source.tar.gz"
    printf '%s  %s\n' "$source_sha" "$scratch/source.tar.gz" | shasum -a 256 -c
    tar -xzf "$scratch/source.tar.gz" -C "$scratch"
    (cd "$scratch/llama.cpp-$tag" && bash ./build-xcframework.sh ios-sim)
    xcrun xcodebuild -create-xcframework \
        -framework "$built/ios-arm64/llama.framework" \
        -framework "$built/macos-arm64_x86_64/llama.framework" \
        -framework "$scratch/llama.cpp-$tag/build-ios-sim/framework/llama.framework" \
        -output "$scratch/llama.xcframework"
    built="$scratch/llama.xcframework"
    version="$release_sha:$source_sha"
fi

rm -rf "$framework"
mv "$built" "$framework"
printf '%s\n' "$version" > "$destination/source"
