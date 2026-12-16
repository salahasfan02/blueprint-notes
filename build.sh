#!/bin/sh
# Builds BlueprintNotes.app next to this script. Usage: ./build.sh && open BlueprintNotes.app
set -e
cd "$(dirname "$0")"
APP=BlueprintNotes.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
# Universal binary: runs natively on Apple Silicon and Intel Macs.
TMP=$(mktemp -d)
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library -target $ARCH-apple-macos14 main.swift -o "$TMP/$ARCH"
done
lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$APP/Contents/MacOS/BlueprintNotes"
rm -rf "$TMP"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Blueprint Notes</string>
  <key>CFBundleIdentifier</key><string>com.salahasfan.blueprintnotes</string>
  <key>CFBundleExecutable</key><string>BlueprintNotes</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
codesign -s - --force "$APP"
echo "Built $APP"
