import Foundation
import Network
#if canImport(SMB2)
internal import SMB2
internal import SMB2.Raw
#elseif KATER_SMB
#error("The SMB-enabled build must link the SMB2 module")
#endif

/// A read-only SMB 2/3 location. Persist only inside the encrypted file index.
public struct SMBShare: Codable, FileSource {
    public let host: String
    public let port: UInt16
    public let share: String
    public let folder: String
    public let username: String?
    public let domain: String
    private let password: String?
    private enum CodingKeys: CodingKey { case host, port, share, folder, username, domain, password }

    #if canImport(SMB2)
    private let connection = SMBConnection()
    public static let available = true
    #else
    public static let available = false
    #endif

    public init(host: String, port: UInt16 = 445, share: String, folder: String = "",
                username: String? = nil, password: String? = nil, domain: String = "") throws {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let credentials = [username, password, domain].compactMap { $0 }
        guard validShareHost(host), port > 0, Self.valid(share), folder.isEmpty || Self.validPath(folder),
            (username == nil && password == nil && domain.isEmpty)
                || (username?.isEmpty == false && password?.isEmpty == false),
            credentials.allSatisfy({ $0.utf8.count <= 1024 && !$0.utf8.contains(0) })
        else { throw PlaybackIssue.invalidAddress }
        self.host = host
        self.port = port
        self.share = share
        self.folder = folder
        self.username = username
        self.domain = domain
        self.password = password
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(host: box.decode(String.self, forKey: .host), port: box.decode(UInt16.self, forKey: .port),
            share: box.decode(String.self, forKey: .share), folder: box.decode(String.self, forKey: .folder),
            username: box.decodeIfPresent(String.self, forKey: .username),
            password: box.decodeIfPresent(String.self, forKey: .password), domain: box.decode(String.self, forKey: .domain))
    }

    func sameLocation(as other: Self) -> Bool {
        host == other.host && port == other.port && share == other.share && folder == other.folder
            && username == other.username && domain == other.domain
    }

    private static func valid(_ name: String) -> Bool {
        NFSShare.validName(name) && !name.contains(":") && !name.hasSuffix(" ") && !name.hasSuffix(".")
    }

    private static func validPath(_ path: String) -> Bool {
        NFSShare.validPath(path) && path.split(separator: "/").allSatisfy { valid(String($0)) }
    }

    private func resolved(_ path: String) throws -> String {
        guard path.isEmpty || Self.validPath(path) else { throw PlaybackIssue.invalidAddress }
        return [folder, path].filter { !$0.isEmpty }.joined(separator: "/")
    }

