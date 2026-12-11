#!/bin/sh
# Build a universal (Apple silicon + Intel) Haritori.app and pack it as dist/Haritori-<version>.dmg.
set -e
cd "$(dirname "$0")"
mkdir -p dist
# Both architectures build into the same .build/release, so copy each one out before the next.
for arch in arm64 x86_64; do
    swift build -c release --triple "$arch-apple-macosx14.0"
    cp .build/release/Haritori "dist/Haritori.$arch"
done
lipo -create dist/Haritori.arm64 dist/Haritori.x86_64 -output dist/Haritori.bin
STAGE=$(mktemp -d)
APP="$STAGE/Haritori.app" BIN=dist/Haritori.bin ./build-app.sh
rm dist/Haritori.bin dist/Haritori.arm64 dist/Haritori.x86_64
ln -s /Applications "$STAGE/Applications"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$STAGE/Haritori.app/Contents/Info.plist")
hdiutil create -volname Haritori -srcfolder "$STAGE" -ov -format UDZO "dist/Haritori-$VERSION.dmg" >/dev/null
rm -rf "$STAGE"
echo "dist/Haritori-$VERSION.dmg"
