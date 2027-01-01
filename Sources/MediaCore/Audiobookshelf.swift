// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation
#if os(iOS)
    import UIKit
#endif

/// Independent client for the Audiobookshelf HTTP API. The login password
/// exists only in the initial request. Persistent sessions use Keychain.
public actor Audiobookshelf: AudiobookProvider {
    struct Access: Codable, Sendable {
        let connection: UUID
        let server: URL
        let userID: String
        let username: String
        let token: String
        let refresh: String?
    }

    private var access: Access
    private var vault: Vault?
    private var previews: AudioPreviews?
    private var renewing: Task<Access, Error>?
    private let decoder = JSONDecoder()

    init(_ access: Access, vault: Vault? = nil) {
        self.access = access
        self.vault = vault
        previews = vault.map { AudioPreviews(vault: $0, owner: .books(access.connection)) }
    }

    private struct Authentication: Decodable {
        struct User: Decodable {
            let id: String
            let username: String?
            let accessToken, refreshToken, token: String?
        }
        let user: User
    }

    public static func address(_ input: String) throws -> URL {
        let url = try HTTP.address(input)
        guard url.query == nil, !url.pathComponents.contains("..") else { throw PlaybackIssue.invalidAddress }
        return url
    }

    public static func login(address: String, username: String, password: String) async throws -> Audiobookshelf {
        let server = try self.address(address)
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw PlaybackIssue.rejected }
        let body = try JSONEncoder().encode(["username": name, "password": password])
        let credentials = try await authenticate(server: server, username: name, data: body)
        return Audiobookshelf(credentials)
    }

    private static func authenticate(server: URL, username: String, data: Data, previous: Access? = nil) async throws -> Access {
        var request = URLRequest(url: server.appending(path: previous == nil ? "login" : "auth/refresh"))
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("true", forHTTPHeaderField: "x-return-tokens")
        request.setValue(previous?.refresh, forHTTPHeaderField: "x-refresh-token")
        let bytes = try await HTTP.fetch(request)
        let user = try JSONDecoder().decode(Authentication.self, from: bytes).user
        guard !user.id.isEmpty, let token = user.accessToken ?? user.token, !token.isEmpty,
            !token.contains(where: \.isNewline), previous == nil || user.id == previous?.userID
        else { throw PlaybackIssue.rejected }
        return Access(connection: previous?.connection ?? UUID(), server: server, userID: user.id,
                      username: user.username ?? username, token: token, refresh: user.refreshToken ?? previous?.refresh)
    }

    // A group of failed cover and range requests must rotate a refresh token only once.
    private func renew(_ old: String) async throws {
        if old != access.token { return }
        guard access.refresh?.isEmpty == false else { throw PlaybackIssue.rejected }
        if let renewing { access = try await renewing.value; return }
        let task = Task { [access, vault] in
            let updated = try await Self.authenticate(server: access.server, username: access.username,
                                                      data: Data("{}".utf8), previous: access)
            try await vault?.renewListening(updated, previous: access.token)
            return updated
        }
        renewing = task
        defer { renewing = nil }
        access = try await task.value
    }

    private func authorized<T: Sendable>(_ operation: @Sendable (String) async throws -> T) async throws -> T {
        let token = access.token
        do { return try await operation("Bearer " + token) }
        catch PlaybackIssue.rejected {
            try Task.checkCancellation()
            try await renew(token)
            return try await operation("Bearer " + access.token)
        }
    }

    private func api(_ path: String, query: [String: String] = [:], post: Data? = nil) async throws -> Data {
        let endpoint = access.server.appending(path: "api/" + path)
        let url = try query.isEmpty ? endpoint : HTTP.query(endpoint, query)
        return try await authorized { try await HTTP.data(url, authorization: $0, post: post) }
    }

    public func save(in vault: Vault, books: [Audiobook], replacing connection: UUID? = nil) async throws -> UUID {
        if let connection {
            guard let saved = try await vault.listeningAccess(), saved.connection == connection,
                  saved.userID == access.userID, saved.server == access.server else { throw PlaybackIssue.rejected }
            access = Access(connection: connection, server: saved.server, userID: saved.userID,
                            username: access.username, token: access.token, refresh: access.refresh)
        }
        try await vault.connectListening(access, books: books, replacing: connection)
        self.vault = vault
        previews = AudioPreviews(vault: vault, owner: .books(access.connection))
        return access.connection
    }

    public func logout() async {
        guard let refresh = access.refresh else { return }
        var request = URLRequest(url: access.server.appending(path: "logout"))
        request.httpMethod = "POST"
        request.setValue(refresh, forHTTPHeaderField: "x-refresh-token")
        request.setValue("Bearer " + access.token, forHTTPHeaderField: "Authorization")
        _ = try? await HTTP.fetch(request)
    }

    private struct Libraries: Decodable {
        struct Library: Decodable { let id: String; let mediaType: String }
        let libraries: [Library]
    }
    private struct SeriesReference: Decodable {
        let id, name: String
        let sequence: String?

        private enum CodingKeys: CodingKey { case id, name, sequence }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            id = try fields.decode(String.self, forKey: .id)
            name = try fields.decode(String.self, forKey: .name)
            sequence = (try? fields.decode(String.self, forKey: .sequence)) ??
                (try? fields.decode(Decimal.self, forKey: .sequence)).map { String(describing: $0) }
        }
    }

    private struct GroupPage: Decodable {
        struct Item: Decodable {
            struct Group: Decodable {
                let id, name: String
                let libraryItemIds: [String]
            }
            let collapsedSeries: Group?
        }
        let total: Int
        let results: [Item]
    }

    /// Optional metadata from the library item, independent of file dates and
    /// listening progress. A malformed field must not discard the entire page.
    private struct Addition: Decodable {
        let date: Date?

        init(from decoder: Decoder) throws {
            if let ms = try? decoder.singleValueContainer().decode(Int64.self),
               ms > 0, ms < 253_402_300_800_000 {
                date = Date(timeIntervalSince1970: Double(ms) / 1000)
            } else {
                date = nil
            }
        }
    }

    private struct Page: Decodable {
        struct Item: Decodable {
            struct Media: Decodable {
                struct Metadata: Decodable {
                    let title, authorName, narratorName, seriesName: String?
                    let asin, language: String?
                    let abridged: Bool?
                    let series: [SeriesReference]?

                    private enum CodingKeys: CodingKey { case title, authorName, narratorName, seriesName, series, asin, language, abridged }

                    init(from decoder: Decoder) throws {
                        let fields = try decoder.container(keyedBy: CodingKeys.self)
                        title = try fields.decodeIfPresent(String.self, forKey: .title)
                        authorName = try fields.decodeIfPresent(String.self, forKey: .authorName)
                        narratorName = try fields.decodeIfPresent(String.self, forKey: .narratorName)
                        asin = try? fields.decode(String.self, forKey: .asin)
                        language = try? fields.decode(String.self, forKey: .language)
                        abridged = try? fields.decode(Bool.self, forKey: .abridged)
                        seriesName = try? fields.decode(String.self, forKey: .seriesName)
                        series = try? fields.decode([SeriesReference].self, forKey: .series)
                    }

                    func membership(in library: String, group: AudiobookSeries.Membership?) -> AudiobookSeries.Membership? {
                        let references = series?.filter { valid($0.id) && !$0.name.isEmpty }
                        let reference = references?.first { $0.id == group?.id.series } ?? references?.first
                        guard let name = reference?.name ?? group?.name,
                              let id = reference?.id ?? group?.id.series else { return nil }
                        // Minified items carry "Name #210". Only use the suffix after an ID-based match.
                        let prefix = name + " #"
                        var sequence = reference?.sequence
                        if sequence == nil, let seriesName, seriesName.hasPrefix(prefix) {
                            sequence = String(seriesName.dropFirst(prefix.count))
                        }
                        sequence = sequence?.trimmingCharacters(in: .whitespacesAndNewlines)
                        return .init(id: .init(library: library, series: id), name: name,
                                     sequence: sequence?.isEmpty == true ? nil : sequence)
                    }
                }
                let metadata: Metadata
                let numAudioFiles: Int?
                let duration: Double?
                let coverPath: String?
            }
            let id: String
            let mediaType: String?
            let media: Media?
            let isMissing, isInvalid: Bool?
            let addedAt: Addition?
        }
        let total: Int
        let results: [Item]
    }
    private struct User: Decodable {
        let mediaProgress: [Progress]?
    }
    private struct Progress: Decodable {
        let libraryItemId: String?
        let currentTime: Double?
        let isFinished: Bool?
        let lastUpdate: Double?

        var position: ListeningPosition? {
            guard let currentTime, currentTime >= 0, currentTime < 1e9 else { return nil }
            return ListeningPosition(seconds: currentTime, finished: isFinished ?? false,
                                     updated: Date(timeIntervalSince1970: (lastUpdate ?? 0) / 1000))
        }
    }

    static func valid(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 256 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) }
    }

    static func decodePage(_ data: Data, library: String = "", groups: [String: AudiobookSeries.Membership] = [:]) throws -> (books: [Audiobook], total: Int, received: Int) {
        let page = try JSONDecoder().decode(Page.self, from: data)
        let books = page.results.compactMap { item -> Audiobook? in
            guard valid(item.id), item.mediaType == nil || item.mediaType == "book",
                  item.isInvalid != true, item.isMissing != true, let media = item.media,
                  (media.numAudioFiles ?? 1) > 0, let duration = media.duration, duration > 0, duration < 1e9,
                  let title = media.metadata.title, !title.isEmpty else { return nil }
            var book = Audiobook(id: item.id, title: title, author: media.metadata.authorName,
                             narrator: media.metadata.narratorName, duration: duration, hasCover: media.coverPath != nil,
                             series: media.metadata.membership(in: library, group: groups[item.id]),
                             addedAt: item.addedAt?.date, fileCount: media.numAudioFiles)
            #if !KATER_IOS15 && (KATER_TEST || DEBUG)
            book.asin = media.metadata.asin
            book.language = media.metadata.language
            book.abridged = media.metadata.abridged
            #endif
            return book
        }
        return (books, page.total, page.results.count)
    }

    private func items(in library: String, collapsed: Bool,
                       consume: (Data) throws -> (received: Int, total: Int)) async throws {
        var seen = 0
        for page in 0..<5000 {
            try Task.checkCancellation()
            var query = ["limit": "200", "page": String(page), "minified": "1", "sort": "media.metadata.title"]
            if collapsed { query["collapseseries"] = "1" }
            let result = try consume(await api("libraries/\(library)/items", query: query))
            seen += result.received
            if result.received == 0 || seen >= result.total { return }
        }
        throw PlaybackIssue.invalidData
    }

    private func memberships(in library: String) async throws -> [String: AudiobookSeries.Membership] {
        var groups = [String: AudiobookSeries.Membership]()
        try await items(in: library, collapsed: true) { data in
            let page = try decoder.decode(GroupPage.self, from: data)
            for item in page.results {
                guard let group = item.collapsedSeries, Self.valid(group.id), !group.name.isEmpty else { continue }
                let membership = AudiobookSeries.Membership(id: .init(library: library, series: group.id),
                                                           name: group.name, sequence: nil)
                for id in group.libraryItemIds where groups[id] == nil { groups[id] = membership }
            }
            return (page.results.count, page.total)
        }
        return groups
    }

    public func catalogue() async throws -> [Audiobook] {
        let libraries = try decoder.decode(Libraries.self, from: await api("libraries")).libraries
        var books: [Audiobook] = []
        var ids = Set<String>()
        for library in libraries where library.mediaType == "book" && Self.valid(library.id) {
            // Older servers can reject grouping. The complete catalogue still works independently.
            let groups = (try? await memberships(in: library.id)) ?? [:]
            try await items(in: library.id, collapsed: false) { data in
                let result = try Self.decodePage(data, library: library.id, groups: groups)
                books += result.books.filter { ids.insert($0.id).inserted }
                return (result.received, result.total)
            }
        }
        guard !books.isEmpty else { return [] }
        let me: User
        do { me = try decoder.decode(User.self, from: await api("me/progress")) }
        catch PlaybackIssue.missing { me = try decoder.decode(User.self, from: await api("me")) }
        var progress = [String: ListeningPosition]()
        for entry in me.mediaProgress ?? [] {
            if let key = entry.libraryItemId { progress[key] = entry.position }
        }
        for i in books.indices { books[i].progress = progress[books[i].id] }
        return books.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    public func cover(_ book: Audiobook) async throws -> Data {
        guard Self.valid(book.id), book.hasCover else { throw PlaybackIssue.missing }
        let url = try HTTP.query(access.server.appending(path: "api/items/\(book.id)/cover"), ["width": "640"])
        @Sendable func fetch() async throws -> Data {
            try await self.authorized { try await HTTP.image(url, authorization: $0, limit: 3 * 1024 * 1024) }
        }
        guard let previews else { return try await fetch() }
        // A provider can reuse an item ID for another recording. Position
        // changes and other reading activity must not evict the same cover.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let revision = lowercaseHex(SHA256.hash(data: try encoder.encode(book.recording)))
        return try await previews.load(ArtworkKey(book.id, tag: revision), image: true, fetch: fetch)
    }

    // A malformed tag must not discard the other chapters or block playback.
    private struct ChapterList: Decodable {
        var values: [ListeningSession.Chapter] = []

        init(from decoder: Decoder) throws {
            guard var list = try? decoder.unkeyedContainer() else { return }
            while !list.isAtEnd {
                let entry = try list.superDecoder()
                if let chapter = try? ListeningSession.Chapter(from: entry) { values.append(chapter) }
            }
        }
    }

    static func decodeChapters(_ data: Data, duration: Double) throws -> [ListeningSession.Chapter] {
        struct Item: Decodable {
            struct Media: Decodable { let chapters: ChapterList? }
            let media: Media
        }
        let media = try JSONDecoder().decode(Item.self, from: data).media
        return ListeningSession.validChapters(media.chapters?.values ?? [], duration: duration)
    }

    /// Browsing a book must never open a playback session or change its position.
    public func chapters(for book: Audiobook) async throws -> [ListeningSession.Chapter] {
        guard Self.valid(book.id) else { throw PlaybackIssue.invalidData }
        return try Self.decodeChapters(await api("items/\(book.id)"), duration: book.duration)
    }

    private struct Response: Decodable {
        struct Track: Decodable {
            struct Metadata: Decodable {
                let size: Int64?
                let filename, ext: String?
            }
            let mimeType: String?
            let startOffset: Double
            let duration: Double
            let contentUrl: String
            let metadata: Metadata?
        }
        let id: String
        let audioTracks: [Track]
        let chapters: ChapterList?
        let startTime: Double?
        let playMethod: Int?
    }

    // Only the configured origin may receive the token. Preserve URL-encoded
    // filenames and a reverse proxy's base path without double-prefixing it.
    static func trackURL(_ path: String, server: URL) throws -> URL {
        guard path.hasPrefix("/"), !path.hasPrefix("//"), !path.contains("\\"),
              let incoming = URLComponents(string: path), incoming.host == nil,
              incoming.query == nil, incoming.fragment == nil, !incoming.path.split(separator: "/").contains(".."),
              var base = URLComponents(url: server, resolvingAgainstBaseURL: false) else { throw PlaybackIssue.invalidData }
        let prefix = base.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let root = prefix.isEmpty ? "" : "/" + prefix
        let suffix = incoming.percentEncodedPath
        base.percentEncodedPath = suffix.hasPrefix(root + "/") ? suffix : root + suffix
        guard let url = base.url, !url.lastPathComponent.isEmpty else { throw PlaybackIssue.invalidData }
        return url
    }

    func decodeSession(_ data: Data, progress: ListeningPosition?) throws -> ListeningSession {
        let response = try decoder.decode(Response.self, from: data)
        guard Self.valid(response.id), (response.playMethod ?? 0) == 0 else { throw PlaybackIssue.unsupported }
        let tracks = try response.audioTracks.map { track in
            let url = try Self.trackURL(track.contentUrl, server: access.server)
            // Current servers use an opaque file ID, older ones a filename.
            let mime = ["audio/mpeg": "mp3", "audio/mp4": "m4a", "audio/x-m4b": "m4b",
                        "audio/m4b": "m4b", "audio/m4a": "m4a", "audio/x-m4a": "m4a",
                        "audio/aac": "aac", "audio/flac": "flac", "audio/wav": "wav"]
            let type = track.mimeType?.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespaces).lowercased()
            let candidates = [track.metadata?.ext, (track.metadata?.filename as NSString?)?.pathExtension,
                              url.pathExtension, mime[type ?? ""]]
            guard let ext = candidates.compactMap({ $0?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) })
                .first(where: { ["mp3", "m4b", "m4a", "aac", "mp4", "wav", "flac", "aiff", "aif", "caf"].contains($0) })
            else { throw PlaybackIssue.unsupported }
            return ListeningSession.Track(offset: track.startOffset, duration: track.duration,
                file: RemoteFile(client: self, url: url), filename: "track." + ext, size: track.metadata?.size)
        }
        let chapters = response.chapters?.values ?? []
        let start = response.startTime ?? 0
        let remote = progress ?? (start > 0 ? ListeningPosition(seconds: start, finished: false) : nil)
        return try ListeningSession(id: response.id, tracks: tracks, chapters: chapters, progress: remote)
    }

    public func open(_ book: Audiobook) async throws -> ListeningSession {
        guard Self.valid(book.id) else { throw PlaybackIssue.invalidData }
        let progress: ListeningPosition?
        do { progress = try decoder.decode(Progress.self, from: await api("me/progress/\(book.id)")).position }
        catch PlaybackIssue.missing { progress = nil }
        try Task.checkCancellation()
        // Identify the device family without exposing a personal device name.
        #if os(iOS)
            let family = await MainActor.run { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
        #elseif os(tvOS)
            let family = "Apple TV"
        #else
            let family = "Mac"
        #endif
        let body = try JSONSerialization.data(withJSONObject: [
            "deviceInfo": ["deviceId": access.connection.uuidString, "clientName": "Kater", "deviceName": family],
            "supportedMimeTypes": ["audio/mpeg", "audio/mp4", "audio/aac", "audio/flac", "audio/x-m4b",
                                   "audio/m4b", "audio/m4a", "audio/x-m4a", "audio/wav"],
            "forceDirectPlay": true
        ])
        let data = try await api("items/\(book.id)/play", post: body)
        do { return try decodeSession(data, progress: progress) }
        catch {
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let id = object["id"] as? String, Self.valid(id) {
                _ = try? await api("session/\(id)/close", post: Data("{}".utf8))
            }
            throw error
        }
    }

    public func report(_ session: ListeningSession, position: Double?, listened: Double, close: Bool) async throws {
        var values: [String: Double] = [:]
        if let position {
            values = ["currentTime": min(max(position, 0), session.duration),
                      "timeListened": max(0, listened), "duration": session.duration]
        }
        let path = "session/\(session.id)/" + (close ? "close" : "sync")
        _ = try await api(path, post: JSONEncoder().encode(values))
    }

    private struct RemoteFile: FileSource {
        let client: Audiobookshelf
        let url: URL

        func list(_ path: String) async throws -> [FileEntry] { throw PlaybackIssue.unsupported }
        func info(_ path: String) async throws -> FileEntry {
            try await client.authorized { try await HTTPFileSource(url: url, authorization: $0).info(path) }
        }
        func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
            try await client.authorized {
                try await HTTPFileSource(url: url, authorization: $0).read(path, from: offset, count: count)
            }
        }
    }
}

