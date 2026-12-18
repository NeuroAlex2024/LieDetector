#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
dest="${LD_APP_DEST:-$PWD/Lie detector.app}"
tmp=$(mktemp -d)
app="$tmp/Lie detector.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp mac/Pulse.icns mac/Room.m4a mac/Drill.m4a "$app/Contents/Resources/"
cp mac/Info.plist "$app/Contents/"
bash mac/runtime.sh > "$app/Contents/Resources/root"
swiftc -parse-as-library -O -swift-version 5 mac/*.swift -o "$app/Contents/MacOS/LieDetector"
codesign --force -s - "$app"
codesign --verify "$app"
if [ -e "$dest" ]; then
  test -f "$dest/Contents/MacOS/applet" || test -f "$dest/Contents/MacOS/LieDetector"
  mv "$dest" "$tmp/previous.app"
fi
mv "$app" "$dest"
echo "$dest"
