import Foundation

/// A provider label is only unique within one connection. Never use a display
/// name as a key for playback or saved customisations.
public struct LiveGroup: Identifiable, Sendable, Equatable {
    public let id: String
    public let source: UUID?
    public let raw: String
    public var count = 0

    public init(_ station: Channel) {
        source = UUID(uuidString: String(station.id.prefix(36)))
        raw = station.group
        id = Self.key(station)
    }

    public static func key(_ station: Channel) -> String {
        let boundary = station.id.firstIndex(of: "/") ?? station.id.endIndex
        return String(station.id[..<boundary]) + "/group/" + station.group
    }
}

public struct LivePreferences: Codable, Equatable, Sendable {
    public static let favourites = "favourites"
    public static let recent = "recent"
    public var scope = ""
    public var pinned: [String] = []
    public var positions: [String: String] = [:]
    public var lastChannel: String?
    public private(set) var recentIDs: [String] = []
    public private(set) var visits: [String: Int] = [:]
    public var original = false
    // Optional on disk so an encrypted build 38 profile decodes unchanged.
    private var custom: LiveOrganisation?
    // Channel IDs already contain the source UUID and an opaque station key.
    // Only the viewer's choice survives a tune, never renderer measurements.
    private var audioDelays: [String: Int]?

    public func audioDelay(for channelID: String) -> Int {
        LiveTiming.manualDelay(audioDelays?[channelID] ?? 0)
    }

    public mutating func setAudioDelay(_ value: Int, for channelID: String) {
        let delay = LiveTiming.manualDelay(value)
        if delay == 0 {
            audioDelays?[channelID] = nil
            if audioDelays?.isEmpty == true { audioDelays = nil }
        } else {
            if audioDelays == nil { audioDelays = [:] }
            audioDelays?[channelID] = delay
        }
    }

    public var organisation: LiveOrganisation {
        get { custom ?? .init() }
        set { custom = newValue == LiveOrganisation() ? nil : newValue }
    }

    public init() {}

    public mutating func visited(_ id: String) {
        lastChannel = id
        recentIDs.removeAll { $0 == id }
        recentIDs.insert(id, at: 0)
        if recentIDs.count > 40 { recentIDs.removeLast() }
        visits[id, default: 0] += 1
        if visits.count > 400, let oldest = visits.filter({ !recentIDs.contains($0.key) }).min(by: { $0.value < $1.value }) {
            visits[oldest.key] = nil
        }
    }

    /// The vault only receives IDs for remembered connections in this profile.
    public func restricted(to sources: Set<UUID>) -> Self {
        func allowed(_ key: String) -> Bool {
            guard let id = UUID(uuidString: String(key.prefix(36))) else { return false }
            return sources.contains(id)
        }
        func validScope(_ key: String) -> Bool {
            key.isEmpty || key == Self.favourites || key == Self.recent || allowed(key)
        }
        var result = self
        if !validScope(scope) { result.scope = "" }
        result.pinned = pinned.filter(allowed)
        var options = organisation
        options.hidden = options.hidden.filter(allowed)
        options.aliases = options.aliases.filter { allowed($0.key) }
        options.order = options.order.filter(allowed)
        options.overrides = options.overrides.filter { allowed($0.key) && allowed($0.value) }
        result.organisation = options
        result.positions = positions.filter { validScope($0.key) && allowed($0.value) }
        result.recentIDs = recentIDs.filter(allowed)
        result.visits = visits.filter { allowed($0.key) }
        result.audioDelays = audioDelays?.filter { allowed($0.key) }
        if result.audioDelays?.isEmpty == true { result.audioDelays = nil }
        if let lastChannel, !allowed(lastChannel) { result.lastChannel = nil }
        return result
    }
}

extension StationIndex {
    /// Require symmetrical, repeated decoration. Single hashes and internal
    /// punctuation are ordinary parts of station names. Keep the original
    /// entry and URL intact in the source shelf for the unfiltered view.
    static func divider(_ value: String) -> String? {
        // Most channels start with a name or number, not a decorated heading.
        if let first = value.first, first.isLetter || first.isNumber { return nil }
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let mark = name.first, "#*=─━★•".contains(mark),
            name.hasPrefix(String(repeating: mark, count: 3)), name.hasSuffix(String(repeating: mark, count: 3))
        else { return nil }
        let title = name.trimmingCharacters(in: CharacterSet(charactersIn: String(mark)).union(.whitespaces))
        return title.isEmpty ? nil : title
    }

    public func liveChannels(in scope: String, favourites: Set<String>, recent: [String]) -> [Channel] {
        switch scope {
        case "": return lineup
        case LivePreferences.favourites: return stations(favourites: favourites)
        case LivePreferences.recent: return recent.compactMap { self[$0] }
        default: return (liveRows[scope] ?? []).map { channels[$0] }
        }
    }
}
