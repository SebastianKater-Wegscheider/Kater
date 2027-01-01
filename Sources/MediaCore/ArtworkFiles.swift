import CryptoKit
import Foundation

/// Accessed on the owning Vault actor. Unversioned artwork must have a TTL.
/// Keep the compressed bytes on disk, separate from the decoded bitmap budget.
final class ArtworkFiles {
    private struct File {
        let size: Int
        let written: Date
        var used: Date
    }

    private let folder: URL
    private let secret: SymmetricKey
    private let capacity: Int
    private let countLimit: Int
    private var indexed = false
    private var files = [String: File]()
    private var bytes = 0

    init(folder: URL, secret: Data, capacity: Int = 128 * 1024 * 1024, countLimit: Int = 1500) throws {
        self.folder = folder
        self.secret = SymmetricKey(data: secret)
        self.capacity = capacity
        self.countLimit = countLimit
    }

    private static let attributes: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]

    private func info(_ url: URL) -> File? {
        guard let values = try? url.resourceValues(forKeys: Self.attributes), values.isRegularFile == true,
              let size = values.fileSize else { return nil }
        let written = values.contentModificationDate ?? .distantPast
        return File(size: size, written: written, used: written)
    }

    /// Opening a visible row should touch just its own file. Inventory the
    /// folder only when a write or a speculative preload needs the budget.
    private func index() throws {
        guard !indexed else { return }
        let manager = FileManager.default
        if manager.fileExists(atPath: folder.path) {
            for url in try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(Self.attributes)) {
                guard files[url.lastPathComponent] == nil, let file = info(url) else { continue }
                files[url.lastPathComponent] = file
                bytes += file.size
            }
            trim()
        }
        indexed = true
    }

    private func name(_ key: ArtworkKey) -> String {
        let input = Data(("image/" + (key.cacheKey as String)).utf8)
        return Data(HMAC<SHA256>.authenticationCode(for: input, using: secret))
            .base64EncodedString().replacingOccurrences(of: "/", with: "_")
    }

    private func remove(_ name: String) {
        if let file = files.removeValue(forKey: name) { bytes -= file.size }
        try? FileManager.default.removeItem(at: folder.appending(component: name))
    }

    private func trim() {
        guard bytes > capacity || files.count > countLimit else { return }
        for (name, _) in files.sorted(by: { $0.value.used < $1.value.used }) {
            remove(name)
            if bytes <= capacity * 9 / 10 && files.count <= countLimit * 14 / 15 { break }
        }
    }

    /// Leave space for demand reads. A preload must not evict the previous
    /// preload and download the entire library again on each launch.
    func shouldPreload(_ key: ArtworkKey) -> Bool {
        guard key.tag?.isEmpty == false else { return false }
        do { try index() } catch { return false }
        let id = name(key)
        if files[id] != nil {
            if FileManager.default.fileExists(atPath: folder.appending(component: id).path) { return false }
            remove(id)
        }
        return bytes < capacity * 3 / 4 && files.count < 1100
    }

    func read(_ key: ArtworkKey, maxAge: TimeInterval? = nil) -> Data? {
        guard key.tag?.isEmpty == false || maxAge != nil else { return nil }
        let id = name(key)
        let url = folder.appending(component: id)
        if !indexed, files[id] == nil, let file = info(url) {
            files[id] = file
            bytes += file.size
        }
        guard let file = files[id] else { return nil }
        // A short freshness probe must not discard the longer-lived offline copy.
        if let maxAge, !(0..<maxAge).contains(Date().timeIntervalSince(file.written)) { return nil }
        guard file.size <= HTTP.artworkLimit + 28,
            let encrypted = try? Data(contentsOf: url),
            let box = try? AES.GCM.SealedBox(combined: encrypted),
            let data = try? AES.GCM.open(box, using: secret, authenticating: Data(id.utf8))
        else {
            remove(id)
            return nil
        }
        files[id]?.used = .now
        return data
    }

    func write(_ data: Data, key: ArtworkKey, expiring: Bool = false) throws {
        guard key.tag?.isEmpty == false || expiring, !data.isEmpty, data.count <= HTTP.artworkLimit else { return }
        try index()
        let id = name(key)
        let box = try AES.GCM.seal(data, using: secret, authenticating: Data(id.utf8))
        guard let encoded = box.combined, encoded.count <= capacity else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try encoded.write(to: folder.appending(component: id), options: .atomic)
        bytes += encoded.count - (files[id]?.size ?? 0)
        files[id] = File(size: encoded.count, written: .now, used: .now)
        trim()
    }

    func discard(_ key: ArtworkKey) { remove(name(key)) }
}
