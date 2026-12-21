#!/usr/bin/env bash
# Request a full run on the latest dev. Concurrent requests are coalesced.
set -euo pipefail
state="${SOCIALHUB_CI_STATE:-${SOCIALHUB_MAIN_CHECKOUT:-$HOME/projects/socialhub}/.local/ci}"
mkdir -p -m 700 "$state"
case "${1:-}" in
  '') request="$(date -u +%FT%TZ)" ;;
  --apple-baseline) request=apple-baseline ;;
  *) echo 'usage: ci-full-run.sh [--apple-baseline]' >&2; exit 2 ;;
esac
pending="$(mktemp "$state/request.XXXXXX")"
printf '%s\n' "$request" > "$pending"
mv "$pending" "$state/request"
systemctl --user start --no-block socialhub-ci-full.service
echo "Apple baseline or full dev run requested. Follow with journalctl --user -u socialhub-ci-full.service -f"
