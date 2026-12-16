"""Run two independent Jellyfin-shaped services and two guides against the actual Mac player.

Run scripts/provider.py first. Its single-stream MPEG-TS endpoint detects overlapping tunes.
"""
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
import tempfile
import threading
from urllib.parse import parse_qs, urlsplit
from urllib.request import urlopen


def stats():
    with urlopen("http://127.0.0.1:18791/stats", timeout=3) as response:
        return json.load(response)


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def serve(self):
        path = urlsplit(self.path).path
        server = self.server
        letter = server.letter
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        kind = "application/json"
        status = 200
        data = dict(Items=[])
        if path == "/Users/AuthenticateByName":
            data = dict(User=dict(Id="viewer", Name="Fixture"), AccessToken="fixture-" + letter)
        elif path == "/slow":
            server.open.clear()
        elif path == "/release":
            server.open.set()
        elif path in ("/partial", "/empty", "/revoked", "/normal", "/offline", "/deny"):
            server.mode = path
        elif server.mode == "/offline":
            status = 503
        elif path == "/Users/Me":
            data = dict(Policy=dict(EnableContentDownloading=server.mode != "/deny"))
        elif path == "/Items/42":
            data = dict(Id="42", CanDownload=True, Etag="original-v1",
                        MediaSources=[dict(Id="42", Size=len(server.video))])
        elif path in ("/Items", "/UserItems/Resume") and server.mode == "/revoked":
            status = 401
        elif path in ("/Items", "/UserItems/Resume") and server.mode == "/empty":
            data = dict(Items=[], TotalRecordCount=0)
        elif path == "/Items" and server.mode == "/partial":
            data = dict(Items=[], TotalRecordCount=2)
        elif path == "/Items" or path == "/UserItems/Resume":
            if not server.open.wait(18):
                raise TimeoutError("Delayed response was never released")
            data = dict(Items=[dict(Id="42", Type="Episode", Name="Pilot", SeriesId="7", SeriesName="North Lake",
                                    SeriesPrimaryImageTag="poster-" + letter, IndexNumber=1, ParentIndexNumber=1,
                                    RunTimeTicks=18_000_000_000, UserData=dict(PlaybackPositionTicks=server.ticks))])
        elif path.endswith("/UserData"):
            data = dict(PlaybackPositionTicks=server.ticks, PlayCount=0, Played=False)
        elif path.endswith("/PlaybackInfo"):
            streams = [dict(Type="Video", Index=0, Codec="h264"),
                       dict(Type="Audio", Index=1, Codec="aac", Language="eng" if letter == "A" else "fra")]
            source = dict(Id="42", Name="Pilot", Container="mp4", RunTimeTicks=18_000_000_000,
                          DefaultAudioStreamIndex=1, SupportsDirectPlay=True, MediaStreams=streams)
            data = dict(PlaySessionId="fixture-" + letter, MediaSources=[source])
        elif path.startswith("/Sessions/Playing"):
            record = json.loads(body)
            assert record["ItemId"] == "42"
            if letter == "A":
                assert record["PlaySessionId"] == "fixture-A"
            else:
                assert path.endswith("/Stopped") and abs(record["PositionTicks"] / 10_000_000 - 1122) < 1
            if path.endswith("/Stopped"):
                server.stops += 1
            server.ticks = record["PositionTicks"]
        elif path.startswith("/Videos/") or path == "/Items/42/Download":
            if path.endswith("/Download"):
                assert "fixture-" + letter in self.headers["Authorization"]
                assert server.mode != "/deny" and not urlsplit(self.path).query
                server.downloads += 1
            kind = "video/mp4"
            data = server.video
            byte_range = self.headers.get("Range")
            if byte_range:
                start, end = byte_range.removeprefix("bytes=").split("-")
                first = int(start)
                last = min(len(data), int(end) + 1 if end else len(data))
                status = 206
                data = data[first:last]
        elif path == "/list.m3u":
            kind = "audio/x-mpegurl"
            number = 0 if letter == "A" else 1
            data = (f'#EXTM3U\n#EXTINF:-1 tvg-id="field",North Lake One\n'
                    f'http://127.0.0.1:18791/live/demo/demo/{number}.ts\n').encode()
        elif path == "/guide.xml":
            kind = "application/xml"
            now = datetime.now(timezone.utc)
            start, end, later = [(now + timedelta(minutes=m)).strftime("%Y%m%d%H%M%S +0000") for m in (-15, 45, 99)]
            data = (f'<tv><programme channel="field" start="{start}" stop="{end}">'
                    f'<title>Match {letter}</title></programme>'
                    f'<programme channel="field" start="{end}" stop="{later}">'
                    f'<title>North Lake Final {letter}</title></programme></tv>').encode()
        if isinstance(data, dict):
            data = json.dumps(data).encode()
        self.send_response(status)
        if kind == "video/mp4":
            self.send_header("Accept-Ranges", "bytes")
            if status == 206:
                self.send_header("Content-Range", f"bytes {first}-{last - 1}/{len(server.video)}")
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            try:
                self.wfile.write(data)
            except (BrokenPipeError, ConnectionResetError):
                pass

    do_HEAD = do_POST = do_GET = serve


