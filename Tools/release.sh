#!/bin/bash
# Builds a universal Release build of Plen and packages it as dist/Plen-<version>.dmg.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate
xcodebuild -project Plen.xcodeproj -scheme Plen -configuration Release -derivedDataPath build \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO clean build | grep -E "error|BUILD" || true

app=build/Build/Products/Release/Plen.app
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
codesign --verify --deep --strict "$app"

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"

mkdir -p dist
dmg="dist/Plen-$version.dmg"
rm -f "$dmg"
hdiutil create -volname "Plen" -srcfolder "$stage" -fs HFS+ -format UDZO -imagekey zlib-level=9 -quiet "$dmg"
echo "$dmg"
