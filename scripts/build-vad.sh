#!/usr/bin/env bash
# Voice pauses before sending (crates/socialhub-vad, docs/specs/chat-files.md "Pauses"): the WASM
# module (Silero VAD run by tract) into frontend/src/lib/voice-pauses-wasm/generated/ (git-ignored),
# loaded by voice-pauses.worker.ts only when a voice message is finished.
# The SHA-256 pinned model comes from frontend/scripts/fetch-vad-model.mjs.
# Heavy: run in E2B (scripts/e2b.sh) or the staging image build, not on the dev host.
set -euo pipefail
SOCIALHUB_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SOCIALHUB_ROOT"
OUT=frontend/src/lib/voice-pauses-wasm/generated
TARGET="${CARGO_TARGET_DIR:-target}"
RUSTFLAGS="${RUSTFLAGS:-} -C target-feature=+simd128" \
  scripts/cargo.sh build --locked -p socialhub-vad --lib --target wasm32-unknown-unknown --profile vad-wasm
"${SOCIALHUB_WASM_BINDGEN:-$SOCIALHUB_ROOT/.tools/wasm-bindgen/bin/wasm-bindgen}" \
  "$TARGET/wasm32-unknown-unknown/vad-wasm/socialhub_vad.wasm" --target web --out-dir "$OUT"
if command -v wasm-opt >/dev/null; then
  wasm-opt -Oz --enable-simd --enable-bulk-memory --enable-nontrapping-float-to-int --enable-sign-ext \
    "$OUT/socialhub_vad_bg.wasm" -o "$OUT/socialhub_vad_bg.wasm"
fi
wc -c "$OUT/socialhub_vad_bg.wasm" | awk '{printf "socialhub_vad_bg.wasm: %.2f MiB raw\n", $1/1048576}'
