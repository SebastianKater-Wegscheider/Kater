"""Exercise response limits, redirects and interrupted transfers on loopback."""
import gzip
from collections import Counter
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import subprocess
import threading
import time
from urllib.parse import parse_qs, urlsplit

PAYLOAD = bytes(range(251)) * 2048


class FileHandler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def serve(self):
        url = urlsplit(self.path)
        if url.path.startswith("/wake/"):
            case = url.path.rsplit("/", 1)[-1]
            self.server.wake_hits[case] += 1
            self.rfile.read(int(self.headers.get("Content-Length", 0)))
            body = b"complete"
            self.send_response({"denied": 401, "unavailable": 503, "limited": 429}.get(case, 200))
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            # Drop a connection mid-page, after URLSession has accepted headers.
            if case == "recovered" and self.server.wake_hits[case] == 2:
                self.wfile.write(body)
            else:
                self.wfile.write(body[:2])
            return
        if url.path == "/throttle":
            self.server.throttle_hits += 1
            self.send_response(429 if self.server.throttle_hits == 1 else 200)
            self.send_header("Retry-After", "90")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if url.path == "/player_api.php":
            params = parse_qs(url.query)
            action = params.get("action", [""])[0]
            if action == "get_live_streams":
                rows = [{"name": "City News", "stream_id": 1}, {"name": "Duplicate", "stream_id": 1},
                        {"name": "Missing ID"}, {"name": "Field One", "stream_id": 2}]
                data = [] if params.get("username") == ["empty"] else rows
            elif action == "get_live_categories":
                data = []
            else:
                data = {"user_info": {"auth": 1}}
            body = json.dumps(data).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if url.path in ("/lineup", "/guide-data", "/broken", "/recovering-guide"):
            self.server.guide_hits.append(url.path)
            body = {"/lineup": b'#EXTM3U x-tvg-url="/guide-data"\n#EXTINF:-1 tvg-id="a",One\n/live.ts\n',
                    "/guide-data": self.server.guide, "/broken": b"<tv>",
                    "/recovering-guide": b"<tv/>" if self.server.guide_hits.count("/recovering-guide") == 1
                    else self.server.guide}[url.path]
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if url.path in ("/hop", "/foreign", "/again"):
            target = {"/hop": "busy", "/foreign": f"http://127.0.0.1:{self.server.other}/refused",
                      "/again": "/again"}[url.path]
            self.send_response(302)
            self.send_header("Location", target)
            self.end_headers()
            return
        if url.path in ("/busy", "/refused"):
            self.server.hits.append(url.path)
            self.send_response(429)
            self.end_headers()
            return
        if url.path in ("/repeat/Items", "/paged/Items"):
            start = parse_qs(url.query)["startIndex"][0]
            row = "0" if url.path == "/repeat/Items" else start
            body = json.dumps({"Items": [{"Id": row, "Name": "Set " + row}], "TotalRecordCount": 2}).encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path in ("/redirect", "/other-origin"):
            self.send_response(302)
            target = "/small" if self.path == "/redirect" else f"http://localhost:{self.server.server_port}/small"
            self.send_header("Location", target)
            self.end_headers()
            return
        if self.path in ("/small", "/unknown", "/gzip", "/denied", "/slow", "/empty", "/guide"):
            body = b"<tv/>" if self.path == "/guide" else b"abcdefgh"
            if self.path == "/empty":
                body = b""
            self.send_response({"/denied": 403, "/empty": 204}.get(self.path, 200))
            if self.path == "/gzip":
                body = gzip.compress(b"x" * 4096)
                self.send_header("Content-Encoding", "gzip")
            if self.path != "/unknown":
                self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if self.path == "/slow":
                time.sleep(1)
            try:
                self.wfile.write(body)
            except (BrokenPipeError, ConnectionResetError):
                pass
            return
        if self.path in ("/short-range", "/long-range", "/end-range"):
            if self.path == "/end-range":
                self.send_response(416)
                self.send_header("Content-Range", "bytes */8")
                body = b"out of range"
            else:
                self.send_response(206)
                self.send_header("Content-Range", "bytes 4-7/8")
                body = b"123" if self.path == "/short-range" else b"12345"
            self.end_headers()
            self.wfile.write(body)
            return
        value = self.headers.get("Range")
        if self.path == "/interrupted-range":
            self.server.range_hits.append((self.command, value))
        payload = PAYLOAD * 35 if self.path == "/large" else PAYLOAD
        content = payload
        if value and self.path != "/ignore":
            start, end = value.split("=")[1].split("-")
            first = int(start)
            last = min(len(payload), int(end) + 1 if end else len(payload))
            if first >= len(payload):
                self.send_response(416)
                self.send_header("Content-Range", f"bytes */{len(payload)}")
                self.end_headers()
                return
            content = payload[first:last]
            self.send_response(206)
            if self.path == "/wrong":
                first += 1
            self.send_header("Content-Range", f"bytes {first}-{last - 1}/{len(payload)}")
        else:
            self.send_response(200)
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        if self.command == "GET":
            try:
                # Close mid-range after a valid header. Recovery must request
                # the same block again after checking the file identity.
                if self.path == "/interrupted-range" and len(self.server.range_hits) == 1:
                    content = content[:10_000]
                self.wfile.write(content)
            except (BrokenPipeError, ConnectionResetError):
                pass

    do_GET = do_HEAD = do_POST = serve


if __name__ == "__main__":
    with (ThreadingHTTPServer(("127.0.0.1", 0), FileHandler) as server,
          ThreadingHTTPServer(("127.0.0.1", 0), FileHandler) as other):
        server.other = other.server_port
        server.guide_hits = []
        server.range_hits = []
        server.throttle_hits = 0
        server.wake_hits = Counter()
        start = datetime.now(timezone.utc) - timedelta(minutes=5)
        stop = start + timedelta(hours=2)
        server.guide = gzip.compress(
            (f'<tv><programme channel="a" start="{start:%Y%m%d%H%M%S} +0000" stop="{stop:%Y%m%d%H%M%S} +0000">'
             '<title>Fiction</title></programme></tv>').encode())
        for endpoint in (server, other):
            endpoint.hits = []
            threading.Thread(target=endpoint.serve_forever, daemon=True).start()
        try:
            subprocess.run(["scripts/test.sh", "-j", "2", "--disable-automatic-resolution",
                            "--filter", "FileSourceTests|LiveInputTests|liveRedirectLoopback|"
                                        "guideRefreshLoopback|catalogue.*Loopback"],
                           cwd=Path(__file__).resolve().parents[1], check=True,
                           env={**os.environ, "KATER_FILE_PORT": str(server.server_port)})
            assert server.hits == ["/busy", "/busy"] and not other.hits
            assert server.guide_hits == ["/lineup", "/guide-data", "/guide-data", "/broken",
                                         "/lineup", "/recovering-guide", "/recovering-guide"]
            assert server.throttle_hits == 2
            block = ("GET", "bytes=300003-370002")
            assert server.range_hits == [block, ("HEAD", None), block]
            assert server.wake_hits == dict(recovered=2, outage=2, suspended=1, superseded=1,
                                            denied=1, unavailable=1, limited=1, write=1, ordinary=1, playlist=1)
        finally:
            server.shutdown()
            other.shutdown()
