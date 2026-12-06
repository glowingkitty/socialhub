#!/usr/bin/env bash
# Apple Watch simulator check on Marco's Mac (owner rule, 5 Dec 2026: Apple checks run in the
# Simulator on the build Mac only, under its Xcode lock; no real devices). From the dev server:
#
#   scripts/apple-watch-check.sh [--only-testing SocialHubWatchUITests/WatchNavigationTests/testX]…
#                                [--sizes "41 49"] [--build-only]
#
# 1. refuses unless local HEAD is pushed to origin/main (the Mac builds only pushed commits);
# 2. under the Mac's Xcode lock: moves the Mac checkout to that commit (local Mac changes saved
#    on backup/<time> first), frees disk space automatically when below 30 GiB
#    (apple/scripts/mac-free-space.sh), reuses the last verified Rust XCFramework when the core
#    sources are unchanged (else apple/scripts/build-core.sh), runs xcodegen and builds the
#    watch app and its UI tests for the watchOS Simulator (unsigned);
# 3. runs the watch UI tests on a 41 mm and a 49 mm simulator (the 41 mm one is created once as
#    "SocialHub Watch 41mm" from the newest 41 mm device type), recording each screen;
# 4. copies the named screenshots, the recordings and the logs back to
#    .local/apple-watch-check/<UTC time>/{41mm,49mm}/.
# The config is the TestFlight one (~/.config/socialhub/apple-remote.env); nothing is printed.
# A busy Mac is not broken: the run waits for the lock (up to 2 h).
# shellcheck disable=SC2016
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
say() { printf '[watch-check] %s\n' "$*"; }
die() { printf '[watch-check] FAILED: %s\n' "$*" >&2; exit 1; }

config="${SOCIALHUB_APPLE_REMOTE_ENV:-$HOME/.config/socialhub/apple-remote.env}"
only=() sizes="41 49" build_only=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --only-testing) only+=("${2:?--only-testing needs a test id}"); shift ;;
    --sizes) sizes="${2:?--sizes needs a list}"; shift ;;
    --build-only) build_only=1 ;;
    -h|--help) sed -n '2,21p' "$0"; exit 0 ;;
    *) die "unknown option $1" ;;
  esac
  shift
done
[[ -r "$config" ]] || die "no config at $config"
# shellcheck disable=SC1090
source "$config"
for key in SSH_TARGET MAC_REPO SOCIALHUB_MAC_XCODE_LOCK; do [[ -n "${!key:-}" ]] || die "$key is not set in $config"; done
ssh_opts=(-o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=30 -o ServerAliveCountMax=20)

git fetch --quiet origin main
sha="$(git rev-parse HEAD)"
git merge-base --is-ancestor "$sha" origin/main || die "local HEAD ${sha:0:12} is not on origin/main: push it first"
ssh "${ssh_opts[@]}" "$SSH_TARGET" true 2>/dev/null \
  || die "the Mac is offline or asleep. Marco: wake the Mac and check that Tailscale is connected, then rerun"
stamp="$(date -u +%Y%m%d-%H%M%S)"
local_out="$root/.local/apple-watch-check/$stamp"
mkdir -p "$local_out"
say "commit ${sha:0:12}; waiting for the Mac's Xcode lock if another Apple run is going; log: $local_out/run.log"

