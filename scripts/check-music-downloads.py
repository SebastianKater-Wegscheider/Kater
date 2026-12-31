#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Exercise private music downloads with loopback-only generated test tones."""
import os
from pathlib import Path
import subprocess
import tempfile
import threading

import music_fixture as fixture


class LoginRace(fixture.API):
    def do_GET(self):
        if self.path == "/fixture/pending":
            return self.send_data(200, "text/plain", b"yes" if self.server.pending.is_set() else b"no")
        if self.path == "/fixture/release":
            self.server.release.set()
            return self.send_data(200, "text/plain")
        if self.path.startswith("/travel-a/subsonic/rest/stream.view") and not self.server.release.is_set():
            self.server.pending.set()
            self.server.release.wait(timeout=12)
        super().do_GET()


def main():
    os.chdir(Path(__file__).resolve().parents[1])
    fixture.DURATION = 60  # A WAV spans more than one 2 MiB checkpoint.
    with tempfile.TemporaryDirectory() as folder, fixture.Fixture(("127.0.0.1", 0), LoginRace) as server:
        server.pending = threading.Event()
        server.release = threading.Event()
        server.library = fixture.catalogue()
        server.personal = True
        server.observed = {}
        server.expired = set()
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run(["scripts/test.sh", "-j", "2", "--filter", "MusicDownloadTests"], check=True,
                           env={**os.environ, "KATER_MUSIC_FILES_PORT": str(server.server_port)})
            app = Path(folder) / "CheckMusicDownloads"
            subprocess.run(["scripts/compile-check.sh", "debug", "-D", "DEBUG", "-D", "KATER_DOWNLOAD_PROBE",
                            "Sources/MediaPlayer/MusicAccounts.swift", "Sources/MediaPlayer/MusicDiscovery.swift",
                            "Sources/MediaPlayer/MusicDownloadController.swift", "Sources/MediaPlayer/MusicPlayback.swift",
                            "scripts/check-music-playback.swift", "scripts/check-music-downloads.swift",
                            "-o", app], check=True)
            subprocess.run([app, str(server.server_port)], check=True, timeout=60)
        finally:
            server.release.set()
            server.shutdown()


if __name__ == "__main__":
    main()
