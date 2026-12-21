// SPDX-License-Identifier: MPL-2.0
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
    private var renewing: Task<Access, Error>?
    private let decoder = JSONDecoder()

    init(_ access: Access, vault: Vault? = nil) {
        self.access = access
        self.vault = vault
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
    private struct Page: Decodable {
        struct Item: Decodable {
            struct Media: Decodable {
                struct Metadata: Decodable {
                    let title, authorName, narratorName: String?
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

    static func decodePage(_ data: Data) throws -> (books: [Audiobook], total: Int, received: Int) {
        let page = try JSONDecoder().decode(Page.self, from: data)
        let books = page.results.compactMap { item -> Audiobook? in
            guard valid(item.id), item.mediaType == nil || item.mediaType == "book",
                  item.isInvalid != true, item.isMissing != true, let media = item.media,
                  (media.numAudioFiles ?? 1) > 0, let duration = media.duration, duration > 0, duration < 1e9,
                  let title = media.metadata.title, !title.isEmpty else { return nil }
            return Audiobook(id: item.id, title: title, author: media.metadata.authorName,
                             narrator: media.metadata.narratorName, duration: duration, hasCover: media.coverPath != nil)
        }
        return (books, page.total, page.results.count)
    }

    public func catalogue() async throws -> [Audiobook] {
        let libraries = try decoder.decode(Libraries.self, from: await api("libraries")).libraries
        var books: [Audiobook] = []
        var ids = Set<String>()
        for library in libraries where library.mediaType == "book" && Self.valid(library.id) {
            var page = 0, seen = 0
            repeat {
                try Task.checkCancellation()
                let result = try Self.decodePage(await api("libraries/\(library.id)/items", query: [
                    "limit": "200", "page": String(page), "minified": "1", "sort": "media.metadata.title"
                ]))
                books += result.books.filter { ids.insert($0.id).inserted }
                seen += result.received
                guard result.received > 0, seen < result.total else { break }
                page += 1
                guard page < 5000 else { throw PlaybackIssue.invalidData }
            } while true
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
        return try await authorized { try await HTTP.image(url, authorization: $0, limit: 3 * 1024 * 1024) }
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
        struct Chapter: Decodable { let start, end: Double; let title: String? }
        let id: String
        let audioTracks: [Track]
        let chapters: [Chapter]?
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
        let chapters = (response.chapters ?? []).map { ListeningSession.Chapter(start: $0.start, end: $0.end, title: $0.title) }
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
