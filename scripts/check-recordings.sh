#!/bin/bash
# Keep the generated recordings on this Mac for the duration of the test.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT

generate() {
    local out=$1
    shift
    ffmpeg -nostdin -loglevel error -f lavfi -i testsrc2=s=640x360:r=25:d=8 \
        -f lavfi -i sine=sample_rate=48000:duration=8 -threads 2 -g 12 "$@" "$work/$out"
}

generate reel.avi -c:v mpeg4 -q:v 3 -c:a libmp3lame
generate broadcast.ts -c:v mpeg2video -q:v 4 -c:a mp2
generate camera.m2ts -c:v libx264 -preset ultrafast -c:a ac3 -mpegts_m2ts_mode 1
generate disc.m2ts -c:v libx264 -preset ultrafast -c:a pcm_bluray -ac 2 -mpegts_m2ts_mode 1
generate film.mpg -c:v mpeg1video -q:v 4 -c:a mp2
generate segment.vob -c:v mpeg2video -q:v 4 -c:a pcm_dvd -ac 2 -f vob
generate motion.avi -c:v mjpeg -q:v 4 -c:a pcm_s16le

KATER_RECORDINGS="$work" scripts/test.sh --jobs 2 --filter mpvServerRecordings
