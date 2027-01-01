"""Synthetic Jellyfin-shaped MKV source for the remote Direct Play tests."""
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import re
import subprocess
import threading
from urllib.parse import parse_qs, urlsplit

# Back, Cancel and a timeout precede the successful retry.
RETRY = 4


def sample(folder, sidecars):
    subtitle = folder / "lake.srt"
    subtitle.write_text("1\n00:00:04,000 --> 00:00:19,000\nAcross the lake\n")
    movie = folder / "lake.mkv"
    audio = ["-c:a", "dca", "-strict", "-2", "-b:a", "1411200"] if sidecars else ["-c:a", "eac3"]
    subprocess.run([
        "ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=640x360:rate=24",
        "-f", "lavfi", "-i", "anullsrc=r=48000:cl=5.1", "-i", subtitle, "-t", "20",
        "-map", "0:v", "-map", "1:a", "-map", "2:s", "-c:v", "libx264", "-threads", "2",
        "-preset", "veryfast", "-g", "24", "-pix_fmt", "yuv420p", *audio, "-c:s", "copy",
        "-metadata:s:a:0", "language=deu", "-metadata:s:s:0", "language=eng", movie,
    ], check=True)
    return movie.read_bytes()


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def metadata(self, path, query, payload):
        server = self.server
        if path == "/Users/AuthenticateByName":
            return dict(User=dict(Id="viewer", Name="Fixture"), AccessToken="synthetic")
        if path == "/UserItems/Resume" or (path == "/Items" and query.get("includeItemTypes") == ["Movie,Episode"]):
            movie = dict(Id="42", Type="Movie", Name="North Lake", RunTimeTicks=200_000_000,
                         UserData=dict(PlaybackPositionTicks=server.ticks))
            return dict(Items=[movie], TotalRecordCount=1)
        if path.endswith("/UserData"):
            return dict(PlaybackPositionTicks=server.ticks, PlayCount=0, Played=False)
        if path == "/Items/42/PlaybackInfo":
            streams = [dict(Type="Video", Index=0, Codec="h264"),
                       dict(Type="Audio", Index=1, Codec="eac3", Channels=6, Language="deu"),
                       dict(Type="Subtitle", Index=2, Codec="subrip", Language="eng", IsTextSubtitleStream=True)]
            source = dict(Id="42", Container="mkv", RunTimeTicks=200_000_000, SupportsDirectPlay=True,
                          DefaultAudioStreamIndex=1, DefaultSubtitleStreamIndex=2, MediaStreams=streams)
            if server.sidecars:
                # A server index includes sidecars, unlike the demuxer's file index.
                for stream in streams:
                    stream["Index"] += 3
                streams[1]["Codec"] = "dts"
                streams[:0] = [dict(Type="Subtitle", Index=n, Codec="dvdsub", Language="deu",
                                    IsExternal=True, IsTextSubtitleStream=False) for n in range(3)]
                source.update(DefaultAudioStreamIndex=4, DefaultSubtitleStreamIndex=5)
                if query.get("subtitleStreamIndex") != ["-1"]:
                    server.probes += 1
                    source.update(SupportsDirectPlay=False)
                    return dict(PlaySessionId="blocked", MediaSources=[source])
                if query.get("mediaSourceId") != ["42"] or query.get("enableTranscoding") != ["false"]:
                    return dict(MediaSources=[])
                source.update(DefaultSubtitleStreamIndex=-1)
            server.attempts += 1
            if server.attempts == RETRY:
                server.retry.set()
            return dict(PlaySessionId=str(server.attempts), MediaSources=[source])
        if path.startswith("/Sessions/Playing"):
            event = json.loads(payload)
            server.events.append((path, event))
            server.ticks = event["PositionTicks"]
            if path.endswith("/Stopped"):
                server.stopped.set()
        return dict(Items=[], TotalRecordCount=0)

    def video(self, query):
        server = self.server
        media = server.media
        requested = self.headers.get("Range")
        if query.get("static") != ["true"]:
            return self.send_error(400)
        first, last = 0, len(media)
        if requested:
            match = re.fullmatch(r"bytes=([0-9]+)-([0-9]*)", requested)
            if not match:
                return self.send_error(416)
            first = int(match[1])
            if match[2]:
                last = min(last, int(match[2]) + 1)
            if first >= last:
                return self.send_error(416)
        self.send_response(206 if requested else 200)
        self.send_header("Accept-Ranges", "bytes")
        if requested:
            self.send_header("Content-Range", f"bytes {first}-{last - 1}/{len(media)}")
        self.send_header("Content-Type", "video/x-matroska")
        self.send_header("Content-Length", str(last - first))
        self.end_headers()
        if self.command == "HEAD":
            return
        session = query.get("PlaySessionId", [""])[0]
        if requested:
            server.ranges.add(session)
        if session != str(RETRY):
            # Keep every pending start waiting until the explicit retry.
            prefix = min(last, first + 128)
            self.wfile.write(media[first:prefix])
            if not server.retry.wait(timeout=90):
                return
            first = prefix
        self.wfile.write(media[first:last])

    def serve(self):
        url = urlsplit(self.path)
        query = parse_qs(url.query)
        payload = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        try:
            if url.path == "/Videos/42/stream.mkv":
                return self.video(query)
            data = json.dumps(self.metadata(url.path, query, payload)).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError):
            pass

    do_GET = do_HEAD = do_POST = serve


