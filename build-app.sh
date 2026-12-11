#!/bin/sh
# Build Haritori and install it as /Applications/Haritori.app (the only copy: none is kept in this folder).
# Quit a running Haritori first. release.sh reuses this with APP (where to build) and BIN (a ready binary).
set -e
cd "$(dirname "$0")"
[ -n "$BIN" ] || { swift build -c release; BIN=.build/release/Haritori; }
APP="${APP:-/Applications/Haritori.app}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/Scissors.icns"
cp "$BIN" "$APP/Contents/MacOS/Haritori"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Haritori</string>
    <key>CFBundleExecutable</key><string>Haritori</string>
    <key>CFBundleIconFile</key><string>Scissors</string>
    <!-- The old name stays in the identifier: changing it would drop the Screen Recording permission and the settings. -->
    <key>CFBundleIdentifier</key><string>local.sniplite.mac</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.2.0</string>
    <key>CFBundleVersion</key><string>5</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF
# Sign with the local self-signed certificate so the Screen Recording permission survives rebuilds;
# without it (another Mac), fall back to ad-hoc, where macOS asks for the permission after every build.
ID="SnipLite Local Signing"
security find-certificate -c "$ID" >/dev/null 2>&1 || ID=-
codesign --force --sign "$ID" "$APP"
echo "Installed $APP"
