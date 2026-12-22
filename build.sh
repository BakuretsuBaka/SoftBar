#!/bin/sh
# Builds SoftBar.app next to this script.
set -e
cd "$(dirname "$0")"

rm -rf SoftBar.app
mkdir -p SoftBar.app/Contents/MacOS
# Universal binary: Intel and Apple silicon.
for arch in x86_64 arm64; do
  swiftc -O -target $arch-apple-macosx13.0 main.swift -o SoftBar.app/SoftBar-$arch
done
lipo -create SoftBar.app/SoftBar-x86_64 SoftBar.app/SoftBar-arm64 -output SoftBar.app/Contents/MacOS/SoftBar
rm SoftBar.app/SoftBar-x86_64 SoftBar.app/SoftBar-arm64

cat > SoftBar.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.softbar</string>
  <key>CFBundleName</key><string>SoftBar</string>
  <key>CFBundleExecutable</key><string>SoftBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - SoftBar.app
