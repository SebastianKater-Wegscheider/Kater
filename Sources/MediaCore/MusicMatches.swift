// SPDX-License-Identifier: MPL-2.0
import Foundation

/// Transient results for one search in one household profile. A new search
/// creates a new index. Never use this for ordered playlist occurrences.
public struct MusicMatches: Sendable {
    public struct Row: Identifiable, Sendable {
        public struct ID: Hashable, Sendable {
            fileprivate let profile: UUID?
            fileprivate let key: Key
        }

        public let id: ID
        public let selected: MusicTrack
        public let alternatives: [MusicTrack]
    }

    /// Keep a refresh token per source. Starting a newer refresh or removing
    /// the connection invalidates replies still in flight, even after re-adding.
    public struct Refresh: Sendable {
        fileprivate let scope: LibraryScope
        fileprivate let token: UUID
    }

    fileprivate enum Key: Hashable, Sendable {
        case local(MusicID)
        case version(track: UUID, release: UUID, year: Int?, seconds: Int, disc: Int, number: Int,
                     title: String, artist: String, album: String)
    }

    private let profile: UUID?
    private var sources: [LibraryScope] = []
    private var pending: [LibraryScope: UUID] = [:]
    private var snapshots: [LibraryScope: [(Key, MusicTrack)]] = [:]

    public init(profile: UUID?) { self.profile = profile }

    public mutating func begin(_ scope: LibraryScope) -> Refresh? {
        guard scope.profileID == profile else { return nil }
        if !sources.contains(scope) { sources.append(scope) }
        let refresh = Refresh(scope: scope, token: UUID())
        pending[scope] = refresh.token
        return refresh
    }

    /// Supply nil for an unavailable source. Other sources remain selectable.
    public mutating func finish(_ refresh: Refresh, with results: MusicResults?) {
        guard pending[refresh.scope] == refresh.token else { return }
        pending[refresh.scope] = nil
        let source = refresh.scope
        guard let results else {
            snapshots[source] = nil
            return
        }
        let albums = Dictionary(grouping: results.albums, by: \.id)
        var seen = Set<MusicID>()
        snapshots[source] = results.tracks.compactMap { track in
            guard track.id.scope == source, track.id.kind == .track, !track.id.value.isEmpty,
                  track.album.map({ $0.scope == source && $0.kind == .album }) ?? true,
                  track.artwork.map({ $0.scope == source && $0.kind == .artwork }) ?? true,
                  seen.insert(track.id).inserted else { return nil }
            return (Self.key(track, albums: albums), track)
        }
    }

    public mutating func remove(_ scope: LibraryScope) {
        pending[scope] = nil
        snapshots[scope] = nil
        sources.removeAll { $0 == scope }
    }

    public func rows(preferred: LibraryScope? = nil, selection: MusicID? = nil) -> [Row] {
        var order: [Key] = []
        var groups: [Key: [MusicTrack]] = [:]
        for source in sources {
            for (key, track) in snapshots[source] ?? [] {
                if groups[key] == nil { order.append(key) }
                groups[key, default: []].append(track)
            }
        }
        return order.compactMap { key in
            guard var copies = groups[key], !copies.isEmpty else { return nil }
            let index = copies.firstIndex { $0.id == selection }
                ?? copies.firstIndex { $0.id.scope == preferred } ?? 0
            let chosen = copies.remove(at: index)
            return Row(id: .init(profile: profile, key: key), selected: chosen, alternatives: copies)
        }
    }

    /// A track identifier alone cannot disambiguate a release. Require exact
    /// context and use names only to veto a conflicting version, never as proof.
    private static func key(_ track: MusicTrack, albums: [MusicID: [MusicAlbum]]) -> Key {
        func label(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let unknown = UUID(uuidString: "00000000-0000-0000-0000-000000000000")
        guard let trackID = track.musicBrainzID, trackID != unknown,
              let id = track.album, !id.value.isEmpty, let candidates = albums[id], candidates.count == 1,
              let album = candidates.first, let release = album.releaseID, release != unknown,
              let seconds = track.seconds, seconds > 0, let disc = track.disc, disc > 0,
              let number = track.number, number > 0, let artist = track.artist,
              !label(artist).isEmpty, !label(track.title).isEmpty, !label(album.name).isEmpty
        else { return .local(track.id) }
        return .version(track: trackID, release: release, year: album.year, seconds: seconds, disc: disc, number: number,
                        title: label(track.title), artist: label(artist), album: label(album.name))
    }
}
