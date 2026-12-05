#!/usr/bin/env bash
# Main-thread hangs of Events and Spaces, measured on the build Mac in a simulator (or, with
# --device <udid>, on a cabled device): a Release build driven by PerfHangUITests, stalls from
# HangMonitor, grouped by step. Takes the Mac's Xcode lock.
#   apple/scripts/perf-hangs.sh [--sim <name>] [--device <udid>] [--out <dir>] [--trace]
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
source apple/scripts/mac-env.sh
mac_xcode_lock "$root/apple/scripts/perf-hangs.sh" "$@"
sim="iPhone 17" device="" out="$root/apple/build/perf" trace=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --sim) sim="$2"; shift ;;
    --device) device="$2"; shift ;;
    --out) out="$2"; shift ;;
    --trace) trace=1 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
mkdir -p "$out"
trap 'rm -rf "$out/dd"' EXIT # several GB on a small disk; results and logs stay
mac_ensure_xcodegen
xcodegen generate --spec apple/project.yml >/dev/null
if [[ -n "$device" ]]; then
  destination="id=$device"
  signing=(-allowProvisioningUpdates "DEVELOPMENT_TEAM=${DEVELOPMENT_TEAM:?}")
else
  udid="$(xcrun simctl list devices available | grep -F "    $sim (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')"
  [[ -n "$udid" ]] || { echo "no simulator named $sim" >&2; exit 1; }
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" >/dev/null
  destination="id=$udid"
  signing=(CODE_SIGNING_ALLOWED=NO)
fi
build=(xcodebuild -project apple/SocialHub.xcodeproj -scheme SocialHub_iOS -configuration Release
  -destination "$destination" -derivedDataPath "$out/dd" "${signing[@]}")
"${build[@]}" build-for-testing >"$out/build.log" 2>&1 || { grep -m10 'error:' "$out/build.log"; exit 1; }
if (( trace )); then
  rm -rf "$out/run.trace" # xctrace refuses to overwrite a trace
  xcrun xctrace record --template 'Time Profiler' --device "${device:-$udid}" --all-processes \
    --time-limit 240s --output "$out/run.trace" >"$out/xctrace.log" 2>&1 &
  tracer=$!
fi
TEST_RUNNER_SH_PERF_UI_TESTS=1 "${build[@]}" test-without-building -only-testing:SocialHubUITests/PerfHangUITests \
  >"$out/test.log" 2>&1 || echo "the UI test reported failures (see $out/test.log)"
if (( trace )); then
  # xctrace can hang while saving an --all-processes trace; don't hold the Xcode lock for it.
  for _ in $(seq 1 72); do kill -0 "$tracer" 2>/dev/null || break; sleep 5; done
  kill -INT "$tracer" 2>/dev/null && { sleep 60; kill -9 "$tracer" 2>/dev/null || true; }
  wait "$tracer" || echo "xctrace failed (see $out/xctrace.log)"
fi
if [[ -n "$device" ]]; then
  xcrun devicectl device copy from --device "$device" --domain-type appDataContainer --domain-identifier dev.socialhub.app \
    --source Documents/hangs.log --destination "$out/hangs.log" >/dev/null
else
  cp "$(xcrun simctl get_app_container "$udid" dev.socialhub.app data)/Documents/hangs.log" "$out/hangs.log"
fi
grep -E '^PERF ' "$out/test.log" >"$out/steps.log" || { echo "no steps ran"; tail -20 "$out/test.log"; exit 1; }
awk 'FNR==NR { n++; name[n]=$2; at[n]=$3; next }
     { step="launch"; for (i=1;i<=n;i++) if ($1>=at[i]) step=name[i]
       count[step]++; total[step]+=$2; if ($2>max[step]) max[step]=$2; if ($2>100) over[step]++ }
     END { printf "%-16s %6s %6s %8s %8s\n","step",">50ms",">100ms","max_ms","total_ms"
           printf "%-16s %6d %6d %8d %8d\n","launch",count["launch"],over["launch"],max["launch"],total["launch"]
           for (i=1;i<=n;i++) printf "%-16s %6d %6d %8d %8d\n",name[i],count[name[i]],over[name[i]],max[name[i]],total[name[i]] }' \
  "$out/steps.log" "$out/hangs.log" | tee "$out/summary.txt"
