#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bin="${1:?Pass the path to the Mac Jellyfin.app bundle}/Contents/MacOS"
bin="$(cd "$bin" && pwd)"
test -x "$bin/jellyfin"
test -x "$bin/ffmpeg"
test -s .local/media/episode.mkv
umask 077
mkdir -p .local/jf/{config,data,cache,log,Movies,Shows/'North Lake'/'Season 01'}
cd .local/jf
mkdir -p 'Shows/North Lake/Season 02'
if [[ ! -e 'Shows/North Lake/Season 02/North Lake S02E01.mp4' ]]; then
  ln ../media/movie.mp4 'Shows/North Lake/Season 02/North Lake S02E01.mp4'
fi
if [[ ! -e config/network.xml ]]; then
  ln ../media/movie.mp4 'Movies/Alpine Light (2026).mp4'
  ln ../media/episode.mkv 'Shows/North Lake/Season 01/North Lake S01E01.mkv'
  ln ../media/movie.mp4 'Shows/North Lake/Season 01/North Lake S01E02.mp4'
  cat > config/network.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<NetworkConfiguration>
<InternalHttpPort>18792</InternalHttpPort><PublicHttpPort>18792</PublicHttpPort>
<EnableIPv4>true</EnableIPv4><EnableIPv6>false</EnableIPv6><EnableRemoteAccess>false</EnableRemoteAccess>
<EnableUPnP>false</EnableUPnP><EnableSSDP>false</EnableSSDP>
<LocalNetworkAddresses><string>127.0.0.1</string></LocalNetworkAddresses>
</NetworkConfiguration>
XML
fi
exec "$bin/jellyfin" --nowebclient -d "$PWD/data" -c "$PWD/config" -C "$PWD/cache" \
    -l "$PWD/log" --ffmpeg "$bin/ffmpeg" --nonetchange > server.log 2>&1
