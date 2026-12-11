#!/usr/bin/env bash
# Free disk space on the Mac that builds the Apple apps, using only items that are safe to delete
# (owner rule, 27 Nov 2026: low disk space must never stop the Apple workflow).
#
#   apple/scripts/mac-free-space.sh [--target-gb 40] [--minimum-gb 10]
#                                 [--reclaim-purgeable] [--dry-run]
#
# Every item is measured with du first, then removed; each removal is logged with its size, and
# the free space before and after is printed. Categories run in this order and stop as soon as
# the target is reached (all run when it is not):
#   1. Xcode DerivedData (includes the module cache), Xcode and SwiftPM caches, and the
#      XcodeDistPipeline.* temp folders every archive export leaves behind (older than 1 hour)
#   2. Xcode Archives except the newest one per app and platform
#   3. device support folders for OS versions without an installed simulator runtime
#   4. tool caches through their own commands: Homebrew, npm, pnpm, pip; Cargo registry/git caches
#   5. rebuildable build output in the repositories and all their git worktrees: target,
#      node_modules, .vite and dist directories, and old apple/build/testflight-* / mac-check-*
#      run folders (the newest of each stays), ONLY when git reports them as ignored; build
#      products (dd, derived, rust) of other apple/build run folders and of ad-hoc simulator checks
#      (~/.socialhub-simulator/*/derived) idle for 6 hours, only under the Xcode lock. Below the
#      archive minimum, known DerivedData idle for 30 minutes can go after an open-file check.
#   6. git worktrees that are fully saved: no changes or untracked files, no stash for their
#      branch, every commit on a remote branch, not locked, not used by a running process and not
#      changed in the last 6 hours; removed with `git worktree remove` (never --force) + prune.
#      Anything uncertain is skipped and listed.
#   7. Unavailable simulator devices. If still below the minimum, remove idle, deletable runtime
#      images in least recently used order. Preserve active devices and the runtime versions
#      required by the selected Xcode's iOS and watchOS SDKs, even for device archives (only the
#      most recently used image of a runtime; older duplicate images of it can go).
#   8. With --reclaim-purgeable and still below the minimum, ask Time Machine to reclaim the
#      shortfall from local snapshots only after a newer destination backup has completed.
# Never touched: personal files, keychains, certificates,
# provisioning profiles, tracked files or any repository with unsaved work.
#
# Repositories (step 5, 6): SOCIALHUB_CLEANUP_REPOS (space-separated paths; default: this repo).
# An isolated check retry can set SOCIALHUB_RECLAIM_RETRY_PRODUCTS=1 with its own
# SOCIALHUB_CURRENT_RUN_DIR to reclaim transient products from its previous attempt.
# Runs under the machine-wide Xcode lock, so no build is using the files it removes; the release
# script calls it while already holding the lock.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
self="$root/apple/scripts/mac-free-space.sh"
# shellcheck source=apple/scripts/mac-env.sh
source "$root/apple/scripts/mac-env.sh"

target_gb=40 minimum_gb=10 reclaim_purgeable=0 dry=0
args=("$@")
while (( $# )); do
  case "$1" in
    --target-gb) target_gb="${2:?--target-gb needs a number}"; shift ;;
    --minimum-gb) minimum_gb="${2:?--minimum-gb needs a number}"; shift ;;
    --reclaim-purgeable) reclaim_purgeable=1 ;;
    --dry-run) dry=1 ;;
    *) echo "mac-free-space: unknown option $1" >&2; exit 1 ;;
  esac
  shift
done
[[ "$target_gb" =~ ^[1-9][0-9]*$ && "$minimum_gb" =~ ^[1-9][0-9]*$ ]] || {
  echo "mac-free-space: disk thresholds must be positive integers" >&2
  exit 1
}
(( target_gb >= minimum_gb )) || target_gb="$minimum_gb"
[[ "$(uname)" == Darwin ]] || { echo "mac-free-space: run this on the Mac" >&2; exit 1; }
mac_xcode_lock "$self" ${args[@]+"${args[@]}"}

