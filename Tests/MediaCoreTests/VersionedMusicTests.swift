// SPDX-License-Identifier: MPL-2.0
#if os(macOS) && DEBUG
import Foundation
import Testing
@testable import MediaCore

/// Opt in with the two disposable loopback servers in docs/MUSIC-PROVIDERS.md.
/// No catalogue, personal server, browser login, edits or reporting.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["KATER_MUSIC_PAIR"] != nil))
struct VersionedMusicTests {
    private let profile = UUID()

    private func client(_ service: MusicService, file: String, user: String? = "listener",
                        restricted: Bool = false) throws -> OpenSubsonic {
        let directory = try #require(ProcessInfo.processInfo.environment["KATER_MUSIC_PAIR"])
        let url = URL(filePath: directory).appending(component: file)
        let secret = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .newlines)
        let credential: MusicCredential = user.map { .password(username: $0, password: secret) } ?? .apiKey(secret)
        let scope = LibraryScope(connectionID: UUID(), profileID: restricted ? UUID() : profile)
        let root = service == .droppedNeedle ? "18962/private/music/subsonic/rest/" : "18961/private/music/"
        return try OpenSubsonic(scope: scope, service: service, address: "http://127.0.0.1:" + root, credential: credential, maxStreamKbps: 256)
    }

    private func read(_ client: OpenSubsonic, restricted: OpenSubsonic) async throws -> MusicResults {
        try await client.ping()
        try await restricted.ping()
        let albums = try await client.newestAlbums(limit: 30)
        let album = try #require(albums.first)
        #expect(albums.count == 1)
        #expect(album.name == "Über den Fluss")
        #expect(album.releaseID == UUID(uuidString: "00000000-0000-4000-8000-000400000003"))
        let artists = try await client.artists()
        #expect(artists.map(\.name) == ["Mara Vé"])
        let songs = try await client.tracks(in: album.id)
        #expect(songs.map(\.title) == ["Die Fähre", "Night Windows", "Die Fähre (Reprise)"])
        #expect(songs.map(\.disc) == [1, 1, 2])
        #expect(songs.map(\.number) == [1, 2, 1])
        let results = try await client.search("Fähre", offset: 0, limit: 25)
        #expect(Set(results.tracks.map(\.id)) == Set(songs.filter { $0.title.contains("Fähre") }.map(\.id)))
        #expect(try await restricted.newestAlbums(limit: 30).isEmpty)
        #expect(try await restricted.artists().isEmpty)
        #expect(try await restricted.search("Fähre", offset: 0, limit: 25).tracks.isEmpty)
        await #expect(throws: MusicLibraryError.invalidRequest) { try await restricted.tracks(in: album.id) }
        if let cover = album.artwork {
            #expect(try await !client.artwork(cover).isEmpty)
            await #expect(throws: MusicLibraryError.invalidRequest) { try await restricted.artwork(cover) }
        }
        for (index, song) in songs.enumerated() {
            #expect(song.musicBrainzID == UUID(uuidString: "00000000-0000-4000-8000-00020000030\(index + 1)"))
            await #expect(throws: MusicLibraryError.invalidRequest) { try await restricted.stream(song) }
            let lease = try await client.stream(song)
            let (data, response) = try await HTTP.session.data(from: lease.url)
            withExtendedLifetime(lease) {}
            #expect((response as? HTTPURLResponse)?.statusCode == 200)
            #expect(response.mimeType == "audio/mpeg")
            var frames = MusicFrames(limit: 256)
            try frames.scan(data, base: 0, final: true)
            #expect(frames.verified == data.count)
        }
        return MusicResults(artists: artists, albums: albums, tracks: songs)
    }

    @Test func sameCollectionOnBothServers() async throws {
        let dropped = try client(.droppedNeedle, file: "device")
        let nav = try client(.navidrome, file: "key", user: nil)
        let empty = try client(.droppedNeedle, file: "empty", user: "second", restricted: true)
        let separate = try client(.navidrome, file: "separate", user: "separate", restricted: true)
        defer { for account in [dropped, nav, empty, separate] { account.cancel() } }
        var matches = MusicMatches(profile: profile)
        for (library, restricted) in [(dropped, empty), (nav, separate)] {
            let refresh = matches.begin(library.scope)
            let ticket = try #require(refresh)
            let page = try await read(library, restricted: restricted)
            matches.finish(ticket, with: page)
            let refused = matches.begin(restricted.scope)
            #expect(refused == nil)
        }
        for library in [dropped, nav] {
            let rows = matches.rows(preferred: library.scope)
            #expect(rows.count == 3)
            #expect(rows.allSatisfy { $0.selected.id.scope == library.scope && $0.alternatives.count == 1 })
        }
        let lists = try await nav.playlists()
        let playlist = try #require(lists.first)
        let entries = try await nav.entries(in: playlist.id)
        #expect(entries.map(\.track.title) == ["Night Windows", "Die Fähre", "Night Windows"])
        #expect(Set(entries.map(\.id)).count == 3)
        let snapshot = try await MusicEdits(client: nav).list(playlist.id)
        #expect(snapshot.complete && !snapshot.editable)
        for list in try await separate.playlists() {
            #expect(try await separate.entries(in: list.id).isEmpty)
        }
    }

    @Test func namedLoginAndRevokedKeys() async throws {
        let login = try client(.navidrome, file: "login")
        let revoked = try client(.navidrome, file: "old-key", user: nil)
        let expired = try client(.droppedNeedle, file: "old-device")
        defer { for account in [login, revoked, expired] { account.cancel() } }
        await #expect(throws: MusicLibraryError.reauthenticate) { try await revoked.ping() }
        await #expect(throws: MusicLibraryError.reauthenticate) { try await expired.ping() }
        try await login.ping()
        #expect(try await login.newestAlbums(limit: 30).count == 1)
    }
}
#endif