class EmbyFixture(BaseHTTPRequestHandler):
    """Emby user-scoped routes, separate authorization and token, native MP4."""
    def log_message(self, *_):
        pass

    def serve(self):
        parts = urlsplit(self.path)
        prefix = "/base/emby/"
        if not parts.path.startswith(prefix):
            return self.send_error(404)
        path = parts.path[len(prefix):]
        payload = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        authorization = self.headers.get("Authorization", "")
        token = self.headers.get("X-Emby-Token")
        server = self.server
        status = 200
        server.paths.add(path)
        watch = dict(PlaybackPositionTicks=server.ticks, PlayCount=1, Played=False)
        item = dict(Id="42", Type="Episode", Name="Pilot", SeriesId="7", SeriesName="North Lake",
                    IndexNumber=1, ParentIndexNumber=1, RunTimeTicks=18_000_000_000, UserData=watch)
        video = path == "Videos/42/stream.mp4"
        if video:
            query = parse_qs(parts.query)
            if query.get("api_key") != ["test-emby"] or query.get("MediaSourceId") != ["cut-A"]:
                return self.send_error(403)
            data = server.video
            byte_range = self.headers.get("Range")
            if byte_range:
                start, end = byte_range.removeprefix("bytes=").split("-")
                first = int(start)
                last = min(len(data), int(end) + 1 if end else len(data))
                status = 206
                data = data[first:last]
        elif not authorization.startswith("Emby ") or 'Client="Kater"' not in authorization:
            return self.send_error(401)
        elif path == "Users/AuthenticateByName":
            if token or json.loads(payload) != dict(Username="Viewer", Pw="fixture"):
                return self.send_error(401)
            data = dict(User=dict(Id="viewer", Name="Viewer"), AccessToken="test-emby", ServerId="emby-1")
        elif token != "test-emby" or 'UserId="viewer"' not in authorization:
            return self.send_error(401)
        elif path in ("Users/viewer/Items", "Users/viewer/Items/Resume"):
            data = dict(Items=[item], TotalRecordCount=1)
        elif path == "Users/viewer/Items/42":
            data = item
        elif path == "Items/42/PlaybackInfo":
            streams = [dict(Type="Video", Index=0, Codec="h264"), dict(Type="Audio", Index=1, Codec="aac")]
            data = dict(PlaySessionId="emby-session", MediaSources=[
                dict(Id="cut-A", Container="mp4", RunTimeTicks=item["RunTimeTicks"], DefaultAudioStreamIndex=1,
                     SupportsDirectPlay=True, MediaStreams=streams)])
        elif path.startswith("Sessions/Playing"):
            record = json.loads(payload)
            if (record["PlaySessionId"], record["ItemId"], record["MediaSourceId"]) != ("emby-session", "42", "cut-A"):
                return self.send_error(403)
            if path == "Sessions/Playing/Stopped":
                server.stops += 1
            server.ticks = record["PositionTicks"]
            data = {}
        else:
            data = dict(Items=[], TotalRecordCount=0)
        if not video:
            data = json.dumps(data).encode()
        self.send_response(status)
        if video:
            self.send_header("Accept-Ranges", "bytes")
            if status == 206:
                self.send_header("Content-Range", f"bytes {first}-{last - 1}/{len(server.video)}")
        self.send_header("Content-Type", "video/mp4" if video else "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            try:
                self.wfile.write(data)
            except (BrokenPipeError, ConnectionResetError):
                pass

    do_HEAD = do_POST = do_DELETE = do_GET = serve


def run():
    before = stats()
    assert before["active"] == 0, "The loopback provider is in use"
    with tempfile.TemporaryDirectory() as work:
        binary, movie = Path(work) / "CheckConnections", Path(work) / "sample.mp4"
        players = [Path("Sources/MediaPlayer") / (name + ".swift") for name in ("Library", "Playback", "ReportView")]
        subprocess.run(["scripts/compile-check.sh", "debug", *players, "scripts/check-connections.swift",
                        "-o", binary], check=True)
        subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i", "color=c=blue:s=160x90:r=2",
                        "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo", "-t", "1800", "-c:v", "libx264",
                        "-g", "4", "-pix_fmt", "yuv420p", "-c:a", "aac", "-movflags", "+faststart", movie], check=True)
        servers = []
        try:
            for name, position in (("A", 1122), ("B", 370)):
                server = ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
                server.mode = "/normal"
                server.open = threading.Event()
                server.open.set()
                server.letter, server.ticks, server.stops = name, position * 10_000_000, 0
                server.downloads = 0
                server.video = movie.read_bytes()
                servers.append(server)
                threading.Thread(target=server.serve_forever, daemon=True).start()
            emby = ThreadingHTTPServer(("127.0.0.1", 0), EmbyFixture)
            emby.video, emby.ticks, emby.stops, emby.paths = movie.read_bytes(), 620_000_000, 0, set()
            threading.Thread(target=emby.serve_forever, daemon=True).start()
            try:
                subprocess.run([binary, *(str(s.server_port) for s in servers), movie, str(emby.server_port)],
                               check=True, timeout=135)
                assert {"Users/AuthenticateByName", "Users/viewer/Views", "Users/viewer/Items/Resume",
                        "Users/viewer/Items/42", "Items/42/PlaybackInfo", "Videos/42/stream.mp4",
                        "Sessions/Playing", "Sessions/Playing/Stopped", "Users/viewer/FavoriteItems/42"} <= emby.paths
                assert emby.stops == 1 and 62 <= emby.ticks / 10_000_000 < 90
            finally:
                emby.shutdown()
                emby.server_close()
            assert [s.stops for s in servers] == [1, 1], "Stop sent to wrong server or repeated"
            assert [s.downloads for s in servers] == [0, 1], "Unexpected download"
            after = stats()
            assert after["opens"] >= before["opens"] + 3 and after["busy"] == before["busy"]
            print("Online stop on A, offline stop on B after reconnect. No duplicate stops or overlapping channels.")
        finally:
            for server in servers:
                server.open.set()
                server.shutdown()
                server.server_close()


if __name__ == "__main__":
    run()
