#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/compile-check.sh debug \
    Sources/MediaPlayer/{Library,Playback,ReportView}.swift scripts/check-recovery.swift -o .local/CheckRecovery
run="$(uuidgen)"
trap '.local/CheckRecovery cleanup "$run"' EXIT
.local/CheckRecovery interrupt "$run"
.local/CheckRecovery restore "$run"
