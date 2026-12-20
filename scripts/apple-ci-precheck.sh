#!/usr/bin/env bash
# Compatibility entry point for old bookmarks. Integrated dev is never used as scratch space.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ "${1:-}" == --lane ]]; then shift 2; fi
exec "$root/scripts/ci-submit.sh" --check-only "$@"
