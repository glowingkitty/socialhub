#!/usr/bin/env bash
# Request a full run on the latest dev. Concurrent requests are coalesced.
set -euo pipefail
state="${SOCIALHUB_CI_STATE:-${SOCIALHUB_MAIN_CHECKOUT:-$HOME/projects/socialhub}/.local/ci}"
mkdir -p -m 700 "$state"
date -u +%FT%TZ > "$state/request"
systemctl --user start --no-block socialhub-ci-full.service
echo "Full dev run requested. Follow with journalctl --user -u socialhub-ci-full.service -f"
