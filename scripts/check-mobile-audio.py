#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Run the iPhone or iPad audio actions in a new disposable simulator with silent fixtures."""
import argparse
from contextlib import contextmanager, ExitStack
from http.server import ThreadingHTTPServer
import importlib.util
import os
from pathlib import Path
import subprocess
import threading
from types import SimpleNamespace
from unittest.mock import patch
import uuid

import music_fixture as music


ROOT = Path(__file__).resolve().parents[1]


class Music(music.API):
    def do_GET(self):
        if self.path in ["/fixture/offline", "/fixture/online", "/fixture/denied"]:
            self.server.offline = self.path.endswith("offline")
            self.server.denied = self.path.endswith("denied")
            return self.send_data(200, "text/plain", b"ok")
        if self.server.denied:
            return self.send_data(403, "text/plain")
        if self.server.offline:
            return self.send_data(503, "text/plain")
        return super().do_GET()

    do_HEAD = do_GET


@contextmanager
def serve(server):
    with server:
        worker = threading.Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            yield str(server.server_port)
        finally:
            server.shutdown()
            worker.join()


@contextmanager
def fixtures():
    spec = importlib.util.spec_from_file_location("books", ROOT / "scripts/audiobookshelf-fixture.py")
    books = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(books)
    books.args = SimpleNamespace(rotate=False, series=False, empty=False, slow_downloads=False,
                                 deny_downloads=False, fail_sync=False, replace_edition=False,
                                 handoff=False, media=False, covers=None)
    books.TRACK = books.recording(120)
    books.singles = {}
    books.progress("ferry", 97)

    class Books(books.Handler):
        def log_message(self, *args):
            pass

        def serve(self):
            if self.path in ["/fixture/offline", "/fixture/online"]:
                self.server.offline = self.path.endswith("offline")
                return self.send({})
            if self.server.offline:
                return self.send({}, 503)
            return super().serve()

        do_GET = do_POST = do_HEAD = do_PATCH = serve

    # A playlist deliberately shares an album name. Two albums have the
    # same name but different performers. Serve silence in every format.
    silent = books.recording(music.DURATION)
    with ExitStack() as stack:
        # A cold library and an attached car ask for metadata and thumbnails
        # together. The standard library's five pending sockets can overflow.
        stack.enter_context(patch.object(ThreadingHTTPServer, "request_queue_size", 64))
        stack.enter_context(patch.object(music, "MIXES", music.MIXES + [("Harbour Lights", ["t3-3"])]))
        stack.enter_context(patch.object(music, "RELEASES", music.RELEASES + [("Night Windows", 0, ["Closer"])]))
        stack.enter_context(patch.object(music, "signal", lambda _: silent))
        server = music.Fixture(("127.0.0.1", 0), Music)
        server.library = music.catalogue()
        server.personal = False
        server.offline = False
        server.denied = False
        server.collections = {}
        music_port = stack.enter_context(serve(server))
        book_server = ThreadingHTTPServer(("127.0.0.1", 0), Books)
        book_server.offline = False
        book_port = stack.enter_context(serve(book_server))
        yield dict(os.environ, TEST_RUNNER_KATER_AUDIO_BOOK_PORT=book_port,
                   TEST_RUNNER_KATER_AUDIO_MUSIC_PORT=music_port)


def run(device, derived):
    with fixtures() as environment:
        subprocess.run(["xcodegen", "generate", "--spec", "mobile-audio-tests.yml"], check=True, cwd=ROOT)
        subprocess.run(["xcodebuild", "-project", "KaterAudioTests.xcodeproj", "-scheme", "KaterMobile",
                        "-configuration", "Debug", "-destination", "id=" + device, "-jobs", "2",
                        "-parallel-testing-enabled", "NO", "-derivedDataPath", str(derived),
                        "SWIFT_EMIT_LOC_STRINGS=YES", "COMPILER_INDEX_STORE_ENABLE=NO", "test"],
                       check=True, cwd=ROOT, env=environment)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime", default="com.apple.CoreSimulator.SimRuntime.iOS-27-3")
    parser.add_argument("--type", default="com.apple.CoreSimulator.SimDeviceType.iPhone-17e")
    args = parser.parse_args()
    simctl = ["xcrun", "simctl"]
    device = subprocess.check_output(simctl + ["create", "Kater Audio " + str(uuid.uuid4()),
                                              args.type, args.runtime], text=True).strip()
    try:
        subprocess.run(simctl + ["bootstatus", device, "-b"], check=True)
        run(device, ROOT / ".local/audio-checks")
    finally:
        subprocess.run(simctl + ["shutdown", device], check=False)
        subprocess.run(simctl + ["delete", device], check=True)
