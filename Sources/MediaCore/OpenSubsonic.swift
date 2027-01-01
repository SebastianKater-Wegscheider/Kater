// SPDX-License-Identifier: MPL-2.0
import Foundation

/// The transport signs reads immediately before dispatch. A copy shares
/// cancellation with the original instance and any active stream leases.
public struct OpenSubsonic: MusicLibraryProvider {
    struct Reply: Sendable {
        let status: Int
        let data: Data
    }

    struct Extension: Decodable, Equatable, Sendable {
        let name: String
        let versions: [Int]
    }

    typealias Read = @Sendable (URLRequest) async throws -> Reply

    /// Live reader identity. Copies share it, a renewed sign-in cannot.
    public let readerID = UUID()
    public let scope: LibraryScope
    let transport: MusicTransport?
    // Only a restored, profile-owned account supplies persistent storage.
    var previews: AudioPreviews?
    let streamLimit: Int?
    #if !KATER_IOS15
    private let editions = MusicReadCache<MusicID, Album>(seconds: 8, capacity: 600) {
        max(1, $0.song?.count ?? 0)
    }
    #endif
    private let root: URL
    private let read: Read

    public init(scope: LibraryScope, service: MusicService, address: String, credential: MusicCredential,
                maxStreamKbps: Int? = nil) throws {
        if let maxStreamKbps, ![64, 80, 96, 112, 128, 160, 192, 224, 256, 320].contains(maxStreamKbps) {
            throw MusicLibraryError.invalidRequest
        }
        let root = try Self.address(address, service: service)
        try self.init(scope: scope, root: root, transport: MusicTransport(scope: scope, root: root, credential: credential),
                      streamLimit: maxStreamKbps)
    }

    init(scope: LibraryScope, root: URL, transport: MusicTransport, streamLimit: Int? = nil) {
        self.streamLimit = streamLimit
        self.transport = transport
        self.scope = scope
        self.root = root
        self.read = { try await transport.metadata($0) }
    }

    public static func supportsAPIKey(address: String, service: MusicService) async throws -> Bool {
        let root = try Self.address(address, service: service)
        let scope = LibraryScope(connectionID: UUID())
        let client = OpenSubsonic(scope: scope, root: root, transport: try MusicTransport(scope: scope, root: root, credential: nil))
        defer { client.cancel() }
        return try await client.extensions().contains { $0.name == "apiKeyAuthentication" && $0.versions.contains(1) }
    }

    public func cancel() { transport?.cancel() }

