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
    public let visibleGroups: [LiveGroup]
    public let lineup: [Channel]
    private let variants: LiveVariants
    private let aliases: [String: (key: String, numbers: [String])]
    private let groupIDs: [String]
    public let headings: [String: String]
    let liveRows: [String: [Int]]
    private let searchRows: [String: [Int]]

    public init(_ input: [Channel] = [], preferences: LivePreferences = .init()) {
        let options = preferences.original ? LiveOrganisation() : preferences.organisation
        var stations = [Channel]()
        stations.reserveCapacity(input.count)
        var groupRows = [String: [Int]]()
        var ids = [String]()
        ids.reserveCapacity(input.count)
        var names = [String]()
        names.reserveCapacity(input.count)
        var labels = [StationLabel]()
        labels.reserveCapacity(input.count)
        var groupsInOrder = [LiveGroup]()
        var groupOffsets = [String: Int]()
        var pending = [String: String]()
        var sections = [String: String]()
        var seen = Set<String>()
        seen.reserveCapacity(input.count)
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
            guard let offset = groupOffsets[key] else { continue }
            groupsInOrder[offset].count += 1
            guard !options.hidden.contains(key) else { continue }
            ids.append(groupsInOrder[offset].id)
            // Share compatibility normalization between quality detection and search.
            let normalized = channel.name.precomposedStringWithCompatibilityMapping
            labels.append(StationLabel(channel.name, normalized: normalized))
            names.append(normalized.searchKey)
            if let heading = pending.removeValue(forKey: key) { sections[channel.id] = heading }
            stations.append(channel)
        }
        let variants = LiveVariants(stations, groupIDs: ids, labels: labels, options: options)
        self.variants = variants
        groupIDs = ids
        aliases = options.aliases.mapValues {
            let words = $0.stationTokens
            return (words.joined(), words.filter { $0.allSatisfy(\.isNumber) })
        }
        // Only a combined lineup needs a second set of offsets. Scoped
        // searches still include every stream without scanning other groups.
        var alternatives = [String: [Int]]()
        if !variants.suppressed.isEmpty {
            for i in stations.indices { alternatives[ids[i], default: []].append(i) }
        }
        var shown: [Channel] = []
        if !variants.suppressed.isEmpty { shown.reserveCapacity(stations.count - variants.suppressed.count) }
        for i in stations.indices where !variants.suppressed.contains(i) {
            let slot = variants.replacement[i] ?? i
            groupRows[ids[i], default: []].append(slot)
            if !variants.suppressed.isEmpty { shown.append(stations[slot]) }
            if slot != i, let header = sections[stations[i].id] { sections[stations[slot].id] = header }
        }
        lineup = variants.suppressed.isEmpty ? stations : shown
        for offset in groupsInOrder.indices {
            if let count = groupRows[groupsInOrder[offset].id]?.count { groupsInOrder[offset].count = count }
        }
        if !options.order.isEmpty {
            let order = Dictionary(options.order.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
            groupsInOrder.sort { (order[$0.id] ?? .max) < (order[$1.id] ?? .max) }
        }
        liveGroups = groupsInOrder
        visibleGroups = groupsInOrder.filter { !options.hidden.contains($0.id) }
        liveRows = groupRows
        searchRows = alternatives.isEmpty ? groupRows : alternatives
        headings = sections
        channels = stations
        var rows = [String: Int]()
        var buckets = [String: [Int]]()
        var listings = [[String]]()
        rows.reserveCapacity(stations.count)
        listings.reserveCapacity(stations.count)
        var titles = [String: String]()
        var last: Date?
        for (i, station) in stations.enumerated() {
            rows[station.id] = i
            if !station.group.isEmpty { buckets[station.group, default: []].append(i) }
            listings.append(
                station.programmes.map { show in
                    if show.end > (last ?? .distantPast) { last = show.end }
                    let text = show.title + (show.subtitle.map { " " + $0 } ?? "")
                    if let result = titles[text] { return result }
                    let result = text.stationKey
                    if titles.count < 8192 { titles[text] = result }
                    return result
                })
        }
        self.names = names
        self.listings = listings
        self.byID = rows
        self.byGroup = buckets
        groups = buckets.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        groupKeys = Dictionary(uniqueKeysWithValues: buckets.keys.map { ($0, Self.key($0.stationKey)) })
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
        let term = Self.key(query.stationKey)
        return term.isEmpty ? groups : groups.filter { groupKeys[$0]?.contains(term) == true }
    }

    /// Multi-word channel lookup ignores decorations in provider names and
    /// never scans the programme index. Preserve channel order for zapping.
    public func findChannels(_ query: String, in subset: [Channel]? = nil) async throws -> [Channel] {
        var words = [String]()
        for token in query.stationTokens {
            if token == "hd", words.last == "full" { words[words.count - 1] = "fhd" }
            else { words.append(token) }
        }
        let candidates = subset ?? channels
        guard !words.isEmpty else { return candidates }
        let parts = words.map { ($0, StreamQuality(token: $0), $0.allSatisfy(\.isNumber)) }
        var matches: [Channel] = []
        for (offset, candidate) in candidates.enumerated() {
            if offset.isMultiple(of: 64) { try Task.checkCancellation() }
            guard let index = subset == nil ? offset : byID[candidate.id] else { continue }
            let name = channelKeys[index]
            let alias = aliases.isEmpty ? nil : aliases[groupIDs[index]]
            if parts.allSatisfy({ word, tag, number in
                if let tag, let quality = variants.labels[index].quality { return tag == quality }
                if number {
                    let inAlias = alias?.numbers.contains(word) == true
                    guard inAlias || name.contains(word) || candidate.group.contains(word) else { return false }
                    // Station numbers outrank group numbers. Ignore quality badges such as 4K.
                    let label = variants.labels[index]
                    let title = label.quality == nil ? names[index] : label.title
                    let numbers = title.split(whereSeparator: { !$0.isNumber })
                    if !numbers.isEmpty { return numbers.contains(Substring(word)) }
                    return inAlias
                        || candidate.group.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(Substring(word))
                }
                return name.contains(word) || groupKeys[candidate.group]?.contains(word) == true
                    || alias?.key.contains(word) == true
            }) {
                matches.append(channels[index])
            }
        }
        return matches
    }

    public func label(for channel: Channel) -> StationLabel {
        byID[channel.id].map { variants.labels[$0] } ?? StationLabel(channel.name)
    }

    public func versions(of channel: Channel) -> [Channel] {
        guard let i = byID[channel.id], let set = variants.members[i] else { return [] }
        return set.map { channels[$0] }
    }

    public func family(of channel: Channel) -> String? {
        byID[channel.id].flatMap { variants.family[$0] }
    }

    public func groupID(of channel: Channel) -> String? {
        byID[channel.id].map { groupIDs[$0] }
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
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines).stationKey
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

