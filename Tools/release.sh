#!/bin/bash
# Builds a universal Plen, signs it with Developer ID, has Apple notarise it,
# and packages the stapled app as dist/Plen-<version>.dmg.
#
# Signing and notarisation go through the Apple account signed in to Xcode
# (team 7W68DM53T4), so there are no certificates or passwords to manage here.
set -euo pipefail
cd "$(dirname "$0")/.."

team=7W68DM53T4
archive=build/Plen.xcarchive
quiet() { grep -E "error|SUCCEEDED|FAILED" || true; }

xcodegen generate
rm -rf "$archive" build/upload build/notarized
xcodebuild -project Plen.xcodeproj -scheme Plen -configuration Release -derivedDataPath build \
  -archivePath "$archive" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM=$team \
  -allowProvisioningUpdates archive 2>&1 | quiet

# Re-signs with Developer ID and submits to the notary service.
xcodebuild -exportArchive -archivePath "$archive" -exportPath build/upload \
  -exportOptionsPlist Tools/ExportOptions.plist -allowProvisioningUpdates 2>&1 | quiet

echo "Waiting for notarisation..."
for _ in $(seq 1 60); do
  if xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath build/notarized >/dev/null 2>&1; then break; fi
  sleep 20
done

app=build/notarized/Plen.app
[ -d "$app" ] || { echo "Notarisation did not finish; check Xcode's Organizer." >&2; exit 1; }
xcrun stapler validate "$app"
spctl -a -vv "$app"

version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"

mkdir -p dist
dmg="dist/Plen-$version.dmg"
rm -f "$dmg"
hdiutil create -volname "Plen" -srcfolder "$stage" -fs HFS+ -format UDZO -imagekey zlib-level=9 -quiet "$dmg"
echo "$dmg"