extension Audiobookshelf {
    public func downloadInfo(_ book: Audiobook) async throws -> BookDownload {
        guard Self.valid(book.id) else { throw PlaybackIssue.invalidData }
        let data = try await api("items/\(book.id)", query: ["expanded": "1"])
        return try BookDownload.plan(data, book: book)
    }

    /// The compact list cannot distinguish equally long re-recordings. Check
    /// only potential local matches, without opening a session or downloading audio.
    public func identifyDownloads(in books: [Audiobook], saved: [String: BookDownload],
                                  checkpoints: [String: ListeningCheckpoint]) async throws -> [Audiobook] {
        try await Self.identifyDownloads(in: books, saved: saved, checkpoints: checkpoints) { book in
            try await self.downloadInfo(book)
        }
    }

    static func identifyDownloads(in books: [Audiobook], saved: [String: BookDownload],
                                  checkpoints: [String: ListeningCheckpoint],
                                  inspect: @escaping @Sendable (Audiobook) async throws -> BookDownload) async throws -> [Audiobook] {
        // Removing the files keeps the listener's place. A later catalogue
        // must still distinguish the old progress from a same-length edition.
        let retained = Set(checkpoints.values.compactMap { point -> String? in
            guard let recording = point.recording, case .verified = recording.files else { return nil }
            return recording.id
        })
        guard !saved.isEmpty || !retained.isEmpty else { return books }
        // Keep the catalogue in server order. A long offline library should
        // neither wait for every round trip in sequence nor flood the server.
        return try await withThrowingTaskGroup(of: (Int, Audiobook).self) { group in
            var result = books
            var active = 0
            for (index, book) in books.enumerated() where saved[book.id]?.matches(book) == true || retained.contains(book.id) {
                if active == 4, let (finished, checked) = try await group.next() {
                    result[finished] = checked
                    active -= 1
                }
                try Task.checkCancellation()
                active += 1
                group.addTask {
                    do {
                        try Task.checkCancellation()
                        return (index, try await inspect(book).savedBook)
                    } catch PlaybackIssue.rejected {
                        throw PlaybackIssue.rejected
                    } catch {
                        try Task.checkCancellation()
                        // Keep the saved edition separate until verification succeeds.
                        var unchecked = book
                        unchecked.files = .unavailable
                        return (index, unchecked)
                    }
                }
            }
            for try await (index, checked) in group { result[index] = checked }
            try Task.checkCancellation()
            return result
        }
    }

