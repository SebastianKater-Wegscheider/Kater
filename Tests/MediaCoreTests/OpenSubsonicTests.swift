// SPDX-License-Identifier: MPL-2.0
import Foundation
import Testing
@testable import MediaCore

struct OpenSubsonicTests {
    enum Library: CaseIterable, Sendable {
        case droppedNeedle, navidrome

        var path: String { self == .droppedNeedle ? "/music/subsonic/" : "/library/" }
        var root: URL { URL(string: "https://music.example" + path)! }
    }

    private static func fields(_ input: URLRequest) throws -> [String: String] {
        let url = try #require(input.url)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }

    private static func ok(_ fields: String = "") -> OpenSubsonic.Reply {
        let json = #"{"subsonic-response":{"status":"ok","version":"1.16.1"\#(fields.isEmpty ? "" : "," + fields)}}"#
        return .init(status: 200, data: Data(json.utf8))
    }

    private func provider(_ library: Library, scope: LibraryScope) throws -> OpenSubsonic {
        try OpenSubsonic(scope: scope, root: library.root) { input in
            let url = try #require(input.url)
            let fields = try Self.fields(input)
            #expect(input.httpMethod == "GET")
            #expect(input.value(forHTTPHeaderField: "User-Agent") == "Kater")
            #expect(fields["c"] == "Kater")
            #expect(fields["v"] == "1.16.1")
            #expect(fields["f"] == "json")
            #expect(url.path == library.path + "rest/" + url.lastPathComponent)
            let album = #"{"id":"7","name":"Flut","artist":"Mara Vé","musicBrainzId":"909cead6-3e86-46a8-88c8-aaaf802d24cf"}"#
            let track = #"{"id":"7","title":"Fähre","albumId":"7","discNumber":2,"track":1,"coverArt":"a+b"}"#
            switch url.lastPathComponent {
            case "ping.view":
                #expect(fields.count == 3)
                return Self.ok()
            case "getOpenSubsonicExtensions.view":
                if library == .droppedNeedle { return .init(status: 404, data: Data()) }
                return Self.ok(#""openSubsonicExtensions":[{"name":"apiKeyAuthentication","versions":[1]}]"#)
            case "getArtists.view":
                return Self.ok(#""artists":{"index":[{"name":"M","artist":[{"id":"7","name":"Mara Vé"}]}]}"#)
            case "getArtist.view":
                #expect(fields["id"] == "7")
                return Self.ok(#""artist":{"id":"7","name":"Mara Vé","album":[\#(album)]}"#)
            case "getAlbumList2.view":
                if fields["type"] == "newest" {
                    #expect(fields["size"] == "30")
                    #expect(fields["offset"] == nil)
                } else {
                    #expect(fields["offset"] == "50")
                    #expect(fields["size"] == "25")
                    #expect(fields["type"] == "alphabeticalByName")
                }
                return Self.ok(#""albumList2":{"album":[\#(album)]}"#)
            case "getAlbum.view":
                #expect(fields["id"] == "7")
                return Self.ok(#""album":{"id":"7","name":"Flut","song":[\#(track)]}"#)
            case "search3.view":
                #expect(fields["query"] == "Fähre + 海 & ?")
                for kind in ["artist", "album", "song"] {
                    #expect(fields[kind + "Offset"] == "3")
                    #expect(fields[kind + "Count"] == "2")
                }
                return Self.ok(#""searchResult3":{"album":[\#(album)],"song":[\#(track)]}"#)
            case "getPlaylists.view":
                return Self.ok(#""playlists":{"playlist":[{"id":"7","name":"Water","songCount":3,"coverArt":"mix"}]}"#)
            case "getPlaylist.view":
                #expect(fields["id"] == "7")
                return Self.ok(#""playlist":{"id":"7","name":"Water","entry":[\#(track),\#(track)]}"#)
            default:
                Issue.record("Unexpected library operation")
                throw CancellationError()
            }
        }
    }

    @Test(arguments: Library.allCases)
    func readOnlyLibrary(_ library: Library) async throws {
        let scope = LibraryScope(connectionID: UUID(), profileID: UUID())
        let client = try provider(library, scope: scope)
        try await client.ping()
        let advertised = try await client.extensions()
        #expect(advertised == (library == .droppedNeedle ? [] : [.init(name: "apiKeyAuthentication", versions: [1])]))
        let artist = try #require(await client.artists().first)
        let album = try #require(await client.albums(offset: 50, limit: 25).first)
        #expect(try await client.albums(by: artist.id).first?.id == album.id)
        #expect(try await client.newestAlbums(limit: 30).first?.id == album.id)
        #expect(artist.name == "Mara Vé")
        #expect(artist.id != album.id)
        #expect(album.releaseID == UUID(uuidString: "909cead6-3e86-46a8-88c8-aaaf802d24cf"))
        let track = try #require(await client.tracks(in: album.id).first)
        #expect(track.album == album.id)
        #expect(track.id.scope == scope)
        #expect(track.id != album.id)
        #expect(track.title == "Fähre")
        #expect(track.seconds == nil && track.artist == nil)
        #expect(track.disc == 2 && track.number == 1)
        let results = try await client.search("Fähre + 海 & ?", offset: 3, limit: 2)
        #expect(results.artists.isEmpty)
        #expect(results.albums.first?.id == album.id)
        #expect(results.tracks.first?.id == track.id)
        let playlist = try #require(await client.playlists().first)
        let entries = try await client.entries(in: playlist.id)
        #expect(playlist.reportedCount == 3)
        #expect(playlist.artwork == MusicID(scope: scope, kind: .artwork, value: "mix"))
        #expect(entries.map(\.track.id) == [track.id, track.id])
        #expect(entries.map(\.id.index) == [0, 1])
        let cover = try client.artworkRequest(#require(track.artwork))
        #expect(cover.url?.path == library.path + "rest/getCoverArt.view")
        #expect(try Self.fields(cover)["id"] == "a+b")
        let stream = try client.streamRequest(track.id)
        #expect(stream.url?.path == library.path + "rest/stream.view")
        #expect(try Self.fields(stream) == ["id": "7", "format": "mp3", "maxBitRate": "256", "c": "Kater", "v": "1.16.1", "f": "json"])
    }

    @Test func rejectsInvalidRootsAndAllowsEmptyLibraries() async throws {
        let scope = LibraryScope(connectionID: UUID())
        for address in ["file:///library", "https://member@music.example", "https://music.example/?page=1",
                        "https://music.example/#folder", "https://music.example/proxy/../other"] {
            let url = try #require(URL(string: address))
            #expect(throws: MusicLibraryError.invalidRequest) {
                try OpenSubsonic(scope: scope, root: url) { _ in Self.ok() }
            }
        }
        let client = try OpenSubsonic(scope: scope, root: Library.navidrome.root) { _ in
            Self.ok(#""artists":{}"#)
        }
        #expect(try await client.artists().isEmpty)
    }

    @Test func refusesMisroutedReads() async throws {
        let original = LibraryScope(connectionID: UUID(), profileID: UUID())
        let results = try await provider(.navidrome, scope: original).search("Fähre + 海 & ?", offset: 3, limit: 2)
        let album = try #require(results.albums.first)
        let track = try #require(results.tracks.first)
        let artwork = try #require(track.artwork)
        for scope in [LibraryScope(connectionID: original.connectionID, profileID: UUID()),
                      LibraryScope(connectionID: UUID(), profileID: original.profileID)] {
            let client = try OpenSubsonic(scope: scope, root: Library.navidrome.root) { _ in
                Issue.record("Cross-account read")
                return Self.ok()
            }
            #expect(throws: MusicLibraryError.invalidRequest) { try client.streamRequest(track.id) }
            #expect(throws: MusicLibraryError.invalidRequest) { try client.artworkRequest(artwork) }
            await #expect(throws: MusicLibraryError.invalidRequest) { try await client.tracks(in: album.id) }
        }
        let client = try provider(.navidrome, scope: original)
        #expect(throws: MusicLibraryError.invalidRequest) { try client.streamRequest(album.id) }
        await #expect(throws: MusicLibraryError.invalidRequest) { try await client.albums(offset: -1, limit: 10) }
        await #expect(throws: MusicLibraryError.invalidRequest) { try await client.search("", offset: 1, limit: 501) }
    }

    @Test func failuresAreTypedAndNeverExposeResponseMessages() async throws {
        let scope = LibraryScope(connectionID: UUID())
        let http: [Int: MusicLibraryError] = [401: .reauthenticate, 403: .forbidden, 404: .missing, 429: .rateLimited,
                                             502: .server, 302: .invalidResponse]
        for (status, expected) in http {
            let client = try OpenSubsonic(scope: scope, root: Library.navidrome.root) { _ in
                .init(status: status, data: Self.ok().data)
            }
            await #expect(throws: expected) { try await client.ping() }
        }
        let errors: [Int: MusicLibraryError] = [40: .reauthenticate, 44: .reauthenticate, 41: .incompatible,
                                               50: .forbidden, 70: .missing, 0: .server]
        for (code, expected) in errors {
            let client = try OpenSubsonic(scope: scope, root: Library.navidrome.root) { _ in
                let json = #"{"subsonic-response":{"status":"failed","error":{"code":\#(code),"message":"private"}}}"#
                return .init(status: 200, data: Data(json.utf8))
            }
            await #expect(throws: expected) { try await client.ping() }
        }
        for code in [URLError.timedOut, .notConnectedToInternet] {
            let client = try OpenSubsonic(scope: scope, root: Library.navidrome.root) { _ in throw URLError(code) }
            let expected: MusicLibraryError = code == .timedOut ? .timeout : .offline
            await #expect(throws: expected) { try await client.ping() }
        }
    }

    @Test func disabledMusicAccessIsDistinctFromBadCredentialsAndServerErrors() async throws {
        let scope = LibraryScope(connectionID: UUID())
        let disabled = "The Subsonic API is disabled on this server."
        let cases: [(String, Int, String, MusicLibraryError)] = [
            ("DroppedNeedle", 0, disabled, .musicAppsDisabled),
            ("DroppedNeedle", 0, "Other failure", .server),
            ("DroppedNeedle", 40, disabled, .reauthenticate),
            ("Navidrome", 0, disabled, .server)
        ]
        for (service, code, message, expected) in cases {
            let client = try OpenSubsonic(scope: scope, root: Library.droppedNeedle.root) { _ in
                let json = """
                {"subsonic-response":{"status":"failed","type":"\(service)",
                  "error":{"code":\(code),"message":"\(message)"}}}
                """
                return .init(status: 200, data: Data(json.utf8))
            }
            await #expect(throws: expected) { try await client.ping() }
        }
    }

    @Test func rejectsInvalidRepliesAndDropsLateResponses() async throws {
        let scope = LibraryScope(connectionID: UUID())
        let id = MusicID(scope: scope, kind: .album, value: "7")
        for reply in [OpenSubsonic.Reply(status: 200, data: Data("bad".utf8)), Self.ok(),
                      Self.ok(#""album":{"id":"8","name":"Other"}"#)] {
            let client = try OpenSubsonic(scope: scope, root: Library.navidrome.root) { _ in reply }
            await #expect(throws: MusicLibraryError.invalidResponse) { try await client.tracks(in: id) }
        }
        let client = try OpenSubsonic(scope: scope, root: Library.navidrome.root) { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return Self.ok(#""artists":{}"#)
        }
        let task = Task { try await client.artists() }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
