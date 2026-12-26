#!/usr/bin/env bash
set -euo pipefail

platform="$1"
phase="$2"
if [[ "$platform" == kit && "$phase" == build ]]; then exit 0; fi
if [[ -n "${SOCIALHUB_TIER1_TESTS:-}" ]]; then
  # Selected on the host by the shared devhost apple-select (one mechanism for all Apple apps).
  selected="$(python3 -I -c 'import json, os, sys; print("\n".join(json.loads(os.environ["SOCIALHUB_TIER1_TESTS"]).get(sys.argv[1], [])))' "$platform")"
else
  selected="$(node scripts/ci/affected.mjs "$BASE_COMMIT" "$SOURCE_COMMIT" "$platform")"
fi
if [[ "$phase" == test ]]; then
  tests=()
  while IFS= read -r class; do
    [[ -z "$class" ]] || tests+=("$class")
  done <<< "$selected"
  (("${#tests[@]}")) || exit 0
  if [[ "$platform" == kit ]]; then
    filter="$(IFS='|'; echo "${tests[*]}")"
    exec swift test --package-path apple/SocialHubKit --filter "$filter"
  fi
fi

case "$platform" in
  ios) scheme=SocialHub_iOS; target=SocialHubUITests; generic='iOS Simulator'; device=iphone ;;
  mac) scheme=SocialHub_macOS; target=SocialHubMacUITests; generic=macOS; device=macos ;;
  watch) scheme=SocialHubWatch; target=SocialHubWatchUITests; generic='watchOS Simulator'; device=watch ;;
  *) exit 2 ;;
esac
common=(-project apple/SocialHub.xcodeproj -scheme "$scheme" -derivedDataPath "apple/build/tier1-$platform"
  -clonedSourcePackagesDirPath apple/build/tier1-spm CODE_SIGNING_ALLOWED=NO ARCHS="$(uname -m)" ONLY_ACTIVE_ARCH=YES)

if [[ "$phase" == build ]]; then
  action=build
  if [[ -n "$selected" ]]; then action=build-for-testing; fi
  # Lists every compile error in one run instead of stopping at the first file.
  exec xcodebuild "${common[@]}" 'OTHER_SWIFT_FLAGS=$(inherited) -continue-building-after-errors' \
    -destination "generic/platform=$generic" "$action" -quiet -IDEBuildingContinueBuildingAfterErrors=YES
fi
[[ "$phase" == test ]] || exit 2
destination="$(python3 -I .github/apple-daily.py destination "$device")"
selection=()
for class in "${tests[@]}"; do selection+=("-only-testing:$target/$class"); done
# Known failures in tests/quarantine.json are skipped here; the full run still runs and reports them.
while IFS= read -r known; do
  [[ -z "$known" ]] || selection+=("-skip-testing:$target/$known")
done < <(node scripts/ci/quarantine.mjs skip apple 2>/dev/null || true)
bundle="$RUNNER_TEMP/tier1-$platform.xcresult"
if [[ "$platform" == mac ]]; then
  (
    for attempt in {1..20}; do
      process="$(pgrep -n -f "$PWD/apple/build/tier1-mac/Build/Products/Debug/SocialHub_macOS.app/Contents/MacOS/" || true)"
      if [[ -n "$process" ]]; then
        sleep 3
        if sample "$process" 2 -file "$RUNNER_TEMP/tier1-mac-startup.txt" >/dev/null 2>&1; then
          echo "Captured the hosted Mac app startup sample."
        else
          echo "The hosted Mac app startup sample was unavailable."
        fi
        break
      fi
      sleep 1
    done
  ) &
  sampler=$!
fi
rc=0
xcodebuild "${common[@]}" -destination "$destination" test-without-building -quiet \
  -parallel-testing-enabled NO -test-timeouts-enabled YES -maximum-test-execution-time-allowance 180 \
  -resultBundlePath "$bundle" "${selection[@]}" || rc=$?
if [[ -n "${sampler:-}" ]]; then wait "$sampler" || true; fi
if (( rc )); then
  if [[ -d "$bundle" ]]; then python3 -I .github/apple-daily.py xcresult-failures "$bundle" || true; fi
  if [[ -f "$RUNNER_TEMP/tier1-mac-startup.txt" ]]; then
    echo "App startup stack on the hosted Mac:"
    awk '
      /Thread_.*(DispatchQueue_1|com.apple.main-thread)/ { main = 1; next }
      main && /^    [^+ ]/ { exit }
      main && shown++ < 36 { print }
    ' "$RUNNER_TEMP/tier1-mac-startup.txt"
    grep -E 'SocialHub`|SocialHub \+|SocialHubApp|Security`(SecItem|securityd)|__psynch_mutexwait' \
      "$RUNNER_TEMP/tier1-mac-startup.txt" | head -40 || true
  fi
fi
exit "$rc"
