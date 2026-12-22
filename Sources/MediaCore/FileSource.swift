import Foundation

/// A path is relative to an authorised root. A source may represent a single
/// file, in which case the empty path refers to that file.
public struct FileEntry: Identifiable, Codable, Equatable, Sendable {
    public let path: String
    public let directory: Bool
    public let size: Int64?
    public let modified: Date?
    public var id: String { path }
    public var name: String { String(path.split(separator: "/").last ?? "") }
    public init(path: String, directory: Bool, size: Int64?, modified: Date? = nil) {
        self.path = path
        self.directory = directory
        self.size = size
        self.modified = modified
    }
}

public protocol FileSource: Sendable {
    func info(_ path: String) async throws -> FileEntry
    func list(_ path: String) async throws -> [FileEntry]
    func read(_ path: String, from offset: Int64, count: Int) async throws -> Data
    func stream(
        _ path: String, from offset: Int64, chunkSize: Int,
        receive: @Sendable (Data, Int64) async throws -> Void
    ) async throws -> Int64
}

extension FileSource {
    /// Deliver one bounded chunk at a time. The consumer controls backpressure
    /// and can persist the next offset after the chunk reaches disk.
    @discardableResult
    public func stream(
        _ path: String, from offset: Int64 = 0, chunkSize: Int = 256 * 1024,
        receive: @Sendable (Data, Int64) async throws -> Void
    ) async throws -> Int64 {
        try validateRead(offset, chunkSize)
        var cursor = offset
        while true {
            try Task.checkCancellation()
            let data = try await read(path, from: cursor, count: chunkSize)
            if data.isEmpty { break }
            try Task.checkCancellation()
            guard data.count <= chunkSize, cursor <= Int64.max - Int64(data.count) else { throw PlaybackIssue.invalidData }
            cursor += Int64(data.count)
            try await receive(data, cursor)
            if data.count < chunkSize { break }
        }
        return cursor
    }
}

func validateRead(_ offset: Int64, _ count: Int) throws {
    guard offset >= 0, (1...4_194_304).contains(count), offset <= Int64.max - Int64(count)
    else { throw PlaybackIssue.invalidData }
}

public struct LocalFileSource: FileSource {
    public let root: URL
    public init(root: URL) throws {
        guard root.isFileURL else { throw PlaybackIssue.invalidAddress }
        self.root = root.standardizedFileURL.resolvingSymlinksInPath()
    }

    public func url(_ path: String) throws -> URL {
        if path.isEmpty { return root }
        var result = root
        for component in path.split(separator: "/", omittingEmptySubsequences: false) {
            guard !component.isEmpty, component != ".", component != "..", !component.contains("\0") else {
                throw PlaybackIssue.invalidAddress
            }
            result = result.appending(component: String(component))
        }
        let resolved = result.standardizedFileURL.resolvingSymlinksInPath()
        guard resolved.pathComponents.starts(with: root.pathComponents) else { throw PlaybackIssue.rejected }
        return resolved
    }

    private static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey,
    ]

    public func info(_ path: String) async throws -> FileEntry {
        try Task.checkCancellation()
        let values = try url(path).resourceValues(forKeys: Self.keys)
        guard values.isDirectory == true || values.isRegularFile == true else { throw PlaybackIssue.unsupported }
        return FileEntry(path: path, directory: values.isDirectory == true, size: values.fileSize.map(Int64.init),
            modified: values.contentModificationDate)
    }

    public func list(_ path: String) async throws -> [FileEntry] {
        try Task.checkCancellation()
        let files = try FileManager.default.contentsOfDirectory(at: url(path),
            includingPropertiesForKeys: Array(Self.keys), options: [.skipsHiddenFiles, .skipsPackageDescendants])
        var entries = [FileEntry]()
        for file in files {
            try Task.checkCancellation()
            let values = try file.resourceValues(forKeys: Self.keys)
            guard values.isSymbolicLink != true, values.isDirectory == true || values.isRegularFile == true else { continue }
            let child = path.isEmpty ? file.lastPathComponent : path + "/" + file.lastPathComponent
            entries.append(FileEntry(path: child, directory: values.isDirectory == true,
                size: values.fileSize.map(Int64.init), modified: values.contentModificationDate))
        }
        return entries.sorted { $0.path < $1.path }
    }

    public func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
        try validateRead(offset, count)
        try Task.checkCancellation()
        let file = try FileHandle(forReadingFrom: url(path))
        defer { try? file.close() }
        try file.seek(toOffset: UInt64(offset))
        var bytes = Data()
        while bytes.count < count {
            try Task.checkCancellation()
            guard let data = try file.read(upToCount: count - bytes.count), !data.isEmpty else { break }
            bytes.append(data)
        }
        return bytes
    }
}

public struct HTTPFileSource: FileSource {
    let url: URL

