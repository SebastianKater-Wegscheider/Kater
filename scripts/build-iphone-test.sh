#!/bin/bash
# SPDX-License-Identifier: MPL-2.0
# Build a side-by-side development copy with an already provisioned app ID.
set -euo pipefail
: "${KATER_TEST_BUNDLE_ID:?Set KATER_TEST_BUNDLE_ID to a separate development identifier}"
: "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM to your Apple development team}"
if [[ "$(printf %s "$KATER_TEST_BUNDLE_ID" | tr "[:upper:]" "[:lower:]")" == cloud.kater.player ]]; then
    echo "Choose a separate app identifier for Kater Test." >&2
    exit 1
fi

cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/KaterTest.XXXXXX")
echo "Development build directory $work"
mkdir "$work/App"
rsync -a Config Sources Tests LICENSE project.yml testflight.yml "$work/App/"
cd "$work/App"
# Keep the release URL scheme exclusively with Kater.
/usr/libexec/PlistBuddy -c 'Delete :CFBundleURLTypes' Config/DistributionMobile.plist
/usr/libexec/PlistBuddy -c 'Set :CFBundleDisplayName Kater Test' Config/DistributionMobile.plist
cat > iphone-test.yml <<'YAML'
include:
  - testflight.yml
name: KaterTest
targets:
  KaterMobile:
    sources:REPLACE:
      - path: Config/PrivacyInfo.xcprivacy
        buildPhase: resources
      - path: Config/KaterTest.icon
        type: file
        buildPhase: resources
    settings:
      base:
        ASSETCATALOG_COMPILER_APPICON_NAME: KaterTest
YAML
xcodegen generate --spec iphone-test.yml
xcodebuild -project KaterTest.xcodeproj -scheme KaterMobile -configuration Debug \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/DD" \
    PRODUCT_BUNDLE_IDENTIFIER="$KATER_TEST_BUNDLE_ID" DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
    CODE_SIGN_IDENTITY="Apple Development" SWIFT_EMIT_LOC_STRINGS=YES \
    COMPILER_INDEX_STORE_ENABLE=NO -jobs 2 build
app="$work/DD/Build/Products/Debug-iphoneos/Kater.app"
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = "$KATER_TEST_BUNDLE_ID"
test "$(plutil -extract CFBundleDisplayName raw "$app/Info.plist")" = "Kater Test"
test "$(plutil -extract CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName raw "$app/Info.plist")" = "KaterTest"
codesign --verify --strict "$app"
echo "$app"
