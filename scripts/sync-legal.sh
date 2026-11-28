#!/usr/bin/env bash
# Copies the canonical legal drafts (docs/legal) into the web and Apple app bundles.
# Run after editing docs/legal/*.md; frontend/tests/unit/legal.spec.ts fails when a copy is stale.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
for doc in terms-of-use privacy-policy community-guidelines imprint; do
  cp "$root/docs/legal/$doc.md" "$root/frontend/src/lib/legal/$doc.md"
  if [ -d "$root/apple/SocialHub/Resources" ]; then
    mkdir -p "$root/apple/SocialHub/Resources/Legal"
    cp "$root/docs/legal/$doc.md" "$root/apple/SocialHub/Resources/Legal/$doc.md"
  fi
done
