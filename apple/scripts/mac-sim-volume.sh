#!/usr/bin/env bash
# Simulator devices on the external SSD, inside an APFS disk image (owner decision, Marco, 11 Dec
# 2026). The build Mac keeps its simulator devices on the external data SSD to save internal
# space. A plain folder (or symlink) there does not work: macOS refuses CoreSimulatorService any
# write to an external drive (it has no Removable Volumes / Full Disk Access grant and, as a
# background XPC service, cannot be given one in System Settings), so every `simctl create` fails
# with "Device was allocated but was stuck in creation state" (CoreSimulator.log: NSCocoaError 513,
# no permission). A disk image *stored* on the SSD is mounted as its own volume, which macOS treats
# as a disk image, not an external drive, so the service can use it.
#
#   apple/scripts/mac-sim-volume.sh install --image "/Volumes/<SSD>/<folder>/SimulatorDevices.sparsebundle"
#   apple/scripts/mac-sim-volume.sh migrate --from "/Volumes/<SSD>/<folder>/Devices"   # once
#   apple/scripts/mac-sim-volume.sh mount      # what the login agent runs (idempotent)
#   apple/scripts/mac-sim-volume.sh check      # guard: exit 1 with a clear message unless mounted
#   apple/scripts/mac-sim-volume.sh status
#
# Layout:
#   ~/Library/Developer/CoreSimulator/Devices -> ~/Library/Developer/CoreSimulator/DevicesVolume
#   DevicesVolume: mount point of the image. While nothing is mounted it is read-only and
#   immutable (chmod 555, chflags uchg), so macOS can never quietly start a new, empty device set
#   on the internal disk: simctl, Simulator and xcodebuild fail instead, and `check` says why.
#   Devices stays a symlink because the shared Mac maintenance leaves a symlink alone when it points
#   somewhere other than its own SSD folder and that place exists (the mount point always does).
# Login agent ~/Library/LaunchAgents/dev.socialhub.simulator-volume.plist: at login and every
# minute, mounts the image once the SSD is there (the SSD may unlock after login); it posts a
# notification when the SSD or the image is missing. The script it runs is a copy in
# ~/Library/Application Support/SocialHub/, independent of the repo checkout's current commit.
# Config: ~/.config/socialhub/sim-volume (IMAGE=…), written by install.
set -euo pipefail

label=dev.socialhub.simulator-volume
config="$HOME/.config/socialhub/sim-volume"
sim="$HOME/Library/Developer/CoreSimulator"
devices="$sim/Devices"
mountpoint="$sim/DevicesVolume"
installed="$HOME/Library/Application Support/SocialHub/mac-sim-volume.sh"
agent="$HOME/Library/LaunchAgents/$label.plist"
log_file="$HOME/Library/Logs/socialhub-simulator-volume.log"

say() { printf '[sim-volume] %s\n' "$*"; }
die() { printf '[sim-volume] ERROR: %s\n' "$*" >&2; exit 1; }
image() { if [[ -f "$config" ]]; then sed -n 's/^IMAGE=//p' "$config" | tail -1; fi; }
mounted() { [[ -d "$mountpoint" ]] && [[ "$(stat -f %d "$mountpoint")" != "$(stat -f %d "$sim")" ]]; }
protect() { # read-only and immutable while nothing is mounted on it
  mounted && return 0
  chflags uchg "$mountpoint" 2>/dev/null || true
}
unprotect() { chflags nouchg "$mountpoint" 2>/dev/null || true; }
notify() {
  /usr/bin/osascript -e "display notification \"$1\" with title \"Simulators unavailable\"" >/dev/null 2>&1 || true
}

cmd_mount() {
  local img; img="$(image)"
  [[ -n "$img" ]] || die "not installed (no $config)"
  if mounted; then return 0; fi
  if [[ ! -d "$img" ]]; then
    say "image not found: $img (is the SSD connected and unlocked?)"
    # Notify at most once an hour so the every-minute retry stays quiet.
    local stamp="$HOME/Library/Caches/$label.notified"
    if [[ ! -f "$stamp" || -n "$(find "$stamp" -mmin +60 2>/dev/null)" ]]; then
      notify "The simulator disk image on the SSD is missing. Connect and unlock the SSD."
      touch "$stamp"
    fi
    protect; return 1
  fi
  # Mounting onto an immutable folder works; the flag only stops writes while nothing is mounted.
  if /usr/bin/hdiutil attach "$img" -mountpoint "$mountpoint" -nobrowse -owners on >/dev/null; then
    say "mounted $img on $mountpoint"
    # The service may still hold the device list it read while nothing was mounted; nothing can
    # be using a simulator now (the set was unavailable), so let it restart and read the image.
    killall -9 com.apple.CoreSimulator.CoreSimulatorService 2>/dev/null || true
  else
    notify "The simulator disk image could not be mounted."
    protect; die "hdiutil attach failed for $img"
  fi
}

