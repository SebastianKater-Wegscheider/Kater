import Foundation

/// A provider may return only a single name and overview. Preserve those fields
/// in the stored shelf and resolve presentation separately, including offline.
public struct MediaLanguage: Equatable, Sendable {
    public let language: String?
    public let originalTitles: Bool

    public init(language: String? = nil, originalTitles: Bool = false) {
        self.language = language.flatMap(Self.validTag)
        self.originalTitles = originalTitles
    }

    static func validTag(_ language: String) -> String? {
        let tag = language.replacingOccurrences(of: "_", with: "-")
        let parts = tag.split(separator: "-", omittingEmptySubsequences: false)
        guard tag.count <= 64, let first = parts.first, (2...8).contains(first.count),
            first.allSatisfy({ $0.isASCII && $0.isLetter }),
            parts.dropFirst().allSatisfy({ part in
                (1...8).contains(part.count) && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
            }) else { return nil }
        return tag
    }

    static func first(_ strings: String?...) -> String? {
        for case let text? in strings {
            guard let first = text.unicodeScalars.first, let last = text.unicodeScalars.last else { continue }
            let spaces = CharacterSet.whitespacesAndNewlines
            if !spaces.contains(first), !spaces.contains(last) { return text }
            let value = text.trimmingCharacters(in: spaces)
            if !value.isEmpty { return value }
        }
        return nil
    }

    public func display(_ film: Film, metadata: TitleMetadata?) -> Film {
        var copy = film
        // Old shelves stored the original film name in title and the library name in alias.
        let primary = film.isEpisode ? nil : metadata?.alias
        let alternate = film.isEpisode ? nil : metadata?.originalTitle
        let local = Self.first(primary, film.title) ?? film.title
        let original = Self.first(film.originalTitle, alternate, film.title)
        copy.title = originalTitles ? original ?? local : local
        copy.originalTitle = original
        if film.isEpisode {
            let series = Self.first(metadata?.alias, film.series)
            copy.series = originalTitles ? Self.first(metadata?.originalTitle, series) : series
        }
        return copy
    }
}
