import Foundation

public struct TitleMetadata: Codable, Sendable {
    public let genres: [String]
    public let people: [String]
    public let rating: Double?
    public let year: Int?
    public let logo: String?
    public let added: String?
    public let alias: String?
    public internal(set) var originalTitle: String?
    public internal(set) var providerIDs: [String: String]?
}

public enum SearchScope: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case movies = "Movies"
    case series = "TV Shows"
    case episodes = "Episodes"
    case people = "People"
    case channels = "Channels"
    case programmes = "Programmes"
    public var id: String { rawValue }
    public func includes(_ scope: Self) -> Bool { self == .all || self == scope }

    public func accepts(_ source: Source) -> Bool {
        switch self {
        case .all: true
        case .channels, .programmes: !source.isMediaServer
        case .movies, .series, .episodes, .people: source.isMediaServer
        }
    }
}

public enum WatchedFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case any = "Any status"
    case unwatched = "Unwatched"
    case started = "In progress"
    case watched = "Watched"
    public var id: String { rawValue }
}

public struct LibraryFilter: Codable, Sendable, Equatable {
    public var genre = ""
    public var year = 0
    public var rating = 0
    public var status = WatchedFilter.any
    public init() {}

    public func includes(_ title: Catalogue.Title, metadata: TitleMetadata?) -> Bool {
        guard genre.isEmpty || metadata?.genres.contains(genre) == true,
            year == 0 || (metadata?.year ?? title.year) == year,
            rating == 0 || (metadata?.rating ?? -1) >= Double(rating)
        else { return false }
        switch status {
        case .any: return true
        case .watched: return title.finished
        case .unwatched: return !title.finished && !title.inProgress
        case .started: return title.inProgress
        }
    }
}

extension Catalogue.Title {
    public var inProgress: Bool {
        guard series else { return artwork.hasProgress }
        return !finished && seasons.contains { $0.episodes.contains { $0.played == true || $0.hasProgress } }
    }
}

/// A compact, offline index. Only title-level people are downloaded, once
/// per movie or series rather than repeating the entire cast on each episode.
public struct LibraryDiscovery: Sendable {
    public let metadata: [String: TitleMetadata]
    public let genres: [String]
    public let years: [Int]
    public let movies: [Catalogue.Title]
    public let shows: [Catalogue.Title]
    public let episodes: [Film]
    public let recommendations: [Catalogue.Title]
    private let searchKeys: SearchKeys

    /// Opening Home needs the shelves, not a folded copy of every title,
    /// episode and cast member. Keep one lazy index per immutable catalogue.
    /// The actor shares each build between simultaneous searches.
    private actor SearchKeys {
        let titles: [Catalogue.Title]
        let episodes: [Film]
        let metadata: [String: TitleMetadata]
        let scoped: Bool
        private var titleTerms: [String]?
        private var episodeTerms: [String]?
        private var castTerms: [(String, String, [Catalogue.Title])]?

        init(_ titles: [Catalogue.Title], _ episodes: [Film], _ metadata: [String: TitleMetadata], _ scoped: Bool) {
            self.titles = titles
            self.episodes = episodes
            self.metadata = metadata
            self.scoped = scoped
        }

        private func names(_ film: Film) -> TitleMetadata? {
            metadata[scoped ? film.scopedTitleID : film.titleItemID]
        }

        func titleKeys() -> [String] {
            if let titleTerms { return titleTerms }
            let terms = titles.map { title in
                let names = names(title.artwork)
                let aliases = [title.name, names?.alias, names?.originalTitle, title.series ? nil : title.artwork.originalTitle]
                return aliases.compactMap { $0 }.joined(separator: " ").searchKey
            }
            titleTerms = terms
            return terms
        }

        func episodeKeys() -> [String] {
            if let episodeTerms { return episodeTerms }
            let terms = episodes.map { film in
                let series = names(film)
                let aliases = [film.name, film.subtitle, film.originalTitle, series?.originalTitle, series?.alias]
                return aliases.compactMap { $0 }.joined(separator: " ").searchKey
            }
            episodeTerms = terms
            return terms
        }

        func people() -> [(String, String, [Catalogue.Title])] {
            if let castTerms { return castTerms }
            var cast = [String: [Catalogue.Title]]()
            for title in titles {
                for person in Set(names(title.artwork)?.people ?? []) { cast[person, default: []].append(title) }
            }
            let terms = cast.map { ($0.key, $0.key.searchKey, $0.value) }.sorted { $0.0 < $1.0 }
            castTerms = terms
            return terms
        }
    }

