#!/usr/bin/env bash
# Apple builds and tests, run ONLY on Marco's Mac (owner rule, 23 Nov 2026: no Apple build or test
# on GitHub macOS runners, E2B or any other cloud service). apple/scripts/testflight.sh runs this
# first, so every TestFlight build is tested. It can also run on its own:
#
#   apple/scripts/mac-check.sh                 # everything below
#   apple/scripts/mac-check.sh --quick         # kit tests + iOS/macOS builds only (no UI tests)
#   apple/scripts/mac-check.sh --media none    # also the media-off mode (docs/specs/media-placeholders.md)
#
# Needs: Xcode 26 (xcode-select), Homebrew xcodegen, Node 24 + corepack (pnpm from frontend/),
# an iPhone 17 and an iPad (Air 11-inch preferred) simulator runtime.
# Same steps as the former .github/workflows-disabled/apple.yml:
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
quick=0 media=full
while [[ $# -gt 0 ]]; do
  case "$1" in
    --quick) quick=1; shift ;;
    --media) media="$2"; shift 2 ;;
    *) die "unknown option $1" ;;
  esac
done
command -v xcodegen >/dev/null || die "brew install xcodegen"
command -v corepack >/dev/null || die "install Node 24 (corepack)"
out="$root/apple/build/mac-check-$(date -u +%Y%m%d%H%M)"
mkdir -p "$out"
pn() { (cd "$root/frontend" && corepack pnpm "$@"); }
step() { printf '\n=== %s ===\n' "$*"; }
xcodebuild -version

step "1. SocialHubKit tests"
swift test --package-path apple/SocialHubKit 2>&1 | tee "$out/kit.log" | tail -5

step "2. fixtures match the web"
pn install --frozen-lockfile >/dev/null
(cd frontend && node scripts/export-apple-fixtures.mjs --check)

if (( ! quick )); then
  step "3. web reference"
  pn exec playwright install chromium >/dev/null
  (cd frontend && VITE_SOCIALHUB_TEST=1 corepack pnpm dev > "$out/vite.log" 2>&1) &
  vite=$!
  trap 'kill "$vite" 2>/dev/null || true' EXIT
  for _ in $(seq 1 60); do curl -fs http://127.0.0.1:5187/ >/dev/null && break; sleep 1; done
  (cd frontend && node scripts/apple-reference.mjs --out "$out/web")
fi

step "4. generate + build for testing"
"$root/apple/scripts/build-signal-import.sh"
xcodegen generate --spec apple/project.yml
list="$(xcrun simctl list devices available)"
uuid() { sed -E 's/^ +(.*) \(([0-9A-F-]{36})\).*/\2/'; }
phone="$(grep -E '^\s+iPhone 17 \(' <<<"$list" | head -1 | uuid)"
pad="$(grep -E '^\s+iPad Air 11-inch' <<<"$list" | head -1 | uuid)"
[[ -n "$pad" ]] || pad="$(grep -E '^\s+iPad' <<<"$list" | head -1 | uuid)"
[[ -n "$phone" && -n "$pad" ]] || die "need an iPhone 17 and an iPad simulator (Xcode > Settings > Components)"
for id in $phone $pad; do
  xcrun simctl boot "$id" 2>/dev/null || true
  xcrun simctl status_bar "$id" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 || true
done
set -o pipefail
xcodebuild build-for-testing -project apple/SocialHub.xcodeproj -scheme SocialHub_iOS \
  -destination "id=$phone" -derivedDataPath "$out/dd" CODE_SIGNING_ALLOWED=NO 2>&1 \
  | tee "$out/build.log" | grep -E "error:|BUILD" || true
grep -q "TEST BUILD SUCCEEDED\|BUILD SUCCEEDED" "$out/build.log" || { grep -E "error:" "$out/build.log" | sort -u | head -80; die "iOS build failed"; }

