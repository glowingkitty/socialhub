#!/usr/bin/env bash
# Profile verification: puts the pinned SFace face-match model (OpenCV Zoo, Apache-2.0) into
# apple/SocialHub/Resources/FaceModels/ (git-ignored), bundled by project.yml as the folder
# FaceModels. Same file and SHA-256 as the web (frontend/scripts/fetch-face-models.mjs).
# Run by build-core.sh, so mac-check.sh and the TestFlight path both have it before xcodegen.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
dir="$root/apple/SocialHub/Resources/FaceModels"
file="face_recognition_sface_2021dec.onnx"
url="https://huggingface.co/opencv/face_recognition_sface/resolve/main/$file"
sha="0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79"
mkdir -p "$dir"
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
if [[ -f "$dir/$file" && "$(digest "$dir/$file")" == "$sha" ]]; then exit 0; fi
# A copy fetched for the web build on this machine saves the download.
web="$root/frontend/static/models/face/$file"
if [[ -f "$web" && "$(digest "$web")" == "$sha" ]]; then cp "$web" "$dir/$file"; exit 0; fi
curl -fsSL --retry 3 -o "$dir/$file.part" "$url"
got="$(digest "$dir/$file.part")"
if [[ "$got" != "$sha" ]]; then rm -f "$dir/$file.part"; echo "fetch-face-model: SHA-256 mismatch ($got)"; exit 1; fi
mv "$dir/$file.part" "$dir/$file"
echo "fetch-face-model: $file ($(du -h "$dir/$file" | awk '{print $1}'))"
