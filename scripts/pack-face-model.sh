#!/usr/bin/env bash
# `scripts/pack-face-model.sh <dir>`: write the packed SFace model (face-pack, see
# scripts/build-face.sh) into <dir>, unless the pinned file is there already.
set -euo pipefail
SOCIALHUB_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SOCIALHUB_ROOT"
dir="$1"
lib=crates/socialhub-face/src/lib.rs
pinned() { awk -F'"' "/^pub const $1: &str/ {print \$2}" "$lib"; }
packed_file="$(pinned PACKED_FILE)"; packed_sha="$(pinned PACKED_SHA256)"
source_file="$(pinned MODEL_FILE)"; source_sha="$(pinned MODEL_SHA256)"
digest() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'; }
mkdir -p "$dir"
if [[ -f "$dir/$packed_file" && "$(digest "$dir/$packed_file")" == "$packed_sha" ]]; then exit 0; fi
cache="${CARGO_TARGET_DIR:-target}/face-models"
mkdir -p "$cache"
if [[ ! -f "$cache/$source_file" || "$(digest "$cache/$source_file")" != "$source_sha" ]]; then
  curl -fsSL --retry 3 -o "$cache/$source_file.part" \
    "https://huggingface.co/opencv/face_recognition_sface/resolve/main/$source_file"
  got="$(digest "$cache/$source_file.part")"
  if [[ "$got" != "$source_sha" ]]; then rm -f "$cache/$source_file.part"; echo "pack-face-model: SHA-256 mismatch ($got)"; exit 1; fi
  mv "$cache/$source_file.part" "$cache/$source_file"
fi
scripts/cargo.sh run --locked --release -q -p socialhub-face --bin face-pack -- "$cache/$source_file" "$dir/$packed_file"
got="$(digest "$dir/$packed_file")"
if [[ "$got" != "$packed_sha" ]]; then echo "pack-face-model: packed model differs from PACKED_SHA256 ($got)"; exit 1; fi
