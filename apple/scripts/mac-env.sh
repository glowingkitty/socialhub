# shellcheck shell=bash
# Shared Mac environment for the Apple scripts (sourced, not run): Xcode selection, PATH for
# rustup/cargo and ~/.local/bin, a pinned xcodegen, and the machine-wide Xcode lock.
# Works over non-interactive SSH (no Homebrew, xcode-select may point at the CommandLineTools).

# Xcode: use the full Xcode even when xcode-select points at /Library/Developer/CommandLineTools.
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
export PATH="$HOME/.cargo/bin:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

# Pinned xcodegen (github.com/yonaskolb/XcodeGen releases); installed into ~/.local when missing
# or another version is on PATH. Bump version and checksum together.
SOCIALHUB_XCODEGEN_VERSION=2.46.0
SOCIALHUB_XCODEGEN_SHA256=4d9e34b62172d645eed6457cac13fc222569974098ef4ee9c3368bedf0196806

mac_ensure_xcodegen() {
  local want="$SOCIALHUB_XCODEGEN_VERSION" have=""
  if command -v xcodegen >/dev/null; then have="$(xcodegen --version 2>/dev/null | awk '{print $NF}')"; fi
  if [[ "$have" == "$want" ]]; then
    # xcodegen finds its SettingPresets relative to the path it was started from: through a
    # symlink (e.g. ~/.local/bin/xcodegen) it finds none and silently drops PRODUCT_NAME and other
    # defaults. Put the real binary's directory first on PATH, and require the presets.
    local real
    real="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$(command -v xcodegen)")"
    if [[ -d "$(dirname "$real")/../share/xcodegen/SettingPresets" ]]; then
      export PATH="$(dirname "$real"):$PATH"
      return 0
    fi
    echo "xcodegen at $real has no SettingPresets next to it; installing a complete copy"
  fi
  local dir="$HOME/.local/share/xcodegen-$want"
  if [[ ! -x "$dir/xcodegen/bin/xcodegen" ]]; then
    echo "installing xcodegen $want into $dir (found: ${have:-none})"
    local tmp
    tmp="$(mktemp -d)"
    curl -fsSL --retry 3 -o "$tmp/xcodegen.zip" \
      "https://github.com/yonaskolb/XcodeGen/releases/download/$want/xcodegen.zip" \
      || { rm -rf "$tmp"; echo "could not download xcodegen $want (network?)" >&2; return 1; }
    local sum
    sum="$(shasum -a 256 "$tmp/xcodegen.zip" | awk '{print $1}')"
    if [[ "$sum" != "$SOCIALHUB_XCODEGEN_SHA256" ]]; then
      rm -rf "$tmp"; echo "xcodegen $want checksum mismatch ($sum)" >&2; return 1
    fi
    mkdir -p "$dir"
    unzip -q -o "$tmp/xcodegen.zip" -d "$dir"
    rm -rf "$tmp"
  fi
  export PATH="$dir/xcodegen/bin:$PATH"
  [[ "$(xcodegen --version 2>/dev/null | awk '{print $NF}')" == "$want" ]] \
    || { echo "xcodegen $want does not run from $dir" >&2; return 1; }
}

# Xcode checks that need a GUI login once (license, first-launch components).
mac_check_xcode() {
  # Simulator devices in a disk image on the SSD (apple/scripts/mac-sim-volume.sh): when this Mac
  # uses it, stop every build and test unless the image is mounted, so macOS never starts a new,
  # empty device set on the internal disk.
  if [[ -f "$HOME/.config/socialhub/sim-volume" ]]; then
    bash "$(dirname "${BASH_SOURCE[0]}")/mac-sim-volume.sh" check || return 1
  fi
  xcodebuild -version >/dev/null 2>&1 || {
    echo "xcodebuild does not run (DEVELOPER_DIR=${DEVELOPER_DIR:-unset}). Install Xcode 26 in /Applications or set DEVELOPER_DIR." >&2
    return 1
  }
  xcodebuild -license check >/dev/null 2>&1 || {
    echo "The Xcode license is not accepted. On the Mac run: sudo xcodebuild -license accept" >&2
    return 1
  }
  xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1 || {
    echo "Xcode needs its first-launch setup. On the Mac run: sudo xcodebuild -runFirstLaunch" >&2
    return 1
  }
}

# Only one Xcode workload at a time on the Mac (8 GB RAM). Re-runs the calling script under an
# exclusive flock(2) lock (macOS lockf) and exits with its status. Call: mac_xcode_lock "$0" "$@"
# Env: SOCIALHUB_MAC_XCODE_LOCK (default /tmp/apple-xcode.lock; pass the machine's shared lock),
#      SOCIALHUB_MAC_XCODE_LOCK_TIMEOUT seconds (default 7200).
mac_xcode_lock() {
  [[ -n "${SOCIALHUB_XCODE_LOCK_HELD:-}" ]] && return 0
  local lock="${SOCIALHUB_MAC_XCODE_LOCK:-/tmp/apple-xcode.lock}"
  local timeout="${SOCIALHUB_MAC_XCODE_LOCK_TIMEOUT:-7200}"
  if ! lockf -s -k -t 0 "$lock" true; then
    echo "waiting for the Xcode lock $lock: another Xcode job runs on this Mac (up to ${timeout}s)"
  fi
  local rc=0
  SOCIALHUB_XCODE_LOCK_HELD=1 lockf -k -t "$timeout" "$lock" "$@" || rc=$?
  if (( rc == 75 )); then
    echo "gave up waiting for the Xcode lock $lock after ${timeout}s (another Xcode job still runs)" >&2
  fi
  exit "$rc"
}
