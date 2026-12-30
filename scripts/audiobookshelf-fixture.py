#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Loopback-only Audiobookshelf subset. Silent by default. Use --media for audible playback checks."""
import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import io
import json
import math
from pathlib import Path
import re
import struct
import subprocess
from threading import Event
import time
from urllib.parse import parse_qs, urlsplit
import uuid
import wave
import zlib


def recording(seconds, tone=False):
    data = io.BytesIO()
    with wave.open(data, "wb") as file:
        file.setparams((1, 2, 8000, 0, "NONE", "NONE"))
        # A continuous, quiet waveform with an integer number of cycles per cut.
        second = b"".join(struct.pack("<h", round(900 * math.sin(2 * math.pi * 440 * i / 8000)))
                          for i in range(8000)) if tone else bytes(16000)
        file.writeframes(second * seconds)
    return data.getvalue()


def audiobook():
    # Local test data only. FFmpeg never ships with the app.
    chapters = ";FFMETADATA1\n" + "".join(
        f"[CHAPTER]\nTIMEBASE=1/1000\nSTART={start * 1000}\nEND={end * 1000}\ntitle={title}\n"
        for start, end, title in [(0, 90, "Am Kai"), (90, 150, "Nebelbank"), (150, 240, "Land in Sicht")])
    import tempfile
    with tempfile.TemporaryDirectory() as folder:
        output = Path(folder) / "recording.m4b"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "sine=f=330:r=24000:d=240",
                        "-f", "ffmetadata", "-i", "pipe:0", "-map_chapters", "1", "-af", "volume=0.15",
                        "-c:a", "aac", "-b:a", "40k", "-f", "mp4", str(output)],
                       input=chapters.encode(), check=True)
        return output.read_bytes()


BOOKS = [
    ("ferry", "Die letzte Fähre", "Mira Falk", "Jona Lind"),
    ("glass", "Tage aus Glas", "Lea Simon", None),
    ("salt", "Salz im Wind", "Noah Lenz", None),
    ("train", "Nachtzug", None, None),
    ("sea", "Auf hoher See", None, None),
]
released = Event()
released.set()
failed = Event()
reading = Event()
fail_next = Event()
sessions = {}
positions = {}
expired = False
replaced = False
misplaced_progress = False
original_progress = None


def chapters(book):
    if book != "ferry":
        return []
    if replaced:
        return [dict(start=0, end=120, title="Das Ufer")]
    return [dict(start=0, end=90, title="Am Kai"), dict(start=90, end=150, title="Nebelbank"),
            dict(start=150, end=240, title="Morgenrot")]


def series_artwork(item):
    """Make it visible when several episode rows use the same series cover."""
    if item == "ferry_5" or item.startswith("sea_"):
        return None
    return {"ferry_1": "train", "ferry_2": "glass", "ferry_3": "salt",
            "ferry_212": "glass"}.get(item, item.split("_")[0])


def sample_cover(key):
    """A distinct solid PNG per fixture jacket, also usable without --covers."""
    def chunk(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
    pixel = struct.pack(">I", zlib.crc32(key.encode()))[:3]
    header = struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
            + chunk(b"IDAT", zlib.compress(b"\0" + pixel)) + chunk(b"IEND", b""))


def series_page(query):
    """Keep the original recordings across the page boundary, including the missing 211."""
    groups = [("ferry", "Hafenfunk", 218), ("train", "Hafenfunk – Specials", 4),
              ("glass", "Archiv am Meer", 7), ("salt", "Küstenpfade", 5), ("sea", "Leuchttürme", 3)]
    items = []
    for key, name, last in groups:
        members = []
        for number in range(1, last + 1):
            if number == 211:
                continue
            title = {1: "Das Signal", 2: "Nordlicht", 3: "Die Insel", 210: "Wurzeln",
                     212: "Neuland"}.get(number, "Nachtschicht")
            metadata = dict(title=f"{name} – Folge {number} – {title}", authorName="Mira Falk",
                            seriesName=f"{name} #{number}")
            item = f"{key}_{number}"
            members.append(dict(id=item, media=dict(metadata=metadata, coverPath=series_artwork(item),
                                                    numAudioFiles=2, duration=240)))
        if query.get("collapseseries") == ["1"]:
            group = dict(id=key, name=name, numBooks=len(members), libraryItemIds=[b["id"] for b in members])
            items.append(dict(members[0], collapsedSeries=group))
        else:
            items.extend(members)
    for key, title, author, narrator in BOOKS[1:3]:
        items.append(dict(id=key, media=dict(metadata=dict(title=title, authorName=author),
                                             coverPath=key, numAudioFiles=2, duration=240)))
    items.sort(key=lambda item: item["media"]["metadata"]["title"])
    size = int(query["limit"][0])
    start = int(query["page"][0]) * size
    return dict(results=items[start:start + size], total=len(items))


