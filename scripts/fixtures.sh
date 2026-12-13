#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .local/media
cd .local/media
# Original colour bars, motion, and a quiet reference tone. I-frames every second.
if [ ! -s movie.mp4 ]; then
  ffmpeg -v error -y -f lavfi -i testsrc=size=426x240:rate=15 \
    -f lavfi -i sine=frequency=440:sample_rate=48000 -t 1500 \
    -filter:a volume=0.1 -c:v libx264 -threads 2 -preset veryfast -crf 30 -pix_fmt yuv420p \
    -g 15 -keyint_min 15 -sc_threshold 0 -c:a aac -b:a 48k -metadata:s:a:0 language=deu \
    -movflags +faststart -f mp4 partial && mv partial movie.mp4
fi
printf '1\n00:00:00,000 --> 00:00:12,000\nOpening sequence\n\n2\n00:18:40,000 --> 00:19:00,000\nBack at the lake\n' > captions.srt
# Use distinguishable tones so a decoded signal can verify the selected track.
ffmpeg -v error -y -i movie.mp4 -f lavfi -i sine=frequency=880:sample_rate=48000:duration=1500 \
  -i captions.srt -map 0:v -map 0:a -map 1:a -map 2:s -c copy -c:a:1 aac -b:a:1 48k -filter:a:1 volume=0.1 \
  -metadata:s:a:1 language=eng -metadata:s:s:0 language=eng -disposition:a:0 default+original \
  -disposition:a:1 0 episode.mkv
ffmpeg -v error -y -i movie.mp4 -t 60 -c copy -hls_time 2 -hls_list_size 0 -f hls test.m3u8
echo 'Media ready'
