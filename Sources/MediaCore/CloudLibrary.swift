import Foundation

public struct CloudCollection: Codable, Equatable, Sendable {
    public let name: String
    public let series: Bool
    public let rule: LibraryFilter?
    public let order: [String]
}

extension CloudSnapshot {
    /// Resolve within a single authenticated account. A title, year or artwork
    /// match alone never authorises a correction or a watchlist entry.
    public mutating func readTitles(scope: String, shelf: Shelf, profile: CloudProfile) {
        guard matches[scope] != nil, shelf.accessRevoked != true else { return }
        let saved = shelf.effectiveSavedTitles
        let titles = Set(shelf.films.map(\.titleItemID)).subtracting(shelf.hiddenTitles ?? [])
        let groups = shelf.groups ?? []
        var wanted = Set(groups.flatMap(\.order))
        wanted.formUnion(saved)
        wanted.formUnion(shelf.matchCorrections?.keys.map { $0 } ?? [])
        let remote = profile.records.filter { $0.key.scope == scope && $0.key.kind.category == .library }
        var references = Set(remote.keys.map(\.item))
        for record in remote.values {
            if case .collection(let group) = record.value { references.formUnion(group.order) }
        }
        var tokens: [String: String] = [:]
        for item in titles where !references.isEmpty || wanted.contains(item) {
            let token = profile.token(item)
            guard references.contains(token) || wanted.contains(item) else { continue }
            tokens[item] = token
            let star = CloudKey(.saved, scope, token)
            let correction = CloudKey(.correction, scope, token)
            addresses[star] = item
            addresses[correction] = item
            set(star, saved.contains(item) ? .marked : nil)
            set(correction, shelf.matchCorrections?[item].map(CloudValue.correction))
        }

        let ids = Set(groups.map(\.id)).union(remote.keys.compactMap {
            $0.kind == .collection ? UUID(uuidString: $0.item) : nil
        })
        for id in ids {
            let key = CloudKey(.collection, scope, id.uuidString)
            if case .collection(let incoming) = remote[key]?.value,
                !incoming.order.allSatisfy({ addresses[CloudKey(.saved, scope, $0)] != nil }) { continue }
            guard let group = groups.first(where: { $0.id == id }) else { set(key, nil); continue }
            let order = group.order.compactMap { tokens[$0] }
            guard order.count == group.order.count, CloudProfile.safeLabel(group.name),
                group.rule.map({ $0.genre.isEmpty || CloudProfile.safeLabel($0.genre) }) ?? true else { continue }
            set(key, .collection(CloudCollection(name: group.name, series: group.series, rule: group.rule, order: order)))
        }
    }
}

extension CloudPlan {
    public func applyTitles(snapshot: CloudSnapshot, scope: String, shelf: inout Shelf) -> Bool {
        guard shelf.accessRevoked != true else { return false }
        var changed = false
        for (key, record) in applied where key.scope == scope && key.kind.category == .library
            && snapshot.values[key] != record.value && !uploads.contains(key) {
            switch key.kind {
            case .saved:
                guard let id = snapshot.addresses[key] else { continue }
                var overrides = shelf.cloudSaved ?? [:]
                overrides[id] = record.value == .marked
                shelf.cloudSaved = overrides
            case .correction:
                guard let id = snapshot.addresses[key] else { continue }
                var corrections = shelf.matchCorrections ?? [:]
                if case .correction(let choice) = record.value { corrections[id] = choice }
                else { corrections[id] = nil }
                shelf.matchCorrections = corrections
            case .collection:
                guard let id = UUID(uuidString: key.item) else { continue }
                var groups = shelf.groups ?? []
                let position = groups.firstIndex { $0.id == id }
                groups.removeAll { $0.id == id }
                if case .collection(let group) = record.value {
                    let order = group.order.compactMap { snapshot.addresses[CloudKey(.saved, scope, $0)] }
                    guard order.count == group.order.count, CloudProfile.safeLabel(group.name) else { continue }
                    var restored = LibraryGroup(name: group.name, series: group.series, rule: group.rule, order: order)
                    restored.id = id
                    groups.insert(restored, at: min(position ?? groups.count, groups.count))
                }
                shelf.groups = groups
            default: continue
            }
            changed = true
        }
        return changed
    }
}
