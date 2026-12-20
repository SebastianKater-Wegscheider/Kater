#!/bin/bash
# Called in the scratch package created by scripts/lgpl.py --check --test.
set -euo pipefail
printf '1\n00:00:01,000 --> 00:00:07,000\nKater MKV\n' > sample.srt
ffmpeg -nostdin -v error -f lavfi -i testsrc2=size=640x360:rate=24:duration=16 \
    -f lavfi -i sine=frequency=440:sample_rate=48000:duration=16 \
    -f lavfi -i sine=frequency=880:sample_rate=48000:duration=16 \
    -i sample.srt -map 0:v -map 1:a -map 2:a -map 3:s -c:v libx264 -preset ultrafast \
    -threads 2 -g 24 -ac 2 -c:a:0 dca -c:a:1 truehd -strict -2 -c:s srt \
    -metadata:s:a:0 language=deu -metadata:s:a:1 language=eng -metadata:s:s:0 language=eng sample.mkv
unset PLAYER_FIXTURES
# Several suites share the main actor and use short real-time deadlines.
swift test --jobs 3 --no-parallel
