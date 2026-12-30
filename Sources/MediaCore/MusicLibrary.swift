// SPDX-License-Identifier: MPL-2.0
import Foundation

/// A provider ID can be reused by other collections, even on the same account.
/// Optional metadata such as MusicBrainz IDs never replaces this identity.
struct MusicID: Hashable, Sendable {
    enum Kind: Sendable { case artist, album, track, playlist, artwork }
    let scope: LibraryScope
    let kind: Kind
    let value: String
}

struct MusicArtist: Identifiable, Sendable {
    let id: MusicID
    let name: String
    let artwork: MusicID?
}

struct MusicAlbum: Identifiable, Sendable {
    let id: MusicID
    let name: String
    let artist: String?
    let year: Int?
    let artwork: MusicID?
    let releaseID: UUID?
}

struct MusicTrack: Identifiable, Sendable {
    let id: MusicID
    let title: String
    let artist: String?
    let album: MusicID?
    let artwork: MusicID?
    let disc: Int?
    let number: Int?
    let seconds: Int?
    let musicBrainzID: UUID?
}

struct MusicPlaylist: Identifiable, Sendable {
    let id: MusicID
    let name: String
    let reportedCount: Int?
}

/// Index is relative to this read-only snapshot. An incomplete list cannot
/// identify a server-side position for editing, or a persistent queue entry.
struct MusicOccurrence: Identifiable, Sendable {
    struct ID: Hashable, Sendable {
        let playlist: MusicID
        let index: Int
    }
    let id: ID
    let track: MusicTrack
}

struct MusicResults: Sendable {
    let artists: [MusicArtist]
    let albums: [MusicAlbum]
    let tracks: [MusicTrack]
}

enum MusicLibraryError: Error, Equatable {
    case invalidRequest, invalidResponse, reauthenticate, forbidden, missing, rateLimited
    case incompatible, server, timeout, offline
}

/// Reads only. Extension discovery is descriptive and never grants permission
/// to save, edit, report a play or request media.
protocol MusicLibraryProvider: Sendable {
    var scope: LibraryScope { get }
    func ping() async throws
    func artists() async throws -> [MusicArtist]
    func albums(by artist: MusicID) async throws -> [MusicAlbum]
    func albums(offset: Int, limit: Int) async throws -> [MusicAlbum]
    func tracks(in album: MusicID) async throws -> [MusicTrack]
    func search(_ query: String, offset: Int, limit: Int) async throws -> MusicResults
    func playlists() async throws -> [MusicPlaylist]
    func entries(in playlist: MusicID) async throws -> [MusicOccurrence]
    func artworkRequest(_ artwork: MusicID) throws -> URLRequest
    func streamRequest(_ track: MusicID) throws -> URLRequest
}