extension StationIndex {
    public struct LiveResults: Sendable {
        public var groups: [LiveGroup] = []
        public var stations: [Channel] = []
        public var programmes: [String: Programme] = [:]
        public init() {}
    }

    /// The main browser ranks matches; in-player channel stepping uses the
    /// original index order. Keep guide scanning off the main actor.
    public func liveSearch(_ query: String, scope: String, preferences: LivePreferences,
        favourites: Set<String>, now: Date) async throws -> LiveResults {
        var result = LiveResults()
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).stationKey
        guard !term.isEmpty else { return result }
        if scope.isEmpty {
            result.groups = visibleGroups.filter {
                $0.matches(term, alias: preferences.original ? nil : preferences.organisation.aliases[$0.id])
            }
        }
        let subset: [Channel]?
        switch scope {
        case "": subset = nil
        case LivePreferences.favourites, LivePreferences.recent:
            subset = liveChannels(in: scope, favourites: favourites, recent: preferences.recentIDs)
        default:
            // Explicit searches can still target a non-preferred stream.
            subset = (searchRows[scope] ?? []).map { channels[$0] }
        }
        let hits = try await findChannels(term, in: subset)
        var seen = Set(hits.map(\.id))
        var schedules = [Channel]()
        let candidates = subset ?? channels
        for (offset, candidate) in candidates.enumerated() {
            if offset.isMultiple(of: 64) { try Task.checkCancellation() }
            guard !candidate.programmes.isEmpty, let row = subset == nil ? offset : byID[candidate.id] else { continue }
            if let i = listings[row].indices.first(where: {
                listings[row][$0].contains(term) && candidate.programmes[$0].end > now
            }) {
                result.programmes[candidate.id] = candidate.programmes[i]
                if seen.insert(candidate.id).inserted { schedules.append(candidate) }
            }
        }
        func ranked(_ items: [Channel]) -> [Channel] {
            var priority: [Channel] = []
            var regular: [Channel] = []
            for item in items {
                if favourites.contains(item.id) || preferences.visits[item.id] != nil { priority.append(item) }
                else { regular.append(item) }
            }
            priority.sort { lhs, rhs in
                let a = favourites.contains(lhs.id)
                let b = favourites.contains(rhs.id)
                if a != b { return a }
                return preferences.visits[lhs.id, default: 0] > preferences.visits[rhs.id, default: 0]
            }
            return priority + regular
        }
        result.stations = ranked(hits) + ranked(schedules)
        return result
    }
}
