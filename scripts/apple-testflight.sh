#!/usr/bin/env bash
# Build, sign and upload the SocialHub Apple apps (iOS/iPadOS + macOS) to TestFlight.
# Run on the build Mac through the dev host's TestFlight batch.
# Options: --ios-only | --macos-only, --no-upload, --no-pull,
#          --expect-commit SHA, --build NUMBER, --resume-archives --build NUMBER.
# Env:
#   DEVELOPMENT_TEAM                 Apple team id (required; not stored in the repo)
#   ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH
#                                    App Store Connect API key (.p8 on the Mac) for signing updates and
#                                    upload. Unset: the account signed in to Xcode is used (GUI session).
#   SOCIALHUB_BUILD_KEYCHAIN, SOCIALHUB_BUILD_KEYCHAIN_PASSWORD_FILE
#                                    signing keychain unlocked before archiving (required over SSH,
#                                    where the login keychain stays locked)
#   SOCIALHUB_MAC_XCODE_LOCK         machine-wide Xcode lock (default /tmp/apple-xcode.lock)
#   SOCIALHUB_API_URL                API host baked into Info.plist (default: the live API)
#   DESERT_ANT_API_KEY               optional Desert Ant Labs key for Voz (on-device transcription),
#                                    baked into Info.plist; unset: development mode. Never printed.
#   DEVELOPER_DIR                    Xcode (default /Applications/Xcode.app/Contents/Developer)
# Steps: prerequisites → git pull → Rust XCFrameworks → xcodegen → keychain →
# archive → verify signed apps → export + upload. Logs: apple/build/testflight-<build>/.
# Credentials are never printed; xcodebuild logs are redacted.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
self="$root/scripts/apple-testflight.sh"

say() { printf '[testflight] %s\n' "$*"; }
die() { printf '[testflight] FAILED: %s\n' "$*" >&2; exit 1; }
[[ "$(uname -s)" == Darwin ]] || die "run this on the Mac (from the dev server: scripts/apple-remote-release.sh)"

ios=1 mac=1 upload=1 pull=1 expect="" build="" resume=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ios-only) mac=0 ;;
    --macos-only) ios=0 ;;
    --no-upload) upload=0 ;;
    --skip-tests) ;;
    --with-tests|--tests-only|--only-testing) printf "%s\n" "Build Mac simulator jobs are refused. Use python3 ~/projects/openmates-dev-mcp/apple_ci_queue.py request socialhub. While the repo is private, use web/E2B tests." >&2; exit 2 ;;
    --no-pull) pull=0 ;;
    --expect-commit) expect="${2:?--expect-commit needs a sha}"; shift ;;
    --resume-archives) resume=1 ;;
    --build) build="${2:?--build needs a number}"; shift ;;
    -h|--help) sed -n '2,27p' "$self"; exit 0 ;;
    *) die "unknown option $1" ;;
  esac
  shift
done
(( ios || mac )) || die "--ios-only and --macos-only exclude each other"
if (( resume )); then
  [[ -n "$build" ]] || die "--resume-archives needs --build"
fi

# shellcheck source=apple/scripts/mac-env.sh
source "$root/apple/scripts/mac-env.sh"
# One Xcode workload at a time on the Mac: re-run this script under the shared lock.
args=()
(( ios && ! mac )) && args+=(--ios-only)
(( mac && ! ios )) && args+=(--macos-only)
(( upload )) || args+=(--no-upload)
(( pull )) || args+=(--no-pull)
[[ -n "$expect" ]] && args+=(--expect-commit "$expect")
[[ -n "$build" ]] && args+=(--build "$build")
(( resume )) && args+=(--resume-archives)
mac_xcode_lock "$self" ${args[@]+"${args[@]}"}