def progress(book, at):
    positions[book] = dict(libraryItemId=book, currentTime=at, isFinished=at >= 240,
                           lastUpdate=int(time.time() * 1000))


class Handler(BaseHTTPRequestHandler):
    def send(self, value, code=200, kind="application/json"):
        data = value if isinstance(value, bytes) else json.dumps(value).encode()
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        if kind.startswith("audio/"):
            self.send_header("Accept-Ranges", "bytes")
            if code == 206:
                self.send_header("Content-Range", self.span)
        self.end_headers()
        if self.command == "HEAD":
            return
        if args.slow_downloads and self.path.endswith("/download") and kind.startswith("audio/"):
            # About 40 seconds per track, long enough for an ordinary app suspension.
            try:
                for start in range(0, len(data), 24000):
                    self.wfile.write(data[start:start + 24000])
                    time.sleep(0.5)
            except (BrokenPipeError, ConnectionResetError):
                return
            print("Finished", self.path, flush=True)
        else:
            self.wfile.write(data)

    def serve(self):
        global expired, replaced, original_progress, misplaced_progress
        path = urlsplit(self.path).path
        data = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        if args.handoff and self.command == "POST" and path in (
                "/fixture/hold", "/fixture/reading", "/fixture/release", "/fixture/fail-next",
                "/fixture/failed", "/fixture/offline", "/fixture/online"):
            if path == "/fixture/hold":
                reading.clear()
                released.clear()
            elif path == "/fixture/reading":
                return self.send({}, 200 if reading.wait(5) else 408)
            elif path == "/fixture/release":
                released.set()
            elif path == "/fixture/fail-next":
                fail_next.set()
            elif path == "/fixture/failed":
                return self.send({}, 200 if failed.wait(5) else 408)
            elif path == "/fixture/offline":
                failed.clear()
                args.fail_sync = True
            elif path == "/fixture/online":
                args.fail_sync = False
            return self.send({})
        if args.replace_edition and self.command == "POST" and path in ("/fixture/short", "/fixture/original"):
            if misplaced_progress:
                return self.send({}, 409)
            if path == "/fixture/short" and not replaced:
                original_progress = positions["ferry"]
                progress("ferry", 0)
                replaced = True
            elif path == "/fixture/original" and replaced:
                positions["ferry"] = original_progress
                replaced = False
            return self.send({})
        if path == "/login":
            if data != {"username": "Alex", "password": "listen"} or self.headers.get("x-return-tokens") != "true":
                return self.send({}, 401)
            return self.send(dict(user=dict(id="reader", username="Alex", accessToken="initial", refreshToken="refresh")))
        if path == "/auth/refresh" and self.headers.get("x-refresh-token") == "refresh":
            return self.send(dict(user=dict(id="reader", username="Alex", accessToken="renewed", refreshToken="second")))
        token = self.headers.get("Authorization")
        if token != "Bearer renewed" and (token != "Bearer initial" or expired):
            return self.send({}, 401)
        if path == "/logout":
            return self.send({})
        if path == "/api/libraries":
            return self.send(dict(libraries=[dict(id="books", mediaType="book"), dict(id="pod", mediaType="podcast")]))
        if path == "/api/libraries/books/items":
            if args.series:
                return self.send(series_page(parse_qs(urlsplit(self.path).query)))
            items = [dict(id="text", media=dict(metadata=dict(title="Ebook"), numAudioFiles=0))]
            if not args.empty:
                for key, title, author, narrator in BOOKS:
                    if replaced and key == "ferry":
                        items.append(dict(id=key, mediaType="book", media=dict(
                            metadata=dict(title="Kurze Überfahrt", authorName=author), duration=120, numAudioFiles=1)))
                        continue
                    metadata = dict(title=title, authorName=author, narratorName=narrator)
                    cover = key if args.covers and (args.covers / f"{key}.png").exists() else None
                    items.append(dict(id=key, mediaType="book", media=dict(
                        metadata=metadata, coverPath=cover, duration=240, numAudioFiles=1 if key in singles else 2)))
            return self.send(dict(results=items, total=len(items)))
        if path == "/api/me/progress":
            return self.send(dict(mediaProgress=list(positions.values())))
        if path.startswith("/api/me/progress/"):
            key = path.split("/")[-1]
            if self.command == "PATCH":
                if replaced and key == "ferry":
                    misplaced_progress = True
                    return self.send({}, 409)
                if args.fail_sync or fail_next.is_set():
                    failed.set()
                    fail_next.clear()
                    return self.send({}, 503)
                # Explicitly clearing completion resets the server time on replay.
                reset = positions.get(key, {}).get("isFinished") and data.get("isFinished") is False
                progress(key, 0 if reset else data["currentTime"])
                return self.send({})
            entry = positions.get(key)
            return self.send(entry or {}, 200 if entry else 404)
        if match := re.fullmatch(r"/api/items/(\w+)", path):
            key = match[1]
            if args.handoff and not released.is_set():
                reading.set()
                released.wait(5)
            files = [dict(ino=str(i), index=i + 1, duration=120, metadata=dict(
                size=len(TRACK), ext=".wav", mtimeMs=100)) for i in range(2)]
            if replaced and key == "ferry":
                files = [dict(ino="short", index=1, duration=120, metadata=dict(
                    size=len(TRACK), ext=".wav", mtimeMs=200))]
            if key in singles:
                files = [dict(ino="0", index=1, duration=240, metadata=dict(
                    size=len(singles[key]), ext=".m4b", mtimeMs=100))]
            return self.send(dict(id=key, media=dict(chapters=chapters(key), audioFiles=files)))
        if match := re.fullmatch(r"/api/items/(\w+)/cover", path):
            key = series_artwork(match[1]) if args.series else match[1]
            if args.covers and key in {row[0] for row in BOOKS} and (args.covers / f"{key}.png").is_file():
                return self.send((args.covers / f"{key}.png").read_bytes(), kind="image/png")
            if args.series and key in {row[0] for row in BOOKS}:
                return self.send(sample_cover(key), kind="image/png")
        if match := re.fullmatch(r"/api/items/(\w+)/play", path):
            if not data.get("forceDirectPlay") or not data.get("deviceInfo", {}).get("deviceId"):
                return self.send({}, 400)
            book = match[1]
            session = str(uuid.uuid4())
            sessions[session] = book
            tracks = [dict(startOffset=i * 120, duration=120, contentUrl=f"/api/items/{book}/file/{i}",
                           metadata=dict(filename=f"{i}.wav", size=len(TRACK), ext=".wav")) for i in range(2)]
            if replaced and book == "ferry":
                tracks = tracks[:1]
            if book in singles:
                # Opaque URL, no server chapters. Read the actual QuickTime chapter track.
                tracks = [dict(startOffset=0, duration=240, contentUrl=f"/api/items/{book}/file/0",
                               mimeType="audio/x-m4b", metadata=dict(size=len(singles[book])))]
            expired = args.rotate
            return self.send(dict(id=session, playMethod=0, audioTracks=tracks, chapters=chapters(book)))
        if match := re.fullmatch(r"/api/items/(\w+)/file/[01](/download)?", path):
            if match[2] and args.deny_downloads:
                return self.send({}, 403)
            payload = singles.get(match[1], TRACK)
            kind = "audio/mp4" if match[1] in singles else "audio/wav"
            span = re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
            if not span:
                return self.send(payload, kind=kind)
            start = int(span[1])
            end = min(len(payload) - 1, int(span[2] or len(payload) - 1))
            if start > end:
                return self.send({}, 416)
            self.span = f"bytes {start}-{end}/{len(payload)}"
            return self.send(payload[start:end + 1], 206, kind)
        if match := re.fullmatch(r"/api/session/([\w-]+)/(sync|close)", path):
            book = sessions.get(match[1])
            if not book:
                return self.send({}, 404)
            if args.fail_sync:
                return self.send({}, 503)
            if "currentTime" in data:
                progress(book, data["currentTime"])
                print(book, match[2], round(data["currentTime"], 2), round(data["timeListened"], 2), flush=True)
            if match[2] == "close":
                sessions.pop(match[1], None)
            return self.send({})
        self.send({}, 404)

    do_GET = do_POST = do_HEAD = do_PATCH = serve


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--covers", type=Path)
    parser.add_argument("--rotate", action="store_true")
    parser.add_argument("--series", action="store_true", help="Five series and two standalone recordings")
    parser.add_argument("--media", action="store_true", help="Generate quiet test tones and an M4B with ffmpeg")
    parser.add_argument("--empty", action="store_true")
    parser.add_argument("--slow-downloads", action="store_true")
    parser.add_argument("--deny-downloads", action="store_true")
    parser.add_argument("--handoff", action="store_true", help="Control delayed reads and failures for check-listening")
    parser.add_argument("--fail-sync", action="store_true")
    parser.add_argument("--replace-edition", action="store_true", help="Allow the UI test to swap the ferry recording")
    parser.add_argument("--at", type=float, default=97)
    args = parser.parse_args()
    TRACK = recording(120, args.media)
    singles = {"glass": audiobook()} if args.media else {}
    if args.series:
        progress("ferry_1", 240)
    progress("ferry_210" if args.series else "ferry", args.at)
    ThreadingHTTPServer(("127.0.0.1", 18796), Handler).serve_forever()
