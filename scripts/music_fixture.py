#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Local Kater integration fixture. No upstream network or request logging.
Both roots: http://127.0.0.1:18789, username/password demo/demo or key demo.
Use /edits plus a unique suffix for isolated favourite and playlist tests.
Optional prefixes: /empty, /legacy, /offline, /denied, /slow, /proxy/music.
Use --personal for a simulated device grant and a library that starts empty.
Approval is simulated after the first poll. Request history and indexing lag the POST.
The DroppedNeedle client appends /subsonic to any selected root.
"""
import argparse
import array
import hashlib
import io
import json
import math
import re
import secrets
import struct
import sys
import time
import wave
import zlib
from functools import lru_cache
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

RATE = 22050
DURATION = 36
NAMES = ["Mara Vale", "Elin West", "南の灯り", "Anouk Müller"]
RELEASES = [
    ("Harbour Lights", 0, ["Red Ferry", "Soundings", "Outer Bay"]),
    ("Harbour Lights (Live in Oslo)", 0, ["Red Ferry (Live)", "Soundings (Live)", "Outer Bay (Live)"]),
    ("Night Windows", 1, ["Clear Sky", "The Last Train", "Dawn"]),
    ("Saltwater", 1, ["Temporary Harbour", "High Tide"]),
    ("遠い波", 2, ["夕日", "Flut & Ebbe"]),
    ("Ein langer Abend an der Nordseeküste – Sonderausgabe", 3, ["Morgenrot", "Überfahrt"]),
]
MIXES = [
    ("After Hours", ["t1-1", "t3-1", "t1-1", "t1-3"]),
    ("Studio & Live", ["t1-1", "t2-1", "t1-2", "t2-2"]),
    ("An incomplete playlist", ["t3-3", "t5-1"]),
    ("Empty collection", []),
]

@lru_cache(maxsize=3)
def signal(index):
    # A quiet, gated calibration tone repeated every second, with no melody.
    pulse = array.array("h", (int(460 * min(1, k / 480, max(0, (RATE * .45 - k) / 480)) *
                            math.sin(2 * math.pi * (220 + index * 110) * k / RATE)) for k in range(RATE)))
    if sys.byteorder != "little":
        pulse.byteswap()
    result = io.BytesIO()
    with wave.open(result, "wb") as target:
        target.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        target.writeframes(pulse.tobytes() * DURATION)
    return result.getvalue()

@lru_cache(maxsize=3)
def mp3(index):
    # A complete MPEG-1 Layer III frame at 256 kbps and 48 kHz carries
    # 1,152 samples. Empty granules and a zero reservoir encode silence.
    frame = b"\xff\xfb\xd4\x00" + bytes(764)
    return frame * round(DURATION * 48000 / 1152)

@lru_cache(maxsize=15)
def colour_tile(code):
    # Procedural PNG fixture: original palette and simple shapes from the local #188 study.
    palettes = [
        ("532454", "FF9269", "321E47", "FFDA89"),
        ("171326", "487EE4", "172040", "93F8FC"),
        ("16254B", "FF9969", "111831", "FFC481"),
        ("0A3344", "4B9489", "185566", "FFE9B0"),
        ("612558", "EDC8D1", "4D264D", "FFF8DF"),
        ("7D3817", "F2B447", "412115", "FDF2DF"),
    ]
    n = 288
    top, bottom, base, accent = [bytes.fromhex(c) for c in palettes[code % len(palettes)]]
    def blend(a, b, t):
        return bytes(round(x + (y - x) * t) for x, y in zip(a, b))
    rows = bytearray()
    for j in range(n):
        rows.append(0)
        y = j / n
        sky = blend(top, bottom, min(1, y / .7))
        water = blend(bottom, base, max(0, (y - .72) / .28))
        for i in range(n):
            x = i / n
            pixel = sky
            if code % 6 == 2:
                column = int(x * 5)
                height = [.39, .18, .45, .28, .51][column]
                if y > height and .04 < x * 5 % 1 < .96:
                    pixel = accent if .23 < x * 5 % 1 < .77 and .43 < (y-height) * 9 % 1 < .62 else base
            elif code % 6 == 1:
                if any(abs(x - (.15 + k * .19 + (.78 - y) * .55)) < .018 + (1 - y) * .08 for k in range(3)):
                    pixel = blend(pixel, accent, .55)
                if y > .74 + .06 * math.sin(x * 3):
                    pixel = base
            else:
                if (x-.54)**2 + (y-.395)**2 < .19**2:
                    pixel = accent
                if y > .65 - abs(x-.48)*.35 + .03*math.sin(11*x):
                    pixel = blend(bottom, base, .68)
                if y > .71 - abs(x-.5)*.4 + .05*math.sin(9*x):
                    pixel = base
                if y > .72:
                    pixel = accent if .22 < (y-.72)*25 % 1 < .48 and abs(x-.54)<(.94-y)*.5 else water
            rows.extend(pixel)
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag+data))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", n,n,8,2,0,0,0))
            + chunk(b"IDAT", zlib.compress(bytes(rows))) + chunk(b"IEND", b""))

def identity_for(kind, n):
    return f"00000000-0000-4000-8000-{kind:04}{n:08}"

def catalogue(large=False):
    artists = [dict(id=f"r{i}", name=name, coverArt=f"c{i+1}",
                    albumCount=sum(1 for _, artist, _ in RELEASES if artist == i)) for i,name in enumerate(NAMES)]
    albums, tracks = [], []
    for n,(name, artist, titles) in enumerate(RELEASES, 1):
        album = dict(id=f"a{n}", musicBrainzId=identity_for(1,n), name=name, artist=NAMES[artist], artistId=f"r{artist}", year=2025-n,
                     songCount=len(titles), duration=len(titles)*DURATION, created=f"2026-06-0{n}T12:00:00Z")
        if n != 6:
            album["coverArt"] = f"c{n}"
        albums.append(album)
        for k,title in enumerate(titles, 1):
            song = dict(id=f"t{n}-{k}", musicBrainzId=identity_for(2, n*100+k), title=title, artist=NAMES[artist], artistId=f"r{artist}",
                        album=name, albumId=f"a{n}", discNumber=2 if n == 3 and k == 3 else 1,
                        track=k, duration=DURATION, size=len(signal(k-1)), suffix="wav", contentType="audio/wav",
                        type="music", mediaType="song", isDir=False)
            if n != 6:
                song["coverArt"] = f"c{n}"
            tracks.append(song)
    if large:
        # Keep the ordinary examples first and the same IDs in both libraries.
        # The first extra album is a two-disc compilation missing its last song.
        for artist in range(1000):
            artists.append(dict(id=f"g{artist}", name=f"Quartet {artist:04}", albumCount=10))
            for album in range(10):
                number = 10 * artist + album
                record = dict(id=f"l{number}", name=f"Tides {number:04}", year=2000 + number % 26,
                              artist=artists[-1]["name"], artistId=artists[-1]["id"], songCount=12,
                              coverArt=f"c{number % 5 + 1}", musicBrainzId=identity_for(1, 1000 + number))
                if not number:
                    record.update(artist="Various Artists", explicitStatus="explicit")
                albums.append(record)
                for k in range(12 if number else 11):
                    song = dict(tracks[0], id=f"o{number}-{k}", albumId=record["id"], album=record["name"],
                                title=f"Shore {k+1:02}", discNumber=1+k//6, track=1+k%6,
                                artist=record["artist"], artistId=record["artistId"], coverArt=record["coverArt"],
                                musicBrainzId=identity_for(2, 100000 + number * 12 + k))
                    if not number:
                        singer = k % len(NAMES)
                        song.update(artist=NAMES[singer], artistId=f"r{singer}",
                                    explicitStatus=("explicit", "clean", "")[k % 3])
                    tracks.append(song)
    playlists = [dict(id=f"p{i}", name=name, songCount=len(ids) + (2 if i==3 else 0),
                      duration=len(ids)*DURATION, owner="Mara", public=False) for i,(name,ids) in enumerate(MIXES,1)]
    return artists, albums, tracks, playlists

class Fixture(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, *args, **kwargs):
        self.played = set()
        super().__init__(*args, **kwargs)

    def handle_error(self, request, client_address):
        # Even malformed request lines can include query credentials.
        pass

class API(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *args):
        pass
    def send_data(self, status, content_type, data=b"", **headers):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        for key,value in headers.items():
            self.send_header(key, str(value))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)
    def audio(self, track, revision=None):
        # Downloads remain original PCM. This fixture streams MP3 by default.
        source = (signal if revision else mp3)(track["track"]-1)
        mime = "audio/wav" if revision else "audio/mpeg"
        self.audio_bytes(source, mime, revision)

    def audio_bytes(self, source, mime, revision=None):
        size = len(source)
        header = self.headers.get("Range")
        if not header:
            return self.send_data(200, mime, source, **{"Accept-Ranges":"bytes"})
        match = re.fullmatch(r"bytes=(\d*)-(\d*)", header)
        if match and any(match.groups()):
            left, right = match.groups()
            begin = int(left) if left else max(0, size-int(right))
            end = min(size-1,int(right)) if left and right else size-1
            if 0 <= begin <= end:
                headers = {"ETag": revision} if revision else {}
                return self.send_data(206,mime,source[begin:end+1], **headers, **{"Accept-Ranges":"bytes",
                    "Content-Range":f"bytes {begin}-{end}/{size}"})
        return self.send_data(416, "text/plain", **{"Content-Range": f"bytes */{size}"})
    def json(self, data, status=200):
        self.send_data(status, "application/json", json.dumps(data, ensure_ascii=False).encode())

    def do_POST(self):
        if self.server.personal and urlsplit(self.path).path == "/books/login":
            self.rfile.read(min(8192, int(self.headers.get("Content-Length", "0"))))
            return self.json(dict(user=dict(id="demo", username="demo", accessToken="fiction")))
        if "/rest/" in urlsplit(self.path).path:
            return self.do_GET()
        self.catalogue_request(urlsplit(self.path))

    def catalogue_request(self, url):
        prefix, _, route = url.path.partition("/api/v3/")
        if prefix == "/revoked" and route == "me":
            return self.json({}, 401)
        body = self.rfile.read(min(8192, int(self.headers.get("Content-Length", "0"))))
        def grant():
            return parse_qs(body.decode())
        address = f"http://127.0.0.1:{self.server.server_port}{prefix}/connect/device"
        if route == "auth/app-connect/device" and self.command == "POST":
            if grant().get("client_id") != ["cloud.kater.player.test"] or self.headers.get("Authorization"):
                return self.json({"error": "invalid_client"}, 400)
            if prefix == "/registration":
                return self.json({"error": "invalid_client"}, 409)
            return self.json(dict(device_code=self.server.code, user_code="KTR-6Z8",
                                  verification_uri=address, verification_uri_complete=address + "#code=KTR-6Z8",
                                  expires_in=300, interval=5))
        if route == "auth/app-connect/token" and self.command == "POST":
            fields = grant()
            if fields.get("device_code") != [self.server.code] or fields.get("grant_type") != ["urn:ietf:params:oauth:grant-type:device_code"]:
                return self.json({"error": "invalid_grant"}, 400)
            if prefix in ["/deny", "/expire"]:
                return self.json({"error": "access_denied" if prefix == "/deny" else "expired_token"}, 400)
            return self.json(dict(access_token=self.server.token, token_type="Bearer", credential_kind="device_session",
                                  expires_in=7200, username="other" if prefix == "/wrong" else "demo"))
        if self.headers.get("Authorization") != "Bearer " + self.server.token:
            return self.json({}, 401)
        query = parse_qs(url.query)
        artists, albums, songs, _ = self.server.library
        if prefix.startswith("/artist/"):
            # Two artists share a name with many unrelated songs. Give the
            # selected band a distinct discography in this test account only.
            albums = [dict(a, artist="Harbour Lights") if a["id"] in ("a3", "a4") else a for a in albums]
            songs = [dict(t, artist="Harbour Lights") if t["albumId"] in ("a3", "a4") else t for t in songs]
            # Newest first in the catalogue. The optional chart has a different order.
            for n, name, track in [(7, "Outer Bay", "The Shore"), (8, "In Oslo", "Northbound")]:
                albums.append(dict(albums[2], id=f"a{n}", musicBrainzId=identity_for(1, n), name=name,
                                   coverArt=f"c{n}", year=2016+n, songCount=1, duration=DURATION))
                songs.append(dict(songs[0], id=f"t{n}-1", musicBrainzId=identity_for(2, n*100+1),
                                  albumId=f"a{n}", title=track, album=name, artist="Harbour Lights",
                                  coverArt=f"c{n}", artistId=albums[2]["artistId"]))
        admin = prefix == "/operator"
        if route == "me":
            return self.json(dict(id="listener", role="admin" if admin else "user", username="demo"))
        if route == "events/stream":
            time.sleep(3)
            return self.send_data(200, "text/event-stream", b"event: library_changed\ndata: {}\n\n")
        if route in ["requests/tracks", "requests/albums"] and self.command == "POST":
            request = json.loads(body)
            track = route.endswith("tracks")
            if track:
                identity = request["recording_mbid"]
                assert "musicbrainz_id" not in request
                target = next(item for item in songs if item["musicBrainzId"] == identity)
                assert target["title"] == request["track_title"]
            else:
                identity = request["musicbrainz_id"]
                assert not request["monitor_artist"] and not request["auto_download_artist"]
                target = next(item for item in albums if item["musicBrainzId"] == identity)
                assert target["name"] == request["album"]
            if prefix == "/quota":
                return self.json({}, 429)
            if prefix == "/refuse":
                return self.json({}, 403)
            row = dict(musicbrainz_id=identity, artist_name=target["artist"], request_kind="track" if track else "album",
                       track_title=target.get("title"), album_title=target["album"] if track else target["name"],
                       requested_at=int(time.time()), status="awaiting_approval")
            self.server.attempts[prefix] = self.server.attempts.get(prefix, 0) + 1
            bucket = self.server.requests.setdefault(prefix, {})
            if identity in bucket:
                print("Duplicate request", flush=True)
                return self.json({}, 409)
            bucket[identity] = row
            print("Accepted", row["request_kind"], flush=True)
            if prefix == "/lost" or prefix.startswith("/lost/"):
                self.close_connection = True
                return
            return self.json(dict(status=row["status"], success=True, musicbrainz_id=identity, message="Accepted"), 202)
        if self.command != "GET":
            return self.json({}, 405)
        if route in ["requests/active", "requests/history"]:
            active = route.endswith("active")
            if active and query.get("mine_only") != ["true"]:
                return self.json({}, 403)
            if not active and query.get("requester") != (["mine"] if admin else None):
                return self.json({}, 403)
            items = []
            for item in self.server.requests.get(prefix, {}).values():
                imported = time.time() - item["requested_at"] > 7
                if imported != active:
                    items.append(dict(item, status="imported" if imported else "awaiting_approval"))
            return self.json(dict(items=items, count=len(items), total=len(items), total_pages=1, page=1, page_size=100))
        if route == f"artists/{identity_for(3, 9)}/top-albums" and prefix.startswith("/artist/"):
            if query.get("count") != ["24"]:
                return self.json({}, 400)
            return self.json(dict(configured=True, albums=[
                dict(artist_id=identity_for(3, 9), musicbrainz_id=identity_for(1, n)) for n in (3, 7, 8)
            ]))
        if route.startswith("artists/") and route.endswith("/releases"):
            by_id = {identity_for(3, 9): [3, 4], identity_for(3, 10): [5]}
            if prefix.startswith("/artist/"):
                by_id[identity_for(3, 9)] = [8, 7, 3, 4]
            by_id.update({identity_for(3, i+1): [n for n, a in enumerate(albums, 1)
                                                 if a["artistId"] == artist["id"]] for i, artist in enumerate(artists)})
            band = route.split("/")[1]
            if band not in by_id or query.get("offset") != ["0"] or query.get("limit") != ["48"]:
                return self.json({}, 400)
            def release(index):
                a = albums[index-1]
                return dict(id=a["musicBrainzId"], title=a["name"], year=a["year"], in_library=False,
                            type="EP" if index == 4 else "Album", place="not_held", requested=False)
            ids = by_id[band]
            print("Discography", len(ids), flush=True)
            return self.json(dict(albums=[release(n) for n in ids if n != 4], singles=[],
                                  eps=[release(n) for n in ids if n == 4], offset=0, limit=48,
                                  returned_count=len(ids), has_more=False, warming=False))
        if route.startswith("albums/") and route.endswith("/tracks"):
            album_id = route.split("/")[1]
            album = next((a for a in albums if a["musicBrainzId"] == album_id), None)
            if album is None:
                return self.json({}, 404)
            rows = [dict(title=t["title"], position=t["track"], disc_number=t["discNumber"],
                         recording_id=t["musicBrainzId"], length=t["duration"]*1000)
                    for t in songs if t["albumId"] == album["id"]]
            return self.json(dict(tracks=rows, total_tracks=len(rows),
                                  selected_release_mbid=identity_for(4, int(album["id"][1:]))))
        if route.startswith("covers/"):
            index = int(route.split("/")[-1][-4:])
            return self.send_data(200, "image/png", colour_tile(index-1))
        if route.startswith("home/"):
            if prefix == "/nocharts":
                return self.json({}, 503)
            if route.endswith("/albums"):
                rows = [dict(title=a["name"], artist_name=a["artist"], year=a["year"], musicbrainz_id=a["musicBrainzId"],
                             in_library=False, requested=False, place="not_held") for a in albums]
            else:
                rows = [dict(name=a["name"], musicbrainz_id=identity_for(3, i), in_library=False)
                        for i, a in enumerate(artists, 1)]
            return self.json({"items":rows})
        if route == "search":
            if query.get("scope") != ["all"]:
                return self.json({}, 400)
            term = query.get("q", [""])[0].casefold()
            def hit(item, name, kind, mbid, **extra):
                return dict(kind=kind, title=name, artist=item.get("artist"), musicbrainz_id=mbid, requested=False,
                            in_library=False, place="not_held", **extra)
            def selected(rows):
                return [r for r in rows if term in (r["title"] + " " + (r["artist"] or "")).casefold()]
            if term == "harbour lights" and prefix.startswith("/artist/"):
                other = hit({}, "Harbour Lights", "artist", identity_for(3, 10), disambiguation="UK folk duo", score=91)
                band = hit({}, "Harbour Lights", "artist", identity_for(3, 9), disambiguation="Canadian rock band", score=100)
                titles = [hit({"artist": artists[i%4]["name"]}, "Harbour Lights", "track", identity_for(2, 701+i), year=1990+i)
                          for i in range(24)]
                return self.json(dict(artists=[other, band], top_artist=band, top_track=titles[0], tracks=titles, albums=[],
                                      artist_status="ok", track_status="ok", album_status="ok"))
            performers = [hit(a, a["name"], "artist", identity_for(3, i)) for i, a in enumerate(artists, 1)]
            releases = [hit(a, a["name"], "album", a["musicBrainzId"], year=a["year"]) for a in albums]
            recordings = []
            for t in songs:
                n = int(t["albumId"][1:])
                remote = dict(album_title=t["album"], release_group_mbid=identity_for(1,n),
                              release_mbid=identity_for(4,n), duration_seconds=DURATION)
                recordings.append(hit(t, t["title"], "track", t["musicBrainzId"], remote_track=remote))
            return self.json(dict(artists=selected(performers), albums=selected(releases), tracks=selected(recordings),
                                  artist_status="ok", track_status="ok", album_status="ok"))
        return self.json({}, 404)

    def indexed(self, prefix):
        artists, albums, songs, _ = self.server.library
        ready = {i for i, row in self.server.requests.get(prefix, {}).items()
                 if time.time() - row["requested_at"] > 12}
        matched = [a for a in albums if a["musicBrainzId"] in ready]
        groups = {a["id"] for a in matched}
        tracks = [s for s in songs if s["albumId"] in groups or s["musicBrainzId"] in ready]
        artists = [a for a in artists if any(s["artist"] == a["name"] for s in tracks)]
        return artists, matched, tracks, []

    def do_HEAD(self):
        if not urlsplit(self.path).path.endswith("/rest/download.view"):
            return self.send_data(405, "text/plain")
        self.do_GET()

    def do_GET(self):
        url = urlsplit(self.path)
        if self.server.personal and url.path.startswith("/fixture/travel/"):
            _, _, _, mode, state = url.path.split("/")
            if not re.fullmatch("travel[a-z0-9-]*", mode) or state not in {"offline", "revoke", "change", "revision", "ready"}:
                return self.send_data(400, "text/plain")
            self.server.observed[mode] = state
            return self.send_data(200, "text/plain", b"fixture ready")
        if self.server.personal:
            image = re.fullmatch(r"/video/Items/(?:show-)?([0-9])/Images/(?:Primary|Backdrop/0)", url.path)
            if image:
                index = [1, 0, 3, 2, 4, 3, 5, 0, 2, 4][int(image[1])]
                return self.send_data(200, "image/png", colour_tile(index))
            if book := re.fullmatch(r"/books/api/items/(ferry|book-[1-4])", url.path):
                # Detail metadata only. Opening a result never starts a listening session.
                chapters = [dict(start=0, end=4900, title="Departure"),
                            dict(start=4900, end=12000, title="Out to Sea")]
                part = dict(ino="1", index=1, duration=12000,
                            metadata=dict(ext=".m4b", size=92000000, mtimeMs=100))
                return self.json(dict(id=book[1], media=dict(chapters=chapters, audioFiles=[part])))
            if re.fullmatch(r"/books/api/items/(?:ferry|book-[1-4])/cover", url.path):
                index = 3 if "ferry" in url.path else int(url.path.split("/")[-2][-1]) - 1
                return self.send_data(200, "image/png", colour_tile(index))
        if self.server.personal and url.path in ("/video/Items", "/video/UserItems/Resume", "/video/UserViews"):
            # A mixed-library retry reads this snapshot through the real Jellyfin client.
            movies = parse_qs(url.query).get("includeItemTypes") == ["Movie,Episode"]
            items = [dict(Id="recovered", Type="Movie", Name="Back on the Water", ProductionYear=2026,
                          DateCreated="2026-03-26T14:00:00Z", RunTimeTicks=27000000000)] if movies else []
            page = dict(Items=items, TotalRecordCount=len(items))
            return self.send_data(200, "application/json", json.dumps(page).encode())
        if url.path == "/fixture/personal" and self.server.personal:
            return self.send_data(200, "text/plain", b"Kater fictional service")
        if url.path.startswith("/fixture/observed/") and self.server.personal:
            root = url.path.removeprefix("/fixture/observed")
            rows = list(self.server.requests.get(root, {}).values())
            paired = self.server.observed.get(root, set())
            played = root in self.server.played
            if re.fullmatch(r"/s[0-9]+", root) and not played and not self.server.attempts.get(root):
                return self.send_data(200, "text/plain", b"no write or stream")
            if root.startswith("/instant/") and played and not self.server.attempts.get(root):
                return self.send_data(200, "text/plain", b"stream only")
            if "search-Navidrome" not in paired and re.fullmatch(r"/s[0-9]+", root) and len(rows) == self.server.attempts.get(root) == 1:
                result = b"one request and stream" if played else b"one request only"
                return self.send_data(200, "text/plain", result)
            if (root.startswith("/full/") and not self.server.attempts.get(root)
                    and paired == {"search-DroppedNeedle", "search-Navidrome", "stream-DroppedNeedle"}):
                return self.send_data(200, "text/plain", b"selected copy only")
            if self.server.attempts.get(root) != 1:
                return self.send_data(400, "text/plain", b"unexpected write count")
            if (root.startswith("/artist/") and len(rows) == 1 and rows[0]["request_kind"] == "album"
                    and rows[0]["musicbrainz_id"] == identity_for(1, 3) and rows[0]["artist_name"] == "Harbour Lights"):
                return self.send_data(200, "text/plain", b"one album by the selected band")
            if root.startswith("/lost/") and len(rows) == 1:
                return self.send_data(200, "text/plain", b"one write after disconnect")
            if (len(rows) == 1 and rows[0]["request_kind"] == "track" and
                    paired == {"search-DroppedNeedle", "search-Navidrome", "stream-DroppedNeedle"}):
                return self.send_data(200, "text/plain", b"one recording, DroppedNeedle only")
            return self.send_data(400, "text/plain", b"unexpected activity")
        if "/api/v3/" in url.path:
            return self.catalogue_request(url)
        if url.path.endswith("/connect/device"):
            return self.send_data(200, "text/plain", b"Fixture approval simulated. Return to the app.")
        parts = url.path.split("/")
        if len(parts)<3 or parts[-2]!="rest":
            return self.send_data(404, "text/plain")
        method = parts[-1].removesuffix(".view")
        mode = parts[1]
        dropped = parts[-3]=="subsonic"
        editing = mode.startswith("edits")
        if self.command == "POST":
            if (not editing or url.query or method not in ("star", "unstar", "updatePlaylist", "createPlaylist")
                    or self.headers.get("Content-Type") != "application/x-www-form-urlencoded"):
                return self.send_data(405, "text/plain")
            body = self.rfile.read(min(262144, int(self.headers.get("Content-Length", "0"))))
            fields = parse_qs(body.decode(), keep_blank_values=True)
        else:
            fields = parse_qs(url.query, keep_blank_values=True, max_num_fields=40)
        def field(name, default=""):
            return fields.get(name,[default])[0]
        def reply(code=None, **data):
            value = dict(status="ok" if code is None else "failed", version="1.16.1", openSubsonic=True,
                         type="DroppedNeedle fixture" if dropped else "Navidrome fixture")
            if code is not None:
                value["error"] = {"code":code, "message":"Fixture unavailable"}
            value.update(data)
            return self.send_data(200, "application/json", json.dumps({"subsonic-response":value},ensure_ascii=False).encode())
        def page(items, offset="offset", count="size"):
            begin = max(0, int(field(offset, "0")))
            return items[begin:begin+max(0,int(field(count,"50")))]
        travel = mode.startswith("travel")
        state = self.server.observed.get(mode) if travel and self.server.personal else None
        if mode == "offline" or state == "offline":
            return self.send_data(503,"text/plain")
        if mode == "slow":
            time.sleep(2)
        if method == "getOpenSubsonicExtensions":
            if mode=="legacy":
                return self.send_data(404, "text/plain")
            options = [dict(name="apiKeyAuthentication",versions=[1]), dict(name="songLyrics", versions=[1])]
            if editing:
                options.append(dict(name="formPost", versions=[1]))
            return reply(openSubsonicExtensions=options)
        # A per-test subpath expires at the first album. Rejected requests
        # stay rejected until the user signs in again with the new secret.
        changing = mode.startswith("rotate") and self.server.personal
        during_playback = mode.startswith("rotatequeue")
        expire = method == "stream" and field("id") == "t1-2" if during_playback else method == "getAlbum"
        if changing and expire and mode not in self.server.expired:
            self.server.expired.add(mode)
            print("Expired at second song" if during_playback else "Expired at album", flush=True)
        password = "again" if changing and mode in self.server.expired else "demo"
        if "apiKey" in fields:
            if field("apiKey")!=password or mode=="legacy" or any(k in fields for k in ["p","u","s","t"]):
                return reply(44)
        elif not (field("u")=="demo" and field("s") and field("t")==hashlib.md5((password+field("s")).encode()).hexdigest()):
            return reply(40)
        if mode == "denied":
            return reply(50)
        if method == "ping":
            return reply()
        artists, albums, tracks, playlists = ([],[],[],[]) if mode=="empty" else self.server.library
        if self.server.personal and dropped and mode != "full" and not changing and not editing and not travel:
            artists, albums, tracks, playlists = self.indexed(url.path.partition("/subsonic/rest/")[0])
        if self.server.personal and mode == "editsdemo" and tracks:
            tracks = [dict(tracks[0], title="Harbour Lights"), *tracks[1:]]
        if self.server.personal and method in ("search3", "stream"):
            prefix = url.path.partition("/rest/")[0].removesuffix("/subsonic").removeprefix("/empty")
            source = "DroppedNeedle" if dropped else "Navidrome"
            event = "search" if method == "search3" else "stream"
            self.server.observed.setdefault(prefix, set()).add(event + "-" + source)
        item = field("id")
        def find(rows):
            return next((row for row in rows if row["id"]==item),None)
        if editing:
            library = self.server.collections.setdefault((mode, dropped), {
                "songs": {row["id"]: list(mix[1]) for row, mix in zip(playlists, MIXES)},
                "lists": [dict(row, changed="0", readonly=(row["id"] == "p2")) for row in playlists],
                "stars": set(),
            })
            playlists = library["lists"]
            orders = library["songs"]
            by_id = {t["id"]: t for t in tracks}
            if method == "getStarred2":
                return reply(starred2={"song": [by_id[key] for key in sorted(library["stars"])]})
            if method == "getPlaylist":
                row = find(playlists)
                if row is None:
                    return reply(70)
                return reply(playlist=dict(row, entry=[by_id[key] for key in orders[item]]))
            if self.command == "POST":
                if method in ("star", "unstar"):
                    if item not in by_id:
                        return reply(70)
                    if method == "star":
                        library["stars"].add(item)
                    else:
                        library["stars"].discard(item)
                    print("Verified", method, flush=True)
                    return reply()
                key = field("playlistId")
                if method == "createPlaylist" and not key and field("name").strip():
                    key = f"p{len(playlists)+1}"
                    row = dict(id=key, name=field("name"), readonly=False, changed="0", owner="Mara", songCount=0)
                    playlists.append(row)
                    orders[key] = []
                row = next((p for p in playlists if p["id"] == key), None)
                if not row or row["readonly"] or row["songCount"] != len(orders[key]):
                    return reply(50)
                proposed = list(orders[key])
                if method == "createPlaylist":
                    proposed = fields.get("songId", [])
                elif field("songIdToAdd"):
                    proposed.append(field("songIdToAdd"))
                elif field("songIndexToRemove").isdigit() and int(field("songIndexToRemove")) < len(proposed):
                    proposed.pop(int(field("songIndexToRemove")))
                else:
                    return reply(10)
                if not all(token in by_id for token in proposed):
                    return reply(70)
                orders[key] = proposed
                row.update(songCount=len(proposed), changed=str(int(row["changed"])+1))
                print("Verified", method, len(proposed), flush=True)
                return reply(playlist=row)
        if method=="getMusicFolders":
            return reply(musicFolders={"musicFolder":[dict(id=1,name="Music")]})
        if method=="getArtists":
            return reply(artists={"index":[dict(name=a["name"][0],artist=[a]) for a in artists]})
        if method=="getArtist":
            artist = find(artists)
            return reply(artist=dict(artist,album=[a for a in albums if a["artistId"]==item])) if artist else reply(70)
        if method=="getAlbumList2":
            return reply(albumList2={"album":page(albums)})
        if method=="getAlbum":
            album = find(albums)
            return reply(album=dict(album,song=[t for t in tracks if t["albumId"]==item])) if album else reply(70)
        if method == "getUser":
            return reply(user=dict(username=field("username"), downloadRole=travel and state != "revoke"))
        if method == "download" and travel and find(tracks):
            if state == "revoke":
                return reply(50)
            revision = '"fixture-v1"'
            if mode == "travelweak":
                revision = 'W/"fixture-v1"'
            if state == "revision" or (mode == "travelreplace" and self.headers.get("If-Match")):
                revision = '"fixture-v2"'
            return self.audio(find(tracks), revision=revision)
        if method=="getSong":
            track = find(tracks)
            if track and state == "change":
                track = dict(track, musicBrainzId=identity_for(2, 987654))
            return reply(song=track) if track else reply(70)
        if method=="getPlaylists":
            return reply(playlists={"playlist":playlists})
        if method=="getPlaylist":
            playlist = find(playlists)
            if not playlist:
                return reply(70)
            by_id = {t["id"]: t for t in tracks}
            entries = [by_id[key] for key in MIXES[int(item[1:])-1][1]]
            return reply(playlist=dict(playlist,entry=entries))
        if method=="search3":
            needle = field("query").strip('" ').casefold()
            if self.server.personal and mode == "editsdemo":
                # Local mixed search exercises slow replies, one failing reader
                # and different media sharing an exact title.
                if needle == "north":
                    time.sleep(2)
                if needle == "blue line":
                    self.server.expired.discard("mixed-retry")
                if needle == "passage" and "mixed-retry" not in self.server.expired:
                    self.server.expired.add("mixed-retry")
                    return self.send_data(503, "text/plain")
            def results(rows,kind):
                matches = [r for r in rows if needle in " ".join(r.get(k,"") for k in ["name","title","artist","album"]).casefold()]
                return page(matches,kind+"Offset",kind+"Count")
            return reply(searchResult3=dict(artist=results(artists,"artist"),album=results(albums,"album"),song=results(tracks,"song")))
        if method == "getLyricsBySongId" and find(tracks):
            # Original test captions, served entirely from this process.
            lines = []
            if item == "t1-1":
                words = ["Ferry at the landing", "A bell on the pier", "Timber in the mist", "Beacon by the gate",
                         "Gate at the harbour", "Three wooden steps", "Evening notice", "Keys in a basket"]
                lines = [dict(lang="eng", synced=True, line=[
                    dict(start=i*DURATION*1000//len(words), value=w) for i,w in enumerate(words)])]
            elif item == "t1-2":
                lines = [dict(lang="und", synced=False, line=[
                    dict(value="Evening at the landing"), dict(value="يقف قارب صغير عند الرصيف"),
                    dict(value="A faded green timetable by the last departure board. "*6)])]
            elif item == "t2-1":
                lines = [dict(lang="eng", synced=False, line=[dict(value="Live from the north pier.")])]
            return reply(lyricsList=dict(structuredLyrics=lines))
        if method=="getCoverArt" and item in {a.get("coverArt") for a in albums + tracks}:
            return self.send_data(200,"image/png",colour_tile(int(item[1:])-1))
        # A synthetic streaming source can resolve recordings which have
        # never been imported. It does not populate the indexed library.
        if self.server.personal and dropped and mode == "instant" and method == "stream":
            tracks = [dict(t, id="tr-" + t["musicBrainzId"]) for t in self.server.library[2]]
        if method=="stream" and find(tracks):
            if (field("format", None), field("maxBitRate", None)) not in [(None, None), ("mp3", "256")]:
                return reply(10)
            if self.server.personal and dropped:
                self.server.played.add(url.path.partition("/subsonic/rest/")[0])
            return self.audio(find(tracks))
        return reply(70)
    do_HEAD = do_GET

if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port",default=18789,type=int)
    parser.add_argument("--duration",type=int,default=36,choices=range(1,121),metavar="SECONDS")
    parser.add_argument("--personal", action="store_true")
    parser.add_argument("--large", action="store_true", help="Add 10,000 albums including a partial compilation")
    args = parser.parse_args()
    DURATION = args.duration
    with Fixture(("127.0.0.1",args.port),API) as server:
        server.library = catalogue(args.large)
        server.personal = args.personal
        server.expired = set()
        server.requests = {}
        server.collections = {}
        server.observed = {}
        server.attempts = {}
        server.token = secrets.token_urlsafe(27)
        server.code = secrets.token_urlsafe(27)
        print(f"Fictional library listening on 127.0.0.1:{server.server_port}",flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
