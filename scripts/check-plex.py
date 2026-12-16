"""Two isolated, synthetic Plex endpoints. No Plex account or external traffic."""
from contextlib import ExitStack
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
from urllib.parse import urlsplit, parse_qs, unquote


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def reply(self, payload):
        data = json.dumps({"MediaContainer": payload}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        s = self.server
        url = urlsplit(self.path)
        path = unquote(url.path)
        query = parse_qs(url.query)
        if (self.headers.get("X-Plex-Token") != s.token or "server-" in self.path
                or not self.headers.get("X-Plex-Client-Identifier") or self.headers.get("Authorization")):
            s.faults.append("credentials")
            return self.send_error(403)
        episode = dict(ratingKey="42", type="episode", title="Fixture", grandparentRatingKey="77",
                       grandparentTitle="Series", parentIndex=1, index=2, duration=40000,
                       viewOffset=s.offset, lastViewedAt=1710000000)
        if path == "/library/sections":
            return self.reply(dict(size=2, Directory=[dict(key="1", title="Films", type="movie"),
                                                      dict(key="2", title="Shows", type="show")]))
        if path.startswith("/library/sections/"):
            row = {"1": dict(ratingKey="1", type="movie", title="Film"),
                   "2": dict(ratingKey="77", type="show", title="Series", Guid=[dict(id="imdb://tt1234567")]),
                   "4": episode}[query["type"][0]]
            return self.reply(dict(size=1, totalSize=1, offset=0, Metadata=[row]))
        if path == "/library/metadata/42":
            versions = []
            for i, ext in enumerate(("mp4", "mkv")):
                tracks = [dict(streamType=1, index=0, codec="h264", width=320, height=180),
                          dict(streamType=2, index=1, selected=True, codec="aac", languageCode="eng", channels=2)]
                part = dict(key=f"/library/parts/{i+1}/1720000000/file.{ext}", size=len(s.samples[ext]), Stream=tracks)
                versions.append(dict(id=i+22, container=ext, duration=40000, bitrate=200, Part=[part]))
            if query.get("includeMarkers") == ["1"] and query.get("includeChapters") == ["1"]:
                episode["Marker"] = [dict(type="intro", startTimeOffset=1000, endTimeOffset=6000),
                                     dict(type="credits", startTimeOffset=38000, endTimeOffset=64000)]
                episode["Chapter"] = [dict(tag="Start", startTimeOffset=0), dict(tag="Scene", startTimeOffset=6000)]
            return self.reply(dict(size=1, Metadata=[dict(episode, Media=versions)]))
        if path.startswith("/library/parts/"):
            data = s.samples[path.split(".")[-1]]
            bounds = self.headers["Range"].removeprefix("bytes=").split("-")
            start, end = int(bounds[0]), min(len(data) - 1, int(bounds[1]))
            s.reads += 1
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(data)}")
            self.send_header("Content-Length", str(end - start + 1))
            self.end_headers()
            try:
                self.wfile.write(data[start:end+1])
            except (ConnectionResetError, BrokenPipeError):
                pass
            return
        if path == "/:/timeline":
            s.offset = int(query["time"][0])
            s.timeline.append((query["ratingKey"][0], query["state"][0], s.offset, query["duration"][0]))
            s.sessions.add(self.headers.get("X-Plex-Session-Identifier"))
            return self.reply({})
        if path in ("/:/scrobble", "/:/unscrobble"):
            s.actions.append((path, query["key"][0]))
            return self.reply({})
        s.faults.append("unexpected request")
        self.send_error(404)


def main():
    with ExitStack() as stack:
        temp = Path(stack.enter_context(tempfile.TemporaryDirectory()))
        sample = temp / "sample.mp4"
        duplicate = temp / "sample.mkv"
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i",
                        "testsrc2=size=320x180:rate=15", "-f", "lavfi", "-i", "sine=frequency=440",
                        "-t", "40", "-c:v", "libx264", "-preset", "veryfast", "-c:a", "aac",
                        "-ac", "2", "-movflags", "+faststart", str(sample)], check=True)
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-i", str(sample),
                        "-c", "copy", str(duplicate)], check=True)
        samples = {"mp4": sample.read_bytes(), "mkv": duplicate.read_bytes()}
        servers = []
        for index in range(2):
            server = stack.enter_context(ThreadingHTTPServer(("127.0.0.1", 0), Fixture))
            server.samples = samples
            server.offset = 7500
            server.token = f"server-{index}"
            server.reads = 0
            server.faults, server.timeline, server.actions, server.sessions = [], [], [], set()
            threading.Thread(target=server.serve_forever, daemon=True).start()
            stack.callback(server.shutdown)
            servers.append(server)
        ports = ",".join(str(server.server_port) for server in servers)
        subprocess.run(["scripts/test.sh", "-j", "2", "--disable-automatic-resolution", "--filter", "plex"],
                       env={**os.environ, "KATER_PLEX_PORTS": ports}, cwd=Path(__file__).resolve().parents[1], check=True)
        for server in servers:
            assert server.reads and not server.faults
            assert server.timeline == [("42", "playing", 7500, "40000"), ("42", "stopped", 32000, "40000")]
            assert len(server.sessions) == 1 and None not in server.sessions
            assert server.actions == [("/:/scrobble", "42"), ("/:/unscrobble", "42")]
        print("Plex fixtures passed on both endpoints. Direct playback, seek, one stop and isolated watch state verified.")


if __name__ == "__main__":
    main()
