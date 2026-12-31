# SPDX-License-Identifier: MPL-2.0
"""Exercise the service and playback boundaries without ffmpeg or a simulator."""

import json
import threading
import unittest
from concurrent.futures import ThreadPoolExecutor
from http.client import HTTPConnection

import request_fixture as fixture

SEERR = "/seerr/api/v1"
RMAB = "/rmab/api"
HISTORY = "/user/7/requests?take=50&skip=0"
BOOK_HISTORY = "/requests?myOnly=true&type=audiobook"
VIDEO = {"Authorization": 'MediaBrowser Token="viewer-token"'}
BOOKS = {"Authorization": "Bearer book-token"}
TOKEN = {"Authorization": "Bearer rmab_demo"}


class ServiceTests(unittest.TestCase):
    def setUp(self):
        self.now = 0
        self.library = fixture.Library(clock=lambda: self.now)
        self.server = fixture.server(0, self.library, (b"audio", b"video"))
        runner = threading.Thread(target=self.server.serve_forever, args=(0.02,))
        runner.start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(runner.join)
        self.addCleanup(self.server.shutdown)

    def request(self, path, headers=None, body=None, status=200):
        client = HTTPConnection(*self.server.server_address, timeout=3)
        try:
            client.request("GET" if body is None else "POST", path,
                           None if body is None else json.dumps(body), headers or {})
            response = client.getresponse()
            self.assertEqual(response.status, status, path)
            data = response.read()
            if response.getheader("Content-Type") == "application/json":
                return json.loads(data)
            return data
        finally:
            client.close()

    def test_season_scope_and_race(self):
        auth = {"Cookie": "XSRF-TOKEN=demo-xsrf", "X-XSRF-TOKEN": "demo-xsrf"}
        login = dict(email="demo@example.invalid", password="demo")
        self.request(SEERR + "/auth/local", {}, login, 403)
        self.request(SEERR + "/auth/local", auth, login)
        auth["Cookie"] += "; connect.sid=demo-session"
        self.request(SEERR + HISTORY, TOKEN, status=403)
        self.request(SEERR + "/user/8/requests", auth, status=404)
        wrong = dict(mediaType="tv", mediaId=321, seasons=[1, 2])
        self.request(SEERR + "/request", auth, wrong, 400)
        self.assertEqual(self.request(SEERR + HISTORY, auth)["results"], [])
        order = dict(mediaType="tv", mediaId=321, seasons=[2])

        def send():
            client = HTTPConnection(*self.server.server_address, timeout=3)
            try:
                client.request("POST", SEERR + "/request", json.dumps(order), auth)
                return client.getresponse().status
            finally:
                client.close()

        with ThreadPoolExecutor(2) as pool:
            self.assertCountEqual([future.result() for future in [pool.submit(send), pool.submit(send)]], [201, 409])
        history = self.request(SEERR + HISTORY, auth)
        self.assertEqual(history["pageInfo"]["results"], 1)
        self.assertEqual(history["results"][0]["seasons"], [dict(seasonNumber=2)])
        self.assertEqual(history["results"][0]["status"], 1)
        movie = dict(mediaType="movie", mediaId=654)
        self.request(SEERR + "/request", auth, movie, 201)
        self.now = 6
        self.assertEqual([row["status"] for row in self.request(SEERR + HISTORY, auth)["results"]], [5, 5])
        self.assertEqual(len(self.request("/jellyfin/Items?includeItemTypes=Movie,Episode", VIDEO)["Items"]), 3)
        self.request("/jellyfin/Items/pier21/PlaybackInfo", VIDEO, {}, 404)
        self.now = 14
        rows = self.request("/jellyfin/Items?includeItemTypes=Movie,Series", VIDEO)["Items"]
        self.assertEqual([row["ProviderIds"]["Tmdb"] for row in rows], ["321", "654"])
        self.assertEqual(self.request("/jellyfin/Videos/pier21/stream.mp4", dict(VIDEO, Range="bytes=1-3"), status=206), b"ide")

    def test_delivered_edition_and_progress(self):
        self.library.alternate = True
        self.request(RMAB + BOOK_HISTORY, BOOKS, status=401)
        self.request("/books/api/libraries", TOKEN, status=401)
        self.request(RMAB + "/requests", TOKEN, status=404)
        self.request(RMAB + "/requests", TOKEN, dict(audiobook=dict(fixture.BOOK, narrator="Other")), 400)
        body = dict(audiobook=fixture.BOOK)
        self.request(RMAB + "/requests", TOKEN, body, 201)
        self.request(RMAB + "/requests", TOKEN, body, 409)
        self.now = 6
        history = self.request(RMAB + BOOK_HISTORY, TOKEN)
        self.assertEqual(len(history["requests"]), 1)
        record = self.request(RMAB + "/requests/order7", TOKEN)["request"]
        self.assertEqual(record["status"], "available")
        self.assertEqual(record["audiobook"]["audibleAsin"], "B000FERRY2")
        path = "/books/api/libraries/books/items?minified=1"
        self.assertEqual(self.request(path, BOOKS)["total"], 1)
        self.now = 14
        metadata = self.request(path, BOOKS)["results"][1]["media"]["metadata"]
        self.assertEqual(metadata["asin"], record["audiobook"]["libraryAsin"])
        self.assertEqual(metadata["narratorName"], "Lena Voss")
        session = self.request("/books/api/items/ferry2/play", BOOKS, dict(forceDirectPlay=True))
        self.request("/books/api/session/" + session["id"] + "/close", BOOKS, dict(currentTime=20))
        rows = self.request("/books/api/me/progress", BOOKS)["mediaProgress"]
        self.assertEqual([row["currentTime"] for row in rows], [42, 20])


if __name__ == "__main__":
    unittest.main()