    /// Share enumeration is a separate, user-initiated IPC connection. Do not
    /// retain a privileged handle or silently retry with guest credentials.
    public static func volumes(host: String, port: UInt16 = 445, username: String? = nil,
                               password: String? = nil, domain: String = "") async throws -> [String] {
        let session = try SMBShare(host: host, port: port, share: "IPC$", username: username, password: password, domain: domain)
        #if canImport(SMB2)
        return try await session.perform { context in
            guard let reply = smb2_share_enum_sync(context, SMB2_SHARE_INFO_1) else { throw Self.failure(context) }
            defer { smb2_free_data(context, reply) }
            let listing = reply.pointee
            guard listing.level == SMB2_SHARE_INFO_1.rawValue, listing.entries_read <= 4096,
                listing.entries_read == 0 || listing.share_info.info_1 != nil else { throw PlaybackIssue.invalidData }
            let entries = UnsafeBufferPointer(start: listing.share_info.info_1, count: Int(listing.entries_read))
            let names = entries.compactMap { row -> String? in
                guard row.type & 0x8000_0003 == 0, let raw = row.netname, let name = String(validatingCString: raw),
                      valid(name), !name.hasSuffix("$") else { return nil }
                return name
            }
            return Set(names).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        #else
        _ = session
        throw PlaybackIssue.unsupported
        #endif
    }

    public func info(_ path: String) async throws -> FileEntry {
        // Use the same non-reparse entries as the scanner. Some servers
        // reject compound QUERY_INFO requests on signed connections.
        if path.isEmpty {
            _ = try await list("")
            return FileEntry(path: "", directory: true, size: nil)
        }
        _ = try resolved(path)
        let parent = path.split(separator: "/").dropLast().joined(separator: "/")
        guard let entry = try await list(parent).first(where: { $0.path == path }) else { throw PlaybackIssue.missing }
        return entry
    }

    public func list(_ path: String) async throws -> [FileEntry] {
        let directory = try resolved(path)
        #if canImport(SMB2)
        return try await perform { context in
            guard let handle = smb2_opendir(context, directory) else { throw Self.failure(context) }
            defer { smb2_closedir(context, handle) }
            var files = [FileEntry]()
            while let row = smb2_readdir(context, handle)?.pointee {
                guard let raw = row.name, let name = String(validatingCString: raw), Self.valid(name) else { continue }
                let child = path.isEmpty ? name : path + "/" + name
                guard Self.validPath(child), files.count < 100_000 else { throw PlaybackIssue.invalidData }
                if let entry = Self.entry(row.st, path: child) { files.append(entry) }
            }
            return files
        }
        #else
        throw PlaybackIssue.unsupported
        #endif
    }

    public func read(_ path: String, from offset: Int64, count: Int) async throws -> Data {
        try validateRead(offset, count)
        let file = try resolved(path)
        #if canImport(SMB2)
        return try await perform { context in
            guard let handle = smb2_open(context, file, O_RDONLY) else { throw Self.failure(context) }
            defer { _ = smb2_close(context, handle) }
            let maximum = Int(smb2_get_max_read_size(context))
            guard maximum > 0 else { throw PlaybackIssue.invalidData }
            var data = Data(count: count)
            let total = try data.withUnsafeMutableBytes { raw -> Int in
                var used = 0
                let base = raw.bindMemory(to: UInt8.self).baseAddress!
                while used < count {
                    let size = min(maximum, count - used)
                    let n = smb2_pread(context, handle, base + used, UInt32(size), UInt64(offset) + UInt64(used))
                    guard n >= 0 else { throw Self.failure(context, n) }
                    if n == 0 { break }
                    used += Int(n)
                }
                return used
            }
            data.count = total
            return data
        }
        #else
        throw PlaybackIssue.unsupported
        #endif
    }

    #if canImport(SMB2)
    private static func entry(_ value: smb2_stat_64, path: String) -> FileEntry? {
        guard value.smb2_type == SMB2_TYPE_FILE || value.smb2_type == SMB2_TYPE_DIRECTORY,
              value.smb2_attributes & UInt32(SMB2_FILE_ATTRIBUTE_REPARSE_POINT) == 0,
              let size = Int64(exactly: value.smb2_size) else { return nil }
        let directory = value.smb2_type == SMB2_TYPE_DIRECTORY
        return FileEntry(path: path, directory: directory, size: directory ? nil : size,
            modified: Date(timeIntervalSince1970: Double(value.smb2_mtime)))
    }

    private static func failure(_ context: UnsafeMutablePointer<smb2_context>, _ status: Int32 = 0) -> PlaybackIssue {
        switch UInt32(bitPattern: smb2_get_nterror(context)) {
        case 0xc0000022, 0xc000006d, 0xc000006a: return .rejected
        case 0xc0000034, 0xc000003a, 0xc00000cc: return .missing
        default: break
        }
        switch status {
        case -EACCES, -EPERM: return .rejected
        case -ENOENT, -ENOTDIR: return .missing
        default: return .offline
        }
    }

    private func perform<T: Sendable>(_ operation: @escaping @Sendable (UnsafeMutablePointer<smb2_context>) throws -> T) async throws -> T {
        try Task.checkCancellation()
        let result: T = try await withCheckedThrowingContinuation { continuation in
            connection.queue.async {
                continuation.resume(with: Result {
                    if let cached = connection.context {
                        do { return try operation(cached) }
                        catch PlaybackIssue.offline { connection.reset() }
                    }
                    guard let context = smb2_init_context() else { throw PlaybackIssue.offline }
                    connection.context = context
                    smb2_set_timeout(context, 10)
                    smb2_set_authentication(context, Int32(SMB2_SEC_NTLMSSP.rawValue))
                    smb2_set_user(context, username ?? "guest")
                    smb2_set_password(context, password ?? "")
                    smb2_set_domain(context, domain)
                    smb2_set_sign(context, username == nil ? 0 : 1)
                    let server = (host.contains(":") ? "[\(host)]" : host) + ":\(port)"
                    let status = smb2_connect_share(context, server, share, username ?? "guest")
                    guard status == 0, smb2_get_dialect(context) >= 0x0202 else {
                        let error = Self.failure(context, status)
                        connection.reset()
                        throw error
                    }
                    do { return try operation(context) }
                    catch { connection.reset(); throw error }
                })
            }
        }
        try Task.checkCancellation()
        return result
    }
    #endif
}

#if canImport(SMB2)
/// Each native context is confined to its own serial queue. Blocking C calls
/// must never run on the main actor or on Swift's cooperative executor.
private final class SMBConnection: @unchecked Sendable {
    let queue = DispatchQueue(label: "cloud.kater.smb", qos: .userInitiated)
    var context: UnsafeMutablePointer<smb2_context>?
    func reset() {
        if let context { smb2_destroy_context(context) }
        context = nil
    }
    deinit { reset() }
}
#endif

func validShareHost(_ host: String) -> Bool {
    let dnsName = host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
        (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
            && label.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0)
                || (97...122).contains($0) || $0 == 45 }
    }
    return !host.isEmpty && host.utf8.count <= 253 && (dnsName || IPv6Address(host) != nil)
}
