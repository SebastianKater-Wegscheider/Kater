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
    private let groupKeys: [String: String]
    private let names: [String]
    private let channelKeys: [String]
    private let listings: [[String]]

    public let liveGroups: [LiveGroup]
    public let headings: [String: String]
    let liveRows: [String: [Int]]

    public init(_ input: [Channel] = [], preferences: LivePreferences = .init()) {
        var stations = [Channel]()
        stations.reserveCapacity(input.count)
        var groupRows = [String: [Int]]()
        var groupsInOrder = [LiveGroup]()
        var groupOffsets = [String: Int]()
        var pending = [String: String]()
        var sections = [String: String]()
        var seen = Set<String>()
        for channel in input {
            guard seen.insert(channel.id).inserted else { continue }
            let key = LiveGroup.key(channel)
            if !preferences.original, let title = Self.divider(channel.name) {
                pending[key] = title
                continue
            }
            if groupOffsets[key] == nil {
                groupOffsets[key] = groupsInOrder.count
                groupsInOrder.append(LiveGroup(channel))
            }
            if let offset = groupOffsets[key] { groupsInOrder[offset].count += 1 }
            if let heading = pending.removeValue(forKey: key) { sections[channel.id] = heading }
            groupRows[key, default: []].append(stations.count)
            stations.append(channel)
        }
        liveGroups = groupsInOrder
        liveRows = groupRows
        headings = sections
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
        groupKeys = Dictionary(uniqueKeysWithValues: buckets.keys.map { ($0, Self.key($0.searchKey)) })
        channelKeys = names.map(Self.key)
        end = last
    }

    private static func key(_ text: String) -> String {
        text.filter { $0.isLetter || $0.isNumber }
    }

    public func count(in group: String) -> Int {
        group.isEmpty ? channels.count : byGroup[group]?.count ?? 0
    }

    public func matchingGroups(_ query: String) -> [String] {
        let term = Self.key(query.searchKey)
        return term.isEmpty ? groups : groups.filter { groupKeys[$0]?.contains(term) == true }
    }

    /// Multi-word channel lookup ignores decorations in provider names and
    /// never scans the programme index. Preserve channel order for zapping.
    public func findChannels(_ query: String, in subset: [Channel]? = nil) async throws -> [Channel] {
        let words = query.searchKey.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let candidates = subset ?? channels
        guard !words.isEmpty else { return candidates }
        var matches: [Channel] = []
        for (offset, candidate) in candidates.enumerated() {
            if offset.isMultiple(of: 64) { try Task.checkCancellation() }
            guard let index = subset == nil ? offset : byID[candidate.id] else { continue }
            let name = channelKeys[index]
            if words.allSatisfy({ name.contains($0) || groupKeys[candidate.group]?.contains($0) == true }) {
                matches.append(channels[index])
            }
        }
        return matches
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
