"""Verify bounded seeking and interrupted transfers against three loopback HTTP behaviours."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import subprocess
import threading

PAYLOAD = bytes(range(251)) * 2048


class FileHandler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def serve(self):
        value = self.headers.get("Range")
        content = PAYLOAD
        if value and self.path != "/ignore":
            start, end = value.split("=")[1].split("-")
            first = int(start)
            last = min(len(PAYLOAD), int(end) + 1 if end else len(PAYLOAD))
            if first >= len(PAYLOAD):
                self.send_response(416)
                self.send_header("Content-Range", f"bytes */{len(PAYLOAD)}")
                self.end_headers()
                return
            content = PAYLOAD[first:last]
            self.send_response(206)
            if self.path == "/wrong":
                first += 1
            self.send_header("Content-Range", f"bytes {first}-{last - 1}/{len(PAYLOAD)}")
        else:
            self.send_response(200)
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        if self.command == "GET":
            try:
                self.wfile.write(content)
            except (BrokenPipeError, ConnectionResetError):
                pass

    do_GET = do_HEAD = serve


if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", 0), FileHandler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run(["scripts/test.sh", "-j", "2", "--disable-automatic-resolution", "--filter", "FileSourceTests"],
                           cwd=Path(__file__).resolve().parents[1], check=True,
                           env={**os.environ, "KATER_FILE_PORT": str(server.server_port)})
        finally:
            server.shutdown()
