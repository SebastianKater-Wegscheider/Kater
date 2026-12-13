#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --target MediaCore
bin="$(swift build -c release --show-bin-path)"
mkdir -p .local
swiftc -parse-as-library -O -swift-version 6 -target "$(uname -m)-apple-macos26.0" \
    -I "$bin/Modules" "$bin"/MediaCore.build/*.swift.o \
    Sources/MediaPlayer/{Art,Browse,Library,Navigation,NowPlaying,Playback,ReportView,SourcesView}.swift \
    scripts/check-starts.swift -o .local/CheckStarts
.local/CheckStarts "$@"
