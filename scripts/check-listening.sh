#!/bin/bash
# SPDX-License-Identifier: MPL-2.0
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/compile-check.sh debug Sources/MediaPlayer/Listening.swift scripts/check-listening.swift -o .local/CheckListening
python3 scripts/audiobookshelf-fixture.py --handoff --replace-edition >.local/listening-fixture.log 2>&1 &
fixture=$!
trap 'kill "$fixture" 2>/dev/null || true; wait "$fixture" 2>/dev/null || true' EXIT
for _ in {1..50}; do
    kill -0 "$fixture"
    if curl --silent --fail --output /dev/null -X POST http://127.0.0.1:18796/fixture/online; then
        .local/CheckListening
        exit 0
    fi
    sleep .1
done
echo "Listening fixture did not start" >&2
exit 1
