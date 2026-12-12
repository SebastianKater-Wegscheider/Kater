#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-debug}"
swift build -c "$mode" --product MediaPlayer
bin="$(swift build -c "$mode" --show-bin-path)"
bundle="$PWD/.local/Player.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$bin/MediaPlayer" "$bundle/Contents/MacOS/Player.new"
mv "$bundle/Contents/MacOS/Player.new" "$bundle/Contents/MacOS/Player"
sed -e 's/$(EXECUTABLE_NAME)/Player/g' -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/cloud.kater.player.mac/g' \
    -e 's/$(CURRENT_PROJECT_VERSION)/1/g' -e 's/$(MARKETING_VERSION)/0.1.0/g' \
    Config/Info.plist > "$bundle/Contents/Info.plist"
cp Config/Player.icns "$bundle/Contents/Resources/Player.icns"
plutil -insert CFBundleIconFile -string Player.icns "$bundle/Contents/Info.plist"
plutil -lint "$bundle/Contents/Info.plist"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
echo "$bundle"
