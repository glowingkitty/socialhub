#!/usr/bin/env bash
# Apple builds and tests, run ONLY on Marco's Mac (owner rule, 23 Nov 2026: no Apple build or test
# on GitHub macOS runners, E2B or any other cloud service). apple/scripts/testflight.sh runs this
# first, so every TestFlight build is tested. It can also run on its own:
#
#   apple/scripts/mac-check.sh                 # everything below
#   apple/scripts/mac-check.sh --quick         # kit tests + iOS/macOS builds only (no UI tests)
#   apple/scripts/mac-check.sh --media none    # also the media-off mode (docs/specs/media-placeholders.md)
#   apple/scripts/mac-check.sh --skip-rust     # reuse the Rust XCFrameworks already in apple/build/
#   apple/scripts/mac-check.sh --only-testing SocialHubUITests/ChatsUITests   # repeatable; iOS ids
#                                               # (SocialHubUITests/…) filter the iPhone + iPad run,
#                                               # SocialHubMacUITests/… the macOS run; no web
#                                               # reference and no walkthrough
#
# Needs: Xcode 26 (/Applications/Xcode.app or DEVELOPER_DIR), xcodegen (installed pinned if missing), rustup + cargo, Node 24 + corepack (pnpm
# from frontend/), an iPhone 17 and an iPad (Air 11-inch preferred) simulator runtime.
# Same steps as the former .github/workflows-disabled/apple.yml:
#   0. Rust XCFramework: shared core + Signal import bridge in one library (build-core.sh)
#   1. SocialHubKit unit tests (swift test)
#   2. Apple fixtures match the web fixtures (export-apple-fixtures.mjs --check)
#   3. web reference screenshots + geometry (apple-reference.mjs against a local Vite dev server)
#   4. xcodegen + build-for-testing (iOS simulator, unsigned)
#   5. UI tests on iPhone 17 + iPad, then the continuous iPhone walkthrough recording (proof)
#   6. macOS build (unsigned) and UI tests
#   7. export named screenshots and compare native vs web (report-only)
# Output: apple/build/mac-check-<UTC time>/ (gitignored): logs, screens/, proof/, compare/summary.md.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
die() { echo "mac-check: $*" >&2; exit 1; }
[[ "$(uname)" == Darwin ]] || die "Apple builds and tests run only on Marco's Mac (apple/README.md)"
# shellcheck source=apple/scripts/mac-env.sh
source "$root/apple/scripts/mac-env.sh"
mac_xcode_lock "$root/apple/scripts/mac-check.sh" "$@"   # one Xcode job at a time on the Mac
quick=0 media=full rust=1 ios_only=() mac_only=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --quick) quick=1; shift ;;
    --only-testing)
      case "${2:?--only-testing needs a test id}" in
        SocialHubMacUITests*) mac_only+=("-only-testing:$2") ;;
        *) ios_only+=("-only-testing:$2") ;;
      esac
      shift 2 ;;
    --media) media="$2"; shift 2 ;;
    --skip-rust) rust=0; shift ;;
    *) die "unknown option $1" ;;
  esac
