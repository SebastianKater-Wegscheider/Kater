// SPDX-License-Identifier: MPL-2.0
#if DEBUG && !KATER_IOS15
import Foundation
import Synchronization
import Testing
@testable import MediaCore

/// Only handles the client's injected ephemeral session. No service is contacted.
final class CatalogueFixture: URLProtocol, @unchecked Sendable {
    struct Response: Sendable {
        var status = 200
        var type = "application/json"
        var body = "{}"
        var failure: URLError.Code?
        var stall = false
    }

    typealias Handler = @Sendable (URLRequest, String) -> Response
    static let handlers = Mutex<[String: Handler]>([:])
    static let bearer = UUID().uuidString
    static let device = UUID().uuidString + "+&="
    static let recording = UUID().uuidString
    static let group = UUID().uuidString
    static let artist = UUID().uuidString
    static let release = UUID().uuidString
    static let code = "KTR-6Z8"

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let handler = Self.handlers.withLock { $0[url.host()!] }
        let route = String(url.path.dropFirst("/studio/api/v3/".count))
        let reply = handler?(request, route) ?? Response(status: 500)
        if reply.stall { return }
        if let failure = reply.failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
            return
        }
        let fields = ["Content-Type": reply.type]
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: fields)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    static func payload(_ request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 1024)
        while true {
            let count = stream.read(&bytes, maxLength: bytes.count)
            guard count > 0 else { break }
            data.append(contentsOf: bytes.prefix(count))
        }
        return data
    }

    static func grant(_ host: String) -> Response {
        let page = "https://\(host)/studio/connect/device"
        return Response(body: """
        {"device_code":"\(device)","user_code":"\(code)","verification_uri":"\(page)",
        "verification_uri_complete":"\(page)#code=\(code)","expires_in":300,"interval":5}
        """)
    }

    static func approved() -> Response {
        Response(body: """
        {"access_token":"\(bearer)","token_type":"Bearer","credential_kind":"device_session","username":"mara"}
        """)
    }
}

final class CatalogueServer: Sendable {
    typealias Fixture = CatalogueFixture
    let scope = LibraryScope(connectionID: UUID(), profileID: UUID())
    let host = UUID().uuidString.lowercased() + ".example"
    private final class Log: Sendable {
        let polls = Mutex<[Int]>([])
        let routes = Mutex<[String]>([])
    }
    private let log = Log()
    var polls: [Int] { log.polls.withLock { $0 } }
    var routes: [String] { log.routes.withLock { $0 } }
    var root: String { "https://\(host)/studio" }

    init(role: String = "user", answer: @escaping @Sendable (URLRequest, String) -> Fixture.Response? = { _, _ in nil }) {
        Fixture.handlers.withLock { handlers in
            handlers[host] = { [host, log] request, route in
                log.routes.withLock { $0.append(route) }
                let url = request.url!
                #expect(url.path.hasPrefix("/studio/api/v3/"))
                #expect(!url.absoluteString.contains(Fixture.bearer))
                #expect(!url.absoluteString.contains(Fixture.device))
                #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
                #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-store")
                let auth = request.value(forHTTPHeaderField: "Authorization")
                if route.hasPrefix("auth/") {
                    #expect(auth == nil)
                    #expect(url.query == nil)
                    #expect(request.httpMethod == "POST")
                    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
                    let fields = String(decoding: Fixture.payload(request), as: UTF8.self)
                    #expect(fields.contains("client_id=cloud.kater.player.test"))
                    if route.hasSuffix("/token") {
                        #expect(fields.contains("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code"))
                        #expect(fields.contains("device_code=" + Fixture.device.dropLast(3) + "%2B%26%3D"))
                    } else {
                        #expect(fields.contains("name=Kater%20Test"))
                    }
                } else {
                    #expect(auth == "Bearer " + Fixture.bearer)
                }
                if let custom = answer(request, route) { return custom }
                switch route {
                case "auth/app-connect/device": return Fixture.grant(host)
                case "auth/app-connect/token": return Fixture.approved()
                case "me": return .init(body: #"{"id":"one","username":"mara","role":"\#(role)"}"#)
                default:
                    Issue.record("Unexpected route")
                    return .init(status: 404)
                }
            }
        }
    }

    deinit { _ = Fixture.handlers.withLock { $0.removeValue(forKey: host) } }

    func make(scope: LibraryScope? = nil, address: String? = nil, username: String = "Mara") throws -> DroppedNeedle {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Fixture.self]
        return try DroppedNeedle(scope: scope ?? self.scope, address: address ?? root + "/subsonic",
                                 username: username, configuration: config, pause: { [log] seconds in
            log.polls.withLock { $0.append(seconds) }
        })
    }

