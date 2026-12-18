#!/usr/bin/env bash
# Prove the destination bucket holds exactly the source's objects: counts and total bytes, then every
# object's content hash. Default mode downloads both sides and compares the bytes' hashes (immune to
# multipart ETag differences); --fast compares the hashes the stores report (cheaper, not for multipart).
#
#   verify-objects.sh [--fast]      Settings: SRC_* and DST_* (lib/rclone-remotes.sh)
# Last line: "OBJECTS ok count=N bytes=B" or "OBJECTS FAILED ...". Exit status 0 only for ok.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/rclone-remotes.sh
. "$here/lib/rclone-remotes.sh"
mode=(--download)
[[ "${1:-}" == --fast ]] && mode=()
remotes_init
size() { rc size --json "$1" | jq -c '{count, bytes}'; }
s="$(size "src:$SRC_BUCKET")"; d="$(size "dst:$DST_BUCKET")"
echo "source:      $s"; echo "destination: $d"
if [[ "$s" != "$d" ]]; then echo "OBJECTS FAILED: counts or bytes differ"; exit 1; fi
out="$(mktemp)"; trap 'rm -f -- "$out"' EXIT
status=0
rc check "src:$SRC_BUCKET" "dst:$DST_BUCKET" "${mode[@]}" --checkers 16 --one-way --combined - >"$out" 2>/dev/null || status=$?
if (( status != 0 )) || grep -qv '^= ' "$out"; then
  echo "OBJECTS FAILED: rclone check exit $status, differences:"; grep -v '^= ' "$out" | head -20; exit 1
fi
# one-way misses extra files at the destination; the equal counts above already exclude them.
echo "OBJECTS ok count=$(jq -r .count <<<"$s") bytes=$(jq -r .bytes <<<"$s")"
