import Foundation

extension String {
    public var searchKey: String {
        folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: .current)
    }
}

/// A snapshot of one provider refresh in original channel order.
public struct StationIndex: Sendable {
    public struct Match: Identifiable, Sendable {
        public let channel: Channel
        public let shows: [Programme]
        public let nameMatch: Bool
        public var id: String { channel.id }
    }
    public let revision = UUID()
    public let channels: [Channel]
    public let groups: [String]
    public let end: Date?
    private let byID: [String: Int]
    private let byGroup: [String: [Int]]
    private let names: [String]
    private let listings: [[String]]

    public init(_ stations: [Channel] = []) {
        channels = stations
        var rows = [String: Int]()
        var buckets = [String: [Int]]()
        var names = [String]()
        var listings = [[String]]()
        var titles = [String: String]()
        var last: Date?
        for (i, station) in stations.enumerated() {
            rows[station.id] = i
            if !station.group.isEmpty { buckets[station.group, default: []].append(i) }
            names.append(station.name.searchKey)
            listings.append(
                station.programmes.map { show in
                    if show.end > (last ?? .distantPast) { last = show.end }
                    let text = show.title + (show.subtitle.map { " " + $0 } ?? "")
                    if let result = titles[text] { return result }
                    let result = text.searchKey
                    if titles.count < 8192 { titles[text] = result }
                    return result
                })
        }
        self.names = names
        self.listings = listings
        self.byID = rows
        self.byGroup = buckets
        groups = buckets.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        end = last
    }

    public subscript(_ id: String) -> Channel? { byID[id].map { channels[$0] } }

    public func stations(group: String = "", favourites: Set<String>? = nil) -> [Channel] {
        if let favourites {
            return favourites.compactMap { byID[$0] }.sorted().compactMap {
                group.isEmpty || channels[$0].group == group ? channels[$0] : nil
            }
        }
        if group.isEmpty { return channels }
        return (byGroup[group] ?? []).map { channels[$0] }
    }

    public func search(
        _ term: String, in subset: [Channel]? = nil, now: Date = Date(),
        programmes: Bool = true, includeChannelSchedule: Bool = false
    ) async throws -> [Match] {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines).searchKey
        guard !term.isEmpty else { return [] }
        var result = [Match]()
        for (offset, candidate) in (subset ?? channels).enumerated() {
            if offset.isMultiple(of: 64) { try Task.checkCancellation() }
            guard let index = subset == nil ? offset : byID[candidate.id] else { continue }
            let nameMatch = names[index].contains(term)
            var found = [Programme]()
            if programmes {
                for (i, text) in listings[index].enumerated() {
                    guard (includeChannelSchedule && nameMatch) || text.contains(term) else { continue }
                    let show = channels[index].programmes[i]
                    if show.end > now { found.append(show) }
                }
            }
            if nameMatch || !found.isEmpty {
                result.append(Match(channel: channels[index], shows: found, nameMatch: nameMatch))
            }
        }
        return result
    }
}
