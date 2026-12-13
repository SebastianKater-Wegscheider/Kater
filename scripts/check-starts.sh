#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/compile-check.sh release \
    Sources/MediaPlayer/{Art,Browse,Library,Navigation,NowPlaying,Playback,ReportView,SourcesView}.swift \
    scripts/check-starts.swift -o .local/CheckStarts
.local/CheckStarts "$@"
