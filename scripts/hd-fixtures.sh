#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .local/media
cd .local/media
for seconds in 2 4; do
    file="hd-$seconds.mp4"
    if [[ ! -s "$file" ]]; then
        ffmpeg -v error -y -f lavfi -i testsrc2=size=1920x1080:rate=25 \
            -f lavfi -i sine=frequency=440:sample_rate=48000 -t 24 -filter:a volume=0.1 \
            -c:v libx264 -threads 2 -preset veryfast -b:v 8M -maxrate 9M -bufsize 16M \
            -pix_fmt yuv420p -g "$((seconds*25))" -keyint_min "$((seconds*25))" -sc_threshold 0 \
            -c:a aac -b:a 128k -movflags +faststart -f mp4 "$file.partial" && mv "$file.partial" "$file"
    fi
    ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,width,height,bit_rate \
        -of compact "$file"
    ffprobe -v error -skip_frame nokey -select_streams v:0 -show_entries frame=pts_time -of csv=p=0 "$file" | sed -n '1,6p'
done

# A paced constant-rate mux lets the loopback server start at an arbitrary byte
# position. Remove the random access flag in the second file while preserving
# the H.264 keyframes, timestamps and interleaved audio.
for mode in regular unmarked; do
    flags=0
    if [[ "$mode" == unmarked ]]; then flags=+omit_rai; fi
    ffmpeg -y -v error -i hd-4.mp4 -map 0:v -map 0:a -c copy \
        -muxrate 12000000 -muxdelay 0.7 -mpegts_flags "$flags" -f mpegts "paced-$mode.ts.partial"
    mv "paced-$mode.ts.partial" "paced-$mode.ts"
done
