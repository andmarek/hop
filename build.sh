#!/bin/bash
# Builds Hop.app next to this script. Only needs Apple's Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --product Hop
bin="$(swift build -c release --show-bin-path)/Hop"

rm -rf Hop.app
mkdir -p Hop.app/Contents/MacOS Hop.app/Contents/Resources
cp "$bin" Hop.app/Contents/MacOS/Hop

if [ ! -f .build/AppIcon.icns ]; then
  mkdir -p .build/AppIcon.iconset
  swift scripts/icon.swift .build/AppIcon.iconset
  iconutil -c icns .build/AppIcon.iconset -o .build/AppIcon.icns
fi
cp .build/AppIcon.icns Hop.app/Contents/Resources/

cat > Hop.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Hop</string>
  <key>CFBundleIdentifier</key><string>local.hop.launcher</string>
  <key>CFBundleExecutable</key><string>Hop</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - Hop.app
echo "Built $PWD/Hop.app"
