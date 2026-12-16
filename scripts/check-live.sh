#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/compile-check.sh release \
    Sources/MediaPlayer/{Library,Playback}.swift scripts/check-live.swift -o .local/CheckLive
.local/CheckLive "$@"
