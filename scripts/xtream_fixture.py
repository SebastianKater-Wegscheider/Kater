"""Disposable Xtream Codes provider for Swift and Simulator checks."""
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import threading
import time
from urllib.parse import parse_qs, urlsplit


class Provider(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def send(self, body, status=200, *, guide=False, slow=False):
        data = (body if guide else json.dumps(body)).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/xml" if guide else "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if slow:
            # One response with no idle gap long enough to trigger a stall.
            for _ in range(13):
                self.wfile.write(data[:8])
                data = data[8:]
                time.sleep(5)
        self.wfile.write(data)

    def do_GET(self):
        try:
            self.reply()
        except (BrokenPipeError, ConnectionResetError):
            pass

    def reply(self):
        url = urlsplit(self.path)
        query = parse_qs(url.query)
        user = query.get("username", [""])[0]
        action = query.get("action", [""])[0]
        if url.path == "/waiting":
            return self.send(self.server.waiting.wait(timeout=5))
        if url.path == "/player_api.php":
            if user == "recovery" and query.get("password") != ["demo"]:
                return self.send({}, 403)
            if not action:
                return self.send({"user_info": {"auth": 1, "status": "Active"}})
            if action == "get_live_categories":
                return self.send([{"category_id": "1", "category_name": "Travel"}])
            if action == "get_live_streams":
                if user == "empty":
                    return self.send([])
                if user in ("retry", "recovery") and not self.server.failed:
                    self.server.failed = True
                    return self.send({}, 503)
                channel = dict(name="Alpine", stream_id=1, epg_channel_id="one", category_id="1")
                return self.send([channel, channel, {}, dict(channel, stream_id=2, name="Field One",
                                                             epg_channel_id="two")])
        if url.path == "/xmltv.php":
            if user == "missing":
                return self.send({}, 503)
            if user == "cancel" or (user == "recovery" and not self.server.waiting.is_set()):
                self.server.waiting.set()
                self.server.finished.wait(timeout=30)
            now = datetime.now(timezone.utc)
            start = (now - timedelta(hours=1)).strftime("%Y%m%d%H%M%S +0000")
            stop = (now + timedelta(hours=1)).strftime("%Y%m%d%H%M%S +0000")
            xml = (f'<tv><programme channel="one" start="{start}" stop="{stop}">'
                   '<title>Mountain walks</title></programme></tv>')
            return self.send(xml, guide=True, slow=user == "slow")
        self.send({}, 404)


@contextmanager
def xtream_fixture():
    with ThreadingHTTPServer(("127.0.0.1", 0), Provider) as server:
        server.waiting = threading.Event()
        server.finished = threading.Event()
        server.failed = False
        worker = threading.Thread(target=server.serve_forever)
        worker.start()
        try:
            yield server.server_port
        finally:
            server.finished.set()
            server.shutdown()
            worker.join()
