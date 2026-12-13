import CryptoKit
import Foundation
import Security

/// One key per source. Only encrypted listings (including signed channel URLs) go to disk.
public actor Vault {
    private struct Entry: Codable {
        let account: Account
        let key: Data
    }
    private let service: String
    private let directory: URL

    public init(service: String = "cloud.kater.player.sources") {
        self.service = service
        #if os(tvOS)
            self.directory = URL.cachesDirectory.appending(component: service)
        #else
            self.directory = URL.applicationSupportDirectory.appending(component: service)
        #endif
    }

    private func query(_ source: Source) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: source.rawValue,
        ]
    }

    private func entry(_ source: Source) throws -> Entry? {
        var request = query(source)
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw PlaybackIssue.keychain }
        return try JSONDecoder().decode(Entry.self, from: data)
    }

    public func restore(_ source: Source) throws -> (Account, Shelf)? {
        guard let entry = try entry(source) else { return nil }
        let url = directory.appending(component: entry.account.id.uuidString)
        var shelf = (try? Self.open(Data(contentsOf: url), key: entry.key)) ?? Shelf()
        if source != .jellyfin, let data = try? Data(contentsOf: url.appendingPathExtension("stars")),
            let box = try? AES.GCM.SealedBox(combined: data),
            let clear = try? AES.GCM.open(
                box, using: SymmetricKey(data: entry.key), authenticating: Data("stars".utf8)),
            let ids = try? JSONDecoder().decode(Set<String>.self, from: clear)
        {
            shelf.favourites = ids
        }
        return (entry.account, shelf)
    }

    /// Changing one star must not re-encode or re-encrypt an entire guide.
    public func saveFavourites(_ ids: Set<String>, for account: Account) throws {
        guard account.source != .jellyfin else { throw PlaybackIssue.invalidData }
        let secret = try key(account.source, account.id)
        let box = try AES.GCM.seal(
            JSONEncoder().encode(ids), using: SymmetricKey(data: secret),
            authenticating: Data("stars".utf8))
        guard let data = box.combined else { throw PlaybackIssue.keychain }
        try store(data, at: cache(account.id).appendingPathExtension("stars"))
    }

    private func cache(_ accountID: UUID) -> URL {
        directory.appending(component: accountID.uuidString)
    }

    private func discard(_ account: Account) {
        try? FileManager.default.removeItem(at: cache(account.id))
        try? FileManager.default.removeItem(at: cache(account.id).appendingPathExtension("stars"))
        try? FileManager.default.removeItem(at: artworkURL(account.id))
        try? FileManager.default.removeItem(at: cache(account.id).appendingPathExtension("progress"))
    }

    private func artworkURL(_ id: UUID) -> URL {
        URL.cachesDirectory.appending(component: service).appending(component: id.uuidString + ".art")
    }

    func artwork(_ id: UUID) throws -> [ArtworkKey: Data] {
        let url = artworkURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let secret = try key(.jellyfin, id)
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let clear = try AES.GCM.open(
            box, using: SymmetricKey(data: secret),
            authenticating: Data(("art/" + id.uuidString).utf8))
        let saved = try PropertyListDecoder().decode([ArtworkKey: Data].self, from: clear)
        let modified = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if let modified, Date().timeIntervalSince(modified) < 86400 { return saved }
        return saved.filter { $0.key.tag != nil }
    }

    func saveArtwork(_ artwork: [ArtworkKey: Data], accountID id: UUID) throws {
        let secret = try key(.jellyfin, id)
        let url = artworkURL(id)
        let box = try AES.GCM.seal(
            PropertyListEncoder().encode(artwork), using: SymmetricKey(data: secret),
            authenticating: Data(("art/" + id.uuidString).utf8))
        guard let data = box.combined else { throw PlaybackIssue.keychain }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private func store(_ data: Data, at url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        var excluded = url
        var policy = URLResourceValues()
        policy.isExcludedFromBackup = true
        try? excluded.setResourceValues(policy)
    }

    private func key(_ source: Source, _ id: UUID) throws -> Data {
        guard let entry = try entry(source), entry.account.id == id else { throw PlaybackIssue.keychain }
        return entry.key
    }

    func progress(_ id: UUID) throws -> [String: ProgressRecord] {
        let secret = try key(.jellyfin, id)
        let url = cache(id).appendingPathExtension("progress")
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let clear = try AES.GCM.open(box, using: SymmetricKey(data: secret), authenticating: Data(id.uuidString.utf8))
        return try JSONDecoder().decode([String: ProgressRecord].self, from: clear)
    }

    func saveProgress(_ records: [String: ProgressRecord], accountID id: UUID) throws {
        try write(records, id: id, key: key(.jellyfin, id))
    }

    private func write(_ records: [String: ProgressRecord], id: UUID, key: Data) throws {
        let url = cache(id).appendingPathExtension("progress")
        if records.isEmpty {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        let box = try AES.GCM.seal(
            JSONEncoder().encode(records), using: SymmetricKey(data: key),
            authenticating: Data(id.uuidString.utf8))
        guard let encrypted = box.combined else { throw PlaybackIssue.keychain }
        try store(encrypted, at: url)
    }

    /// A delayed refresh cannot recreate a removed account or overwrite a replacement.
    public func update(_ account: Account, shelf: Shelf) throws {
        let secret = try key(account.source, account.id)
        try store(Self.seal(shelf, key: secret), at: cache(account.id))
    }

    public func save(_ account: Account, shelf: Shelf) throws {
        try save(account, shelf: shelf, transferring: [:])
    }

    func save(_ account: Account, shelf: Shelf, transferring records: [String: ProgressRecord]) throws {
        let previous = try entry(account.source)
        if previous?.account.id == account.id {
            try update(account, shelf: shelf)
            return
        }
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        try store(Self.seal(shelf, key: key), at: cache(account.id))
        do {
            if !records.isEmpty { try write(records, id: account.id, key: key) }
        } catch {
            discard(account)
            throw error
        }
        let value = try JSONEncoder().encode(Entry(account: account, key: key))
        var request = query(account.source)
        let attrs: [String: Any] = [
            kSecValueData as String: value,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let result: OSStatus
        if let previous {
            result = SecItemUpdate(request as CFDictionary, attrs as CFDictionary)
            if result == errSecSuccess {
                discard(previous.account)
            }
        } else {
            request.merge(attrs) { _, rhs in rhs }
            result = SecItemAdd(request as CFDictionary, nil)
        }
        guard result == errSecSuccess else {
            discard(account)
            throw PlaybackIssue.keychain
        }
    }

    public func remove(_ source: Source) throws {
        let account = try entry(source)?.account
        let status = SecItemDelete(query(source) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw PlaybackIssue.keychain }
        if let account {
            discard(account)
        }
    }

    static func seal(_ shelf: Shelf, key: Data) throws -> Data {
        guard let result = try AES.GCM.seal(JSONEncoder().encode(shelf), using: SymmetricKey(data: key)).combined
        else { throw PlaybackIssue.keychain }
        return result
    }
    static func open(_ data: Data, key: Data) throws -> Shelf {
        let clear = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: SymmetricKey(data: key))
        return try JSONDecoder().decode(Shelf.self, from: clear)
    }
}
