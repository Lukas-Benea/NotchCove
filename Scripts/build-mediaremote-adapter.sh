#!/bin/zsh
# Baut MediaRemoteAdapter.framework (github.com/ungive/mediaremote-adapter, BSD-3)
# ohne CMake direkt mit clang. Ergebnis: Vendor/build/MediaRemoteAdapter.framework
set -euo pipefail
cd "$(dirname "$0")/.."
SRC=Vendor/mediaremote-adapter
OUT=Vendor/build
FW=$OUT/MediaRemoteAdapter.framework
rm -rf "$FW"
mkdir -p "$FW/Versions/A/Resources" "$FW/Versions/A/Headers"

sources=(env get globals keys now_playing repeat seek send shuffle speed stream test)
files=()
for s in $sources; do files+=("$SRC/src/adapter/$s.m"); done
files+=("$SRC/src/private/MediaRemote.m" "$SRC/src/utility/Debounce.m" "$SRC/src/utility/helpers.m")

xcrun clang -dynamiclib -fobjc-arc -fvisibility=default -O2 \
  -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
  -I "$SRC/include" -I "$SRC/src" \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
  -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
  -o "$FW/Versions/A/MediaRemoteAdapter" $files

cp "$SRC/include/MediaRemoteAdapter.h" "$FW/Versions/A/Headers/"
cat > "$FW/Versions/A/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
  <key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
  <key>CFBundleName</key><string>MediaRemoteAdapter</string>
  <key>CFBundlePackageType</key><string>FMWK</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>0.1.0</string>
</dict></plist>
PLIST
ln -sfh A "$FW/Versions/Current"
ln -sfh Versions/Current/MediaRemoteAdapter "$FW/MediaRemoteAdapter"
ln -sfh Versions/Current/Resources "$FW/Resources"
ln -sfh Versions/Current/Headers "$FW/Headers"
cp "$SRC/bin/mediaremote-adapter.pl" "$OUT/mediaremote-adapter.pl"
codesign --force --sign - "$FW" >/dev/null
echo "OK: $FW"