    public init(
        catalogue: Catalogue = Catalogue(), films: [Film] = [], metadata: [String: TitleMetadata] = [:],
        saved: Set<String> = [], scoped: Bool = false
    ) {
        func key(_ title: Catalogue.Title) -> String { scoped ? title.artwork.scopedTitleID : title.itemID }
        self.metadata = metadata
        let titles = catalogue.movies + catalogue.shows
        genres = Set(metadata.values.flatMap(\.genres)).sorted()
        years = Set(titles.compactMap { metadata[key($0)]?.year ?? $0.year }).sorted(by: >)
        movies = catalogue.recentMovies
        shows = catalogue.recentShows
        let allEpisodes = films.filter(\.isEpisode)
        episodes = allEpisodes.compactMap { film in
            film.addedDate.map { (film, $0) }
        }.sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            return $0.0.id < $1.0.id
        }.prefix(18).map(\.0)
        searchKeys = SearchKeys(titles, allEpisodes, metadata, scoped)
        guard !metadata.isEmpty else { recommendations = []; return }
        var weights = [String: Int]()
        for title in titles {
            let item = metadata[key(title)]
            let weight = (saved.contains(key(title)) ? 3 : 0) + (title.finished || title.inProgress ? 1 : 0)
            if weight > 0 {
                for genre in item?.genres ?? [] { weights[genre, default: 0] += weight }
            }
        }
        guard !weights.isEmpty else { recommendations = []; return }
        var scored = [(Catalogue.Title, Int)]()
        for title in titles where !title.finished && !title.inProgress && !saved.contains(key(title)) {
            let genres = metadata[key(title)]?.genres ?? []
            let score = genres.reduce(0) { $0 + (weights[$1] ?? 0) }
            if score > 0 { scored.append((title, score)) }
        }
        recommendations = scored.sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            return (metadata[key($0.0)]?.rating ?? 0) > (metadata[key($1.0)]?.rating ?? 0)
        }.prefix(16).map(\.0)
    }

    public struct Person: Identifiable, Sendable {
        public let name: String
        public let titles: [Catalogue.Title]
        public var id: String { name }
    }
    public struct Results: Sendable {
        public var titles = [Catalogue.Title]()
        public var episodes = [Film]()
        public var people = [Person]()
        public init() {}
    }

    public func search(_ query: String, scope: SearchScope, connection: UUID? = nil,
                       groupSeries: Bool = false) async throws -> Results {
        let prefix = connection.map { $0.uuidString + "/" }
        func included(_ film: Film) -> Bool { prefix.map { film.id.hasPrefix($0) } ?? true }
        let term = query.searchKey
        var results = Results()
        try Task.checkCancellation()
        if scope.includes(.movies) || scope.includes(.series) {
            let keys = await searchKeys.titleKeys()
            try Task.checkCancellation()
            results.titles = zip(searchKeys.titles, keys).compactMap { title, text in
                scope.includes(title.series ? .series : .movies) && text.contains(term) && included(title.artwork) ? title : nil
            }
        }
        try Task.checkCancellation()
        if scope.includes(.people) {
            results.people = await searchKeys.people().compactMap { name, key, titles in
                guard key.contains(term) else { return nil }
                let matches = titles.filter { included($0.artwork) }
                return matches.isEmpty ? nil : Person(name: name, titles: matches)
            }
        }
        try Task.checkCancellation()
        if scope.includes(.episodes) {
            let keys = await searchKeys.episodeKeys()
            try Task.checkCancellation()
            results.episodes = zip(searchKeys.episodes, keys).compactMap { film, text in
                guard text.contains(term), included(film) else { return nil }
                // A series hit already reaches all episodes. Reserve a mixed
                // episode shelf for a matching title, original name or number.
                if groupSeries && scope == .all && !film.subtitle.searchKey.contains(term)
                    && film.originalTitle?.searchKey.contains(term) != true { return nil }
                return film
            }
        }
        return results
    }
}

extension Jellyfin {
    private struct MetadataPage: Decodable {
        struct Item: Decodable {
            struct Person: Decodable { let Name: String? }
            let Id: String
            let Name: String?
            let OriginalTitle: String?
            let DateCreated: String?
            let ProductionYear: Int?
            let CommunityRating: Double?
            let ProviderIds: [String: String]?
            let Genres: [String]?
            let People: [Person]?
            let ImageTags: [String: String]?
        }
        let Items: [Item]
        let TotalRecordCount: Int?
    }