    init(scope: LibraryScope, root: URL, read: @escaping Read) throws {
        guard (try? HTTP.address(root.absoluteString)) != nil, root.query == nil,
              !root.pathComponents.contains("..") else { throw MusicLibraryError.invalidRequest }
        self.scope = scope
        self.root = root
        self.transport = nil
        self.streamLimit = nil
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

    // A provider can supply a long-lived signed image URL instead of an
    // opaque cover ID. Never persist one as an ID or echo it to another call.
    private func validID(_ value: String) -> Bool {
        let decoded = value.removingPercentEncoding ?? value
        return !decoded.isEmpty && !decoded.contains("://") && !decoded.hasPrefix("//")
            && !decoded.contains("?") && !decoded.contains(where: \.isNewline)
    }

    private func checked(_ id: MusicID, _ kind: MusicID.Kind) throws -> String {
        guard id.scope == scope, id.kind == kind, validID(id.value) else { throw MusicLibraryError.invalidRequest }
        return id.value
    }

    func artworkRequest(_ artwork: MusicID) throws -> URLRequest {
        try request("getCoverArt", ["id": checked(artwork, .artwork)])
    }

    func streamRequest(_ track: MusicID) throws -> URLRequest {
        var fields = ["id": try checked(track, .track)]
        if let streamLimit {
            fields["format"] = "mp3"
            fields["maxBitRate"] = String(streamLimit)
        }
        return try request("stream", fields)
    }

    private func call(_ method: String, _ parameters: [String: String] = [:]) async throws -> Response {
        try await exchange(request(method, parameters), method: method)
    }

    private func exchange(_ input: URLRequest, method: String) async throws -> Response {
        try Task.checkCancellation()
        let reply: Reply
        do {
            reply = try await read(input)
        } catch {
            try Task.checkCancellation()
            if let error = error as? MusicLibraryError { throw error }
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            if (error as? URLError)?.code == .timedOut { throw MusicLibraryError.timeout }
            throw MusicLibraryError.offline
        }
        try Task.checkCancellation()
        try transport?.check()
        let response = try Self.decode(reply, method: method)
        try transport?.check()
        return response
    }

    static func checkStatus(_ status: Int, method: String) throws {
        switch status {
        case 200: break
        case 401: throw MusicLibraryError.reauthenticate
        case 403: throw MusicLibraryError.forbidden
        case 404, 410: throw MusicLibraryError.missing
        case 429: throw MusicLibraryError.rateLimited
        case 501 where method == "getOpenSubsonicExtensions": throw MusicLibraryError.missing
        case 500...599: throw MusicLibraryError.server
        default: throw MusicLibraryError.invalidResponse
        }
    }

    private static func decode(_ reply: Reply, method: String) throws -> Response {
        try checkStatus(reply.status, method: method)
        guard reply.data.count <= HTTP.pageLimit,
              let response = try? JSONDecoder().decode(Envelope.self, from: reply.data).response
        else { throw MusicLibraryError.invalidResponse }
        try Task.checkCancellation()
        if response.status == "ok", response.error == nil { return response }
        guard response.status == "failed", let code = response.error?.code else { throw MusicLibraryError.invalidResponse }
        // Code zero also covers unrelated failures. Recognize only the known
        // sign-in response and never use arbitrary server text as UI copy.
        if method == "ping", code == 0, response.type == "DroppedNeedle",
           response.error?.message == "The Subsonic API is disabled on this server." {
            throw MusicLibraryError.musicAppsDisabled
        }
        throw failure(code)
    }

    static func checkEnvelope(_ data: Data) throws {
        _ = try decode(Reply(status: 200, data: data), method: "")
    }

    static func failure(_ code: Int) -> MusicLibraryError {
        switch code {
        case 20, 30, 41...43: .incompatible
        case 40, 44: .reauthenticate
        case 50: .forbidden
        case 70: .missing
        default: .server
        }
    }

    public func ping() async throws {
        _ = try await call("ping")
    }

    func extensions() async throws -> [Extension] {
        do {
            return try await call("getOpenSubsonicExtensions").openSubsonicExtensions ?? []
        } catch MusicLibraryError.missing {
            return []
        }
    }

    public func artists() async throws -> [MusicArtist] {
        guard let groups = try await call("getArtists").artists else { throw MusicLibraryError.invalidResponse }
        return try (groups.index ?? []).flatMap { try ($0.artist ?? []).map(artist) }
    }

    public func albums(by artist: MusicID) async throws -> [MusicAlbum] {
        let value = try checked(artist, .artist)
        guard let detail = try await call("getArtist", ["id": value]).artist, detail.id == value
        else { throw MusicLibraryError.invalidResponse }
        return try (detail.album ?? []).map(album)
    }

    public func newestAlbums(limit: Int) async throws -> [MusicAlbum] {
        guard (1...500).contains(limit) else { throw MusicLibraryError.invalidRequest }
        let parameters = ["type": "newest", "size": String(limit)]
        guard let list = try await call("getAlbumList2", parameters).albumList2 else { throw MusicLibraryError.invalidResponse }
        return try (list.album ?? []).map(album)
    }

    public func albums(offset: Int, limit: Int) async throws -> [MusicAlbum] {
        guard offset >= 0, (1...500).contains(limit) else { throw MusicLibraryError.invalidRequest }
        let parameters = ["type": "alphabeticalByName", "offset": String(offset), "size": String(limit)]
        guard let list = try await call("getAlbumList2", parameters).albumList2 else { throw MusicLibraryError.invalidResponse }
        return try (list.album ?? []).map(album)
    }

    public func tracks(in album: MusicID) async throws -> [MusicTrack] {
        try await albumContents(album).tracks
    }

    /// Keep a partial response playable without substituting tracks from another edition.
    public func albumContents(_ album: MusicID) async throws -> (tracks: [MusicTrack], incomplete: Bool, rating: MusicContentRating?) {
        let value = try checked(album, .album)
        guard let detail = try await call("getAlbum", ["id": value]).album, detail.id == value
        else { throw MusicLibraryError.invalidResponse }
        let songs = try (detail.song ?? []).map(track)
        return (songs, (detail.songCount ?? 0) > songs.count, detail.explicitStatus.flatMap(MusicContentRating.init))
    }

    /// A song search often omits the album. Only trust the detail if it
    /// actually contains the selected local recordings in the same positions.
    func edition(_ id: MusicID, containing songs: [MusicTrack]) async throws -> MusicAlbum? {
        let value = try checked(id, .album)
        guard !songs.isEmpty, songs.allSatisfy({ $0.id.scope == scope && $0.album == id }) else { return nil }
        @Sendable func fetch() async throws -> Album {
            guard let album = try await call("getAlbum", ["id": value]).album, album.id == value
            else { throw MusicLibraryError.invalidResponse }
            return album
        }
        #if KATER_IOS15
        let detail = try await fetch()
        #else
        // Cache only presentation metadata. Check each new selection against
        // the returned tracks, even when two searches share one lookup.
        try transport?.check()
        let detail = try await editions.value(for: id, load: fetch)
        try transport?.check()
        #endif
        guard let tracks = detail.song else { return nil }
        let byID = Dictionary(grouping: try tracks.map(track), by: \.id)
        for song in songs {
            guard let entries = byID[song.id], entries.count == 1, let copy = entries.first,
                  copy.album == id, copy.musicBrainzID == song.musicBrainzID,
                  copy.disc == song.disc, copy.number == song.number, copy.seconds == song.seconds else { return nil }
        }
        return try album(detail)
    }

    public func search(_ query: String, offset: Int, limit: Int) async throws -> MusicResults {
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

    public func playlists() async throws -> [MusicPlaylist] {
        guard let list = try await call("getPlaylists").playlists else { throw MusicLibraryError.invalidResponse }
        return try (list.playlist ?? []).map {
            try MusicPlaylist(id: id($0.id, .playlist), name: $0.name, reportedCount: $0.songCount,
                              artwork: cover($0.coverArt))
        }
    }

    public func entries(in playlist: MusicID) async throws -> [MusicOccurrence] {
        let value = try checked(playlist, .playlist)
        guard let detail = try await call("getPlaylist", ["id": value]).playlist, detail.id == value
        else { throw MusicLibraryError.invalidResponse }
        return try (detail.entry ?? []).enumerated().map { index, item in
            try MusicOccurrence(id: .init(playlist: playlist, index: index), track: track(item))
        }
    }

    private func id(_ value: String, _ kind: MusicID.Kind) throws -> MusicID {
        guard validID(value) else { throw MusicLibraryError.invalidResponse }
        return MusicID(scope: scope, kind: kind, value: value)
    }

    private func cover(_ value: String?) -> MusicID? {
        guard let value, validID(value) else { return nil }
        return MusicID(scope: scope, kind: .artwork, value: value)
    }

    private func artist(_ item: Artist) throws -> MusicArtist {
        try MusicArtist(id: id(item.id, .artist), name: item.name, artwork: cover(item.coverArt))
    }

    private func album(_ item: Album) throws -> MusicAlbum {
        try MusicAlbum(id: id(item.id, .album), name: item.name, artist: item.artist, year: item.year,
                       artwork: cover(item.coverArt), releaseID: item.musicBrainzId.flatMap(UUID.init(uuidString:)),
                       rating: item.explicitStatus.flatMap(MusicContentRating.init))
    }

    private func track(_ item: Song) throws -> MusicTrack {
        try MusicTrack(id: id(item.id, .track), title: item.title, artist: item.artist,
                       album: item.albumId.map { try id($0, .album) }, artwork: cover(item.coverArt),
                       disc: item.discNumber, number: item.track, seconds: item.duration.flatMap { $0 > 0 ? $0 : nil },
                       musicBrainzID: item.mediaType == "song" ? item.musicBrainzId.flatMap(UUID.init(uuidString:)) : nil,
                       suffix: item.suffix, size: item.size, rating: item.explicitStatus.flatMap(MusicContentRating.init))
    }

    private struct Envelope: Decodable {
        enum CodingKeys: String, CodingKey { case response = "subsonic-response" }
        let response: Response
    }

    private struct Response: Decodable {
        struct Failure: Decodable {
            let code: Int
            let message: String?
        }
        let type: String?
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
        #if !KATER_IOS15 && (KATER_TEST || DEBUG)
        let starred2: Results?
        let lyricsList: MusicLyrics.Payload?
        #if !os(tvOS)
        struct User: Decodable {
            let username: String
            let downloadRole: Bool
        }
        let user: User?
        let song: Song?
        #endif
        #endif
        let playlists: Playlists?
        let playlist: Playlist?
    }

    private struct Artist: Decodable {
        let id, name: String
        let coverArt: String?
        let album: [Album]?
    }

    private struct Album: Decodable, Sendable {
        let id, name: String
        let artist, coverArt, musicBrainzId, explicitStatus: String?
        let year, songCount: Int?
        let song: [Song]?
    }

    private struct Song: Decodable, Sendable {
        let id, title: String
        let artist, albumId, coverArt, musicBrainzId, mediaType, explicitStatus: String?
        let discNumber, track, duration: Int?
        let suffix: String?
        let size: Int64?
    }

    private struct Playlist: Decodable {
        let id, name: String
        let songCount: Int?
        let coverArt: String?
        let entry: [Song]?
        #if !KATER_IOS15 && (KATER_TEST || DEBUG)
        let readonly: Bool?
        let changed, owner: String?
        #endif
    }
}

#if !KATER_IOS15 && (KATER_TEST || DEBUG)
extension OpenSubsonic {
    public func lyrics(for entry: MusicQueue.Entry, approval: MusicLyrics.Approval?) async throws -> MusicLyrics? {
        guard let approval, approval.matches(entry, on: self) else { return nil }
        let id = try checked(entry.track.id, .track)
        guard try await extensions().contains(where: { $0.name == "songLyrics" && $0.versions.contains(1) })
        else { return nil }
        let answer = try await call("getLyricsBySongId", ["id": id])
        return answer.lyricsList?.preferred(duration: entry.track.seconds)
    }

    public func favouriteSongs() async throws -> [MusicTrack] {
        guard let favourites = try await call("getStarred2").starred2 else { throw MusicLibraryError.invalidResponse }
        return try (favourites.song ?? []).map(track)
    }

    func playlistSnapshot(_ playlist: MusicID) async throws -> MusicListSnapshot {
        let value = try checked(playlist, .playlist)
        guard let detail = try await call("getPlaylist", ["id": value]).playlist, detail.id == value
        else { throw MusicLibraryError.invalidResponse }
        let entries = try (detail.entry ?? []).map(track)
        return MusicListSnapshot(id: playlist, name: detail.name, tracks: entries, count: detail.songCount,
                                 owner: detail.owner, revision: detail.changed, readOnly: detail.readonly)
    }

    enum Change {
        case favourite(MusicID, Bool)
        case create(String, MusicID)
        case append(MusicID, MusicID)
        case remove(MusicID, Int)
        case order(MusicID, [MusicID])
    }

    /// Keep library writes out of signed URLs. Repeated songId fields carry
    /// the exact sequence, including two occurrences with the same song ID.
    func post(_ change: Change) async throws -> MusicID? {
        var fields = [URLQueryItem(name: "c", value: "Kater"), .init(name: "f", value: "json"),
                      .init(name: "v", value: "1.16.1")]
        func add(_ name: String, _ value: String) { fields.append(.init(name: name, value: value)) }
        let method: String
        switch change {
        case .favourite(let song, let on):
            method = on ? "star" : "unstar"
            add("id", try checked(song, .track))
        case .create(let name, let song):
            method = "createPlaylist"
            add("name", name)
            add("songId", try checked(song, .track))
        case .append(let playlist, let song):
            method = "updatePlaylist"
            add("playlistId", try checked(playlist, .playlist))
            add("songIdToAdd", try checked(song, .track))
        case .remove(let playlist, let index):
            method = "updatePlaylist"
            add("playlistId", try checked(playlist, .playlist))
            add("songIndexToRemove", String(index))
        case .order(let playlist, let songs):
            method = "createPlaylist"
            add("playlistId", try checked(playlist, .playlist))
            for song in songs { add("songId", try checked(song, .track)) }
        }
        var form = URLComponents()
        form.queryItems = fields
        guard let body = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B"),
              body.utf8.count <= 256 * 1024 else { throw MusicLibraryError.invalidRequest }
        var message = URLRequest(url: root.appendingPathComponent("rest").appendingPathComponent(method + ".view"))
        message.httpMethod = "POST"
        message.httpBody = Data(body.utf8)
        message.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        message.setValue("Kater", forHTTPHeaderField: "User-Agent")
        let result = try await exchange(message, method: method)
        if method == "createPlaylist" || method == "updatePlaylist" { await discardPlaylistPreview() }
        if case .create = change {
            guard let playlist = result.playlist else { throw MusicEditFailure.uncertain }
            return try id(playlist.id, .playlist)
        }
        return nil
    }
}
#endif

#if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || DEBUG)
extension OpenSubsonic {
    /// An API key alone does not identify a username for getUser.
    public func downloadPermission(for connection: MusicConnection) async throws -> Bool {
        guard connection.scope == scope, let username = connection.username else { return false }
        let profile = try await call("getUser", ["username": username]).user
        guard let profile, profile.username == username else { throw MusicLibraryError.invalidResponse }
        return profile.downloadRole
    }

    /// Download is a separate permission and operation. Never turn a
    /// working stream into a download or use it as a fallback.
    func downloadRequest(_ selected: MusicTrack) async throws -> URLRequest {
        let value = try checked(selected.id, .track)
        guard let source = try await call("getSong", ["id": value]).song else { throw MusicLibraryError.missing }
        let current = try track(source)
        guard current.id == selected.id, current.album == selected.album,
              current.musicBrainzID == selected.musicBrainzID,
              current.size == selected.size, current.suffix == selected.suffix,
              current.seconds == selected.seconds,
              selected.musicBrainzID != nil || (current.title == selected.title && current.artist == selected.artist
                  && current.disc == selected.disc && current.number == selected.number)
        else { throw DownloadError.changed }
        return try request("download", ["id": value])
    }
}
#endif