    private func localRoot() async throws -> URL {
        guard let vault else { throw PlaybackIssue.keychain }
        return try await vault.listeningDirectory(access.connection)
    }

    public func downloadedCover(_ copy: BookDownload) async throws -> Data {
        let root = try await localRoot()
        return try Data(contentsOf: copy.directory(root).appending(component: "cover"))
    }

    public func downloadedSession(_ copy: BookDownload, progress: ListeningPosition?) async throws -> ListeningSession {
        try await copy.session(localRoot(), progress: progress)
    }

    public func receivedBytes(_ copy: BookDownload) async throws -> Int64 {
        try await copy.received(localRoot())
    }

    public func download(_ previous: BookDownload,
        progress: @Sendable (BookDownload, Int64) async -> Void
    ) async throws -> BookDownload {
        guard let vault else { throw PlaybackIssue.keychain }
        let book = previous.book
        let latest = try await downloadInfo(book)
        guard previous.parts == latest.parts else { throw DownloadError.changed }
        var copy = previous
        let root = try await localRoot()
        var folder = copy.directory(root)
        let received = await copy.received(root)
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var policy = URLResourceValues()
        policy.isExcludedFromBackup = true
        try folder.setResourceValues(policy)
        let free = try fm.attributesOfFileSystem(forPath: folder.path)[.systemFreeSize] as? NSNumber
        guard let free, DownloadWriter.hasSpace(remaining: copy.bytes - received, available: free.int64Value)
        else { throw DownloadError.space }
        try await vault.saveBookDownload(copy, connection: access.connection)
        await progress(copy, received)
        if book.hasCover, let image = try? await cover(book) {
            try? image.write(to: folder.appending(component: "cover"), options: .atomic)
        }
        let files = copy.parts.map { part in
            (url: access.server.appending(path: "api/items/\(book.id)/file/\(part.ino)/download"), size: part.bytes)
        }
        #if os(iOS) && !KATER_IOS15
            let batch = DownloadBatch(files: files, session: BackgroundDownloads.session)
        #endif
        var completed: Int64 = 0
        for index in copy.parts.indices {
            try Task.checkCancellation()
            let part = copy.parts[index]
            if !copy.present(root, index: index) {
                if index < copy.verified.count { copy.verified.removeSubrange(index...) }
                let url = files[index].url
                let file = copy.file(root, index: index)
                #if os(iOS) && !KATER_IOS15
                    let writer = DownloadWriter(file: file, size: part.bytes, batch: batch, index: index)
                #else
                    let writer = DownloadWriter(file: file, size: part.bytes)
                #endif
                let snapshot = copy, start = completed
                let digest: Data
                do {
                    digest = try await authorized { token in
                        let source = try HTTPFileSource(url: url, authorization: token)
                        return try await writer.run(source: source) { bytes in
                            await progress(snapshot, start + bytes)
                        }
                    }
                } catch PlaybackIssue.rejected { throw DownloadError.permission }
                try Task.checkCancellation()
                copy.verified.append(digest)
                if copy.finished {
                    let current = try await downloadInfo(book)
                    guard current.parts == copy.parts else { throw DownloadError.changed }
                }
                try await vault.saveBookDownload(copy, connection: access.connection)
            }
            completed += part.bytes
            await progress(copy, completed)
        }
        return copy
    }

    public func remotePosition(_ id: String) async throws -> ListeningPosition? {
        guard Self.valid(id) else { throw PlaybackIssue.invalidData }
        do { return try decoder.decode(Progress.self, from: await api("me/progress/\(id)")).position }
        catch PlaybackIssue.missing { return nil }
    }

    public func syncDownloaded(_ id: String, checkpoint: ListeningCheckpoint) async throws {
        guard Self.valid(id), checkpoint.duration > 0 else { throw PlaybackIssue.invalidData }
        let url = access.server.appending(path: "api/me/progress/\(id)")
        let position = checkpoint.position
        // Audiobookshelf treats explicit false on a finished book as a
        // reset to zero. Let a new currentTime reopen it at the actual seek.
        var values: [String: Any] = [
            "currentTime": position.seconds, "duration": checkpoint.duration,
            "progress": min(1, position.seconds / checkpoint.duration)
        ]
        if position.finished { values["isFinished"] = true }
        let body = try JSONSerialization.data(withJSONObject: values)
        _ = try await authorized { token in
            var request = URLRequest(url: url)
            request.httpMethod = "PATCH"
            request.httpBody = body
            request.setValue(token, forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            return try await HTTP.fetch(request)
        }
    }
}
