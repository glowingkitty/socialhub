#!/usr/bin/env bash
# Kept so older docs keep working: the TestFlight release (iOS + macOS) lives in
# scripts/apple-testflight.sh (on the Mac) and scripts/apple-remote-release.sh (from the dev server).
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/scripts/apple-testflight.sh" "$@"
