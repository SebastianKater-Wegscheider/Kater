import CryptoKit
import Darwin
import Foundation

/// Only failures from the configured sources count. A pending check, an
/// empty account list or the lack of public internet cannot force local mode.
public enum DownloadHome: Equatable, Sendable {
    case normal, mixed, local

    public init(sources: [PlaybackIssue?]) {
        let failures = sources.compactMap { $0 }
        if failures.isEmpty { self = .normal }
        else if failures.count == sources.count { self = .local }
        else { self = .mixed }
    }
}

public enum DownloadError: LocalizedError {
    case space, damaged, permission, changed, version

    public var errorDescription: String? {
        switch self {
        case .space: "Free up space before resuming the download."
        case .damaged: "The downloaded data failed verification. Delete this copy and try again."
        case .permission: "The server did not allow this download."
        case .changed: "The original file changed. Delete the partial download before starting again."
        case .version: "Only the original, directly playable version is available for download."
        }
    }
}

/// The encrypted shelf holds the description and selections. No stream URL,
/// server password, token or server filename is stored in this record.
public struct OfflineCopy: Codable, Sendable, Identifiable {
    public let id: UUID
    public let film: Film
    public let bytes: Int64
    public let source: String
    let container: String
    let revision: String
    let audio: [Track]
    let captions: [Track]
    public var audioIndex: Int?
    public var captionIndex: Int
    public var baseline: WatchState
    public var digest: Data?

    /// Explicit version picks are server actions. Automatic playback must never
    /// substitute an original from a different account, episode or edition.
    public func matches(_ item: Film, preferredSource: String?) -> Bool {
        film.id == item.id && film.itemID == item.itemID && digest?.count == 32
            && (preferredSource == nil || preferredSource == source)
    }

    public func hasCompleteFile(in directory: URL) -> Bool {
        guard digest?.count == 32, bytes > 0,
            let values = try? file(in: directory).resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        else { return false }
        return values.isRegularFile == true && values.fileSize.map { Int64($0) } == bytes
    }

    public func file(in directory: URL) -> URL {
        directory.appending(component: id.uuidString).appendingPathExtension(container)
    }

