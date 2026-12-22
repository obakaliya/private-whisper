#!/usr/bin/env bash

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH="/Applications/Private Whisper.app"
APP_EXECUTABLE="$APP_PATH/Contents/MacOS/PrivateWhisper"

/bin/rm -rf "$APP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS"
mkdir -p "$APP_PATH/Contents/Resources"
cp "$REPO_DIR/assets/icons/AppIcon.icns" "$APP_PATH/Contents/Resources/AppIcon.icns"

cat > "$APP_PATH/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDisplayName</key>
    <string>Private Whisper</string>
    <key>CFBundleExecutable</key>
    <string>PrivateWhisper</string>
    <key>CFBundleIdentifier</key>
    <string>com.obakaliya.private-whisper</string>
    <key>CFBundleName</key>
    <string>Private Whisper</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSUIElement</key>
    <false/>
    <key>NSAccessibilityUsageDescription</key>
    <string>Private Whisper uses Accessibility to insert transcribed text into the active app.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Private Whisper uses the microphone for live dictation.</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
</dict>
</plist>
EOF

printf 'APPL????' > "$APP_PATH/Contents/PkgInfo"

swiftc \
    -parse-as-library \
    -framework AppKit \
    -framework ApplicationServices \
    -framework CoreGraphics \
    "$REPO_DIR/macos/PrivateWhisper/PrivateWhisperApp.swift" \
    -o "$APP_EXECUTABLE"

chmod +x "$APP_EXECUTABLE"
codesign --force --deep --sign - \
    --identifier "com.obakaliya.private-whisper" \
    "$APP_PATH"

/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -f "$APP_PATH"

echo "Private Whisper is installed in /Applications."
