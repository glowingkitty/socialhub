#!/usr/bin/env bash
# Copy every object from the source bucket (Garage today) to the destination bucket (Hetzner).
# Resumable (a re-run skips what already matches) and checksummed. Objects are ciphertext already:
# the bytes are copied as they are.
#
#   copy-objects.sh [--mode copy|sync] [--transfers 8] [--dry-run]
#     copy  adds and updates, never deletes at the destination (use while the old site is live)
#     sync  makes the destination identical, deleting what the source no longer has (final pass; the
#           worker deletes expired objects, and a deleted object must not live on in the new bucket)
# Settings: SRC_* and DST_* variables (see lib/rclone-remotes.sh).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/rclone-remotes.sh
. "$here/lib/rclone-remotes.sh"
mode=copy transfers=8 dry=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) mode="$2"; shift 2 ;;
    --transfers) transfers="$2"; shift 2 ;;
    --dry-run) dry=(--dry-run); shift ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
[[ "$mode" == copy || "$mode" == sync ]] || { echo "--mode copy|sync" >&2; exit 2; }
remotes_init
args=("$mode" "src:$SRC_BUCKET" "dst:$DST_BUCKET"
  --checksum --transfers "$transfers" --checkers 16
  --s3-upload-cutoff "${COPY_UPLOAD_CUTOFF:-200M}" --s3-chunk-size 16M
  --retries 5 --low-level-retries 10 --stats 30s --stats-one-line)
[[ "$mode" == sync ]] && args+=(--delete-after --max-delete 100000)
echo "copy-objects: $mode src:$SRC_BUCKET -> dst:$DST_BUCKET"
rc "${args[@]}" "${dry[@]}"
echo "copy-objects: $mode finished"
