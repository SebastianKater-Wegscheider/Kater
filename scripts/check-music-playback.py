#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Exercise the actual queue player with muted, fictional, range-served audio."""
import array
import io
import math
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import wave
from urllib.parse import urlsplit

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
    return wav.read_bytes(), alac.read_bytes()


class Probe(fixture.API):
    def do_GET(self):
        path = urlsplit(self.path).path
        if path == "/fixture/held":
            return self.send_data(200, "text/plain", b"yes" if self.server.held.is_set() else b"no")
        if path == "/fixture/release":
            self.server.release.set()
            return self.send_data(200, "text/plain")
        return super().do_GET()

    def audio(self, track):
        self.alac = self.path.startswith("/alac/")
        if self.path.startswith("/late/") and track["id"] == "t1-2":
            self.server.held.set()
            self.server.release.wait(timeout=10)
        if self.path.startswith("/revoked/") and self.headers.get("Range") != "bytes=0-0":
            return self.send_data(401, "text/plain")
        if self.path.startswith("/failure/") and track["id"] == "t1-2":
            return self.send_data(401, "text/plain")
        # Use the normal fixture's response and byte-range checks for both formats.
        super().audio(dict(track, track=2 if self.alac else 1))

    def send_data(self, status, content_type, data=b"", **headers):
        if content_type == "audio/wav" and self.alac:
            content_type = "audio/mp4"
        super().send_data(status, content_type, data, **headers)


def main():
    os.chdir(Path(__file__).resolve().parents[1])
    fixture.DURATION = 3
    with tempfile.TemporaryDirectory() as folder, fixture.Fixture(("127.0.0.1", 0), Probe) as server:
        app = Path(folder) / "CheckMusicPlayback"
        subprocess.run(["scripts/compile-check.sh", "debug", "Sources/MediaPlayer/MusicAccounts.swift",
                        "Sources/MediaPlayer/MusicPlayback.swift", "scripts/check-music-playback.swift",
                        "-o", app], check=True)
        data = tones(Path(folder))
        fixture.signal = lambda index: data[index % 2]
        server.library = fixture.catalogue()
        server.personal = False
        server.expired = set()
        server.held = threading.Event()
        server.release = threading.Event()
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run([app, str(server.server_port)], check=True, timeout=100)
        finally:
            server.release.set()
            server.shutdown()


if __name__ == "__main__":
    main()
