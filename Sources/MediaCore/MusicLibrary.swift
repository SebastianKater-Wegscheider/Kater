// SPDX-License-Identifier: MPL-2.0
import Foundation

/// A provider ID can be reused by other collections, even on the same account.
/// Optional metadata such as MusicBrainz IDs never replaces this identity.
public struct MusicID: Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable { case artist, album, track, playlist, artwork }
    public let scope: LibraryScope
    public let kind: Kind
    public let value: String

    public init(scope: LibraryScope, kind: Kind, value: String) {
        self.scope = scope
        self.kind = kind
        self.value = value
    }
}

public struct MusicArtist: Identifiable, Codable, Sendable {
    public let id: MusicID
    public let name: String
    public let artwork: MusicID?

    public init(id: MusicID, name: String, artwork: MusicID? = nil) {
        self.id = id
        self.name = name
        self.artwork = artwork
    }
}

/// Missing or unknown provider metadata must never imply a clean version.
public enum MusicContentRating: String, Codable, Sendable {
    case explicit, clean
}

public struct MusicAlbum: Identifiable, Codable, Sendable {
    public let id: MusicID
    public let name: String
    public let artist: String?
    public let year: Int?
    public let artwork: MusicID?
    public let releaseID: UUID?
    public let rating: MusicContentRating?

    public init(id: MusicID, name: String, artist: String? = nil, year: Int? = nil,
                artwork: MusicID? = nil, releaseID: UUID? = nil, rating: MusicContentRating? = nil) {
        self.id = id
        self.name = name
        self.artist = artist
        self.year = year
        self.artwork = artwork
        self.releaseID = releaseID
        self.rating = rating
    }
}

public struct MusicTrack: Identifiable, Codable, Sendable {
    public let id: MusicID
    public let title: String
    public let artist: String?
    public let album: MusicID?
    public let artwork: MusicID?
    public let disc: Int?
    public let number: Int?
    public let seconds: Int?
    public let musicBrainzID: UUID?
    public let suffix: String?
    public let size: Int64?
    #if !KATER_IOS15 && (KATER_TEST || DEBUG)
    /// An ephemeral DroppedNeedle recording reference is not a library file.
    public internal(set) var catalogueOnly: Bool?
    #endif
    #if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || DEBUG)
    public private(set) var localCopy: UUID?

    /// Bookmarks outlive an offline copy and remain ordinary library items.
    public var libraryReference: Self {
        var result = self
        result.localCopy = nil
        return result
    }

    func downloaded(_ file: UUID) -> Self {
        var local = Self(id: id, title: title, artist: artist, album: album, disc: disc, number: number,
                         seconds: seconds, musicBrainzID: musicBrainzID, suffix: suffix, size: size, rating: rating)
        local.localCopy = file
        return local
    }
    #endif
    public let rating: MusicContentRating?

    public init(id: MusicID, title: String, artist: String? = nil, album: MusicID? = nil, artwork: MusicID? = nil,
                disc: Int? = nil, number: Int? = nil, seconds: Int? = nil, musicBrainzID: UUID? = nil,
                suffix: String? = nil, size: Int64? = nil, rating: MusicContentRating? = nil) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.artwork = artwork
        self.disc = disc
        self.number = number
        self.seconds = seconds
        self.musicBrainzID = musicBrainzID
        self.suffix = suffix
        self.size = size
        self.rating = rating
    }
}

public struct MusicPlaylist: Identifiable, Codable, Sendable {
    public let id: MusicID
    public let name: String
    public let reportedCount: Int?
    public let artwork: MusicID?

    public init(id: MusicID, name: String, reportedCount: Int? = nil, artwork: MusicID? = nil) {
        self.id = id
        self.name = name
        self.reportedCount = reportedCount
        self.artwork = artwork
    }
}

/// Index is relative to this read-only snapshot. An incomplete list cannot
/// identify a server-side position for editing, or a persistent queue entry.
public struct MusicOccurrence: Identifiable, Codable, Sendable {
    public struct ID: Hashable, Codable, Sendable {
        public let playlist: MusicID
        public let index: Int

        public init(playlist: MusicID, index: Int) {
            self.playlist = playlist
            self.index = index
        }
    }
    public let id: ID
    public let track: MusicTrack

    public init(id: ID, track: MusicTrack) {
        self.id = id
        self.track = track
    }
}

public struct MusicResults: Codable, Sendable {
    public let artists: [MusicArtist]
    public let albums: [MusicAlbum]
    public let tracks: [MusicTrack]

    public init(artists: [MusicArtist], albums: [MusicAlbum], tracks: [MusicTrack]) {
        self.artists = artists
        self.albums = albums
        self.tracks = tracks
    }
}

public enum MusicLibraryError: Error, Equatable {
    case invalidRequest, invalidResponse, reauthenticate, forbidden, missing, rateLimited
    case incompatible, server, timeout, offline, musicAppsDisabled
}

/// Reads only. Extension discovery is descriptive and never grants permission
/// to save, edit, report a play or request media.
public protocol MusicLibraryProvider: Sendable {
    var scope: LibraryScope { get }
    func ping() async throws
    func artists() async throws -> [MusicArtist]
    func albums(by artist: MusicID) async throws -> [MusicAlbum]
    func albums(offset: Int, limit: Int) async throws -> [MusicAlbum]
    func tracks(in album: MusicID) async throws -> [MusicTrack]
    func search(_ query: String, offset: Int, limit: Int) async throws -> MusicResults
    func playlists() async throws -> [MusicPlaylist]
    func entries(in playlist: MusicID) async throws -> [MusicOccurrence]
    func artwork(_ id: MusicID) async throws -> Data
    func stream(_ id: MusicID) async throws -> ListeningStream
    func cancel()
}
