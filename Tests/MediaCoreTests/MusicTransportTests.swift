// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation
import Testing
@testable import MediaCore

/// Intercepts only the test client's private session. No upstream sockets
/// or credentials are required. The player reads the real loopback lease.
private final class MusicFixture: URLProtocol, @unchecked Sendable {
    static let key = UUID().uuidString + "+&"
    static let password = UUID().uuidString
    // MPEG-1 Layer III, 48 kHz. Zero granules encode silence.
    static let frame = Data([0xff, 0xfb, 0xd4, 0x00]) + Data(count: 764)
    static let bytes = frame + frame + frame

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let method = url.deletingPathExtension().lastPathComponent
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        func field(_ key: String) -> String? { query.first { $0.name == key }?.value }
        func send(_ status: Int, _ type: String, _ data: Data, headers: [String: String] = [:]) {
            var fields = headers
            fields["Content-Type"] = type
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: fields)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
        func json(_ data: String) { send(200, "application/json", Data(data.utf8)) }
        guard url.host() == "music.example", field("p") == nil, !url.absoluteString.contains(Self.password),
              field("c") == "Kater", request.httpMethod == "GET" else {
            send(403, "text/plain", Data())
            return
        }
        if method == "getOpenSubsonicExtensions" {
            guard field("u") == nil, field("apiKey") == nil, field("t") == nil, field("s") == nil else {
                send(401, "text/plain", Data())
                return
            }
            json(#"{"subsonic-response":{"status":"ok","openSubsonicExtensions":[{"name":"apiKeyAuthentication","versions":[1]}]}}"#)
            return
        }
        if let key = field("apiKey") {
            guard key == Self.key, field("s") == nil, field("u") == nil, field("t") == nil else {
                send(401, "text/plain", Data())
                return
            }
        } else {
            guard let salt = field("s"), salt.count >= 6, field("u") == "Mára + Vale",
                  field("t") == lowercaseHex(Array(Insecure.MD5.hash(data: Data((Self.password + salt).utf8)))) else {
                send(401, "text/plain", Data())
                return
            }
        }
        switch method {
        case "ping":
            json(#"{"subsonic-response":{"status":"ok"}}"#)
        case "getAlbum" where field("id") == "double":
            json("""
                {"subsonic-response":{"status":"ok","album":{"id":"double","name":"Flut","songCount":6,"explicitStatus":"explicit","song":[
                    {"id":"1","title":"Fähre","artist":"Mara","discNumber":1,"track":1,"explicitStatus":"explicit"},
                    {"id":"2","title":"Fähre","artist":"Mara","discNumber":1,"track":2,"explicitStatus":"clean"},
                    {"id":"3","title":"Fluss","artist":"Elin","discNumber":2,"track":1,"explicitStatus":""},
                    {"id":"4","title":"Meer","artist":"Elin","discNumber":2,"track":2,"explicitStatus":"unknown"},
                    {"id":"5","title":"Land","artist":"Elin","discNumber":2,"track":3}
                ]}}}
                """)
        case "getAlbum":
            json(#"{"subsonic-response":{"status":"ok","album":{"id":"a","name":"Flut","song":[{"id":"7","title":"Fähre","suffix":"mp3","size":128}]}}}"#)
        case "getCoverArt":
            switch field("id") {
            case "cover": send(200, "image/png", Data([137, 80, 78, 71]))
            case "unauthorised": send(401, "application/json", Data())
            case "denied": send(403, "image/png", Data())
            case "busy": send(429, "text/plain", Data())
            case "expired": json(#"{"subsonic-response":{"status":"failed","error":{"code":44}}}"#)
            case "redirect": send(302, "text/plain", Data(), headers: ["Location": "https://other.example/"])
            case "oversize": send(200, "image/png", Data(count: HTTP.artworkLimit + 1))
            case "timeout":
                client?.urlProtocol(self, didFailWithError: URLError(.timedOut, userInfo: [NSURLErrorKey: url]))
            case "pending": break
            default: send(200, "text/html", Data("Login".utf8))
            }
        case "stream":
            if field("id") == "revoked" {
                let xml = #"<subsonic-response status="failed"><error code="40"/></subsonic-response>"#
                send(200, "text/xml", Data(xml.utf8))
                return
            }
            if field("format") == nil, field("maxBitRate") == nil {
                if field("id") == "original" {
                    send(206, "audio/flac", Data("fLaC".utf8), headers: ["Content-Range": "bytes 0-3/4"])
                } else {
                    let frame = Data([0xff, 0xfb, 0xe4, 0x00]) + Data(count: 956)
                    send(200, "audio/mpeg", frame + frame)
                }
                return
            }
            guard field("format") == "mp3", ["192", "256"].contains(field("maxBitRate") ?? ""),
                  request.value(forHTTPHeaderField: "Range") == "bytes=0-",
                  request.value(forHTTPHeaderField: "Accept") == "audio/mpeg" else {
                send(403, "text/plain", Data())
                return
            }
            switch field("id") {
            case "pending": return
            case "redirect": send(302, "text/plain", Data(), headers: ["Location": "https://other.example/"])
            case "uncapped": send(200, "audio/mpeg", Data([0xff, 0xfb, 0xe4, 0x00]) + Data(count: 956))
            case "disabled": send(200, "audio/flac", Data("fLaC".utf8))
            case "disguised": send(200, "audio/mpeg", Data("fLaC".utf8) + Data(count: 512))
            case "progressive":
                send(200, "audio/mpeg", Self.bytes, headers: ["Accept-Ranges": "none"])
            default:
                let start = field("id") == "wrong" ? 1 : 0
                let length = Self.bytes.count
                send(206, "audio/mpeg", Self.bytes, headers: ["Content-Range": "bytes \(start)-\(length - 1)/\(length)"])
            }
        default: send(404, "text/plain", Data())
        }
    }
}

struct MusicTransportTests {
    private func provider(_ service: MusicService = .navidrome, limit: Int? = 256) throws -> OpenSubsonic {
        let configuration = HTTP.privateConfiguration()
        configuration.protocolClasses = [MusicFixture.self]
        let credential: MusicCredential = service == .droppedNeedle
            ? .password(username: "Mára + Vale", password: MusicFixture.password) : .apiKey(MusicFixture.key)
        let scope = LibraryScope(connectionID: UUID(), profileID: UUID())
        let root = try OpenSubsonic.address("https://music.example/vault/", service: service)
        let transport = try MusicTransport(scope: scope, root: root, credential: credential, configuration: configuration)
        return OpenSubsonic(scope: scope, root: root, transport: transport, streamLimit: limit)
    }

    @Test func musicEndpointAndSignInRestrictions() throws {
        for url in ["https://music.example/vault", "https://music.example/vault/",
                    "https://music.example/vault/subsonic", "https://music.example/vault/subsonic/",
                    "https://music.example/vault/subsonic/rest", "https://music.example/vault/subsonic/rest/"] {
            #expect(try OpenSubsonic.address(url, service: .droppedNeedle).path == "/vault/subsonic")
            #expect(try OpenSubsonic.address(url, service: .navidrome).path == URL(string: url)?.path)
        }
        for prefix in ["", "/rest", "/music%20library/zone", "/nested/rest"] {
            let base = "https://music.example" + prefix
            let root = try OpenSubsonic.address(base, service: .droppedNeedle)
            let endpoint = try OpenSubsonic.address(base + "/subsonic/rest/", service: .droppedNeedle)
            #expect(root.path == URL(string: base + "/subsonic")?.path)
            #expect(endpoint.path == root.path)
        }
        for url in ["http://music.example", "https://name@music.example", "https://music.example/a/../b",
                    "https://music.example/base?query=1", "https://music.example/#fragment"] {
            #expect(throws: MusicLibraryError.invalidRequest) { try OpenSubsonic.address(url, service: .navidrome) }
        }
        for host in ["127.0.0.1", "[::1]"] {
            #expect(try OpenSubsonic.address("http://" + host + "/base", service: .navidrome).path == "/base")
        }
        let scope = LibraryScope(connectionID: UUID())
        for credential in [MusicCredential.apiKey(""), .password(username: "", password: MusicFixture.password)] {
            #expect(throws: MusicLibraryError.invalidRequest) {
                try OpenSubsonic(scope: scope, service: .navidrome, address: "https://music.example", credential: credential)
            }
        }
        #expect(!String(reflecting: MusicCredential.apiKey(MusicFixture.key)).contains(MusicFixture.key))
    }

    @Test(arguments: MusicService.allCases)
    func authenticatedReadsStayBehindTheLease(_ service: MusicService) async throws {
        let provider = try provider(service)
        defer { provider.cancel() }
        #expect(try await provider.extensions().first?.name == "apiKeyAuthentication")
        try await provider.ping()
        let album = MusicID(scope: provider.scope, kind: .album, value: "a")
        let track = try #require(await provider.tracks(in: album).first)
        #expect(track.size == 128 && track.suffix == "mp3")
        let encoded = try JSONEncoder().encode(track)
        let text = String(decoding: encoded, as: UTF8.self)
        #expect(!text.contains(MusicFixture.password) && !text.contains(MusicFixture.key) && !text.contains("music.example"))
        let decoded = try JSONDecoder().decode(MusicTrack.self, from: encoded)
        #expect(decoded.id == track.id)
        let cover = MusicID(scope: provider.scope, kind: .artwork, value: "cover")
        #expect(try await provider.artwork(cover) == Data([137, 80, 78, 71]))
        let stream = try await provider.stream(decoded)
        defer { withExtendedLifetime(stream) {} }
        #expect(stream.url.host() == "127.0.0.1" && stream.url.query == nil)
        var range = URLRequest(url: stream.url)
        range.setValue("bytes=11-21", forHTTPHeaderField: "Range")
        let (data, response) = try await HTTP.session.data(for: range)
        #expect((response as? HTTPURLResponse)?.statusCode == 206)
        #expect(data == MusicFixture.bytes.subdata(in: 11..<22))
    }

    @Test(arguments: MusicService.allCases)
    func partialCompilationPreservesDiscsAndKnownRatings(_ service: MusicService) async throws {
        let client = try provider(service)
        defer { client.cancel() }
        let album = MusicID(scope: client.scope, kind: .album, value: "double")
        let contents = try await client.albumContents(album)
        #expect(contents.incomplete && contents.rating == .explicit)
        #expect(contents.tracks.map(\.rating) == [.explicit, .clean, nil, nil, nil])
        #expect(contents.tracks.map(\.disc) == [1, 1, 2, 2, 2])
        #expect(contents.tracks.map(\.number) == [1, 2, 1, 2, 3])
        #expect(contents.tracks.map(\.artist) == ["Mara", "Mara", "Elin", "Elin", "Elin"])
        #expect(contents.tracks.map(\.id.value) == ["1", "2", "3", "4", "5"])

        var queue = MusicQueue()
        queue.start(contents.tracks, at: 0)
        #expect(queue.current?.track.id.value == "1")
        queue.start(contents.tracks, at: 2)
        #expect(queue.current?.track.id.value == "3")
        #expect(queue.upcoming.map(\.track.id.value) == ["4", "5"])
        queue.start(contents.tracks, at: 0, shuffle: true)
        #expect(queue.shuffled && queue.index == 0)
        #expect(queue.order.map(\.track.id.value).sorted() == ["1", "2", "3", "4", "5"])
        queue.toggleShuffle()
        #expect(queue.order.map(\.track.id) == contents.tracks.map(\.id))
    }

    @Test(arguments: MusicService.allCases)
    func progressiveAudioRejectsSilentFallbacks(_ service: MusicService) async throws {
        let client = try provider(service)
        defer { client.cancel() }
        func song(_ name: String) -> MusicID { MusicID(scope: client.scope, kind: .track, value: name) }
        let stream = try await client.stream(song("progressive"))
        defer { withExtendedLifetime(stream) {} }
        let (data, _) = try await HTTP.session.data(from: stream.url)
        #expect(data == MusicFixture.bytes)
        for id in ["uncapped", "disabled", "disguised"] {
            await #expect(throws: MusicLibraryError.incompatible) { try await client.stream(song(id)) }
        }
        await #expect(throws: MusicLibraryError.invalidResponse) { try await client.stream(song("redirect")) }
        let pending = song("pending")
        let opening = Task { try await client.stream(pending) }
        try await Task.sleep(for: .milliseconds(50))
        opening.cancel()
        await #expect(throws: CancellationError.self) { try await opening.value }
    }

    @Test func firstTrackPreparationRemainsReaderAndTrackBound() async throws {
        let client = try provider()
        defer { client.cancel() }
        let song = MusicTrack(id: MusicID(scope: client.scope, kind: .track, value: "7"), title: "Dawn")
        let stream = try await client.prepareFirst(song)
        defer { withExtendedLifetime(stream) {} }
        #expect(stream.matches(song, readerID: client.readerID))
        #expect(!stream.matches(song, readerID: UUID()))
        var external = song
        external.catalogueOnly = true
        await #expect(throws: MusicLibraryError.invalidRequest) { try await client.prepareFirst(external) }
        let (data, _) = try await HTTP.session.data(from: stream.url)
        #expect(data == MusicFixture.bytes)
    }

    @Test(arguments: MusicService.allCases)
    func serverDecidesQualityWithoutAPreference(_ service: MusicService) async throws {
        let client = try provider(service, limit: nil)
        defer { client.cancel() }
        for (name, ext, size) in [("original", "flac", 4), ("high", "mp3", 1920)] {
            let stream = try await client.stream(MusicID(scope: client.scope, kind: .track, value: name))
            defer { withExtendedLifetime(stream) {} }
            #expect(stream.url.pathExtension == ext)
            let (data, _) = try await HTTP.session.data(from: stream.url)
            #expect(data.count == size)
        }
        let limited = try provider(service, limit: 192)
        defer { limited.cancel() }
        let song = MusicID(scope: limited.scope, kind: .track, value: "progressive")
        #expect(try limited.streamRequest(song).url?.query?.contains("maxBitRate=192") == true)
        await #expect(throws: MusicLibraryError.incompatible) { try await limited.stream(song) }
    }

    @Test func incrementalFramesVerifyEveryRateAndRejectTruncation() throws {
        let header = Data([73, 68, 51, 4, 0, 0, 0, 0, 0, 0])
        let first = header + MusicFixture.frame
        let valid = first + MusicFixture.frame
        var frames = MusicFrames(limit: 256)
        for part in [header.prefix(3), first, valid.dropLast()] {
            try frames.scan(part, base: 0, final: false)
            #expect(frames.verified == 0)
        }
        try frames.scan(valid, base: 0, final: false)
        #expect(frames.verified == valid.count)
        let uncapped = Data([0xff, 0xfb, 0xe4, 0x00]) + Data(count: 956)
        #expect(throws: MusicLibraryError.incompatible) {
            try frames.scan(uncapped, base: valid.count, final: false)
        }
        #expect(frames.verified == valid.count)
        var truncated = MusicFrames(limit: 256)
        #expect(throws: MusicLibraryError.invalidResponse) {
            try truncated.scan(valid + MusicFixture.frame.prefix(10), base: 0, final: true)
        }
        var oversized = MusicFrames(limit: 256)
        #expect(throws: MusicLibraryError.invalidResponse) {
            try oversized.scan(header.prefix(6) + Data([3, 0, 0, 0]), base: 0, final: false)
        }
    }

    @Test func refusesFailuresBeforePublishingImagesOrPlayback() async throws {
        let provider = try provider()
        defer { provider.cancel() }
        let cases: [String: MusicLibraryError] = ["redirect": .invalidResponse, "denied": .forbidden,
            "unauthorised": .reauthenticate, "expired": .reauthenticate, "oversize": .invalidResponse, "timeout": .timeout, "html": .invalidResponse]
        for (value, expected) in cases {
            let id = MusicID(scope: provider.scope, kind: .artwork, value: value)
            await #expect(throws: expected) { try await provider.artwork(id) }
        }
        let wrong = MusicID(scope: provider.scope, kind: .track, value: "wrong")
        await #expect(throws: MusicLibraryError.invalidResponse) { try await provider.stream(wrong) }
        let expired = MusicID(scope: provider.scope, kind: .track, value: "revoked")
        await #expect(throws: MusicLibraryError.reauthenticate) { try await provider.stream(expired) }
        let busy = MusicID(scope: provider.scope, kind: .artwork, value: "busy")
        await #expect(throws: MusicLibraryError.rateLimited) { try await provider.artwork(busy) }
        await #expect(throws: MusicLibraryError.rateLimited) { try await provider.ping() }
        let other = try self.provider()
        try await other.ping()
    }

    @Test func artworkLinksCannotBecomePersistentIDs() async throws {
        let scope = LibraryScope(connectionID: UUID())
        let provider = try OpenSubsonic(scope: scope, root: URL(string: "https://music.example")!) { _ in
            let json = #"""
            {"subsonic-response":{"status":"ok","albumList2":{"album":[
            {"id":"a","name":"Flut","coverArt":"https://other.example/cover"},
            {"id":"b","name":"Ebbe","coverArt":"/image?expires=1"},
            {"id":"c","name":"Abend","coverArt":"https%3A%2F%2Fother.example"}
            ]}}}
            """#
            return .init(status: 200, data: Data(json.utf8))
        }
        let albums = try await provider.albums(offset: 0, limit: 3)
        #expect(albums.count == 3 && albums.allSatisfy { $0.artwork == nil })
        let id = MusicID(scope: scope, kind: .artwork, value: "//other.example/cover")
        #expect(throws: MusicLibraryError.invalidRequest) { try provider.artworkRequest(id) }
    }

    @Test func transportRejectsDifferentOriginsAndServicePaths() async throws {
        let provider = try provider()
        let transport = try #require(provider.transport)
        for address in ["https://other.example/vault/rest/ping.view", "https://music.example/other/rest/ping.view",
                        "https://music.example/vault/rest/star.view", "http://music.example/vault/rest/ping.view"] {
            let input = URLRequest(url: try #require(URL(string: address)))
            await #expect(throws: MusicLibraryError.invalidRequest) { try await transport.metadata(input) }
        }
        try await provider.ping()
    }

    @Test func cancellingOneTaskOrTheWholeAccount() async throws {
        let provider = try provider()
        let id = MusicID(scope: provider.scope, kind: .artwork, value: "pending")
        let first = Task { try await provider.artwork(id) }
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        try await provider.ping()
        let pending = MusicID(scope: provider.scope, kind: .track, value: "pending")
        let stream = Task { try await provider.stream(pending) }
        let reads = (0..<8).map { _ in Task { try await provider.artwork(id) } }
        try await Task.sleep(for: .milliseconds(50))
        provider.cancel()
        await #expect(throws: CancellationError.self) { try await stream.value }
        for read in reads {
            await #expect(throws: CancellationError.self) { try await read.value }
        }
        await #expect(throws: CancellationError.self) { try await provider.ping() }
    }
}
