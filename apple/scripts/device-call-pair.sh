#!/usr/bin/env bash
# Two-device call check on the build Mac (owner, 12 Dec 2026): a real call through staging between
# a cabled iPhone or iPad and another cabled device or this Mac's app. Runs ON THE MAC, in the
# SocialHub checkout at the commit to check, under the machine's Xcode lock; development signing.
#
#   apple/scripts/device-call-pair.sh --caller <device udid|mac> --callee <device udid|mac> [--answer lockscreen]
#
# --answer lockscreen: the callee (an iPhone or iPad) locks itself and answers on the lock screen
# through CallKit; both sides check that audio flows both ways.
#
# Env (from the operator's private env file, never in git): SH_CALL_PAIR_PASSWORD for the staging
# fixture pair (`staging_call_pair seed`: call-device-a/b@example.org), DEVELOPMENT_TEAM, and
# ASC_KEY_PATH / ASC_KEY_ID / ASC_ISSUER_ID for signing.
# The caller signs in as call-device-a, the callee as call-device-b
# (apple/SocialHubUITests/LiveCallPairUITests.swift). Result bundles (screenshots of each step)
# land in apple/build/call-pair/<time>/; they hold no credentials (the env is passed to the test
# runner only) but stay on the Mac. Final line: "CALL-PAIR passed|failed <caller>→<callee>".
#
# Blocked for now (13 Dec 2026): the build Mac's xcodebuild guard refuses build-for-testing/test
# outside the shared typed physical-device transport, which serves one cabled device and another
# project only. This runner needs that transport extended (two roles, this app's bundle and
# LiveCallPairUITests) before it can run; it must not call /usr/bin/xcodebuild around the guard.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=apple/scripts/mac-env.sh
source "$root/apple/scripts/mac-env.sh"

caller="" callee="" answer=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --caller) caller="$2"; shift 2 ;;
    --callee) callee="$2"; shift 2 ;;
    --answer) answer="$2"; shift 2 ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) echo "device-call-pair: unknown argument $1" >&2; exit 2 ;;
  esac
done
[[ -n "$caller" && -n "$callee" && "$caller" != "$callee" ]] || { echo "device-call-pair: give two different --caller and --callee" >&2; exit 2; }
[[ -n "${SH_CALL_PAIR_PASSWORD:-}" ]] || { echo "device-call-pair: SH_CALL_PAIR_PASSWORD is missing" >&2; exit 2; }

if [[ -z "${SOCIALHUB_XCODE_LOCK_HELD:-}" ]]; then
  mac_xcode_lock "$0" --caller "$caller" --callee "$callee" ${answer:+--answer "$answer"}
fi

cd "$root"
# Room to build (the same safe cleanup the TestFlight release runs under the lock).
apple/scripts/mac-free-space.sh --target-gb 30 --minimum-gb 12 || { echo "CALL-PAIR failed(disk) ${caller}→${callee}"; exit 1; }
mac_ensure_xcodegen
# The core must match this commit (a stale copy links but breaks at runtime).
apple/scripts/build-core.sh > "$root/apple/build/call-pair-core.log" 2>&1 || { tail -n 20 "$root/apple/build/call-pair-core.log" >&2; echo "CALL-PAIR failed(core) ${caller}→${callee}"; exit 1; }
(cd apple && xcodegen generate --quiet)
out="apple/build/call-pair/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$out"
api="https://socialhub-api.glowingkitty.com/api"
team=(); [[ -n "${DEVELOPMENT_TEAM:-}" ]] && team=(DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM")
# Signing through the App Store Connect key, as the TestFlight release does (no Xcode account login needed).
auth=(); [[ -n "${ASC_KEY_PATH:-}" ]] && auth=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

scheme_for() { [[ "$1" == mac ]] && echo SocialHub_macOS || echo SocialHub_iOS; }
destination_for() { [[ "$1" == mac ]] && echo "platform=macOS" || echo "id=$1"; }
only_for() { [[ "$1" == mac ]] && echo SocialHubMacUITests/LiveCallPairUITests || echo SocialHubUITests/LiveCallPairUITests; }

build() { # $1 device
  local scheme destination
  scheme="$(scheme_for "$1")"; destination="$(destination_for "$1")"
  xcodebuild build-for-testing -project apple/SocialHub.xcodeproj -scheme "$scheme" -destination "$destination" \
    -derivedDataPath "apple/build/call-pair/derived-$scheme" -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} \
    SOCIALHUB_API_URL="$api" "${team[@]}" > "$out/build-$scheme.log" 2>&1 \
    || { tail -n 30 "$out/build-$scheme.log" >&2; echo "CALL-PAIR failed(build $scheme) ${caller}→${callee}"; exit 1; }
}
run() { # $1 device, $2 role, $3 email, $4 peer name
  local scheme destination
  scheme="$(scheme_for "$1")"; destination="$(destination_for "$1")"
  TEST_RUNNER_SH_CALL_PAIR_ROLE="$2" TEST_RUNNER_SH_CALL_PAIR_EMAIL="$3" TEST_RUNNER_SH_CALL_PAIR_ANSWER="$answer" \
  TEST_RUNNER_SH_CALL_PAIR_PASSWORD="$SH_CALL_PAIR_PASSWORD" TEST_RUNNER_SH_CALL_PAIR_PEER_NAME="$4" \
    xcodebuild test-without-building -project apple/SocialHub.xcodeproj -scheme "$scheme" -destination "$destination" \
    -derivedDataPath "apple/build/call-pair/derived-$scheme" -only-testing:"$(only_for "$1")" \
    -resultBundlePath "$out/$2.xcresult" > "$out/$2.log" 2>&1
}

build "$caller"
[[ "$(scheme_for "$caller")" == "$(scheme_for "$callee")" ]] || build "$callee"
# The callee first: it signs in and waits to ring; the caller waits for it before it calls.
run "$callee" callee call-device-b@example.org "Call Device A" & callee_pid=$!
sleep 5
run "$caller" caller call-device-a@example.org "Call Device B" & caller_pid=$!
status=0
wait "$caller_pid" || status=1
wait "$callee_pid" || status=1
for role in caller callee; do
  grep -E "Test Case .* (passed|failed)|error: -\[|XCTAssert" "$out/$role.log" | tail -n 8 | sed "s/^/$role: /"
done
(( status == 0 )) && echo "CALL-PAIR passed ${caller}→${callee} $out" || echo "CALL-PAIR failed ${caller}→${callee} $out"
exit "$status"
