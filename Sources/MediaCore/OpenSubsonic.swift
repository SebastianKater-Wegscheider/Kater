// SPDX-License-Identifier: MPL-2.0
import Foundation

/// Shared read contract for a configured OpenSubsonic root. No default
/// transport or sign-in. Only unsigned requests leave this layer.
struct OpenSubsonic: MusicLibraryProvider {
    struct Reply: Sendable {
        let status: Int
        let data: Data
    }

    struct Extension: Decodable, Equatable, Sendable {
        let name: String
        let versions: [Int]
    }

    typealias Read = @Sendable (URLRequest) async throws -> Reply

    let scope: LibraryScope
    private let root: URL
    private let read: Read

    init(scope: LibraryScope, root: URL, read: @escaping Read) throws {
        guard (try? HTTP.address(root.absoluteString)) != nil, root.query == nil,
              !root.pathComponents.contains("..") else { throw MusicLibraryError.invalidRequest }
        self.scope = scope
        self.root = root
        self.read = read
    }

    private func request(_ method: String, _ parameters: [String: String] = [:]) throws -> URLRequest {
        var query = parameters
        query["c"] = "Kater"
        query["v"] = "1.16.1"
        query["f"] = "json"
        let url = root.appendingPathComponent("rest").appendingPathComponent(method + ".view")
        var input = try URLRequest(url: HTTP.query(url, query))
        input.setValue("Kater", forHTTPHeaderField: "User-Agent")
        return input
    }

    private func checked(_ id: MusicID, _ kind: MusicID.Kind) throws -> String {
        guard id.scope == scope, id.kind == kind, !id.value.isEmpty else { throw MusicLibraryError.invalidRequest }
        return id.value
    }

    func artworkRequest(_ artwork: MusicID) throws -> URLRequest {
        try request("getCoverArt", ["id": checked(artwork, .artwork)])
    }

    func streamRequest(_ track: MusicID) throws -> URLRequest {
        try request("stream", ["id": checked(track, .track), "format": "raw"])
    }

    private func call(_ method: String, _ parameters: [String: String] = [:]) async throws -> Response {
        try Task.checkCancellation()
        let input = try request(method, parameters)
        let reply: Reply
        do {
            reply = try await read(input)
        } catch {
            try Task.checkCancellation()
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            if (error as? URLError)?.code == .timedOut { throw MusicLibraryError.timeout }
            throw MusicLibraryError.offline
        }
        try Task.checkCancellation()
        switch reply.status {
        case 200: break
        case 401: throw MusicLibraryError.reauthenticate
        case 403: throw MusicLibraryError.forbidden
        case 404, 410: throw MusicLibraryError.missing
        case 429: throw MusicLibraryError.rateLimited
        case 501 where method == "getOpenSubsonicExtensions": throw MusicLibraryError.missing
        case 500...599: throw MusicLibraryError.server
        default: throw MusicLibraryError.invalidResponse
        }
        guard reply.data.count <= HTTP.pageLimit,
              let response = try? JSONDecoder().decode(Envelope.self, from: reply.data).response
        else { throw MusicLibraryError.invalidResponse }
        try Task.checkCancellation()
        if response.status == "ok", response.error == nil { return response }
        guard response.status == "failed", let code = response.error?.code else { throw MusicLibraryError.invalidResponse }
        switch code {
        case 20, 30, 41...43: throw MusicLibraryError.incompatible
        case 40, 44: throw MusicLibraryError.reauthenticate
        case 50: throw MusicLibraryError.forbidden
        case 70: throw MusicLibraryError.missing
        default: throw MusicLibraryError.server
        }
    }

    func ping() async throws {
        _ = try await call("ping")
    }

    func extensions() async throws -> [Extension] {
        do {
            return try await call("getOpenSubsonicExtensions").openSubsonicExtensions ?? []
        } catch MusicLibraryError.missing {
            return []
        }
    }

    func artists() async throws -> [MusicArtist] {
        guard let groups = try await call("getArtists").artists else { throw MusicLibraryError.invalidResponse }
        return try (groups.index ?? []).flatMap { try ($0.artist ?? []).map(artist) }
    }

    func albums(by artist: MusicID) async throws -> [MusicAlbum] {
        let value = try checked(artist, .artist)
        guard let detail = try await call("getArtist", ["id": value]).artist, detail.id == value
        else { throw MusicLibraryError.invalidResponse }
        return try (detail.album ?? []).map(album)
    }

    func albums(offset: Int, limit: Int) async throws -> [MusicAlbum] {
        guard offset >= 0, (1...500).contains(limit) else { throw MusicLibraryError.invalidRequest }
        let parameters = ["type": "alphabeticalByName", "offset": String(offset), "size": String(limit)]
        guard let list = try await call("getAlbumList2", parameters).albumList2 else { throw MusicLibraryError.invalidResponse }
        return try (list.album ?? []).map(album)
    }

