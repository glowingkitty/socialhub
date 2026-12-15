#!/usr/bin/env bash
# Run from a dedicated Mac checkout or scratch directory under the shared Xcode lock.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
app="${SUMMARY_BENCH_APP:-build/Build/Products/Release-iphoneos/SummaryBench.app}"
bundle=dev.socialhub.summarybench
candidate="${1:?pass a candidate name from candidates.tsv}"
mkdir -p results
awk -F '\t' -v id="$candidate" '$1==id { found=1 } END { exit !found }' candidates.tsv


device_list="$(mktemp)"
phone=""
tablet=""
cleanup() {
    local original=$? device
    for device in "$phone" "$tablet"; do
        [[ -n "$device" ]] || continue
        if ! xcrun devicectl device uninstall app --timeout 45 --quiet --device "$device" "$bundle"; then
            printf 'Benchmark app removal could not be confirmed.\n' >&2
            original=1
        fi
    done
    rm -f "$device_list"
    exit "$original"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
xcrun devicectl list devices --json-output "$device_list" >/dev/null
device_count="$(plutil -extract result.devices raw -expect array "$device_list")"
device_of_type() {
    local expected="$1" index actual
    for (( index=0; index<device_count; index++ )); do
        actual="$(plutil -extract "result.devices.$index.hardwareProperties.productType" raw "$device_list")"
        if [[ "$actual" == "$expected" ]]; then
            plutil -extract "result.devices.$index.identifier" raw "$device_list"
            return
        fi
    done
    printf 'Missing paired device type %s\n' "$expected" >&2
    return 1
}
selection="${2:-both}"
[[ "$selection" == both || "$selection" == iphone13pro || "$selection" == ipad-a16 ]] || exit 2
status=0
install() {
    local product="$1" label="$2" device
    device="$(device_of_type "$product")" || return 1
    printf 'Installing benchmark on %s\n' "$label" >&2
    xcrun devicectl device install app --timeout 45 --quiet --device "$device" "$app" >&2 || return 1
    printf '%s\n' "$device"
}
if [[ "$selection" != ipad-a16 ]]; then
    phone="$(install iPhone14,2 iphone13pro)" || status=1
fi
if [[ "$selection" != iphone13pro ]]; then
    tablet="$(install iPad15,7 ipad-a16)" || status=1
fi
[[ -n "$phone" || -n "$tablet" ]] || exit 1

run_device() {
    local label="$1" device="$2" fixture run_id output launch_log recorded attempt limit status=0
    local container=(--device "$device" --domain-type appDataContainer --domain-identifier "$bundle")
    if [[ -n "${SUMMARY_BENCH_PREFETCHED_WEIGHTS:-}" ]]; then
        local digest expected actual seed
        read -r expected digest < <(awk -F '\t' -v id="$candidate" '$1==id { print $4, $5 }' candidates.tsv)
        actual="$(shasum -a 256 "$SUMMARY_BENCH_PREFETCHED_WEIGHTS" | awk '{ print $1 }')"
        if [[ "$actual" != "$digest" || "$(stat -f %z "$SUMMARY_BENCH_PREFETCHED_WEIGHTS")" != "$expected" ]]; then
            printf 'Prefetched benchmark file differs from its manifest.\n' >&2
            return 1
        fi
        seed="$(mktemp -d "$PWD/results/seed.XXXXXX")"
        ln "$SUMMARY_BENCH_PREFETCHED_WEIGHTS" "$seed/$digest.gguf.partial"
        if ! xcrun devicectl device copy to --timeout 360 --quiet "${container[@]}" \
            --source "$seed" --destination Library/Caches/BenchmarkWeights; then
            rm -f "$seed/$digest.gguf.partial"
            rmdir "$seed"
            return 1
        fi
        rm -f "$seed/$digest.gguf.partial"
        rmdir "$seed"
    fi
    for fixture in en-short de-short en-long de-long en-call de-call; do
        run_id="$(uuidgen)"
        output="results/$label-$candidate-$fixture.json"
        if ! launch_log="$(xcrun devicectl device process launch --timeout 25 --quiet --terminate-existing \
            --device "$device" "$bundle" --fixture "$candidate" "$fixture" "$run_id" 2>&1)"; then
            printf '%s\n' "$launch_log" >&2
            if [[ "$launch_log" == *"FBSOpenApplicationErrorDomain error 7"* ||
                  "$launch_log" == *"reason: Locked"* ]]; then
                printf '%s is locked. No model result was measured.\n' "$label" >&2
                return 77
            fi
            printf '%s %s %s launch failed\n' "$label" "$candidate" "$fixture" >&2
            status=1
            continue
        fi
        recorded=0
        limit=24
        if [[ "$fixture" == en-short ]]; then limit=180; fi
        for (( attempt=0; attempt<limit; attempt++ )); do
            if xcrun devicectl device copy from --timeout 8 --quiet "${container[@]}" \
                --source "Documents/result-$run_id.json" --destination "$output" >/dev/null 2>&1; then
                recorded=1
                if ! plutil -extract result.elapsedSeconds raw "$output" >/dev/null 2>&1; then
                    printf '%s %s %s reported an inference error\n' "$label" "$candidate" "$fixture" >&2
                    status=1
                else
                    printf '%s %s %s collected\n' "$label" "$candidate" "$fixture"
                fi
                xcrun devicectl device copy from --timeout 8 --quiet "${container[@]}" \
                    --source "Documents/result-$run_id.png" --destination "${output%.json}.png" >/dev/null 2>&1 || true
                break
            fi
            sleep 4
        done
        if (( ! recorded )); then
            printf '%s %s %s produced no result\n' "$label" "$candidate" "$fixture" >&2
            status=1
        fi
    done
    return "$status"
}

jobs=()
if [[ -n "$phone" ]]; then
    run_device iphone13pro "$phone" &
    jobs+=("$!")
fi
if [[ -n "$tablet" ]]; then
    run_device ipad-a16 "$tablet" &
    jobs+=("$!")
fi
for job in "${jobs[@]}"; do
    if wait "$job"; then
        continue
    else
        result=$?
        if (( status != 77 )); then status="$result"; fi
    fi
done
exit "$status"
