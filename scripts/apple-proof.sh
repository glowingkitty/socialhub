#!/usr/bin/env bash
# Apple proof for Discord pushes (AGENTS.md "Proof on Discord"): simulator screenshots and a
# UI-test screen recording from a finished Apple CI run, ready for scripts/discord-notify.sh.
#
#   scripts/apple-proof.sh <run-id|commit> [--shots 'iphone-light-chat-swipe|ipad-light-chats'] [--walkthrough] [--video 'ChatSwipe'] [--max 4]
#
# --shots: regex over the named XCTest screenshots (<iphone|ipad>-<light|dark>-<state>, the same
#          names as the web reference); default 'iphone-light-'.
# --walkthrough: the continuous iPhone recording of ProofWalkthroughUITests (real motion, all
#          sections, profile, chat, swipe actions) that every green Apple CI run records.
# --video: regex over test identifiers (e.g. 'ChatsUITests/testSwipe'); attaches that test's
#          screen recording from the iPhone run (re-encoded by discord-notify.sh when large).
# Prints --attach arguments. Files land in .local/discord-proof/apple-<run>/ (ignored by git).
set -euo pipefail
# DISABLED (owner rule, 23 Nov 2026): no Apple build or test runs on GitHub or anywhere in the
# cloud, so there are no Apple CI runs to download. Apple proof comes from simulator or device
# captures made on Marco's Mac during the TestFlight build (apple/README.md).
echo "apple-proof: Apple CI is disabled (owner rule, 23 Nov 2026); use simulator/device captures from Marco's Mac (apple/README.md)." >&2
exit 2
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
die() { echo "apple-proof: $*" >&2; exit 1; }
[[ $# -ge 1 ]] || die "usage: scripts/apple-proof.sh <run-id|commit> [--shots REGEX] [--video REGEX] [--max N]"
ref="$1"; shift
shots='iphone-light-' video='' max=4 walkthrough=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --shots) shots="$2"; shift 2 ;;
    --video) video="$2"; shift 2 ;;
    --max) max="$2"; shift 2 ;;
    --walkthrough) walkthrough=1; shift ;;
    *) die "unknown option $1" ;;
  esac
done
cd "$root"
if [[ "$ref" =~ ^[0-9]+$ ]]; then run="$ref"
else
  run="$(gh run list --workflow apple.yml --commit "$(git rev-parse "$ref")" --limit 1 --json databaseId -q '.[0].databaseId')"
  [[ -n "$run" ]] || die "no Apple CI run for $ref"
fi
out="$root/.local/discord-proof/apple-$run"
if [[ ! -f "$out/evidence/screens/manifest.json" ]]; then
  mkdir -p "$out/evidence"
  gh run download "$run" -n ios-evidence -D "$out/evidence" >/dev/null || die "run $run has no ios-evidence artifact"
fi
manifest="$out/evidence/screens/manifest.json"
[[ -f "$manifest" ]] || die "no screenshots in run $run"
# Named screenshots (newest first per name) and the chosen test's iPhone screen recording.
mapfile -t picks < <(jq -r --arg shots "$shots" --argjson max "$max" '
  [ .[] | .attachments[]? | select(.exportedFileName | endswith(".png"))
    | {file: .exportedFileName, name: (.suggestedHumanReadableName | sub("_[0-9]+_[0-9A-Fa-f-]{36}\\.png$"; ""))}
    | select(.name | test($shots)) ]
  | unique_by(.name) | .[:$max][] | "\(.file)\t\(.name).png"' "$manifest")
if [[ -n "$video" ]]; then
  mapfile -t -O "${#picks[@]}" picks < <(jq -r --arg video "$video" '
    [ .[] | select(.testIdentifier | test($video)) | .attachments[]?
      | select((.exportedFileName | endswith(".mp4")) and (.deviceName | test("iPhone"))) ]
    | .[:1][] | "\(.exportedFileName)\t\(.suggestedHumanReadableName | gsub("[^A-Za-z0-9._-]"; "-"))"' "$manifest")
fi
if (( walkthrough )); then
  [[ -f "$out/evidence/proof/walkthrough-iphone.mp4" ]] || die "run $run has no walkthrough recording (it is recorded only when the UI tests pass)"
  picks+=("../proof/walkthrough-iphone.mp4"$'\t'"walkthrough-iphone.mp4")
fi
(( ${#picks[@]} )) || die "nothing matched --shots '$shots'${video:+ / --video '$video'} in run $run"
args=()
for pick in "${picks[@]}"; do
  file="${pick%%$'\t'*}" name="${pick#*$'\t'}"
  cp -- "$out/evidence/screens/$file" "$out/$name"
  args+=("--attach" "${out#"$root"/}/$name")
done
printf '%q ' "${args[@]}"; echo
