#!/usr/bin/env bash
# WASM build of the on-device face match (crate socialhub-face) for optional profile
# verification. Output: frontend/src/lib/verification/generated/ (git-ignored). Loaded by the
# verification worker only when someone starts a check, so no other page downloads it.
set -euo pipefail
SOCIALHUB_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SOCIALHUB_ROOT"
OUT=frontend/src/lib/verification/generated
RUSTFLAGS="${RUSTFLAGS:-} -C target-feature=+simd128" \
  scripts/cargo.sh build --locked -p socialhub-face --lib --target wasm32-unknown-unknown --release
"${SOCIALHUB_WASM_BINDGEN:-$SOCIALHUB_ROOT/.tools/wasm-bindgen/bin/wasm-bindgen}" \
  "${CARGO_TARGET_DIR:-target}/wasm32-unknown-unknown/release/socialhub_face.wasm" --target web --out-dir "$OUT"
if command -v wasm-opt >/dev/null; then
  wasm-opt -O3 --enable-simd --enable-bulk-memory --enable-nontrapping-float-to-int --enable-sign-ext \
    "$OUT/socialhub_face_bg.wasm" -o "$OUT/socialhub_face_bg.wasm"
fi
wc -c "$OUT/socialhub_face_bg.wasm" | awk '{printf "socialhub_face_bg.wasm: %.2f MiB raw\n", $1/1048576}'