    public func remove(in directory: URL) throws {
        let file = file(in: directory)
        for url in [file, file.appendingPathExtension("checkpoint")] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

public struct DownloadPlan: Sendable {
    public let copy: OfflineCopy
    public let source: HTTPFileSource
}

extension Jellyfin {
    public func downloadPlan(for film: Film, previous: OfflineCopy? = nil, enableMPV: Bool,
        preference: TrackPreference? = nil) async throws -> DownloadPlan {
        guard account.source == .jellyfin else { throw PlaybackIssue.unsupported }
        guard account.owns(film.id), previous == nil || previous?.film.id == film.id else { throw PlaybackIssue.rejected }
        struct User: Decodable {
            struct PolicyInfo: Decodable { let EnableContentDownloading: Bool? }
            let Policy: PolicyInfo?
        }
        struct Detail: Decodable {
            struct SourceInfo: Decodable { let Id: String?; let Size: Int64? }
            let Id: String
            let CanDownload: Bool?
            let Etag: String?
            let MediaSources: [SourceInfo]?
        }
        let profile = try await request("Users/Me")
        guard try JSONDecoder().decode(User.self, from: profile).Policy?.EnableContentDownloading == true
        else { throw DownloadError.permission }
        let path = "Items/" + film.itemID
        let info = try await request(path, ["userId": account.userID, "fields": "CanDownload,MediaSources,Etag"])
        let detail = try JSONDecoder().decode(Detail.self, from: info)
        guard detail.Id == film.itemID, detail.CanDownload == true else { throw DownloadError.permission }
        guard let size = detail.MediaSources?.first(where: { $0.Id == film.itemID })?.Size, size > 0,
            let tag = detail.Etag, !tag.isEmpty else { throw DownloadError.version }
        let source = try HTTPFileSource(url: account.address.appending(path: path + "/Download"), authorization: authorization)
        if let previous {
            guard previous.revision == tag, previous.bytes == size else { throw DownloadError.changed }
            return DownloadPlan(copy: previous, source: source)
        }
        let ticket = try await prepare(film, policy: .directOnly, mediaSource: film.itemID, enableMPV: enableMPV) { sound, text in
            preference?.resolve(audio: sound, captions: text) ?? (nil, nil, false)
        }
        guard ticket.direct, ticket.mediaSource == film.itemID,
            let ext = ticket.version?.container.lowercased(), !ext.isEmpty, ext.count <= 12,
            ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
        else { throw DownloadError.version }
        let captions = ticket.captions.filter { $0.IsExternal != true }
        let audio = ticket.audio.filter { $0.IsExternal != true }
        let copy = OfflineCopy(id: UUID(), film: film, bytes: size, source: film.itemID, container: ext, revision: tag,
            audio: audio, captions: captions, audioIndex: audio.first { $0.id == ticket.audioIndex }?.id,
            captionIndex: captions.first { $0.id == ticket.captionIndex }?.id ?? -1, baseline: try await watchState(film.itemID))
        return DownloadPlan(copy: copy, source: source)
    }
}

/// One writer per file. A checkpoint acknowledges only a complete block.
/// An interrupted write is truncated to that checkpoint on the next attempt.
public actor DownloadWriter {
    private struct Checkpoint: Codable {
        let bytes: Int64
        let digest: Data
    }

    private let file: URL
    private let size: Int64
    private let checkpoint: URL
    private var hash = SHA256()
    private var cursor: Int64 = 0

    #if os(iOS) && !KATER_IOS15
        private let bookTransfer: (batch: DownloadBatch, index: Int)?

        init(file: URL, size: Int64, batch: DownloadBatch, index: Int) {
            self.file = file
            self.size = size
            checkpoint = file.appendingPathExtension("checkpoint")
            bookTransfer = (batch, index)
        }
    #endif

    public init(file: URL, size: Int64) {
        #if os(iOS) && !KATER_IOS15
            bookTransfer = nil
        #endif
        self.file = file
        self.size = size
        checkpoint = file.appendingPathExtension("checkpoint")
    }

    /// Display only. The writer still checks the saved digest before resuming.
    public func pausedByteCount() -> Int64? {
        guard let state = try? JSONDecoder().decode(Checkpoint.self, from: Data(contentsOf: checkpoint)),
            state.bytes > 0, state.bytes <= size,
            let stored = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
            stored >= state.bytes else { return nil }
        return state.bytes
    }

    static func hasSpace(remaining: Int64, available: Int64) -> Bool {
        remaining >= 0 && available >= remaining && available - remaining >= 32 * 1024 * 1024
    }

    private func scan(_ handle: FileHandle, length: Int64) throws -> SHA256 {
        try handle.seek(toOffset: 0)
        var hash = SHA256()
        var left = length
        while left > 0 {
            try Task.checkCancellation()
            guard let block = try handle.read(upToCount: Int(min(4_194_304, left))), !block.isEmpty
            else { throw DownloadError.damaged }
            hash.update(data: block)
            left -= Int64(block.count)
        }
        return hash
    }

    private func write(_ data: Data, to handle: FileHandle, end: Int64) throws {
        try Task.checkCancellation()
        guard end > cursor, end <= size, end - cursor == Int64(data.count) else { throw DownloadError.damaged }
        try handle.write(contentsOf: data)
        hash.update(data: data)
        cursor = end
        // The source can still reject the final response after delivering
        // the last chunk. Keep the prior checkpoint until verification.
        if cursor < size { try saveCheckpoint() }
    }

    private func transfer(_ source: any FileSource, path: String, to handle: FileHandle,
        progress: @Sendable (Int64) async -> Void) async throws {
        #if os(iOS) && !KATER_IOS15
            if path.isEmpty, let http = source as? HTTPFileSource, let authorization = http.authorization {
                let batch = bookTransfer?.batch ?? DownloadBatch(
                    files: [(http.url, size)], session: BackgroundDownloads.session)
                try await batch.stream(index: bookTransfer?.index ?? 0, authorization: authorization,
                    from: cursor, progress: progress) { data, end in
                    try await self.write(data, to: handle, end: end)
                }
                return
            }
        #endif
        let delivered = try await source.stream(path, from: cursor, chunkSize: 2 * 1024 * 1024) { data, end in
            try await self.write(data, to: handle, end: end)
            await progress(end)
        }
        guard delivered == size else { throw DownloadError.damaged }
    }

    private func saveCheckpoint() throws {
        let state = Checkpoint(bytes: cursor, digest: Data(hash.finalize()))
        try JSONEncoder().encode(state).write(to: checkpoint, options: .atomic)
    }

    public func run(source: any FileSource, path: String = "",
        progress: @Sendable (Int64) async -> Void) async throws -> Data {
        try Task.checkCancellation()
        let fm = FileManager.default
        var root = file.deletingLastPathComponent()
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try root.setResourceValues(flags)
        guard size > 0, file.isFileURL else { throw DownloadError.damaged }
        // Actor isolation alone cannot keep another writer out during an
        // await. Open and lock atomically, without truncating an existing file.
        let descriptor = try file.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { throw DownloadError.damaged }
            let fd = open(path, O_RDWR | O_CREAT | O_EXLOCK | O_NONBLOCK | O_NOFOLLOW, 0o600)
            guard fd >= 0 else {
                let code = POSIXErrorCode(rawValue: errno) ?? .EIO
                if code == .ENOSPC { throw DownloadError.space }
                throw POSIXError(code)
            }
            return fd
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var attributes = stat()
        guard fstat(descriptor, &attributes) == 0, attributes.st_mode & S_IFMT == S_IFREG,
            attributes.st_nlink == 1 else { throw DownloadError.damaged }
        cursor = 0
        hash = SHA256()
        if fm.fileExists(atPath: checkpoint.path) {
            let state = try JSONDecoder().decode(Checkpoint.self, from: Data(contentsOf: checkpoint))
            guard state.bytes > 0, state.bytes <= size else { throw DownloadError.damaged }
            hash = try scan(handle, length: state.bytes)
            guard Data(hash.finalize()) == state.digest else { throw DownloadError.damaged }
            cursor = state.bytes
        }
        try handle.truncate(atOffset: UInt64(cursor))
        try handle.seek(toOffset: UInt64(cursor))
        let available = try fm.attributesOfFileSystem(forPath: root.path)[.systemFreeSize] as? NSNumber
        guard let available, Self.hasSpace(remaining: size - cursor, available: available.int64Value) else {
            throw DownloadError.space
        }
        await progress(cursor)
        if cursor < size {
            try await transfer(source, path: path, to: handle, progress: progress)
        }
        try Task.checkCancellation()
        guard cursor == size else { throw DownloadError.damaged }
        try handle.synchronize()
        let expected = Data(hash.finalize())
        guard try Data(scan(handle, length: size).finalize()) == expected else { throw DownloadError.damaged }
        try saveCheckpoint()
        return expected
    }
}
