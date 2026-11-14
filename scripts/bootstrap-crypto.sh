#!/usr/bin/env bash
set -euo pipefail
SOCIALHUB_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SOCIALHUB_ROOT"
if ! command -v cargo >/dev/null && [[ ! -x .tools/rust/cargo/bin/cargo ]]; then
  mkdir -p .tools/rust
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs -o .tools/rust/install.sh
  CARGO_HOME="$SOCIALHUB_ROOT/.tools/rust/cargo" RUSTUP_HOME="$SOCIALHUB_ROOT/.tools/rust/rustup" sh .tools/rust/install.sh -y --no-modify-path --profile minimal --default-toolchain 1.98.1
fi
scripts/cargo.sh install wasm-bindgen-cli --version 0.2.129 --locked --root "$SOCIALHUB_ROOT/.tools/wasm-bindgen"
scripts/build-crypto.sh
