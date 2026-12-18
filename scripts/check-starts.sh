#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Use the app's complete view graph. The check supplies its own entry point.
sources=()
for file in Sources/MediaPlayer/*.swift; do
    if [[ "$file" != Sources/MediaPlayer/PlayerApp.swift ]]; then
        sources+=("$file")
    fi
done
scripts/compile-check.sh release "${sources[@]}" scripts/check-starts.swift -o .local/CheckStarts
.local/CheckStarts "$@"
