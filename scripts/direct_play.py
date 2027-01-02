"""Synthetic Jellyfin-shaped MKV source for the remote Direct Play tests."""
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import re
import struct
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


def bitmap_sample(folder):
    """Draw a white rectangle with black edges in a synthetic PGS cue."""
    def packet(second, kind, body):
        pts = second * 90000
        return b"PG" + struct.pack(">IIBH", pts, pts, kind, len(body)) + body

    def cue(second, clear):
        composition = struct.pack(">HHBHBBBB", 640, 360, 0x10, second, 0x80, 0, 0, int(not clear))
        if not clear:
            composition += struct.pack(">HBBHH", 0, 0, 0, 210, 210)
        data = packet(second, 0x16, composition)
        if not clear:
            data += packet(second, 0x17, struct.pack(">BBHHHH", 1, 0, 210, 210, 220, 60))
            data += packet(second, 0x14, bytes([0, 0, 1, 235, 128, 128, 255, 2, 16, 128, 128, 255]))
            pixels = b"".join(bytes([2 if y < 6 or y >= 54 else 1]) * 220 + bytes(2) for y in range(60))
            data += packet(second, 0x15, struct.pack(">HBBBHHH", 0, 0, 0xc0, 0, len(pixels) + 4, 220, 60) + pixels)
        return data + packet(second, 0x80, b"")

    image = folder / "block.sup"
    image.write_bytes(cue(3, False) + cue(18, True))
    track = folder / "block.mks"
    subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-i", image, "-c:s", "dvdsub",
                    "-f", "matroska", track], check=True)
    return track.read_bytes()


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
            if server.recovery:
                streams[0].update(Codec="av1", Width=3840, Height=2160)
                server.attempts += 1
                if query.get("enableDirectPlay") == ["true"]:
                    return dict(PlaySessionId="original", MediaSources=[source])
                expected = dict(enableTranscoding="true", allowVideoStreamCopy="false", audioStreamIndex="1",
                                subtitleStreamIndex="-1", mediaSourceId="42")
                if any(query.get(k) != [v] for k, v in expected.items()):
                    return dict(MediaSources=[])
                source.update(SupportsDirectPlay=False, SupportsTranscoding=True,
                              TranscodingUrl="/Videos/42/master.m3u8")
                return dict(PlaySessionId="recovered", MediaSources=[source])
            if server.sidecars:
                # A server index includes sidecars, unlike the demuxer's file index.
                for stream in streams:
                    stream["Index"] += 3
                streams[1]["Codec"] = "dts"
                streams[:0] = [dict(Type="Subtitle", Index=n, Codec="dvdsub", Language="deu",
                                    IsExternal=True, IsTextSubtitleStream=False) for n in range(3)]
                source.update(DefaultAudioStreamIndex=4, DefaultSubtitleStreamIndex=5)
                if server.bitmap:
                    streams[0]["IsForced"] = True
                    source["DefaultSubtitleStreamIndex"] = 0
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
            if self.server.recovery and url.path in self.server.files:
                if url.path.endswith(".m3u8"):
                    expected = dict(VideoCodec="h264", AllowVideoStreamCopy="false", PlaySessionId="recovered",
                                    MediaSourceId="42", AudioStreamIndex="1", SubtitleStreamIndex="-1")
                    if any(query.get(k) != [v] for k, v in expected.items()):
                        return self.send_error(400)
                content, data = self.server.files[url.path]
                self.send_response(200)
                self.send_header("Content-Type", content)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                if self.command != "HEAD":
                    self.wfile.write(data)
                return
            if url.path == "/Videos/42/stream.mkv":
                return self.video(query)
            if self.server.bitmap and url.path == "/Videos/42/42/Subtitles/0/Stream.dvdsub":
                self.send_response(200)
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("Content-Length", str(len(self.server.bitmap)))
                self.end_headers()
                self.wfile.write(self.server.bitmap)
                return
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
def direct_play_fixture(folder, sidecars=False, bitmap=False, recovery=False):
    with ThreadingHTTPServer(("127.0.0.1", 18792), Fixture) as server:
        server.sidecars = sidecars
        server.bitmap = bitmap_sample(folder) if bitmap else None
        server.probes = 0
        server.media = sample(folder, sidecars)
        server.attempts = 0
        server.events = []
        server.ranges = set()
        server.ticks = 20_000_000
        server.retry = threading.Event()
        server.recovery = recovery
        if recovery:
            # An unreadable original followed by a real H.264 HLS presentation.
            server.media = b"invalid media" * 2048
            server.retry.set()
            subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-i", folder / "lake.mkv",
                            "-map", "0:v", "-map", "0:a", "-c:v", "copy", "-c:a", "aac", "-ac", "2",
                            "-hls_time", "2", "-hls_playlist_type", "vod", folder / "master.m3u8"], check=True)
            server.files = {"/Videos/42/" + p.name: ("video/mp2t", p.read_bytes()) for p in folder.glob("master*.ts")}
            server.files["/Videos/42/master.m3u8"] = ("application/vnd.apple.mpegurl", (folder / "master.m3u8").read_bytes())
            server.files["/Videos/42/42/Subtitles/2/Stream.vtt"] = (
                "text/vtt", b"WEBVTT\n\n00:00:04.000 --> 00:00:19.000\nAcross the lake\n")
        server.stopped = threading.Event()
        worker = threading.Thread(target=server.serve_forever)
        worker.start()
        try:
            flag = "TEST_RUNNER_KATER_RECOVERY_START" if recovery else "TEST_RUNNER_KATER_DIRECT_START"
            yield dict(os.environ, **{flag: "1"})
            if not server.stopped.wait(timeout=5) or server.attempts != (2 if recovery else RETRY):
                raise SystemExit("Unexpected negotiation count or missing stop.")
            ranges = {"original"} if recovery else {str(index) for index in range(1, RETRY + 1)}
            if server.ranges != ranges:
                raise SystemExit("Expected MKV range requests for every network attempt.")
            if sidecars and server.probes != RETRY:
                raise SystemExit("Expected one blocked negotiation per opening.")
            expected = dict(ItemId="42", MediaSourceId="42", PlaySessionId=str(RETRY), PlayMethod="DirectPlay",
                            AudioStreamIndex=4 if sidecars else 1, SubtitleStreamIndex=0 if bitmap else 5 if sidecars else 2)
            if recovery:
                expected.update(PlaySessionId="recovered", PlayMethod="Transcode")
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
            print(f"No reports before retry. Playback resumed at {resumed:.2f}s and advanced {elapsed:.2f}s.", flush=True)
        finally:
            server.retry.set()
            server.shutdown()
            worker.join()
