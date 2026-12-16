import CryptoKit
import Foundation

/// OpenSubtitles moviehash is a lookup hint. The local edition key also
/// includes the connection scope, library item and specific media source.
public struct SubtitleEdition: Sendable, Equatable {
    let owner: UUID
    let key: String

    public init?(ticket: Ticket) {
        guard let prefix = ticket.item.id.split(separator: "/").first,
              let owner = UUID(uuidString: String(prefix)), !ticket.mediaSource.isEmpty else { return nil }
        self.owner = owner
        let parts = [ticket.item.id, ticket.mediaSource].map { String($0.utf8.count) + "#" + $0 }.joined()
        key = SHA256.hash(data: Data(parts.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static let block = 65_536

    static func hash(size: Int64, first: Data, last: Data) throws -> String {
        guard size >= Int64(block * 2), first.count == block, last.count == block else { throw PlaybackIssue.unsupported }
        var sum = UInt64(size)
        for part in [first, last] {
            part.withUnsafeBytes { bytes in
                for offset in stride(from: 0, to: block, by: 8) {
                    sum &+= UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
                }
            }
        }
        return String(format: "%016llx", sum)
    }

    static func fingerprint(_ source: any FileSource) async throws -> String {
        let before = try await source.info("")
        guard !before.directory, let size = before.size, size >= Int64(2 * block) else { throw PlaybackIssue.unsupported }
        let first = try await source.read("", from: 0, count: block)
        let last = try await source.read("", from: size - Int64(block), count: block)
        guard before == (try await source.info("")) else { throw PlaybackIssue.invalidData }
        return try hash(size: size, first: first, last: last)
    }

    private struct Window {
        let bytes: Data
        let length: Int64
        let version: String?
    }

    /// Never let a server that ignores Range trigger a full video download.
    private static func window(_ url: URL, start: Int64) async throws -> Window {
        var request = URLRequest(url: url)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let end = start + Int64(block - 1)
        request.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        let (bytes, result) = try await HTTP.session.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let response = result as? HTTPURLResponse, response.statusCode == 206,
              let range = response.value(forHTTPHeaderField: "Content-Range"),
              let length = range.split(separator: "/").last.flatMap({ Int64($0) }), length >= Int64(2 * block),
              range == "bytes \(start)-\(end)/\(length)", end < length else { throw PlaybackIssue.unsupported }
        var body = Data()
        body.reserveCapacity(block)
        for try await byte in bytes {
            guard body.count < block else { throw PlaybackIssue.invalidData }
            body.append(byte)
        }
        guard body.count == block else { throw PlaybackIssue.invalidData }
        return Window(bytes: body, length: length, version: response.value(forHTTPHeaderField: "ETag")
            ?? response.value(forHTTPHeaderField: "Last-Modified"))
    }

    public static func fingerprint(for ticket: Ticket) async throws -> String {
        guard ticket.direct else { throw PlaybackIssue.unsupported }
        try Task.checkCancellation()
        if ticket.url.isFileURL { return try await fingerprint(LocalFileSource(root: ticket.url)) }
        guard ["http", "https"].contains(ticket.url.scheme?.lowercased()) else { throw PlaybackIssue.invalidAddress }
        let first = try await window(ticket.url, start: 0)
        let last = try await window(ticket.url, start: first.length - Int64(block))
        guard first.length == last.length, first.version == last.version else { throw PlaybackIssue.invalidData }
        return try hash(size: first.length, first: first.bytes, last: last.bytes)
    }
}
