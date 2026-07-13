#!/bin/bash
# Builds MeetingReminder and wraps it in a proper .app bundle.
# A real bundle (with Info.plist + code signature + stable bundle id) is what
# lets macOS show the Calendar-permission prompt and remember the grant, and
# what SMAppService needs for Launch-at-Login.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="MeetingReminder"
BUNDLE_ID="com.example.meetingreminder"
VERSION="1.0"
APP_DIR="build/${APP_NAME}.app"

echo "==> Compiling (release)…"
swift build -c release

echo "==> Assembling ${APP_DIR}…"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
cp ".build/release/${APP_NAME}" "$APP_DIR/Contents/MacOS/${APP_NAME}"

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>     <string>Meeting Reminder</string>
    <key>CFBundleExecutable</key>      <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>      <string>${BUNDLE_ID}</string>
    <key>CFBundleVersion</key>         <string>${VERSION}</string>
    <key>CFBundleShortVersionString</key> <string>${VERSION}</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>LSMinimumSystemVersion</key>  <string>14.0</string>
    <key>LSUIElement</key>             <true/>
    <key>NSCalendarsUsageDescription</key>
        <string>Meeting Reminder reads your calendar to alert you before meetings start.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
        <string>Meeting Reminder reads your calendar to alert you before meetings start.</string>
</dict>
</plist>
PLIST

echo "==> Ad-hoc code signing…"
codesign --force --deep --sign - "$APP_DIR"

echo ""
echo "✅ Built ${APP_DIR}"
echo "   Run it with:   open \"${APP_DIR}\""
echo "   (First launch will ask for Calendar access — click Allow.)"
