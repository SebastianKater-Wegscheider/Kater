"""Measure mpv filter output using the same generated video as a recording and a live response."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import subprocess
import tempfile
import threading


class Broadcast(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def copyfile(self, source, outputfile):
        try:
            super().copyfile(source, outputfile)
        except (BrokenPipeError, ConnectionResetError):
            pass  # The player closes the connection after measuring cadence.


def generate(folder, name, size, rate, codec, order=None):
    video = ["-c:v", codec]
    video += ["-q:v", "6"] if codec == "mpeg2video" else ["-preset", "veryfast"]
    if order:
        # Weave successive moving frames so the two fields have different timestamps.
        video += ["-vf", f"tinterlace=mode=interleave_{order}", "-flags", "+ilme+ildct"]
        if codec == "libx264":
            video += ["-x264-params", "tff=1"]
    subprocess.run([
        "ffmpeg", "-v", "error", "-nostdin", "-filter_threads", "1",
        "-f", "lavfi", "-i", f"testsrc2=size={size}:rate={rate}",
        "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo", "-t", "8",
        *video, "-threads", "2", "-g", "25", "-pix_fmt", "yuv420p", "-c:a", "aac", "-pes_payload_size", "0",
        folder / f"{name}.ts",
    ], check=True)


if __name__ == "__main__":
    Path(".local").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=".local") as tmp:
        folder = Path(tmp).resolve()
        generate(folder, "480i", "720x480", "60000/1001", "mpeg2video", "bottom")
        generate(folder, "576i", "720x576", "50", "mpeg2video", "top")
        generate(folder, "1080i", "1920x1080", "60000/1001", "mpeg2video", "top")
        generate(folder, "avc1080i", "1920x1080", "50", "libx264", "top")
        generate(folder, "720p", "1280x720", "50", "libx264")
        handler = partial(Broadcast, directory=folder)
        with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                result = subprocess.run(
                    ["scripts/test.sh", "-j", "2", "--filter", "mpvFieldCadence"],
                    env=dict(os.environ, KATER_CADENCE_FOLDER=str(folder), KATER_CADENCE_PORT=str(server.server_port)),
                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
                # The demuxer can emit thousands of packet diagnostics between cases.
                for line in result.stdout.splitlines():
                    if result.returncode or " fps " in line or "Test run with" in line:
                        print(line)
                result.check_returncode()
            finally:
                server.shutdown()
