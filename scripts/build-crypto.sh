#!/usr/bin/env bash
set -euo pipefail
SOCIALHUB_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SOCIALHUB_ROOT"
scripts/cargo.sh build --locked -p socialhub-crypto --lib --target wasm32-unknown-unknown --release
scripts/cargo.sh build --locked -p socialhub-crypto --release --bin socialhub-crypto
"${SOCIALHUB_WASM_BINDGEN:-$SOCIALHUB_ROOT/.tools/wasm-bindgen/bin/wasm-bindgen}" target/wasm32-unknown-unknown/release/socialhub_crypto.wasm --target web --out-dir web/crypto
