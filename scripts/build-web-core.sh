#!/usr/bin/env bash
# WASM build of the shared client core for the web test build (VITE_BACKEND_MODE=real).
# Output: frontend/src/lib/backend/generated/ (build output, git-ignored). The public fixture
# demo never imports it, so the demo bundle stays free of WASM.
set -euo pipefail
SOCIALHUB_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SOCIALHUB_ROOT"
OUT=frontend/src/lib/backend/generated
scripts/cargo.sh build --locked -p socialhub-web-core --lib --target wasm32-unknown-unknown --release
"${SOCIALHUB_WASM_BINDGEN:-$SOCIALHUB_ROOT/.tools/wasm-bindgen/bin/wasm-bindgen}" \
  target/wasm32-unknown-unknown/release/socialhub_web_core.wasm --target web --out-dir "$OUT"
if command -v wasm-opt >/dev/null; then
  wasm-opt -Oz --enable-bulk-memory --enable-nontrapping-float-to-int --enable-sign-ext \
    "$OUT/socialhub_web_core_bg.wasm" -o "$OUT/socialhub_web_core_bg.wasm"
fi
wc -c "$OUT/socialhub_web_core_bg.wasm" | awk '{printf "socialhub_web_core_bg.wasm: %.2f MiB raw\n", $1/1048576}'
gzip -9c "$OUT/socialhub_web_core_bg.wasm" | wc -c | awk '{printf "  gzip -9: %.2f MiB\n", $1/1048576}'
