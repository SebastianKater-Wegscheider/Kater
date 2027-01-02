import Foundation

/// A match links catalogue entries. A playable file always retains both the
/// owning film and its own server version ID, even when titles are grouped.
public struct PlayableFile: Identifiable, Sendable {
    public let film: Film
    public let version: PlaybackVersion
    public var id: String { film.id + "/" + version.id }
    public init(film: Film, version: PlaybackVersion) {
        self.film = film
        self.version = version
    }
}

public enum MatchCorrection: Codable, Equatable, Sendable {
    case separate
    case group(UUID)
}

public struct TitleMatches: Sendable {
    private var groups = [String: [Catalogue.Title]]()
    private var identifiers = [String: String]()

    private static func identifiers(_ metadata: TitleMetadata?) -> [String: String] {
        identifiers(metadata?.providerIDs ?? [:])
    }

    static func identifiers(_ values: [String: String]) -> [String: String] {
        var ids = [String: String]()
        for (provider, raw) in values {
            let name = provider.lowercased()
            let value = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            switch name {
            case "imdb":
                guard value.hasPrefix("tt"), (9...14).contains(value.count),
                    value.dropFirst(2).allSatisfy({ $0.isASCII && $0.isNumber }),
                    let number = Int(value.dropFirst(2)), number > 0 else { continue }
            case "tmdb", "tvdb":
                guard let number = Int(value), number > 0, String(number) == value else { continue }
            default: continue
            }
            if let existing = ids[name], existing != value { return [:] }
            ids[name] = value
        }
        return ids
    }

    public init(
        catalogue: Catalogue = Catalogue(), metadata: [String: TitleMetadata] = [:],
        corrections: [String: MatchCorrection] = [:]
    ) {
        guard !metadata.isEmpty || !corrections.isEmpty else { return }
        var values = [String: [String: String]]()
        var buckets = [String: [Catalogue.Title]]()
        for title in catalogue.movies + catalogue.shows {
            let key = title.artwork.scopedTitleID
            let type = title.series ? "series/" : "movie/"
            let group: String
            switch corrections[key] {
            case .separate: continue
            case .group(let id): group = type + "manual/" + id.uuidString
            case nil:
                let ids = Self.identifiers(metadata[key])
                if let provider = ["imdb", "tmdb", "tvdb"].first(where: { ids[$0] != nil }),
                    let value = ids[provider] {
                    group = type + provider + "/" + value
                    values[key] = ids
                } else {
                    continue
                }
            }
            buckets[group, default: []].append(title)
        }
        for (group, titles) in buckets where titles.count > 1 {
            // A second, conflicting identifier makes the entire candidate set ambiguous.
            let conflict = ["imdb", "tmdb", "tvdb"].contains { provider in
                Set(titles.compactMap { values[$0.artwork.scopedTitleID]?[provider] }).count > 1
            }
            if conflict { continue }
            for title in titles.sorted(by: { $0.id < $1.id }) {
                let key = title.artwork.scopedTitleID
                identifiers[key] = group
                groups[group, default: []].append(title)
            }
        }
    }

    public var hasLinkedTitles: Bool { !groups.isEmpty }

    public func group(for film: Film) -> String {
        let key = film.scopedTitleID
        return identifiers[key] ?? key
    }

    public func copies(of film: Film) -> [Catalogue.Title] {
        groups[group(for: film)] ?? []
    }

    public func versions(of film: Film) -> [Film] {
        let titles = copies(of: film)
        guard !titles.isEmpty else { return [film] }
        if !film.isEpisode { return titles.map(\.artwork) }
        guard let season = film.seasonNumber, season >= 0,
            let number = film.episodeNumber, number > 0 else { return [film] }
        let matches = titles.compactMap { title -> Film? in
            let candidates = title.seasons.first { $0.id == season }?.episodes.filter {
                $0.seasonNumber == season && $0.episodeNumber == number
            } ?? []
            return candidates.count == 1 ? candidates.first : nil
        }
        return matches.contains(where: { $0.id == film.id }) ? matches : [film]
    }

    public func unique(_ titles: [Catalogue.Title]) -> [Catalogue.Title] {
        var seen = Set<String>()
        return titles.filter { seen.insert(group(for: $0.artwork)).inserted }
    }
}
