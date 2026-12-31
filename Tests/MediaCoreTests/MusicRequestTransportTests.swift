// SPDX-License-Identifier: MPL-2.0
#if DEBUG && !KATER_IOS15
import Foundation
import Testing
@testable import MediaCore

struct MusicRequestTransportTests {
    typealias Fixture = CatalogueFixture
    typealias Failure = DroppedNeedle.Failure

    static func results(place: String = "not_held") -> Fixture.Response {
        .init(body: """
        {"artists":[{"kind":"artist","title":"Mara","in_library":false,"place":"not_held","musicbrainz_id":"\(Fixture.artist)"}],
        "tracks":[{"kind":"track","title":"Fähre","artist":"Mara","in_library":false,"place":"\(place)",
        "musicbrainz_id":"\(Fixture.recording)","remote_track":{"album_title":"River","duration_seconds":192,
        "release_group_mbid":"\(Fixture.group)","release_mbid":"\(Fixture.release)","artist_mbid":"\(Fixture.artist)"}}],
        "albums":[{"kind":"album","title":"River","artist":"Mara","in_library":false,"place":"\(place)",
        "musicbrainz_id":"\(Fixture.group)","year":2026}],
        "artist_status":"ok","album_status":"ok","track_status":"ok"}
        """)
    }

    static func post(_ request: URLRequest, route: String) -> Fixture.Response {
        #expect(request.httpMethod == "POST")
        #expect(request.url?.query == nil)
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let data = Fixture.payload(request)
        let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if route == "requests/tracks" {
            #expect(Set(fields.keys) == Set(["recording_mbid", "artist_name", "track_title", "release_group_mbid",
                                             "release_mbid", "artist_mbid", "album_title", "duration_seconds"]))
            #expect(fields["recording_mbid"] as? String == Fixture.recording.lowercased())
            #expect(fields["release_mbid"] as? String == Fixture.release.lowercased())
            #expect(fields["track_title"] as? String == "Fähre")
            #expect(fields["artist_name"] as? String == "Mara")
            return .init(status: 202, body: #"{"status":"awaiting_approval"}"#)
        }
        #expect(route == "requests/albums")
        #expect(Set(fields.keys) == Set(["musicbrainz_id", "artist", "album", "year", "auto_download_artist", "monitor_artist"]))
        #expect(fields["musicbrainz_id"] as? String == Fixture.group.lowercased())
        #expect(fields["monitor_artist"] as? Bool == false)
        #expect(fields["auto_download_artist"] as? Bool == false)
        #expect(fields["album"] as? String == "River")
        return .init(status: 202, body: """
        {"status":"queued","musicbrainz_id":"\(Fixture.group)","success":true,"message":"ok"}
        """)
    }

    @Test func explicitSingleUseSelectionsOnly() async throws {
        let server = CatalogueServer { request, route in
            if route == "search" { return Self.results() }
            if route.hasPrefix("requests/") { return Self.post(request, route: route) }
            return nil
        }
        let client = try await server.connected()
        let other = try await server.connected()
        let page = try await client.search("Mara")
        let song = try #require(page.tracks.first)
        let album = try #require(page.albums.first)
        let artist = try #require(page.artists.first)
        await #expect(throws: Failure.invalid) { try await client.prepare(artist) }
        await #expect(throws: Failure.invalid) { try await other.prepare(song) }
        let abandoned = try await client.prepare(song)
        await client.abandon(abandoned)
        await #expect(throws: Failure.invalid) { try await client.submit(abandoned) }
        #expect(!server.routes.contains { $0.hasPrefix("requests/") })
        let one = try await client.prepare(song)
        await #expect(throws: Failure.invalid) { try await other.submit(one) }
        let first = try await client.submit(one)
        #expect(first.status == .awaitingApproval)
        #expect(first.id.subject == .recording(id: Fixture.recording))
        await #expect(throws: Failure.invalid) { try await client.submit(one) }
        await #expect(throws: Failure.invalid) { try await client.prepare(song) }
        let second = try await client.submit(client.prepare(album))
        #expect(second.status == .queued)
        #expect(second.id.subject == .album(edition: Fixture.group))
        #expect(server.routes.filter { $0.hasPrefix("requests/") } == ["requests/tracks", "requests/albums"])
    }

    @Test(arguments: ["on_server", "yours", "waiting"])
    func membershipCannotBeRequested(place: String) async throws {
        let server = CatalogueServer { _, route in route == "search" ? Self.results(place: place) : nil }
        let client = try await server.connected()
        let page = try await client.search("Mara")
        for hit in page.tracks + page.albums {
            await #expect(throws: Failure.invalid) { try await client.prepare(hit) }
        }
        #expect(!server.routes.contains { $0.hasPrefix("requests/") })
    }

    @Test(arguments: [0, 202, 401, 403, 409, 429, 502, 504])
    func lostOrRefusedRepliesNeverRepeatTheWrite(status: Int) async throws {
        let server = CatalogueServer { _, route in
            if route == "search" { return Self.results() }
            if route == "requests/tracks" {
                if status == 0 { return .init(failure: .timedOut) }
                return .init(status: status, body: "untrusted")
            }
            return nil
        }
        let client = try await server.connected()
        let page = try await client.search("Mara")
        let song = try #require(page.tracks.first)
        let selection = try await client.prepare(song)
        if status == 401 {
            await #expect(throws: Failure.reconnect) { try await client.submit(selection) }
        } else {
            let item = try await client.submit(selection)
            let outcomes: [Int: DroppedNeedle.Status] = [403: .denied, 409: .checking, 429: .limited]
            #expect(item.status == (outcomes[status] ?? .uncertain))
        }
        await #expect(throws: Failure.invalid) { try await client.submit(selection) }
        #expect(server.routes.filter { $0 == "requests/tracks" }.count == 1)
    }

    @Test(arguments: ["admin", "user", "trusted"])
    func scopedHistoryAndActiveBeforeHistory(role: String) async throws {
        let server = CatalogueServer(role: role) { request, route in
            guard route.hasPrefix("requests/") else { return nil }
            let active = route == "requests/active"
            #expect(request.httpMethod == "GET")
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if active {
                #expect(query == [URLQueryItem(name: "mine_only", value: "true")])
            } else {
                #expect(route == "requests/history")
                #expect(query.first(where: { $0.name == "requester" })?.value == (role == "admin" ? "mine" : nil))
            }
            return .init(body: """
            {"items":[{"request_kind":"track","musicbrainz_id":"\(Fixture.recording)","track_title":"Fähre",
            "album_title":"River","artist_name":"Mara","status":"\(active ? "queued" : "failed")",
            "requested_at":2026,"requested_by_name":"private","error_message":"private"}]}
            """)
        }
        let client = try await server.connected()
        let entries = try await client.myRequests()
        #expect(entries.count == 1)
        let item = try #require(entries.first)
        #expect(item.status == .queued)
        #expect(item.hit.candidate == nil)
        #expect(item.title == "Fähre")
        #expect(item.requestedAt == 2_026_000)
        let saved = try JSONEncoder().encode(entries)
        #expect(!String(decoding: saved, as: UTF8.self).contains("private"))
        #expect(!String(decoding: saved, as: UTF8.self).contains(Fixture.bearer))
    }

    @Test func staleCatalogueAndMalformedHistoryCannotIssueRequests() async throws {
        let server = CatalogueServer { _, route in
            if route == "search" { return Self.results(place: "on_server") }
            if route == "requests/active" { return .init(body: #"{"items":[]}"#) }
            if route == "requests/history" {
                return .init(body: """
                {"items":[{"request_kind":"track","musicbrainz_id":"\(Fixture.recording)","track_title":"River",
                "album_title":"River","artist_name":"Mara","status":"failed","requested_at":9223372036854775807},
                {"request_kind":"album","musicbrainz_id":"\(Fixture.group)","album_title":"River",
                "artist_name":"Mara","status":"imported","requested_at":1798704000}]}
                """)
            }
            return nil
        }
        let client = try await server.connected()
        let page = try await client.search("River")
        for item in page.albums + page.tracks {
            await #expect(throws: Failure.invalid) { try await client.prepare(item) }
        }
        let items = try await client.myRequests()
        #expect(items.map(\.requestedAt) == [1_798_704_000_000])
        #expect(items.first?.status == .imported)
        #expect(server.routes.suffix(4) == ["search", "me", "requests/active", "requests/history"])
    }

    @Test func eventsOnlyInvalidateAndNeverPublishTheirBody() async throws {
        let server = CatalogueServer { _, route in
            if route == "events/stream" {
                return .init(type: "text/event-stream", body: "event: stream.hello\ndata: private\n\nevent: requests_decided\ndata: ignored\n\n")
            }
            return nil
        }
        let client = try await server.connected()
        try await client.waitForActivity()
        #expect(server.routes.last == "events/stream")
    }
}
#endif