    func connected() async throws -> DroppedNeedle {
        let client = try make()
        _ = try await client.finish(client.begin())
        return client
    }
}

struct DroppedNeedleTests {
    typealias Fixture = CatalogueFixture
    typealias Failure = DroppedNeedle.Failure

    @Test func grantIsSeparateSingleUseAndScopedToTheAccount() async throws {
        let attempts = Mutex(0)
        let server = CatalogueServer { _, route in
            guard route == "auth/app-connect/token" else { return nil }
            let poll = attempts.withLock { $0 += 1; return $0 }
            if poll == 1 { return .init(status: 400, body: #"{"error":"authorization_pending"}"#) }
            if poll == 2 { return .init(status: 400, body: #"{"error":"slow_down"}"#) }
            return nil
        }
        let client = try server.make()
        await #expect(throws: Failure.reconnect) { try await client.search("Mara") }
        #expect(server.routes.isEmpty)
        let code = try await client.begin()
        #expect(code.code == Fixture.code)
        #expect(code.link.absoluteString == server.root + "/connect/device#code=KTR-6Z8")
        #expect(!String(reflecting: code).contains(Fixture.device))
        let key = try await client.finish(code)
        #expect(!String(reflecting: key).contains(Fixture.bearer))
        #expect(server.polls == [5, 5, 10])
        await #expect(throws: Failure.expired) { try await client.finish(code) }
        let restored = try server.make(address: server.root)
        try await restored.restore(key)
        let count = server.routes.count
        let other = LibraryScope(connectionID: server.scope.connectionID, profileID: UUID())
        for different in [try server.make(scope: other), try server.make(username: "Lina"),
                          try server.make(address: server.root + "/second")] {
            await #expect(throws: Failure.wrongAccount) { try await different.restore(key) }
        }
        client.cancel()
        await #expect(throws: CancellationError.self) { try await client.popularAlbums() }
        #expect(server.routes.count == count)
    }

    @Test func blocksUnsafeGrantsAndSupersededCodes() async throws {
        let server = CatalogueServer { _, route in
            route == "auth/app-connect/device" ? Fixture.grant("other.example") : nil
        }
        #expect(throws: MusicLibraryError.invalidRequest) { try server.make(address: "http://insecure.example") }
        let client = try server.make()
        await #expect(throws: Failure.address) { try await client.begin() }
        let replacement = CatalogueServer()
        let next = try replacement.make(username: "lina")
        let oldCode = try await next.begin()
        let newCode = try await next.begin()
        await #expect(throws: Failure.expired) { try await next.finish(oldCode) }
        await #expect(throws: Failure.wrongAccount) { try await next.finish(newCode) }
        #expect(!replacement.routes.contains("me"))
    }

    @Test(arguments: ["expired_token", "access_denied", "invalid_client", "invalid_grant"])
    func denialLeavesNoSession(reason: String) async throws {
        let server = CatalogueServer { _, route in
            route.hasSuffix("/token") ? .init(status: 400, body: #"{"error":"\#(reason)"}"#) : nil
        }
        let client = try server.make()
        let result: Failure = reason == "access_denied" ? .denied : reason == "invalid_client" ? .registration : .expired
        await #expect(throws: result) { try await client.finish(client.begin()) }
        await #expect(throws: Failure.reconnect) { try await client.trendingArtists() }
    }

    @Test func exactArtistOpensTheSelectedDiscographyAndEdition() async throws {
        let otherID = UUID().uuidString
        let single = UUID().uuidString
        let band = """
        {"kind":"artist","title":"Harbour Lights","place":"not_held","in_library":false,
         "musicbrainz_id":"\(Fixture.artist)","disambiguation":"Canadian rock band"}
        """
        let other = """
        {"kind":"artist","title":"Harbour Lights","place":"yours","in_library":true,
         "musicbrainz_id":"\(otherID)","disambiguation":"UK folk duo"}
        """
        let song = #"{"kind":"track","title":"Harbour Lights","in_library":false,"place":"not_held"}"#
        let row = """
        {"id":"\(Fixture.group)","title":"River","year":2026,"place":"not_held","requested":false,"in_library":false}
        """
        let server = CatalogueServer { request, route in
            if !route.hasPrefix("auth/") { #expect(request.httpMethod == "GET") }
            switch route {
            case "search":
                return .init(body: """
                {"artists":[\(other),\(band)],"top_artist":\(band),"albums":[],
                "tracks":[\(Array(repeating: song, count: 24).joined(separator: ","))],
                "artist_status":"ok","album_status":"ok","track_status":"ok"}
                """)
            case "artists/" + Fixture.artist.lowercased() + "/releases":
                let fields = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
                #expect(!fields.contains { $0.name == "q" })
                #expect(fields.contains(URLQueryItem(name: "limit", value: "48")))
                if fields.contains(URLQueryItem(name: "offset", value: "48")) {
                    return .init(body: """
                    {"albums":[],"eps":[{"id":"\(single)","title":"Wake","in_library":false,
                     "requested":true,"place":"waiting"}],"singles":[],"offset":48,"limit":48,
                     "returned_count":1,"has_more":false,"warming":true}
                    """)
                }
                #expect(fields.contains(URLQueryItem(name: "offset", value: "0")))
                return .init(body: """
                {"albums":[\(row)],"singles":[\(row)],"eps":[],"offset":0,"limit":48,
                 "returned_count":2,"has_more":true,"next_offset":48,"warming":false}
                """)
            case "artists/" + otherID.lowercased() + "/releases":
                return .init(body: """
                {"albums":[],"eps":[],"singles":[],"offset":0,"limit":48,
                 "returned_count":0,"has_more":false,"warming":false}
                """)
            case "albums/" + Fixture.group.lowercased() + "/tracks":
                return .init(body: """
                {"tracks":[{"title":"Arrival","position":1,"disc_number":1,"length":218000,"recording_id":"\(Fixture.recording)"},
                {"title":"Arrival","position":1,"disc_number":2,"release_track_id":"\(otherID)"}],
                "total_tracks":2,"selected_release_mbid":"\(Fixture.release)"}
                """)
            default: return nil
            }
        }
        let client = try await server.connected()
        let result = try await client.search(" HÄRBOUR    lights ")
        #expect(result.artistsFirst && !result.albumsFirst)
        #expect(result.artists.map(\.disambiguation) == ["Canadian rock band", "UK folk duo"])
        #expect(result.tracks.count == 24)
        let first = try #require(result.artists.first)
        let page = try await client.releases(by: first)
        #expect(page.albums.map(\.title) == ["River"])
        #expect(page.singles.isEmpty && !page.incomplete)
        let next = try await client.releases(by: first, offset: #require(page.nextOffset))
        #expect(next.singles.first?.title == "Wake")
        #expect(next.nextOffset == nil && next.incomplete)
        let different = try await client.releases(by: #require(result.artists.last))
        #expect(different.albums.isEmpty && different.singles.isEmpty)
        let album = try #require(page.albums.first)
        #expect(album.candidate == .album(edition: Fixture.group))
        let songs = try await client.tracks(on: album)
        #expect(songs.map(\.disc) == [1, 2])
        #expect(songs.first?.hit.remoteTrack?.durationSeconds == 218)
        #expect(songs.first?.hit.identity?.uuidString == Fixture.recording)
        #expect(songs.last?.hit.identity == nil)
        #expect(songs.allSatisfy { $0.hit.candidate == nil })
        await #expect(throws: Failure.invalid) { try await client.releases(by: album) }
        await #expect(throws: Failure.invalid) { try await client.tracks(on: first) }
        await #expect(throws: Failure.invalid) { try await client.releases(by: first, offset: -1) }
        let isolated = try await CatalogueServer { _, _ in nil }.connected()
        await #expect(throws: Failure.invalid) { try await isolated.releases(by: first) }
        await #expect(throws: Failure.invalid) { try await isolated.tracks(on: album) }
        #expect(server.routes.filter { $0 == "search" }.count == 1)
    }

    @Test(arguments: ["exact", "other", "duplicate"])
    func catalogueContinuationNeedsOneOccurrenceOnTheSelectedEdition(_ mode: String) async throws {
        let next = UUID().uuidString
        let server = CatalogueServer { request, route in
            if !route.hasPrefix("auth/") { #expect(request.httpMethod == "GET") }
            switch route {
            case "search":
                return .init(body: """
                {"artists":[],"tracks":[{"kind":"track","title":"Dawn","place":"not_held","in_library":false,
                "musicbrainz_id":"\(Fixture.recording)","remote_track":{"release_group_mbid":"\(Fixture.group)",
                "release_mbid":"\(Fixture.release)"}}],"albums":[],"artist_status":"ok","album_status":"ok","track_status":"ok"}
                """)
            case "albums/" + Fixture.group.lowercased() + "/tracks":
                let edition = mode == "other" ? UUID().uuidString : Fixture.release
                let second = mode == "duplicate" ? Fixture.recording : next
                return .init(body: """
                {"tracks":[{"title":"Dawn","position":1,"disc_number":1,"recording_id":"\(Fixture.recording)"},
                {"title":"Dusk","position":2,"disc_number":1,"recording_id":"\(second)"}],
                "total_tracks":2,"selected_release_mbid":"\(edition)"}
                """)
            default: return nil
            }
        }
        let client = try await server.connected()
        let result = try await client.search("Dawn")
        let song = try #require(result.tracks.first)
        let rows = try await client.continuation(of: song)
        #expect(rows.map(\.hit.title) == (mode == "exact" ? ["Dusk"] : []))
        let isolated = try await CatalogueServer { _, _ in nil }.connected()
        await #expect(throws: Failure.invalid) { try await isolated.continuation(of: song) }
    }

    @Test func missingIDDegradedSourceAndRetryRemainWithinOneAccount() async throws {
        let attempts = Mutex(0)
        let server = CatalogueServer { _, route in
            if route == "search" {
                return .init(body: """
                {"artists":[{"kind":"artist","title":"Mara","in_library":false,"place":"unknown"},
                {"kind":"artist","title":"Mara","in_library":false,"place":"unknown","musicbrainz_id":"\(Fixture.artist)"}],
                "albums":[],"tracks":[],"artist_status":"partial","album_status":"ok","track_status":"timeout"}
                """)
            }
            if route.hasSuffix("/releases") {
                if attempts.withLock({ $0 += 1; return $0 }) == 1 { return .init(status: 503) }
                return .init(body: """
                {"albums":[{"id":"\(Fixture.group)","title":"Rain","in_library":false,"requested":true,"place":"not_held"},
                {"id":"unknown","title":"Cloud","in_library":false,"requested":false,"place":"not_held"}],
                "singles":[],"eps":[],"offset":0,"limit":48,"returned_count":2,"has_more":false,
                "warming":false,"service_status":{"cover":"degraded"}}
                """)
            }
            return nil
        }
        let client = try await server.connected()
        let found = try await client.search("Mara")
        #expect(found.incomplete)
        let artist = try #require(found.artists.first)
        let missing = try #require(found.artists.last)
        #expect(artist.identity != nil && missing.identity == nil)
        await #expect(throws: Failure.invalid) { try await client.releases(by: missing) }
        #expect(attempts.withLock { $0 } == 0)
        await #expect(throws: Failure.offline) { try await client.releases(by: artist) }
        let again = try await client.releases(by: artist)
        #expect(again.incomplete && again.albums.count == 1)
        let requested = try #require(again.albums.first)
        await #expect(throws: Failure.invalid) { try await client.prepare(requested) }
        client.cancel()
        await #expect(throws: CancellationError.self) { try await client.releases(by: artist) }
        #expect(attempts.withLock { $0 } == 2)
    }

    @Test(arguments: ["ranked", "disabled", "missing", "malformed", "outage", "denied", "expired", "slow"])
    func onlyKnownAlbumsChangeOrderOnTheFirstArtistPage(_ mode: String) async throws {
        let first = UUID().uuidString
        let second = UUID().uuidString
        let single = UUID().uuidString
        let another = UUID().uuidString
        let routeBase = "artists/" + Fixture.artist.lowercased()
        let server = CatalogueServer { request, route in
            switch route {
            case "home/trending/artists":
                return .init(body: """
                {"items":[{"name":"Harbour Lights","in_library":false,"musicbrainz_id":"\(Fixture.artist)"}]}
                """)
            case routeBase + "/releases":
                if request.url?.query?.contains("offset=48") == true {
                    return .init(body: """
                    {"albums":[
                    {"id":"\(another)","title":"Dawn","place":"yours","in_library":true,"requested":false},
                    {"id":"\(Fixture.release)","title":"Night","place":"yours","in_library":true,"requested":false}],
                    "eps":[],"singles":[],"offset":48,"limit":48,"returned_count":2,"has_more":false,"warming":false}
                    """)
                }
                return .init(body: """
                {"albums":[
                {"id":"\(first)","title":"In Oslo","place":"yours","in_library":true,"requested":false},
                {"id":"\(second)","title":"Outer Bay","place":"waiting","in_library":false,"requested":true},
                {"id":"\(Fixture.group)","title":"Night Windows","place":"not_held","in_library":false,"requested":false}],
                "eps":[{"id":"\(single)","title":"Saltwater","place":"yours","in_library":true,"requested":false}],
                "singles":[],"offset":0,"limit":48,"returned_count":4,"has_more":true,"next_offset":48,"warming":false}
                """)
            case routeBase + "/top-albums":
                #expect(request.httpMethod == "GET")
                #expect(request.url?.query == "count=24")
                switch mode {
                case "missing": return .init(status: 404)
                case "denied": return .init(status: 403)
                case "outage": return .init(status: 503)
                case "expired": return .init(status: 401)
                case "malformed": return .init(body: "{")
                case "slow": return .init(stall: true)
                default:
                    return .init(body: """
                    {"configured":\(mode != "disabled"),"albums":[
                    {"artist_id":"\(another)","musicbrainz_id":"\(second)"},
                    {"musicbrainz_id":"\(Fixture.release)"},{"musicbrainz_id":"\(single)"},{"title":"In Oslo"},
                    {"artist_id":"\(Fixture.artist)","musicbrainz_id":"\(Fixture.group.lowercased())",
                     "title":"Wrong title","requested":true,"in_library":true,"place":"yours"},
                    {"musicbrainz_id":"\(Fixture.group)"}]}
                    """)
                }
            default: return nil
            }
        }
        let client = try await server.connected()
        let artists = try await client.trendingArtists()
        let band = try #require(artists.first)
        if mode == "expired" {
            await #expect(throws: Failure.reconnect) { try await client.releases(by: band) }
            return
        }
        let page = try await client.releases(by: band)
        let expected = mode == "ranked" ? ["Night Windows", "In Oslo", "Outer Bay"] : ["In Oslo", "Outer Bay", "Night Windows"]
        #expect(page.albums.map(\.title) == expected)
        #expect(page.albums.compactMap(\.candidate) == [.album(edition: Fixture.group)])
        #expect(page.albums.filter { $0.requested == true }.map(\.title) == ["Outer Bay"])
        #expect(page.singles.map(\.title) == ["Saltwater"])
        #expect(!page.incomplete)
        let more = try await client.releases(by: band, offset: #require(page.nextOffset))
        #expect(more.albums.map(\.title) == ["Dawn", "Night"])
        #expect(server.routes.filter { $0 == routeBase + "/top-albums" }.count == 1)
    }

    @Test func malformedDiscographyCannotLoopOrInventARelease() async throws {
        let server = CatalogueServer { _, route in
            if route == "home/trending/artists" {
                return .init(body: """
                {"items":[{"name":"Mara","in_library":false,"musicbrainz_id":"\(Fixture.artist)"}]}
                """)
            }
            if route.hasSuffix("/releases") {
                return .init(body: """
                {"albums":[],"singles":[],"eps":[],"offset":0,"limit":48,"returned_count":0,
                "next_offset":0,"has_more":true,"warming":false}
                """)
            }
            return nil
        }
        let client = try await server.connected()
        let artists = try await client.trendingArtists()
        let artist = try #require(artists.first)
        await #expect(throws: Failure.invalid) { try await client.releases(by: artist) }
    }

    @Test func browsingCoalescesQueriesAndFreshChecksBypassResults() async throws {
        let server = CatalogueServer { _, route in
            guard route == "search" else { return nil }
            return .init(body: """
            {"artists":[],"tracks":[],"albums":[],"artist_status":"ok","album_status":"ok","track_status":"ok"}
            """)
        }
        let client = try await server.connected()
        async let left = client.browseSearch(" Dawn ")
        async let right = client.browseSearch("Dawn")
        _ = try await (left, right)
        _ = try await client.browseSearch("Dawn")
        #expect(server.routes.filter { $0 == "search" }.count == 1)
        _ = try await client.search("Dawn")
        #expect(server.routes.filter { $0 == "search" }.count == 2)
        client.cancel()
        await #expect(throws: CancellationError.self) { try await client.browseSearch("Dawn") }
    }

    @Test func catalogueIsReadOnlyAndNeverFollowsArtworkURLs() async throws {
        let server = CatalogueServer { request, route in
            if !route.hasPrefix("auth/") { #expect(request.httpMethod == "GET") }
            switch route {
            case "search":
                let fields = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
                #expect(fields.contains(URLQueryItem(name: "q", value: "Fähre + Mara & Vera")))
                #expect(fields.contains(URLQueryItem(name: "scope", value: "all")))
                return .init(body: """
                {"artists":[],"tracks":[{"kind":"track","title":"Fähre","artist":"Mara","in_library":false,
                "place":"not_held","musicbrainz_id":"\(Fixture.recording)","remote_track":{
                "album_title":"River","release_group_mbid":"\(Fixture.group)","release_mbid":"\(Fixture.release)"}}],
                "albums":[],"artist_status":"ok","album_status":"ok","track_status":"partial"}
                """)
            case "home/popular/albums":
                return .init(body: """
                {"items":[{"title":"River","artist_name":"Mara","year":2026,"in_library":false,
                "musicbrainz_id":"\(Fixture.group)","cover_url":"https://other.example/image","requested":false}]}
                """)
            case "home/trending/artists":
                return .init(body: """
                {"items":[{"name":"Mara","in_library":false,"musicbrainz_id":"\(Fixture.artist)"}]}
                """)
            case "covers/release-group/" + Fixture.group.lowercased(),
                 "covers/artist/" + Fixture.artist.lowercased(): return .init(type: "image/png", body: "bytes")
            default: return nil
            }
        }
        let client = try await server.connected()
        let results = try await client.search(" Fähre + Mara & Vera  ")
        #expect(results.incomplete)
        let albums = try await client.popularAlbums()
        let artists = try await client.trendingArtists()
        #expect(albums.first?.candidate == nil)
        #expect(results.tracks.first?.remoteTrack?.albumTitle == "River")
        for hit in results.tracks + albums + artists {
            let bytes = try await client.artwork(for: hit)
            #expect(bytes == Data("bytes".utf8))
        }
        #expect(server.routes.filter { $0.hasPrefix("covers/release-group/") }.count == 1)
        #expect(server.routes.count == 8)
        _ = try await client.browseSearch("Fähre + Mara & Vera")
        _ = try await client.browseSearch("Fähre + Mara & Vera")
        #expect(server.routes.filter { $0 == "search" }.count == 3) // partial replies are never cached
    }

    @Test(arguments: [302, 401, 403, 404, 429, 503, 200])
    func mapsCatalogueErrorsWithoutLeakingTheQuery(status: Int) async throws {
        let server = CatalogueServer { _, route in
            route == "search" ? .init(status: status, body: "private") : nil
        }
        let client = try await server.connected()
        let error = [401: Failure.reconnect, 403: .denied, 404: .unavailable, 429: .limited, 503: .offline][status] ?? .invalid
        await #expect(throws: error) { try await client.search("private") }
    }
}
#endif
