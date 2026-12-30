"""Loopback-only single-connection IPTV test provider. Run fixtures.sh first."""
import datetime
import json
import pathlib
import re
import subprocess
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

root = pathlib.Path(__file__).resolve().parents[1] / ".local/media"
port = 18791
base = f"http://127.0.0.1:{port}"
lock = threading.Lock()
started = time.monotonic()
stats = dict(active=0, peak=0, opens=0, busy=0, interruptions=0, cancellations=0)
interrupted = set()
disconnects = {}
channels = ["Field One", "Alpine", "City News"]


class Provider(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def send(self, data, mime, status=200):
        if isinstance(data, str):
            data = data.encode()
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def do_HEAD(self):
        self.do_GET()

    def do_POST(self):
        # Each runner can interrupt only its own active synthetic channel.
        match = re.fullmatch(r"/disconnect/([a-fA-F0-9-]{36})", self.path)
        with lock:
            signal = disconnects.get(match[1]) if match else None
            if signal:
                signal.set()
        self.send("" if signal else "Missing", "text/plain", 204 if signal else 404)

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        query = urllib.parse.parse_qs(url.query)
        path = url.path
        try:
            if path == "/stats":
                self.send(json.dumps(stats), "application/json")
            elif path == "/busy":
                self.send("Busy", "text/plain", 429)
            elif path == "/field.png":
                logo = root.parents[1] / "Config/Kater.png"
                self.send(logo.read_bytes(), "image/png")
            elif path in ("/channels.m3u", "/catch-up.m3u"):
                replay = path == "/catch-up.m3u"
                guide = "catch-up.xml" if replay else "xmltv.php"
                lines = [f'#EXTM3U x-tvg-url="{base}/{guide}"']
                for i, name in enumerate(channels):
                    suffix = "m3u8" if i == 2 else "ts"
                    logo = ' tvg-logo="/field.png"' if i == 0 else ""
                    group = "Travel" if name == "Alpine" else "Local"
                    archive = (' catchup="append" catchup-days="1" catchup-source="?start={utc}&length={duration}"'
                               if replay and i == 0 else "")
                    lines.extend([f'#EXTINF:-1 tvg-id="ch{i}"{logo}{archive} group-title="{group}",{name}',
                                  f'{base}/live/demo/demo/{i}.{suffix}'])
                self.send("\n".join(lines), "audio/x-mpegurl")
            elif path == "/player_api.php":
                formats = ["m3u8"] if query.get("username") == ["hls"] else ["ts", "m3u8"]
                answer = dict(user_info=dict(auth=1, status="Active", allowed_output_formats=formats,
                                             max_connections="1", active_cons=str(stats["active"])))
                if query.get("action") == ["get_live_streams"]:
                    answer = [dict(name=name, stream_id=i, epg_channel_id=f"ch{i}", category_id="1",
                                   stream_icon="/field.png" if i == 0 else "")
                              for i, name in enumerate(channels)]
                elif query.get("action") == ["get_live_categories"]:
                    answer = [dict(category_id="1", category_name="Local")]
                self.send(json.dumps(answer), "application/json")
            elif path in ("/xmltv.php", "/catch-up.xml"):
                now = datetime.datetime.now(datetime.timezone.utc).replace(minute=0, second=0, microsecond=0)
                def at(hour):
                    return (now + datetime.timedelta(hours=hour)).strftime("%Y%m%d%H%M%S %z")
                shows = [["Sunday football", "Final score", "Weekend review", "The Onside Show", "Late game", "Replay"],
                         ["At the summit", "Night skiing", "Powder days", "Mountain walks", "Ridge run", "Dawn patrol"]]
                earlier = (f'<programme channel="ch0" start="{at(-1)}" stop="{at(0)}">'
                           '<title>First whistle</title></programme>' if path == "/catch-up.xml" else "")
                self.send("<tv>" + earlier + "".join(
                    f'<programme channel="ch{i}" start="{at(n)}" stop="{at(n+1)}"><title>{title}</title>'
                    f'<category>Sport</category><sub-title>Part {n+1}</sub-title>'
                    '<desc>Highlights and interviews from the field.</desc></programme>'
                    for i, titles in enumerate(shows) for n, title in enumerate(titles)) + "</tv>", "application/xml")
            elif path.endswith(".m3u8"):
                index = int((time.monotonic() - started) / 2)
                lines = ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-TARGETDURATION:2",
                         f"#EXT-X-MEDIA-SEQUENCE:{index}", f"#EXT-X-DISCONTINUITY-SEQUENCE:{index//30}"]
                for n in range(index, index+6):
                    if n > index and n % 30 == 0:
                        lines.append("#EXT-X-DISCONTINUITY")
                    lines.extend(["#EXTINF:2.000,", f"/test{n%30}.ts?n={n}"])
                self.send("\n".join(lines) + "\n", "application/vnd.apple.mpegurl")
            elif re.fullmatch(r"/test\d{1,2}\.ts", path):
                self.send((root / path[1:]).read_bytes(), "video/mp2t")
            elif path == "/live/fallback/demo/0.ts":
                self.send(bytes(4096), "video/mp2t")
            elif re.fullmatch(r"/live/demo/demo/\d+\.ts", path):
                self.stream("movie.mp4")
            elif path in ("/hd/2.ts", "/hd/4.ts"):
                filename = f"hd-{path[4]}.mp4"
                if (root / filename).is_file():
                    self.stream(filename)
                else:
                    self.send("Run scripts/hd-fixtures.sh", "text/plain", 404)
            elif path == "/hd.m3u":
                lines = ["#EXTM3U"]
                for interval in [4, 2]:
                    lines += [f"#EXTINF:-1,HD {interval}", f"{base}/hd/{interval}.ts"]
                self.send("\n".join(lines), "audio/x-mpegurl")
            elif path == "/interruptions.m3u":
                run = query.get("run", ["fixture"])[0]
                if not re.fullmatch(r"[a-zA-Z0-9-]{1,60}", run):
                    return self.send("Invalid run", "text/plain", 400)
                controlled = "&controlled=1" if query.get("controlled") == ["1"] else ""
                lines = ["#EXTM3U"]
                for action in ["once", "always", "stable", "busy", "missing", "reject", "unmarked", "switch"]:
                    lines += [f"#EXTINF:-1,{action}", f"{base}/cases/{action}.ts?run={run}{controlled}"]
                self.send("\n".join(lines), "audio/x-mpegurl")
            elif path == "/cases/switch.ts":
                key = "switch/" + query.get("run", ["fixture"])[0]
                with lock:
                    first = key not in interrupted
                    interrupted.add(key)
                if first:
                    self.send("Temporarily offline", "text/plain", 503)
                else:
                    self.stream("movie.mp4")
            elif path == "/cases/busy.ts":
                with lock:
                    stats["busy"] += 1
                self.send("Busy", "text/plain", 429)
            elif path == "/cases/reject.ts":
                self.send("Rejected", "text/plain", 401)
            elif path == "/cases/burst.ts":
                self.stream("test0.ts", burst=True)
            elif path in ["/cases/once.ts", "/cases/always.ts", "/cases/stable.ts"]:
                run = query.get("run", ["fixture"])[0]
                with lock:
                    drop = path == "/cases/always.ts" or (path == "/cases/once.ts" and run not in interrupted)
                    if drop:
                        interrupted.add(run)
                controlled = drop and query.get("controlled") == ["1"] and re.fullmatch(r"[a-fA-F0-9-]{36}", run)
                self.stream("movie.mp4", drop=drop, controlled=run if controlled else None)
            elif path == "/cases/unmarked.ts" or re.fullmatch(r"/join/(regular|unmarked)/[0-3]\d{3}\.ts", path):
                if path == "/cases/unmarked.ts":
                    filename, offset = "paced-unmarked.ts", 2500
                else:
                    _, _, mode, millis = path.split("/")
                    filename, offset = f"paced-{mode}.ts", int(millis[:-3])
                if not (root / filename).is_file():
                    return self.send("Run scripts/hd-fixtures.sh", "text/plain", 404)
                self.stream(filename, offset=offset)
            elif path == "/movie.mp4":
                size = (root / "movie.mp4").stat().st_size
                match = re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
                start, end = (int(match[1]), min(int(match[2] or size-1), size-1)) if match else (0, size-1)
                self.send_response(206 if match else 200)
                self.send_header("Content-Type", "video/mp4")
                self.send_header("Accept-Ranges", "bytes")
                self.send_header("Content-Length", str(end-start+1))
                if match:
                    self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
                self.end_headers()
                if self.command != "HEAD":
                    with open(root / "movie.mp4", "rb") as media:
                        media.seek(start)
                        self.wfile.write(media.read(end-start+1))
            else:
                self.send("Missing", "text/plain", 404)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def stream(self, filename, *, offset=None, drop=False, controlled=None, burst=False):
        signal = threading.Event() if controlled else None
        with lock:
            if stats["active"]:
                stats["busy"] += 1
                return self.send("Busy", "text/plain", 429)
            if signal:
                disconnects[controlled] = signal
            stats["opens"] += 1
            stats["active"] += 1
            stats["peak"] = max(stats["active"], stats["peak"])
        try:
            self.send_response(200)
            self.send_header("Content-Type", "video/mp2t")
            self.end_headers()
            if self.command != "HEAD":
                if burst:
                    # Send 18 seconds up front and resume before the player
                    # runs out. The idle HTTP interval exceeds 12 seconds.
                    for i in range(30):
                        if i == 9:
                            time.sleep(16)
                        elif i > 9:
                            time.sleep(0.5)
                        self.wfile.write((root / f"test{i}.ts").read_bytes())
                    return
                if offset is not None:
                    # Intentionally start off a packet boundary, as a streaming proxy can.
                    with (root / filename).open("rb") as media:
                        media.seek(offset * 1500)
                        start = time.monotonic()
                        count = 0
                        while chunk := media.read(188 * 64):
                            self.wfile.write(chunk)
                            count += len(chunk)
                            time.sleep(max(0, start + count / 1_500_000 - time.monotonic()))
                    return
                with subprocess.Popen(["ffmpeg", "-v", "error", "-re", "-stream_loop", "-1",
                                       "-i", str(root / filename), "-c", "copy", "-muxdelay", "0",
                                       "-f", "mpegts", "pipe:1"], stdout=subprocess.PIPE) as proc:
                    try:
                        started_at = time.monotonic()
                        while data := proc.stdout.read1(1316):
                            self.wfile.write(data)
                            if drop and (signal.is_set() if signal else time.monotonic() - started_at >= 5):
                                with lock:
                                    stats["interruptions"] += 1
                                return
                    finally:
                        proc.terminate()
        except (BrokenPipeError, ConnectionResetError):
            with lock:
                stats["cancellations"] += 1
        finally:
            with lock:
                if signal:
                    disconnects.pop(controlled, None)
                stats["active"] -= 1


if __name__ == "__main__":
    print(f"Test playlist at {base}/channels.m3u", flush=True)
    ThreadingHTTPServer(("127.0.0.1", port), Provider).serve_forever()
