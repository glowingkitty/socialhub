#!/usr/bin/env bash
# On-device face engine for optional profile verification (crate socialhub-face,
# docs/specs/profile-verification.md "Models"):
#  1. the WASM module (YuNet detection + SFace match with tract) into
#     frontend/src/lib/verification/generated/ (git-ignored), loaded by the verification worker
#     only when someone starts a check or replaces a verified picture;
#  2. the packed SFace model `face_recognition_sface_2021dec.shface` (int8/4-bit weights, 7 MB
#     instead of 39 MB), made by `face-pack` from the pinned original (fetched into
#     target/face-models/, SHA-256 checked) into frontend/static/models/face/ (git-ignored).
#     The result is checked against socialhub_face::PACKED_SHA256, so every build serves the
#     same bytes. The Apple build (apple/scripts/fetch-face-model.sh) runs the same step.
set -euo pipefail
SOCIALHUB_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SOCIALHUB_ROOT"
OUT=frontend/src/lib/verification/generated
TARGET="${CARGO_TARGET_DIR:-target}"
RUSTFLAGS="${RUSTFLAGS:-} -C target-feature=+simd128" \
  scripts/cargo.sh build --locked -p socialhub-face --lib --target wasm32-unknown-unknown --profile face-wasm
"${SOCIALHUB_WASM_BINDGEN:-$SOCIALHUB_ROOT/.tools/wasm-bindgen/bin/wasm-bindgen}" \
  "$TARGET/wasm32-unknown-unknown/face-wasm/socialhub_face.wasm" --target web --out-dir "$OUT"
if command -v wasm-opt >/dev/null; then
  wasm-opt -Oz --enable-simd --enable-bulk-memory --enable-nontrapping-float-to-int --enable-sign-ext \
    "$OUT/socialhub_face_bg.wasm" -o "$OUT/socialhub_face_bg.wasm"
fi
wc -c "$OUT/socialhub_face_bg.wasm" | awk '{printf "socialhub_face_bg.wasm: %.2f MiB raw\n", $1/1048576}'
scripts/pack-face-model.sh frontend/static/models/face