    // Validate the entire 206 span before handing bytes to a decoder or a
    // resumable writer. Return the exclusive end so cursor checks stay safe.
    static func partialEnd(_ response: HTTPURLResponse, offset: Int64, count: Int? = nil) throws -> Int64 {
        guard let range = response.value(forHTTPHeaderField: "Content-Range"),
            range.hasPrefix("bytes \(offset)-"), offset >= 0 else { throw PlaybackIssue.invalidData }
        let parts = range.dropFirst("bytes \(offset)-".count).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].allSatisfy(\.isNumber), let last = Int64(parts[0]),
            last >= offset, last < Int64.max else { throw PlaybackIssue.invalidData }
        let end = last + 1
        let length = end - offset
        guard response.expectedContentLength < 0 || response.expectedContentLength == length,
            count.map({ length <= $0 }) ?? true else { throw PlaybackIssue.invalidData }
        if parts[1] != "*" {
            guard parts[1].allSatisfy(\.isNumber), let total = Int64(parts[1]), total >= end,
                count != nil || end == total else { throw PlaybackIssue.invalidData }
        }
        return end
    }

    private(set) var authorization: String?
    private var plexHeaders: [String: String]?
    init(plex request: URLRequest) throws {
        guard let url = request.url, request.value(forHTTPHeaderField: "X-Plex-Token") != nil else {
            throw PlaybackIssue.rejected
        }
        try self.init(url: url)
        plexHeaders = request.allHTTPHeaderFields
    }

    public init(url: URL) throws { self.url = try HTTP.address(url.absoluteString) }

    init(url: URL, authorization: String) throws {
        try self.init(url: url)
        self.authorization = authorization
    }

    public func list(_ path: String) async throws -> [FileEntry] { throw PlaybackIssue.unsupported }

    /// Keep a single response open even when a host ignores Range. Only the
    /// requested block and URLSession's network buffers are resident.
    @discardableResult
    public func stream(
        _ path: String, from offset: Int64 = 0, chunkSize: Int = 256 * 1024,
        receive: @Sendable (Data, Int64) async throws -> Void
    ) async throws -> Int64 {
        guard path.isEmpty else { throw PlaybackIssue.missing }
        try validateRead(offset, chunkSize)
        var request = URLRequest(url: url)
        if let plexHeaders { request.allHTTPHeaderFields = plexHeaders }
        if let authorization { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if offset > 0 { request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
        let (bytes, result) = try await HTTP.transferSession.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let response = result as? HTTPURLResponse else { throw PlaybackIssue.invalidData }
        let range = response.value(forHTTPHeaderField: "Content-Range") ?? ""
        if response.statusCode == 416, range == "bytes */\(offset)" { return offset }
        try PlaybackIssue.check(response)
        guard response.statusCode == 200 || response.statusCode == 206 else { throw PlaybackIssue.invalidData }
        let end = response.statusCode == 206 ? try Self.partialEnd(response, offset: offset) : nil
        var skip = end == nil ? offset : 0
        var cursor = offset
        var block = Data()
        block.reserveCapacity(chunkSize)
        for try await byte in bytes {
            if skip > 0 { skip -= 1; continue }
            block.append(byte)
            if block.count == chunkSize {
                try Task.checkCancellation()
                guard Int64(block.count) <= (end ?? Int64.max) - cursor else { throw PlaybackIssue.invalidData }
                cursor += Int64(block.count)
                try await receive(block, cursor)
                block.removeAll(keepingCapacity: true)
            }
        }
        try Task.checkCancellation()
        guard skip == 0, Int64(block.count) <= Int64.max - cursor,
            end == nil || cursor + Int64(block.count) == end else { throw PlaybackIssue.invalidData }
        if !block.isEmpty {
            cursor += Int64(block.count)
            try await receive(block, cursor)
        }
        return cursor
    }

    public func info(_ path: String) async throws -> FileEntry {
        guard path.isEmpty else { throw PlaybackIssue.missing }
        var request = URLRequest(url: url)
        if let plexHeaders { request.allHTTPHeaderFields = plexHeaders }
        if let authorization { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
        request.httpMethod = "HEAD"
        let (_, response) = try await HTTP.session.data(for: request)
        try PlaybackIssue.check(response)
        let size = response.expectedContentLength
        return FileEntry(path: "", directory: false, size: size < 0 ? nil : size)
    }

    public func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
        guard path.isEmpty else { throw PlaybackIssue.missing }
        try validateRead(offset, count)
        var request = URLRequest(url: url)
        if let plexHeaders { request.allHTTPHeaderFields = plexHeaders }
        if let authorization { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("bytes=\(offset)-\(offset + Int64(count) - 1)", forHTTPHeaderField: "Range")
        let (bytes, result) = try await HTTP.session.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let response = result as? HTTPURLResponse else { throw PlaybackIssue.invalidData }
        let range = response.value(forHTTPHeaderField: "Content-Range") ?? ""
        if response.statusCode == 416, range.hasPrefix("bytes */"),
            let length = Int64(range.dropFirst(8)), length >= 0, offset >= length { return Data() }
        try PlaybackIssue.check(response)
        var skip = offset
        var expected = count
        if response.statusCode == 206 {
            expected = Int(try Self.partialEnd(response, offset: offset, count: count) - offset)
            skip = 0
        } else if response.statusCode != 200 { throw PlaybackIssue.invalidData }
        var block = Data()
        block.reserveCapacity(expected)
        for try await byte in bytes {
            if skip > 0 { skip -= 1 }
            else {
                block.append(byte)
                if block.count == expected { break }
            }
        }
        try Task.checkCancellation()
        if response.statusCode == 206 && block.count != expected { throw PlaybackIssue.invalidData }
        return block
    }
}
