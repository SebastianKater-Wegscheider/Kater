#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/compile-check.sh debug \
    Sources/MediaPlayer/{Library,Playback}.swift scripts/check-tracks.swift -o .local/CheckTracks
.local/CheckTracks
