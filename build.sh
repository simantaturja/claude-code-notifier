#!/bin/bash
# Build ClaudeCodeNotifier.app — native macOS notifier for Claude Code hooks.
# Produces a universal (arm64 + x86_64) binary with minimum OS macOS 13.
set -euo pipefail
cd "$(dirname "$0")"

APP="ClaudeCodeNotifier.app"
MIN_OS="13"
rm -rf "$APP" build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build
cp assets/AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.simantaturja.claude-code-notifier</string>
    <key>CFBundleName</key>
    <string>Claude Code Notifier</string>
    <key>CFBundleExecutable</key>
    <string>claude-code-notifier</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
EOF

swiftc main.swift -O -target "arm64-apple-macos$MIN_OS" -o build/claude-code-notifier-arm64
swiftc main.swift -O -target "x86_64-apple-macos$MIN_OS" -o build/claude-code-notifier-x86_64
lipo -create -output "$APP/Contents/MacOS/claude-code-notifier" \
    build/claude-code-notifier-arm64 build/claude-code-notifier-x86_64
rm -rf build

codesign --force --sign - "$APP"
echo "Built $PWD/$APP"
