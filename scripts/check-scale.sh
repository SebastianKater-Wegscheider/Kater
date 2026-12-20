#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .local
bin="$(swift build -c release --show-bin-path)"
swift build -c release --product PlaybackProbe -Xswiftc -enable-testing --jobs 2
if [[ -f "$bin/MediaCore.o" ]]; then
    inputs=(-I "$bin" "$bin/MediaCore.o")
else
    inputs=(-I "$bin/Modules" "$bin"/MediaCore.build/*.swift.o)
fi
swiftc -parse-as-library -O -swift-version 6 -target "$(uname -m)-apple-macos26.0" \
  "${inputs[@]}" -I .build/checkouts/SwiftSMB/Sources/libsmb2/include -L "$bin" -llibsmb2 -Xlinker -rpath -Xlinker "$bin" scripts/check-scale.swift -o .local/CheckScale
.local/CheckScale "$@"
