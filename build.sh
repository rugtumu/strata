#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
swift build --disable-sandbox -c release
APP="$PWD/dist/Strata.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
BIN_DIR="$(swift build --disable-sandbox -c release --show-bin-path)"
cp "$BIN_DIR/Strata" "$APP/Contents/MacOS/Strata"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
print "Hazır: $APP"