# --- failure reporting ------------------------------------------------------------------------
step="start" log=""
explain() { # plain-language hints for known failures in a log
  local f="$1"
  [[ -f "$f" ]] || return 0
  grep -qiE "agree to the Xcode|license agreement" "$f" && say "hint: accept the Xcode license on the Mac: sudo xcodebuild -license accept"
  grep -qiE "runFirstLaunch|first launch" "$f" && say "hint: finish Xcode's first launch on the Mac: sudo xcodebuild -runFirstLaunch"
  grep -qiE "errSecInternalComponent|User interaction is not allowed|keychain is locked|unable to (build chain|find).*identity" "$f" \
    && say "hint: the signing keychain is locked or not in the search list: check SOCIALHUB_BUILD_KEYCHAIN and its password file"
  grep -qiE "No signing certificate|No certificate for team|doesn't have a .*certificate" "$f" \
    && say "hint: no usable signing certificate: the API key needs the Admin role (or Xcode Cloud-managed certificate access) to create one, or sign in to Xcode once"
  if grep -qiE "error:.*(provisioning profile|entitlements).*com\.apple\.security\.application-groups" "$f"; then
    say "hint: assign group.dev.socialhub.app.notifications to dev.socialhub.app, dev.socialhub.app.notifications and dev.socialhub.app.share in Apple Developer, then regenerate their iOS provisioning profiles"
  elif grep -qiE "error:.*(No profiles for|provisioning profile|doesn't (include|support) the .* capability|Automatic signing is (unable|disabled))" "$f"; then
    say "hint: provisioning/capability problem: check the affected App ID and capability in Apple Developer, then regenerate its provisioning profile"
  fi
  grep -qiE "No Accounts|No account for team|not signed in|Unable to authenticate|invalid authentication|NOT_AUTHORIZED|status code 401|Authentication failed" "$f" \
    && say "hint: Apple account or API key rejected: check ASC_KEY_ID / ASC_ISSUER_ID / ASC_KEY_PATH (key active, role App Manager or Admin) or sign in to Xcode > Settings > Accounts"
  grep -qiE "No suitable application records|Cannot determine the Apple ID|app record|Could not find (the )?app" "$f" \
    && say "hint: App Store Connect has no app record for dev.socialhub.app on this platform: create it (Apps > + > New App) and add the macOS platform"
  grep -qiE "bundle version must be higher|already been (used|uploaded)|redundant binary upload" "$f" \
    && say "hint: this build number was already uploaded; rerun to get a new timestamp"
  return 0
}
on_exit() {
  local rc=$?
  if (( rc != 0 )); then
    printf '[testflight] FAILED in step: %s\n' "$step" >&2
    if [[ -n "$log" ]]; then
      printf '[testflight] log: %s\n' "$log" >&2
      explain "$log" >&2
    fi
  fi
}
trap on_exit EXIT

# Redact credentials from command output (xcodebuild echoes its command line).
redact() {
  awk 'BEGIN { n = split("ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH DESERT_ANT_API_KEY", k, " ") }
    { for (i = 1; i <= n; i++) { v = ENVIRON[k[i]]; if (v == "") continue
        while ((p = index($0, v)) > 0) $0 = substr($0, 1, p - 1) "***" substr($0, p + length(v)) }
      print; fflush() }'
}
# run_logged <name> <grep pattern> <command…>: output (redacted) to $out/<name>.log, filtered to the screen.
run_logged() {
  local name="$1" pattern="$2"; shift 2
  log="$out/$name.log"
  local status
  set +e
  "$@" 2>&1 | redact | tee "$log" | grep -E --line-buffered "$pattern"
  status=("${PIPESTATUS[@]}")
  set -e
  return "${status[0]}"
}

