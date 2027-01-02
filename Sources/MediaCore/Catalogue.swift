import Foundation

/// A series occupies one place in the catalogue. Continue Watching still points to a single playable item.
public struct Catalogue: Sendable {
    public struct Season: Identifiable, Sendable {
        public let id: Int
        public let episodes: [Film]
        public var name: String { id == 0 ? "Specials" : "Season \(id)" }
    }

    public struct Title: Identifiable, Sendable {
        public let id: String
        public let artwork: Film
        public let seasons: [Season]
        public let suggested: Film
        public let year: Int?
        public var name: String { artwork.name }
        public var series: Bool { !seasons.isEmpty }
        public var finished: Bool {
            series ? seasons.allSatisfy { $0.episodes.allSatisfy { $0.played == true } } : artwork.played == true
        }
        public var detail: String {
            if series {
                let count = seasons.filter { $0.id != 0 }.count
                if count == 0 { return "Specials" }
                return count == 1 ? "1 season" : "\(count) seasons"
            }
            return [year.map(String.init), artwork.runningTime].compactMap { $0 }.joined(separator: " · ")
        }
        public var itemID: String { artwork.titleItemID }
        var regularEpisodes: [Film] { seasons.filter { $0.id > 0 }.flatMap(\.episodes) }
        public var startingSeason: Int { suggested.seasonIndex }
    }

    public let movies: [Title]
    public let shows: [Title]
    public let recentlyAdded: [Title]
    let recentMovies: [Title]
    let recentShows: [Title]
    let recentEpisodes: [Film]
    public let nextUp: [Film]
    private let byID: [String: Title]
    public subscript(id: String) -> Title? { byID[id] }

    public func title(for film: Film) -> Title? { byID[film.isEpisode ? film.seriesKey : film.id] }

    /// Fill the TV preview after recommendations and recent additions.
    /// Older libraries may have neither viewing history nor addition dates.
    public func shelfSuggestions(recommendations: [Title], include: (Film) -> Bool) -> [Film] {
        var result = [Film]()
        var seen = Set<String>()
        func append(_ title: Title) {
            guard result.count < 6, seen.insert(title.id).inserted, include(title.suggested) else { return }
            result.append(title.suggested)
        }
        for title in recommendations + recentlyAdded { append(title) }
        for index in 0..<max(movies.count, shows.count) {
            if result.count == 6 { break }
            if movies.indices.contains(index) { append(movies[index]) }
            if shows.indices.contains(index) { append(shows[index]) }
        }
        return result
    }

    /// The playback queue follows the episode being viewed, even during a rewatch.
    /// Do not jump from a finale into extras or another show.
    public func following(_ film: Film) -> Film? {
        guard film.isEpisode, film.episodeIndex != Int.max, let show = title(for: film) else { return nil }
        let episodes =
            film.seasonIndex == 0 ? show.seasons.first(where: { $0.id == 0 })?.episodes ?? [] : show.regularEpisodes
        guard let i = episodes.firstIndex(where: { $0.id == film.id }), i + 1 < episodes.count else { return nil }
        let next = episodes[i + 1]
        guard next.episodeIndex != Int.max,
            next.seasonIndex != film.seasonIndex || next.episodeIndex > film.episodeIndex
        else { return nil }
        return next
    }

