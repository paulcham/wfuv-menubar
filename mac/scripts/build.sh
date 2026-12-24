#!/bin/bash
# Builds "WFUV Menu Bar.app" into mac/build, for both Apple silicon and Intel Macs.
# Usage: mac/scripts/build.sh [version]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-0.0.0}"
NAME="WFUV Menu Bar"
APP="build/$NAME.app"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library -target "$ARCH-apple-macos13.0" \
    Sources/*.swift -o "build/$ARCH"
done
lipo -create build/arm64 build/x86_64 -output "$APP/Contents/MacOS/$NAME"
rm build/arm64 build/x86_64

cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/Fonts "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$VERSION" "$APP/Contents/Info.plist"

# "-" is a local signature, not one registered with Apple.
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "Built mac/$APP ($VERSION)"
