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
  ios) scheme=SocialHub_iOS; target=SocialHubUITests; generic='iOS Simulator'; simulator='iPhone 17' ;;
  mac) scheme=SocialHub_macOS; target=SocialHubMacUITests; generic=macOS; simulator='' ;;
  watch) scheme=SocialHubWatch; target=SocialHubWatchUITests; generic='watchOS Simulator'; simulator='Apple Watch Series 11 (46mm)' ;;
  *) exit 2 ;;
esac
common=(-project apple/SocialHub.xcodeproj -scheme "$scheme" -derivedDataPath "apple/build/tier1-$platform"
  -clonedSourcePackagesDirPath apple/build/tier1-spm CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES)
xcodebuild "${common[@]}" -destination "generic/platform=$generic" build-for-testing -quiet
(("${#tests[@]}")) || exit 0
destination="platform=$generic"
[[ -z "$simulator" ]] || destination+=",name=$simulator"
selection=()
for class in "${tests[@]}"; do selection+=("-only-testing:$target/$class"); done
xcodebuild "${common[@]}" -destination "$destination" test-without-building -quiet \
  -parallel-testing-enabled NO -test-timeouts-enabled YES -maximum-test-execution-time-allowance 180 \
  -resultBundlePath "$RUNNER_TEMP/tier1-$platform.xcresult" "${selection[@]}"