    public init(_ films: [Film] = [], resumeIDs: [String] = [], nextIDs: [String]? = nil) {
        var ranks = [String: Int]()
        for (index, id) in resumeIDs.enumerated() where ranks[id] == nil { ranks[id] = index }
        var groups = [String: [Film]]()
        var singles = [Title]()
        var seen = Set<String>()
        var added = [String: Date]()
        var lastPlayed = [String: String]()
        var byItem = [String: Film]()
        var continuing = Set<String>()
        var datedEpisodes = [(offset: Int, date: Date)]()
        let requested = Set(nextIDs ?? [])
        // Share the series key and date across the title, activity and episode rows.
        // Only the server's Next Up candidates need an additional lookup table.
        for (offset, film) in films.enumerated() {
            let episode = film.isEpisode
            let key = episode ? film.seriesKey : film.id
            if let date = film.addedDate {
                added[key] = max(added[key] ?? date, date)
                if episode { datedEpisodes.append((offset, date)) }
            }
            if episode {
                if requested.contains(film.id) { byItem[film.id] = film }
                if film.hasProgress { continuing.insert(key) }
                if let date = film.lastPlayed { lastPlayed[key] = max(lastPlayed[key] ?? "", date) }
            }
            guard seen.insert(film.id).inserted else { continue }
            if episode {
                groups[key, default: []].append(film)
            } else {
                singles.append(Title(id: film.id, artwork: film, seasons: [], suggested: film, year: film.year))
            }
        }
        datedEpisodes.sort {
            if $0.date != $1.date { return $0.date > $1.date }
            return films[$0.offset].id < films[$1.offset].id
        }
        recentEpisodes = datedEpisodes.prefix(18).map { films[$0.offset] }
        let series: [Title] = groups.compactMap { key, items in
            let buckets = Dictionary(grouping: items, by: \.seasonIndex)
            let seasons = buckets.keys.sorted { a, b in
                if a == 0 || b == 0 { return b == 0 && a != 0 }
                return a < b
            }.map { number in
                Season(
                    id: number,
                    episodes: (buckets[number] ?? []).sorted {
                        if $0.episodeIndex != $1.episodeIndex { return $0.episodeIndex < $1.episodeIndex }
                        return $0.title.localizedStandardCompare($1.title) == .orderedAscending
                    })
            }
            let ordered = seasons.flatMap(\.episodes)
            guard let first = ordered.first else { return nil }
            let active = ordered.filter(\.hasProgress).min { (ranks[$0.id] ?? Int.max) < (ranks[$1.id] ?? Int.max) }
            let regular = ordered.filter { $0.seasonIndex > 0 }
            let candidates = regular.isEmpty ? ordered : regular
            let next = active ?? candidates.first(where: { $0.played != true }) ?? first
            return Title(id: key, artwork: first, seasons: seasons, suggested: next, year: first.year)
        }
        func precedes(_ a: Title, _ b: Title) -> Bool {
            let comparison = a.name.localizedStandardCompare(b.name)
            return comparison == .orderedSame ? a.id < b.id : comparison == .orderedAscending
        }
        movies = singles.sorted(by: precedes)
        shows = series.sorted(by: precedes)
        let titles = movies + shows
        byID = Dictionary(uniqueKeysWithValues: titles.map { ($0.id, $0) })
        // Home and Library share the latest playable addition per title.
        // Split the rows before applying the mixed Library limit.
        let additions = titles.compactMap { title in
            added[title.id].map { (title, $0) }
        }.sorted { $0.1 > $1.1 }.map(\.0)
        recentlyAdded = Array(additions.prefix(24))
        recentMovies = Array(additions.lazy.filter { !$0.series }.prefix(18))
        recentShows = Array(additions.lazy.filter(\.series).prefix(18))
        var next: [Film] = []
        // Use the server's viewing order first. Older servers and saved shelves
        // may lack Next Up, so also consider locally known watched episodes.
        for id in nextIDs ?? [] {
            if let film = byItem[id], film.played != true, film.seasonIndex > 0,
                continuing.insert(film.seriesKey).inserted
            {
                next.append(film)
            }
        }
        for show in shows.sorted(by: { (lastPlayed[$0.id] ?? "") > (lastPlayed[$1.id] ?? "") })
        where !continuing.contains(show.id) {
            let regular = show.regularEpisodes
            guard let last = regular.lastIndex(where: { $0.played == true }),
                let film = regular.dropFirst(last + 1).first(where: { $0.played != true })
            else { continue }
            next.append(film)
        }
        nextUp = next
    }
}

extension Film {
    // Providers vary in fractional precision and UTC offset. Older shelves
    // can also contain a calendar date without a time.
    var addedDate: Date? {
        guard let added else { return nil }
        if added.utf8.count == 10 {
            return try? Date.ISO8601FormatStyle().year().month().day().parse(added)
        }
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: added.contains(".")).parse(added)
    }

    public var runningTime: String? {
        guard duration.isFinite, duration > 0, duration < 1e10 else { return nil }
        let minutes = max(1, Int((duration / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    fileprivate var seriesKey: String {
        // Server IDs have a short ASCII scope and an opaque suffix. Avoid
        // walking the suffix or allocating a split array for every episode.
        let scope: Substring
        if let slash = id.utf8.firstIndex(of: 0x2F), slash != id.startIndex {
            scope = id[..<slash]
        } else {
            scope = id.split(separator: "/", maxSplits: 1).first ?? ""
        }
        if let seriesID, !seriesID.isEmpty { return "series/\(scope)/\(seriesID)" }
        if let series, !series.isEmpty { return "name/\(scope)/\(series.lowercased())" }
        return "single/\(id)"
    }
    // Fall back to the episode code stored by earlier builds.
    public var seasonIndex: Int {
        seasonNumber ?? (episode?.split(separator: " ").first.flatMap { Int($0.dropFirst()) }) ?? 1
    }
    public var episodeIndex: Int {
        episodeNumber ?? (episode?.split(separator: " ").last.flatMap { Int($0.dropFirst()) }) ?? Int.max
    }
}
