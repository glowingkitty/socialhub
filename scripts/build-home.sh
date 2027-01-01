#!/usr/bin/env bash
# Home's picking logic for the web (docs/specs/home.md): crates/socialhub-home as a small WASM
# module. Apple links the same crate through socialhub-apple-core. Run in E2B, not on the dev host.
set -euo pipefail
SOCIALHUB_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SOCIALHUB_ROOT"
OUT=frontend/src/lib/home/generated
TARGET="${CARGO_TARGET_DIR:-target}"
scripts/cargo.sh build --locked -p socialhub-home --lib --target wasm32-unknown-unknown --profile home-wasm
"${SOCIALHUB_WASM_BINDGEN:-$SOCIALHUB_ROOT/.tools/wasm-bindgen/bin/wasm-bindgen}" \
  "$TARGET/wasm32-unknown-unknown/home-wasm/socialhub_home.wasm" --target web --out-dir "$OUT"
wc -c "$OUT/socialhub_home_bg.wasm" | awk '{printf "socialhub_home_bg.wasm: %.0f KiB raw\n", $1/1024}'
