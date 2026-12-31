// SPDX-License-Identifier: MPL-2.0
#if !os(tvOS) && !KATER_IOS15 && (KATER_TEST || DEBUG)
import AVFoundation
import CryptoKit
import Foundation

/// A snapshot of exactly what the listener selected. No future membership
/// changes are imported. Duplicate playlist occurrences keep their order.
public struct MusicDownload: Identifiable, Sendable {
    public struct Selection: Identifiable, Sendable, Codable {
        public let id: MusicID
        public let name: String
        public let tracks: [MusicTrack]
        public let bytes: Int64

        public init?(id: MusicID, name: String, tracks: [MusicTrack]) {
            guard id.kind == .album || id.kind == .playlist, !tracks.isEmpty else { return nil }
            var seen = [MusicID: MusicTrack]()
            var bytes: Int64 = 0
            for track in tracks {
                guard track.id.scope == id.scope, track.id.kind == .track, track.localCopy == nil,
                      let album = track.album, album.kind == .album, album.scope == id.scope,
                      id.kind != .album || album == id, let size = track.size, size > 0,
                      let ext = track.suffix?.lowercased(), MusicDownloads.extensions.contains(ext)
                else { return nil }
                if let original = seen[track.id] {
                    guard original.album == album, original.size == size, original.suffix == track.suffix,
                          original.musicBrainzID == track.musicBrainzID else { return nil }
                } else {
                    seen[track.id] = track
                    guard bytes <= Int64.max - size else { return nil }
                    bytes += size
                }
            }
            self.id = id
            self.name = name
            self.tracks = tracks
            self.bytes = bytes
        }
    }

    public var id: MusicID { selection.id }
    public let selection: Selection
    public let available: [MusicTrack]
    public let received: Int64
    public let damaged: Bool
    public var complete: Bool { available.count == selection.tracks.count }
}

