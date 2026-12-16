"""Use the generated .local/media/test*.ts files with an isolated Xtream HLS provider."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import subprocess
import threading
from urllib.parse import urlsplit, parse_qs


class Server(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        parts = urlsplit(self.path)
        path = parts.path
        media = "application/json"
        if path == "/player_api.php":
            action = parse_qs(parts.query).get("action", [""])[0]
            if action == "get_live_categories":
                result = []
            elif action == "get_live_streams":
                result = [dict(name=f"Field {n}", stream_id=n) for n in (1, 2, 3)]
            else:
                result = dict(user_info=dict(auth=1, active_cons=int(bool(self.server.opened)), max_connections=self.server.limit,
                                             allowed_output_formats=["m3u8"]))
            body = json.dumps(result).encode()
        elif path == "/xmltv.php":
            media, body = "application/xml", b"<tv/>"
        elif path in ["/allow", "/deny"]:
            self.server.limit = 2 if path == "/allow" else 1
            body = b"{}"
        elif path.endswith(".m3u8"):
            if not path.endswith("/1.m3u8") and self.server.limit != 2:
                self.server.violations += 1
                return self.send_error(403)
            self.server.opened.add(path.split("/")[-1])
            media = "application/vnd.apple.mpegurl"
            header = "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:2\n#EXT-X-MEDIA-SEQUENCE:0\n"
            segments = "".join(f"#EXTINF:2.000,\n/test{n}.ts\n" for n in range(30))
            body = (header + segments + "#EXT-X-ENDLIST\n").encode()
        elif path in [f"/test{n}.ts" for n in range(30)]:
            media = "video/mp2t"
            body = (Path(".local/media") / path[1:]).read_bytes()
        else:
            return self.send_error(404)
        self.send_response(200)
        self.send_header("Content-Type", media)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass


if __name__ == "__main__":
    subprocess.run(["scripts/compile-check.sh", "debug", "Sources/MediaPlayer/Library.swift",
                    "Sources/MediaPlayer/Playback.swift", "scripts/check-multiview.swift",
                    "-o", ".local/CheckMultiview"], check=True)
    with ThreadingHTTPServer(("127.0.0.1", 0), Server) as server:
        server.limit, server.violations, server.opened = 1, 0, set()
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run([".local/CheckMultiview", str(server.server_port)], check=True, timeout=80)
            assert server.violations == 0 and server.opened == {"1.m3u8", "2.m3u8"}
            print("No video requests exceeded the provider limit or opened a third tile")
        finally:
            server.shutdown()
