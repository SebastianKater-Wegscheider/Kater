import Foundation

/// Saved groups belong to a single account. A fixed sequence uses server item
/// IDs, so a temporary gap in a refresh does not edit the sequence.
public struct LibraryGroup: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var series: Bool
    public var rule: LibraryFilter?
    public var order: [String]
    public init(name: String, series: Bool, rule: LibraryFilter? = nil, order: [String] = []) {
        self.name = name
        self.series = series
        self.rule = rule
        self.order = order
    }

    public func members(in titles: [Catalogue.Title], metadata: [String: TitleMetadata]) -> [Catalogue.Title] {
        let eligible = titles.filter { $0.series == series }
        if let rule {
            return eligible.filter { rule.includes($0, metadata: metadata[$0.artwork.scopedTitleID]) }
        }
        let lookup = Dictionary(eligible.map { ($0.itemID, $0) }, uniquingKeysWith: { first, _ in first })
        return order.compactMap { lookup[$0] }
    }

    /// Suggestions only. Similar names never imply shared watch history.
    public static func franchises(in titles: [Catalogue.Title]) -> [LibraryGroup] {
        let movies = titles.filter { !$0.series }
        func prefix(_ title: Catalogue.Title) -> String {
            let name = title.name.components(separatedBy: ": ").first ?? title.name
            return name.replacingOccurrences(of: #" (?:(?:Part|Chapter) )?(?:[2-9]|II|III|IV|V|VI|VII|VIII|IX|X)$"#,
                with: "", options: .regularExpression)
        }
        let groups = Dictionary(grouping: movies, by: prefix)
        return groups.compactMap { key, films in
            guard key.count >= 3, films.count > 1, Set(films.map(\.name)).count > 1 else { return nil }
            let ordered = films.sorted { ($0.year ?? .max, $0.name, $0.id) < ($1.year ?? .max, $1.name, $1.id) }
            return LibraryGroup(name: key, series: false, order: ordered.map(\.itemID))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
