#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Four fictional services on one loopback port for manual and simulator tests.

Run python3 scripts/request_fixture.py and use http://127.0.0.1:19801 with
/jellyfin or /books (demo / demo), /seerr (demo@example.invalid / demo)
or /rmab (rmab_demo). Pair Seerr with Jellyfin and ReadMeABook with Books.
Search for Night Pier, Cloud Deck or The Glass Ferry II. Only season 2 is
missing. Season 1 is complete and 3 is partial. Refresh after --status-delay
seconds, then again after --index-delay more seconds. The media are local
silent samples. Requires ffmpeg with libx264. Restart to reset the accounts.
"""

import argparse
import io
import json
import re
import subprocess
import tempfile
import threading
import time
import uuid
import wave
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qsl, urlsplit

TV = dict(mediaType="tv", id=321, name="Night Pier", firstAirDate="2024-06-01",
          seasons=[dict(seasonNumber=n, episodeCount=2) for n in (1, 2, 3)])
MOVIE = dict(mediaType="movie", id=654, title="Cloud Deck", releaseDate="2025-01-19")
BOOK = dict(asin="B000FERRY2", title="The Glass Ferry II", author="Avery Lake", narrator="Mara Vale")
USER = dict(id=7, displayName="Alex", permissions=32)
READER = dict(id="reader-7", username="Alex")
VIDEO_TICKS = 60 * 10_000_000
BOOK_SECONDS = 240


def samples():
    audio = io.BytesIO()
    with wave.open(audio, "wb") as track:
        track.setparams((1, 2, 16000, 0, "NONE", ""))
        track.writeframes(bytes(BOOK_SECONDS * 16000 * 2))
    with tempfile.TemporaryDirectory() as folder:
        movie = Path(folder) / "sample.mp4"
        subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i", "testsrc=s=640x360:r=10",
                        "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo", "-t", "60", "-c:v", "libx264",
                        "-threads", "2", "-pix_fmt", "yuv420p", "-c:a", "aac", "-movflags", "+faststart",
                        str(movie)], check=True)
        return audio.getvalue(), movie.read_bytes()


class Library:
    """The request service and the playback library advance on different clocks."""

    def __init__(self, status_delay=6, index_delay=8, alternate=False, clock=time.monotonic):
        self.status_delay, self.index_delay = status_delay, index_delay
        self.alternate, self.clock = alternate, clock
        self.orders = {}
        self.sessions, self.positions, self.video_positions = {}, {}, {}
        self.save("ferry1", 42)

    def save(self, book, position):
        self.positions[book] = dict(libraryItemId=book, currentTime=position, isFinished=position >= BOOK_SECONDS,
                                    lastUpdate=int(time.time() * 1000))

    def ready(self, kind, indexed=False):
        delay = self.status_delay + (self.index_delay if indexed else 0)
        return kind in self.orders and self.clock() >= self.orders[kind] + delay

    def video_request(self, kind):
        movie = kind == "movie"
        return dict(id=101 if movie else 102, requestedBy=dict(id=USER["id"]),
                    media=dict(mediaType=kind, tmdbId=MOVIE["id"] if movie else TV["id"]),
                    status=5 if self.ready(kind) else 1, seasons=[] if movie else [dict(seasonNumber=2)])

    def video(self, item):
        kind = item["mediaType"]
        requests = [self.video_request(kind)] if kind in self.orders else []
        status = 5 if self.ready(kind) else 2 if requests else 1
        if kind == "movie":
            return dict(item, mediaInfo=dict(status=status, requests=requests))
        seasons = [dict(seasonNumber=i, status=s) for i, s in [(1, 5), (2, status), (3, 4)]]
        return dict(item, mediaInfo=dict(status=4, seasons=seasons, requests=requests))

    def videos(self):
        items = [dict(Id="pier", Type="Series", Name=TV["name"], ProductionYear=2024,
                      ProviderIds=dict(Tmdb=str(TV["id"])))]
        for season, titles in enumerate([["The Crossing", "Weather Report"], ["Beacon", "Low Tide"],
                                         ["Summer Fog"]], start=1):
            if season == 2 and not self.ready("tv", indexed=True):
                continue
            for number, name in enumerate(titles, start=1):
                items.append(dict(Type="Episode", Id=f"pier{season}{number}", SeriesId="pier", SeriesName=TV["name"],
                                  Name=name, ParentIndexNumber=season, IndexNumber=number))
        if self.ready("movie", indexed=True):
            items.append(dict(Type="Movie", Id="cloud", Name=MOVIE["title"], ProductionYear=2025,
                              ProviderIds=dict(Tmdb=str(MOVIE["id"]))))
        for item in items[1:]:
            item.update(RunTimeTicks=VIDEO_TICKS, UserData=dict(
                Played=False, PlayCount=int(item["Id"] in self.video_positions),
                PlaybackPositionTicks=self.video_positions.get(item["Id"], 0)))
        return items

    def edition(self):
        available = self.ready("book")
        code = "B000FERRY3" if self.alternate else BOOK["asin"]
        return dict(BOOK, audibleAsin=BOOK["asin"], libraryAsin=code if available else None,
                    language="de", abridged=False, formatType="unabridged", durationMinutes=BOOK_SECONDS // 60,
                    releaseDate="2025-06-01", isAvailable=available, isRequested="book" in self.orders)

    def book_request(self):
        return dict(id="order7", userId=READER["id"], type="audiobook", audiobook=self.edition(),
                    status="available" if self.ready("book") else "awaiting_approval")

    def books(self):
        items = []
        for n in (1, 2):
            if n == 2 and not self.ready("book", indexed=True):
                continue
            other = n == 2 and self.alternate
            info = dict(title="The Glass Ferry" if n == 1 else BOOK["title"], authorName=BOOK["author"],
                        narratorName="Lena Voss" if other else BOOK["narrator"], language="de", abridged=False,
                        asin="B000FERRY1" if n == 1 else self.edition()["libraryAsin"],
                        series=[dict(id="ferry", name="The Glass Ferry", sequence=str(n))])
            items.append(dict(id=f"ferry{n}", mediaType="book",
                              media=dict(metadata=info, numAudioFiles=1, duration=BOOK_SECONDS)))
        return items


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass  # Never log credentials, request bodies, addresses or query strings.

    def send(self, value, status=200, cookie=None):
        data = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        if cookie:
            self.send_header("Set-Cookie", cookie + "; Path=/seerr/api/v1")
        self.finish_response(data)

    def finish_response(self, data):
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def stream(self, data, mime):
        requested = self.headers.get("Range")
        if requested:
            match = re.fullmatch(r"bytes=(\d+)-(\d*)", requested)
            if not match or int(match[1]) >= len(data) or (match[2] and int(match[2]) < int(match[1])):
                return self.send({}, 416)
            first, last = int(match[1]), min(int(match[2] or len(data)), len(data) - 1)
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {first}-{last}/{len(data)}")
            data = data[first:last + 1]
        else:
            self.send_response(200)
        self.send_header("Content-Type", mime)
        self.send_header("Accept-Ranges", "bytes")
        self.finish_response(data)

    def order(self, kind, result):
        if kind in self.lib.orders:
            return self.send({}, 409)
        self.lib.orders[kind] = self.lib.clock()
        self.send(result(), 201)

    def seerr(self, path, query, body):
        cookies = SimpleCookie(self.headers.get("Cookie", ""))
        if self.headers.get("Authorization"):
            return self.send({}, 403)
        if path == "/status":
            return self.send(dict(version="fixture"), cookie="XSRF-TOKEN=demo-xsrf")
        if self.command == "POST":
            if ("XSRF-TOKEN" not in cookies or cookies["XSRF-TOKEN"].value != "demo-xsrf"
                    or self.headers.get("X-XSRF-TOKEN") != "demo-xsrf"):
                return self.send({}, 403)
            if path == "/auth/local" and body == dict(email="demo@example.invalid", password="demo"):
                return self.send(USER, cookie="connect.sid=demo-session")
        if "connect.sid" not in cookies or cookies["connect.sid"].value != "demo-session":
            return self.send({}, 401)
        if path == "/auth/me":
            return self.send(USER, cookie="XSRF-TOKEN=demo-xsrf")
        if path == "/search":
            term = query.get("query", "").strip().casefold()
            results = [self.lib.video(item) for item in (MOVIE, TV)
                       if term and term in item.get("title", item.get("name")).casefold() and query.get("page", "1") == "1"]
            return self.send(dict(results=results))
        for item in (TV, MOVIE):
            kind = item["mediaType"]
            if path == f"/{kind}/{item['id']}":
                return self.send(self.lib.video(item))
            expected = dict(mediaType=kind, mediaId=item["id"])
            if kind == "tv":
                expected["seasons"] = [2]
            if path == "/request" and self.command == "POST" and body == expected:
                return self.order(kind, lambda: self.lib.video_request(kind))
        if path == "/user/7/quota":
            return self.send({kind: dict(restricted=False, remaining=5) for kind in ("movie", "tv")})
        if path == "/user/7/requests":
            rows = [self.lib.video_request(k) for k in self.lib.orders if k in ("tv", "movie")]
            start, count = int(query.get("skip", 0)), int(query.get("take", 50))
            return self.send(dict(results=rows[start:start + count], pageInfo=dict(results=len(rows))))
        self.send({}, 400 if path == "/request" else 404)

    def rmab(self, path, query, body):
        if self.headers.get("Authorization") != "Bearer rmab_demo" or self.headers.get("Cookie"):
            return self.send({}, 401)
        if path == "/auth/me":
            return self.send(dict(user=READER))
        if path == "/audiobooks/search":
            term = query.get("q", "").strip().casefold()
            found = term and term in " ".join(BOOK.values()).casefold() and query.get("page", "1") == "1"
            return self.send(dict(results=[self.lib.edition()] if found else []))
        if path == "/requests" and self.command == "POST":
            if body != dict(audiobook=BOOK):
                return self.send({}, 400)
            return self.order("book", lambda: dict(request=self.lib.book_request()))
        if path == "/requests" and query.get("myOnly") == "true" and query.get("type") == "audiobook":
            return self.send(dict(requests=[self.lib.book_request()] if "book" in self.lib.orders else [], nextCursor=None))
        if path == "/requests/order7" and "book" in self.lib.orders:
            return self.send(dict(request=self.lib.book_request()))
        self.send({}, 404)

    def jellyfin(self, path, query, body):
        if self.headers.get("Cookie"):
            return self.send({}, 403)
        if self.command == "POST" and path == "/Users/AuthenticateByName" and body == dict(Username="demo", Pw="demo"):
            return self.send(dict(User=dict(Id="viewer", Name="demo"), AccessToken="viewer-token"))
        if 'Token="viewer-token"' not in self.headers.get("Authorization", "") and query.get("api_key") != "viewer-token":
            return self.send({}, 401)
        if path in ("/UserViews", "/Shows/NextUp"):
            return self.send(dict(Items=[], TotalRecordCount=0))
        videos = self.lib.videos()
        if path == "/Items":
            kinds = query.get("includeItemTypes", "Movie,Episode,Series").split(",")
            start, limit = int(query.get("startIndex", 0)), int(query.get("limit", 400))
            rows = [item for item in videos if item["Type"] in kinds]
            return self.send(dict(Items=rows[start:start + limit], TotalRecordCount=len(rows)))
        if path == "/UserItems/Resume":
            rows = [item for item in videos if self.lib.video_positions.get(item["Id"], 0) > 0]
            return self.send(dict(Items=rows, TotalRecordCount=len(rows)))
        if path == "/Sessions/Logout":
            return self.send({})
        for item in videos:
            key = item["Id"]
            if path in (f"/Items/{key}/LocalTrailers", f"/Items/{key}/SpecialFeatures"):
                return self.send([])
            if item["Type"] == "Series":
                continue
            if path == f"/UserItems/{key}/UserData":
                return self.send(item["UserData"])
            if path == f"/Items/{key}/PlaybackInfo":
                tracks = [dict(Index=0, Type="Video", Codec="h264", Width=640, Height=360, PixelFormat="yuv420p"),
                          dict(Index=1, Type="Audio", Codec="aac", Channels=2, IsDefault=True)]
                source = dict(Id=key, Container="mp4", RunTimeTicks=VIDEO_TICKS, SupportsDirectPlay=True,
                              MediaStreams=tracks, DefaultAudioStreamIndex=1)
                return self.send(dict(MediaSources=[source], PlaySessionId=uuid.uuid4().hex))
            if path == f"/Videos/{key}/stream.mp4":
                return self.server.video, "video/mp4"
            if self.command == "POST" and path.startswith("/Sessions/Playing") and body.get("ItemId") == key:
                self.lib.video_positions[key] = int(body["PositionTicks"])
                return self.send({})
        self.send({}, 404)

    def audiobookshelf(self, path, query, body):
        if self.headers.get("Cookie"):
            return self.send({}, 403)
        if self.command == "POST" and path == "/login" and body == dict(username="demo", password="demo"):
            return self.send(dict(user=dict(id="listener", username="demo", accessToken="book-token")))
        if self.headers.get("Authorization") != "Bearer book-token":
            return self.send({}, 401)
        if path == "/logout":
            return self.send({})
        if path == "/api/libraries":
            return self.send(dict(libraries=[dict(id="books", name="Fiction", mediaType="book")]))
        books = self.lib.books()
        if path == "/api/libraries/books/items":
            return self.send(dict(results=books, total=len(books)))
        if path == "/api/me/progress":
            return self.send(dict(mediaProgress=list(self.lib.positions.values())))
        if self.command == "POST" and (match := re.fullmatch(r"/api/session/(\w+)/(sync|close)", path)):
            key = self.lib.sessions.get(match[1])
            if not key:
                return self.send({}, 404)
            if "currentTime" in body:
                self.lib.save(key, float(body["currentTime"]))
            if match[2] == "close":
                del self.lib.sessions[match[1]]
            return self.send({})
        for item in books:
            key = item["id"]
            if path == f"/api/me/progress/{key}":
                if self.command == "PATCH":
                    self.lib.save(key, float(body["currentTime"]))
                return self.send(self.lib.positions.get(key, {}), 200 if key in self.lib.positions else 404)
            base = f"/api/items/{key}"
            chapters = [dict(start=n * 120, end=(n + 1) * 120, title=name)
                        for n, name in enumerate(("Am Kai", "Morgenrot"))]
            file = dict(filename=key + ".wav", size=len(self.server.audio), ext=".wav", mtimeMs=100)
            if path == base:
                item["media"].update(chapters=chapters, audioFiles=[
                    dict(ino="0", index=1, duration=BOOK_SECONDS, metadata=file)])
                return self.send(item)
            if self.command == "POST" and path == base + "/play" and body.get("forceDirectPlay"):
                session = uuid.uuid4().hex
                self.lib.sessions[session] = key
                track = dict(startOffset=0, duration=BOOK_SECONDS, contentUrl=base + "/file/0",
                             mimeType="audio/wav", metadata=file)
                return self.send(dict(id=session, playMethod=0, audioTracks=[track], chapters=chapters))
            if path in (base + "/file/0", base + "/file/0/download"):
                return self.server.audio, "audio/wav"
        self.send({}, 404)

    def handle_fixture(self):
        try:
            url = urlsplit(self.path)
            length = int(self.headers.get("Content-Length", 0))
            if not 0 <= length <= 128 * 1024:
                return self.send({}, 413)
            body = json.loads(self.rfile.read(length)) if length else {}
            if not isinstance(body, dict):
                return self.send({}, 400)
            if url.path == "/fixture/ready":
                return self.send(dict(fixture="Kater fictional requests"))
            self.lib = self.server.library
            for root, route in (("/jellyfin", self.jellyfin), ("/books", self.audiobookshelf),
                                ("/seerr/api/v1", self.seerr), ("/rmab/api", self.rmab)):
                if url.path.startswith(root + "/"):
                    with self.server.lock:
                        media = route(url.path[len(root):], dict(parse_qsl(url.query)), body)
                    # Seeking must not block other clients or progress updates.
                    if media:
                        self.stream(*media)
                    return
            self.send({}, 404)
        except (BrokenPipeError, ConnectionResetError):
            pass
        except (ValueError, KeyError, TypeError):
            self.send({}, 400)

    do_GET = do_POST = do_PATCH = do_HEAD = handle_fixture


def server(port, library, media):
    httpd = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    httpd.lock = threading.Lock()
    httpd.library = library
    httpd.audio, httpd.video = media
    return httpd


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--port", type=int, default=19801)
    parser.add_argument("--status-delay", type=float, default=6, help="Seconds from submission to service completion")
    parser.add_argument("--index-delay", type=float, default=8, help="Further seconds until the library has the item")
    parser.add_argument("--alternate", action="store_true", help="Deliver a different recording by Lena Voss")
    args = parser.parse_args()
    if not (args.status_delay >= 0 and args.index_delay >= 0):
        parser.error("Use nonnegative delays")
    state = Library(args.status_delay, args.index_delay, args.alternate)
    with server(args.port, state, samples()) as local:
        print(f"Fictional request services ready on http://127.0.0.1:{local.server_port}", flush=True)
        try:
            local.serve_forever()
        except KeyboardInterrupt:
            pass
