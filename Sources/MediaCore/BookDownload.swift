// SPDX-License-Identifier: MPL-2.0
import Foundation

/// A download is an ordered set of provider files. Chapters use the book
/// clock and can cross any number of file boundaries.
public struct BookDownload: Codable, Sendable, Identifiable {
    struct Part: Codable, Hashable, Sendable {
        let ino: String
        let ext: String
        let bytes: Int64
        let modified: Double?
        let duration: Double
    }

    public let id: UUID
    public let book: Audiobook
    public let chapters: [ListeningSession.Chapter]
    let parts: [Part]
    var verified: [Data] = []
    public var bytes: Int64 { parts.reduce(0) { $0 + $1.bytes } }
    public var finished: Bool { parts.count == verified.count && !parts.isEmpty }

    /// Recover the same identity from downloads made before catalogue file checks.
    public var savedBook: Audiobook {
        var saved = book
        saved.fileCount = saved.fileCount ?? parts.count
        saved.files = .verified(parts)
        return saved
    }

    public func matches(_ candidate: Audiobook) -> Bool {
        savedBook.recording.matches(candidate.recording)
    }

    static func plan(_ data: Data, book: Audiobook) throws -> Self {
        struct Item: Decodable {
            struct Media: Decodable {
                struct Audio: Decodable {
                    struct Metadata: Decodable {
                        let ext: String
                        let size: Int64
                        let mtimeMs: Double?
                    }
                    let ino: String
                    let index: Int?
                    let duration: Double?
                    let metadata: Metadata
                    let isExcluded, isInvalid: Bool?
                }
                let audioFiles: [Audio]
            }
            let id: String
            let media: Media
        }
        let item = try JSONDecoder().decode(Item.self, from: data)
        let files = item.media.audioFiles.filter { $0.isExcluded != true && $0.isInvalid != true }
            .sorted { ($0.index ?? 0) < ($1.index ?? 0) }
        guard item.id == book.id, Audiobookshelf.valid(book.id), !files.isEmpty, files.count <= 10000,
            Set(files.map(\.ino)).count == files.count,
            files.count == 1 || Set(files.compactMap(\.index)).count == files.count
        else { throw PlaybackIssue.invalidData }
        let parts = try files.map { file in
            let ext = file.metadata.ext.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard Audiobookshelf.valid(file.ino), file.metadata.size > 0, file.metadata.size < 1_000_000_000_000,
                let duration = file.duration, duration.isFinite, duration > 0,
                ["mp3", "m4b", "m4a", "aac", "mp4", "wav", "flac", "aiff", "aif", "caf"].contains(ext)
            else { throw PlaybackIssue.unsupported }
            return Part(ino: file.ino, ext: ext, bytes: file.metadata.size, modified: file.metadata.mtimeMs,
                        duration: duration)
        }
        let duration = parts.reduce(0) { $0 + $1.duration }
        guard abs(duration - book.duration) < 2 else { throw DownloadError.changed }
        return try Self(id: UUID(), book: book, chapters: Audiobookshelf.decodeChapters(data, duration: duration), parts: parts)
    }

    func directory(_ root: URL) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func file(_ root: URL, index: Int) -> URL {
        directory(root).appending(component: String(index)).appendingPathExtension(parts[index].ext)
    }

    func present(_ root: URL, index: Int) -> Bool {
        guard verified.indices.contains(index), verified[index].count == 32,
            let values = try? file(root, index: index).resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
            values.isRegularFile == true, let size = values.fileSize else { return false }
        return Int64(size) == parts[index].bytes
    }

    func received(_ root: URL) async -> Int64 {
        var count: Int64 = 0
        for i in parts.indices {
            if present(root, index: i) { count += parts[i].bytes }
            else {
                let writer = DownloadWriter(file: file(root, index: i), size: parts[i].bytes)
                return count + (await writer.pausedByteCount() ?? 0)
            }
        }
        return count
    }

    func session(_ root: URL, progress: ListeningPosition?) throws -> ListeningSession {
        guard finished else { throw DownloadError.damaged }
        var offset = 0.0
        let tracks = try parts.indices.map { index in
            guard present(root, index: index) else { throw DownloadError.damaged }
            let part = parts[index]
            let url = file(root, index: index)
            defer { offset += part.duration }
            return try ListeningSession.Track(offset: offset, duration: part.duration,
                file: LocalFileSource(root: url), filename: url.lastPathComponent, size: part.bytes)
        }
        return try ListeningSession(id: UUID().uuidString, tracks: tracks, chapters: chapters, progress: progress)
    }
}
