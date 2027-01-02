import CryptoKit
import Foundation

// These strings are persistent identifiers. Encode both digits of each
// byte directly instead of formatting millions of individual strings.
func lowercaseHex(_ bytes: some Sequence<UInt8>) -> String {
    let digits = Array("0123456789abcdef".utf8)
    var result = [UInt8]()
    result.reserveCapacity(2 * bytes.underestimatedCount)
    for byte in bytes {
        result.append(digits[Int(byte >> 4)])
        result.append(digits[Int(byte & 15)])
    }
    return String(decoding: result, as: UTF8.self)
}

public enum Source: String, Codable, Identifiable, CaseIterable, Sendable {
    case jellyfin = "Jellyfin"
    case emby = "Emby"
    case plex = "Plex"
    public var isMediaServer: Bool { self == .jellyfin || self == .emby || self == .plex }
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

/// A connection may be used by more than one local profile. Keep the original UUID for
/// the default profile so existing shelves, artwork and stop journals stay addressable.
public struct LibraryScope: Codable, Sendable, Hashable, Identifiable {
    public let connectionID: UUID
    public let profileID: UUID?

    public init(connectionID: UUID, profileID: UUID? = nil) {
        self.connectionID = connectionID
        self.profileID = profileID
    }

    public var id: UUID {
        guard let profileID else { return connectionID }
        let name = "kater/scope/\(connectionID.uuidString)/\(profileID.uuidString)"
        var b = Array(SHA256.hash(data: Data(name.utf8)).prefix(16))
        b[6] = 0x80 | (b[6] & 15)
        b[8] = 0x80 | (b[8] & 63)
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
            b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    public func media(_ item: String) -> ScopedMediaID {
        ScopedMediaID(scope: self, itemID: item)
    }
}

public struct ScopedMediaID: Codable, Sendable, Hashable {
    public let scope: LibraryScope
    public let itemID: String
    public var storageKey: String { scope.id.uuidString + "/" + itemID }
}

public struct Account: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let source: Source
    private let originID: UUID?
    public let profileID: UUID?
    public var scope: LibraryScope { LibraryScope(connectionID: originID ?? id, profileID: profileID) }
    public var name: String?
    public let address: URL
    public let guide: URL?
    public let username: String
    let secret: String
    let userID: String
    var plexLink: PlexPairing.Link?
    var embyLink: EmbyConnect.Link?
    public var usesEmbyConnect: Bool { embyLink != nil }

    public init(
        source: Source, address: String, guide: String = "", username: String = "",
        secret: String = "", userID: String = "", id: UUID = UUID(), profileID: UUID? = nil, name: String? = nil
    ) throws {
        self.originID = profileID == nil ? nil : id
        self.profileID = profileID
        self.id = LibraryScope(connectionID: id, profileID: profileID).id
        self.name = name
        self.source = source
        let server = try HTTP.address(address)
        self.address = source == .emby && server.lastPathComponent.lowercased() != "emby"
            ? server.appending(path: "emby") : server
        self.guide = guide.isEmpty ? nil : try HTTP.address(guide)
        self.username = username
        self.secret = secret
        self.userID = userID
        if source != .playlist, self.address.query != nil { throw PlaybackIssue.invalidAddress }
    }

    public func sameJellyfinUser(as other: Account) -> Bool {
        source.isMediaServer && other.source == source && profileID == other.profileID
            && !userID.isEmpty && userID == other.userID
            && (source == .plex
                ? plexLink != nil && plexLink?.serverID == other.plexLink?.serverID
                : address.appendingPathComponent("") == other.address.appendingPathComponent(""))
    }

    public func isOtherPlexProfile(of other: Account) -> Bool {
        source == .plex && other.source == .plex && profileID == other.profileID
            && plexLink != nil && plexLink?.serverID == other.plexLink?.serverID
            && userID != other.userID
    }

    public func canRenew(with other: Account) -> Bool {
        guard source == other.source, profileID == other.profileID else { return false }
        if source.isMediaServer { return sameJellyfinUser(as: other) }
        return address == other.address && username == other.username
    }

