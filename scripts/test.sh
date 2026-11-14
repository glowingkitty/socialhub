#!/usr/bin/env bash
set -euo pipefail
SOCIALHUB_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$SOCIALHUB_ROOT"
scripts/cargo.sh fmt --all -- --check
scripts/cargo.sh clippy --all-targets --locked -- -D warnings
node --check web/client.js
node --check web/app.js
node --check tests/browser-parity.mjs
# Browser interoperability uses the existing JS client and the Rust crypto WASM build.
scripts/build-crypto.sh
scripts/cargo.sh check --locked -p socialhub-client-core --no-default-features --target wasm32-unknown-unknown
# Server integration tests invoke the real CLI binary in fresh processes.
scripts/cargo.sh build --locked -p socialhub-cli -p socialhub-server
scripts/cargo.sh test --locked --workspace -- --test-threads=2
scripts/cargo.sh test --locked -p socialhub-crypto --example apple_fixture
