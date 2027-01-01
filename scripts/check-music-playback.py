#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Exercise the queue with muted, generated audio, with and without ranges."""
import array
import io
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import wave
from urllib.parse import parse_qs, urlsplit

import music_fixture as fixture


def tones(folder):
    # Split an integral number of cycles at each cut. No silence or fade at
    # either edge. A discontinuity in the player clock is reported separately.
    rate = 44100
    samples = array.array("h", (int(320 * math.sin(2 * math.pi * 440 * k / rate)) for k in range(rate)))
    if sys.byteorder != "little":
        samples.byteswap()
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as target:
        target.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        target.writeframes(samples.tobytes() * fixture.DURATION)
    wav, alac = folder / "test.wav", folder / "test.m4a"
    wav.write_bytes(buffer.getvalue())
    subprocess.run(["afconvert", "-f", "m4af", "-d", "alac", wav, alac], check=True)
    subprocess.run(["afconvert", "-f", "flac", "-d", "flac", wav, folder / "test.flac"], check=True)
    # A provider converts these originals before streaming. Size the test
    # clips to exactly three seconds of complete 48 kHz MPEG-1 frames.
    if not shutil.which("ffmpeg"):
        print("No ffmpeg available. Using synthetic silent MP3 frames for both library sources.", flush=True)
        return fixture.mp3(0), fixture.mp3(1)
    def convert(source):
        result = subprocess.run(["ffmpeg", "-v", "error", "-i", source, "-c:a", "libmp3lame",
                                 "-ar", "48000", "-b:a", "256k", "-write_xing", "0", "-id3v2_version", "0",
                                 "-f", "mp3", "pipe:1"], check=True, stdout=subprocess.PIPE)
        return result.stdout[:32_000 * fixture.DURATION]
    return convert(wav), convert(alac)


class Probe(fixture.API):
    def do_GET(self):
        path = urlsplit(self.path).path
        if path == "/fixture/finish":
            self.server.finish.set()
            return self.send_data(200, "text/plain")
        if path == "/fixture/held":
            return self.send_data(200, "text/plain", b"yes" if self.server.held.is_set() else b"no")
        if path == "/fixture/release":
            self.server.release.set()
            return self.send_data(200, "text/plain")
        return super().do_GET()

    def audio(self, track):
        if self.path.startswith(("/lossless/", "/native-alac/", "/high-rate/")):
            fields = parse_qs(urlsplit(self.path).query, keep_blank_values=True)
            if "format" in fields or "maxBitRate" in fields:
                return self.send_data(400, "text/plain")
            return self.audio_bytes(*self.server.direct[self.path.split("/")[1]])
        self.alac = self.path.startswith("/alac/")
        if self.path.startswith(("/cold/", "/warm/", "/partial/")) and track["id"] == "t1-1":
            mode = self.path.split("/")[1]
            self.server.opens[mode] += 1
            time.sleep(0.35)  # Identical simulated encoder startup.
        if self.path.startswith("/late/") and track["id"] == "t1-2":
            self.server.held.set()
            self.server.release.wait(timeout=10)
        if self.path.startswith("/progressive/"):
            # A single encoder ignores Range. Do not send a length or EOF
            # until the muted player clock has advanced.
            self.send_response(200)
            self.send_header("Content-Type", "audio/mpeg")
            self.send_header("Accept-Ranges", "none")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            chunk = fixture.mp3(0)
            for _ in range(6):
                self.wfile.write(f"{len(chunk):x}\r\n".encode() + chunk + b"\r\n")
            self.wfile.flush()
            if self.server.finish.wait(timeout=20):
                self.wfile.write(b"0\r\n\r\n")
            self.close_connection = True
            return
        if self.path.startswith("/revoked/"):
            return self.send_data(401, "text/plain")
        if self.path.startswith("/failure/") and track["id"] == "t1-2":
            return self.send_data(401, "text/plain")
        # Use the normal fixture's response and byte-range checks for both formats.
        super().audio(dict(track, track=2 if self.alac else 1))


def main():
    os.chdir(Path(__file__).resolve().parents[1])
    fixture.DURATION = 3
    with tempfile.TemporaryDirectory() as folder, fixture.Fixture(("127.0.0.1", 0), Probe) as server:
        app = Path(folder) / "CheckMusicPlayback"
        subprocess.run(["scripts/compile-check.sh", "debug", "-D", "KATER_WARMUP_PROBE", "Sources/MediaPlayer/MusicAccounts.swift",
                        "Sources/MediaPlayer/MusicPlayback.swift", "scripts/check-music-playback.swift",
                        "-o", app], check=True)
        data = tones(Path(folder))
        frame = bytes([0xff, 0xfb, 0xe4, 0]) + bytes(956)
        server.direct = {
            "lossless": ((Path(folder) / "test.flac").read_bytes(), "audio/flac"),
            "native-alac": ((Path(folder) / "test.m4a").read_bytes(), "audio/mp4"),
            "high-rate": (frame * 125, "audio/mpeg"),  # 320 kbps at 48 kHz
        }
        fixture.mp3 = lambda index: data[index % 2]
        server.library = fixture.catalogue()
        server.personal = False
        server.expired = set()
        server.opens = {"cold": 0, "warm": 0, "partial": 0}
        server.held = threading.Event()
        server.finish = threading.Event()
        server.release = threading.Event()
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run([app, str(server.server_port)], check=True, timeout=100)
            if server.opens != {"cold": 1, "warm": 1, "partial": 1}:
                raise RuntimeError("Preparing the first song must reuse its transfer")
        finally:
            server.release.set()
            server.finish.set()
            server.shutdown()


if __name__ == "__main__":
    main()