# --- 1. prerequisites -------------------------------------------------------------------------
step="1. prerequisites"
mac_check_xcode || die "Xcode is not ready (see above)"
say "$(xcodebuild -version | tr '\n' ' ')(DEVELOPER_DIR=${DEVELOPER_DIR:-xcode-select})"
mac_ensure_xcodegen || die "xcodegen $SOCIALHUB_XCODEGEN_VERSION is not available"
{ command -v cargo && command -v rustup; } >/dev/null || die "install rustup (https://rustup.rs)"
[[ -n "${DEVELOPMENT_TEAM:-}" ]] || die "set DEVELOPMENT_TEAM to the Apple team id"
auth=()
if [[ -n "${ASC_KEY_ID:-}${ASC_ISSUER_ID:-}${ASC_KEY_PATH:-}" ]]; then
  [[ -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" && -n "${ASC_KEY_PATH:-}" ]] \
    || die "set all of ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, or none"
  ASC_KEY_PATH="${ASC_KEY_PATH/#\~/$HOME}"; export ASC_KEY_PATH
  [[ -r "$ASC_KEY_PATH" ]] || die "the App Store Connect API key file (ASC_KEY_PATH) is not readable on this Mac"
  auth=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
  say "auth: App Store Connect API key"
else
  [[ -z "${SSH_CONNECTION:-}" ]] || die "over SSH set ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (the Xcode account needs a GUI session)"
  say "auth: the Apple account signed in to Xcode"
fi
api_url="${SOCIALHUB_API_URL:-https://socialhub-api.glowingkitty.com/api}"
[[ "$api_url" == https://* ]] || die "SOCIALHUB_API_URL must be https"
# xcodegen rewrites these from apple/project.yml on every run (a Simulator check that ran before
# this one leaves them changed); they are regenerated below, so put them back first. Any other
# change still stops the release.
for generated in apple/SocialHub/SocialHub.entitlements apple/SocialHub/SocialHub-macOS.entitlements apple/SocialHub/Info.plist; do
  git ls-files --error-unmatch "$generated" >/dev/null 2>&1 && ! git diff --quiet -- "$generated" \
    && { git checkout -- "$generated"; say "restored generated $generated"; }
done
for generated in apple/SocialHubWatch/Info.plist; do
  git ls-files --error-unmatch "$generated" >/dev/null 2>&1 || [[ ! -f "$generated" ]] \
    || { rm -f -- "$generated"; say "removed generated $generated"; }
done
[[ -z "$(git status --porcelain)" ]] || { git status --short | head -20; die "working tree is not clean"; }
# Reuse the current framework only if a completed core build produced all its slices
# from the same Rust sources and SDK headers as this release.
verified_core_build() {
  local number="$1" commit="$2" original prior_core="$root/apple/build/testflight-$1"
  local framework="$root/apple/build/core/SocialHubCore.xcframework"
  [[ "$number" =~ ^[0-9]{1,9}$ && -f "$prior_core/source-commit" && -f "$prior_core/rust-core.log" &&
    -f "$framework/Info.plist" ]] || return 1
  original="$(<"$prior_core/source-commit")"
  [[ "$original" =~ ^[0-9a-f]{40}$ ]] &&
    grep -q '^xcframework successfully written out' "$prior_core/rust-core.log" &&
    [[ "$framework/Info.plist" -nt "$prior_core/source-commit" && ! "$framework/Info.plist" -nt "$prior_core/rust-core.log" ]] &&
    [[ "$(find "$framework" -type f -name 'libsocialhub_apple_core.a' | wc -l)" -eq 5 ]] &&
    [[ -z "$(find "$framework" -type f -name '*.a' \( ! -newer "$prior_core/source-commit" -o -newer "$prior_core/rust-core.log" \) -print -quit)" ]] &&
    git diff --quiet "$original" "$commit" -- \
      Cargo.toml Cargo.lock rust-toolchain.toml apple/CoreHeaders apple/SignalImportHeaders apple/scripts/build-core.sh \
      crates ':(exclude)crates/socialhub-server' ':(exclude)crates/socialhub-cli' ':(exclude)crates/socialhub-tui'
}

keep_build="${SOCIALHUB_APPLE_CORE_FROM_BUILD:-}"
if (( resume )); then
  keep_build="$build"
elif [[ -z "$keep_build" ]]; then
  core_head="$(git rev-parse HEAD)"
  for prior in "$root"/apple/build/testflight-*; do
    number="${prior##*testflight-}"
    if verified_core_build "$number" "$core_head"; then keep_build="$number"; fi
  done
fi
[[ "$keep_build" =~ ^[0-9]{1,9}$ ]] || keep_build=""
rm -rf "$root"/apple/build/mac-check-* "$root"/apple/build/signal-import "$root"/apple/build/compile-check
find "$root/apple/build" -maxdepth 1 -name 'testflight-*' ! -name "testflight-$keep_build" -type d -mtime +2 -exec rm -rf {} + 2>/dev/null || true
out_early="$root/apple/build/preflight"; mkdir -p "$out_early"
# Low disk space must never stop the workflow (owner rule): below SOCIALHUB_CLEANUP_BELOW_GB the
# safe cleanup (apple/scripts/mac-free-space.sh) runs toward SOCIALHUB_CLEANUP_TARGET_GB and logs
# what it removed; the release stops only if SOCIALHUB_MIN_FREE_GB is still not free afterwards.
need_gb="${SOCIALHUB_MIN_FREE_GB:-10}"
clean_below="${SOCIALHUB_CLEANUP_BELOW_GB:-30}"
(( clean_below >= need_gb )) || clean_below="$need_gb"
free_gb="$(df -g "$HOME" | awk 'NR==2 {print $4}')"
if (( free_gb < clean_below )); then
  say "only ${free_gb} GiB free (< ${clean_below} GiB): running the safe disk cleanup"
  # With no reusable framework or archive retry, the next step rebuilds this output.
  if (( ! resume )) && [[ -z "$keep_build" ]] &&
    git check-ignore -q -- apple/build/core/SocialHubCore.xcframework; then
    rm -rf "$root/apple/build/core/SocialHubCore.xcframework"
  fi
  SOCIALHUB_KEEP_TESTFLIGHT_BUILD="$keep_build" "$root/apple/scripts/mac-free-space.sh" \
    --target-gb "${SOCIALHUB_CLEANUP_TARGET_GB:-40}" --minimum-gb "$need_gb" --reclaim-purgeable | tee "$out_early/free-space.log"
  free_gb="$(df -g "$HOME" | awk 'NR==2 {print $4}')"
fi
(( free_gb >= need_gb )) || die "only ${free_gb} GiB free after automatic cleanup, need ${need_gb} GiB. The release agent owns recovery over Tailscale. See the [free-space] lines."
say "disk: ${free_gb} GiB free"

# --- 2. source ----------------------------------------------------------------------------------
step="2. git"
if (( pull )); then
  if git symbolic-ref -q HEAD >/dev/null; then git pull --ff-only; else say "detached HEAD: not pulling"; fi
fi
commit="$(git rev-parse HEAD)"
[[ -z "$expect" || "$commit" == "$expect"* ]] || die "HEAD is ${commit:0:12}, expected $expect"
short="${commit:0:12}"
[[ -n "$build" ]] || die "no build number (the release script passes --build; counting 1, 2, 3 per version)"
[[ "$build" =~ ^[0-9]{1,9}$ ]] || die "build number must be a whole number"
version="$(awk -F'"' '/MARKETING_VERSION:/ { print $2; exit }' apple/project.yml)"
[[ -n "$version" ]] || die "no MARKETING_VERSION in apple/project.yml"
out="$root/apple/build/testflight-$build"
(( resume )) || rm -rf "$out"   # build numbers restart at 1 for every version: never reuse an old folder
mkdir -p "$out"
if (( resume )); then
  [[ -r "$out/source-commit" ]] || die "the archive source commit is missing"
  original="$(<"$out/source-commit")"
  [[ "$original" =~ ^[0-9a-f]{40}$ ]] && git merge-base --is-ancestor "$original" "$commit" \
    || die "the archive's source commit is invalid or does not precede this release"
  git diff --quiet "$original" "$commit" -- . ':(exclude)scripts/apple-testflight.sh' \
    ':(exclude)scripts/apple-remote-release.sh' ':(exclude)apple/scripts/mac-free-space.sh' \
    ':(exclude)apple/scripts/asc-release-profiles.swift' ':(exclude)apple/README.md' \
    ':(exclude)apple/SocialHubKit/Tests' ':(exclude)frontend/tests' ':(exclude)docs' \
    || die "application source changed since the saved archives"
  (( ! ios )) || grep -q '^\*\* ARCHIVE SUCCEEDED \*\*$' "$out/archive-SocialHub-iOS.log" || die "no successful iOS archive"
  (( ! mac )) || grep -q '^\*\* ARCHIVE SUCCEEDED \*\*$' "$out/archive-SocialHub-macOS.log" || die "no successful macOS archive"
  say "resuming verified archive inputs from ${original:0:12}"
else
  printf '%s\n' "$commit" > "$out/source-commit"
fi
platforms=""
(( ios )) && platforms="iOS "
(( mac )) && platforms="${platforms}macOS"
say "version $version build $build commit $short platforms: $platforms upload: $( ((upload)) && echo yes || echo no) logs: $out"

# --- 3. Rust XCFrameworks + project --------------------------------------------------------------
if (( ! resume )); then
  step="3. Rust core XCFramework (apple/scripts/build-core.sh)"
  # Recheck after the optional git pull and after preflight cleanup.
  if verified_core_build "$keep_build" "$commit"; then
    say "reusing the verified Rust XCFramework from $keep_build"
  else
    run_logged rust-core 'error(\[|:)' "$root/apple/scripts/build-core.sh" || die "$step"
  fi
  # The Signal import bridge is linked into the core library (one Rust staticlib per app).
  step="3. On-device summary runtime"
  run_logged summary-runtime 'error|Error' "$root/apple/scripts/prepare-summary-runtime.sh" || die "$step"
  step="3. xcodegen generate"
  run_logged xcodegen 'error|Created project' xcodegen generate --spec apple/project.yml || die "$step"
  grep -q "PRODUCT_NAME = " apple/SocialHub.xcodeproj/project.pbxproj \
    || die "$step: the generated project has no PRODUCT_NAME (xcodegen could not find its SettingPresets)"
fi

# --- 5. signing keychain --------------------------------------------------------------------------
step="5. signing keychain"
if [[ -n "${SOCIALHUB_BUILD_KEYCHAIN:-}" ]]; then
  kc="${SOCIALHUB_BUILD_KEYCHAIN/#\~/$HOME}"
  pwfile="${SOCIALHUB_BUILD_KEYCHAIN_PASSWORD_FILE:-}"; pwfile="${pwfile/#\~/$HOME}"
  [[ -f "$kc" ]] || die "build keychain not found on this Mac (SOCIALHUB_BUILD_KEYCHAIN)"
  [[ -n "$pwfile" && -r "$pwfile" ]] || die "keychain password file missing or unreadable (SOCIALHUB_BUILD_KEYCHAIN_PASSWORD_FILE)"
  kcpw="$(<"$pwfile")"
  security unlock-keychain -p "$kcpw" "$kc" 2>/dev/null \
    || die "could not unlock the build keychain: wrong password in SOCIALHUB_BUILD_KEYCHAIN_PASSWORD_FILE?"
  security set-keychain-settings -lut 21600 "$kc"
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$kcpw" "$kc" >/dev/null 2>&1 \
    || die "could not set the key partition list on the build keychain"
  unset kcpw
  # Keep the build keychain in the user search list (codesign and xcodebuild look there).
  current=()
  while IFS= read -r line; do line="${line#"${line%%[![:space:]]*}"}"; line="${line//\"/}"; [[ -n "$line" ]] && current+=("$line"); done \
    < <(security list-keychains -d user)
  found=0
  for k in ${current[@]+"${current[@]}"}; do [[ "$k" == "$kc" ]] && found=1; done
  (( found )) || security list-keychains -d user -s "$kc" ${current[@]+"${current[@]}"}
  identities="$(security find-identity -v -p codesigning "$kc" 2>/dev/null | tail -1 || true)"
  say "build keychain unlocked ($identities)"
else
  [[ -z "${SSH_CONNECTION:-}" ]] || die "over SSH set SOCIALHUB_BUILD_KEYCHAIN and SOCIALHUB_BUILD_KEYCHAIN_PASSWORD_FILE (the login keychain stays locked)"
  say "no SOCIALHUB_BUILD_KEYCHAIN: signing with the login keychain"
fi

# --- 6. archive -----------------------------------------------------------------------------------
settings=(DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" CODE_SIGN_STYLE=Automatic CURRENT_PROJECT_VERSION="$build"
  SOCIALHUB_API_URL="$api_url")
# Voz production key (docs/specs/voice-transcription.md): only when set; redacted from the logs.
[[ -z "${DESERT_ANT_API_KEY:-}" ]] || settings+=(DESERT_ANT_API_KEY="$DESERT_ANT_API_KEY")
# Build data in this run's folder on the internal disk, not in Xcode's DerivedData: on the build Mac
# that folder is a link to an external drive, and when it isn't mounted every xcodebuild fails
# ("couldn't be saved in the folder Developer", binary target 'onnxruntime' not mapped).
# apple/scripts/mac-free-space.sh removes old run folders, this one included.
derived="$out/dd"
packages="$derived/SourcePackages"
package_args=(-derivedDataPath "$derived" -clonedSourcePackagesDirPath "$packages")
# -showBuildSettings with -target takes no -derivedDataPath (xcodebuild wants -scheme for it).
settings_args=(-clonedSourcePackagesDirPath "$packages")
prepare_onnxruntime() {
  step="6. prepare iOS ONNX Runtime package"
  run_logged packages 'error:|Resolved source packages' \
    xcodebuild -resolvePackageDependencies -project apple/SocialHub.xcodeproj \
    -scheme SocialHub_iOS "${package_args[@]}" || die "could not resolve iOS packages"
  # Xcode links the pinned static library into the app and embeds a stub framework whose
  # executable inherits the app's deployment target. Set that target in the copied plist
  # before Xcode embeds and signs it; the static library's own minimum is lower.
  local metadata runtime_version minimum
  metadata="$(find "$packages/artifacts" -path '*/onnxruntime.xcframework/ios-arm64/onnxruntime.framework/Info.plist' -print)"
  [[ -f "$metadata" ]] || die "expected one resolved iOS ONNX Runtime framework"
  runtime_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$metadata")"
  [[ "$runtime_version" == 1.20.0 ]] || die "review framework metadata for ONNX Runtime $runtime_version"
  run_logged ios-build-settings 'error:' \
    xcodebuild -showBuildSettings -project apple/SocialHub.xcodeproj -target SocialHub \
    -configuration Release -sdk iphoneos "${settings_args[@]}" || die "could not read iOS build settings"
  minimum="$(awk '$1 == "IPHONEOS_DEPLOYMENT_TARGET" && $2 == "=" {print $3}' "$log")"
  [[ "$minimum" =~ ^[0-9]+([.][0-9]+){1,2}$ ]] || die "expected one iOS deployment target"
  if /usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$metadata" >/dev/null 2>&1; then
    /usr/libexec/PlistBuddy -c "Set :MinimumOSVersion $minimum" "$metadata"
  else
    /usr/libexec/PlistBuddy -c "Add :MinimumOSVersion string $minimum" "$metadata"
  fi
}
archive() { # $1 scheme, $2 destination, $3 archive name
  step="6. archive $1"
  run_logged "archive-$3" 'error:|\*\* ARCHIVE (SUCCEEDED|FAILED)' \
    xcodebuild archive -project apple/SocialHub.xcodeproj -scheme "$1" -configuration Release \
    -destination "$2" -archivePath "$out/$3.xcarchive" "${package_args[@]}" \
    -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} "${settings[@]}" \
    || true
  grep -q "ARCHIVE SUCCEEDED" "$log" || die "archive of $1 failed"
}
if (( ! resume )); then
  (( ios )) && prepare_onnxruntime
  (( ios )) && archive SocialHub_iOS 'generic/platform=iOS' SocialHub-iOS
  (( mac )) && archive SocialHub_macOS 'generic/platform=macOS' SocialHub-macOS
  # Hang and crash reports need these long after the disk cleanup has removed the build folder.
  for symbols in "$out"/*.xcarchive/dSYMs; do
    [[ -d "$symbols" ]] || continue
    platform="$(basename "$(dirname "$symbols")" .xcarchive)"
    mkdir -p "$HOME/SocialHub-dSYMs/$version-$build"
    ditto -c -k --keepParent "$symbols" "$HOME/SocialHub-dSYMs/$build/$platform.zip" \
      || say "could not keep the dSYMs of $platform"
  done
fi

# --- 7. verify the signed apps --------------------------------------------------------------------
app_in() { find "$out/$1.xcarchive/Products/Applications" -maxdepth 1 -name '*.app' -print -quit; }
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null; }
entitlements() {
  if (( resume )); then codesign --verify --deep --strict "$1" || die "the saved archive signature did not verify"; fi
  codesign -d --entitlements - --xml "$1" 2>/dev/null > "$2" || codesign -d --entitlements :- "$1" 2>/dev/null > "$2"
}
check_info() { # $1 Info.plist, rest: required keys
  local info="$1"; shift
  local key
  for key in "$@"; do
    [[ -n "$(plist "$info" "$key")" ]] || die "Info.plist lacks $key"
  done
  local url
  url="$(plist "$info" SocialHubAPIURL)"
  [[ "$url" == "$api_url" ]] || die "Info.plist SocialHubAPIURL differs from the release configuration"
  [[ "$(plist "$info" CFBundleShortVersionString)" == "$version" ]] || die "CFBundleShortVersionString is not $version"
  [[ "$(plist "$info" CFBundleVersion)" == "$build" ]] || die "CFBundleVersion is not $build"
  # A missing key sends the build back to the per-build questionnaire in App Store Connect.
  local encryption
  encryption="$(plist "$info" ITSAppUsesNonExemptEncryption)" || die "Info.plist lacks ITSAppUsesNonExemptEncryption"
  if [[ "$encryption" == true ]] && ! plist "$info" ITSEncryptionExportComplianceCode >/dev/null 2>&1; then
    die "ITSAppUsesNonExemptEncryption is true without ITSEncryptionExportComplianceCode: App Store Connect refuses that upload"
  fi
  say "  Info.plist: $* present; API $url; $version ($build)"
}
if (( ios )); then
  step="7. verify iOS app"; log=""
  app="$(app_in SocialHub-iOS)"; [[ -n "$app" ]] || die "no .app in the iOS archive"
  node frontend/scripts/check-gathering-release.mjs "$app" || die "release bundle contains fixture copy"
  onnx_framework="$app/Frameworks/onnxruntime.framework"
  if [[ -d "$onnx_framework" ]]; then
    minimum_os="$(plist "$onnx_framework/Info.plist" MinimumOSVersion)" \
      || die "embedded ONNX Runtime framework lacks MinimumOSVersion"
    framework_minimum="$(xcrun vtool -show-build "$onnx_framework/onnxruntime" | awk '$1 == "minos" {print $2}')" \
      || die "could not read the embedded ONNX Runtime framework deployment target"
    [[ -n "$minimum_os" && "$minimum_os" == "$framework_minimum" ]] \
      || die "embedded ONNX Runtime framework plist minimum ($minimum_os) differs from its executable ($framework_minimum)"
    say "iOS: embedded ONNX Runtime minimum OS is $minimum_os"
  fi
  entitlements "$app" "$out/ios-entitlements.plist"
  nfc_key=com.apple.developer.nfc.readersession.formats
  formats="$(plist "$out/ios-entitlements.plist" "$nfc_key")" \
    || die "the signed iOS app lacks the NFC entitlement: enable NFC Tag Reading on App ID dev.socialhub.app and rerun"
  [[ "$formats" =~ [[:space:]]TAG[[:space:]] && ! "$formats" =~ [[:space:]]NDEF[[:space:]] ]] \
    || die "the signed iOS app must use NFC TAG without the deprecated NDEF entitlement"
  security cms -D -i "$app/embedded.mobileprovision" > "$out/ios-profile.plist" 2>/dev/null || die "no embedded provisioning profile"
  [[ "$(plist "$out/ios-profile.plist" "Entitlements:$nfc_key")" =~ [[:space:]]TAG[[:space:]] ]] \
    || die "the provisioning profile lacks NFC TAG: regenerate it with NFC Tag Reading enabled"
  say "iOS: NFC TAG entitlement in the app and its profile"
  check_info "$app/Info.plist" NFCReaderUsageDescription NSCameraUsageDescription NSPhotoLibraryUsageDescription \
    NSLocationWhenInUseUsageDescription
  if [[ -d apple/SocialHubWatch ]]; then
    watch_app="$app/Watch/SocialHubWatch.app"
    [[ -d "$watch_app" ]] || die "the iOS archive is missing Watch/SocialHubWatch.app"
    [[ "$(plist "$watch_app/Info.plist" WKRunsIndependentlyOfCompanionApp)" == true ]] ||
      die "the Watch archive is missing its independent installation flag"
    check_info "$watch_app/Info.plist" WKCompanionAppBundleIdentifier WKRunsIndependentlyOfCompanionApp
    # Read the slices with -archs: Xcode 27's lipo refuses -verify_arch with more than one arch.
    watch_archs=" $(lipo -archs "$watch_app/$(plist "$watch_app/Info.plist" CFBundleExecutable)" 2>/dev/null) "
    [[ "$watch_archs" == *" arm64 "* && "$watch_archs" == *" arm64_32 "* ]] ||
      die "the Watch executable needs both arm64 and arm64_32 for watchOS 26 (has:$watch_archs)"
  fi
fi
if (( mac )); then
  step="7. verify macOS app"; log=""
  app="$(app_in SocialHub-macOS)"; [[ -n "$app" ]] || die "no .app in the macOS archive"
  node frontend/scripts/check-gathering-release.mjs "$app" || die "release bundle contains fixture copy"
  entitlements "$app" "$out/macos-entitlements.plist"
  # network.server and audio-input: calls (WebRTC's UDP sockets, the microphone) fail in the sandbox without them.
  for key in com.apple.security.app-sandbox com.apple.security.network.client com.apple.security.network.server \
    com.apple.security.device.camera com.apple.security.device.audio-input \
    com.apple.security.files.user-selected.read-write; do
    [[ "$(plist "$out/macos-entitlements.plist" "$key")" == true ]] || die "the signed macOS app lacks $key"
  done
  say "macOS: sandbox, network client and server, camera, microphone and user-selected files entitlements"
  check_info "$app/Contents/Info.plist" NSCameraUsageDescription NSMicrophoneUsageDescription NSPhotoLibraryUsageDescription \
    NSLocationUsageDescription
fi

# --- 7b. launch smoke test ------------------------------------------------------------------------
# Builds 202612191215 and 202612191509 stopped at every start (a fixture decode failed before the
# first screen). The iOS and macOS apps share that start-up code, so the signed macOS app from this
# archive is started on the build Mac with the data it already has (as an update would find it)
# and must still run after the wait. A crash or early stop refuses the upload.
launch_smoke() {
  step="7b. launch smoke test"; log="$out/launch-smoke.log"
  local app exe pid waited=0 seconds="${SOCIALHUB_LAUNCH_SMOKE_SECONDS:-25}" reports_before status
  app="$(app_in SocialHub-macOS)"; [[ -n "$app" ]] || die "no .app in the macOS archive for the launch smoke test"
  exe="$app/Contents/MacOS/$(plist "$app/Contents/Info.plist" CFBundleExecutable)"
  [[ -x "$exe" ]] || die "the macOS app has no executable for the launch smoke test"
  reports_before="$(ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -c '^SocialHub' || true)"
  "$exe" >"$log" 2>&1 &
  pid=$!
  while (( waited < seconds )) && kill -0 "$pid" 2>/dev/null; do sleep 1; waited=$((waited + 1)); done
  if kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true
    say "launch smoke test: the macOS app was still running after ${seconds}s"
    return 0
  fi
  status=0; wait "$pid" || status=$?
  tail -20 "$log" >&2 || true
  ls -t ~/Library/Logs/DiagnosticReports 2>/dev/null | grep '^SocialHub' | head -3 >&2 || true
  (( $(ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -c '^SocialHub' || true) > reports_before )) \
    && say "a new SocialHub crash report is in ~/Library/Logs/DiagnosticReports"
  die "launch smoke test: the macOS app stopped after ${waited}s (exit $status); not uploading a build that crashes at start (log: $log)"
}
if (( mac )) && [[ "${SOCIALHUB_SKIP_LAUNCH_SMOKE:-}" != 1 ]]; then
  launch_smoke
elif (( ! mac )); then
  say "launch smoke test skipped: no macOS archive in this run (--ios-only)"
fi

# --- 8. export + upload ---------------------------------------------------------------------------
if (( ! upload )); then
  trap - EXIT
  say "archives verified, not uploaded (--no-upload): $out"
  exit 0
fi
cat > "$out/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>${DEVELOPMENT_TEAM}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict></plist>
PLIST
# Fallback when automatic export fails (e.g. "Cloud signing permission error": the API key may not
# regenerate Xcode's managed profile after a new capability): our own App Store profiles, refreshed
# through the API (apple/scripts/asc-release-profiles.swift), and the local Apple Distribution and
# installer certificates from the build keychain.
manual_profiles=0
manual_watch_profile=0
manual_options() { # $1 label (iOS|macOS) -> path of the manual ExportOptions plist
  local name="SocialHub $1 App Store release $build" file="$out/ExportOptions-manual-$1.plist" installer="" watch=""
  [[ "$1" == macOS ]] && installer="<key>installerSigningCertificate</key><string>3rd Party Mac Developer Installer</string>"
  # The Notification Service Extension (docs/specs/push-notifications.md) has its own App ID.
  local extension="<key>dev.socialhub.app.notifications</key><string>SocialHub Notifications $1 App Store release $build</string>"
  # The Share Extension (docs/specs/share-extension.md) has its own App ID with the App Group.
  extension+="<key>dev.socialhub.app.share</key><string>SocialHub Share $1 App Store release $build</string>"
  extension+="<key>dev.socialhub.app.widgets</key><string>SocialHub Widgets $1 App Store release $build</string>"
  if [[ "$1" == iOS && -n "${watch_app:-}" ]]; then
    watch="<key>dev.socialhub.app.watchkitapp</key><string>SocialHub watchOS App Store release $build</string>"
  fi
  cat > "$file" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>${DEVELOPMENT_TEAM}</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  ${installer}
  <key>provisioningProfiles</key><dict><key>dev.socialhub.app</key><string>${name}</string>${watch}${extension}</dict>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict></plist>
PLIST
  printf '%s' "$file"
}
uploaded=()
export_upload() { # $1 archive name, $2 label
  step="8. export + upload $2"
  run_logged "export-$1" 'error:|\*\* EXPORT (SUCCEEDED|FAILED)|Upload|Uploaded' \
    xcodebuild -exportArchive -archivePath "$out/$1.xcarchive" -exportOptionsPlist "$out/ExportOptions.plist" \
    -exportPath "$out/export-$1" -allowProvisioningUpdates ${auth[@]+"${auth[@]}"} || true
  if ! grep -q "EXPORT SUCCEEDED" "$log" && [[ -n "${ASC_KEY_PATH:-}" ]]; then
    say "$2: automatic export failed; retrying with the release profiles and the local distribution certificate"
    if (( ! manual_profiles )); then
      xcrun swiftc -O -o apple/build/asc-release-profiles apple/scripts/asc-release-profiles.swift > "$out/asc-release-profiles.log" 2>&1 \
        && SOCIALHUB_RELEASE_BUILD="$build" apple/build/asc-release-profiles --bundle-id dev.socialhub.app >> "$out/asc-release-profiles.log" 2>&1 \
        || { sed 's/^/[testflight]   /' "$out/asc-release-profiles.log" | tail -5; die "could not refresh the release profiles (see $out/asc-release-profiles.log)"; }
      SOCIALHUB_RELEASE_BUILD="$build" apple/build/asc-release-profiles --bundle-id dev.socialhub.app.notifications \
        --register --name "SocialHub Notifications" >> "$out/asc-release-profiles.log" 2>&1 \
        || { sed 's/^/[testflight]   /' "$out/asc-release-profiles.log" | tail -5; die "could not refresh the notification extension's release profiles (see $out/asc-release-profiles.log)"; }
      SOCIALHUB_RELEASE_BUILD="$build" apple/build/asc-release-profiles --bundle-id dev.socialhub.app.share \
        --register --name "SocialHub Share" >> "$out/asc-release-profiles.log" 2>&1 \
        || { sed 's/^/[testflight]   /' "$out/asc-release-profiles.log" | tail -5; die "could not refresh the share extension's release profiles (see $out/asc-release-profiles.log)"; }
      SOCIALHUB_RELEASE_BUILD="$build" apple/build/asc-release-profiles --bundle-id dev.socialhub.app.widgets \
        --register --name "SocialHub Widgets" >> "$out/asc-release-profiles.log" 2>&1 \
        || { sed 's/^/[testflight]   /' "$out/asc-release-profiles.log" | tail -5; die "could not refresh the widget extension's release profiles (see $out/asc-release-profiles.log)"; }
      manual_profiles=1
    fi
    if [[ "$2" == iOS && -n "${watch_app:-}" && "$manual_watch_profile" == 0 ]]; then
      SOCIALHUB_RELEASE_BUILD="$build" apple/build/asc-release-profiles --watch-only --bundle-id dev.socialhub.app.watchkitapp \
        >> "$out/asc-release-profiles.log" 2>&1 || die "could not refresh the Watch release profile (see $out/asc-release-profiles.log)"
      manual_watch_profile=1
    fi
    rm -rf "$out/export-$1"
    run_logged "export-$1-manual" 'error:|\*\* EXPORT (SUCCEEDED|FAILED)|Upload|Uploaded' \
      xcodebuild -exportArchive -archivePath "$out/$1.xcarchive" -exportOptionsPlist "$(manual_options "$2")" \
      -exportPath "$out/export-$1" ${auth[@]+"${auth[@]}"} || true
  fi
  grep -q "EXPORT SUCCEEDED" "$log" || die "export/upload of $2 failed"
  uploaded+=("$2")
}
(( ios )) && export_upload SocialHub-iOS iOS
(( mac )) && export_upload SocialHub-macOS macOS

trap - EXIT
# App Store Connect status helper, compiled while this script holds the Xcode lock, so that
# polling (scripts/apple-remote-release.sh) runs a small binary instead of the Swift compiler.
rm -f apple/build/asc-build-status
xcrun swiftc -O -o apple/build/asc-build-status apple/scripts/asc-build-status.swift > "$out/asc-build-status.log" 2>&1 \
  || say "note: could not compile apple/scripts/asc-build-status.swift (see $out/asc-build-status.log)"
say "uploaded: ${uploaded[*]} — SocialHub $version ($build), commit $short"
say "App Store Connect > Apps > SocialHub > TestFlight > iOS / macOS builds: build $build appears after processing (~10-30 min)"
say "What to Test notes: $root/apple/TESTFLIGHT_NOTES.md (paste them, or set them with the API key:"
say "  xcrun swift apple/scripts/asc-build-status.swift --bundle-id dev.socialhub.app --build $build --whats-new apple/TESTFLIGHT_NOTES.md)"
say "If the build shows 'Missing Compliance', answer the export compliance questions (apple/README.md \"Export compliance\")."
