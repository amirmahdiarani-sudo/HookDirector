#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

if ! command -v xcodebuild >/dev/null 2>&1 || ! xcodebuild -version >/dev/null 2>&1; then
  echo "Error: Full Xcode is required to compile an iOS .ipa locally."
  echo "Install Xcode from the Mac App Store, or push this repo to GitHub to auto-build via .github/workflows/build-ipa.yml."
  exit 1
fi

rm -rf build
mkdir -p build/Payload

echo "Building HookDirector (Release, iphoneos, unsigned)..."
xcodebuild \
  -project HookDirector.xcodeproj \
  -scheme HookDirector \
  -configuration Release \
  -sdk iphoneos \
  -destination "generic/platform=iOS" \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP_PATH="build/DerivedData/Build/Products/Release-iphoneos/HookDirector.app"
cp -R "$APP_PATH" build/Payload/

(
  cd build
  zip -qry HookDirector-unsigned.ipa Payload
)

echo "Done! IPA ready at: $ROOT_DIR/build/HookDirector-unsigned.ipa"
echo "Install on iPhone 15 Pro / 16 / 17 / 18 using AltStore, SideStore, or Sideloadly."
