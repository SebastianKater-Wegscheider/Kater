import Foundation

extension CloudKey {
    public static let preferences: [ConfigurationSnapshot.Preference] = [.rows, .search, .audio, .subtitles, .autoplay]
    public static func preference(_ field: ConfigurationSnapshot.Preference) -> Self {
        Self(.preference, "", field.rawValue)
    }

    fileprivate func valid(_ value: ConfigurationSnapshot.Value) -> Bool {
        guard let field = ConfigurationSnapshot.Preference(rawValue: item) else { return false }
        switch (field, value) {
        case (.autoplay, .toggle): return true
        case (.search, .text(let name)): return SearchScope(rawValue: name) != nil
        case (.rows, .text(let rows)):
            return rows.utf8.count <= 1024 && rows.allSatisfy { $0.isLetter || $0 == " " || $0 == "|" }
        case (.audio, .text(let code)), (.subtitles, .text(let code)):
            return ["original", "forced", "off", "server"].contains(code)
                || (code.count == 2 && code.allSatisfy { $0.isASCII && $0.isLowercase })
        default: return false
        }
    }

}

extension CloudSnapshot {
    public mutating func readPreferences(_ defaults: UserDefaults) {
        for field in CloudKey.preferences {
            let key = CloudKey.preference(field)
            guard let raw = defaults.object(forKey: field.rawValue) else { set(key, nil); continue }
            let value: ConfigurationSnapshot.Value
            if let text = raw as? String { value = .text(text) }
            else if let flag = raw as? Bool { value = .toggle(flag) }
            else { continue }
            if key.valid(value) { set(key, .preference(value)) }
        }
    }
}

extension CloudPlan {
    public func applyPreferences(to defaults: UserDefaults) {
        for field in CloudKey.preferences {
            let key = CloudKey.preference(field)
            guard let change = applied[key], !uploads.contains(key) else { continue }
            guard let value = change.value else {
                if defaults.object(forKey: key.item) != nil { defaults.removeObject(forKey: key.item) }
                continue
            }
            guard case .preference(let choice) = value, key.valid(choice) else { continue }
            switch choice {
            case .text(let text):
                if defaults.string(forKey: key.item) != text { defaults.set(text, forKey: key.item) }
            case .toggle(let flag):
                if defaults.object(forKey: key.item) as? Bool != flag { defaults.set(flag, forKey: key.item) }
            }
        }
    }
}
