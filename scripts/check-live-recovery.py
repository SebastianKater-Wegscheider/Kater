"""Exercise live mpv decoder startup and recovery on Mac using generated transport streams."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading


class Provider(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        if self.path not in ("/interlaced.ts", "/join.ts", "/early.ts", "/stall.ts", "/progressive.ts"):
            return self.send_error(404)
        self.server.tunes.append(self.path)
        filename = "interlaced.ts" if self.path == "/interlaced.ts" else "progressive.ts"
        with (self.server.folder / filename).open("rb") as media:
            # Join 2.5 and 0.5 seconds into a four-second GOP, off a packet boundary.
            offset = {"/join.ts": 2500, "/early.ts": 500}.get(self.path, 0)
            media.seek(offset * 1500)
            self.send_response(200)
            self.send_header("Content-Type", "video/mp2t")
            self.end_headers()
            try:
                if self.path == "/stall.ts":
                    self.wfile.write(media.read(128))
                    self.connection.settimeout(20)
                    self.connection.recv(1)
                else:
                    shutil.copyfileobj(media, self.wfile)
            except (BrokenPipeError, ConnectionResetError, TimeoutError):
                pass


def generate(folder):
    for name, size, seconds, gop, options in [
        # A single random-access picture. Losing it prevents software recovery.
        ("interlaced", "1920x1080", "8", "250",
         ["-vf", "tinterlace=mode=interleave_top", "-flags", "+ilme+ildct", "-x264-params", "tff=1"]),
        ("progressive", "1280x720", "10", "200",
         ["-muxrate", "12000000", "-muxdelay", "0.7", "-mpegts_flags", "+omit_rai"]),
    ]:
        subprocess.run([
            "ffmpeg", "-v", "error", "-nostdin", "-filter_threads", "1",
            "-f", "lavfi", "-i", f"testsrc2=size={size}:rate=50",
            "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo", "-t", seconds,
            "-c:v", "libx264", "-threads", "2", "-preset", "veryfast", "-g", gop, "-keyint_min", gop,
            "-sc_threshold", "0", "-pix_fmt", "yuv420p", "-c:a", "aac", "-pes_payload_size", "0", *options,
            folder / f"{name}.ts",
        ], check=True)


def check(folder):
    with ThreadingHTTPServer(("127.0.0.1", 0), Provider) as server:
        server.folder = folder
        server.tunes = []
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            result = subprocess.run(
                ["scripts/test.sh", "-j", "2", "--filter", "mpvLiveDecoderRecovery|liveStartUses|liveStartBounds"],
                env=dict(os.environ, KATER_LIVE_RECOVERY_PORT=str(server.server_port)),
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
            for line in result.stdout.splitlines():
                if result.returncode or " progress " in line or "Test run with" in line:
                    print(line)
            result.check_returncode()
            assert server.tunes == ["/interlaced.ts", "/join.ts", "/early.ts", "/stall.ts", "/progressive.ts"]
        finally:
            server.shutdown()


if __name__ == "__main__":
    Path(".local").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=".local") as tmp:
        folder = Path(tmp)
        generate(folder)
        check(folder)
