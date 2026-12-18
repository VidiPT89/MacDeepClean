#!/bin/bash
# Builds the Release app, signed to run on this Mac, and leaves it in build/MacDeepClean.app.
# Sharing it with other Macs needs a Developer ID signature and notarization, which this does not do.
set -euo pipefail
cd "$(dirname "$0")/.."

DERIVED="build/release"
xcodebuild -project MacDeepClean.xcodeproj -scheme MacDeepClean -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$DERIVED" build -quiet

rm -rf build/MacDeepClean.app
cp -R "$DERIVED/Build/Products/Release/MacDeepClean.app" build/MacDeepClean.app
codesign --verify --deep --strict build/MacDeepClean.app
echo "build/MacDeepClean.app"