done
# A filtered run (--only-testing) checks a few UI tests: it skips the full web reference (step 3,
# which alone can outlast the 90-minute cap of a per-chat simulator check) and the walkthrough.
filtered=$(( ${#ios_only[@]} + ${#mac_only[@]} ))
mac_check_xcode || die "Xcode is not ready (see above)"
mac_ensure_xcodegen || die "xcodegen $SOCIALHUB_XCODEGEN_VERSION is not available"
{ command -v cargo && command -v rustup; } >/dev/null || die "install rustup (https://rustup.rs)"
command -v corepack >/dev/null || die "install Node 24 (corepack)"
out="$root/apple/build/mac-check-$(date -u +%Y%m%d%H%M)"
mkdir -p "$out"
pn() { (cd "$root/frontend" && corepack pnpm "$@"); }
step() { printf '\n=== %s ===\n' "$*"; }
xcodebuild -version

if (( rust )); then
  step "0. Rust XCFrameworks (core + Signal import)"
  "$root/apple/scripts/build-core.sh" > "$out/rust-core.log" 2>&1 \
    || { tail -40 "$out/rust-core.log"; die "build-core.sh failed (see $out/rust-core.log)"; }
fi
[[ -d apple/build/core/SocialHubCore.xcframework ]] || die "apple/build/core/SocialHubCore.xcframework missing (run without --skip-rust)"

status=0
if (( filtered )); then
  step "1. SocialHubKit tests"; echo "skipped: a focused simulator check"
else
  step "1. SocialHubKit tests"
  # A kit failure fails the check but the app build and UI tests still run.
  if ! swift test --package-path apple/SocialHubKit 2>&1 | tee "$out/kit.log" | grep -E "error:|failed|Executed .* tests" | tail -40; then :; fi
  if ! grep -qE "Executed [0-9]+ tests?" "$out/kit.log" || grep -qE "with [1-9][0-9]* failures?|error:" "$out/kit.log"; then
    echo "SocialHubKit tests FAILED (see $out/kit.log)"; status=1
  fi
fi

step "2. fixtures match the web"
pn install --frozen-lockfile >/dev/null
(cd frontend && node scripts/export-apple-fixtures.mjs --check)

if (( filtered && ! quick )); then
  step "3. web reference"; echo "skipped: --only-testing run"
elif (( ! quick )); then
  step "3. web reference"
  pn exec playwright install chromium >/dev/null
  # A dev server left over from an earlier run would answer on the port with old code.
  for pid in $(lsof -ti tcp:5187 -sTCP:LISTEN 2>/dev/null); do
    echo "stopping a leftover dev server on port 5187 (pid $pid)"; kill "$pid" 2>/dev/null || true
  done
  (cd frontend && VITE_SOCIALHUB_TEST=1 corepack pnpm dev > "$out/vite.log" 2>&1) &
  vite=$!
  trap 'kill "$vite" 2>/dev/null || true' EXIT
  for _ in $(seq 1 60); do curl -fs http://127.0.0.1:5187/ >/dev/null && break; sleep 1; done
  # Report-only: a failing reference never hides the UI test results.
  (cd frontend && node scripts/apple-reference.mjs --out "$out/web") || echo "WARNING: web reference failed (see above); comparison incomplete"
fi

step "4. generate + build for testing"
# The bundled face-match model (also fetched by build-core.sh; needed with --skip-rust too).
"$root/apple/scripts/fetch-face-model.sh"
xcodegen generate --spec apple/project.yml
simctl="$(xcrun --find simctl)" || die "the selected Xcode has no simctl"
list="$("$simctl" list devices available)"
uuid() { sed -E 's/^ +(.*) \(([0-9A-F-]{36})\).*/\2/'; }
# `|| true`: no match is a normal answer here (set -o pipefail would end the script silently).
first() { { grep -E "$1" <<<"$list" || true; } | head -1 | uuid; }
# A device that was deleted (cleanup, another tool) is created again from the newest installed
# iOS runtime and the first device type matching the name; existing devices are never touched.
create_sim() { # $1: device name, $2: device-type pattern
  local runtime type
  runtime="$({ "$simctl" list runtimes available || true; } | { grep -Eo 'com\.apple\.CoreSimulator\.SimRuntime\.iOS-[0-9-]+' || true; } | tail -1)"
  type="$({ "$simctl" list devicetypes || true; } | { grep -E "$2" || true; } | head -1 | sed -E 's/.*\((com\.apple\.[^)]+)\).*/\1/')"
  [[ -n "$runtime" && -n "$type" ]] || return 0
  echo "creating the missing simulator \"$1\" ($type, $runtime)" >&2
  # Only the new device's UDID: newer simctl versions also print a "runtime: …" line.
  { "$simctl" create "$1" "$type" "$runtime" 2>/dev/null || true; } | { grep -Eo '[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}' || true; } | tail -1
}
phone="$(first '^\s+iPhone 17 \(')"
[[ -n "$phone" ]] || phone="$(create_sim "iPhone 17" '^iPhone 17 \(')"
pad="$(first '^\s+iPad Air 11-inch')"
[[ -n "$pad" ]] || pad="$(first '^\s+.*iPad')"
[[ -n "$pad" ]] || pad="$(create_sim "iPad Air 11-inch" '^iPad Air 11-inch')"
[[ -n "$phone" && -n "$pad" ]] || die "need an iPhone 17 and an iPad simulator (Xcode > Settings > Components)"
for id in $phone $pad; do
  "$simctl" boot "$id" 2>/dev/null || true
  "$simctl" status_bar "$id" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 || true
done
set -o pipefail
xcodebuild build-for-testing -project apple/SocialHub.xcodeproj -scheme SocialHub_iOS \
  -destination "id=$phone" -derivedDataPath "$out/dd" CODE_SIGNING_ALLOWED=NO 2>&1 \
  | tee "$out/build.log" | grep -E "error:|BUILD" || true
grep -q "TEST BUILD SUCCEEDED\|BUILD SUCCEEDED" "$out/build.log" || { grep -E "error:" "$out/build.log" | sort -u | head -80; die "iOS build failed"; }

if (( ! quick )); then
  ui_tests() { # $1: result bundle name, rest: extra xcodebuild args
    local name="$1"; shift
    xcodebuild test-without-building -project apple/SocialHub.xcodeproj -scheme SocialHub_iOS \
      -destination "id=$phone" -destination "id=$pad" -skip-testing:SocialHubUITests/ProofWalkthroughUITests \
      -derivedDataPath "$out/dd" -resultBundlePath "$out/$name.xcresult" ${ios_only[@]+"${ios_only[@]}"} "$@" 2>&1 \
      | tee "$out/$name.log" | grep -E "Test Case .*(passed|failed)|error:|TEST (EXECUTE )?(SUCCEEDED|FAILED)" | tail -150
    grep -Eq "TEST (EXECUTE )?SUCCEEDED" "$out/$name.log"
  }
  step "5. UI tests (iPhone + iPad)"
  if (( filtered && ! ${#ios_only[@]} )); then echo "skipped: only macOS tests selected"
  elif (( filtered )); then
    # A requested simulator check (owner rule, 5 Dec 2026): record both simulators while the
    # selected tests run (proof/, copied back by scripts/apple-remote-release.sh).
    mkdir -p "$out/proof"
    "$simctl" io "$phone" recordVideo --codec=h264 --force "$out/proof/check-iphone.mp4" & rec_phone=$!
    "$simctl" io "$pad" recordVideo --codec=h264 --force "$out/proof/check-ipad.mp4" & rec_pad=$!
    sleep 2
    ui_tests UITests || status=1
    kill -INT "$rec_phone" "$rec_pad" 2>/dev/null || true
    wait "$rec_phone" "$rec_pad" || true
    for recording in "$out/proof/check-iphone.mp4" "$out/proof/check-ipad.mp4"; do
      [[ -s "$recording" ]] || { echo "missing simulator recording: $recording"; status=1; }
    done
  else ui_tests UITests || status=1; fi
  if [[ "$media" == none ]]; then
    step "5b. UI tests, media-off mode"
    # The app reads SOCIALHUB_MEDIA from the test runner environment (TEST_RUNNER_ prefix).
    TEST_RUNNER_SOCIALHUB_MEDIA=none ui_tests UITests-media-none || status=1
  fi

  step "5c. walkthrough recording (proof)"
  mkdir -p "$out/proof"
  if (( filtered )); then echo "skipped: --only-testing run"; else
  "$simctl" io "$phone" recordVideo --codec=h264 --force "$out/proof/walkthrough-iphone.mp4" &
  recorder=$!
  sleep 2
  xcodebuild test-without-building -project apple/SocialHub.xcodeproj -scheme SocialHub_iOS \
    -destination "id=$phone" -only-testing:SocialHubUITests/ProofWalkthroughUITests \
    -derivedDataPath "$out/dd" -resultBundlePath "$out/Proof.xcresult" 2>&1 | grep -E "Test Case|error" | tail -20 || true
  kill -INT "$recorder"; wait "$recorder" || true
  fi
fi

step "6. macOS build"
xcodebuild build -project apple/SocialHub.xcodeproj -scheme SocialHub_macOS -destination 'platform=macOS' \
  -derivedDataPath "$out/dd-mac" CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=- 2>&1 \
  | tee "$out/build-mac.log" | grep -E "error:|BUILD" || true
grep -q "BUILD SUCCEEDED" "$out/build-mac.log" || { grep -E "error:" "$out/build-mac.log" | sort -u | head -80; status=1; }

if (( ! quick )); then
  step "6b. macOS UI tests"
  # macOS UI tests drive the real desktop: over SSH they need Automation Mode without a password
  # prompt (one-time on the Mac, with admin rights:
  #   sudo automationmodetool enable-automationmode-without-authentication; sudo DevToolsSecurity -enable).
  # Without it the runner hangs "before establishing connection", so the step is skipped loudly.
  if automationmodetool 2>/dev/null | grep -q "requires user authentication"; then
    echo "WARNING: macOS UI tests SKIPPED: Automation Mode needs a one-time admin step on this Mac:"
    echo "WARNING:   sudo automationmodetool enable-automationmode-without-authentication && sudo DevToolsSecurity -enable"
    echo "macos-ui-tests skipped (automation mode)" > "$out/mac-tests.log"
  elif (( filtered && ! ${#mac_only[@]} )); then
    echo "skipped: only iOS tests selected"
  else
    xcodebuild test -project apple/SocialHub.xcodeproj -scheme SocialHub_macOS -destination 'platform=macOS' \
      -derivedDataPath "$out/dd-mac" -resultBundlePath "$out/MacUITests.xcresult" ${mac_only[@]+"${mac_only[@]}"} \
      CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=- 2>&1 \
      | tee "$out/mac-tests.log" | grep -E "Test Case|error:|TEST (EXECUTE )?(SUCCEEDED|FAILED)" || true
    grep -Eq "TEST (EXECUTE )?SUCCEEDED" "$out/mac-tests.log" || status=1
  fi

  step "7. screenshots + native vs web comparison (report-only)"
  mkdir -p "$out/screens"
  [[ -d "$out/UITests.xcresult" ]] && xcrun xcresulttool export attachments --path "$out/UITests.xcresult" --output-path "$out/screens" || true
  [[ -d "$out/MacUITests.xcresult" ]] && xcrun xcresulttool export attachments --path "$out/MacUITests.xcresult" --output-path "$out/screens/mac" || true
  # Failure messages: with two destinations xcodebuild prints only "failed", and the result bundles
  # stay on the Mac (a later run's cleanup may remove them), so keep a text copy that is copied back.
  for bundle in UITests UITests-media-none MacUITests; do
    [[ -d "$out/$bundle.xcresult" ]] || continue
    xcrun xcresulttool get test-results summary --path "$out/$bundle.xcresult" --compact > "$out/$bundle-summary.json" 2>/dev/null || true
    node -e '
      const s = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
      for (const f of s.testFailures ?? []) console.log(`${f.testIdentifierString ?? f.testName} [${f.targetName ?? ""}]: ${f.failureText ?? ""}`);
    ' "$out/$bundle-summary.json" > "$out/$bundle-failures.txt" 2>/dev/null || true
    [[ -s "$out/$bundle-failures.txt" ]] && { echo "--- $bundle failures"; cut -c1-300 "$out/$bundle-failures.txt" | head -200; }
  done
  (cd frontend && node scripts/compare-apple-screenshots.mjs --web "$out/web" --native "$out/screens" --out "$out/compare") || true
  [[ -f "$out/compare/summary.md" ]] && cat "$out/compare/summary.md"
  find ~/Library/Logs/DiagnosticReports -name 'SocialHub*' -newer apple/project.yml -exec cp {} "$out/" \; 2>/dev/null || true
fi

echo
echo "mac-check $([[ $status -eq 0 ]] && echo passed || echo FAILED) $(git rev-parse --short HEAD) → $out"
exit "$status"
