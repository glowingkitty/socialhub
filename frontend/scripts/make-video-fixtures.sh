#!/usr/bin/env bash
# Regenerates the synthetic test clips in tests/fixtures/video/ (ffmpeg test pattern and a sine
# tone, nothing recorded or sourced): an iPhone-style HEVC (hvc1) MOV with AAC and a portrait
# rotation, and an H.264 MP4 with AAC. Listed in docs/reports/media-inventory.md.
set -euo pipefail
out="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/tests/fixtures/video"
mkdir -p "$out"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
q=(-hide_banner -loglevel error -y)

# HEVC Main, 1920×1080 at 30 fps, stored landscape with a 90° display rotation like a portrait
# iPhone clip, QuickTime brand, AAC 44.1 kHz.
ffmpeg "${q[@]}" -f lavfi -i testsrc2=size=1920x1080:rate=30 -f lavfi -i sine=frequency=440:sample_rate=44100 \
  -t 1.5 -c:v libx265 -x265-params log-level=error:crf=36 -tag:v hvc1 -pix_fmt yuv420p -c:a aac -b:a 64k \
  -f mov "$tmp/hevc.mov"
if [[ "$(ffmpeg -hide_banner -h full 2>/dev/null)" == *-display_rotation* ]]; then
  ffmpeg "${q[@]}" -display_rotation:v:0 -90 -i "$tmp/hevc.mov" -c copy -tag:v hvc1 -f mov "$out/iphone-hevc.mov"
else
  ffmpeg "${q[@]}" -i "$tmp/hevc.mov" -c copy -metadata:s:v:0 rotate=-90 -tag:v hvc1 -f mov "$out/iphone-hevc.mov"
fi

# H.264 High, 1280×720 at 30 fps, AAC, index at the front.
ffmpeg "${q[@]}" -f lavfi -i testsrc2=size=1280x720:rate=30 -f lavfi -i sine=frequency=660:sample_rate=44100 \
  -t 1.5 -c:v libx264 -profile:v high -pix_fmt yuv420p -crf 32 -c:a aac -b:a 64k -movflags +faststart \
  "$out/h264.mp4"
ls -l "$out"