    func titleMetadata() async throws -> [String: TitleMetadata] {
        var result = [String: TitleMetadata]()
        var offset = 0
        repeat {
            try Task.checkCancellation()
            let data = try await request(
                "Items",
                [
                    "userId": account.userID, "recursive": "true", "includeItemTypes": "Movie,Series",
                    "fields": "People,Genres,DateCreated,OriginalTitle,ProviderIds", "startIndex": String(offset), "limit": "250",
                    "enableUserData": "false", "enableImages": account.source == .jellyfin ? "true" : "false",
                    "imageTypeLimit": "1", "enableImageTypes": "Logo",
                ])
            let page = try JSONDecoder().decode(MetadataPage.self, from: data)
            let previous = result.count
            for row in page.Items {
                result[row.Id] = TitleMetadata(
                    genres: row.Genres ?? [], people: row.People?.compactMap(\.Name) ?? [],
                    rating: row.CommunityRating, year: row.ProductionYear, logo: row.ImageTags?["Logo"],
                    added: row.DateCreated, alias: row.Name, originalTitle: row.OriginalTitle, providerIDs: row.ProviderIds)
            }
            offset += page.Items.count
            if page.Items.isEmpty || offset >= (page.TotalRecordCount ?? offset) { break }
            guard previous < result.count else { throw PlaybackIssue.invalidData }
        } while true
        return result
    }

    func boxSets() async throws -> [Collection] {
        struct Page: Decodable {
            let Items: [Collection]
            let TotalRecordCount: Int?
        }
        var sets = [Collection]()
        var seen = Set<String>()
        repeat {
            try Task.checkCancellation()
            let data = try await request(
                "Items",
                [
                    "userId": account.userID, "recursive": "true", "includeItemTypes": "BoxSet",
                    "enableImages": "false", "enableUserData": "false", "sortBy": "SortName",
                    "startIndex": String(sets.count), "limit": "250",
                ])
            let page = try JSONDecoder().decode(Page.self, from: data)
            for item in page.Items {
                guard !item.serverID.isEmpty, seen.insert(item.serverID).inserted else { throw PlaybackIssue.invalidData }
                sets.append(item)
            }
            guard let count = page.TotalRecordCount else { break }
            guard sets.count <= count, !page.Items.isEmpty || sets.count == count else { throw PlaybackIssue.invalidData }
            if sets.count == count { break }
        } while true
        return sets
    }

    public func mark(_ film: Film, played: Bool) async throws {
        guard film.id.hasPrefix(account.id.uuidString + "/") else { throw PlaybackIssue.rejected }
        _ = try await request(
            "UserPlayedItems/\(film.itemID)", ["userId": account.userID],
            post: played ? Data("{}".utf8) : nil, delete: !played)
    }
}

/// A short mixed Home should offer different works on each shelf. Keep a
/// series together even across episodes and explicitly matched server copies.
public struct HomeSuggestions: Sendable {
    public let next: [Film]
    public let saved, picks, movies, shows, undated: [Catalogue.Title]
    public let episodes, history: [Film]

    public init(catalogue: Catalogue, discovery: LibraryDiscovery, matches: TitleMatches,
                continuing: [Film], next: [Film], saved: [Catalogue.Title], history: [Film],
                available: (Film) -> Bool) {
        var seen = Set(continuing.map { matches.group(for: $0) })
        func accept(_ item: Film) -> Bool {
            available(item) && seen.insert(matches.group(for: item)).inserted
        }
        self.next = next.filter(accept)
        self.saved = saved.filter { accept($0.suggested) }
        picks = discovery.recommendations.filter { accept($0.suggested) }
        movies = discovery.movies.filter { accept($0.suggested) }
        shows = discovery.shows.filter { accept($0.suggested) }
        episodes = discovery.episodes.filter(accept)
        self.history = history.filter(accept)

        // A server can omit both genre and import dates. Keep browsing
        // possible without describing an arbitrary work as new or personal.
        if picks.isEmpty && movies.isEmpty && shows.isEmpty {
            undated = catalogue.shelfSuggestions(recommendations: []) { film in
                catalogue.title(for: film)?.finished == false && accept(film)
            }.compactMap { catalogue.title(for: $0) }
        } else {
            undated = []
        }
    }
}
