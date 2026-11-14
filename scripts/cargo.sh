#!/usr/bin/env bash
set -euo pipefail
SOCIALHUB_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -x "$SOCIALHUB_ROOT/.tools/rust/cargo/bin/cargo" ]]; then
  export CARGO_HOME="$SOCIALHUB_ROOT/.tools/rust/cargo"
  export RUSTUP_HOME="$SOCIALHUB_ROOT/.tools/rust/rustup"
  export PATH="$CARGO_HOME/bin:$PATH"
fi
cd "$SOCIALHUB_ROOT"
exec cargo "$@"
