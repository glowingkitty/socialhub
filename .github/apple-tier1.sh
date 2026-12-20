#!/usr/bin/env bash
set -euo pipefail

platform="$1"
selected="$(node scripts/ci/affected.mjs "$BASE_COMMIT" "$SOURCE_COMMIT" "$platform")"
tests=()
while IFS= read -r class; do
  [[ -z "$class" ]] || tests+=("$class")
done <<< "$selected"

if [[ "$platform" == kit ]]; then
  (("${#tests[@]}")) || exit 0
  filter="$(IFS='|'; echo "${tests[*]}")"
  exec swift test --package-path apple/SocialHubKit --filter "$filter"
fi

case "$platform" in
  ios) scheme=SocialHub_iOS; target=SocialHubUITests; generic='iOS Simulator'; device=iphone ;;
  mac) scheme=SocialHub_macOS; target=SocialHubMacUITests; generic=macOS; device=macos ;;
  watch) scheme=SocialHubWatch; target=SocialHubWatchUITests; generic='watchOS Simulator'; device=watch ;;
  *) exit 2 ;;
esac
common=(-project apple/SocialHub.xcodeproj -scheme "$scheme" -derivedDataPath "apple/build/tier1-$platform"
  -clonedSourcePackagesDirPath apple/build/tier1-spm CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES)
xcodebuild "${common[@]}" -destination "generic/platform=$generic" build-for-testing -quiet
(("${#tests[@]}")) || exit 0
destination="$(python3 -I .github/apple-daily.py destination "$device")"
selection=()
for class in "${tests[@]}"; do selection+=("-only-testing:$target/$class"); done
bundle="$RUNNER_TEMP/tier1-$platform.xcresult"
rc=0
xcodebuild "${common[@]}" -destination "$destination" test-without-building -quiet \
  -parallel-testing-enabled NO -test-timeouts-enabled YES -maximum-test-execution-time-allowance 180 \
  -resultBundlePath "$bundle" "${selection[@]}" || rc=$?
if (( rc )) && [[ -d "$bundle" ]]; then
  python3 -I .github/apple-daily.py xcresult-failures "$bundle" || true
fi
exit "$rc"
