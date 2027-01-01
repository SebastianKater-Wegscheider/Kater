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

    public func rows(preferred: LibraryScope? = nil, selection: MusicID? = nil, choices: [Row.ID: MusicID] = [:]) -> [Row] {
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
            let id = Row.ID(profile: profile, key: key)
            let index = copies.firstIndex { $0.id == (choices[id] ?? selection) }
                ?? copies.firstIndex { $0.id.scope == preferred } ?? 0
            let chosen = copies.remove(at: index)
            return Row(id: id, selected: chosen, alternatives: copies)
        }
    }

    /// Resolve only possible cross-library copies. Album details provide
    /// evidence for matching, never additional visible search results.
    public static func resolve(_ pages: [(OpenSubsonic, MusicResults)], profile: UUID?) async throws
        -> (matches: MusicMatches, issues: [LibraryScope: MusicLibraryError]) {
        var seen = Set<LibraryScope>()
        let allowed = pages.filter { $0.0.scope.profileID == profile && seen.insert($0.0.scope).inserted }
        var owners: [UUID: Set<LibraryScope>] = [:]
        for (reader, page) in allowed {
            for track in page.tracks where track.id.scope == reader.scope {
                if let id = track.musicBrainzID { owners[id, default: []].insert(reader.scope) }
            }
        }
        let shared = Set(owners.compactMap { $1.count > 1 ? $0 : nil })
        var matches = MusicMatches(profile: profile)
        var issues = [LibraryScope: MusicLibraryError]()
        typealias Update = (Refresh, Result<MusicResults, MusicLibraryError>)
        await withTaskGroup(of: Update.self) { tasks in
            for (client, page) in allowed {
                guard let token = matches.begin(client.scope) else { continue }
                tasks.addTask {
                    do {
                        let result = try await enriched(page, client: client, shared: shared)
                        return (token, .success(result))
                    } catch { return (token, .failure(error as? MusicLibraryError ?? .offline)) }
                }
            }
            for await (token, outcome) in tasks {
                switch outcome {
                case .success(let page): matches.finish(token, with: page)
                case .failure(let issue):
                    matches.finish(token, with: nil)
                    issues[token.scope] = issue
                }
            }
        }
        try Task.checkCancellation()
        return (matches, issues)
    }

    private static func enriched(_ page: MusicResults, client: OpenSubsonic, shared: Set<UUID>) async throws -> MusicResults {
        guard !shared.isEmpty else { return page }
        let known = Set(page.albums.map(\.id))
        var missing = [MusicID: [MusicTrack]]()
        var order = [MusicID]()
        for song in page.tracks {
            guard song.id.scope == client.scope, song.id.kind == .track,
                  let recording = song.musicBrainzID, shared.contains(recording),
                  let album = song.album, album.scope == client.scope, album.kind == .album,
                  !known.contains(album), song.disc != nil, song.number != nil, song.seconds != nil else { continue }
            if missing[album] == nil { order.append(album) }
            missing[album, default: []].append(song)
        }
        guard !order.isEmpty else { return page }
        // Keep a large library from generating one lookup per search hit.
        // On timeout or unconfirmed metadata prefer separate rows.
        let candidates = order.prefix(12).map { ($0, missing[$0] ?? []) }
        let details = try await withThrowingTaskGroup(of: [MusicAlbum].self) { tasks in
            defer { tasks.cancelAll() }
            tasks.addTask {
                var details = [MusicAlbum]()
                // Keep the search order and cap concurrency per library.
                // A slow edition should not block all other lookups.
                for start in stride(from: 0, to: candidates.count, by: 3) {
                    try Task.checkCancellation()
                    let batch = candidates[start...].prefix(3)
                    let stop = try await withThrowingTaskGroup(of: (Int, MusicAlbum?, Bool).self) { group in
                        for (index, item) in batch.enumerated() {
                            group.addTask {
                                do { return (index, try await client.edition(item.0, containing: item.1), false) }
                                catch let error as MusicLibraryError {
                                    if error == .reauthenticate || error == .forbidden { throw error }
                                    return (index, nil, error != .missing && error != .invalidResponse)
                                }
                            }
                        }
                        var albums = [MusicAlbum?](repeating: nil, count: batch.count)
                        var stop = false
                        for try await (index, album, failed) in group {
                            albums[index] = album
                            stop = stop || failed
                        }
                        details += albums.compactMap { $0 }
                        return stop
                    }
                    if stop { break }
                }
                return details
            }
            tasks.addTask {
                try await Task.sleep(nanoseconds: 1_200_000_000)
                return []
            }
            return try await tasks.next() ?? []
        }
        return MusicResults(artists: page.artists, albums: page.albums + details, tracks: page.tracks)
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