cmd_check() {
  local why=""
  if [[ ! -L "$devices" ]]; then why="$devices is not the link to the simulator disk image"
  elif [[ "$(readlink "$devices")" != "$mountpoint" ]]; then why="$devices points to $(readlink "$devices"), not $mountpoint"
  elif ! mounted; then why="the simulator disk image is not mounted on $mountpoint"
  fi
  if [[ -n "$why" ]]; then
    cat >&2 <<EOF
[sim-volume] STOP: simulators are unavailable: $why.
[sim-volume] The simulator devices live in $(image || true) on the SSD.
[sim-volume] Connect and unlock the SSD, then run: apple/scripts/mac-sim-volume.sh mount
[sim-volume] (macOS must not create a new, empty device set on the internal disk.)
EOF
    return 1
  fi
}

cmd_status() {
  printf 'image:      %s\n' "$(image || echo '(not installed)')"
  printf 'link:       %s -> %s\n' "$devices" "$(readlink "$devices" 2>/dev/null || echo '(not a link)')"
  printf 'mounted:    %s\n' "$(mounted && echo yes || echo no)"
  printf 'agent:      %s\n' "$(launchctl print "gui/$(id -u)/$label" >/dev/null 2>&1 && echo loaded || echo 'not loaded')"
  if mounted; then df -h "$mountpoint" | tail -1; fi
}

write_agent() {
  mkdir -p "$(dirname "$installed")" "$(dirname "$agent")" "$(dirname "$log_file")"
  cp "${BASH_SOURCE[0]}" "$installed"; chmod 755 "$installed"
  cat > "$agent" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$installed</string><string>mount</string></array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>60</integer>
  <key>StandardOutPath</key><string>$log_file</string>
  <key>StandardErrorPath</key><string>$log_file</string>
</dict>
</plist>
EOF
  launchctl bootout "gui/$(id -u)/$label" >/dev/null 2>&1 || true
  launchctl bootstrap "gui/$(id -u)" "$agent"
  say "login agent $label installed ($agent)"
}

cmd_install() {
  local img=""
  while (( $# )); do case "$1" in --image) img="$2"; shift 2 ;; *) die "unknown option $1" ;; esac; done
  [[ -n "$img" ]] || img="$(image)"
  [[ -n "$img" ]] || die "install needs --image <path to .sparsebundle on the SSD>"
  [[ "$img" == *.sparsebundle ]] || die "the image must be a .sparsebundle"
  mkdir -p "$(dirname "$config")"; printf 'IMAGE=%s\n' "$img" > "$config"
  if [[ ! -d "$img" ]]; then
    [[ -d "$(dirname "$img")" ]] || die "folder $(dirname "$img") not found (is the SSD mounted?)"
    # Case-insensitive APFS, like the internal disk simulators normally live on; grows on demand.
    /usr/bin/hdiutil create -size 200g -type SPARSEBUNDLE -fs APFS -volname "Simulator Devices" "$img" >/dev/null
    say "created $img (sparse, up to 200 GB)"
  fi
  if [[ ! -d "$mountpoint" ]]; then mkdir -p "$mountpoint"; chmod 755 "$mountpoint"; fi
  protect
  write_agent
  cmd_mount
}

cmd_migrate() {
  # Copy an existing device set into the mounted image, then link Devices to it. Run with no
  # simulator in use (under the Mac's Xcode lock). The old folder is kept, renamed .migrated.
  local from=""
  while (( $# )); do case "$1" in --from) from="$2"; shift 2 ;; *) die "unknown option $1" ;; esac; done
  mounted || die "mount the image first (install)"
  local src="${from:-$(readlink "$devices" 2>/dev/null || true)}"
  [[ -n "$src" && -d "$src" ]] || die "no existing device set to migrate (--from <folder>)"
  [[ "$src" != "$mountpoint" ]] || { say "already migrated"; return 0; }
  pgrep -xq Simulator && die "Simulator is open; quit it first"
  xcrun simctl shutdown all >/dev/null 2>&1 || true
  killall -9 com.apple.CoreSimulator.CoreSimulatorService 2>/dev/null || true
  say "copying $src into the image"
  /usr/bin/ditto "$src" "$mountpoint"
  local a b
  # Device folders only: the volume root also has system folders (.fseventsd) we may not read.
  a="$( { find "$src" -maxdepth 1 -name '*-*-*-*-*' 2>/dev/null || true; } | wc -l | tr -d ' ')"
  b="$( { find "$mountpoint" -maxdepth 1 -name '*-*-*-*-*' 2>/dev/null || true; } | wc -l | tr -d ' ')"
  [[ "$a" == "$b" ]] || die "device folders differ after the copy (source $a, image $b); nothing switched"
  say "device folders: source $a, image $b"
  rm -f "$devices" 2>/dev/null || true
  [[ ! -e "$devices" ]] || die "$devices still exists; not replacing a real folder"
  ln -s "$mountpoint" "$devices"
  # Renamed (not deleted) so the shared maintenance never relinks Devices back to it; delete it by
  # hand once the simulators are confirmed working.
  mv "$src" "$src.migrated"
  killall -9 com.apple.CoreSimulator.CoreSimulatorService 2>/dev/null || true
  say "linked $devices -> $mountpoint; old set kept as $src.migrated"
}

case "${1:-}" in
  install) shift; cmd_install "$@" ;;
  migrate) shift; cmd_migrate "$@" ;;
  mount) cmd_mount ;;
  check) cmd_check ;;
  status) cmd_status ;;
  *) sed -n '2,33p' "$0"; exit 2 ;;
esac
