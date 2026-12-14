#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-debug}"
case "$mode" in
    debug|release) ;;
    *) echo "Use debug or release" >&2; exit 2 ;;
esac
build="$(awk '$1 == "CURRENT_PROJECT_VERSION:" {gsub(/"/, "", $2); print $2}' project.yml)"
version="$(awk '$1 == "MARKETING_VERSION:" {gsub(/"/, "", $2); print $2}' project.yml)"
minimum="$(awk '$1 == "macOS:" {gsub(/"/, "", $2); print $2}' project.yml)"
if ! [[ "$build" =~ ^[0-9]+$ && "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$minimum" =~ ^[0-9]+\.[0-9]+$ ]]; then
    echo "Check the version and macOS deployment target in project.yml" >&2
    exit 1
fi
swift build -c "$mode" --product MediaPlayer
bin="$(swift build -c "$mode" --show-bin-path)"
bundle="$PWD/.local/Player.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$bin/MediaPlayer" "$bundle/Contents/MacOS/Player.new"
mv "$bundle/Contents/MacOS/Player.new" "$bundle/Contents/MacOS/Player"
sed -e 's/$(EXECUTABLE_NAME)/Player/g' -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/cloud.kater.player.mac/g' \
    -e 's/$(CURRENT_PROJECT_VERSION)/'"$build"'/g' -e 's/$(MARKETING_VERSION)/'"$version"'/g' \
    Config/Info.plist > "$bundle/Contents/Info.plist"
cp Config/Player.icns "$bundle/Contents/Resources/Player.icns"
plutil -insert LSMinimumSystemVersion -string "$minimum" "$bundle/Contents/Info.plist"
plutil -insert CFBundleIconFile -string Player.icns "$bundle/Contents/Info.plist"
# Snapshot archives have no .git directory. Set the revision before signing.
if [[ -n "${KATER_MAC_REVISION:-}" ]]; then
    [[ "$KATER_MAC_REVISION" =~ ^[0-9a-f]{12}(-modified)?$ ]] || { echo "Invalid Mac revision" >&2; exit 2; }
    plutil -insert PlayerRevision -string "$KATER_MAC_REVISION" "$bundle/Contents/Info.plist"
elif revision="$(git rev-parse --short=12 HEAD 2>/dev/null)" && [[ "$revision" =~ ^[0-9a-f]{12}$ ]]; then
    if [[ -n "$(git status --porcelain -- Sources Package.swift Config project.yml scripts/build-mac.sh)" ]]; then
        revision="$revision-modified"
    fi
    plutil -insert PlayerRevision -string "$revision" "$bundle/Contents/Info.plist"
fi
DEVELOPER_DIR="${developer:-${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}}" xcrun xcstringstool compile Sources/MediaPlayer/Localizable.xcstrings \
    --output-directory "$bundle/Contents/Resources"
plutil -lint "$bundle/Contents/Info.plist"
# Keep one designated requirement across local updates. A configured
# certificate that is missing or expired must fail the build.
identity="${KATER_MAC_SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    identity="$(git config --local --get kater.macSigningIdentity 2>/dev/null || true)"
fi
if [[ -z "$identity" ]]; then
    echo "Using ad hoc signing. Keychain access may need approval after updates." >&2
    identity=-
fi
codesign --force --sign "$identity" "$bundle"
codesign --verify --strict "$bundle"
echo "$bundle"
