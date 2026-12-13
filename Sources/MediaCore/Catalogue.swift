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
        public var startingSeason: Int { suggested.seasonIndex }
    }

    public let movies: [Title]
    public let shows: [Title]
    private let byID: [String: Title]
    public subscript(id: String) -> Title? { byID[id] }

    public init(_ films: [Film] = [], resumeIDs: [String] = []) {
        var ranks = [String: Int]()
        for (index, id) in resumeIDs.enumerated() where ranks[id] == nil { ranks[id] = index }
        var groups = [String: [Film]]()
        var singles = [Title]()
        var seen = Set<String>()
        for film in films where seen.insert(film.id).inserted {
            if film.isEpisode {
                groups[film.seriesKey, default: []].append(film)
            } else {
                singles.append(Title(id: film.id, artwork: film, seasons: [], suggested: film, year: film.year))
            }
        }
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
            let next = active ?? ordered.first(where: { $0.played != true }) ?? first
            return Title(id: key, artwork: first, seasons: seasons, suggested: next, year: first.year)
        }
        func precedes(_ a: Title, _ b: Title) -> Bool {
            let comparison = a.name.localizedStandardCompare(b.name)
            return comparison == .orderedSame ? a.id < b.id : comparison == .orderedAscending
        }
        movies = singles.sorted(by: precedes)
        shows = series.sorted(by: precedes)
        byID = Dictionary(uniqueKeysWithValues: (movies + shows).map { ($0.id, $0) })
    }
}

extension Film {
    public var runningTime: String? {
        guard duration.isFinite, duration > 0, duration < 1e10 else { return nil }
        let minutes = max(1, Int((duration / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    fileprivate var seriesKey: String {
        let scope = id.split(separator: "/").first.map(String.init) ?? ""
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