/// Encrypted manifest per connection. Only fully verified revisions can
/// enter a playback queue. Partial files and their checkpoints are private.
public actor MusicDownloads {
    static let extensions = Set(["mp3", "m4a", "aac", "wav", "flac", "aiff", "aif", "caf"])
    private struct Collection: Codable {
        let selection: MusicDownload.Selection
        let expires: Date?
        var files: [MusicID: UUID] = [:]
    }
    private struct File: Codable {
        let id: UUID
        let track: MusicID
        let album: MusicID?
        let recording: UUID?
        let ext: String
        let bytes: Int64
        let revision: String
        var digest: Data?

        func matches(_ item: MusicTrack) -> Bool {
            track == item.id && album == item.album && recording == item.musicBrainzID
                && bytes == item.size && ext == item.suffix?.lowercased()
        }
    }
    private struct Index: Codable {
        var collections: [MusicID: Collection] = [:]
        var files: [UUID: File] = [:]
    }

    private let owner: MusicConnection
    private let root: URL
    private let key: SymmetricKey
    private var index = Index()
    private var verified = Set<UUID>()
    private var resumed: [UUID: Int64] = [:]
    private var busy = false
    private var manifest: URL { root.appending(component: "library.v1") }
    private var context: Data { Data(owner.id.uuidString.utf8) }

    init(owner: MusicConnection, root: URL, key: Data) {
        self.owner = owner
        self.root = root
        self.key = SymmetricKey(data: key)
    }

    private func url(_ file: File) -> URL {
        root.appending(component: file.id.uuidString).appendingPathExtension(file.ext)
    }

    private func erase(_ file: File) {
        let path = url(file)
        for part in [path, path.appendingPathExtension("checkpoint")] { try? FileManager.default.removeItem(at: part) }
        verified.remove(file.id)
        resumed[file.id] = nil
    }

    private func commit(_ updated: Index) throws {
        var next = updated
        let retained = Set(next.collections.values.flatMap { $0.files.values })
        next.files = next.files.filter { retained.contains($0.key) }
        let bytes = try PropertyListEncoder().encode(next)
        let box = try AES.GCM.seal(bytes, using: key, authenticating: context)
        guard let data = box.combined else { throw PlaybackIssue.keychain }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var folder = root
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        try data.write(to: manifest, options: .atomic)
        let discarded = index.files.values.filter { !retained.contains($0.id) }
        index = next
        for file in discarded { erase(file) }
    }

    public func restore() async throws {
        guard !busy else { throw PlaybackIssue.busy }
        guard FileManager.default.fileExists(atPath: manifest.path) else { return }
        busy = true
        defer { busy = false }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: manifest))
        let bytes = try AES.GCM.open(box, using: key, authenticating: context)
        let stored = try PropertyListDecoder().decode(Index.self, from: bytes)
        guard stored.files.allSatisfy({ id, file in
            file.id == id && file.track.scope == owner.scope && Self.extensions.contains(file.ext)
        }), stored.collections.allSatisfy({ id, group in
            group.selection.id == id && id.scope == owner.scope
        }) else { throw DownloadError.damaged }
        index = stored
        verified = []
        resumed = [:]
        try expire()
        for file in index.files.values {
            try Task.checkCancellation()
            if file.digest == nil {
                resumed[file.id] = await DownloadWriter(file: url(file), size: file.bytes).pausedByteCount()
            } else if (try? await verify(file)) != nil {
                verified.insert(file.id)
            }
        }
        try Task.checkCancellation()
        let known = Set(index.files.values.flatMap { [url($0).lastPathComponent, url($0).lastPathComponent + ".checkpoint"] })
        for path in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            where path.lastPathComponent != manifest.lastPathComponent && !known.contains(path.lastPathComponent) {
            try? FileManager.default.removeItem(at: path)
        }
    }

    func expire(now: Date = .now) throws {
        var next = index
        next.collections = next.collections.filter { $0.value.expires.map { $0 > now } ?? true }
        if next.collections.count != index.collections.count { try commit(next) }
    }

    private func verify(_ file: File) async throws {
        let path = url(file)
        let properties = try path.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard properties.isRegularFile == true, properties.isSymbolicLink != true,
              properties.fileSize.map(Int64.init) == file.bytes else { throw DownloadError.damaged }
        let stream = try FileHandle(forReadingFrom: path)
        defer { try? stream.close() }
        var hash = SHA256()
        while let block = try stream.read(upToCount: 1_048_576), !block.isEmpty {
            try Task.checkCancellation()
            hash.update(data: block)
        }
        guard Data(hash.finalize()) == file.digest else { throw DownloadError.damaged }
        let media = AVURLAsset(url: path)
        guard try await media.load(.isPlayable), try await media.load(.duration).seconds > 0,
              try await !media.loadTracks(withMediaType: .audio).isEmpty else { throw DownloadError.damaged }
    }

    public func snapshots() throws -> [MusicDownload] {
        try expire()
        return index.collections.values.map { group in
            var counted = Set<UUID>()
            var bytes: Int64 = 0
            var damaged = false
            let ready = group.selection.tracks.compactMap { track -> MusicTrack? in
                guard let id = group.files[track.id], let file = index.files[id], file.matches(track)
                else { return nil }
                let first = counted.insert(id).inserted
                guard verified.contains(id) else {
                    if file.digest != nil { damaged = true }
                    if first { bytes += resumed[id] ?? 0 }
                    return nil
                }
                if first { bytes += file.bytes }
                return track.downloaded(id)
            }
            return MusicDownload(selection: group.selection, available: ready, received: bytes, damaged: damaged)
        }.sorted { $0.selection.name.localizedStandardCompare($1.selection.name) == .orderedAscending }
    }

    private func discardLibrary() throws {
        index = Index()
        verified = []
        resumed = [:]
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    public func revoke() throws {
        guard !busy else { throw PlaybackIssue.busy }
        try discardLibrary()
    }

    public func remove(_ id: MusicID) throws {
        guard !busy else { throw PlaybackIssue.busy }
        var next = index
        next.collections.removeValue(forKey: id)
        try commit(next)
    }

    public func stream(_ track: MusicTrack, readerID: UUID) async throws -> ListeningStream {
        try expire()
        guard let id = track.localCopy, verified.contains(id),
              let file = index.files[id], file.matches(track) else { throw DownloadError.damaged }
        do { try await verify(file) }
        catch is CancellationError { throw CancellationError() }
        catch { verified.remove(id); throw DownloadError.damaged }
        try Task.checkCancellation()
        try expire()
        guard verified.contains(id) else { throw DownloadError.permission }
        return ListeningStream(url: url(file), relay: nil, song: (track.id, readerID), file: id)
    }

    /// The caller confirms personal ownership for this selection. The
    /// separate account permission and original revision are rechecked on
    /// resume. Signed query URLs remain in the ephemeral transport.
    public func saveOwnRecordings(_ selection: MusicDownload.Selection, using client: OpenSubsonic,
                                  expires: Date? = nil,
                                  progress: @Sendable (Int64) async -> Void) async throws {
        guard !busy else { throw PlaybackIssue.busy }
        busy = true
        defer { busy = false }
        guard selection.id.scope == owner.scope, client.scope == owner.scope,
              MusicDownload.Selection(id: selection.id, name: selection.name,
                                      tracks: selection.tracks)?.bytes == selection.bytes,
              expires.map({ $0 > .now }) ?? true else { throw DownloadError.permission }
        guard try await client.downloadPermission(for: owner) else {
            try discardLibrary()
            throw DownloadError.permission
        }
        try expire()
        let id = selection.id
        if index.collections[id] == nil {
            var next = index
            next.collections[id] = Collection(selection: selection, expires: expires)
            try commit(next)
        }
        guard let group = index.collections[id],
              group.selection.tracks.elementsEqual(selection.tracks, by: {
                  $0.id == $1.id && $0.album == $1.album && $0.musicBrainzID == $1.musicBrainzID
                      && $0.size == $1.size && $0.suffix == $1.suffix
              }) else { throw DownloadError.changed }
        var done = Set<MusicID>()
        var bytes: Int64 = 0
        for track in group.selection.tracks where done.insert(track.id).inserted {
            try Task.checkCancellation()
            let base = bytes
            try await save(track, in: id, using: client) { delta in await progress(base + delta) }
            bytes += track.size ?? 0
            await progress(bytes)
        }
    }

    private func save(_ track: MusicTrack, in group: MusicID, using client: OpenSubsonic,
                      progress: @Sendable (Int64) async -> Void) async throws {
        if let id = index.collections[group]?.files[track.id], verified.contains(id) { return }
        let source = try await client.original(track)
        guard let revision = source.revision, let ext = track.suffix?.lowercased() else { throw DownloadError.version }
        try Task.checkCancellation()
        if let prior = index.collections[group]?.files[track.id], index.files[prior]?.revision != revision {
            // Do not silently replace the file a listener originally approved.
            throw DownloadError.changed
        }
        let existing = index.files.values.first {
            $0.matches(track) && $0.revision == revision && (verified.contains($0.id) || $0.digest == nil)
        }
        var file = existing ?? File(id: UUID(), track: track.id, album: track.album, recording: track.musicBrainzID,
                                    ext: ext, bytes: source.size, revision: revision)
        try expire()
        guard index.collections[group] != nil else { throw DownloadError.permission }
        var next = index
        next.files[file.id] = file
        next.collections[group]?.files[track.id] = file.id
        try commit(next)
        if verified.contains(file.id) { return }
        let writer = DownloadWriter(file: url(file), size: file.bytes)
        do { file.digest = try await writer.run(source: source, progress: progress) }
        catch is DecodingError { erase(file); throw DownloadError.damaged }
        catch DownloadError.damaged { erase(file); throw DownloadError.damaged }
        catch {
            resumed[file.id] = await writer.pausedByteCount()
            throw error
        }
        resumed[file.id] = nil
        do { try await verify(file) }
        catch is CancellationError { throw CancellationError() }
        catch { erase(file); throw DownloadError.damaged }
        try Task.checkCancellation()
        try expire()
        guard index.collections[group]?.files[track.id] == file.id else { throw DownloadError.permission }
        var finished = index
        finished.files[file.id] = file
        try commit(finished)
        verified.insert(file.id)
        try? FileManager.default.removeItem(at: url(file).appendingPathExtension("checkpoint"))
    }
}
#endif
