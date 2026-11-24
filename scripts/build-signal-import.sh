#!/usr/bin/env bash
# Build the import-only WASM used by the fixture demo and its local previews.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
scripts/cargo.sh build --locked -p socialhub-signal-import-bridge --lib --target wasm32-unknown-unknown --release
mkdir -p frontend/src/lib/signal-import/generated
cp "${CARGO_TARGET_DIR:-target}/wasm32-unknown-unknown/release/socialhub_signal_import_bridge.wasm" \
  frontend/src/lib/signal-import/generated/import.wasm
