#!/usr/bin/env bash
# Rough browser transcripts (docs/specs/voice-transcription.md "Web"): the Whistle WASM module,
# loaded only when a reader asks for a transcript. Its model comes from
# frontend/scripts/fetch-whistle-model.mjs. Heavy: run in E2B (scripts/e2b.sh), not on the dev host.
set -euo pipefail
SOCIALHUB_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SOCIALHUB_ROOT"
OUT=frontend/src/lib/whistle/generated
TARGET="${CARGO_TARGET_DIR:-target}"
RUSTFLAGS="${RUSTFLAGS:-} -C target-feature=+simd128" \
  scripts/cargo.sh build --locked -p socialhub-whistle --lib --target wasm32-unknown-unknown --profile whistle-wasm
"${SOCIALHUB_WASM_BINDGEN:-$SOCIALHUB_ROOT/.tools/wasm-bindgen/bin/wasm-bindgen}" \
  "$TARGET/wasm32-unknown-unknown/whistle-wasm/socialhub_whistle.wasm" --target web --out-dir "$OUT"
wc -c "$OUT/socialhub_whistle_bg.wasm" | awk '{printf "socialhub_whistle_bg.wasm: %.2f MiB raw\n", $1/1048576}'
