#!/bin/sh
set -eu
cd "$(dirname "$0")"
swift build -c release
contents=.build/AiMonit.app/Contents
mkdir -p "$contents/MacOS" "$contents/Resources"
cp .build/release/AiMonit "$contents/MacOS/"
cp -R Sources/AiMonit/*.lproj "$contents/Resources/"
swift Tools/Icon.swift
iconutil -c icns .build/AiMonit.iconset -o "$contents/Resources/AiMonit.icns"
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIconFile</key><string>AiMonit.icns</string>
<key>CFBundleName</key><string>AiMonit</string>
<key>CFBundleExecutable</key><string>AiMonit</string>
<key>CFBundleIdentifier</key><string>org.aimonit.desktop</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
codesign --force --sign - .build/AiMonit.app
plutil -lint "$contents/Info.plist" "$contents"/Resources/*.lproj/Localizable.strings
for language in en fr; do
  test -s "$contents/Resources/$language.lproj/Localizable.strings"
done
test -s "$contents/Resources/AiMonit.icns"
codesign --verify --strict .build/AiMonit.app
