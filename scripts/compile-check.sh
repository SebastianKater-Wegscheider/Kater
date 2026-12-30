#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="$1"
shift
case "$mode" in
    debug) opt=-Onone ;;
    release) opt=-O ;;
    *) exit 2 ;;
esac
mkdir -p .local
swift build -c "$mode" --product PlaybackProbe
bin="$(swift build -c "$mode" --show-bin-path)"
# Swift Build emits a single relocatable object. Older SwiftPM versions
# place the module and its individual objects in separate directories.
if [[ -f "$bin/MediaCore.o" && -e "$bin/MediaCore.swiftmodule" ]]; then
    inputs=(-I "$bin" "$bin/MediaCore.o")
else
    inputs=(-I "$bin/Modules" "$bin"/MediaCore.build/*.swift.o)
fi
# Small playback probes compile a subset of the app. Include the model
# dependencies once, also when the caller supplied all app sources.
if [[ " $* " == *" Sources/MediaPlayer/Library.swift "* ]]; then
    for dependency in Sources/MediaPlayer/{CloudSession,Listening,SystemPlayback,Languages,MusicAccounts,MusicPlayback}.swift; do
        if [[ " $* " != *" $dependency "* ]]; then set -- "$dependency" "$@"; fi
    done
fi
exec swiftc -parse-as-library -D KATER_AV_ONLY "$opt" -swift-version 6 -target "$(uname -m)-apple-macos26.0" \
    "${inputs[@]}" -I .build/checkouts/SwiftSMB/Sources/libsmb2/include -L "$bin" -llibsmb2 -Xlinker -rpath -Xlinker "$bin" "$@"
