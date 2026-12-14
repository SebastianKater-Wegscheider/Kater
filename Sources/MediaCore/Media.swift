import Foundation

public enum Source: String, Codable, Identifiable, CaseIterable, Sendable {
    case jellyfin = "Jellyfin"
    case playlist = "M3U"
    case xtream = "Xtream Codes"
    public var id: String { rawValue }
}

public enum PlaybackIssue: Error, LocalizedError, Sendable {
    case invalidAddress, rejected, busy, offline, unsupported, missing, keychain, invalidData, progressConflict
    case directRequired, versionRequired, unsynced, audioConversionRequired, videoConversionRequired, startupTimeout
    case unavailableAudio
    public var errorDescription: String? {
        switch self {
        case .directRequired:
            "This file cannot play directly. Allow lossless repackaging or choose another version."
        case .versionRequired:
            "Choose a playable version. Different edits can have different timelines."
        case .unavailableAudio:
            "The player could not open this audio track. Try another version."
        case .audioConversionRequired:
            "No compatible audio in this language. To convert only the sound, choose Audio Only in Sources → Playback."
        case .videoConversionRequired:
            "This video needs conversion. To allow it, choose When Needed in Sources → Playback."
        case .startupTimeout:
            "Playback took too long to start. Try again to continue from this position."
        case .unsynced:
            "Pending progress belongs to another account. Reconnect that account or remove it to discard its saved positions."
        case .progressConflict: "Choose which saved position to use on Home, then play again."
        case .invalidAddress: "Check the full HTTP or HTTPS address."
        case .rejected: "Sign in again or check your account with the provider."
        case .busy: "Another viewer may be watching. Wait for the stream to be free and retry."
        case .offline: "Can’t reach this source. Check the connection and try again."
        case .unsupported: "This format couldn’t be played. Try a different stream."
        case .missing: "This item is unavailable. Refresh the source or try again later."
        case .keychain: "Couldn’t open the saved sign-in. Check Keychain access and try again."
        case .invalidData: "The source sent an unexpected response. Check the address and format."
        }
    }
    public static func check(_ response: URLResponse) throws {
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200...299: break
        case 401, 403: throw Self.rejected
        case 409, 429, 453, 509: throw Self.busy
        case 404, 410: throw Self.missing
        default: throw Self.offline
        }
    }
}

public struct Account: Codable, Sendable, Identifiable {
    public let id: UUID
    public let source: Source
    public let address: URL
    public let guide: URL?
    public let username: String
    let secret: String
    let userID: String

    public init(
        source: Source, address: String, guide: String = "", username: String = "",
        secret: String = "", userID: String = "", id: UUID = UUID()
    ) throws {
        self.id = id
        self.source = source
        self.address = try HTTP.address(address)
        self.guide = guide.isEmpty ? nil : try HTTP.address(guide)
        self.username = username
        self.secret = secret
        self.userID = userID
        if source != .playlist, self.address.query != nil { throw PlaybackIssue.invalidAddress }
    }

    public func sameJellyfinUser(as other: Account) -> Bool {
        source == .jellyfin && other.source == .jellyfin
            && !userID.isEmpty && userID == other.userID
            && address.appendingPathComponent("") == other.address.appendingPathComponent("")
    }

    public var label: String { address.host() ?? source.rawValue }
}

public struct Programme: Codable, Hashable, Sendable {
    public let title: String
    public let start: Date
    public let end: Date
    public internal(set) var subtitle: String?
    public internal(set) var summary: String?
    public internal(set) var category: String?

    public func fraction(at time: Date) -> Double {
        guard start < end else { return 0 }
        return max(0, min(1, time.timeIntervalSince(start) / end.timeIntervalSince(start)))
    }
}

public struct Channel: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let group: String
    public let guideID: String
    public let url: URL
    public var programmes: [Programme] = []
    public internal(set) var logo: URL?
    public func logoData() async throws -> Data {
        guard let logo, logo != url, !["ts", "m3u8", "m2ts"].contains(logo.pathExtension.lowercased())
        else { throw PlaybackIssue.invalidAddress }
        return try await HTTP.image(logo)
    }
    public var requiresRelay: Bool {
        let path = url.path.lowercased()
        if path.hasSuffix(".m3u8") || path.contains("/proxy/hls/") { return false }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return ["ts", "mpegts", "m2ts"].contains(url.pathExtension.lowercased())
            || path.contains("/proxy/ts/") || path.contains("/stream/ts/")
            || query.contains {
                ["output", "format"].contains($0.name.lowercased())
                    && ["ts", "mpegts"].contains($0.value?.lowercased() ?? "")
            }
    }
    public func current(at date: Date) -> Programme? {
        programmes.first { $0.start <= date && date < $0.end }
    }
    public func next(at date: Date) -> Programme? { programmes.first { $0.start > date } }
}

public struct Film: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let itemID: String
    public internal(set) var title: String
    public internal(set) var series: String?
    public let seriesID: String?
    public let episode: String?
    public let overview: String
    public var position: Double
    public internal(set) var duration: Double
    public let imageID: String?
    public let year: Int?
    // Older encrypted shelves lack these values until the next successful refresh.
    public internal(set) var seasonNumber: Int?
    public internal(set) var episodeNumber: Int?
    public internal(set) var stillID: String?
    public internal(set) var played: Bool?
    public mutating func setWatched(_ flag: Bool) {
        played = flag
        position = 0
    }
    public internal(set) var added: String?
    public internal(set) var lastPlayed: String?
    public internal(set) var backdropID: String?
    public internal(set) var imageTag: String?
    public internal(set) var stillTag: String?
    public internal(set) var backdropTag: String?
    public internal(set) var originalTitle: String?
    public var titleItemID: String { seriesID ?? itemID }
    public var isEpisode: Bool {
        episode != nil || seriesID != nil || series != nil || episodeNumber != nil
    }
    public var hasProgress: Bool { position > 0 && played != true }
    public var name: String { series ?? title }
    public var subtitle: String {
        if let episode { return episode + " · " + title }
        if let year { return String(year) }
        return "Film"
    }
}

public struct Shelf: Codable, Sendable {
    public var films: [Film] = []
    public var channels: [Channel] = []
    public var resumeIDs: [String] = []
    public var metadata: [String: TitleMetadata]?
    public var folders: [Jellyfin.Collection]?
    public var boxSets: [Jellyfin.Collection]?
    public var membership: [String: Set<String>]?
    public var savedTitles: Set<String>?
    public var nextIDs: [String]?
    public var favourites = Set<String>()
    public var selectedVersions: [String: String]?
    public var languages: [String: TrackPreference]?
    public var guideFailed = false
    public internal(set) var guideRefreshAfter: Date?
    public internal(set) var guideLastUpdated: Date?
    public var updated = Date()
    public init() {}
}

/// Keep stepping within the guide that launched playback, including a favourites-only view.
public struct ChannelOrder: Sendable {
    private let ids: [String]
    private let positions: [String: Int]
    public init(_ channels: [Channel] = []) {
        ids = channels.map(\.id)
        positions = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }
    public func ordered(in index: StationIndex) -> [Channel] { ids.compactMap { index[$0] } }
    public var canStep: Bool { ids.count > 1 }

    public func ordered(in channels: [Channel]) -> [Channel] {
        let available = Dictionary(channels.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { available[$0] }
    }

    public func neighbour(of id: String, forward: Bool) -> String? {
        guard canStep, let index = positions[id] else { return nil }
        return ids[(index + (forward ? 1 : ids.count - 1)) % ids.count]
    }
}
