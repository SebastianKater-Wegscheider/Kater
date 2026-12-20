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
swift build -c "$mode" --product Kater
bin="$(swift build -c "$mode" --show-bin-path)"
bundle="$PWD/.local/Kater.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp LICENSE Config/PrivacyInfo.xcprivacy Config/DevelopmentNotices.txt "$bundle/Contents/Resources/"
cp "$bin/Kater" "$bundle/Contents/MacOS/Kater.new"
mv "$bundle/Contents/MacOS/Kater.new" "$bundle/Contents/MacOS/Kater"
# SwiftPM leaves the dynamic media framework next to its executable.
# The packaged app must also run away from this checkout.
mkdir -p "$bundle/Contents/Frameworks"
ditto "$bin/liblibsmb2.dylib" "$bundle/Contents/Frameworks/liblibsmb2.dylib"
ditto "$bin/Libmpv.framework" "$bundle/Contents/Frameworks/Libmpv.framework"
install_name_tool -add_rpath '@executable_path/../Frameworks' "$bundle/Contents/MacOS/Kater"
for resource in MPVUI_MPVCore.bundle MPVUI_MPVUI.bundle; do
    ditto "$bin/$resource" "$bundle/Contents/Resources/$resource"
done
sed -e 's/$(EXECUTABLE_NAME)/Kater/g' -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/cloud.kater.player.mac/g' \
    -e 's/$(CURRENT_PROJECT_VERSION)/'"$build"'/g' -e 's/$(MARKETING_VERSION)/'"$version"'/g' \
    Config/Info.plist > "$bundle/Contents/Info.plist"
# Compile the same layered icon as the Xcode target, including the Finder fallback.
developer="${DEVELOPER_DIR:-$(xcode-select -p)}"
if [[ "$developer" == */CommandLineTools && -d /Applications/Xcode.app ]]; then
    developer=/Applications/Xcode.app/Contents/Developer
fi
DEVELOPER_DIR="$developer" xcrun actool Config/Kater.icon Config/Brand.xcassets --compile "$bundle/Contents/Resources" \
    --app-icon Kater --platform macosx --target-device mac --minimum-deployment-target "$minimum" \
    --standalone-icon-behavior all \
    --output-partial-info-plist "$PWD/.local/Kater-icon.plist" --output-format human-readable-text --warnings --notices
/usr/libexec/PlistBuddy -c "Merge .local/Kater-icon.plist" "$bundle/Contents/Info.plist"
plutil -insert LSMinimumSystemVersion -string "$minimum" "$bundle/Contents/Info.plist"
# Snapshot archives have no .git directory. Set the revision before signing.
if [[ -n "${KATER_MAC_REVISION:-}" ]]; then
    [[ "$KATER_MAC_REVISION" =~ ^[0-9a-f]{12}(-modified)?$ ]] || { echo "Invalid Mac revision" >&2; exit 2; }
    plutil -insert PlayerRevision -string "$KATER_MAC_REVISION" "$bundle/Contents/Info.plist"
elif revision="$(git rev-parse --short=12 HEAD 2>/dev/null)" && [[ "$revision" =~ ^[0-9a-f]{12}$ ]]; then
    if [[ -n "$(git status --porcelain -- Sources Package.swift LICENSE Config project.yml scripts/build-mac.sh)" ]]; then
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
codesign --force --sign "$identity" "$bundle/Contents/Frameworks/liblibsmb2.dylib"
codesign --force --sign "$identity" "$bundle/Contents/Frameworks/Libmpv.framework"
codesign --force --sign "$identity" "$bundle"
codesign --verify --strict "$bundle"
echo "$bundle"
