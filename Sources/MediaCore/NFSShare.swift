import Foundation
import Network

/// One explicitly chosen NFSv3 export over TCP. This client never mounts a
/// system volume and implements no file or directory modification operations.
public struct NFSShare: FileSource, Codable {
    public let host: String
    public let exportPath: String
    public let port: UInt16
    public let mountPort: UInt16?
    private let pool = NFSPool()
    private enum CodingKeys: CodingKey { case host, exportPath, port, mountPort }

    public init(host: String, exportPath: String, port: UInt16 = 2049, mountPort: UInt16? = nil) throws {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let dnsName = host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
                && label.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0)
                    || (97...122).contains($0) || $0 == 45 }
        }
        guard !host.isEmpty, host.utf8.count <= 253, dnsName || IPv6Address(host) != nil,
            port > 0, mountPort != 0, exportPath.hasPrefix("/"), exportPath.utf8.count <= 1024,
            exportPath == "/" || Self.validPath(String(exportPath.dropFirst())) else { throw PlaybackIssue.invalidAddress }
        self.host = host.lowercased()
        self.exportPath = exportPath
        self.port = port
        self.mountPort = mountPort
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(host: box.decode(String.self, forKey: .host), exportPath: box.decode(String.self, forKey: .exportPath),
            port: box.decode(UInt16.self, forKey: .port), mountPort: box.decodeIfPresent(UInt16.self, forKey: .mountPort))
    }

    static func validName(_ name: String) -> Bool {
        (1...255).contains(name.utf8.count) && name != "." && name != ".." && !name.contains("/") && !name.contains("\\")
            && name.rangeOfCharacter(from: .controlCharacters) == nil
    }

    static func validPath(_ path: String) -> Bool {
        guard path.utf8.count <= 4096 else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count <= 128 && parts.allSatisfy { validName(String($0)) }
    }

    public func info(_ path: String) async throws -> FileEntry {
        try await perform(path) { session in try await session.lookup(path).entry(path) }
    }

    public func list(_ path: String) async throws -> [FileEntry] {
        try await perform(path) { session in
            let folder = try await session.lookup(path)
            guard folder.type == 2 else { throw PlaybackIssue.missing }
            do { return try await session.list(folder.handle, path: path, plus: true) }
            catch PlaybackIssue.unsupported { return try await session.list(folder.handle, path: path, plus: false) }
        }
    }

    public func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
        try validateRead(offset, count)
        return try await perform(path) { session in
            let file = try await session.lookup(path)
            guard file.type == 1 else { throw PlaybackIssue.missing }
            return try await session.read(file, from: offset, count: count)
        }
    }

    private func perform<T: Sendable>(_ path: String, using operation: @Sendable (NFSVolume) async throws -> T) async throws -> T {
        guard path.isEmpty || Self.validPath(path) else { throw PlaybackIssue.invalidAddress }
        try Task.checkCancellation()
        if let cached = await pool.borrow() {
            do {
                let result = try await operation(cached)
                await pool.release(cached)
                return result
            } catch PlaybackIssue.offline {
                // A sleeping NAS or a restarted server invalidates a TCP
                // connection or its file handles. Retry this read only once.
                try Task.checkCancellation()
            }
        }
        let volume = try await NFSVolume.connect(self)
        let value = try await operation(volume)
        await pool.release(volume)
        return value
    }
}

/// Avoid interleaving RPC records across concurrent poster and player requests.
/// Only idle connections are retained, never a file or a directory listing.
private actor NFSPool {
    private var idle: [NFSVolume] = []
    func borrow() -> NFSVolume? { idle.popLast() }
    func release(_ volume: NFSVolume) {
        if idle.count < 2 { idle.append(volume) }
    }
}

private struct NFSVolume: Sendable {
    let rpc: NFSRPC
    let root: Data
    let unix: Bool
    var readLimit = 262_144

    static func connect(_ share: NFSShare) async throws -> Self {
        let port: UInt16
        if let supplied = share.mountPort {
            port = supplied
        } else {
            var request = NFSData()
            // Portmapper GETPORT for MOUNT v3 over TCP.
            for value: UInt32 in [100005, 3, 6, 0] { request.put(value) }
            let mapper = try NFSRPC(host: share.host, port: 111)
            var mapping = try await mapper.call(program: 100000, version: 2, procedure: 3, unix: false, args: request)
            guard let found = try UInt16(exactly: mapping.word()), found != 0 else { throw PlaybackIssue.unsupported }
            port = found
        }
        let mount = try NFSRPC(host: share.host, port: port)
        var request = NFSData()
        request.putBlob(Data(share.exportPath.utf8))
        var reply = try await mount.call(program: 100005, procedure: 1, unix: true, args: request)
        try reply.status()
        let root = try reply.handle()
        let count = try reply.word()
        guard count <= 128 else { throw PlaybackIssue.invalidData }
        var flavors = Set<UInt32>()
        for _ in 0..<count { flavors.insert(try reply.word()) }
        guard flavors.contains(1) || flavors.contains(0) else { throw PlaybackIssue.rejected }
        let rpc = try NFSRPC(host: share.host, port: share.port)
        var volume = Self(rpc: rpc, root: root, unix: flavors.contains(1))
        var info = try await volume.request(19, handle: root)
        _ = try info.optionalAttributes(root)
        let maximum = try Int(info.word())
        guard maximum >= 512 else { throw PlaybackIssue.invalidData }
        volume.readLimit = min(maximum, volume.readLimit)
        return volume
    }