@contextmanager
def direct_play_fixture(folder, sidecars=False):
    with ThreadingHTTPServer(("127.0.0.1", 18792), Fixture) as server:
        server.sidecars = sidecars
        server.probes = 0
        server.media = sample(folder, sidecars)
        server.attempts = 0
        server.events = []
        server.ranges = set()
        server.ticks = 20_000_000
        server.retry = threading.Event()
        server.stopped = threading.Event()
        worker = threading.Thread(target=server.serve_forever)
        worker.start()
        try:
            yield dict(os.environ, TEST_RUNNER_KATER_DIRECT_START="1")
            if not server.stopped.wait(timeout=5) or server.attempts != RETRY:
                raise SystemExit("Expected two cancellations, a timeout and a successful retry.")
            if server.ranges != {str(index) for index in range(1, RETRY + 1)}:
                raise SystemExit("Expected MKV range requests for every network attempt.")
            if sidecars and server.probes != RETRY:
                raise SystemExit("Expected one blocked negotiation per opening.")
            expected = dict(ItemId="42", MediaSourceId="42", PlaySessionId=str(RETRY), PlayMethod="DirectPlay",
                            AudioStreamIndex=4 if sidecars else 1, SubtitleStreamIndex=5 if sidecars else 2)
            if any(row.get(key) != value for _, row in server.events for key, value in expected.items()):
                raise SystemExit("Unexpected session, route or tracks in playback reports.")
            paths = [path for path, _ in server.events]
            if (paths[0] != "/Sessions/Playing" or paths[-1] != "/Sessions/Playing/Stopped"
                    or any(path != "/Sessions/Playing/Progress" for path in paths[1:-1])):
                raise SystemExit("Expected one start, optional progress and one stop.")
            start = server.events[0][1]
            resumed = start["PositionTicks"] / 10_000_000
            if abs(resumed - 2) > 0.6:
                raise SystemExit(f"Retry resumed at {resumed:.2f} seconds instead of 2.")
            elapsed = server.events[-1][1]["PositionTicks"] / 10_000_000 - resumed
            if start["IsPaused"] or elapsed < 0.6:
                raise SystemExit("Expected at least 0.6 seconds of playback after retry.")
            print(f"No reports before retry. Direct Play resumed at {resumed:.2f}s and advanced {elapsed:.2f}s.", flush=True)
        finally:
            server.retry.set()
            server.shutdown()
            worker.join()
