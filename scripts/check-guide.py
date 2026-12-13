"""Run an isolated playlist/guide fault against the app's Library. No media or passwords."""
import datetime
import os
import pathlib
import platform
import subprocess
import threading
import urllib.parse
from http.server import BaseHTTPRequestHandler, HTTPServer


class GuideServer(BaseHTTPRequestHandler):
    loads = 0
    guides = 0

    def log_message(self, *_):
        pass

    def do_GET(self):
        path = urllib.parse.urlsplit(self.path).path
        if path == "/stations.m3u":
            reply = "#EXTM3U\n" + "".join(
                f'#EXTINF:-1 group-title="Group {i%2}",Station {i:03d}\n/empty/{i}.ts\n'
                for i in range(1, 151))
        elif path == "/tv/list.m3u":
            GuideServer.loads += 1
            reply = ('#EXTM3U x-tvg-url="../guide.xml"\n'
                     '#EXTINF:-1 tvg-id="a",Alpine\n'
                     f'/stream.ts?revision={GuideServer.loads}\n')
        elif path == "/guide.xml":
            GuideServer.guides += 1
            if GuideServer.guides == 2:
                # A well-formed XML login page, not an XMLTV response.
                reply = "<html><title>Login</title></html>"
            else:
                now = datetime.datetime.now(datetime.timezone.utc)
                start = (now - datetime.timedelta(minutes=15)).strftime("%Y%m%d%H%M%S %z")
                end = (now + datetime.timedelta(hours=2)).strftime("%Y%m%d%H%M%S %z")
                title = "Before" if GuideServer.guides == 1 else "Latest"
                reply = (f'<tv><programme channel="a" start="{start}" stop="{end}">'
                         f'<title>{title}</title></programme></tv>')
        else:
            self.send_error(404)
            return
        data = reply.encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    os.chdir(pathlib.Path(__file__).resolve().parents[1])
    pathlib.Path(".local").mkdir(exist_ok=True)
    subprocess.run(["swift", "build", "--target", "MediaCore"], check=True)
    root = pathlib.Path(subprocess.check_output(["swift", "build", "--show-bin-path"], text=True).strip())
    subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "6",
                    "-target", f"{platform.machine()}-apple-macos26.0", "-I", root / "Modules",
                    *(root / "MediaCore.build").glob("*.swift.o"),
                    *(p for p in pathlib.Path("Sources/MediaPlayer").glob("*.swift")
                      if p.name != "PlayerApp.swift"),
                    "scripts/check-guide.swift",
                    "-o", ".local/CheckGuide"], check=True)
    with HTTPServer(("127.0.0.1", 0), GuideServer) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            subprocess.run([".local/CheckGuide", str(server.server_port)], check=True, timeout=60)
            assert GuideServer.loads == GuideServer.guides == 3
        finally:
            server.shutdown()