    func tracks(in album: MusicID) async throws -> [MusicTrack] {
        let value = try checked(album, .album)
        guard let detail = try await call("getAlbum", ["id": value]).album, detail.id == value
        else { throw MusicLibraryError.invalidResponse }
        return try (detail.song ?? []).map(track)
    }

    func search(_ query: String, offset: Int, limit: Int) async throws -> MusicResults {
        guard offset >= 0, (1...500).contains(limit) else { throw MusicLibraryError.invalidRequest }
        var parameters = ["query": query]
        for kind in ["artist", "album", "song"] {
            parameters[kind + "Offset"] = String(offset)
            parameters[kind + "Count"] = String(limit)
        }
        guard let result = try await call("search3", parameters).searchResult3 else { throw MusicLibraryError.invalidResponse }
        return try MusicResults(artists: (result.artist ?? []).map(artist), albums: (result.album ?? []).map(album),
                                tracks: (result.song ?? []).map(track))
    }

    func playlists() async throws -> [MusicPlaylist] {
        guard let list = try await call("getPlaylists").playlists else { throw MusicLibraryError.invalidResponse }
        return try (list.playlist ?? []).map {
            try MusicPlaylist(id: id($0.id, .playlist), name: $0.name, reportedCount: $0.songCount)
        }
    }

    func entries(in playlist: MusicID) async throws -> [MusicOccurrence] {
        let value = try checked(playlist, .playlist)
        guard let detail = try await call("getPlaylist", ["id": value]).playlist, detail.id == value
        else { throw MusicLibraryError.invalidResponse }
        return try (detail.entry ?? []).enumerated().map { index, item in
            try MusicOccurrence(id: .init(playlist: playlist, index: index), track: track(item))
        }
    }

    private func id(_ value: String, _ kind: MusicID.Kind) throws -> MusicID {
        guard !value.isEmpty else { throw MusicLibraryError.invalidResponse }
        return MusicID(scope: scope, kind: kind, value: value)
    }

    private func cover(_ value: String?) -> MusicID? {
        guard let value, !value.isEmpty else { return nil }
        return MusicID(scope: scope, kind: .artwork, value: value)
    }

    private func artist(_ item: Artist) throws -> MusicArtist {
        try MusicArtist(id: id(item.id, .artist), name: item.name, artwork: cover(item.coverArt))
    }

    private func album(_ item: Album) throws -> MusicAlbum {
        try MusicAlbum(id: id(item.id, .album), name: item.name, artist: item.artist, year: item.year,
                       artwork: cover(item.coverArt), releaseID: item.musicBrainzId.flatMap(UUID.init(uuidString:)))
    }

    private func track(_ item: Song) throws -> MusicTrack {
        try MusicTrack(id: id(item.id, .track), title: item.title, artist: item.artist,
                       album: item.albumId.map { try id($0, .album) }, artwork: cover(item.coverArt),
                       disc: item.discNumber, number: item.track, seconds: item.duration.flatMap { $0 > 0 ? $0 : nil },
                       musicBrainzID: item.musicBrainzId.flatMap(UUID.init(uuidString:)))
    }

    private struct Envelope: Decodable {
        enum CodingKeys: String, CodingKey { case response = "subsonic-response" }
        let response: Response
    }

    private struct Response: Decodable {
        struct Failure: Decodable { let code: Int }
        struct Artists: Decodable {
            struct Index: Decodable { let artist: [Artist]? }
            let index: [Index]?
        }
        struct Albums: Decodable { let album: [Album]? }
        struct Playlists: Decodable { let playlist: [Playlist]? }
        struct Results: Decodable {
            let artist: [Artist]?
            let album: [Album]?
            let song: [Song]?
        }
        let status: String
        let error: Failure?
        let openSubsonicExtensions: [Extension]?
        let artists: Artists?
        let artist: Artist?
        let albumList2: Albums?
        let album: Album?
        let searchResult3: Results?
        let playlists: Playlists?
        let playlist: Playlist?
    }

    private struct Artist: Decodable {
        let id, name: String
        let coverArt: String?
        let album: [Album]?
    }

    private struct Album: Decodable {
        let id, name: String
        let artist, coverArt, musicBrainzId: String?
        let year: Int?
        let song: [Song]?
    }

    private struct Song: Decodable {
        let id, title: String
        let artist, albumId, coverArt, musicBrainzId: String?
        let discNumber, track, duration: Int?
    }

    private struct Playlist: Decodable {
        let id, name: String
        let songCount: Int?
        let entry: [Song]?
    }
}