log() { echo "[free-space] $*"; }
free_kb() { df -k "$HOME" | awk 'NR==2 {print $4}'; }
human() { awk -v k="$1" 'BEGIN { if (k >= 1048576) printf "%.1f GB", k/1048576; else printf "%.0f MB", k/1024 }'; }
size_kb() { du -sk "$1" 2>/dev/null | awk '{print $1}'; }
reached() { (( $(free_kb) >= target_gb * 1048576 )); }

# Running total in a file: removals also happen inside pipelines (subshells).
acc="$(mktemp)"
trap 'rm -f "$acc"' EXIT
count() { echo "$1" >> "$acc"; }
# remove PATH LABEL: measure, delete, log.
remove() {
  local path="$1" label="$2" kb
  [[ -e "$path" ]] || return 0
  kb="$(size_kb "$path")"; kb="${kb:-0}"
  if (( dry )); then
    log "would remove $(human "$kb")  $label  $path"
  else
    if rm -rf "$path"; then
      # Items under 1 MB are removed silently; they still count in the total.
      (( kb < 1024 )) || log "removed $(human "$kb")  $label  $path"
    else
      log "could not remove $path"
    fi
  fi
  count "$kb"
}
# tool_clean LABEL DIR COMMAND...: measure DIR, run the tool's own cleanup, log the difference.
tool_clean() {
  local label="$1" dir="$2"; shift 2
  [[ -n "$dir" && -d "$dir" ]] || return 0
  local before after
  before="$(size_kb "$dir")"; before="${before:-0}"
  if (( dry )); then log "would run: $* ($label cache $(human "$before"))"; return 0; fi
  "$@" >/dev/null 2>&1 || log "$label cleanup reported an error (continuing)"
  after="$(size_kb "$dir")"; after="${after:-0}"
  log "cleaned $(human $((before - after)))  $label cache ($*)"
  count $((before - after))
}

start_kb="$(free_kb)"
log "free before: $(human "$start_kb"); target $target_gb GB$( ((dry)) && echo " (dry run)")"
done_early() {
  if reached && (( ! dry )); then log "target reached"; summary; exit 0; fi
}
summary() {
  local end_kb removed_kb; end_kb="$(free_kb)"
  removed_kb="$(awk '{s += $1} END {print s + 0}' "$acc")"
  log "measured $(human "$removed_kb") of removed items (du; hard links and clones count more than once)"
  log "free before $(human "$start_kb"), after $(human "$end_kb"): $(human $((end_kb - start_kb))) freed"
}

