// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15 && (KATER_TEST || DEBUG)
import Foundation

/// A provider's completion event does not grant playback. Resolve only
/// against currently visible, user-scoped library entries after a fresh scan.
public enum RequestAvailability {
    public struct Editions: Sendable {
        public let exact: [Audiobook]
        public let alternatives: [Audiobook]
    }

    private static func normalized(_ text: String?) -> String? {
        guard let value = text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !value.isEmpty else { return nil }
        return value
    }

    private static func language(_ text: String?) -> String? {
        switch normalized(text) {
        case "german", "deutsch", "de-de", "de-at", "de-ch", "ger", "deu": "de"
        case "english", "englisch", "en-us", "en-gb", "eng": "en"
        case let value: value
        }
    }

    public static func recordings(_ wanted: RequestTitle, delivered: String?, books: [Audiobook]) -> Editions {
        guard wanted.reliable, wanted.kind == .audiobook else { return Editions(exact: [], alternatives: []) }
        var exact = [Audiobook]()
        var other = [Audiobook]()
        for book in books where book.duration > 0 && !book.needsFileCheck && book.fileCount != 0 {
            let code = book.asin?.uppercased()
            let requested = code == wanted.externalID
            let alternative = delivered != nil && code == delivered
            let similar = normalized(book.title) == normalized(wanted.title) && normalized(book.author) == normalized(wanted.author)
            guard requested || alternative || similar else { continue }
            let voice = normalized(wanted.narrator)
            let locale = language(wanted.language)
            let agrees = (voice == nil || normalized(book.narrator) == voice)
                && (locale == nil || language(book.language) == locale)
                && (wanted.abridged == nil || book.abridged == wanted.abridged)
                && (wanted.minutes.map { $0 > 0 && abs(Double($0) * 60 - book.duration) <= 120 } ?? true)
            if requested && agrees {
                exact.append(book)
            } else {
                other.append(book)
            }
        }
        return Editions(exact: exact, alternatives: other)
    }

    public static func video(_ wanted: RequestTitle, visible: [Film], metadata: [String: TitleMetadata]) -> [Film] {
        guard wanted.reliable, wanted.service == .seerr else { return [] }
        return visible.filter { film in
            guard film.isEpisode == (wanted.kind == .tv),
                  let ids = metadata[film.titleItemID]?.providerIDs else { return false }
            let tmdb = Set(ids.filter { $0.key.lowercased() == "tmdb" }.map(\.value))
            return tmdb == [wanted.externalID]
        }
    }

    public static func access(_ season: RequestTitle.Season, in episodes: [Film]) -> MediaRequest.Access {
        let local = episodes.filter { $0.isEpisode && $0.seasonNumber == season.id }
        guard !local.isEmpty else { return .missing }
        let numbers = Set(local.compactMap(\.episodeNumber).filter { $0 > 0 && $0 <= season.count })
        guard season.count > 0, numbers.count == season.count else { return .partial }
        return .playable(resumable: local.contains { $0.position > 0 })
    }
}
#endif
