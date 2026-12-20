#!/bin/sh
# Package the existing Release build. Run ./build-app.sh first.
set -eu
cd "$(dirname "$0")/.."
app=.build/AiMonit.app
out=.build/preview
base=AiMonit-0.1.0-arm64
stage=$(mktemp -d "$PWD/.build/preview.XXXXXX")
trap 'rm -rf "$stage"' EXIT

verify_app() {
  codesign --verify --strict "$1"
  codesign -dv "$1" 2>&1 | grep -Fx 'Signature=adhoc'
  test "$(lipo -archs "$1/Contents/MacOS/AiMonit")" = arm64
  test "$(plutil -extract CFBundleShortVersionString raw "$1/Contents/Info.plist")" = 0.1.0
  test "$(plutil -extract LSMinimumSystemVersion raw "$1/Contents/Info.plist")" = 14.0
}

verify_app "$app"
mkdir -p "$out" "$stage/disk"
ditto "$app" "$stage/disk/AiMonit.app"
ln -s /Applications "$stage/disk/Applications"
hdiutil create -ov -format UDZO -fs HFS+ -volname AiMonit \
  -srcfolder "$stage/disk" "$out/$base.dmg"
hdiutil verify "$out/$base.dmg"
ditto -c -k --keepParent "$app" "$stage/$base.zip"
ditto -x -k "$stage/$base.zip" "$stage/extracted"
verify_app "$stage/extracted/AiMonit.app"
mv "$stage/$base.zip" "$out/"
cd "$out"
shasum -a 256 "$base.dmg" "$base.zip" > SHA256SUMS.txt
shasum -a 256 -c SHA256SUMS.txt
