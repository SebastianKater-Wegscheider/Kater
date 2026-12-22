import CryptoKit
import Foundation

extension CloudProfile {
    func token(_ value: String) -> String {
        lowercaseHex(SHA256.hash(data: Data((id.uuidString + "/" + value).utf8)))
    }

    static func safeLabel(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.count <= 256 && !text.contains("://")
            && !text.contains("/") && !text.contains("\\") && !text.contains("@")
            && !text.contains("?") && !text.contains("=")
    }
}

extension CloudSnapshot {
    public mutating func readLive(scope: String, account: Account, shelf: Shelf,
        live: LivePreferences, profile: CloudProfile) {
        guard matches[scope] == account.id, !account.source.isMediaServer else { return }
        var groups = Set<String>()
        let prefix = account.id.uuidString + "/"
        for station in shelf.channels where station.id.hasPrefix(prefix) {
            let hash = String(station.id.dropFirst(prefix.count))
            guard hash.count == 32, hash.allSatisfy(\.isHexDigit) else { continue }
            let key = CloudKey(.star, scope, hash)
            if shelf.favourites.contains(station.id) || profile.records[key] != nil {
                addresses[key] = station.id
                set(key, shelf.favourites.contains(station.id) ? .marked : nil)
            }
            groups.insert(LiveGroup.key(station))
        }
        let options = live.organisation
        var tokens: [String: String] = [:]
        for group in groups {
            let item = profile.token(String(group.dropFirst(prefix.count)))
            tokens[group] = item
            for kind in [CloudKey.Kind.pin, .hidden, .alias] {
                let key = CloudKey(kind, scope, item)
                addresses[key] = group
                switch kind {
                case .pin: set(key, live.pinned.contains(group) ? .marked : nil)
                case .hidden: set(key, options.hidden.contains(group) ? .marked : nil)
                case .alias:
                    if let label = options.aliases[group] {
                        if CloudProfile.safeLabel(label) { set(key, .label(label)) }
                    } else { set(key, nil) }
                default: break
                }
            }
        }
        let key = CloudKey(.groupOrder, scope)
        let order = options.order.filter { $0.hasPrefix(prefix) }
        guard !groups.isEmpty, order.allSatisfy({ tokens[$0] != nil }) else { return }
        if case .order(let ids) = profile.records[key]?.value,
            !Set(ids).isSubset(of: Set(tokens.values)) { return }
        set(key, order.isEmpty ? nil : .order(order.compactMap { tokens[$0] }))
    }
}

extension CloudPlan {
    public func applyLive(snapshot: CloudSnapshot, scope: String, stars: inout Set<String>, live: inout LivePreferences) {
        for (key, record) in applied where key.scope == scope && !uploads.contains(key)
            && snapshot.values[key] != record.value {
            let marked = record.value == .marked
            if key.kind == .groupOrder {
                let ids: [String]
                if case .order(let incoming) = record.value { ids = incoming } else { ids = [] }
                let order = ids.compactMap { snapshot.addresses[CloudKey(.pin, scope, $0)] }
                guard let owner = snapshot.matches[scope], order.count == ids.count else { continue }
                let prefix = owner.uuidString + "/"
                var iterator = order.makeIterator()
                let existing = live.organisation.order
                live.organisation.order = existing.compactMap { $0.hasPrefix(prefix) ? iterator.next() : $0 }
                    + Array(iterator)
                continue
            }
            guard let id = snapshot.addresses[key] else { continue }
            switch key.kind {
            case .star:
                if marked { stars.insert(id) } else { stars.remove(id) }
            case .pin:
                live.pinned.removeAll { $0 == id }
                if marked { live.pinned.append(id) }
            case .hidden:
                if marked { live.organisation.hidden.insert(id) } else { live.organisation.hidden.remove(id) }
            case .alias:
                if case .label(let name) = record.value, CloudProfile.safeLabel(name) {
                    live.organisation.aliases[id] = name
                } else if record.value == nil { live.organisation.aliases[id] = nil }
            default: break
            }
        }
    }
}
