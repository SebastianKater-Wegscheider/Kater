import Foundation

public struct LiveOrganisation: Codable, Equatable, Sendable {
    public var hidden = Set<String>()
    public var aliases = [String: String]()
    public var order = [String]()
    public var folders = true
    public var combine = false
    public var preferred: StreamQuality?
    public var overrides = [String: String]()

    public init() {}

    public mutating func move(_ id: String, to position: Int, in groups: [LiveGroup]) {
        guard groups.contains(where: { $0.id == id }) else { return }
        let current = groups.map(\.id)
        let available = Set(current)
        // Keep unavailable groups so a transient provider outage doesn't
        // discard their custom order.
        var moved = current.filter { $0 != id }
        moved.insert(id, at: min(max(0, position), moved.count))
        order = moved + order.filter { !available.contains($0) }
    }
}

public enum StreamQuality: String, Codable, CaseIterable, Sendable {
    case sd = "SD", hd = "HD", fullHD = "FHD", ultraHD = "4K", eightK = "8K"

    init?(token: String) {
        switch token {
        case "sd", "480p", "576p": self = .sd
        case "hd", "720p": self = .hd
        case "fhd", "1080p", "1080i": self = .fullHD
        case "uhd", "4k", "2160p", "3840p": self = .ultraHD
        case "8k", "4320p": self = .eightK
        default: return nil
        }
    }
}

public struct StationLabel: Equatable, Sendable {
    public let title: String
    public let quality: StreamQuality?
    private static let trim = CharacterSet(charactersIn: "[]()|•·-_:/").union(.whitespacesAndNewlines)

    public init(_ name: String) {
        self.init(name, normalized: name.precomposedStringWithCompatibilityMapping)
    }

    init(_ name: String, normalized value: String) {
        let trim = Self.trim
        var base = value.trimmingCharacters(in: trim)
        var detected: StreamQuality?
        while let last = base.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).last,
            let tag = StreamQuality(token: last.lowercased()), detected == nil || detected == tag {
            var shorter = String(base[..<last.startIndex]).trimmingCharacters(in: trim)
            if tag == .hd, let word = shorter.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).last,
                word.lowercased() == "full" {
                shorter = String(shorter[..<word.startIndex]).trimmingCharacters(in: trim)
                detected = .fullHD
            } else { detected = tag }
            guard !shorter.isEmpty else { detected = nil; break }
            base = shorter
        }
        quality = detected
        title = detected == nil ? name : base
    }
}

extension String {
    var stationKey: String {
        precomposedStringWithCompatibilityMapping.searchKey
    }

    var stationTokens: [String] {
        stationKey.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

extension LiveGroup {
    /// Only explicit separators can imply hierarchy. A slash in HD/4K or
    /// 24/7 and hyphens inside a channel name are not a path.
    public var path: (prefix: String, leaf: String)? {
        for separator in ["|", " › ", " » ", " • ", " :: "] {
            guard let split = raw.range(of: separator) else { continue }
            let prefix = raw[..<split.lowerBound].trimmingCharacters(in: .whitespaces)
            let leaf = raw[split.upperBound...].trimmingCharacters(in: .whitespaces)
            if !prefix.isEmpty && !leaf.isEmpty && prefix.count <= 32 { return (prefix, leaf) }
        }
        return nil
    }

    /// Many providers repeat the group name as a decorative divider.
    /// Keep genuine subheadings, including in the original playlist view.
    public func distinctHeading(_ heading: String?) -> String? {
        guard let heading else { return nil }
        let key = heading.stationKey
        return key == raw.stationKey || key == path?.leaf.stationKey ? nil : heading
    }

    public func matches(_ text: String, alias: String? = nil) -> Bool {
        let query = text.stationTokens
        if query.isEmpty { return true }
        let name = (raw + " " + (alias ?? "")).stationKey.filter { $0.isLetter || $0.isNumber }
        return query.allSatisfy { name.contains($0) }
    }

    public struct Section: Identifiable, Sendable {
        public let id: String
        public var prefix: String?
        public var groups: [LiveGroup]
    }

    public static func sections(_ groups: [Self], folders: Bool) -> [Section] {
        var result: [Section] = []
        var offsets: [String: Int] = [:]
        for group in groups {
            guard folders, let path = group.path else {
                result.append(Section(id: group.id, groups: [group]))
                continue
            }
            let key = (group.source?.uuidString ?? "") + "/folder/" + path.prefix.stationKey
            if let offset = offsets[key] {
                result[offset].groups.append(group)
                result[offset].prefix = path.prefix
            } else {
                offsets[key] = result.count
                result.append(Section(id: key, groups: [group]))
            }
        }
        return result
    }
}

/// Preserve individual stream IDs even when only one row is displayed.
/// Collapse only unambiguous quality variants of the same provider name.
struct LiveVariants {
    let labels: [StationLabel]
    var members: [Int: [Int]] = [:]
    var family: [Int: String] = [:]
    var replacement: [Int: Int] = [:]
    var suppressed = Set<Int>()

    init(_ stations: [Channel], groupIDs: [String], labels: [StationLabel], options: LiveOrganisation) {
        self.labels = labels
        var sets = [String: [Int]]()
        for (i, label) in labels.enumerated() {
            guard label.quality != nil else { continue }
            let key = groupIDs[i] + "/variant/" + label.title.lowercased()
            sets[key, default: []].append(i)
        }
        for (key, rows) in sets where rows.count > 1 {
            let tags = Set(rows.compactMap { labels[$0].quality })
            guard tags.count == rows.count,
                Set(rows.map { stations[$0].guideID }.filter { !$0.isEmpty }).count <= 1 else { continue }
            for i in rows {
                members[i] = rows
                family[i] = key
            }
            guard options.combine, let first = rows.first else { continue }
            replacement[first] = rows.first { stations[$0].id == options.overrides[key] }
                ?? rows.first { labels[$0].quality == options.preferred } ?? first
            suppressed.formUnion(rows.dropFirst())
        }
    }
}
