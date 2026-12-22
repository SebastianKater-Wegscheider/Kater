#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest=.local/touch-check
xcodegen generate --spec ipod.yml
xcodebuild -project KaterTouch.xcodeproj -scheme KaterTouch -configuration Debug \
    -destination generic/platform=iOS -derivedDataPath "$dest" -jobs 2 \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO SWIFT_EMIT_LOC_STRINGS=YES \
    SWIFT_COMPILATION_MODE=wholemodule build
python3 scripts/check-localizations.py "$dest/Build/Intermediates.noindex/KaterTouch.build/Debug-iphoneos/KaterTouch.build"
app="$dest/Build/Products/Debug-iphoneos/KaterTouch.app"
python3 - "$app" <<'PY'
from pathlib import Path
import json
import plistlib
import re
import subprocess
import sys

app = Path(sys.argv[1])
info = plistlib.loads((app / 'Info.plist').read_bytes())
if info['MinimumOSVersion'] != '15.0' or info['UIDeviceFamily'] != [1]:
    sys.exit('Expected phone family with minimum iOS 15.0')
if info['CFBundleIdentifier'] != 'cloud.kater.player.touch.dev' or 'CFBundleURLTypes' in info:
    sys.exit('Keep the development app separate from the shipping app and its URL schemes')
if 'audio' not in info['UIBackgroundModes']:
    sys.exit('Missing background audio')
icon = info['CFBundleIcons']['CFBundlePrimaryIcon']
if icon.get('CFBundleIconName') != 'Kater' or not any(
    (app / f'{name}@2x.png').is_file() for name in icon['CFBundleIconFiles']
):
    sys.exit('Missing Kater app icon for a 2x phone display')
assets = json.loads(subprocess.check_output(['xcrun', 'assetutil', '--info', app / 'Assets.car']))
if not any(asset.get('Name') == 'KaterMark' and asset.get('Scale') == 2
           and asset.get('Template Mode') == 'template' for asset in assets):
    sys.exit('Missing KaterMark template for a 2x phone display')
for binary in [app / info['CFBundleExecutable'], *app.glob('*.dylib')]:
    text = subprocess.check_output(['xcrun', 'otool', '-arch', 'arm64', '-l', binary], text=True)
    records = re.findall(r'cmd LC_BUILD_VERSION\s+cmdsize \d+\s+platform (\w+)\s+minos ([\d.]+)', text)
    if records != [('2', '15.0')]:
        sys.exit(f'Unexpected device target for {binary.name}: {records}')
print('Arm64 iOS 15 application checks passed')
PY