# --- 1. Xcode build data and caches -------------------------------------------------------------
dev="$HOME/Library/Developer/Xcode"
if [[ -d "$dev/DerivedData" ]]; then
  for entry in "$dev/DerivedData"/*; do remove "$entry" "Xcode DerivedData"; done
fi
remove "$HOME/Library/Caches/com.apple.dt.Xcode" "Xcode cache"
remove "$HOME/Library/Caches/org.swift.swiftpm" "SwiftPM cache"
# Each -exportArchive leaves a ~660 MB XcodeDistPipeline.* folder in the user temp dir and macOS
# does not clear it while the Mac stays up (153 of them filled the disk on 5 Dec 2026).
tmp_dir="$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null || true)"
if [[ -n "$tmp_dir" && -d "$tmp_dir" ]]; then
  while IFS= read -r export_tmp; do remove "$export_tmp" "Xcode export temp folder"; done \
    < <(find "$tmp_dir" -maxdepth 1 -name 'XcodeDistPipeline.*' -mmin +60 2>/dev/null)
fi
done_early

# --- 2. old archives (keep the newest per app and platform) --------------------------------------
if [[ -d "$dev/Archives" ]]; then
  list="$(mktemp)"
  find "$dev/Archives" -maxdepth 2 -name '*.xcarchive' -type d 2>/dev/null | while IFS= read -r archive; do
    id="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleIdentifier' "$archive/Info.plist" 2>/dev/null || true)"
    app="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:ApplicationPath' "$archive/Info.plist" 2>/dev/null || true)"
    platform=""
    if [[ -n "$app" ]]; then
      for plist in "$archive/Products/$app/Info.plist" "$archive/Products/$app/Contents/Info.plist"; do
        [[ -f "$plist" ]] || continue
        platform="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleSupportedPlatforms:0' "$plist" 2>/dev/null || true)"
        [[ -z "$platform" ]] || break
      done
    fi
    [[ -n "$id" && -n "$platform" ]] || id="unknown:$archive"
    printf '%s\t%s:%s\t%s\n' "$(stat -f %m "$archive")" "$platform" "$id" "$archive"
  done | sort -rn > "$list"
  awk -F '\t' 'seen[$2]++' "$list" | cut -f3 | while IFS= read -r old; do remove "$old" "old Xcode archive"; done
  rm -f "$list"
  (( dry )) || find "$dev/Archives" -mindepth 1 -maxdepth 1 -type d -empty -delete 2>/dev/null || true
fi
done_early

# --- 3. device support for OS versions without an installed runtime -------------------------------
runtimes="$(xcrun simctl list runtimes 2>/dev/null | grep -oE '^[A-Za-z]+ [0-9]+\.[0-9]+' | awk '{print $2}' | sort -u || true)"
for support in "$dev/iOS DeviceSupport" "$dev/watchOS DeviceSupport" "$dev/tvOS DeviceSupport" "$dev/visionOS DeviceSupport"; do
  [[ -d "$support" ]] || continue
  for folder in "$support"/*; do
    [[ -d "$folder" ]] || continue
    version="$(basename "$folder" | grep -oE '[0-9]+\.[0-9]+' | head -1 || true)"
    if [[ -n "$version" && -n "$runtimes" ]] && ! grep -qx "$version" <<<"$runtimes"; then
      remove "$folder" "device support for an OS without an installed runtime"
    fi
  done
done
done_early

# --- 4. tool caches -------------------------------------------------------------------------------
if command -v brew >/dev/null; then
  tool_clean Homebrew "$(brew --cache 2>/dev/null)" brew cleanup -s --prune=all
fi
if command -v npm >/dev/null; then
  tool_clean npm "$HOME/.npm/_cacache" npm cache clean --force
fi
if command -v pnpm >/dev/null; then
  tool_clean pnpm "$(pnpm store path 2>/dev/null)" pnpm store prune
fi
for pip in pip3 pip; do
  if command -v "$pip" >/dev/null; then
    tool_clean pip "$("$pip" cache dir 2>/dev/null)" "$pip" cache purge
    break
  fi
done
# Cargo has no built-in cache cleanup; its registry and git caches are downloads it refetches.
remove "$HOME/.cargo/registry/cache" "Cargo registry cache"
remove "$HOME/.cargo/registry/src" "Cargo registry sources"
remove "$HOME/.cargo/git/checkouts" "Cargo git checkouts"
done_early

# True when nothing in the folder changed in the last 6 hours (stops at the first recent file).
idle() { [[ -z "$(find "$1" -mmin -360 -print -quit 2>/dev/null)" ]]; }

# At the archive minimum, reclaim only recognizable DerivedData sooner. The Xcode lock
# excludes concurrent jobs using it. The open-file check also protects ad-hoc processes.
derived_idle() {
  local products="$1" age=360 recent open_files
  if (( $(free_kb) < minimum_gb * 1048576 )) &&
     [[ -d "$products/Build" && -d "$products/ModuleCache.noindex" ]]; then
    age=30
  fi
  recent="$(find "$products" -mmin "-$age" -print -quit 2>/dev/null)" || return 1
  [[ -z "$recent" ]] || return 1
  open_files="$(lsof -Fn 2>/dev/null)" || return 1
  [[ -n "$open_files" ]] || return 1
  ! grep -Fxq "n$products" <<<"$open_files" &&
    ! grep -Fq "n$products/" <<<"$open_files"
}

# --- 5. rebuildable output in repositories and worktrees -----------------------------------------
repos="${SOCIALHUB_CLEANUP_REPOS:-$root}"
trees="$(mktemp)"
for repo in $repos; do
  [[ -d "$repo/.git" || -f "$repo/.git" ]] || { log "skip $repo (not a git repository)"; continue; }
  git -C "$repo" worktree list --porcelain 2>/dev/null | awk '/^worktree /{sub(/^worktree /,""); print}' >> "$trees"
done
sort -u "$trees" -o "$trees"
while IFS= read -r tree; do
  [[ -d "$tree" ]] || continue
  find "$tree" -maxdepth 6 \( -name .git -prune \) -o \
    -type d \( -name node_modules -o -name target -o -name .vite -o -name dist \) -print -prune 2>/dev/null |
    while IFS= read -r dir; do
      # Only what git ignores (never tracked or unsaved files).
      if git -C "$tree" check-ignore -q -- "${dir#"$tree"/}" 2>/dev/null; then
        remove "$dir" "ignored build output"
      fi
    done
  # DerivedData of hang measurements (apple/scripts/perf-hangs.sh --out <repo>/.local/perf-*); the
  # results and logs beside it stay.
  for dir in "$tree"/.local/perf-*/dd; do
    if [[ -d "$dir" ]] && git -C "$tree" check-ignore -q -- "${dir#"$tree"/}" 2>/dev/null; then
      remove "$dir" "hang measurement build"
    fi
  done
  # The completed XCFramework is the only one Xcode links into the apps. The loose
  # libraries and their Cargo build cache can be regenerated independently.
  for core_output in device simulator macos watch watch-simulator rust slices; do
    dir="$tree/apple/build/core/$core_output"
    if git -C "$tree" check-ignore -q -- "${dir#"$tree"/}" 2>/dev/null; then
      remove "$dir" "intermediate Apple Rust output"
    fi
  done
  # Per-run release and test folders (apple/build/testflight-<build>, mac-check-<time>,
  # watch-check-<time>): logs, archives, exports and DerivedData of finished runs. Keep the latest
  # of each kind and the inputs to a retry.
  for kind in testflight mac-check watch-check; do
    { ls -dt "$tree/apple/build/$kind-"* 2>/dev/null || true; } | tail -n +2 | while IFS= read -r dir; do
      if [[ "$dir" == "$root/apple/build/testflight-${SOCIALHUB_KEEP_TESTFLIGHT_BUILD:-}" ]]; then
        log "kept TestFlight retry inputs in $dir"
        continue
      fi
      if git -C "$tree" check-ignore -q -- "${dir#"$tree"/}" 2>/dev/null; then
        remove "$dir" "old $kind run folder"
      fi
    done
  done
  # The newest simulator-check folders keep their logs, screens and proof, but not their build
  # products (DerivedData `dd`, `dd-*`, about 5 GB each): this runs under the Xcode lock, so no
  # other check is building into them. The calling run's own folder is never touched.
  for kind in mac-check watch-check; do
    newest="$({ ls -dt "$tree/apple/build/$kind-"* 2>/dev/null || true; } | head -1)"
    [[ -n "$newest" && "$newest" != "${SOCIALHUB_CURRENT_RUN_DIR:-}" ]] || continue
    [[ "${SOCIALHUB_XCODE_LOCK_HELD:-}" == 1 ]] || continue
    for products in "$newest"/dd "$newest"/dd-*; do
      [[ -d "$products" ]] || continue
      if git -C "$tree" check-ignore -q -- "${products#"$tree"/}" 2>/dev/null; then
        remove "$products" "build products of the finished $kind run"
      fi
    done
  done
  # Build products of any other per-run folder under apple/build (ad-hoc review or check runs such
  # as apple/build/staging-review-<sha>): Xcode DerivedData (`dd`, `dd-*`, `derived`) and Rust
  # output (`rust`), when git ignores them and nothing in them changed for 6 hours. Logs, screens,
  # proof and XCFrameworks beside them stay. Only under the Xcode lock (no build is using them).
  if [[ "${SOCIALHUB_XCODE_LOCK_HELD:-}" == 1 ]]; then
    for products in "$tree"/apple/build/*-derived; do
      [[ -d "$products/Build" && -d "$products/ModuleCache.noindex" &&
          "$(cd "$products" && pwd -P)" == "$products" &&
          "$products" != "${SOCIALHUB_CURRENT_RUN_DIR:-}" ]] || continue
      git -C "$tree" check-ignore -q -- "${products#"$tree"/}" 2>/dev/null || continue
      derived_idle "$products" || { log "kept $products (recent or in use)"; continue; }
      remove "$products" "worktree Xcode DerivedData"
    done
    for products in "$tree"/apple/build/*/dd "$tree"/apple/build/*/dd-* "$tree"/apple/build/*/derived "$tree"/apple/build/*/rust; do
      [[ -d "$products" ]] || continue
      case "$products" in "$tree"/apple/build/core/*) continue ;; esac
      run="$(dirname "$products")"
      [[ "$run" != "${SOCIALHUB_CURRENT_RUN_DIR:-}" ]] || continue
      [[ "$(cd "$products" && pwd -P)" == "$products" ]] || continue
      git -C "$tree" check-ignore -q -- "${products#"$tree"/}" 2>/dev/null || continue
      derived_idle "$products" || { log "kept $products (recent or in use)"; continue; }
      remove "$products" "build products of an old run"
    done
    # A retry can rebuild its own intermediates. Keep the resolved packages, simulator
    # framework, logs and recordings so this doesn't repeat downloads or lose evidence.
    run="${SOCIALHUB_CURRENT_RUN_DIR:-}"
    if [[ "${SOCIALHUB_RECLAIM_RETRY_PRODUCTS:-}" == 1 && -d "$run" && ! -L "$run" && ! -L "$tree/apple/build" &&
          "$(dirname "$run")" == "$tree/apple/build" && "$run" != "$tree/apple/build/core" ]] &&
        (( $(free_kb) < minimum_gb * 1048576 )); then
      for products in "$run/rust" "$run/dd/Build" "$run/dd/ModuleCache.noindex"; do
        if [[ -d "$products" && ! -L "$products" && ! -L "$(dirname "$products")" ]] &&
            git -C "$tree" check-ignore -q -- "${products#"$tree"/}" 2>/dev/null; then
          remove "$products" "intermediate products of the requesting retry"
        fi
      done
    fi
  fi
done < "$trees"
# DerivedData of ad-hoc simulator checks (~/.socialhub-simulator/<check>/derived, beside the
# check's own worktree `src` and its `proof`): rebuildable, about 5 GB each. Removed when nothing in
# it changed for 6 hours and only under the Xcode lock; the worktree and proof stay.
if [[ "${SOCIALHUB_XCODE_LOCK_HELD:-}" == 1 ]]; then
  for products in "$HOME"/.socialhub-simulator/*/derived; do
    [[ -d "$products" ]] || continue
    idle "$products" || { log "kept $products (changed in the last 6 hours)"; continue; }
    remove "$products" "simulator check build products"
  done
  # The same ad-hoc checks can leave a complete, regenerable framework inside their
  # worktree. Keep any unsaved source, screenshots and logs in that worktree.
  for products in "$HOME"/.socialhub-simulator/*/src/apple/build/core/SocialHubCore.xcframework; do
    [[ -d "$products" && "$(cd "$products" && pwd -P)" == "$products" ]] || continue
    check_tree="${products%/apple/build/core/SocialHubCore.xcframework}"
    git -C "$check_tree" check-ignore -q -- apple/build/core/SocialHubCore.xcframework || continue
    idle "$products" || { log "kept $products (changed in the last 6 hours)"; continue; }
    remove "$products" "simulator check generated framework"
  done
fi
done_early

# --- 6. fully saved git worktrees ----------------------------------------------------------------
now="$(date +%s)"
busy="$(lsof -a -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' || true)"
for repo in $repos; do
  [[ -d "$repo/.git" ]] || continue
  main="$(git -C "$repo" rev-parse --show-toplevel)"
  git -C "$repo" worktree list --porcelain | awk '
    /^worktree /{ if (path != "") print path "\t" branch "\t" locked; path=substr($0, 10); branch="-"; locked=0 }
    /^branch /{ branch=substr($0, 8) }
    /^locked/{ locked=1 }
    END { if (path != "") print path "\t" branch "\t" locked }' |
  while IFS="$(printf '\t')" read -r wt branch locked; do
    [[ "$wt" == "$main" ]] && continue
    reason=""
    if [[ ! -d "$wt" ]]; then reason="missing (pruned below)"
    elif (( locked )); then reason="locked"
    elif [[ -n "$(git -C "$wt" status --porcelain 2>/dev/null)" ]]; then reason="uncommitted or untracked changes"
    elif [[ -n "$(git -C "$wt" rev-list HEAD --not --remotes 2>/dev/null | head -1)" ]]; then reason="commits not on any remote branch"
    elif [[ "$branch" != "-" ]] && git -C "$repo" stash list --format=%gs | grep -qE "^(WIP on|On) ${branch#refs/heads/}:"; then reason="has a stash"
    elif grep -qF "$wt" <<<"$busy"; then reason="a running process uses it"
    else
      gitdir="$(git -C "$wt" rev-parse --git-dir 2>/dev/null)"
      newest=0
      for f in "$gitdir/index" "$gitdir/HEAD" "$gitdir/logs/HEAD"; do
        [[ -e "$f" ]] && { m="$(stat -f %m "$f")"; (( m > newest )) && newest="$m"; }
      done
      (( now - newest < 6 * 3600 )) && reason="changed in the last 6 hours"
    fi
    if [[ -n "$reason" ]]; then log "kept worktree $wt ($reason)"; continue; fi
    kb="$(size_kb "$wt")"; kb="${kb:-0}"
    if (( dry )); then log "would remove $(human "$kb")  saved worktree  $wt"; count "$kb"; continue; fi
    if git -C "$repo" worktree remove "$wt" 2>/dev/null; then
      log "removed $(human "$kb")  saved worktree ($branch)  $wt"; count "$kb"
    else
      log "kept worktree $wt (git worktree remove refused)"
    fi
  done
  (( dry )) || git -C "$repo" worktree prune
done
rm -f "$trees"
done_early

# --- 7. unavailable devices and idle simulator runtimes ------------------------------------------
minimum_reached() { (( $(free_kb) >= minimum_gb * 1048576 )); }
if (( dry )); then
  log "would delete unavailable simulator devices"
else
  xcrun simctl delete unavailable || log "could not delete unavailable simulator devices"
fi

if ! minimum_reached && command -v jq >/dev/null; then
  # Xcode can require the matching runtime for a generic device archive too. Use the
  # SDK's major/minor so a patch release still protects its platform runtime.
  ios_sdk="$(xcrun --sdk iphoneos --show-sdk-version | cut -d. -f1,2)" || ios_sdk=""
  watch_sdk="$(xcrun --sdk watchos --show-sdk-version | cut -d. -f1,2)" || watch_sdk=""
  # Several images of one runtime (e.g. iOS 26.5 builds 23F73 and 23F77 after a reinstall): only
  # the most recently used image per runtime identifier is protected; the other copies are idle
  # duplicates (4 Dec 2026: a never-used 7.9 GB duplicate kept the Mac under the build minimum).
  newest_images="$(xcrun simctl runtime list -j | jq -r '
    to_entries | map(select(.value.runtimeIdentifier | type == "string"))
    | group_by(.value.runtimeIdentifier)[] | max_by(.value.lastUsedAt // "") | .key' 2>/dev/null)" || newest_images=""
  if images="$(xcrun simctl runtime list -j | jq -r '
    to_entries | map(select(.value.deletable == true and .value.state == "Ready"
      and (.value.runtimeIdentifier | type == "string")))
    | sort_by(.value.lastUsedAt // "") | .[]
    | [.key, .value.runtimeIdentifier, (.value.sizeBytes // 0),
       ((.value.version // "unknown") | split(".") | .[:2] | join("."))] | @tsv
  ')"; then
    while IFS=$'\t' read -r image runtime bytes version; do
      [[ -n "$image" ]] || continue
      minimum_reached && break
      case "$runtime" in
        com.apple.CoreSimulator.SimRuntime.iOS-*) sdk="$ios_sdk" ;;
        com.apple.CoreSimulator.SimRuntime.watchOS-*) sdk="$watch_sdk" ;;
        *) sdk="other" ;;
      esac
      duplicate=0
      if [[ -n "$newest_images" ]] && ! grep -qxF "$image" <<<"$newest_images"; then duplicate=1; fi
      if (( ! duplicate )) && [[ -z "$sdk" || "$version" == unknown || "$version" == "$sdk" ]]; then
        log "kept $runtime (required by the selected Xcode or version could not be checked)"
        continue
      fi
      if ! xcrun simctl list -j devices | jq -e --arg runtime "$runtime" '
        (.devices | type == "object") and all(.devices[$runtime][]?; .state == "Shutdown")
      ' >/dev/null; then
        log "kept $runtime (devices are active or their state could not be checked)"
        continue
      fi
      if (( dry )); then
        log "would remove idle $runtime ($(human "$((bytes / 1024))"))"
        continue
      fi
      if xcrun simctl runtime delete "$image"; then
        log "removed idle $runtime ($(human "$((bytes / 1024))"))"
        count "$((bytes / 1024))"
        # CoreSimulator and APFS can take a moment to return this space to the volume.
        for attempt in 1 2 3 4 5; do
          minimum_reached && break
          sleep 2
        done
      else
        log "could not remove $runtime"
      fi
    done <<< "$images"
  else
    log "could not list installed simulator runtime images"
  fi
fi

# --- 8. macOS-managed purgeable Time Machine space -----------------------------------------------
reclaim_local_snapshots() {
  local volume=/System/Volumes/Data local_snapshots newest backup status shortfall
  # Only operate on the volume whose free space the release checks.
  [[ "$(df -k "$HOME" | awk 'NR==2 {print $1}')" == "$(df -k "$volume" | awk 'NR==2 {print $1}')" ]] || return 0
  local_snapshots="$(tmutil listlocalsnapshots "$volume" 2>/dev/null)" || return 0
  newest="$(sed -nE 's/^com\.apple\.TimeMachine\.([0-9-]+)\.local$/\1/p' <<<"$local_snapshots" | sort | tail -1)"
  [[ "$newest" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}$ ]] || return 0
  backup="$(tmutil latestbackup 2>/dev/null)" || backup=""
  backup="${backup##*/}"
  backup="${backup%.backup}"
  status="$(tmutil status 2>/dev/null)" || status=""
  if [[ ! "$backup" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}$ ||
        ! "$backup" > "$newest" ]] || ! grep -Eq '^[[:space:]]*Running = 0;' <<<"$status"; then
    log "kept local Time Machine snapshots (a newer completed destination backup could not be verified)"
    return 0
  fi
  shortfall=$(( (minimum_gb * 1048576 - $(free_kb)) * 1024 ))
  (( shortfall > 0 )) || return 0
  if (( dry )); then
    log "would ask Time Machine to reclaim $(human $((shortfall / 1024))) from local snapshots"
  else
    log "asking Time Machine to reclaim $(human $((shortfall / 1024))) from local snapshots"
    tmutil thinlocalsnapshots "$volume" "$shortfall" 1 || log "Time Machine could not reclaim the requested space"
  fi
}

if (( reclaim_purgeable )) && ! minimum_reached; then
  reclaim_local_snapshots
fi

summary
reached || log "target $target_gb GB not reached with the safe items"
exit 0
