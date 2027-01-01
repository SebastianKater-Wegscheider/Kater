#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Time the app model on macOS or iOS with a delayed, interrupted and recovered loopback library."""
import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import socket
import statistics
import subprocess
import tempfile
import threading
from urllib.parse import parse_qs, urlsplit
import uuid

ROOT = Path(__file__).resolve().parents[1]


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def reply(self, body, status=200):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        request = urlsplit(self.path)
        if request.path == "/socket":
            return self.reply({}, 404)
        if request.path.startswith("/fixture/"):
            self.server.phase = request.path.split("/")[-1]
            self.server.opened.set()
            return self.reply({})
        if self.server.phase == "offline":
            self.server.dropped += 1
            self.connection.shutdown(socket.SHUT_RDWR)
            return
        self.server.reads.append((request.path, parse_qs(request.query).get("limit")))
        if not self.server.opened.wait(8):
            self.server.blocked = True
            return self.reply({}, 503)
        if request.path == "/Items":
            return self.reply({"Items": [{"Id": str(n)} for n in range(24)], "TotalRecordCount": self.server.count})
        if request.path == "/UserItems/Resume":
            seconds = 485 if self.server.phase == "online" else 420
            return self.reply({"Items": [{"Id": str(n), "Name": f"Station {n}", "Type": "Movie",
                               "RunTimeTicks": 5400 * 10_000_000,
                               "UserData": {"PlaybackPositionTicks": seconds * 10_000_000}} for n in range(5)]})
        self.reply({}, 404)


def run(check, count):
    with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        server.opened = threading.Event()
        server.count = count
        server.blocked = False
        server.reads = []
        server.phase = "waiting"
        server.dropped = 0
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            data = check(count, server.server_port)
        finally:
            server.opened.set()
            server.shutdown()
            thread.join()
        assert not server.blocked, "the saved library waited for the server"
        assert server.dropped > 0, "offline scenario did not run"
        assert server.reads == [("/Items", ["24"]), ("/UserItems/Resume", ["50"]),
                                ("/UserItems/Resume", ["50"])], server.reads
        return json.loads(data)


def simulate(args):
    touch = args.simulator == "touch"
    host = "KaterTouch" if touch else "Kater"
    scheme = "KaterTouch" if touch else "KaterMobile"
    spec = "ipod.yml" if touch else "testflight.yml"
    project = "Startup" + scheme
    with tempfile.NamedTemporaryFile(mode="w", dir=ROOT, suffix=".yml") as config:
        config.write(f"""include: [{spec}]
name: {project}
targets:
  {scheme}:
    scheme:
      testTargets:REPLACE: [StartupTests]
  StartupTests:
    type: bundle.unit-test
    platform: iOS
    sources: [scripts/check-startup.swift]
    dependencies:
      - target: {scheme}
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
        PRODUCT_BUNDLE_IDENTIFIER: cloud.kater.player.startup.tests
        TEST_HOST: "$(BUILT_PRODUCTS_DIR)/{host}.app/{host}"
        BUNDLE_LOADER: "$(TEST_HOST)"
""")
        config.flush()
        subprocess.run(["xcodegen", "generate", "--spec", config.name], cwd=ROOT, check=True)
    simctl = ["xcrun", "simctl"]
    device = subprocess.check_output(simctl + ["create", "Kater Startup " + str(uuid.uuid4()),
                                              args.type, args.runtime], text=True).strip()

    def check(count, port):
        env = dict(os.environ, TEST_RUNNER_KATER_START_PORT=str(port), TEST_RUNNER_KATER_START_COUNT=str(count))
        command = ["xcodebuild", "-project", project + ".xcodeproj", "-scheme", scheme,
                   "-destination", "id=" + device, "-configuration", "Debug", "-jobs", "2",
                   "-parallel-testing-enabled", "NO", "-derivedDataPath", ".local/" + project,
                   "SWIFT_EMIT_LOC_STRINGS=YES", "COMPILER_INDEX_STORE_ENABLE=NO", "test"]
        build = subprocess.run(command, cwd=ROOT, env=env, text=True, stdout=subprocess.PIPE)
        if build.returncode:
            print(build.stdout)
            build.check_returncode()
        return next(line for line in build.stdout.splitlines() if re.match(r'^\{.*"saved_ms":', line))

    try:
        subprocess.run(simctl + ["bootstatus", device, "-b"], check=True)
        return [run(check, args.count) for _ in range(args.runs)]
    finally:
        subprocess.run(simctl + ["shutdown", device], check=False)
        subprocess.run(simctl + ["delete", device], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, default=Path(".local/CheckStartup"))
    parser.add_argument("--count", type=int, default=12000)
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--simulator", choices=["touch", "mobile"])
    parser.add_argument("--runtime", default="com.apple.CoreSimulator.SimRuntime.iOS-27-3")
    parser.add_argument("--type", default="com.apple.CoreSimulator.SimDeviceType.iPhone-17e")
    args = parser.parse_args()
    if args.count < 24 or args.runs < 1:
        parser.error("Use at least 24 titles and one run")
    def mac(count, port):
        return subprocess.check_output([args.binary.resolve(), str(count), str(port), "--verify"], timeout=45)

    rows = simulate(args) if args.simulator else [run(mac, args.count) for _ in range(args.runs)]
    print("median", {key: round(statistics.median(row[key] for row in rows), 2) for key in rows[0]})