status=0
if (( ! quick )); then
  ui_tests() { # $1: result bundle name, rest: extra xcodebuild args
    local name="$1"; shift
    xcodebuild test-without-building -project apple/SocialHub.xcodeproj -scheme SocialHub_iOS \
      -destination "id=$phone" -destination "id=$pad" -skip-testing:SocialHubUITests/ProofWalkthroughUITests \
      -derivedDataPath "$out/dd" -resultBundlePath "$out/$name.xcresult" "$@" 2>&1 \
      | tee "$out/$name.log" | grep -E "Test Case .*(passed|failed)|error:|TEST (EXECUTE )?(SUCCEEDED|FAILED)" | tail -150
    grep -Eq "TEST (EXECUTE )?SUCCEEDED" "$out/$name.log"
  }
  step "5. UI tests (iPhone + iPad)"
  ui_tests UITests || status=1
  if [[ "$media" == none ]]; then
    step "5b. UI tests, media-off mode"
    # The app reads SOCIALHUB_MEDIA from the test runner environment (TEST_RUNNER_ prefix).
    TEST_RUNNER_SOCIALHUB_MEDIA=none ui_tests UITests-media-none || status=1
  fi

  step "5c. walkthrough recording (proof)"
  mkdir -p "$out/proof"
  xcrun simctl io "$phone" recordVideo --codec=h264 --force "$out/proof/walkthrough-iphone.mp4" &
  recorder=$!
  sleep 2
  xcodebuild test-without-building -project apple/SocialHub.xcodeproj -scheme SocialHub_iOS \
    -destination "id=$phone" -only-testing:SocialHubUITests/ProofWalkthroughUITests \
    -derivedDataPath "$out/dd" -resultBundlePath "$out/Proof.xcresult" 2>&1 | grep -E "Test Case|error" | tail -20 || true
  kill -INT "$recorder"; wait "$recorder" || true
fi

step "6. macOS build"
xcodebuild build -project apple/SocialHub.xcodeproj -scheme SocialHub_macOS -destination 'platform=macOS' \
  -derivedDataPath "$out/dd-mac" CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=- 2>&1 \
  | tee "$out/build-mac.log" | grep -E "error:|BUILD" || true
grep -q "BUILD SUCCEEDED" "$out/build-mac.log" || { grep -E "error:" "$out/build-mac.log" | sort -u | head -80; status=1; }

if (( ! quick )); then
  step "6b. macOS UI tests"
  xcodebuild test -project apple/SocialHub.xcodeproj -scheme SocialHub_macOS -destination 'platform=macOS' \
    -derivedDataPath "$out/dd-mac" -resultBundlePath "$out/MacUITests.xcresult" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=- 2>&1 \
    | tee "$out/mac-tests.log" | grep -E "Test Case|error:|TEST (EXECUTE )?(SUCCEEDED|FAILED)" || true
  grep -Eq "TEST (EXECUTE )?SUCCEEDED" "$out/mac-tests.log" || status=1

  step "7. screenshots + native vs web comparison (report-only)"
  mkdir -p "$out/screens"
  [[ -d "$out/UITests.xcresult" ]] && xcrun xcresulttool export attachments --path "$out/UITests.xcresult" --output-path "$out/screens" || true
  [[ -d "$out/MacUITests.xcresult" ]] && xcrun xcresulttool export attachments --path "$out/MacUITests.xcresult" --output-path "$out/screens/mac" || true
  (cd frontend && node scripts/compare-apple-screenshots.mjs --web "$out/web" --native "$out/screens" --out "$out/compare") || true
  [[ -f "$out/compare/summary.md" ]] && cat "$out/compare/summary.md"
  find ~/Library/Logs/DiagnosticReports -name 'SocialHub*' -newer apple/project.yml -exec cp {} "$out/" \; 2>/dev/null || true
fi

echo
echo "mac-check $([[ $status -eq 0 ]] && echo passed || echo FAILED) $(git rev-parse --short HEAD) → $out"
exit "$status"