set +e
{
  printf 'export PATH="$HOME/.cargo/bin:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"\n'
  [[ -n "${DEVELOPER_DIR:-}" ]] && printf 'export DEVELOPER_DIR=%q\n' "$DEVELOPER_DIR"
  printf '[[ -n "${DEVELOPER_DIR:-}" ]] || export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer\n'
  printf 'cd %q\nsha=%q\nstamp=%q\nsizes=%q\nbuild_only=%q\n' "$MAC_REPO" "$sha" "$stamp" "$sizes" "$build_only"
  printf 'only=('; for t in "${only[@]+"${only[@]}"}"; do printf ' %q' "$t"; done; printf ' )\n'
  cat <<'MAC'
set -euo pipefail
export SOCIALHUB_XCODE_LOCK_HELD=1
# --- checkout ---
git fetch --quiet origin
generated=(':(exclude)apple/SocialHub/Info.plist' ':(exclude)apple/SocialHub/Info-macOS.plist')
if [[ -n "$(git status --porcelain -- . "${generated[@]}")" ]]; then
  backup="backup/$(date -u +%Y%m%d-%H%M%S)"
  git checkout -q -b "$backup"; git add -A -- .
  git -c user.name="SocialHub watch check" -c user.email="release@localhost" commit -q --no-verify -m "Local Mac changes saved before the watch check ${sha:0:12}"
  echo "[mac] saved local changes on branch $backup"
fi
git checkout -q --detach "$sha"
out="apple/build/watch-check-$stamp"; mkdir -p "$out"
echo "[mac] checkout at ${sha:0:12}; output $out"
# --- reusable Rust core ---
keep=""
for prior in apple/build/testflight-*; do
  [[ -f "$prior/source-commit" ]] || continue
  original="$(<"$prior/source-commit")"
  if git diff --quiet "$original" "$sha" -- Cargo.toml Cargo.lock rust-toolchain.toml apple/CoreHeaders apple/SignalImportHeaders \
      apple/scripts/build-core.sh crates ':(exclude)crates/socialhub-server' ':(exclude)crates/socialhub-cli' ':(exclude)crates/socialhub-tui' 2>/dev/null; then
    keep="${prior##*testflight-}"
  fi
done
# --- disk space (automatic; never a question for Marco) ---
free_gb="$(df -g "$HOME" | awk 'NR==2 {print $4}')"
if (( free_gb < 30 )); then
  echo "[mac] only ${free_gb} GiB free: running the safe disk cleanup"
  SOCIALHUB_KEEP_TESTFLIGHT_BUILD="$keep" SOCIALHUB_CURRENT_RUN_DIR="$PWD/$out" apple/scripts/mac-free-space.sh --target-gb 40 --minimum-gb 10 | tee "$out/free-space.log" || true
fi
core=apple/build/core/SocialHubCore.xcframework
if [[ -n "$keep" && -d "$core/watchos-arm64-simulator" ]]; then
  echo "[mac] reusing the Rust core verified for build $keep (core sources unchanged)"
else
  echo "[mac] building the Rust core (apple/scripts/build-core.sh)"
  apple/scripts/build-core.sh > "$out/rust-core.log" 2>&1 || { tail -30 "$out/rust-core.log"; exit 1; }
fi
# shellcheck source=apple/scripts/mac-env.sh
source apple/scripts/mac-env.sh
mac_ensure_xcodegen
(cd apple && xcodegen generate --spec project.yml --quiet)
dd="$out/dd"
echo "[mac] build-for-testing (watchOS Simulator)"
if ! xcodebuild build-for-testing -project apple/SocialHub.xcodeproj -scheme SocialHubWatch \
    -destination 'generic/platform=watchOS Simulator' -derivedDataPath "$dd" CODE_SIGNING_ALLOWED=NO \
    -IDEBuildingContinueBuildingAfterErrors=YES SWIFT_COMPILATION_MODE=wholemodule \
    > "$out/build.log" 2>&1; then
  grep -E 'error:|\*\* BUILD FAILED' "$out/build.log" | sort -u | head -150
  rm -rf "$dd"
  exit 2
fi
echo "[mac] build succeeded"
(( build_only )) && { rm -rf "$dd"; exit 0; }
# --- simulators ---
udid_for() {
  local size="$1" id=""
  case "$size" in
    49) id="$(xcrun simctl list devices available | grep -E 'Apple Watch Ultra[^(]*\(49mm\) \(' | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')" ;;
    41)
      id="$(xcrun simctl list devices available | grep -E 'SocialHub Watch 41mm \(' | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')"
      if [[ -z "$id" ]]; then
        local type runtime
        type="$(xcrun simctl list devicetypes | grep -E '\(41mm\)' | tail -1 | sed -E 's/.*\((com\.apple[^)]*)\).*/\1/')"
        runtime="$(xcrun simctl list runtimes | grep -E '^watchOS' | tail -1 | sed -E 's/.* - (com\.apple[^ ]*).*/\1/')"
        [[ -n "$type" && -n "$runtime" ]] && id="$(xcrun simctl create 'SocialHub Watch 41mm' "$type" "$runtime" 2>/dev/null || true)"
      fi ;;
    *) id="$(xcrun simctl list devices available | grep -E "Apple Watch.*\(${size}mm\) \(" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')" ;;
  esac
  printf '%s' "$id"
}
filters=()
for t in "${only[@]+"${only[@]}"}"; do filters+=("-only-testing:$t"); done
status=0
for size in $sizes; do
  udid="$(udid_for "$size")"
  [[ -n "$udid" ]] || { echo "[mac] no ${size} mm watch simulator"; status=3; continue; }
  name="$(xcrun simctl list devices | grep "$udid" | sed -E 's/^ *//; s/ \(.*//')"
  echo "[mac] ${size} mm: $name"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null 2>&1 || true
  xcrun simctl status_bar "$udid" override --time 9:55 2>/dev/null || true
  mkdir -p "$out/${size}mm"
  xcrun simctl io "$udid" recordVideo --codec=h264 --force "$out/${size}mm/check.mp4" > /dev/null 2>&1 & rec=$!
  set +e
  xcodebuild test-without-building -project apple/SocialHub.xcodeproj -scheme SocialHubWatch -destination "id=$udid" \
    -derivedDataPath "$dd" -resultBundlePath "$out/${size}mm/Watch.xcresult" "${filters[@]+"${filters[@]}"}" \
    > "$out/${size}mm/test.log" 2>&1
  result=$?
  set -e
  kill -INT "$rec" 2>/dev/null || true; wait "$rec" 2>/dev/null || true
  grep -E "Test Case .*(passed|failed)|error:|XCTAssert" "$out/${size}mm/test.log" | sed -E 's/^.*Test Case/Test Case/' | head -60 || true
  xcrun xcresulttool export attachments --path "$out/${size}mm/Watch.xcresult" --output-path "$out/${size}mm/screens" >/dev/null 2>&1 || true
  (( result == 0 )) || status=4
  echo "[mac] ${size} mm: tests $( ((result == 0)) && echo passed || echo failed)"
  xcrun simctl shutdown "$udid" 2>/dev/null || true
