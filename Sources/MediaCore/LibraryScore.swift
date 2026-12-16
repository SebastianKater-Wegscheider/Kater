import Foundation

/// Never infer a provider from a generic library score or a title identifier.
public struct LibraryScore: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable {
        case imdb = "IMDb"
        case tmdb = "TMDB"
        case critics = "Rotten Tomatoes · Critics"
        case audience = "Rotten Tomatoes · Audience"
        case library = "Library"
    }
    public let source: Source
    public let value: Double
    public let scale: Int

    init?(_ source: Source, value: Double?, scale: Int) {
        guard let value, value.isFinite, (1...100).contains(scale), (0...Double(scale)).contains(value) else { return nil }
        self.source = source
        self.value = value
        self.scale = scale
    }

    public var label: String {
        source.rawValue + " " + value.formatted(.number.precision(.fractionLength(0...1))) + "/" + String(scale)
    }

    static func nfo(_ name: String) -> Source? {
        switch name.lowercased() {
        case "imdb": .imdb
        case "tmdb", "themoviedb": .tmdb
        case "tomatometerallcritics", "tomatometer", "rottentomatoes": .critics
        case "tomatometerallaudience", "tomatometeraudience", "rottentomatoesaudience": .audience
        default: nil
        }
    }

    static func plex(_ image: String?, value: Double?, audience: Bool) -> Self? {
        let source: Source
        switch image?.lowercased() {
        case "imdb://image.rating": source = .imdb
        case "themoviedb://image.rating", "tmdb://image.rating": source = .tmdb
        case .some(let tag) where tag.hasPrefix("rottentomatoes://image.rating."):
            source = audience ? .audience : .critics
        default: return nil
        }
        return Self(source, value: value, scale: 10)
    }

    public static func library(_ value: Double?) -> Self? {
        guard let value, value > 0 else { return nil }
        return Self(.library, value: value, scale: 10)
    }
}