    private func request(_ procedure: UInt32, handle: Data, fields: (inout NFSData) -> Void = { _ in }) async throws -> NFSData {
        var args = NFSData()
        args.putBlob(handle)
        fields(&args)
        var reply = try await rpc.call(program: 100003, procedure: procedure, unix: unix, args: args)
        try reply.status()
        return reply
    }

    private func attributes(_ handle: Data) async throws -> NFSNode {
        var result = try await request(1, handle: handle)
        return try result.attributes(handle)
    }

    private func child(_ name: String, in folder: Data) async throws -> NFSNode {
        var reply = try await request(3, handle: folder) { $0.putBlob(Data(name.utf8)) }
        let handle = try reply.handle()
        if let item = try reply.optionalAttributes(handle) { return item }
        return try await attributes(handle)
    }

    func lookup(_ path: String) async throws -> NFSNode {
        if path.isEmpty { return try await attributes(root) }
        var handle = root
        let components = path.split(separator: "/")
        for (index, part) in components.enumerated() {
            let item = try await child(String(part), in: handle)
            // Do not follow symlinks, even when they appear to stay in the export.
            guard item.type == 1 || item.type == 2 else { throw PlaybackIssue.rejected }
            if index == components.count - 1 { return item }
            guard item.type == 2 else { throw PlaybackIssue.missing }
            handle = item.handle
        }
        throw PlaybackIssue.invalidAddress
    }

    func list(_ folder: Data, path: String, plus: Bool) async throws -> [FileEntry] {
        var cookie: UInt64 = 0
        var verifier: UInt64 = 0
        var cursors = Set<UInt64>()
        var names = Set<String>()
        var entries = [FileEntry]()
        while cursors.insert(cookie).inserted, cursors.count <= 8192 {
            try Task.checkCancellation()
            var page = try await request(plus ? 17 : 16, handle: folder) { args in
                args.put64(cookie)
                args.put64(verifier)
                if plus { args.put(65_536) }
                args.put(262_144)
            }
            _ = try page.optionalAttributes(folder)
            verifier = try page.wide()
            while try page.flag() {
                _ = try page.wide()
                let raw = try page.blob(limit: 255)
                cookie = try page.wide()
                let attributes = plus ? try page.optionalAttributes(Data()) : nil
                if plus, try page.flag() { _ = try page.handle() }
                guard let name = String(data: raw, encoding: .utf8) else { throw PlaybackIssue.invalidData }
                if name == "." || name == ".." { continue }
                guard NFSShare.validName(name), names.count < 250_000, names.insert(name).inserted else {
                    throw PlaybackIssue.invalidData
                }
                if name.hasPrefix(".") { continue }
                let item: NFSNode
                if let attributes { item = attributes } else { item = try await child(name, in: folder) }
                if item.type == 1 || item.type == 2 {
                    let childPath = path.isEmpty ? name : "\(path)/\(name)"
                    guard NFSShare.validPath(childPath) else { throw PlaybackIssue.invalidData }
                    entries.append(item.entry(childPath))
                }
            }
            let eof = try page.flag()
            guard page.remaining == 0 else { throw PlaybackIssue.invalidData }
            if eof { return entries }
        }
        throw PlaybackIssue.invalidData
    }

    func read(_ node: NFSNode, from offset: Int64, count: Int) async throws -> Data {
        let total = Int(min(Int64(count), max(0, node.size - offset)))
        var result = Data()
        result.reserveCapacity(total)
        while result.count < total {
            let amount = min(total - result.count, readLimit)
            let position = offset + Int64(result.count)
            var reply = try await request(6, handle: node.handle) { args in
                args.put64(UInt64(position))
                args.put(UInt32(amount))
            }
            if let current = try reply.optionalAttributes(node.handle) {
                guard current.size == node.size, current.modified == node.modified else { throw PlaybackIssue.invalidData }
            }
            let received = try reply.word()
            let eof = try reply.flag()
            let bytes = try reply.blob(limit: amount)
            guard received == bytes.count, received > 0, reply.remaining == 0,
                !eof || position + Int64(received) == node.size else { throw PlaybackIssue.invalidData }
            result.append(bytes)
        }
        return result
    }
}

private struct NFSNode {
    let handle: Data
    let type: UInt32
    let size: Int64
    let modified: Date

    func entry(_ path: String) -> FileEntry {
        FileEntry(path: path, directory: type == 2, size: type == 2 ? nil : size, modified: modified)
    }
}

private extension NFSData {
    mutating func status() throws {
        switch try word() {
        case 0: return
        case 1, 13: throw PlaybackIssue.rejected
        case 2, 20: throw PlaybackIssue.missing
        case 70, 10001, 10008: throw PlaybackIssue.offline
        case 10004: throw PlaybackIssue.unsupported
        default: throw PlaybackIssue.invalidData
        }
    }

    mutating func handle() throws -> Data {
        let value = try blob(limit: 64)
        guard !value.isEmpty else { throw PlaybackIssue.invalidData }
        return value
    }

    mutating func optionalAttributes(_ handle: Data) throws -> NFSNode? {
        try flag() ? attributes(handle) : nil
    }

    mutating func attributes(_ handle: Data) throws -> NFSNode {
        let type = try word()
        for _ in 0..<4 { _ = try word() }
        guard let size = try Int64(exactly: wide()) else { throw PlaybackIssue.invalidData }
        // used, device specifier, filesystem ID, file ID and last access time
        for _ in 0..<5 { _ = try wide() }
        let seconds = try word()
        let nanos = try word()
        _ = try wide()
        guard nanos < 1_000_000_000 else { throw PlaybackIssue.invalidData }
        let modified = Date(timeIntervalSince1970: Double(seconds) + Double(nanos) / 1e9)
        return NFSNode(handle: handle, type: type, size: size, modified: modified)
    }
}
