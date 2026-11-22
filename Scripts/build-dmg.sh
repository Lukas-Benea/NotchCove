#!/bin/zsh
# Release-Build von NotchCove und DMG mit „Programme“-Verknüpfung.
# Ergebnis: dist/NotchCove.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

[[ -d Vendor/build/MediaRemoteAdapter.framework ]] || Scripts/build-mediaremote-adapter.sh

xcodebuild -project NotchCove.xcodeproj -scheme NotchCove -configuration Release \
  -derivedDataPath build/release -allowProvisioningUpdates build | grep -E "error|BUILD" || true

APP=build/release/Build/Products/Release/NotchCove.app
[[ -d "$APP" ]] || { echo "Build fehlgeschlagen"; exit 1; }
codesign --verify --deep --strict "$APP"

STAGING=$(mktemp -d)
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Programme"
mkdir -p dist
rm -f dist/NotchCove.dmg
hdiutil create -volname "NotchCove" -srcfolder "$STAGING" -ov -format UDZO dist/NotchCove.dmg >/dev/null
rm -rf "$STAGING"
echo "OK: dist/NotchCove.dmg ($(du -h dist/NotchCove.dmg | cut -f1))"