done
# The build products and result bundles are several GB; screens and logs stay for the copy-back.
rm -rf "$dd" "$out"/*/Watch.xcresult
exit "$status"
MAC
} | timeout --kill-after=60 180m ssh "${ssh_opts[@]}" "$SSH_TARGET" "lockf -k -t 7200 $(printf %q "$SOCIALHUB_MAC_XCODE_LOCK") /bin/bash -s" 2>&1 | tee "$local_out/run.log"
status=${PIPESTATUS[1]}
set -e
# Copy the small results back (screens, recordings, logs; no build products or result bundles).
printf 'cd %q && d=apple/build/watch-check-%s && [[ -d "$d" ]] && COPYFILE_DISABLE=1 tar -C "$d" --exclude dd --exclude "*.xcresult" -cf - .\n' \
  "$MAC_REPO" "$stamp" | ssh "${ssh_opts[@]}" "$SSH_TARGET" /bin/bash -s 2>/dev/null | tar -xf - -C "$local_out" 2>/dev/null \
  && say "results: $local_out" || say "could not copy the results back"
case "$status" in
  0) say "passed on the watch simulators, commit ${sha:0:12}" ;;
  2) die "the watch app does not build (errors above; $local_out/build.log)" ;;
  *) die "the watch check failed (exit $status); see $local_out" ;;
esac
