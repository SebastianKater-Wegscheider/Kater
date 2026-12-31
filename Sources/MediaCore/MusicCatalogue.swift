// SPDX-License-Identifier: MPL-2.0
import Foundation

/// Read-only projection of DroppedNeedle 3.5 search. No artwork URLs,
/// authorisation headers, playback IDs or request operations cross this boundary.
public struct MusicCatalogue: Sendable {
    public enum Kind: String, Decodable, Sendable { case artist, track, album }
    public enum Place: String, Decodable, Sendable {
        case yours, waiting, unknown
        case onServer = "on_server"
        case notHeld = "not_held"
    }
    public enum Status: String, Decodable, Sendable { case ok, partial, timeout, error, stale }

    public struct RemoteTrack: Decodable, Sendable, Hashable {
        public let releaseGroupMbid, releaseMbid: String
        public let albumTitle, artistMbid: String?
        public let durationSeconds: Int?
    }

    public struct Hit: Decodable, Sendable, Hashable {
        public let kind: Kind
        public let title: String
        public let artist: String?
        public let disambiguation: String?
        public let year: Int?
        public let inLibrary: Bool
        public let place: Place
        public let musicbrainzId: String?
        public let remoteTrack: RemoteTrack?
        public let typeInfo: String?
        public let requested: Bool?
        public let artMissing: Bool?

        /// An artist ID, library item ID or unidentifiable song cannot stand
        /// in for a recording or release group. Membership is never playback.
        public var identity: UUID? { musicbrainzId.flatMap(UUID.init(uuidString:)) }

        public var candidate: MediaRequest.Subject? {
            guard let identity, !inLibrary, place == .notHeld,
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let artist, !artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            switch kind {
            case .artist: return nil
            case .track: return .recording(id: identity.uuidString)
            case .album: return .album(edition: identity.uuidString)
            }
        }
    }

    private struct Reply: Decodable {
        let artists, tracks, albums: [Hit]
        let topArtist: Hit?
        let artistStatus, trackStatus, albumStatus: Status
    }

    public let artists, tracks, albums: [Hit]
    public let artistsFirst: Bool
    public let albumsFirst: Bool
    public let artistStatus, trackStatus, albumStatus: Status
    public var incomplete: Bool { [artistStatus, trackStatus, albumStatus].contains { $0 != .ok } }

    public init(data: Data, query: String = "") throws {
        guard data.count <= 2_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let reply = try decoder.decode(Reply.self, from: data)
        func checked(_ hits: [Hit], kind: Kind) throws -> [Hit] {
            guard hits.allSatisfy({ $0.kind == kind }) else { throw CocoaError(.fileReadCorruptFile) }
            return hits.filter { $0.inLibrary } + hits.filter { !$0.inLibrary }
        }
        guard reply.artists.allSatisfy({ $0.kind == .artist }) else { throw CocoaError(.fileReadCorruptFile) }
        // Keep provider order for homonyms. A song called by a band's name
        // should never push the band below a full page of unrelated titles.
        func normalized(_ value: String) -> String {
            value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                         locale: Locale(identifier: "en_US_POSIX"))
        }
        let term = normalized(query)
        func exact(_ hit: Hit) -> Bool { !term.isEmpty && normalized(hit.title) == term }
        let top = reply.topArtist.flatMap { $0.kind == .artist ? $0.identity : nil }
        let ranked = reply.artists.enumerated().sorted { lhs, rhs in
            func key(_ hit: Hit, _ index: Int) -> (Int, Int, Int) {
                let rank = exact(hit) ? 0 : 1
                let priority = hit.identity == nil ? 2 : (hit.identity == top ? 0 : 1)
                return (rank, priority, index)
            }
            return key(lhs.element, lhs.offset) < key(rhs.element, rhs.offset)
        }
        artists = ranked.map(\.element)
        artistsFirst = artists.contains(where: exact) ||
            (!reply.tracks.contains(where: exact) && !reply.albums.contains(where: exact) &&
             top != nil && artists.contains { $0.identity == top })
        albumsFirst = reply.albums.contains(where: exact) && !reply.tracks.contains(where: exact)
        tracks = try checked(reply.tracks, kind: .track)
        albums = try checked(reply.albums, kind: .album)
        artistStatus = reply.artistStatus
        trackStatus = reply.trackStatus
        albumStatus = reply.albumStatus
    }
}

/// A short-lived grant for a specific profile, server and account. This
/// state machine cannot open a URL, retain a secret or start a network task.
public struct CatalogueAccess: Sendable {
    public struct Context: Sendable, Equatable {
        public let library: LibraryScope
        public let account: UUID
        public let server: URL
        public init(library: LibraryScope, account: UUID, server: URL) {
            self.library = library
            self.account = account
            self.server = server
        }
    }

    public enum Phase: Sendable, Equatable { case library, pending, approved, denied, expired }
    public private(set) var phase: Phase = .library
    public private(set) var results: MusicCatalogue?
    private var context: Context?
    private var deadline: Date?
    private var attempt: UUID?
    private var search: UUID?

    public init() {}

    public mutating func begin(_ context: Context, expires: Date) -> UUID {
        self = Self()
        self.context = context
        self.deadline = expires
        let id = UUID()
        attempt = id
        phase = .pending
        return id
    }

    public mutating func decide(_ id: UUID, context: Context, now: Date, approvedUntil: Date?) {
        guard phase == .pending, id == attempt, valid(context, now) else { return }
        attempt = nil
        guard let expiry = approvedUntil else { reset(.denied); return }
        guard expiry > now else { reset(.expired); return }
        phase = .approved
        deadline = expiry
    }

    public mutating func beginSearch(_ context: Context, now: Date) -> UUID? {
        guard phase == .approved, valid(context, now) else { return nil }
        let id = UUID()
        results = nil
        search = id
        return id
    }

    public mutating func receive(_ reply: MusicCatalogue, id: UUID, context: Context, now: Date) {
        guard phase == .approved, id == search, valid(context, now) else { return }
        results = reply
        search = nil
    }

    public mutating func disconnect() { reset(.library) }

    private mutating func valid(_ context: Context, _ now: Date) -> Bool {
        guard self.context == context else { disconnect(); return false }
        guard let deadline, deadline > now else { reset(.expired); return false }
        return true
    }

    private mutating func reset(_ reason: Phase) {
        self = Self()
        phase = reason
    }
}
