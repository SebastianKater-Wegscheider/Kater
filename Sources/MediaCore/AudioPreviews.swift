// SPDX-License-Identifier: MPL-2.0
import Foundation
import ImageIO

/// One reader, shared by Home, the library and details. Only artwork and
/// the three bounded browse rows use this store. Never cache HTTP requests,
/// signed URLs, search terms, audio or playback authorisation here.
actor AudioPreviews {
    enum Owner: Sendable {
        case books(UUID)
        case music(LibraryScope, HouseholdProfile)

        var folder: String {
            switch self {
            case .books(let id): "book-covers-" + id.uuidString
            case .music(let scope, _): "music-preview-" + scope.id.uuidString
            }
        }
    }

    private let vault: Vault
    private let owner: Owner
    private struct Pending {
        let task: Task<Data, Error>
        var readers: Set<UUID>
    }

    private var pending: [ArtworkKey: Pending] = [:]

    init(vault: Vault, owner: Owner) {
        self.vault = vault
        self.owner = owner
    }

    func saved(_ key: ArtworkKey) async -> Data? {
        try? await vault.audioPreview(key, owner: owner, maxAge: 7 * 86_400)
    }

    func discard(_ key: ArtworkKey) async {
        pending.removeValue(forKey: key)?.task.cancel()
        await vault.discardAudioPreview(key, owner: owner)
    }

    private func leave(_ key: ArtworkKey, reader: UUID) {
        guard pending[key]?.readers.remove(reader) != nil else { return }
        if pending[key]?.readers.isEmpty == true { pending.removeValue(forKey: key)?.task.cancel() }
    }

    func load(_ key: ArtworkKey, image: Bool, force: Bool = false,
              fetch: @escaping @Sendable () async throws -> Data) async throws -> Data {
        try Task.checkCancellation()
        let reader = UUID()
        let task: Task<Data, Error>
        if !force, let shared = pending[key] {
            task = shared.task
            pending[key]?.readers.insert(reader)
        } else {
            pending[key]?.task.cancel()
            task = Task { [vault, owner] in
                if !force, let data = try? await vault.audioPreview(key, owner: owner, maxAge: image ? 86_400 : 120) {
                    return data
                }
                try Task.checkCancellation()
                let data = try await fetch()
                try Task.checkCancellation()
                if image {
                    guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0
                    else { return data }
                }
                try? await vault.saveAudioPreview(data, key: key, owner: owner)
                return data
            }
            pending[key] = Pending(task: task, readers: [reader])
        }
        defer { leave(key, reader: reader) }
        do {
            let result = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                Task { await self.leave(key, reader: reader) }
            }
            try Task.checkCancellation()
            guard pending[key]?.task == task else { throw CancellationError() }
            return result
        } catch {
            let revoked = error as? PlaybackIssue == .rejected || (error as? MusicLibraryError)?.invalidatesPreview == true
            if pending[key]?.task == task, revoked {
                for request in pending.values { request.task.cancel() }
                pending.removeAll()
                await vault.discardAudio(owner)
            }
            throw error
        }
    }
}

extension MusicLibraryError {
    public var invalidatesPreview: Bool {
        self == .reauthenticate || self == .forbidden || self == .musicAppsDisabled
    }
}

public struct MusicPreview: Sendable {
    public let albums: [MusicAlbum]
    public let playlists: [MusicPlaylist]
    public let artists: [MusicArtist]
}

extension OpenSubsonic {
    private enum Row: String {
        case albums, playlists, artists
        var key: ArtworkKey { ArtworkKey(rawValue, tag: "music-row-v1") }
    }

    public func savedPreview(collections: Bool) async -> MusicPreview? {
        guard let previews, !Task.isCancelled else { return nil }
        do { try transport?.check() } catch { return nil }
        func read<T: Decodable & Identifiable>(_ row: Row) async -> [T]? where T.ID == MusicID {
            guard let data = await previews.saved(row.key),
                  let items = try? PropertyListDecoder().decode([T].self, from: data),
                  items.allSatisfy({ $0.id.scope == scope }) else { return nil }
            return items
        }
        guard let albums: [MusicAlbum] = await read(.albums) else { return nil }
        let playlists: [MusicPlaylist] = collections ? await read(.playlists) ?? [] : []
        let artists: [MusicArtist] = collections ? await read(.artists) ?? [] : []
        guard !Task.isCancelled else { return nil }
        do { try transport?.check() } catch { return nil }
        return MusicPreview(albums: albums, playlists: playlists, artists: artists)
    }

    private func row<T: Codable & Sendable & Identifiable>(_ row: Row, force: Bool,
        fetch: @escaping @Sendable () async throws -> [T]) async throws -> [T] where T.ID == MusicID {
        try Task.checkCancellation()
        try transport?.check()
        guard let previews else { return try await fetch() }
        let data = try await previews.load(row.key, image: false, force: force) {
            try await PropertyListEncoder().encode(fetch())
        }
        try transport?.check()
        if let items = try? PropertyListDecoder().decode([T].self, from: data),
           items.allSatisfy({ $0.id.scope == scope }) { return items }
        await previews.discard(row.key)
        if !force { return try await self.row(row, force: true, fetch: fetch) }
        throw MusicLibraryError.invalidResponse
    }

    public func previewAlbums(force: Bool = false) async throws -> [MusicAlbum] {
        try await row(.albums, force: force) { try await Array(newestAlbums(limit: 30).prefix(30)) }
    }

    public func previewArtists(force: Bool = false) async throws -> [MusicArtist] {
        try await row(.artists, force: force) { try await Array(search("", offset: 0, limit: 18).artists.prefix(18)) }
    }

    public func previewPlaylists(force: Bool = false) async throws -> [MusicPlaylist] {
        try await row(.playlists, force: force) { try await Array(playlists().prefix(18)) }
    }

    func discardPlaylistPreview() async {
        await previews?.discard(Row.playlists.key)
    }
}
