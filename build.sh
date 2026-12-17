#!/bin/bash
set -euo pipefail

APP_DIR="${1:-./DDCMenuBar.app}"

echo "Building DDCMenuBar..."
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

swiftc -O \
    -target arm64-apple-macosx13.0 \
    -framework Cocoa \
    -framework SwiftUI \
    -framework IOKit \
    Sources/DDCMenuBar/DDCController.swift \
    Sources/DDCMenuBar/PopoverView.swift \
    Sources/DDCMenuBar/main.swift \
    -o "$APP_DIR/Contents/MacOS/DDCMenuBar"

cp Resources/Info.plist "$APP_DIR/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"

chmod +x "$APP_DIR/Contents/MacOS/DDCMenuBar"
xattr -cr "$APP_DIR"
codesign --force --deep --sign - "$APP_DIR"

echo "Built $APP_DIR"
