import Foundation

/// A search runs only for a selected file in a permitted folder. There is
/// no queue, periodic refresh, remote artwork request or automatic match.
public struct TMDB: Sendable {
    public enum Kind: String, Codable, Sendable { case movie, tv }
    public struct Match: Codable, Equatable, Sendable, Identifiable {
        public let id: Int
        public let kind: Kind
        public let title: String
        public let year: Int?
        public let overview: String?
        public let language: String
        public let rating: LibraryScore?
    }

    private let token: String
    private let send: @Sendable (URLRequest) async throws -> Data
    public init(token: String) throws {
        try self.init(token: token) { request in
            do {
                let (data, response) = try await HTTP.session.data(for: request)
                try PlaybackIssue.check(response)
                guard data.count <= 4 * 1024 * 1024 else { throw PlaybackIssue.invalidData }
                return data
            } catch let issue as PlaybackIssue { throw issue }
            catch {
                try Task.checkCancellation()
                throw PlaybackIssue.offline
            }
        }
    }

    init(token: String, send: @escaping @Sendable (URLRequest) async throws -> Data) throws {
        guard (1...8192).contains(token.utf8.count), token.utf8.allSatisfy({ (33...126).contains($0) })
        else { throw PlaybackIssue.rejected }
        self.token = token
        self.send = send
    }

    public func search(_ video: FileIndex.Video, in index: FileIndex, query: String, language: String, kind: Kind) async throws -> [Match] {
        struct Search: Decodable {
            struct Hit: Decodable {
                let id: Int
                let title, name, overview, release_date, first_air_date: String?
                let vote_average: Double?
                let vote_count: Int?
                let adult: Bool?
            }
            let results: [Hit]
        }
        guard index.allowsIdentification(video) else { throw PlaybackIssue.rejected }
        let title = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let tag = MediaLanguage.validTag(language), (1...160).contains(title.count),
              !title.contains(where: { $0.isNewline || "/\\".contains($0) })
        else { throw PlaybackIssue.invalidData }
        try Task.checkCancellation()
        let base = URL(string: "https://api.themoviedb.org/3/search/")!.appending(path: kind.rawValue)
        let url = try HTTP.query(base, ["query": title, "language": tag, "include_adult": "false"])
        var request = URLRequest(url: url)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data = try await send(request)
        try Task.checkCancellation()
        let hits = try JSONDecoder().decode(Search.self, from: data).results
        var ids = Set<Int>()
        return hits.compactMap { hit in
            guard hit.id > 0, hit.adult != true, let name = MediaLanguage.first(kind == .movie ? hit.title : hit.name),
                  ids.insert(hit.id).inserted else { return nil }
            let date = kind == .movie ? hit.release_date : hit.first_air_date
            let year = date.flatMap { Int($0.prefix(4)) }
            let rating = (hit.vote_count ?? 0) > 0 ? LibraryScore(.tmdb, value: hit.vote_average, scale: 10) : nil
            return Match(id: hit.id, kind: kind, title: name, year: year, overview: MediaLanguage.first(hit.overview),
                         language: tag, rating: rating)
        }
    }
}

extension FileIndex.Video {
    public var folder: String { (path as NSString).deletingLastPathComponent }

    public func displayTitle(_ choices: FileIndex.Choices) -> String {
        if let title = choices.correctedTitle { return title }
        if hasLocalTitle != true, let match = choices.match, match.kind == .movie { return match.title }
        return title
    }

    public func displaySeries(_ choices: FileIndex.Choices) -> String? {
        if let match = choices.match, match.kind == .tv, hasLocalSeries != true { return match.title }
        return series
    }

    public func scores(_ choices: FileIndex.Choices) -> [LibraryScore] {
        var result = ratings ?? []
        if let score = choices.match?.rating, !result.contains(where: { $0.source == score.source }) {
            result.append(score)
        }
        return result
    }
}

extension FileIndex {
    public func allowsIdentification(_ video: Video) -> Bool {
        video.link == nil && video.identifiers.isEmpty && lookupFolders?.contains(video.folder) == true &&
            videos.contains { $0.id == video.id && $0.path == video.path && $0.identifiers.isEmpty && $0.link == nil }
    }

    public mutating func permitLookup(_ enabled: Bool, folder: String) {
        var folders = lookupFolders ?? []
        if enabled { folders.insert(folder) } else { folders.remove(folder) }
        lookupFolders = folders.isEmpty ? nil : folders
    }
}
