#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
developer="$(xcode-select -p)"
developer="${DEVELOPER_DIR:-$developer}"
if [[ "$developer" == */CommandLineTools ]]; then
    frameworks="$developer/Library/Developer/Frameworks"
    plugins="$developer/usr/lib/swift/host/plugins/testing"
    swift test --disable-xctest -Xswiftc "-F$frameworks" -Xswiftc -plugin-path -Xswiftc "$plugins" \
        -Xlinker "-F$frameworks" -Xlinker -rpath -Xlinker "$frameworks" \
        -Xlinker -rpath -Xlinker "$frameworks/../usr/lib" "$@"
else
    swift test "$@"
fi