    /// An edit starts with a fresh account. Continuing stations and groups use the
    /// previous profile-scoped connection ID, even when the password or guide changes.
    public func retainingLiveIdentity(of previous: Account?) throws -> Account {
        guard !source.isMediaServer, let previous else { return self }
        let same = previous.canRenew(with: self)
        if id == previous.id && !same { throw PlaybackIssue.rejected }
        guard same, id != previous.id else { return self }
        return try Account(source: source, address: address.absoluteString, guide: guide?.absoluteString ?? "",
            username: username, secret: secret, id: previous.scope.connectionID, profileID: profileID, name: name)
    }

    public var label: String { MediaLanguage.first(name, address.host()) ?? source.rawValue }

    public func owns(_ mediaID: String) -> Bool { mediaID.hasPrefix(id.uuidString + "/") }
    public func mediaID(_ item: String) -> String { id.uuidString + "/" + item }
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
    public internal(set) var catchUp: CatchUp?
    public internal(set) var replayTitle: String?
    public func logoData() async throws -> Data {
        guard let logo, logo != url, !["ts", "m3u8", "m2ts"].contains(logo.pathExtension.lowercased())
        else { throw PlaybackIssue.invalidAddress }
        return try await CatalogueReads.$accountID.withValue(UUID(uuidString: String(id.prefix(36)))) {
            try await HTTP.image(logo)
        }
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
    public var scopedTitleID: String {
        guard let slash = id.utf8.firstIndex(of: 0x2F) else { return titleItemID }
        return String(id[...slash]) + titleItemID
    }
    public var titleItemID: String { seriesID ?? itemID }
    public var isEpisode: Bool {
        episode != nil || seriesID != nil || series != nil || episodeNumber != nil
    }
    public var unwatchedEpisode: Bool { isEpisode && played != true }
    public var usesEpisodePoster: Bool {
        guard isEpisode, let imageID else { return false }
        return imageID == itemID || imageID == stillID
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
    public var accessRevoked: Bool?
    public var films: [Film] = []
    public var channels: [Channel] = []
    public var resumeIDs: [String] = []
    public var metadata: [String: TitleMetadata]?
    public var folders: [MediaCollection]?
    public var boxSets: [MediaCollection]?
    public var membership: [String: Set<String>]?
    public var savedTitles: Set<String>?
    /// iCloud imports are local overrides. Provider refreshes still own savedTitles.
    public var cloudSaved: [String: Bool]?
    public var effectiveSavedTitles: Set<String> {
        var result = savedTitles ?? []
        for (item, saved) in cloudSaved ?? [:] {
            if saved { result.insert(item) } else { result.remove(item) }
        }
        return result
    }
    public var nextIDs: [String]?
    public var favourites = Set<String>()
    public var downloads: [String: OfflineCopy]?
    public var hiddenTitles: Set<String>?
    public var dismissedTitles: Set<String>?
    public var audioOffsets: [String: [String: Int]]?
    public var subtitleOffsets: [String: [String: [String: Int]]]?
    public var selectedAudio: [String: SavedAudioTrack]?
    public var selectedVersions: [String: String]?
    public var matchCorrections: [String: MatchCorrection]?
    public var groups: [LibraryGroup]?
    public var followedShows: [String: EpisodeFollow]?
    public var reminders: [ProgrammeReminder]?
    public var viewingDates: [String: Date]?
    public var seriesSpeeds: [String: Double]?
    public var languages: [String: TrackPreference]?
    public var guideFailed = false
    // Part of the encrypted shelf only. An M3U can supply a signed guide URL.
    var playlistGuide: URL?
    public internal(set) var guideRefreshAfter: Date?
    public internal(set) var guideLastUpdated: Date?
    public var updated = Date()
    /// Language used for the last full metadata read. Absent in older shelves.
    public internal(set) var metadataLanguage: String?

    public func canResumeOnLaunch(language: String?, now: Date = .now) -> Bool {
        accessRevoked != true && !films.isEmpty && language == metadataLanguage
            && (0..<900).contains(now.timeIntervalSince(updated))
    }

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
