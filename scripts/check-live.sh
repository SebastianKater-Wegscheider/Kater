#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --target MediaCore
bin="$(swift build -c release --show-bin-path)"
mkdir -p .local
swiftc -parse-as-library -O -swift-version 6 -target "$(uname -m)-apple-macos26.0" \
    -I "$bin/Modules" "$bin"/MediaCore.build/*.swift.o \
    Sources/MediaPlayer/Playback.swift scripts/check-live.swift -o .local/CheckLive
.local/CheckLive "$@"
