#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/compile-check.sh release \
    Sources/MediaPlayer/{Art,FilesBrowser,Languages,PlaybackDetails,Personalization,StationMark,TVGuide,PlayerBrowser,Browse,CatalogueView,Library,Navigation,NowPlaying,Playback,ReportView,SourcesView,ViewingControls,Watching}.swift \
    scripts/check-starts.swift -o .local/CheckStarts
.local/CheckStarts "$@"
