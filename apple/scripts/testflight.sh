#!/usr/bin/env bash
# Build and upload the iOS app to TestFlight. Run ON THE MAC (Xcode 26, signed in to the Apple
# developer account in Xcode > Settings > Accounts), from a clean checkout of main:
#
#   DEVELOPMENT_TEAM=<team id> apple/scripts/testflight.sh            # archive + upload
#   DEVELOPMENT_TEAM=<team id> apple/scripts/testflight.sh --no-upload # archive + checks only
#   DEVELOPMENT_TEAM=<team id> apple/scripts/testflight.sh --skip-tests # archive without mac-check
#
# Apple builds and tests run only here, on Marco's Mac (owner rule, 23 Nov 2026). Step 0 runs
# apple/scripts/mac-check.sh (kit tests, fixtures, UI tests on iPhone + iPad, macOS build,
# screenshot comparison); the archive is built only when it passes.
#
# What it does:
# 1. git pull --ff-only (refuses a dirty tree), xcodegen generate.
# 2. Archives scheme SocialHub_iOS (Release) with Automatic signing and -allowProvisioningUpdates,
#    so Xcode regenerates the provisioning profile when App ID capabilities changed (e.g. NFC Tag
#    Reading, enabled 23 Nov 2026). Build number = UTC timestamp (always increasing).
# 3. Verifies the signed app: NFC entitlement (com.apple.developer.nfc.readersession.formats
#    contains TAG) in both the app signature and the embedded provisioning profile, and
#    NFCReaderUsageDescription in Info.plist. Fails loudly if any is missing.
# 4. Exports with method app-store-connect / destination upload (Xcode uploads with the signed-in
#    account; App Store Connect API keys work too via -authenticationKey* flags if configured).
# Nothing here prints credentials. The team id is not secret but stays out of the repository.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
upload=1 tests=1
for arg in "$@"; do
  case "$arg" in
    --no-upload) upload=0 ;;
    --skip-tests) tests=0 ;;
    *) echo "testflight: unknown option $arg" >&2; exit 1 ;;
  esac
done
die() { echo "testflight: $*" >&2; exit 1; }
[[ "$(uname)" == Darwin ]] || die "run this on the Mac"
[[ -n "${DEVELOPMENT_TEAM:-}" ]] || die "set DEVELOPMENT_TEAM to the Apple team id"
command -v xcodegen >/dev/null || die "brew install xcodegen"
[[ -z "$(git status --porcelain)" ]] || die "working tree is not clean"
git pull --ff-only
commit="$(git rev-parse --short HEAD)"
build="$(date -u +%Y%m%d%H%M)"
out="$root/apple/build/testflight-$build"
mkdir -p "$out"

if (( tests )); then
  "$root/apple/scripts/mac-check.sh" || die "mac-check failed: fix it (or --skip-tests when Marco decides)"
fi
if (( ! tests )); then "$root/apple/scripts/build-signal-import.sh"; fi
xcodegen generate --spec apple/project.yml
xcodebuild archive -project apple/SocialHub.xcodeproj -scheme SocialHub_iOS -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$out/SocialHub.xcarchive" -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" CODE_SIGN_STYLE=Automatic CURRENT_PROJECT_VERSION="$build" \
  | tee "$out/archive.log" | grep -E "error:|ARCHIVE (SUCCEEDED|FAILED)" || true
grep -q "ARCHIVE SUCCEEDED" "$out/archive.log" || die "archive failed (see $out/archive.log)"

app="$out/SocialHub.xcarchive/Products/Applications/SocialHub.app"
codesign -d --entitlements :- "$app" > "$out/entitlements.plist" 2>/dev/null
nfc_key=com.apple.developer.nfc.readersession.formats
app_formats="$(/usr/libexec/PlistBuddy -c "Print :$nfc_key" "$out/entitlements.plist")" \
  || die "the signed app lacks the NFC entitlement: enable NFC Tag Reading on App ID dev.socialhub.app and rerun"
[[ "$app_formats" =~ [[:space:]]TAG[[:space:]] && ! "$app_formats" =~ [[:space:]]NDEF[[:space:]] ]] \
  || die "the signed app must use TAG without the deprecated NDEF entitlement"
security cms -D -i "$app/embedded.mobileprovision" > "$out/profile.plist" 2>/dev/null || die "no embedded provisioning profile"
profile_formats="$(/usr/libexec/PlistBuddy -c "Print :Entitlements:$nfc_key" "$out/profile.plist")" \
  || die "the provisioning profile lacks the NFC entitlement"
[[ "$profile_formats" =~ [[:space:]]TAG[[:space:]] ]] \
  || die "the provisioning profile lacks TAG: regenerate the profile with NFC Tag Reading enabled"
/usr/libexec/PlistBuddy -c "Print :NFCReaderUsageDescription" "$app/Info.plist" >/dev/null || die "Info.plist lacks NFCReaderUsageDescription"
echo "testflight: build $build ($commit) signed with NFC entitlement and profile"

(( upload )) || { echo "testflight: archive at $out (not uploaded)"; exit 0; }
cat > "$out/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>${DEVELOPMENT_TEAM}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$out/SocialHub.xcarchive" -exportOptionsPlist "$out/ExportOptions.plist" \
  -exportPath "$out/export" -allowProvisioningUpdates | tee "$out/export.log" | grep -E "error:|EXPORT (SUCCEEDED|FAILED)|Upload" || true
grep -q "EXPORT SUCCEEDED" "$out/export.log" || die "upload failed (see $out/export.log)"
echo "testflight: uploaded build $build ($commit); it appears in TestFlight after App Store processing (~10-30 min)"
