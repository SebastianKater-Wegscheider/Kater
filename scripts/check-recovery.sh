#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --target MediaCore
bin="$(swift build --show-bin-path)"
mkdir -p .local
swiftc -parse-as-library -swift-version 6 -target "$(uname -m)-apple-macos26.0" \
    -I "$bin/Modules" "$bin"/MediaCore.build/*.swift.o \
    Sources/MediaPlayer/{Library,Playback,ReportView}.swift scripts/check-recovery.swift -o .local/CheckRecovery
run="$(uuidgen)"
trap '.local/CheckRecovery cleanup "$run"' EXIT
.local/CheckRecovery interrupt "$run"
.local/CheckRecovery restore "$run"
