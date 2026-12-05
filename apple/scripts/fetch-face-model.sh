#!/usr/bin/env bash
# Profile verification: puts the pinned face models into apple/SocialHub/Resources/FaceModels/
# (git-ignored), bundled by project.yml as the folder FaceModels. The same files and SHA-256 as
# the web (docs/specs/profile-verification.md "Models"):
#  - the packed SFace model (OpenCV Zoo, Apache-2.0), made by scripts/pack-face-model.sh
#    (face-pack, from the pinned original);
#  - YuNet (OpenCV Zoo, MIT), the face detector for comparing a replaced picture.
# Run by build-core.sh, so mac-check.sh and the TestFlight path both have them before xcodegen.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
dir="$root/apple/SocialHub/Resources/FaceModels"
mkdir -p "$dir"
"$root/scripts/pack-face-model.sh" "$dir"
# The original 39 MB model is no longer bundled.
rm -f "$dir/face_recognition_sface_2021dec.onnx"
file="face_detection_yunet_2023mar.onnx"
url="https://huggingface.co/opencv/face_detection_yunet/resolve/main/$file"
sha="8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4"
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
if [[ -f "$dir/$file" && "$(digest "$dir/$file")" == "$sha" ]]; then exit 0; fi
web="$root/frontend/static/models/face/$file"
if [[ -f "$web" && "$(digest "$web")" == "$sha" ]]; then cp "$web" "$dir/$file"; exit 0; fi
curl -fsSL --retry 3 -o "$dir/$file.part" "$url"
got="$(digest "$dir/$file.part")"
if [[ "$got" != "$sha" ]]; then rm -f "$dir/$file.part"; echo "fetch-face-model: SHA-256 mismatch ($got)"; exit 1; fi
mv "$dir/$file.part" "$dir/$file"
echo "fetch-face-model: $file ($(du -h "$dir/$file" | awk '{print $1}'))"
