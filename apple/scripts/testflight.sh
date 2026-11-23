#!/usr/bin/env bash
# Build and upload the iOS app to TestFlight. Run ON THE MAC (Xcode 26, signed in to the Apple
# developer account in Xcode > Settings > Accounts), from a clean checkout of main:
#
#   DEVELOPMENT_TEAM=<team id> apple/scripts/testflight.sh            # archive + upload
#   DEVELOPMENT_TEAM=<team id> apple/scripts/testflight.sh --no-upload # archive + checks only
#
# What it does:
# 1. git pull --ff-only (refuses a dirty tree), xcodegen generate.
# 2. Archives scheme SocialHub_iOS (Release) with Automatic signing and -allowProvisioningUpdates,
#    so Xcode regenerates the provisioning profile when App ID capabilities changed (e.g. NFC Tag
#    Reading, enabled 23 Nov 2026). Build number = UTC timestamp (always increasing).
# 3. Verifies the signed app: NFC entitlement (com.apple.developer.nfc.readersession.formats
#    contains NDEF) in both the app signature and the embedded provisioning profile, and
#    NFCReaderUsageDescription in Info.plist. Fails loudly if any is missing.
# 4. Exports with method app-store-connect / destination upload (Xcode uploads with the signed-in
#    account; App Store Connect API keys work too via -authenticationKey* flags if configured).
# Nothing here prints credentials. The team id is not secret but stays out of the repository.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$root"
upload=1
[[ "${1:-}" == "--no-upload" ]] && upload=0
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

xcodegen generate --spec apple/project.yml
xcodebuild archive -project apple/SocialHub.xcodeproj -scheme SocialHub_iOS -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$out/SocialHub.xcarchive" -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" CODE_SIGN_STYLE=Automatic CURRENT_PROJECT_VERSION="$build" \
  | tee "$out/archive.log" | grep -E "error:|ARCHIVE (SUCCEEDED|FAILED)" || true
grep -q "ARCHIVE SUCCEEDED" "$out/archive.log" || die "archive failed (see $out/archive.log)"

app="$out/SocialHub.xcarchive/Products/Applications/SocialHub.app"
codesign -d --entitlements :- "$app" > "$out/entitlements.plist" 2>/dev/null
grep -q "com.apple.developer.nfc.readersession.formats" "$out/entitlements.plist" && grep -q "NDEF" "$out/entitlements.plist" \
  || die "the signed app lacks the NFC entitlement: enable NFC Tag Reading on App ID dev.socialhub.app and rerun"
security cms -D -i "$app/embedded.mobileprovision" > "$out/profile.plist" 2>/dev/null || die "no embedded provisioning profile"
grep -q "com.apple.developer.nfc.readersession.formats" "$out/profile.plist" \
  || die "the provisioning profile lacks NFC: it was made before the capability was enabled; delete it in Xcode (Settings > Accounts > Manage Certificates/Profiles) or the developer portal and rerun"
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
